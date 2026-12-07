#!/usr/bin/env python3
"""Build every game into dist/, the files attached to a GitHub release.

  python3 build.py                  # build all games
  python3 build.py --test           # build, then run every game's tests
  python3 build.py chess            # only some games
  python3 build.py --version v1.2   # name the zips (default: git describe)

A game is any folder with tools/build.py. Each game's files go to
dist/<game>/ and into dist/<Game>-<version>.zip. See tools/gamebuild.py
for the files a game produces.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))


def games():
    return sorted(d for d in os.listdir(ROOT)
                  if os.path.isfile(os.path.join(ROOT, d, 'tools', 'build.py')))


def version():
    try:
        return subprocess.check_output(
            ['git', 'describe', '--tags', '--always', '--dirty'], cwd=ROOT,
            text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.CalledProcessError):
        return 'dev'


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
    ap.add_argument('--version', help='version in the zip names')
    args = ap.parse_args()
    chosen = args.games or all_games
    for g in chosen:
        if g not in all_games:
            ap.error(f'no game {g!r}; games: {" ".join(all_games)}')
    ver = args.version or version()

    dist = os.path.join(ROOT, 'dist')
    for game in chosen:
        groot = os.path.join(ROOT, game)
        out = os.path.join(dist, game)
        shutil.rmtree(out, ignore_errors=True)
        run([sys.executable, os.path.join(groot, 'tools', 'build.py'),
             '--out', out], groot)
        if args.test:
            for t in sorted(glob.glob(os.path.join(groot, 'tests', 'test_*.py'))):
                run([sys.executable, t], groot)
        files = sorted(os.listdir(out))
        # The game's name as in its file names: Chess-DM42.48s -> Chess
        name = next(f for f in files if f.endswith('.48s')).split('-')[0]
        zpath = os.path.join(dist, f'{name}-{ver}.zip')
        with zipfile.ZipFile(zpath, 'w', zipfile.ZIP_DEFLATED) as z:
            for f in files:
                z.write(os.path.join(out, f), f'{name}/{f}')
        print(f'  {os.path.relpath(zpath, ROOT)}')


if __name__ == '__main__':
    main()
