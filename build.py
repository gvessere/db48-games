#!/usr/bin/env python3
"""Build every game into dist/, the files attached to a GitHub release.

  python3 build.py                  # build all games
  python3 build.py --test           # build, then run every game's tests
  python3 build.py chess            # only some games

A game is any folder with tools/build.py. Each game gives three files in
dist/: <Game>.48s, <Game>_bin.txt and <Game>_src.txt. See
tools/gamebuild.py for what they are.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))


def games():
    return sorted(d for d in os.listdir(ROOT)
                  if os.path.isfile(os.path.join(ROOT, d, 'tools', 'build.py')))


def run(cmd, cwd):
    shown = ['python3' if c == sys.executable else
             os.path.relpath(c, ROOT) if c.startswith(ROOT) else c for c in cmd]
    print('$', ' '.join(shown), flush=True)
    subprocess.run(cmd, cwd=cwd, check=True)


def main():
    all_games = games()
    ap = argparse.ArgumentParser(description='Build the games for a release.')
    ap.add_argument('games', nargs='*',
                    help=f'games to build (default: all: {" ".join(all_games)})')
    ap.add_argument('--test', action='store_true', help='run the tests too')
    args = ap.parse_args()
    chosen = args.games or all_games
    for g in chosen:
        if g not in all_games:
            ap.error(f'no game {g!r}; games: {" ".join(all_games)}')

    dist = os.path.join(ROOT, 'dist')
    shutil.rmtree(dist, ignore_errors=True)
    for game in chosen:
        groot = os.path.join(ROOT, game)
        run([sys.executable, os.path.join(groot, 'tools', 'build.py'),
             '--out', dist], groot)
        if args.test:
            for t in sorted(glob.glob(os.path.join(groot, 'tests', 'test_*.py'))):
                run([sys.executable, t], groot)
    if args.test:
        run([sys.executable, os.path.join(ROOT, 'tools', 'test_universal.py')],
            ROOT)
    print('dist/: ' + '  '.join(sorted(os.listdir(dist))))


if __name__ == '__main__':
    main()
