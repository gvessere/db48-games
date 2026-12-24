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
        self.ices = []

    def ice(self, x0, x1, y0=0, y1=10 ** 6):
        """The ground is ice there (to the nearest 64 x 32 pixels)"""
        self.ices.append((round(x0 / 64) * 64, round(x1 / 64) * 64,
                          round(y0 / 32) * 32, round(y1 / 32) * 32))

    def icy(self, x, y):
        return any(a <= x < b and c <= y < d for a, b, c, d in self.ices)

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

    def bar(self, x0, y0, x1, y1, r):
        """A thick line from (x0, y0) to (x1, y1), with round ends"""
        ex, ey = x1 - x0, y1 - y0
        t = np.clip(((self.xx - x0) * ex + (self.yy - y0) * ey) / (ex * ex + ey * ey), 0, 1)
        self.solid |= (self.xx - x0 - t * ex) ** 2 + (self.yy - y0 - t * ey) ** 2 <= r * r

    def icicles(self, x0, x1, n, length):
        """n icicles under the roof, long and short"""
        for k in range(n):
            x = x0 + (x1 - x0) * k / max(1, n - 1)
            col = self.solid[:, int(x)]
            y = int(np.nonzero(~col)[0][0]) - 12
            h = 12 + length * (1 if k % 2 == 0 else 0.6)
            t = (self.yy - y) / h
            self.solid |= (t >= 0) & (t <= 1) & (np.abs(self.xx - x) <= 13 * (1 - t) + 2)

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

    def spring(self, x, below=0):
        self.objs.append(('spring', x, self.on_ground(x, 10, below)))

    def goal(self, x, below=0):
        self.objs.append(('goal', x, self.on_ground(x, 0, below)))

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
    """Hills to learn on, a pocket, the first mushrooms, stones over a
    frozen pond, a tower of ledges, a long slide with a jump at its end"""
    L = Level('MEADOW', 7680, 640, start=(120, 460))
    L.hills([(0, 528), (260, 528), (520, 460), (640, 460), (820, 544),
             (1040, 544), (1240, 460), (1500, 460), (1530, 330),
             (1720, 330), (1900, 470), (1990, 470), (2060, 570),
             (2640, 570), (2880, 460), (3060, 460), (3240, 540),
             (3560, 540), (3800, 480), (3960, 480), (4160, 560),
             (4760, 560), (4800, 420), (4960, 420), (5200, 300),
             (5320, 300), (6000, 540), (6120, 500), (6150, 500),
             (6190, 590), (6420, 590), (6560, 520), (6800, 520),
             (7000, 560), (7200, 560), (7400, 520), (7680, 520)])
    L.hole_box(860, 556, 1020, 588, 12)     # A pocket under the valley,
    L.hole_box(870, 532, 900, 570, 5)       # through slots only small
    L.hole_box(980, 532, 1010, 570, 5)      # Mochis fit (split: 2)
    L.rbox(1300, 356, 1420, 374, 9)         # A ledge on the way
    L.rbox(2110, 460, 2200, 480, 10)        # Stones over the pond
    L.disc(2310, 440, 24)
    L.rbox(2400, 400, 2500, 420, 10)
    L.disc(2610, 440, 24)
    L.ice(2048, 2688, 500)                  # (its floor is ice)
    L.disc(3340, 540, 30)                   # Bumps
    L.disc(3460, 540, 30)
    L.bar(3860, 380, 3960, 350, 9)          # A crooked ledge
    L.rbox(4240, 470, 4350, 490, 10)        # The tower
    L.rbox(4440, 390, 4550, 410, 10)
    L.rbox(4240, 310, 4350, 330, 10)
    L.rbox(4440, 230, 4660, 250, 10)
    L.rbox(6880, 420, 7000, 440, 10)
    L.finish()
    L.arc(220, 340, 4)
    L.arc(460, 640, 5, 30)
    L.arc(780, 1080, 6)
    L.arc(915, 965, 3, y=576)               # In the pocket
    L.flag(1200)
    L.arc(1320, 1400, 3, y=340)
    L.spring(1470)                          # Up the first cliff
    L.arc(1470, 1560, 4, 40, y=290)
    L.arc(1780, 1900, 3)
    L.flag(1945)
    L.arc(2130, 2180, 2, y=444)             # Over the pond
    L.berry(2310, 398)
    L.arc(2420, 2480, 3, 8, y=384)
    L.berry(2610, 398)
    L.arc(2160, 2560, 6, below=500)         # On the ice
    L.spring(2100, below=500)
    L.arc(2740, 2860, 3)
    L.spike(2970)
    L.berry(2970, 370)
    L.flag(3090)
    L.arc(3340, 3460, 3, 0, above=60)
    L.arc(3620, 3760, 4)
    L.arc(3870, 3950, 3, y=334)
    L.flag(4080)
    L.spring(4180)
    for x, y in ((4295, 454), (4495, 374), (4295, 294)):
        L.arc(x - 30, x + 30, 3, 6, y=y)
    L.arc(4460, 4640, 5, 0, y=214)
    L.spike(4550, below=480)
    L.spring(4700, below=300)               # (the short way)
    L.flag(4900)
    L.arc(5010, 5170, 4)
    L.arc(5210, 5310, 3, 40)
    L.arc(5400, 5900, 8)                    # Down the slide
    L.arc(6080, 6330, 6, 70, y=440)         # and over the gap
    L.spring(6300, below=530)
    L.flag(6620)
    L.spring(6780)
    L.arc(6900, 6980, 3, 6, y=404)
    L.spike(7080)
    L.arc(7160, 7360, 4, 20)
    L.goal(7540)
    return L


def caves():
    """Under a roof: stones, a pocket with a ramp, a shaft to climb on
    mushrooms, an ice cave with a slide, stalactites and urchins"""
    L = Level('CAVES', 8192, 896, start=(110, 640))
    L.hills([(0, 700), (260, 700), (420, 750), (700, 750), (1000, 670),
             (1040, 670), (1180, 770), (1500, 770), (1780, 700),
             (2000, 700), (2200, 750), (2560, 750), (2760, 810),
             (3060, 810), (3100, 700), (3130, 560), (3180, 330),
             (3420, 330), (3560, 300), (3700, 300), (3860, 380),
             (4500, 640), (4700, 700), (4820, 670), (4860, 670),
             (4900, 760), (5260, 760), (5400, 640), (5640, 640),
             (5700, 560), (5860, 560), (5920, 480), (6060, 480),
             (6240, 600), (6500, 640), (6900, 640), (7100, 700),
             (7300, 700), (7560, 640), (8192, 640)])
    L.roof([(0, 490), (400, 520), (700, 610), (900, 570), (1050, 580),
            (1200, 690), (1320, 690), (1440, 590), (1600, 530),
            (1900, 550), (2100, 610), (2250, 645), (2400, 645),
            (2560, 600), (2700, 600), (2790, 160), (2850, 110),
            (3500, 110), (3700, 130), (3900, 200), (4500, 430),
            (4800, 480), (5100, 500), (5400, 440), (5700, 330),
            (6000, 270), (6300, 380), (6500, 450), (6700, 500),
            (6860, 500), (7000, 440), (7300, 460), (7600, 420),
            (8192, 460)])
    L.disc(560, 760, 22)                    # Stones to roll over
    L.hole_box(1220, 784, 1412, 824, 12)    # A pocket under the floor,
    L.hole_box(1228, 760, 1262, 794, 6)     # through a slot (small Mochis)
    L.ramp(1386, 1400, 824, 1576, 758)      # and out up a ramp, gentle
                                            # enough to roll up
    L.disc(1620, 760, 26)
    L.disc(2420, 646, 18)
    L.rbox(2940, 690, 3110, 710, 10)        # The shaft: ledges
    L.rbox(2780, 570, 2910, 590, 10)
    L.rbox(2990, 450, 3160, 470, 10)
    L.icicles(3260, 3680, 6, 42)
    L.ice(3456, 4736)                       # The ice cave
    L.icicles(4060, 4460, 5, 40)
    L.rbox(4990, 640, 5120, 660, 10)        # A ledge over the hollow
    L.rbox(6330, 520, 6420, 540, 10)
    L.disc(7180, 470, 30)                   # Stalactites
    L.disc(7420, 440, 34)
    L.finish()
    b = 480
    L.arc(240, 380, 5, below=b)
    L.arc(520, 600, 3, 30, below=b)
    L.arc(760, 980, 6, below=b)
    L.flag(1020, below=b)
    L.berry(1200, 754)                      # In the low tunnel
    L.arc(1290, 1330, 2, y=754)
    L.arc(1264, 1374, 6, y=810)             # In the pocket
    L.arc(1440, 1560, 4, below=b + 120)     # Up the ramp
    L.arc(1590, 1650, 3, 10, below=b)
    L.flag(1820, below=b)
    L.spike(1920, below=b)
    L.arc(1980, 2140, 5, 24, below=b)
    L.arc(2300, 2500, 5, below=b)
    L.flag(2660, below=b)
    L.spring(2840, below=700)               # Up the shaft
    L.arc(2960, 3060, 4, y=674)
    L.spring(2965, below=650)
    L.arc(2800, 2890, 3, y=554)
    L.spring(2800, below=500)
    L.arc(3010, 3140, 4, y=434)
    L.spring(3020, below=380)
    L.flag(3240, below=150)
    L.arc(3340, 3640, 6, below=170)
    L.arc(3800, 4400, 9, below=250)         # Down the ice
    L.arc(4760, 4900, 4, 30, y=610)         # Over the hollow
    L.arc(5010, 5100, 3, y=624)
    L.arc(4960, 5240, 5, below=670)
    L.spring(5200, below=670)
    L.flag(5480, below=480)
    L.spike(5600, below=480)
    L.arc(5730, 5840, 3, below=360)
    L.arc(5950, 6040, 3, below=300)
    L.arc(6100, 6240, 4, below=400)
    L.arc(6345, 6405, 3, y=504)
    L.flag(6480, below=470)
    L.arc(6640, 6880, 5, below=520)         # A low passage
    L.spike(7040, below=460)
    L.arc(7120, 7280, 4, below=520)
    L.spring(7330, below=520)
    L.spike(7620, below=460)
    L.arc(7690, 7860, 5, 20, below=470)
    L.goal(8040, below=480)
    return L


def cliffs():
    """Islands over deep valleys, crooked beams, two ways up a wall, a
    ski jump, a rolling end"""
    L = Level('CLIFFS', 8960, 768, start=(110, 410))
    L.hills([(0, 470), (240, 470), (400, 664), (620, 640), (760, 664),
             (900, 640), (1040, 664), (1200, 650), (1400, 540),
             (1600, 540), (1660, 420), (1800, 420), (1960, 640),
             (2560, 640), (2620, 500), (2660, 370), (2700, 240),
             (2900, 240), (3040, 200), (3160, 200), (3800, 520),
             (3960, 480), (3990, 480), (4030, 660), (4460, 660),
             (4560, 560), (4760, 560), (4960, 660), (5120, 640),
             (5280, 660), (5440, 640), (5600, 660), (5800, 640),
             (5960, 500), (6120, 500), (6260, 600), (6360, 600),
             (6460, 500), (6560, 500), (6660, 600), (6760, 600),
             (6860, 500), (7000, 500), (7160, 360), (7320, 360),
             (7500, 560), (7640, 600), (7800, 600), (8100, 480),
             (8300, 480), (8500, 560), (8960, 560)])
    L.rbox(470, 500, 600, 524, 12)          # Islands over the valley
    L.bar(720, 480, 850, 440, 10)
    L.rbox(980, 420, 1100, 444, 12)
    L.disc(1210, 480, 26)
    L.rbox(2040, 560, 2150, 580, 10)        # The wall: left and right
    L.rbox(2260, 480, 2370, 500, 10)
    L.rbox(2460, 400, 2590, 420, 10)
    L.bar(2250, 330, 2370, 350, 10)
    L.rbox(2470, 260, 2590, 280, 10)
    L.ice(3072, 4032)                       # The ski jump
    L.rbox(4130, 520, 4230, 540, 10)
    L.disc(4350, 520, 24)
    L.bar(4920, 500, 5060, 460, 10)         # Crooked beams
    L.bar(5180, 440, 5320, 480, 10)
    L.bar(5440, 480, 5580, 440, 10)
    L.disc(5710, 450, 26)
    L.rbox(7560, 420, 7680, 440, 10)
    L.finish()
    L.arc(140, 220, 3)
    L.arc(490, 580, 4, 8, y=484)            # On the islands
    L.arc(740, 840, 3, y=430)
    L.arc(1000, 1080, 4, 8, y=404)
    L.berry(1210, 438)
    L.arc(420, 1180, 9, below=560)          # Along the valley
    L.spike(690, below=560)
    L.spike(970, below=560)
    L.spring(520, below=560)
    L.spring(1130, below=560)
    L.flag(1480)
    L.spring(1580)
    L.arc(1680, 1790, 3)
    L.arc(1840, 1930, 3)
    L.flag(2000)
    L.spring(2210, below=600)               # Up the wall
    L.spring(2420, below=600)
    L.arc(2060, 2130, 3, y=544)
    L.arc(2280, 2350, 3, y=464)
    L.arc(2480, 2570, 3, y=384)
    L.spring(2485, below=330)
    L.arc(2270, 2350, 3, y=312)
    L.arc(2490, 2570, 3, y=244)
    L.flag(2800)
    L.arc(2960, 3140, 4)
    L.arc(3240, 3760, 9)                    # Down the ice
    L.arc(4000, 4420, 7, 90, y=440)         # and through the air
    L.spring(4400, below=600)
    L.arc(4080, 4300, 4, below=600)
    L.flag(4660)
    L.arc(4940, 5040, 3, y=446)
    L.arc(5200, 5300, 3, y=430)
    L.arc(5460, 5560, 3, y=430)
    L.berry(5710, 408)
    L.arc(4980, 5760, 9, below=580)
    L.spike(5120, below=580)
    L.spike(5440, below=580)
    L.spring(4900, below=570)
    L.spring(5620, below=580)
    L.flag(6040)
    L.arc(6240, 6380, 3, below=540)
    L.spike(6510)
    L.arc(6640, 6780, 3, below=540)
    L.arc(6440, 6580, 4, 30, y=420)
    L.flag(6930)
    L.arc(7180, 7300, 3)
    L.spring(7490)
    L.arc(7580, 7660, 3, 6, y=404)
    L.spike(7720)
    L.flag(7880)
    L.arc(7960, 8260, 6)
    L.spike(8400)
    L.arc(8480, 8660, 5, 16)
    L.goal(8820)
    return L


def canyon():
    """Slides and jumps, crevasses, a half pipe, a staircase, a cave
    full of stalactites"""
    L = Level('CANYON', 9216, 896, start=(110, 200))
    L.hills([(0, 260), (240, 260), (340, 250), (900, 520), (1060, 480),
             (1090, 480), (1130, 680), (1500, 680), (1540, 520),
             (1760, 520), (1960, 460), (2060, 460), (2100, 600),
             (2240, 700), (2420, 730), (2600, 700), (2740, 600),
             (2780, 460), (2900, 460), (3100, 540), (3300, 540),
             (3320, 470), (3460, 470), (3480, 400), (3620, 400),
             (3640, 330), (3800, 330), (4500, 660), (4680, 610),
             (4720, 610), (4760, 800), (5160, 800), (5200, 640),
             (5400, 640), (5560, 700), (6300, 700), (6460, 640),
             (6600, 640), (6640, 745), (7300, 745), (7340, 620),
             (7480, 620), (7640, 540), (7760, 540), (8300, 760),
             (8440, 720), (8480, 720), (8620, 800), (9216, 800)])
    L.roof([(5480, 0), (5560, 420), (5700, 500), (6300, 480),
            (6420, 420), (6480, 0)], 5480, 6480)
    L.ice(320, 1088)                        # Ice: the first slide,
    L.ice(2112, 2752)                       # the half pipe,
    L.ice(3776, 4736)                       # the long slide
    L.rbox(1180, 560, 1270, 580, 10)        # Out of the crevasse
    L.disc(1390, 500, 24)
    L.rbox(2480, 590, 2620, 610, 10)        # Over the half pipe
    L.disc(3000, 400, 22)
    L.rbox(4830, 640, 4930, 660, 10)
    L.rbox(5020, 700, 5110, 720, 10)
    L.icicles(5620, 6320, 9, 46)
    L.bar(6720, 620, 6840, 600, 10)         # Floes
    L.bar(6930, 560, 7050, 580, 10)
    L.bar(7130, 560, 7250, 540, 10)
    L.finish()
    L.arc(160, 300, 4)
    L.arc(420, 860, 8)                      # The first slide
    L.arc(1100, 1460, 6, 80, y=420)
    L.arc(1200, 1250, 2, y=544)
    L.spring(1330, below=620)
    L.arc(1160, 1440, 4, below=620)
    L.spring(1480, below=600)
    L.flag(1620)
    L.arc(1700, 1900, 4)
    L.spike(1850)
    L.flag(2010)
    L.arc(2130, 2710, 9, below=550)         # The half pipe
    L.arc(2495, 2535, 2, y=574)
    L.berry(2660, 470)
    L.spring(2400, below=640)
    L.spring(2575, below=500)
    L.flag(2840)
    L.berry(3000, 358)
    L.arc(3040, 3220, 4, below=440)
    L.spring(3270, below=440)
    L.arc(3340, 3440, 3)                    # The staircase
    L.arc(3500, 3600, 3)
    L.flag(3700)
    L.arc(3880, 4440, 9)                    # The long slide
    L.arc(4720, 5180, 8, 120, y=560)
    L.arc(4850, 4910, 2, y=624)
    L.arc(5030, 5100, 2, y=684)
    L.spring(4960, below=750)
    L.flag(5300)
    L.arc(5600, 6260, 10, below=560)        # The stalactites
    L.spike(5760, below=560)
    L.spike(6060, below=560)
    L.flag(6530, below=500)
    L.arc(6740, 6820, 3, y=590)
    L.arc(6950, 7030, 3, y=546)
    L.arc(7150, 7230, 3, y=528)
    L.arc(6700, 7240, 6, below=680)
    L.spring(6900, below=680)
    L.spring(7235, below=680)
    L.spike(7090, below=680)
    L.flag(7420)
    L.arc(7560, 7740, 4)
    L.arc(7820, 8260, 7)                    # The last slide
    L.arc(8460, 8640, 5, 60, y=650)
    L.spike(8850)
    L.berry(8850, 700)
    L.goal(9060)
    return L


def sky():
    """Up and up: ledges, mushrooms, a frozen summit, then the ride down
    from cloud to cloud"""
    L = Level('SKY', 9600, 1152, start=(110, 1020))
    pts = [(0, 1080), (440, 1080)]
    x, y = 440, 1080
    shelves = []
    for k in range(6):                      # Ramp up, then a shelf
        x, y = x + 130, y - 34
        pts.append((x, y))
        shelves.append((x, y))
        x += 110
        pts.append((x, y))
    # 1880, 876: a wall of ledges up to the summit
    pts += [(2620, 876), (2660, 700), (2700, 480), (2740, 260),
            (3040, 260), (3200, 210), (3340, 210), (4060, 560),
            (4200, 520), (4230, 520), (4290, 860), (5340, 860),
            (5400, 700), (5440, 520), (5640, 520), (5800, 600),
            (6000, 600), (6200, 480), (6320, 480), (6440, 620),
            (6500, 900), (7560, 900), (7620, 800), (7660, 680),
            (7820, 680), (8400, 940), (8560, 900), (8590, 900),
            (8640, 1040), (8900, 1040), (9020, 980), (9600, 980)]
    L.hills(pts)
    L.rbox(700, 900, 830, 920, 10)          # Islands above the climb
    L.rbox(1180, 800, 1310, 820, 10)
    L.rbox(1560, 740, 1690, 760, 10)
    L.rbox(2020, 780, 2150, 800, 10)        # The wall
    L.rbox(2280, 690, 2410, 710, 10)
    L.rbox(2500, 600, 2640, 620, 10)
    L.rbox(2250, 510, 2390, 530, 10)
    L.bar(2020, 430, 2140, 400, 10)
    L.rbox(2280, 330, 2400, 350, 10)
    L.rbox(2500, 270, 2640, 290, 10)
    L.ice(3136, 4288, 0, 700)               # The frozen summit
    L.rbox(4390, 640, 4520, 664, 12)        # Clouds
    L.disc(4660, 600, 30)
    L.rbox(4780, 540, 4910, 564, 12)
    L.bar(5030, 600, 5160, 570, 12)
    L.rbox(5250, 620, 5330, 640, 10)
    L.rbox(5110, 730, 5230, 750, 10)        # (the way out of the pit)
    L.rbox(6600, 700, 6720, 724, 12)
    L.bar(6840, 640, 6960, 670, 12)
    L.disc(7090, 690, 30)
    L.rbox(7210, 640, 7330, 664, 12)
    L.disc(7440, 660, 28)
    L.rbox(7450, 770, 7600, 790, 10)        # (the way out)
    L.ice(7808, 8640)                       # The last slide
    L.finish()
    L.arc(180, 420, 5)
    for sx, sy in shelves:                  # A berry on each shelf
        L.berry(sx + 50, sy - 16)
    L.arc(720, 810, 3, 8, y=884)
    L.arc(1200, 1290, 3, 8, y=784)
    L.arc(1580, 1670, 3, 8, y=724)
    L.spike(shelves[2][0] + 70)
    L.flag(shelves[3][0] + 20)
    L.spike(shelves[4][0] + 70)
    L.flag(1860)
    L.arc(1920, 2580, 8, below=830)
    L.spring(1970, below=830)               # Up the wall
    L.spring(2215, below=830)
    L.spring(2460, below=830)
    L.arc(2040, 2130, 3, y=764)
    L.arc(2300, 2390, 3, y=674)
    L.arc(2520, 2620, 3, y=584)
    L.spring(2520, below=560)
    L.arc(2280, 2370, 3, y=494)
    L.spring(2275, below=460)
    L.arc(2040, 2120, 3, y=382)
    L.arc(2300, 2380, 3, y=314)
    L.arc(2520, 2620, 3, y=254)
    L.flag(2840)
    L.arc(2920, 3300, 6, 20)
    L.arc(3440, 4000, 9)                    # Down the ice
    L.arc(4220, 4380, 4, 40, y=470)
    L.arc(4410, 4500, 3, y=624)
    L.berry(4660, 554)
    L.arc(4800, 4890, 3, y=524)
    L.arc(5050, 5140, 3, y=566)
    L.arc(4400, 5280, 9, below=800)         # Under the clouds
    L.spring(4350, below=800)
    L.spring(4590, below=800)
    L.spring(5050, below=800)
    L.spring(5200, below=680)
    L.spring(5300, below=800)
    L.spike(4820, below=800)
    L.flag(5520)
    L.arc(5700, 5960, 5)
    L.spike(5900)
    L.flag(6260)
    L.arc(6620, 6700, 3, y=684)
    L.arc(6860, 6940, 3, y=630)
    L.berry(7090, 644)
    L.arc(7230, 7310, 3, y=624)
    L.berry(7440, 616)
    L.arc(6600, 7380, 8, below=840)
    L.arc(7480, 7530, 2, y=754)
    L.spike(7000, below=840)
    L.spring(6560, below=840)
    L.spring(7180, below=840)
    L.spring(7400, below=840)
    L.spring(7560, below=730)
    L.flag(7740)
    L.arc(7880, 8360, 8)
    L.arc(8560, 8700, 4, 40, y=850)
    L.flag(8800)
    L.spike(9080)
    L.arc(9140, 9300, 4)
    L.goal(9440)
    return L


def stage():
    """The title screen's stage: a wide bowl Mochi rocks in"""
    L = Level('', 1600, 400, start=(800, 260))
    L.hills([(0, 170), (250, 190), (560, 300), (1040, 300), (1350, 190),
             (1600, 170)])
    return L.finish()


LEVELS = [meadow, caves, cliffs, canyon, sky]
