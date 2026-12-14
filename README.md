# Games for DB48x / DB50x

by Gery Vessere & Claude Code

Native ARM games for the [DB48x](https://github.com/c3d/db48x) firmware on
SwissMicros calculators. They are written in ARM Thumb-2 assembly and run
at full processor speed. To run them you need a special DB48x build that has
a built-in assembler (`ASM`) and native `Code` objects (see
[Firmware](#firmware) below).

| Game | |
|---|---|
| [**Chess**](chess/): engine with ten levels, sliding pieces, undo, move suggestions, two-player mode, player names, saved games and a record of past games that can be replayed or resumed | <a href="chess/"><img src="chess/screenshots.png" alt="Chess screens" width="420"></a> |
| [**Tetris**](tetris/): smooth-scrolling Tetris with an upright view and a turned full-screen view | <a href="tetris/"><img src="tetris/screenshots.png" alt="Tetris, upright and turned" width="420"></a> |
| [**Bolt**](bolt/): side-scrolling platform game: three levels, enemies to stomp and shells to kick, power-ups, smooth scrolling, original music and sound effects | <a href="bolt/"><img src="bolt/screenshots.png" alt="Bolt screens" width="420"></a> |
| [**Mochi**](mochi/): tilt the world and a soft blob rolls, squashes and jumps through four levels of smooth hills, caves, cliffs and sky, growing as it eats berries, splitting into little Mochis that merge back; soft-body physics in floating point, ground drawn from a distance field | <a href="mochi/"><img src="mochi/screenshots.png" alt="Mochi screens" width="420"></a> |

## Firmware

The official DB48x releases don't include the assembler yet. Use the
unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from the [`built-in-assembler` branch of gvessere/db48x](https://github.com/gvessere/db48x/tree/built-in-assembler).
It is DB48X 0.10.0 "Cosmic Labs" plus that branch, which adds `ASM`.

> [!WARNING]
> This build is not a release of the DB48X project, so please don't report
> problems with it upstream. It contains firmware for the **DM42n only**. It
> has not been tested on the DM32 or the original DM42, so don't flash it on
> those.

To install it on a DM42n:

1. Download `db50x-v0.10.0s.tgz` from the
   [release page](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
   and extract it.
2. Connect the calculator over USB and choose **Activate USB disk** from the
   DMCP menu.
3. Copy everything from the archive to the root of the calculator's disk,
   keeping the folders (`help/`, `config/`, `library/`, `state/`) and
   `keymap.bin`.
4. Eject the disk. From the DMCP menu, choose **Load QSPI from FAT** and
   wait for **Flashing OK**.
5. Choose **Load Program**, select `DB50X.PG5`, and check that it reports
   the hash as OK and then **Loading OK**.

The program and the QSPI file must come from the same release. If DB50X
says **Incompatible build ID**, load both again from the archive.

> [!CAUTION]
> Machine code has no safety net: a bug can freeze or reset the calculator.
> Save your state before trying something new.

## Installing a game

Download the game files from the [**latest release**](https://github.com/gvessere/db48-games/releases/latest). Every game
comes as two files:

| File | What it is |
|---|---|
| `<Game>.48s` | The program, ready to run. Load it with **Merge state**, or put it in the `library` folder (it starts with the program itself, no comment lines) |
| `<Game>_src.txt` | The source without its comments, for `ASM` on the calculator |

The games run on either hardware: the original DM42, or the DM42n and
DM32. Each one reads the processor's ID when it starts and calls the
calculator's system library at the right addresses.

State files go in the calculator's `STATE` folder, text files in `DATA`.
To assemble a text file on the calculator:

```
"Chess_src.txt" RCL ASM 'Chess' STO
```

then purge the text file to free its memory. Each game's page has the
details: [Chess](chess/#install), [Tetris](tetris/#install),
[Bolt](bolt/#install).

## Building on a PC

The release files are not kept in the repository: they are built from the
sources. Every game has the same layout:

| Path | Contents |
|---|---|
| `<game>/src/` | The assembler sources |
| `<game>/tools/build.py` | Builds the two release files into `<game>/dist/`, and the program for the tests into `<game>/build/` |
| `<game>/tests/` | Tests that run the program in a Cortex-M4 emulator |
| `tools/gamebuild.py` | The build shared by all games |
| `build.py` | Builds every game into `dist/` |

You need Python 3 and the ARM binutils (`binutils-arm-none-eabi` on
Debian/Ubuntu, `arm-none-eabi-binutils` on Homebrew); the tests also need
`pip install unicorn pillow python-chess`.

```
python3 build.py            # every game -> dist/
python3 build.py --test     # and run the tests
python3 chess/tools/build.py   # one game
```

The build assembles each program with GNU `as`, which gives the same bytes
as the calculator's `ASM` for this code. It checks that the stripped source
gives exactly the same program as the full one. `--test` runs every
game's tests twice, with the emulator acting as a DM42n and as an
original DM42.

### Releases

Pushing a tag that starts with `v` (for example `git tag v1.0 && git push
origin v1.0`) makes the [build workflow](.github/workflows/build.yml) build
and test every game and publish a release with the files from `dist/`.
Every push and pull request is built and tested the same way.

Every build knows its version, from git: the latest `v` tag and the
commit, like `v1.1 a299f1b` on the tagged commit itself, `v1.1+3 c0ffee1`
three commits after it, with a `*` at the end when built with uncommitted
changes. Chess shows it at the bottom of its title screen. In the
sources, `$VERSION$` becomes that text and `$VERSION_LEN$` its length
(see `tools/gamebuild.py`).
