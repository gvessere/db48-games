#!/usr/bin/env python3
"""Build Chess: the release files in dist/ and the test programs in build/.

  python3 tools/build.py                 # dist/Chess.48s and the rest
  python3 tools/build.py --name MyChess  # another RPL variable name

See tools/gamebuild.py at the top of the repository for the files it makes.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402

GAME = gamebuild.Game(
    name='Chess', var='Chess', root=os.path.dirname(HERE),
    sources=['head.s', 'engine.s', 'evaldata.s', 'ui.s', 'players.s',
             'history.s', 'save.s', 'data.s', 'end.s'],
    symbols=('DMCP', 'SDB'))

if __name__ == '__main__':
    gamebuild.main(GAME)
