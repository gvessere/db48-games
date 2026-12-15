#!/usr/bin/env python3
# The program as the calculator's ASM builds it (from dist/Mochi_src.txt)
# plays exactly like the one GNU as builds: same screens, same physics,
# bit for bit, over a scripted game. Needs db48asm, a host build of
# DB48x's assembler (src/assembler.cc of the built-in-assembler branch
# with a small main: see the Ed repository's tests), on the PATH or in
# DB48ASM; skipped without it.
import shutil
import subprocess
import tempfile
from emu import *

asm = os.environ.get('DB48ASM') or shutil.which('db48asm')
if not asm:
    print('SKIP: no db48asm')
    sys.exit(0)
c = Checks()
src = os.path.join(HERE, '..', 'dist', 'Mochi_src.txt')
with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, 'calc.bin')
    r = subprocess.run([asm, src, out], capture_output=True, text=True)
    c("the calculator's ASM assembles Mochi_src.txt", r.returncode == 0, r.stderr.strip())
    calc = open(out, 'rb').read() if r.returncode == 0 else b''
gnu = open(os.path.join(BUILD, 'mochi.bin'), 'rb').read()
print(f'  GNU as {len(gnu)} bytes, ASM {len(calc)} bytes')


def script(g):
    """A game: title, level 1, tilt right, a jump, tilt left; -> the
    screens and blob points seen along the way"""
    seen = []
    g.run(ms=300)
    g.tap(10, K['ENTER'])
    g.run(ms=2400)
    g.at(10, 'press', K['K6'])
    for i in range(8):
        g.run(ms=400)
        seen.append((bytes(g.shown), bytes(g.mu.mem_read(g.word(O['U_BLOBS'], False), 1024))))
    g.at(10, 'press', K['K8'])
    g.at(400, 'release', K['K8'])
    g.at(1200, 'release', K['K6'])
    g.at(1300, 'press', K['K4'])
    g.at(2000, 'press', K['K2'])
    g.at(2060, 'release', K['K2'])
    for i in range(8):
        g.run(ms=400)
        seen.append((bytes(g.shown), bytes(g.mu.mem_read(g.word(O['U_BLOBS'], False), 1024))))
    return seen


a = script(Game(gnu))
b = script(Game(calc))
same_screens = sum(x[0] == y[0] for x, y in zip(a, b))
same_points = sum(x[1] == y[1] for x, y in zip(a, b))
c("same screens", same_screens == len(a), f'{same_screens}/{len(a)}')
c("same blob, bit for bit", same_points == len(a), f'{same_points}/{len(a)}')
c("the blob moved", a[0][1] != a[-1][1])
c.done()
