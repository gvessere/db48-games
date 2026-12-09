#!/usr/bin/env python3
# Where the engine spends its instructions: runs the benchmark positions at
# one depth and counts instructions per routine (by the nearest global code
# label before each address).
#   python3 tests/profile.py [depth]
import os, sys, bisect
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bench import *

ROUTINES = ['search', 'qsearch', 'pick_move', 'score_list', 'good_quiet', 'tt_put',
            'gen', 'mstat', 'copy_state', 'make', 'unmake_board', 'unmake', 'init_hash', 'psqz', 'zx',
            'flip_side', 'side_key', 'eval', 'see', 'lva', 'cm_slot', 'hist_halve',
            'attacked', 'illegal_check',
            'in_check', 'poll', 'prep', 'with_scratch', 'think_core', 'copy_words']

def main():
    depth = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    e = Engine()
    bpi = calibrate(e)
    starts = sorted((e.sym[n], n) for n in ROUTINES if n in e.sym)
    addrs = [a for a, _ in starts]
    count = {}
    def ins(mu, addr, size, ud):
        i = bisect.bisect_right(addrs, addr - CODE) - 1
        n = starts[i][1] if i >= 0 else '?'
        count[n] = count.get(n, 0) + 1
    h = e.hook(UC_HOOK_CODE, ins)
    nodes = 0
    for name, fen in POSITIONS:
        e.set_position(fen)
        _, n, _ = e.think(depth)
        nodes += n
    e.mu.hook_del(h)
    total = sum(count.values())
    print(f'depth {depth}: {nodes} nodes, {total / nodes:.0f} instructions a node')
    for n, c in sorted(count.items(), key=lambda x: -x[1]):
        print(f'  {n:14s} {100 * c / total:5.1f}%  {c / nodes:7.0f} a node')

if __name__ == '__main__':
    main()
