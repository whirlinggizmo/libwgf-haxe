# Conventions

## Tools: Haxe, on Windows, macOS, and Linux (Rob, 2026-11-30)

The rule:

- **A binding's tools are written in the binding's own language: Haxe here.** That covers the
  generator, the check, and `init`. They are run on Haxe's interpreter: `haxelib run libwgf
  <command>`, or `haxe --run Run <command>` from a checkout. Haxe is already installed for a
  Haxe user, but Python may not be, so only Haxe is required by the tools.
- **Python is the fallback,** only where the job can't be done in Haxe. It is the common,
  mainstream language for tooling. Why a tool falls back is stated in its header.
- **A few small tools only:** a generator, a check, a way to start a project. Never a build
  tool: a Haxe application is built with `haxe build.<platform>.hxml`.
- **Every tool works on Windows, macOS, and Linux.** There aren't any shell scripts. Only Haxe
  and what the build itself requires are assumed (hxcpp and its C++ toolchain, and node
  for the JS checks).

The rule covers the games' tools too (Rob, 2026-11-30): the racer's `GenTrack`, `GenKit`,
`Drive`, and both games' `PackShaders` are Haxe, run from the game's folder with
`haxe -cp tools --run <Tool>`. They were Python first. The same bytes are written by
`GenTrack` and `GenKit` as by the Python: numbers and JSON are printed by `Py.hx` as Python
printed them. Shaders are packed by `PackShaders` with libwgf's `wgf-pack-shader`, a tool
staged in `$WGF_HOME/bin/<os>-<cpu>/`: packing a shader doesn't require Python either.

Exceptions:

- **libwgf's trim step, `trim_host.py`** (Rob, 2026-11-30). For a release build for the web,
  libwgf's host is linked again with only the calls the application makes. That link requires
  Emscripten, and emcc is itself Python (one is brought by emsdk on Windows), so wherever
  trimming can run, Python is installed already. The step is staged by libwgf in Python, in
  `$WGF_HOME/tools/`, so one copy of its link and trim logic is kept. It is run by
  `wgf.macro.Build`; without Emscripten (its exit code 3), or without Python to start it, the
  full host is shipped, and a warning says so. It isn't required for anything else.
- **`Drive` records only on Linux.** The keys are typed into the game's window with xdotool
  under X. Its other modes (`--race`, `--bench`, `--wall`) run anywhere. Whether that stands as
  an exception is Rob's to decide.

### Cross-platform

- **Paths** are built with `haxe.io.Path.join`, never with a `/` in a string. A path written
  into an `.hxml` file uses `/`, which is accepted by Haxe on every platform.
- **Executables** are run with `sys.io.Process` and an argument list (`tools/Tool.hx`'s `run`),
  never through a shell. A built executable's name ends in `.exe` on Windows.
- **A path the user gives** is read against the user's folder (`Tool.userPath`): a tool is
  started by `haxelib run` in the library's own folder.

## hxml files (Rob, 2026-11-30)

An application's builds are `.hxml` files named `<action>.<platform>.hxml`. The platforms are
`web` (JS, on libwgf's web host), `native` (hxcpp, on the desktop), and `android` (hxcpp, an
APK). Today the one action is `build`: `build.web.hxml`, `build.native.hxml`, and
`build.android.hxml`.

- **`common.hxml`** holds what every file shares: `-lib libwgf`, `-cp src`, `--main`, and the
  macro that assembles the application's folder (`wgf.macro.Build.assemble()`). It is included by each file on a line of its own.
- **`<action>.common.hxml`** holds what one action's platforms share, when they share more
  than `common.hxml` does (`build.common.hxml`). It is included by that action's files in place
  of `common.hxml`, and it includes `common.hxml`. It is added only when there is something to
  put in it.
- **What belongs to one platform stays in its own file:** the target and its output, `-dce`,
  `js-es`, and native links such as `-D wgf_emitters`.
- **A libwgf isn't named in a build file.** The one `WGF_HOME` names is used, and the variant
  is selected by the target, `-debug`, and `-D wgf_headless`.

```
common.hxml          -lib libwgf, -cp src, --main Main, --macro wgf.macro.Build.assemble()
build.web.hxml       common.hxml, -D js-es=6, -dce full, --js bin/web/<name>.js
build.native.hxml    common.hxml, -D HXCPP_M64, -D wgf_emitters ..., --cpp bin/native
build.android.hxml   common.hxml, -D android, -D HXCPP_ARM64, -D wgf_emitters ..., --cpp bin/android
```

The template, the examples, and the games all follow this, and it is written by `init`.

## Writing

These cover READMEs, docs, comments, commit messages, and tool messages. The middle four are
libwgf's rules (Rob, 2026-12-01 and 2026-12-06; its `docs/CONVENTIONS.md`, "Writing"), which
its bindings follow.

- Plain, short sentences in docs and comments.
- **Passive voice, the engineering register** (Rob, 2026-12-06): what is done is stated, not
  who does it. "The APK is signed with the debug key", not "the binding signs the APK";
  "the shaders are packed again", not "we pack the shaders again". A function's own comment
  still opens with its verb ("Returns the APK's path.", "Packs an Android build ..."), its
  subject the function. Not "you" or "we".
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
- This is called a **binding**, never an add-on.
- Commits don't carry attribution lines.
