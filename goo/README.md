# Goo for DB48x / DB50x

A tank of soft blobs that flow, pile up, stick, merge and split, with every
parameter of the physics changed while it runs. It uses the soft-body
physics of [Mochi](../mochi/), in native ARM Thumb-2 code.

![Water and a stirrer, jelly on pegs, honey with its parameters, rubber balls in a funnel](screenshots.png)

## Requirements

Goo needs a special build of DB48x with the built-in ARM assembler (`ASM`),
native `Code` objects and data objects (native API 5):
[**DB48X 0.10.0s3**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s3)
or later. The [main page](../README.md#firmware) explains how to install it.
On older builds it stops with a message. The same program runs on the
original DM42, or the DM42n and DM32. It needs about 36 KB of free memory
besides itself while it runs.

## Install

Copy `Goo.48s` to the calculator's `STATE` folder, load it with **Merge
state**, and run `Goo`. Or assemble it there: copy `Goo_src.txt` to `DATA`, then

```
"Goo_src.txt" RCL ASM 'Goo' STO
```

## Keys

| Key | Action |
|---|---|
| F1 | Parameters: one line, all of them, none |
| ▲ ▼, + − | With the parameters shown: choose one, change it (hold to repeat) |
| F2 | Next preset: water, jelly, honey, rubber, lava lamp, floating |
| F3 | Split the biggest blob |
| F4 | Next scene: tank, pegs, slopes, stirrer, funnel |
| F5 | Pause, run |
| F6 | Help |
| 4 6, 5 | Lean gravity left or right by 15 degrees, straight down again |
| 8 2 7 9 | Kick the blobs up, down, left, right |
| 0 | Blast from the centre |
| + − | With no parameters shown: one more, one less blob |
| ENTER | Start the scene again |
| EXIT | Quit; the settings are kept in `GooData` (see *Data and directories* in the main README) |

## Parameters

| Name | What it does |
|---|---|
| GRAVITY, DIRECTION | How strong, and which way |
| STIFFNESS | How hard the skin keeps its length |
| PRESSURE | How hard a blob keeps its area |
| ROUNDNESS | Pull towards a circle: 0 a liquid, 100 a ball |
| VISCOSITY | How fast wobbling dies |
| FRICTION, BOUNCE | On the walls and lines |
| STICKINESS | How much blobs that touch hold on to each other |
| HEAT | Blobs warm up at the bottom and rise, cool at the top and sink |
| MERGE | Blobs that touch become one; a hard landing splits it again |
| SIZE, BLOBS | Radius, and how many (1 to 24) |
| STIR | Speed of the turning bar (stirrer scene) |
| SCENE, FACES | Where, and whether they have eyes |

## How it works

A blob is a ring of 16 points, moved 60 times a second in single-precision
floating point: Verlet motion, then three passes that restore the edges'
lengths, the area, a little roundness, and push points out of walls. Blobs
collide outline against outline: a point inside another blob goes out through
its nearest edge on its own blob's side, and that edge gives way as much;
blobs deep in each other also move apart as a whole, and an outline squashed
until it folds is pulled back towards round. Pegs and the ends of lines are
tested against the blobs' edges too, not only the points against them. With 24 packed blobs the
estimate is about 85 million cycles a second for the physics (of the DM42n's
160 million); when the processor can't keep up, time slows down rather than
the physics breaking. The original DM42 is half as fast.

## Building and tests

```
python3 goo/tools/build.py          # -> goo/dist/
python3 goo/tests/test_goo.py
```

It uses the shared build ([`tools/gamebuild.py`](../tools/gamebuild.py)) and
the code of [`common/`](../common/): start and quit, memory, keys, power, the
back buffer, text, the menu and the parameter panel. 
