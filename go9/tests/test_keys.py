#!/usr/bin/env python3
# Held keys, for all the programs that share common/sys.s: the scan of the
# keys can miss a held one, and DMCP repeats it in the queue. The cursor must
# still move evenly, stop when the key is let go, and count each tap once.
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403

c = Checks()


def start(**kw):
    g = load('go9', **kw)
    g.run(ms=300)
    g.key('ENTER', 300)
    return g


for kw in ({}, dict(miss_every=17), dict(miss_every=2), dict(repeat_ms=130), dict(repeat_ms=420),
           dict(repeat_ms=50, miss_every=7)):
    for key in ('K8', 'K2'):
        g = start(**kw)
        g.at(1, 'press', K[key]); g.at(4000, 'release', K[key])
        last, t, end = None, [], g.clock + 4000
        while g.clock < end:
            a = g.clock
            g.run(ms=5)
            g.clock += 5 * (g.clock == a)
            v = g.get('U_CUR')
            if v != last:
                t.append(g.clock)
                last = v
        gaps = [q - p for p, q in zip(t[2:], t[3:])]
        g.run(ms=100); v = g.get('U_CUR'); g.run(ms=600)
        c(f'{key} held, {kw or "perfect keyboard"}', len(gaps) > 40 and max(gaps) < 110 and v == g.get('U_CUR'),
          f'{len(gaps)} steps, {min(gaps, default=0):.0f} to {max(gaps, default=0):.0f} ms')
for kw in ({}, dict(repeat_ms=130, miss_every=5)):
    g = start(**kw)
    p = g.get('U_CUR')
    for k in range(4):
        g.tap(1 + 45 * k, K['K8'], 25)
    g.run(ms=600)
    c(f'four quick taps, {kw or "perfect keyboard"}', g.get('U_CUR') == p - 44, (p - g.get('U_CUR')) / 11)
    g.at(1, 'press', K['EXIT']); g.at(1500, 'release', K['EXIT']); g.run(ms=1700)
    c('EXIT held counts once', g.get('U_EXITARM') == 1)
# The scan sees a key a little before the queue has it, and its release too:
# no press may be made up from that
import random                                       # noqa: E402
for lag in (8, 25):
    for seed in range(3):
        g = start(queue_lag=lag, repeat_ms=130, miss_every=9)
        rng, t = random.Random(seed), 20
        for i in range(60):
            d = rng.randint(40, 170)
            g.tap(t, K[rng.choice(['K8', 'K8', 'K2', 'K4', 'K6'])], d)
            t += d + rng.randint(40, 700)
        end, moves, v = g.clock + t + 600, 0, g.get('U_CUR')
        while g.clock < end:
            a = g.clock
            g.run(ms=3)
            g.clock += 3 * (g.clock == a)
            moves += g.get('U_CUR') != v
            v = g.get('U_CUR')
        c(f'60 taps, the queue {lag} ms late', moves == 60, f'{moves} moves')
    bad = 0
    for hold in range(700, 840, 7):                 # let go at any moment of the repeat
        g = start(queue_lag=lag, repeat_ms=130)
        g.at(1, 'press', K['K8']); g.at(hold, 'release', K['K8'])
        g.run(ms=hold)
        while g.held:
            g.run(ms=1)
        v = g.get('U_CUR')
        g.run(ms=700)
        bad += g.get('U_CUR') != v
    c(f'no step after letting go, the queue {lag} ms late', bad == 0, f'{bad} of 20')
g = start(repeat_ms=130)                            # 0 held through the machine's move
# (which may be a pass as well: it leads by the komi)
g.put('U_LEVEL', 1)
g.key('K5', 1500)
g.at(1, 'press', K['K0']); g.at(2500, 'release', K['K0'])
g.run(ms=3000)
c('a pass held down is one pass', g.get('U_NHIST') == 4, (g.get('U_NHIST'), g.get('U_STATUS')))
c.done()
