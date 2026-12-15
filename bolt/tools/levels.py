"""The levels of Bolt, built with a few helper functions.

Map: 14 rows (0 = top), W columns. The ground is rows 12 and 13.
Tile numbers are those of art.TILES:
  0 sky  1 ground  2 brick  3 plus block (coin)  4 plus block (battery)
  5 used block  6 hard block  7-10 pipe  11 coin  12 pole  13 pole top
  14 brick with a coin  15 cloud
Objects: (column, row, kind) with kind 1 crawler, 2 snail.
"""

ROWS = 14
CRAWLER, SNAIL = 1, 2


class Level:
    def __init__(self, name, width, time):
        self.name, self.w, self.time = name, width, time
        self.m = [[0] * width for _ in range(ROWS)]
        self.objs = []
        for c in range(width):
            self.m[12][c] = self.m[13][c] = 1
        self.start = 3
        self.ckpt = width // 2

    def set(self, c, r, t):
        self.m[r][c] = t

    def pit(self, c0, c1):
        for c in range(c0, c1 + 1):
            self.m[12][c] = self.m[13][c] = 0

    def pipe(self, c, h):               # h tiles tall, standing on the ground
        top = 12 - h
        self.set(c, top, 7)
        self.set(c + 1, top, 8)
        for r in range(top + 1, 12):
            self.set(c, r, 9)
            self.set(c + 1, r, 10)

    def blocks(self, c, r, s):
        code = {'B': 2, '+': 3, 'M': 4, 'C': 14, 'H': 6, 'o': 11, '.': None}
        for i, ch in enumerate(s):
            if code[ch] is not None:
                self.set(c + i, r, code[ch])

    def stairs(self, c, n, up=True, top=None):
        for i in range(n):
            h = i + 1 if up else n - i
            for r in range(12 - h, 12):
                self.set(c + i, r, 6)

    def column(self, c, h):
        for r in range(12 - h, 12):
            self.set(c, r, 6)

    def cloud(self, c, r):
        self.set(c, r, 15)

    def enemy(self, c, kind, r=11):
        self.objs.append((c, r, kind))

    def goal(self, c):
        """Flagpole at column c, a small fort after it."""
        self.pole = c
        self.set(c, 11, 6)
        self.set(c, 2, 13)
        for r in range(3, 11):
            self.set(c, r, 12)
        f = c + 5
        for x in range(f, f + 5):
            for r in range(7, 12):
                self.set(x, r, 6)
        for x in (f, f + 2, f + 4):
            self.set(x, 6, 6)
        self.set(f, 10, 0)                  # The door
        self.set(f, 11, 0)
        self.castle = f

    def done(self):
        self.objs.sort()
        for c in (self.start, self.ckpt):       # Safe places to start
            assert self.m[12][c] == 1 and self.m[12][c + 1] == 1, (self.name, c)
            assert all(self.m[r][c] == 0 and self.m[r][c + 1] == 0
                       for r in range(9, 12)), (self.name, c)
            assert all(not (c - 1 <= oc <= c + 6) for oc, _, _ in self.objs), (self.name, c)
        return self


def level1():
    L = Level('1-1', 212, 400)
    for c, r in ((8, 2), (19, 1), (36, 3), (56, 2), (67, 1), (84, 2),
                 (103, 3), (120, 1), (139, 2), (157, 1), (175, 3), (190, 2)):
        L.cloud(c, r)
    L.blocks(13, 8, '+')
    L.blocks(19, 8, 'B+BMB')
    L.blocks(21, 4, '+')
    L.enemy(22, CRAWLER)
    L.pipe(28, 2)
    L.pipe(37, 3)
    L.enemy(41, CRAWLER)
    L.pipe(46, 4)
    L.enemy(51, CRAWLER)
    L.enemy(53, CRAWLER)
    L.pipe(57, 4)
    L.blocks(62, 7, 'oooo')
    L.pit(67, 68)
    L.blocks(75, 8, 'B+B')
    L.blocks(78, 4, 'BBBBBBBB')
    L.enemy(80, CRAWLER, 3)
    L.enemy(82, CRAWLER, 3)
    L.pit(84, 86)
    L.blocks(90, 4, 'BBB+')
    L.blocks(93, 8, 'C')
    L.enemy(96, CRAWLER)
    L.enemy(98, CRAWLER)
    L.blocks(100, 8, 'BB')
    L.blocks(106, 8, '+..+..+')
    L.blocks(109, 4, 'M')
    L.enemy(108, SNAIL)
    L.blocks(118, 8, 'B')
    L.blocks(121, 4, 'BBB')
    L.enemy(118, CRAWLER)
    L.enemy(120, CRAWLER)
    L.blocks(128, 4, 'B++B')
    L.blocks(129, 8, 'BB')
    L.enemy(126, CRAWLER)
    L.enemy(128, CRAWLER)
    L.stairs(134, 4, True)
    L.stairs(140, 4, False)
    L.stairs(148, 4, True)
    L.column(152, 4)
    L.pit(153, 154)
    L.stairs(155, 4, False)
    L.pipe(163, 2)
    L.blocks(168, 8, 'BB+B')
    L.enemy(170, CRAWLER)
    L.enemy(172, CRAWLER)
    L.pipe(179, 2)
    L.stairs(181, 8, True)
    L.column(189, 8)
    L.goal(198)
    L.ckpt = 88
    return L.done()


def level2():
    L = Level('1-2', 216, 400)
    for c, r in ((10, 1), (30, 2), (52, 1), (74, 3), (95, 2), (118, 1),
                 (140, 2), (160, 3), (182, 1)):
        L.cloud(c, r)
    L.blocks(10, 8, 'M')
    L.blocks(14, 8, 'B+B+B')
    L.enemy(16, CRAWLER)
    L.enemy(18, CRAWLER)
    L.pit(23, 25)
    L.blocks(27, 8, 'HHH')
    L.blocks(27, 7, 'ooo')
    L.pit(30, 32)
    L.pipe(35, 3)
    L.enemy(40, SNAIL)
    L.blocks(44, 8, 'BBCBB')
    L.blocks(44, 4, 'oooooo')
    L.enemy(47, CRAWLER)
    L.enemy(49, CRAWLER)
    L.pit(53, 56)
    L.blocks(57, 8, 'HHHH')
    L.blocks(60, 5, 'BB+BB')
    L.pit(62, 64)
    L.pipe(67, 4)
    L.enemy(71, SNAIL)
    L.enemy(73, CRAWLER)
    L.pipe(77, 2)
    L.blocks(82, 8, '+B+B+')
    L.blocks(84, 4, 'M')
    L.enemy(86, CRAWLER)
    L.enemy(88, CRAWLER)
    L.enemy(90, CRAWLER)
    L.stairs(95, 3, True)
    L.pit(98, 101)
    L.stairs(102, 3, False)
    L.blocks(109, 7, 'BBBBBB')
    L.blocks(109, 6, 'oooooo')
    L.enemy(110, SNAIL, 6)
    L.enemy(113, CRAWLER)
    L.pit(117, 119)
    L.pipe(122, 3)
    L.pipe(128, 5)
    L.enemy(126, CRAWLER)
    L.blocks(133, 8, 'B+B')
    L.blocks(136, 5, 'BCB')
    L.enemy(136, SNAIL)
    L.enemy(139, CRAWLER)
    L.pit(143, 146)
    L.blocks(144, 8, 'HH')
    L.pit(149, 150)
    L.blocks(152, 8, 'ooo')
    L.enemy(155, CRAWLER)
    L.enemy(157, CRAWLER)
    L.enemy(159, SNAIL)
    L.pipe(162, 3)
    L.blocks(167, 8, 'BB+BB')
    L.stairs(174, 5, True)
    L.pit(179, 180)
    L.stairs(181, 5, False)
    L.stairs(188, 8, True)
    L.column(196, 8)
    L.goal(202)
    L.ckpt = 92
    return L.done()


def level3():
    L = Level('1-3', 212, 350)
    for c, r in ((6, 2), (26, 1), (48, 3), (70, 1), (92, 2), (114, 3),
                 (136, 1), (158, 2), (180, 1)):
        L.cloud(c, r)
    L.blocks(12, 8, '+M+')
    L.enemy(18, SNAIL)
    L.enemy(21, CRAWLER)
    L.pit(24, 27)
    L.stairs(28, 2, True)
    L.blocks(32, 6, 'BBBB')
    L.enemy(33, CRAWLER, 5)
    L.pit(36, 39)
    L.column(40, 3)
    L.column(44, 4)
    L.blocks(44, 3, 'o')
    L.pit(41, 43)
    L.pit(45, 47)
    L.column(48, 3)
    L.enemy(52, SNAIL)
    L.enemy(55, SNAIL)
    L.pipe(58, 3)
    L.blocks(63, 8, 'C+C+C')
    L.enemy(64, CRAWLER)
    L.enemy(66, CRAWLER)
    L.enemy(68, CRAWLER)
    L.pit(72, 76)
    L.blocks(73, 7, 'HHH')
    L.blocks(73, 6, 'ooo')
    L.pipe(80, 4)
    L.enemy(84, SNAIL)
    L.blocks(88, 8, 'B.B.B')
    L.blocks(90, 4, 'M')
    L.enemy(91, CRAWLER)
    L.enemy(93, CRAWLER)
    L.pit(96, 98)
    L.stairs(99, 4, True)
    L.pit(103, 106)
    L.stairs(107, 4, False)
    L.enemy(112, SNAIL)
    L.enemy(114, SNAIL)
    L.enemy(116, CRAWLER)
    L.blocks(119, 7, 'BBBBBBBB')
    L.blocks(119, 3, '..+..+..')
    L.enemy(121, CRAWLER, 6)
    L.enemy(124, CRAWLER, 6)
    L.pit(130, 133)
    L.column(134, 2)
    L.pit(135, 137)
    L.column(138, 4)
    L.pit(139, 141)
    L.column(142, 6)
    L.blocks(142, 4, 'o')
    L.pit(143, 145)
    L.pipe(150, 2)
    L.pipe(156, 3)
    L.enemy(154, CRAWLER)
    L.enemy(160, SNAIL)
    L.enemy(163, CRAWLER)
    L.blocks(165, 8, '++++')
    L.stairs(172, 4, True)
    L.pit(176, 178)
    L.stairs(179, 4, False)
    L.stairs(186, 6, True)
    L.column(192, 6)
    L.goal(198)
    L.ckpt = 77
    return L.done()


LEVELS = [level1(), level2(), level3()]
