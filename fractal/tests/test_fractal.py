#!/usr/bin/env python3
# Fractal: iteration counts against exact integers, for the 32-bit and the
# 64-bit loops, the four fractals and Julia sets; a picture moved by 32
# pixels is the same as the whole one drawn there; keys, settings, ASM.
import os
import random
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403

c = Checks()
g = load('fractal')
g.run(ms=5)
rng = random.Random(2)
Q = 100


def put64(name, v):
    g.mu.mem_write(g.addr(name), struct.pack('<Q', v & (2 ** 64 - 1)))


def get64(name):
    return struct.unpack('<q', g.mu.mem_read(g.addr(name), 8))[0]


def exact(kind, x, y, cx, cy, n):
    """turns until |z| > 2, on 100-bit fixed point"""
    for k in range(n):
        xx, yy = x * x >> Q, y * y >> Q
        if xx + yy > 4 << Q:
            return k
        t = 2 * x * y >> Q
        x = xx - yy
        if kind == 1:
            t = abs(t)
        elif kind == 2:
            t = -t
        elif kind == 3:
            x = abs(x)
        x, y = x + cx, t + cy
    return n


def compare(z, spots, n, kinds, detail):
    """(points compared, counts that no point nearby explains)"""
    off = tot = 0
    g.put('S_Z', z); g.put('S_DETAIL', detail); g.call('start_passes')
    maxit = g.get('U_MAXIT')
    span = 200 * get64('U_DX')
    for kind in kinds:
        for julia in (0, 1):
            g.put('S_KIND', kind); g.put('S_JULIA', julia)
            for i in range(n):
                sx, sy = spots[i % len(spots)] if not julia else (0, 0)
                x = int(sx * 2 ** 60) + rng.randint(-span, span)
                y = int(sy * 2 ** 60) + rng.randint(-span // 2, span // 2)
                x, y = (x >> 32 << 32, y >> 32 << 32) if z <= 32 else (x, y)
                # (constants whose orbits escape before chaos has used up all the bits)
                cx, cy = [(-.7269, .1889), (.4, -.6), (.3, .5), (-.5, .55)][kind]
                cx, cy = int(cx * 2 ** 60) >> 32 << 32, int(cy * 2 ** 60) >> 32 << 32
                put64('U_PX', x); put64('U_PY', y); put64('S_CX', cx); put64('S_CY', cy)
                grey = g.call('point')
                assert 0 <= grey <= 64, grey
                s = Q - 60
                e = exact(kind, x << s, y << s, (cx if julia else x) << s, (cy if julia else y) << s, maxit)
                got = g.get('U_NIT')
                tot += 1
                # Near the edge of the set the last bit counts: the exact
                # count of a point a tiny part of a pixel away will do
                near = abs(got - e) <= 1
                r = 2 ** 38 if z <= 32 else 2 ** 9
                r = min(r, get64('U_DX') // 16)
                for _ in range(60):
                    if near:
                        break
                    ex, ey, dx, dy = (rng.randint(-r, r) for _ in range(4))
                    e = exact(kind, x + ex << s, y + ey << s, (cx + dx if julia else x + ex) << s,
                              (cy + dy if julia else y + ey) << s, maxit)
                    near = abs(got - e) <= max(1, e * .01)
                off += not near
    return tot, off


t, off = compare(0, [(-.65, 0)], 15, range(4), 4)
c('32 bits, whole view: counts are right', off <= 1 + t * .02, f'{t} points, {off} off')
seahorse = [(-0.743643887037158704, 0.131825904205311970)]
t, off = compare(20, seahorse, 12, [0], 4)
# (400 turns and more on 28 bits: a few long orbits near the edge drift off)
c('32 bits, 2^10', off <= 1 + t * .15, f'{t} points, {off} off')
t, off = compare(33, seahorse, 5, range(4), 2)
c('64 bits, 2^16', off <= 1 + t * .02, f'{t} points, {off} off')
t, off = compare(60, seahorse, 5, [0], 4)
c('64 bits, 2^30', off <= 1 + t * .04, f'{t} points, {off} off')
t, off = compare(80, [(-1.7548776662466927, 1e-11)], 10, [0], 2)
c('64 bits, 2^40', off <= 1 + t * .04, f'{t} points, {off} off')


def finish(g):
    while g.get('U_STEP'):
        g.run(ms=200)


def image(g):
    return bytes(g.mu.mem_read(g.get('U_IMG') & 0xFFFFFFFF, 52 * g.O['IMGH']))


g = load('fractal')
g.run(ms=5)
g.put('S_DETAIL', 1); g.put('S_Z', 3); g.call('redraw_all')
same = True
for k in ('K6', 'K8', 'K4', 'K4', 'K2'):
    finish(g)
    g.key(k, 5)
finish(g)
a = image(g)
g.call('redraw_all'); g.key('DOT', 5); finish(g)
b = image(g)
pix = [tuple(r[2 if 0 else 0:50]) for r in (a[i:i + 50] for i in range(0, len(a), 52))]
pix2 = [tuple(r) for r in (b[i:i + 50] for i in range(0, len(b), 52))]
d = sum(bin(p ^ q).count('1') for x, y in zip(pix, pix2) for p, q in zip(x, y))
c('moved picture = drawn at once', d == 0, f'{d} pixels differ')
x0, y0, z0 = get64('S_X'), get64('S_Y'), g.get('S_Z')
g.key('F4', 60)
c('F4: Julia set of the centre', g.get('S_JULIA') == 1 and get64('S_CX') == x0 and g.get('S_Z') == 0)
g.key('F4', 60)
c('and back', g.get('S_JULIA') == 0 and (get64('S_X'), get64('S_Y'), g.get('S_Z')) == (x0, y0, z0))
g.key('ADD', 60); g.key('MUL', 60); g.key('SUB', 60)
c('zoom keys', g.get('S_Z') == z0 + 1)
g.key('F1', 60); g.key('DOWN', 60); g.key('ADD', 60)
c('panel changes the shading', g.get('S_SHADE') == 1)
for k in ('F1', 'F1', 'F3', 'F5', 'DOT', 'K0', 'ENTER', 'F2', 'F6', 'K5', 'F3', 'F3', 'F3', 'ENTER'):
    g.key(k, 60)
g.put('S_Z', 80); g.call('redraw_all'); g.key('ADD', 30); g.key('K6', 30)
c('deepest zoom', g.get('S_Z') == 80)
c('stack', STACK_TOP - g.minsp < 3000, STACK_TOP - g.minsp)
g.tap(1, K['EXIT']); g.run(ms=3000)
c('quits and stores the view', g.done and len(g.rvars.get('FractalData', b'')) == 96)
h = load('fractal', rvars=g.rvars); h.run(ms=30)
c('and finds it again', h.get('S_Z') == 80)
code = calc_asm('fractal')
if code:
    a, b = load('fractal'), load('fractal', code=code)
    for x in (a, b):
        x.run(ms=5); finish(x); x.key('F5', 5); finish(x); x.run(ms=20)
    c("the calculator's ASM gives a program that draws the same", a.shown == b.shown, f'{len(code)} bytes')
c.done()
