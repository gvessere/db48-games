#!/usr/bin/env python3
# Keys: DMCP repeats a held key and the held-key scan sometimes misses it.
# Holding a jump key must jump once (not again on every landing), and a
# quick tap between two scans must still jump.
from emu import *

c = Checks()
g = load(repeat_ms=50, miss_every=7)
start_level(g)
clear_objs(g)
g.run(frames=10)


def count_jumps(frames):
    n, prev = 0, hero(g)['gnd']
    for i in range(frames):
        g.run(frames=1)
        h = hero(g)
        if prev and not h['gnd'] and h['vy'] < 0:
            n += 1
        prev = h['gnd']
    return n


g.at(0, 'press', K['K8'])
n = count_jumps(300)
c("jump held for 5 s: one jump", n == 1, n)
g.at(0, 'release', K['K8'])
g.run(frames=30)
g.at(0, 'press', K['ENTER'])
g.at(8, 'release', K['ENTER'])                 # Shorter than a frame
n = count_jumps(80)
c("quick tap: one jump", n == 1, n)
g.at(0, 'press', K['K8'])
g.at(40, 'release', K['K8'])
g.at(400, 'press', K['K8'])
g.at(440, 'release', K['K8'])
n = count_jumps(120)
c("two taps, two jumps", n == 2, n)
c.done()
