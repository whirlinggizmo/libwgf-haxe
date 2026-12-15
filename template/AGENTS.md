# @NAME@

A game on libwgf, in Haxe, through its binding, the haxelib `libwgf` (`import wgf.*;`).

## Before writing code

The binding's index is `llms.txt`, in the folder that `haxelib libpath libwgf` prints. It is
read first, whole: it lists what libwgf has by what a game does with it, states what Haxe
changes from the C names, and links each type's file, the examples, and three whole games. All
of them are local files in that folder.

What a game usually requires is likely a call already: a health bar over a character, a
skinned button, a pause menu, a level as a file, a camera that follows. The index is searched
before such a thing is written by hand.

## Building and checking

```sh
haxe build.web.hxml -debug       # the web: bin/web/
haxe build.native.hxml -debug    # the desktop: bin/native/Main-debug
```

`WGF_HOME` names the libwgf a build is made against. A build that stops on a member's name
means the member doesn't exist: the type's file in the binding's `src/wgf/` lists every one.

A change is checked without watching the game. The game publishes what it is doing as probes
(`Probe.setValue("score", score)`), and an autopilot file in `autopilot/` presses the keys and
expects on the probes:

```sh
haxe build.native.hxml -debug -D wgf_autopilot -D wgf_headless
LIBWGF_AUTOPILOT=autopilot/smoke.autopilot bin/native/Main-debug
```

The run logs `wgf_autopilot: PASS`, or `FAIL` with each expectation that failed. An autopilot
file is extended with the game: a new feature publishes a probe, and a line expects on it.

Why something happened is measured before it is guessed from screenshots. `haxelib run libwgf
watch` runs the game headless and sums up values over its frames, from its own log:

```sh
haxelib run libwgf watch ship transform.rotation.z probe.flips --frames 120 --every 10
haxelib run libwgf watch --web ship js:wgfInspect.flips --until "js:wgfInspect.flips >= 1" --base autopilot/smoke.autopilot
haxelib run libwgf inspect --log bin/watch.log ship --frame 60
```

A key is a component's field (`transform.position.x`), `count`, `up.y`, `tilt`, `speed`, a
probe (`probe.<name>`), or with `--web` the game's own state (`js:wgfInspect.<field>`, `Main`'s
static fields). `--until "<key> <op> <value>"` finds the first frame a condition holds, and `inspect --frame N`
shows an actor then. `haxelib run libwgf watch --help` lists the rest.
