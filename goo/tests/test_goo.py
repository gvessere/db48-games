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
def inside(x, y, xs, ys):
    """Is x, y inside the outline xs, ys?"""
    odd = False
    for i in range(16):
        if (ys[i - 1] > y) != (ys[i] > y) and \
                x < xs[i] + (y - ys[i]) * (xs[i - 1] - xs[i]) / (ys[i - 1] - ys[i]):
            odd = not odd
    return odd


def tangled(g):
    """Blobs with their centre in another one; outlines that cross themselves"""
    bs = [(xs, ys, sum(xs) / 16, sum(ys) / 16) for xs, ys, r in blobs(g)]
    t = sum(any(b is not a and inside(b[2], b[3], a[0], a[1]) for a in bs) for b in bs)
    f = sum(crosses(list(zip(xs, ys))) for xs, ys, x, y in bs)
    return t, f


def crosses(p):
    """Does the outline cross itself?"""
    def side(a, b, c):
        return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    e = [(p[i - 1], p[i]) for i in range(16)]
    return any(side(*e[i], e[j][0]) * side(*e[i], e[j][1]) < 0 and
               side(*e[j], e[i][0]) * side(*e[j], e[i][1]) < 0
               for i in range(16) for j in range(i + 2, 16) if (i, j) != (0, 15))


# Squeezed blobs stay apart (they went through each other: 20 of 24)
for name, v in dict(water=(22, 20, 90, 2, 5, 5, 10, 5, 0, 0, 21, 24, 6, 3),
                    stirred=(24, 20, 90, 2, 5, 5, 10, 5, 0, 0, 26, 24, 20, 3)).items():
    q = load('goo'); q.run(ms=200)
    for n, x in zip('GRAV STIFF PRES ROUND VISC FRIC BNC STK HEAT MERGE SIZE COUNT STIR SCENE'.split(), v):
        q.put('S_' + n, x)
    seen = []
    for t in range(16):
        if t == 8:
            q.key('K2', 1)
        q.run(ms=250)
        seen.append(tangled(q))
    late = seen[-6:]
    c(f'{name}: blobs squeezed together stay apart, not folded',
      sum(a for a, b in late) / 6 <= 4 and sum(b for a, b in late) / 6 <= 3, late)

# Pegs and the ends of lines stay out of blobs, also between two of their points
for name, scene in (('PEGS', 1), ('FUNNEL', 4)):
    q = load('goo'); q.run(ms=200)
    for n, x in zip('GRAV STIFF PRES ROUND VISC FRIC BNC STK HEAT MERGE SIZE COUNT STIR SCENE'.split(),
                    (22, 20, 90, 2, 5, 5, 10, 5, 0, 0, 36, 8, 0, scene)):
        q.put('S_' + n, x)
    hits = []
    for t in range(30):
        if t == 15:
            q.key('K8', 1)
        q.run(ms=100)
        ends = [struct.unpack('<2f', q.mu.mem_read(q.addr('OBS') + i * q.O['OSIZE'] + e, 8))
                for i in range(q.get('U_NOBS')) for e in (0, 8)]
        hits.append(sum(inside(x, y, xs, ys) for x, y in ends for xs, ys, r in blobs(q)))
    c(f'{name}: no peg or line end inside a blob', sum(hits[10:]) <= 1, hits)

# A press nobody made, in the queue while + is held, is not taken; a real one is
q = load('goo', repeat_ms=100); q.run(ms=300)
v = q.get('S_GRAV')
q.at(1, 'press', K['ADD']); q.run(ms=700)
for _ in range(5):
    q.queue.append(K['F5']); q.run(ms=100)
c('a held +: F5 from nowhere does not pause', q.get('U_PAUSE') == 0 and q.get('S_GRAV') > v + 10)
q.tap(1, K['F5'], 60); q.run(ms=200)
c('a real F5 does, + still held', q.get('U_PAUSE') == 1)
q.at(1, 'release', K['ADD']); q.run(ms=100); q.key('F5')
c('and again: it runs', q.get('U_PAUSE') == 0)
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
