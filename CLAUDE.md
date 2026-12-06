# libwgf-haxe

libwgf's Haxe binding: the haxelib `libwgf` (`-lib libwgf`), its package `wgf` (`import wgf.*`).
libwgf doesn't know of it; everything that needs both lives here. `README.md` is the user's guide.

## Ownership

- **libwgf** (`../libwgf`) belongs to its own session. Never edit its checkout, build it,
  restage it, or manage its branches; ask that session by message, and tell it before a local
  build on this machine. Read its staged tree (`dist/`, what `WGF_HOME` names) only.
- Call this a **binding**, never an add-on.

## Conventions

`docs/CONVENTIONS.md` is the full text, with the reasons. In short:

- The binding's tools are Haxe, run on eval (`haxelib run libwgf`, `haxe --run Run`). Python
  is the fallback only where Haxe can't do the job, and such a tool's header says why. Every
  tool works on Windows, macOS, and Linux: they aren't shell scripts, and don't assume anything beyond Haxe and
  the build's compilers.
- hxml files are `<action>.<platform>.hxml` (`build.web.hxml`, `build.native.hxml`). Each
  includes `common.hxml`, or `<action>.common.hxml` when an action's platforms share more.
- Plain, short sentences in docs and comments.
- Passive voice, the engineering register: what is done, not who does it ("the APK is signed
  with the debug key", not "the binding signs the APK"). A function's own comment still opens
  with its verb ("Returns ..."). Not "you" or "we". Commit messages too.
- "Application", never "program", for what is built on libwgf. "Program" means only a GPU
  program, a shader program.
- Not-negation, never no-negation: "doesn't emit anything", not "emits nothing".
- Latinate, not Germanic: the precise verb for what a call or tool does ("accepts", "returns",
  "requires"), not a general Germanic verb ("takes", "gives", "needs") used as if the API were
  a person.
- Commits don't carry attribution lines.
