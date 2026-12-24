#!/usr/bin/env python3
# The blobs against the ground, against each other, and against
# themselves (sampled 20 times a second).
from bot import *
import numpy as np

c = Checks()


def rings(g):
    """The points of each blob"""
    b, out = g.word(O['U_BLOBS'], False), []
    for k in range(O['MAXB']):
        r = bytes(g.mu.mem_read(b + k * O['BSIZE'], O['BSIZE']))
        if struct.unpack_from('<i', r, O['B_ALIVE'])[0]:
            out.append([np.array(struct.unpack_from('<24f', r, O[p])) for p in ('PX', 'PY')])
    return out


def inside(x, y, xs, ys):
    odd = False
    for i in range(24):
        if (ys[i - 1] > y) != (ys[i] > y) and \
                x < xs[i] + (y - ys[i]) * (xs[i - 1] - xs[i]) / (ys[i - 1] - ys[i]):
            odd = not odd
    return odd


def in_ground(solid, ring):
    """Points along the edges in the ground, 3 pixels from its border at least"""
    x, y = ring
    n = 0
    for t in np.arange(8) / 8:
        for a, b in zip(x + (np.roll(x, -1) - x) * t, y + (np.roll(y, -1) - y) * t):
            i, j = int(a), int(b)
            n += bool(solid[j - 3:j + 4, i - 3:i + 4].all())
    return n


# A big Mochi in the slot of level 1 meant for small ones: the tip of the
# thin ledge over it went in between two points and stayed there
solid = levels.LEVELS[0]().finish().solid
g = load()
goto_level(g, 0)
set_mass(g, 16)
teleport(g, 885, 380)
deep = []
for t in range(100):
    g.held = [K['K4']] if t < 60 else [K['K6']]
    set_mass(g, 16)
    g.run(ms=50)
    deep.append(sum(in_ground(solid, r) for r in rings(g)))
c('a thin ledge does not stay in a blob', sum(d > 0 for d in deep) <= 15,
  f'{sum(d > 0 for d in deep)} of 100')

# Split Mochis, kept from merging, thrown about
g = load()
goto_level(g, 0)
set_mass(g, 16)
g.run(ms=1200)
g.tap(0, K['K2'])
tangled = many = 0
for t in range(100):
    g.held = [K['K6']] if t < 20 else [K['K4']] if t < 40 else [K['K8']] if t % 20 < 10 else [K['K6']]
    if g.word(O['U_MERGET']) > 0:
        w(g, O['U_MERGET'], 180)
    g.run(ms=50)
    rs = rings(g)
    many = max(many, len(rs))
    tangled += any(a is not b and inside(a[0].mean(), a[1].mean(), *b) for a in rs for b in rs)
c('split Mochis stay out of each other', many > 1 and tangled <= 5, (many, tangled))

# The pocket of level 2: any Mochi rolls out of it, up the ramp, without
# jumping and without being stung
g = load()
goto_level(g, 1)
for m, x, y in ((1, 1245, 450), (2, 1245, 450), (8, 1245, 450), (16, 1425, 425)):
    b = g.word(O['U_BLOBS'], False)
    g.held = []
    set_mass(g, m)
    teleport(g, x, y)
    w(g, O['U_TILT'], 0)
    g.run(ms=300)
    g.held = [K['K6']]
    hurt = False
    for t in range(140):
        g.run(ms=50)
        set_mass(g, m)
        hurt |= struct.unpack('<i', g.mu.mem_read(b + O['B_HURT'], 4))[0] > 0
        if blob(g)['x'] > 1580:
            break
    c(f'level 2: a Mochi of mass {m} rolls out of the pocket',
      blob(g)['x'] > 1580 and not hurt, (int(blob(g)['x']), hurt))
c.done()
