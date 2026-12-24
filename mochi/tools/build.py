#!/usr/bin/env python3
"""Build Mochi: the release files in dist/ and the test program in build/.

  python3 tools/build.py

Regenerates src/data.s first (tools/gendata.py: levels, sprites, tunes,
physics constants). See tools/gamebuild.py at the top of the repository
for the files it makes.
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402

GAME = gamebuild.Game(
    name='Mochi', var='Mochi', root=os.path.dirname(HERE),
    sources=['head.s', 'play.s', 'blob.s', 'scratch.s', 'unpack.s', 'draw.s', 'text.s',
             'screens.s', 'sound.s', 'data.s'],
    version='0.1')

if __name__ == '__main__':
    subprocess.check_call([sys.executable, os.path.join(HERE, 'gendata.py')])
    gamebuild.main(GAME)
