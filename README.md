# libwgf-haxe

libwgf's [Haxe](https://haxe.org) binding: games in Haxe on [libwgf](https://github.com/whirlinggizmo/libwgf).
libwgf knows nothing of it; this binding is the bridge. It is the haxelib `libwgf`, and its
package is `wgf` (`-lib libwgf`, `import wgf.*`).

- **On the web**, Haxe compiles to JS, which calls libwgf's JS binding (`wgf.js`) on libwgf's
  web host (`wgf-host.js` and `.wasm`).
- **On the desktop**, hxcpp links libwgf's archive (`libwgf.a`, or `wgf.lib` with MSVC).

Both come from a staged libwgf variant, made by libwgf's `tools/stage_variant.py`:
`<libwgf>/out/<platform>/<variant>`, with the web's files in `share/wgf/web/`.

## The libwgf it targets

`libwgf-api.json` is a copy of the libwgf API the binding was generated from. Today that is
libwgf 0.1.0, **api_digest `0e15c5d4c764dd45`** (libwgf `main` at 3f9b753). `api_digest` is
the fingerprint of everything a binding can bind. A build given `-D wgf_out=<variant>` stops
when the variant's `share/wgf/libwgf-api.json` has another one, and says what to run.

## Install

```sh
haxelib git libwgf https://github.com/whirlinggizmo/libwgf-haxe    # or: haxelib dev libwgf <this checkout>
```

Tested with Haxe 4.3.7, haxelib 4.2, and hxcpp 4.3.2. hxcpp releases from 4.3.106 on break
`haxe.zip.Uncompress` past 64 KiB of output (HaxeFoundation/hxcpp#1422). `haxelib.json`
lists no dependency: the desktop build needs hxcpp, and you choose which.

## A project

```sh
haxelib run libwgf init mygame --wgf-home <libwgf>/out
cd mygame
haxe build.web.hxml       # the web: bin/web/, served by any static server
haxe build.native.hxml    # the desktop: bin/native/Main
```

`init` writes `common.hxml`, `build.web.hxml`, `build.native.hxml`, `src/Main.hx`, `assets/`,
and a smoke autopilot file, from `template/`. Build files are named `<action>.<platform>.hxml`,
and each includes `common.hxml`, which holds what they share. `--wgf-home` is a libwgf's `out/`: the project builds against
`<platform>/debug` and `wasm32/debug` in it. `--native` and `--web` name other variants.

A program:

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

- **The web:** `haxe -lib libwgf --main Main --js bin/web/main.js -D js-es=6 -dce full -D wgf_out=<libwgf>/out/wasm32/debug --macro wgf.macro.Stage.files()`.
  `wgf.macro.Stage` copies the host and `wgf.js` beside the program, and `assets/`. A
  program's `web/` folder, when it has one, is its page and is copied in too. Without one,
  `index.html` is written the first time. The page makes the host,
  attaches the JS binding, and loads the program, which finds the binding at `globalThis.wgfJs`.
- **The desktop:** `haxe -lib libwgf --main Main --cpp bin/native -D HXCPP_M64 -D wgf_out=<libwgf>/out/<platform>/<variant>`.
  The variant must be built by the toolchain hxcpp uses (libwgf's MSVC presets for MSVC).
  Add `-D wgf_headless` for a headless variant.
- **Defines:** `haxe --help-user-defines` lists the binding's, each with what it does
  (`wgf.macro.Defines`, registered by `extraParams.hxml`). `-D wgf_autopilot` makes a build an
  autopilot can fly: natively it flies the file `LIBWGF_AUTOPILOT` names.
- **Behaviors:** a class extending `wgf.Behavior`, registered by its behavior's name
  (`Behavior.register("Rock", Rock.new)`), is made for each behavior of that name on an actor
  (an actor may have several), told of its actor's triggers, and ended with it or its actor.

## The binding's tools

They are Haxe, run on Haxe's interpreter: `haxelib run libwgf <command>`, or from a checkout
`haxe --run Run <command>`.

- `gen [--wgf <variant>] [--check]`: writes `src/wgf/`'s generated files from `libwgf-api.json`
  (`tools/Gen.hx`, `tools/Mapping.hx`). With `--wgf`, it first pins that variant's API.
- `check --wgf-home <libwgf>/out [--only STEPS] [--hxcpp <dir>]`: the binding's check
  (`tools/Check.hx`), against `<platform>/debug-headless` and `wasm32/debug-headless`. It
  checks that the generated files are current and the pin is the variants' API. It runs the
  binding's test (`test/`) and the feature test (`examples/feature-test/`, which reaches
  every call) under node and on hxcpp. It writes a project with `init` and builds it both ways.
  It builds every example and game with its `build.web.hxml` and `build.native.hxml`, and flies its
  playthrough under node and natively. The binding's own builds go in `build/check/`, with a
  haxelib repository of their own there. The projects build into their own `bin/`.
- `init`: above.

## Moving to a new libwgf

```sh
haxelib run libwgf gen --wgf <libwgf>/out/linux-x64/debug-headless
haxelib run libwgf check --wgf-home <libwgf>/out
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
- `test/`: the binding's test, and `node.mjs`, which runs a program built for JS under node.
- `examples/`: examples, the feature test and the game rung among them. `games/`: Asteroids,
  the racer, and Wardens, the binding's showcase. Each builds with
  `haxe build.web.hxml -D wgf_out=<libwgf>/out/wasm32/<variant>` and
  `haxe build.native.hxml -D wgf_out=<libwgf>/out/<platform>/<variant>`. The racer's and Wardens'
  `tools/` (Python) make their assets: the track, and the shaders, packed with libwgf's
  `pack_shader.py` from a staged variant. The assets they make are committed.
- `template/`: what `init` writes.
- `Run.hx`, `tools/`: the binding's tools.
- `docs/CONVENTIONS.md`: how this repository is written: its tools, its hxml files.
