#!/usr/bin/env python3
"""Generate src/evaldata.s: the evaluation tables of the engine.

  python3 tools/geneval.py

Edit the numbers here, not in src/evaldata.s.

PSQT holds, for each piece type (P N B R Q K) and each of the 64 squares
(rank 8 first, from White's side), the piece value plus its square bonus
for the middle game (mg) and for the end game (eg), packed in one word as
mg * 65536 + eg. Packed words can be added and subtracted like numbers:
the engine keeps the sum for the whole board (PSQS) and splits it again
in eval. Black pieces use the mirrored square (index xor 56) and count
negative.

CNT gives, for each piece code 0..15, what the piece adds to COUNTS:
game phase in byte 0 (White) or byte 1 (Black): 1 for a knight or a
bishop, 2 for a rook, 4 for a queen (24 with all pieces on the board),
and bishops in byte 2 (White) or byte 3 (Black), for the bishop pair.

ZSIDE is the hash key of "Black to move": the same mixing function as zx
in engine.s, worked out here once.
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'src', 'evaldata.s')

MG_VALUE = [100, 320, 330, 500, 900, 0]
EG_VALUE = [120, 300, 320, 530, 950, 0]

MG = {
    'P': [0, 0, 0, 0, 0, 0, 0, 0,
          50, 50, 50, 50, 50, 50, 50, 50,
          10, 10, 20, 30, 30, 20, 10, 10,
          5, 5, 10, 25, 25, 10, 5, 5,
          0, 0, 0, 20, 20, 0, 0, 0,
          5, -5, -10, 0, 0, -10, -5, 5,
          5, 10, 10, -20, -20, 10, 10, 5,
          0, 0, 0, 0, 0, 0, 0, 0],
    'N': [-50, -40, -30, -30, -30, -30, -40, -50,
          -40, -20, 0, 0, 0, 0, -20, -40,
          -30, 0, 10, 15, 15, 10, 0, -30,
          -30, 5, 15, 20, 20, 15, 5, -30,
          -30, 0, 15, 20, 20, 15, 0, -30,
          -30, 5, 10, 15, 15, 10, 5, -30,
          -40, -20, 0, 5, 5, 0, -20, -40,
          -50, -40, -30, -30, -30, -30, -40, -50],
    'B': [-20, -10, -10, -10, -10, -10, -10, -20,
          -10, 0, 0, 0, 0, 0, 0, -10,
          -10, 0, 5, 10, 10, 5, 0, -10,
          -10, 5, 5, 10, 10, 5, 5, -10,
          -10, 0, 10, 10, 10, 10, 0, -10,
          -10, 10, 10, 10, 10, 10, 10, -10,
          -10, 5, 0, 0, 0, 0, 5, -10,
          -20, -10, -10, -10, -10, -10, -10, -20],
    'R': [0, 0, 0, 0, 0, 0, 0, 0,
          5, 10, 10, 10, 10, 10, 10, 5,
          -5, 0, 0, 0, 0, 0, 0, -5,
          -5, 0, 0, 0, 0, 0, 0, -5,
          -5, 0, 0, 0, 0, 0, 0, -5,
          -5, 0, 0, 0, 0, 0, 0, -5,
          -5, 0, 0, 0, 0, 0, 0, -5,
          0, 0, 0, 5, 5, 0, 0, 0],
    'Q': [-20, -10, -10, -5, -5, -10, -10, -20,
          -10, 0, 0, 0, 0, 0, 0, -10,
          -10, 0, 5, 5, 5, 5, 0, -10,
          -5, 0, 5, 5, 5, 5, 0, -5,
          0, 0, 5, 5, 5, 5, 0, -5,
          -10, 5, 5, 5, 5, 5, 0, -10,
          -10, 0, 5, 0, 0, 0, 0, -10,
          -20, -10, -10, -5, -5, -10, -10, -20],
    'K': [-30, -40, -40, -50, -50, -40, -40, -30,
          -30, -40, -40, -50, -50, -40, -40, -30,
          -30, -40, -40, -50, -50, -40, -40, -30,
          -30, -40, -40, -50, -50, -40, -40, -30,
          -20, -30, -30, -40, -40, -30, -30, -20,
          -10, -20, -20, -20, -20, -20, -20, -10,
          20, 20, 0, 0, 0, 0, 20, 20,
          20, 30, 10, 0, 0, 10, 30, 20],
}

# End game: passed pawns matter more the further they go, the king walks
# to the centre, the other pieces care less about their square.
EG = {
    'P': [0] * 8 + [90] * 8 + [55] * 8 + [30] * 8 + [15] * 8 + [5] * 8
         + [0] * 8 + [0] * 8,
    'N': MG['N'],
    'B': [v // 2 for v in MG['B']],
    'R': [0] * 8 + [10] * 8 + [0] * 48,
    'Q': MG['Q'],
    'K': [-50, -40, -30, -20, -20, -30, -40, -50,
          -30, -20, -10, 0, 0, -10, -20, -30,
          -30, -10, 20, 30, 30, 20, -10, -30,
          -30, -10, 30, 40, 40, 30, -10, -30,
          -30, -10, 30, 40, 40, 30, -10, -30,
          -30, -10, 20, 30, 30, 20, -10, -30,
          -30, -30, 0, 0, 0, 0, -30, -30,
          -50, -30, -30, -30, -30, -30, -30, -50],
}

PHASE = {'N': 1, 'B': 1, 'R': 2, 'Q': 4}

# Levels: deepest iteration, evaluation noise in centipawns (low levels
# make mistakes on purpose), and time budget in seconds: no new iteration
# starts after half of it, the search stops at all of it.
LEVELS = [
    (1, 150, 10), (2, 80, 10), (3, 40, 10), (4, 15, 10),
    (40, 0, 2), (40, 0, 5), (40, 0, 10), (40, 0, 20), (40, 0, 40),
    (40, 0, 60),
]

M32 = 0xFFFFFFFF


def zx(idx):
    """The two 32-bit hash keys of entry idx (same as zx in engine.s)"""
    a = (idx * 0x9E3779B1) & M32
    a ^= a >> 16
    a = (a * 0x85EBCA6B) & M32
    a ^= a >> 13
    b = (idx * 0xC2B2AE35) & M32
    b ^= b >> 15
    b = (b * 0x27D4EB2F) & M32
    b ^= b >> 16
    return a, b


def main():
    out = ['@ ' + '=' * 76,
           '@  Evaluation tables. This file is made by tools/geneval.py: edit',
           '@  that script, not this file.',
           '@ ' + '=' * 76,
           '        .align 2']
    psqt = ['@ psqt: value + square bonus, mg * 65536 + eg, P N B R Q K, a8..h1',
            'psqt:']
    for t, name in enumerate('PNBRQK'):
        words = []
        for sq in range(64):
            mg = MG_VALUE[t] + MG[name][sq]
            eg = EG_VALUE[t] + EG[name][sq]
            words.append((mg * 65536 + eg) & M32)
        for i in range(0, 64, 8):
            psqt.append('        .word ' + ', '.join(f'0x{w:08X}'
                                                    for w in words[i:i + 8]))
    out.append('@ cnt: what each piece code adds to COUNTS (phase, bishops)')
    cnt = []
    for code in range(16):
        t = code & 7
        name = ' PNBRQK '[t] if 1 <= t <= 6 else ' '
        black = code & 8
        v = PHASE.get(name, 0) << (8 if black else 0)
        if name == 'B':
            v |= 1 << (24 if black else 16)
        cnt.append(v)
    out.append('cnt:')
    for i in range(0, 16, 8):
        out.append('        .word ' + ', '.join(f'0x{w:08X}'
                                                for w in cnt[i:i + 8]))
    z1, z2 = zx(2080)
    out.append('@ zside: the two hash keys of "Black to move" (zx of 2080)')
    out.append(f'zside:  .word 0x{z1:08X}, 0x{z2:08X}')
    out.append('@ lvltab: per level 1..10: deepest iteration, noise, seconds')
    out.append('lvltab:')
    for d, n, s in LEVELS:
        out.append(f'        .byte {d}, {n}, {s}, 0')
    # ltab: how two squares a, b (0x88) relate, at ltab0 + (a - b)
    lt = [0] * 239
    for a88 in [r * 16 + c for r in range(8) for c in range(8)]:
        for b88 in [r * 16 + c for r in range(8) for c in range(8)]:
            if a88 == b88:
                continue
            d = a88 - b88
            dr, dc = (a88 >> 4) - (b88 >> 4), (a88 & 7) - (b88 & 7)
            v = 0
            if abs(dr) == abs(dc):
                v |= 1
            if dr == 0 or dc == 0:
                v |= 2
            if sorted((abs(dr), abs(dc))) == [1, 2]:
                v |= 4
            if max(abs(dr), abs(dc)) == 1:
                v |= 8
            if d in (-15, -17):
                v |= 16
            if d in (15, 17):
                v |= 32
            lt[d + 119] = v
    out.append('@ ltab: how square a relates to square b, at ltab + 119 + (a - b):')
    out.append('@ 1 same diagonal, 2 same row or column, 4 a knight jump, 8 next to')
    out.append('@ it, 16 a white pawn on b attacks a, 32 a black pawn on b attacks a')
    out.append('ltab:')
    for i in range(0, 239, 16):
        out.append('        .byte ' + ', '.join(str(v) for v in lt[i:i + 16]))
    st = [0] * 239
    for d in range(-119, 120):
        if lt[d + 119] & 3:
            # find the step: the a - b of neighbours in the same direction
            for step in (-17, -16, -15, -1, 1, 15, 16, 17):
                k = d // step if d % step == 0 else 0
                if 1 <= k <= 7 and (lt[step + 119] & lt[d + 119] & 3):
                    st[d + 119] = step
                    break
    out.append('@ stab: for squares a, b on a line, at stab + 119 + (a - b): the step')
    out.append('@ from b towards a')
    out.append('stab:')
    for i in range(0, 239, 16):
        out.append('        .byte ' + ', '.join(str(v) for v in st[i:i + 16]))
    out.append('@ cmask: for each piece code, the ltab bits of the squares it attacks')
    out.append('@ (if nothing is in the way)')
    out.append('cmask:  .byte 0, 16, 4, 1, 2, 3, 0, 0, 0, 32, 4, 1, 2, 3, 0, 0')
    out.append('        .align 2')
    for name, steps, what in (
            ('natt', [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2),
                      (2, -1), (2, 1)], 'a knight'),
            ('katt', [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1),
                      (1, 0), (1, 1)], 'a king')):
        out.append(f'@ {name}: for each square 0..63, the squares {what} there '
                   'attacks, as two words')
        out.append('@ of bits like OCCW (bit n = square n)')
        out.append(f'{name}:')
        for sq in range(64):
            r, c = divmod(sq, 8)
            bits = 0
            for dr, dc in steps:
                if 0 <= r + dr < 8 and 0 <= c + dc < 8:
                    bits |= 1 << ((r + dr) * 8 + c + dc)
            out.append(f'        .word 0x{bits & M32:08X}, 0x{bits >> 32:08X}')
    out += psqt
    with open(OUT, 'w') as f:
        f.write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
