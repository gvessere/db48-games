# Tetris for DB48x / DB50x

provided to you by Gery Vessere & Claude Code

A smooth-scrolling Tetris in native ARM Thumb-2 code for the DB48x firmware
on SwissMicros calculators. Pieces fall one pixel at a time, cleared rows flash and the stack slides down, and the fastest
levels drop 60 rows a second. Two views, switchable at any time with **.**:
upright, or turned 90 degrees to play full screen with the calculator on
its side (screen on the left, keys on the right).

![Upright and turned views](screenshots.png)

## Requirements

Tetris needs a special build of DB48x with the built-in ARM assembler
(`ASM`) and native `Code` objects. Official DB48x releases don't have these
yet. Use the unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from the [`built-in-assembler` branch of gvessere/db48x](https://github.com/gvessere/db48x/tree/built-in-assembler).

The posted firmware is for the **DM42n only**. The game's `.48s` and
`_bin.txt` files also run on the DM32 and the original DM42 (not tested
there), but on those you would have to build the `built-in-assembler`
branch yourself.

### Installing the firmware (DM42n)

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
says **Incompatible build ID**, load both again from the archive. Save your
state first: native code has no safety net, and a bug can freeze or reset
the calculator.

## Install

Download the three files from the [latest release](https://github.com/gvessere/db48-games/releases/latest):

| File | What it is |
|---|---|
| `Tetris.48s` | The program, ready to run: one file for the DM42n, the DM32 and the original DM42 |
| `Tetris_bin.txt` | The same program as text for `ASM`, on any of the three |
| `Tetris_src.txt` | The source without its comments, for `ASM` on the DM42n or the DM32 |

The quickest way: copy `Tetris.48s` to the calculator's `STATE` folder and
load it with **Merge state** from the setup menu. Merging adds the `TETRIS`
variable and keeps everything else. The file starts with the program
itself, with no comment lines, so it can also go in the `library` folder.

Or assemble it on the calculator: copy `Tetris_src.txt` to the `DATA` folder,
then

```
"Tetris_src.txt" RCL ASM 'TETRIS' STO
```

and purge the text file afterwards to free its memory. If `ASM` runs out of
memory, use `Tetris_bin.txt` the same way: it is the program already
assembled, written as `.word` data, so it needs less memory to assemble.
On the original DM42, use `Tetris.48s` or `Tetris_bin.txt`, because the source
has the DM42n / DM32 system addresses.

Run the game with `TETRIS`.

All three files are built from `src/` by `tools/build.py` (see
[Building](#building)). How one program runs on every model is explained
in [`tools/gamebuild.py`](../tools/gamebuild.py).

## Playing

Before a game: **+ / −** (or the arrows) pick the starting level 1–20,
**ENTER** starts, **F1** opens the setup screen, **.** switches the view,
**EXIT** quits. The start screen plays the Tetris theme (Korobeiniki, the
Russian folk song) on the buzzer until you press a key; turn it off on the
setup screen. During a game, the panel beside the well lists the keys of
the current view.

Default keys:

| Action | Upright | Turned |
|---|---|---|
| Move left / right | 4 / 6 (hold to repeat) | 7 / 1 (hold to repeat) |
| Rotate right (clockwise) | 8 or ↑ | 4 |
| Rotate left | 7 or 5 | 5 |
| Rotate 180° | 9 | 2 |
| Soft drop | 2 or ↓ | ↓ |
| Hard drop | ENTER or 0 | ENTER or 0 |
| Switch view | . | . |
| Pause | R/S | R/S |
| Quit | EXIT | EXIT |

### Setup screen

**F1** on the start screen. Each view has its own keys, with up to two keys
per action; **.** shows the other view's page.

- **↑ / ↓** select a line.
- **ENTER** on an action asks for a key, then for an optional second key
  (**BSP** for none, **EXIT** to keep the current one). A key you assign is
  removed from any other action of that view. EXIT, . and R/S stay fixed.
- **BSP** clears both keys of an action.
- **ENTER** on *Rotation* switches between **SRS** and **Classic**; on
  *IRS* it turns initial rotation on or off; on *Music* it turns the start
  screen music on or off.
- **EXIT** goes back to the start screen.

### Rotation

- **SRS** (default) is the Tetris Guideline Super Rotation System: pieces
  spawn flat-side down, I and O spawn centered, and each turn tries the
  five Guideline wall kicks in order (separate tables for I and for J, L,
  S, T, Z). 180° turns use the SRS+ kicks from TETR.IO. As in SRS, every
  piece has four states, so I, S and Z move by one column between their
  two vertical states.
- **Classic** is the Nintendo (NES) rotation: no kicks, I, S and Z switch
  between two positions, O does not turn, T, J and L have four.
- **IRS** (initial rotation): hold a rotate key while the next piece appears
  and it comes in already turned. Holding a key never turns a piece more
  than once otherwise.

Scoring follows the HP48 game: 10 points per piece, 2 per row of a hard
drop, and 100, 300, 500 or 800 times the level for 1 to 4 rows. A new level
every 10 rows.

The settings and the best score are kept in the list `TetrisCfg`
(`{ best options key-words… }`), stored when you quit as the program's last
action, because storing a variable can move the running code in RPL memory.
An older `TetrisBest` variable is read once if there is no `TetrisCfg` yet.

## How it works

- The game logic counts positions in 1/16 of a cell, and each view draws
  them at its own cell size (11 pixels upright, 16 turned), so a falling
  piece stays put when you switch views.
- Each view is described by a table in `src/data.s`: geometry, keys, and the
  screen layout as rectangles and text in the HP48 font. Piece shapes for
  both rotation systems, the kick tables and the default keys are there too.
- Every frame redraws the well into the screen buffer, then sends the panel
  only the lines the falling piece covered, with `LCD_write_line` as DB48x
  does. Anything else (a piece locking, the score, a view switch) sends the
  whole screen.
- On the DM32 panel a 1 bit is white, and screen lines are mirrored; the
  turned view simply swaps lines and bits.
- Each key has two pieces of state: whether its current press has been
  acted on, and how long it has been up. A press acts once, from whichever
  source sees it first, DMCP's key buffer or a new key in the held-key
  scan, and the key only becomes ready again after it has been up for
  30 ms. So a held key never repeats on its own, and a quick tap is never
  lost.

## Building

`tools/gendata.py` makes `src/data.s` (tables, font, view layouts; it needs
the HP48 font from the DB48x sources, path as its argument).
`tools/build.py` makes the release files in `dist/` (see [Install](#install))
and the program for the tests in `build/`, with the build shared by all
games, [`tools/gamebuild.py`](../tools/gamebuild.py). It assembles the
program with GNU `as` (`arm-none-eabi-as`), which gives the same bytes as
the calculator's `ASM` for this code.

```
python3 tools/gendata.py ~/db48x/fonts
python3 tools/build.py                  # -> dist/
```

## Tests

`tests/emu.py` runs the program in a Cortex-M4 emulator (unicorn) with fake
DMCP calls and a display that only shows the lines the code sends.

- `tests/test_keys.py`: held and tapped rotate keys in both views, with a
  keyboard that repeats held keys and a scan that misses now and then.
- `tests/test_taps.py`: 60 quick taps on rotate, each must turn the piece
  exactly once.
- `tests/test_rotation.py`: an SRS wall kick, 180° and left turns, IRS on
  and off, rebinding a key on the setup screen, and settings saved and read
  back.
- `tests/test_music.py`: the start screen theme (notes and rhythm), a key
  silences it, and the MUSIC setting turns it off and is saved.
- `tests/test_game.py`: view switches, random play in both views, game
  over, one store of `TetrisCfg`, no stale screen lines.

```
python3 tools/build.py
for t in keys taps rotation music game; do python3 tests/test_$t.py; done
```
