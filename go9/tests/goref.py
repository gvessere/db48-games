"""A plain 9 x 9 Go board (points p = 11 row + column, as in Go9), to
check the program against, and GNU Go for matches."""
import subprocess


class Board:
    def __init__(self):
        self.c = {11 * r + k: 0 for r in range(1, 10) for k in range(1, 10)}
        self.seen = [self.key()]
        self.side, self.passes, self.caps = 1, 0, [0, 0, 0]

    def key(self):
        return tuple(self.c.values())

    def near(self, p):
        return [q for q in (p + 1, p - 1, p + 11, p - 11) if q in self.c]

    def group(self, p, c):
        g, libs, todo = {p}, set(), [p]
        while todo:
            for q in self.near(todo.pop()):
                if c[q] == 0:
                    libs.add(q)
                elif c[q] == c[p] and q not in g:
                    g.add(q)
                    todo.append(q)
        return g, libs

    def after(self, p):
        """(board after the move, stones captured) or None"""
        if self.c[p]:
            return None
        c = dict(self.c)
        c[p] = self.side
        n = 0
        for q in self.near(p):
            if c[q] == 3 - self.side:
                g, libs = self.group(q, c)
                if not libs:
                    n += len(g)
                    for s in g:
                        c[s] = 0
        if not self.group(p, c)[1]:
            return None
        return (c, n) if tuple(c.values()) not in self.seen else None

    def play(self, p):
        if p:
            self.c, n = self.after(p)
            self.caps[self.side] += n
        self.passes = 0 if p else self.passes + 1
        self.seen.append(self.key())
        self.side = 3 - self.side

    def eye(self, p):
        """an eye of the side to move, as the program sees it"""
        if any(self.c[q] != self.side for q in self.near(p)):
            return False
        bad, edge = 0, 0
        for d in (10, -10, 12, -12):
            q = p + d
            edge |= q not in self.c
            bad += self.c.get(q) == 3 - self.side
        return bad + edge < 2

    def area(self):
        t = 0
        for p, v in self.c.items():
            w = {v} if v else {self.c[q] for q in self.near(p)} - {0}
            t += {(1,): 1, (2,): -1}.get(tuple(w), 0)
        return t


def name(p):
    return 'pass' if p == 0 else 'ABCDEFGHJ'[p % 11 - 1] + str(10 - p // 11)


def point(s):
    s = s.strip().upper()
    return 0 if s == 'PASS' else 121 if s == 'RESIGN' else 11 * (10 - int(s[1:])) + 'ABCDEFGHJ'.index(s[0]) + 1


class GnuGo:
    def __init__(self, level, seed=1, exe='gnugo'):
        self.p = subprocess.Popen([exe, '--mode', 'gtp', '--boardsize', '9', '--komi', '6.5', '--chinese-rules',
                                   '--level', str(level), '--seed', str(seed)], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True)

    def __call__(self, cmd):
        self.p.stdin.write(cmd + '\n')
        self.p.stdin.flush()
        out = []
        while True:
            line = self.p.stdout.readline()
            if line.strip() == '' and out:
                return ''.join(out)[1:].strip()
            if line.strip():
                out.append(line)
