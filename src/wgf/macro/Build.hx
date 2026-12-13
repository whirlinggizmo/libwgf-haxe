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

	    --macro wgf.macro.Build.assemble()                assets/ copied beside the application
	    --macro wgf.macro.Build.assemble("data", "page")  other folders as its assets/ and its page's

	It copies libwgf's THIRD_PARTY_NOTICES.md beside the application as
	libwgf-THIRD_PARTY_NOTICES.md: it credits the code libwgf vendors, and an application ships it.
	On the web it also copies the host (wgf-host.js and .wasm) from the build's variant
	(`wgf_lib`, which wgf.macro.Defines finds in WGF_HOME), and libwgf's JS binding (js/wgf.js). The page is the
	application's web/ folder, copied in, when it has one. Otherwise index.html is written the
	first time, the binding's page for the application, and it is the application's own after that.
	A file is copied only when it is new or changed.

	A release build for the web (no -debug) is trimmed: the host keeps only the calls the
	application makes. They are found in the application Haxe wrote (each call left after
	dead code elimination), and libwgf's trim step is run,
	$WGF_HOME/tools/trim_host.py, which links the host again from libwgf's release archive
	with link-time optimization. That requires the Emscripten libwgf is built with, and Python to
	start it (emcc is Python too). Without them the build ships the full host and wgf.js, and
	says so. The trimmed files are kept in bin/wgf-trim/ (beside the application's folder), and
	linked again only when the calls or libwgf change. `-D wgf_full_host` ships the full host
	without trying.

	A release build for the web is also one module (`wgf_bundle`, which wgf.macro.Defines sets):
	libwgf's whole wgf.js and the application's JS, each call a plain call from one into the
	other. They are put together, and the module is minified with Emscripten's terser, which
	drops every call the application doesn't make, so the application's file holds the only
	JS binding it needs. Beside it, wgf.js is a stand-in: a page calls its attach(host) before
	loading the application, as it would call wgf.js's, and the stand-in hands the host on to
	the module. Without Emscripten, the module ships whole and unminified, and the build says
	so. `-D wgf_no_bundle` ships the two files apart, as a debug build does.
**/
@:noCompletion
class Build {
	#if macro
	/**
		MsQuic beside a desktop executable in `dir` that makes a WebTransport session (one that
		names libmsquic.so or msquic.dll), as libwgf's wgf_msquic.cmake ships it: the one staged
		in the variant's folder `lib`, where libwgf looks first. An executable that doesn't make a
		session is left without it, and one that no longer does has the copy removed.
	**/
	static function msquic(dir:String, lib:String):Void {
		final main = haxe.macro.Compiler.getConfiguration().mainClass;
		if (main == null)
			return;
		final exe = Path.join([dir, main.name + (Context.defined("debug") ? "-debug" : "") + (Sys.systemName() == "Windows" ? ".exe" : "")]);
		if (!FileSystem.exists(exe))
			return;
		final name = Sys.systemName() == "Windows" ? "msquic.dll" : "libmsquic.so";
		final staged = Path.join([lib, name]), beside = Path.join([dir, name]);
		final bytes = File.getBytes(exe);
		if (!Lambda.exists(["libmsquic.so", "msquic.dll"], n -> Android.contains(bytes, haxe.io.Bytes.ofString(n)))) {
			if (FileSystem.exists(beside))
				FileSystem.deleteFile(beside);
		} else if (FileSystem.exists(staged)) {
			if (!FileSystem.exists(beside) || File.getBytes(beside).compare(File.getBytes(staged)) != 0)
				File.copy(staged, beside);
		} else
			Sys.println('libwgf: $exe makes a WebTransport session, but the staged variant doesn\'t have MsQuic ($staged), '
				+ 'so a session is CLOSED where the system doesn\'t have it');
	}

	/** Assembles the application's folder once Haxe has written it; `assets` and `page` name its assets' folder and its page's. **/
	public static function assemble(assets = "assets", page = "web"):Void {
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
			if (Context.defined("android"))
				Android.pack(dir, assets);
			else if (!js)
				msquic(dir, lib);
			if (!js)
				return;
			final bundled = Context.defined("wgf_bundle");
			final trimmed = Context.defined("debug") || Context.defined("wgf_full_host") ? null : trim(out, home);
			final source = trimmed != null ? [for (name in ["wgf-host.js", "wgf-host.wasm", "wgf.js"]) Path.join([trimmed, name])]
				: [Path.join([lib, "wgf-host.js"]), Path.join([lib, "wgf-host.wasm"]), Path.join([home, "js", "wgf.js"])];
			if (bundled) {
				source.pop(); // wgf.js is inside the application's module
				bundle(out, home);
				File.saveContent(Path.join([dir, "wgf.js"]), STAND_IN);
			}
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
		// a call through the binding (binding["wgf_..."]), or a plain one in a module with wgf.js
		final found = ~/(?:binding\["|\/\*wgf:call\*\/)(wgf_[A-Za-z0-9_]+)/g;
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

	/** wgf.js beside a release application, whose module holds libwgf's wgf.js itself. **/
	static final STAND_IN = "// libwgf's JS binding is inside the application's own module (a release build, made\n"
		+ "// by libwgf-haxe's wgf.macro.Build). A page calls attach(host) on this before it loads\n"
		+ "// the application, as it would on wgf.js, and this hands the host on to the module.\n"
		+ "export function attach(host) { globalThis.wgfHost = host; }\n"
		+ "export function isAttached() { return globalThis.wgfHost !== undefined; }\n";

	/**
		The application's JS (`program`) made one module with libwgf's wgf.js, which attaches the
		host the page handed the stand-in, then minified: what isn't called is dropped.
	**/
	static function bundle(program:String, home:String):Void {
		final binding = ~/^export /gm.replace(File.getContent(Path.join([home, "js", "wgf.js"])), "");
		final glue = "\n// the host the page handed wgf.js's stand-in (wgf.macro.Build)\nattach(globalThis.wgfHost);\n";
		File.saveContent(program, binding + glue + File.getContent(program));
		final tools = emscripten();
		if (tools == null) {
			Context.warning('libwgf: the application shipped as one module, not minified: no Emscripten here for its terser', Context.currentPos());
			return;
		}
		var code = -1, output = "";
		try {
			final p = new sys.io.Process(tools.node, [tools.terser, program, "--module", "--compress", "passes=2", "--mangle", "-o", program]);
			output = p.stdout.readAll().toString() + p.stderr.readAll().toString();
			code = p.exitCode();
			p.close();
		} catch (e:Dynamic) {
			output = Std.string(e);
		}
		if (code != 0)
			Context.fatalError('libwgf: minifying the application failed (${tools.terser}): ${output.trim()}', Context.currentPos());
	}

	/** Emscripten's node and terser: from $EMSDK, else beside the emcc on PATH; null without one. **/
	static function emscripten():Null<{node:String, terser:String}> {
		final windows = Sys.systemName() == "Windows";
		var emscripten:Null<String> = null, node:Null<String> = null;
		final sdk = Sys.getEnv("EMSDK");
		if (sdk != null && sdk != "" && FileSystem.exists(Path.join([sdk, "upstream", "emscripten"]))) {
			emscripten = Path.join([sdk, "upstream", "emscripten"]);
			final nodes = Path.join([sdk, "node"]);
			if (FileSystem.exists(nodes))
				for (version in FileSystem.readDirectory(nodes)) {
					final candidate = Path.join([nodes, version, "bin", windows ? "node.exe" : "node"]);
					if (FileSystem.exists(candidate))
						node = candidate;
				}
		} else {
			final path = Sys.getEnv("PATH");
			final names = windows ? ["emcc.bat", "emcc.py"] : ["emcc"];
			if (path != null)
				for (dir in path.split(windows ? ";" : ":"))
					for (name in names) {
						final candidate = Path.join([dir, name]);
						if (emscripten == null && dir != "" && FileSystem.exists(candidate))
							emscripten = Path.directory(FileSystem.fullPath(candidate));
					}
		}
		if (emscripten == null)
			return null;
		final terser = Path.join([emscripten, "node_modules", "terser", "bin", "terser"]);
		if (!FileSystem.exists(terser))
			return null;
		return {node: node != null ? node : "node", terser: terser};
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
