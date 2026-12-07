#!/usr/bin/env python3
"""Build Tetris: the release files in dist/ and the test programs in build/.

  python3 tools/build.py

See tools/gamebuild.py at the top of the repository for the files it makes.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402


def check(src):
    """Forms the calculator's ASM rejects."""
    for bad in ('cbz', 'cbnz', 'it hi'):
        if re.search(r'\b' + bad + r'\b', src):
            gamebuild.fail(f'{bad} is not accepted by the calculator\'s ASM')


GAME = gamebuild.Game(
    name='Tetris', var='TETRIS', root=os.path.dirname(HERE),
    sources=['tetris.s', 'data.s'], check=check)

if __name__ == '__main__':
    gamebuild.main(GAME)
