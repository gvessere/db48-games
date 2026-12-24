#!/usr/bin/env python3
"""Find a way through each level, to be sure there is one.

  python3 tools/route.py [N...]     # levels 1.. (default: all)
  python3 tools/route.py --traps    # is there a way on from everywhere?

Works on the built program (build/mochi.bin): route.c does the physics
exactly as the game does, and searches for keys that lead from the start
to the flower without touching an urchin. The keys found go to
tests/routes.json (for each level: [keys, steps] pairs; keys: 1 left, 2
right, 4 jump), which tests/test_routes.py plays on the real program.
"""
import ctypes as C
import collections
import json
import os
import struct
import subprocess
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import pack                 # noqa: E402
sys.path.insert(0, os.path.join(ROOT, 'tests'))
ROUTES = os.path.join(ROOT, 'tests', 'routes.json')
NP = 24
FLOATS = ('px', 'py', 'ox', 'oy', 'nx', 'ny')


class State(C.Structure):
    _fields_ = [(n, C.c_float * NP) for n in FLOATS] + \
        [(n, C.c_float) for n in ('r', 'cx', 'cy', 'vx', 'vy', 'jx', 'jy', 'gnx', 'gny',
                                  'mass', 'sn', 'cs')] + \
        [(n, C.c_int32) for n in ('air', 'tilt', 'charge', 'idle', 'event')] + \
        [('taken', C.c_uint32 * 8)]


def library():
    out = os.path.join(tempfile.mkdtemp(), 'route.so')
    subprocess.check_call(['gcc', '-O2', '-ffp-contract=off', '-fno-fast-math', '-shared', '-fPIC',
                           '-o', out, os.path.join(HERE, 'route.c'), '-lm'])
    lib = C.CDLL(out)
    assert lib.state_size() == C.sizeof(State)
    return lib


class Level:
    """A level of the built program, ready for route.c"""
    def __init__(self, lib, n, code=None, sym=None):
        import emu
        self.lib, self.n = lib, n
        self.code = code or open(os.path.join(ROOT, 'build', 'mochi.bin'), 'rb').read()
        sym = sym or emu.symbols(os.path.join(ROOT, 'build', 'mochi.o'))
        base = 0
        self.buf = C.create_string_buffer(self.code, len(self.code))
        a = C.addressof(self.buf)
        at = sym['LEVELTAB'] - base + 32 * n
        gw, self.gh, self.w, self.h, data, objs, sx, sy, nb, no = \
            struct.unpack_from('<4H2I4H', self.code, at)
        bmap, blocks = pack.decode(self.code[data:data + 20000], gw, (self.gh + 3) // 4)
        self.map = bmap.astype(np.uint16)
        self.blocks = np.frombuffer(blocks, np.int8).copy()
        self.start = (sx, sy)
        self.berries = nb
        self.objs = [struct.unpack_from('<3H', self.code, objs + 8 * i) for i in range(no)]
        self.args = [C.c_void_p(a + sym['KCONST']), C.c_void_p(a + sym['TILTTAB']),
                     C.c_void_p(a + sym['UNIT']), C.c_void_p(self.map.ctypes.data),
                     C.c_void_p(self.blocks.ctypes.data),
                     C.c_void_p(a + objs), gw, self.gh, self.w, no]
        self.gw = gw
        self.unit = struct.unpack_from('<48f', self.code, sym['UNIT'])
        self.use()

    def use(self):
        self.lib.setup(*self.args)

    def samples(self):
        """The field at the samples (pixels / 4)"""
        m = self.map & 0x7FFF
        b = self.blocks.reshape(-1, 4, 8)
        return b[m].transpose(0, 2, 1, 3).reshape(m.shape[0] * 4, -1)

    def begin(self, mass=2.0, at=None):
        s = State()
        f = np.float32
        r = f(np.sqrt(f(mass)) * f(6.5))
        sx, sy = at or self.start
        for k in range(NP):
            s.px[k] = s.ox[k] = f(f(sx) + f(f(self.unit[2 * k]) * r))
            s.py[k] = s.oy[k] = f(f(sy) + f(f(self.unit[2 * k + 1]) * r))
        s.r, s.mass, s.gny, s.cs, s.air = r, mass, -1, 1, 99
        return s

    def distances(self):
        """Pixels / 8 to the flower through the air, from each 8-pixel cell"""
        q = self.samples()[:self.h // 8, :self.w // 8]
        free = q > 16
        d = np.full(free.shape, -1, np.int32)
        gx, gy = next((x, y) for t, x, y in self.objs if t == 4)
        todo = collections.deque([((gy - 20) // 8, gx // 8)])
        d[todo[0]] = 0
        while todo:
            j, i = todo.popleft()
            for a, b in ((j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)):
                if 0 <= a < d.shape[0] and 0 <= b < d.shape[1] and free[a, b] and d[a, b] < 0:
                    d[a, b] = d[j, i] + 1
                    todo.append((a, b))
        return d

    def find(self, tries=3000000, more=3, seed=1, steps=60 * 400, mass=2.0, at=None,
             ahead=0, nodes=400000):
        self.use()
        if not hasattr(self, 'dist'):
            self.dist = self.distances()
        d = self.dist
        s = self.begin(mass, at)
        target = -1
        if ahead:                       # That much nearer is enough
            for _ in range(60):         # (first it falls to the ground)
                self.lib.mochi_step(C.byref(s), 0)
            s.idle = 0
            here = int(d[min(int(s.cy) // 8, d.shape[0] - 1), int(s.cx) // 8])
            if here < 0 or s.event:
                return None, 0, (int(s.cx), int(s.cy)), 0
            target = max(2, here - ahead)
        out = (C.c_uint8 * steps)()
        far, n_try, xy = C.c_int(), C.c_int(), (C.c_float * 2)()
        n = self.lib.mochi_search(C.byref(s), d.ctypes.data_as(C.c_void_p), d.shape[1], d.shape[0], tries,
                            nodes, more, out, steps, C.byref(far), C.byref(n_try), xy, seed, target)
        return bytes(out[:n]), far.value, (int(xy[0]), int(xy[1])), n_try.value

    def replay(self, keys):
        """-> the states every 6 steps, the last state"""
        self.use()
        s = self.begin()
        tr = []
        for i, k in enumerate(keys):
            self.lib.mochi_step(C.byref(s), k)
            if i % 6 == 0:
                tr.append((s.cx, s.cy, s.r, s.air, s.charge))
        return tr, s


def traps(L, masses=(2, 9, 22), every=96, tries=60000, ahead=110):
    """From the ground everywhere (each floor of each column where a Mochi
    of that mass fits), is there a way on? -> [(mass, x, y, tries)] of
    those where none was found, and the hardest ones"""
    q = L.samples()
    bad, hard = [], []
    for m in masses:
        r = 6.5 * m ** 0.5
        for x in range(96, L.w - 64, every):
            col = q[:L.h // 8, x // 8]
            top = None
            for j in range(1, len(col)):
                if col[j - 1] > 0 and top is None:
                    top = j - 1
                if col[j] <= 0 and top is not None:
                    y = max(0, int(j - r / 8 - 1))  # (not in a wall)
                    if (j - top) * 8 > 2 * r + 10 and \
                            q[y, int(x - r) // 8] > 0 and q[y, int(x + r) // 8 + 1] > 0:
                        got, far, xy, n = L.find(tries, 0, 1, 3600, m, (x, j * 8 - r - 3), ahead, 30000)
                        if got is not None:
                            (hard if got else bad).append((m, x, j * 8, n))
                    top = None
    return bad, sorted(hard, key=lambda h: -h[3])[:5]


def runs(keys):
    out = []
    for k in keys:
        if out and out[-1][0] == k:
            out[-1][1] += 1
        else:
            out.append([k, 1])
    return out


def main():
    lib = library()
    import emu
    sym = emu.symbols(os.path.join(ROOT, 'build', 'mochi.o'))
    code = open(os.path.join(ROOT, 'build', 'mochi.bin'), 'rb').read()
    nl = int(os.environ.get('NLEVELS', 0)) or len(__import__('levels').LEVELS)
    which = [int(a) - 1 for a in sys.argv[1:] if a[0] != '-'] or range(nl)
    routes = json.load(open(ROUTES)) if os.path.exists(ROUTES) else {}
    bad = 0
    for n in which:
        L = Level(lib, n, code, sym)
        if '--traps' in sys.argv:
            b, hard = traps(L)
            print(f'level {n + 1}: no way on from (mass, x, y, tries):', b or 'nowhere', '\n  hardest:', hard, flush=True)
            bad |= bool(b)
            continue
        keys, far, xy, tries = L.find()
        if not keys:
            bad = 1
            print(f'level {n + 1}: NO WAY FOUND, best {far} from the flower, at {xy}', flush=True)
            continue
        tr, s = L.replay(keys)
        assert s.event == 1
        eaten = sum(bin(v).count('1') for v in s.taken)
        air = sum(1 for t in tr if t[3] > 3) / len(tr)
        jumps = sum(1 for a, b in zip(runs(keys), runs(keys)[1:]) if a[0] & 4 and not b[0] & 4)
        print(f'level {n + 1}: {len(keys) / 60:.0f} s, {eaten} of {L.berries} berries, in the air '
              f'{100 * air:.0f}% of the time, {jumps} jumps ({tries} tries)', flush=True)
        routes[str(n + 1)] = runs(keys)
    if '--traps' in sys.argv:
        return bad
    with open(ROUTES, 'w') as f:
        json.dump(routes, f, separators=(',', ':'))
        f.write('\n')
    return bad


if __name__ == '__main__':
    sys.exit(main())
