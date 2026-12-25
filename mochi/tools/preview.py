#!/usr/bin/env python3
"""Draw each level as the game does (from the quantised distance field) to
build/level<N>.png, with the objects marked, to look at while designing."""
import os
import sys
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import levels  # noqa: E402

OUTLINE = 2.0       # Pixels of black edge inside the ground


def render(q, w, h):
    """Same rule as the game: bilinear distance d; d > 0 sky (white),
    -OUTLINE < d <= 0 edge (black), deeper: diagonal hatching."""
    C = levels.CELL
    g = q.astype(float) / levels.QUANT
    ys, xs = np.mgrid[0:h, 0:w]
    i, j = xs // C, ys // C
    fx, fy = (xs % C) / C, (ys % C) / C
    j1 = np.minimum(j + 1, g.shape[0] - 1)
    i1 = np.minimum(i + 1, g.shape[1] - 1)
    a = g[j, i] * (1 - fy) + g[j1, i] * fy
    b = g[j, i1] * (1 - fy) + g[j1, i1] * fy
    d = a + (b - a) * fx
    ink = (d <= 0) & ((d > -OUTLINE) | ((xs + ys) % 4 == 0))
    return np.where(ink, 0, 255).astype(np.uint8)


def main():
    out = os.path.join(HERE, '..', 'build')
    os.makedirs(out, exist_ok=True)
    for n, make in enumerate(levels.LEVELS):
        L = make()
        q = L.field()
        im = Image.fromarray(render(q, L.w, L.h)).convert('RGB')
        a = np.array(im)                    # The ice in blue
        for y in range(0, L.h, 32):
            for x in range(0, L.w, 64):
                if L.icy(x, y):
                    t = a[y:y + 32, x:x + 64]
                    t[..., 0] = np.where(L.solid[y:y + 32, x:x + 64], 130, t[..., 0])
                    t[..., 1] = np.where(L.solid[y:y + 32, x:x + 64], 200, t[..., 1])
                    t[..., 2] = 255
        im = Image.fromarray(a)
        dr = ImageDraw.Draw(im)
        col = dict(berry=(220, 0, 0), spike=(0, 0, 255), flag=(0, 160, 0),
                   goal=(255, 0, 255), spring=(255, 120, 0))
        for kind, x, y in L.objs:
            r = 6 if kind == 'berry' else 8
            dr.ellipse((x - r, y - r, x + r, y + r), outline=col[kind], width=2)
        sx, sy = L.start
        dr.ellipse((sx - 10, sy - 10, sx + 10, sy + 10), outline=(255, 128, 0), width=3)
        path = os.path.join(out, f'level{n + 1}.png')
        im.save(path)
        print(path, q.shape, len(L.objs), 'objects',
              sum(1 for o in L.objs if o[0] == 'berry'), 'berries')


if __name__ == '__main__':
    main()
