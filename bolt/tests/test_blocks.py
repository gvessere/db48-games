#!/usr/bin/env python3
# Blocks: a + block gives a coin, the battery block a battery that rises,
# moves and makes Bolt big; big Bolt breaks bricks into four pieces.
from emu import *

c = Checks()
g = load()
start_level(g)


def jump(g, hold=20):
    g.held = [K['K8']]
    g.queue.append(K['K8'])
    g.run(frames=hold)
    g.held = []
    g.queue.append(0)


clear_objs(g)
w(g, HERO + O_X, 13 * 16 * 256)             # Under the + block at 13, 8
g.run(frames=5)
clear_objs(g)
jump(g)
g.run(frames=20)
c("+ block: a coin", g.word(U_COINS) == 1 and g.word(U_SCORE) == 200,
  (g.word(U_COINS), g.word(U_SCORE)))
c("+ block used", changed(g, 13, 8))

w(g, HERO + O_X, 22 * 16 * 256)             # The battery block at 22, 8
g.run(frames=5)
clear_objs(g)
jump(g)
g.run(frames=10)
b = [o for o in objs(g) if o['type'] == 4]
c("battery rises out of its block", b and b[0]['state'] == 0, b)
g.run(frames=30)
b = [o for o in objs(g) if o['type'] == 4]
c("then moves right", b and b[0]['state'] == 1 and b[0]['vx'] > 0, b)
g.held = [K['K6']]
for i in range(60):
    g.run(frames=2)
    if g.word(H_BIG):
        break
g.held = []
c("battery makes Bolt big", g.word(H_BIG) == 1, hero(g))

w(g, HERO + O_X, 23 * 16 * 256)             # Brick at 23, 8
w(g, HERO + O_VX, 0)
g.run(frames=5)
clear_objs(g)
jump(g, 15)
d = [o for o in objs(g) if o['type'] == 6]
c("big Bolt breaks a brick", changed(g, 23, 8) and len(d) == 4, len(d))
c.done()
