#!/usr/bin/env python3
"""Build Go: the release files in dist/ and the test program in build/.
Regenerates src/data.s first (tools/gendata.py)."""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402

C = '../../common/'
GAME = gamebuild.Game(
    name='Go9', var='Go9', root=os.path.dirname(HERE),
    sources=[C + 'vars.s', 'head.s', C + 'sys.s', 'game.s', 'engine.s', 'search.s',
             'ui.s', 'players.s', 'records.s', C + 'gfx.s', 'data.s'],
    version='0.1')

if __name__ == '__main__':
    subprocess.check_call([sys.executable, os.path.join(HERE, 'gendata.py')])
    gamebuild.main(GAME)
