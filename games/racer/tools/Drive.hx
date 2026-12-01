import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

using StringTools;

/**
	Drive a lap of the racer by keyboard, for a recording build (-D wgf_record), when a hand isn't
	at the keys. Run under an X display (xvfb-run), it builds and starts the recording,
	reads the record build's telemetry from its log (Main.telemetry: the track's centerline
	once, then the car each frame), and presses and releases the arrow keys in the game's
	window with xdotool, as a player would. The recorder writes what reached the game; this
	only types. From games/racer:

	    WGF_HOME=<libwgf>/dist xvfb-run -a -s "-screen 0 1280x720x24" haxe -cp tools --run Drive autopilot/lap.autopilot

	--no-build flies the record build already in bin/native/ (made by an earlier run).

	It steers by pure pursuit toward a point ahead on the centerline (the turn rate it asks
	for against the car's own), holds the throttle, brakes before corners too tight for its
	speed, and quits the game (Escape) a second into lap 2. A lap recorded so is made an
	autopilot (expect), and bench, stream, and wall are cut from it.

	    haxe -cp tools --run Drive --race RECORDING autopilot/race.autopilot   a 3-lap recording made the race autopilot
	    haxe -cp tools --run Drive --bench autopilot/lap.autopilot             bench and stream again from the lap
	    haxe -cp tools --run Drive --wall autopilot/lap.autopilot LINE_FRAME   wall again from the lap

	The recording itself requires X and xdotool: it runs on Linux. The rest runs anywhere.
	Environment: WGF_HOME (the libwgf the record build links: its debug variant), RACER_LAPS (3 drives
	the whole race), RACER_GRIP and RACER_BRAKE (what the car can do, in m/s²),
	RACER_GIVE_UP (a frame to stop at), RACER_TRACE (a file for the telemetry and keys).
**/
class Drive {
	static function say(line:String):Void {
		Sys.println(line);
		Sys.stdout().flush();
	}

	static final LAPS = Std.parseInt(env('RACER_LAPS', '1')); // 3 drives the whole race, to its results (no expectations then)
	// what the car can do, for the speed a corner allows: its tires' sideways grip and its
	// brakes, in m/s² (the vehicle's, felt out by driving)
	static final GRIP = Std.parseFloat(env('RACER_GRIP', '7.0')); // 7: the kit's S-bends, taken cleanly
	static final BRAKE = Std.parseFloat(env('RACER_BRAKE', '5.5'));
	static inline final TOP = 80.0;

	static function env(name:String, fallback:String):String {
		final v = Sys.getEnv(name);
		return v == null || v == '' ? fallback : v;
	}

	static function wrap(a:Float):Float {
		while (a > Math.PI)
			a -= 2 * Math.PI;
		while (a < -Math.PI)
			a += 2 * Math.PI;
		return a;
	}

	/** The fastest speed the tires hold through `curvature` (1/m). **/
	static function cornerSpeed(curvature:Float):Float
		return curvature < 1e-4 ? TOP : Math.sqrt(GRIP / curvature);

	/** Python's str.split(): on runs of whitespace, none empty. **/
	static function words(s:String):Array<String>
		return [for (w in ~/\s+/g.split(s.trim())) if (w != '') w];

	static function frameOf(line:String):Int
		return Std.parseInt(words(line)[1]);

	static function readLines(path:String):Array<String> {
		final text = File.getContent(path);
		final lines = text.split('\n').map(l -> l.endsWith('\r') ? l.substr(0, l.length - 1) : l);
		if (lines.length > 0 && lines[lines.length - 1] == '')
			lines.pop();
		return lines;
	}

	static function writeLines(path:String, lines:Array<String>):Void
		File.saveContent(path, lines.join('\n') + '\n');

	/** Sorted by frame, stably: the inputs before the checks at a frame. **/
	static function byFrame(lines:Array<String>):Void
		haxe.ds.ArraySort.sort(lines, (a, b) -> frameOf(a) - frameOf(b));

	static function isTail(line:String):Bool
		return line.startsWith('#   ') || line.indexOf('the probes as the recording ended') >= 0;

	// ---- the drive ----

	static function xdotool(args:Array<String>):Void
		Sys.command('xdotool', args);

	static function drive(out:String, build:Bool):Int {
		final wgf = Sys.getEnv('WGF_HOME');
		if (build && (wgf == null || wgf == '')) {
			say('drive: WGF_HOME names the libwgf to build against (an unpacked release, or a checkout\'s dist/)');
			return 1;
		}
		final game = GenTrack.game();
		// the record build (build.native.hxml, -debug -D wgf_record), which writes what reached it to LIBWGF_AUTOPILOT_RECORD
		Sys.setCwd(game);
		if (build && Sys.command('haxe', ['build.native.hxml', '-debug', '-D', 'wgf_record']) != 0)
			return 1;
		final program = Path.join([game, 'bin', 'native', Sys.systemName() == 'Windows' ? 'Main-debug.exe' : 'Main-debug']); // hxcpp's name for a -debug build
		Sys.putEnv('LIBWGF_AUTOPILOT_RECORD', Path.normalize(Path.isAbsolute(out) ? out : Path.join([game, out])));
		final run = new Process(program, []);
		// its log, a line at a time, null at its end. With its output on pipes, libwgf's log and
		// the telemetry are all on stderr, and stdout doesn't have anything: stderr is read here, stdout
		// once the game has ended. Not from threads: on Haxe's interpreter a thread blocked
		// reading one pipe holds the others back, and the game, its pipe full, waits
		function next():Null<String> {
			try {
				return run.stderr.readLine();
			} catch (_:haxe.io.Eof) {
				return null;
			}
		}

		final track:Array<Array<Float>> = [];
		var keys:Keys = null;
		var hint = 0;
		var lastHeading:Null<Float> = null;
		var readyFrames = 0;
		var readyAt:Null<Int> = null; // the telemetry's frame the grid was first seen
		var pressedAt:Null<Int> = null;
		var finishedAt:Null<Int> = null;
		var lastPassed = 0;
		final tracePath = Sys.getEnv('RACER_TRACE');
		final trace = tracePath != null && tracePath != '' ? File.write(tracePath) : null; // the telemetry and keys, a frame a line
		var traced = false;
		final passes:Array<Array<Int>> = []; // (checkpoints passed, the autopilot frame it happened in)
		final giveUp = Std.parseInt(env('RACER_GIVE_UP', '100000'));
		while (true) {
			final line = next();
			if (line == null)
				break;
			if (line.indexOf('racer.track ') >= 0) {
				for (pair in words(line.split('racer.track ')[1])) {
					final xz = pair.split(',');
					track.push([Std.parseFloat(xz[0]), Std.parseFloat(xz[1])]);
				}
				continue;
			}
			if (line.indexOf('racer.tel ') < 0) {
				if (line.indexOf('wgf') >= 0)
					say(line);
				continue;
			}
			if (keys == null) {
				final p = new Process('xdotool', ['search', '--sync', '--name', 'Racer']);
				final wid = words(p.stdout.readAll().toString())[0];
				p.close();
				xdotool(['windowfocus', '--sync', wid]);
				keys = new Keys();
			}
			final f = words(line.substr(line.indexOf('racer.tel ') + 'racer.tel '.length));
			if (trace != null) {
				if (!traced)
					trace.writeString('track ' + [for (t in track) '${Py.repr(t[0])},${Py.repr(t[1])}'].join(' ') + '\n');
				traced = true;
				final down = [for (k in keys.down.keys()) k];
				down.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
				trace.writeString(f.join(' ') + ' ' + down.join(' ') + '\n');
			}
			final frame = Std.parseInt(f[0]), state = Std.parseInt(f[1]);
			final x = Std.parseFloat(f[2]), z = Std.parseFloat(f[3]), heading = Std.parseFloat(f[4]), speed = Std.parseFloat(f[5]);
			final passed = Std.parseInt(f[6]), lap = Std.parseInt(f[7]);
			if (passed != lastPassed) {
				say('drive: passed $passed lap $lap at telemetry frame $frame');
				passes.push([passed, frame]);
				lastPassed = passed;
			}
			if (state == 1 && readyAt == null)
				readyAt = frame;
			if (state == 1) { // ready: the throttle starts the countdown, and stays down through it
				// not on the grid's first frames: the recorder's frame 0 is where core's loads
				// ended, and the grid can come a frame later in a replay than it did here (the
				// sky, loading last, ends the loads), so a press at once could land before it
				readyFrames++;
				if (readyFrames >= 10) {
					if (!keys.down.exists('Up'))
						pressedAt = frame; // the anchor between the telemetry's frames and the recording's
					keys.set('Up', true);
				}
			}
			if (state == 4 && finishedAt == null) // the results: the race is over
				finishedAt = frame;
			if (state != 3 && state != 4)
				continue;
			if (lap >= LAPS + 1 && finishedAt == null) {
				finishedAt = frame;
				say('drive: lap ${lap - 1} done at frame $frame');
			}
			if (frame > giveUp && finishedAt == null)
				finishedAt = frame - 61;
			if (finishedAt != null && frame > finishedAt + 60) {
				keys.release();
				keys.tap('Escape');
				break;
			}

			final n = track.length;
			function dist2(i:Int):Float
				return (track[i][0] - x) * (track[i][0] - x) + (track[i][1] - z) * (track[i][1] - z);
			var best = hint, bestD = 1e18;
			for (k in -15...16) {
				final i = Py.mod(hint + k, n);
				final d = dist2(i);
				if (d < bestD) {
					best = i;
					bestD = d;
				}
			}
			if (bestD > 15 * 15) { // lost (far off the track): look along all of it
				best = 0;
				for (i in 1...n)
					if (dist2(i) < dist2(best))
						best = i;
			}
			hint = best;

			// pure pursuit, a point ahead by more as it goes faster (a sample every 2 m)
			final ahead = Std.int((5 + 0.3 * Math.max(speed, 0)) / 2);
			final target = track[(best + ahead) % n];
			final tx = target[0], tz = target[1];
			final err = wrap(Math.atan2(tx - x, tz - z) - heading);
			// pure pursuit's turn rate (the arc through the point ahead), and the car's own from
			// its last heading: the keys push the one toward the other, so it doesn't overshoot
			final dist = Math.max(Math.sqrt((tx - x) * (tx - x) + (tz - z) * (tz - z)), 1.0);
			final wantRate = 2 * Math.max(speed, 3) * Math.sin(err) / dist;
			final rate = lastHeading != null ? wrap(heading - lastHeading) * 60 : 0.0;
			lastHeading = heading;
			keys.set('Left', wantRate - rate > 0.04);
			keys.set('Right', wantRate - rate < -0.04);

			// the tightest curvature in the distance it takes to brake to it
			var limit = TOP;
			final reach = Std.int(Math.max(speed, 5) * 1.6 / 2) + 2;
			for (k in 1...reach) {
				final a = (best + k) % n, b = (best + k + 3) % n;
				final ha = Math.atan2(track[(a + 1) % n][0] - track[a][0], track[(a + 1) % n][1] - track[a][1]);
				final hb = Math.atan2(track[(b + 1) % n][0] - track[b][0], track[(b + 1) % n][1] - track[b][1]);
				final v = cornerSpeed(Math.abs(wrap(hb - ha)) / 6.0);
				// what it can still slow to by there, braking at BRAKE
				limit = Math.min(limit, Math.sqrt(v * v + 2 * BRAKE * 2 * k));
			}
			final braking = speed > limit + 0.5;
			keys.set('Up', !braking);
			keys.set('Down', braking);
		}
		if (keys != null)
			keys.release();
		if (trace != null)
			trace.close();
		while (true) {
			final line = next();
			if (line == null)
				break;
			say(line);
		}
		final rest = run.stdout.readAll().toString();
		if (rest != '')
			Sys.print(rest);
		final code = run.exitCode();
		run.close();
		if (code == 0 && passes.length > 0 && LAPS == 1)
			expect(out, passes, pressedAt, readyAt);
		else if (code == 0 && LAPS > 1)
			rebase(out, pressedAt, readyAt);
		return code;
	}

	// ---- what a recording is made into ----

	/**
		The recording's inputs counted from the grid's first frame, the replay's `at 1 wait
		racer.state >= 1`. The recorder counts from where core's loads ended, or from the first
		frame when none were in flight as it started -- and the racer's start loads its files as
		asset ensures, which core's count doesn't hold -- so the grid comes at a frame that takes
		real time to reach, and only it is the same point on every run. Each input after it keeps
		its distance from it; the lines at 0 (a pad's connection) stay. The recorder's own wait
		for the loads (`at 0 wait core.loading == 0`, written when some were in flight as it
		started) goes: the grid's wait takes its place, and the two can't both hold the count --
		the track streams as the car goes, so a replay's loads can end after its grid came, and
		the inputs would then land that many frames late (two, on a car still settling on its
		springs, were a lap that missed its checkpoints). Returns the shift taken off the
		recording's frames.
	**/
	public static function rebase(path:String, pressedAt:Int, readyAt:Int):Int {
		final lines = [
			for (l in readLines(path))
				if (l.indexOf('wait core.loading') < 0 && !l.startsWith("# its start's loads were in flight")) l
		];
		var firstKey = null;
		for (l in lines)
			if (l.startsWith('at ') && l.indexOf(' key ') >= 0 && (firstKey == null || frameOf(l) < firstKey))
				firstKey = frameOf(l);
		final ready = readyAt + (firstKey - pressedAt); // the grid's first frame, in the recording's count
		final shift = ready - 1;
		final out = [];
		for (line in lines) {
			var l = line;
			if (l.startsWith('at ')) {
				final first = l.indexOf(' '), second = l.indexOf(' ', first + 1);
				final frame = Std.parseInt(l.substring(first + 1, second));
				if (frame >= ready)
					l = 'at ${frame - shift} ${l.substr(second + 1)}';
			}
			out.push(l);
		}
		writeLines(path, out);
		return shift;
	}

	static inline final WINDOW = 6; // frames either side of a pass the expectations allow: the press's own latency

	/**
		The recording made a lap autopilot: a wait for the load at frame 1 (loading takes real
		time, and the inputs count frames), the driver's Escape taken out (the replay would quit
		before its end), and expectations from what the driver saw -- the start, each checkpoint
		passed in order at its frame, the lap's time in a window -- in frame order among the inputs.
	**/
	public static function expect(path:String, passes:Array<Array<Int>>, pressedAt:Int, readyAt:Int):Void {
		rebase(path, pressedAt, readyAt);
		final head = [], tail = [];
		var ats = [];
		for (line in readLines(path)) {
			if (line.startsWith('at ')) {
				if (line.indexOf('escape') < 0)
					ats.push(line);
			} else if (isTail(line))
				tail.push(line);
			else if (line.startsWith('# recorded by hand')) {
				for (l in [
					'# One lap, recorded by a -D wgf_record build (LIBWGF_AUTOPILOT_RECORD): the keys typed into the record',
					"# build's window by tools/Drive.hx (under Xvfb), every input as it reached the game.",
					'# Then (Drive.hx, expect): a wait for the load, the driver\'s Escape taken out, and',
					'# the expectations. Pad lines are the machine\'s own pad, as the recorder found it.'
				])
					head.push(l);
			} else
				head.push(line);
		}
		var end = 0;
		for (l in ats)
			if (l.endsWith(' end')) {
				end = frameOf(l);
				break;
			}
		ats = ats.filter(l -> !l.endsWith(' end'));
		ats.push('at 1 wait racer.state >= 1');
		ats.push('at 1 expect racer.state == 1');
		var firstKey:Null<Int> = null;
		for (l in ats)
			if (l.indexOf(' key ') >= 0 && (firstKey == null || frameOf(l) < firstKey))
				firstKey = frameOf(l);
		// the telemetry counts the application's frames from its first; the recording counts from
		// where core's loads ended: the start's press, in both, puts one on the other
		final shift = firstKey - pressedAt;
		final passes = [for (p in passes) [p[0], p[1] + shift]]; // (rebased: the press lands on its own frame)
		for (l in [
			'at ${firstKey + 1} expect racer.state == 2',
			'at ${firstKey + 200} expect racer.state == 3',
			'at ${firstKey + 200} expect racer.gantry == "LAP 1 / 3"', // the start gantry's board
			// the mirror and the speed effect: neither on the grid; the mirror drawn while racing,
			// its pixels read back a second in (DONE in a browser, FAILED headless: either is an
			// answer, 0 is none); the effect near its full strength at the line
			'at ${firstKey - 1} expect racer.mirror == 0',
			'at ${firstKey - 1} expect racer.effect == 0',
			'at ${firstKey + 200} expect racer.mirror == 1',
			'at ${firstKey + 300} expect racer.mirror_read >= 2',
			'at ${firstKey + 300} expect racer.mirror_seen != 0'
		])
			ats.push(l);
		final count = 8;
		for (p in passes) {
			final n = p[0], f = p[1];
			ats.push('at ${f - WINDOW} expect racer.passed == ${n - 1}');
			ats.push('at ${f + WINDOW} expect racer.passed == $n');
			ats.push('at ${f + WINDOW} expect racer.checkpoint == ${Py.mod(n, count)}');
		}
		final lineFrame = passes[passes.length - 1][1];
		// the lap as the game timed it (from the start, standing): the recorder's last probe values
		final best = [for (l in tail) if (l.indexOf('racer.best ==') >= 0) Std.parseFloat(l.split('==')[1].trim())];
		final lap = best.length > 0 ? best[0] : (passes[passes.length - 1][1] - passes[0][1]) / 60;
		for (l in [
			'at ${lineFrame - WINDOW} expect racer.lap == 1',
			'at ${lineFrame - WINDOW} expect racer.effect > 0.5',
			'at ${lineFrame + WINDOW} expect racer.lap == 2',
			'at ${lineFrame + WINDOW} expect racer.best > ${Py.fixed(lap - 1.5, 0)}',
			'at ${lineFrame + WINDOW} expect racer.best < ${Py.fixed(lap + 1.5, 0)}',
			'at ${lineFrame + WINDOW} expect racer.gantry == "LAP 2 / 3"',
			'at $end expect racer.grass == 0',
			'at $end end'
		])
			ats.push(l);
		byFrame(ats);
		writeLines(path, head.concat(ats).concat(tail));
		say('drive: $path: ${passes.length} checkpoints expected, a lap of ${Py.fixed(lap, 2)}s');
		if (Path.withoutDirectory(path) == 'lap.autopilot') {
			bench(path);
			stream(path);
			wall(path, lineFrame);
		}
	}

	static inline final BENCH_FRAMES = 600;

	/**
		The benchmark autopilot beside the lap: its first BENCH_FRAMES frames (the start, the
		first straight and corners), for frame timing.
	**/
	public static function bench(lapPath:String):Void {
		final out = [
			'wgf-autopilot 1',
			'# The benchmark run for frame timing: the lap',
			'# (lap.autopilot) cut at frame $BENCH_FRAMES, the start and the first two checkpoints. Of the lap\'s',
			'# stretches the start is within 15% of the busiest (the one at checkpoints 4 and 5, 1,300',
			"# frames in), which a software renderer can't reach within the frames step's time.",
			'# Cut again from lap.autopilot when the lap is re-recorded (tools/Drive.hx does, as it records).'
		];
		for (line in readLines(lapPath))
			if (line.startsWith('seed '))
				out.push(line);
			else if (line.startsWith('at ') && frameOf(line) < BENCH_FRAMES && !line.endsWith(' end'))
				out.push(line);
		out.push('at $BENCH_FRAMES end');
		final dest = Path.join([Path.directory(lapPath), 'bench.autopilot']);
		writeLines(dest, out);
		say('drive: $dest: the lap\'s first $BENCH_FRAMES frames');
	}

	static inline final COUNTDOWN_FRAMES = 180; // the start's press to the race: Main's countdown, 3 s of ticks

	/**
		The streaming autopilot beside the lap: the lap, with `log streaming` where its race
		starts, and the track's streaming expected: sections still to come as the race starts,
		every one ready before the car reached it, and all of them in by the lap's end.
	**/
	public static function stream(lapPath:String):Void {
		final lines = readLines(lapPath);
		var press = 0;
		for (l in lines)
			if (l.startsWith('at ') && l.endsWith(' key down up')) {
				press = frameOf(l);
				break;
			}
		final start = press + COUNTDOWN_FRAMES;
		final head = [
			'wgf-autopilot 1',
			"# The lap (lap.autopilot) with its track streaming in: `log streaming` where the race",
			"# starts, what libwgf's tools/check_racer_stream.py measured the frames from, on a slow",
			'# network and from the cache; sections still to come then, and each ready before the car',
			'# reaches it. Written by tools/Drive.hx with the lap: write it again when the lap is.'
		];
		final ats = [], tail = [];
		var end = 0;
		for (line in lines) {
			if (line.startsWith('at ')) {
				if (line.endsWith(' end'))
					end = frameOf(line);
				else
					ats.push(line);
			} else if (line.startsWith('seed '))
				head.push(line);
			else if (isTail(line))
				tail.push(line);
		}
		for (l in [
			'at $start log streaming', 'at $start expect racer.state == 3', 'at $start expect racer.stream_pending_at_start >= 1',
			'at $end expect racer.stream_late == 0', 'at $end expect racer.stream_pending == 0', 'at $end end'
		])
			ats.push(l);
		byFrame(ats);
		final dest = Path.join([Path.directory(lapPath), 'stream.autopilot']);
		writeLines(dest, head.concat(ats).concat(tail));
		say('drive: $dest: the lap, streaming from frame $start');
	}

	/**
		The barrier test beside the lap (Rob's playtest: a car rolled over a barrier and was
		stuck outside the track): the lap flown to the last straight, the car flat out (30 m/s and
		more), then steered into the barrier on its right. The barrier holds it on the track,
		upright; the recover key (T) puts it back at the last checkpoint, facing along the track,
		at once. Then, from there, it is driven into the barrier again and held against it, not
		moving with the throttle down: put back by itself within a couple of seconds.
	**/
	public static function wall(lapPath:String, lineFrame:Int):Void {
		final cut = lineFrame - 40; // two-thirds of a second before the line: down the straight, fast
		final out = [
			'wgf-autopilot 1',
			"# The barrier test: the lap (lap.autopilot) to its last straight, then hard right into",
			"# the barrier at over 30 m/s. The car stays on the track and upright (the barriers",
			"# collide taller than they're drawn); the recover key (T) puts it back; then, driven",
			'# into the barrier again and held there, it is put back by itself. Written by',
			'# tools/Drive.hx with the lap.'
		];
		final held = new Map<String, Bool>();
		for (line in readLines(lapPath)) {
			if (line.startsWith('seed '))
				out.push(line);
			else if (line.startsWith('at ') && line.indexOf(' expect ') < 0 && !line.endsWith(' end')) {
				final w = words(line);
				if (Std.parseInt(w[1]) >= cut)
					continue;
				out.push(line);
				if (w[2] == 'key') {
					if (w[3] == 'down')
						held[w[4]] = true;
					else
						held.remove(w[4]);
				}
			}
		}
		final keys = [for (k in held.keys()) k];
		keys.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		for (k in keys)
			if (k != 'up' && k != 'right')
				out.push('at $cut key up $k');
		if (!held.exists('up'))
			out.push('at $cut key down up');
		for (l in [
			'at $cut expect racer.speed > 28', 'at $cut key down right',
			'at ${cut + 150} expect racer.farthest > 9', // it hit the barrier
			'at ${cut + 150} expect racer.farthest < 11', // and stayed inside it
			'at ${cut + 150} expect racer.upright > 0.9', 'at ${cut + 150} key up right', 'at ${cut + 150} key tap t',
			'at ${cut + 150} expect racer.recoveries == 1', 'at ${cut + 150} expect racer.across < 0.5',
			'at ${cut + 150} expect racer.across > -0.5', 'at ${cut + 151} expect racer.speed < 1',
			'at ${cut + 160} key down right', // into the barrier again, slowly, and held there
			'at ${cut + 760} expect racer.recoveries >= 2', // stuck there: put back by itself
			'at ${cut + 760} expect racer.farthest < 11', 'at ${cut + 760} expect racer.upright > 0.9', 'at ${cut + 760} end'
		])
			out.push(l);
		final dest = Path.join([Path.directory(lapPath), 'wall.autopilot']);
		writeLines(dest, out);
		say('drive: $dest: into the barrier at frame $cut');
	}

	/**
		A RACER_LAPS=3 recording made the race autopilot: the driver's Escape out, a wait for the
		grid, the results expected (4 laps begun, 25 checkpoints, the best lap in a window about
		the recorder's own), a screenshot of them, and Race again by Enter.
	**/
	public static function race(recorded:String, dest:String):Void {
		final head = [
			'wgf-autopilot 1',
			'# The whole race, three laps, recorded by a -D wgf_record build (tools/Drive.hx',
			"# typing into the record build's window: RACER_LAPS=3), then the results and Race",
			'# again by Enter (`Drive --race RECORDING autopilot/race.autopilot`). Long: in a',
			'# browser its default timeout grows with its frames.'
		];
		final ats = [], tail = [];
		var end = 0;
		for (line in readLines(recorded)) {
			if (line.startsWith('wgf-autopilot') || line.startsWith('# recorded by hand'))
				continue;
			if (line.startsWith('at ')) {
				if (line.indexOf('escape') >= 0)
					continue;
				if (line.endsWith(' end')) {
					end = frameOf(line);
					continue;
				}
				ats.push(line);
			} else if (isTail(line))
				tail.push(line);
			else
				head.push(line);
		}
		final best = [for (l in tail) if (l.indexOf('racer.best ==') >= 0) Std.parseFloat(l.split('==')[1].trim())][0];
		for (l in [
			'at 1 wait racer.state >= 1', 'at $end expect racer.state == 4', 'at $end expect racer.lap == 4',
			'at $end expect racer.passed == 25', 'at $end expect racer.best > ${Py.fixed(best - 1.5, 1)}',
			'at $end expect racer.best < ${Py.fixed(best + 1.5, 1)}', 'at $end expect racer.gantry == "FINISH"',
			'at $end expect racer.mirror == 0', 'at $end expect racer.effect == 0', 'at ${end + 30} screenshot results',
			'at ${end + 40} key tap enter', 'at ${end + 42} expect racer.state == 2', 'at ${end + 42} expect racer.lap == 1',
			'at ${end + 42} expect racer.passed == 0', 'at ${end + 42} expect racer.gantry == "LAP 1 / 3"', 'at ${end + 50} end'
		])
			ats.push(l);
		byFrame(ats);
		writeLines(dest, head.concat(ats).concat(tail));
		say('drive: $dest: the race, its best lap ${Py.fixed(best, 2)}s');
	}

	static function main() {
		final args = Sys.args();
		switch args[0] {
			case '--race': // a 3-lap recording made the race autopilot
				race(args[1], args[2]);
			case '--bench': // the benchmark and stream autopilots again from a lap already recorded
				bench(args[1]);
				stream(args[1]);
			case '--wall': // the wall autopilot again: the lap, and its line's frame
				wall(args[1], Std.parseInt(args[2]));
			case '--expect': // a lap recording made the lap autopilot, from its telemetry's numbers (tests)
				final passes = [for (p in args[4].split(';')) [for (v in p.split(',')) Std.parseInt(v)]];
				expect(args[1], passes, Std.parseInt(args[2]), Std.parseInt(args[3]));
			case _:
				// --no-build: fly the record build already in bin/native
				final build = !args.contains('--no-build');
				final rest = args.filter(a -> a != '--no-build');
				Sys.exit(drive(rest.length > 0 ? rest[0] : 'autopilot/lap.autopilot', build));
		}
	}
}

/** The keys held down in the game's window, pressed and released with xdotool. **/
class Keys {
	public final down = new Map<String, Bool>();

	public function new() {}

	public function set(key:String, isDown:Bool):Void {
		if (isDown == down.exists(key))
			return;
		Sys.command('xdotool', [isDown ? 'keydown' : 'keyup', key]);
		if (isDown)
			down[key] = true;
		else
			down.remove(key);
	}

	public function tap(key:String):Void
		Sys.command('xdotool', ['key', key]);

	public function release():Void
		for (key in [for (k in down.keys()) k])
			set(key, false);
}
