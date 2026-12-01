# libwgf-haxe

libwgf's [Haxe](https://haxe.org) binding: games in Haxe on [libwgf](https://github.com/whirlinggizmo/libwgf).
libwgf doesn't know of it; this binding is the bridge. It is the haxelib `libwgf`, and its
package is `wgf` (`-lib libwgf`, `import wgf.*`).

- **On the web**, Haxe compiles to JS, which calls libwgf's JS binding (`wgf.js`) on libwgf's
  web host (`wgf-host.js` and `.wasm`).
- **On the desktop**, hxcpp links libwgf's archive (`libwgf.a`, or `wgf.lib` with MSVC).

Both come from the libwgf that **`WGF_HOME`** names: an unpacked release of libwgf, or a
libwgf checkout's `dist/` (staged by its `tools/stage_variant.py`). That is the only setting.
A build picks its variant there, `lib/<platform>/<variant>/`:

- the platform is the target's: `wasm32` for the web; for hxcpp the system's, `linux-x64`,
  `macos-arm64`, or `windows-x64-msvc` (`windows-x64-mingw` with `-D mingw`);
- the variant is `release`, or `debug` with `-debug`, and `-headless` is added with
  `-D wgf_headless` (no window or audio device).

libwgf's JS binding is its `js/wgf.js`, and the headers its `include/`.

A release build for the web (no `-debug`) is made small two ways:

- **The host is trimmed** to the calls the application makes, linked again from libwgf's
  release archive with link-time optimization by libwgf's `$WGF_HOME/tools/trim_host.py`.
  This requires the Emscripten libwgf is built with (`$WGF_HOME/cmake/emscripten-version.txt`,
  found through `EMSDK` or `emcc` on `PATH`) and Python to start it. Without them the build
  ships the full host, and says so. `-D wgf_full_host` skips it. The trimmed files are kept in
  `bin/wgf-trim/` and linked again only when the calls or libwgf change.
- **The JS is one module.** libwgf's `wgf.js` and the application's JS are put together, each
  call a plain call, and minified with Emscripten's terser, which drops every call the
  application doesn't make. The `wgf.js` beside it is a small stand-in, so a page that calls
  `wgf.attach(host)` before loading the application works unchanged. Without Emscripten the
  module ships unminified, and the build says so. `-D wgf_no_bundle` keeps the two files apart.

Asteroids' release folder is about 220 KB gzipped this way (the host 210 KB, its JS 10 KB),
where a debug build's is over 1 MB.

Each build puts `libwgf-THIRD_PARTY_NOTICES.md` beside the application, a copy of libwgf's
`THIRD_PARTY_NOTICES.md`. It credits the code libwgf vendors, and some of those licenses ask
that their notice go with every copy: ship it with the application.

## The libwgf it targets

`libwgf-api.json` is a copy of the libwgf API the binding was generated from. Today that is
libwgf 0.1.0, **api_digest `0e15c5d4c764dd45`**, staged in the layout libwgf has from
f08908d on (`WGF_HOME`). `api_digest` is the fingerprint of everything a binding can bind. A
build stops when `$WGF_HOME/libwgf-api.json` has another one, and says what to run.

## Install

```sh
haxelib git libwgf https://github.com/whirlinggizmo/libwgf-haxe    # or: haxelib dev libwgf <this checkout>
```

Tested with Haxe 4.3.7, haxelib 4.2, and hxcpp 4.3.2. hxcpp releases from 4.3.106 on break
`haxe.zip.Uncompress` past 64 KiB of output (HaxeFoundation/hxcpp#1422). `haxelib.json`
doesn't list a dependency: the desktop build requires hxcpp, and you choose which.

## A project

```sh
export WGF_HOME=<libwgf>/dist     # or an unpacked release of libwgf
haxelib run libwgf init mygame
cd mygame
haxe build.web.hxml -debug       # the web: bin/web/, served by any static server
haxe build.native.hxml -debug    # the desktop: bin/native/Main-debug (hxcpp's name with -debug)
```

`init` writes `common.hxml`, `build.web.hxml`, `build.native.hxml`, `src/Main.hx`, `assets/`,
and a smoke autopilot file, from `template/`. Build files are named `<action>.<platform>.hxml`,
and each includes `common.hxml`, which holds what they share. The files don't name a libwgf.
Without `-debug`, a build is against libwgf's release variants: that is the one to ship.

An application:

```haxe
import wgf.*;

class Main {
	static var world:Stage2d;
	static var ship:Shape2d;

	static function main() {
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		world = Stage2d.create();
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

- **The web:** `haxe -lib libwgf --main Main --js bin/web/main.js -D js-es=6 -dce full --macro wgf.macro.Stage.files()`.
  `wgf.macro.Stage` copies the host and `wgf.js` beside the application, `assets/`, and libwgf's notices. A
  application's `web/` folder, when it has one, is its page and is copied in too. Without one,
  `index.html` is written the first time. The page makes the host,
  attaches the JS binding, and loads the application, which finds the binding at `globalThis.wgfJs`.
- **The desktop:** `haxe -lib libwgf --main Main --cpp bin/native -D HXCPP_M64`.
  The variant must be built by the toolchain hxcpp uses (libwgf's MSVC presets for MSVC, or
  MinGW's with `-D mingw`). Add `-D wgf_headless` for a headless variant.
- **Defines:** `haxe --help-user-defines` lists the binding's, each with what it does
  (`wgf.macro.Defines`, registered by `extraParams.hxml`). `-D wgf_autopilot` makes a build an
  autopilot can fly: natively it flies the file `LIBWGF_AUTOPILOT` names.
- **Behaviors:** a class extending `wgf.Behavior`, registered by its behavior's name
  (`Behavior.register("Rock", Rock.new)`), is made for each behavior of that name on an actor
  (an actor may have several), told of its actor's triggers, and ended with it or its actor.

## The binding's tools

They are Haxe, run on Haxe's interpreter: `haxelib run libwgf <command>`, or from a checkout
`haxe --run Run <command>`.

- `gen [--pin] [--check]`: writes `src/wgf/`'s generated files from `libwgf-api.json`
  (`tools/Gen.hx`, `tools/Mapping.hx`). With `--pin`, it first pins `WGF_HOME`'s API.
- `check [--only STEPS] [--hxcpp <dir>]`: the binding's check (`tools/Check.hx`), against
  `WGF_HOME`'s `lib/<platform>/debug-headless` and `lib/wasm32/debug-headless`. It checks
  that the generated files are current and the pin is `WGF_HOME`'s API. It runs the
  binding's test (`test/`) and the feature test (`examples/feature-test/`, which reaches
  every call) under node and on hxcpp. It writes a project with `init` and builds it both ways.
  It builds every example and game with its `build.web.hxml` and `build.native.hxml`, and flies its
  playthrough under node and natively, and runs the games' tools' `--check`. The binding's own builds go in `build/check/`, with a
  haxelib repository of their own there. The projects build into their own `bin/`.
- `init`: above.

## Moving to a new libwgf

```sh
export WGF_HOME=<the new libwgf>
haxelib run libwgf gen --pin
haxelib run libwgf check
```

Then commit `libwgf-api.json` and `src/wgf/` together.

## What's here

- `src/wgf/*.hx`: the API, generated by `tools/Gen.hx`, one member per C call (each file says
  so at its top: edit the generator, never them). `impl/Raw.js.hx` and `impl/Raw.cpp.hx` are
  the C calls for each target. `impl/BuiltVersion.hx` is the libwgf the binding was made from.
- Written by hand: `src/wgf/Runtime.hx`, `Behavior.hx`, `Vec2.hx`, `Vec3.hx`, `Vec4.hx`,
  `impl/Host.js.hx`, `impl/Host.cpp.hx`, and `macro/` (the defines, the pin's check, `Stage`,
  and the web page it writes).
- `project/Build.xml`: hxcpp's link of the staged archive.
- `test/`: the binding's test, and `node.mjs`, which runs an application built for JS under node.
- `examples/`: examples, the feature test and the game rung among them. `games/`: Asteroids,
  the racer, and Wardens, the binding's showcase. Each builds with `haxe build.web.hxml` and
  `haxe build.native.hxml` (`-debug` for libwgf's debug variants). The racer's and Wardens'
  `tools/` (Haxe, run with `haxe -cp tools --run <Tool>` from the game's folder) make their
  assets: the track, the kit's pieces, the lap's recording, and the shaders, packed with
  libwgf's `wgf-pack-shader` (`$WGF_HOME/bin/<os>-<cpu>/`). The assets they make are committed.
- `template/`: what `init` writes.
- `Run.hx`, `tools/`: the binding's tools.
- `docs/CONVENTIONS.md`: how this repository is written: its tools, its hxml files.

## License

zlib ([LICENSE](LICENSE)), as libwgf is. haxelib.json says BSD, because haxelib's list of
licenses doesn't have zlib (helix's haxelibs do the same); LICENSE is what applies. An application built with libwgf ships libwgf's
`THIRD_PARTY_NOTICES.md`, which each build puts beside it as `libwgf-THIRD_PARTY_NOTICES.md`.
