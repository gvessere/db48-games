#!/usr/bin/env python3
"""Make src/data.s (pictures, font, levels) from art.py and levels.py.

Usage: tools/gendata.py [--preview DIR]   (preview writes PNGs to look at)
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import art          # noqa: E402
import levels       # noqa: E402
import music        # noqa: E402

ROOT = os.path.dirname(HERE)


def bits16(row):
    """Row string -> 16-bit number, bit 15 = leftmost pixel."""
    row = row.ljust(16)[:16]
    v = 0
    for x, ch in enumerate(row):
        if ch == '#':
            v |= 1 << (15 - x)
    return v


def sprite_rows(rows):
    """Ink and mask rows of a sprite. Mask = ink, white pixels, and a halo
    one pixel around the ink."""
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
    out = []
    for i in range(0, len(vals), per):
        out.append('        .hword ' + ', '.join(f'0x{v:04X}' for v in vals[i:i + per]))
    return out


def font_rows():
    out = []
    for c in range(32, 96):
        ch = chr(c)
        g = art.FONT.get(ch, art.FONT['?'] if ch not in art.FONT else None)
        if ch not in art.FONT:
            g = ["........"] * 8
        for r in g:
            assert len(r) == 8, (ch, r)
            out.append(sum(1 << (7 - x) for x, p in enumerate(r) if p == '#'))
    return out


def level_bytes(L):
    flat = [L.m[r][c] for r in range(levels.ROWS) for c in range(L.w)]
    if len(flat) % 2:
        flat.append(0)
    return [flat[i] | (flat[i + 1] << 4) for i in range(0, len(flat), 2)]


def main():
    L = []
    L.append('@ ' + '=' * 76)
    L.append('@  Pictures, font and levels. Made by tools/gendata.py from art.py and')
    L.append('@  levels.py: edit those, not this file.')
    L.append('@ ' + '=' * 76)
    L.append('@  Bitmap rows are halfwords, bit 15 = leftmost pixel, set = black.')
    L.append('        .align 2')
    # Tiles
    L.append('@ Tiles: 16 rows each, tile t at TILEGFX + 32 * t')
    L.append('TILEGFX:')
    for i, t in enumerate(art.TILES):
        assert len(t) == 16, i
        L += hwords([bits16(r) for r in t])
    L.append('@ 1 for the tiles that are solid')
    L.append('SOLIDT:')
    L.append('        .byte ' + ', '.join(str(s) for s in art.SOLID))
    L.append('        .align 2')
    L.append('@ A mask that covers a whole tile (a bumped block drawn as a sprite)')
    L.append('FULLMASK:')
    L += hwords([0xFFFF] * 16)
    # Sprites
    L.append('@ Sprites: SPRTAB has, for each sprite, its label and height. The')
    L.append('@ sprite is its ink rows, then as many mask rows.')
    for i, (name, rows) in enumerate(art.SPRITES):
        L.append(f'        .equ SPR_{name}, {i}')
    L.append('SPRTAB:')
    for name, rows in art.SPRITES:
        L.append(f'        .word S_{name}, {len(rows)}')
    for name, rows in art.SPRITES:
        ink, mask = sprite_rows(rows)
        L.append(f'S_{name}:')
        L += hwords(ink + mask)
    # Physics boxes
    L.append('@ Bodies: left, right, top of the collision box (pixels from the')
    L.append('@ sprite corner) and sprite height. KIND_ numbers index this table.')
    L.append('KINDS:')
    kinds = [('HERO_S', 3, 12, 2, 16), ('HERO_B', 3, 12, 4, 32),
             ('CRAWL', 1, 14, 4, 16), ('SNAIL', 1, 14, 6, 24),
             ('SHELL', 1, 14, 4, 16), ('ITEM', 1, 14, 2, 16)]
    for name, a, b, c, d in kinds:
        L.append(f'        .byte {a}, {b}, {c}, {d}')
    for i, k in enumerate(kinds):
        L.append(f'        .equ KIND_{k[0]}, {i}')
    # Font
    L.append('@ Font 8x8, characters 32 (space) to 95, 8 bytes each, bit 7 leftmost')
    L.append('FONT8:')
    f = font_rows()
    for i in range(0, len(f), 16):
        L.append('        .byte ' + ', '.join(f'0x{v:02X}' for v in f[i:i + 16]))
    # Levels
    L.append(f'        .equ NLEVELS, {len(levels.LEVELS)}')
    L.append('@ Levels: width, start column, checkpoint column, pole column, fort')
    L.append('@ door column, time (halfwords), then the map and the objects. 20 bytes.')
    L.append('        .align 2')
    L.append('LEVELTAB:')
    for i, lv in enumerate(levels.LEVELS):
        L.append(f'        .hword {lv.w}, {lv.start}, {lv.ckpt}, {lv.pole}, '
                 f'{lv.castle}, {lv.time}')
        L.append(f'        .word MAP{i}, OBJ{i}')
    L.append('@ Level names for the screens')
    L.append('LEVELNAMES:')
    for lv in levels.LEVELS:
        L.append(f'        .ascii "{lv.name}"')
    L.append('@ Maps: 14 rows of W tiles, two tiles a byte (low nibble first)')
    for i, lv in enumerate(levels.LEVELS):
        assert lv.w <= 224
        b = level_bytes(lv)
        L.append(f'MAP{i}:')
        for j in range(0, len(b), 24):
            L.append('        .byte ' + ', '.join(str(v) for v in b[j:j + 24]))
    L.append('@ Objects: column, row, kind (1 crawler, 2 snail), 0. Ends with 255.')
    for i, lv in enumerate(levels.LEVELS):
        L.append(f'OBJ{i}:')
        for c, r, k in lv.objs:
            L.append(f'        .byte {c}, {r}, {k}, 0')
        L.append('        .byte 255, 0, 0, 0')
    L.append('        .align 2')
    L += music.compile_all()
    out = os.path.join(ROOT, 'src', 'data.s')
    with open(out, 'w') as fh:
        fh.write('\n'.join(L) + '\n')
    print('wrote', out)

    if len(sys.argv) > 2 and sys.argv[1] == '--preview':
        preview(sys.argv[2])


def preview(d):
    from PIL import Image
    os.makedirs(d, exist_ok=True)
    S = 4
    im = Image.new('L', (20 * 18 * S, 36 * S * 2), 180)
    px = im.load()
    for i, (name, rows) in enumerate(art.SPRITES):
        ink, mask = sprite_rows(rows)
        ox = (i % 20) * 18
        for y in range(len(rows)):
            for x in range(16):
                b = 1 << (15 - x)
                v = 0 if ink[y] & b else (255 if mask[y] & b else 180)
                for a in range(S):
                    for c in range(S):
                        px[(ox + x) * S + a, y * S + c] = v
    for i, t in enumerate(art.TILES):
        ox = i * 18
        for y in range(16):
            v = bits16(t[y])
            for x in range(16):
                c = 0 if v & (1 << (15 - x)) else 255
                for a in range(S):
                    for b in range(S):
                        px[(ox + x) * S + a, (40 + y) * S + b] = c
    im.save(os.path.join(d, 'sprites.png'))
    for n, lv in enumerate(levels.LEVELS):
        im = Image.new('L', (lv.w * 16, 14 * 16), 255)
        px = im.load()
        for r in range(14):
            for c in range(lv.w):
                t = art.TILES[lv.m[r][c]]
                for y in range(16):
                    v = bits16(t[y])
                    for x in range(16):
                        if v & (1 << (15 - x)):
                            px[c * 16 + x, r * 16 + y] = 0
        for c, r, k in lv.objs:
            spr = dict(art.SPRITES)['CRAWL' if k == 1 else 'SNAIL1']
            ink, mask = sprite_rows(spr)
            y0 = r * 16 + 16 - len(spr)
            for y in range(len(spr)):
                for x in range(16):
                    b = 1 << (15 - x)
                    if ink[y] & b:
                        px[c * 16 + x, y0 + y] = 0
                    elif mask[y] & b:
                        px[c * 16 + x, y0 + y] = 255
        im.save(os.path.join(d, f'level{n + 1}.png'))


if __name__ == '__main__':
    main()
