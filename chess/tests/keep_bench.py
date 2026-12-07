#!/usr/bin/env python3
# Does keeping the hash table between moves pay? The engine plays a game
# against itself; then the positions where White is to move (one every
# two plies, as in a game against a person) are searched to the same
# depth twice: dropping the scratch area after each search, or keeping it.
#   python3 tests/keep_bench.py [depth] [plies]
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bench import *
import chess

depth = int(sys.argv[1]) if len(sys.argv) > 1 else 7
plies = int(sys.argv[2]) if len(sys.argv) > 2 else 40

e = Engine()
bpi = calibrate(e)
b = chess.Board()
fens = []
while b.ply() < plies and not b.is_game_over():
    if b.turn == chess.WHITE:
        fens.append(b.fen())
    e.set_position(b.fen())
    mv, _, _ = e.think(4)
    e.call('release_scratch')
    u = sq88_name(mv & 0x7F) + sq88_name(mv >> 7)
    m = chess.Move.from_uci(u)
    if b.piece_type_at(m.from_square) == chess.PAWN and chess.square_rank(m.to_square) in (0, 7):
        m.promotion = chess.QUEEN
    b.push(m)

for keep in (False, True):
    e = Engine()
    tot_n = tot_i = 0
    per = []
    for fen in fens:
        e.set_position(fen)
        mv, n, by = e.think(depth)
        if not keep:
            e.call('release_scratch')
        tot_n += n; tot_i += by / bpi
        per.append(by / bpi / 1e6)
    print(f'{"keep" if keep else "drop"}: {len(fens)} positions, depth {depth}: '
          f'{tot_n} nodes, {tot_i / 1e6:.0f}M instructions  '
          + ' '.join(f'{x:.0f}' for x in per))
