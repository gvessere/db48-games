#!/usr/bin/env python3
# Generate data.s: fonts, piece sprites with halos, title lettering.
import gzip, io
from PIL import PcfFontFile, Image, ImageDraw, ImageFont
from sprites import P

out = []
def words(name, ws, per=8):
    out.append(f'{name}:')
    for i in range(0, len(ws), per):
        out.append('        .word ' + ', '.join(f'0x{w:08X}' for w in ws[i:i+per]))
def bytes_(name, bs, per=16):
    out.append(f'{name}:')
    for i in range(0, len(bs), per):
        out.append('        .byte ' + ', '.join(str(b) for b in bs[i:i+per]))

def pcf(name):
    f = PcfFontFile.PcfFontFile(io.BytesIO(gzip.open('/usr/share/fonts/X11/misc/' + name).read()))
    f.save('/tmp/' + name.split('.')[0])
    return ImageFont.load('/tmp/' + name.split('.')[0] + '.pil')

def font_bytes(fnt):
    bs = []
    for c in range(32, 127):
        im = Image.new('1', (7, 14), 1)
        ImageDraw.Draw(im).text((0, 0), chr(c), font=fnt, fill=0)
        for y in range(14):
            v = 0
            for x in range(7):
                if im.getpixel((x, y)) == 0:
                    v |= 1 << x
            bs.append(v)
    return bs

out.append('@ ============================================================================')
out.append('@  Pictures and font. This file is made by tools/gendata.py: edit that')
out.append('@  script (and tools/sprites.py for the pieces), not this file.')
out.append('@ ============================================================================')
out.append('@  All bitmaps use the same convention: a row of pixels is a number, bit 0')
out.append('@  is the leftmost pixel, a set bit is a pixel to draw. The drawing code')
out.append('@  (draw_mask, draw_char in ui.s) chooses the colour.')
out.append('        .align 2')
out.append('@ Font: X11 misc-fixed 7x14 bold (public domain). 14 bytes per character,')
out.append('@ from space to tilde, bit 0 is the leftmost pixel')
out.append('@ Character c starts at FONT + 14 * (c - 32). Each byte is one row, top')
out.append('@ row first, using its low 7 bits (FW = 7, FMASK = 0x7F). The bytes are')
out.append('@ packed four to a word, lowest byte first, which is how the processor')
out.append('@ reads them back with ldrb.')
fb = font_bytes(pcf('7x14B-ISO8859-1.pcf.gz'))
fb += [0] * (-len(fb) % 4)
words('FONT', [fb[i] | fb[i+1] << 8 | fb[i+2] << 16 | fb[i+3] << 24 for i in range(0, len(fb), 4)])
out.append('        .align 2')

def grid(s):
    rows = s.strip('\n').split('\n')
    assert len(rows) == 24 and all(len(r) == 24 for r in rows)
    return [[c == '#' for c in r] for r in rows]

spr, halo = [], []
for k in 'PNBRQK':
    g = grid(P[k])
    for y in range(24):
        spr.append(sum(1 << x for x in range(24) if g[y][x]))
    for y in range(26):
        w = 0
        for x in range(26):
            on = False
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    yy, xx = y - 1 + dy, x - 1 + dx
                    if 0 <= yy < 24 and 0 <= xx < 24 and g[yy][xx]:
                        on = True
            if on:
                w |= 1 << x
        halo.append(w)
out.append('@ Pieces P N B R Q K: 24 rows of 24 pixels, bit 0 leftmost')
out.append('@ One word per row, 24 rows per piece, so piece type t (1 pawn .. 6 king)')
out.append('@ starts at SPRITES + 96 * (t - 1). These are the solid shapes: draw_piece')
out.append('@ paints them white for White and black for Black.')
words('SPRITES', spr)
out.append('@ Outlines: the pieces grown by one pixel, 26 rows from (-1, -1)')
out.append('@ draw_piece first paints this halo in the opposite colour, one pixel up')
out.append('@ and left of the piece, then the piece on top: so a white piece gets a')
out.append('@ black border and stays visible on the light squares, and a black piece')
out.append('@ a white border on the grey squares. 26 words per piece: HALOS +')
out.append('@ 104 * (t - 1).')
words('HALOS', halo)

# Title lettering
fnt = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf', 46)
text = 'Chess'
bb = fnt.getbbox(text)
w, h = bb[2] - bb[0] + 2, bb[3] - bb[1] + 2
im = Image.new('L', (w, h), 255)
ImageDraw.Draw(im).text((1 - bb[0], 1 - bb[1]), text, font=fnt, fill=0)
im = im.point(lambda v: 0 if v < 128 else 255).convert('1')
wpr = (w + 31) // 32
tw = []
for y in range(h):
    for j in range(wpr):
        v = 0
        for b in range(32):
            x = 32 * j + b
            if x < w and im.getpixel((x, y)) == 0:
                v |= 1 << b
        tw.append(v)
out.append(f'@ Title lettering, {w} x {h} pixels, {wpr} words per row')
out.append('@ The word Chess on the title screen, drawn by draw_mask_wide: each row')
out.append('@ is TITLE_WPR words side by side, 32 pixels per word, left to right.')
out.append(f'        .equ TITLE_W, {w}')
out.append(f'        .equ TITLE_H, {h}')
out.append(f'        .equ TITLE_WPR, {wpr}')
words('TITLE', tw, wpr if wpr <= 8 else 8)
open('data.s', 'w').write('\n'.join(out) + '\n')
print('title', w, h, 'data lines', len(out))
