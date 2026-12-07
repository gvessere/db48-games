#!/usr/bin/env python3
# Key handling in both views, with the keyboard behaving at its worst: held
# keys show up again as new presses, and the held-key scan misses now and
# then. A held rotate key must turn the piece once; taps turn it once each.
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'tetris.bin')

def track(view, script):
    seen = []
    def poke(sim):
        r11 = sim.mu.reg_read(UC_ARM_REG_R11)
        if 0x20000000 <= r11 < 0x20100000:
            act, = struct.unpack('<i', bytes(sim.mu.mem_read(r11 + 448, 4)))
            pc, rot = struct.unpack('<ii', bytes(sim.mu.mem_read(r11 + 412, 8)))
            if act and (not seen or seen[-1][1] != (pc, rot)):
                seen.append((int(sim.t), (pc, rot)))
    pre = press(1200, 35) if view == 'turned' else []
    sim = Sim(pre + press(1500, 13) + script + press(20000, 33),
              maxtime=24000, binfile=BIN, poke=poke, ghost=2)
    assert sim.run().startswith('returned')
    return seen

ok = True
for view, rot in (('upright', 20), ('turned', 24)):
    seen = track(view, [(2000, 'p', rot), (12000, 'r', rot)] + press(13000, rot) + press(13300, rot))
    held = sum(1 for (t0, a), (t1, b) in zip(seen, seen[1:]) if a[0] == b[0] and 2100 < t1 < 12000)
    taps = sum(1 for (t0, a), (t1, b) in zip(seen, seen[1:]) if a[0] == b[0] and t1 >= 12000)
    print(f"{view}: extra turns while held {held}, turns from two taps {taps}")
    ok &= held == 0 and taps == 2
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
