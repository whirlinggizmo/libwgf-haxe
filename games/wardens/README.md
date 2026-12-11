# Wardens

Helix's engine trial on [libwgf](https://github.com/whirlinggizmo/libwgf), in Haxe: a warden in a walled arena holding out against waves of enemies, wearing the gear she finds. The game is helix's `docs/trials/templates/wardens/spec.md`, unchanged, and so are its assets (`assets/CREDITS.md`); it is graded on that trial's `grading.md`. She is moved with WASD or the arrows (a pad's left stick, or a finger anywhere on the play area); her weapons strike on their own, and are switched with Q (a shoulder button, or the bottom-right button on a touch screen) once she has both. The game is paused with Escape or P (Start, the top-right button). Its JS port is libwgf's (`games/wardens/js/` there).

With `WGF_HOME` naming libwgf (an unpacked release, or a checkout's `dist/`):

```sh
haxe build.web.hxml -debug              # the web: bin/web/, served by any static server
haxe build.native.hxml -debug           # the desktop: bin/native/Main-debug
haxe build.android.hxml -debug          # Android: bin/android/<folder>.apk
haxe build.native.hxml -debug -D wgf_headless -D wgf_autopilot
LIBWGF_AUTOPILOT=autopilot/playthrough.autopilot bin/native/Main-debug   # the playthrough, headless
```

By the binding's check (`haxelib run libwgf check --only games`) it is built for the web, the desktop, and Android, and its playthrough is flown under node, natively, and on an Android device over adb.

- **Run options:** `--enemies=N` (N alive from the start, the cap held there), `--seed=N` (the spawns' seed: the same seed plays the same enemies), `--frames=N` (quit after N frames), `--play` (past the title); on the web, `?enemies=200&seed=1`.
- **For helix's `take_screenshots.py`:** the desktop build's executable (`bin/native/Main`) with `assets/` beside it. Play is at (495, 561) on its title in a 1280 by 720 window.
- `src/Main.hx`: the screens (title, play, pause, level up, game over), the arena, the camera and lights, the HUD and the health bar, the controls. `src/Game.hx`: the play, at a fixed 60 ticks a second. `src/Character.hx`: a modular character, four part models on one skeleton given Animations.glb's clips, parts swapped in step. `src/Fx.hx`: sparks, the target ring, spawn warnings, the hit flash's materials. `src/Menu.hx`: the menus' widgets, nine-sliced from `assets/ui/`. `src/Save.hx`: the best time and the volume, in `user:wardens.save`.
- **Shaders:** `shaders/ring.glsl` (the target ring), `warning.glsl` (spawn warnings, their fill passed in), `flash.glsl` (the hit flash on the skinned, lit enemies), packed by `tools/PackShaders.hx` (`haxe -cp tools --run PackShaders`, from this folder) into `assets/shaders/*.wgfshader`, which are committed (`--check` fails when one is stale).
- **Probes** (for the autopilots): `wardens.ready`, `wardens.state` (0 loading, 1 title, 2 play, 3 paused, 4 level up, 5 game over), `wardens.alive`, `wardens.kills`, `wardens.level`, `wardens.hp`, `wardens.time`, `wardens.x`, `wardens.z`, `wardens.gun`.
- What it took, and where libwgf didn't have a call for what the spec asks: [NOTES.md](NOTES.md).
- **The trial:** `trial/` is the binding's own Wardens trial, taken over from libwgf: a fresh agent builds the game from helix's spec with the haxelib alone. `trial/brief.md` is the entrant's brief, and `trial/run_entrant.py` makes an entrant in `~/projects/local/trials/libwgf-haxe/` and starts it in a sandbox (a contributor's tool, so Python; Linux only). The entrant's copy of the haxelib is without this folder. `trial/results-2026-11-20.md` and its grades are the runs made from libwgf's tree, with the brief they had (`trial/brief-2026-11-20.md`).
