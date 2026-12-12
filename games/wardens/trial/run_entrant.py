#!/usr/bin/env python3
"""Run one entrant of helix's Wardens trial on libwgf's Haxe binding: a fresh `claude -p`
building the game from helix's spec alone, in Haxe on the haxelib, under the conditions
helix's and libwgf's entrants had (libwgf's tools/run_entrant.py, which this was split from),
so its cost and its grade are read beside theirs.

    games/wardens/trial/run_entrant.py <entrant> [--wgf-home <dist>] [--helix <checkout>]
        [--hxcpp <dir>] [--model sonnet] [--hours 3] [--expect 30] [--command CMD]

<entrant> is a run's name (haxe.001), made in ~/projects/local/trials/libwgf-haxe/, where the
binding's trial runs are kept, or a path with a folder in it, used as it is.

This is a contributor's tool, not one a user of the binding runs, so it is Python (the
binding's own tools are Haxe: docs/CONVENTIONS.md). Linux only (bubblewrap, Xvfb). Standard
library only.

The entrant's directory is made, and must not be there yet unless --command is given, as a
project `haxelib run libwgf init` writes (common.hxml, build.native.hxml, src/Main.hx), with:
- brief.md: this folder's brief.md, its {DIR} the directory, {LIB} the haxelib's copy, and
  {WGF_HOME} libwgf's copy;
- spec.md and assets/: helix's docs/trials/templates/wardens/, unchanged (assets/CREDITS.md
  is helix's).
A directory inside a git repository is refused, as the entrant would read its commits.

Beside the directory, in .lib/<name>/, are what the entrant builds with, copied so nothing
changes under a run, and read-only to it:
- libwgf/: the haxelib, this checkout's tracked files, without games/wardens (the binding's
  own Wardens, and its line of llms.txt), any notes/ folder, and CLAUDE.md. Its llms.txt is
  the entrant's index.
- wgf-home/: libwgf's staged tree (--wgf-home, default WGF_HOME, else ../libwgf/dist): its
  include/, shaders/, docs/, bin/linux-x64/, lib/linux-x64/, and the files at its top.
- haxelib/: a haxelib repository naming the two: libwgf the copy, hxcpp the one --hxcpp
  names (default: what `haxelib libpath hxcpp` prints).

The entrant runs in a bubblewrap sandbox: an empty home with the Claude Code binary, the
toolchains, and libwgf's user cache (hxcpp) read-only, and only ~/.claude (its session), its
directory, and its saves (.home/<name> beside it) writable; ~/.claude.json copied in. /dev's
devices, the user's /run sockets (PulseAudio, D-Bus) and /tmp are hidden but for a private
display's socket: Xvfb, drawn by Mesa on the CPU, without sound (ALSA's default device null,
and not a PulseAudio server). The JSON result (usage, cost, turns, duration) is written to
result.json, stderr to stderr.log, the start and end to run.log.

A run is queued as a trial build of this machine's shared queue (`quiet-turn build --who
libwgf-haxe --trial`, ~/.local/bin): beside other builds and up to two other trials, never
during a quiet turn. Its wall-clock time is then not compared with a run made alone. --expect
is the minutes the queue is told it lasts (30: an entrant has taken 17 to 23, alone or beside
one other; the queue lets a build start beside a waiting quiet run only if it ends in time). Where quiet-turn
isn't installed it runs at once.

The entrant has Bash, Read, Write, Edit, Glob and Grep only. result.json is left as claude wrote
it, and transcript.json beside it holds the session's totals from its transcript
(~/.claude/projects): its assistant messages, its tokens, its first and last timestamps.

--command runs a shell command in the entrant's environment in place of claude, to check
the harness, without waiting for a turn.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TRIAL = Path(__file__).resolve().parent
RUNS = Path.home() / 'projects' / 'local' / 'trials' / 'libwgf-haxe'  # where the binding's trial runs are kept
NAME = 'wardens'
# The entrant's only tools (from 2026-12-11, Rob's decision): --allowedTools alone pre-approved them, and an entrant
# reached others (ToolSearch, TaskStop; a Monitor's wake replaced result.json's totals with its one turn).
TOOLS = 'Bash,Read,Write,Edit,Glob,Grep'
FREE_GB = 10  # the disk a run requires free: libwgf's copy, and hxcpp's builds
HIDDEN = ('games/wardens/', 'CLAUDE.md')  # what the haxelib's copy leaves out, with any notes/ folder
WGF_HOME_PARTS = ('include', 'shaders', 'docs', 'bin/linux-x64', 'lib/linux-x64')  # with every file at its top
# What the launching session's environment has that an entrant's doesn't: its display's and D-Bus's, hxcpp's
# configuration, and Claude Code's own variables, each by its prefix (a list of their names missed new ones), so the
# entrant starts as a session of its own, not a child of this one.
DROPPED = ('XAUTHORITY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS', 'HXCPP_CONFIG', 'AI_AGENT')
DROPPED_PREFIXES = ('CLAUDE',)


def log(entrant, line):
    with open(entrant / 'run.log', 'a', encoding='utf-8') as f:
        f.write(datetime.now().astimezone().isoformat(timespec='seconds') + ' ' + line + '\n')


def lib_dir(entrant):
    return entrant.parent / '.lib' / entrant.name


def copy_haxelib(out):
    """The haxelib for the entrant: this checkout's tracked files, less what is hidden."""
    files = subprocess.run(['git', '-C', str(ROOT), 'ls-files', '-z'], check=True, capture_output=True).stdout.decode().split('\0')
    for name in files:
        if not name or name.startswith(HIDDEN) or '/notes/' in name or name.startswith('notes/'):
            continue
        source = ROOT / name
        if not source.is_file():
            continue
        (out / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, out / name)
    # the index's line for the binding's own Wardens leaves with it
    index = out / 'llms.txt'
    lines = index.read_text(encoding='utf-8').splitlines(keepends=True)
    index.write_text(''.join(line for line in lines if 'games/wardens/' not in line), encoding='utf-8')


def copy_wgf_home(wgf_home, out):
    """libwgf's staged tree for the entrant: what a native build and a shader's packing read."""
    for part in WGF_HOME_PARTS:
        if (wgf_home / part).is_dir():
            shutil.copytree(wgf_home / part, out / part)
    for source in wgf_home.iterdir():  # the API file, the license, the notices a build ships
        if source.is_file():
            shutil.copy2(source, out / source.name)


def make(entrant, wgf_home, helix, hxcpp):
    """The entrant's directory and what it builds with: the haxelib's copy, libwgf's copy, a
    haxelib repository, a new project, helix's spec and assets, and the brief."""
    wardens = helix / 'docs' / 'trials' / 'templates' / 'wardens'
    lib = lib_dir(entrant)
    if lib.exists():
        shutil.rmtree(lib)
    copy_haxelib(lib / 'libwgf')
    copy_wgf_home(wgf_home, lib / 'wgf-home')
    for name, path in (('libwgf', lib / 'libwgf'), ('hxcpp', hxcpp)):
        (lib / 'haxelib' / name).mkdir(parents=True)
        (lib / 'haxelib' / name / '.dev').write_text(str(path), encoding='utf-8')
    env = dict(os.environ, HAXELIB_PATH=str(lib / 'haxelib'), WGF_HOME=str(lib / 'wgf-home'))
    subprocess.run(['haxelib', 'run', 'libwgf', 'init', str(entrant), '--name', NAME], check=True, env=env,
                   stdout=subprocess.DEVNULL)
    for name in ('AGENTS.md', 'CLAUDE.md', 'README.md'):  # the brief is the entrant's only instruction
        (entrant / name).unlink(missing_ok=True)
    shutil.rmtree(entrant / 'assets')
    shutil.copytree(wardens / 'assets', entrant / 'assets')
    shutil.copy(wardens / 'spec.md', entrant / 'spec.md')
    brief = (TRIAL / 'brief.md').read_text(encoding='utf-8')
    for key, value in (('{DIR}', entrant), ('{LIB}', lib / 'libwgf'), ('{WGF_HOME}', lib / 'wgf-home')):
        brief = brief.replace(key, str(value))
    (entrant / 'brief.md').write_text(brief, encoding='utf-8')


def start_xvfb():
    """A private display: Xvfb on the first free number, its process and its name."""
    for number in range(90, 200):
        if Path(f'/tmp/.X11-unix/X{number}').exists():
            continue
        process = subprocess.Popen(['Xvfb', f':{number}', '-screen', '0', '1280x720x24', '-nolisten', 'tcp'],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(50):
            if Path(f'/tmp/.X11-unix/X{number}').exists():
                return process, f':{number}'
            if process.poll() is not None:
                break
            time.sleep(0.1)
        process.kill()
    sys.exit('run_entrant: Xvfb did not start on any display from :90 to :199')


def environment(entrant, display):
    """The entrant's environment: the private display's, without sound, D-Bus, or a parent
    session; the copies as its haxelib repository and WGF_HOME; saves and a cache of its own."""
    lib = lib_dir(entrant)
    env = dict(os.environ, DISPLAY=display, LIBGL_ALWAYS_SOFTWARE='1', XDG_SESSION_TYPE='x11', HXCPP_COMPILE_THREADS='4',
               HAXELIB_PATH=str(lib / 'haxelib'), WGF_HOME=str(lib / 'wgf-home'))
    for k in [k for k in env if k in DROPPED or k.startswith(DROPPED_PREFIXES)]:
        env.pop(k)
    home = entrant.parent / '.home' / entrant.name
    env.update(XDG_DATA_HOME=str(home / 'data'), XDG_CACHE_HOME=str(home / 'cache'))
    (home / 'data').mkdir(parents=True, exist_ok=True)
    (home / 'cache').mkdir(parents=True, exist_ok=True)
    alsa = home / 'alsa.conf'
    alsa.write_text('pcm.!default { type null }\n', encoding='utf-8')
    env.update(PULSE_SERVER='unix:/nonexistent', ALSA_CONFIG_PATH=str(alsa))
    return env


def sandbox(entrant, hxcpp, claude_json):
    """bubblewrap's arguments for the entrant's sandbox; claude_json is ~/.claude.json open
    for reading, copied into its home."""
    home = Path.home()
    args = ['bwrap', '--ro-bind', '/', '/', '--dev', '/dev', '--proc', '/proc', '--tmpfs', '/tmp', '--ro-bind', '/tmp/.X11-unix',
            '/tmp/.X11-unix', '--tmpfs', f'/run/user/{os.getuid()}', '--tmpfs', str(home)]
    for path in (home / '.local/bin', home / '.local/share/claude', home / 'toolchains', home / '.cache/libwgf', hxcpp,
                 lib_dir(entrant)):
        if path.exists():
            args += ['--ro-bind', str(path), str(path)]
    for path in (home / '.claude', entrant, entrant.parent / '.home' / entrant.name):
        args += ['--bind', str(path), str(path)]
    return args + ['--file', str(claude_json.fileno()), str(home / '.claude.json'), '--unshare-pid', '--die-with-parent',
                   '--chdir', str(entrant), '--']


def write_transcript(entrant):
    """transcript.json, written after every run beside claude's result.json (left as claude
    wrote it): the session's assistant messages, its summed tokens, and its first and last
    timestamps, from its transcript, the newest under ~/.claude/projects for its directory
    (Claude Code names that directory for the path, each character but a letter or a digit a
    hyphen). result.json alone isn't enough: a session woken after its answer reports only that
    turn, and one stopped at its deadline doesn't write one. Assistant messages aren't Claude
    Code's turns (54 against 64 in one run). A cost isn't worked out: a price isn't kept here."""
    import json
    folder = Path.home() / '.claude' / 'projects' / re.sub(r'[^A-Za-z0-9]', '-', str(entrant))
    transcripts = sorted(folder.glob('*.jsonl'), key=lambda p: p.stat().st_mtime) if folder.is_dir() else []
    usage = {'input_tokens': 0, 'output_tokens': 0, 'cache_creation_input_tokens': 0, 'cache_read_input_tokens': 0}
    seen, stamps = set(), []
    for transcript in transcripts:
        for line in transcript.read_text(encoding='utf-8', errors='replace').splitlines():
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if not isinstance(entry, dict):
                continue
            if entry.get('timestamp'):
                stamps.append(entry['timestamp'])
            message = entry.get('message')
            # a message written in several entries, a content block each, is counted once
            if entry.get('type') != 'assistant' or not isinstance(message, dict) or message.get('id') in seen:
                continue
            seen.add(message.get('id'))
            for key in usage:
                usage[key] += int((message.get('usage') or {}).get(key) or 0)
    totals = {'assistant_messages': len(seen), 'usage': usage, 'first': min(stamps) if stamps else None,
              'last': max(stamps) if stamps else None, 'transcripts': [str(t) for t in transcripts]}
    (entrant / 'transcript.json').write_text(json.dumps(totals, indent=2) + '\n', encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('entrant', type=Path, help=f"a run's name, made in {RUNS}, or a path")
    parser.add_argument('--wgf-home', type=Path, help="libwgf's staged tree (default: WGF_HOME, else ../libwgf/dist)")
    parser.add_argument('--helix', type=Path, default=ROOT.parent / 'helix', help="helix's checkout (its Wardens template)")
    parser.add_argument('--hxcpp', type=Path, help='the hxcpp the entrant builds with (default: what haxelib resolves)')
    parser.add_argument('--model', default='sonnet')
    parser.add_argument('--hours', type=float, default=3)
    parser.add_argument('--expect', type=int, default=30, help='the minutes the queue is told the run lasts')
    parser.add_argument('--command')
    args = parser.parse_args()
    queue = shutil.which('quiet-turn')
    if queue and not args.command and not os.environ.get('WGF_TRIAL_QUEUED'):
        os.environ['WGF_TRIAL_QUEUED'] = '1'
        os.execv(queue, [queue, 'build', '--who', 'libwgf-haxe', '--trial', '--expect', str(args.expect),
                         '--note', f'Wardens entrant {args.entrant.name}', '--',
                         sys.executable, os.path.abspath(sys.argv[0]), *sys.argv[1:]])
    entrant = (RUNS / args.entrant if len(args.entrant.parts) == 1 else args.entrant).resolve()
    helix = args.helix.resolve()
    wgf_home = (args.wgf_home or Path(os.environ.get('WGF_HOME', ROOT.parent / 'libwgf' / 'dist'))).resolve()
    if not (helix / 'docs/trials/templates/wardens/spec.md').exists():
        sys.exit(f"run_entrant: {helix} doesn't have docs/trials/templates/wardens/spec.md (helix's checkout: --helix)")
    if not (wgf_home / 'lib' / 'linux-x64' / 'debug').is_dir():
        sys.exit(f"run_entrant: {wgf_home} doesn't have a staged lib/linux-x64/debug (libwgf's dist/: --wgf-home)")
    if args.hxcpp:
        hxcpp = args.hxcpp.resolve()
    else:
        found = subprocess.run(['haxelib', 'libpath', 'hxcpp'], capture_output=True, text=True)
        hxcpp = Path(found.stdout.strip()).resolve() if found.returncode == 0 and found.stdout.strip() else None
    if hxcpp is None or not (hxcpp / 'haxelib.json').exists():
        sys.exit('run_entrant: --hxcpp names the hxcpp the entrant builds with (haxelib resolves none here)')
    if not shutil.which('bwrap') or not shutil.which('Xvfb'):
        sys.exit('run_entrant: requires bubblewrap (bwrap) and Xvfb')
    probe = entrant if entrant.exists() else entrant.parent
    probe.mkdir(parents=True, exist_ok=True)
    free = shutil.disk_usage(probe).free
    if free < FREE_GB * 2**30:
        sys.exit(f'run_entrant: {free / 2**30:.1f} GB free; an entrant requires {FREE_GB} (a full disk fails its builds as if its code did)')
    if subprocess.run(['git', '-C', str(probe), 'rev-parse'], capture_output=True).returncode == 0:
        sys.exit(f'run_entrant: {entrant} is inside a git repository, whose commit messages the entrant would read')
    if not entrant.exists():
        make(entrant, wgf_home, helix, hxcpp)
    elif not args.command:
        sys.exit(f'run_entrant: {entrant} is there already; an entrant starts from a directory of its own')

    xvfb, display = start_xvfb()
    try:
        env = environment(entrant, display)
        with open(Path.home() / '.claude.json', 'rb') as claude_json:
            wrap = sandbox(entrant, hxcpp, claude_json)
            fds = (claude_json.fileno(),)
            if args.command:
                return subprocess.run(wrap + ['bash', '-c', args.command], env=env, pass_fds=fds).returncode
            log(entrant, 'start')
            brief = (entrant / 'brief.md').read_text(encoding='utf-8')
            command = ['claude', '-p', brief, '--model', args.model, '--output-format', 'json',
                       '--tools', TOOLS, '--allowedTools', TOOLS]
            with open(entrant / 'result.json', 'w') as out, open(entrant / 'stderr.log', 'w') as err:
                try:
                    code = subprocess.run(wrap + command, env=env, stdout=out, stderr=err, pass_fds=fds,
                                          timeout=args.hours * 3600).returncode
                except subprocess.TimeoutExpired:
                    code = 'timeout'
            write_transcript(entrant)
            log(entrant, f'end exit {code}')
            return 0
    finally:
        xvfb.terminate()


if __name__ == '__main__':
    sys.exit(main())
