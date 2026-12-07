#!/usr/bin/env python3
# Engine benchmark: run the engine of build/chess.bin on fixed positions in
# the emulator and report, for each position and depth, the positions
# searched (NODES), the instructions executed and the move chosen.
#
#   python3 tests/bench.py [depth ...]        default depths 3 4 5
#
# Instructions are counted exactly (a hook on every instruction is too slow,
# so blocks are counted by size and the bytes per instruction measured once).
import os, sys, struct, time, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
import chess

POSITIONS = [
    ('start', 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'),
    ('italian', 'r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4'),
    ('kiwipete', 'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1'),
    ('qgd', 'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP3PPP/R2QKB1R w KQ - 0 8'),
    ('tactic', 'r1b1kb1r/pppp1ppp/5q2/4n3/3KP3/2N3PN/PPP4P/R1BQ1B1R b kq - 0 1'),
    ('endgame', '8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1'),
]

def fen_text(fen):
    b = chess.Board(fen)
    s = ''
    for r in range(7, -1, -1):
        for f in range(8):
            p = b.piece_at(chess.square(f, r))
            s += p.symbol() if p else '.'
    s += 'w' if b.turn else 'b'
    s += ('K' if b.has_kingside_castling_rights(chess.WHITE) else '-')
    s += ('Q' if b.has_queenside_castling_rights(chess.WHITE) else '-')
    s += ('k' if b.has_kingside_castling_rights(chess.BLACK) else '-')
    s += ('q' if b.has_queenside_castling_rights(chess.BLACK) else '-')
    s += chess.square_name(b.ep_square)[0] if b.ep_square is not None else '-'
    assert len(s) == 70
    return s

def sq88_name(sq):
    return 'abcdefgh'[sq & 7] + str(8 - (sq >> 4))

class Engine:
    """The game started to its title screen, with engine routines callable"""
    def __init__(self, code=None, sym=None):
        self.g = Game(code, ms_step=0)
        self.g.start()
        self.sym = sym or symbols()
        self.mu = self.g.mu
        self.r11 = self.mu.reg_read(UC_ARM_REG_R11)
        self.bytes = 0
        self.hook(UC_HOOK_BLOCK, self._block)
        self.bpi = None

    def hook(self, kind, fn):
        """Add a hook on our code. Code that ran before (while starting the
        game) is already translated without it: flush the translations."""
        h = self.mu.hook_add(kind, fn, begin=CODE, end=CODE + len(self.g.code))
        self.mu.ctl_flush_tb()
        return h

    def _block(self, mu, addr, size, ud):
        self.bytes += size

    def call(self, name, *args):
        mu = self.mu
        saved = [mu.reg_read(r) for r in range(UC_ARM_REG_R0, UC_ARM_REG_R12 + 1)]
        sp, lr, pc = (mu.reg_read(r) for r in (UC_ARM_REG_SP, UC_ARM_REG_LR, UC_ARM_REG_PC))
        for i, a in enumerate(args):
            mu.reg_write(UC_ARM_REG_R0 + i, a & 0xFFFFFFFF)
        mu.reg_write(UC_ARM_REG_R11, self.r11)
        mu.reg_write(UC_ARM_REG_SP, (sp - 64) & ~7)
        ret = 0x20000200
        mu.mem_write(ret, b'\x00\xbf\x00\xbf')
        mu.reg_write(UC_ARM_REG_LR, ret | 1)
        mu.emu_start((CODE + self.sym[name]) | 1, ret)
        res = mu.reg_read(UC_ARM_REG_R0)
        for r, v in zip(range(UC_ARM_REG_R0, UC_ARM_REG_R12 + 1), saved):
            mu.reg_write(r, v)
        for r, v in ((UC_ARM_REG_SP, sp), (UC_ARM_REG_LR, lr)):
            mu.reg_write(r, v)
        return res

    def word(self, sym_or_off, value=None):
        off = sym_or_off
        addr = self.r11 + off
        if value is None:
            return struct.unpack('<i', bytes(self.mu.mem_read(addr, 4)))[0]
        self.mu.mem_write(addr, struct.pack('<i', value))

    def set_position(self, fen):
        sym = self.sym
        self.mu.mem_write(self.r11 + OFF['TEXT'], fen_text(fen).encode())
        if 'set_text_position' in sym:          # newer engines: hashes too
            self.call('set_text_position')
        else:
            self.call('parse')
            self.word(OFF['U_NHIST'], 0)
            self.word(OFF['MSP'], self.r11 + OFF['MOVES'])

    def think(self, depth, ms=10**9):
        """Search to this depth (or for ms of emulated time)"""
        self.bytes = 0
        if 'think_core' in self.sym:
            self.word(OFF['U_MAXD'], depth)
            self.word(OFF['U_NOISE'], 0)
            self.word(OFF['U_TLIM'], ms)
            self.word(OFF['U_TSOFT'], ms // 2)
            move = self.call('with_scratch', self.sym['think_core'])
        else:
            self.word(OFF['U_LEVEL'], depth)
            move = self.call('think')
        return move, self.word(OFF['NODES']), self.bytes

def offsets():
    """Work area offsets from head.s (.equ NAME, value lines)"""
    import re
    src = open(os.path.join(ROOT, 'src', 'head.s')).read()
    out = {}
    for m in re.finditer(r'^\s*\.equ\s+(\w+),\s*(\d+)\b', src, re.M):
        out[m.group(1)] = int(m.group(2))
    return out

OFF = offsets()

def calibrate(e):
    """Bytes per instruction, measured exactly on a short search"""
    n = [0]
    def ins(mu, addr, size, ud):
        n[0] += 1
    e.set_position(POSITIONS[1][1])
    h = e.hook(UC_HOOK_CODE, ins)
    _, _, b = e.think(3)
    e.mu.hook_del(h)
    return b / n[0]

def main():
    depths = [int(a) for a in sys.argv[1:]] or [3, 4, 5]
    e = Engine()
    bpi = calibrate(e)
    print(f'{bpi:.3f} bytes per instruction')
    total = {}
    rows = []
    for name, fen in POSITIONS:
        for d in depths:
            e.set_position(fen)
            t = time.time()
            move, nodes, b = e.think(d)
            ins = b / bpi
            mv = sq88_name(move & 0x7F) + sq88_name(move >> 7) if move else '----'
            rows.append((name, d, nodes, ins, mv))
            total.setdefault(d, [0, 0])
            total[d][0] += nodes; total[d][1] += ins
            print(f'{name:9s} d{d}  {mv}  nodes {nodes:8d}  Minstr {ins/1e6:8.2f}  '
                  f'instr/node {ins/max(nodes,1):6.0f}  ({time.time()-t:.1f}s)', flush=True)
    for d, (n, i) in sorted(total.items()):
        print(f'TOTAL d{d}: nodes {n}  Minstr {i/1e6:.1f}  instr/node {i/max(n,1):.0f}')
    out = os.environ.get('BENCH_JSON')
    if out:
        json.dump(rows, open(out, 'w'))

if __name__ == '__main__':
    main()
