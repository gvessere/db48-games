#!/usr/bin/env python3
"""Makes the screenshots of the READMEs: common/shots.py [program ...]"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import *       # noqa: E402,F403
from PIL import Image       # noqa: E402


def sheet(name, ims, cols=2):
    w = Image.new('L', (408 * cols - 8, 248 * ((len(ims) + cols - 1) // cols) - 8), 160)
    for i, m in enumerate(ims):
        w.paste(m, ((i % cols) * 408, (i // cols) * 248))
    w.save(os.path.join(ROOT, name, 'screenshots.png'), optimize=True)


def goo():
    g, ims = load('goo'), []
    g.run(ms=2600); ims.append(g.image())
    g.key('F2', 1900); g.put('S_PANEL', 0); g.run(ms=60); ims.append(g.image())
    g.key('F2', 1500); g.put('S_PANEL', 2); g.put('U_PSEL', 8); g.run(ms=60); ims.append(g.image())
    g.key('F2', 900); g.put('S_PANEL', 0); g.run(ms=60); ims.append(g.image())
    sheet('goo', ims)


def cells():
    g, ims = load('cells'), []
    g.run(ms=300)

    def pic(fam, pre, gens, panel=1):
        g.put('S_FAM', fam); g.call('set_family'); g.call('set_preset', pre); g.call('again')
        g.put('S_PANEL', panel); g.put('S_SPEED', 5)
        a = g.get('U_GEN')
        while g.get('U_GEN') - a < gens:
            g.run(frames=2)
        g.put('U_NMSG', 0); g.run(frames=1)
        ims.append(g.image())
    pic(0, 0, 60); pic(1, 2, 60); pic(3, 0, 45, 2); pic(4, 1, 160); pic(2, 1, 120); pic(3, 2, 40)
    sheet('cells', ims)


def fractal():
    g, ims = load('fractal'), []
    g.run(ms=5)
    for p in (0, 1, 5, 6, 11, 4):
        g.call('go_place', p); g.call('redraw_all'); g.key('DOT', 1)
        while g.get('U_STEP'):
            g.run(ms=200)
        g.put('S_INFO', 1); g.put('S_PANEL', 2 if p == 5 else 0); g.key('DOT', 60)
        g.put('S_INFO', 0 if p in (6, 11) else 1); g.call('show'); ims.append(g.image())
    sheet('fractal', ims)


def go9():
    d = '/tmp/shots'
    os.makedirs(d, exist_ok=True)
    subprocess.run([sys.executable, os.path.join(ROOT, 'go9', 'tests', 'test_go9.py')],
                   env=dict(os.environ, SHOTS=d), stdout=subprocess.DEVNULL)
    sheet('go9', [Image.open(f'{d}/{n}.png') for n in ('title2', 'hints', 'machine', 'list', 'replay', 'capture')])


if __name__ == '__main__':
    for n in sys.argv[1:] or ['goo', 'cells', 'fractal', 'go9']:
        globals()[n]()
