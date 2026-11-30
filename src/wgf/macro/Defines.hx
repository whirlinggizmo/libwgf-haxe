package wgf.macro;

#if macro
import haxe.macro.Compiler;
#end

/**
	The binding's defines, registered with Haxe so `haxe --help-user-defines` and an editor's
	hxml completion show them, each with what it does. The binding's `extraParams.hxml` runs
	`register` for a build that takes it as a library (`-lib libwgf`).

	`register` also holds a build to the libwgf the binding was made from: given `-D wgf_out`,
	it stops the build unless the staged variant's libwgf-api.json has the pin's api_digest.
**/
@:noCompletion
class Defines {
	#if macro
	public static final ALL:Array<haxe.macro.Compiler.DefineDescription> = [
		{
			define: "wgf_autopilot",
			doc: "Links the autopilot's runner into a native build (App.enableAutopilot), so an autopilot can fly it. Leave it out of a shipped build. On the web the host decides: its runner is there when it exports the call."
		},
		{
			define: "wgf_reload",
			doc: "Lets a native build load its saved assets again in place, scenes too (Scene.enableReload). Leave it out of a shipped build. On the web the host decides: reload is enabled when it exports the call."
		},
		{
			define: "wgf_record",
			doc: "A native build made to record a run by hand as an autopilot, the only build with the recorder in it: never a shipped one."
		},
		{
			define: "wgf_out",
			doc: "The staged libwgf variant a build is for (out/<platform>/<variant>). Needed for hxcpp, which links its archive. On either target the build stops unless its libwgf-api.json has the binding's api_digest.",
			params: ["directory"]
		},
		{
			define: "wgf_binding",
			doc: "Where the binding is (this checkout), for hxcpp's build file, when it is on the class path rather than taken with -lib libwgf: what the binding's own check sets.",
			params: ["directory"]
		},
		{
			define: "wgf_headless",
			doc: "The staged variant named by wgf_out is a headless one, which needs no window or audio device."
		},
		{
			define: "wgf_gltf",
			doc: "Links glTF's loading into a native build that never calls it, for a scene's `model path=` lines: for a game whose scenes load models."
		},
		{
			define: "wgf_emitters",
			doc: "Links the particles into a native build that never makes one, for a scene's emitter lines: for a game whose scenes have emitters."
		},
		{
			define: "wgf_characters",
			doc: "Links characters (a body of type character: Jolt's CharacterVirtual) into a native build that never calls Physics3d.enableCharacters: for a game whose scenes have characters."
		},
		{
			define: "wgf_vehicles",
			doc: "Links vehicles (a vehicle component: Jolt's wheeled vehicle) into a native build that never calls Physics3d.enableVehicles: for a game whose scenes have vehicles."
		},
		{
			define: "wgf_bitmap_fonts",
			doc: "Links what reads a bitmap font's file (a .fnt, or an image of glyphs) into a native build that never calls Font.enableBitmaps: for a game whose fonts are bitmaps."
		},
		{
			define: "wgf_reach",
			doc: "Each of the binding's C calls counts itself (wgf.impl.Reach), for the feature test's coverage."
		}
	];

	/** Registers the defines, and holds the build to the pinned libwgf (`-D wgf_out`). **/
	public static function register():Void {
		for (define in ALL)
			Compiler.registerCustomDefine(define, "libwgf");
		final out = haxe.macro.Context.definedValue("wgf_out");
		if (out != null && out != "1")
			checkStaged(out);
	}

	/** Stops the build unless `out`, a staged libwgf variant, is the libwgf the binding was made from. **/
	static function checkStaged(out:String):Void {
		final pinned = wgf.impl.BuiltVersion.API_DIGEST;
		final path = haxe.io.Path.join([out, "share", "wgf", "libwgf-api.json"]);
		if (!sys.FileSystem.exists(path))
			haxe.macro.Context.fatalError('libwgf: -D wgf_out=$out has no share/wgf/libwgf-api.json: is it a staged libwgf variant?',
				haxe.macro.Context.currentPos());
		final staged:String = haxe.Json.parse(sys.io.File.getContent(path)).api_digest;
		if (staged != pinned)
			haxe.macro.Context.fatalError('libwgf: the binding is made from libwgf api_digest $pinned, and $out is $staged. '
				+ 'Stage the libwgf the binding names (its README), or move the binding to this one: '
				+ '`haxelib run libwgf gen --wgf $out`, then its check.', haxe.macro.Context.currentPos());
	}
	#end
}
