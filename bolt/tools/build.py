#!/usr/bin/env python3
"""Build Bolt: the release files in dist/ and the test programs in build/.

  python3 tools/build.py

Run tools/gendata.py first if art.py, levels.py or music.py changed (it
writes src/data.s). See tools/gamebuild.py at the top of the repository
for the files it makes.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402

GAME = gamebuild.Game(
    name='Bolt', var='Bolt', root=os.path.dirname(HERE),
    sources=['head.s', 'play.s', 'objs.s', 'draw.s', 'screens.s', 'sound.s',
             'data.s'],
    symbols=('DMCP', 'SDB'))

if __name__ == '__main__':
    gamebuild.main(GAME)
