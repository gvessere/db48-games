#!/usr/bin/env python3
"""The engine against itself with other settings: selfplay.py seconds seed
A B, where A and B are playouts[,name=value...]; a name is a label of a
word in the program (bc_k) or a file of another build (bin=path)."""
import os
import sys
import time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403
from goref import Board     # noqa: E402
from match import best      # noqa: E402


def make(spec, seed):
    parts = spec.split(',')
    opt = dict(p.split('=') for p in parts[1:])
    g = load('go9', code=open(opt.pop('bin'), 'rb').read()) if 'bin' in opt else load('go9')
    if 'sym' in opt:
        g.sym = symbols(opt.pop('sym'))
    for k, v in opt.items():
        raw = struct.pack('<f', float(v)) if '.' in v else struct.pack('<i', int(v))
        g.mu.mem_write(0x20100000 + g.sym[k], raw)
    g.run(ms=200)
    g.put('U_NEWSIDE', 0)
    g.key('ENTER', 100)
    g.put('U_RND', seed * 7919 + 11)
    return g, int(parts[0])


def main(secs, seed, a, b):
    t0, won, n = time.time(), 0, 0
    A, B = make(a, seed), make(b, seed + 1000)
    while time.time() - t0 < secs:
        for g, _ in (A, B):
            g.call('empty_board')
        bd = Board()
        side = {1: A, 2: B} if n % 2 == 0 else {1: B, 2: A}
        res = None
        while bd.passes < 2 and len(bd.seen) < 180:
            g, k = side[bd.side]
            if len(bd.seen) < 3:                # (different openings)
                import random
                random.seed(seed * 100 + n // 2 * 10 + len(bd.seen))
                p = 11 * random.randint(3, 7) + random.randint(3, 7)
                p = p if bd.after(p) else 0
            else:
                p, own, pct = best(g, k)
                if pct < 5 and len(bd.seen) > 20:
                    res = 3 - bd.side
                    break
            for x, _ in (A, B):
                x.call('do_move', p)
            bd.play(p)
        if res is None:
            res = 1 if bd.area() > 6 else 2
        won += side[res] is A
        n += 1
    print(f'{a} beat {b}: {won} of {n}', flush=True)


if __name__ == '__main__':
    main(float(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4])
