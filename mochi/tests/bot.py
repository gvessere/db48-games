#!/usr/bin/env python3
"""A test player: it keeps the world tilted to the right, jumps over
urchins and out of places where it gets stuck, and presses ENTER on the
screens between levels. play(g) returns what happened, level by level."""
from emu import *
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
import levels                                   # noqa: E402

_LEVELS = {}


def ground_ahead(lv, x, y, r):
    """Distance to the first sharp rise of the ground ahead (more than 18
    pixels over 24, up to 200 pixels ahead, within 100 pixels above the
    blob's bottom): a step to jump onto (None if none)"""
    if lv not in _LEVELS:
        _LEVELS[lv] = levels.LEVELS[lv]().finish()
    L = _LEVELS[lv]
    y0 = int(y + r) - 100

    def top(xx):
        if not 0 <= xx < L.w:
            return None
        col = L.solid[y0:int(y + r) + 30, xx]
        ys = col.nonzero()[0]
        return y0 + ys[0] if len(ys) else None
    for dx in range(8, 201, 4):
        a, b = top(int(x + dx)), top(int(x + dx + 24))
        if a is not None and b is not None and a - b > 18:
            return dx + 12
    return None


def objects(g):
    base = g.word(O['U_OBJ'], False) - CODE
    n = g.word(O['U_NOBJ'])
    out = []
    for k in range(n):
        t, x, y = struct.unpack('<HHH', g.code[base + 8 * k:base + 8 * k + 6])
        out.append((t, x, y))
    return out


def play(g, max_s=400, god=False, on_frame=None, log=False, stop=None, level=None):
    """Play from the title; -> list of (level, eaten, berries, seconds,
    hurts) for each level finished"""
    if level is None:
        g.run(ms=300)
        g.tap(10, K['ENTER'])
        g.run(ms=2200)
        level = 0
    else:
        goto_level(g, level)
    done, hurts = [], 0
    last_x, stuck_t, jumping, backoff = None, 0, 0, 0
    t = 0
    prev_hurt = 0
    while t < max_s * 1000 and not g.done:
        g.run(ms=50)
        t += 50
        if on_frame:
            on_frame(g)
        if stop and stop():
            break
        if g.word(O['U_RESULT']) == 1 or g.word(O['U_GOALT']) > 0:
            g.held = []                     # The flower: the clear screen
            continue
        lv = g.word(O['U_LEVEL'])
        if lv != level:                     # A new level started
            level = lv
            last_x, stuck_t = None, 0
        if god:
            w(g, O['U_HURT'], 30)
        h = g.word(O['U_HURT'])
        if h > prev_hurt:
            hurts += 1
        prev_hurt = h
        b = blob(g)
        if jumping:
            jumping -= 50
            if jumping <= 0:
                g.held = [K['K6']]
            continue
        if backoff > 0:                     # Backing up for a run-up
            backoff -= 50
            g.held = [K['K4']] if backoff > 700 else [K['K6']]
            continue
        g.held = [K['K6']]
        ahead = [(x - b['x'], y - b['y']) for tp, x, y in objects(g)
                 if tp == 2 and 10 < x - b['x'] < 70 + 8 * abs(b['vx']) and abs(y - b['y']) < 50]
        if last_x is None or b['x'] > last_x + 12:
            last_x, stuck_t = b['x'], t
        step = ground_ahead(level, b['x'], b['y'], b['r'])
        climb = step is not None and 95 + 8 * b['vx'] > step > 65 + 8 * b['vx'] and b['vx'] > 1.5
        if t - stuck_t > 1500 and b['air'] == 0:
            backoff = 1800 if b['x'] > 300 else 0
            stuck_t = t
            if log:
                print('back', int(b['x']), int(b['y']))
            continue
        if (ahead and b['air'] == 0) or (climb and b['air'] == 0):
            g.held = [K['K6'], K['K8']]     # Squash, then let go
            jumping = 300
            stuck_t = t
            if log:
                print('jump', 'urchin' if ahead else 'step' if climb else 'stuck',
                      int(b['x']), int(b['y']))
    if log:
        print('stopped at', t / 1000, 's: program ended' if g.done else '')
    return done
