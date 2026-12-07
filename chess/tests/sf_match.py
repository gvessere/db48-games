#!/usr/bin/env python3
# Chess against Stockfish held to a rating (UCI_LimitStrength, UCI_Elo),
# for a rough idea of the engine's strength.
#
#   python3 tests/sf_match.py ELO GAMES [FIRST] [SECONDS]
#
# Chess thinks as at a level with a SECONDS budget (default 2: level 5):
# its clock is driven by the instructions it executes, 80 million a
# second (an original DM42; the DM42n is faster). Stockfish has 0.1 s a
# move. Games start from the openings of match.py, colours swapped in
# pairs. Mate, stalemate, repetition, fifty moves, or material at ply 200.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import match
from match import Player, OPENINGS, material
from bench import OFF
import chess, chess.engine

match.SCALE = 1.0
elo = int(sys.argv[1])
games = int(sys.argv[2])
first = int(sys.argv[3]) if len(sys.argv) > 3 else 0
secs = float(sys.argv[4]) if len(sys.argv) > 4 else 2.0

ours = Player('Chess')
orig = ours.move


def move(board):
    e = ours.e
    e.set_position(board.fen())
    e.bytes = 0
    e.g.clock = 1000
    e.word(OFF['U_MAXD'], 40)
    e.word(OFF['U_NOISE'], 0)
    e.word(OFF['U_TLIM'], int(secs * 1000))
    e.word(OFF['U_TSOFT'], int(secs * 500))
    mv = e.call('with_scratch', e.sym['think_core'])
    u = match.sq88_name(mv & 0x7F) + match.sq88_name(mv >> 7)
    m = chess.Move.from_uci(u)
    if board.piece_type_at(m.from_square) == chess.PAWN and \
            chess.square_rank(m.to_square) in (0, 7):
        m.promotion = chess.QUEEN
    assert m in board.legal_moves, (board.fen(), u)
    return m


sf = chess.engine.SimpleEngine.popen_uci('/usr/games/stockfish')
sf.configure({'UCI_LimitStrength': True, 'UCI_Elo': elo, 'Threads': 1, 'Hash': 16})
score = 0.0
for i in range(first, first + games):
    fen = OPENINGS[(i // 2) % len(OPENINGS)]
    we_white = i % 2 == 0
    b = chess.Board(fen)
    while not b.is_game_over(claim_draw=True) and b.ply() < 200:
        if (b.turn == chess.WHITE) == we_white:
            m = move(b)
        else:
            m = sf.play(b, chess.engine.Limit(time=0.1)).move
        b.push(m)
    if b.is_game_over(claim_draw=True):
        r = b.result(claim_draw=True)
    else:
        mat = material(b)
        r = '1-0' if mat >= 3 else '0-1' if mat <= -3 else '1/2-1/2'
    pts = 0.5 if r == '1/2-1/2' else 1.0 if (r == '1-0') == we_white else 0.0
    score += pts
    print(f'game {i} Chess {"white" if we_white else "black"} vs SF{elo}: {r} '
          f'({b.ply()} plies) -> {pts}', flush=True)
sf.quit()
print(f'Chess scored {score} / {games} against Stockfish {elo}')
