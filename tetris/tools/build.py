#!/usr/bin/env python3
# Builds the calculator files from src/tetris.s and src/data.s:
#   TETRIS.TXT       compact source for ASM (comments kept, spacing squeezed)
#   TETRISB.TXT      the assembled program as .word data for ASM
#   Tetris-source.s  the full source with its original layout
#   Tetris.48s       state file for Merge state: the program as a Code
#                    object (DM32, DM42n)
#   Tetris-DM42.48s  the same for the original DM42 (other DMCP address)
# The program is assembled with GNU as (arm-none-eabi-as) to produce
# TETRISB.TXT and to check the source. GNU as and the DB48x ASM command
# produce the same bytes for the instructions used here.
import os, re, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.join(HERE, '..')
API = dict(Version=0, Depth=4, PushInteger=8, PopInteger=12, PushUnsigned=16, PushReal=20,
           PopReal=24, PushFloat=28, PopFloat=32, PushText=36, PopText=40, Evaluate=44,
           Error=48, Interrupted=52)

def compact(src):
    out = []
    for line in src.split('\n'):
        if '@' in line and '"' not in line:
            c, _, com = line.partition('@'); c = re.sub(r'\s+', ' ', c).rstrip()
            line = (c + ' @' + com.rstrip()) if c.strip() else '@' + com.rstrip()
        else:
            line = re.sub(r'(?<=\S)\s{2,}', ' ', line.rstrip()); line = re.sub(r'^\s+', ' ', line)
        out.append(line)
    return '\n'.join(out)

full = open(os.path.join(TOP, 'src/tetris.s')).read() + open(os.path.join(TOP, 'src/data.s')).read()
open(os.path.join(TOP, 'Tetris-source.s'), 'w').write(full)
src = compact(full)
for bad in ('cbz', 'cbnz', 'it hi'):     # Forms the calculator's ASM rejects
    assert bad not in src, bad
open(os.path.join(TOP, 'TETRIS.TXT'), 'w').write(src)

# GNU as: the 'rpl' pseudo-instruction and the API names become plain code
def assemble(text, binf):
    g = re.sub(r'^(\s*)rpl\s+(\w+)', lambda m: f"{m.group(1)}ldr.w ip, [r9, #{API[m.group(2)]}]\n{m.group(1)}blx ip", text, flags=re.M)
    g = re.sub(r'^(\s*)([A-Za-z_]\w*)\s*=\s*(.+)$', r'\1.equ \2, \3', g, flags=re.M)
    for k, v in API.items():
        g = g.replace(f'#{k}]', f'#{v}]')
    tmp = os.path.join(HERE, 'build.tmp')
    open(tmp + '.s', 'w').write('.syntax unified\n.thumb\n.cpu cortex-m4\n' + g)
    r = subprocess.run(['arm-none-eabi-as', '-o', tmp + '.o', tmp + '.s'], capture_output=True, text=True)
    if r.returncode:
        print(r.stderr); sys.exit(1)
    subprocess.run(['arm-none-eabi-objcopy', '-O', 'binary', tmp + '.o', binf], check=True)
    os.remove(tmp + '.s'); os.remove(tmp + '.o')
    return open(binf, 'rb').read()

binf = os.path.join(TOP, 'tests/tetris.bin')
assemble(src, binf)

# State files: RPL source that DB48x runs on Merge state, a Code object
# written as Code and hex digits, then 'TETRIS' STO. The original DM42 only
# differs by the DMCP address.
def state_file(code, desc, fname, note=None):
    text = (f'@ Tetris for DB48x / DB50x by Gery Vessere & Claude Code\n'
            f'@ Machine code for the {desc}, {len(code)} bytes.\n'
            + (f'@ {note}\n' if note else '')
            + f'@ Use Merge state to add TETRIS to your variables, then run TETRIS.\n'
            f'Code {code.hex().upper()}\n'
            f"'TETRIS' STO\n")
    m = re.search(r'^Code[ \t\n]+([0-9A-Fa-f]+)(?=\s|$)', text, re.M)
    assert m and bytes.fromhex(m.group(1)) == code, 'bad Code literal'
    open(os.path.join(TOP, fname), 'w').write(text)

dm42, n = re.subn(r'^(\s*DMCP\s*=\s*)0x08000301', r'\g<1>0x08000201', src, flags=re.M)
assert n == 1, 'expected one DMCP line'
dm42bin = os.path.join(HERE, 'build.dm42.bin')
state_file(assemble(dm42, dm42bin), 'original DM42', 'Tetris-DM42.48s')
os.remove(dm42bin)

b = open(binf, 'rb').read()
b += bytes((-len(b)) % 4)
w = struct.unpack(f'<{len(b) // 4}I', b)
head = '''@ TETRIS for DB50x, provided to you by Gery Vessere & Claude Code.
@ The assembled program as data (source: TETRIS.TXT).
@ Load: "TETRISB.TXT" RCL ASM 'TETRIS' STO   Run: TETRIS
@ Press . to switch between the upright and turned views; F1 on the
@ start screen opens the setup (keys for each view, SRS or Classic, IRS).
@ Settings and best score are stored in TetrisCfg when you quit.
'''
open(os.path.join(TOP, 'TETRISB.TXT'), 'w').write(
    head + "\n".join(" .word " + ",".join(f"0x{x:X}" for x in w[i:i + 8]) for i in range(0, len(w), 8)) + "\n")
state_file(open(binf, 'rb').read(), 'DM32 / DM42n', 'Tetris.48s', 'Tested only on the DM42n.')
print(f"TETRIS.TXT {len(src)} chars, program {os.path.getsize(binf)} bytes")
