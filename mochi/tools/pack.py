"""The levels' ground, packed: a map of blocks and the blocks of 8 x 4
samples (see blob.s), about 6 times smaller. The game unpacks a level when
it starts (unpack_level in src/unpack.s, the same as decode here).

An adaptive binary range coder (as LZMA's): each yes/no question has its
own probability, 11 bits, moved 1/16 of the way at each answer. The map
goes line by line; for each block:
  ice?                      (asked by the ice of the block to its left)
  the same as on the left?  (by whether the last one was)
  the same as above?
  a new one? If so, its 32 samples follow; else its number, 9 bits.
Each sample is guessed from the ones on its left (L), above (U) and above
left (C): L + U - C, kept between L and U. The error, modulo 128, is 7
questions, from the top bit down, by the bits before and by how rough it
is there (|L - C| + |U - C|, in 8 ranges).
"""
import numpy as np

TOP = 1 << 24
ROUGH = 8
# Probabilities: ice 2, left 2, up 2, new 1 (at 0..7), number 512, samples 8 x 128
P_ICE, P_LEFT, P_UP, P_NEW, P_NUM, P_SAMPLE = 0, 2, 4, 6, 8, 520
NPROB = P_SAMPLE + 128 * ROUGH
SHIFT = 4


class Encoder:
    def __init__(self):
        self.p = [1024] * NPROB
        self.low, self.range = 0, 0xFFFFFFFF
        self.cache, self.n, self.out = 0, 1, bytearray()

    def bit(self, i, b):
        bound = (self.range >> 11) * self.p[i]
        if b:
            self.low += bound
            self.range -= bound
            self.p[i] -= self.p[i] >> SHIFT
        else:
            self.range = bound
            self.p[i] += (2048 - self.p[i]) >> SHIFT
        while self.range < TOP:
            self.range = self.range << 8 & 0xFFFFFFFF
            self.shift()
        return b

    def shift(self):
        if self.low < 0xFF000000 or self.low > 0xFFFFFFFF:
            c = self.low >> 32
            while self.n:
                self.out.append(self.cache + c & 255)
                self.cache = 255
                self.n -= 1
            self.cache = self.low >> 24 & 255
        self.n += 1
        self.low = (self.low & 0xFFFFFF) << 8

    def end(self):
        for _ in range(5):
            self.shift()
        return bytes(self.out[1:])      # (the first is always 0)


class Decoder:
    def __init__(self, data):
        self.p = [1024] * NPROB
        self.data, self.at = data, 4
        self.code, self.range = int.from_bytes(data[:4], 'big'), 0xFFFFFFFF

    def bit(self, i, _=None):
        bound = (self.range >> 11) * self.p[i]
        if self.code < bound:
            self.range = bound
            self.p[i] += (2048 - self.p[i]) >> SHIFT
            b = 0
        else:
            self.code -= bound
            self.range -= bound
            self.p[i] -= self.p[i] >> SHIFT
            b = 1
        if self.range < TOP:
            self.range = self.range << 8 & 0xFFFFFFFF
            self.code = (self.code << 8 | self.data[self.at]) & 0xFFFFFFFF
            self.at += 1
        return b


def tree(c, base, n, v=0):
    """n bits, from the top one, each asked by those before"""
    m = 1
    for k in range(n - 1, -1, -1):
        m = 2 * m + c.bit(base + m, v >> k & 1)
    return m - (1 << n)


def rough(a, b, c):
    r = abs(a - c) + abs(b - c)
    return min(ROUGH - 1, (r + 7) >> 3)


def walk(c, bw, bh, bmap=None, field=None):
    """Code (field and bmap given) or decode: -> map, blocks"""
    f = np.zeros((bh * 4, bw * 8), np.int32) if field is None else field.astype(np.int32)
    out = np.zeros((bh, bw), np.int32)
    where = []                          # Where each block came first
    same = 0
    enc = bmap is not None
    f = f.tolist()
    for y in range(bh):
        for x in range(bw):
            left = int(out[y, x - 1]) if x else 0
            up = int(out[y - 1, x]) if y else 0
            corner = int(out[y - 1, x - 1]) if x and y else 0
            v = int(bmap[y, x]) if enc else 0
            n = v & 0x7FFF
            ice = c.bit(P_ICE + (left >> 15), v >> 15)
            left, up, corner = left & 0x7FFF, up & 0x7FFF, corner & 0x7FFF
            same = c.bit(P_LEFT + same, int(n == left and len(where) > 0))
            if same:
                n = left
            elif c.bit(P_UP + (up == corner), int(n == up and y > 0)):
                n = up
            elif c.bit(P_NEW, int(n == len(where))):
                n = len(where)
                where.append((x, y))
                for j in range(y * 4, y * 4 + 4):
                    for i in range(x * 8, x * 8 + 8):
                        L = f[j][i - 1] if i else 48
                        U = f[j - 1][i] if j else L
                        C = f[j - 1][i - 1] if i and j else U
                        g = min(max(L, U), max(min(L, U), L + U - C))
                        e = tree(c, P_SAMPLE + 128 * rough(L, U, C), 7, f[j][i] - g & 127)
                        f[j][i] = ((g + e) + 64 & 127) - 64
            else:
                n = tree(c, P_NUM, 9, n)
            out[y, x] = n | ice << 15
            a, b = where[n]
            if not enc and (a, b) != (x, y):    # (its samples, as neighbours)
                for j in range(4):
                    f[y * 4 + j][x * 8:x * 8 + 8] = f[b * 4 + j][a * 8:a * 8 + 8]
    blocks = b''.join(np.array([r[a * 8:a * 8 + 8] for r in f[b * 4:b * 4 + 4]], np.int8).tobytes()
                      for a, b in where)
    return out, blocks


def encode(bmap, field):
    """bmap: numbers in the order of first use (bit 15: ice)"""
    e = Encoder()
    walk(e, bmap.shape[1], bmap.shape[0], bmap, field)
    data = e.end()
    m, b = walk(Decoder(data + bytes(8)), bmap.shape[1], bmap.shape[0])
    assert (m == bmap).all()
    return data, b


def decode(data, bw, bh):
    return walk(Decoder(data), bw, bh)
