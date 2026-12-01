import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
	Pack the game's shaders: each shaders/NAME.glsl into assets/shaders/NAME.wgfshader, with
	libwgf's wgf-pack-shader (wgf_shader.h; libwgf's BUILDING.md, "Shaders"), which compiles it
	against libwgf's wgf.glsl for every backend. The packed files are committed, as the assets
	the game's other tools write are: building never runs this. From the game's folder:

	    haxe -cp tools --run PackShaders            pack them all again
	    haxe -cp tools --run PackShaders --check    fail if a packed file is stale

	wgf-pack-shader is a program in libwgf's staged tree, $WGF_HOME/bin/<os>-<cpu>/, with
	sokol-shdc beside it. The same source packs to the same bytes on every system.
**/
class PackShaders {
	/** $WGF_HOME/bin/<os>-<cpu>/wgf-pack-shader for this system. **/
	static function packTool():String {
		final home = Sys.getEnv('WGF_HOME');
		if (home == null || home == '')
			fail('pack_shaders: WGF_HOME names the libwgf whose wgf-pack-shader packs them (an unpacked release, or a checkout\'s dist/)');
		final os = switch Sys.systemName() {
			case 'Windows': 'windows';
			case 'Mac': 'macos';
			case _: 'linux';
		}
		final exe = os == 'windows' ? 'wgf-pack-shader.exe' : 'wgf-pack-shader';
		final bin = Path.join([home, 'bin']);
		if (FileSystem.exists(bin))
			for (dir in FileSystem.readDirectory(bin))
				if (dir.startsWith('$os-') && FileSystem.exists(Path.join([bin, dir, exe])))
					return Path.join([bin, dir, exe]);
		fail('pack_shaders: no $exe in $bin/$os-<cpu>/. From a libwgf checkout, staging a native variant puts it there.');
		return null;
	}

	static function fail(why:String):Void {
		Sys.println(why);
		Sys.exit(1);
	}

	static function main() {
		final check = Sys.args().contains('--check');
		final tool = packTool();
		final game = Sys.getCwd();
		final sources = Path.join([game, 'shaders']);
		final out = Path.join([game, 'assets', 'shaders']);
		if (!FileSystem.exists(sources)) {
			Sys.println('pack_shaders: no shaders/ here: run it from the game\'s folder');
			Sys.exit(1);
		}
		final names = [for (f in FileSystem.readDirectory(sources)) if (f.endsWith('.glsl')) f.substr(0, f.length - 5)];
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		FileSystem.createDirectory(out);
		final scratch = Path.join([game, 'bin', 'pack_shaders']);
		FileSystem.createDirectory(scratch);
		final stale = [];
		for (name in names) {
			final target = Path.join([check ? scratch : out, '$name.wgfshader']);
			final p = new sys.io.Process(tool, [Path.join([sources, '$name.glsl']), '-o', target]);
			final output = p.stdout.readAll().toString() + p.stderr.readAll().toString();
			final code = p.exitCode();
			p.close();
			if (code != 0) {
				Sys.println(output);
				Sys.exit(1);
			}
			if (check) {
				final kept = Path.join([out, '$name.wgfshader']);
				if (!FileSystem.exists(kept) || File.getBytes(kept).compare(File.getBytes(target)) != 0)
					stale.push(name);
				FileSystem.deleteFile(target);
			} else
				Sys.println(output.trim());
		}
		if (stale.length > 0) {
			Sys.println('pack_shaders: stale: ${stale.join(', ')} (run PackShaders without --check)');
			Sys.exit(1);
		}
		if (check)
			Sys.println('pack_shaders: ${names.length} shader(s) up to date');
	}
}
