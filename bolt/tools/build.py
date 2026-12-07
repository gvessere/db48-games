#!/usr/bin/env python3
"""Build Bolt: the release files in dist/ and the test binary in build/.

  python3 tools/build.py                 # all models
  python3 tools/build.py --model dm42    # only the original DM42

Run tools/gendata.py first if art.py, levels.py or music.py changed (it
writes src/data.s). See tools/gamebuild.py at the top of the repository
for the files it makes.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
sys.path.insert(0, HERE)
import gamebuild                    # noqa: E402
from minify import minify           # noqa: E402

GAME = gamebuild.Game(
    name='Bolt', var='Bolt', root=os.path.dirname(HERE),
    sources=['head.s', 'play.s', 'objs.s', 'draw.s', 'screens.s', 'sound.s',
             'data.s'],
    compact=minify, symbols=('DMCP', 'SDB'),
    compact_note='If ASM runs out of memory, use the BoltB file.',
    notes=['4 6 run, 8 + ENTER jump, R/S pause, 0 sound. Best score in BoltBest,',
           'sound setting in BoltSound.'])

if __name__ == '__main__':
    gamebuild.main(GAME)
