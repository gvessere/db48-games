#!/usr/bin/env python3
# Make the screenshots for the README (screenshots.png): the title with
# Mochi alive on its stage, little Mochis on the meadow's frozen pond, and
# moments of the routes test_routes.py plays (steps into them: choose new
# ones after tools/route.py). Run tools/build.py first.
from test_routes import *
from PIL import Image

shots = []
g = load()
g.run(ms=2400)                  # The demo leans the stage right
shots.append(g.image())

g = load()                      # Split on the ice
goto_level(g, 0)
set_mass(g, 14)
teleport(g, 2200, 535)
g.run(ms=600)
g.tap(10, K['K2'])
g.held = [K['K6']]
g.run(ms=800)
shots.append(g.image())


def moment(level, step):
    """The screen at that step of the level's route"""
    got = []

    def look(g, i):
        if i == step:
            got.append(g.image())
    follow(level, look)
    return got[0]


shots.append(moment(1, 1704))   # Caves: the ice slide, under icicles
shots.append(moment(2, 1064))   # Cliffs: ledges and a mushroom
shots.append(moment(3, 1896))   # Canyon: stalactites
shots.append(moment(4, 1448))   # Sky: the climb
PAD = 6
out = Image.new('L', (2 * 400 + 3 * PAD, 3 * 240 + 4 * PAD), 128)
for i, im in enumerate(shots):
    out.paste(im, (PAD + (i % 2) * (400 + PAD), PAD + (i // 2) * (240 + PAD)))
path = os.path.join(HERE, '..', 'screenshots.png')
out.save(path)
print('wrote', os.path.normpath(path))
