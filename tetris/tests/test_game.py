#!/usr/bin/env python3
# A whole session: switch views on the start screen and mid-drop, play with
# random keys in both views, end the game, check the settings and best score
# (TetrisData) are stored once on quit and that partial screen updates never leave stale lines.
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'tetris.bin')

s = press(1500, 35) + press(2500, 35) + press(3000, 13)
r = random.Random(9); t = 3500; view = 0
up = [24, 26, 20, 25, 30, 13]          # 4 6 move, 8 right, 5 left, 2 soft, ENTER
turned = [19, 29, 24, 23, 13]          # 7 1 move, 4 rotate, down soft, ENTER
while t < 40000:
    if r.random() < 0.08:
        s += press(t, 35); view ^= 1; t += 300; continue
    k = r.choice(turned if view else up); d = r.choice([30, 100, 400])
    s += press(t, k, d); t += d + r.choice([50, 200, 600])
for i in range(40):                    # Hard drops until the game is over
    s += press(41000 + 150 * i, 13, 30)
s += press(52000, 33)                  # EXIT on the game over screen
sim = Sim(s, maxtime=70000, binfile=BIN, best=0)
res = sim.run()
stores = [e for e in sim.evals if 'STO' in e]
print(res, "| bad line headers", sim.hdr_bad, "| stale lines", getattr(sim, 'stale', 0),
      "| best stored", (getattr(sim, "cfg", None) or [None])[0], "| STO calls", len(stores))
ok = res.startswith('returned') and sim.hdr_bad == 0 and not getattr(sim, 'stale', 0) and len(stores) == 1 \
    and getattr(sim, 'redraws', 0) == 1     # 0 FREEZE: DB48x redraws
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
