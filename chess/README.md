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

Chess needs a special build of DB48x with the built-in ARM assembler
(`ASM`) and native `Code` objects. Official DB48x releases don't have these
yet. Use the unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from the [`built-in-assembler` branch of gvessere/db48x](https://github.com/gvessere/db48x/tree/built-in-assembler).

The posted firmware is for the **DM42n only** and has not been tested on
other models. The game itself also has addresses for the DM32 (same DMCP
base as the DM42n, `0x08000301`) and the original DM42 (the `-DM42` files),
but on those you would have to build the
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

Download the files from the
[latest release](https://github.com/gvessere/db48-games/releases/latest)
(`Chess-<version>.zip` has them all).

On the DM42n, Chess assembles from its source with `ASM`: the compact
source, without comments, is small enough (the full source with its
comments is not). On other models this has not been tried; the binary
form, the `ChessB` file, is the smallest text to assemble, and the state
file needs no `ASM` at all.

The quickest way: copy `Chess-DM42n-DM32.48s` (or `Chess-DM42.48s` for an
original DM42) to the calculator's `STATE` folder, and load it with
**Merge state** from the setup menu. Merging adds the `Chess` variable and
keeps everything else. No `ASM` step, and nothing to purge afterwards.

Or assemble the binary form on the calculator: copy
`ChessB-DM42n-DM32.txt` (or `ChessB-DM42.txt`) to the `DATA` folder, then

```
"ChessB-DM42n-DM32.txt" RCL ASM 'Chess' STO
```

and purge the text file afterwards to free its memory. On the DM42n the
compact source works the same way: copy `Chess-DM42n-DM32.txt` and run

```
"Chess-DM42n-DM32.txt" RCL ASM 'Chess' STO
```

Run the game with `Chess`.

| File | Size | What it is |
|---|---|---|
| `Chess-DM42n-DM32.48s` | 55 KB | State file: the program as a `Code` object, for Merge state (DM42n, DM32; tested only on the DM42n) |
| `Chess-DM42.48s` | 55 KB | The same for the original DM42 |
| `ChessB-DM42n-DM32.txt`, `ChessB-DM42.txt` | 72 KB | The program as `.word` data: this is the file to give `ASM` on the calculator |
| `Chess-DM42n-DM32.txt`, `Chess-DM42.txt` | 100 KB | Compact assembler source: no comments, short names. Assembles with `ASM` on the DM42n |
| `Chess-source.s` | 315 KB | Full source with detailed comments, all of `src/` joined |

All of them describe the same program. They are built from `src/` by
`tools/build.py` (see [Building](#building)).

## Playing

Title screen:

| Key | Action |
|---|---|
| 1, 2, 3 | Play White or Black against Chess, or two players |
| + / − | Level 1–10 |
| 4 | Choose the player (White in a two-player game) |
| 5 | Choose the Black player (two-player games) |
| ENTER | Start, or continue the unfinished game |
| F1 | New game (when a game is waiting) |
| F2 | Past games |
| EXIT | Quit |

In a game:

| Key | Action |
|---|---|
| 8 2 4 6 | Move the cursor |
| 5 or ENTER | Pick a piece, then its target |
| ▲ ▼ | Scroll the list of moves |
| F1 or + | Three suggested moves with scores |
| 7 / 9 | Weaker / stronger suggestions (level 1–10, shown in the panel) |
| F2 or ← | Undo (back to the first move) |
| F3 | Redo the moves undone (until another move is played) |
| F4 | Turn the board around |
| F5 | Engine log (F5 or EXIT to come back, ▲ ▼ to scroll) |
| EXIT twice | Back to the title screen |

While the engine thinks, the status line shows the depth it is searching,
its best move so far and the score, like `d7 Ng1-f3 +0.3`. The engine log
keeps the last 24 lines of the same, in more detail: for each move who
thinks and at what level, each finished pass (depth, best move, score,
thousands of positions, seconds), and the move played, with `time up` or
`EXIT` if the search was stopped early. F5 also works while the engine
thinks, and the log then fills as it goes. Suggestions are searched the
same way, at their own level, and logged as `h1`, `h2`...
| EXIT while it thinks | Play now |

Pawns always promote to queens.

### Levels

| Level | How it plays |
|---|---|
| 1 | Looks 1 move ahead and misjudges positions on purpose (by up to 1.5 pawns) |
| 2 | 2 moves ahead, misjudges by up to 0.8 pawn |
| 3 | 3 moves ahead, up to 0.4 pawn |
| 4 | 4 moves ahead, up to 0.15 pawn |
| 5 | Thinks about 2 seconds a move, as deep as it gets |
| 6 | About 5 seconds |
| 7 | About 10 seconds |
| 8 | About 20 seconds |
| 9 | About 40 seconds |
| 10 | About 60 seconds |

Levels 1 to 4 are quick and make mistakes a beginner can punish; the
mistakes are the same each time in the same position. From level 5 on,
the engine searches one move deeper at a time and starts no new pass
after half its time, so it usually answers sooner than the time given;
it stops at the full time in any case. EXIT plays the best move found so
far.

### The engine

The engine searches with alpha-beta and the usual techniques of today's
chess programs: a hash table of positions already searched (Zobrist
keys), iterative deepening with aspiration windows, principal variation
search, null-move pruning, late-move reductions, futility pruning, check
extensions, killer moves and a history table for move ordering, and a
capture search at the end of each line. It knows draws by repetition and
by the fifty-move rule. Its evaluation adds material and square bonuses
for the middle game and the end game, blended by how much material is
left, plus a bishop pair bonus; all of it is updated move by move rather
than recomputed.

The hash table and the other tables of the search need more memory than
native code has on its own, so the program borrows RPL memory: the first
time it thinks, it pushes a large text on the stack and uses its bytes.
The text stays there until you leave the game, so what the engine learnt
about the positions after its last move is still there for the next one
(about 20% less work for the same depth, measured on a game). It takes
up to 64 KB and always leaves 6 KB free; with less free memory it still
plays, only with a smaller table (or none).

Compared with the previous version (5 levels, fixed depth), it searches
about 19 times fewer positions to look 5 moves ahead, and each position
costs about 40% less work, so in the same time it looks 2 or 3 moves
further. Given the same thinking time in the emulator, it scored 7.5 out
of 8 against the previous version.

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
| F4 | Turn the board around |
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
| `src/engine.s` | 0x88 board, move generator, search, evaluation, the memory borrowed for the search |
| `src/evaldata.s` | Evaluation and move tables, the levels (generated) |
| `src/ui.s` | Screen, keys, board drawing, animation, panel, title, power handling |
| `src/players.s` | `ChessPlayers`, choosing players, typing names, the game's names, date and time |
| `src/history.s` | `ChessGames` records: the list of past games, the replay and resuming |
| `src/save.s` | `ChessGame` load/save and recording games |
| `src/data.s` | Font, piece sprites and title lettering (generated) |
| `src/end.s` | The end of the program |
| `tools/build.py` | Builds the release files into `dist/` and the test program into `build/` |
| `tools/minify.py` | Makes the compact source |
| `tools/gendata.py`, `tools/sprites.py` | Generate `src/data.s` |
| `tools/geneval.py` | Generates `src/evaldata.s`: evaluation tables and level settings |
| `tests/emu.py` | Unicorn emulator with DMCP and DB48x API stubs |
| `tests/test_game.py`, `tests/test_v4.py`, `tests/test_resume.py` | Full games, players, records, list and replay, resuming, undo, saves, auto-off |
| `tests/test_ui.py` | Scrolling the moves, redo, suggestion level, engine status and log |
| `tests/test_engine.py` | Engine against python-chess: move generation (perft), position state, checks and pins, tactics |
| `tests/bench.py`, `tests/profile.py` | Positions searched and instructions executed, per position and per routine |
| `tests/keep_bench.py` | Measures keeping the hash table from move to move |
| `tests/match.py` | Plays this engine against another build with the same compute per move |
| `tests/demo_screens.py` | Makes `screenshots.png` |

The source is commented throughout. `src/head.s` starts with how the
program is organised, how it runs on the calculator and the memory map.
Each routine has a header saying what it does, its inputs, outputs and
registers.

### Building

```
python3 tools/build.py                   # all models -> dist/
python3 tools/build.py --model dm42      # only the original DM42
python3 tools/build.py --name MyChess    # another variable name
```

It needs Python 3 and the ARM binutils (`binutils-arm-none-eabi` on
Debian/Ubuntu, `arm-none-eabi-binutils` on Homebrew), and uses the build
shared by all games, [`tools/gamebuild.py`](../tools/gamebuild.py). It
assembles the program with GNU as and checks that the compact source and
the `ChessB` file give exactly the same program. The files are described
under [Install](#install).

### Tests

Build and test on a PC (also needs Python 3 with `unicorn`, `pillow` and
`python-chess`):

```
python3 tools/build.py
for t in engine game ui v4 resume; do python3 tests/test_$t.py; done
```

`CHESS_MODEL=dm42` makes the emulator use the original DM42's addresses,
to test the DM42 build.
