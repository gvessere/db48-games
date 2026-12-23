#!/usr/bin/env python3
# Cells: LIFE (two and more states), CYCLIC and LINE step by step against
# a plain Python version, for random rules; LENIA's creature keeps its size
# and moves; REACTION stays alive; keys, extremes, settings, the ASM build.
import os
import random
import sys
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403

c = Checks()
g = load('cells')
g.run(ms=300)
rng = random.Random(5)
grid = g.get('U_GRID') & 0xFFFFFFFF


def planes():
    out = 0
    for p in range(3):
        b = np.frombuffer(bytes(g.mu.mem_read(grid + p * 11440, 11440)), np.uint8).reshape(220, 52)
        out = out + (np.unpackbits(b, axis=1, bitorder='little').astype(int) << p)
    return out


def around(a, r=1, cross=False):
    n = 0
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if (dx or dy) and not (cross and abs(dx) + abs(dy) > r):
                n = n + np.roll(np.roll(a, dy, 0), dx, 1)
    return n


def family(k):
    g.put('S_FAM', (k - 1) % 5)
    g.call('do_key', K['F3'])


def step():
    g.call('step')


bad = 0
for t in range(14):
    if t == 0:
        rule = (8, 12, 2)
    else:
        rule = (rng.randrange(2, 512, 2), rng.randrange(512), rng.choice([2, 2, 3, 4, 5, 6, 7, 8]))
    for n, v in zip(('S_BORN', 'S_SURV', 'S_STATES'), rule):
        g.put(n, v)
    g.put('S_DENS', 35)
    g.put('S_PRE', 0)
    g.call('again')
    s = planes()
    for k in range(4):
        live = (s == 1).astype(int)
        n = around(live)
        born, surv = (rule[0] >> n) & 1, (rule[1] >> n) & 1
        up = (s + 1) % rule[2]
        s = np.where(s == 0, born, np.where((s == 1) & (surv == 1), 1, np.where(s == 0, 0, up)))
        step()
        if (planes() != s).any():
            bad += 1
c('LIFE: 14 rules, 4 generations each', bad == 0, bad)
family(1)
bad = 0
for t in range(12):
    N, T, R, S = rng.randint(2, 16), rng.randint(1, 6), rng.randint(1, 3), rng.randint(0, 1)
    for n, v in zip(('S_CN', 'S_CT', 'S_CR', 'S_CS'), (N, T, R, S)):
        g.put(n, v)
    g.call('again')

    def cyc():
        b = np.frombuffer(bytes(g.mu.mem_read(grid, 206 * 116)), np.uint8).reshape(116, 206)
        return b[3:113, 3:203].astype(int)
    s = cyc()
    for k in range(3):
        nxt = (s + 1) % N
        cnt = np.zeros(s.shape, int)
        for dy in range(-R, R + 1):
            for dx in range(-R, R + 1):
                if (dx or dy) and not (S and abs(dx) + abs(dy) > R):
                    cnt += np.roll(np.roll(s, dy, 0), dx, 1) == nxt
        s = np.where(cnt >= T, nxt, s)
        step()
        bad += (cyc() != s).any()
c('CYCLIC: 12 rules, 3 generations each', bad == 0, bad)
family(2)
g.put('S_SPEED', 0)
bad = 0
for rule in [30, 90, 110, 184] + [rng.randrange(256) for _ in range(12)]:
    g.put('S_RULE', rule)
    g.put('S_LSTART', 1)
    g.call('again')
    row = planes()[-1]
    for k in range(5):
        row = (rule >> (4 * np.roll(row, -1) + 2 * row + np.roll(row, 1))) & 1
        step()
        bad += (planes()[-1] != row).any()
c('LINE: 16 rules', bad == 0, bad)
family(3)


def lenia():
    b = np.frombuffer(bytes(g.mu.mem_read(grid, 252 * 81)), '<i2').reshape(81, 126)
    return b[13:68, 13:113] / 32767


g.call('clear_grid'); g.call('tables')
g.call('lenia_glider', 50, 28)
for k in range(30):
    step()
a = lenia()
for k in range(120):
    step()
b = lenia()
c('LENIA: a creature keeps its size', abs(b.sum() / a.sum() - 1) < .05 and 25 < b.sum() < 45, f'{a.sum():.1f} -> {b.sum():.1f}')
c('and has moved', np.abs(a - b).sum() > .8 * (a.sum() + b.sum()) * .5)
for R in range(3, 14):
    g.put('S_LR', R); g.put('S_LSTA', R & 1)
    g.put('S_LMU', rng.randint(50, 450)); g.put('S_LSG', rng.randint(50, 900)); g.put('S_LDT', rng.randint(2, 50))
    g.call('again')
    step(); step()
    w = g.mu.mem_read(g.get('U_KERN') & 0xFFFFFFFF, 1636)
    i, tot = 0, 0
    while struct.unpack_from('<I', w, i)[0]:
        n = struct.unpack_from('<H', w, i + 2)[0] * 4
        tot += sum(struct.unpack_from(f'<{n}h', w, i + 4))
        i += 4 + 2 * n
    if not 32000 < tot <= 32768:
        c(f'kernel {R}', False, tot)
c('LENIA: every radius, kernels add up to 1', True)
family(4)
g.put('S_SPEED', 5)
for p in range(7):
    g.put('S_FAM', 4)
    g.call('set_preset', p)
    g.call('again')
    for k in range(60):
        step()
    B = np.frombuffer(bytes(g.mu.mem_read(grid + 11628, 11628)), '<i2')
    if not (B.min() >= 0 and B.max() > 5000):
        c(f'REACTION preset {p} lives', False, B.max())
c('REACTION: every preset lives', True)
for v in (0, 1000):
    g.put('S_RF', v); g.put('S_RK', v); g.put('S_RDU', 240); g.put('S_RDV', 240)
    for k in range(20):
        step()
c('REACTION: extremes', True)
g.put('S_FAM', 4); g.key('F3')                      # LIFE, by the keys
c('F3 goes round the families', g.get('S_FAM') == 0)
g.put('S_PANEL', 1); g.put('U_PSEL', 0)
b0 = g.get('S_BORN'); g.key('K6')
c('a digit edits BORN', g.get('S_BORN') == b0 ^ 64)
g.key('BSP'); g.key('F4'); g.key('K5'); g.key('K6'); g.key('K5')
s = planes()
c('drawing two cells', s.sum() == 2, s.sum())
g.save('/tmp/s/cd.png', 1)
g.key('F4'); g.key('F6'); g.key('ENTER')
for f in range(5):
    for k in ('F4', 'K5', 'K8', 'K5', 'F5', 'DOT', 'F1', 'F1', 'F1', 'ENTER', 'F2', 'F3'):
        g.key(k, 60)
c('every key in every family', not g.done)
c('stack', STACK_TOP - g.minsp < 3000, STACK_TOP - g.minsp)
c('the LCD shows the buffer', g.mismatch == 0)
g.tap(10, K['EXIT']); g.run(ms=500); g.tap(10, K['EXIT']); g.run(ms=500)
c('quits and stores its settings', g.done and len(g.rvars.get('CellsData', b'')) == 112)
h = load('cells', rvars=g.rvars); h.run(ms=300)
c('and finds them again', h.get('S_FAM') == g.rvars['CellsData'][4])
code = calc_asm('cells')
if code:
    a, b = load('cells'), load('cells', code=code)
    for x in (a, b):
        x.run(ms=300)
        for f in range(5):
            x.key('F3', 200); x.key('F2', 100)
            x.shots = getattr(x, 'shots', []) + [bytes(x.shown)]
    c("the calculator's ASM gives a program that does the same", a.shots == b.shots, f'{len(code)} bytes')
c.done()
