# @NAME@

A game on [libwgf](https://github.com/whirlinggizmo/libwgf), in Haxe, through its binding
[libwgf-haxe](https://github.com/whirlinggizmo/libwgf-haxe) (`-lib libwgf`).

```sh
haxe build.web.hxml       # the web: bin/web/, served by any static server (index.html)
haxe build.native.hxml     # the desktop: bin/native/Main (Main.exe on Windows; Main-debug with -debug)
haxe build.android.hxml    # Android: bin/android/@NAME@.apk
```

A build is made against the libwgf `WGF_HOME` names: an unpacked release of libwgf, or a
libwgf checkout's `dist/`. It is stopped when that isn't the libwgf the binding is made from.
libwgf's release variant is used, or its debug one with `-debug`.

`assets/` is put beside the application by each build, with `libwgf-THIRD_PARTY_NOTICES.md`,
which credits the code libwgf contains: it is shipped with the game. For the web, libwgf's host
and JS binding are put there too (`wgf.macro.Build`); for Android, an APK is packed.
`common.hxml` holds what the builds share, and each `build.<platform>.hxml` includes it.

The Android build requires the Android SDK (`ANDROID_HOME`) with the NDK libwgf is built with,
and a JDK: they are listed in the binding's README, "Android". The commands to install the APK
on a device and start it over adb are printed by the build.

An 800 by 600 design is set in `src/Main.hx`, fitted to any window or screen with bars
(`Presentation.set`; the other modes are in libwgf's `wgf_presentation.h`). It is drawn in
those coordinates, whatever the window's size.

`bin/web/index.html`, the binding's page, is written by the web build the first time. To make
the page the game's own, it is copied into `web/`: from then on `web/` is copied beside the
application instead. With `<body data-start="tap">`, a tap to start is shown over the game: its
title, then "Tap to start" once loaded. By that tap its sound is started, and a fullscreen
asked for at start (`Window.requestFullscreen` before `Runtime.run`) is granted. The tap lands
on that layer, not on the game.

## An autopilot run

`autopilot/smoke.autopilot` is two seconds of frames, a key pressed, and the game's probes
checked. Its format is libwgf's (its `BUILDING.md`, "Autopilot files"). In a build made with
`-D wgf_autopilot`, the file named by `LIBWGF_AUTOPILOT` is flown:

```sh
haxe build.native.hxml -debug -D wgf_autopilot
LIBWGF_AUTOPILOT=autopilot/smoke.autopilot bin/native/Main-debug
```

## Shipping

A shipped build is made without `-debug` and without `-D wgf_autopilot`: libwgf's release
variants. For the web, libwgf's host is then trimmed to the calls the game makes, when the
Emscripten libwgf is built with is installed (more is in the binding's README), and a warning
says so when it isn't. `libwgf-THIRD_PARTY_NOTICES.md` is shipped with the game.
