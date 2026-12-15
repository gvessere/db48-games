#!/usr/bin/env python3
# Whole game: the test player gets through the four levels.
from bot import *
import time

c = Checks()
g = load()
seen = []
state = {'lv': -1}


def watch(g):
    """Each time the flower is reached: note the level; on the clear
    screen, press ENTER now and then until the next level starts"""
    gt = g.word(O['U_GOALT'])
    if gt > 0 and state.get('gt', 0) == 0:
        lv = g.word(O['U_LEVEL'])
        seen.append((lv, g.word(O['U_EATEN']), g.word(O['U_BERRIES']),
                     g.word(O['U_TICKS']) // 60))
        print('level', lv + 1, 'done:', seen[-1][1], '/', seen[-1][2], 'berries in',
              seen[-1][3], 's', flush=True)
    state['gt'] = gt
    if g.word(O['U_RESULT']) == 1:
        state['wait'] = state.get('wait', 0) + 1
        if state['wait'] == 30:
            g.save(os.path.join(BUILD, f'clear{g.word(O["U_LEVEL"]) + 1}.png'), 1)
        if state['wait'] % 40 == 0:
            g.tap(10, K['ENTER'])
    else:
        state['wait'] = 0


t0 = time.time()
play(g, max_s=900, on_frame=watch, log=True, stop=lambda: len(seen) == 4)
print('wall', int(time.time() - t0), 's')
c("four levels finished", [s[0] for s in seen] == [0, 1, 2, 3], seen)
c("display = screen buffer on every frame", g.mismatch == 0, g.mismatch)
c("stack under 3.5 KB", 0x20080000 - g.minsp < 3584, 0x20080000 - g.minsp)
c.done()
