#!/usr/bin/env python3
# Goo: every preset and scene stays sound (blobs in the tank, no broken
# numbers), parameters change while it runs, settings are kept, and the
# program made by the calculator's ASM does the same.
import math
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403

c = Checks()
LOOSE = 3       # (tangled blobs pushed apart: at most a few half pixels, until the next step)


def blobs(g):
    base, n, out = g.get('U_BLOBS') & 0xFFFFFFFF, g.O['BSIZE'], []
    for k in range(g.O['MAXB']):
        rec = bytes(g.mu.mem_read(base + k * n, n))
        if struct.unpack_from('<i', rec, g.O['B_ALIVE'])[0]:
            out.append((struct.unpack_from('<16f', rec, 0), struct.unpack_from('<16f', rec, 64),
                        struct.unpack_from('<f', rec, g.O['B_R'])[0]))
    return out


far = 0


def sound(g):
    global far
    far = max([far] + [max(-x, x - 400, -y, y - 219) for xs, ys, r in blobs(g) for x, y in zip(xs, ys)])
    return all(math.isfinite(v) and -LOOSE <= x <= 400 + LOOSE and -LOOSE <= y <= 219 + LOOSE
               for xs, ys, r in blobs(g) for x, y, v in zip(xs, ys, [r] * 16))


g = load('goo')
g.run(ms=1500)
c('starts with 24 blobs', len(blobs(g)) == 24)
for p in range(6):
    g.run(ms=1200)
    ok = sound(g)
    for k in ('K0', 'K8', 'K6', 'K6', 'K6', 'F3', 'K2', 'K4', 'K5'):
        g.key(k, 150)
        ok &= sound(g)
    c(f'preset {p} stays sound when kicked, tilted and split', ok and blobs(g), f'{len(blobs(g))} blobs')
    g.key('F2')
v = g.get('S_GRAV')
g.key('ADD')
c('+ changes the parameter shown', g.get('S_GRAV') == v + 2)
g.key('DOWN'); g.key('SUB')
c('arrows choose another one; a list goes round', g.get('S_DIR') == 23)
for k in range(3):
    g.put('S_STIFF', 100); g.put('S_PRES', 100); g.put('S_ROUND', 100); g.put('S_GRAV', 60); g.put('S_BNC', 100)
    g.put('S_STK', 100); g.put('S_SIZE', [6, 40, 40][k]); g.put('S_COUNT', 24); g.put('S_STIR', 20); g.put('S_SCENE', 3)
    g.run(ms=2000)
    c(f'extreme settings {k} stay sound', sound(g))
g.key('F6', 300); g.key('ENTER', 300)
c('help and back', g.nframes and not g.done)
c('stack', STACK_TOP - g.minsp < 3000, STACK_TOP - g.minsp)
c('the LCD shows the buffer', g.mismatch == 0)
g.tap(10, K['EXIT']); g.run(ms=2000)
c('quits and stores its settings', g.done and 'GooData' in g.rvars and g.redraws, g.rlog[-1:])
h = load('goo', rvars=g.rvars); h.run(ms=300)
c('and finds them again', h.get('S_SIZE') == 40 and h.get('S_SCENE') == 3)
code = calc_asm('goo')
if code:
    a, b = load('goo'), load('goo', code=code)
    for x in (a, b):
        x.run(ms=1200); x.key('K8', 500); x.key('F2', 900)
    c("the calculator's ASM gives a program that plays the same", a.shown == b.shown, f'{len(code)} bytes')
print(f'  farthest out of the tank: {far:.2f} pixels')
c.done()
