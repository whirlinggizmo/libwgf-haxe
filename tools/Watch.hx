package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api.ToolError;
import tools.Dumps;

using StringTools;

/**
	A project's run watched: its values over frames, from what an autopilot's dumps logged.

	    haxelib run libwgf watch [RUN] SELECTOR KEY... [--until COND] [--rows N]
	    haxelib run libwgf inspect [RUN] SELECTOR [--frame N] [--limit N]

	where RUN is the run read, by default one made here:

	    [--web] [--base FILE] [--from F] [--frames N] [--every K] [--no-build] [-- OPTION...]
	    --log FILE            a run's log already saved (bin/watch.log is the last run's)

	The project in the folder it is run from is built for a headless run, natively
	(`haxe build.native.hxml -debug -D wgf_headless -D wgf_autopilot`) or with --web for the web,
	run under node (`haxe build.web.hxml -debug -D wgf_headless`), and flown by an autopilot that
	flies --base meanwhile (its own end, dumps, and screenshots left out) and dumps the world
	after each frame watched: N frames from F (default 120 from 0), one of every K.
	`inspect` dumps the single frame --frame (default 0). Natively, what follows `--` is passed to
	the application (`-- --script=1`). The autopilot is written as
	bin/watch.autopilot and the run's log as bin/watch.log, which --log reads again.

	`watch` sums up each KEY over the frames dumped: first, last, min, max, mean, when it changed,
	a table of --rows frames (default 10; 0 for none), and with --until the first frame a
	condition holds ("<key> <op> <value>", op one of == != < <= > >=) and that actor's values.
	`inspect` shows the actors SELECTOR matches at a frame dumped (at most --limit, default 20).

	A selector is an actor's path (world/ship), a pattern (world/goblin*), @<behavior>, or *. A
	key is a component's field (transform.position.x, motion.velocity, shape2d.polygon.3), count,
	up, up.x, up.y, up.z, tilt (degrees from upright), speed (units a second), or,
	with --web, js:<expression>: JavaScript evaluated at each frame dumped, on the global object
	(the template's Main puts itself there as wgfInspect, so js:wgfInspect.frames reads Main.frames;
	an inline field doesn't exist in the JavaScript).

	Exits 0 when it read what it states; 1 when nothing matched, a condition never held, or the
	run didn't dump.
**/
class Watch {
	public static function run(args:Array<String>, inspect:Bool):Int {
		final name = inspect ? 'inspect' : 'watch';
		var web = false, build = true;
		var base:Null<String> = null, log:Null<String> = null, untilText:Null<String> = null;
		var start = 0, count = 120, every = 1, rows = 10, frame:Null<Int> = null, limit = 20;
		final rest = [];
		var passed:Array<String> = [];
		var i = 0;
		function value():String {
			final v = args[++i];
			if (v == null)
				throw new ToolError('$name: ${args[i - 1]} requires a value');
			return v;
		}
		function int(min:Int):Int {
			final flag = args[i];
			final v = Std.parseInt(value());
			if (v == null || v < min || !~/^-?[0-9]+$/.match(args[i]))
				throw new ToolError('$name: $flag is a whole number, at least $min');
			return v;
		}
		while (i < args.length) {
			switch args[i] {
				case '--':
					passed = args.slice(i + 1); // the application's own options, natively
					break;
				case '-h' | '--help':
					Sys.println(usage(inspect));
					return 0;
				case '--web': web = true;
				case '--native': web = false;
				case '--no-build': build = false;
				case '--base': base = Tool.userPath(value());
				case '--log': log = Tool.userPath(value());
				case '--from': start = int(0);
				case '--frames' if (!inspect): count = int(1);
				case '--every' if (!inspect): every = int(1);
				case '--until' if (!inspect): untilText = value();
				case '--rows' if (!inspect): rows = int(0);
				case '--frame' if (inspect): frame = int(0);
				case '--limit' if (inspect): limit = int(1);
				case flag if (flag.startsWith('--')): throw new ToolError('$name: what is $flag? (--help)');
				case word: rest.push(word);
			}
			i++;
		}
		if (rest.length < (inspect ? 1 : 2))
			throw new ToolError(inspect ? 'inspect: name a selector (--help)' : 'watch: name a selector and at least one key (--help)');
		if (inspect && rest.length > 1)
			throw new ToolError('inspect: one selector, not ${rest.join(' ')}');
		final selector = rest[0], keys = rest.slice(1);
		if (untilText != null)
			Dumps.condition(untilText); // refused before a build, when it can't be read
		final expressions = Dumps.expressions(keys, [untilText]);

		var output:String;
		if (log != null) {
			if (!FileSystem.exists(log))
				throw new ToolError('$name: no $log');
			output = File.getContent(log);
		} else {
			if (expressions.length > 0 && !web)
				throw new ToolError('$name: a js: key is JavaScript, evaluated in a run on the web: --web');
			if (base != null && !FileSystem.exists(base))
				throw new ToolError('$name: no $base');
			final frames = inspect ? [frame == null ? start : frame] : [for (f in 0...count) if (f % every == 0) start + f];
			if (web && passed.length > 0)
				throw new ToolError('$name: options after -- are passed to a native run alone');
			output = flight(web, build, base == null ? null : File.getContent(base), frames, expressions, passed);
		}

		final found = Dumps.worlds(output);
		final fs = Dumps.frames(found);
		if (fs.length == 0) {
			if (log == null) { // the run's own end, which says why
				final lines = output.trim().split('\n');
				Sys.println(lines.slice(Std.int(Math.max(0, lines.length - 20))).join('\n'));
			}
			throw new ToolError('$name: no dump in the run\'s log (it wasn\'t flown by a watch\'s autopilot, '
				+ 'or ended before its first dump frame)');
		}
		final verdict = Dumps.verdict(output);
		if (verdict != null && !verdict.startsWith('PASS'))
			Sys.println('the run: $verdict');
		if (inspect) {
			final at = frame == null ? fs[0] : frame;
			if (!found.exists(at))
				throw new ToolError('inspect: frame $at wasn\'t dumped (dumped: ${fs[0]} to ${fs[fs.length - 1]})');
			Sys.println(Dumps.inspectReport(found, selector, at, limit).join('\n'));
			return 0;
		}
		final report = Dumps.watchReport(found, selector, keys, rows, untilText, fs.length > 1 ? fs[1] - fs[0] : 1);
		Sys.println(report.lines.join('\n'));
		return report.code;
	}

	static function usage(inspect:Bool):String {
		final runs = '[--web] [--base FILE] [--from F] [--no-build] [-- OPTION...] | --log FILE';
		return inspect ? 'haxelib run libwgf inspect [$runs] SELECTOR [--frame N] [--limit N]'
			: 'haxelib run libwgf watch [$runs] [--frames N] [--every K] SELECTOR KEY... [--until "KEY OP VALUE"] [--rows N]\n'
			+ 'Keys: <component>.<field>[.x|.y|.z|.w|.<n>], count, up[.x|.y|.z], tilt, speed, js:<expression> (--web).\n'
			+ 'The doc comment of the binding\'s tools/Watch.hx says more.';
	}

	/** Returns the log of the project here, built and flown by an autopilot dumping at `frames`. **/
	static function flight(web:Bool, build:Bool, base:Null<String>, frames:Array<Int>, expressions:Array<String>, passed:Array<String>):String {
		final dir = Tool.userDir;
		final hxml = Path.join([dir, web ? 'build.web.hxml' : 'build.native.hxml']);
		if (!FileSystem.exists(hxml))
			throw new ToolError('watch: no $hxml: a project\'s folder is where it is run from');
		final bin = Path.join([dir, 'bin']);
		FileSystem.createDirectory(bin);
		final autopilot = Path.join([bin, 'watch.autopilot']);
		File.saveContent(autopilot, Dumps.autopilot(base, frames));
		if (build) {
			final args = [Path.withoutDirectory(hxml), '-debug', '-D', 'wgf_headless'].concat(web ? [] : ['-D', 'wgf_autopilot']);
			Sys.println('watch: haxe ${args.join(' ')}');
			final built = Tool.run('haxe', args, dir);
			if (built.code != 0) {
				Sys.println(built.output.trim());
				throw new ToolError('watch: the build failed');
			}
		}
		final log = Path.join([bin, 'watch.log']);
		Sys.putEnv('LIBWGF_AUTOPILOT', autopilot);
		Sys.putEnv('WGF_WATCH_JS', expressions.length > 0 ? haxe.Json.stringify(expressions) : '');
		if (web) {
			final program = Path.join([dir, option(hxml, '--js', 'bin/web/Main.js')]);
			final out = Path.directory(program);
			final args = [Path.join([Gen.root(), 'tools', 'node.mjs']), Path.join([out, 'wgf-host.js']), Path.join([out, 'wgf.js']), program];
			if (FileSystem.exists(Path.join([dir, 'assets'])))
				args.push(Path.join([dir, 'assets']) + '=/assets');
			for (path in args.slice(1, 4))
				if (!FileSystem.exists(path))
					throw new ToolError('watch: no $path: built with `haxe build.web.hxml -debug -D wgf_headless`?');
			logged('node', args, dir, log);
		} else {
			final main = option(hxml, '--main', 'Main').split('.').pop();
			final exe = Path.join([dir, option(hxml, '--cpp', 'bin/native'), main + '-debug' + (Sys.systemName() == 'Windows' ? '.exe' : '')]);
			if (!FileSystem.exists(exe))
				throw new ToolError('watch: no $exe: built with `haxe build.native.hxml -debug -D wgf_headless -D wgf_autopilot`?');
			logged(exe, passed, dir, log);
		}
		Sys.putEnv('LIBWGF_AUTOPILOT', '');
		Sys.putEnv('WGF_WATCH_JS', '');
		Sys.println('watch: the run\'s log is ${Path.join(['bin', 'watch.log'])} (--log reads it again)');
		return File.getContent(log);
	}

	/**
		Runs `command` in `dir` with its output, both streams, written to the file `log`. The system's shell redirects it (sh's
		and cmd's `> file 2>&1` alike): a long log read through pipes stalls Haxe's interpreter, whose thread draining one pipe
		falls behind while the other is read, until the application blocks on a full pipe.
	**/
	static function logged(command:String, args:Array<String>, dir:String, log:String):Int {
		final here = Sys.getCwd();
		Sys.setCwd(dir);
		final line = [for (a in [command].concat(args)) '"$a"'].join(' ') + ' > "$log" 2>&1';
		// cmd strips the line's first and last quote unless the whole line is quoted again
		final code = Sys.command(Sys.systemName() == 'Windows' ? '"$line"' : line);
		Sys.setCwd(here);
		return code;
	}

	/** Returns the value of `flag` in an hxml file or the files it includes, or `fallback`. **/
	static function option(hxml:String, flag:String, fallback:String):String {
		final short = flag.substr(1);
		var found:Null<String> = null;
		function scan(file:String) {
			if (!FileSystem.exists(file))
				return;
			for (raw in File.getContent(file).split('\n')) {
				final line = raw.split('#')[0].trim();
				final words = [for (w in ~/\s+/g.split(line)) if (w != '') w];
				if (words.length == 1 && words[0].endsWith('.hxml'))
					scan(Path.join([Path.directory(file), words[0]]));
				else if (words.length == 2 && (words[0] == flag || words[0] == short))
					found = words[1];
			}
		}
		scan(hxml);
		return found == null ? fallback : found;
	}
}
