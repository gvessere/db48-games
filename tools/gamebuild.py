"""Shared build for the games in this repository.

Every game has a tools/build.py that describes the game (its name, its
source files) and calls main() here. Every game is built the same way and
gives the same two release files:

  dist/<Game>.48s       The program as a Code object. It starts with the
                        object itself (no comment lines), so it can go in
                        the library folder, and ends with '<Var>' STO for
                        Merge state.
  dist/<Game>_src.txt   The source without its comments, for ASM on the
                        calculator. It assembles to the same program.

The program runs on the DM42n, the DM32 and the original DM42: at start-up
it reads the CPUID register to find which calculator it is on, and calls
the system library (DMCP) at that calculator's address.

For the tests, the build also writes build/<game>.bin (the program) and
build/<game>.o (for its symbols).

The program is assembled on the PC with GNU as (arm-none-eabi-as). The
build checks that the stripped source assembles to the same program as the
full source, and that the Code literal in the state file reads back.

The version of the build comes from git (see version()): in the sources,
$VERSION$ becomes that text and $VERSION_LEN$ its length, so that a game
can show it. Tagging a commit vN.N on GitHub builds and publishes a
release with that version (.github/workflows/build.yml).
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

# DB48x native API table, in order: entry n is at offset 4 * n from r9.
# The source calls them with the pseudo-instruction  rpl Name.
API = ['Version', 'Depth', 'PushInteger', 'PopInteger', 'PushUnsigned',
       'PushReal', 'PopReal', 'PushFloat', 'PopFloat', 'PushText', 'PopText',
       'Evaluate', 'Error', 'Interrupted', 'ReadFile', 'WriteFile', 'Assemble',
       'SelectFile', 'SelectNewFile', 'ReadFileAt', 'NewData', 'DataBytes',
       'ResizeData']


class Game:
    """What a game's tools/build.py describes.

    name      the game's name, used in file names (Chess, Tetris, Bolt)
    var       the RPL variable the program is stored in
    root      the game's folder
    sources   files in src/, joined in this order
    version   the game's own version (such as '0.1') for a game that is
              not at the repository's tagged version yet; None for the tag
    """

    def __init__(self, name, var, root, sources, version=None):
        self.name, self.var, self.root, self.sources = name, var, root, sources
        self.version = version


def fail(msg):
    sys.exit('build: ' + msg)


def tool(name):
    path = shutil.which('arm-none-eabi-' + name)
    if not path:
        fail(f'arm-none-eabi-{name} not found: install the ARM binutils '
             '(binutils-arm-none-eabi on Debian/Ubuntu, '
             'arm-none-eabi-binutils on Homebrew)')
    return path


def version(root, own=None):
    """The version of the source, from git describe and the commit:
    'v1.1 a299f1b' on a tagged commit, 'v1.1+3 a299f1b' three commits
    after the tag, a '*' at the end if there are uncommitted changes, just
    the commit if there is no tag yet, 'dev' without git. BUILD_VERSION in
    the environment replaces it. A game with its own version gets
    'v0.1 a299f1b' (own='0.1'), whatever the tag."""
    if os.environ.get('BUILD_VERSION'):
        return os.environ['BUILD_VERSION']

    def git(*args):
        r = subprocess.run(['git', '-C', root] + list(args),
                           capture_output=True, text=True)
        return r.stdout.strip() if r.returncode == 0 else None
    commit = git('rev-parse', '--short=7', 'HEAD')
    if not commit:
        return 'dev'
    dirty = '*' if git('status', '--porcelain', '--untracked-files=no') else ''
    if own:
        return f'v{own} {commit}{dirty}'
    desc = git('describe', '--tags', '--match', 'v[0-9]*', '--abbrev=0')
    if not desc:
        return commit + dirty
    ahead = git('rev-list', '--count', desc + '..HEAD')
    tag = desc + ('+' + ahead if ahead and ahead != '0' else '')
    return f'{tag} {commit}{dirty}'


def joined_source(game):
    parts = []
    for name in game.sources:
        with open(os.path.join(game.root, 'src', name)) as f:
            parts.append(f.read())
    text = '\n'.join(parts) + '\n'
    v = version(game.root, game.version)
    if not re.fullmatch(r'[ -~]+', v) or '"' in v:
        fail(f'bad version text: {v!r}')
    return text.replace('$VERSION_LEN$', str(len(v))).replace('$VERSION$', v)


def strip_comments(text):
    """The source without comments or blank lines, spacing squeezed:
    indented lines keep one leading space."""
    out = []
    for line in text.split('\n'):
        code, quoted = '', False
        for ch in line:
            if ch == '"':
                quoted = not quoted
            elif ch == '@' and not quoted:
                break
            code += ch
        if not code.strip():
            continue
        lead = ' ' if code[0] in ' \t' else ''
        parts = re.split(r'("[^"]*")', code.strip())
        out.append(lead + ''.join(p if p.startswith('"') else
                                  re.sub(r'\s+', ' ', p) for p in parts))
    return '\n'.join(out) + '\n'


def for_gnu_as(text):
    """The calculator's assembler dialect, made acceptable to GNU as.

    rpl Name becomes the two instructions it stands for, the API names are
    defined, and 'NAME = value' lines become .equ.
    """
    def rpl(m):
        return (f'{m.group(1)}ldr.w ip, [r9, #{API.index(m.group(2)) * 4}]\n'
                f'{m.group(1)}blx ip')
    text = re.sub(r'^([ \t]*)rpl[ \t]+(\w+)', rpl, text, flags=re.M)
    text = re.sub(r'^(\s*)([A-Za-z_]\w*)\s*=\s*(.+)$', r'\1.equ \2, \3',
                  text, flags=re.M)
    defs = ''.join(f' .equ {name}, {i * 4}\n' for i, name in enumerate(API))
    return ' .syntax unified\n .thumb\n .cpu cortex-m4\n' + defs + text


def assemble(text, workdir, base):
    """Assemble with GNU as: (machine code, object file path)."""
    src = os.path.join(workdir, base + '.s')
    obj = os.path.join(workdir, base + '.o')
    binf = os.path.join(workdir, base + '.bin')
    with open(src, 'w') as f:
        f.write(for_gnu_as(text))
    for args in ([tool('as'), '-mthumb', '-o', obj, src],
                 [tool('objcopy'), '-O', 'binary', obj, binf]):
        r = subprocess.run(args, capture_output=True, text=True)
        if r.returncode:
            fail(f'{os.path.basename(args[0])} failed:\n' + r.stderr)
    with open(binf, 'rb') as f:
        return f.read(), obj


def state_file(game, code):
    """A DB48x state file that starts with the Code object itself (DB48x
    writes Code followed by an even number of hex digits), then stores it.
    A library runs only the first object; Merge state runs both."""
    text = f"Code {code.hex().upper()}\n'{game.var}' STO\n"
    m = re.match(r'^Code ([0-9A-F]+)\n', text)
    if not m or bytes.fromhex(m.group(1)) != code:
        fail('internal error: the Code literal does not read back')
    return text


def build(game, out, build_dir):
    os.makedirs(out, exist_ok=True)
    os.makedirs(build_dir, exist_ok=True)
    full = joined_source(game)
    src_txt = strip_comments(full)
    lower = game.name.lower()
    with tempfile.TemporaryDirectory() as tmp:
        code, obj = assemble(full, tmp, 'full')
        again, _ = assemble(src_txt, tmp, 'stripped')
        if again != code:
            fail('the stripped source does not give the same program')
        shutil.copy(obj, os.path.join(build_dir, lower + '.o'))
    with open(os.path.join(build_dir, lower + '.bin'), 'wb') as f:
        f.write(code)

    files = {f'{game.name}.48s': state_file(game, code),
             f'{game.name}_src.txt': src_txt}
    for fname, text in files.items():
        with open(os.path.join(out, fname), 'w') as f:
            f.write(text)
    print(f'{game.name} {version(game.root, game.version)}: {len(code)} bytes')
    for fname in files:
        size = os.path.getsize(os.path.join(out, fname))
        print(f'  {os.path.join(out, fname)}  ({size} bytes)')


def main(game):
    ap = argparse.ArgumentParser(
        description=f'Build {game.name} for the calculator.')
    ap.add_argument('--out', default=os.path.join(game.root, 'dist'),
                    help='folder for the release files (default dist/)')
    ap.add_argument('--name', help=f'RPL variable name (default {game.var})')
    args = ap.parse_args()
    if args.name:
        if not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', args.name):
            fail('the name must be letters and digits, starting with a letter')
        game.var = args.name
    build(game, args.out, os.path.join(game.root, 'build'))
