"""The levels of Mochi, drawn with smooth shapes.

A level is a picture of solid ground made of shapes: hills (solid below a
smooth line), roofs (solid above one), discs and rounded boxes, and holes
cut out of all that. tools/gendata.py turns it into a signed distance
field: the distance to the nearest edge of the ground, sampled every
CELL pixels, negative inside. The game draws the ground from it (bilinear
between samples, so edges stay smooth) and the blob collides with it.

Coordinates are pixels, y down. Objects:
  berry      makes Mochi a little bigger (and counts)
  spike      a spiny urchin: hurts (Mochi shrinks, or starts again
             from the last flag when as small as it gets)
  flag       checkpoint
  goal       the flower at the end of the level
"""
import numpy as np
from scipy import ndimage

CELL = 8            # Pixels between two samples of the distance field
QUANT = 4           # Samples are in 1/QUANT pixel
FAR = 12            # Distances are kept up to this (pixels): only the
                    # band near an edge matters
WALL = 48           # Thickness of the walls at the sides


def smooth_line(pts, xs):
    """y of a smooth line through (x, y) points at xs (cosine easing
    between points, so slopes are flat at each point)."""
    pts = sorted(pts)
    px = np.array([p[0] for p in pts], float)
    py = np.array([p[1] for p in pts], float)
    xs = np.clip(xs, px[0], px[-1])
    i = np.clip(np.searchsorted(px, xs, side='right') - 1, 0, len(px) - 2)
    t = (xs - px[i]) / (px[i + 1] - px[i])
    t = (1 - np.cos(np.pi * t)) / 2
    return py[i] + (py[i + 1] - py[i]) * t


class Level:
    WALL_X = 56
    def __init__(self, name, w, h, start):
        self.name, self.w, self.h, self.start = name, w, h, start
        self.solid = np.zeros((h, w), bool)
        self.yy, self.xx = np.mgrid[0:h, 0:w].astype(float) + 0.5
        self.objs = []

    # solid shapes ----------------------------------------------------------
    def hills(self, pts, x0=0, x1=None):
        x1 = self.w if x1 is None else x1
        ys = smooth_line(pts, self.xx[0])
        m = (self.yy >= ys[None, :]) & (self.xx >= x0) & (self.xx < x1)
        self.solid |= m

    def roof(self, pts, x0=0, x1=None):
        x1 = self.w if x1 is None else x1
        ys = smooth_line(pts, self.xx[0])
        m = (self.yy <= ys[None, :]) & (self.xx >= x0) & (self.xx < x1)
        self.solid |= m

    def _disc(self, cx, cy, r):
        return (self.xx - cx) ** 2 + (self.yy - cy) ** 2 <= r * r

    def _rbox(self, x0, y0, x1, y1, r):
        dx = np.maximum(np.maximum(x0 + r - self.xx, self.xx - (x1 - r)), 0)
        dy = np.maximum(np.maximum(y0 + r - self.yy, self.yy - (y1 - r)), 0)
        return ((dx * dx + dy * dy) <= r * r) & (self.xx >= x0) & \
            (self.xx <= x1) & (self.yy >= y0) & (self.yy <= y1)

    def disc(self, cx, cy, r):
        self.solid |= self._disc(cx, cy, r)

    def rbox(self, x0, y0, x1, y1, r=8):
        self.solid |= self._rbox(x0, y0, x1, y1, r)

    def hole_disc(self, cx, cy, r):
        self.solid &= ~self._disc(cx, cy, r)

    def hole_box(self, x0, y0, x1, y1, r=8):
        self.solid &= ~self._rbox(x0, y0, x1, y1, r)

    def ramp(self, x, x0, y0, x1, y1):
        """Dig from x to x1, down to y0 up to x0, then up to y1 at x1"""
        ys = np.interp(self.xx[0], [x0, x1], [y0, y1])
        self.solid &= ~((self.xx >= x) & (self.xx < x1) & (self.yy > y1 - 40) &
                        (self.yy < ys[None, :]))

    # objects ---------------------------------------------------------------
    def berry(self, x, y):
        self.objs.append(('berry', x, y))

    def berries(self, pts):
        for x, y in pts:
            self.berry(x, y)

    def arc(self, x0, x1, n, lift=0, y=None, above=16, below=0):
        """n berries from x0 to x1, raised in the middle by lift: at
        height y, or (y None) above the ground under each one"""
        for k in range(n):
            t = k / max(1, n - 1)
            x = round(x0 + (x1 - x0) * t)
            base = self.on_ground(x, above, below) if y is None else y
            self.berry(x, round(base - lift * np.sin(np.pi * t)))

    def on_ground(self, x, above=14, below=0):
        """y just above the ground at x: going down from y = below, the
        first solid pixel after an empty one (so under a roof)"""
        col = self.solid[below:, int(x)]
        empty = np.nonzero(~col)[0]
        ys = np.nonzero(col[empty[0]:])[0]
        return int(ys[0]) + empty[0] + below - above

    def spike(self, x, below=0):
        self.objs.append(('spike', x, self.on_ground(x, 13, below)))

    def flag(self, x, below=0):
        self.objs.append(('flag', x, self.on_ground(x, 0, below)))

    def goal(self, x):
        self.objs.append(('goal', x, self.on_ground(x, 0)))

    def steep(self, limit=24):
        """Uphill stretches (going right) of the ground under the sky
        steeper than limit degrees: (x, degrees), to look at"""
        out = []
        for x in range(self.WALL_X, self.w - self.WALL_X - 16, 8):
            y0, y1 = self.on_ground(x, 0), self.on_ground(x + 16, 0)
            a = np.degrees(np.arctan2(y0 - y1, 16))
            if a > limit:
                out.append((x, int(a)))
        return out

    # result ----------------------------------------------------------------
    def finish(self):
        s = self.solid
        s[:, :WALL] = True                  # Walls at the sides
        s[:, self.w - WALL:] = True
        s[self.h - 16:, :] = True           # and a floor
        return self

    def field(self):
        """Signed distance in pixels at the grid points (x = CELL * i,
        y = CELL * j), negative inside the ground, then quantised to
        int8 in 1/QUANT pixel. The grid has one more point than cells
        each way."""
        s = self.solid
        out = ndimage.distance_transform_edt(~s)
        inn = ndimage.distance_transform_edt(s)
        d = np.where(s, -(inn - 0.5), out - 0.5)
        gw, gh = self.w // CELL + 1, self.h // CELL + 1
        ys = np.minimum(np.arange(gh) * CELL, self.h - 1)
        xs = np.minimum(np.arange(gw) * CELL, self.w - 1)
        # The value at a grid point is that of the pixel corner: average
        # the four pixels around it
        g = np.zeros((gh, gw))
        for dy in (-1, 0):
            for dx in (-1, 0):
                g += d[np.clip(ys + dy, 0, self.h - 1)][:, np.clip(xs + dx, 0, self.w - 1)]
        g /= 4
        q = np.clip(np.round(g * QUANT), -FAR * QUANT, FAR * QUANT).astype(np.int8)
        return q


def meadow():
    """Gentle hills to learn tilting, berries to jump for, a dip, a
    ledge, a bump, and a long slide to the flower"""
    L = Level('MEADOW', 4000, 448, start=(120, 300))
    L.hills([(0, 368), (300, 368), (580, 300), (680, 300), (880, 392),
             (1000, 392), (1300, 316), (1360, 316), (1540, 304),
             (1600, 336), (1660, 304), (1700, 304), (1860, 360),
             (2000, 360), (2240, 330), (2400, 330), (2560, 380),
             (2700, 380), (3000, 310), (3080, 310), (3300, 400),
             (3700, 400), (3860, 380), (4000, 380)])
    L.rbox(1380, 234, 1500, 252, 10)        # A ledge above the plateau
    L.disc(1960, 368, 32)                   # A bump
    L.hole_box(860, 404, 1020, 428, 10)     # A pocket under the valley,
    L.hole_box(872, 380, 894, 412, 4)       # through slots only small
    L.hole_box(986, 380, 1008, 412, 4)      # Mochis fit (split: 2)
    L.disc(2620, 286, 22)                   # A floating stone
    L.rbox(3380, 300, 3560, 322, 11)        # A shelf over the last valley
    L.finish()
    L.arc(220, 330, 4)
    L.arc(500, 660, 5, 30)                  # Jump for the middle ones
    L.arc(830, 1040, 6)
    L.arc(906, 974, 4, y=416)               # In the pocket
    L.arc(1395, 1485, 4, 8, y=216)          # On the ledge
    L.arc(1570, 1630, 3)                    # In the dip
    L.arc(1720, 1880, 4, 36)
    L.flag(1200)
    L.spike(1890)
    L.arc(2060, 2180, 3)
    L.flag(2320)
    L.arc(2560, 2680, 5, 0, above=16)
    L.arc(2590, 2650, 3, 0, y=250)          # On the stone
    L.arc(2980, 3080, 3, 20)
    L.arc(3100, 3300, 5)                    # Down the slide
    L.arc(3400, 3540, 4, 6, y=284)          # On the shelf
    L.spike(3470)
    L.arc(3600, 3700, 3)
    L.goal(3900)
    return L


def caves():
    """Under a roof: stones to roll over, stalactites, a low squeeze,
    urchins in the tunnels"""
    L = Level('CAVES', 4400, 512, start=(110, 300))
    L.hills([(0, 350), (260, 350), (420, 400), (700, 400), (1000, 320),
             (1040, 320), (1180, 420), (1500, 420), (1780, 350),
             (2000, 350), (2200, 400), (2600, 400), (2800, 460),
             (3200, 460), (3500, 380), (3700, 380), (4000, 420),
             (4400, 420)])
    L.roof([(0, 140), (400, 170), (700, 260), (900, 220), (1050, 230),
            (1200, 350), (1320, 350), (1440, 240), (1600, 180),
            (1900, 200), (2100, 260), (2250, 300), (2400, 300),
            (2550, 352), (2650, 352), (2780, 300), (3000, 280),
            (3300, 330), (3500, 260), (3800, 220), (4400, 240)])
    L.disc(560, 410, 22)                    # Stones to roll over
    L.hole_box(1220, 434, 1412, 474, 12)    # A pocket under the floor,
    L.hole_box(1228, 410, 1262, 444, 6)     # through a slot (small Mochis)
    L.ramp(1386, 1400, 474, 1576, 408)      # and out up a ramp, gentle
                                            # enough to roll up
    L.disc(1620, 410, 26)
    L.disc(2420, 302, 18)                   # Stalactites
    L.disc(3080, 288, 22)
    L.disc(3200, 300, 16)
    L.finish()
    L.arc(240, 380, 5)
    L.arc(520, 600, 3, 30)
    L.arc(760, 980, 6)
    L.flag(1020)
    L.berry(1200, L.on_ground(1200, 16))    # In the low tunnel
    L.arc(1290, 1330, 2)
    L.arc(1264, 1374, 6, y=460)             # In the pocket
    L.arc(1440, 1560, 4)                    # Up the ramp
    L.arc(1590, 1650, 3, 10)
    L.spike(1725)
    L.flag(1820)
    L.spike(1900)
    L.arc(1960, 2140, 5, 24)
    L.arc(2300, 2500, 5)
    L.arc(2560, 2640, 3)                    # The squeeze
    L.flag(2700)
    L.arc(2840, 3160, 7)
    L.spike(2980)
    L.arc(3300, 3460, 4, 20)
    L.spike(3600)
    L.arc(3720, 3900, 5)
    L.goal(4250)
    return L


def cliffs():
    """Islands over a rolling valley, a long climb, a last plateau"""
    L = Level('CLIFFS', 4400, 448, start=(110, 230))
    L.hills([(0, 270), (220, 270), (400, 404), (520, 384), (640, 404),
             (760, 384), (880, 404), (1000, 390), (1120, 404),
             (1560, 300), (1700, 300), (1860, 404), (1980, 404),
             (2340, 310), (2480, 310), (2600, 404), (2700, 390),
             (2800, 404), (2900, 390), (3000, 404), (3500, 290),
             (3600, 290), (3720, 404), (3900, 404), (4200, 330),
             (4400, 330)])
    L.rbox(470, 300, 600, 324, 12)          # Islands over the valley
    L.rbox(720, 280, 840, 304, 12)
    L.rbox(960, 300, 1080, 324, 12)
    L.disc(1920, 400, 22)
    L.rbox(2620, 300, 2720, 322, 11)        # Stepping stones
    L.rbox(2800, 262, 2900, 284, 11)
    L.finish()
    L.arc(120, 220, 3)
    L.arc(480, 590, 4, 8, y=284)            # On the islands
    L.arc(730, 830, 3, 8, y=264)
    L.arc(970, 1070, 4, 8, y=284)
    L.arc(420, 1100, 8, below=340)          # Along the valley
    L.spike(700, below=340)
    L.spike(1050, below=340)
    L.flag(1200)
    L.arc(1250, 1500, 5)                    # The climb
    L.flag(1640)
    L.arc(1760, 1840, 3)
    L.arc(1890, 1950, 3, 6, above=56)       # Over the stone
    L.spike(2040)
    L.arc(2090, 2240, 4)
    L.flag(2420)
    L.arc(2630, 2710, 3, 6, y=284)
    L.arc(2810, 2890, 3, 6, y=246)
    L.arc(2600, 3000, 6, below=330)
    L.spike(2760, below=330)
    L.arc(3100, 3350, 5)
    L.flag(3500)
    L.arc(3760, 3840, 3, 30)
    L.spike(3700)
    L.arc(3920, 4150, 5)
    L.goal(4300)
    return L


def sky():
    """Up a long climb of shelves and ramps into the sky, then the ride
    down"""
    L = Level('SKY', 4400, 640, start=(110, 520))
    pts = [(0, 580), (440, 580)]
    x, y = 440, 580
    shelves = []
    for k in range(10):                     # Ramp up, then a shelf
        x, y = x + 130, y - 30
        pts.append((x, y))
        shelves.append((x, y))
        x += 100
        pts.append((x, y))
    pts += [(x + 60, y), (x + 300, y + 60), (x + 500, y + 60),
            (x + 800, y + 190), (x + 900, y + 190), (x + 1300, y + 290),
            (4400, y + 290)]
    L.hills(pts)
    top = x
    L.rbox(900, 411, 1040, 431, 10)         # Islands above the climb
    L.rbox(1500, 336, 1640, 356, 10)
    L.disc(top + 650, y + 120, 26)          # Stones on the way down
    L.disc(top + 1100, y + 240, 24)
    L.finish()
    L.arc(200, 420, 5)
    for sx, sy in shelves:                  # A berry on each shelf
        L.berry(sx + 50, sy - 16)
    L.arc(920, 1020, 3, 8, y=393)
    L.arc(1520, 1620, 3, 8, y=318)
    L.spike(shelves[3][0] + 60, shelves[3][1] - 13)
    L.spike(shelves[7][0] + 60, shelves[7][1] - 13)
    L.flag(shelves[5][0] + 20)
    L.arc(top - 60, top + 40, 3, 30)
    L.flag(top + 80)
    L.arc(top + 120, top + 500, 6)
    L.spike(top + 420)
    L.arc(top + 600, top + 700, 3, 6, above=46)
    L.arc(top + 850, top + 1000, 4)
    L.spike(top + 1200)
    L.arc(top + 1250, top + 1500, 6)
    L.goal(4300)
    return L


def stage():
    """The title screen's stage: a wide bowl Mochi rocks in"""
    L = Level('', 1600, 400, start=(800, 260))
    L.hills([(0, 170), (250, 190), (560, 300), (1040, 300), (1350, 190),
             (1600, 170)])
    return L.finish()


LEVELS = [meadow, caves, cliffs, sky]
