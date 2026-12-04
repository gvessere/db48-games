# Chess for DB48x / DB50x

by Gery Vessere & Claude Code

A complete chess game in native ARM Thumb-2 code for the DB48x firmware on
SwissMicros calculators, assembled on the calculator itself with `ASM`:
engine, board graphics, sliding pieces, undo, move suggestions, two-player
mode, saved games and a record of every game. It can also be
cross-compiled on a PC into a state file the calculator loads directly.

![Title screen and games](screenshots.png)

## Requirements

- DB48x with the native assembler and the **v3** change that runs native
  code from RPL memory (`firmware/db48x-arm-assembler-v3.patch` in the
  DB48x project). Older builds copy the code into the small C heap and stop
  with "Out of memory".
- DM32 or DM42n (DMCP base `0x08000301`). For an original DM42 use
  `Chess-DM42.48s`, or `tools/cross.py --model dm42 --source` for the
  other formats.

## Install

The quickest way: copy `Chess.48s` (or `Chess-DM42.48s` for an original
DM42) to the calculator's `STATE` folder, and load it with **Merge state**
from the setup menu. Merging adds the `Chess` variable and keeps everything
else. No `ASM` step, and nothing to purge afterwards.

Or assemble on the calculator: copy one of the text files, then

```
"Chess.txt" RCL ASM 'Chess' STO
```

and purge the text file afterwards to free its memory.

| File | Size | What it is |
|---|---|---|
| `Chess.48s` | 27 KB | State file: the program as a `Code` object, for Merge state (DM32, DM42n) |
| `Chess-DM42.48s` | 27 KB | The same for the original DM42 |
| `ChessBin.txt` | 36 KB | The program as `.word` data for `ASM` |
| `Chess.txt` | 51 KB | Compact assembler source for `ASM`: no comments, short names |
| `Chess-source.s` | 177 KB | Full source with detailed comments, too big for the calculator; read and edit this one |

All of them give the same program. Run the game with `Chess`.

## Playing

Title screen: **1** White, **2** Black, **3** two players; **+ / −** level
1–5; **ENTER** start or continue the unfinished game; **F1** new game;
**EXIT** quit.

In a game:

| Key | Action |
|---|---|
| 8 2 4 6, arrows | Move the cursor |
| 5 or ENTER | Pick a piece, then its target |
| F1 or + | Three suggested moves with scores |
| F2 or ← | Undo (back to the first move) |
| F3 | Turn the board around |
| EXIT twice | Back to the title screen |
| EXIT while it thinks | Play now |

Pawns always promote to queens.

## Variables

- `ChessGame`: the unfinished game, offered again next time.
- `ChessLog`: every game played, finished or not, with players, result and
  moves, for example:

  ```
  White: You  Black: Chess level 1  Result: 0-1
  1. f2-f4 Nb8-c6 2. a2-a4 Ng8-f6 3. e2-e3 d7-d5 ...
  ```

Both are written when you quit, as the program's last action, because
storing a variable can move the running code in RPL memory.

## Power

While you think, the game sleeps in DMCP's lowest-power wait and wakes on a
key. At the auto-off time it switches off like DB48x does (screen inverted,
display and timers off); EXIT/ON wakes it with the game as it was.

## Source layout

| Path | Contents |
|---|---|
| `src/head.s` | Settings, memory layout, startup, main loop, quit |
| `src/engine.s` | 0x88 board, move generator, alpha-beta search with quiescence |
| `src/ui.s` | Screen, keys, board drawing, animation, panel, title, power handling |
| `src/save.s` | `ChessGame` load/save and `ChessLog` |
| `src/data.s` | Font, piece sprites and title lettering (generated) |
| `tools/build.sh` | Joins `src/` into `Chess-source.s`, makes `Chess.txt`, assembles both with GNU as and checks they match |
| `tools/cross.py` | Cross-compiles for the calculator: `Chess.48s` and `ChessBin.txt`, for DM32/DM42n or the original DM42 |
| `tools/minify.py` | Makes the compact `Chess.txt` |
| `tools/gnuprep.py` | Expands `rpl Name` lines for GNU as |
| `tools/gendata.py`, `tools/sprites.py` | Generate `src/data.s` |
| `tests/emu.py` | Unicorn emulator with DMCP and DB48x API stubs |
| `tests/test_game.py`, `tests/test_v3.py` | Full games, undo, two players, saves, log, auto-off |

The source is commented throughout. `src/head.s` starts with how the
program is organised, how it runs on the calculator and the memory map.
Each routine has a header saying what it does, its inputs, outputs and
registers.

### Cross-compiling

```
tools/cross.py                     # DM32 / DM42n -> dist/dm32/
tools/cross.py --model dm42        # original DM42 -> dist/dm42/
tools/cross.py --source            # also the compact Chess.txt
tools/cross.py --name MyChess      # another variable name
```

It needs only Python 3 and the ARM binutils (`binutils-arm-none-eabi` on
Debian/Ubuntu, `arm-none-eabi-binutils` on Homebrew). It writes:
- a state file with `Code <hex>` and `'Chess' STO`, which is how DB48x
  writes a `Code` object in text;
- `ChessBin.txt`;
- with `--source`, the compact `Chess.txt` for that model. It checks that
  this file assembles to the same program.

### Tests

Build and test on a PC (needs `arm-none-eabi-binutils`, Python 3 with
`unicorn`, `pillow` and `python-chess`):

```
tools/build.sh
cd tests && python3 test_v3.py
```

`CHESS_MODEL=dm42` makes the emulator use the original DM42's addresses,
to test a `--model dm42` build.
