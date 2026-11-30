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

	On the web it also copies the staged host (wgf-host.js and .wasm) and libwgf's JS binding
	(wgf.js) from the variant `-D wgf_out` names (its share/wgf/web/). The page is the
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
			if (!js)
				return;
			final wgf = Context.definedValue("wgf_out");
			if (wgf == null)
				Context.fatalError("libwgf: -D wgf_out=<a staged libwgf web variant> names the host a web build runs on", Context.currentPos());
			final web = Path.join([wgf, "share", "wgf", "web"]);
			for (name in ["wgf-host.js", "wgf-host.wasm", "wgf.js"]) {
				final from = Path.join([web, name]);
				if (!FileSystem.exists(from))
					Context.fatalError('libwgf: $wgf has no share/wgf/web/$name: is it a staged web variant?', Context.currentPos());
				copy(from, Path.join([dir, name]));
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
