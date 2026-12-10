import Py.JValue;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef Seg = {kind:String, x:Float, z:Float, h:Float, len:Float, sign:Int}; // a line: len its length; an arc: (x, z) its center, len its radius
typedef Piece = {name:String, pos:Array<Float>, rot:Float, scale:Array<Float>, along:Float};
typedef Corner = {first:Int, last:Int, sign:Int};
typedef Prop = {i:Int, name:String, pos:Array<Float>, yaw:Float, scale:Array<Float>};

/**
	Write the racer's track from its layout below, the same bytes every time (--check: don't
	write anything, fail when a file is stale). From games/racer:

	    haxe -cp tools --run GenTrack [--check]

	The layout is a loop of Kenney's Racing Kit pieces (assets/kit/, tools/GenKit.hx) on the
	kit's grid, TILE metres a tile: straights and corners, the way the kit's preview lays them.
	From it:

	    assets/track/section_<n>.scene   the pieces of each of SECTIONS stretches of the loop,
	                                     what is streamed in during the race: its road pieces,
	                                     the barriers along it, the gates over it, and the trees
	                                     beside it, each a model of a kit file placed on the grid
	    assets/track/collision.glb       the whole loop's collision, one file, loaded first:
	      ground                         the grass, 800 m square (drawn: it is the field)
	      road                           the road and its shoulders, curb to tile edge
	      walls                          the barriers, taller than they are drawn, and the gates'
	                                     posts (road and walls aren't drawn: visible=false)
	    assets/scenes/track.scene        the collision file placed, its bodies, and the
	                                     checkpoints' sensors at the gates
	    src/TrackData.hx                 the centerline every STEP metres (what the game drives
	                                     by: the grid, the grass, recovery, the driver's
	                                     telemetry), the checkpoints' samples, and each
	                                     section's first sample and files, in streaming order
	    assets/signs/signs.png           the signs' atlas, and the smoke's particle: images drawn
	    assets/fx/puff.png               here, compared by their pixels (zlib's bytes may differ)

	A section's files are its scene and the kit pieces first placed in it, so each piece's
	file is fetched once, with the first section that places it. It was Python first: numbers
	are printed as Python printed them (Py.hx), so its files stayed the same bytes.
**/
class GenTrack {
	// ---- arithmetic the same on every system ----
	// The track is the same bytes everywhere only if every number in it is: +, -, *, /, and
	// sqrt are IEEE's, rounded alike on every machine, but sin, cos, atan2, hypot, and pow are
	// the C library's, whose last digit differs between systems. So the trigonometry is ours,
	// from those alone (a reduction by fdlibm's split pi/2, then series accurate to about an
	// ulp on the reduced range), and squares are products.
	static inline final PI = 3.141592653589793;
	static inline final PIO2_HI = 1.5707963267341256; // pi/2 = PIO2_HI + PIO2_LO (fdlibm's split)
	static inline final PIO2_LO = 6.077100506506192e-11;

	static function sinSeries(r:Float):Float {
		final r2 = r * r;
		var term = r, total = r;
		for (k in 1...12) {
			term = -term * r2 / ((2 * k) * (2 * k + 1));
			total += term;
		}
		return total;
	}

	static function cosSeries(r:Float):Float {
		final r2 = r * r;
		var term = 1.0, total = 1.0;
		for (k in 1...12) {
			term = -term * r2 / ((2 * k - 1) * (2 * k));
			total += term;
		}
		return total;
	}

	static function reduce(x:Float):{r:Float, q:Int} {
		final k = Py.round(x / (PIO2_HI + PIO2_LO));
		return {r: (x - k * PIO2_HI) - k * PIO2_LO, q: Py.mod(k, 4)};
	}

	static function sin(x:Float):Float {
		final d = reduce(x);
		return switch d.q {
			case 0: sinSeries(d.r);
			case 1: cosSeries(d.r);
			case 2: -sinSeries(d.r);
			case _: -cosSeries(d.r);
		}
	}

	static function cos(x:Float):Float {
		final d = reduce(x);
		return switch d.q {
			case 0: cosSeries(d.r);
			case 1: -sinSeries(d.r);
			case 2: -cosSeries(d.r);
			case _: sinSeries(d.r);
		}
	}

	/** atan(t) for t >= 0: reduced below tan(pi/8), then its series. **/
	static function atan(t:Float):Float {
		if (t > 1.0)
			return (PIO2_HI + PIO2_LO) - atan(1.0 / t);
		if (t > 0.41421356237309503) // tan(pi/8): atan(t) = pi/4 + atan((t - 1) / (t + 1))
			return (PIO2_HI + PIO2_LO) / 2 + atanSmall((t - 1.0) / (t + 1.0));
		return atanSmall(t);
	}

	static function atanSmall(t:Float):Float {
		final t2 = t * t;
		var power = t, total = t;
		for (k in 1...40) {
			power = -power * t2;
			total += power / (2 * k + 1);
		}
		return total;
	}

	static function atan2(y:Float, x:Float):Float {
		if (x == 0.0 && y == 0.0)
			return 0.0;
		var a:Float;
		if (Math.abs(x) >= Math.abs(y)) {
			a = atan(Math.abs(y) / Math.abs(x));
			a = x > 0 ? a : PI - a;
		} else {
			final t = atan(Math.abs(x) / Math.abs(y));
			a = x >= 0 ? (PIO2_HI + PIO2_LO) - t : (PIO2_HI + PIO2_LO) + t;
		}
		return y >= 0 ? a : -a;
	}

	static inline function length(dx:Float, dz:Float):Float
		return Math.sqrt(dx * dx + dz * dz);

	static function wrap(a:Float):Float {
		while (a > PI)
			a -= 2 * PI;
		while (a <= -PI)
			a += 2 * PI;
		return a;
	}

	// ---- the layout ----
	// Headings are yaws: the way (sin h, cos h) on x and z, 0 along +z. Facing +z, +x is the
	// left (the car's convention), so a left turn adds to the heading.
	static inline final TILE = 16.0; // m a kit tile
	static inline final ROAD_SY = 4.0; // the road pieces' height scale: the kit's 0.01-tile road a 4 cm step
	// The loop from the grid's straight, heading +z: S<n> a straight of n tiles; L<k>, R<k> a
	// corner turning left or right through a k-by-k block of tiles (the kit's large, 2, and
	// larger, 3: radii of 1.5 and 2.5 tiles to the centerline).
	static final LAYOUT = ['S6', 'L3', 'S3', 'L2', 'R2', 'S1', 'L3', 'S4', 'L3', 'S3', 'R2', 'L2', 'S1', 'L3', 'S4'];
	static inline final FIRST = 'roadStartPositions'; // the grid's piece, the first two tiles of the first straight
	static final CORNERS = [2 => 'roadCornerLarge', 3 => 'roadCornerLarger'];

	static inline final STEP = 2.0; // m between the centerline's samples
	static inline final CHECKPOINTS = 8;
	static inline final FIRST_CHECKPOINT = 16; // samples up the first straight: past the grid's piece, under gate 0
	static inline final SECTIONS = 8;

	static final WIDTH = 0.69 * TILE; // the asphalt (the kit's 0.155 to 0.845 of a tile)
	static final CURB_HALF = 0.418 * TILE; // to the curb's outer edge
	static final ROAD_Y = 0.01 * ROAD_SY; // the road's top
	static inline final GROUND_Y = -0.03; // below the pieces' grass (at 0), so the two never fight
	static inline final GROUND = 800.0;

	static inline final BARRIER_OFFSET = 12.0; // from the centerline to the barriers' middle
	static inline final BARRIER_THICK = 0.5; // drawn: the kit's wall, scaled
	static inline final BARRIER_HEIGHT = 0.9;
	static inline final WALL_THICK = 0.7; // collision: thicker, and much taller, so a car rolling at it can't go over
	static inline final WALL_HEIGHT = 2.6;
	static inline final STRAIGHT_RUN = 8; // samples a barrier piece spans on a straight (16 m)
	static inline final CURVED_RUN = 4; // and on a curve, its chords short enough to keep near the arc

	static final GATE_SCALE = [TILE, 12.0, TILE]; // the kit's overhead, 1.26 tiles across, 8 m up
	static inline final GATE_POST = 9.04; // its posts' middles from the centerline (the kit's -0.065 and 1.065 of a tile)

	static inline final TREES = 90;
	static final TREE_CLEAR = BARRIER_OFFSET + 5.0;

	// the trackside props: kit models, placed by the centerline, each section's own
	static inline final CONE_INSET = 0.9; // cones stand this far in from a barrier's middle, along every corner
	static inline final CONE_SCALE = 6.0; // the kit's pylon, 0.78 m tall
	static inline final CONE_LEAD = 10; // samples before a corner the cones begin (20 m)
	static inline final CONE_EVERY = 2; // samples between cones (4 m)
	static final FLAG_OFFSET = BARRIER_OFFSET + 2.5; // flags and light posts, behind the barriers on the straights
	static inline final FLAG_EVERY = 8; // samples (16 m)
	static inline final FLAG_SCALE = 4.0; // 5 m tall
	static inline final LIGHT_EVERY = 24; // samples (48 m): a light post in place of every third flag
	static inline final LIGHT_SCALE = 12.0; // 9.6 m tall
	static final TOWER_OFFSET = BARRIER_OFFSET + 3.0; // a banner tower outside each corner's entry
	static inline final TOWER_SCALE = 6.0; // 7.5 m
	static inline final STANDS = 8; // grandstands along the start straight's left, beyond its barrier
	static inline final STAND_SCALE = 10.0;
	static final STAND_OFFSET = BARRIER_OFFSET + 3.0; // their front edge

	// the signs: sprites of one atlas (assets/signs/signs.png) and text, facing as each needs
	static final ATLAS = [256, 128];
	static final CHEVRON_L = [0, 0, 128, 64];
	static final CHEVRON_R = [128, 0, 128, 64];
	static final BOARD = [0, 64, 128, 64];
	static final DISC = [128, 64, 64, 64];
	static inline final RACE_NAME = 'WHIRLING GIZMO GRAND PRIX';
	static final SPONSORS = ['LIBWGF', 'WHIRLING GIZMO'];

	static inline final GANTRY_Y = 7.3; // the race's name, on the overhead's beam
	static inline final GANTRY_BACK = 1.7; // m back toward the grid from the gate's middle: the beam's face
	static inline final GANTRY_TEXT = 0.9;

	// the collision file's colors (glTF linear): its ground is drawn, the kit's grass
	static final GRASS = [0.074214, 0.274677, 0.155926];

	/**
		Walk the layout: each piece placed, with its start along the loop in m, and the segments
		the centerline is sampled from.
	**/
	static function piecesAndCenterline():{placed:Array<Piece>, segments:Array<Seg>, total:Float} {
		var x = 0.0, z = 0.0, h = 0.0;
		final placed:Array<Piece> = [], segments:Array<Seg> = [];
		var along = 0.0;
		for (step in LAYOUT) {
			final kind = step.charAt(0), n = Std.parseInt(step.substr(1));
			if (kind == 'S') {
				var tiles = n;
				final files:Array<{name:String, t:Int}> = [];
				if (placed.length == 0) {
					files.push({name: FIRST, t: 2});
					tiles -= 2;
				}
				for (_ in 0...Std.int(tiles / 2))
					files.push({name: 'roadStraightLong', t: 2});
				for (_ in 0...tiles % 2)
					files.push({name: 'roadStraight', t: 1});
				for (f in files) {
					// the kit's straight runs -z from its entry edge, x 0 to 1 across: turned by h
					// + pi, its entry edge's middle (0.5, 0) on (x, z)
					final rot = wrap(h + PI);
					final p = localToWorld(x, z, rot, 0.5 * TILE, 0.0);
					placed.push({name: f.name, pos: [p[0], 0.0, p[1]], rot: rot, scale: [TILE, ROAD_SY, TILE], along: along});
					segments.push({kind: 'line', x: x, z: z, h: h, len: f.t * TILE, sign: 0});
					final nx = x + f.t * TILE * sin(h), nz = z + f.t * TILE * cos(h);
					x = nx;
					z = nz;
					along += f.t * TILE;
				}
			} else {
				final k = n;
				final radius = (k - 0.5) * TILE;
				final name = CORNERS[k];
				var rot:Float, p:Array<Float>, sign:Int;
				if (kind == 'R') {
					// the kit's corner, entered at its z = 0 edge (x 0.5) running -z, turns right
					// to leave its x = k edge: turned as a straight is
					rot = wrap(h + PI);
					p = localToWorld(x, z, rot, 0.5 * TILE, 0.0);
					sign = -1;
				} else {
					// entered from its other end (x = k, z = -k + 0.5, running -x) it turns left
					rot = wrap(h + PI / 2);
					p = localToWorld(x, z, rot, k * TILE, -(k - 0.5) * TILE);
					sign = 1;
				}
				placed.push({name: name, pos: [p[0], 0.0, p[1]], rot: rot, scale: [TILE, ROAD_SY, TILE], along: along});
				// the arc: its center to the side it turns to (left is (cos h, -sin h))
				final cx = x + sign * radius * cos(h), cz = z - sign * radius * sin(h);
				segments.push({kind: 'arc', x: cx, z: cz, h: h, len: radius, sign: sign});
				final h2 = h + sign * PI / 2;
				x = cx - sign * radius * cos(h2);
				z = cz + sign * radius * sin(h2);
				h = wrap(h2);
				along += radius * PI / 2;
			}
		}
		if (!(Math.abs(x) < 1e-6 && Math.abs(z) < 1e-6 && Math.abs(h) < 1e-9))
			throw 'the layout does not close: $x, $z, $h';
		return {placed: placed, segments: segments, total: along};
	}

	/** Where a piece turned `rot` about y goes so that its own point (lx, lz) is at (x, z). **/
	static function localToWorld(x:Float, z:Float, rot:Float, lx:Float, lz:Float):Array<Float> {
		final c = cos(rot), s = sin(rot);
		return [x - (lx * c + lz * s), z - (-lx * s + lz * c)];
	}

	static function segLength(seg:Seg):Float
		return seg.kind == 'line' ? seg.len : seg.len * PI / 2;

	/** Samples every STEP metres around the loop. **/
	static function centerline(segments:Array<Seg>, total:Float):{xs:Array<Float>, zs:Array<Float>, hs:Array<Float>} {
		final xs = [], zs = [], hs = [];
		var count = Py.int(total / STEP);
		if (total - count * STEP < STEP * 0.5)
			count -= 1; // the last sample too near the first
		var k = 0;
		var start = 0.0;
		for (seg in segments) {
			final segLen = segLength(seg);
			while (k <= count && k * STEP < start + segLen - 1e-9) {
				final d = k * STEP - start;
				if (seg.kind == 'line') {
					xs.push(seg.x + d * sin(seg.h));
					zs.push(seg.z + d * cos(seg.h));
					hs.push(wrap(seg.h));
				} else {
					final r = seg.len, sign = seg.sign;
					final h = seg.h + sign * d / r;
					xs.push(seg.x - sign * r * cos(h));
					zs.push(seg.z + sign * r * sin(h));
					hs.push(wrap(h));
				}
				k++;
			}
			start += segLen;
		}
		return {xs: xs, zs: zs, hs: hs};
	}

	static var xs:Array<Float>;
	static var zs:Array<Float>;
	static var hs:Array<Float>;

	/** Python's xs[i]: a negative index counts from the end. **/
	static inline function at(a:Array<Float>, i:Int):Float
		return a[i < 0 ? i + a.length : i];

	/** The point `offset` to the right of sample i, at height y (right is (-cos h, sin h)). **/
	static function sidePoint(i:Int, offset:Float, y:Float):Array<Float>
		return [xs[i] - offset * cos(hs[i]), y, zs[i] + offset * sin(hs[i])];

	static function checkpointSample(index:Int, count:Int):Int
		return Py.mod(Py.int(index * count / CHECKPOINTS) + FIRST_CHECKPOINT, count);

	// ---- triangles ----

	static function barrierFits(i:Int, sign:Int):Bool
		return clearOfTrack(i, sign * BARRIER_OFFSET);

	/** Whether the point `offset` to the right of sample i isn't nearer any sample than it is to i, less a metre. **/
	static function clearOfTrack(i:Int, offset:Float):Bool {
		final p = sidePoint(i, offset, 0.0);
		final near = (Math.abs(offset) - 1.0) * (Math.abs(offset) - 1.0);
		for (k in 0...xs.length)
			if ((xs[k] - p[0]) * (xs[k] - p[0]) + (zs[k] - p[2]) * (zs[k] - p[2]) < near)
				return false;
		return true;
	}

	/** The barriers, as chords between samples on each side: (side, from, to). **/
	static function barrierRuns():Array<Array<Int>> {
		final c = xs.length;
		final chords = [];
		for (sign in [-1, 1]) {
			final fits = [for (i in 0...c) barrierFits(i, sign)];
			// from where a run begins (a fitting sample after one that doesn't), or 0 when all fit
			var begin = 0;
			for (i in 0...c)
				if (fits[i] && !fits[i == 0 ? c - 1 : i - 1]) {
					begin = i;
					break;
				}
			var k = 0; // samples gone round from `begin`
			while (k < c) {
				final i = (begin + k) % c;
				if (!fits[i]) {
					k++;
					continue;
				}
				final curved = Math.abs(wrap(hs[(i + STRAIGHT_RUN) % c] - hs[i])) > 1e-6;
				final run = curved ? CURVED_RUN : STRAIGHT_RUN;
				var span = 0;
				while (span < run && k + span < c && fits[(i + span + 1) % c])
					span++;
				if (span > 0)
					chords.push([sign, i, (i + span) % c]);
				k += span > 1 ? span : 1;
			}
		}
		return chords;
	}

	static function collision(chords:Array<Array<Int>>, gates:Array<Int>):Array<{name:String, mesh:Mesh}> {
		final c = xs.length;
		final up = [0.0, 1.0, 0.0];
		final ground = new Mesh(true);
		final g = GROUND / 2;
		ground.quad('grass', [-g, GROUND_Y, -g], [g, GROUND_Y, -g], [g, GROUND_Y, g], [-g, GROUND_Y, g], up);

		final road = new Mesh(false); // flat curb to curb, then down to the ground at the tile's edge
		final edge = TILE / 2;
		final across = [-edge, -CURB_HALF, CURB_HALF, edge];
		final ys = [GROUND_Y, ROAD_Y, ROAD_Y, GROUND_Y];
		final rows = [for (i in 0...c) [for (k in 0...4) road.corner('road', sidePoint(i, across[k], ys[k]))]];
		for (i in 0...c) {
			final here = rows[i], there = rows[(i + 1) % c];
			for (k in 0...3) {
				// facing up (counterclockwise from above: left is +x facing +z)
				road.tri('road', here[k], there[k + 1], there[k]);
				road.tri('road', here[k], here[k + 1], there[k + 1]);
			}
		}

		final walls = new Mesh(false);
		for (chord in chords) {
			final sign = chord[0], i = chord[1], j = chord[2];
			final p = sidePoint(i, sign * BARRIER_OFFSET, 0.0);
			final q = sidePoint(j, sign * BARRIER_OFFSET, 0.0);
			final span = length(q[0] - p[0], q[2] - p[2]);
			final yaw = atan2(q[0] - p[0], q[2] - p[2]);
			walls.solidBox('wall', [(p[0] + q[0]) / 2, GROUND_Y + WALL_HEIGHT / 2, (p[2] + q[2]) / 2],
				[WALL_THICK, WALL_HEIGHT, span + WALL_THICK], yaw);
		}
		for (s in gates)
			for (side in [-1, 1]) {
				final p = sidePoint(s, side * GATE_POST, 0.0);
				walls.solidBox('wall', [p[0], GROUND_Y + WALL_HEIGHT / 2, p[2]], [2.1, WALL_HEIGHT, 3.0], hs[s]);
			}
		return [{name: 'ground', mesh: ground}, {name: 'road', mesh: road}, {name: 'walls', mesh: walls}];
	}

	// ---- glTF ----

	/** x as the float32 the file stores, back as a double: min and max exact. **/
	static inline function f32(x:Float):Float
		return haxe.io.FPHelper.i32ToFloat(haxe.io.FPHelper.floatToI32(x));

	static function obj(fields:Array<Dynamic>):JValue {
		final out = [];
		var i = 0;
		while (i < fields.length) {
			out.push({key: (fields[i] : String), value: (fields[i + 1] : JValue)});
			i += 2;
		}
		return JObj(out);
	}

	static inline function int(n:Int):JValue
		return JInt(Std.string(n));

	static function glb(meshes:Array<{name:String, mesh:Mesh}>):Bytes {
		final materials = ['grass', 'road', 'wall'];
		final colors = ['grass' => GRASS, 'road' => [0.057805, 0.057805, 0.057805], 'wall' => [0.5, 0.5, 0.5]];
		final sceneNodes = [], nodes = [], meshesOut = [], materialsOut = [], accessors = [], views = [], buffers = [];
		for (name in materials) {
			final c = colors[name];
			materialsOut.push(obj([
				'name', JStr(name),
				'pbrMetallicRoughness', obj([
					'baseColorFactor', JArr([JFloat(c[0]), JFloat(c[1]), JFloat(c[2]), JFloat(1.0)]),
					'metallicFactor', JFloat(0.0),
					'roughnessFactor', JFloat(0.95)
				])
			]));
		}
		final blob = new BytesBuffer();
		function pad()
			while (blob.length % 4 != 0)
				blob.addByte(0);
		function view(data:Bytes, target:Int):Int {
			pad();
			views.push(obj(['buffer', int(0), 'byteOffset', int(blob.length), 'byteLength', int(data.length), 'target', int(target)]));
			blob.add(data);
			return views.length - 1;
		}
		function indexAccessor(values:Array<Int>):Int {
			var top = 0;
			for (v in values)
				if (v > top)
					top = v;
			final short = top < 65536;
			final data = Bytes.alloc(values.length * (short ? 2 : 4));
			for (i in 0...values.length)
				if (short)
					data.setUInt16(i * 2, values[i]);
				else
					data.setInt32(i * 4, values[i]);
			final v = view(data, 34963);
			accessors.push(obj(['bufferView', int(v), 'componentType', int(short ? 5123 : 5125), 'count', int(values.length), 'type', JStr('SCALAR')]));
			return accessors.length - 1;
		}
		function vecAccessor(values:Array<Array<Float>>, position:Bool):Int {
			final data = Bytes.alloc(values.length * 12);
			for (i in 0...values.length)
				for (k in 0...3)
					data.setFloat(i * 12 + k * 4, values[i][k]);
			final v = view(data, 34962);
			final fields:Array<Dynamic> = ['bufferView', int(v), 'componentType', int(5126), 'count', int(values.length), 'type', JStr('VEC3')];
			if (position) {
				final lo = [], hi = [];
				for (k in 0...3) {
					var a = values[0][k], b = values[0][k];
					for (p in values) {
						if (p[k] < a)
							a = p[k];
						if (p[k] > b)
							b = p[k];
					}
					lo.push(JFloat(f32(a)));
					hi.push(JFloat(f32(b)));
				}
				fields.push('min');
				fields.push(JArr(lo));
				fields.push('max');
				fields.push(JArr(hi));
			}
			accessors.push(obj(fields));
			return accessors.length - 1;
		}
		for (m in meshes) {
			final prims = [];
			for (material in materials) { // in a fixed order: the same bytes every time
				final part = m.mesh.parts[material];
				if (part == null)
					continue;
				final attributes:Array<Dynamic> = ['POSITION', int(vecAccessor(part.pos, true))];
				if (part.nor != null) {
					attributes.push('NORMAL');
					attributes.push(int(vecAccessor(part.nor, false)));
				}
				final indices = indexAccessor(part.idx);
				prims.push(obj(['attributes', obj(attributes), 'indices', int(indices), 'material', int(materials.indexOf(material))]));
			}
			meshesOut.push(obj(['name', JStr(m.name), 'primitives', JArr(prims)]));
			nodes.push(obj(['name', JStr(m.name), 'mesh', int(meshesOut.length - 1)]));
			sceneNodes.push(int(nodes.length - 1));
		}
		pad();
		buffers.push(obj(['byteLength', int(blob.length)]));
		final gltf = obj([
			'asset', obj(['version', JStr('2.0'), 'generator', JStr('racer tools/GenTrack.hx')]),
			'scene', int(0),
			'scenes', JArr([obj(['name', JStr('collision'), 'nodes', JArr(sceneNodes)])]),
			'nodes', JArr(nodes),
			'meshes', JArr(meshesOut),
			'materials', JArr(materialsOut),
			'accessors', JArr(accessors),
			'bufferViews', JArr(views),
			'buffers', JArr(buffers)
		]);
		var text = Py.dumps(gltf);
		while (text.length % 4 != 0)
			text += ' ';
		final json = Bytes.ofString(text), bin = blob.getBytes();
		final out = new BytesBuffer();
		for (v in [0x46546C67, 2, 12 + 8 + json.length + 8 + bin.length, json.length, 0x4E4F534A])
			out.addInt32(v);
		out.add(json);
		out.addInt32(bin.length);
		out.addInt32(0x004E4942);
		out.add(bin);
		return out.getBytes();
	}

	// ---- the trackside props and signs ----

	/** Each corner's first and last samples and its turn (1 left, -1 right), in the loop's order. **/
	static function cornerSpans(segments:Array<Seg>, c:Int):Array<Corner> {
		final out = [];
		var along = 0.0;
		for (seg in segments) {
			final segLen = segLength(seg);
			if (seg.kind == 'arc') {
				final first = Py.mod(Math.ceil(along / STEP - 1e-9), c);
				final last = Py.mod(Math.floor((along + segLen) / STEP + 1e-9), c);
				out.push({first: first, last: last, sign: seg.sign});
			}
			along += segLen;
		}
		return out;
	}

	/** The yaw that turns an actor's +z along (dx, dz). **/
	static inline function facing(dx:Float, dz:Float):Float
		return atan2(dx, dz);

	static function all(v:Float):Array<Float>
		return [v, v, v];

	/** The kit props, and the circles trees keep out of. **/
	static function props(corners:Array<Corner>, gates:Array<Int>, segments:Array<Seg>):{out:Array<Prop>, keepOut:Array<Array<Float>>} {
		final c = xs.length;
		final out:Array<Prop> = [], keepOut = [];
		final coned = new Map<String, Bool>();
		final nearCorner = new Map<Int, Bool>();
		for (corner in corners) {
			final span = Py.mod(corner.last - corner.first, c);
			var k = -CONE_LEAD;
			while (k < span + 1) {
				final i = Py.mod(corner.first + k, c);
				for (side in [-1, 1]) {
					if (coned.exists('$i,$side') || !barrierFits(i, side))
						continue;
					coned['$i,$side'] = true;
					nearCorner[i] = true;
					out.push({i: i, name: 'pylon', pos: sidePoint(i, side * (BARRIER_OFFSET - CONE_INSET), 0.0), yaw: 0.0, scale: all(CONE_SCALE)});
				}
				k += CONE_EVERY;
			}
		}
		final standsTo = Py.int((6.0 + STANDS * STAND_SCALE) / STEP) + 1;
		function straight(i:Int):Bool
			return Math.abs(wrap(hs[(i + 1) % c] - hs[i])) < 1e-6 && Math.abs(wrap(hs[i] - at(hs, i - 1))) < 1e-6;
		var i = 0;
		while (i < c) {
			if (!straight(i) || nearCorner.exists(i) || gates.contains(i)) {
				i += FLAG_EVERY;
				continue;
			}
			for (side in [-1, 1]) {
				if (side < 0 && i <= standsTo || !clearOfTrack(i, side * FLAG_OFFSET))
					continue; // the grandstands' side of the start straight
				final p = sidePoint(i, side * FLAG_OFFSET, 0.0);
				if (i % LIGHT_EVERY == 0) {
					// its lamps toward the track
					final yaw = facing(side * cos(hs[i]), -side * sin(hs[i]));
					out.push({i: i, name: 'lightPostLarge', pos: p, yaw: yaw, scale: all(LIGHT_SCALE)});
				} else {
					final name = (Std.int(i / FLAG_EVERY) + (side > 0 ? 1 : 0)) % 2 == 1 ? 'flagRed' : 'flagGreen';
					out.push({i: i, name: name, pos: p, yaw: hs[i], scale: all(FLAG_SCALE)});
				}
			}
			i += FLAG_EVERY;
		}
		for (n in 0...corners.length) {
			final sign = corners[n].sign;
			final i = Py.mod(corners[n].first - 4, c);
			if (clearOfTrack(i, sign * TOWER_OFFSET)) {
				final yaw = facing(sign * cos(hs[i]), -sign * sin(hs[i]));
				out.push({i: i, name: n % 2 == 1 ? 'bannerTowerRed' : 'bannerTowerGreen', pos: sidePoint(i, sign * TOWER_OFFSET, 0.0), yaw: yaw,
					scale: all(TOWER_SCALE)});
			}
		}
		// the checkered flags either side of the line
		final g = gates[0];
		for (side in [-1, 1])
			out.push({i: g, name: 'flagCheckers', pos: sidePoint(g, side * (BARRIER_OFFSET + 1.5), 0.0), yaw: hs[g], scale: all(FLAG_SCALE)});
		// the grandstands: along the start straight's left, their fronts to it, each its local x
		// along the track and its depth (the kit's -z) away from it
		final s0 = segments[0];
		final x0 = s0.x, z0 = s0.z, h0 = s0.h;
		for (k in 0...STANDS) {
			final along = 6.0 + k * STAND_SCALE;
			final x = x0 + along * sin(h0), z = z0 + along * cos(h0);
			final left = [cos(h0), -sin(h0)];
			final p = [x + STAND_OFFSET * left[0], 0.0, z + STAND_OFFSET * left[1]];
			out.push({i: Py.int(along / STEP), name: 'grandStand', pos: p, yaw: wrap(h0 - PI / 2), scale: all(STAND_SCALE)});
			keepOut.push([
				p[0] + left[0] * STAND_SCALE / 2 + sin(h0) * STAND_SCALE / 2,
				p[2] + left[1] * STAND_SCALE / 2 + cos(h0) * STAND_SCALE / 2,
				STAND_SCALE
			]);
		}
		return {out: out, keepOut: keepOut};
	}

	static function spriteLine(cell:Array<Int>, w:Float, h:Float, facingKey:String, ?tint:String):String
		return '  sprite texture="signs/signs.png" source_rect=${cell.join(",")} size=${num(w)},${num(h)} alpha=mask cutoff=0.5 facing=$facingKey'
			+ (tint != null ? ' tint=$tint' : '');

	static function textLine(string:String, size:Float, color:String, facingKey:String):String
		return '  text string="$string" size=${num(size)} color=$color align=center,middle facing=$facingKey';

	static function transformLine(p:Array<Float>, yaw = 0.0):String
		return '  transform position=${num(p[0])},${num(p[1])},${num(p[2])} rotation=0,${num(yaw, 6)},0';

	/**
		The signs: (sample, block lines), each of sprites of the atlas and text. Upright boards
		are fixed (facing=free, their +z toward who reads them); the turns' numbers turn to the
		camera about y (facing=camera-y).
	**/
	static function signs(corners:Array<Corner>, gates:Array<Int>):Array<{i:Int, block:Array<String>}> {
		final c = xs.length;
		final out = [];
		for (n in 0...corners.length) {
			final first = corners[n].first, last = corners[n].last, sign = corners[n].sign;
			final span = Py.mod(last - first, c);
			final hIn = hs[Py.mod(first - 1, c)];
			// chevrons on the outside barrier, turned between the corner's inside and back up it
			final fractions = [0.25, 0.5, 0.75];
			for (m in 0...3) {
				final i = Py.mod(first + Py.int(span * fractions[m]), c);
				if (!clearOfTrack(i, sign * (BARRIER_OFFSET + 0.6)))
					continue;
				final p = sidePoint(i, sign * (BARRIER_OFFSET + 0.6), 0.0);
				final dx = 0.6 * sign * cos(hs[i]) - 0.8 * sin(hs[i]);
				final dz = -0.6 * sign * sin(hs[i]) - 0.8 * cos(hs[i]);
				out.push({
					i: i,
					block: [
						'actor chevron_${n}_$m',
						spriteLine(sign > 0 ? CHEVRON_L : CHEVRON_R, 3.0, 1.5, 'free'),
						transformLine([p[0], 1.4, p[2]], facing(dx, dz)),
						'end'
					]
				});
			}
			// distance boards before it, on its outside, where the way in is straight that far
			for (metres in [100, 50]) {
				final i = Py.mod(first - Py.int(metres / STEP), c);
				var bent = false;
				for (k in 0...Py.int(metres / STEP))
					if (Math.abs(wrap(hs[(i + k) % c] - hIn)) > 1e-6)
						bent = true;
				if (bent)
					continue;
				final p = sidePoint(i, sign * (BARRIER_OFFSET + 0.6), 0.0);
				final name = 'board_${n}_$metres';
				out.push({
					i: i,
					block: [
						'actor $name', spriteLine(BOARD, 1.6, 0.8, 'free'), transformLine([p[0], 1.3, p[2]], wrap(hs[i] + PI)), 'end',
						'actor $name/text', textLine(Std.string(metres), 0.55, '#1A1A1A', 'free'), transformLine([0.0, 0.0, 0.03]), 'end'
					]
				});
			}
			// its number on the inside at its middle, turning to the camera
			final i = Py.mod(first + Std.int(span / 2), c);
			if (clearOfTrack(i, -sign * (BARRIER_OFFSET + 2.0))) {
				final p = sidePoint(i, -sign * (BARRIER_OFFSET + 2.0), 0.0);
				// the number 0.3 m nearer the track than its disc: the two turn to the camera about
				// their own middles, so in one plane the text, drawn after, loses the depth test
				// to the disc as the depth's precision falls with distance
				final ix = sign * cos(hs[i]), iz = -sign * sin(hs[i]); // toward the track
				out.push({
					i: i,
					block: [
						'actor turn_$n', spriteLine(DISC, 2.2, 2.2, 'camera-y'), transformLine([p[0], 3.5, p[2]]), 'end',
						'actor turn_$n/text', textLine(Std.string(n + 1), 1.3, '#C8282C', 'camera-y'), transformLine([0.3 * ix, 0.0, 0.3 * iz]),
						'end'
					]
				});
			}
		}
		// the sponsors' boards along the start straight's right, facing across it
		for (k in 0...6) {
			final i = 4 + k * 8;
			if (i == gates[0])
				continue;
			final p = sidePoint(i, BARRIER_OFFSET + 0.6, 0.0);
			final name = 'sponsor_$k';
			out.push({
				i: i,
				block: [
					'actor $name', spriteLine(BOARD, 7.0, 1.2, 'free'), transformLine([p[0], 1.3, p[2]], facing(cos(hs[i]), -sin(hs[i]))), 'end',
					'actor $name/text', textLine(SPONSORS[k % 2], 0.75, '#C8282C', 'free'), transformLine([0.0, 0.0, 0.03]), 'end'
				]
			});
		}
		// the start gantry: the race's name across its beam (red: white was lost on the white arch
		// past 30 m), and a board under it with the lap (src/Main.hx writes it), both facing the grid
		final g = gates[0];
		final back = [-sin(hs[g]), -cos(hs[g])];
		final yaw = wrap(hs[g] + PI);
		out.push({
			i: g,
			block: [
				'actor gantry_name', textLine(RACE_NAME, GANTRY_TEXT, '#C8282C', 'free'),
				transformLine([xs[g] + GANTRY_BACK * back[0], GANTRY_Y, zs[g] + GANTRY_BACK * back[1]], yaw), 'end',
				'actor gantry_board', spriteLine(BOARD, 6.0, 1.5, 'free', '#202020'),
				transformLine([xs[g] + GANTRY_BACK * back[0], GANTRY_Y - 1.6, zs[g] + GANTRY_BACK * back[1]], yaw), 'end',
				'actor gantry_board/lap', textLine('LAP 1', 0.9, '#FFD040', 'free'), transformLine([0.0, 0.0, 0.03]), 'end'
			]
		});
		return out;
	}

	// ---- the textures: PNGs written here, checked by their pixels ----

	static function bigEndian(values:Array<Int>):Bytes {
		final b = Bytes.alloc(values.length * 4);
		for (i in 0...values.length) {
			b.set(i * 4, (values[i] >>> 24) & 0xFF);
			b.set(i * 4 + 1, (values[i] >>> 16) & 0xFF);
			b.set(i * 4 + 2, (values[i] >>> 8) & 0xFF);
			b.set(i * 4 + 3, values[i] & 0xFF);
		}
		return b;
	}

	static function chunk(out:BytesBuffer, kind:String, data:Bytes):Void {
		final typed = new BytesBuffer();
		typed.addString(kind);
		typed.add(data);
		final body = typed.getBytes();
		out.add(bigEndian([data.length]));
		out.add(body);
		out.add(bigEndian([haxe.crypto.Crc32.make(body)]));
	}

	/** An RGBA PNG of `rgba` (rows top first). **/
	static function png(width:Int, height:Int, rgba:Bytes):Bytes {
		final rows = new BytesBuffer();
		for (y in 0...height) {
			rows.addByte(0);
			rows.addBytes(rgba, y * width * 4, width * 4);
		}
		final head = new BytesBuffer();
		head.add(bigEndian([width, height]));
		for (b in [8, 6, 0, 0, 0])
			head.addByte(b);
		final out = new BytesBuffer();
		for (b in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
			out.addByte(b);
		chunk(out, 'IHDR', head.getBytes());
		chunk(out, 'IDAT', haxe.zip.Compress.run(rows.getBytes(), 9));
		chunk(out, 'IEND', Bytes.alloc(0));
		return out.getBytes();
	}

	/** A PNG's header and decompressed image data: what --check compares, since zlib's bytes may differ. **/
	static function pngPixels(data:Bytes):Bytes {
		var pos = 8;
		var head = Bytes.alloc(0);
		final idat = new BytesBuffer();
		while (pos < data.length) {
			final n = (data.get(pos) << 24) | (data.get(pos + 1) << 16) | (data.get(pos + 2) << 8) | data.get(pos + 3);
			final kind = data.getString(pos + 4, 4);
			if (kind == 'IHDR')
				head = data.sub(pos + 8, n);
			if (kind == 'IDAT')
				idat.addBytes(data, pos + 8, n);
			pos += 12 + n;
		}
		final out = new BytesBuffer();
		out.add(head);
		out.add(haxe.zip.Uncompress.run(idat.getBytes()));
		return out.getBytes();
	}

	/**
		The signs' atlas: chevrons left and right (white on red), a board (white, a dark rim),
		and a disc (white, a red rim), each with see-through corners (alpha=mask).
	**/
	static function atlas():Bytes {
		final w = ATLAS[0], h = ATLAS[1];
		final px = Bytes.alloc(w * h * 4);
		px.fill(0, px.length, 0);
		function put(x:Int, y:Int, color:Array<Int>)
			for (k in 0...4)
				px.set((y * w + x) * 4 + k, color[k]);
		/** Whether (u, v), in a cell, is inside its rectangle with corners rounded by r. **/
		function rounded(cw:Int, ch:Int, r:Int, u:Int, v:Int):Bool {
			final m = 2; // a margin, so a mip's neighbors don't bleed in
			final x0 = m, y0 = m, x1 = cw - 1 - m, y1 = ch - 1 - m;
			if (u < x0 || u > x1 || v < y0 || v > y1)
				return false;
			final dx = Std.int(Math.max(Math.max(x0 + r - u, 0), u - (x1 - r)));
			final dy = Std.int(Math.max(Math.max(y0 + r - v, 0), v - (y1 - r)));
			return dx * dx + dy * dy <= r * r;
		}
		final red = [200, 30, 30, 255], white = [245, 245, 245, 255], dark = [30, 30, 30, 255];
		for (pair in [{cell: CHEVRON_L, mirrored: false}, {cell: CHEVRON_R, mirrored: true}]) {
			final cx = pair.cell[0], cy = pair.cell[1], cw = pair.cell[2], ch = pair.cell[3];
			for (v in 0...ch)
				for (u in 0...cw) {
					if (!rounded(cw, ch, 8, u, v))
						continue;
					final uu = pair.mirrored ? cw - 1 - u : u;
					var arrow = false;
					for (tip in [14, 50, 86]) { // three chevrons, each pointing to -u
						final d = (uu - tip) - 0.8 * Math.abs(v - ch / 2 + 0.5);
						if (0 <= d && d <= 12 && Math.abs(v - ch / 2 + 0.5) <= 22)
							arrow = true;
					}
					put(cx + u, cy + v, arrow ? white : red);
				}
		}
		{
			final cx = BOARD[0], cy = BOARD[1], cw = BOARD[2], ch = BOARD[3];
			for (v in 0...ch)
				for (u in 0...cw)
					if (rounded(cw, ch, 8, u, v)) {
						final rim = !rounded(cw, ch, 8, u - 4, v - 4) || !rounded(cw, ch, 8, u + 4, v + 4);
						put(cx + u, cy + v, rim ? dark : white);
					}
		}
		{
			final cx = DISC[0], cy = DISC[1], cw = DISC[2], ch = DISC[3];
			for (v in 0...ch)
				for (u in 0...cw) {
					final du = u - cw / 2 + 0.5, dv = v - ch / 2 + 0.5;
					final r2 = du * du + dv * dv;
					if (r2 <= 29 * 29)
						put(cx + u, cy + v, r2 > 23 * 23 ? red : white);
				}
		}
		return png(w, h, px);
	}

	/** The smoke's particle: white, its alpha falling from the middle to nothing at the rim. **/
	static function puff():Bytes {
		final size = 64;
		final px = Bytes.alloc(size * size * 4);
		for (y in 0...size)
			for (x in 0...size) {
				final dx = (x - size / 2 + 0.5) / (size / 2), dy = (y - size / 2 + 0.5) / (size / 2);
				final r = Math.sqrt(dx * dx + dy * dy);
				final a = Math.max(0.0, 1.0 - r);
				final o = (y * size + x) * 4;
				px.set(o, 255);
				px.set(o + 1, 255);
				px.set(o + 2, 255);
				px.set(o + 3, Py.int(a * a * (3 - 2 * a) * 255 + 0.5));
			}
		return png(size, size, px);
	}

	// ---- the sections' scenes ----

	static function num(v:Float, places = 4):String {
		var text = Py.fixed(v, places);
		while (text.endsWith('0'))
			text = text.substr(0, text.length - 1);
		if (text.endsWith('.'))
			text = text.substr(0, text.length - 1);
		return text == '-0' || text == '' ? '0' : text;
	}

	static function placement(name:String, pos:Array<Float>, rot:Float, scale:Array<Float>, shadows = true):Array<String>
		return [
			'actor',
			'  model path="kit/$name.glb"' + (shadows ? '' : ' cast_shadows=false'),
			'  transform position=${num(pos[0])},${num(pos[1])},${num(pos[2])} rotation=0,${num(rot, 6)},0 '
			+ 'scale=${num(scale[0])},${num(scale[1])},${num(scale[2])}',
			'end'
		];

	/**
		Trees around the track, clear of its barriers and the props' circles in `keepOut`: the
		same woods every time (a Park-Miller generator, exact in a double).
	**/
	static function treeSpots(keepOut:Array<Array<Float>>):Array<{x:Float, z:Float, name:String, scale:Float, yaw:Float, nearest:Int}> {
		var seed = 7.0;
		var loX = xs[0], hiX = xs[0], loZ = zs[0], hiZ = zs[0];
		for (v in xs) {
			loX = Math.min(loX, v);
			hiX = Math.max(hiX, v);
		}
		for (v in zs) {
			loZ = Math.min(loZ, v);
			hiZ = Math.max(hiZ, v);
		}
		loX -= 90;
		hiX += 90;
		loZ -= 90;
		hiZ += 90;
		final spots = [];
		var tries = 0;
		function rnd(lo:Float, hi:Float):Float {
			seed = (seed * 16807) % 2147483647;
			return lo + (hi - lo) * (seed / 2147483647);
		}
		while (spots.length < TREES && tries < 5000) {
			tries++;
			final x = rnd(loX, hiX), z = rnd(loZ, hiZ);
			final big = rnd(0, 1) < 0.5, scale = rnd(6.0, 9.0), yaw = rnd(-PI, PI);
			var best = 1e18, nearest = 0;
			for (k in 0...xs.length) {
				final d = (xs[k] - x) * (xs[k] - x) + (zs[k] - z) * (zs[k] - z);
				if (d < best) {
					best = d;
					nearest = k;
				}
			}
			if (best < TREE_CLEAR * TREE_CLEAR)
				continue;
			var kept = false;
			for (o in keepOut)
				if ((x - o[0]) * (x - o[0]) + (z - o[1]) * (z - o[1]) < o[2] * o[2])
					kept = true;
			if (kept)
				continue;
			spots.push({x: x, z: z, name: big ? 'treeLarge' : 'treeSmall', scale: scale, yaw: yaw, nearest: nearest});
		}
		return spots;
	}

	/** Each section's scene text, its new files (kit pieces, the atlas), and its first sample, in the loop's order from the grid. **/
	static function sections(placed:Array<Piece>, total:Float, chords:Array<Array<Int>>, gates:Array<Int>, corners:Array<Corner>,
			segments:Array<Seg>):Array<{text:String, files:Array<String>, first:Int}> {
		final c = xs.length;
		final span = total / SECTIONS;
		final blocks:Array<Array<{path:String, block:Array<String>}>> = [for (_ in 0...SECTIONS) []];
		final starts:Array<Null<Float>> = [for (_ in 0...SECTIONS) null];
		for (p in placed) {
			final n = Std.int(Math.min(Py.int(p.along / span), SECTIONS - 1));
			if (starts[n] == null)
				starts[n] = p.along;
			blocks[n].push({path: 'kit/${p.name}.glb', block: placement(p.name, p.pos, p.rot, p.scale, false)});
		}
		final firstSample = [for (n in 0...SECTIONS) Py.mod(Math.ceil(starts[n] / STEP - 1e-9), c)];
		function sectionOf(sample:Int):Int {
			var n = 0;
			for (k in 0...SECTIONS)
				if (sample >= firstSample[k])
					n = k;
			return n;
		}
		for (chord in chords) {
			final sign = chord[0], i = chord[1], j = chord[2];
			final p = sidePoint(i, sign * BARRIER_OFFSET, 0.0);
			final q = sidePoint(j, sign * BARRIER_OFFSET, 0.0);
			final spanM = length(q[0] - p[0], q[2] - p[2]);
			final ux = (q[0] - p[0]) / spanM, uz = (q[2] - p[2]) / spanM;
			final rot = atan2(-uz, ux); // the kit wall runs along its +x, 0.123 deep in -z
			final sz = BARRIER_THICK / 0.123;
			final w = localToWorld(p[0], p[2], rot, 0.0, -0.0615 * sz);
			blocks[sectionOf(i)].push({
				path: 'kit/barrierWall.glb',
				block: placement('barrierWall', [w[0], 0.0, w[1]], rot, [spanM, BARRIER_HEIGHT / 0.131, sz])
			});
		}
		for (s in gates) {
			final rot = wrap(hs[s] + PI); // across the road, its posts either side
			final w = localToWorld(xs[s], zs[s], rot, 0.5 * GATE_SCALE[0], 0.095 * GATE_SCALE[2]);
			blocks[sectionOf(s)].push({path: 'kit/overhead.glb', block: placement('overhead', [w[0], 0.0, w[1]], rot, GATE_SCALE)});
		}
		final things = props(corners, gates, segments);
		for (t in treeSpots(things.keepOut))
			blocks[sectionOf(t.nearest)].push({path: 'kit/${t.name}.glb', block: placement(t.name, [t.x, 0.0, t.z], t.yaw, all(t.scale))});
		// the props and signs, in the loop's order (libwgf's instancing gathers alike parts
		// whatever their order: grouped by model, the grid drew the same draws)
		final extra:Array<Array<{path:String, block:Array<String>}>> = [for (_ in 0...SECTIONS) []];
		for (t in things.out)
			extra[sectionOf(t.i)].push({path: 'kit/${t.name}.glb', block: placement(t.name, t.pos, t.yaw, t.scale)});
		for (s in signs(corners, gates))
			extra[sectionOf(s.i)].push({path: 'signs/signs.png', block: s.block});
		for (n in 0...SECTIONS)
			for (e in extra[n])
				blocks[n].push(e);

		final seen = new Map<String, Bool>();
		final out = [];
		for (n in 0...SECTIONS) {
			final files = [];
			for (b in blocks[n])
				if (!seen.exists(b.path) && !files.contains(b.path))
					files.push(b.path);
			for (f in files)
				seen[f] = true;
			final lines = ['wgf-scene 2', '# Section $n of the track: its kit pieces, props, and signs placed. Generated by tools/GenTrack.hx.'];
			for (b in blocks[n])
				for (l in b.block)
					lines.push(l);
			out.push({text: lines.join('\n') + '\n', files: files, first: firstSample[n]});
		}
		return out;
	}

	static function trackScene(gates:Array<Int>):String {
		final lines = [
			'wgf-scene 2',
			"# The track's collision and checkpoints, generated by tools/GenTrack.hx (its drawn",
			"# pieces are the sections', assets/track/section_<n>.scene, streamed in). Each surface a",
			'# static body of its own triangles at its own friction; the road and walls are for the',
			'# bodies alone (visible=false: the pieces draw the track), the ground is the field.',
			'actor track', '  model path="track/collision.glb"', 'end',
			'actor track/ground', '  model cast_shadows=false', '  body3d type=static shape=mesh friction=0.7', 'end',
			'actor track/road', '  model cast_shadows=false visible=false', '  body3d type=static shape=mesh friction=1', 'end',
			'actor track/walls', '  model cast_shadows=false visible=false', '  body3d type=static shape=mesh friction=0.3', 'end',
			'',
			'# A checkpoint: a sensor box across the track, barrier to barrier, its middle 2 m up,',
			"# meeting the car's layer.",
			'prefab checkpoint',
			'  body3d type=sensor shape=box size=${num(2 * BARRIER_OFFSET - 1)},4,1 offset=0,2,0 collision_layer=2 collision_mask=1',
			'  behavior name=Checkpoint', 'end'
		];
		for (i in 0...gates.length) {
			final s = gates[i];
			for (l in [
				'actor checkpoint_$i', '  from checkpoint', '  transform position=${num(xs[s])},0,${num(zs[s])} rotation=0,${num(hs[s], 6)},0',
				'  behavior index=$i', 'end'
			])
				lines.push(l);
		}
		return lines.join('\n') + '\n';
	}

	static function haxeData(gates:Array<Int>, secs:Array<{text:String, files:Array<String>, first:Int}>, total:Float):String {
		// 6 decimals (a micrometre, a microradian): what the game needs, and short of the last
		// digits, where a last-ulp difference anywhere upstream would show first
		function floats(values:Array<Float>):String {
			final rows = [];
			var k = 0;
			while (k < values.length) {
				rows.push([for (v in values.slice(k, k + 6)) Py.fixed(v, 6)].join(', '));
				k += 6;
			}
			return rows.join(',\n\t\t');
		}
		final files = [
			for (n in 0...secs.length)
				'[' + ['"track/section_$n.scene"'].concat([for (f in secs[n].files) '"$f"']).join(', ') + ']'
		].join(',\n\t\t');
		return '// Generated by tools/GenTrack.hx from its layout: run it again, never edit this.
package;

/** The track\'s centerline, every ${Py.fixed(STEP, 0)} m around its ${Py.fixed(total, 1)} m, its checkpoints, and its sections. **/
class TrackData {
	public static inline var WIDTH = ${Py.repr(WIDTH)};
	public static inline var STEP = ${Py.repr(STEP)};
	public static inline var CHECKPOINTS = $CHECKPOINTS;
	public static inline var BARRIER_OFFSET = ${Py.repr(BARRIER_OFFSET)};
	public static inline var SECTIONS = $SECTIONS;

	/** The sample each checkpoint\'s gate stands on, the first the start line. **/
	public static final checkpoints:Array<Int> = [${gates.join(', ')}];

	/** Each section\'s first sample, in the loop\'s order from the grid. **/
	public static final sectionStarts:Array<Int> = [${[for (s in secs) s.first].join(', ')}];

	/** Each section\'s files: its scene, then the kit pieces first placed in it. **/
	public static final sectionFiles:Array<Array<String>> = [
		$files
	];

	public static final xs:Array<Float> = [
		${floats(xs)}
	];
	public static final zs:Array<Float> = [
		${floats(zs)}
	];
	/** Yaw at each sample: the way along the track, (sin, cos) on x and z. **/
	public static final headings:Array<Float> = [
		${floats(hs)}
	];
}
';
	}

	/** Every file: its path in the game, and its bytes. **/
	static function outputs():Array<{path:String, data:Bytes}> {
		final layout = piecesAndCenterline();
		final line = centerline(layout.segments, layout.total);
		xs = line.xs;
		zs = line.zs;
		hs = line.hs;
		final c = xs.length;
		final gates = [for (i in 0...CHECKPOINTS) checkpointSample(i, c)];
		final chords = barrierRuns();
		final corners = cornerSpans(layout.segments, c);
		final secs = sections(layout.placed, layout.total, chords, gates, corners, layout.segments);
		final files = [
			{path: 'assets/track/collision.glb', data: glb(collision(chords, gates))},
			{path: 'assets/scenes/track.scene', data: Bytes.ofString(trackScene(gates))},
			{path: 'src/TrackData.hx', data: Bytes.ofString(haxeData(gates, secs, layout.total))},
			{path: 'assets/signs/signs.png', data: atlas()},
			{path: 'assets/fx/puff.png', data: puff()},
		];
		for (n in 0...secs.length)
			files.push({path: 'assets/track/section_$n.scene', data: Bytes.ofString(secs[n].text)});
		return files;
	}

	/** The game's folder: where this is run from (games/racer), or above tools/ when run from there. **/
	public static function game():String {
		final here = Sys.getCwd();
		for (dir in [here, Path.join([here, '..'])])
			if (FileSystem.exists(Path.join([dir, 'tools', 'GenTrack.hx'])))
				return FileSystem.fullPath(dir);
		throw 'run it from games/racer: haxe -cp tools --run GenTrack';
	}

	static function main() {
		final check = Sys.args().contains('--check');
		final game = game();
		final stale = [];
		for (file in outputs()) {
			final path = Path.join([game].concat(file.path.split('/')));
			if (FileSystem.exists(path)) {
				final old = File.getBytes(path);
				if (old.compare(file.data) == 0)
					continue;
				if (path.endsWith('.png') && pngPixels(old).compare(pngPixels(file.data)) == 0)
					continue; // the same image, compressed by another zlib
			}
			if (check)
				stale.push(file.path);
			else {
				FileSystem.createDirectory(Path.directory(path));
				File.saveBytes(path, file.data);
				Sys.println('gen_track: wrote ${file.path} (${file.data.length} bytes)');
			}
		}
		if (stale.length > 0) {
			Sys.println('gen_track: stale: ' + stale.join(', '));
			Sys.exit(1);
		}
		if (check)
			Sys.println('gen_track: up to date');
	}
}

/** Triangles in primitives, one a material: drawn (flat-shaded quads with normals) or solid (shared corners, no normals). **/
class Mesh {
	public final parts = new Map<String, {pos:Array<Array<Float>>, nor:Null<Array<Array<Float>>>, idx:Array<Int>}>();

	final drawn:Bool;

	public function new(drawn:Bool)
		this.drawn = drawn;

	function part(material:String) {
		if (!parts.exists(material))
			parts[material] = {pos: [], nor: drawn ? [] : null, idx: []};
		return parts[material];
	}

	/** A solid's corner, for triangles to share. **/
	public function corner(material:String, p:Array<Float>):Int {
		final pt = part(material);
		pt.pos.push(p);
		return pt.pos.length - 1;
	}

	/** A solid's triangle of three corners, counterclockwise seen from its outside. **/
	public function tri(material:String, a:Int, b:Int, c:Int):Void {
		final idx = parts[material].idx;
		idx.push(a);
		idx.push(b);
		idx.push(c);
	}

	/** A solid box, `size` (w, h, l) about `center`, turned `yaw` about y (+z along it). **/
	public function solidBox(material:String, center:Array<Float>, size:Array<Float>, yaw = 0.0):Void {
		final cx = center[0], cy = center[1], cz = center[2];
		final hw = size[0] / 2, hh = size[1] / 2, hl = size[2] / 2;
		final s = @:privateAccess GenTrack.sin(yaw), c = @:privateAccess GenTrack.cos(yaw);
		final v = [];
		for (y in [-hh, hh])
			for (z in [-hl, hl])
				for (x in [-hw, hw])
					v.push(corner(material, [cx + x * c + z * s, cy + y, cz - x * s + z * c]));
		// corners: bit 0 x, bit 1 z, bit 2 y; each face's quad counterclockwise from outside
		for (f in [[4, 6, 7, 5], [0, 1, 3, 2], [1, 5, 7, 3], [0, 2, 6, 4], [2, 3, 7, 6], [0, 4, 5, 1]]) {
			tri(material, v[f[0]], v[f[1]], v[f[2]]);
			tri(material, v[f[0]], v[f[2]], v[f[3]]);
		}
	}

	/** A drawn quad, its own four corners, each with the normal. **/
	public function quad(material:String, a:Array<Float>, b:Array<Float>, c:Array<Float>, d:Array<Float>, normal:Array<Float>):Void {
		final pt = part(material);
		final base = pt.pos.length;
		for (v in [a, b, c, d]) {
			pt.pos.push(v);
			pt.nor.push(normal);
		}
		// counterclockwise seen from the front: the order whose cross product is the normal
		final e1 = [for (k in 0...3) b[k] - a[k]];
		final e2 = [for (k in 0...3) c[k] - a[k]];
		final cross = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]];
		final dot = cross[0] * normal[0] + cross[1] * normal[1] + cross[2] * normal[2];
		final order = dot >= 0 ? [0, 1, 2, 0, 2, 3] : [0, 2, 1, 0, 3, 2];
		for (i in order)
			pt.idx.push(base + i);
	}
}
