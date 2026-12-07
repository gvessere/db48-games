#!/usr/bin/env python3
"""Cross-compile Chess on a PC for the calculator.

Assembles the game with the GNU ARM assembler instead of the calculator's
own ASM command, and writes files the calculator can load directly:

  Chess.48s     A DB48x state file: the program as a Code object literal
                (Code followed by the machine code in hex) and 'Chess' STO.
                On the calculator use Merge state (in the setup / system
                menu) and pick this file: Chess is defined, nothing else
                changes, and no ASM step is needed. This is the smallest
                and quickest way in (about 27 KB of text).
  ChessBin.txt  The same machine code as .word data for the calculator's
                assembler:  "ChessBin.txt" RCL ASM 'Chess' STO
  Chess.txt     The compact assembler source (only with --source), the
                same as tools/minify.py makes, for the selected model.

Calculator models (the system library DMCP and its data live at different
addresses):
  --model dm32    DM32 and DM42n (default): DMCP 0x08000301, SDB 0x20000000
  --model dm42    the original DM42:        DMCP 0x08000201, SDB 0x10002000

Needs: python3 and arm-none-eabi-as / arm-none-eabi-objcopy (binutils),
for example  apt install binutils-arm-none-eabi  or
brew install arm-none-eabi-binutils.

Usage:
  tools/cross.py                      # DM32 / DM42n, files in dist/dm32
  tools/cross.py --model dm42         # original DM42, files in dist/dm42
  tools/cross.py --out somewhere --name MyChess --source
"""

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SOURCES = ['head.s', 'engine.s', 'ui.s', 'players.s', 'history.s', 'save.s', 'data.s']

# DB48x native API table, in order: entry n is at offset 4 * n from r9.
# The source calls them with the pseudo-instruction  rpl Name.
API = ['Version', 'Depth', 'PushInteger', 'PopInteger', 'PushUnsigned',
       'PushReal', 'PopReal', 'PushFloat', 'PopFloat', 'PushText', 'PopText',
       'Evaluate', 'Error', 'Interrupted']

MODELS = {
    'dm32': {'DMCP': '0x08000301', 'SDB': '0x20000000',
             'desc': 'DM32 / DM42n', 'note': 'Tested only on the DM42n.'},
    'dm42': {'DMCP': '0x08000201', 'SDB': '0x10002000',
             'desc': 'original DM42'},
}


def fail(msg):
    sys.exit('cross.py: ' + msg)


def find_tool(name):
    """Find a binutils program, with or without the arm-none-eabi- prefix."""
    for cand in ('arm-none-eabi-' + name,):
        path = shutil.which(cand)
        if path:
            return path
    fail(f'arm-none-eabi-{name} not found: install the ARM binutils '
         '(binutils-arm-none-eabi on Debian/Ubuntu, '
         'arm-none-eabi-binutils on Homebrew)')


def joined_source():
    """The five source files, joined the same way as tools/build.sh."""
    parts = []
    for name in SOURCES:
        with open(os.path.join(ROOT, 'src', name)) as f:
            parts.append(f.read())
    return '\n'.join(parts) + '\n'


def set_model(text, model):
    """Point the DMCP and SDB constants at the selected model."""
    for sym in ('DMCP', 'SDB'):
        pat = re.compile(r'^(\s*\.equ\s+' + sym + r'\s*,\s*)0x[0-9A-Fa-f]+',
                         re.M)
        text, n = pat.subn(lambda m: m.group(1) + MODELS[model][sym], text)
        if n != 1:
            fail(f'expected one .equ {sym} line in the source, found {n}')
    return text


def for_gnu_as(text):
    """Make the calculator's dialect acceptable to GNU as.

    The calculator's assembler knows the rpl pseudo-instruction and the
    API names (Evaluate and so on) as symbols. GNU as does not, so rpl Name
    becomes the two instructions it stands for, and the names are defined.
    """
    def rpl(m):
        idx = API.index(m.group(2))
        return (f'{m.group(1)}ldr r12, [r9, #{idx * 4}]\n'
                f'{m.group(1)}blx r12')
    text = re.sub(r'^([ \t]*)rpl[ \t]+(\w+)', rpl, text, flags=re.M)
    defs = ''.join(f'        .equ {name}, {i * 4}\n'
                   for i, name in enumerate(API))
    return '        .cpu cortex-m4\n' + defs + text


def assemble(text, workdir):
    """Assemble with GNU as -> the raw machine code bytes."""
    src = os.path.join(workdir, 'chess.s')
    obj = os.path.join(workdir, 'chess.o')
    binf = os.path.join(workdir, 'chess.bin')
    with open(src, 'w') as f:
        f.write(text)
    r = subprocess.run([find_tool('as'), '-mthumb', '-o', obj, src],
                       capture_output=True, text=True)
    if r.returncode:
        fail('assembly failed:\n' + r.stderr)
    subprocess.run([find_tool('objcopy'), '-O', 'binary', obj, binf],
                   check=True)
    with open(binf, 'rb') as f:
        return f.read()


def state_file(code, name, model):
    """A DB48x state file that defines the program.

    A state file is RPL source that the calculator runs: for each variable
    it holds the object and then 'Name' STO. DB48x reads a Code object
    written as Code followed by an even number of hex digits.
    """
    hexdigits = code.hex().upper()
    return (f'@ {name} for DB48x / DB50x by Gery Vessere & Claude Code\n'
            f'@ Machine code for the {MODELS[model]["desc"]}, '
            f'{len(code)} bytes.\n'
            + (f'@ {MODELS[model]["note"]}\n' if 'note' in MODELS[model] else '')
            + f'@ Use Merge state to add {name} to your variables, '
            f'then run {name}.\n'
            f'Code {hexdigits}\n'
            f"'{name}' STO\n")


def word_file(code, name, model):
    """The machine code as .word data for the calculator's ASM command."""
    padded = code + b'\0' * (-len(code) % 4)
    words = struct.unpack(f'<{len(padded) // 4}I', padded)
    lines = [
        f'@ {name} for DB48x/DB50x by Gery Vessere & Claude Code',
        '@ Assembled program as data (same Code object as Chess.txt, '
        'less text).',
        f'@ Load: "ChessBin.txt" RCL ASM \'{name}\' STO  Run: {name}. '
        f'For the {MODELS[model]["desc"]}.',
        '@ Needs the special build of DB48x: '
        'https://github.com/gvessere/db48x/tree/built-in-assembler',
        '@ Unfinished game in ChessGame, all games in ChessGames.',
    ]
    for i in range(0, len(words), 16):
        lines.append('.word ' + ','.join(f'0x{w:X}' for w in words[i:i + 16]))
    return '\n'.join(lines) + '\n'


def check_state_literal(text, code):
    """Read the Code literal back the way DB48x's parser does."""
    m = re.search(r'^Code[ \t\n]+([0-9A-Fa-f]+)(?=[\s]|$)', text, re.M)
    if not m or len(m.group(1)) % 2:
        fail('internal error: bad Code literal')
    if bytes.fromhex(m.group(1)) != code:
        fail('internal error: Code literal does not match the program')


def main():
    ap = argparse.ArgumentParser(
        description='Cross-compile Chess for the calculator.')
    ap.add_argument('--model', choices=sorted(MODELS), default='dm32',
                    help='calculator model (default dm32: DM32 and DM42n)')
    ap.add_argument('--out', help='output folder (default dist/MODEL)')
    ap.add_argument('--name', default='Chess',
                    help='name of the RPL variable (default Chess)')
    ap.add_argument('--source', action='store_true',
                    help='also write the compact Chess.txt for this model')
    args = ap.parse_args()

    if not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', args.name):
        fail('the name must be letters and digits, starting with a letter')
    out = args.out or os.path.join(ROOT, 'dist', args.model)
    os.makedirs(out, exist_ok=True)

    source = set_model(joined_source(), args.model)
    with tempfile.TemporaryDirectory() as tmp:
        code = assemble(for_gnu_as(source), tmp)
        if args.source:
            full = os.path.join(tmp, 'Chess-source.s')
            with open(full, 'w') as f:
                f.write(source)
            subprocess.run([sys.executable, os.path.join(HERE, 'minify.py'),
                            full, os.path.join(out, 'Chess.txt')],
                           check=True, stdout=subprocess.DEVNULL)
            # The compact source must give exactly the same program
            with open(os.path.join(out, 'Chess.txt')) as f:
                if assemble(for_gnu_as(f.read()), tmp) != code:
                    fail('the compact Chess.txt does not match the program')

    state = state_file(code, args.name, args.model)
    check_state_literal(state, code)
    with open(os.path.join(out, args.name + '.48s'), 'w') as f:
        f.write(state)
    with open(os.path.join(out, 'ChessBin.txt'), 'w') as f:
        f.write(word_file(code, args.name, args.model))

    print(f'{MODELS[args.model]["desc"]}: {len(code)} bytes of machine code')
    for fname in sorted(os.listdir(out)):
        path = os.path.join(out, fname)
        print(f'  {path}  ({os.path.getsize(path)} bytes)')
    print(f'On the calculator: Merge state with {args.name}.48s, '
          f'then run {args.name}.')


if __name__ == '__main__':
    main()
