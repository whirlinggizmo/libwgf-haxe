import Py.JValue;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
	Write the track's pieces, assets/kit/*.glb, from Kenney's Racing Kit (CC0, version 2.0,
	https://kenney.nl/assets/racing-kit): the pieces tools/GenTrack.hx lays, each its kit file
	with its triangles as they are and three things changed, the same bytes every time. From
	games/racer:

	    haxe -cp tools --run GenKit KIT.zip [--check]

	KIT.zip is the kit's download (kenney_racing-kit.zip, checked by its sha256). --check:
	don't write anything: fail when a piece is stale.

	What changes, in each file's JSON alone (its binary chunk is the kit's):

	    the node    its translation dropped (the kit's (-0.35, -0.01, -0.65), an export's
	                leftover), so a piece's own coordinates are the file's: GenTrack places
	                each by the corner of its tile, as the kit's preview lays them
	    materials   each color, written for a renderer that showed it as it is (the kit's own
	                look is unlit), taken from sRGB to the linear factor glTF means; its
	                roughness, so the sun lights it as what it is; no metal. Written out
	                below, not computed, since pow() is the C library's (GenTrack's rule)
	    unlit       KHR_materials_unlit, which the files list as used though a material doesn't use it,
	                left out

	It was Python first, and writes what that wrote, byte for byte: its JSON is written as
	Python's json module writes it (Py.hx).
**/
class GenKit {
	static inline final KIT_SHA256 = '8a71ea16219315a01d00d5a90c4f6b5c090faddbc56d80ecf727e2b3b853c6c0';

	static final PIECES = [
		'roadStraight', 'roadStraightLong', 'roadStartPositions', 'roadCornerLarge', 'roadCornerLarger', 'barrierWall', 'overhead', 'treeLarge',
		'treeSmall',
		// the trackside props
		'pylon', 'flagRed', 'flagGreen', 'flagCheckers', 'bannerTowerRed', 'bannerTowerGreen', 'lightPostLarge', 'grandStand'
	];

	// the kit's material, its base color as the files give it (sRGB in intent), and what is
	// written: the linear factor and a roughness
	static final MATERIALS:Map<String, {color:Array<Float>, roughness:Float}> = [
		'grass' => {color: [0.074214, 0.274677, 0.155926], roughness: 0.95},
		'grey' => {color: [0.879622, 0.887923, 0.921582], roughness: 0.7},
		'_defaultMat' => {color: [0.879622, 0.887923, 0.921582], roughness: 0.7}, // roadCornerLarger's curbs, white there
		'road' => {color: [0.057805, 0.057805, 0.057805], roughness: 0.85},
		'red' => {color: [0.806952, 0.090842, 0.086500], roughness: 0.6},
		'bark' => {color: [0.658375, 0.386429, 0.149960], roughness: 0.9},
		'pylon' => {color: [0.913099, 0.485150, 0.054480], roughness: 0.6}, // the cones' orange, and the light posts' lamps
		'checkers' => {color: [1.0, 1.0, 1.0], roughness: 0.8}, // its texture's (the kit's PNG, kept)
	];

	/** The kit's .glb bytes, changed as above. **/
	public static function piece(data:Bytes):Bytes {
		if (data.getInt32(0) != 0x46546C67 || data.getInt32(4) != 2)
			throw 'not a glb of version 2';
		final jsonLength = data.getInt32(12);
		if (data.getInt32(16) != 0x4E4F534A)
			throw 'no JSON chunk first';
		final gltf = Py.loads(data.getString(20, jsonLength));
		final binary = data.sub(20 + jsonLength, data.length - 20 - jsonLength);
		for (node in items(Py.field(gltf, 'nodes'))) {
			Py.remove(node, 'translation');
			switch Py.field(node, 'name') {
				case JStr(name) if (name.endsWith('(Clone)')):
					Py.set(node, 'name', JStr(name.substr(0, name.length - '(Clone)'.length)));
				case _:
			}
		}
		for (m in items(Py.field(gltf, 'materials'))) {
			final name = switch Py.field(m, 'name') {
				case JStr(s): s;
				case _: null;
			}
			final what = MATERIALS[name];
			if (what == null)
				throw 'no color for the material $name';
			var pbr = Py.field(m, 'pbrMetallicRoughness');
			if (pbr == null) {
				pbr = JObj([]);
				Py.set(m, 'pbrMetallicRoughness', pbr);
			}
			Py.set(pbr, 'baseColorFactor', JArr([JFloat(what.color[0]), JFloat(what.color[1]), JFloat(what.color[2]), JFloat(1.0)]));
			Py.set(pbr, 'metallicFactor', JFloat(0.0));
			Py.set(pbr, 'roughnessFactor', JFloat(what.roughness));
			Py.remove(m, 'extensions');
		}
		final used = [for (e in items(Py.field(gltf, 'extensionsUsed'))) if (!e.match(JStr('KHR_materials_unlit'))) e];
		if (used.length > 0)
			Py.set(gltf, 'extensionsUsed', JArr(used));
		else
			Py.remove(gltf, 'extensionsUsed');
		var text = Py.dumps(gltf);
		while (text.length % 4 != 0)
			text += ' ';
		final json = Bytes.ofString(text);
		final out = new BytesBuffer();
		for (v in [0x46546C67, 2, 12 + 8 + json.length + binary.length, json.length, 0x4E4F534A])
			out.addInt32(v);
		out.add(json);
		out.add(binary);
		return out.getBytes();
	}

	static function items(v:Null<JValue>):Array<JValue> {
		return switch v {
			case JArr(a): a;
			case _: [];
		}
	}

	static function main() {
		final args = Sys.args();
		final check = args.contains('--check');
		final rest = args.filter(a -> a != '--check');
		if (rest.length != 1) {
			Sys.println('haxe -cp tools --run GenKit KIT.zip [--check]  (from games/racer)');
			Sys.exit(2);
		}
		final game = GenTrack.game();
		final kit = File.getBytes(rest[0]);
		if (haxe.crypto.Sha256.make(kit).toHex() != KIT_SHA256) {
			Sys.println('gen_kit: not the Racing Kit this was written for (its sha256 differs)');
			Sys.exit(1);
		}
		final entries = new Map<String, haxe.zip.Entry>();
		for (e in haxe.zip.Reader.readZip(new haxe.io.BytesInput(kit)))
			entries[e.fileName] = e;
		final out = Path.join([game, 'assets', 'kit']);
		final stale = [];
		for (name in PIECES) {
			final entry = entries['Models/GLTF format/$name.glb'];
			if (entry == null)
				throw 'the kit doesn\'t have Models/GLTF format/$name.glb';
			final data = piece(haxe.zip.Reader.unzip(entry));
			final path = Path.join([out, '$name.glb']);
			if (FileSystem.exists(path) && File.getBytes(path).compare(data) == 0)
				continue;
			if (check)
				stale.push('assets/kit/$name.glb');
			else {
				FileSystem.createDirectory(out);
				File.saveBytes(path, data);
				Sys.println('gen_kit: wrote assets/kit/$name.glb (${data.length} bytes)');
			}
		}
		if (stale.length > 0) {
			Sys.println('gen_kit: stale: ' + stale.join(', '));
			Sys.exit(1);
		}
	}
}
