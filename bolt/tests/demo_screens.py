#!/usr/bin/env python3
# Make the screenshots for the README (screenshots.png): the title screen,
# big Bolt in level 1-1, the flag at its end, and the start of 1-2.
# Run tools/build.py first.
import os
import sys
from bot import *
from PIL import Image

shots = {}
g = load()
g.run(ms=300)
shots['title'] = g.image()


def grab(g):
    lv, st = g.word(U_LEVEL), g.word(H_STATE)
    x = hero(g)['x']
    if lv == 0 and 'run' not in shots and x > 420 and g.word(H_BIG):
        shots['run'] = g.image()
    if lv == 0 and 'flag' not in shots and st == 2 and g.word(1768) > 100:
        shots['flag'] = g.image()
    if lv == 1 and 'intro' not in shots:
        shots['intro'] = g.image()


g = load()
start_level(g)
clear_objs(g)
teleport(g, 22 * 16)                        # Get the battery first
g.run(frames=5)
clear_objs(g)
g.held = [K['K8']]
g.queue.append(K['K8'])
g.run(frames=20)
g.held = []
g.run(frames=40)
g.held = [K['K6']]
for i in range(60):
    g.run(frames=2)
    if g.word(H_BIG):
        break
g2 = load()
play(g2, maxframes=4000, god=True, on_frame=grab)
if 'run' not in shots:
    teleport(g, 470)
    g.run(frames=10)
    shots['run'] = g.image()
order = ['title', 'run', 'flag', 'intro']
S, PAD = 1, 6
out = Image.new('L', (2 * 400 * S + 3 * PAD, 2 * 240 * S + 3 * PAD), 128)
for i, k in enumerate(order):
    im = shots[k].resize((400 * S, 240 * S), Image.NEAREST)
    out.paste(im, (PAD + (i % 2) * (400 * S + PAD), PAD + (i // 2) * (240 * S + PAD)))
path = os.path.join(HERE, '..', 'screenshots.png')
out.save(path)
print('wrote', os.path.normpath(path), sorted(shots))
