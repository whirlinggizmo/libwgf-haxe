# @NAME@

A game on [libwgf](https://github.com/whirlinggizmo/libwgf), in Haxe, through its binding
[libwgf-haxe](https://github.com/whirlinggizmo/libwgf-haxe) (`-lib libwgf`).

```sh
haxe build.web.hxml       # the web: bin/web/, served by any static server (index.html)
haxe build.native.hxml     # the desktop: bin/native/Main (Main.exe on Windows; Main-debug with -debug)
haxe build.android.hxml    # Android: bin/android/@NAME@.apk
```

A build uses the libwgf `WGF_HOME` names: an unpacked release of libwgf, or a libwgf
checkout's `dist/`. It stops when that isn't the libwgf the binding is made from. A build is
against libwgf's release variant, or its debug one with `-debug`.

Each build puts `assets/` beside the application, and `libwgf-THIRD_PARTY_NOTICES.md`, which
credits the code libwgf contains: ship it with the game. The web build also puts libwgf's host
and JS binding there (`wgf.macro.Stage`), and the Android build packs an APK. `common.hxml`
holds what the builds share, and each `build.<platform>.hxml` includes it.

The Android build requires the Android SDK (`ANDROID_HOME`) with the NDK libwgf is built with,
and a JDK: the binding's README, "Android", lists them. It prints how to install the APK on a
device and start it over adb.

`src/Main.hx` sets an 800 by 600 design, fitted to any window or screen with bars
(`Presentation.set`; libwgf's `wgf_presentation.h` has the other modes). Draw in those
coordinates, whatever the window's size.

The web build writes `bin/web/index.html` the first time, the binding's page. To make the page
the game's own, copy it into `web/`: from then on `web/` is copied beside the application instead.
`<body data-start="tap">` puts a tap to start over the game: its title, then "Tap to start"
once loaded. That tap starts its sound, and grants a fullscreen asked for at start
(`Window.requestFullscreen` before `Runtime.run`). The tap lands on that layer, not on the game.

## An autopilot run

`autopilot/smoke.autopilot` is two seconds of frames, a key pressed, and the game's probes
checked. Its format is libwgf's (its `BUILDING.md`, "Autopilot files"). A build made with
`-D wgf_autopilot` flies the file named by `LIBWGF_AUTOPILOT`:

```sh
haxe build.native.hxml -debug -D wgf_autopilot
LIBWGF_AUTOPILOT=autopilot/smoke.autopilot bin/native/Main-debug
```

## Shipping

Build without `-debug` and without `-D wgf_autopilot`: that is libwgf's release variants.
The web build then trims libwgf's host to the calls the game makes, when the Emscripten libwgf
is built with is here (the binding's README says more), and says so when it isn't. Ship
`libwgf-THIRD_PARTY_NOTICES.md` with the game.
