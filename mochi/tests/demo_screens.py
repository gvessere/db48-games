#!/usr/bin/env python3
# Make the screenshots for the README (screenshots.png): the title, the
# meadow leaning right, a big squashed Mochi in the caves, and a bigger
# one rolling down in the sky. Run tools/build.py first.
from bot import *
from PIL import Image

shots = []
g = load()
g.run(ms=300)
shots.append(g.image())


def at(level, x, y, size, keys, ms):
    g = load()
    goto_level(g, level)
    w(g, O['U_SIZE'], size)
    wf(g, O['F_R'], 10 + 0.9 * size)
    teleport(g, x, y)
    g.held = keys
    g.run(ms=ms)
    return g.image()


shots.append(at(0, 560, 270, 4, [K['K6']], 700))
shots.append(at(1, 1500, 370, 10, [K["K8"]], 500))
shots.append(at(3, 2850, 240, 16, [K['K6']], 1100))
S, PAD = 1, 6
out = Image.new('L', (2 * 400 * S + 3 * PAD, 2 * 240 * S + 3 * PAD), 128)
for i, im in enumerate(shots):
    im = im.resize((400 * S, 240 * S), Image.NEAREST)
    out.paste(im, (PAD + (i % 2) * (400 * S + PAD), PAD + (i // 2) * (240 * S + PAD)))
path = os.path.join(HERE, '..', 'screenshots.png')
out.save(path)
print('wrote', os.path.normpath(path))
