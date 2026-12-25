#!/usr/bin/env python3
# Each level's ground, as the game unpacks it, against the level designed.
from bot import *
import numpy as np

c = Checks()
for n, make in enumerate(levels.LEVELS):
    lv = make()
    q = lv.field()
    g = load()
    g.run(ms=300)
    g.tap(10, K['ENTER'])
    g.run(ms=100)
    w(g, O['U_LEVEL'], n)
    g.run(ms=2300)
    bw, gh = g.word(O['U_GW']), g.word(O['U_GH'])
    m = np.frombuffer(bytes(g.mu.mem_read(g.word(O['U_FIELD'], False), bw * ((gh + 3) // 4) * 2)),
                      '<u2').reshape(-1, bw)
    b = np.frombuffer(bytes(g.mu.mem_read(g.word(O['U_BLK'], False), 32 * (int((m & 0x7FFF).max()) + 1))),
                      np.int8).reshape(-1, 4, 8)
    got = b[m & 0x7FFF].transpose(0, 2, 1, 3).reshape(m.shape[0] * 4, -1)[:q.shape[0], :q.shape[1]]
    c(f'level {n + 1}: the ground', got.shape == q.shape and (got == q).all())
    ice = [[lv.icy(x * 64, y * 32) for x in range(bw)] for y in range(m.shape[0])]
    c(f'level {n + 1}: the ice', (m >> 15 == np.array(ice)).all())
c.done()
