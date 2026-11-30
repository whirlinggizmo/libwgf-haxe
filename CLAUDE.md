# libwgf-haxe

libwgf's Haxe binding: the haxelib `libwgf` (`-lib libwgf`), its package `wgf` (`import wgf.*`).
libwgf knows nothing of it; everything that needs both lives here. `README.md` is the user's guide.

## Ownership

- **libwgf** (`../libwgf`) belongs to its own session. Never edit its checkout, build it,
  restage it, or manage its branches; ask that session by message, and tell it before a local
  build on this machine. Read its staged variants (`out/<platform>/<variant>`) only.
- Call this a **binding**, never an add-on.

## Tools

- A binding's tools are written in the binding's own language: Haxe here, run on eval
  (`haxe --run`, or `haxelib run libwgf`). A Haxe user has Haxe, maybe not Python.
- Python is the fallback, only where Haxe can't do the job. A tool that falls back says why
  in its header.
- Every tool works on Windows, macOS, and Linux: no shell scripts, no hard-coded path
  separators, nothing assumed beyond Haxe and the compilers the build needs (hxcpp's C++
  toolchain, node for the JS checks).
- A few small tools only (a generator, a check, a way to start a project), never a build
  tool: a Haxe program builds with `haxe build.web.hxml`.

## hxml files

A program's builds are `.hxml` files named `<action>.<platform>.hxml`: `build.web.hxml`,
`build.native.hxml`. The platforms are `web` (JS on libwgf's web host) and `native` (hxcpp).

- `common.hxml` holds what every file shares: `-lib libwgf`, `-cp src`, `--main`, the
  staging macro. Each file includes it on a line of its own.
- `<action>.common.hxml` holds what one action's platforms share, when they share something
  more (`build.common.hxml`). That action's files include it in place of `common.hxml`, and
  it includes `common.hxml`.
- What belongs to one platform stays in its own file: the target and its output, `-D wgf_out`,
  `-dce`, `js-es`, and native links such as `-D wgf_emitters`.
- The template, the examples, and the games all follow this. `init` writes it.

## Conventions

- Plain, short sentences in docs and comments.
- Commits carry no attribution lines.
