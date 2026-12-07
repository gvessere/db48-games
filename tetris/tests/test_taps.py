#!/usr/bin/env python3
# Quick taps on the rotate key, 120 to 260 ms apart, each held 45 to 90 ms:
# every tap must turn the piece exactly once (counted in quarter turns).
import os, random, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'tetris.bin')

turns = [0]; last = [None]
def poke(sim):
    r11 = sim.mu.reg_read(UC_ARM_REG_R11)
    if 0x20000000 <= r11 < 0x20100000:
        act, = struct.unpack('<i', bytes(sim.mu.mem_read(r11 + 448, 4)))
        pc, rot = struct.unpack('<ii', bytes(sim.mu.mem_read(r11 + 412, 8)))
        if act:
            if last[0] and last[0][0] == pc and last[0][1] != rot:
                turns[0] += (rot - last[0][1]) % 4
            last[0] = (pc, rot)
r = random.Random(1); t = 2000.0; s = press(1500, 13); taps = 0
while taps < 60:
    t += r.uniform(120, 260)
    s += press(t, 20, r.uniform(45, 90)); taps += 1
s += press(t + 1000, 33)
res = Sim(s, maxtime=t + 5000, binfile=BIN, poke=poke).run()
print(res, "| taps", taps, "| quarter turns", turns[0])
ok = res.startswith('returned') and turns[0] == taps
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
