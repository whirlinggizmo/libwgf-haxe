package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;
import tools.Api.ToolError;

/** What the tools share. **/
class Tool {
	/** The folder the user ran the tool from: haxelib runs it from the library's own, and says. **/
	public static var userDir:String = Sys.getCwd();

	/** `path`, as the user gave it, made absolute against their folder. **/
	public static function userPath(path:String):String
		return Path.removeTrailingSlashes(Path.normalize(Path.isAbsolute(path) ? path : Path.join([userDir, path])));

	/** `work`'s exit code; a ToolError printed as it is (to stderr), and 1. **/
	public static function guard(work:() -> Int):Int {
		try {
			return work();
		} catch (e:ToolError) {
			Sys.stderr().writeString(e.message + '\n');
			return 1;
		}
	}

	/**
		Run `command` with `args` in `cwd` (default: here); its exit code and its output,
		stdout then stderr. A command that can't start returns code -1 and why.
	**/
	public static function run(command:String, args:Array<String>, ?cwd:String):{code:Int, output:String} {
		final here = Sys.getCwd();
		if (cwd != null)
			Sys.setCwd(cwd);
		try {
			final p = new Process(command, args);
			// stderr drained beside stdout, so neither pipe fills while the other is read
			final err = new sys.thread.Deque<String>();
			sys.thread.Thread.create(() -> err.add(p.stderr.readAll().toString()));
			final out = p.stdout.readAll().toString();
			final code = p.exitCode();
			final errors = err.pop(true);
			p.close();
			Sys.setCwd(here);
			return {code: code, output: out + errors};
		} catch (e) {
			Sys.setCwd(here);
			return {code: -1, output: '$command: ${e.message}'};
		}
	}

	/** Copy the tree at `from` to `to`, a file only when it is new or changed in size or time. **/
	public static function copyTree(from:String, to:String):Void {
		if (!FileSystem.isDirectory(from)) {
			if (!FileSystem.exists(to) || FileSystem.stat(to).size != FileSystem.stat(from).size
				|| FileSystem.stat(to).mtime.getTime() < FileSystem.stat(from).mtime.getTime())
				File.copy(from, to);
			return;
		}
		FileSystem.createDirectory(to);
		for (name in FileSystem.readDirectory(from))
			copyTree(Path.join([from, name]), Path.join([to, name]));
	}

	/** Remove the tree at `path`, if there is one. **/
	public static function removeTree(path:String):Void {
		if (!FileSystem.exists(path))
			return;
		if (!FileSystem.isDirectory(path)) {
			FileSystem.deleteFile(path);
			return;
		}
		for (name in FileSystem.readDirectory(path))
			removeTree(Path.join([path, name]));
		FileSystem.deleteDirectory(path);
	}
}
