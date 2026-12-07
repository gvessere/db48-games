#!/usr/bin/env python3
"""Build every game into dist/, the files attached to a GitHub release.

  python3 build.py                  # build all games
  python3 build.py --test           # build, then run every game's tests
  python3 build.py chess            # only some games

A game is any folder with tools/build.py. Each game gives two files in
dist/: <Game>.48s and <Game>_src.txt. See tools/gamebuild.py for what
they are. --test runs each game's tests twice: as on the DM42n (whose
addresses the DM32 shares) and as on the original DM42.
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


MODELS = ['dm42n', 'dm42']     # CALC_MODEL for the emulators in tests/


def run(cmd, cwd, model=None):
    shown = ['python3' if c == sys.executable else
             os.path.relpath(c, ROOT) if c.startswith(ROOT) else c for c in cmd]
    env = dict(os.environ)
    if model:
        env['CALC_MODEL'] = model
        shown.insert(0, f'CALC_MODEL={model}')
    print('$', ' '.join(shown), flush=True)
    subprocess.run(cmd, cwd=cwd, check=True, env=env)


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
            for model in MODELS:
                for t in sorted(glob.glob(os.path.join(groot, 'tests',
                                                       'test_*.py'))):
                    run([sys.executable, t], groot, model)
    print('dist/: ' + '  '.join(sorted(os.listdir(dist))))


if __name__ == '__main__':
    main()
