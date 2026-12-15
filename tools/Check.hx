package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api;

using StringTools;

/**
	libwgf-haxe's check, against the headless debug variants of the libwgf WGF_HOME names:

	    haxelib run libwgf check [--only STEPS] [--hxcpp <dir>]

	  generated       src/wgf/ is what the pinned libwgf-api.json makes, and each variant's
	                  libwgf-api.json has the pin's api_digest
	  binding-node    the binding's test (test/), built for JS and run under node on the web
	                  variant's host (lib/wasm32/debug-headless/) and libwgf's JS binding (js/)
	  binding-hxcpp   the same test built by hxcpp against the native variant, and run
	  features-node   the feature test (examples/feature-test/), built with -D wgf_reach so
	                  every C call counts itself, run under node, its assets in the host's storage
	  features-hxcpp  the same, built by hxcpp, run beside its assets. Where WGF_HOME stages
	                  libwgf's test server (bin/<os>-<cpu>/wgf-echo), each of the two starts it
	                  on port 47431, and the test's WebSocket, and natively its WebTransport
	                  session, are echoed by it
	  init            `haxelib run libwgf init` writes a project, its build files build it for
	                  both targets, and libwgf's notices are put beside each; its run is
	                  watched by `watch` on each, and inspected by `inspect`
	  examples        each of examples/ (but the feature test) built by its build.web.hxml and
	                  build.native.hxml, its playthrough flown under node and natively
	  games           the same for each of games/, and each game's own tools' --check (its
	                  track, its packed shaders, with libwgf's wgf-pack-shader); and each built
	                  for release on the web, its host trimmed to its calls (skipped, saying
	                  why, without the Emscripten libwgf is built with)
	  android         each game built for Android (-debug -D wgf_autopilot,
	                  lib/android-arm64/debug/), its APK verified; with one device over adb,
	                  installed, its playthrough flown there, and its log read for an error
	                  (skipped, saying why, without the SDK, the NDK, or libwgf's
	                  android-arm64 variant)

	WGF_HOME is an unpacked release of libwgf, or a libwgf checkout's dist/. Every build is
	-debug -D wgf_headless, so the variants are lib/<platform>/debug-headless/ and
	lib/wasm32/debug-headless/ in it. Every build is in build/check/, with a haxelib
	repository of its own there: libwgf is this checkout, and hxcpp the one --hxcpp names
	(default: what haxelib resolves here). Needs haxe, haxelib, node, and hxcpp's C++
	toolchain. A step that can't run here says why and is skipped. Exits 1 when a step fails.

	From a checkout, `haxe --run tools.Check ...` is the same.
**/
class Check {
	static final STEPS = ['generated', 'binding-node', 'binding-hxcpp', 'features-node', 'features-hxcpp', 'init', 'examples', 'games', 'android'];

	/** The autopilot a project is checked by, where it isn't autopilot/playthrough.autopilot or, without one, smoke.autopilot. **/
	static final PLAYTHROUGHS = ['racer' => 'lap.autopilot'];

	/** The longest an Android flight is waited for, in seconds: the playthroughs run in real time there. **/
	static inline final ANDROID_FLIGHT = 300;
	/** The test server's port, TCP and UDP: one the feature test's steps use in turn, never at once. **/
	static inline final ECHO_PORT = 47431;
	static inline final TAIL = 40; // lines of a failure's output shown
	static inline final NOTICES = 'libwgf-THIRD_PARTY_NOTICES.md';
	/** The executable a -debug build writes: hxcpp names it Main-debug. **/
	static final PROGRAM = Sys.systemName() == 'Windows' ? 'Main-debug.exe' : 'Main-debug';

	final root:String;
	final work:String;
	final home:String;
	final native:String;
	final web:String;
	var hxcpp:Null<String>;
	var repo:Null<String>;

	function new(root:String, home:String, hxcpp:Null<String>) {
		this.root = root;
		this.work = Path.join([root, 'build', 'check']);
		this.home = home;
		this.native = Path.join([home, 'lib', nativePlatform(), 'debug-headless']);
		this.web = Path.join([home, 'lib', 'wasm32', 'debug-headless']);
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

	/** The verdict on the test's last line holding `mark` (PASS, FAIL ...), or null. **/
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

	/** Build the test whose Main is in `source`, with the binding on the class path. **/
	function compile(source:String, target:Array<String>, defines:Array<String>, ?extra:Array<String>) {
		final args = ['-cp', Path.join([root, 'src']), '-cp', source, '--macro', 'wgf.macro.Defines.register()', '--main', 'Main', '-debug'];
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

	/** Removes the executable a build in `dir` wrote before, so a build that doesn't write one fails, and never runs an old one. **/
	static function removeProgram(dir:String):Void {
		final path = Path.join([dir, PROGRAM]);
		if (FileSystem.exists(path))
			FileSystem.deleteFile(path);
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
		final built = compile(source, ['--js', program], ['js-es=6', 'wgf_headless'].concat(defines));
		if (built.code != 0)
			return {ok: false, output: built.output};
		final args = [Path.join([root, 'tools', 'node.mjs']), Path.join([web, 'wgf-host.js']), Path.join([home, 'js', 'wgf.js']), program];
		if (assets != null)
			args.push('$assets=/assets');
		final done = Tool.run('node', args, dir);
		return {ok: done.code == 0 && verdict(done.output, mark) == 'PASS', output: done.output};
	}

	/** Build `source` with hxcpp against the native variant and run it from bin/, its assets at ../assets; (passed, output). **/
	function runHxcpp(name:String, source:String, mark:String, defines:Array<String>, ?assets:String):{ok:Bool, output:String} {
		final dir = stepDir(name);
		removeProgram(Path.join([dir, 'cpp']));
		final built = compile(source, ['--cpp', Path.join([dir, 'cpp'])],
			['HXCPP_M64', 'wgf_headless', 'wgf_binding=$root'].concat(defines));
		if (built.code != 0)
			return {ok: false, output: built.output};
		final bin = Path.join([dir, 'bin']);
		FileSystem.createDirectory(bin);
		if (assets != null) {
			Tool.removeTree(Path.join([dir, 'assets']));
			Tool.copyTree(assets, Path.join([dir, 'assets']));
		}
		final exe = Path.join([dir, 'cpp', PROGRAM]);
		// MsQuic beside it, as an application's build puts it (wgf.macro.Build): the test makes a WebTransport session
		final msquic = Sys.systemName() == 'Windows' ? 'msquic.dll' : 'libmsquic.so';
		if (FileSystem.exists(Path.join([native, msquic])))
			File.copy(Path.join([native, msquic]), Path.join([dir, 'cpp', msquic]));
		final done = Tool.run(exe, [], bin);
		return {ok: done.code == 0 && verdict(done.output, mark) == 'PASS', output: done.output};
	}

	function needs(name:String, what:String):Null<String> {
		return switch what {
			case 'node' if (!FileSystem.exists(Path.join([web, 'wgf-host.js']))): 'no $web/wgf-host.js';
			case 'node' if (Tool.run('node', ['--version']).code != 0): 'no node on PATH';
			case 'hxcpp' if (!FileSystem.exists(native)): 'no $native';
			case 'hxcpp' if (hxcpp == null): 'no hxcpp: haxelib resolves none here, and no --hxcpp';
			case _: null;
		}
	}

	// ---- the steps ----

	function stepGenerated():Bool {
		final done = Tool.run('haxe', ['--run', 'tools.Gen', '--check'], root);
		var ok = show('generated (${done.output.trim().split('\n').pop()})', done.code == 0, done.output);
		final pinned = Api.digestOf(Path.join([root, 'libwgf-api.json']));
		final staged = Api.digestOf(Api.staged(home));
		return show('generated (the pin, api_digest $pinned, is WGF_HOME\'s)', staged == pinned,
			staged == null ? '$home doesn\'t have a libwgf-api.json' : '$home is api_digest $staged: '
				+ 'use the libwgf the pin names, or move the pin (`haxelib run libwgf gen`)') && ok;
	}

	function program(name:String, how:String, source:String, mark:String, defines:Array<String>, ?assets:String):Bool {
		final why = needs(name, how);
		if (why != null)
			return skip(name, why);
		// the feature test's network traffic, with libwgf's test server where WGF_HOME stages one
		// (under node its WebSocket alone: node doesn't have WebTransport)
		final server = name.startsWith('features-') ? echo(name) : null;
		final r = try how == 'node' ? runNode(name, source, mark, defines, assets) : runHxcpp(name, source, mark, defines, assets) catch (e) {
			stopEcho(server);
			throw e;
		}
		stopEcho(server);
		return show(name + (server != null ? ' (with libwgf\'s test server)' : ''), r.ok, r.output);
	}

	/**
		Starts libwgf's test server (bin/<os>-<cpu>/wgf-echo, its WebSocket and its WebTransport on
		one port, with its test certificate), and puts its addresses in the environment the feature
		test reads: WGF_FEATURE_ECHO_WS, WGF_FEATURE_ECHO_WT, and WGF_FEATURE_ECHO_HASH. Its test
		certificate is put there too, for the test's own WebTransport listener: WGF_FEATURE_CERT,
		WGF_FEATURE_KEY, and WGF_FEATURE_CERT_HASH. Returns null, with them empty, where WGF_HOME
		doesn't stage one or it doesn't start.
	**/
	function echo(name:String):Null<sys.io.Process> {
		clearEcho();
		final os = switch Sys.systemName() {
			case 'Windows': 'windows-x64';
			case 'Mac': 'macos-arm64';
			case _: 'linux-x64';
		}
		final exe = Path.join([home, 'bin', os, Sys.systemName() == 'Windows' ? 'wgf-echo.exe' : 'wgf-echo']);
		if (!FileSystem.exists(exe))
			return null;
		final p = new sys.io.Process(exe, ['--stdin', '--port', Std.string(ECHO_PORT)]);
		// its pipes aren't drained by a thread: an eval thread blocked on one starves the main thread's
		// reads. It writes its two lines, and a line a connection after them, far from a pipe's size.
		try {
			final address = p.stdout.readLine().split(' '), certificate = p.stdout.readLine().split(' ');
			if (address[0] != 'wgf-echo:' || certificate[0] != 'wgf-echo:')
				throw 'unexpected';
			Sys.putEnv('WGF_FEATURE_ECHO_WS', address[1]);
			if (address.length > 2 && address[2].startsWith('https://')) {
				Sys.putEnv('WGF_FEATURE_ECHO_WT', address[2]);
				Sys.putEnv('WGF_FEATURE_ECHO_HASH', certificate[certificate.length - 1]);
				final dir = FileSystem.absolutePath(Path.directory(exe));
				if (FileSystem.exists(Path.join([dir, 'wgf-echo-cert.pem'])) && FileSystem.exists(Path.join([dir, 'wgf-echo-key.pem']))) {
					Sys.putEnv('WGF_FEATURE_CERT', Path.join([dir, 'wgf-echo-cert.pem']));
					Sys.putEnv('WGF_FEATURE_KEY', Path.join([dir, 'wgf-echo-key.pem']));
					Sys.putEnv('WGF_FEATURE_CERT_HASH', certificate[certificate.length - 1]);
				}
			}
			return p;
		} catch (_) {
			stopEcho(p);
			Sys.println('check: $name: libwgf\'s test server ($exe) didn\'t start, so the test runs without it');
			return null;
		}
	}

	/** Empties the environment the test server's addresses and certificate are put in. **/
	static function clearEcho():Void {
		for (v in ['ECHO_WS', 'ECHO_WT', 'ECHO_HASH', 'CERT', 'KEY', 'CERT_HASH'])
			Sys.putEnv('WGF_FEATURE_$v', '');
	}

	/** Stops the test server `server` started: its stdin ended, which ends it. **/
	static function stopEcho(server:Null<sys.io.Process>):Void {
		if (server == null)
			return;
		clearEcho();
		try server.stdin.close() catch (_) {}
		server.exitCode();
		server.close();
	}

	function stepInit():Bool {
		final dir = Path.join([work, 'newapp']);
		Tool.removeTree(dir);
		final made = Tool.run('haxe', ['--run', 'Run', 'init', dir, '--name', 'newapp'], root);
		if (!show('init (written)', made.code == 0, made.output))
			return false;
		var ok = true;
		// the project as its user builds it: `haxe build.web.hxml`, -lib libwgf from the check's repository
		final why = needs('init', 'node');
		if (why != null)
			skip('init (web)', why);
		else {
			final js = Tool.run('haxe', ['build.web.hxml', '-debug', '-D', 'wgf_headless'], dir);
			final web = Path.join([dir, 'bin', 'web']);
			ok = show('init (web: haxe build.web.hxml, its page and libwgf\'s notices beside it)', js.code == 0
				&& FileSystem.exists(Path.join([web, 'index.html'])) && FileSystem.exists(Path.join([web, NOTICES])), js.output) && ok;
			// its run watched under node, the game's own state read as js: keys beside its world
			final watched = Tool.run('haxelib', ['run', 'libwgf', 'watch', '--web', '--no-build', '--base', 'autopilot/smoke.autopilot',
				'--every', '20', 'ship', 'js:wgfInspect.flips', 'motion.spin.z', '--until', 'js:wgfInspect.flips >= 1'], dir);
			ok = show('init (web: haxelib run libwgf watch, a js: key)', watched.code == 0
				&& watched.output.indexOf('until js:wgfInspect.flips >= 1: first at frame 60') >= 0
				&& watched.output.indexOf('js:wgfInspect.flips:\n  present in 6 of 6') >= 0
				&& watched.output.indexOf('changed 1 time(s): 60: 1.2 -> -1.2') >= 0, watched.output) && ok;
		}
		final why = needs('init', 'hxcpp');
		if (why != null)
			skip('init (desktop)', why);
		else {
			removeProgram(Path.join([dir, 'bin', 'native']));
			final cpp = Tool.run('haxe', ['build.native.hxml', '-debug', '-D', 'wgf_headless', '-D', 'wgf_autopilot'], dir);
			if (!show('init (desktop: haxe build.native.hxml, libwgf\'s notices beside it)', cpp.code == 0
				&& FileSystem.exists(Path.join([dir, 'bin', 'native', NOTICES])), cpp.output))
				return false;
			// its smoke autopilot flown, as its README says
			final exe = Path.join([dir, 'bin', 'native', PROGRAM]);
			Sys.putEnv('LIBWGF_AUTOPILOT', Path.join([dir, 'autopilot', 'smoke.autopilot']));
			final flown = Tool.run(exe, [], dir);
			Sys.putEnv('LIBWGF_AUTOPILOT', '');
			ok = show('init (desktop: its smoke autopilot flown)', flown.code == 0 && verdict(flown.output, 'wgf_autopilot: ') != null
				&& verdict(flown.output, 'wgf_autopilot: ').startsWith('PASS'), flown.output) && ok;
			// its run watched: the ship's spin turned around by the smoke autopilot's space at frame 60
			final watched = Tool.run('haxelib', ['run', 'libwgf', 'watch', '--no-build', '--base', 'autopilot/smoke.autopilot',
				'--every', '10', 'ship', 'transform.rotation.z', 'motion.spin.z', '--rows', '0'], dir);
			final inspected = Tool.run('haxelib', ['run', 'libwgf', 'inspect', '--log', 'bin/watch.log', 'ship', '--frame', '60'], dir);
			ok = show('init (desktop: haxelib run libwgf watch and inspect)', watched.code == 0
				&& watched.output.indexOf('changed 1 time(s): 60: 1.2 -> -1.2') >= 0
				&& watched.output.indexOf('max 1.22 at 60') >= 0 && inspected.code == 0
				&& inspected.output.indexOf('frame 60: 1 of 1 actor(s) match ship') >= 0, watched.output + inspected.output) && ok;
		}
		return ok;
	}

	/** A project's playthrough, or null when it doesn't have one. **/
	static function playthrough(dir:String):Null<String> {
		final name = Path.withoutDirectory(dir);
		for (file in [PLAYTHROUGHS[name], 'playthrough.autopilot', 'smoke.autopilot'])
			if (file != null && FileSystem.exists(Path.join([dir, 'autopilot', file])))
				return Path.join([dir, 'autopilot', file]);
		return null;
	}

	/** An autopilot's verdict in a device's log, PASS or FAIL, or null before it is written (its other lines are progress). **/
	static function landed(log:String):Null<String> {
		var found = null;
		for (line in log.split('\n'))
			for (word in ['PASS', 'FAIL'])
				if (line.indexOf('wgf_autopilot: ' + word) >= 0)
					found = word;
		return found;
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
			// the game's own generated assets, current: its track, its packed shaders
			if (FileSystem.exists(Path.join([dir, 'tools', 'GenTrack.hx']))) {
				final gen = Tool.run('haxe', ['-cp', 'tools', '--run', 'GenTrack', '--check'], dir);
				ok = show('$label (tools: GenTrack --check)', gen.code == 0, gen.output) && ok;
			}
			if (FileSystem.exists(Path.join([dir, 'tools', 'PackShaders.hx']))) {
				final pack = Tool.run('haxe', ['-cp', 'tools', '--run', 'PackShaders', '--check'], dir);
				ok = show('$label (tools: PackShaders --check)', pack.code == 0, pack.output) && ok;
			}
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
				final built = Tool.run('haxe', ['build.web.hxml', '-debug', '-D', 'wgf_headless'], dir);
				if (!show('$label (web: built)', built.code == 0, built.output))
					ok = false;
				else {
					final program = Path.join([dir, 'bin', 'web', '$name.js']);
					Sys.putEnv('LIBWGF_AUTOPILOT', autopilot);
					final run = Tool.run('node', [
						Path.join([root, 'tools', 'node.mjs']), Path.join([web, 'wgf-host.js']), Path.join([home, 'js', 'wgf.js']), program,
						Path.join([dir, 'assets']) + '=/assets'
					], dir);
					Sys.putEnv('LIBWGF_AUTOPILOT', '');
					ok = show('$label (web: $what flown under node)', run.code == 0 && flown(run.output), run.output) && ok;
				}
			}
			if (folder == 'games' && needs(label, 'node') == null)
				ok = stepTrim(label, dir, name) && ok;
			final why = needs(label, 'hxcpp');
			if (why != null)
				skip('$label (desktop)', why);
			else {
				removeProgram(Path.join([dir, 'bin', 'native']));
				final built = Tool.run('haxe', ['build.native.hxml', '-debug', '-D', 'wgf_headless', '-D', 'wgf_autopilot'], dir);
				if (!show('$label (desktop: built)', built.code == 0, built.output))
					ok = false;
				else {
					final exe = Path.join([dir, 'bin', 'native', PROGRAM]);
					Sys.putEnv('LIBWGF_AUTOPILOT', autopilot);
					final run = Tool.run(exe, [], dir);
					Sys.putEnv('LIBWGF_AUTOPILOT', '');
					ok = show('$label (desktop: $what flown)', run.code == 0 && flown(run.output), run.output) && ok;
				}
			}
		}
		return ok;
	}

	/**
		A game built for release on the web: one module with libwgf's wgf.js, and its host trimmed
		to its calls by libwgf's trim step (wgf.macro.Build), smaller than the full one. Skipped, saying why, where the step
		can't run (no Emscripten, or not libwgf's, or no Python).
	**/
	function stepTrim(label:String, dir:String, name:String):Bool {
		final built = Tool.run('haxe', ['build.web.hxml'], dir);
		if (!show('$label (web release: built)', built.code == 0, built.output))
			return false;
		final shipped = built.output.indexOf('the full host shipped, not trimmed') >= 0;
		if (shipped)
			return skip('$label (web release: trimmed)', built.output.trim().split('\n').filter(l -> l.indexOf('full host') >= 0)[0]);
		// one module with libwgf's wgf.js: no call through the binding left, the stand-in beside it
		final web = Path.join([dir, 'bin', 'web']);
		final app = File.getContent(Path.join([web, '$name.js']));
		final standIn = File.getContent(Path.join([web, 'wgf.js']));
		if (!show('$label (web release: one module with wgf.js, ${Std.int(app.length / 1024)} KB, wgf.js a stand-in)',
			app.indexOf('binding["wgf_') < 0 && standIn.indexOf('inside the application\'s own module') >= 0, built.output))
			return false;
		final trimmed = FileSystem.stat(Path.join([dir, 'bin', 'web', 'wgf-host.wasm'])).size;
		final full = FileSystem.stat(Path.join([home, 'lib', 'wasm32', 'release', 'wgf-host.wasm'])).size;
		final calls:Dynamic = haxe.Json.parse(File.getContent(Path.join([dir, 'bin', 'wgf-trim', 'calls.json'])));
		final count:Int = calls.exports.length;
		return show('$label (web release: trimmed to its $count calls, ${Std.int(trimmed / 1024)} KB of wasm, the full host ${Std.int(full / 1024)} KB)',
			trimmed < full, built.output);
	}

	/**
		Each game built for Android, as its user builds it (`haxe build.android.hxml -debug`) with
		`-D wgf_autopilot`, and its APK verified by apksigner. With one device over adb, each is
		installed, and started with its playthrough (packed in the APK, named by the intent's
		`autopilot` extra). It fails unless the autopilot's verdict is PASS, written to the log
		within ANDROID_FLIGHT seconds, or when the log has an error or a file that couldn't be
		loaded. The builds don't read the user's hxcpp config: hxcpp 4.3.2 can't
		archive its compile cache's runtime with a recent NDK (the README's "Android").
	**/
	function stepAndroid():Bool {
		final sdk = [Sys.getEnv('ANDROID_HOME'), Sys.getEnv('ANDROID_SDK_ROOT')].filter(s -> s != null && s != '')[0];
		if (hxcpp == null)
			return skip('android', 'no hxcpp: haxelib resolves none here, and no --hxcpp');
		if (!FileSystem.exists(Path.join([home, 'lib', 'android-arm64', 'debug'])))
			return skip('android', 'no ${Path.join([home, 'lib', 'android-arm64', 'debug'])}');
		if (sdk == null)
			return skip('android', 'no Android SDK: ANDROID_HOME');
		final windows = Sys.systemName() == 'Windows';
		final apksigner = Path.join([sdk, 'build-tools', '35.0.0', windows ? 'apksigner.bat' : 'apksigner']);
		final adb = Path.join([sdk, 'platform-tools', windows ? 'adb.exe' : 'adb']);
		final devices = FileSystem.exists(adb) ? Tool.run(adb, ['devices']).output.split('\n').filter(l -> l.endsWith('\tdevice')
			|| l.endsWith('\tdevice\r')) : [];
		final device = devices.length == 1;
		final config = Path.join([work, 'hxcpp_config.xml']);
		File.saveContent(config, '<xml>\n<section id="vars"/>\n<section id="exes"/>\n</xml>\n');
		final kept = Sys.getEnv('HXCPP_CONFIG');
		Sys.putEnv('HXCPP_CONFIG', config);
		var ok = true;
		final base = Path.join([root, 'games']);
		final names = FileSystem.readDirectory(base).filter(n -> FileSystem.exists(Path.join([base, n, 'build.android.hxml'])));
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		for (name in names) {
			final dir = Path.join([base, name]);
			final label = 'games/$name';
			final apk = Path.join([dir, 'bin', 'android', '$name.apk']);
			if (FileSystem.exists(apk))
				FileSystem.deleteFile(apk);
			final built = Tool.run('haxe', ['build.android.hxml', '-debug', '-D', 'wgf_autopilot'], dir);
			if (!show('$label (android: built, ${FileSystem.exists(apk) ? Std.int(FileSystem.stat(apk).size / 1024) + ' KB' : 'no APK'})',
				built.code == 0 && FileSystem.exists(apk), built.output)) {
				ok = false;
				continue;
			}
			final verified = Tool.run(apksigner, ['verify', apk]);
			ok = show('$label (android: its APK signed)', verified.code == 0, verified.output) && ok;
			if (!device) {
				skip('$label (android: run)', devices.length == 0 ? 'no device over adb' : 'more than one device over adb');
				continue;
			}
			final id = 'org.libwgf.$name';
			final installed = Tool.run(adb, ['install', '-r', apk]);
			if (!show('$label (android: installed)', installed.code == 0, installed.output)) {
				ok = false;
				continue;
			}
			// its playthrough flown on the device, packed in the APK (wgf.macro.Android), its
			// verdict read from the log: until it is written, the application ends, or the time is up
			final autopilot = playthrough(dir);
			final what = autopilot == null ? null : Path.withoutDirectory(autopilot);
			Tool.run(adb, ['logcat', '-c']);
			Tool.run(adb, ['shell', 'am', 'start', '-S', '-n', '$id/android.app.NativeActivity']
				.concat(what == null ? [] : ['--es', 'autopilot', 'autopilot/$what']));
			var log = '', running = true, waited = 0;
			do {
				Sys.sleep(2);
				waited += 2;
				log = Tool.run(adb, ['logcat', '-d', '-s', 'libwgf', 'stdout', 'DEBUG']).output;
				running = Tool.run(adb, ['shell', 'pidof', id]).output.trim() != '';
			} while (what == null ? waited < 6 : running && landed(log) == null && waited < ANDROID_FLIGHT);
			Tool.run(adb, ['shell', 'am', 'force-stop', id]);
			final bad = log.split('\n').filter(l -> l.indexOf('[ERROR') >= 0 || l.indexOf("couldn't be finished") >= 0
				|| l.indexOf('failed to load') >= 0 || l.indexOf(' F DEBUG') >= 0);
			if (what == null)
				ok = show('$label (android: started on the device, running 6 s later, its log without an error)', running && bad.length == 0,
					(running ? '' : 'not running 6 s after it started\n') + bad.join('\n')) && ok;
			else
				ok = show('$label (android: $what flown on the device, its log without an error)', landed(log) == 'PASS' && bad.length == 0,
					(landed(log) != null ? '' : running ? 'no verdict after ${ANDROID_FLIGHT} s\n' : 'it ended without a verdict\n')
					+ bad.join('\n') + '\n' + log.split('\n').slice(-40).join('\n')) && ok;
		}
		Sys.putEnv('HXCPP_CONFIG', kept);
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
			case 'android': stepAndroid();
			case _: throw new ToolError('check: no step $name (there are ${STEPS.join(', ')})');
		}
	}

	// ---- the command ----

	/** The native platform hxcpp builds for here, as wgf.macro.Defines picks it (MSVC on Windows). **/
	static function nativePlatform():String {
		return switch Sys.systemName() {
			case 'Windows': 'windows-x64-msvc';
			case 'Mac': 'macos-arm64';
			case _: 'linux-x64';
		}
	}

	public static function run(args:Array<String>):Int {
		final home = Sys.getEnv('WGF_HOME');
		var hxcpp:Null<String> = null;
		var only = STEPS.copy();
		var i = 0;
		function value(flag:String):String {
			final v = args[++i];
			if (v == null)
				throw new ToolError('check: $flag requires a value');
			return v;
		}
		while (i < args.length) {
			switch args[i] {
				case '--hxcpp': hxcpp = value('--hxcpp');
				case '--only': only = value('--only').split(',').filter(s -> s != '');
				case '-h' | '--help':
					Sys.println('haxelib run libwgf check [--only ${STEPS.join(',')}] [--hxcpp <dir>], with WGF_HOME set');
					return 0;
				case other: throw new ToolError('check: what is $other? (--help)');
			}
			i++;
		}
		for (s in only)
			if (!STEPS.contains(s))
				throw new ToolError('check: no step $s (there are ${STEPS.join(', ')})');
		if (home == null || home == '')
			throw new ToolError('check: WGF_HOME names the libwgf to check against: an unpacked release of libwgf, or a libwgf checkout\'s dist/');
		final full = FileSystem.fullPath(Tool.userPath(home));
		// the builds, the games' tools, and the applications they start all read it
		Sys.putEnv('WGF_HOME', full);
		final check = new Check(Gen.root(), full, hxcpp == null ? null : Tool.userPath(hxcpp));
		final why = check.setUpRepo();
		if (why != null)
			throw new ToolError('check: $why');
		Sys.println('check: WGF_HOME ${check.home}, hxcpp ${check.hxcpp == null ? 'none' : check.hxcppVersion() + ' (' + check.hxcpp + ')'}');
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
