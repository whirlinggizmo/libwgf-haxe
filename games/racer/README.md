# Racer

The drivable slice of a chase-camera racing game on [libwgf](https://github.com/whirlinggizmo/libwgf), in Haxe: a box car on a circuit of Kenney's Racing Kit pieces, driven on physics (physics3d's Jolt wheeled vehicle), three laps of checkpoints in order, lap times, a HUD. Up (W, a pad's right trigger or south button) starts the race and drives, Left and Right (A and D, the left stick) steer, Down (S, left trigger) brakes, Space (east) is the handbrake, T or Backspace (Back) puts the car back on the track at the last checkpoint, R (Start) puts it back on the grid, and B shows the physics bodies. Its JS port is libwgf's (`games/racer/js/` there).

With `WGF_HOME` naming libwgf (an unpacked release, or a checkout's `dist/`):

```sh
haxe build.web.hxml -debug              # the web: bin/web/, served by any static server
haxe build.native.hxml -debug           # the desktop: bin/native/Main-debug
haxe build.native.hxml -debug -D wgf_headless -D wgf_autopilot
LIBWGF_AUTOPILOT=autopilot/lap.autopilot bin/native/Main-debug   # the recorded lap, headless
```

The binding's check (`haxelib run libwgf check --only games`) builds it both ways and flies its playthrough under node and natively.

- **The track** is written by `tools/GenTrack.hx` (`haxe -cp tools --run GenTrack`, from this folder) from its layout: straights and corners on the kit's 16 m grid (the same bytes every time and on every system: its trigonometry is its own, from IEEE arithmetic alone; `--check` fails when a file is stale). It writes:
  - `assets/track/section_0.scene` to `section_7.scene`: what streams in, each eighth of the loop's kit pieces (road, barriers, gates, trees), its trackside props (cones along every corner, flags, light posts, banner towers, the grandstands and checkered flags at the start), and its signs (chevrons, distance boards, turn numbers, sponsors' boards, the gantry's name and lap board), sprites of `assets/signs/signs.png` and text.
  - `assets/track/collision.glb`: the whole loop's collision, loaded first: the ground (drawn), the road, and the walls (`visible=false` in the scene). The walls are taller than the drawn barriers, so a car can't roll over them.
  - `assets/scenes/track.scene`: the collision file's bodies and the checkpoints' sensors.
  - `src/TrackData.hx`: the centerline every 2 m, the checkpoints, and each section's first sample and files.
  - `assets/signs/signs.png` and `assets/fx/puff.png`, drawn by it (compared by their pixels, since zlib's bytes may differ between systems).
- **The pieces,** `assets/kit/*.glb`, are written by `tools/GenKit.hx` from the kit's download (`haxe -cp tools --run GenKit kenney_racing-kit.zip`). Their triangles are unchanged; the importer drops the node's offset, makes the colors linear and gives each a roughness (credited in `assets/CREDITS.md`).
- **The manifests** (so a returning browser reads everything from its cache) were written by libwgf's export. The web build here doesn't write any, and the files are cached as the cache mode says.
- **Streaming** (`src/Stream.hx`): the loading screen's bar is the start's files (the scenes, the collision, the sky, the smoke's puff, and the grid's two sections). The rest streams in once the start is pressed: a section at a time, nearest first, once it is within 280 m ahead of the car. Its files (the section's scene, and the pieces and the signs' atlas it places first) are fetched as one asset group.
- **Tire smoke:** an `emitter3d` at each rear tire's contact patch, on the car's body (a wheel turns, and its emitter's particles would turn with it), its rate from that wheel's slip (`Car.smokeRates`), its curves (fading in, growing, greying) the scene line's `size_keys=` and `color_keys=`.
- **The rear-view mirror** (`src/Mirror.hx`): the stage drawn a second time each frame, into a 480 by 120 render target, through a camera on the car behind the cabin looking back and seeing 120 m. It is shown at the top of the screen, 400 by 100, in a dark frame, mirrored by a sprite on a 2D stage of its own, scaled -1 in x. It shows during the countdown and the race only.
- **The speed effect** (`src/SpeedEffect.hx`, `shaders/speed.glsl`): a screen effect of the game's own over the finished frame. Toward the edges the world blurs toward the middle and darkens, and everything warms a little, from none below 29 km/h to all of it at 115. The HUD's panels and the mirror are left as they are. The shader is packed by `tools/PackShaders.hx` (`haxe -cp tools --run PackShaders`) into `assets/shaders/speed.wgfshader`, which is committed (`--check` fails when it is stale). That runs libwgf's `wgf-pack-shader`, from `$WGF_HOME/bin/<os>-<cpu>/`.
- **The start gantry's board** says the lap (`Main.gantryBoard`), the last one called, then the finish.
- `src/Drive.hx` is how the car drives: the vehicle's input each tick, with steering that narrows with speed and grass that drags. The engine, gears, springs and tires are the car prefab's `vehicle` line in `assets/scenes/racer.scene`. `Car.hx` turns the actions into its intent, and puts the car back on the track by itself after 1 s upside down or past the barriers, or 2.5 s stuck with the throttle or brake held.
- The sun that casts is `src/Main.hx`'s (a scene doesn't have a light), aimed along the sun in `assets/sky/sky.hdr` (libwgf's generated sky), which lights the stage and is drawn behind it.
- **Autopilots:**
  - `lap.autopilot` was recorded by a `-D wgf_record` build. `tools/Drive.hx` typed the keys into the record build's window under Xvfb (`WGF_HOME=<libwgf>/dist xvfb-run -a -s "-screen 0 1280x720x24" haxe -cp tools --run Drive autopilot/lap.autopilot`; Linux, with xdotool), counted the inputs from the grid's first frame, and wrote its expectations. As it records the lap it also writes:
    - `bench.autopilot`: the lap's first 600 frames, for libwgf's frame benchmark.
    - `stream.autopilot`: the lap with `log streaming` at the race's start, for measuring the frames while sections stream in.
    - `wall.autopilot`: the car flat out into a barrier, then put back by the key and by itself.
  - `slide.autopilot` (by hand): a wheelspinning start and a handbrake turn, the smoke rising and then gone.
  - `race.autopilot` is three laps and the results (`RACER_LAPS=3`, then `Drive --race`).
  - `pad.autopilot` covers the pad controls.
  - `RACER_TRACE=file` makes Drive write the car's line, a frame a line.
- libwgf measures frame times on its JS port, against libwgf's game budget (a median of 6 ms, a 95th percentile of 10). `Main.MIRROR` and `Main.EFFECT` switch the mirror and the effect off, to measure what each costs.
- Probes:
  - The race: `racer.state` (0 loading, 1 ready, 2 countdown, 3 racing, 4 results), `racer.gantry` (the gantry board's text), `racer.lap`, `racer.checkpoint`, `racer.passed`, `racer.lap_time`, `racer.last`, `racer.best`.
  - The car: `racer.smoke_rate` (puffs a second, both tires), `racer.smoke` (puffs alive), `racer.speed`, `racer.steer`, `racer.grass`, `racer.across`, `racer.farthest`, `racer.upright`, `racer.recoveries`, `racer.y`, `racer.heading`, `racer.yaw_rate`, `racer.gear`, `racer.rpm`, `racer.slip0` to `racer.slip3`.
  - The mirror and the effect: `racer.mirror` (1 on a frame it is drawn), `racer.mirror_read` (its pixels read back a second into the race: 2 DONE, 3 FAILED as headless), `racer.mirror_seen` (the share of them unlike its clear color; -1 unread), `racer.effect` (the effect's strength, 0 to 1).
  - Streaming: `racer.stream_ready`, `racer.stream_pending`, `racer.stream_pending_at_start`, `racer.stream_late`.

What it took, and what libwgf couldn't do yet: [notes/FRICTION.md](notes/FRICTION.md), the log of the sessions that wrote it, with their brief ([notes/BRIEF.md](notes/BRIEF.md)).

The racer was first written in a repository of its own, `libwgf-racer`, by a session using libwgf as an outside developer would, and copied in. It is libwgf's own now, and edited here; that repository is archived.
