# Chess for DB48x / DB50x

by Gery Vessere & Claude Code

A complete chess game in native ARM Thumb-2 code for the DB48x firmware on
SwissMicros calculators, assembled on the calculator itself with `ASM`:
engine, board graphics, sliding pieces, undo, move suggestions, two-player
mode, player names, saved games, and a dated record of every game that you
can browse and replay move by move. It can also be
cross-compiled on a PC into a state file the calculator loads directly.

![Title screen, player list, a game with suggestions, past games and a replay](screenshots.png)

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
| `Chess.48s` | 38 KB | State file: the program as a `Code` object, for Merge state (DM32, DM42n) |
| `Chess-DM42.48s` | 38 KB | The same for the original DM42 |
| `ChessBin.txt` | 49 KB | The program as `.word` data for `ASM` |
| `Chess.txt` | 69 KB | Compact assembler source for `ASM`: no comments, short names |
| `Chess-source.s` | 233 KB | Full source with detailed comments, too big for the calculator; read and edit this one |

All of them give the same program. Run the game with `Chess`.

## Playing

Title screen:

| Key | Action |
|---|---|
| 1, 2, 3 | Play White or Black against Chess, or two players |
| + / − | Level 1–5 |
| 4 | Choose the player (White in a two-player game) |
| 5 | Choose the Black player (two-player games) |
| ENTER | Start, or continue the unfinished game |
| F1 | New game (when a game is waiting) |
| F2 | Past games |
| EXIT | Quit |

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

### Players

4 and 5 open the list of players: the known names, **Guest**, and
**+ New player**. ENTER chooses; backspace deletes a name. The last player
chosen moves to the top of the list, so it is picked by default next time.

To type a new name, use the letters on the keys as in DB48x's alpha mode:
Σ+ is A, 1/x is B and so on through TAN for L, then x≷y +/- EEX for M N O,
7 8 9 ÷ for P Q R S, 4 5 6 × for T U V W, and 1 2 3 for X Y Z. R/S types a
space. Each word starts with a capital letter and continues in small
letters, and SHIFT swaps the case of the next letter. Names can be up to
12 characters long.

Against the machine, the machine's name is `Chess level N`.

### Past games

F2 on the title screen lists every game, newest first, with its date and
time, the White and Black players, and the result (`1-0`, `0-1`, `1/2-1/2`,
or `*` if it was left unfinished). Up and down move the selection, 4 and 6
go a page at a time, and ENTER replays the selected game:

| Key | Action |
|---|---|
| 6 | Next move (it slides as in a game) |
| 4 | Back one move |
| 8 or up, 2 or down | Start, end |
| 5 or ENTER | Play the moves one after another until a key is pressed |
| F3 | Turn the board around |
| EXIT | Back to the list |

The panel shows the date, players, result, ply number and the moves so far.
A game in progress is put aside during a replay and comes back as it was.

## Variables

- `ChessGame`: the unfinished game, with its players and start time,
  offered again next time.
- `ChessGames`: every game played, oldest first. Each game is a list of the
  date and time, White, Black, the result and the moves, for example:

  ```
  { "2026-12-04 13:56" "Gery" "Chess level 2" "1-0" "dT<L…" }
  ```

  The moves are kept compactly, two characters per ply: `'0'` plus the
  square number (a8 = 0 … h1 = 63) of the start, then of the end. That
  keeps the record small; the game shows them in full in the replay.
- `ChessPlayers`: the player names, e.g. `{ "Gery" "Sam" }`, the most
  recently chosen first. You can also edit this list yourself, as long as
  it stays a list of texts.

All three are written when you quit, in one final step, because storing a
variable can move the running code in RPL memory. Older saves (`CHESS2` and
the first format) still load. The `ChessLog` text from the previous
version is no longer written: you can purge it.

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
| `src/players.s` | `ChessPlayers`, choosing players, typing names, the game's names, date and time |
| `src/history.s` | `ChessGames` records: the list of past games and the replay |
| `src/save.s` | `ChessGame` load/save and recording games |
| `src/data.s` | Font, piece sprites and title lettering (generated) |
| `tools/build.sh` | Joins `src/` into `Chess-source.s`, makes `Chess.txt`, assembles both with GNU as and checks they match |
| `tools/cross.py` | Cross-compiles for the calculator: `Chess.48s` and `ChessBin.txt`, for DM32/DM42n or the original DM42 |
| `tools/minify.py` | Makes the compact `Chess.txt` |
| `tools/gnuprep.py` | Expands `rpl Name` lines for GNU as |
| `tools/gendata.py`, `tools/sprites.py` | Generate `src/data.s` |
| `tests/emu.py` | Unicorn emulator with DMCP and DB48x API stubs |
| `tests/test_game.py`, `tests/test_v4.py` | Full games, players, records, list and replay, undo, saves, auto-off |
| `tests/demo_screens.py` | Makes `screenshots.png` |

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
cd tests && python3 test_v4.py
```

`CHESS_MODEL=dm42` makes the emulator use the original DM42's addresses,
to test a `--model dm42` build.
