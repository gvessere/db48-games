"""Shared build for the games in this repository.

Every game has a tools/build.py that describes the game (its name, its
source files) and calls main() here. Every game is built the same way and
gives the same three release files:

  dist/<Game>.48s       The program as a Code object, for the DM42, DM32 and
                        DM42n alike. It starts with the object itself (no
                        comment lines), so it can go in the library folder,
                        and ends with '<Var>' STO for Merge state.
  dist/<Game>_bin.txt   The same program as .word data, for ASM on any of
                        the three calculators.
  dist/<Game>_src.txt   The source without its comments, for ASM on the
                        DM42n or DM32 (it has their DMCP addresses).

One program for all three models
--------------------------------
The games call DMCP, the system library, at fixed addresses, and read its
data block (SDB). Both sit at other addresses on the original DM42. Every
such address is a literal word in the program (ldr rX, =KEY_POP), so the
build assembles the program with DMCP and SDB left undefined: the object
file then lists the place of each of those words. A short start-up stub in
front of the program reads the CPU's CPUID register (the DM42's STM32L476
is a Cortex-M4; the DM42n's 160 MHz STM32U5, and presumably the DM32's, is
a Cortex-M33), writes the right address into
each of those words, and jumps to the program. It does this every time the
program starts, so a copy moved between calculators still works.

For the tests, the build also writes build/<game>.bin (the program for the
DM42n / DM32, without the stub), build/<game>-dm42.bin (for the DM42),
build/<game>.o (for symbols) and build/<game>-all.bin (the release program).

Checks: the stripped source assembles to the same program as the full
source; the program has the same layout for every model and differs only
in the listed words; the stub's table turns the release program into
exactly each model's program; the .word file assembles back to the
release program; the Code literal in the state file reads back.
"""

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile


class Model:
    def __init__(self, key, desc, addresses):
        self.key = key              # build/ names
        self.desc = desc
        self.addresses = addresses  # symbol -> address


# The DM32 and DM42n share their addresses; the original DM42 differs.
DM42N = Model('dm42n', 'DM42n / DM32', {'DMCP': 0x08000301, 'SDB': 0x20000000})
DM42 = Model('dm42', 'original DM42', {'DMCP': 0x08000201, 'SDB': 0x10002000})
MODELS = [DM42N, DM42]

# CPUID part number of the DM42's Cortex-M4 (bits 4 to 15 of CPUID)
CORTEX_M4 = 0xC24

# DB48x native API table, in order: entry n is at offset 4 * n from r9.
# The source calls them with the pseudo-instruction  rpl Name.
API = ['Version', 'Depth', 'PushInteger', 'PopInteger', 'PushUnsigned',
       'PushReal', 'PopReal', 'PushFloat', 'PopFloat', 'PushText', 'PopText',
       'Evaluate', 'Error', 'Interrupted']


class Game:
    """What a game's tools/build.py describes.

    name      the game's name, used in file names (Chess, Tetris, Bolt)
    var       the RPL variable the program is stored in
    root      the game's folder
    sources   files in src/, joined in this order
    symbols   the address symbols the source defines (DMCP, maybe SDB)
    check     optional function(stripped source) that fails on anything
              the calculator's ASM would not accept
    """

    def __init__(self, name, var, root, sources, symbols=('DMCP',),
                 check=None):
        self.name, self.var, self.root = name, var, root
        self.sources, self.symbols, self.check = sources, symbols, check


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


def definition(sym):
    """A line that defines sym, as '.equ SYM, 0x...' or 'SYM = 0x...'."""
    return re.compile(r'^(\s*(?:\.equ\s+' + sym + r'\s*,|' + sym +
                      r'\s*=)\s*)0x[0-9A-Fa-f]+[^\n]*\n?', re.M)


def set_model(game, text, model):
    """Point DMCP (and SDB) at the model's addresses."""
    for sym in game.symbols:
        text, n = definition(sym).subn(
            lambda m: m.group(1) + f'0x{model.addresses[sym]:08X}\n', text)
        if n != 1:
            fail(f'expected one {sym} definition in the source, found {n}')
    return text


def undefine(game, text):
    """Remove the DMCP (and SDB) definitions, so that every use of them
    becomes a word that the object file lists."""
    for sym in game.symbols:
        text, n = definition(sym).subn('', text)
        if n != 1:
            fail(f'expected one {sym} definition in the source, found {n}')
    return text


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


def run(args):
    r = subprocess.run(args, capture_output=True, text=True)
    if r.returncode:
        fail(f'{os.path.basename(args[0])} failed:\n' + r.stderr)
    return r.stdout


def assemble_obj(text, workdir, base):
    src = os.path.join(workdir, base + '.s')
    obj = os.path.join(workdir, base + '.o')
    with open(src, 'w') as f:
        f.write(for_gnu_as(text))
    run([tool('as'), '-mthumb', '-o', obj, src])
    return obj


def to_binary(elf, workdir, base):
    binf = os.path.join(workdir, base + '.bin')
    run([tool('objcopy'), '-O', 'binary', elf, binf])
    with open(binf, 'rb') as f:
        return f.read()


def assemble(text, workdir, base='prog'):
    """Assemble a source with every symbol defined: the machine code."""
    return to_binary(assemble_obj(text, workdir, base), workdir, base)


def link(obj, workdir, base, defs):
    """Link at address 0 with the given symbol values: the machine code."""
    elf = os.path.join(workdir, base + '.elf')
    run([tool('ld'), '-Ttext=0', '-e', '0', '-o', elf, obj] +
        [f'--defsym={k}=0x{v:X}' for k, v in defs.items()])
    return to_binary(elf, workdir, base)


def address_words(obj, symbols):
    """Offsets of the words that hold DMCP or SDB addresses."""
    out = run([tool('readelf'), '-rW', obj])
    offsets = []
    for line in out.splitlines():
        m = re.match(r'^([0-9a-f]{8})\s+[0-9a-f]+\s+(\S+)\s+[0-9a-f]+\s+(\S+)',
                     line)
        if not m:
            continue
        off, kind, sym = int(m.group(1), 16), m.group(2), m.group(3)
        if sym == '.text' and kind in ('R_ARM_ABS32', 'R_ARM_ABS16'):
            continue        # A label's offset: the same on every model
        if sym not in symbols:
            fail(f'unexpected relocation {kind} against {sym} at {off:#x}')
        if kind != 'R_ARM_ABS32':
            fail(f'{sym} is used at {off:#x} in a way that is not a plain '
                 f'word ({kind}): load it with ldr rX, ={sym}')
        offsets.append(off)
    if not offsets:
        fail('found no DMCP addresses in the program')
    return sorted(offsets)


STUB = '''\
 .syntax unified
 .thumb
 .cpu cortex-m4
@ Put the right DMCP and SDB addresses in the program, then run it.
@ The table has an entry for each address word: its offset in the
@ program, its value on the DM42n / DM32, and its value on the DM42.
start:
 push {{r4, r5}}
 ldr r1, =0xE000ED00     @ CPUID
 ldr r1, [r1]
 ubfx r1, r1, #4, #12    @ Part number
 movw r2, #{m4:#x}       @ Cortex-M4: the original DM42
 cmp r1, r2
 ite eq
 moveq r1, #8            @ The DM42 values
 movne r1, #4            @ The DM42n / DM32 values
 adr r2, table
 adr r3, program
loop:
 cmp r2, r3
 bhs done
 ldr r4, [r2]            @ Offset of the word
 ldr r5, [r2, r1]        @ Its value for this model
 str r5, [r3, r4]
 adds r2, #12
 b loop
done:
 pop {{r4, r5}}
 b program               @ Same registers as on entry: r0, r9, sp, lr
 .ltorg
 .balign 4
table:
{table}
program:
'''


def stub_bytes(entries, workdir):
    table = '\n'.join(f' .word 0x{o:X}, 0x{a:08X}, 0x{b:08X}'
                      for o, a, b in entries)
    stub = assemble(STUB.format(m4=CORTEX_M4, table=table), workdir, 'stub')
    if len(stub) % 4:
        fail('internal error: the stub is not a whole number of words')
    return stub


def patched(universal, stub_len, entries, column):
    """What the stub leaves in memory on a model (column 1: DM42n / DM32,
    column 2: DM42)."""
    mem = bytearray(universal)
    for e in entries:
        struct.pack_into('<I', mem, stub_len + e[0], e[column])
    return bytes(mem)


def state_file(game, code):
    """A DB48x state file that starts with the Code object itself (DB48x
    writes Code followed by an even number of hex digits), then stores it."""
    text = f"Code {code.hex().upper()}\n'{game.var}' STO\n"
    m = re.match(r'^Code ([0-9A-F]+)\n', text)
    if not m or bytes.fromhex(m.group(1)) != code:
        fail('internal error: the Code literal does not read back')
    return text


def word_file(code):
    """The machine code as .word data for the calculator's ASM command."""
    padded = code + b'\0' * (-len(code) % 4)
    words = struct.unpack(f'<{len(padded) // 4}I', padded)
    return ''.join(' .word ' + ','.join(f'0x{w:X}' for w in words[i:i + 16])
                   + '\n' for i in range(0, len(words), 16))


def build(game, out, build_dir):
    os.makedirs(out, exist_ok=True)
    os.makedirs(build_dir, exist_ok=True)
    full = joined_source(game)
    lower = game.name.lower()
    with tempfile.TemporaryDirectory() as tmp:
        # The stripped source, for ASM on the DM42n / DM32
        src_txt = strip_comments(set_model(game, full, DM42N))
        if game.check:
            game.check(src_txt)
        if assemble(src_txt, tmp, 'stripped') != \
                assemble(set_model(game, full, DM42N), tmp, 'full'):
            fail('the stripped source does not give the same program')

        # One object with the addresses left open, linked for each model
        obj = assemble_obj(undefine(game, full), tmp, 'open')
        shutil.copy(obj, os.path.join(build_dir, lower + '.o'))
        offsets = address_words(obj, game.symbols)
        code = {m.key: link(obj, tmp, m.key,
                            {s: m.addresses[s] for s in game.symbols})
                for m in MODELS}
        a, b = code['dm42n'], code['dm42']
        if len(a) != len(b):
            fail('internal error: the models have different layouts')
        entries = [(o,) + struct.unpack_from('<I', a, o)
                   + struct.unpack_from('<I', b, o) for o in offsets]
        # Nothing else may differ between the models
        if patched(b, 0, entries, 1) != a:
            fail('internal error: the models differ outside the address words')

        stub = stub_bytes(entries, tmp)
        universal = stub + a
        for col, m in ((1, DM42N), (2, DM42)):
            if patched(universal, len(stub), entries, col) != stub + code[m.key]:
                fail(f'internal error: the stub table is wrong for the {m.desc}')

        bin_txt = word_file(universal)
        if assemble(bin_txt, tmp, 'words') != universal:
            fail('the .word file does not assemble to the program')

        for name, data in ((lower + '.bin', a), (lower + '-dm42.bin', b),
                           (lower + '-all.bin', universal)):
            with open(os.path.join(build_dir, name), 'wb') as f:
                f.write(data)

    files = {f'{game.name}.48s': state_file(game, universal),
             f'{game.name}_bin.txt': bin_txt,
             f'{game.name}_src.txt': src_txt}
    for fname, text in files.items():
        with open(os.path.join(out, fname), 'w') as f:
            f.write(text)
    print(f'{game.name}: {len(a)} bytes, {len(entries)} address words, '
          f'{len(stub)}-byte stub')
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
