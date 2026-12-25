# Mochi for DB48x / DB50x

A rolling-blob game in native ARM Thumb-2 code for the DB48x firmware on
SwissMicros calculators. You don't move Mochi: you tilt the world. The
whole screen leans, and Mochi, a soft wobbly blob of jelly, rolls down
whichever way the ground now slopes. Squash it and let go, and the world
jolts up and throws it into the air. Press 2 and Mochi splits into up
to eight little Mochis that roll on their own and squeeze through gaps
the big one can't; when they touch again, they merge. Five levels of
smooth hills, caves, cliffs and sky, and every berry makes Mochi visibly
bigger.

![The title with Mochi on its stage, little Mochis on a frozen pond, an ice slide under icicles, ledges and a mushroom in the cliffs, stalactites in the canyon, the climb in the sky](screenshots.png)

## Requirements

Mochi needs a special build of DB48x with the built-in ARM assembler
(`ASM`) and native `Code` objects, run from RPL memory. Official DB48x
releases don't have these yet. Use the unofficial build
[**DB48X 0.10.0s**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s)
from the [`built-in-assembler` branch of gvessere/db48x](https://github.com/gvessere/db48x/tree/built-in-assembler).
The [main page](../README.md#firmware) explains how to install it.

The game runs on either hardware: the original DM42, or the DM42n and
DM32. It takes 43 KB of memory, and another 45 KB while it runs.
It finds out which calculator it is on when it starts.

## Install

Download the two files from the [latest release](https://github.com/gvessere/db48-games/releases/latest):

| File | What it is |
|---|---|
| `Mochi.48s` | The program, ready to run |
| `Mochi_src.txt` | The source without its comments, for `ASM` on the calculator |

The quickest way: copy `Mochi.48s` to the calculator's `STATE` folder and
load it with **Merge state** from the setup menu. Merging adds the `Mochi`
variable and keeps everything else. The file starts with the program
itself, with no comment lines, so it can also go in the `library` folder.

Or assemble it on the calculator: copy `Mochi_src.txt` to the `DATA` folder,
then

```
"Mochi_src.txt" RCL ASM 'Mochi' STO
```

and purge the text file afterwards to free its memory. It gives the same
program as `Mochi.48s`: a few instructions get a shorter encoding, and
the tests check that it plays the same, bit for bit.

Run the game with `Mochi`.

## Playing

On the title screen, Mochi plays on a little stage (the real physics:
the demo leans the world, squashes and jumps). **ENTER** starts, **0**
turns the sound on or off, **EXIT** quits.

| Action | Keys |
|---|---|
| Tilt the world left / right | hold 4 / 6 (or 1 / 3) |
| Squash, then jump | hold 8 (or ENTER, 5, 7, 9, +, ×, ↑, or 4 and 6 together), let go |
| Split | 2 |
| Merge (the Mochis pull together) | − |
| Pause | R/S or EXIT (EXIT again quits the level) |
| Sound on / off | 0 |

- The screen leans with the tilt (up to 24 degrees) while gravity stays
  straight down on the screen, so the ground slopes and Mochi rolls the
  way the world leans. A slope steeper than the tilt still needs a run-up
  or a jump.
- Hold the jump key and Mochi squashes flat against the ground it sits
  on, and the world sinks a little; let go and the world jolts and throws
  Mochi straight out of the ground (perpendicular to it, so off a slope
  at a slant). The longer it was squashed, the higher: up to about 120
  pixels after a second. Mochi keeps its speed in the air, so jump while
  rolling to clear a step. A jump works only from the ground.
- **Berries** make Mochi bigger: each one adds its mass, and the radius
  goes as the square root of the mass, from 9 pixels at the start up to
  30.
- **2 splits** the biggest Mochi into as many little ones as there is
  room for (eight Mochis at most, each with at least one berry of mass),
  which fly apart. They all roll with the tilt and jump together, and
  each eats berries and gets stung on its own. Three seconds after a
  split, Mochis that touch merge into one, their masses added. **−**
  merges them at once: for up to four seconds every Mochi is pulled
  towards the others (it can even float up to them) and merges as soon
  as it touches one. Some
  levels hide berries in pockets under the ground, behind slots only
  little Mochis fit through (split again to get out if they merged
  inside; in the Caves, a ramp leads out).
- Leave the keys alone for two seconds and the Mochis come alive: each
  on its own rhythm, it looks left, then right, hops in place, hops a
  little to the left and to the right, and hops once more.
- **Urchins** sting: a Mochi loses three berries of mass, is
  pushed away and blinks for a moment; if it is as small as it gets, it
  is gone, and when the last one is gone, Mochi starts again from the
  last **flag** reached.
- Each level ends at the **flower**. Your score: 100 a berry, 1000 more
  for all of them, and 20 a second under five minutes. The best score is
  kept with the sound setting in a data object in the variable `MochiData`
  (DB48X native API 5 or later; with an older one, nothing is saved).

### The levels

Each is a minute or two of rolling, longer to find every berry. **Ice**
(a glassy rim, with bands of light inside) has almost no grip: Mochi
speeds up faster there and glides on. **Mushrooms** throw it up, higher
than a jump. Wherever you fall, there is a way out.

1. **Meadow**: hills to learn on, the first mushrooms, stones over a
   frozen pond, a tower of ledges, a slide with a jump at its end.
2. **Caves**: a low tunnel, a pocket with a ramp out, a shaft to climb
   from ledge to ledge, an ice cave with a long slide under icicles.
3. **Cliffs**: islands over deep valleys, a wall to climb by its ledges,
   a ski jump, crooked beams over urchins.
4. **Canyon**: slides (two of them ice), crevasses to clear, a frozen
   half pipe, a staircase, a cave of stalactites, floating beams.
5. **Sky**: a climb to a frozen summit, then from cloud to cloud, and a
   last slide down.

## How it works

**A blob** is a bag of jelly: a ring of 24 points, simulated live, 60
times a second, in single-precision floating point (the calculator's
FPU); nothing is precomputed. Each step, every point keeps its speed and
gets gravity, which points the way the world is tilted. Then four passes
of constraints, in the manner of position-based dynamics: each edge is
pulled part of the way back to its length (so the skin stretches), the
area back to its size (the pressure inside), the shape a little towards
a circle turned as the blob is turned (weakly, and less the bigger it
is, so it squishes when it lands, wobbles, and sags under its own weight
into a dome with a flat bottom), and points inside the ground are pushed
out. Points touching the ground lose part of their sliding speed, so the
ring rolls rather than slides; three light spots on the body turn with
it. Squashing pulls the shape towards a wide, flat ellipse along the
ground it touches instead. Growing just changes the radius the
constraints aim for, a little each step.

A blob's points are up to 8 pixels apart, more when it stretches, so the
middles of its edges are kept out of the ground too: a thin ledge or a
sharp corner does not poke in between two points. An outline squashed
until it folds over itself is pulled back harder until it unfolds.

**Many blobs.** There can be up to eight. Each is a record of about
1.2 KB (its points and its own values): too much for the native code's
small stack, so, as Chess does for its hash table, the game borrows
memory from RPL: it pushes a 12 KB text on the RPL stack, finds where it
landed (by its first bytes, just after the running code), and uses it.
Nothing else is allocated while the game runs, so it cannot move; it is
dropped before quitting. After each step, every two blobs that touch
either merge (the lighter into the heavier, which then grows smoothly)
or, within three seconds of a split, push each other's points out of
their outlines, and move apart as a whole if one is deep in the other. The camera follows their centre of mass.

**The ground** is not made of tiles. Each level is drawn from smooth
shapes on a PC (`tools/levels.py`) and kept as a *signed distance field*:
the distance to the nearest edge of the ground, sampled every 8 pixels,
negative inside. The blob collides with it (the field's slope gives the
way out), and the renderer draws it: each screen line interpolates the
field between samples, white where it is positive, a black edge just
inside, hatching deeper. So the hills stay smooth curves at any camera
position and any angle. Distances are kept up to 12 pixels only, and the field is
stored in blocks of 8 × 4 samples, each block once however often it is
used, with a map of the blocks. The five levels (7700 to 9600 pixels
wide) would still take 98 KB: `tools/pack.py` packs them into 18 KB (each
sample is guessed from its neighbours, and the errors go through an
adaptive arithmetic coder), and the game unpacks one level when it starts.

**Ice** is a bit in the map, for blocks of 64 × 32 pixels: points touching
the ground there lose almost none of their sliding speed, and the inside
is drawn with a thin inner line and bands of slanted lines.

**Can the levels be finished?** `tools/route.py` makes sure: `route.c`
does the physics exactly as the game does, bit for bit, and explores each
level until it finds keys that lead to the flower without touching an
urchin; `tests/test_routes.py` plays them on the real program. With
`--traps`, it also looks for a way on from the ground everywhere, for a
small, a middling and a full-size Mochi.

**Drawing**: the view turns with the tilt, around the camera: screen
pixel (x, y) shows the world point camera + x (cos, -sin) + y (sin, cos).
The screen is cut into cells of 8 × 4 pixels, and the field is worked out
only at their corners, in fixed point (bilinear between the 4 samples
around): a row of 53 corners every 4 lines, about 3,000 a frame. Inside a
cell it goes linearly, down its sides and then along the line, so only
the cells an edge crosses are worked out pixel by pixel; a line whose
corners above and below are all in the sky, or all deep in the ground, is
filled at once. (Corners every 8 lines would be half the work, but a
ledge a few pixels thick could fall between two rows.) The inside of the ground
is a grey of dots fixed on the screen, which doesn't shimmer as the view
turns. The blob is filled between the crossings of its outline (its
points turned onto the screen), then the sprites go on top, upright. Each
line is built in a small buffer and compared with the screen buffer: only
the lines that changed are sent to the LCD. A frame shows the blob, the
camera and the tilt part of the way between the last two physics steps,
so the motion is smooth whatever the frame rate. A frame with one Mochi
takes about 0.65 million instructions (about 1 million with eight); a
physics step, about 35,000 per Mochi.

## Source layout

| Path | Contents |
|---|---|
| `src/unpack.s` | Unpacks a level's ground |
| `src/head.s` | Settings, memory map, startup, main loop, quit |
| `src/play.s` | A level: timing, keys, objects, the camera |
| `src/blob.s` | The blob's physics, the distance field |
| `src/draw.s` | Rendering the play area: ground, blob, sprites |
| `src/text.s` | Score line, rectangles, text, keys and power |
| `src/screens.s` | Title, level intro, level clear, pause, the end |
| `src/sound.s` | Music and sound effects on the beeper (as in Bolt) |
| `src/data.s` | Levels, sprites, font, tunes, physics constants (generated) |
| `tools/build.py` | Builds the release files into `dist/` and the test program into `build/` |
| `tools/gendata.py` | Generates `src/data.s` |
| `tools/levels.py` | The five levels, as shapes |
| `tools/sim.py` | The blob's physics in Python, step for step as in `blob.s`: to tune the numbers (they go to `data.s` from here) |
| `tools/art.py`, `tools/music.py` | Sprites and font; tunes and effects (all original) |
| `tools/preview.py` | Draws each level as the game does, with its objects, to `build/` |
| `tests/emu.py` | Unicorn emulator with DMCP and DB48x API stubs |
| `tests/bot.py` | A test player |
| `tests/test_play.py` | From one level to the next, and the end |
| `tests/test_calcasm.py` | The program built by the calculator's `ASM` plays exactly like the one built by GNU as |
| `tests/play_level.py` | One level with the test player |
| `tests/demo_screens.py` | Makes `screenshots.png` |

### Building

```
python3 tools/build.py                  # -> dist/
python3 tools/build.py --name MyMochi    # another variable name
```

It needs Python 3 with `numpy` and `scipy` (for the distance fields) and
the ARM binutils (`binutils-arm-none-eabi` on Debian/Ubuntu,
`arm-none-eabi-binutils` on Homebrew), and uses the build shared by all
games, [`tools/gamebuild.py`](../tools/gamebuild.py).

### Tests

Build and test on a PC (also needs `unicorn` and `pillow`):

```
python3 tools/build.py
python3 tests/test_play.py
DB48ASM=path/to/db48asm python3 tests/test_calcasm.py
```

`CALC_MODEL=dm42` makes the emulator act as an original DM42 (its
processor and DMCP addresses) instead of a DM42n. `test_calcasm.py` needs
`db48asm`, a host build of DB48x's assembler (`src/assembler.cc` of the
`built-in-assembler` branch with a small `main`), and is skipped without
it.
