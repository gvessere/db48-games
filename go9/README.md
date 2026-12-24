# Go for DB48x / DB50x

Go on a 9 x 9 board, against the calculator or between two players, in
native ARM Thumb-2 code: a Monte Carlo tree search engine, sliding stones,
suggestions, undo and redo, an estimate of who has what, player names, and a
dated record of every game to browse, replay and resume, as in
[Chess](https://github.com/gvessere/db48-chess).

![Title, suggestions, a finished game with its territories, past games, a replay, a capture](screenshots.png)

## Requirements

Go9 needs a special build of DB48x with the built-in ARM assembler (`ASM`),
native `Code` objects and data objects (native API 5):
[**DB48X 0.10.0s3**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s3)
or later. The [main page](../README.md#firmware) explains how to install it.
On older builds it stops with a message. The same program runs on the
original DM42, or the DM42n and DM32. It needs about 60 KB of free memory
besides itself while it runs.

## Install

Copy `Go9.48s` to the calculator's `STATE` folder, load it with **Merge
state**, and run `Go9`. Or assemble it there: copy `Go9_src.txt` to `DATA`, then

```
"Go9_src.txt" RCL ASM 'Go9' STO
```

With more memory (up to 111 KB) the engine keeps a bigger tree.

## Rules

Area scoring: your stones and the empty points only they surround. White gets
6.5 points (komi). No suicide, and no position may come back. Two passes end
the game; the program then finds the dead stones by playing the position out
400 times, and shows whose each point is. If it gets one wrong, undo (F2),
capture it, and pass again.

## Keys

Title: **1 2 3** play Black, White, or two players; **+ −** level; **4 5** choose the players (or type a new name);
**ENTER** start or continue; **F1** new game; **F2** past games; **EXIT** quit.

| In a game | |
|---|---|
| 8 2 4 6, 5 or ENTER | Move the cursor, play |
| 0 | Pass |
| F1 or + | Three suggestions with their chances; 7 and 9 make them weaker, stronger |
| F2 or backspace, F3 | Undo, redo |
| F4 | Who has what as things are, and the score that gives |
| F5 | Engine log (also while it thinks) |
| ▲ ▼ | Scroll the moves |
| . twice | Resign |
| EXIT twice | Menu; the game is kept |
| EXIT while it thinks | Play now |

Past games: ENTER replays one (6 next, 4 back, 8 start, 2 end, 5 plays by
itself), F1 resumes it.

## The engine

It plays thousands of games from the position. Their first moves follow a
tree that grows towards the moves that win most (with RAVE: a move also gets
credit for the games where it was played later); the rest is random but not
silly: it captures, saves stones in atari, answers with good shapes (3 x 3
patterns), and doesn't fill its own eyes. The estimate is about 1,500 games a second on a DM42n.

| Level | Games or time a move |
|---|---|
| 1 to 4 | 40, 150, 500, 1500 games |
| 5 to 10 | 2, 5, 10, 20, 40, 60 seconds (less when no other move can catch up) |

In the emulator, with 1,000 games a move, an earlier build won 17 of 58 games against GNU
Go 3.8 at its level 1. With four times the games it beat itself 15 times out
of 17. `tests/match.py` and `tests/selfplay.py` play such matches.

Everything is kept in one variable, `Go9Data`.

## Building and tests

```
python3 go9/tools/build.py          # -> go9/dist/
python3 go9/tests/test_go9.py
```

It uses the shared build ([`tools/gamebuild.py`](../tools/gamebuild.py)) and
the code of [`common/`](../common/): start and quit, memory, keys, power, the
back buffer, text, the menu and the parameter panel. The tests check
the rules against a plain Python board, and every feature through the keys.
