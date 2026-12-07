# Chess for DB48x / DB50x

by Gery Vessere & Claude Code

A complete chess game in native ARM Thumb-2 code for the DB48x firmware on
SwissMicros calculators: engine, board graphics, sliding pieces, undo, move
suggestions, two-player mode, player names, saved games, and a dated record
of every game that you can browse and replay move by move. It is
cross-compiled on a PC into a state file the calculator loads directly, or
into a binary form that the calculator's `ASM` turns into the program.

![Title screen, player list, a game with suggestions, past games and a replay](screenshots.png)

## Requirements

Chess needs a DB48x build with the built-in ARM assembler (`ASM`), native
`Code` objects, and the change that runs native code straight from RPL
memory. Official DB48x releases don't have these yet. Use the unofficial
build [**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from [gvessere/db48x](https://github.com/gvessere/db48x) (the
[`built-in-assembler`](https://github.com/gvessere/db48x/tree/built-in-assembler)
branch). Builds without the RPL-memory change copy the code into the small
C heap and stop with "Out of memory".

The posted firmware is for the **DM42n only** and has not been tested on
other models. The game itself also has addresses for the DM32 (same DMCP
base as the DM42n, `0x08000301`) and the original DM42 (`Chess-DM42.48s`,
or `tools/cross.py --model dm42`), but on those you would have to build the
`built-in-assembler` branch yourself.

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

**Chess is too big to assemble from its source on the calculator.** Even
the compact source, `Chess.txt`, is too large for `ASM` to build. On the
calculator it can only be built from its binary representation,
`ChessBin.txt`, or loaded from the ready-made state file.

The quickest way: copy `Chess.48s` (or `Chess-DM42.48s` for an original
DM42) to the calculator's `STATE` folder, and load it with **Merge state**
from the setup menu. Merging adds the `Chess` variable and keeps everything
else. No `ASM` step, and nothing to purge afterwards.

Or assemble the binary form on the calculator: copy `ChessBin.txt` to the
`DATA` folder, then

```
"ChessBin.txt" RCL ASM 'Chess' STO
```

and purge `ChessBin.txt` afterwards to free its memory.

Run the game with `Chess`.

| File | Size | What it is |
|---|---|---|
| `Chess.48s` | 39 KB | State file: the program as a `Code` object, for Merge state (DM32, DM42n; tested only on the DM42n) |
| `Chess-DM42.48s` | 39 KB | The same for the original DM42 |
| `ChessBin.txt` | 50 KB | The program as `.word` data: this is the file to give `ASM` on the calculator |
| `Chess.txt` | 70 KB | Compact assembler source: no comments, short names. Too big to assemble on the calculator; used by the PC build to check the program |
| `Chess-source.s` | 237 KB | Full source with detailed comments; read and edit this one |

All of them describe the same program.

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
go a page at a time, F1 resumes the selected game (see below), and ENTER
replays it:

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

### Resuming a game

Any game in the list can be continued with F1. The board, players, side,
level and moves come back, and undo works as usual. That lets several
people take turns: if someone's game is in progress, F1 *new game* on the
title screen puts it in the list as unfinished (`*`), and its player
resumes it from there later.

- If a game is in progress when you resume another, it is recorded in the
  list first, so it can be resumed the same way.
- A resumed game is taken out of the list: it is recorded again when it
  ends, or when it is put aside in its turn.
- A finished game shows "Game over" with its result first: ENTER resumes it
  anyway (undo moves with F2 to play on from earlier), EXIT goes back.
- Against the machine, the side and level come from the `Chess level N`
  name in the record.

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

After a resume, `ChessGames` is rewritten without the resumed game.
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
| `src/history.s` | `ChessGames` records: the list of past games, the replay and resuming |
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
