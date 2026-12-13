package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

typedef Param = {name:String, type:String};

/** A function libwgf-api.json lists: an exported call, or a static inline one (C's sugar). **/
class Fn {
	public var name:String;
	public var header:String;
	public var doc:String;
	public var exported:Bool;
	public var isStatic:Bool;
	public var variadic:Bool;
	public var returns:String;
	public var params:Array<Param>;

	/** Its place among its header's functions and enums (the header's order). **/
	public var offset:Int;

	public function new() {}
}

class Enm {
	public var name:String;
	public var header:String;
	public var doc:String;
	public var offset:Int;
	public var values:Array<{name:String, value:Int}>;

	public function new() {}
}

typedef Typedef = {name:String, target:String, header:String};

/**
	libwgf's API, read from a libwgf-api.json (format 3): what the binding is generated from.
	The pinned copy is this repository's libwgf-api.json; a staged libwgf (WGF_HOME) carries its
	own at its top.
**/
class Api {
	/** The libwgf-api.json format this reads. **/
	public static inline final FORMAT = 3;

	public var version:String;
	public var apiDigest:String;
	public var headersDigest:String;
	public var headers:Array<String> = [];
	public var overviews:Map<String, String> = [];
	public var functions:Array<Fn> = [];
	public var fnNamed:Map<String, Fn> = [];
	public var enums:Array<Enm> = [];
	public var enumNamed:Map<String, Enm> = [];
	public var typedefs:Array<Typedef> = [];
	public var typedefNamed:Map<String, Typedef> = [];
	public var typeDocs:Map<String, String> = [];

	/** For an index for agents (tools/Llms.hx): each header's group and its purpose, the groups in order, and the worked lines. **/
	public var groups:Map<String, String> = [];

	public var purposes:Map<String, String> = [];
	public var indexGroups:Array<String> = [];
	/** The constants (format 3): a number (`value`), or a call and its arguments (`call`, `args`). **/
	public var constants:Array<{name:String, type:String, ?value:Float, ?call:String, ?args:Array<Dynamic>}> = [];
	public var how:Array<{task:String, how:String, calls:Array<String>, example:String}> = [];

	function new() {}

	/** The API in `path`; stops, saying why, when it isn't a libwgf-api.json this reads. **/
	public static function load(path:String):Api {
		if (!FileSystem.exists(path))
			throw new ToolError('$path: no such file');
		final j:Dynamic = haxe.Json.parse(File.getContent(path));
		if (j.format != FORMAT)
			throw new ToolError('$path is libwgf-api.json format ${j.format}; this reads $FORMAT');
		final api = new Api();
		api.version = j.version;
		api.apiDigest = j.api_digest;
		api.headersDigest = j.headers_digest;
		final place = new Map<String, Int>();
		for (h in (j.headers : Array<Dynamic>)) {
			api.headers.push(h.path);
			if (h.overview != null && h.overview != '')
				api.overviews[h.path] = h.overview;
			if (h.group != null)
				api.groups[h.path] = h.group;
			if (h.purpose != null)
				api.purposes[h.path] = h.purpose;
			final order:Array<String> = h.order;
			for (i in 0...order.length)
				place[order[i]] = i;
		}
		for (c in (j.constants : Array<Dynamic>))
			api.constants.push({name: c.name, type: c.type, value: c.value, call: c.call, args: c.args});
		if (j.index != null) {
			api.indexGroups = j.index.groups;
			api.how = [for (x in (j.index.how : Array<Dynamic>)) {task: x.task, how: x.how, calls: x.calls, example: x.example}];
		}
		for (x in (j.functions : Array<Dynamic>)) {
			final f = new Fn();
			f.name = x.name;
			f.header = x.header;
			f.doc = x.doc == null ? '' : x.doc;
			f.exported = x.exported != false;
			f.isStatic = Reflect.field(x, "static") == true;
			f.variadic = x.variadic == true;
			f.returns = x.returns.type;
			f.params = [for (p in (x.params : Array<Dynamic>)) {name: p.name, type: p.type}];
			f.offset = place.exists(f.name) ? place[f.name] : -1;
			api.functions.push(f);
			api.fnNamed[f.name] = f;
		}
		for (x in (j.enums : Array<Dynamic>)) {
			final e = new Enm();
			e.name = x.name;
			e.header = x.header;
			e.doc = x.doc == null ? '' : x.doc;
			e.offset = place.exists(e.name) ? place[e.name] : -1;
			e.values = [for (v in (x.values : Array<Dynamic>)) {name: v.name, value: v.value}];
			api.enums.push(e);
			api.enumNamed[e.name] = e;
		}
		for (x in (j.typedefs : Array<Dynamic>)) {
			final t:Typedef = {name: x.name, target: x.type, header: x.header};
			api.typedefs.push(t);
			api.typedefNamed[t.name] = t;
			api.typeDocs[t.name] = x.doc == null ? '' : x.doc;
		}
		return api;
	}

	/** Just the api_digest of the libwgf-api.json at `path`, or null when there isn't one. **/
	public static function digestOf(path:String):Null<String> {
		if (!FileSystem.exists(path))
			return null;
		final j:Dynamic = haxe.Json.parse(File.getContent(path));
		return j.api_digest;
	}

	/** A staged libwgf's libwgf-api.json (`home` is WGF_HOME). **/
	public static function staged(home:String):String
		return Path.join([home, 'libwgf-api.json']);
}

/** A tool's error: printed as it is, without a stack. **/
class ToolError extends haxe.Exception {}
