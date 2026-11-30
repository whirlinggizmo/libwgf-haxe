package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api;

using StringTools;

/**
	libwgf-haxe's check, against staged, headless libwgf variants:

	    haxelib run libwgf check --wgf-home <libwgf>/out [--only STEPS] [--hxcpp <dir>]
	    haxelib run libwgf check --native <variant> --web <variant> ...

	  generated       src/wgf/ is what the pinned libwgf-api.json makes, and each variant's
	                  libwgf-api.json has the pin's api_digest
	  binding-node    the binding's test (test/), built for JS and run under node on the web
	                  variant's staged host and JS binding (share/wgf/web/)
	  binding-hxcpp   the same test built by hxcpp against the native variant, and run
	  features-node   the feature test (examples/feature-test/), built with -D wgf_reach so
	                  every C call counts itself, run under node, its assets in the host's storage
	  features-hxcpp  the same, built by hxcpp, run beside its assets
	  init            `haxelib run libwgf init` writes a project, and its build.web.hxml builds it
	                  for both targets
	  examples        each of examples/ (but the feature test) built by its build.web.hxml and
	                  build.native.hxml, its playthrough flown under node and natively
	  games           the same for each of games/

	--wgf-home is a libwgf's out/: the variants are <platform>/debug-headless and
	wasm32/debug-headless in it (WGF_HOME from the environment when it isn't given).
	--native and --web name them instead. Every build is in build/check/, with a haxelib
	repository of its own there: libwgf is this checkout, and hxcpp the one --hxcpp names
	(default: what haxelib resolves here). Needs haxe, haxelib, node, and hxcpp's C++
	toolchain. A step that can't run here says why and is skipped. Exits 1 when a step fails.

	From a checkout, `haxe --run tools.Check ...` is the same.
**/
class Check {
	static final STEPS = ['generated', 'binding-node', 'binding-hxcpp', 'features-node', 'features-hxcpp', 'init', 'examples', 'games'];

	/** The autopilot a project is checked by, where it isn't autopilot/playthrough.autopilot or, without one, smoke.autopilot. **/
	static final PLAYTHROUGHS = ['racer' => 'lap.autopilot'];
	static inline final TAIL = 40; // lines of a failure's output shown

	final root:String;
	final work:String;
	final native:Null<String>;
	final web:Null<String>;
	var hxcpp:Null<String>;
	var repo:Null<String>;

	function new(root:String, native:Null<String>, web:Null<String>, hxcpp:Null<String>) {
		this.root = root;
		this.work = Path.join([root, 'build', 'check']);
		this.native = native;
		this.web = web;
		this.hxcpp = hxcpp;
	}

	// ---- reporting ----

	static function show(name:String, ok:Bool, output = ''):Bool {
		Sys.println('check: $name: ${ok ? 'PASS' : 'FAIL'}');
		if (!ok && output != '') {
			final lines = output.trim().split('\n');
			Sys.println(lines.slice(Std.int(Math.max(0, lines.length - TAIL))).join('\n'));
		}
		return ok;
	}

	static function skip(name:String, why:String):Bool {
		Sys.println('check: $name: SKIP ($why)');
		return true;
	}

	/** The verdict on the program's last line holding `mark` (PASS, FAIL ...), or null. **/
	static function verdict(output:String, mark:String):Null<String> {
		var found = null;
		for (line in output.split('\n')) {
			final i = line.indexOf(mark);
			if (i >= 0)
				found = line.substr(i + mark.length).trim();
		}
		return found;
	}

	// ---- the haxelib repository the builds use ----

	/** build/check/haxelib: libwgf this checkout, hxcpp the chosen one. null with why when it can't be made. **/
	function setUpRepo():Null<String> {
		if (repo != null)
			return null;
		final dir = Path.join([work, 'haxelib']);
		Tool.removeTree(dir);
		FileSystem.createDirectory(dir);
		if (hxcpp == null) {
			final found = Tool.run('haxelib', ['libpath', 'hxcpp']);
			final line = found.output.trim().split('\n')[0];
			if (found.code == 0 && line != '' && FileSystem.exists(Path.join([line, 'haxelib.json'])))
				hxcpp = line;
		}
		// every build from here on, and haxelib's own calls, use this repository
		Sys.putEnv('HAXELIB_PATH', dir);
		final dev = Tool.run('haxelib', ['dev', 'libwgf', root]);
		if (dev.code != 0)
			return 'haxelib dev libwgf failed: ${dev.output.trim()}';
		if (hxcpp != null) {
			final dev = Tool.run('haxelib', ['dev', 'hxcpp', FileSystem.fullPath(hxcpp)]);
			if (dev.code != 0)
				return 'haxelib dev hxcpp failed: ${dev.output.trim()}';
		}
		repo = dir;
		return null;
	}

	function hxcppVersion():Null<String> {
		if (hxcpp == null)
			return null;
		final json:Dynamic = haxe.Json.parse(File.getContent(Path.join([hxcpp, 'haxelib.json'])));
		return json.version;
	}

	// ---- builds ----

	/** Build the program whose Main is in `source`, with the binding on the class path. **/
	function compile(source:String, target:Array<String>, defines:Array<String>, ?extra:Array<String>) {
		final args = ['-cp', Path.join([root, 'src']), '-cp', source, '--macro', 'wgf.macro.Defines.register()', '--main', 'Main'];
		for (a in target)
			args.push(a);
		for (d in defines) {
			args.push('-D');
			args.push(d);
		}
		if (extra != null)
			for (a in extra)
				args.push(a);
		return Tool.run('haxe', args, root);
	}

	function stepDir(name:String):String {
		final dir = Path.join([work, name]);
		FileSystem.createDirectory(dir);
		return dir;
	}

	/** Build `source` for JS and run it under node on the web variant's host; (passed, output). **/
	function runNode(name:String, source:String, mark:String, defines:Array<String>, ?assets:String):{ok:Bool, output:String} {
		final dir = stepDir(name);
		final program = Path.join([dir, 'program.js']);
		final built = compile(source, ['--js', program], ['js-es=6', 'wgf_out=$web'].concat(defines));
		if (built.code != 0)
			return {ok: false, output: built.output};
		final share = Path.join([web, 'share', 'wgf', 'web']);
		final args = [
			Path.join([root, 'test', 'node.mjs']),
			Path.join([share, 'wgf-host.js']),
			Path.join([share, 'wgf.js']),
			program
		];
		if (assets != null)
			args.push('$assets=/assets');
		final done = Tool.run('node', args, dir);
		return {ok: done.code == 0 && verdict(done.output, mark) == 'PASS', output: done.output};
	}

	/** Build `source` with hxcpp against the native variant and run it from bin/, its assets at ../assets; (passed, output). **/
	function runHxcpp(name:String, source:String, mark:String, defines:Array<String>, ?assets:String):{ok:Bool, output:String} {
		final dir = stepDir(name);
		final built = compile(source, ['--cpp', Path.join([dir, 'cpp'])],
			['HXCPP_M64', 'wgf_out=$native', 'wgf_headless', 'wgf_binding=$root'].concat(defines));
		if (built.code != 0)
			return {ok: false, output: built.output};
		final bin = Path.join([dir, 'bin']);
		FileSystem.createDirectory(bin);
		if (assets != null) {
			Tool.removeTree(Path.join([dir, 'assets']));
			Tool.copyTree(assets, Path.join([dir, 'assets']));
		}
		final exe = Path.join([dir, 'cpp', Sys.systemName() == 'Windows' ? 'Main.exe' : 'Main']);
		final done = Tool.run(exe, [], bin);
		return {ok: done.code == 0 && verdict(done.output, mark) == 'PASS', output: done.output};
	}

	function needs(name:String, what:String):Null<String> {
		return switch what {
			case 'node' if (native == null && web == null): null;
			case 'node' if (web == null): 'no --web variant';
			case 'node' if (!FileSystem.exists(Path.join([web, 'share', 'wgf', 'web', 'wgf-host.js']))): '$web has no share/wgf/web/wgf-host.js';
			case 'node' if (Tool.run('node', ['--version']).code != 0): 'no node on PATH';
			case 'hxcpp' if (native == null): 'no --native variant';
			case 'hxcpp' if (!FileSystem.exists(Path.join([native, 'include']))): '$native has no include/';
			case 'hxcpp' if (hxcpp == null): 'no hxcpp: haxelib resolves none here, and no --hxcpp';
			case _: null;
		}
	}

	// ---- the steps ----

	function stepGenerated():Bool {
		final done = Tool.run('haxe', ['--run', 'tools.Gen', '--check'], root);
		var ok = show('generated (${done.output.trim().split('\n').pop()})', done.code == 0, done.output);
		final pinned = Api.digestOf(Path.join([root, 'libwgf-api.json']));
		for (variant in [native, web]) {
			if (variant == null)
				continue;
			final staged = Api.digestOf(Api.staged(variant));
			ok = show('generated (the pin, api_digest $pinned, is $variant\'s)', staged == pinned,
				staged == null ? '$variant has no share/wgf/libwgf-api.json' : '$variant is api_digest $staged: '
					+ 'stage the libwgf the pin names, or move the pin (`haxelib run libwgf gen --wgf $variant`)') && ok;
		}
		return ok;
	}

	function program(name:String, how:String, source:String, mark:String, defines:Array<String>, ?assets:String):Bool {
		final why = needs(name, how);
		if (why != null)
			return skip(name, why);
		final r = how == 'node' ? runNode(name, source, mark, defines, assets) : runHxcpp(name, source, mark, defines, assets);
		return show(name, r.ok, r.output);
	}

	function stepInit():Bool {
		final dir = Path.join([work, 'newapp']);
		Tool.removeTree(dir);
		final made = Tool.run('haxe', ['--run', 'Run', 'init', dir, '--name', 'newapp', '--native', native, '--web', web], root);
		if (!show('init (written)', made.code == 0, made.output))
			return false;
		var ok = true;
		// the project as its user builds it: `haxe build.web.hxml`, -lib libwgf from the check's repository
		final why = needs('init', 'node');
		if (why != null)
			skip('init (web)', why);
		else {
			final js = Tool.run('haxe', ['build.web.hxml'], dir);
			final page = Path.join([dir, 'bin', 'web', 'index.html']);
			ok = show('init (web: haxe build.web.hxml, its page written)', js.code == 0 && FileSystem.exists(page), js.output) && ok;
		}
		final why = needs('init', 'hxcpp');
		if (why != null)
			skip('init (desktop)', why);
		else {
			final cpp = Tool.run('haxe', ['build.native.hxml', '-D', 'wgf_headless', '-D', 'wgf_autopilot'], dir);
			if (!show('init (desktop: haxe build.native.hxml)', cpp.code == 0, cpp.output))
				return false;
			// its smoke autopilot flown, as its README says
			final exe = Path.join([dir, 'bin', 'native', Sys.systemName() == 'Windows' ? 'Main.exe' : 'Main']);
			Sys.putEnv('LIBWGF_AUTOPILOT', Path.join([dir, 'autopilot', 'smoke.autopilot']));
			final flown = Tool.run(exe, [], dir);
			Sys.putEnv('LIBWGF_AUTOPILOT', '');
			ok = show('init (desktop: its smoke autopilot flown)', flown.code == 0 && verdict(flown.output, 'wgf_autopilot: ') != null
				&& verdict(flown.output, 'wgf_autopilot: ').startsWith('PASS'), flown.output) && ok;
		}
		return ok;
	}

	/** A project's playthrough, or null when it has none. **/
	static function playthrough(dir:String):Null<String> {
		final name = Path.withoutDirectory(dir);
		for (file in [PLAYTHROUGHS[name], 'playthrough.autopilot', 'smoke.autopilot'])
			if (file != null && FileSystem.exists(Path.join([dir, 'autopilot', file])))
				return Path.join([dir, 'autopilot', file]);
		return null;
	}

	static function flown(output:String):Bool {
		final v = verdict(output, 'wgf_autopilot: ');
		return v != null && v.startsWith('PASS');
	}

	/** Each project in `folder`: built for the web and the desktop as its user builds it, its playthrough flown on each. **/
	function stepProjects(folder:String):Bool {
		var ok = true;
		final base = Path.join([root, folder]);
		final names = FileSystem.readDirectory(base);
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		for (name in names) {
			final dir = Path.join([base, name]);
			if (!FileSystem.exists(Path.join([dir, 'build.web.hxml'])))
				continue;
			final label = '$folder/$name';
			final autopilot = playthrough(dir);
			if (autopilot == null) {
				ok = show('$label (no autopilot/ to fly)', false) && ok;
				continue;
			}
			final what = Path.withoutDirectory(autopilot);
			final why = needs(label, 'node');
			if (why != null)
				skip('$label (web)', why);
			else {
				final built = Tool.run('haxe', ['build.web.hxml', '-D', 'wgf_out=$web'], dir);
				if (!show('$label (web: built)', built.code == 0, built.output))
					ok = false;
				else {
					final share = Path.join([web, 'share', 'wgf', 'web']);
					final program = Path.join([dir, 'bin', 'web', '$name.js']);
					Sys.putEnv('LIBWGF_AUTOPILOT', autopilot);
					final run = Tool.run('node', [
						Path.join([root, 'test', 'node.mjs']), Path.join([share, 'wgf-host.js']), Path.join([share, 'wgf.js']), program,
						Path.join([dir, 'assets']) + '=/assets'
					], dir);
					Sys.putEnv('LIBWGF_AUTOPILOT', '');
					ok = show('$label (web: $what flown under node)', run.code == 0 && flown(run.output), run.output) && ok;
				}
			}
			final why = needs(label, 'hxcpp');
			if (why != null)
				skip('$label (desktop)', why);
			else {
				final built = Tool.run('haxe', ['build.native.hxml', '-D', 'wgf_out=$native', '-D', 'wgf_headless', '-D', 'wgf_autopilot'], dir);
				if (!show('$label (desktop: built)', built.code == 0, built.output))
					ok = false;
				else {
					final exe = Path.join([dir, 'bin', 'native', Sys.systemName() == 'Windows' ? 'Main.exe' : 'Main']);
					Sys.putEnv('LIBWGF_AUTOPILOT', autopilot);
					final run = Tool.run(exe, [], dir);
					Sys.putEnv('LIBWGF_AUTOPILOT', '');
					ok = show('$label (desktop: $what flown)', run.code == 0 && flown(run.output), run.output) && ok;
				}
			}
		}
		return ok;
	}

	function step(name:String):Bool {
		final test = Path.join([root, 'test']);
		final features = Path.join([root, 'examples', 'feature-test']);
		final assets = Path.join([features, 'assets']);
		return switch name {
			case 'generated': stepGenerated();
			case 'binding-node': program(name, 'node', test, 'binding test: ', []);
			case 'binding-hxcpp': program(name, 'hxcpp', test, 'binding test: ', []);
			case 'features-node': program(name, 'node', features, 'feature test: ', ['wgf_reach'], assets);
			case 'features-hxcpp': program(name, 'hxcpp', features, 'feature test: ', ['wgf_reach'], assets);
			case 'init': stepInit();
			case 'examples': stepProjects('examples');
			case 'games': stepProjects('games');
			case _: throw new ToolError('check: no step $name (there are ${STEPS.join(', ')})');
		}
	}

	// ---- the command ----

	static function nativePlatform():String {
		return switch Sys.systemName() {
			case 'Windows': 'windows-x64-mingw';
			case 'Mac': 'macos-arm64';
			case _: 'linux-x64';
		}
	}

	public static function run(args:Array<String>):Int {
		var home = Sys.getEnv('WGF_HOME');
		var native:Null<String> = null, web:Null<String> = null, hxcpp:Null<String> = null;
		var only = STEPS.copy();
		var i = 0;
		function value(flag:String):String {
			final v = args[++i];
			if (v == null)
				throw new ToolError('check: $flag needs a value');
			return v;
		}
		while (i < args.length) {
			switch args[i] {
				case '--wgf-home': home = value('--wgf-home');
				case '--native': native = value('--native');
				case '--web': web = value('--web');
				case '--hxcpp': hxcpp = value('--hxcpp');
				case '--only': only = value('--only').split(',').filter(s -> s != '');
				case '-h' | '--help':
					Sys.println('haxelib run libwgf check (--wgf-home <libwgf>/out | --native <variant> --web <variant>) '
						+ '[--only ${STEPS.join(',')}] [--hxcpp <dir>]');
					return 0;
				case other: throw new ToolError('check: what is $other? (--help)');
			}
			i++;
		}
		for (s in only)
			if (!STEPS.contains(s))
				throw new ToolError('check: no step $s (there are ${STEPS.join(', ')})');
		if (home != null) {
			home = Tool.userPath(home);
			if (native == null)
				native = Path.join([home, nativePlatform(), 'debug-headless']);
			if (web == null)
				web = Path.join([home, 'wasm32', 'debug-headless']);
		}
		if (native == null && web == null)
			throw new ToolError('check: name the staged libwgf: --wgf-home <libwgf>/out (or WGF_HOME), or --native and --web');
		function full(p:Null<String>)
			return p == null ? null : Tool.userPath(p);
		final check = new Check(Gen.root(), full(native), full(web), full(hxcpp));
		final why = check.setUpRepo();
		if (why != null)
			throw new ToolError('check: $why');
		Sys.println('check: native ${check.native}, web ${check.web}, hxcpp ${check.hxcpp == null ? 'none' : check.hxcppVersion() + ' (' + check.hxcpp + ')'}');
		var ok = true;
		for (s in only)
			ok = check.step(s) && ok;
		Sys.println('check: ${ok ? 'PASS' : 'FAIL'}');
		return ok ? 0 : 1;
	}

	static function main() {
		Sys.exit(Tool.guard(() -> run(Sys.args())));
	}
}
