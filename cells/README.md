# Cells for DB48x / DB50x

A laboratory of cellular automata in native ARM Thumb-2 code: the Game of
Life and its relatives, spirals, one-dimensional rules, Lenia and
reaction-diffusion. Every rule can be edited while it runs.

![Life, cyclic spirals, Lenia gliders with their rule, coral growth, the Sierpinski triangle, Lenia cells](screenshots.png)

## Requirements

Cells needs a special build of DB48x with the built-in ARM assembler (`ASM`),
native `Code` objects and data objects (native API 5):
[**DB48X 0.10.0s3**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s3)
or later. The [main page](../README.md#firmware) explains how to install it.
On older builds it stops with a message. The same program runs on the
original DM42, or the DM42n and DM32. It needs about 56 KB of free memory
besides itself while it runs.

## Install

Copy `Cells.48s` to the calculator's `STATE` folder, load it with **Merge
state**, and run `Cells`. Or assemble it there: copy `Cells_src.txt` to `DATA`, then

```
"Cells_src.txt" RCL ASM 'Cells' STO
```

## Families and rules

| Family | Cells | The rule |
|---|---|---|
| LIFE | 416 x 220 | BORN and SURVIVE: how many of the 8 neighbours; STATES 2 to 8 (with more than 2, cells that die fade away and can't be born meanwhile: "Generations" rules) |
| CYCLIC | 200 x 110 | A cell goes to the next of its STATES when THRESHOLD neighbours are there already; RANGE 1 to 3, SQUARE or CROSS |
| LINE | 416 wide | Rules 0 to 255 of one-dimensional automata, scrolling up |
| LENIA | 100 x 55 | A continuous Life (Bert Chan): the mean over a smooth ring of a RADIUS, growth where it is near GROWTH AT within a WIDTH, a TIME STEP |
| REACTION | 100 x 55 | Two chemicals (Gray-Scott): FEED, KILL, and how fast each spreads |

All grids are joined left to right and top to bottom.

## Keys

| Key | Action |
|---|---|
| F1 | The rule: one line, all, none |
| ▲ ▼, + − | Choose a line, change it |
| 0 to 8 | On BORN or SURVIVE: switch that number of neighbours on or off |
| F2, F3 | Next preset, next family |
| F4 | Draw: 8 2 4 6 move, 5 changes a cell (LIFE, magnified), drops random cells (CYCLIC), a creature (LENIA) or a drop (REACTION); F5 runs on |
| F5, . | Pause or run, one step |
| ENTER, backspace | Start again with a new soup, clear |
| F6, EXIT | Help, quit; the rules are kept in `CellsData` |

## How it works

LIFE handles 32 cells at a time: three-cell sums as bits, added across three
rows into four bit planes of counts, compared with the rule's numbers. A
generation of 91,520 cells takes about 0.6 million cycles, 4 ms on a DM42n
(estimated). LENIA sums up to 500 weighted neighbours per cell with the
processor's dual multiply-add, and skips the empty part of the grid: about 30
ms a step for the ORBIUM preset, 70 ms for the big one. LENIA and REACTION
values are interpolated and dithered to 400 x 220 pixels.

## Building and tests

```
python3 cells/tools/build.py          # -> cells/dist/
python3 cells/tests/test_cells.py
```

It uses the shared build ([`tools/gamebuild.py`](../tools/gamebuild.py)) and
the code of [`common/`](../common/): start and quit, memory, keys, power, the
back buffer, text, the menu and the parameter panel. The tests compare LIFE,
CYCLIC and LINE step by step with a plain Python version, for random rules.
