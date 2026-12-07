"""Shared build for the games in this repository.

Every game has a tools/build.py that describes the game (its name, its
source files, how to make its compact source) and calls main() here. So
every game is built the same way and gives the same files:

  dist/<Game>-DM42n-DM32.48s    state file for Merge state (DM42n, DM32)
  dist/<Game>-DM42.48s          the same for the original DM42
  dist/<Game>B-DM42n-DM32.txt   the program as .word data, for ASM on the
  dist/<Game>B-DM42.txt         calculator (smallest text to assemble)
  dist/<Game>-DM42n-DM32.txt    compact assembler source, for ASM on the
  dist/<Game>-DM42.txt          calculator
  dist/<Game>-source.s          the full source, all files joined

and, for the tests, build/<game>.bin and build/<game>.o (DM42n / DM32) and
build/<game>-dm42.bin (original DM42).

The program is assembled on the PC with GNU as (arm-none-eabi-as), which
gives the same bytes as the calculator's ASM command for this code. The
build checks that the compact source and the .word file assemble to
exactly the same program, and that the Code literal in the state file reads
back as the program.
"""

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

FIRMWARE = 'https://github.com/gvessere/db48x/tree/built-in-assembler'
CREDIT = 'by Gery Vessere & Claude Code'


class Model:
    def __init__(self, key, label, desc, addresses, note=None):
        self.key = key              # for --model and build/ names
        self.label = label          # in file names
        self.desc = desc            # in file headers
        self.addresses = addresses  # symbol -> address in the source
        self.note = note


# The system library DMCP and its data (SDB) sit at different addresses on
# the original DM42. The DM32 and DM42n share theirs.
MODELS = [
    Model('dm42n', 'DM42n-DM32', 'DM42n / DM32',
          {'DMCP': 0x08000301, 'SDB': 0x20000000},
          'Tested only on the DM42n.'),
    Model('dm42', 'DM42', 'original DM42',
          {'DMCP': 0x08000201, 'SDB': 0x10002000}),
]

# DB48x native API table, in order: entry n is at offset 4 * n from r9.
# The source calls them with the pseudo-instruction  rpl Name.
API = ['Version', 'Depth', 'PushInteger', 'PopInteger', 'PushUnsigned',
       'PushReal', 'PopReal', 'PushFloat', 'PopFloat', 'PushText', 'PopText',
       'Evaluate', 'Error', 'Interrupted']


class Game:
    """What a game's tools/build.py describes.

    name      the game's name, used in file names (Chess, Tetris)
    var       the RPL variable the program is stored in
    root      the game's folder
    sources   files in src/, joined in this order
    compact   function: full source -> compact source body for ASM
    notes     extra header lines for the files loaded on the calculator
    compact_note  a header line for the compact source only
    """

    def __init__(self, name, var, root, sources, compact, notes=(),
                 compact_note=None, symbols=('DMCP',)):
        self.name, self.var, self.root = name, var, root
        self.sources, self.compact = sources, compact
        self.notes, self.compact_note = list(notes), compact_note
        self.symbols = symbols      # address symbols the source must define


def fail(msg):
    sys.exit('build: ' + msg)


def tool(name):
    path = shutil.which('arm-none-eabi-' + name)
    if not path:
        fail(f'arm-none-eabi-{name} not found: install the ARM binutils '
             '(binutils-arm-none-eabi on Debian/Ubuntu, '
             'arm-none-eabi-binutils on Homebrew)')
    return path


def joined_source(game):
    parts = []
    for name in game.sources:
        with open(os.path.join(game.root, 'src', name)) as f:
            parts.append(f.read())
    return '\n'.join(parts) + '\n'


def set_model(game, text, model):
    """Point DMCP (and SDB) at the model, in either way of writing them:
    '.equ DMCP, 0x...' or 'DMCP = 0x...'."""
    for sym in game.symbols:
        pat = re.compile(r'^(\s*(?:\.equ\s+' + sym + r'\s*,|' + sym +
                         r'\s*=)\s*)0x[0-9A-Fa-f]+', re.M)
        text, n = pat.subn(
            lambda m: m.group(1) + f'0x{model.addresses[sym]:08X}', text)
        if n != 1:
            fail(f'expected one {sym} definition in the source, found {n}')
    return text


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


def assemble(text, workdir, base='prog'):
    """Assemble with GNU as. Returns (machine code, object file path)."""
    src = os.path.join(workdir, base + '.s')
    obj = os.path.join(workdir, base + '.o')
    binf = os.path.join(workdir, base + '.bin')
    with open(src, 'w') as f:
        f.write(for_gnu_as(text))
    r = subprocess.run([tool('as'), '-mthumb', '-o', obj, src],
                       capture_output=True, text=True)
    if r.returncode:
        fail('assembly failed:\n' + r.stderr)
    subprocess.run([tool('objcopy'), '-O', 'binary', obj, binf], check=True)
    with open(binf, 'rb') as f:
        return f.read(), obj


def header(game, model, what, fname):
    tested = f' ({model.note[0].lower()}{model.note[1:-1]})' if model.note else ''
    return [f'@ {game.name} for DB48x / DB50x {CREDIT}',
            f'@ {what} for the {model.desc}{tested}.',
            f'@ Load: "{fname}" RCL ASM \'{game.var}\' STO   '
            f'Run: {game.var}',
            f'@ Needs the special build of DB48x: {FIRMWARE}']


def state_file(game, model, code):
    """A DB48x state file: RPL source run by Merge state. DB48x writes a
    Code object as Code followed by an even number of hex digits."""
    text = (f'@ {game.name} for DB48x / DB50x {CREDIT}\n'
            f'@ Machine code for the {model.desc}, {len(code)} bytes.\n'
            + (f'@ {model.note}\n' if model.note else '')
            + f'@ Use Merge state to add {game.var} to your variables, '
            f'then run {game.var}.\n'
            f'Code {code.hex().upper()}\n'
            f"'{game.var}' STO\n")
    m = re.search(r'^Code[ \t\n]+([0-9A-Fa-f]+)(?=\s|$)', text, re.M)
    if not m or len(m.group(1)) % 2 or bytes.fromhex(m.group(1)) != code:
        fail('internal error: the Code literal does not read back')
    return text


def word_file(game, model, code, fname):
    """The machine code as .word data for the calculator's ASM command."""
    padded = code + b'\0' * (-len(code) % 4)
    words = struct.unpack(f'<{len(padded) // 4}I', padded)
    lines = header(game, model, 'The assembled program as data', fname)
    lines += [f'@ {n}' for n in game.notes]
    for i in range(0, len(words), 16):
        lines.append(' .word ' + ','.join(f'0x{w:X}' for w in words[i:i + 16]))
    return '\n'.join(lines) + '\n'


def compact_file(game, model, source, fname):
    lines = header(game, model, 'Compact assembler source', fname)
    if game.compact_note:
        lines.append('@ ' + game.compact_note)
    lines += [f'@ {n}' for n in game.notes]
    return '\n'.join(lines) + '\n' + game.compact(source)


def build(game, out, build_dir, models):
    os.makedirs(out, exist_ok=True)
    os.makedirs(build_dir, exist_ok=True)
    full = joined_source(game)
    files = {f'{game.name}-source.s': full}
    lower = game.name.lower()
    with tempfile.TemporaryDirectory() as tmp:
        for model in models:
            source = set_model(game, full, model)
            code, obj = assemble(source, tmp)
            # Keep the binary (and the object, for symbols) for the tests
            suffix = '' if model is MODELS[0] else '-' + model.key
            shutil.copy(obj, os.path.join(build_dir, lower + suffix + '.o'))
            with open(os.path.join(build_dir, lower + suffix + '.bin'), 'wb') as f:
                f.write(code)

            names = {
                'state': f'{game.name}-{model.label}.48s',
                'words': f'{game.name}B-{model.label}.txt',
                'compact': f'{game.name}-{model.label}.txt',
            }
            files[names['state']] = state_file(game, model, code)
            files[names['words']] = word_file(game, model, code, names['words'])
            files[names['compact']] = compact_file(game, model, source,
                                                   names['compact'])
            # The files given to ASM must give exactly the same program
            for kind in ('words', 'compact'):
                again, _ = assemble(files[names[kind]], tmp, 'check')
                if again != code:
                    fail(f'{names[kind]} does not assemble to the program')
            print(f'{game.name} for the {model.desc}: {len(code)} bytes')

    for fname, text in files.items():
        with open(os.path.join(out, fname), 'w') as f:
            f.write(text)
    for fname in sorted(files):
        size = os.path.getsize(os.path.join(out, fname))
        print(f'  {os.path.join(out, fname)}  ({size} bytes)')


def main(game):
    ap = argparse.ArgumentParser(
        description=f'Build {game.name} for the calculator.')
    ap.add_argument('--out', default=os.path.join(game.root, 'dist'),
                    help='folder for the release files (default dist/)')
    ap.add_argument('--model', choices=[m.key for m in MODELS],
                    help='build only this model (default: all)')
    ap.add_argument('--name', help=f'RPL variable name (default {game.var})')
    args = ap.parse_args()
    if args.name:
        if not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', args.name):
            fail('the name must be letters and digits, starting with a letter')
        game.var = args.name
    models = [m for m in MODELS if args.model in (None, m.key)]
    build(game, args.out, os.path.join(game.root, 'build'), models)
