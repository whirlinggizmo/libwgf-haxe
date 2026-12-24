# libwgf-haxe

libwgf's [Haxe](https://haxe.org) binding: games in Haxe on [libwgf](https://github.com/whirlinggizmo/libwgf).
libwgf doesn't know of it; everything that requires both is here. It is the haxelib `libwgf`,
and its package is `wgf` (`-lib libwgf`, `import wgf.*`).

- **On the web**, Haxe is compiled to JS, which calls libwgf's JS binding (`wgf.js`) on
  libwgf's web host (`wgf-host.js` and `.wasm`).
- **On the desktop**, libwgf's archive (`libwgf.a`, or `wgf.lib` with MSVC) is linked by hxcpp.
- **On Android**, libwgf's Android archive is linked by hxcpp into a shared library, which is
  packed as an APK ("Android", below).

Each is taken from the libwgf that **`WGF_HOME`** names: an unpacked release of libwgf, or a
libwgf checkout's `dist/` (staged by its `tools/stage_variant.py`). That is the only setting.
A build's variant is found there, `lib/<platform>/<variant>/`:

- the platform is the target's: `wasm32` for the web; `android-arm64` for Android
  (`-D android`); otherwise for hxcpp the system's, `linux-x64`, `macos-arm64`, or
  `windows-x64-msvc` (`windows-x64-mingw` with `-D mingw`);
- the variant is `release`, or `debug` with `-debug`, and `-headless` is added with
  `-D wgf_headless` (a window and an audio device aren't required).

libwgf's JS binding is its `js/wgf.js`, and the headers are its `include/`.

A release build for the web (without `-debug`) is made small two ways:

- **The host is trimmed** to the calls the application makes: it is linked again from
  libwgf's release archive, with link-time optimization, by libwgf's
  `$WGF_HOME/tools/trim_host.py`. This requires the Emscripten libwgf is built with
  (`$WGF_HOME/cmake/emscripten-version.txt`, found through `EMSDK` or `emcc` on `PATH`) and
  Python to start it. Without them the full host is shipped, and a warning says so.
  `-D wgf_full_host` skips the trim. The trimmed files are kept in `bin/wgf-trim/` and are
  linked again only when the calls or libwgf change.
- **The JS is one module.** libwgf's `wgf.js` and the application's JS are joined, each call a
  plain call, and minified with Emscripten's terser, by which every call the application
  doesn't make is dropped. The `wgf.js` beside it is a small stand-in, so a page that calls
  `wgf.attach(host)` before the application is loaded works unchanged. Without Emscripten the
  module is shipped unminified, and a warning says so. `-D wgf_no_bundle` keeps the two files
  apart.

Asteroids' release folder is about 220 KB gzipped this way (the host 210 KB, its JS 10 KB),
where a debug build's is over 1 MB.

`libwgf-THIRD_PARTY_NOTICES.md` is put beside each build's application, a copy of libwgf's
`THIRD_PARTY_NOTICES.md`, and an APK carries it in its `assets/`. It credits the code libwgf
vendors, and some of those licenses require their notice with every copy: it is shipped with the
application.

A desktop application that makes a WebTransport session (`Webtransport`) is given MsQuic
beside it, as a player's machine doesn't have it: `libmsquic.so` on Linux, `msquic.dll` on
Windows, the one staged with libwgf's variant. It is shipped with the application. An
application that doesn't make a session is built without it, and a copy left from an earlier
build is removed.

## The libwgf it targets

`libwgf-api.json` is a copy of the libwgf API the binding was generated from. Today that is
libwgf 0.1.0, **api_digest `df20f21bbb206af6`**, staged in the layout libwgf has had from
f08908d on (`WGF_HOME`). `api_digest` is the fingerprint of everything a binding can bind. A
build is stopped when `$WGF_HOME/libwgf-api.json` has another one, and the error names the
command to run.

## Install

```sh
haxelib git libwgf https://github.com/whirlinggizmo/libwgf-haxe    # or: haxelib dev libwgf <this checkout>
```

Tested with Haxe 4.3.7, haxelib 4.2, and hxcpp 4.3.2. hxcpp releases from 4.3.106 on break
`haxe.zip.Uncompress` past 64 KiB of output (HaxeFoundation/hxcpp#1422). `haxelib.json`
doesn't list a dependency: hxcpp is required by the desktop build, and the version is the
user's choice.

## A project

```sh
export WGF_HOME=<libwgf>/dist     # or an unpacked release of libwgf
haxelib run libwgf init mygame
cd mygame
haxe build.web.hxml -debug       # the web: bin/web/, served by any static server
haxe build.native.hxml -debug    # the desktop: bin/native/Main-debug (hxcpp's name with -debug)
haxe build.android.hxml          # Android: bin/android/mygame.apk ("Android", below)
```

`common.hxml`, `build.web.hxml`, `build.native.hxml`, `build.android.hxml`, `src/Main.hx`,
`assets/`, a smoke autopilot file, and `AGENTS.md` (which points an agent at the binding's
index, `llms.txt`) are written by `init`, from `template/`. Build files are
named `<action>.<platform>.hxml`, and each includes `common.hxml`, which holds what they share.
A libwgf isn't named in them. Without `-debug`, a build is made against libwgf's release
variants: that is the one to ship.

An application:

```haxe
import wgf.*;

class Main {
	static var world:Layer2d;
	static var ship:Shape2d;

	static function main() {
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		world = Layer2d.create();
		ship = Shape2d.create();
		ship.setPolygon([16.0, 0, -12, -10, -12, 10]);
		ship.setParent(world);
	}

	static function frame() {
		ship.setRotation(0, 0, Time.getSeconds());
		world.draw();
	}
}
```

### Building by hand

- **The web:** `haxe -lib libwgf --main Main --js bin/web/main.js -D js-es=6 -dce full --macro wgf.macro.Build.assemble()`.
  The host, `wgf.js`, `assets/`, and libwgf's notices are copied beside the application by
  `wgf.macro.Build`. An application's `web/` folder, when there is one, is its page and is
  copied in too. Without one, `index.html` is written the first time. By the page, the host is
  made, the JS binding attached, and the application loaded; the binding is found by the
  application at `globalThis.wgfJs`.
- **The desktop:** `haxe -lib libwgf --main Main --cpp bin/native -D HXCPP_M64`.
  The variant must be built by the toolchain hxcpp uses (libwgf's MSVC presets for MSVC, or
  MinGW's with `-D mingw`). `-D wgf_headless` selects a headless variant. Only the
  libwgf calls an application makes are linked: the binding's generated classes are marked
  `@:dce`, so a call that isn't made isn't compiled, and the libwgf behind it isn't linked. A
  release link also drops the code that isn't called (`--gc-sections`, `-dead_strip` on macOS;
  `project/Build.xml`), as libwgf's own release links do. Asteroids' release executable is
  3.8 MB.
- **Defines:** the binding's are listed by `haxe --help-user-defines`, each with what it does
  (`wgf.macro.Defines`, registered by `extraParams.hxml`). `-D wgf_autopilot` makes a build an
  autopilot can fly: natively, the file `LIBWGF_AUTOPILOT` names is flown.
- **Behaviors:** a class extending `wgf.Behavior` is registered by its behavior's name
  (`Behavior.register("Rock", Rock.new)`). One is made for each behavior of that name on an
  actor (an actor may have several), told of its actor's triggers, and ended with it or its
  actor. It isn't ticked while its actor is paused or disabled, so it can't enable its own actor
  again.

## Watching a run

A run's values over frames are read from its own log, in place of guessing from screenshots.
`haxelib run libwgf watch`, from a project's folder, builds it for a headless run, flies it by
an autopilot that dumps the world after each frame watched, and sums up each key
named:

```sh
haxelib run libwgf watch ship transform.rotation.z motion.spin.z --frames 120 --every 10
haxelib run libwgf watch --web ship js:wgfInspect.frames --until "js:wgfInspect.frames >= 60"
haxelib run libwgf inspect --log bin/watch.log ship --frame 60
```

- **What is read:** a selector names actors as a scene file does: a path (`world/ship`), a
  pattern (`world/rock*`), `@<behavior>`, or `*`. A key is a component's field
  (`transform.position.x`, `motion.velocity`), `count`, `up`, `tilt`, `speed`, or on the web
  a JavaScript expression (`js:<expression>`), evaluated as each frame's dump starts.
- **What is printed:** each key's first and last values, its min, max, and mean, when it
  changed, and a table of frames (`--rows`). `--until "<key> <op> <value>"` adds the first frame
  the condition holds. `inspect` shows an actor's dump at a frame.
- **The run:** natively by default, on the web under node with `--web`. `--frames N` frames
  from `--from F` (120 from 0) are watched, one of every `--every K`. `--base FILE` flies an
  autopilot meanwhile (its own end, dumps, and screenshots left out). The autopilot is written
  as `bin/watch.autopilot`, and the log as `bin/watch.log`, which `--log` reads again without
  another run. `--no-build` runs the last build.
- **The application's own state:** on the web, a `js:` key is evaluated on the global object at
  each frame dumped. The template's `Main` puts itself there as `wgfInspect`
  (`js.Lib.global.wgfInspect = Main`), so `js:wgfInspect.frames` reads `Main.frames`. An inline
  field doesn't exist in the JavaScript, so it can't be read. Natively, only the world is read.

The dump format is libwgf's, and the tool is a port of libwgf's own (`tools/dumps.py`).

## Android

`haxe build.android.hxml` (`-D android -D HXCPP_ARM64`) is built for 64-bit ARM, Android 8.0
(API 26) or later, with OpenGL ES 3. The application and libwgf's
`lib/android-arm64/<variant>/libwgf.a` are linked by hxcpp into one shared library. It is
packed by `wgf.macro.Android` as `bin/android/<folder>.apk`, signed with Android's debug key
or a release key ("Signing", below), and the commands to install it on a device and start it
are printed:

```sh
adb install -r bin/android/mygame.apk
adb shell am start -n org.libwgf.mygame/android.app.NativeActivity
adb logcat -s libwgf stdout      # what is logged and printed
```

- **What is required:**
  - the Android SDK, `ANDROID_HOME`;
  - in the SDK, the NDK libwgf is built with (`$WGF_HOME/cmake/android-ndk-version.txt`,
    27.3.13750724: `sdkmanager "ndk;27.3.13750724"`), or `ANDROID_NDK_ROOT` set to it;
  - build-tools 35.0.0 and platform android-35, with which the APK is packed;
  - a JDK: the debug key is made once by keytool, in `~/.android/debug.keystore`, and
    apksigner is run on Java.
- **The APK:** its activity is Android's NativeActivity, by which libwgf's entry is called, so
  there isn't any Java. The application's `assets/` is packed in the APK, which is libwgf's
  root on Android, so `assets` is read as on the desktop. Saved files are kept in the
  application's own files directory.
- **16 KB pages:** the library is linked, and stored in the APK, aligned for 16 KB pages,
  which a device may have from Android 15 on. It is loaded on a device with 4 KB pages too.
  A library linked before this is linked again once its `lib*-64.so` in `bin/android/` is
  deleted.
- **The network:** downloads (`Asset.setFetching(true)`), HTTP requests (`Http`), and
  WebSockets (`Websocket`) are made by libwgf's own clients, and a WebTransport session
  (`Webtransport`) with MsQuic. The INTERNET permission is asked for only where the library
  links one of them. With a WebTransport session, the `libmsquic.so` staged with libwgf's
  android-arm64 variant is packed beside the library; without one staged, the APK is packed
  without it (the build says so), and a session is CLOSED.
  Plain http is allowed beside https by default; `-D wgf_android_http=refuse` refuses it.
- **Defines:** `-D wgf_android_package=<id>` is its application id (default
  `org.libwgf.<folder>`), `-D wgf_android_label=<text>` its name on the launcher, and
  `-D wgf_android_orientation=landscape` (or `portrait`) its screen.
  `-D wgf_android_version_code=<n>` is the number a store requires to grow with each upload
  (default 1), and `-D wgf_android_version_name=<text>` the version shown (default 1.0).
- **Signing:** by default the APK is signed with Android's debug key, and is debuggable. A
  release key is named by `-D wgf_android_keystore=<path>` and `-D wgf_android_key_alias=<alias>`,
  as libwgf's own packing names one. Its passwords are read from the environment,
  `WGF_APK_STORE_PASSWORD`, and `WGF_APK_KEY_PASSWORD` where the key's differs: they are passed
  to apksigner by name, so they don't appear in a command, an hxml file, or a log. An APK
  signed with a release key isn't debuggable, as a store requires. A keystore is made once
  with the JDK's keytool, and is kept out of the repository:

  ```sh
  keytool -genkeypair -keystore release.keystore -alias mygame -keyalg RSA -keysize 2048 -validity 10000
  WGF_APK_STORE_PASSWORD=... haxe build.android.hxml -D wgf_android_keystore=release.keystore -D wgf_android_key_alias=mygame
  ```
- **An autopilot:** with `-D wgf_autopilot`, the application's `autopilot/` is packed in the
  APK too. An autopilot is named by the intent's `autopilot` extra, as `LIBWGF_AUTOPILOT` names
  one on the desktop, and its verdict is written to the log:
  `adb shell am start -S -n <id>/android.app.NativeActivity --es autopilot autopilot/smoke.autopilot`.
- **Variants:** `release`, or `debug` with `-debug`. A headless Android variant isn't staged
  by libwgf. A release library is stripped as it is packed.
- **hxcpp:** 4.3.2, haxelib's release, builds for Android only with its compile cache off
  (`HXCPP_COMPILE_CACHE` unset in `~/.hxcpp_config.xml`). With the cache, its runtime is
  archived with the NDK's old GNU `ar`, which NDK r22 and later don't have, and that can't be
  changed from the binding. LLVM's is used by hxcpp from git. 4.3.2's other two problems are
  worked around: the NDK's host folder is named for it, and the library is stripped with
  LLVM's `llvm-strip` instead.
- **On the phone:** gamepads, tilt, orientation, the safe area, a keyboard's keys, and the
  on-screen keyboard for a UI's text field are read as on the other platforms. Fullscreen is
  immersive mode, on by default: the system bars are shown by `Window.requestFullscreen(false)`.
- **Not yet:** a game whose controls are keys requires touch controls of its own to be played
  on a phone.

## The binding's tools

They are Haxe, run on Haxe's interpreter: `haxelib run libwgf <command>`, or from a checkout
`haxe --run Run <command>`.

- `gen [--pin] [--check]`: `src/wgf/`'s generated files and `llms.txt` are written from
  `libwgf-api.json` (`tools/Gen.hx`, `tools/Mapping.hx`, `tools/Llms.hx`). With `--pin`,
  `WGF_HOME`'s API is pinned first.
- `check [--only STEPS] [--hxcpp <dir>]`: the binding's check (`tools/Check.hx`), against
  `WGF_HOME`'s `lib/<platform>/debug-headless` and `lib/wasm32/debug-headless`. These are
  checked:
  - the generated files are current, and the pin is `WGF_HOME`'s API;
  - the binding's test (`test/`) and the feature test (`examples/feature-test/`, by which
    every call is reached), under node and on hxcpp;
  - a project written by `init`, built both ways, and its run watched by `watch` on each;
  - every example and game, built with its `build.web.hxml` and `build.native.hxml`, its
    playthrough flown under node and natively, and the games' tools run with `--check`;
  - with libwgf's Android variant and the SDK, each game's APK, built and verified; with one
    device over adb, it is installed, its playthrough flown there in real time, and its log
    read for the verdict and for errors.

  The binding's own builds are put in `build/check/`, with a haxelib repository of their own
  there. The projects are built into their own `bin/`.
- `init`: above.
- `watch`, `inspect`: above, "Watching a run" (`tools/Watch.hx`, `tools/Dumps.hx`).

## Moving to a new libwgf

```sh
export WGF_HOME=<the new libwgf>
haxelib run libwgf gen --pin
haxelib run libwgf check
```

Then `libwgf-api.json`, `src/wgf/`, `llms.txt`, and `docs/libwgf/` (libwgf's guides to its scene
files and autopilot files, copied by `--pin`) are committed together.

## What's here

- `src/wgf/*.hx`: the API, generated by `tools/Gen.hx`, one member per C call (as each file's
  top says, the generator is edited, not the files). `impl/Raw.js.hx` and `impl/Raw.cpp.hx` are
  the C calls for each target. `impl/BuiltVersion.hx` is the libwgf the binding was made from.
- Written by hand: `src/wgf/Runtime.hx`, `Behavior.hx`, `Vec2.hx`, `Vec3.hx`, `Vec4.hx`,
  `Quat.hx` (wgf_quat.h's math, which is header-only in C, in Haxe), `impl/Host.js.hx`,
  `impl/Host.cpp.hx`, and `macro/` (the defines, the pin's check, `Build`, the web page it writes,
  and `Android`, the APK's packing).
- `llms.txt`: the index for agents (llmstxt.org), generated by `tools/Llms.hx`: what libwgf
  has by what a game does with it, a line a type, each linking its file here. Its groups and
  worked lines are libwgf's own (`libwgf-api.json`'s `index`); "Start here" is the template's
  application, and "What Haxe changes" is `tools/llms.head.md`, written by hand.
- `project/Build.xml`: hxcpp's link of the staged archive.
- `test/`: the binding's test. `tools/node.mjs`: the runner by which an application built for
  JS is run under node, by the check and by `watch --web`.
- `examples/`: examples, the feature test and the game rung among them. `games/`: Asteroids,
  the racer, and Wardens, the binding's showcase. Each is built with `haxe build.web.hxml`,
  `haxe build.native.hxml`, and `haxe build.android.hxml` (`-debug` for libwgf's debug
  variants). The racer's and Wardens' assets are made by their `tools/` (Haxe, run with
  `haxe -cp tools --run <Tool>` from the game's folder): the track, the kit's pieces, the
  lap's recording, and the shaders, packed with libwgf's `wgf-pack-shader`
  (`$WGF_HOME/bin/<os>-<cpu>/`). The assets made are committed.
- `template/`: what is written by `init`.
- `Run.hx`, `tools/`: the binding's tools.
- `docs/CONVENTIONS.md`: how this repository is written: its tools, its hxml files, its prose.

## License

zlib ([LICENSE](LICENSE)), as libwgf is. haxelib.json says BSD, because zlib isn't in
haxelib's list of licenses (helix's haxelibs do the same); LICENSE is what applies. An
application built with libwgf ships libwgf's `THIRD_PARTY_NOTICES.md`, which is put beside it
by each build as `libwgf-THIRD_PARTY_NOTICES.md`.
