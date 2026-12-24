#!/usr/bin/env python3
"""Build Fractal: the release files in dist/ and the test program in build/.
Regenerates src/defs.s and src/data.s first (tools/gendata.py)."""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402

C = '../../common/'
GAME = gamebuild.Game(
    name='Fractal', var='Fractal', root=os.path.dirname(HERE),
    sources=[C + 'vars.s', 'head.s', 'defs.s', C + 'sys.s', C + 'settings.s', 'main.s', 'point.s',
             C + 'gfx.s', 'data.s'],
    version='0.1')

if __name__ == '__main__':
    subprocess.check_call([sys.executable, os.path.join(HERE, 'gendata.py')])
    gamebuild.main(GAME)
