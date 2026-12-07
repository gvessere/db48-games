#!/usr/bin/env python3
# Data for TETRIS (two views, switchable at run time). Writes src/data.s.
# Usage: python3 gendata.py [path to the DB48x fonts folder]
# The HP48 screen font comes from the DB48x sources (fonts/HP48Screen10x6.TTF).
# Everything on screen is described as rectangles and text in the HP48 font.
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
font += glyph('>')                                         # > (44)
font += glyph('<')                                         # < (45)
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

# Rotation systems. States are numbered 0 (spawn), 1 (after turning right),
# 2, 3. Offsets are 10 * row + column inside the 4x4 box, rows going down.
# SRS: the Tetris Guideline Super Rotation System.
srs = [
    [[10, 11, 12, 13], [2, 12, 22, 32], [20, 21, 22, 23], [1, 11, 21, 31]],    # I
    [[1, 2, 11, 12]] * 4,                                                       # O
    [[1, 10, 11, 12], [1, 11, 12, 21], [10, 11, 12, 21], [1, 10, 11, 21]],     # T
    [[1, 2, 10, 11], [1, 11, 12, 22], [11, 12, 20, 21], [0, 10, 11, 21]],      # S
    [[0, 1, 11, 12], [2, 11, 12, 21], [10, 11, 21, 22], [1, 10, 11, 20]],      # Z
    [[0, 10, 11, 12], [1, 2, 11, 21], [10, 11, 12, 22], [1, 11, 20, 21]],      # J
    [[2, 10, 11, 12], [1, 11, 21, 22], [10, 11, 12, 20], [0, 1, 11, 21]],      # L
]
# Classic: Nintendo (NES) right-handed rotation. Pieces sit in rows 1-2 of
# the box (I in row 2); I, S and Z have two positions, O one.
nrs = [
    [[20, 21, 22, 23], [2, 12, 22, 32]] * 2,
    [[11, 12, 21, 22]] * 4,
    [[10, 11, 12, 21], [1, 10, 11, 21], [1, 10, 11, 12], [1, 11, 12, 21]],
    [[11, 12, 20, 21], [1, 11, 12, 22]] * 2,
    [[10, 11, 21, 22], [2, 11, 12, 21]] * 2,
    [[10, 11, 12, 22], [1, 11, 20, 21], [0, 10, 11, 12], [1, 2, 11, 21]],
    [[10, 11, 12, 20], [0, 1, 11, 21], [2, 10, 11, 12], [1, 11, 21, 22]],
]
shapes = srs
masks = [sum(1 << (4 * (o // 10) + o % 10) for o in rot)
         for system in (srs, nrs) for s in system for rot in s]

# SRS wall kicks, (x, y) with y up as in the Guideline tables. Index:
# (class * 4 + from) * 2 + (0 turning right, 1 turning left); class 1 is I.
jlstz = {(0, 1): [(0, 0), (-1, 0), (-1, 1), (0, -2), (-1, -2)],
         (1, 0): [(0, 0), (1, 0), (1, -1), (0, 2), (1, 2)],
         (1, 2): [(0, 0), (1, 0), (1, -1), (0, 2), (1, 2)],
         (2, 1): [(0, 0), (-1, 0), (-1, 1), (0, -2), (-1, -2)],
         (2, 3): [(0, 0), (1, 0), (1, 1), (0, -2), (1, -2)],
         (3, 2): [(0, 0), (-1, 0), (-1, -1), (0, 2), (-1, 2)],
         (3, 0): [(0, 0), (-1, 0), (-1, -1), (0, 2), (-1, 2)],
         (0, 3): [(0, 0), (1, 0), (1, 1), (0, -2), (1, -2)]}
ikick = {(0, 1): [(0, 0), (-2, 0), (1, 0), (-2, -1), (1, 2)],
         (1, 0): [(0, 0), (2, 0), (-1, 0), (2, 1), (-1, -2)],
         (1, 2): [(0, 0), (-1, 0), (2, 0), (-1, 2), (2, -1)],
         (2, 1): [(0, 0), (1, 0), (-2, 0), (1, -2), (-2, 1)],
         (2, 3): [(0, 0), (2, 0), (-1, 0), (2, 1), (-1, -2)],
         (3, 2): [(0, 0), (-2, 0), (1, 0), (-2, -1), (1, 2)],
         (3, 0): [(0, 0), (1, 0), (-2, 0), (1, -2), (-2, 1)],
         (0, 3): [(0, 0), (-1, 0), (2, 0), (-1, 2), (2, -1)]}
kicks = []
for table in (jlstz, ikick):
    for frm in range(4):
        for to in ((frm + 1) % 4, (frm + 3) % 4):
            for x, y in table[(frm, to)]:
                kicks += [x & 255, -y & 255]          # Rows go down on screen
# 180 degree kicks from SRS+ (TETR.IO), by starting state
k180 = {0: [(0, 0), (0, 1), (1, 1), (-1, 1), (1, 0), (-1, 0)],
        1: [(0, 0), (1, 0), (1, 2), (1, 1), (0, 2), (0, 1)],
        2: [(0, 0), (0, -1), (-1, -1), (1, -1), (-1, 0), (1, 0)],
        3: [(0, 0), (-1, 0), (-1, 2), (-1, 1), (0, 2), (0, 1)]}
kick180 = [b for frm in range(4) for x, y in k180[frm] for b in (x & 255, -y & 255)]

# Default keys: left, right, rotate right, rotate left, rotate 180, soft
# drop, hard drop; two keys each (0 = none). Upright view, then turned.
KC = dict(SIGMA=1, ENTER=13, BSP=17, UP=18, K7=19, K8=20, K9=21, DOWN=23, K4=24,
          K5=25, K6=26, K1=29, K2=30, K3=31, K0=34)
defkeys = [KC['K4'], 0, KC['K6'], 0, KC['K8'], KC['UP'], KC['K7'], KC['K5'],
           KC['K9'], 0, KC['K2'], KC['DOWN'], KC['ENTER'], KC['K0'],
           KC['K7'], 0, KC['K1'], 0, KC['K4'], 0, KC['K5'], 0,
           KC['K2'], 0, KC['DOWN'], 0, KC['ENTER'], KC['K0']]

# Key names by DMCP key code, 4 characters each
keynames = ["", "$+", "INV", "SQRT", "LOG", "LN", "XEQ", "STO", "RCL", "RDN",
            "SIN", "COS", "TAN", "ENT", "SWAP", "CHS", "EEX", "BSP", "UP", "7",
            "8", "9", "DIV", "DOWN", "4", "5", "6", "MUL", "SHFT", "1", "2", "3",
            "SUB", "EXIT", "0", ".", "RS", "ADD", "F1", "F2", "F3", "F4", "F5",
            "F6", "", "", "", ""]
assert len(keynames) == 48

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
    help=(34, 124, 1, 12),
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
    help=(18, 80, 2, 23),
    prims=[box(0, 0, 240, 400),
           box(4, 4, 76, 65), box(82, 4, 82, 65), box(166, 4, 70, 65),
           black(34, 70, 2, 328), black(38, 70, 2, 324), black(200, 70, 2, 324),
           black(204, 70, 2, 328), black(38, 392, 164, 2), black(34, 396, 172, 2),
           box(4, 72, 29, 324), box(210, 72, 26, 324)],
    texts=[(42, 7, 1, "NEXT"), (123, 7, 1, "SCORE"), (123, 37, 1, "BEST"),
           (201, 7, 1, "LEVEL"), (201, 37, 1, "LINES"),
          ] +
          [(223, 100 + 44 * i, 3, ch) for i, ch in enumerate("TET^IS")],
)

def check_text(t):
    for _, _, _, s in t:
        for ch in s:
            assert ch in chars or ch in '^&$!<>', ch

out = ["@ ---- Data generated by tools/gendata.py ----", " .align 2"]

def words(label, data):
    data = bytes(data) + bytes((-len(data)) % 4)
    out.append(f"{label}:")
    w = [int.from_bytes(data[i:i + 4], 'little') for i in range(0, len(data), 4)]
    for i in range(0, len(w), 8):
        out.append(" .word " + ",".join(f"0x{x:X}" for x in w[i:i + 8]))

hw = lambda vals: b"".join((v & 0xFFFF).to_bytes(2, 'little') for v in vals)
words("SPEEDS", hw(speeds))
words("MASKS", hw(masks))
words("KICKS", bytes(kicks))
words("KICK180", bytes(kick180))
words("DEFKEYS", bytes(defkeys))
words("KEYNAMES", b"".join(n.ljust(4).encode() for n in keynames))
words("TILES", bytes(v for t in tiles for v in t))

# Intro music: Korobeiniki, the Russian folk song (1861) used as the
# Tetris theme, part A twice then part B. Each note is two halfwords:
# frequency in Hz (0 for a rest), then length in ms; a length of 0 ends.
HZ = dict(R=0, Gs4=415, A4=440, B4=494, C5=523, D5=587, E5=659, F5=698,
          G5=784, Gs5=831, A5=880)
EIGHTH = 190                                    # ms
part_a = ("E5 2 B4 1 C5 1 D5 2 C5 1 B4 1  A4 2 A4 1 C5 1 E5 2 D5 1 C5 1 "
          "B4 3 C5 1 D5 2 E5 2  C5 2 A4 2 A4 2 R 2 "
          "R 1 D5 2 F5 1 A5 2 G5 1 F5 1  E5 3 C5 1 E5 2 D5 1 C5 1 "
          "B4 2 B4 1 C5 1 D5 2 E5 2  C5 2 A4 2 A4 2 R 2 ")
part_b = ("E5 4 C5 4 D5 4 B4 4 C5 4 A4 4 Gs4 4 B4 4 "
          "E5 4 C5 4 D5 4 B4 4 C5 2 E5 2 A5 4 Gs5 6 R 2 ")
tune = (part_a * 2 + part_b).split()
music = [(HZ[n], int(d) * EIGHTH) for n, d in zip(tune[0::2], tune[1::2])]
words("MUSIC", hw([v for note in music for v in note] + [0, 0]))
words("FONT", bytes(font))

for tag, v in (("N", normal), ("R", rotated)):
    check_text(v["texts"])
    out.append(f"VIEW_{tag}:")
    vals = [v["rot"], v["cell"], v["cx0"], v["y0"], v["clip"], v["bgl0"], v["bgl1"],
            v["bgb0"], v["bgnb"], v["ovx"], v["ovy"], v["ovw"], *v["lv"], *v["ln"],
            *v["sc"], *v["be"], *v["nx"], *v["nxc"]]
    out.append(" .hword " + ",".join(str(x) for x in vals))
    out.append(" .hword " + ",".join(v["keys"]))
    out.append(f" .hword PRIMS_{tag}, TEXTS_{tag}, " + ",".join(str(x) for x in v["help"]) + ", 0")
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
                    "+ - LEVEL", ". VIEW", "F1 SETUP", "ENTER START"],
       "OV_OVER": ["GAME OVER", "", "ENTER AGAIN", "EXIT QUIT"],
       "OV_PAUSE": ["PAUSED", "", "ANY KEY"]}
for name, lines in ovs.items():
    data = bytearray([len(lines)])
    for s in lines:
        for ch in s:
            assert ch in chars or ch in '^&$!<>', ch
        data += bytes([len(s)]) + s.encode()
    words(name, data)
def records(label, strings):
    data = bytearray()
    for s_ in strings:
        for ch in s_:
            assert ch in chars or ch in '^&$!<>', ch
        data += bytes([len(s_)]) + s_.encode()
    words(label, data)
records("SET_LABELS", ["LEFT", "RIGHT", "ROTATE R", "ROTATE L", "ROTATE 180",
                       "SOFT DROP", "HARD DROP", "ROTATION", "IRS", "MUSIC"])
records("SET_TEXT", ["UPRIGHT VIEW KEYS", "TURNED VIEW KEYS", "SRS", "CLASSIC", "ON", "OFF",
                     "UP DOWN  SELECT", "ENTER  CHANGE", "BSP  CLEAR", ". OTHER VIEW",
                     "EXIT  DONE", "PRESS A KEY", "EXIT  CANCEL", "PRESS A 2ND KEY",
                     "BSP  NONE   EXIT  KEEP"])
records("HELP_LABELS", ["<", ">", "ROT", "ROTL", "180", "SOFT", "DROP", "VIEW", "END"])
out.append(" .align 2")
open(os.path.join(HERE, "../src/data.s"), "w").write("\n".join(out) + "\n")
print("font glyphs", len(font) // 9, "view table halfwords", len(vals) + 7 + 3)
