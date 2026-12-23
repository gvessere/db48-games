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
c.done()
