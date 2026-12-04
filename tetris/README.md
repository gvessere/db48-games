# Tetris for DB48x / DB50x

provided to you by Gery Vessere & Claude Code

A smooth-scrolling Tetris in native ARM Thumb-2 code for the DB48x firmware
on SwissMicros calculators, after HPTris on the HP48. Pieces fall one pixel
at a time, cleared rows flash and the stack slides down, and the fastest
levels drop 60 rows a second. Two views, switchable at any time with **.**:
upright, or turned 90 degrees to play full screen with the calculator on
its side (screen on the left, keys on the right).

![Upright and turned views](screenshots.png)

## Requirements

- DB48x with the native assembler (`ASM`) and the change that runs native
  code from RPL memory (`firmware/db48x-arm-assembler-v3.patch` in the
  DB48x project). Older builds copy the code into the small C heap, which
  still works here as long as about 6 KB of it is free.
- DM32 or DM42n (DMCP base `0x08000301`). For an original DM42, change the
  `DMCP` line at the top of `TETRIS.TXT` to `0x08000201`.

## Install

Copy one of the text files to the calculator's `DATA` folder, then

```
"TETRIS.TXT" RCL ASM 'TETRIS' STO
```

and run the game with `TETRIS`. Purge the text file afterwards to free its
memory.

| File | Size | What it is |
|---|---|---|
| `TETRIS.TXT` | 40 KB | Assembler source for `ASM`, comments kept, spacing squeezed |
| `TETRISB.TXT` | 17 KB | The assembled program as `.word` data for `ASM` (same program, loads faster) |
| `Tetris-source.s` | 61 KB | The full source with its original layout; read and edit this one |

## Playing

Before a game: **+ / −** (or the arrows) pick the starting level 1–20,
**ENTER** starts, **.** switches the view, **EXIT** quits.

| Action | Upright | Turned |
|---|---|---|
| Move left / right | 4 / 6 (hold to repeat) | 7 / 1 (hold to repeat) |
| Rotate | 8 or ↑ | 4 |
| Rotate back | 5 | — |
| Soft drop | 2 or ↓ | ↓ |
| Hard drop | ENTER or 0 | ENTER or 0 |
| Switch view | . | . |
| Pause | R/S | R/S |
| Quit | EXIT | EXIT |

Scoring follows the HP48 game: 10 points per piece, 2 per row of a hard
drop, and 100, 300, 500 or 800 times the level for 1 to 4 rows. A new level
every 10 rows. I, S and Z turn between two positions, O does not turn, T, J
and L have four; pieces only shift sideways when a wall or the stack blocks
a turn.

The best score is kept in the variable `TetrisBest`, stored when you quit
as the program's last action, because storing a variable can move the
running code in RPL memory.

## How it works

- The game logic counts positions in 1/16 of a cell, and each view draws
  them at its own cell size (11 pixels upright, 16 turned), so a falling
  piece stays put when you switch views.
- Each view is described by a table in `src/data.s`: geometry, keys, and the
  screen layout as rectangles and text in the HP48 font. That keeps the
  program under 6 KB with both views.
- Every frame redraws the well into the screen buffer, then sends the panel
  only the lines the falling piece covered, with `LCD_write_line` as DB48x
  does. Anything else (a piece locking, the score, a view switch) sends the
  whole screen.
- On the DM32 panel a 1 bit is white, and screen lines are mirrored; the
  turned view simply swaps lines and bits.
- Keys come from DMCP's key buffer, filtered against the held-key scan: a
  press only counts if that key has been up for 60 ms, so a held key never
  repeats on its own.

## Building

`tools/gendata.py` makes `src/data.s` (tables, font, view layouts; it needs
the HP48 font from the DB48x sources, path as its argument).
`tools/build.py` makes `TETRIS.TXT`, `TETRISB.TXT` and `Tetris-source.s`
from `src/`, and checks the program with GNU `as` (`arm-none-eabi-as`),
which gives the same bytes as the calculator's `ASM` for this code.

```
python3 tools/gendata.py ~/db48x/fonts
python3 tools/build.py
```

## Tests

`tests/emu.py` runs the program in a Cortex-M4 emulator (unicorn) with fake
DMCP calls and a display that only shows the lines the code sends.

- `tests/test_keys.py`: held and tapped rotate keys in both views, with a
  keyboard that repeats held keys and a scan that misses now and then.
- `tests/test_game.py`: view switches, random play in both views, game
  over, one store of the best score, no stale screen lines.

```
python3 tools/build.py && python3 tests/test_keys.py && python3 tests/test_game.py
```
