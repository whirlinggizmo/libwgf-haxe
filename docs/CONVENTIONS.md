# Conventions

## Tools: Haxe, on Windows, macOS, and Linux (Rob, 2026-11-30)

The rule:

- **A binding's tools are written in the binding's own language: Haxe here.** That covers the
  generator, the check, and `init`. They run on Haxe's interpreter: `haxelib run libwgf <command>`,
  or `haxe --run Run <command>` from a checkout. A Haxe user already has Haxe, but maybe not
  Python, so the tools need nothing else.
- **Python is the fallback,** only where Haxe can't do the job. It is the common, mainstream
  language for tooling. A tool that falls back says why in its header.
- **A few small tools only:** a generator, a check, a way to start a project. Never a build
  tool: a Haxe program builds with `haxe build.<platform>.hxml`.
- **Every tool works on Windows, macOS, and Linux.** There are no shell scripts. Nothing is
  assumed beyond Haxe and what the build itself needs (hxcpp and its C++ toolchain, and node
  for the JS checks).

The games' asset tools (the racer's `tools/*.py`, Wardens' `tools/pack_shaders.py`) are still
Python. They make the games' content and are not the binding's tools. Whether the rule
covers them is open.

### Cross-platform

- **Paths:** build them with `haxe.io.Path.join`, never with a `/` in a string. A path written
  into an `.hxml` file uses `/`, which Haxe takes on every platform.
- **Programs:** run them with `sys.io.Process` and an argument list (`tools/Tool.hx`'s `run`),
  never through a shell. A built program gets `.exe` on Windows.
- **A path the user gives** is read against the user's folder (`Tool.userPath`): `haxelib run`
  starts a tool in the library's own folder.

## hxml files (Rob, 2026-11-30)

A program's builds are `.hxml` files named `<action>.<platform>.hxml`. The platforms are
`web` (JS, on libwgf's web host) and `native` (hxcpp). Today the one action is `build`:
`build.web.hxml` and `build.native.hxml`.

- **`common.hxml`** holds what every file shares: `-lib libwgf`, `-cp src`, `--main`, and the
  staging macro (`wgf.macro.Stage.files()`). Each file includes it on a line of its own.
- **`<action>.common.hxml`** holds what one action's platforms share, when they share more
  than `common.hxml` does (`build.common.hxml`). That action's files include it in place of
  `common.hxml`, and it includes `common.hxml`. Add it only when there is something to put in it.
- **What belongs to one platform stays in its own file:** the target and its output,
  `-D wgf_out`, `-dce`, `js-es`, and native links such as `-D wgf_emitters`.

```
common.hxml          -lib libwgf, -cp src, --main Main, --macro wgf.macro.Stage.files()
build.web.hxml       common.hxml, -D js-es=6, -dce full, --js bin/web/<name>.js
build.native.hxml    common.hxml, -D HXCPP_M64, -D wgf_emitters ..., --cpp bin/native
```

The template, the examples, and the games all follow this, and `init` writes it.

## Writing

- Plain, short sentences in docs and comments.
- Call this a **binding**, never an add-on.
- Commits carry no attribution lines.
