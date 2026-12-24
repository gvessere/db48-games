#!/usr/bin/env python3
# Saved state: Mochi reads its best score and sound setting from the data
# object in MochiData, starts from 0, sound on, without one, and stores
# both there when it quits after a change (0 on the title mutes).
import os
import struct
from emu import *

U_BEST, U_SND = 436, 524

c = Checks()
g = load(rvars={'MochiData': struct.pack('<ii', 4321, 0)})
g.run(ms=500)
c("best score read from MochiData", g.word(U_BEST) == 4321, g.word(U_BEST))
c("sound setting read from MochiData", g.word(U_SND) == 0, g.word(U_SND))
g = load()
g.run(ms=500)
c("no MochiData: best score 0", g.word(U_BEST) == 0, g.word(U_BEST))
c("no MochiData: sound on", g.word(U_SND) == 1, g.word(U_SND))
g = load(rvars={'MochiData': b'\x05'})
g.run(ms=500)
c("MochiData too short: the defaults", g.word(U_BEST) == 0 and
  g.word(U_SND) == 1, (g.word(U_BEST), g.word(U_SND)))
g = load(rvars={'MochiData': struct.pack('<ii', 99, 1)})
g.run(ms=500)
g.tap(0, K['K0'])                       # Mute on the title screen
g.run(ms=500)
g.tap(0, K['EXIT'])
g.run(ms=500)
c("quitting stores the sound setting and the best score",
  g.done and g.rvars.get('MochiData') == struct.pack('<ii', 99, 0), g.rvars)
c("and DB48x redraws its screen (0 FREEZE)", g.redraws == [0], g.redraws)
os.environ['CALC_FREE'] = '9000'
g = load()
g.run(ms=500)
c("too little memory: an RPL error, nothing on the stack",
  g.done and g.rpl_error == 'Not enough memory' and not g.rpl, (g.rpl_error, g.rpl))
del os.environ['CALC_FREE']
c.done()
