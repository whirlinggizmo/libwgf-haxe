# Wardens on the Haxe binding, by fresh agents

What an agent pays to build helix's Wardens (its `docs/trials/templates/wardens/spec.md`, unchanged) with the haxelib alone, beside
the runs made from libwgf's tree on 2026-11-20 ([results-2026-11-20.md](results-2026-11-20.md)). Each run is a fresh Sonnet
`claude -p` with [brief.md](brief.md), 3 hours at most, made by [run_entrant.py](run_entrant.py): a bubblewrap sandbox, a private
display drawn on the CPU, no sound, an empty home, and copies of the haxelib and of libwgf's staged tree beside it, read-only. The
haxelib's copy is without this game, its line of `llms.txt`, and any `notes/`. Graded as helix grades: helix's
`take_screenshots.py` on the program's release build, every graded shot in one quiet turn of the machine (the Play button
found first from a title shot outside it), then a fresh Sonnet agent with helix's
`review-brief.md` unchanged, from the source and the screenshots, reading no notes.

## Runs

| run | binding | libwgf api_digest | cost | turns | lines | builds | failed | runs | input | cache write | cache read | output | items met |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| haxe.001 | fb3e607 | 9a26b148f0c8ff9c | $2.37 | 55 | 2,059 | 9 | 2 | 4 | 96 | 216k | 8.0M | 70k | 34 |

- Lines are the game's `.hx` and `.glsl`; builds its `haxe build.native.hxml` commands, failed the ones with a compile error,
  and runs its runs of the native program, each counted from the transcript. Tokens from `result.json`, equal to the transcript's
  sums (`transcript.json`). Items met are of the 37 in helix's `grading.md`: [grades-haxe.001.md](grades-haxe.001.md).
- Conditions: haxe.001 ran beside one other binding's trial (wall-clock 17.3 minutes, not compared), and before the tool limit
  (2026-12-11): it called ToolSearch and TaskStop once each, beside Bash, Read and Write.

Beside the November runs (their means), from the same spec and grading:

| | cost | turns | cache read | output | builds | failed | items met |
|---|---:|---:|---:|---:|---:|---:|---:|
| November, libwgf's tree (3 runs) | $2.87 | 78 | 11.3M | 85k | 16 | 1 to 2 | 36.0 |
| haxe.001 (1 run) | $2.37 | 55 | 8.0M | 70k | 9 | 2 | 34 |

## What it found

**It read less, and paid less.** The index was read twice and was nearly all it read: 15 reads in the session, against
November's 151 API files and 46 C examples handed over. Cost fell 18%, cache read 29%, turns 29%. One run beside a mean of three,
so a sign, not a result.

**It graded two items lower.** Of the three items wrong, two were wrong in November too, in the same way:
- 9, moving at 5 m/s regardless of frame rate: the step is clamped to 0.05 s, so below 20 frames a second she is slower.
- 14, blends of 0.2 s: the attack, the hit, and the enemies' death fade over 0.1 or 0.15.
- 37, run options: one generator is also drawn when an enemy's mesh finishes loading, so a seed doesn't give the same enemies
  every time. New: its loading isn't waited for, and the order it completes in reaches the game's random sequence.

**What it met in the binding** (its notes, read after grading): a guessed `Time.getNow`, and `null` for a handle on hxcpp (the
index's "A handle is a number, and 0 is none" states it; the entrant met it as a compile error, a dozen places). It looked for a
call that saves a screenshot, and found `Render.readScreen` and `TextureRead.save`.
