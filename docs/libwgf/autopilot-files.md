# Autopilot files: the `wgf-autopilot` format

From libwgf 0.1.0's `docs/BUILDING.md`, "Autopilot files", as it is there: a file it names (a tool, another doc) is libwgf's repository's.

An autopilot flies an application without anyone at it: inputs at frames, and expectations on probes (`wgf_probe.h`), the numbers an application publishes. `wgf autopilot`, `wgf run --autopilot`, and the checks run them; natively the file `LIBWGF_AUTOPILOT` names is flown, and on the web a page passes the module the file's text as `Module["wgfAutopilot"]`. The runner is opt in: the `wgf` tool's own builds have it (the full host, which the JS binding's run turns on; a C application's, `wgf_app_enable_autopilot`), and what `wgf export` ships doesn't (each export is smoke-tested with it, then built again without it: 13 KB of gzip off Wardens' page), unless `--keep-autopilot`, so a deployed page can be flown. A line each, `#` starting a comment:

```
wgf-autopilot 1                 the first line: the format and its version
seed <int>                      the global generator's seed, set before the application's init
allow error <text>              an error whose text contains <text> doesn't fail the run (below); a
                                line each, before the commands
at <frame> <command>            a command at a frame, frames counted from 0
```

where a command is one of

```
key down|up|tap <key>           a key by name (wgf_keyboard.h's, lower case: a, 1, space, enter,
                                left, left_shift, f1...); tap is down at this frame and up at the next
text <characters>               typed characters (UTF-8, the rest of the line)
mouse move <x> <y>              the pointer, in logical pixels
mouse down|up|click <button>    left, right, or middle; click is down, then up the next frame
mouse scroll <dx> <dy>
pad <n> connect|disconnect      pad 0 to 3 (an autopilot's pads replace the real ones)
pad <n> down|up|tap <button>    wgf_gamepad.h's, lower case: south, dpad_up, start...
pad <n> axis <axis> <value>     left_x, left_y, right_x, right_y (-1 to 1), left_trigger,
                                right_trigger (0 to 1)
touch down|move|up <n> <x> <y>  finger 0 to 7, in logical pixels: down where it lands, move where
                                it went, up where it lifted
expect <probe> <op> <number>    after the frame: ==, !=, <, <=, >, or >= against a probe;
                                a probe not set fails
expect <probe> == "<text>"      the same against a text probe (wgf_probe_set_text; the UI's
                                focus is `ui.focus`), == or != alone, \" and \\ escaped
wait <probe> <op> <number> [within <s>]
                                after the frame, until the probe holds: the autopilot stays at this
                                frame while the application's frames go on, so every later line maintains its
                                distance from the wait (a load's end, which takes real time, comes at
                                the same point on every machine); past 30 real seconds (or <s>, for
                                a wait that can take longer on a slow machine), a failure, and the
                                autopilot goes on
log <text>                      the text, logged, to mark a point in the run
screenshot <name>               "wgf_autopilot: SCREENSHOT <name>" logged, for a tool watching the
                                run to save the frame: `wgf autopilot --web` saves each as
                                build/screenshots/<name>.png (--screenshots another folder), as
                                near its frame as the browser's capture allows
dump                            after the frame, each optional part's state as text (the ecs's
                                world, as a scene file), logged a line at a time
rotate                          the device turned: the window's width and height swapped (on the
                                web the canvas's size on the page), and the run a phone's, so a
                                game made for one orientation (wgf_presentation_set_orientation)
                                is suspended while the window is the other way
end                             after the frame: the run's result logged, and quit
```

For example, a game started, a thrust and a shot, and what should follow:

```
wgf-autopilot 1
seed 1
at 1 wait ready == 1            # the game's files loaded, however long that takes here
at 30 key tap enter             # start the game
at 40 key down up               # thrust...
at 100 key up up
at 100 key tap space            # ...and fire
at 101 expect bullets >= 1
at 120 end
```

`wait` accepts text as `expect` does. `core.loading`, the loads in flight, is a number every application's autopilot reads as a probe, so `at 0 wait core.loading == 0` waits for the files the application's init requested. While an autopilot runs, `window.orientation` is `"landscape"` or `"portrait"`, and `window.orientation_correct` is 0 while a game made for one orientation is held the other way (and suspended), so `at 30 rotate` then `at 32 expect window.orientation_correct == 0` checks a game's turn. Inputs at a frame are delivered before its ticks; expectations are checked after it: `at 10 key down space` is received by frame 10's ticks, so `at 10 expect shots == 1` holds if they fire on the press, and `at 9 expect shots == 1` doesn't. While an autopilot runs, time is the autopilot's: every frame lasts a sixtieth of a second, whatever the display does, so ticks, and the random numbers a seed yields, produce the same run everywhere. A headless run doesn't wait for a display; with a window it is shown at 60 frames a second at most, whatever the display's rate. The run's result is logged, "wgf_autopilot: PASS (0 of <n> expectations failed, <frames> frames)", or FAIL with how many failed, with an error for each expectation that failed, naming the probe and its value. **An error logged fails the run too**, libwgf's or the application's (`wgf_log_error`, `Log.error`), from the application's init on, whatever the expectations: the first is named, with how many there were. An error a run is meant to cause is let through by an `allow error` line with part of its text. A warning doesn't fail a run. An autopilot that can't be read, or an application that quits before its end, is an error too. Errors are what the tools judge a run by. Natively a run that fails also ends the process with exit status 1, so a script or CI reads the result from the status; on the web there isn't an exit code; `wgf autopilot` prints each one under its FAIL. In a browser a run may take two minutes, and its last frame's at 3 frames a second (a headless browser drawing 3D in software on a CI runner's few cores can be that slow), and each `wait`'s 30 seconds, before it is ended as one that never ended; `--timeout` sets another.

**Recording one** (natively): a build made to record (`wgf_app_record_native.c`, which isn't installed by a public call yet: ROADMAP.md, "Recording autopilots"; the only build with the recorder in it: an application that writes keystrokes to a file is what antivirus takes for a keylogger, so it isn't included in any other build, or in an export), run in a window with `LIBWGF_AUTOPILOT_RECORD` naming the file, played by hand, every input written as it reaches the application -- keys, typing, the pointer where it ended up each frame, its buttons and scroll, each finger (where it landed, ended up each frame, and lifted), and each pad's buttons and axes (to a hundredth) at each frame's start -- with the seed first, an `end` at the last frame, and the probes' last values as comments to write its expectations from. The run maintains the autopilot's time while it records (a sixtieth of a second a frame, paced to 60 a second), so flown back it provides the application the same inputs at the same ticks, and the same run, as long as the application draws its randomness from the global generator, `WGF_RNG_GLOBAL` (the seed is the autopilot's). Then add its `expect` lines, and fly it with `wgf autopilot`. A page isn't recorded this way: a page records its own input with `wgf_replay.h` (below). The pads connected are recorded too, a worn stick's drift included, and flown back in place of the real ones: give a stick's binding a threshold above its drift. When the application's init has loads in flight as the recording starts, the recording waits for them (`at 0 wait core.loading == 0`), counts its frames from the frame they ended, and writes what was received during them at 0, so a replay holds it through its own load and every later input lands at the same point after the load, however long that takes; a game whose play starts on its own when its load ends still starts at a different frame than an input would, so start play on an input (a key, a button) where you can.

**Recorded by the application itself** (`wgf_replay.h`): an application records its own input as it runs, into text in this format, on every platform, the web included, and plays any autopilot back as a replay (its inputs; the rest of its lines are an autopilot run's). Its recordings start with `wgf-autopilot 1` and the pointer where it was, count frames from the frame after recording started, and end with an `end` at their last frame; they don't have a `seed` (the application seeds the global generator itself), so one flown as an autopilot provides the application the same input from its start.
