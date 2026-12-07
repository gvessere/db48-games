# Bolt for DB48x / DB50x

by Gery Vessere & Claude Code

A side-scrolling platform game in native ARM Thumb-2 code for the DB48x
firmware on SwissMicros calculators. Bolt the robot runs and jumps through
three levels to the flag at the end of each one, squashing crawlers,
kicking snail shells, breaking bricks and collecting coins, with original
music and sound effects on the beeper.

![Title, level 1-1, the flag, the start of 1-2](screenshots.png)

## Requirements

Bolt needs a special build of DB48x with the built-in ARM assembler
(`ASM`) and native `Code` objects, run from RPL memory. Official DB48x
releases don't have these yet. Use the unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from the [`built-in-assembler` branch of gvessere/db48x](https://github.com/gvessere/db48x/tree/built-in-assembler).
The [main page](../README.md#firmware) explains how to install it.

The posted firmware is for the **DM42n only**. The game also has files for
the DM32 (same addresses as the DM42n) and the original DM42 (the `-DM42`
files), not tested on those models.

## Install

Download the files from the
[latest release](https://github.com/gvessere/db48-games/releases/latest)
(`Bolt-<version>.zip` has them all).

The quickest way: copy `Bolt-DM42n-DM32.48s` (or `Bolt-DM42.48s` for an
original DM42) to the calculator's `STATE` folder, and load it with
**Merge state** from the setup menu. Merging adds the `Bolt` variable and
keeps everything else. Then run `Bolt`.

Or assemble it on the calculator: copy a text file to the `DATA` folder,
then

```
"BoltB-DM42n-DM32.txt" RCL ASM 'Bolt' STO
```

and purge the text file afterwards to free its memory. The `B` file is the
assembled program as `.word` data, the smallest text to assemble. The
compact source, `Bolt-DM42n-DM32.txt`, is larger and may not fit in the
calculator's memory.

| File | Size | What it is |
|---|---|---|
| `Bolt-DM42n-DM32.48s` | 35 KB | State file: the program as a `Code` object, for Merge state (DM42n, DM32; tested only in the emulator so far) |
| `Bolt-DM42.48s` | 35 KB | The same for the original DM42 |
| `BoltB-DM42n-DM32.txt`, `BoltB-DM42.txt` | 43 KB | The assembled program as `.word` data for `ASM` |
| `Bolt-DM42n-DM32.txt`, `Bolt-DM42.txt` | 68 KB | Compact assembler source for `ASM` (no comments, short names) |
| `Bolt-source.s` | 150 KB | The full source with its comments, all of `src/` joined |

## Playing

On the title screen: **ENTER** starts, **0** turns the sound on or off,
**EXIT** quits.

| Action | Keys |
|---|---|
| Run left / right | 4 / 6 (or 1 / 3) |
| Jump (hold for a higher jump) | 8, 7, 9, ENTER, +, × or ↑ |
| Pause | R/S or EXIT (EXIT again quits to the title) |
| Sound on / off | 0 |

- Bolt speeds up the longer he runs. A jump pressed just before landing,
  or just after running off a ledge, still counts. To jump again, let go
  of the key first.
- Jump on a **crawler** to squash it. Jump on a **snail** and it hides in
  its shell: touch the shell to kick it, and it knocks out everything in
  its way, bouncing off walls. Left alone, the snail comes back out.
- Hit **+ blocks** from below for coins. Some hold a **battery** that makes
  Bolt big: big Bolt breaks bricks and survives one hit, then blinks for a
  moment. 100 coins give a life.
- Each level has a checkpoint halfway: losing a life after it starts you
  there. When the time drops to 100 the music speeds up; at 0 a life is
  lost.
- At the **flag** you score more the higher you catch the pole. Bolt walks
  into the fort and the time left turns into points.

Three lives. The best score is stored in `BoltBest` and the sound setting
in `BoltSound` when you quit, as the program's last action, because
storing a variable can move the running code in RPL memory. While paused,
the calculator switches itself off after the auto-off time, as DB48x does
(press EXIT to come back).

## How it works

- **Timing.** The game runs 60 physics steps a second whatever the frame
  rate, counting positions in 1/256 pixel. A frame shows everything part
  of the way between the last two steps, so motion stays even when frames
  and steps don't line up.
- **Drawing.** Each line of the play area (screen lines 16 to 239) is built
  in a 15-word buffer from the level's tiles and a list of sprites, then
  compared with DMCP's screen buffer, which always holds what the LCD
  shows. Only the lines that changed are sent, with `LCD_write_line` as
  DB48x does. Standing still sends nothing but the score line when the
  time changes; walking sends about 16 lines a frame; scrolling about 60
  of 240. When nothing has changed, nothing is drawn and the program
  sleeps until the next step. The screen buffer starts at an odd address,
  so the copy goes byte by byte.
- **Levels.** Each level is 14 rows of up to 224 tiles, two tiles a byte,
  plus a list of enemies that appear as the camera reaches them. Blocks
  that are hit, broken or collected are one bit each in a separate map, so
  the level data stays in the program.
- **Sound.** The beeper plays one note at a time. Music and effects are two
  channels: an effect takes over the beeper while it plays and the music
  keeps time underneath. All the tunes are original.
- **Keys.** Left and right come from the keys held now (`read_key`). DMCP
  repeats a held key and the scan can miss one, so a jump only counts when
  a jump key is seen after none was seen for 60 ms.

The source is in `src/`: `head.s` (memory map, start, main loop, quit),
`play.s` (timing, the hero, blocks, collisions), `objs.s` (enemies, items,
the sprite list), `draw.s` (line renderer, text, keys, power), `screens.s`
(title and other screens), `sound.s` (music and effects) and `data.s`
(tiles, sprites, font, levels, tunes).

## Building

`src/data.s` is made by `tools/gendata.py` from `tools/art.py` (tiles,
sprites, font), `tools/levels.py` (the three levels, built with small
helpers like `pit` and `pipe`) and `tools/music.py` (tunes and effects).
`tools/build.py` makes the release files in `dist/` (see
[Install](#install)) and the program for the tests in `build/`, with the
build shared by all games, [`tools/gamebuild.py`](../tools/gamebuild.py).

```
python3 tools/gendata.py                # after changing art, levels or music
python3 tools/gendata.py --preview DIR  # also PNGs of the sprites and levels
python3 tools/build.py                  # all models -> dist/
python3 tools/build.py --model dm42     # only the original DM42
```

To hear the music on a PC, `tools/music.py` can write a WAV file:

```
cd tools && python3 -c "import music; music.wav('bolt.wav', ['MUS_TITLE', 'MUS_MAIN'])"
```

## Tests

`tests/emu.py` runs the program in a Cortex-M4 emulator (unicorn) with fake
DMCP calls: a screen buffer at an odd address, a display that only shows
the lines the program sends, a keyboard that can repeat held keys and a
scan that can miss them, and the beeper. `tests/bot.py` is a simple test
player.

- `tests/test_play.py`: the test player clears 1-1 on its own and, unable
  to be hurt, plays all three levels to the end; the display always matches
  the screen buffer; quitting stores `BoltBest`.
- `tests/test_blocks.py`: coins, the battery, growing, breaking a brick.
- `tests/test_enemies.py`: stomping, shells, a kicked shell knocking out a
  crawler, getting hurt small and big.
- `tests/test_screen.py`: lines sent standing, walking and scrolling, and
  no frames drawn when nothing moves.
- `tests/test_keys.py`: a held jump key with repeats and missed scans jumps
  once; quick taps each jump.
- `tests/test_sound.py`: the notes of the tunes and an effect, mute,
  faster music when time is short, silence when paused, `BoltSound` stored.

```
python3 tools/build.py
for t in tests/test_*.py; do python3 $t; done
```

`tests/demo_screens.py` makes `screenshots.png`.
