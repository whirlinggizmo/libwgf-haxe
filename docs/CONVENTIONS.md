# Conventions

## Tools: Haxe, on Windows, macOS, and Linux (Rob, 2026-11-30)

The rule:

- **A binding's tools are written in the binding's own language: Haxe here.** That covers the
  generator, the check, and `init`. They run on Haxe's interpreter: `haxelib run libwgf <command>`,
  or `haxe --run Run <command>` from a checkout. A Haxe user already has Haxe, but maybe not
  Python, so the tools don't require anything else.
- **Python is the fallback,** only where Haxe can't do the job. It is the common, mainstream
  language for tooling. A tool that falls back says why in its header.
- **A few small tools only:** a generator, a check, a way to start a project. Never a build
  tool: a Haxe application builds with `haxe build.<platform>.hxml`.
- **Every tool works on Windows, macOS, and Linux.** There aren't any shell scripts. A tool
  doesn't assume anything beyond Haxe and what the build itself requires (hxcpp and its C++ toolchain, and node
  for the JS checks).

The rule covers the games' tools too (Rob, 2026-11-30): the racer's `GenTrack`, `GenKit`,
`Drive`, and both games' `PackShaders` are Haxe, run from the game's folder with
`haxe -cp tools --run <Tool>`. They were Python first. `GenTrack` and `GenKit` write the same
bytes the Python wrote: `Py.hx` prints numbers and JSON as Python did. `PackShaders` runs
libwgf's `wgf-pack-shader`, a tool libwgf stages in `$WGF_HOME/bin/<os>-<cpu>/`: packing a
shader doesn't require Python either.

Exceptions:

- **libwgf's trim step, `trim_host.py`** (Rob, 2026-11-30). A release build for the web links
  libwgf's host again with only the calls the application makes. That link requires Emscripten, and
  emcc is itself Python (emsdk brings one on Windows), so wherever trimming can run, Python is
  there already. libwgf stages the step in Python, in `$WGF_HOME/tools/`, and keeps one copy of
  its link and trim logic. `wgf.macro.Stage` runs it, and without Emscripten (its exit code 3,
  or no Python to start it) ships the full host and says so. It isn't needed for anything else.
- **`Drive` records only on Linux.** It types into the game's window with xdotool under X. Its
  other modes (`--race`, `--bench`, `--wall`) run anywhere. Whether that stands as an exception
  is Rob's to decide.

### Cross-platform

- **Paths:** build them with `haxe.io.Path.join`, never with a `/` in a string. A path written
  into an `.hxml` file uses `/`, which Haxe accepts on every platform.
- **Executables:** run them with `sys.io.Process` and an argument list (`tools/Tool.hx`'s `run`),
  never through a shell. A built executable's name ends in `.exe` on Windows.
- **A path the user gives** is read against the user's folder (`Tool.userPath`): `haxelib run`
  starts a tool in the library's own folder.

## hxml files (Rob, 2026-11-30)

An application's builds are `.hxml` files named `<action>.<platform>.hxml`. The platforms are
`web` (JS, on libwgf's web host), `native` (hxcpp, on the desktop), and `android` (hxcpp, an
APK). Today the one action is `build`: `build.web.hxml`, `build.native.hxml`, and
`build.android.hxml`.

- **`common.hxml`** holds what every file shares: `-lib libwgf`, `-cp src`, `--main`, and the
  staging macro (`wgf.macro.Stage.files()`). Each file includes it on a line of its own.
- **`<action>.common.hxml`** holds what one action's platforms share, when they share more
  than `common.hxml` does (`build.common.hxml`). That action's files include it in place of
  `common.hxml`, and it includes `common.hxml`. Add it only when there is something to put in it.
- **What belongs to one platform stays in its own file:** the target and its output, `-dce`,
  `js-es`, and native links such as `-D wgf_emitters`.
- **A build file doesn't name a libwgf.** A build uses the one `WGF_HOME` names, and picks its variant
  from its target, `-debug`, and `-D wgf_headless`.

```
common.hxml          -lib libwgf, -cp src, --main Main, --macro wgf.macro.Stage.files()
build.web.hxml       common.hxml, -D js-es=6, -dce full, --js bin/web/<name>.js
build.native.hxml    common.hxml, -D HXCPP_M64, -D wgf_emitters ..., --cpp bin/native
build.android.hxml   common.hxml, -D android, -D HXCPP_ARM64, -D wgf_emitters ..., --cpp bin/android
```

The template, the examples, and the games all follow this, and `init` writes it.

## Writing

These cover READMEs, docs, comments, and tool messages. The last three are libwgf's rules
(Rob, 2026-12-01; its `docs/CONVENTIONS.md`, "Writing"), which its bindings follow.

- Plain, short sentences in docs and comments.
- **"Application", never "program",** for what a developer builds on libwgf and runs: a game,
  an example, a benchmark, in any language. "Program" means only a GPU program, a shader
  program, which is a real program and keeps the word. A test is a "test", and a tool a "tool".
- **Not-negation, never no-negation:** negate the verb, not a noun. "Doesn't emit anything",
  not "emits nothing"; "doesn't need restoring", not "needs no restoring"; "doesn't have a
  desktop build", not "has no desktop build".
- **Latinate, not Germanic:** the precise verb for what a call or tool does, not a general
  Germanic verb used as if the API were a person. "Accepts a path", not "takes a path";
  "returns 0", not "gives 0 back"; "requires reload to be enabled", not "needs reload"; also
  refuses, expects, provides. A Germanic verb stays where it is literal ("takes a second",
  "draws", "loads").
- Call this a **binding**, never an add-on.
- Commits don't carry attribution lines.
