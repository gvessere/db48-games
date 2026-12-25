#!/usr/bin/env python3
"""Make src/data.s: the physics constants (from sim.py), the levels' distance
fields and objects (levels.py), the sprites and font (art.py) and the
tunes (music.py)."""
import math
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import art          # noqa: E402
import levels        # noqa: E402
import pack          # noqa: E402
import music        # noqa: E402
import sim          # noqa: E402

ROOT = os.path.dirname(HERE)


def floats(vals, per=4):
    out = []
    for i in range(0, len(vals), per):
        out.append('        .word ' + ', '.join(
            '0x%08X' % struct.unpack('<I', struct.pack('<f', v))[0]
            for v in vals[i:i + per]))
    return out


def bits16(row):
    row = row.ljust(16)[:16]
    return sum(1 << (15 - x) for x, ch in enumerate(row) if ch == '#')


def sprite_rows(rows):
    """Ink and mask rows: the mask is the ink, the white, and a halo one
    pixel around the ink"""
    h = len(rows)
    rows = [r.ljust(16)[:16] for r in rows]
    ink = [bits16(r) for r in rows]
    white = [sum(1 << (15 - x) for x, ch in enumerate(r) if ch == '.')
             for r in rows]
    mask = []
    for y in range(h):
        m = ink[y] | white[y]
        for dy in (-1, 0, 1):
            if 0 <= y + dy < h:
                v = ink[y + dy]
                m |= v | ((v << 1) & 0xFFFF) | (v >> 1)
        mask.append(m)
    return ink, mask


def hwords(vals, per=8):
    return ['        .hword ' + ', '.join(f'0x{v:04X}' for v in vals[i:i + per])
            for i in range(0, len(vals), per)]


def font_rows():
    out = []
    for c in range(32, 96):
        g = art.FONT.get(chr(c), ["........"] * 8)
        for r in g:
            assert len(r) == 8, (chr(c), r)
            out.append(sum(1 << (7 - x) for x, p in enumerate(r) if p == '#'))
    return out


def constants():
    """KCONST, in the order of the K_ offsets in head.s"""
    S = sim
    return [S.G, S.DAMP, S.VMAX, 0.5 * S.KE, S.KA, S.FRIC, S.RP, S.KS,
            S.JUMP_V, S.JUMP_CHARGE, S.JUMP_MAX, S.SQUASH, S.R_MIN, S.R_STEP,
            2 * math.sin(math.pi / S.N), 0.5 * S.N * math.sin(2 * math.pi / S.N),
            1 / levels.QUANT, 1 / levels.CELL, 0.5, 1.0, 1e-4, S.CAMK,
            S.GROW, S.KS * S.KSQ, S.LOOK, S.HURT_V, 16.0, 0.0, S.SQUASH_X,
            S.SQUASH_Y, S.JUMP_UP, 4096.0, S.RU, S.SPLIT_V,
            S.HOP_V, S.HOP_SIDE]


OBJ = {'berry': 1, 'spike': 2, 'flag': 3, 'goal': 4, 'spring': 5}


def main():
    L = ['@ ============================================================================',
         '@  Data, made by tools/gendata.py: do not edit',
         '@ ============================================================================',
         '        .align 2',
         f'        .equ TILTS, {sim.TILTS}',
         f'        .equ START_MASS, 0x%08X' % struct.unpack('<I', struct.pack('<f', sim.START_MASS))[0],
         f'        .equ GATHER_A, 0x%08X' % struct.unpack('<I', struct.pack('<f', sim.GATHER_A))[0],
         f'        .equ GATHER_STEPS, {sim.GATHER_STEPS}',
         f'        .equ DEMO_MASS, 0x%08X' % struct.unpack('<I', struct.pack('<f', sim.DEMO_MASS))[0],
         f'        .equ MASS_MAX, 0x%08X' % struct.unpack('<I', struct.pack('<f', sim.MASS_MAX))[0],
         '@ Physics constants (copied to the work area at start, see KC)',
         'KCONST:']
    k = constants()
    assert len(k) == 36
    L += floats(k)
    L.append('@ sin and cos of each tilt, -TILTS..TILTS')
    L.append('TILTTAB:')
    L += floats([v for p in sim.tilt_table() for v in p])
    L.append('@ The unit circle at the blob\'s points: cos, sin')
    L.append('UNIT:')
    L += floats([v for k_ in range(sim.N) for v in
                 (math.cos(2 * math.pi * k_ / sim.N), math.sin(2 * math.pi * k_ / sim.N))])
    L.append('@ Hatching of the ground: 8 pixels for y & 3 (ink where x + y & 3 = 0)')
    L.append('HATCH:   .byte 0x88, 0x11, 0x22, 0x44')

    # Sprites
    L.append('@ Sprites: ink (label), rows, anchor x, anchor y; the mask rows')
    L.append('@ follow the ink rows')
    L.append('        .align 2')
    L.append('SPRTAB:')
    for i, (name, rows, ax, ay) in enumerate(art.SPRITES):
        L.append(f'        .word SPR_{name}, {len(rows)}')
        L.append(f'        .hword {ax}, {ay}')
    for i, (name, rows, ax, ay) in enumerate(art.SPRITES):
        L.append(f'        .equ SP_{name}, {i}')
    for name, rows, ax, ay in art.SPRITES:
        ink, mask = sprite_rows(rows)
        L.append(f'SPR_{name}:')
        L += hwords(ink + mask)

    # Levels
    L.append('        .align 2')
    L.append(f'        .equ NLEVELS, {len(levels.LEVELS)}')
    L.append(f'        .equ STAGE, {len(levels.LEVELS)}       @ The title\'s stage, after the levels')
    L.append('@ Levels: samples across (with the extra columns), samples down,')
    L.append('@ blocks across, samples down, width, height, packed ground, objects,')
    L.append('@ start x, start y, berries, objects, name')
    L.append('LEVELTAB:')
    body = []
    sizes, size = [], 0
    for n, make in enumerate(levels.LEVELS + [levels.stage]):
        lv = make()
        q = lv.field()
        gh, gw = q.shape
        nb = sum(1 for o in lv.objs if o[0] == 'berry')
        assert len(lv.objs) <= 256, 'at most 256 objects a level'
        assert lv.w % levels.CELL == 0 and lv.h % levels.CELL == 0
        bw = (gw + 2 + 7) // 8 + 1
        L.append(f'        .hword {bw}, {gh}, {lv.w}, {lv.h}')
        L.append(f'        .word FIELD{n}, OBJS{n}')
        L.append(f'        .hword {lv.start[0]}, {lv.start[1]}, {nb}, {len(lv.objs)}')
        L.append(f'        .word NAME{n}, 0')
        body.append(f'NAME{n}:  .asciz "{lv.name}"')
        body.append('        .align 2')
        body.append(f'OBJS{n}:')
        for kind, x, y in lv.objs:
            body.append(f'        .hword {OBJ[kind]}, {int(x)}, {int(y)}, 0')
        # The field, in blocks of 8 x 4 samples (32 bytes), each kept once
        # however many times it is used (the sky, deep ground): a map of
        # block numbers (bit 15: ice), then the blocks; packed (pack.py).
        # The edge samples are repeated to fill the last blocks, and one
        # more column of blocks: the renderer reads up to 2 samples past
        # the screen.
        bw = (gw + 2 + 7) // 8 + 1
        bh = (gh + 3) // 4
        full = np.pad(q, ((0, bh * 4 - gh), (0, bw * 8 - gw)), mode='edge')
        ids, bmap = {}, np.zeros((bh, bw), np.int32)
        for by in range(bh):
            for bx in range(bw):
                blk = full[by * 4:by * 4 + 4, bx * 8:bx * 8 + 8].astype(np.int8).tobytes()
                bmap[by, bx] = ids.setdefault(blk, len(ids)) | lv.icy(bx * 64, by * 32) << 15
        assert len(ids) <= 512, 'at most 512 different blocks a level'
        data, blocks = pack.encode(bmap, full)
        assert blocks == b''.join(ids)
        size = max(size, 2 * bmap.size + len(blocks))
        sizes.append((lv.name, len(data), bw, bh))
        body.append(f'FIELD{n}:')
        data += bytes(-len(data) % 4)
        words = struct.unpack(f'<{len(data) // 4}I', data)
        for i in range(0, len(words), 8):
            body.append('        .word ' + ', '.join('0x%08X' % w for w in words[i:i + 8]))
    L += body
    L.append(f'        .equ LVSIZE, {size + 7 & ~7}    @ Bytes of the biggest level, unpacked')
    L.append(f'        .equ UP_NPROB, {pack.NPROB}    @ Packed levels: numbers of the questions')
    for k in ('LEFT', 'UP', 'NEW', 'NUM', 'SAMPLE'):
        L.append(f'        .equ UP_P{k}, {getattr(pack, "P_" + k)}')

    L.append('@ Font: 8 x 8, characters 32 to 95, a byte a row (bit 7 = left)')
    L.append('FONT8:')
    f = font_rows()
    for i in range(0, len(f), 16):
        L.append('        .byte ' + ', '.join(f'0x{v:02X}' for v in f[i:i + 16]))
    L += music.compile_all()
    L.append('        .align 2')
    L.append('@ The end of the code: the scratch area is looked for after it')
    L.append('CODE_END:')
    with open(os.path.join(ROOT, 'src', 'data.s'), 'w') as fh:
        fh.write('\n'.join(L) + '\n')
    print('src/data.s written:', ', '.join(f'{n} {b} bytes ({w} x {h} blocks)' for n, b, w, h in sizes))


if __name__ == '__main__':
    main()
