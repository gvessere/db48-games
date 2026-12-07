#!/usr/bin/env python3
# Match: this engine against another build of Chess (an older one), both
# with the same compute per move, in the emulator.
#
#   python3 tests/match.py OLD_BUILD_DIR [games] [first]
#
# OLD_BUILD_DIR holds chess.bin and chess.o of the other engine. The clock
# the engines see is driven by the instructions they execute (80 million a
# second, a calculator at full speed, scaled by SCALE): both stop starting
# new iterations after 8 s and stop searching at 30 s of that clock, and
# the old one has no depth limit. Game pairs from the same opening with
# colours swapped; mate, stalemate, threefold repetition, fifty moves, or
# material at ply 160 decide.
import os, sys, subprocess, struct, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bench import Engine, OFF, sq88_name
from emu import CODE, UC_HOOK_BLOCK
import chess

SCALE = float(os.environ.get('SCALE', '0.03'))  # 8 s of clock = 19M instr
OPENINGS = [
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    'r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4',
    'rnbqkb1r/pp2pppp/3p1n2/8/3NP3/8/PPP2PPP/RNBQKB1R w KQkq - 1 5',
    'rnbqkb1r/ppp1pppp/5n2/3p4/2PP4/8/PP2PPPP/RNBQKBNR w KQkq - 1 3',
    'r1bqkbnr/pp1ppppp/2n5/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
    'rnbqk2r/pppp1ppp/4pn2/8/1bPP4/2N5/PP2PPPP/R1BQKBNR w KQkq - 2 4',
    'rnbqkbnr/pp2pppp/2p5/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3',
    'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3',
]


def symbols_of(o):
    out = subprocess.check_output(['arm-none-eabi-nm', o]).decode()
    return {l.split()[2]: int(l.split()[0], 16)
            for l in out.splitlines() if len(l.split()) == 3}


class Player:
    def __init__(self, name, code=None, sym=None):
        self.name = name
        self.e = Engine(code, sym)
        self.new = 'think_core' in self.e.sym
        self.e.bpi = 2.75
        per_ms = 80000 * SCALE * self.e.bpi   # bytes of code per clock ms
        g, e = self.e.g, self.e

        def clock(mu, addr, size, ud):
            g.clock = 1000 + int(e.bytes / per_ms)
        self.e.hook(UC_HOOK_BLOCK, clock)

    def move(self, board):
        e = self.e
        e.set_position(board.fen())
        e.bytes = 0
        e.g.clock = 1000
        if self.new:
            e.word(OFF['U_MAXD'], 40)
            e.word(OFF['U_NOISE'], 0)
            e.word(OFF['U_TLIM'], 30000)
            e.word(OFF['U_TSOFT'], 8000)
            mv = e.call('with_scratch', e.sym['think_core'])
        else:
            e.word(OFF['U_LEVEL'], 40)
            mv = e.call('think')
        nodes = e.word(OFF['NODES'])
        uci = sq88_name(mv & 0x7F) + sq88_name(mv >> 7)
        m = chess.Move.from_uci(uci)
        if board.piece_type_at(m.from_square) == chess.PAWN and \
                chess.square_rank(m.to_square) in (0, 7):
            m.promotion = chess.QUEEN
        assert m in board.legal_moves, (self.name, board.fen(), uci)
        return m, nodes, e.bytes / e.bpi


def material(b):
    v = {chess.PAWN: 1, chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5,
         chess.QUEEN: 9}
    s = 0
    for p in b.piece_map().values():
        if p.piece_type in v:
            s += v[p.piece_type] * (1 if p.color else -1)
    return s


def game(white, black, fen, log):
    b = chess.Board(fen)
    stats = {white.name: [0, 0, 0], black.name: [0, 0, 0]}
    while not b.is_game_over(claim_draw=True) and b.ply() < 160:
        p = white if b.turn else black
        m, nodes, ins = p.move(b)
        st = stats[p.name]
        st[0] += 1; st[1] += nodes; st[2] += ins
        b.push(m)
    if b.is_game_over(claim_draw=True):
        res = b.result(claim_draw=True)
    else:
        mat = material(b)
        res = '1-0' if mat >= 3 else '0-1' if mat <= -3 else '1/2-1/2'
        res += ' (material)'
    log.write(f'{white.name} - {black.name}: {res}  {b.ply()} plies  '
              + '  '.join(f'{n}: {s[1] // max(s[0], 1)} nodes '
                          f'{s[2] / max(s[0], 1) / 1e6:.0f}M instr a move'
                          for n, s in stats.items()) + '\n')
    log.flush()
    return res


def main():
    old_dir = sys.argv[1]
    games = int(sys.argv[2]) if len(sys.argv) > 2 else 4
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    old_code = open(os.path.join(old_dir, 'chess.bin'), 'rb').read()
    old_sym = symbols_of(os.path.join(old_dir, 'chess.o'))
    new = Player('new')
    old = Player('old', old_code, old_sym)
    score = 0.0
    for i in range(first, first + games):
        fen = OPENINGS[(i // 2) % len(OPENINGS)]
        w, bl = (new, old) if i % 2 == 0 else (old, new)
        res = game(w, bl, fen, sys.stdout)
        r = res.split()[0]
        if r == '1/2-1/2':
            score += 0.5
        elif (r == '1-0') == (w is new):
            score += 1
    print(f'new scored {score} / {games}')


if __name__ == '__main__':
    main()
