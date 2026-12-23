#!/usr/bin/env python3
"""Matches against GNU Go: match.py games playouts gnugo-level
(the program's own search, that many random games a move, colours in turn)"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403
from goref import Board, GnuGo, point, name    # noqa: E402


def best(g, n):
    b = 1 + (g.get('U_NHIST') & 1)
    g.call('search_start', b)
    while g.get('U_GAMES') < n:
        g.call('search_some', min(200, n - g.get('U_GAMES')))
    node = g.call('top_child', 0)
    own = g.call('own_sum', n)
    return g.mu.mem_read(node + 11, 1)[0], own, g.call('win_pct', node)


def main(games, playouts, level, exe='/usr/games/gnugo', show=False):
    won = 0
    for k in range(games):
        g = load('go9')
        g.run(ms=200)
        g.put('U_NEWSIDE', 0)
        g.key('ENTER', 100)
        g.put('U_RND', 12345 + 7 * k + int(os.environ.get('SEED', 0)))
        gg = GnuGo(level, k + 1 + int(os.environ.get('SEED', 0)), exe)
        mine, b = 1 + k % 2, Board()
        while b.passes < 2 and len(b.seen) < 200:
            if b.side == mine:
                p, own, pct = best(g, playouts)
                if pct < 4 and len(b.seen) > 30:
                    break
                if b.passes and (own > 6) == (mine == 1):
                    p = 0
                gg('play %s %s' % ('xbw'[b.side], name(p)))
            else:
                p = point(gg('genmove ' + 'xbw'[b.side]))
                if p == 121:
                    break
            g.call('do_move', p)
            b.play(p)
        if b.passes == 2:
            s = gg('final_score')
            win = s[0] == 'xBW'[mine]
        else:
            s, win = 'resigned', b.side != mine
        won += win
        print(f'game {k + 1}: {"xBW"[mine]}, {len(b.seen) - 1} moves, {s}: {"won" if win else "lost"}   ({won} of {k + 1})', flush=True)
        gg.p.kill()
    return won


if __name__ == '__main__':
    main(*map(int, sys.argv[1:4]))
