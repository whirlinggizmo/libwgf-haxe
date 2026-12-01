package wgf.macro;

#if macro
import haxe.io.Path;
import haxe.macro.Compiler;
import haxe.macro.Context;
import sys.FileSystem;
import sys.io.File;
#end

/**
	Puts what a program runs with beside it, once Haxe has written it: `haxe build.web.hxml` gives
	a folder that runs as it is.

	    --macro wgf.macro.Stage.files()                assets/ copied beside the program
	    --macro wgf.macro.Stage.files("data", "page")  other folders as its assets/ and its page's

	It copies libwgf's THIRD_PARTY_NOTICES.md beside the program as
	libwgf-THIRD_PARTY_NOTICES.md: it credits the code libwgf vendors, and a program ships it.
	On the web it also copies the host (wgf-host.js and .wasm) from the build's variant
	(`wgf_lib`, which wgf.macro.Defines finds in WGF_HOME), and libwgf's JS binding (js/wgf.js). The page is the
	program's web/ folder, copied in, when it has one. Otherwise index.html is written the
	first time, the binding's page for the program, and it is the program's own after that.
	A file is copied only when it is new or changed.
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
			for (from in [Path.join([lib, "wgf-host.js"]), Path.join([lib, "wgf-host.wasm"]), Path.join([home, "js", "wgf.js"])]) {
				if (!FileSystem.exists(from))
					Context.fatalError('libwgf: no $from: is WGF_HOME a staged libwgf with this web variant?', Context.currentPos());
				copy(from, Path.join([dir, Path.withoutDirectory(from)]));
			}
			// the program's own page and what goes with it (web/), when it has one
			if (FileSystem.exists(page) && FileSystem.isDirectory(page))
				copy(page, dir);
			final index = Path.join([dir, "index.html"]);
			if (!FileSystem.exists(index)) {
				final program = Path.withoutExtension(Path.withoutDirectory(out));
				File.saveContent(index, File.getContent(Context.resolvePath("wgf/macro/page.html")).split("@WGF_PROGRAM@").join(program));
			}
		});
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
