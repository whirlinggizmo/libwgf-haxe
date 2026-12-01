import haxe.Int64;
import haxe.io.FPHelper;

using StringTools;

/** A JSON value, its objects' keys in order, its numbers int or float as they were written. **/
enum JValue {
	JObj(fields:Array<{key:String, value:JValue}>);
	JArr(items:Array<JValue>);
	JStr(s:String);
	JInt(digits:String);
	JFloat(f:Float);
	JBool(b:Bool);
	JNull;
}

/**
	What the racer's tools need to write the same bytes Python wrote: a float printed exactly
	as Python prints it (`f'{v:.6f}'`, `repr(v)`, `json.dumps`), rounding half to even, a modulo
	that is never negative, and JSON whose objects keep their keys' order. Every number is
	printed from its exact binary value, so the text is the same on every system.
**/
class Py {
	/** Python's `a % b` for ints: the sign of b. **/
	public static inline function mod(a:Int, b:Int):Int {
		final r = a % b;
		return r < 0 ? r + b : r;
	}

	/** Python's `round(x)`: to the nearest integer, a tie to the even one. **/
	public static function round(x:Float):Int {
		final f = Math.floor(x);
		final d = x - f;
		if (d > 0.5)
			return f + 1;
		if (d < 0.5)
			return f;
		return f % 2 == 0 ? f : f + 1;
	}

	/** Python's `int(x)`: toward zero. **/
	public static inline function int(x:Float):Int
		return Std.int(x);

	// ---- exact decimal digits ----

	/**
		The exact value of |v| as decimal digits and a scale: |v| = digits * 10^-scale, digits a
		big integer, most significant first.
	**/
	static function exact(v:Float):{digits:Array<Int>, scale:Int} {
		final bits = FPHelper.doubleToI64(v);
		final high = bits.high, low = bits.low;
		final biased = (high >>> 20) & 0x7FF;
		final top = high & 0xFFFFF;
		var mant = Int64.make(biased == 0 ? top : top | 0x100000, low);
		final e = (biased == 0 ? 1 : biased) - 1075;
		var digits = [for (c in Int64.toStr(mant).split('')) Std.parseInt(c)];
		var scale = 0;
		// times 2^e, or 5^-e over 10^-e, in steps that keep each digit's product an Int
		var n = e >= 0 ? e : -e;
		while (n > 0) {
			final step = n >= 8 ? 8 : n;
			digits = times(digits, Std.int(Math.pow(e >= 0 ? 2 : 5, step)));
			n -= step;
		}
		if (e < 0)
			scale = -e;
		return {digits: digits, scale: scale};
	}

	static function times(digits:Array<Int>, k:Int):Array<Int> {
		final out = [];
		var carry = 0;
		var i = digits.length - 1;
		while (i >= 0) {
			final x = digits[i] * k + carry;
			out.push(x % 10);
			carry = Std.int(x / 10);
			i--;
		}
		while (carry > 0) {
			out.push(carry % 10);
			carry = Std.int(carry / 10);
		}
		out.reverse();
		return out;
	}

	/**
		`digits` (a big integer) rounded to drop its last `drop` digits, half to even on the exact
		value: the kept digits, perhaps one longer for a carry.
	**/
	static function roundOff(digits:Array<Int>, drop:Int):Array<Int> {
		if (drop <= 0)
			return digits.concat([for (_ in 0...-drop) 0]);
		final keep = digits.length - drop;
		var kept = keep > 0 ? digits.slice(0, keep) : [0];
		final rest = keep >= 0 ? digits.slice(keep) : [for (_ in 0...-keep) 0].concat(digits);
		var up = false;
		if (rest[0] > 5)
			up = true;
		else if (rest[0] == 5) {
			var beyond = false;
			for (k in 1...rest.length)
				if (rest[k] != 0)
					beyond = true;
			up = beyond || kept[kept.length - 1] % 2 == 1;
		}
		if (up) {
			var i = kept.length - 1;
			while (i >= 0 && kept[i] == 9) {
				kept[i] = 0;
				i--;
			}
			if (i < 0)
				kept.unshift(1);
			else
				kept[i]++;
		}
		return kept;
	}

	/** Python's `f'{v:.{places}f}'`. **/
	public static function fixed(v:Float, places:Int):String {
		final negative = v < 0 || (v == 0 && 1 / v < 0);
		final x = exact(Math.abs(v));
		final kept = roundOff(x.digits, x.scale - places);
		var text = kept.join('');
		if (places > 0) {
			while (text.length <= places)
				text = '0' + text;
			text = text.substr(0, text.length - places) + '.' + text.substr(text.length - places);
		}
		while (text.length > 1 && text.charAt(0) == '0' && text.charAt(1) != '.')
			text = text.substr(1);
		return (negative ? '-' : '') + text;
	}

	/** Python's `repr(v)` for a float: the shortest digits that read back as v. **/
	public static function repr(v:Float):String {
		if (v == 0)
			return 1 / v < 0 ? '-0.0' : '0.0';
		final negative = v < 0;
		final x = exact(Math.abs(v));
		// the first significant digit's power of ten
		var lead = 0;
		while (x.digits[lead] == 0)
			lead++;
		final point = x.digits.length - lead - x.scale; // digits before the decimal point
		var digits:Array<Int> = null, exp10 = 0;
		for (p in 1...18) {
			final drop = x.digits.length - lead - p;
			var kept = roundOff(x.digits.slice(lead), drop);
			var e = point - 1; // the exponent of the first digit
			if (kept.length > p) {
				kept = kept.slice(0, p);
				e++;
			}
			final text = kept.join('') + 'e' + (e - (p - 1));
			if (Std.parseFloat(text) == Math.abs(v)) {
				digits = kept;
				exp10 = e;
				break;
			}
		}
		while (digits.length > 1 && digits[digits.length - 1] == 0)
			digits.pop();
		final sign = negative ? '-' : '';
		final d = digits.join('');
		if (exp10 >= -4 && exp10 < 16) {
			if (exp10 < 0)
				return sign + '0.' + [for (_ in 0...-exp10 - 1) '0'].join('') + d;
			if (d.length <= exp10 + 1)
				return sign + d + [for (_ in 0...exp10 + 1 - d.length) '0'].join('') + '.0';
			return sign + d.substr(0, exp10 + 1) + '.' + d.substr(exp10 + 1);
		}
		final mantissa = d.length == 1 ? d : d.charAt(0) + '.' + d.substr(1);
		final e = Std.string(Std.int(Math.abs(exp10)));
		return sign + mantissa + 'e' + (exp10 < 0 ? '-' : '+') + (e.length < 2 ? '0' + e : e);
	}

	// ---- JSON, as Python's json module reads and writes it ----

	/** Python's `json.dumps(value, separators=(',', ':'))`. **/
	public static function dumps(value:JValue):String {
		final out = new StringBuf();
		dump(value, out);
		return out.toString();
	}

	static function dump(value:JValue, out:StringBuf):Void {
		switch value {
			case JObj(fields):
				out.add('{');
				for (i in 0...fields.length) {
					if (i > 0)
						out.add(',');
					out.add(quote(fields[i].key));
					out.add(':');
					dump(fields[i].value, out);
				}
				out.add('}');
			case JArr(items):
				out.add('[');
				for (i in 0...items.length) {
					if (i > 0)
						out.add(',');
					dump(items[i], out);
				}
				out.add(']');
			case JStr(s):
				out.add(quote(s));
			case JInt(digits):
				out.add(digits);
			case JFloat(f):
				out.add(repr(f));
			case JBool(b):
				out.add(b ? 'true' : 'false');
			case JNull:
				out.add('null');
		}
	}

	/** A string as json.dumps writes it, ASCII alone (ensure_ascii). **/
	static function quote(s:String):String {
		final out = new StringBuf();
		out.add('"');
		for (c in new haxe.iterators.StringIteratorUnicode(s)) {
			switch c {
				case '"'.code: out.add('\\"');
				case '\\'.code: out.add('\\\\');
				case '\n'.code: out.add('\\n');
				case '\r'.code: out.add('\\r');
				case '\t'.code: out.add('\\t');
				case 8: out.add('\\b');
				case 12: out.add('\\f');
				case _ if (c < 0x20 || (c >= 0x7F && c <= 0xFFFF)):
					out.add('\\u' + StringTools.hex(c, 4).toLowerCase());
				case _ if (c > 0xFFFF):
					final v = c - 0x10000;
					out.add('\\u' + StringTools.hex(0xD800 + (v >> 10), 4).toLowerCase());
					out.add('\\u' + StringTools.hex(0xDC00 + (v & 0x3FF), 4).toLowerCase());
				case _:
					out.addChar(c);
			}
		}
		out.add('"');
		return out.toString();
	}

	/** Python's `json.loads(text)`, keeping each object's keys in order. **/
	public static function loads(text:String):JValue {
		final p = new JsonReader(text);
		final v = p.value();
		p.space();
		if (p.pos < text.length)
			throw 'json: extra text at ${p.pos}';
		return v;
	}

	/** An object's field, or null. **/
	public static function field(obj:JValue, key:String):Null<JValue> {
		switch obj {
			case JObj(fields):
				for (f in fields)
					if (f.key == key)
						return f.value;
			case _:
		}
		return null;
	}

	/** Set an object's field: in place when it has one (Python keeps its place), else last. **/
	public static function set(obj:JValue, key:String, value:JValue):Void {
		switch obj {
			case JObj(fields):
				for (f in fields)
					if (f.key == key) {
						f.value = value;
						return;
					}
				fields.push({key: key, value: value});
			case _:
				throw 'json: not an object';
		}
	}

	/** Python's `dict.pop(key, None)`. **/
	public static function remove(obj:JValue, key:String):Void {
		switch obj {
			case JObj(fields):
				for (i in 0...fields.length)
					if (fields[i].key == key) {
						fields.splice(i, 1);
						return;
					}
			case _:
		}
	}
}

private class JsonReader {
	public var pos = 0;

	final s:String;

	public function new(s:String)
		this.s = s;

	public function space():Void {
		while (pos < s.length && ' \t\n\r'.indexOf(s.charAt(pos)) >= 0)
			pos++;
	}

	public function value():JValue {
		space();
		final c = s.charAt(pos);
		switch c {
			case '{':
				pos++;
				final fields = [];
				space();
				if (s.charAt(pos) == '}') {
					pos++;
					return JObj(fields);
				}
				while (true) {
					space();
					final key = string();
					space();
					expect(':');
					fields.push({key: key, value: value()});
					space();
					if (s.charAt(pos) == ',') {
						pos++;
						continue;
					}
					expect('}');
					return JObj(fields);
				}
			case '[':
				pos++;
				final items = [];
				space();
				if (s.charAt(pos) == ']') {
					pos++;
					return JArr(items);
				}
				while (true) {
					items.push(value());
					space();
					if (s.charAt(pos) == ',') {
						pos++;
						continue;
					}
					expect(']');
					return JArr(items);
				}
			case '"':
				return JStr(string());
			case 't':
				word('true');
				return JBool(true);
			case 'f':
				word('false');
				return JBool(false);
			case 'n':
				word('null');
				return JNull;
			case _:
				final start = pos;
				while (pos < s.length && '+-0123456789.eE'.indexOf(s.charAt(pos)) >= 0)
					pos++;
				final text = s.substring(start, pos);
				if (text == '')
					throw 'json: what is ${s.charAt(start)} at $start?';
				if (text.indexOf('.') >= 0 || text.indexOf('e') >= 0 || text.indexOf('E') >= 0)
					return JFloat(Std.parseFloat(text));
				// Python reads an int as it is: -0 is 0
				return JInt(text == '-0' ? '0' : text);
		}
	}

	function expect(c:String):Void {
		if (s.charAt(pos) != c)
			throw 'json: expected $c at $pos';
		pos++;
	}

	function word(w:String):Void {
		if (s.substr(pos, w.length) != w)
			throw 'json: expected $w at $pos';
		pos += w.length;
	}

	function string():String {
		expect('"');
		final out = new StringBuf();
		while (true) {
			final c = s.charAt(pos++);
			if (c == '"')
				break;
			if (c != '\\') {
				out.add(c);
				continue;
			}
			final e = s.charAt(pos++);
			switch e {
				case 'n': out.add('\n');
				case 'r': out.add('\r');
				case 't': out.add('\t');
				case 'b': out.addChar(8);
				case 'f': out.addChar(12);
				case 'u':
					var code = Std.parseInt('0x' + s.substr(pos, 4));
					pos += 4;
					if (code >= 0xD800 && code < 0xDC00 && s.substr(pos, 2) == '\\u') {
						final low = Std.parseInt('0x' + s.substr(pos + 2, 4));
						if (low >= 0xDC00 && low < 0xE000) {
							code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
							pos += 6;
						}
					}
					out.addChar(code);
				case _: out.add(e); // \" \\ \/
			}
		}
		return out.toString();
	}
}
