#!/usr/bin/env python3
# From level to level: at the flower, the score of the level, then the
# next one; after the last, the end and the title.
from test_routes import *

c = Checks()
there, _, eaten, _, g = follow(0)
c('level 1 done', there)
g.held = []
g.run(ms=5000)
c('its berries count in the score', g.word(O['U_SCORE']) >= 100 * eaten, g.word(O['U_SCORE']))
g.save(os.path.join(BUILD, 'clear1.png'), 1)
g.tap(0, K['ENTER'])
g.run(ms=4000)
c('then level 2', g.word(O['U_LEVEL']) == 1 and g.word(O['U_RESULT']) == 0 and blobs(g)[0]['x'] < 400,
  g.word(O['U_LEVEL']))
there, _, _, _, g = follow(len(ROUTES) - 1)
c('last level done', there)
best = g.word(O['U_SCORE'])
g.run(ms=5000)
g.tap(0, K['ENTER'])
g.run(ms=3000)
g.save(os.path.join(BUILD, 'the_end.png'), 1)
c('the end: the best score is kept', g.word(O['U_BEST']) >= g.word(O['U_SCORE']) > best,
  (g.word(O['U_BEST']), g.word(O['U_SCORE'])))
c.done()
