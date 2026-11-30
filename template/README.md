# @NAME@

A game on [libwgf](https://github.com/whirlinggizmo/libwgf), in Haxe, through its binding
[libwgf-haxe](https://github.com/whirlinggizmo/libwgf-haxe) (`-lib libwgf`).

```sh
haxe build.web.hxml       # the web: bin/web/, served by any static server (index.html)
haxe build.native.hxml     # the desktop: bin/native/Main (Main.exe on Windows)
```

Each build puts `assets/` beside the program, and the web build libwgf's host and JS binding
too (`wgf.macro.Stage`). `common.hxml` holds what both builds share, and each
`build.<platform>.hxml` includes it. `-D wgf_out` in each build file names the staged libwgf variant it is
for: the build stops when it isn't the libwgf the binding is made from.

`src/Main.hx` sets an 800 by 600 design, fitted to any window or screen with bars
(`Presentation.set`; libwgf's `wgf_presentation.h` has the other modes). Draw in those
coordinates, whatever the window's size.

The web build writes `bin/web/index.html` the first time, the binding's page. To make the page
the game's own, copy it into `web/`: from then on `web/` is copied beside the program instead.
`<body data-start="tap">` puts a tap to start over the game: its title, then "Tap to start"
once loaded. That tap starts its sound, and grants a fullscreen asked for at start
(`Window.requestFullscreen` before `Runtime.run`). The tap lands on that layer, not on the game.

## An autopilot run

`autopilot/smoke.autopilot` is two seconds of frames, a key pressed, and the game's probes
checked. Its format is libwgf's (its `BUILDING.md`, "Autopilot files"). A build made with
`-D wgf_autopilot` flies the file named by `LIBWGF_AUTOPILOT`:

```sh
haxe build.native.hxml -D wgf_autopilot
LIBWGF_AUTOPILOT=autopilot/smoke.autopilot bin/native/Main
```

## Shipping

Build against libwgf's release variants (`-D wgf_out=<libwgf>/out/<platform>/release`, and
`wasm32/release` for the web), without `-D wgf_autopilot`.
