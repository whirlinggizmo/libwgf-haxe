package wgf.macro;

#if macro
import haxe.io.Path;
import haxe.macro.Compiler;
import haxe.macro.Context;
#end

/**
	The binding's defines, registered with Haxe so `haxe --help-user-defines` and an editor's
	hxml completion show them, each with what it does. The binding's `extraParams.hxml` runs
	`register` for a build that uses it as a library (`-lib libwgf`).

	`register` also finds the libwgf a build is for. It is the one `WGF_HOME` names: an unpacked
	release of libwgf, or a libwgf checkout's dist/. The build stops unless its libwgf-api.json
	has the pin's api_digest. The variant is the build's own, `lib/<platform>/<variant>/`:

	- the platform is the target's: `wasm32` for JS; for hxcpp the system's, `linux-x64`,
	  `macos-arm64`, or `windows-x64-msvc` (`windows-x64-mingw` with `-D mingw`);
	- the variant is `debug` with `-debug`, else `release`, and `-headless` is added with
	  `-D wgf_headless`.

	It defines `wgf_home` and `wgf_lib` (that folder) for hxcpp's build file and wgf.macro.Build,
	and `wgf_bundle` for a release build for the web (wgf.macro.Build).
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
			define: "wgf_binding",
			doc: "Where the binding is (this checkout), for hxcpp's build file, when it is on the class path rather than taken with -lib libwgf: what the binding's own check sets.",
			params: ["directory"]
		},
		{
			define: "wgf_full_host",
			doc: "A release build for the web ships libwgf's full host and wgf.js, without trying to trim them to the application's calls (wgf.macro.Build)."
		},
		{
			define: "wgf_no_bundle",
			doc: "A release build for the web ships the application's JS and libwgf's wgf.js as two files, unminified, rather than as one minified module (wgf.macro.Build)."
		},
		{
			define: "wgf_bundle",
			doc: "Set by the binding for a release build for the web (without -D wgf_no_bundle): each C call is a plain call into libwgf's wgf.js, which wgf.macro.Build makes one module with the application's JS. Not set by hand."
		},
		{
			define: "wgf_android_package",
			doc: "An Android build's application id (default org.libwgf.<the application's folder>): its name to Android, and what adb starts (wgf.macro.Android).",
			params: ["id"]
		},
		{
			define: "wgf_android_label",
			doc: "An Android build's name on the launcher (default the application's folder).",
			params: ["text"]
		},
		{
			define: "wgf_android_orientation",
			doc: "The screen orientations an Android build allows: any (the default), landscape, or portrait.",
			params: ["any|landscape|portrait"]
		},
		{
			define: "wgf_android_version_code",
			doc: "An Android build's version code, the number a store requires to grow with each upload (default 1).",
			params: ["n"]
		},
		{
			define: "wgf_android_version_name",
			doc: "An Android build's version as shown (default 1.0).",
			params: ["text"]
		},
		{
			define: "wgf_android_http",
			doc: "Whether an Android build downloads plain http beside https: allow (the default) or refuse, as libwgf's own packing's HTTP option.",
			params: ["allow|refuse"]
		},
		{
			define: "wgf_android_keystore",
			doc: "The keystore of the release key an Android build's APK is signed with (with wgf_android_key_alias); its passwords are read from WGF_APK_STORE_PASSWORD, and WGF_APK_KEY_PASSWORD where the key's differs. Without it, Android's debug key.",
			params: ["path"]
		},
		{
			define: "wgf_android_key_alias",
			doc: "The release key's alias in wgf_android_keystore.",
			params: ["alias"]
		},
		{
			define: "wgf_headless",
			doc: "Builds against libwgf's headless variant (lib/<platform>/debug-headless), which doesn't require a window or audio device."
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

	/** Registers the defines, and finds the libwgf the build is for (`WGF_HOME`). **/
	public static function register():Void {
		for (define in ALL)
			Compiler.registerCustomDefine(define, "libwgf");
		final cpp = Context.defined("cpp"), js = Context.defined("js");
		if (!(cpp || js) || Context.defined("display"))
			return;
		final home = Sys.getEnv("WGF_HOME");
		if (home == null || home == "")
			Context.fatalError("libwgf: WGF_HOME names the libwgf a build is for: an unpacked release of libwgf, or a libwgf checkout's dist/",
				Context.currentPos());
		if (!sys.FileSystem.exists(home))
			Context.fatalError('libwgf: WGF_HOME=$home is not there: it names an unpacked release of libwgf, or a libwgf checkout\'s dist/',
				Context.currentPos());
		final full = sys.FileSystem.fullPath(home);
		checkStaged(full);
		final platform = js ? "wasm32" : Context.defined("android") ? "android-arm64" : switch Sys.systemName() {
			case "Windows": Context.defined("mingw") ? "windows-x64-mingw" : "windows-x64-msvc";
			case "Mac": "macos-arm64";
			case _: "linux-x64";
		}
		final variant = (Context.defined("debug") ? "debug" : "release") + (Context.defined("wgf_headless") ? "-headless" : "");
		final lib = Path.join([full, "lib", platform, variant]);
		final archive = Path.join([lib, platform == "windows-x64-msvc" ? "wgf.lib" : "libwgf.a"]);
		if (!sys.FileSystem.exists(archive))
			Context.fatalError('libwgf: no libwgf $platform-$variant in $full (no $archive). '
				+ 'From a libwgf checkout, tools/stage_variant.py $platform-$variant stages it.', Context.currentPos());
		Compiler.define("wgf_home", full);
		Compiler.define("wgf_lib", lib);
		if (platform == "android-arm64")
			android(full);
		// a release for the web: one module with libwgf's wgf.js, minified (wgf.macro.Build)
		if (js && !Context.defined("debug") && !Context.defined("wgf_no_bundle"))
			Compiler.define("wgf_bundle");
	}

	/**
		The NDK an Android build compiles with, for hxcpp: libwgf's pinned one
		($WGF_HOME/cmake/android-ndk-version.txt), as libwgf finds it: $ANDROID_NDK_ROOT, else
		ndk/<version> in the SDK ($ANDROID_HOME, else $ANDROID_SDK_ROOT). Also its host's
		prebuilt folder, which hxcpp 4.3.2 doesn't find in a recent NDK.
	**/
	static function android(home:String):Void {
		final pinned = StringTools.trim(sys.io.File.getContent(Path.join([home, "cmake", "android-ndk-version.txt"])));
		var ndk = Sys.getEnv("ANDROID_NDK_ROOT");
		if (ndk == null || ndk == "") {
			final sdk = [Sys.getEnv("ANDROID_HOME"), Sys.getEnv("ANDROID_SDK_ROOT")].filter(s -> s != null && s != "")[0];
			if (sdk == null)
				Context.fatalError('libwgf: an Android build requires the NDK $pinned: set ANDROID_HOME to the SDK it is installed in '
					+ '(sdkmanager "ndk;$pinned"), or ANDROID_NDK_ROOT to the NDK', Context.currentPos());
			ndk = Path.join([sdk, "ndk", pinned]);
		}
		final properties = Path.join([ndk, "source.properties"]);
		if (!sys.FileSystem.exists(properties))
			Context.fatalError('libwgf: no NDK in $ndk (sdkmanager "ndk;$pinned")', Context.currentPos());
		final revision = ~/Pkg\.Revision\s*=\s*(\S+)/;
		if (!revision.match(sys.io.File.getContent(properties)) || revision.matched(1) != pinned)
			Context.fatalError('libwgf: the NDK in $ndk isn\'t $pinned, the one libwgf is built with', Context.currentPos());
		final prebuilt = Path.join([ndk, "toolchains", "llvm", "prebuilt"]);
		final hosts = sys.FileSystem.readDirectory(prebuilt).filter(name -> sys.FileSystem.isDirectory(Path.join([prebuilt, name])));
		if (hosts.length != 1)
			Context.fatalError('libwgf: the NDK in $ndk doesn\'t have one prebuilt host in $prebuilt', Context.currentPos());
		Compiler.define("ANDROID_NDK_ROOT", ndk);
		Compiler.define("ANDROID_HOST", hosts[0]);
		// hxcpp 4.3.2 strips with the NDK's old GNU strip, which r22 and later don't have:
		// wgf.macro.Android strips a release library with LLVM's as it packs it
		Compiler.define("nostrip");
	}

	/** Stops the build unless `home`, a staged libwgf, is the libwgf the binding was made from. **/
	static function checkStaged(home:String):Void {
		final pinned = wgf.impl.BuiltVersion.API_DIGEST;
		final path = Path.join([home, "libwgf-api.json"]);
		if (!sys.FileSystem.exists(path))
			Context.fatalError('libwgf: WGF_HOME=$home doesn\'t have a libwgf-api.json: is it an unpacked release of libwgf, or a checkout\'s dist/?',
				Context.currentPos());
		final staged:String = haxe.Json.parse(sys.io.File.getContent(path)).api_digest;
		if (staged != pinned)
			Context.fatalError('libwgf: the binding is made from libwgf api_digest $pinned, and $home is $staged. '
				+ 'Use the libwgf the binding names (its README), or move the binding to this one: '
				+ '`haxelib run libwgf gen --pin`, then its check.', Context.currentPos());
	}
	#end
}
