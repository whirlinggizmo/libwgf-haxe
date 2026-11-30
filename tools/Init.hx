package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api.ToolError;

using StringTools;

/**
	A new Haxe project on libwgf, from template/:

	    haxelib run libwgf init <dir> --wgf-home <libwgf>/out [--name NAME]
	    haxelib run libwgf init <dir> --native <variant> --web <variant> [--name NAME]

	It writes common.hxml (what every build shares), build.web.hxml (the web: bin/web/, a folder
	any static server serves), build.native.hxml (the desktop: bin/native/), src/Main.hx,
	assets/, and an autopilot file. Each build file includes common.hxml, which takes the
	binding with -lib libwgf. --wgf-home is a libwgf's out/, where its variants are staged:
	the project builds against <platform>/debug and wasm32/debug in it (WGF_HOME from the
	environment when it isn't given); --native and --web name the variants instead. Each is
	a -D wgf_out line in a build file, the project's to change.
**/
class Init {
	static function nativePlatform():String {
		return switch Sys.systemName() {
			case 'Windows': 'windows-x64-mingw';
			case 'Mac': 'macos-arm64';
			case _: 'linux-x64';
		}
	}

	static function slashes(path:String):String
		return path.split('\\').join('/');

	public static function run(args:Array<String>):Int {
		var dir:Null<String> = null, name:Null<String> = null;
		var home = Sys.getEnv('WGF_HOME');
		var native:Null<String> = null, web:Null<String> = null;
		var i = 0;
		function value(flag:String):String {
			final v = args[++i];
			if (v == null)
				throw new ToolError('init: $flag needs a value');
			return v;
		}
		while (i < args.length) {
			switch args[i] {
				case '--name': name = value('--name');
				case '--wgf-home': home = value('--wgf-home');
				case '--native': native = value('--native');
				case '--web': web = value('--web');
				case '-h' | '--help':
					Sys.println('haxelib run libwgf init <dir> (--wgf-home <libwgf>/out | --native <variant> --web <variant>) [--name NAME]');
					return 0;
				case flag if (flag.startsWith('-')): throw new ToolError('init: what is $flag? (--help)');
				case path if (dir == null): dir = path;
				case other: throw new ToolError('init: one directory, not $dir and $other');
			}
			i++;
		}
		if (dir == null)
			throw new ToolError('init: name the new project\'s directory (--help)');
		final dest = Tool.userPath(dir);
		name = name != null ? name : Path.withoutDirectory(dest);
		if (!~/^[A-Za-z][A-Za-z0-9_-]*$/.match(name))
			throw new ToolError('init: "$name" isn\'t a name of letters, digits, - and _, starting with a letter (--name)');
		if (FileSystem.exists(dest) && FileSystem.readDirectory(dest).length > 0)
			throw new ToolError('init: $dest isn\'t empty: a project starts in a new directory');
		if (home != null) {
			home = Tool.userPath(home);
			if (native == null)
				native = Path.join([home, nativePlatform(), 'debug']);
			if (web == null)
				web = Path.join([home, 'wasm32', 'debug']);
		}
		if (native == null || web == null)
			throw new ToolError('init: name the staged libwgf: --wgf-home <libwgf>/out (or WGF_HOME), or --native and --web');
		native = Tool.userPath(native);
		web = Tool.userPath(web);
		for (variant in [native, web])
			if (!FileSystem.exists(Api.staged(variant)))
				throw new ToolError('init: $variant has no share/wgf/libwgf-api.json: is it a staged libwgf variant?');
		final values = ['@NAME@' => name, '@WGF_NATIVE@' => slashes(native), '@WGF_WEB@' => slashes(web)];
		write(Path.join([Gen.root(), 'template']), dest, values);
		Sys.println('init: $name made in $dest. In it, `haxe build.web.hxml` builds it for the web (bin/web/), '
			+ '`haxe build.native.hxml` for the desktop (bin/native/); its README says more.');
		return 0;
	}

	static function write(from:String, to:String, values:Map<String, String>):Void {
		FileSystem.createDirectory(to);
		for (entry in FileSystem.readDirectory(from)) {
			final source = Path.join([from, entry]), target = Path.join([to, entry]);
			if (FileSystem.isDirectory(source)) {
				write(source, target, values);
				continue;
			}
			final bytes = File.getBytes(source);
			final text = bytes.toString();
			if (haxe.io.Bytes.ofString(text).compare(bytes) != 0 || text.indexOf('\x00') >= 0) {
				File.saveBytes(target, bytes); // not text: copied as it is
				continue;
			}
			var out = text;
			for (k => v in values)
				out = out.split(k).join(v);
			File.saveContent(target, out);
		}
	}
}
