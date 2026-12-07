#!/usr/bin/env python3
"""Build Chess: the release files in dist/ and the test binary in build/.

  python3 tools/build.py                 # all models
  python3 tools/build.py --model dm42    # only the original DM42
  python3 tools/build.py --name MyChess  # another RPL variable name

See tools/gamebuild.py at the top of the repository for the files it makes.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
sys.path.insert(0, HERE)
import gamebuild                    # noqa: E402
from minify import minify           # noqa: E402

GAME = gamebuild.Game(
    name='Chess', var='Chess', root=os.path.dirname(HERE),
    sources=['head.s', 'engine.s', 'evaldata.s', 'ui.s', 'players.s',
             'history.s', 'save.s', 'data.s', 'end.s'],
    compact=minify, symbols=('DMCP', 'SDB'),
    compact_note='Assembles with ASM on the DM42n (not tried on other models).',
    notes=['Unfinished game in ChessGame, all games in ChessGames.'])

if __name__ == '__main__':
    gamebuild.main(GAME)
