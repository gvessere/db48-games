#!/usr/bin/env python3
# Saved state: Bolt reads its best score and sound setting from the data
# object in BoltData, and starts from 0, sound on, without one.
import struct
from emu import *

c = Checks()
g = load(rvars={'BoltData': struct.pack('<ii', 4321, 0)})
g.run(ms=500)
c("best score read from BoltData", g.word(U_BEST) == 4321, g.word(U_BEST))
c("sound setting read from BoltData", g.word(U_SND) == 0, g.word(U_SND))
g = load()
g.run(ms=500)
c("no BoltData: best score 0", g.word(U_BEST) == 0, g.word(U_BEST))
c("no BoltData: sound on", g.word(U_SND) == 1, g.word(U_SND))
g = load(rvars={'BoltData': b'\x05'})
g.run(ms=500)
c("BoltData too short: the defaults", g.word(U_BEST) == 0 and
  g.word(U_SND) == 1, (g.word(U_BEST), g.word(U_SND)))
c.done()
