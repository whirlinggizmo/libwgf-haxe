package wgf.macro;

#if macro
import haxe.io.Path;
import haxe.macro.Compiler;
import haxe.macro.Context;
import sys.FileSystem;
import sys.io.File;

using StringTools;
#end

/**
	Puts what an application runs with beside it, once Haxe has written it: `haxe build.web.hxml` produces
	a folder that runs as it is.

	    --macro wgf.macro.Stage.files()                assets/ copied beside the application
	    --macro wgf.macro.Stage.files("data", "page")  other folders as its assets/ and its page's

	It copies libwgf's THIRD_PARTY_NOTICES.md beside the application as
	libwgf-THIRD_PARTY_NOTICES.md: it credits the code libwgf vendors, and an application ships it.
	On the web it also copies the host (wgf-host.js and .wasm) from the build's variant
	(`wgf_lib`, which wgf.macro.Defines finds in WGF_HOME), and libwgf's JS binding (js/wgf.js). The page is the
	application's web/ folder, copied in, when it has one. Otherwise index.html is written the
	first time, the binding's page for the application, and it is the application's own after that.
	A file is copied only when it is new or changed.

	A release build for the web (no -debug) is trimmed: the host and wgf.js keep only the calls
	the application makes. Stage finds them in the application Haxe wrote (each `binding["wgf_..."]`
	left after dead code elimination) and runs libwgf's trim step,
	$WGF_HOME/tools/trim_host.py, which links the host again from libwgf's release archive
	with link-time optimization. That requires the Emscripten libwgf is built with, and Python to
	start it (emcc is Python too). Without them the build ships the full host and wgf.js, and
	says so. The trimmed files are kept in bin/wgf-trim/ (beside the application's folder), and
	linked again only when the calls or libwgf change. `-D wgf_full_host` ships the full host
	without trying.
**/
@:noCompletion
class Stage {
	#if macro
	public static function files(assets = "assets", page = "web"):Void {
		Context.onAfterGenerate(() -> {
			final out = Compiler.getOutput();
			final js = Context.defined("js");
			final dir = js ? Path.directory(out) : out;
			if (dir != "")
				FileSystem.createDirectory(dir);
			if (FileSystem.exists(assets))
				copy(assets, Path.join([dir, "assets"]));
			final home = Context.definedValue("wgf_home"), lib = Context.definedValue("wgf_lib");
			if (home == null || lib == null)
				Context.fatalError("libwgf: WGF_HOME names the libwgf a build is for", Context.currentPos());
			copy(Path.join([home, "THIRD_PARTY_NOTICES.md"]), Path.join([dir, "libwgf-THIRD_PARTY_NOTICES.md"]));
			if (!js)
				return;
			final trimmed = Context.defined("debug") || Context.defined("wgf_full_host") ? null : trim(out, home);
			final source = trimmed != null ? [for (name in ["wgf-host.js", "wgf-host.wasm", "wgf.js"]) Path.join([trimmed, name])]
				: [Path.join([lib, "wgf-host.js"]), Path.join([lib, "wgf-host.wasm"]), Path.join([home, "js", "wgf.js"])];
			for (from in source) {
				if (!FileSystem.exists(from))
					Context.fatalError('libwgf: no $from: is WGF_HOME a staged libwgf with this web variant?', Context.currentPos());
				copy(from, Path.join([dir, Path.withoutDirectory(from)]));
			}
			// the application's own page and what goes with it (web/), when it has one
			if (FileSystem.exists(page) && FileSystem.isDirectory(page))
				copy(page, dir);
			final index = Path.join([dir, "index.html"]);
			if (!FileSystem.exists(index)) {
				final program = Path.withoutExtension(Path.withoutDirectory(out));
				File.saveContent(index, File.getContent(Context.resolvePath("wgf/macro/page.html")).split("@WGF_PROGRAM@").join(program));
			}
		});
	}

	/**
		The release host and wgf.js trimmed to the application's calls: the folder they are in, or
		null (said as a warning) when the trim step can't run here.
	**/
	static function trim(program:String, home:String):Null<String> {
		final calls = new Map<String, Bool>();
		final found = ~/binding\["(wgf_[A-Za-z0-9_]+)"\]/g;
		found.map(File.getContent(program), r -> {
			calls[r.matched(1)] = true;
			return "";
		});
		final names = [for (name in calls.keys()) name];
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		final work = Path.join([Path.directory(Path.directory(Path.normalize(FileSystem.absolutePath(program)))), "wgf-trim"]);
		FileSystem.createDirectory(work);
		final list = haxe.Json.stringify({exports: names, constants: []});
		// linked again only when the calls or libwgf change
		final archive = FileSystem.stat(Path.join([home, "lib", "wasm32", "release", "libwgf.a"]));
		final stamp = list + "\n" + home + " " + archive.size + " " + archive.mtime.getTime() + "\n";
		final stampPath = Path.join([work, "stamp"]);
		final made = [for (name in ["wgf-host.js", "wgf-host.wasm", "wgf.js"]) FileSystem.exists(Path.join([work, name]))].indexOf(false) < 0;
		if (made && FileSystem.exists(stampPath) && File.getContent(stampPath) == stamp)
			return work;
		final callsPath = Path.join([work, "calls.json"]);
		File.saveContent(callsPath, list);
		if (FileSystem.exists(stampPath))
			FileSystem.deleteFile(stampPath);
		final named = Sys.getEnv("PYTHON");
		final python = named != null && named != "" ? named : Sys.systemName() == "Windows" ? "python" : "python3";
		final tool = Path.join([home, "tools", "trim_host.py"]);
		var code = -1, output = "";
		try {
			final p = new sys.io.Process(python, [tool, "--exports", callsPath, "--out", work, "--variant", "release"]);
			output = p.stdout.readAll().toString() + p.stderr.readAll().toString();
			code = p.exitCode();
			p.close();
		} catch (e:Dynamic) {
			Context.warning('libwgf: the full host shipped, not trimmed: no Python ($python) to run $tool', Context.currentPos());
			return null;
		}
		switch code {
			case 0:
				File.saveContent(stampPath, stamp);
				final lines = output.trim().split("\n");
				Sys.println(lines[lines.length - 1]);
				return work;
			case 3:
				Context.warning('libwgf: the full host shipped, not trimmed: ${output.trim()}', Context.currentPos());
				return null;
			case _:
				Context.fatalError('libwgf: the trim step failed ($tool, exit $code): ${output.trim()}', Context.currentPos());
				return null;
		}
	}

	static function copy(from:String, to:String):Void {
		if (FileSystem.isDirectory(from)) {
			FileSystem.createDirectory(to);
			for (name in FileSystem.readDirectory(from))
				copy(Path.join([from, name]), Path.join([to, name]));
			return;
		}
		if (FileSystem.exists(to)) {
			final a = FileSystem.stat(from), b = FileSystem.stat(to);
			if (a.size == b.size && a.mtime.getTime() <= b.mtime.getTime())
				return;
		}
		File.copy(from, to);
	}
	#end
}
