package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api.ToolError;

using StringTools;

/**
	A new Haxe project on libwgf, from template/:

	    haxelib run libwgf init <dir> [--name NAME]

	It writes AGENTS.md (which points an agent at the binding's index, llms.txt), common.hxml (what every build shares), build.web.hxml (the web: bin/web/, a folder
	any static server serves), build.native.hxml (the desktop: bin/native/), build.android.hxml
	(Android: an APK in bin/android/), src/Main.hx,
	assets/, and an autopilot file. Each build file includes common.hxml, which adds the
	binding with -lib libwgf. The files don't name a libwgf: a build uses the one WGF_HOME names.
**/
class Init {
	public static function run(args:Array<String>):Int {
		var dir:Null<String> = null, name:Null<String> = null;
		var i = 0;
		while (i < args.length) {
			switch args[i] {
				case '--name':
					name = args[++i];
					if (name == null)
						throw new ToolError('init: --name requires a value');
				case '-h' | '--help':
					Sys.println('haxelib run libwgf init <dir> [--name NAME]');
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
		write(Path.join([Gen.root(), 'template']), dest, ['@NAME@' => name]);
		Sys.println('init: $name made in $dest. In it, `haxe build.web.hxml` builds it for the web (bin/web/), '
			+ '`haxe build.native.hxml` for the desktop (bin/native/), `haxe build.android.hxml` for Android '
			+ '(bin/android/); its README says more.');
		final home = Sys.getEnv('WGF_HOME');
		if (home == null || home == '')
			Sys.println('init: set WGF_HOME before building: an unpacked release of libwgf, or a libwgf checkout\'s dist/');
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
