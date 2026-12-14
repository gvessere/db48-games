#!/usr/bin/env python3
# Make the screenshots for the README (screenshots.png): the title with
# Mochi alive on its stage, the meadow leaning right, little Mochis in the
# meadow's hidden pocket, and a big Mochi rolling down in the sky. Run
# tools/build.py first.
from bot import *
from PIL import Image

shots = []
g = load()
g.run(ms=2400)                  # The demo leans the stage right
shots.append(g.image())


def at(level, x, y, mass, keys, ms, split=False):
    g = load()
    goto_level(g, level)
    set_mass(g, mass)
    teleport(g, x, y)
    if split:
        g.run(ms=600)
        g.tap(10, K['K2'])
    g.held = keys
    g.run(ms=ms)
    return g.image()


shots.append(at(0, 560, 270, 5, [K['K6']], 700))
shots.append(at(0, 800, 340, 10, [K['K6']], 1900, split=True))
shots.append(at(3, 2850, 240, 20, [K['K6']], 1100))
S, PAD = 1, 6
out = Image.new('L', (2 * 400 * S + 3 * PAD, 2 * 240 * S + 3 * PAD), 128)
for i, im in enumerate(shots):
    im = im.resize((400 * S, 240 * S), Image.NEAREST)
    out.paste(im, (PAD + (i % 2) * (400 * S + PAD), PAD + (i // 2) * (240 * S + PAD)))
path = os.path.join(HERE, '..', 'screenshots.png')
out.save(path)
print('wrote', os.path.normpath(path))
