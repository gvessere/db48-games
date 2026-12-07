#!/usr/bin/env python3
"""Build Tetris: the release files in dist/ and the test binary in build/.

  python3 tools/build.py                 # all models
  python3 tools/build.py --model dm42    # only the original DM42

See tools/gamebuild.py at the top of the repository for the files it makes.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import gamebuild                    # noqa: E402


def compact(src):
    """Comments kept, spacing squeezed: small enough for ASM on the
    calculator, and still readable."""
    out = []
    for line in src.split('\n'):
        if '@' in line and '"' not in line:
            c, _, com = line.partition('@')
            c = re.sub(r'\s+', ' ', c).rstrip()
            line = (c + ' @' + com.rstrip()) if c.strip() else '@' + com.rstrip()
        else:
            line = re.sub(r'(?<=\S)\s{2,}', ' ', line.rstrip())
            line = re.sub(r'^\s+', ' ', line)
        out.append(line)
    text = '\n'.join(out)
    for bad in ('cbz', 'cbnz', 'it hi'):     # forms the calculator's ASM rejects
        if bad in text:
            gamebuild.fail(f'{bad} is not accepted by the calculator\'s ASM')
    return text


GAME = gamebuild.Game(
    name='Tetris', var='TETRIS', root=os.path.dirname(HERE),
    sources=['tetris.s', 'data.s'], compact=compact,
    notes=['Press . to switch between the upright and turned views; F1 on the',
           'start screen opens the setup (keys for each view, SRS or Classic, IRS).',
           'Settings and best score are stored in TetrisCfg when you quit.'])

if __name__ == '__main__':
    gamebuild.main(GAME)
