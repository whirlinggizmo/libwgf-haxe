package tools;

using StringTools;

/** A value read from a dump: a number, a tuple of numbers, or text. **/
enum Value {
	Num(v:Float);
	Tuple(v:Array<Float>);
	Text(v:String);
}

/** An actor in a dump: its path, its dump's lines, its components' values, its behaviors. **/
typedef Actor = {
	path:String,
	lines:Array<String>,
	values:Map<String, Value>,
	behaviors:Array<String>
}

/** A frame's actors, with the probes then and the JS expressions' values. **/
class World {
	public final actors:Array<Actor> = [];
	public var probes:Null<Map<String, Value>>;
	public var js:Null<Map<String, Value>>;

	public function new() {}
}

/**
	What `haxelib run libwgf watch` and `inspect` read: an autopilot's dumps of the ecs's world (a
	scene file's text for each frame dumped), with the probes and any JS expressions evaluated then,
	parsed into actors and their components' values, selected, and summed up as text. A port of
	libwgf's tools/dumps.py, which states the format; the dump lines are the contract.

	A selector names actors as the dump has them: a path (world/player; with * ? or [ a pattern),
	@<behavior> (every actor with that behavior), or * (every actor). A key names a value:
	<component>.<field> (transform.position), a number of a list by .x .y .z .w or its index
	(transform.position.x, shape2d.polygon.3), count (how many actors matched), up, up.x, up.y,
	up.z (the actor's up direction from its rotation), tilt (degrees between its up and the
	world's), speed (units a second between samples, 60 frames a second), or js:<expression> (a
	JS run's, evaluated as each world dump starts). probe.<name> reads a probe from a log of a
	libwgf whose dumps logged the probes.
**/
class Dumps {
	static inline final DUMP = 'wgf_autopilot: DUMP ecs';
	static inline final PROBES = 'wgf_autopilot: DUMP probes';
	static inline final JS = 'wgf_autopilot: DUMP js| ';
	/** A probes dump's start, which libwgf's autopilot logged before its dumps were the world alone. **/
	public static inline final PROBES_BEGIN = 'wgf_autopilot: DUMP probes BEGIN at frame ';
	static final OPS = ['==', '!=', '<', '<=', '>', '>='];
	static final AXES = ['x' => 0, 'y' => 1, 'z' => 2, 'w' => 3];

	/**
		Returns an autopilot that flies `base` (an autopilot's text, or null) with a dump after
		each of `frames`, and ends after the last. The base's own end, dumps, and screenshots are
		left out.
	**/
	public static function autopilot(base:Null<String>, frames:Array<Int>):String {
		final lines = ['wgf-autopilot 1'];
		final given = base == null ? [] : base.replace('\r\n', '\n').split('\n');
		if (given.length > 0 && given[given.length - 1] == '')
			given.pop(); // the newline ending the last line
		if (given.length > 1)
			for (line in given.slice(1)) {
				final words = words(line.split('#')[0]);
				if (words.length >= 3 && words[0] == 'at' && ['end', 'dump', 'screenshot'].contains(words[2]))
					continue;
				lines.push(line);
			}
		for (frame in frames)
			lines.push('at $frame dump');
		lines.push('at ${frames[frames.length - 1] + 1} end');
		return lines.join('\n') + '\n';
	}

	static function words(text:String):Array<String>
		return [for (w in ~/\s+/g.split(text.trim())) if (w != '') w];

	/** Returns `text` as a number, as Python's float() reads it, or null. **/
	public static function parseNumber(text:String):Null<Float> {
		final t = text.trim().toLowerCase();
		if (~/^[+-]?(inf|infinity)$/.match(t))
			return t.startsWith('-') ? Math.NEGATIVE_INFINITY : Math.POSITIVE_INFINITY;
		if (~/^[+-]?nan$/.match(t))
			return Math.NaN;
		if (!~/^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)(e[+-]?[0-9]+)?$/.match(t))
			return null;
		return Std.parseFloat(t);
	}

	/** Returns a scene file's value: a list of numbers, a truth as 1 or 0, else the text itself. **/
	static function valueOf(text:String):Value {
		if (text == 'true' || text == 'false')
			return Tuple([text == 'true' ? 1.0 : 0.0]);
		final out = [];
		for (part in text.split(',')) {
			final n = parseNumber(part);
			if (n == null)
				return Text(text);
			out.push(n);
		}
		return Tuple(out);
	}

	/** Returns a JS expression's value from its dump line; an exception as '!<why>'. **/
	static function jsValue(text:String):Value {
		if (text.startsWith('!'))
			return Text(text);
		final value:Dynamic = try haxe.Json.parse(text) catch (_) return Text(text);
		if (Std.isOfType(value, Bool))
			return Num(value ? 1.0 : 0.0);
		if (Std.isOfType(value, Float) || Std.isOfType(value, Int))
			return Num(value);
		if (Std.isOfType(value, Array)) {
			final list:Array<Dynamic> = value;
			if (list.length > 0 && Lambda.foreach(list, v -> !Std.isOfType(v, Bool) && (Std.isOfType(v, Float) || Std.isOfType(v, Int))))
				return Tuple([for (v in list) (v : Float)]);
		}
		return Std.isOfType(value, String) ? Text(value) : Text(haxe.Json.stringify(value));
	}

	/** Splits a line as a POSIX shell does (Python's shlex.split), or returns null for an open quote. **/
	public static function shlex(text:String):Null<Array<String>> {
		final out = [];
		var word = new StringBuf(), inWord = false, quote = 0, i = 0;
		while (i < text.length) {
			final c = text.fastCodeAt(i);
			if (quote == "'".code) {
				if (c == quote)
					quote = 0;
				else
					word.addChar(c);
			} else if (quote == '"'.code) {
				if (c == quote)
					quote = 0;
				else if (c == '\\'.code && i + 1 < text.length && '\\"$`\n'.indexOf(text.charAt(i + 1)) >= 0)
					word.addChar(text.fastCodeAt(++i));
				else
					word.addChar(c);
			} else if (c == ' '.code || c == '\t'.code || c == '\n'.code || c == '\r'.code) {
				if (inWord)
					out.push(word.toString());
				word = new StringBuf();
				inWord = false;
			} else {
				inWord = true;
				if (c == "'".code || c == '"'.code)
					quote = c;
				else if (c == '\\'.code && i + 1 < text.length)
					word.addChar(text.fastCodeAt(++i));
				else
					word.addChar(c);
			}
			i++;
		}
		if (quote != 0)
			return null;
		if (inWord)
			out.push(word.toString());
		return out;
	}

	/** Returns the string a JSON string at `text`'s start holds, and the index after it, or null. **/
	static function leadingJsonString(text:String):Null<{value:String, end:Int}> {
		if (!text.startsWith('"'))
			return null;
		var i = 1;
		while (i < text.length) {
			final c = text.fastCodeAt(i);
			if (c == '\\'.code)
				i += 2;
			else if (c == '"'.code) {
				final value:Dynamic = try haxe.Json.parse(text.substr(0, i + 1)) catch (_) return null;
				return {value: value, end: i + 1};
			} else
				i++;
		}
		return null;
	}

	static function last(found:Map<Int, World>):World {
		var top = null;
		for (frame in found.keys())
			if (top == null || frame > top)
				top = frame;
		return found[top];
	}

	/** Returns the autopilot's verdict, the text after the last "wgf_autopilot: PASS" or "FAIL", or null. **/
	public static function verdict(output:String):Null<String> {
		var found = null;
		for (line in output.split('\n'))
			for (word in ['PASS', 'FAIL']) {
				final i = line.indexOf('wgf_autopilot: ' + word);
				if (i >= 0)
					found = line.substr(i + 'wgf_autopilot: '.length).trim();
			}
		return found;
	}

	/** Returns the frames of `found`, in order. **/
	public static function frames<T>(found:Map<Int, T>):Array<Int> {
		final out = [for (f in found.keys()) f];
		out.sort((a, b) -> a - b);
		return out;
	}

	/** Returns each dump in a run's output, by frame. **/
	public static function worlds(output:String):Map<Int, World> {
		final found = new Map<Int, World>();
		var frame:Null<Int> = null;
		var actor:Null<Actor> = null;
		var any = false;
		for (raw in output.split('\n')) {
			final line = raw.endsWith('\r') ? raw.substr(0, raw.length - 1) : raw;
			if (line.indexOf(DUMP + ' BEGIN at frame ') >= 0) {
				frame = Std.parseInt(line.substr(line.lastIndexOf(' ') + 1));
				if (frame == null)
					continue;
				if (!found.exists(frame))
					found[frame] = new World();
				any = true;
				continue;
			}
			final p = line.indexOf(PROBES_BEGIN);
			if (p >= 0) {
				final f = Std.parseInt(words(line.substr(p + PROBES_BEGIN.length))[0]);
				if (f == null)
					continue;
				if (!found.exists(f))
					found[f] = new World();
				found[f].probes = [];
				any = true;
				frame = null;
				continue;
			}
			final j = line.indexOf(JS);
			if (j >= 0 && any) {
				final text = line.substr(j + JS.length);
				final head = leadingJsonString(text);
				if (head == null)
					continue;
				final world = last(found);
				if (world.js == null)
					world.js = [];
				world.js[head.value] = jsValue(text.substr(head.end).trim());
				continue;
			}
			final q = line.indexOf(PROBES + '| ');
			if (q >= 0 && any) {
				final rest = line.substr(q + PROBES.length + 2);
				final space = rest.indexOf(' ');
				final name = space < 0 ? rest : rest.substr(0, space), value = space < 0 ? '' : rest.substr(space + 1);
				final world = last(found);
				if (world.probes != null) {
					final n = parseNumber(value);
					world.probes[name] = value.startsWith('"') ? Text(stripQuotes(value)) : n != null ? Num(n) : Text(value);
				}
				continue;
			}
			final d = line.indexOf(DUMP + '| ');
			if (frame == null || d < 0)
				continue;
			final text = line.substr(d + DUMP.length + 2);
			if (text.startsWith('actor')) {
				final w = shlex(text);
				actor = {path: w != null && w.length > 1 ? w[1] : '', lines: [text], values: [], behaviors: []};
				found[frame].actors.push(actor);
				continue;
			}
			if (actor == null || !text.startsWith('    ')) {
				if (text.trim() == 'end')
					actor = null;
				continue;
			}
			actor.lines.push(text);
			final w = shlex(text.trim());
			if (w == null || w.length == 0)
				continue;
			final component = w[0];
			for (word in w.slice(1)) {
				final eq = word.indexOf('=');
				if (eq < 0)
					continue;
				final field = word.substr(0, eq), raw = word.substr(eq + 1);
				actor.values['$component.$field'] = valueOf(raw);
				if (component == 'behavior' && field == 'name')
					actor.behaviors.push(raw);
			}
		}
		return found;
	}

	static function stripQuotes(text:String):String {
		var s = text;
		while (s.startsWith('"'))
			s = s.substr(1);
		while (s.endsWith('"'))
			s = s.substr(0, s.length - 1);
		return s;
	}

	/** Returns a regular expression matching what a shell pattern does (Python's fnmatchcase). **/
	static function glob(pattern:String):EReg {
		final out = new StringBuf();
		var i = 0;
		while (i < pattern.length) {
			final c = pattern.charAt(i++);
			switch c {
				case '*': out.add('.*');
				case '?': out.add('.');
				case '[':
					final close = pattern.indexOf(']', i + (pattern.charAt(i) == '!' ? 2 : 1));
					if (close < 0) {
						out.add('\\[');
					} else {
						var set = pattern.substring(i, close);
						if (set.startsWith('!'))
							set = '^' + set.substr(1);
						else if (set.startsWith('^'))
							set = '\\' + set;
						out.add('[' + set.replace('\\', '\\\\') + ']');
						i = close + 1;
					}
				default:
					out.add(~/[.+^$(){}|\\\/\]]/.match(c) ? '\\' + c : c);
			}
		}
		return new EReg('^' + out.toString() + '$', 's');
	}

	static function matches(actor:Actor, selector:String):Bool {
		if (selector == '*')
			return true;
		if (selector.startsWith('@'))
			return actor.behaviors.contains(selector.substr(1));
		if (isPattern(selector))
			return glob(selector).match(actor.path);
		return actor.path == selector;
	}

	static function isPattern(selector:String):Bool
		return selector.indexOf('*') >= 0 || selector.indexOf('?') >= 0 || selector.indexOf('[') >= 0;

	public static function select(world:World, selector:String):Array<Actor>
		return [for (a in world.actors) if (matches(a, selector)) a];

	/** Returns the actor's up direction, from its rotation as wgf_quat_from_euler makes it, or null. **/
	static function upOf(actor:Actor):Null<Array<Float>> {
		final r = switch actor.values['transform.rotation'] {
			case Tuple(v) if (v.length >= 3): v;
			case _: return null;
		}
		final cx = Math.cos(r[0] / 2), sx = Math.sin(r[0] / 2);
		final cy = Math.cos(r[1] / 2), sy = Math.sin(r[1] / 2);
		final cz = Math.cos(r[2] / 2), sz = Math.sin(r[2] / 2);
		final x = sx * cy * cz - cx * sy * sz;
		final y = cx * sy * cz + sx * cy * sz;
		final z = cx * cy * sz - sx * sy * cz;
		final w = cx * cy * cz + sx * sy * sz;
		// (0, 1, 0) turned by the quaternion: the matrix's second column
		return [2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x)];
	}

	/** Returns the actor's value for `key`, or null where it doesn't have one. **/
	static function read(actor:Actor, key:String):Null<Value> {
		if (key == 'up' || key.startsWith('up.') || key == 'tilt') {
			final up = upOf(actor);
			if (up == null)
				return null;
			if (key == 'tilt')
				return Num(Math.acos(Math.max(-1.0, Math.min(1.0, up[1]))) * 180 / Math.PI);
			if (key == 'up')
				return Tuple(up);
			final axis = AXES[key.substr(3)];
			return Num(up[axis == null ? 0 : axis]);
		}
		var parts = key.split('.');
		if (parts.length < 2)
			return null;
		var index:Null<Int> = null;
		if (parts.length >= 3) {
			final tail = parts[parts.length - 1];
			index = AXES.exists(tail) ? AXES[tail] : ~/^[0-9]+$/.match(tail) ? Std.parseInt(tail) : null;
			if (index != null)
				parts = parts.slice(0, parts.length - 1);
		}
		return switch actor.values[parts.join('.')] {
			case null: null;
			case Text(t): Text(t);
			case Tuple(v) if (index == null): v.length == 1 ? Num(v[0]) : Tuple(v);
			case Tuple(v): index < v.length ? Num(v[index]) : null;
			case Num(v): Num(v);
		}
	}

	/** Returns a probe's value (probe.<name>), or a JS expression's (js:<expression>). **/
	static function probe(world:World, key:String):Null<Value> {
		if (key.startsWith('js:'))
			return world.js == null ? null : world.js[key.substr(3)];
		return world.probes == null ? null : world.probes[key.substr('probe.'.length)];
	}

	/** Returns whether a key is the run's, not an actor's: a probe or a JS expression. **/
	public static function globalKey(key:String):Bool
		return key.startsWith('probe.') || key.startsWith('js:');

	/** Returns one actor's speed at each frame: its distance from the sample before, over the time between them. **/
	static function speeds(found:Map<Int, World>, selector:String):Map<Int, Array<Null<Value>>> {
		final out = new Map<Int, Array<Null<Value>>>();
		var before:Null<{frame:Int, place:Array<Float>}> = null;
		for (frame in frames(found)) {
			final actors = select(found[frame], selector);
			final place = actors.length == 1 ? switch actors[0].values['transform.position'] {
				case Tuple(v): v;
				case _: null;
			} : null;
			final here = place != null ? {frame: frame, place: place} : null;
			var value:Null<Value> = null;
			if (here != null && before != null) {
				final seconds = (frame - before.frame) / 60;
				if (seconds > 0) {
					var sum = 0.0;
					for (i in 0...Std.int(Math.min(3, Math.min(here.place.length, before.place.length))))
						sum += (here.place[i] - before.place[i]) * (here.place[i] - before.place[i]);
					value = Num(Math.sqrt(sum) / seconds);
				}
			}
			out[frame] = actors.length > 0 ? [value] : [];
			before = here;
		}
		return out;
	}

	/** Returns the values of `key` at each frame: one an actor matched (count: how many; a probe: its value). **/
	static function series(found:Map<Int, World>, selector:String, key:String):Map<Int, Array<Null<Value>>> {
		if (key == 'speed')
			return speeds(found, selector);
		final out = new Map<Int, Array<Null<Value>>>();
		for (frame in frames(found)) {
			if (globalKey(key)) {
				out[frame] = [probe(found[frame], key)];
				continue;
			}
			final actors = select(found[frame], selector);
			// a count is a whole number, shown but not summed up as a measure (as dumps.py does)
			out[frame] = key == 'count' ? [Text(Std.string(actors.length))] : [for (a in actors) read(a, key)];
		}
		return out;
	}

	/** Returns `<key> <op> <value>` as its parts; the key may have spaces (a js: expression). **/
	public static function condition(text:String):{key:String, op:String, wanted:Value} {
		final m = ~/^\s*(.+?)\s+(\S+)\s+(\S+)\s*$/;
		if (!m.match(text) || !OPS.contains(m.matched(2)))
			throw new tools.Api.ToolError('watch: a condition is "<key> <op> <value>", the op one of ${OPS.join(' ')}: "$text"');
		final n = parseNumber(m.matched(3));
		return {key: m.matched(1), op: m.matched(2), wanted: n != null ? Num(n) : Text(stripQuotes(m.matched(3)))};
	}

	static function compare<T>(a:T, b:T, op:String):Bool
		return switch op {
			case '==': a == b;
			case '!=': a != b;
			case '<': Reflect.compare(a, b) < 0;
			case '<=': Reflect.compare(a, b) <= 0;
			case '>': Reflect.compare(a, b) > 0;
			case _: Reflect.compare(a, b) >= 0;
		}

	static function holds(value:Null<Value>, op:String, wanted:Value):Bool
		return switch [value, wanted] {
			case [null, _] | [Tuple(_), _]: false;
			case [Num(a), Num(b)]: compare(a, b, op);
			case [Text(a), Text(b)]: compare(a, b, op);
			case [a, b]: compare(fmt(a), fmt(b), op);
		}

	/** Returns `v` as Python's '%.6g' writes it. **/
	public static function g6(v:Float):String {
		if (Math.isNaN(v))
			return 'nan';
		if (!Math.isFinite(v))
			return v > 0 ? 'inf' : '-inf';
		if (v == 0)
			return 1 / v < 0 ? '-0' : '0';
		final sign = v < 0 ? '-' : '';
		final a = Math.abs(v);
		var exp = Math.floor(Math.log(a) / Math.log(10));
		var n = Math.fround(a * Math.pow(10, 5 - exp));
		if (n >= 1e6) {
			exp++;
			n = Math.fround(a * Math.pow(10, 5 - exp));
		} else if (n < 1e5) {
			exp--;
			n = Math.fround(a * Math.pow(10, 5 - exp));
		}
		var digits = Std.string(Std.int(n));
		if (digits.length > 6) { // rounded up to the next power of ten
			exp++;
			digits = digits.substr(0, 6);
		}
		if (exp < -4 || exp >= 6) {
			var mant = digits.charAt(0) + '.' + digits.substr(1);
			mant = ~/\.?0+$/.replace(mant, '');
			final e = Std.int(Math.abs(exp));
			return sign + mant + 'e' + (exp < 0 ? '-' : '+') + (e < 10 ? '0' : '') + e;
		}
		var text = exp >= 0 ? digits.substr(0, exp + 1) + '.' + digits.substr(exp + 1) : '0.' + [for (_ in 0...(-exp - 1)) '0'].join('') + digits;
		if (text.indexOf('.') >= 0)
			text = ~/\.?0+$/.replace(text, '');
		return sign + text;
	}

	public static function fmt(value:Null<Value>):String
		return switch value {
			case null: '-';
			case Num(v): g6(v);
			case Tuple(v): '(' + [for (x in v) g6(x)].join(', ') + ')';
			case Text(t): t;
		}

	static function same(a:Null<Value>, b:Null<Value>):Bool
		return fmt(a) == fmt(b) && (a == null) == (b == null);

	static function numberOf(v:Null<Value>):Null<Float>
		return switch v {
			case Num(n): n;
			case _: null;
		}

	/** Returns lines describing one key's series: per actor when `single`, else across the matched ones. **/
	static function summary(values:Map<Int, Array<Null<Value>>>, single:Bool):Array<String> {
		final fs = frames(values);
		final lines = [];
		if (single) {
			final present = [for (f in fs) if (values[f].length > 0 && values[f][0] != null) {frame: f, value: values[f][0]}];
			lines.push('  present in ${present.length} of ${fs.length} frame(s) sampled (${fs[0]} to ${fs[fs.length - 1]})');
			if (present.length == 0)
				return lines;
			final first = present[0], end = present[present.length - 1];
			lines.push('  first ${fmt(first.value)} at ${first.frame}, last ${fmt(end.value)} at ${end.frame}');
			final numbers = [for (p in present) if (numberOf(p.value) != null) {frame: p.frame, n: numberOf(p.value)}];
			if (numbers.length > 0)
				lines.push(spread(numbers, ''));
			final changes = [for (i in 1...present.length) if (!same(present[i].value, present[i - 1].value)) '${present[i].frame}: ${fmt(present[i - 1].value)} -> ${fmt(present[i].value)}'];
			final shown = changes.slice(0, 6).join(', ');
			final more = changes.length > 6 ? ' (and ${changes.length - 6} more)' : '';
			lines.push('  changed ${changes.length} time(s)' + (changes.length > 0 ? ': $shown$more' : ''));
			return lines;
		}
		final counts = [for (f in fs) values[f].length];
		var low = counts[0], high = counts[0];
		for (c in counts) {
			if (c < low) low = c;
			if (c > high) high = c;
		}
		lines.push('  matched $low to $high actor(s) a frame, over ${fs.length} frame(s) (${fs[0]} to ${fs[fs.length - 1]})');
		final numbers = [for (f in fs) for (v in values[f]) if (numberOf(v) != null) {frame: f, n: numberOf(v)}];
		if (numbers.length > 0)
			lines.push(spread(numbers, 'across them: '));
		return lines;
	}

	static function spread(numbers:Array<{frame:Int, n:Float}>, lead:String):String {
		var low = numbers[0], high = numbers[0], sum = 0.0;
		for (p in numbers) {
			if (p.n < low.n) low = p;
			if (p.n > high.n) high = p;
			sum += p.n;
		}
		return '  ${lead}min ${g6(low.n)} at ${low.frame}, max ${g6(high.n)} at ${high.frame}, mean ${g6(sum / numbers.length)}';
	}

	/** Returns up to `rows` frames, evenly spread, a line each: the frame, then each key's value (one actor) or mean (several). **/
	static function table(found:Map<Int, World>, selector:String, keys:Array<String>, rows:Int):Array<String> {
		var fs = frames(found);
		if (fs.length > rows) {
			final step = (fs.length - 1) / (rows - 1);
			final picked = new Map<Int, Bool>();
			for (i in 0...rows)
				picked[fs[Math.round(i * step)]] = true;
			fs = frames(picked);
		}
		final out = ['  frame  ' + keys.join('  ')];
		final speed = keys.contains('speed') ? speeds(found, selector) : null;
		for (frame in fs) {
			final actors = select(found[frame], selector);
			final cells = [];
			for (key in keys) {
				if (key == 'count') {
					cells.push(Std.string(actors.length));
					continue;
				}
				if (globalKey(key)) {
					cells.push(fmt(probe(found[frame], key)));
					continue;
				}
				final values = key == 'speed' ? speed[frame] : [for (a in actors) read(a, key)];
				if (values.length == 1)
					cells.push(fmt(values[0]));
				else {
					final numbers = [for (v in values) if (numberOf(v) != null) numberOf(v)];
					cells.push(numbers.length > 0 ? 'mean ${g6(Lambda.fold(numbers, (a, b) -> a + b, 0.0) / numbers.length)}' : '-');
				}
			}
			out.push('  ${Std.string(frame).lpad(' ', 5)}  ' + cells.join('  '));
		}
		return out;
	}

	/** Returns the first frame the condition holds for one of the matched actors, and that actor (null for count and the run's keys). **/
	static function until(found:Map<Int, World>, selector:String, text:String):{frame:Null<Int>, actor:Null<Actor>} {
		final c = condition(text);
		final speed = c.key == 'speed' ? speeds(found, selector) : null;
		for (frame in frames(found)) {
			final actors = select(found[frame], selector);
			if (globalKey(c.key) || speed != null) {
				final value = speed == null ? probe(found[frame], c.key) : speed[frame].length > 0 ? speed[frame][0] : null;
				if (holds(value, c.op, c.wanted))
					return {frame: frame, actor: null};
				continue;
			}
			if (c.key == 'count') {
				if (holds(Num(actors.length), c.op, c.wanted))
					return {frame: frame, actor: null};
				continue;
			}
			for (actor in actors)
				if (holds(read(actor, c.key), c.op, c.wanted))
					return {frame: frame, actor: actor};
		}
		return {frame: null, actor: null};
	}

	/** Returns the JS expressions a run evaluates for these keys and conditions (js:<expression>), once each. **/
	public static function expressions(keys:Array<String>, conditions:Array<String>):Array<String> {
		final named = keys.concat([for (c in conditions) if (c != null) condition(c).key]);
		final out = [];
		for (k in named)
			if (k.startsWith('js:') && !out.contains(k.substr(3)))
				out.push(k.substr(3));
		return out;
	}

	/** Returns the lines showing the actors `selector` matches at `frame`. **/
	public static function inspectReport(found:Map<Int, World>, selector:String, frame:Int, limit:Int):Array<String> {
		final world = found.exists(frame) ? found[frame] : new World();
		final actors = select(world, selector);
		final lines = ['frame $frame: ${actors.length} of ${world.actors.length} actor(s) match $selector'];
		for (a in actors.slice(0, limit))
			for (l in a.lines)
				lines.push(l);
		if (actors.length > limit)
			lines.push('(and ${actors.length - limit} more: --limit)');
		return lines;
	}

	/**
		Returns each key summed up over the frames dumped, a table of `rows` of them, and the first
		frame `untilText` holds; the exit code is 1 when nothing matched or the condition never held.
	**/
	public static function watchReport(found:Map<Int, World>, selector:String, keys:Array<String>, rows:Int, untilText:Null<String>,
			every:Int):{lines:Array<String>, code:Int} {
		final fs = frames(found);
		final first = found[fs[0]], lastFrame = fs[fs.length - 1];
		final single = !selector.startsWith('@') && !isPattern(selector);
		if (!Lambda.foreach(keys, globalKey) && !Lambda.exists(fs, f -> select(found[f], selector).length > 0)) {
			final paths = new Map<String, Bool>();
			for (a in first.actors)
				paths[a.path == '' ? '(unnamed)' : a.path] = true;
			final named = [for (p in paths.keys()) p];
			named.sort(Reflect.compare);
			final list = named.length > 0 ? named.slice(0, 20).join(', ') : 'none';
			return {lines: ['$selector: no actor matches in any frame sampled (${fs[0]} to $lastFrame); at frame ${fs[0]}: $list'], code: 1};
		}
		final lines = ['$selector, frames ${fs[0]} to $lastFrame' + (every > 1 ? ', every $every' : '') + ' (${fs.length} sampled)'];
		for (key in keys) {
			lines.push('$key:');
			for (l in summary(series(found, selector, key), single || key == 'count' || globalKey(key)))
				lines.push(l);
		}
		if (rows > 0)
			for (l in table(found, selector, keys, rows))
				lines.push(l);
		if (untilText == null)
			return {lines: lines, code: 0};
		final hit = until(found, selector, untilText);
		if (hit.frame == null) {
			lines.push('until $untilText: never, in the frames sampled');
			return {lines: lines, code: 1};
		}
		final who = hit.actor;
		lines.push('until $untilText: first at frame ${hit.frame}' + (who != null ? ' (${who.path == '' ? 'an unnamed actor' : who.path}):' : ''));
		if (who != null)
			for (l in who.lines)
				lines.push(l);
		return {lines: lines, code: 0};
	}
}
