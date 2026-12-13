package tools;

import tools.Api;

using StringTools;

/** A parameter as the binding accepts it: a pointer and its count folded into one array, a data span into Bytes. **/
typedef Taken = {kind:String, name:String, ctype:String, ?scalar:Scalar, ?element:String};

/** A type that crosses as one value: its Haxe type, its C cast (for hxcpp), and how JS passes it. **/
typedef Scalar = {haxe:String, ccast:String, how:String};

/** A call's result: 'void', 'string', 'bytes', 'vector', or 'scalar', and its detail. **/
typedef Result = {kind:String, ?sizeCall:String, ?vector:String, ?count:Int, ?scalar:Scalar};

typedef Place = {haxe:String, member:String, instance:Bool};

class MapError extends Api.ToolError {}

/**
	How the binding maps libwgf's C API: each exported call placed on a Haxe type as one member,
	the types its parameters and result cross as, and the doc each uses.
**/
class Mapping {
	/** Exported calls the typed API doesn't make one member of, and why. The runtime's own (src/wgf/) still reach C exactly once. **/
	/** The skipped calls written by hand, by their names in the binding. **/
	public static final RUNTIME_NAMES:Map<String, String> = ['wgf_app_run' => 'Runtime.run', 'wgf_app_start' => 'Runtime.start'];

	public static final SKIPPED:Map<String, String> = [
		'wgf_app_run' => 'the runtime: wgf.Runtime.run installs its trampolines once (callbacks are C function pointers)',
		'wgf_app_start' => 'the runtime: wgf.Runtime.start, as wgf_app_run (callbacks are C function pointers)',
	];

	public static final VECTORS:Map<String, {name:String, count:Int}> = [
		'wgf_vec2_t' => {name: 'Vec2', count: 2},
		'wgf_vec3_t' => {name: 'Vec3', count: 3},
		'wgf_vec4_t' => {name: 'Vec4', count: 4},
	];

	/** A section whose Haxe type can't be its own name: `Behavior` is the runtime's base class for a game's behaviors. **/
	public static final TYPE_NAMES:Map<String, String> = ['behavior' => 'BehaviorComponent'];

	/** A call whose member has another name than its C name produces. **/
	public static final MEMBER_NAMES:Map<String, String> = [];

	/** A constants' prefix that doesn't name a type, and the type they are on: wgf_net.h's types are its listener and its session, and its constants are the listener's calls' (a create's port, a close code, a statistic). **/
	public static final CONSTANT_TYPES:Map<String, String> = ['WGF_NET_' => 'NetListener'];

	public final api:Api;

	/** Each handle typedef and its Haxe type, in the API's order. **/
	public final kindList:Array<{ctype:String, haxe:String}> = [];

	public final kinds:Map<String, String> = [];
	public final enums:Map<String, String> = [];
	public final ints:Map<String, Bool> = [];

	/** The exported calls, in the API's order. **/
	public final functions:Array<Fn>;

	final byLength:Array<{ctype:String, haxe:String}>;

	public function new(api:Api) {
		this.api = api;
		for (t in api.typedefs)
			if (t.name == 'wgf_handle_t' || t.target == 'wgf_handle_t') {
				final haxe = pascal(t.name.substring(4, t.name.length - 2));
				kindList.push({ctype: t.name, haxe: haxe});
				kinds[t.name] = haxe;
			}
		for (e in api.enums)
			enums[e.name] = pascal(e.name.substring(4, e.name.length - 2));
		for (t in api.typedefs)
			if (!kinds.exists(t.name) && ['uint32_t', 'int32_t', 'int', 'unsigned int'].contains(t.target))
				ints[t.name] = true;
		functions = [for (f in api.functions) if (f.exported) f];
		byLength = kindList.copy();
		haxe.ds.ArraySort.sort(byLength, (a, b) -> b.ctype.length - a.ctype.length);
	}

	public static function spelled(ctype:String):String
		return ctype == 'bool' ? '_Bool' : ctype;

	public static function pascal(snake:String):String
		return [for (part in snake.split('_')) if (part != '') part.charAt(0).toUpperCase() + part.substr(1)].join('');

	public static function camel(snake:String):String {
		final name = pascal(snake);
		return name.charAt(0).toLowerCase() + name.substr(1);
	}

	public function isKindType(haxe:String):Bool {
		for (k in kindList)
			if (k.haxe == haxe)
				return true;
		return false;
	}

	// ---- types ----

	public function scalar(ctype:String):Null<Scalar> {
		ctype = spelled(!ctype.endsWith('*') ? ctype.replace('const ', '').trim() : ctype);
		if (kinds.exists(ctype))
			return {haxe: kinds[ctype], ccast: ctype, how: 'int'};
		if (enums.exists(ctype))
			return {haxe: enums[ctype], ccast: ctype, how: 'int'};
		if (ints.exists(ctype) || ['int', 'unsigned int', 'uint32_t', 'int32_t'].contains(ctype))
			return {haxe: 'Int', ccast: ctype, how: 'int'};
		if (ctype == 'float' || ctype == 'double')
			return {haxe: 'Float', ccast: ctype, how: 'float'};
		if (ctype == '_Bool')
			return {haxe: 'Bool', ccast: 'bool', how: 'bool'};
		return null;
	}

	/** An array's element: 'float', 'int', or a handle kind's Haxe type ('Int' for an unsigned number's); null if not one. **/
	public function element(ctype:String):Null<String> {
		final base = ctype.replace('const ', '').replace('*', '').trim();
		if (base == 'float')
			return 'float';
		if (base == 'int')
			return 'int';
		if (kinds.exists(base))
			return kinds[base];
		if (ints.exists(base))
			return ['uint32_t', 'unsigned int'].contains(api.typedefNamed[base].target) ? 'Int' : 'int';
		if (base == 'uint32_t' || base == 'unsigned int')
			return 'Int';
		return null;
	}

	public function paramsOf(f:Fn):Array<Taken> {
		final out:Array<Taken> = [];
		final params = f.params;
		var i = 0;
		while (i < params.length) {
			final p = params[i];
			final nxt = i + 1 < params.length ? params[i + 1] : null;
			if (p.type == 'const unsigned char *' && nxt != null && nxt.type == 'int' && nxt.name == 'size') {
				out.push({kind: 'bytes', name: p.name, ctype: p.type});
				i += 2;
				continue;
			}
			if (p.type.endsWith('*') && p.type != 'const char *') {
				final el = element(p.type);
				if (el == null || nxt == null || nxt.type != 'int' || !(nxt.name == 'count' || nxt.name.endsWith('_count')))
					throw new MapError('${f.name}: parameter ${p.name} (${p.type}) is neither text, a byte span, '
						+ 'nor an array of numbers, handles, or colors with its count');
				out.push({
					kind: p.type.startsWith('const ') ? 'array_in' : 'array_out',
					name: p.name,
					ctype: p.type,
					element: el
				});
				i += 2;
				continue;
			}
			if (p.type == 'const char *')
				out.push({kind: 'string', name: p.name, ctype: p.type});
			else {
				final s = scalar(p.type);
				if (s == null)
					throw new MapError('${f.name}: parameter ${p.name} has a type the binding can\'t pass: ${p.type}');
				out.push({kind: 'scalar', name: p.name, ctype: p.type, scalar: s});
			}
			i++;
		}
		return out;
	}

	public function resultOf(f:Fn):Result {
		final r = f.returns;
		if (r == 'void')
			return {kind: 'void'};
		if (r == 'const char *')
			return {kind: 'string'};
		if (r == 'const unsigned char *') {
			final size = f.name + '_size';
			if (!f.name.endsWith('_get_data') || !api.fnNamed.exists(size))
				throw new MapError('${f.name}: a byte span out requires a _get_data beside a _get_data_size');
			return {kind: 'bytes', sizeCall: size};
		}
		if (VECTORS.exists(r))
			return {kind: 'vector', vector: VECTORS[r].name, count: VECTORS[r].count};
		final s = scalar(r);
		if (s == null)
			throw new MapError('${f.name}: returns a type the binding can\'t carry: $r');
		return {kind: 'scalar', scalar: s};
	}

	// ---- where each call goes ----

	/** The header's section: wgf_actor.h -> 'actor'; wgf.h -> 'version'. **/
	public function sectionOf(f:Fn):String {
		final stem = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(f.header));
		return stem == 'wgf' ? 'version' : stem.substr(4);
	}

	/**
		Where a call goes. A call named for a handle kind goes on that kind's abstract, a method
		when it accepts that kind first, unless its header's section is longer than the kind's
		name and the call is named for it; any other on its section's type.
	**/
	public function place(f:Fn):Place {
		final first = f.params.length > 0 ? f.params[0].type : null;
		final section = sectionOf(f);
		for (k in byLength) {
			final stem = k.ctype.substring(4, k.ctype.length - 2);
			if (f.name.startsWith('wgf_${stem}_')) {
				if (stem == 'handle' && section != 'handle')
					continue;
				if (section.startsWith('${stem}_') && f.name.startsWith('wgf_${section}_'))
					break;
				final member = MEMBER_NAMES.exists(f.name) ? MEMBER_NAMES[f.name] : camel(f.name.substr('wgf_${stem}_'.length));
				// a kind's create is never a method: wgf_bus_create(parent) is Bus.create(parent)
				return {haxe: k.haxe, member: member, instance: first == k.ctype && member != 'create'};
			}
		}
		final prefix = 'wgf_${section}_';
		if (!f.name.startsWith(prefix))
			throw new MapError('${f.name}: not named for its header\'s section ($section) or a handle kind');
		return {
			haxe: TYPE_NAMES.exists(section) ? TYPE_NAMES[section] : pascal(section),
			member: MEMBER_NAMES.exists(f.name) ? MEMBER_NAMES[f.name] : camel(f.name.substr(prefix.length)),
			instance: false
		};
	}

	/**
		The sections over a handle kind, in order: each Haxe type and its kind's. A section is
		over a kind when every call of it accepts that kind first or makes one, and isn't the kind's own.
	**/
	public function over():Array<{haxe:String, kind:String}> {
		final order:Array<String> = [];
		final calls = new Map<String, Array<Fn>>();
		for (f in functions) {
			if (SKIPPED.exists(f.name))
				continue;
			final haxe = place(f).haxe;
			if (!isKindType(haxe)) {
				if (!calls.exists(haxe)) {
					calls[haxe] = [];
					order.push(haxe);
				}
				calls[haxe].push(f);
			}
		}
		final found = [];
		for (haxe in order) {
			final fs = calls[haxe];
			final firsts:Array<String> = [];
			for (f in fs)
				if (f.params.length > 0 && kinds.exists(f.params[0].type) && f.params[0].type != 'wgf_handle_t'
					&& !firsts.contains(f.params[0].type))
					firsts.push(f.params[0].type);
			firsts.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
			final fits = [
				for (kind in firsts)
					if (Lambda.foreach(fs, f -> (f.params.length > 0 && f.params[0].type == kind) || f.returns == kind)) kind
			];
			if (fits.length == 1)
				found.push({haxe: haxe, kind: kinds[fits[0]]});
		}
		return found;
	}

	/** Each type's own doc: a handle kind's typedef's comment, then the overview of the header whose first call it holds. **/
	public function classDocs():Map<String, String> {
		final out = new Map<String, String>();
		final placed = new Map<String, Bool>();
		for (k in kindList) {
			final doc = api.typeDocs[k.ctype];
			if (doc != null && doc != '')
				out[k.haxe] = doc;
		}
		for (f in functions) {
			if (placed.exists(f.header) || SKIPPED.exists(f.name))
				continue;
			placed[f.header] = true;
			final overview = api.overviews[f.header];
			if (overview != null && overview != '') {
				final haxe = place(f).haxe;
				out[haxe] = out.exists(haxe) && out[haxe].indexOf(overview) < 0 ? out[haxe] + '\n\n' + overview : overview;
			}
		}
		return out;
	}

	/**
		Each call's doc: its own comment, or the comment of the group it is in: the nearest
		comment above it in its header, a call's or an enum's.
	**/
	public function docs():Map<String, String> {
		final enumsIn = new Map<String, Array<Enm>>();
		for (e in api.enums)
			if (e.doc != '' && e.offset >= 0) {
				if (!enumsIn.exists(e.header))
					enumsIn[e.header] = [];
				enumsIn[e.header].push(e);
			}
		final out = new Map<String, String>();
		var lastDoc = '';
		var last:Fn = null;
		for (f in api.functions) {
			if (last == null || f.header != last.header)
				lastDoc = '';
			final start = last != null && f.header == last.header ? last.offset : -1;
			var best:Enm = null;
			final candidates = enumsIn.exists(f.header) ? enumsIn[f.header] : [];
			for (e in candidates)
				if (start < e.offset && e.offset < f.offset && (best == null || e.offset > best.offset))
					best = e;
			if (best != null)
				lastDoc = best.doc;
			if (f.doc != '')
				lastDoc = f.doc;
			out[f.name] = f.doc != '' ? f.doc : lastDoc;
			last = f;
		}
		return out;
	}

	/**
		docs(), for the binding's own files: a call that uses its group's doc has the doc's first
		paragraph alone when there is more, and is sent to the group's first call for the rest.
	**/
	public function memberDocs():Map<String, String> {
		final docs = docs();
		final owner = new Map<String, String>();
		final out = new Map<String, String>();
		for (f in api.functions) {
			final doc = docs[f.name];
			final key = f.header + '\x00' + doc;
			if (f.doc != '')
				owner[key] = f.name;
			final first = owner[key];
			final paragraphs = doc.split('\n\n');
			if (f.doc != '' || first == null || paragraphs.length < 2)
				out[f.name] = doc;
			else
				out[f.name] = '${paragraphs[0]}\n\nSee ${haxeName(first)} for the rest.';
			if (!SKIPPED.exists(f.name) && f.exported)
				for (p in paramsOf(f))
					if (p.kind == 'array_out')
						out[f.name] += '\n\nHere `${p.name}` is an array, and its length is the count: size it first. '
							+ 'An empty array stays empty.';
		}
		return out;
	}

	/** A call's name in the typed API: `Type.member`. **/
	public function haxeName(cname:String):String {
		if (RUNTIME_NAMES.exists(cname))
			return RUNTIME_NAMES[cname];
		final p = place(api.fnNamed[cname]);
		return '${p.haxe}.${p.member}';
	}

	// ---- Haxe signatures ----

	static final RESERVED = ['in', 'default', 'function', 'var', 'class', 'new', 'this', 'cast'];

	/** The Haxe parameter list: (name, type) each, `into` last for a vector result. **/
	public function haxeParams(f:Fn, raw:Bool):Array<{name:String, type:String}> {
		final out = [];
		for (p in paramsOf(f)) {
			final safe = RESERVED.contains(p.name) ? p.name + '_' : p.name;
			final type = switch p.kind {
				case 'scalar': raw && p.scalar.how == 'int' ? 'Int' : p.scalar.haxe;
				case 'string': 'String';
				case 'bytes': 'haxe.io.Bytes';
				case _ if (p.element == 'float'): 'Array<Float>';
				case _ if (p.element == 'int' || raw): 'Array<Int>';
				case _: 'Array<${p.element}>';
			}
			out.push({name: safe, type: type});
		}
		final r = resultOf(f);
		if (r.kind == 'vector')
			out.push({name: 'into', type: 'Null<wgf.${r.vector}>'});
		return out;
	}

	public function haxeResult(f:Fn, raw:Bool):String {
		final r = resultOf(f);
		return switch r.kind {
			case 'void': 'Void';
			case 'string': 'String';
			case 'bytes': 'haxe.io.Bytes';
			case 'vector': 'wgf.${r.vector}';
			case _: raw && r.scalar.how == 'int' ? 'Int' : r.scalar.haxe;
		}
	}

	/** An enum's values as the typed API names them: their shared prefix off (WGF_KEY_0 -> KEY_0). **/
	public function enumMembers(cname:String):Array<{short:String, value:Int, name:String}> {
		final e = api.enumNamed[cname];
		final names = [for (v in e.values) v.name];
		var prefix = names[0];
		for (n in names.slice(1))
			while (!n.startsWith(prefix))
				prefix = prefix.substr(0, prefix.length - 1);
		prefix = prefix.indexOf('_') >= 0 ? prefix.substr(0, prefix.lastIndexOf('_') + 1) : '';
		final out = [];
		for (v in e.values) {
			var short = v.name.substr(prefix.length);
			if (short == '' || (short.charCodeAt(0) >= '0'.code && short.charCodeAt(0) <= '9'.code)) {
				var trimmed = prefix;
				while (trimmed.endsWith('_'))
					trimmed = trimmed.substr(0, trimmed.length - 1);
				final parts = trimmed.split('_');
				short = parts[parts.length - 1] + '_' + short;
			}
			out.push({short: short, value: v.value, name: v.name});
		}
		return out;
	}

	/** A typed member's signature: its parameters as Haxe text, and its result type. **/
	public function haxeSignature(f:Fn, haxe:String, member:String, instance:Bool, ?overKind:String):{params:String, ret:String} {
		var params = haxeParams(f, false);
		if (instance)
			params = params.slice(1);
		if (resultOf(f).kind == 'vector') {
			final last = params[params.length - 1];
			params = params.slice(0, params.length - 1).concat([{name: '?into', type: last.type.replace('Null<', '').substr(0, last.type.length - 'Null<'.length - 1)}]);
		}
		var ret = haxeResult(f, false);
		if (overKind != null && ret == overKind && member.startsWith('create'))
			ret = haxe;
		return {params: [for (p in params) '${p.name}:${p.type}'].join(', '), ret: ret};
	}
}
