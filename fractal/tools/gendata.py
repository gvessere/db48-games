#!/usr/bin/env python3
"""Generates src/defs.s and src/data.s: places, parameters, greys, texts and
the font of Fractal."""
import os
import sys
from fractions import Fraction

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'common'))
from gen import common_data, params, rows, strings      # noqa: E402

KINDS = ['MANDELBROT', 'BURNING SHIP', 'TRICORN', 'CELTIC']
PARAMS = [('FRACTAL', 'S_KIND', 0, 0, 1, KINDS), ('SHADING', 'S_SHADE', 0, 0, 1, ['SMOOTH', 'BANDS', 'LINES']),
          ('CONTRAST', 'S_CONT', 1, 40, 1, 0), ('DETAIL', 'S_DETAIL', 1, 20, 1, 0),
          ('INSIDE', 'S_INSIDE', 0, 0, 1, ['BLACK', 'WHITE'])]
# name, kind, x, y, zoom, shading, contrast, c of a Julia set
PLACES = [
    ('MANDELBROT', 0, '-0.65', '0', 0, 0, 10, None),
    ('SEAHORSE VALLEY', 0, '-0.7436438870371587', '0.1318259042053120', 20, 0, 8, None),
    ('DEEP SEAHORSE', 0, '-0.743643887037158704752191506114774', '0.131825904205311970493132056385139', 52, 0, 6, None),
    ('ELEPHANT VALLEY', 0, '0.2828', '0.0100', 12, 0, 10, None),
    ('LIGHTNING', 0, '-1.3150', '0.0733', 13, 2, 10, None),
    ('LITTLE BROTHER', 0, '-1.7549', '0', 12, 0, 8, None),
    ('BURNING SHIP', 1, '-0.45', '-0.5', 0, 0, 10, None),
    ('SHIP IN THE MAST', 1, '-1.7625', '-0.028', 10, 0, 5, None),
    ('TRICORN', 2, '-0.1', '0', 0, 0, 10, None),
    ('CELTIC', 3, '-0.6', '0', 0, 0, 10, None),
    ('RABBIT', 0, '0', '0', 0, 0, 10, ('-0.123', '0.745')),
    ('DRAGON', 0, '0', '0', 0, 0, 7, ('-0.8', '0.156')),
    ('DENDRITE', 0, '0', '0', 0, 0, 10, ('0', '1')),
    ('GALAXIES', 0, '0', '0', 0, 0, 6, ('-0.7269', '0.1889'))]


def q60(s):
    v = int(round(Fraction(s) * 2 ** 60)) & (2 ** 64 - 1)
    return f'0x{v & 0xFFFFFFFF:08X}, 0x{v >> 32:08X}'


def bayer(x, y):
    v = 0
    for k in range(3):
        xb, yb = (x >> k) & 1, (y >> k) & 1
        v |= ((xb ^ yb) << 1 | yb) << (2 * (2 - k))
    return v


def main():
    open(os.path.join(SRC, 'defs.s'), 'w').write(
        f'@ (made by tools/gendata.py)\n        .equ NPLACE, {len(PLACES)}\n'
        f'        .equ NPAR, {len(PARAMS)}\n        .equ PLSIZE, 48\n        .equ NKIND, {len(KINDS)}\n')
    out = common_data()
    out += '@ Greys 0 (white) to 64 (black): 8 lines of 8 pixels each\nGREYS:\n'
    out += rows([sum(0x80 >> x for x in range(8) if bayer(x, y) < g) for g in range(65) for y in range(8)])
    out += '        .align 2\n' + params('PARTAB', PARAMS)
    out += '@ Places: kind, Julia or not, shading, contrast, x, y, c\nPLACES:\n'
    for n, k, x, y, z, sh, co, c in PLACES:
        out += (f'        .hword {k}, {int(c is not None)}, {sh}, {co}, {z}, 0\n        .word 0\n'
                f'        .word {q60(x)}, {q60(y)}\n        .word {q60(c[0] if c else "0")}, {q60(c[1] if c else "0")}\n')
    out += strings('PLNAMES', [p[0] for p in PLACES])
    out += strings('MENU', ['PARAMS', 'PLACE', 'FRACTAL', 'JULIA', 'SHADING', 'HELP'])
    out += strings('MENUJ', ['PARAMS', 'PLACE', 'FRACTAL', 'BACK', 'SHADING', 'HELP'])
    help_ = ['Fractal $VERSION$', '8 2 4 6  move', '+ -      zoom in, out at the centre',
             '* /      the same, always', 'F1       parameters (+ - change them)',
             'F2 F3    next place, next fractal', 'F4       Julia set of the centre, back',
             'F5       smooth, bands, lines', '. or 0   where we are, a cross',
             'ENTER    the whole fractal', 'EXIT     quit (the view is kept)']
    out += strings('HELPTXT', help_) + f'        .equ NHELP, {len(help_)}\n'
    out += '''SRC_LOAD:       .asciz "IFERR 'FractalData' RCL THEN DROP Data \\"\\" END"
@ FractalData is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'FractalData' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { FractalData } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'FractalData' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
        .align 2
'''
    open(os.path.join(SRC, 'data.s'), 'w').write(out)


if __name__ == '__main__':
    main()
