# libwgf for Haxe

> libwgf is a C framework for games, natively and on the web. This is its Haxe binding: the haxelib `libwgf`, package `wgf` (`import wgf.*;`). Each kind of handle is a type with its calls as methods (`sprite.setTexture(texture)`), each header's other calls are a class of statics (`Window.setTitle`, `Keyboard.isDown`), and each enum is an enum abstract (`KeyboardKey.SPACE`). An application starts with `Runtime.run(init, tick, frame, shutdown)`.

This is the index: what libwgf has, by what a game does with it. Look here before writing something a game usually requires; it is likely a call. Each line names a type, links its file, and states what it is for. In that file every call is declared with its doc comment above it.

Every link is a file of the haxelib itself, relative to this file's folder, which `haxelib libpath libwgf` prints. A lookup is a local read, never a fetch.

## Start here

Three things are read before code is written:

1. **The calls:** [core](docs/sig/core.hx), with what the game draws with: [2d](docs/sig/2d.hx) or [3d](docs/sig/3d.hx), and [physics](docs/sig/physics.hx), [scenes](docs/sig/scenes.hx), or [net](docs/sig/net.hx), a server's side of the network, where it uses them. They list every call with its parameters, without the docs, so a type's whole file isn't required.
2. **How an application fits together:** the skeleton below, and "What Haxe changes".
3. **One example** close to the game, from "Examples" and "Games" at the end of this file.

Then a first version is written, and the compiler finds the mistakes. The rest is looked up as it is required:

- **One call's doc** is the comment above it in its type's file, found by a search for its name: `grep -B30 'function setSkin(' src/wgf/Ui.hx`. Where it says "See setSkin for the rest", the search is for that name instead. A whole file can be long (`Ui.hx` is about 50 KB).
- **A feature, by what it does:** "How do I..." and the sections below it.

`haxelib run libwgf init mygame` writes this application, its build files, and an autopilot file. It is a whole game's skeleton: a window, a design size, a layer, an actor with a component, input, probes, and text.

```haxe
@SKELETON@
```

```sh
export WGF_HOME=<libwgf>/dist      # the libwgf a build is made against: an unpacked release, or a checkout's dist/
haxe build.web.hxml -debug         # the web: bin/web/, served by any static server
haxe build.native.hxml -debug      # the desktop: bin/native/Main-debug
haxe build.android.hxml            # Android: bin/android/mygame.apk
```

A game is checked without being watched. It publishes what it is doing as probes (`Probe.setValue("score", score)`), and an autopilot file presses the keys and expects on the probes:

```sh
haxe build.native.hxml -debug -D wgf_autopilot -D wgf_headless
LIBWGF_AUTOPILOT=autopilot/smoke.autopilot bin/native/Main-debug     # logs "wgf_autopilot: PASS", or FAIL and each expectation that failed
```

Why something happened is measured, not guessed from screenshots: `haxelib run libwgf watch ship transform.rotation.z motion.spin.z --until "motion.spin.z < 0"` runs the game headless and sums up each value over its frames, and `inspect ship --frame 60` shows an actor then. With `--web`, `js:wgfInspect.<field>` reads `Main`'s static fields (`--help` lists the keys).

## What Haxe changes

These are the rules that the C names don't state. Each one stops a build or a run when it is missed.

- **A name is the C call's own.** `wgf_sprite_set_texture(sprite, texture)` is `sprite.setTexture(texture)`: the type is the call's prefix (`Sprite`), and the member is the rest in camel case. A call without a handle first is a static (`wgf_window_set_title` is `Window.setTitle`), and so is every `create` (`Sprite.create()`). A constant is on its type too: `WGF_COLOR_RED` is `Color.RED`, and `WGF_RNG_GLOBAL`, the application's own random sequence, is `Rng.GLOBAL` (`Rng.GLOBAL.nextRange(0, 1)`). A doc comment names other calls by their C names (`wgf_actor_find`), so a search for either spelling finds the call.
- **A handle is a number, and 0 is none.** `x.isNone()` is true for 0, and `x.isAlive()` is false for what was destroyed or released. A create that fails returns none; it doesn't throw. `cast 0` passes none.
- **Everything shown is an actor.** A `Sprite`, a `Shape2d`, a `Model`, a `Layer2d`, and a `Scene` each convert to `Actor` (`final ship:Actor = Shape2d.create();`), and an actor's calls are on each of them (`sprite.setPosition(x, y, 0)`).
- **A component is a view of its actor.** After `actor.addComponent(Component.MOTION)`, the component's calls are reached by typing the actor as it: `(actor : Motion).setVelocity(90, 0, 0)`, or `final motion:Motion = actor;`. The same holds for `Bounds`, `Lifetime`, `Collider`, `Arcade2d`, `Arcade3d`, `Body2d`, `Body3d`, `Joint2d`, and `Vehicle`. In the lists below, such a type is marked "on an actor".
- **A getter of a vector returns a `Vec2`, `Vec3`, or `Vec4`** (`actor.getPosition().x`). A list is an `Array<Float>` (`shape.setPolygon([16.0, 0, -12, -10, -12, 10])`). Where C fills an array that is passed, the Haxe call fills the array passed and returns the count.
- **The four callbacks may each be null.** `tick` runs at a fixed rate, for the game's logic (`Loop.getTickDeltaTime()`); `frame` runs once a frame, for input that is read once and for drawing. A layer is drawn by the application: `layer.draw()` in `frame`, or `Stage.draw()` where scenes are used.
- **Loading doesn't wait.** A create from a file returns its handle at once, and the file is loaded over the next frames: `Resource.getStatus(texture) == ResourceStatus.READY`. A handle is usable before then; a sprite is drawn once its texture is there. Files are found under the host set once (`Asset.setHost("assets")`), and `assets/` is copied beside the application by each build.
- **A behavior is a class.** A class extending `wgf.Behavior` overrides what it requires (`onCreate`, `onTick(dt)`, `onFrame(dt)`, `onTriggerEnter(other, layer)`, `onDestroy`), reads its actor as `actor`, and is registered by name before it is used: `Behavior.register("Rock", Rock.new)`. It is added in code (`actor.addBehavior("Rock")`) or by a scene file's line (`behavior name=Rock speed=3`, read with `getParamNumber("speed")`).
- **An optional part is off until its enable.** Twelve parts are each enabled by a call, made first in `init`: `App.enableGltf()`, and likewise `Physics2d`, `Physics3d`, `Characters`, `Vehicles`, `Emitters`, `Environments`, `Shadows`, `Arcade2d`, `Arcade3d`, `BitmapFonts`, and `Clips`. Before the call, whatever asks for the part is refused, with one error logged that names the call: a create returns none (`Mesh.create` of a glTF file, `Emitter2d.create`, `Environment.create`, `Clip2d.create`), a call returns false (`Physics3d.setGravity`, `light.setShadowCasting(true)`), a component isn't added, and a scene file's line is skipped. One part's enable doesn't enable another: a vehicle requires `App.enablePhysics3d()` and `App.enableVehicles()`. The call is also what links the part, so an application carries only the parts it enables; a define isn't required. `wgf/App.hx` lists what each part covers.
- **A member that doesn't compile doesn't exist.** The type's file is the reference: every member is there, with its parameters and its comment.
