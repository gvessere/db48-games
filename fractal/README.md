# Fractal for DB48x / DB50x

Fly through the Mandelbrot set, the Burning Ship, the Tricorn, the Celtic
and their Julia sets, magnified up to 2^40 (a million million) times, in native ARM Thumb-2
code.

![Mandelbrot, seahorse valley, a small copy with the parameters, Burning Ship, a Julia set, lightning as lines](screenshots.png)

## Requirements

Fractal needs a special build of DB48x with the built-in ARM assembler (`ASM`),
native `Code` objects and data objects (native API 5):
[**DB48X 0.10.0s3**](https://github.com/gvessere/db48x/releases/tag/v0.10.0s3)
or later. The [main page](../README.md#firmware) explains how to install it.
On older builds it stops with a message. The same program runs on the
original DM42, or the DM42n and DM32. It needs about 31 KB of free memory
besides itself while it runs.

## Install

Copy `Fractal.48s` to the calculator's `STATE` folder, load it with **Merge
state**, and run `Fractal`. Or assemble it there: copy `Fractal_src.txt` to `DATA`, then

```
"Fractal_src.txt" RCL ASM 'Fractal' STO
```

## Keys

| Key | Action |
|---|---|
| 8 2 4 6 | Move by 32 pixels (hold to go on) |
| + − | Zoom in, out, at the centre |
| × ÷ | The same, also while the parameters are shown |
| F1 | Parameters: one line, all, none; ▲ ▼ choose, + − change |
| F2 | Next of 14 places |
| F3 | Next fractal |
| F4 | The Julia set of the point at the centre, and back |
| F5 | Shading: smooth greys, bands, lines |
| . or 0 | Where we are, with a cross at the centre, or nothing |
| ENTER | The whole fractal |
| F6, EXIT | Help, quit; the view is kept in `FractalData` |

Parameters: SHADING, CONTRAST (how often the greys come back), DETAIL (more
iterations), INSIDE (the set itself black or white).

## How it works

The picture comes in four passes, a point every 8, 4, 2 and then 1 pixels, and
any key interrupts it. Moving keeps what is computed and only works out the
new strip. Up to a zoom of 2^16 the iteration runs on 32-bit fixed point
(about 26 cycles a turn), beyond on 64 bits (about 90). The whole Mandelbrot
set takes about a third of a second on a DM42n (estimated); a deep zoom shows a rough
picture in about a second and can take most of a minute to become sharp. The
greys are smooth because a fraction is added to the number of iterations,
from how far the point went when it escaped.

## Building and tests

```
python3 fractal/tools/build.py          # -> fractal/dist/
python3 fractal/tests/test_fractal.py
```

It uses the shared build ([`tools/gamebuild.py`](../tools/gamebuild.py)) and
the code of [`common/`](../common/): start and quit, memory, keys, power, the
back buffer, text, the menu and the parameter panel. The tests compare
iteration counts with exact integers.
