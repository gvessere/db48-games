#!/usr/bin/env python3
# Sound: the title tune, the level start jingle, the level tune and the
# jump effect reach the beeper with the right notes; 0 mutes and unmutes;
# little time left speeds the music up; pausing silences the beeper; the
# sound setting is stored in BoltData.
import os
import sys
from emu import *
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
import music                        # noqa: E402

c = Checks()
g = load()


def heard():
    return [round(f) for t, f in g.buzz if f]


def tune(name, k=6):
    return [round(music.freq_mhz(n) / 1000) for n, d in dict(music.TUNES)[name][0] if n][:k]


g.run(ms=3000)
c("title tune", heard()[:6] == tune('MUS_TITLE'), heard()[:6])
g.buzz.clear()
g.tap(10, K['ENTER'])
g.run(ms=1900)
c("level start jingle", heard()[:4] == tune('MUS_START', 4), heard())
g.buzz.clear()
g.run(ms=2500)
level = tune('MUS_MAIN', 10)
c("level tune", any(heard()[i:i + 5] == level[1:6] for i in range(4)), heard()[:8])
clear_objs(g)
g.buzz.clear()
g.held = [K['K8']]
g.queue.append(K['K8'])
g.run(frames=8)
g.held = []
g.queue.append(0)
jump = [round(music.freq_mhz(n) / 1000) for n, d in music.SFX['JUMP'][0]]
c("jump effect", heard()[:3] == jump, heard()[:3])
g.run(frames=60)
g.buzz.clear()
g.tap(0, 34)
g.run(frames=60)
c("0 mutes", g.word(U_SND) == 0 and not heard(), g.buzz)
g.buzz.clear()
g.tap(0, 34)
g.run(frames=60)
c("0 again: sound back", g.word(U_SND) == 1 and heard())
w(g, U_TIME, 101)
w(g, U_TTICK, 1)
g.run(frames=20)
c("100 time left: faster music", g.word(U_HURRY) == 1)
g.tap(0, K['RS'])
g.run(frames=3)
c("pause: silent", g.buzz[-1][1] == 0 and g.idle, g.buzz[-1:])
g.tap(0, K['EXIT'])
g.run(ms=500)
g.tap(0, 34)                                # Mute on the title screen
g.run(ms=500)
g.tap(0, K['EXIT'])
g.run(ms=500)
c("sound setting stored in BoltData", g.done and
  g.rvars.get('BoltData', b'\x01' * 8)[4:8] == bytes(4), g.rvars)
c.done()
