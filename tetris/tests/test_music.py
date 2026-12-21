#!/usr/bin/env python3
# Intro music: the theme plays on the start screen with the right rhythm,
# a key silences it at once, nothing plays during the game, and the MUSIC
# line of the setup screen turns it off and is saved in TetrisData.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu import *
BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'tetris.bin')
ok = True
def check(what, good, detail=''):
    global ok
    ok &= bool(good)
    print(f"{'ok  ' if good else 'FAIL'} {what} {detail}")

sim = Sim(press(10000, 13) + press(14000, 33), maxtime=17000, binfile=BIN)
sim.run()
tones = getattr(sim, 'tones', [])
notes = [(t, f) for t, f in tones if f and t < 10000]
first = [f for t, f in notes[:7]]
check("opening notes E B C D C B A", first == [659, 494, 523, 587, 523, 494, 440], first)
gaps = [round(b[0] - a[0]) for a, b in zip(notes, notes[1:])][:6]
check("rhythm (ms)", all(abs(g - w) < 15 for g, w in zip(gaps, [380, 190, 190, 380, 190, 190])), gaps)
after = [(t, f) for t, f in tones if t >= 10000]
check("silenced by ENTER", after and after[0][1] == 0 and after[0][0] < 10010, after[:1])
check("quiet during the game", not [1 for t, f in after if f and t < 13000 and f < 1000])

s = press(1300, 38) + press(1400, 18) + press(1500, 13) + press(1700, 33) + press(4000, 13) + press(5000, 33)
sim = Sim(s, maxtime=8000, binfile=BIN)
sim.run()
muted = [1 for t, f in getattr(sim, 'tones', []) if f and 1700 < t < 4000]
check("MUSIC OFF: no notes", not muted)
cfg = getattr(sim, 'cfg', None)
check("mute saved in TetrisData", cfg and cfg[1] & 4, cfg and cfg[1])
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
