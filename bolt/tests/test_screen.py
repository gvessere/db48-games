#!/usr/bin/env python3
# Screen updates: only the lines that changed are sent, nothing is drawn
# when nothing moves, and the display always matches the screen buffer
# (which starts at an odd address, as on the calculator).
from emu import *

c = Checks()
g = load()
start_level(g)
clear_objs(g)
g.run(frames=5)


def measure(n, held=()):
    g.held = list(held)
    d0, l0 = g.word(U_FRAMES), g.lines_sent
    g.run(frames=n)
    return g.word(U_FRAMES) - d0, g.lines_sent - l0


drawn, sent = measure(120)
c("standing still: few frames drawn", drawn <= 8, drawn)
c("standing still: only the score line", sent <= 16 * drawn, sent)
drawn, sent = measure(40, [K['K6']])
c("walking: about the hero's lines", drawn > 20 and sent / drawn < 24, (drawn, sent))
drawn, sent = measure(200, [K['K6']])
c("scrolling: far fewer than 240 lines a frame", sent / drawn < 100, round(sent / drawn, 1))
c("display = screen buffer", g.mismatch == 0, g.mismatch)
c.done()
