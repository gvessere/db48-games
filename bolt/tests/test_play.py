#!/usr/bin/env python3
# Whole game: the test player clears level 1-1 on its own, and, unable to
# be hurt, gets through all three levels to the end screen. The display
# always shows what the program has in its screen buffer.
from bot import *

c = Checks()
g = load()
ev = play(g, maxframes=3000)
c("level 1-1 cleared by the test player", any(e[1] >= 1 for e in ev), ev[:4])

g = load()
ev = play(g, maxframes=12000, god=True)
levels_seen = sorted({e[1] for e in ev})
c("all three levels played, then the end", levels_seen == [0, 1, 2, 3], levels_seen)
c("fort reached in each level", {e[1] for e in ev if e[3] == 4} >= {0, 1, 2}, ev)
c("score counted", g.word(U_SCORE) > 30000, g.word(U_SCORE))
c("display = screen buffer on every frame", g.mismatch == 0, g.mismatch)
c("stack under 3.5 KB", 0x20080000 - g.minsp < 3584, 0x20080000 - g.minsp)
g.save(os.path.join(BUILD, 'end.png'), 1)
g.tap(10, K['ENTER'])
g.run(ms=1000)
g.tap(10, K['EXIT'])
g.run(ms=1000)
saved = g.rvars.get('BoltData', bytes(8))
c("quits, storing the best score in BoltData",
  g.done and int.from_bytes(saved[0:4], 'little') > 30000, g.rvars)
c.done()
