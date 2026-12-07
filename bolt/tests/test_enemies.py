#!/usr/bin/env python3
# Enemies: stomping a crawler squashes it, a snail goes into its shell, a
# kicked shell knocks out a crawler, a crawler hurts small Bolt (a life
# lost) and makes big Bolt small, blinking.
from emu import *

c = Checks()
g = load()
start_level(g)


def put(g, slot, kind, x, vx=-128, state=0):
    b = OBJS + 32 * slot
    w(g, b, kind)
    w(g, b + O_X, x * 256)
    w(g, b + O_Y, (176 - (8 if kind == 2 else 0)) * 256)
    w(g, b + O_VX, vx)
    w(g, b + O_VY, 0)
    w(g, b + O_STATE, state)
    w(g, b + O_TIMER, 400)


clear_objs(g)
put(g, 0, 1, 520, 0)                        # (open ground at column 32)
teleport(g, 520, 120)
g.run(frames=30)
o = objs(g)
c("stomp squashes a crawler", any(x['type'] == 1 and x['state'] == 1 for x in o)
  or not [x for x in o if x['type'] == 1], o)
c("and Bolt bounces", g.word(U_SCORE) >= 100, g.word(U_SCORE))

g.run(frames=40)
clear_objs(g)
put(g, 0, 2, 540, 0)
teleport(g, 540, 110)
for i in range(40):
    g.run(frames=1)
    if any(x['type'] == 3 for x in objs(g)):
        break
c("stomp: the snail hides in its shell", any(x['type'] == 3 for x in objs(g)), objs(g))

clear_objs(g)
teleport(g, 1400, 176)                      # Open ground at columns 87-99
g.run(frames=3)
clear_objs(g)
put(g, 0, 3, 1440, 0)
put(g, 1, 1, 1530)
g.held = [K['K6']]
kicked = knocked = False
for i in range(160):
    g.run(frames=1)
    o = objs(g)
    kicked |= any(x['type'] == 3 and x['state'] == 1 for x in o)
    if any(x['type'] == 7 for x in o):
        knocked = True
        break
g.held = []
c("walking into a shell kicks it", kicked)
c("the shell knocks out a crawler", knocked, objs(g))

g.run(frames=60)
clear_objs(g)
lives = g.word(U_LIVES)
put(g, 0, 1, hero(g)['x'] + 40)
for i in range(300):
    g.run(frames=1)
    if g.word(U_LIVES) != lives:
        break
c("a crawler hurts small Bolt: a life lost", g.word(U_LIVES) == lives - 1, g.word(U_LIVES))

g.run(ms=2500)                              # The level starts again
g.run(frames=5)
clear_objs(g)
w(g, H_BIG, 1)
w(g, HERO + O_Y, 160 * 256)
put(g, 0, 1, hero(g)['x'] + 30)
for i in range(120):
    g.run(frames=1)
    if hero(g)['inv']:
        break
h = hero(g)
c("big Bolt hit: small and blinking", h['big'] == 0 and h['inv'] > 0 and h['state'] == 0, h)
c.done()
