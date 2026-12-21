#!/usr/bin/env python3
# Rotation and settings: an SRS wall kick off the left wall, 180 and
# counter-clockwise turns, IRS on and off, rebinding a key on the setup
# screen, and the settings saved in TetrisData and read back by a new run.
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'tetris.bin')
S_PX, S_PY, S_PIECE, S_ROT, S_KEYS, S_RS, S_IRS = 400, 404, 412, 416, 692, 720, 724

def rd(sim, off):
    r11 = sim.mu.reg_read(UC_ARM_REG_R11)
    return struct.unpack('<i', bytes(sim.mu.mem_read(r11 + off, 4)))[0]
def wr(sim, off, v):
    r11 = sim.mu.reg_read(UC_ARM_REG_R11)
    sim.mu.mem_write(r11 + off, struct.pack('<i', v))
def keys(sim):
    r11 = sim.mu.reg_read(UC_ARM_REG_R11)
    return bytes(sim.mu.mem_read(r11 + S_KEYS, 28))
def run(script, acts, maxtime=8000, cfg=None):
    log = {}; acts = sorted(acts, key=lambda a: a[0])
    def poke(sim):
        while acts and sim.t >= acts[0][0]:
            _, name, f = acts.pop(0); v = f(sim)
            if name: log[name] = v
    sim = Sim(script, maxtime=maxtime, binfile=BIN, poke=poke)
    if cfg: sim.cfg = cfg
    sim.run(); return sim, log
st = lambda s: (rd(s, S_PX), rd(s, S_ROT))
ok = True
def check(what, got, want):
    global ok
    good = got == want; ok &= good
    print(f"{'ok  ' if good else 'FAIL'} {what}: {got}" + ("" if good else f" (want {want})"))

# An I piece turned upright, pushed to the left wall, then turned again:
# SRS tests (0,0), (-1,0) and (+2,0) for R->2; only the last one fits.
def setI(s): wr(s, S_PIECE, 0); wr(s, S_ROT, 0); wr(s, S_PX, 3); wr(s, S_PY, 80)
s = press(1500, 13); acts = [(2000, None, setI)]; t = 2100
s += press(t, 20); acts.append((t + 60, 'cw', st))
for i in range(6): t += 80; s += press(t, 24)
acts.append((t + 60, 'wall', st))
t += 100; s += press(t, 20); acts.append((t + 60, 'kick', st))
t += 100; s += press(t, 21); acts.append((t + 60, '180', st))
t += 100; s += press(t, 19); acts.append((t + 60, 'ccw', st))
s += press(t + 400, 33)
sim, log = run(s, acts)
check("turn right", log['cw'], (3, 1))
check("at the left wall", log['wall'], (-2, 1))
check("wall kick R->2", log['kick'], (0, 2))
check("180 turn", log['180'], (0, 0))
check("turn left", log['ccw'], (0, 3))

# IRS: holding rotate through a hard drop turns the next piece as it appears
for irs, want in ((1, 1), (0, 0)):
    s = press(1500, 13) + [(2300, 'p', 20), (3200, 'r', 20)] + press(2600, 13) + press(3500, 33)
    sim, log = run(s, [(1600, None, lambda x, i=irs: wr(x, S_IRS, i)),
                       (2700, 'new', lambda x: rd(x, S_ROT))])
    check(f"IRS {'on' if irs else 'off'}: new piece rotation", log['new'], want)

# Setup: rotate right on key 3 only, Classic rotation, then play and quit
s = press(1300, 38) + press(1500, 23) + press(1600, 23) + press(1800, 13) + press(2000, 31)
s += press(2200, 17)                                   # no second key
s += sum((press(2300 + 50 * i, 23) for i in range(5)), []) + press(2600, 13)
s += press(2800, 33) + press(3000, 13)
s += press(3500, 20) + press(3800, 31) + press(4500, 33)
sim, log = run(s, [(3400, None, lambda x: wr(x, S_PIECE, 2)),
                   (2700, 'keys', keys), (2700, 'rs', lambda x: rd(x, S_RS)),
                   (3450, 'play', lambda x: rd(x, S_ROT)),
                   (3560, 'key8', lambda x: rd(x, S_ROT)),
                   (3860, 'key3', lambda x: rd(x, S_ROT))])
check("rotate right keys", tuple(log['keys'][4:6]), (31, 0))
check("Classic chosen", log['rs'], 1)
check("8 no longer turns", log['key8'], log['play'])
check("3 turns", log['key3'], (log['play'] + 1) % 4)
saved = getattr(sim, 'cfg', None)
check("settings saved", saved is not None and len(saved) == 9, True)

# A new run reads them back
sim, log = run(press(1500, 13) + press(2500, 33),
               [(1600, 'keys', keys), (1600, 'rs', lambda x: rd(x, S_RS))], cfg=saved)
check("keys read back", log['keys'][4:6], bytes([31, 0]))
check("Classic read back", log['rs'], 1)
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
