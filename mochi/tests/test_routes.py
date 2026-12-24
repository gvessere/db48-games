#!/usr/bin/env python3
# Every level can be finished: the keys tools/route.py found for it, played
# step by step on the real program, lead to the flower, unharmed. After a
# change of the levels or the physics: python3 tools/route.py again.
import json

from unicorn import UC_HOOK_CODE

from bot import *

ROUTES = json.load(open(os.path.join(HERE, 'routes.json')))


def follow(n, on_step=None):
    """Play the route of level n (0..): -> reached the flower, steps,
    berries, stung"""
    keys = [k for k, m in ROUTES[str(n + 1)] for _ in range(m)]
    g = load()
    g.run(ms=300)
    g.tap(10, K['ENTER'])
    g.run(ms=100)
    w(g, O['U_LEVEL'], n)
    st = dict(i=0, hurt=False)

    def tick(mu, addr, size, ud):       # At each step: its keys
        i = st['i']
        r11 = g.r11()
        mu.mem_write(r11 + O['U_HELD'], struct.pack('<I', keys[i] if i < len(keys) else 0))
        if on_step:
            on_step(g, i)
        st['i'] = i + 1
    a = CODE + (g.sym['tick'] & ~1)
    g.mu.hook_add(UC_HOOK_CODE, tick, begin=a, end=a)
    g.mu.ctl_flush_tb()                 # (code already run: hooked too)
    t = 0
    while g.word(O['U_GOALT']) == 0 and st['i'] < len(keys) + 30 and not g.done and t < len(keys) + 600:
        g.run(ms=100)
        t += 6
        b = blobs(g)
        st['hurt'] |= not b or bword(g, b[0]['addr'] + O['B_HURT']) > 0
    return g.word(O['U_GOALT']) > 0, st['i'], g.word(O['U_EATEN']), st['hurt'], g


if __name__ == '__main__':
    c = Checks()
    for n in range(len(ROUTES)):
        there, steps, eaten, hurt, g = follow(n)
        c(f'level {n + 1}: the route leads to the flower', there and not hurt,
          f"{steps / 60:.0f} s, {eaten} of {g.word(O['U_BERRIES'])} berries")
        c('display = screen buffer on every frame', g.mismatch == 0, g.mismatch)
        c('stack under 3.5 KB', 0x20080000 - g.minsp < 3584, 0x20080000 - g.minsp)
    c.done()
