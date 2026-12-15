#!/usr/bin/env python3
# One level with the test player: python3 play_level.py N (1..4)
from bot import *
n = int(sys.argv[1]) - 1
g = load()
st = {}


def watch(g):
    if g.word(O['U_GOALT']) > 0 and 'done' not in st:
        st['done'] = (g.word(O['U_EATEN']), g.word(O['U_BERRIES']), g.word(O['U_TICKS']) // 60)


play(g, max_s=300, on_frame=watch, log=True, stop=lambda: 'done' in st, level=n)
g.save(os.path.join(BUILD, f'end{n + 1}.png'), 1)
print('level', n + 1, st.get('done', 'NOT FINISHED'), 'at x', int(blob(g)['x']))
