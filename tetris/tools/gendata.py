#!/usr/bin/env python3
# Data for TETRIS (two views, switchable at run time). Writes src/data.s.
# Usage: python3 gendata.py [path to the DB48x fonts folder]
# The HP48 screen font comes from the DB48x sources (fonts/HP48Screen10x6.TTF).
# Everything on screen is described as rectangles and text in the HP48 font,
# so both views fit in the small heap a Code object runs from.
import os, sys
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = (sys.argv[1] if len(sys.argv) > 1 else
         os.environ.get('DB48X_FONTS', os.path.join(HERE, '../../../db48x/fonts'))) + '/'
small = ImageFont.truetype(FONTS + 'HP48Screen10x6.TTF', 10)

def glyph(ch):
    g = Image.new('1', (12, 12), 0)
    d = ImageDraw.Draw(g)
    d.fontmode = '1'
    d.text((0, 0), ch, font=small, fill=1)
    return [sum(1 << i for i in range(5) if g.getpixel((i, j))) for j in range(9)]

# Glyph order must match char_index in the code:
# ' ' '+' '-' '.' '0'-'9' 'A'-'Z' '^' (mirrored R)
chars = " +-." + "0123456789" + "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
font = []
for c in chars:
    font += [0] * 9 if c == ' ' else [0] * 7 + [6, 6] if c == '.' else glyph(c)
R = glyph('R')
font += [int(f"{r:05b}"[::-1], 2) for r in R]           # Mirrored R (40)
font += glyph('&')                                         # & (41)
font += [0, 31, 1, 2, 4, 2, 1, 31, 0]                      # Sigma, as $ (42)
font += [0, 0, 31, 31, 14, 14, 4, 0, 0]                    # Down arrow, as ! (43)
FONT_DIGIT0 = 4                                            # Index of '0'

# 8x8 fill patterns per piece (I O T S Z J L), bit x&7 of row y&7 = black
def tile(fn):
    return [sum(1 << x for x in range(8) if fn(x, y)) for y in range(8)]
tiles = [
    tile(lambda x, y: (x + y) % 4 == 0 or (x + y) % 4 == 1),
    tile(lambda x, y: (x % 2 == 0) and (y % 2 == 0) or (x % 4 == y % 4 == 1)),
    tile(lambda x, y: (x + y) % 2 == 0),
    tile(lambda x, y: (x - y) % 4 == 0 or (x - y) % 4 == 1),
    tile(lambda x, y: y % 3 == 0 or (x + y) % 2 == 0 and y % 3 == 1),
    tile(lambda x, y: x % 3 == 0 or y % 3 == 0),
    tile(lambda x, y: not ((x % 4 == 2) and (y % 4 == 2)) and (x + y) % 2 == 0 or (x % 4 == 0 and y % 4 == 0)),
]

# Classic rotation: each piece turns around a fixed center cell.
# I, S and Z have two positions, O one, T, J and L four. Offsets are
# 10 * row + column inside the 4x4 box.
I_ = [[10, 11, 12, 13], [2, 12, 22, 32]]
S_ = [[11, 12, 20, 21], [1, 11, 12, 22]]
Z_ = [[10, 11, 21, 22], [2, 11, 12, 21]]
shapes = [
    I_ + I_,
    [[1, 2, 11, 12]] * 4,
    [[1, 10, 11, 12], [1, 11, 12, 21], [10, 11, 12, 21], [1, 10, 11, 21]],
    S_ + S_,
    Z_ + Z_,
    [[0, 10, 11, 12], [1, 2, 11, 21], [10, 11, 12, 22], [1, 11, 20, 21]],
    [[2, 10, 11, 12], [1, 11, 21, 22], [10, 11, 12, 20], [0, 1, 11, 21]],
]
masks = [sum(1 << (4 * (o // 10) + o % 10) for o in rot) for s in shapes for rot in s]

# Fall speed in 1/4096 of a 1/16 cell per millisecond
cps = [1.0, 1.25, 1.55, 1.9, 2.35, 2.9, 3.6, 4.5, 5.6, 7.0,
       8.5, 10.5, 13, 16, 20, 25, 31, 40, 50, 60]
speeds = [round(c * 16 * 4.096) for c in cps]



# ---------------------------------------------------------------------------
#  Views. Primitive kinds: 0 white fill, 1 black fill, 2 box (2-pixel black
#  frame, white inside), 3 piece picture (w = piece, h = rotation | type<<8)
# ---------------------------------------------------------------------------
def box(x, y, w, h): return (x, y, w, h, 2)
def black(x, y, w, h): return (x, y, w, h, 1)

normal = dict(
    rot=0, cell=11, cx0=73, y0=10, clip=4, bgl0=4, bgl1=230, bgb0=27, bgnb=14,
    ovx=76, ovy=60, ovw=104,
    lv=(23, 30), ln=(17, 88), sc=(205, 100), be=(205, 152),
    nx=(200, 22, 80, 50), nxc=(240, 47),
    keys=('K_4', 'K_6', 'K_8', 'K_UP', 'K_5', 'K_2', 'K_DOWN'),
    prims=[box(0, 0, 400, 240),
           box(6, 6, 56, 52), box(6, 62, 56, 52), box(6, 118, 56, 116),
           black(66, 4, 2, 232), black(70, 4, 2, 228), black(184, 4, 2, 228),
           black(188, 4, 2, 232), black(70, 230, 116, 2), black(66, 234, 124, 2),
           box(194, 6, 92, 70), box(194, 80, 92, 48), box(194, 132, 92, 48),
           box(290, 6, 104, 174), box(194, 184, 200, 50),
           (300, 22, 2, 0 | 2 << 8, 3),       # T piece on the credits panel
           (345, 14, 6, 1 | 6 << 8, 3),       # L piece
           (309, 146, 3, 0 | 3 << 8, 3)],     # S piece
    texts=[(34, 11, 1, "LEVEL"), (34, 67, 1, "LINES"),
           (34, 124, 1, "4 6"), (34, 134, 1, "MOVE"),
           (34, 146, 1, "8 5"), (34, 156, 1, "TURN"),
           (34, 168, 1, "2"), (34, 178, 1, "SOFT"),
           (34, 190, 1, "ENTER"), (34, 200, 1, "DROP"),
           (34, 212, 1, ". VIEW"), (34, 222, 1, "EXIT"),
           (240, 10, 1, "NEXT"), (240, 85, 1, "SCORE"), (240, 137, 1, "BEST"),
           (342, 70, 1, "PROVIDED TO"), (342, 82, 1, "YOU BY"),
           (342, 100, 1, "GERY VESSERE"), (342, 112, 1, "& CLAUDE CODE"),
           (294, 191, 4, "TET^IS")],
)

rotated = dict(
    rot=1, cell=16, cx0=40, y0=72, clip=72, bgl0=40, bgl1=200, bgb0=9, bgnb=40,
    ovx=50, ovy=170, ovw=140,
    lv=(190, 17), ln=(184, 47), sc=(88, 17), be=(88, 47),
    nx=(8, 18, 68, 47), nxc=(42, 42),
    keys=('K_7', 'K_1', 'K_4', 'K_4', 'K_NONE', 'K_DOWN', 'K_DOWN'),
    prims=[box(0, 0, 240, 400),
           box(4, 4, 76, 65), box(82, 4, 82, 65), box(166, 4, 70, 65),
           black(34, 70, 2, 328), black(38, 70, 2, 324), black(200, 70, 2, 324),
           black(204, 70, 2, 328), black(38, 392, 164, 2), black(34, 396, 172, 2),
           box(4, 72, 29, 324), box(210, 72, 26, 324)],
    texts=[(42, 7, 1, "NEXT"), (123, 7, 1, "SCORE"), (123, 37, 1, "BEST"),
           (201, 7, 1, "LEVEL"), (201, 37, 1, "LINES"),
           (18, 80, 1, "7 1"), (18, 90, 1, "MOVE"), (18, 106, 1, "4"), (18, 116, 1, "TURN"),
           (18, 132, 1, "!"), (18, 142, 1, "SOFT"), (18, 158, 1, "ENT"), (18, 168, 1, "DROP"),
           (18, 179, 1, "."), (18, 194, 1, "VIEW"), (18, 210, 1, "EXIT"), (18, 220, 1, "QUIT")] +
          [(223, 100 + 44 * i, 3, ch) for i, ch in enumerate("TET^IS")],
)

def check_text(t):
    for _, _, _, s in t:
        for ch in s:
            assert ch in chars or ch in '^&$!', ch

out = ["@ ---- Data generated by gen3.py ----", " .align 2"]

def words(label, data):
    data = bytes(data) + bytes((-len(data)) % 4)
    out.append(f"{label}:")
    w = [int.from_bytes(data[i:i + 4], 'little') for i in range(0, len(data), 4)]
    for i in range(0, len(w), 8):
        out.append(" .word " + ",".join(f"0x{x:X}" for x in w[i:i + 8]))

hw = lambda vals: b"".join((v & 0xFFFF).to_bytes(2, 'little') for v in vals)
words("SPEEDS", hw(speeds))
words("MASKS", hw(masks))
words("TILES", bytes(v for t in tiles for v in t))
words("FONT", bytes(font))

for tag, v in (("N", normal), ("R", rotated)):
    check_text(v["texts"])
    out.append(f"VIEW_{tag}:")
    vals = [v["rot"], v["cell"], v["cx0"], v["y0"], v["clip"], v["bgl0"], v["bgl1"],
            v["bgb0"], v["bgnb"], v["ovx"], v["ovy"], v["ovw"], *v["lv"], *v["ln"],
            *v["sc"], *v["be"], *v["nx"], *v["nxc"]]
    out.append(" .hword " + ",".join(str(x) for x in vals))
    out.append(" .hword " + ",".join(v["keys"]))
    out.append(f" .hword PRIMS_{tag}, TEXTS_{tag}, 0")
for tag, v in (("N", normal), ("R", rotated)):
    p = [x for pr in v["prims"] for x in pr] + [0, 0, 0, 0, 255]
    words(f"PRIMS_{tag}", hw(p))
    data = bytearray()
    for x, y, sc, s in v["texts"]:
        data += hw([x, y]) + bytes([sc, len(s)]) + s.encode()
        if len(data) % 2:
            data += b'\0'
    data += hw([0xFFFF])
    words(f"TEXTS_{tag}", data)

ovs = {"OV_START": ["TETRIS", "PROVIDED TO YOU", "BY GERY VESSERE", "& CLAUDE CODE", "",
                    "+ - LEVEL", ". VIEW", "ENTER START"],
       "OV_OVER": ["GAME OVER", "", "ENTER AGAIN", "EXIT QUIT"],
       "OV_PAUSE": ["PAUSED", "", "ANY KEY"]}
for name, lines in ovs.items():
    data = bytearray([len(lines)])
    for s in lines:
        for ch in s:
            assert ch in chars or ch in '^&$!', ch
        data += bytes([len(s)]) + s.encode()
    words(name, data)
out.append(" .align 2")
open(os.path.join(HERE, "../src/data.s"), "w").write("\n".join(out) + "\n")
print("font glyphs", len(font) // 9, "view table halfwords", len(vals) + 7 + 3)
