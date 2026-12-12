package wgf;

import wgf.impl.BuiltVersion;
import wgf.impl.Raw;

/**
	Running an application: `Runtime.run(init, tick, frame, shutdown)` is libwgf's `wgf_app_run`
	for Haxe, and `Runtime.start` its `wgf_app_start`, the calls that accept callbacks (libwgf's
	docs/BINDINGS.md). It checks the library
	is the version the binding was made for, then passes C four trampolines, installed once
	(on the web, the JS binding's run installs them): each reads the handler statics below
	when it fires, so a handler changed later -- by the application, or by a hot reload
	swapping the classes -- is the one that runs, and on the web a second function doesn't enter
	the wasm table.

	Each trampoline also runs the behaviors (wgf.Behavior): before the application's tick, the
	ecs's events are taken and each behavior made, told of its triggers, or ended; then
	every behavior's tick, then the application's. The frame does the same with frames. A throw
	out of a handler is caught at the trampoline -- it would otherwise unwind through C --
	logged, and ends the run, so it is seen rather than repeated every frame.
**/
@:keep
#if cpp
@:cppFileCode("
#include \"wgf_app.h\"
#ifdef HX_ANDROID
/* Android: sokol_app owns the entry, and libwgf's sokol_main calls main, on Android's UI
   thread: here it runs the Haxe main (hxcpp_main, in a shared library), whose run returns
   with the window described. The callbacks come on sokol's own thread, attached to hxcpp's
   collector for each. */
#include <hx/Native.h>
extern \"C\" void hxcpp_main();
extern \"C\" int main(int argc, char **argv) { (void)argc; (void)argv; hxcpp_main(); return 0; }
#define WGF_HX_ATTACH ::hx::NativeAttach attached;
#else
#define WGF_HX_ATTACH
#endif
static void wgf_hx_init(void *user) { (void)user; WGF_HX_ATTACH ::wgf::Runtime_obj::dispatch(0); }
static void wgf_hx_tick(void *user) { (void)user; WGF_HX_ATTACH ::wgf::Runtime_obj::dispatch(1); }
static void wgf_hx_frame(void *user) { (void)user; WGF_HX_ATTACH ::wgf::Runtime_obj::dispatch(2); }
static void wgf_hx_shutdown(void *user) { (void)user; WGF_HX_ATTACH ::wgf::Runtime_obj::dispatch(3); }
extern \"C\" void wgf_app_priv_record_install(void); /* linked only when called: -D wgf_record */
")
#end
class Runtime {
	public static var onInit:Null<() -> Void>;
	public static var onTick:Null<() -> Void>;
	public static var onFrame:Null<() -> Void>;
	public static var onShutdown:Null<() -> Void>;

	static var faulted = false;

	/**
		Open the window and run, calling `init` once, `tick` at the tick rate (wgf.Loop),
		`frame` every frame, and `shutdown` after the last; any may be null. False when
		the library is another major or minor version than the binding, or C refuses
		(a run already going). On the web it returns at once and the browser runs the
		frames; natively, when the application has quit.
	**/
	public static function run(init:Null<() -> Void>, tick:Null<() -> Void>, frame:Null<() -> Void>,
			shutdown:Null<() -> Void>):Bool {
		if (!prepare(init, tick, frame, shutdown))
			return #if hotreload hotreload.Reloader.isReload() #else false #end;
		#if wgf_reach
		wgf.impl.Reach.hit(wgf.impl.Reach.NAMES.indexOf("wgf_app_run"));
		#end
		#if js
		// the JS binding's run: its trampolines, installed once, call these, which read the
		// handlers when they fire; it restores the wasm stack after each
		final ran:Bool = #if wgf_bundle js.Syntax.code("/*wgf:call*/wgf_app_run") #else Raw.binding["wgf_app_run"] #end
			(() -> dispatch(0), () -> dispatch(1), () -> dispatch(2), () -> dispatch(3));
		#elseif cpp
		final ran:Bool = untyped __cpp__("::wgf_app_run(wgf_hx_init, wgf_hx_tick, wgf_hx_frame, wgf_hx_shutdown, (void *)0)");
		#end
		#if (js && hotreload)
		if (ran)
			watchAssets();
		#end
		return ran || refused();
	}

	/**
		Start a run whose frames the application steps itself, for a loop of its own (a test's or a
		server's): `init` is called, then it returns. Each `App.step()` runs one frame, and returns
		false once the application has quit, after `shutdown`; `App.stop()` ends the run at once.
		Only in a headless build. False when the library is another major or minor version than the
		binding, or C refuses (a run already going, or a build with a window).
	**/
	public static function start(init:Null<() -> Void>, tick:Null<() -> Void>, frame:Null<() -> Void>,
			shutdown:Null<() -> Void>):Bool {
		#if !wgf_headless
		// C refuses it with a window: a build with one doesn't name the call at all
		return false;
		#else
		if (!prepare(init, tick, frame, shutdown))
			return #if hotreload hotreload.Reloader.isReload() #else false #end;
		#if wgf_reach
		wgf.impl.Reach.hit(wgf.impl.Reach.NAMES.indexOf("wgf_app_start"));
		#end
		#if js
		final started:Bool = #if wgf_bundle js.Syntax.code("/*wgf:call*/wgf_app_start") #else Raw.binding["wgf_app_start"] #end
			(() -> dispatch(0), () -> dispatch(1), () -> dispatch(2), () -> dispatch(3));
		#elseif cpp
		final started:Bool = untyped __cpp__("::wgf_app_start(wgf_hx_init, wgf_hx_tick, wgf_hx_frame, wgf_hx_shutdown, (void *)0)");
		#end
		return started || refused();
		#end
	}

	/**
		Sets the handlers, and readies the build's options, before run or start. False when the
		call to C isn't made: on a hot reload (the run is going already), or a version mismatch.
	**/
	static function prepare(init:Null<() -> Void>, tick:Null<() -> Void>, frame:Null<() -> Void>,
			shutdown:Null<() -> Void>):Bool {
		previous = [onInit, onTick, onFrame, onShutdown];
		onInit = init;
		onTick = tick;
		onFrame = frame;
		onShutdown = shutdown;
		#if hotreload
		// a hot reload's bundle runs its main again as it loads: the run is going already,
		// and the swap that follows sets the trampolines to this bundle's handlers
		if (hotreload.Reloader.isReload())
			return false;
		#end
		if (!versionMatches())
			return refused();
		#if cpp
		#if wgf_record
		// a build made to record a run by hand (-D wgf_record): never a shipped one
		untyped __cpp__("wgf_app_priv_record_install()");
		#end
		#if wgf_autopilot
		// a build an autopilot may fly (-D wgf_autopilot);
		// a shipped build doesn't link any of the runner
		App.enableAutopilot();
		#end
		#if wgf_reload
		// a build that loads its saved assets again in place (`wgf build`, `run`, and the checks
		// pass -D wgf_reload); a shipped one doesn't keep anything for a reload
		SceneFile.enableReload(); // and the other assets', which it turns on
		#end
		#end
		return true;
	}

	/** The handlers before run or start set them. **/
	static var previous:Array<Null<() -> Void>> = [null, null, null, null];

	/**
		Puts back the handlers run or start replaced, when C refuses it: a run already going keeps
		its own. Returns false.
	**/
	static function refused():Bool {
		onInit = previous[0];
		onTick = previous[1];
		onFrame = previous[2];
		onShutdown = previous[3];
		return false;
	}

	#if (js && hotreload)
	/**
		A page served by hotreload-hx (-D hotreload): its reloader asks the server for the files saved (a long
		poll of its own) and tells this, which loads each again in place (Asset.reload). One
		that can't be (Asset.canReload: a file that wasn't used to make anything) loads the page
		again. The server names each
		by its URL in the page, `/assets/<path>`; Asset.reload accepts the path.
	**/
	static var reloader:hotreload.Reloader;

	static function watchAssets():Void {
		reloader = new hotreload.Reloader();
		reloader.assetsChanged = function(urls:Array<String>) {
			for (url in urls) {
				final path = StringTools.startsWith(url, "/assets/") ? url.substr(8) : url;
				if (!Asset.canReload(path)) {
					js.Browser.location.reload();
					return;
				}
				Asset.reload(path);
			}
		};
	}
	#end

	/**
		Whether the library is the version the binding was made from, major and minor; a
		patch apart is compatible. On the web the host and the application are fetched and
		cached apart, so a page can pair an old one with a new one: this says so, rather
		than calls landing on the wrong functions.
	**/
	public static function versionMatches():Bool {
		#if js
		// the JS binding beside the application: made from the same headers as this binding,
		// or the calls this one makes may not be the ones it has
		final built:haxe.DynamicAccess<Dynamic> = #if wgf_bundle js.Syntax.code("BUILT_VERSION") #else Raw.binding["BUILT_VERSION"] #end;
		final stamp:String = built["headers"];
		if (stamp != BuiltVersion.HEADERS) {
			Log.message(LogLevel.ERROR,
				'wgf: the JS binding beside the application (wgf.js) was made from other headers (${stamp}) than '
				+ 'the application\'s binding (${BuiltVersion.HEADERS}): build the application and its page again');
			return false;
		}
		#end
		final major = Version.getMajor(), minor = Version.getMinor();
		if (major == BuiltVersion.MAJOR && minor == BuiltVersion.MINOR)
			return true;
		Log.message(LogLevel.ERROR,
			'wgf: the binding is for libwgf ${BuiltVersion.MAJOR}.${BuiltVersion.MINOR}, the library is ${Version.get()}: '
			+ 'rebuild the application against this library (or load the host it was built with)');
		return false;
	}

	/** A trampoline fired: 0 init, 1 tick, 2 frame, 3 shutdown. **/
	@:keep public static function dispatch(which:Int):Void {
		if (faulted && which != 3)
			return;
		try {
			switch which {
				case 0:
					if (onInit != null) onInit();
				case 1:
					Behavior.tickAll(Loop.getTickDeltaTime());
					// ticked while suspended for the behaviors' sake: the application's own tick waits
					if (onTick != null && !(Behavior.running && Loop.isSuspendedNow())) onTick();
				case 2:
					Behavior.frameAll(Loop.getFrameDeltaTime());
					if (onFrame != null) onFrame();
				default:
					Behavior.endAll();
					if (onShutdown != null) onShutdown();
			}
		} catch (e:haxe.Exception) {
			faulted = true;
			Log.message(LogLevel.ERROR, 'wgf: uncaught exception in ${["init", "tick", "frame", "shutdown"][which]}: '
				+ e.message + '\n' + e.stack.toString());
			App.quit();
		}
	}
}
