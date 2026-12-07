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

Download the game files from the
[**latest release**](https://github.com/gvessere/db48-games/releases/latest).
Every game comes with the same files, named for the calculator model:

| File | What it is |
|---|---|
| `<Game>-DM42n-DM32.48s` | State file: load it with **Merge state**, no `ASM` step (DM42n and DM32; tested only on the DM42n) |
| `<Game>-DM42.48s` | The same for the original DM42 |
| `<Game>B-DM42n-DM32.txt`, `<Game>B-DM42.txt` | The program as `.word` data for `ASM` on the calculator. This is the smallest text to assemble, so use it when the source is too big for the calculator's memory |
| `<Game>-DM42n-DM32.txt`, `<Game>-DM42.txt` | Compact assembler source for `ASM` on the calculator |
| `<Game>-source.s` | The full source with all its comments |
| `<Game>-<version>.zip` | All of the above |

State files go in the calculator's `STATE` folder, text files in `DATA`.
To assemble a text file on the calculator:

```
"ChessB-DM42n-DM32.txt" RCL ASM 'Chess' STO
```

then purge the text file to free its memory. Each game's page has the
details: [Chess](chess/#install) (its compact source assembles on the
DM42n; the state file or the `ChessB` file work everywhere),
[Tetris](tetris/#install), [Bolt](bolt/#install).

## Building on a PC

The release files are not kept in the repository: they are built from the
sources. Every game has the same layout:

| Path | Contents |
|---|---|
| `<game>/src/` | The assembler sources |
| `<game>/tools/build.py` | Builds the release files into `<game>/dist/` (all models), and the program for the tests into `<game>/build/` |
| `<game>/tests/` | Tests that run the program in a Cortex-M4 emulator |
| `tools/gamebuild.py` | The build shared by all games |
| `build.py` | Builds every game into `dist/`, with one zip per game |

You need Python 3 and the ARM binutils (`binutils-arm-none-eabi` on
Debian/Ubuntu, `arm-none-eabi-binutils` on Homebrew); the tests also need
`pip install unicorn pillow python-chess`.

```
python3 build.py            # every game -> dist/
python3 build.py --test     # and run the tests
python3 chess/tools/build.py --model dm42   # one game, one model
```

The build assembles each program with GNU `as`, which gives the same bytes
as the calculator's `ASM` for this code, and checks that the compact source
and the `B` file assemble to exactly the same program.

### Releases

Pushing a tag that starts with `v` (for example `git tag v1.0 && git push
origin v1.0`) makes the [build workflow](.github/workflows/build.yml) build
and test every game and publish a release with the files from `dist/`.
Every push and pull request is built and tested the same way.
