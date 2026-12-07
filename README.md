# Games for DB48x / DB50x

by Gery Vessere & Claude Code

Native ARM games for the [DB48x](https://github.com/c3d/db48x) firmware on
SwissMicros calculators. They are written in ARM Thumb-2 assembly and run
at full processor speed. To run them you need a special DB48x build that has
a built-in assembler (`ASM`) and native `Code` objects (see
[Firmware](#firmware) below).

| Game | |
|---|---|
| [**Chess**](chess/): engine with five levels, sliding pieces, undo, move suggestions, two-player mode, player names, saved games and a record of past games that can be replayed or resumed | <a href="chess/"><img src="chess/screenshots.png" alt="Chess screens" width="420"></a> |
| [**Tetris**](tetris/): smooth-scrolling Tetris after HPTris on the HP48, with an upright view and a turned full-screen view | <a href="tetris/"><img src="tetris/screenshots.png" alt="Tetris, upright and turned" width="420"></a> |

## Firmware

The official DB48x releases don't include the assembler yet. Use the
unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from [gvessere/db48x](https://github.com/gvessere/db48x). It is DB48X 0.10.0
"Cosmic Labs" plus the
[`built-in-assembler`](https://github.com/gvessere/db48x/tree/built-in-assembler)
branch, which adds `ASM` and runs native code straight from RPL memory.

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

Each game's page has the details. In short:

- **Chess** is too big to assemble from source on the calculator. Load it
  with **Merge state** from `Chess.48s`, or assemble its binary form,
  `ChessBin.txt`. See [chess/](chess/#install).
- **Tetris** can be assembled on the calculator from its source,
  `TETRIS.TXT`, or from its binary form, `TETRISB.TXT`. See
  [tetris/](tetris/#install).

Text files go in the calculator's `DATA` folder, state files in `STATE`.

## Building on a PC

Each game has its own sources in `src/`, build tools in `tools/` and tests
in `tests/`, which run the program in a Cortex-M4 emulator. You need
Python 3 and the ARM binutils (`binutils-arm-none-eabi` on Debian/Ubuntu,
`arm-none-eabi-binutils` on Homebrew). See each game's page.
