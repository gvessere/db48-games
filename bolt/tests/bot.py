"""A simple player for the tests: always runs right, and jumps at walls,
pits and enemies ahead. With god=True it cannot be hurt, and is lifted out
of pits, so that it gets through every level."""
import os
import sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
import levels                       # noqa: E402
from emu import *                   # noqa: E402,F403

SOLID = (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 14)


def play(g, maxframes=20000, god=False, on_frame=None):
    """Play from the title. Returns the list of changes seen:
    (frame, level, lives, hero state, big)."""
    g.run(ms=300)
    g.tap(10, K['ENTER'])
    jump_t, rest, last, events = 0, 0, None, []
    for f in range(maxframes):
        g.run(frames=1)
        if g.done:
            break
        lv = g.word(U_LEVEL)
        L = levels.LEVELS[min(lv, len(levels.LEVELS) - 1)]
        h = hero(g)
        st, big = h['state'], h['big']
        key = (lv, g.word(U_LIVES), st, big)
        if key != last:
            events.append((g.nframes,) + key)
            last = key
        if on_frame:
            on_frame(g)
        if f > 200 and (g.word(U_LIVES) == 0 or lv >= len(levels.LEVELS)):
            break
        tall = 32 if big else 16
        feet = int((h['y'] + tall - 1) // 16)
        col = int((h['x'] + 8) // 16)

        def solid(c, r):
            if c < 0 or c >= L.w:
                return True
            return 0 <= r <= 13 and L.m[r][c] in SOLID
        want = False
        for dc in (1, 2):
            c = col + dc
            if any(solid(c, r) for r in range(feet - tall // 16 + 1, feet + 1)):
                want = True
            if not any(solid(c, r) for r in range(feet + 1, 14)):
                want = True
        for o in objs(g):
            if o['type'] in (1, 2, 3) and 0 < o['x'] - h['x'] < 56 and abs(o['y'] - h['y']) < 40:
                want = True
        held = [K['K6']]
        if jump_t > 0 and h['gnd'] and jump_t < 30:
            jump_t = 0
        if jump_t > 0:
            jump_t -= 1
            held.append(K['K8'])
            rest = 6                        # Let go before the next jump
        elif rest > 0:
            rest -= 1
        elif want and h['gnd']:
            jump_t = 36
            held.append(K['K8'])
            g.queue.append(K['K8'])
        g.held = held
        if god and st == 0:
            if h['y'] > 200:
                w(g, HERO + O_Y, 60 * 256)
            w(g, H_INV, 5)
    return events
