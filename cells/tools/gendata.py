#!/usr/bin/env python3
"""Generates src/defs.s and src/data.s: parameters, presets, patterns, texts
and the font of Cells."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'common'))
from gen import common_data, params, rows, strings      # noqa: E402

SPEED = ('SPEED', 'S_SPEED', 0, 0, 1, ['1/S', '2/S', '5/S', '10/S', '20/S', 'MAX'])
FAM = [
    ('LIFE', [('BORN', 'S_BORN', 0, 511, 1, 8), ('SURVIVE', 'S_SURV', 0, 511, 1, 8),
              ('STATES', 'S_STATES', 2, 8, 1, 0), ('DENSITY %', 'S_DENS', 1, 99, 1, 0)]),
    ('CYCLIC', [('STATES', 'S_CN', 2, 16, 1, 0), ('THRESHOLD', 'S_CT', 1, 24, 1, 0),
                ('RANGE', 'S_CR', 1, 3, 1, 0), ('SHAPE', 'S_CS', 0, 0, 1, ['SQUARE', 'CROSS'])]),
    ('LINE', [('RULE', 'S_RULE', 0, 255, 1, 0),
              ('START', 'S_LSTART', 0, 0, 1, ['ONE CELL', 'RANDOM'])]),
    ('LENIA', [('RADIUS', 'S_LR', 3, 13, 1, 0), ('GROWTH AT', 'S_LMU', 50, 450, 1, 3),
               ('WIDTH', 'S_LSG', 50, 900, 2, 4), ('TIME STEP', 'S_LDT', 2, 50, 1, 2),
               ('START', 'S_LSTA', 0, 0, 1, ['GLIDERS', 'SOUP'])]),
    ('REACTION', [('FEED', 'S_RF', 0, 1000, 5, 4), ('KILL', 'S_RK', 0, 1000, 5, 4),
                  ('DIFFUSE A', 'S_RDU', 10, 240, 5, 3), ('DIFFUSE B', 'S_RDV', 10, 240, 5, 3)])]


def b(s):
    return sum(1 << int(d) for d in s)


# Values of the family's parameters, the start (LIFE: 0 soup, 1 small soup,
# 2 the pattern, 3 one cell), the speed
PRE = [
    [('CONWAY', (b('3'), b('23'), 2, 30), 0, 4), ('GLIDER GUN', (b('3'), b('23'), 2, 30), 2, 4),
     ('BRIAN\'S BRAIN', (b('2'), 0, 3, 20), 0, 4), ('STAR WARS', (b('2'), b('345'), 4, 25), 0, 4),
     ('DAY AND NIGHT', (b('3678'), b('34678'), 2, 50), 0, 5), ('HIGHLIFE', (b('36'), b('23'), 2, 30), 0, 4),
     ('CORAL', (b('3'), b('45678'), 2, 45), 1, 5), ('MAZE', (b('3'), b('12345'), 2, 40), 1, 4),
     ('REPLICATOR', (b('1357'), b('1357'), 2, 30), 2, 3), ('SNOWFLAKE', (b('1'), b('012345678'), 2, 30), 3, 3),
     ('ANNEAL', (b('4678'), b('35678'), 2, 50), 0, 4), ('FROGS', (b('34'), b('12'), 3, 25), 0, 4)],
    [('DEMONS', (14, 1, 1, 1), 0, 5), ('SPIRALS', (3, 3, 1, 0), 0, 4), ('BIG SPIRALS', (8, 5, 3, 0), 0, 5),
     ('TURBULENCE', (5, 5, 2, 0), 0, 5), ('MOSAIC', (6, 2, 2, 1), 0, 5), ('CUBES', (4, 2, 1, 1), 0, 4)],
    [('RULE 30', (30, 0), 0, 5), ('SIERPINSKI 90', (90, 0), 0, 5), ('RULE 110', (110, 1), 0, 5),
     ('TRAFFIC 184', (184, 1), 0, 5), ('RULE 150', (150, 0), 0, 5), ('RULE 54', (54, 1), 0, 5),
     ('RULE 73', (73, 1), 0, 5)],
    [('ORBIUM', (9, 150, 150, 10, 0), 0, 5), ('BIG ORBIUM', (13, 150, 150, 10, 0), 0, 5),
     ('FIZZ', (7, 156, 224, 10, 1), 0, 5), ('GELATIN', (6, 260, 360, 10, 1), 0, 5),
     ('SMALL WORLD', (5, 150, 165, 20, 1), 0, 5)],
    [('MITOSIS', (365, 645, 210, 105), 0, 5), ('CORAL', (545, 620, 210, 105), 0, 5),
     ('MAZE', (290, 570, 210, 105), 0, 5), ('WORMS', (460, 630, 210, 105), 0, 5),
     ('CHAOS', (260, 510, 210, 105), 0, 5), ('HOLES', (390, 580, 210, 105), 0, 5),
     ('SPOTS', (300, 620, 210, 105), 0, 5)]]
GUN = '''........................O
......................O.O
............OO......OO............OO
...........O...O....OO............OO
OO........O.....O...OO
OO........O...O.OO....O.O
..........O.....O.......O
...........O...O
............OO'''


def main():
    defs = '@ (made by tools/gendata.py)\n'
    defs += '        .equ GSIDE, 25\n'
    open(os.path.join(SRC, 'defs.s'), 'w').write(defs)
    out = common_data()
    out += '@ The parameter tables of the families, their number of entries, their\n'
    out += '@ presets (label, number, names)\nFAMTAB:\n'
    for i, (n, p) in enumerate(FAM):
        out += f'        .word PT{i}, {len(p) + 1}, PR{i}, {len(PRE[i])}, PN{i}, {p[0][1]}\n'
    for i, (n, p) in enumerate(FAM):
        out += params(f'PT{i}', p + [SPEED])
        for name, v, st, sp in PRE[i]:
            assert len(v) == len(p), name
        out += f'PR{i}:\n' + ''.join('        .hword ' + ', '.join(map(str, v + (st, sp))) + '\n'
                                    for _, v, st, sp in PRE[i])
        out += '        .align 2\n' + strings(f'PN{i}', [x[0] for x in PRE[i]])
    out += strings('FAMNAMES', [n for n, _ in FAM])
    out += '@ The glider gun: x, y of its cells, then 255\nGUN:\n'
    cells = [v for y, r in enumerate(GUN.split('\n')) for x, ch in enumerate(r) if ch == 'O'
             for v in (x, y)]
    out += rows(cells + [255]) + '        .align 2\n'
    g = open(os.path.join(HERE, 'glider.bin'), 'rb').read()
    assert len(g) == 625
    out += '@ A creature of LENIA for radius 9 (25 x 25, 0..255)\nORB:\n' + rows(g)
    out += '        .align 2\n@ 8 x 8 ordered dither thresholds, x 512 + 256\nBAYER8:\n'

    def bay(x, y, n=3):
        v = 0
        for k in range(n):
            xb, yb = (x >> k) & 1, (y >> k) & 1
            v |= ((xb ^ yb) << 1 | yb) << (2 * (n - 1 - k))
        return v
    for y in range(8):
        out += '        .hword ' + ', '.join(str(bay(x, y) * 512 + 256) for x in range(8)) + '\n'
    out += strings('MENU', ['RULE', 'PRESET', 'FAMILY', 'DRAW', 'PAUSE', 'HELP'])
    out += strings('MENUP', ['RULE', 'PRESET', 'FAMILY', 'DRAW', 'RUN', 'HELP'])
    help_ = ['Cells $VERSION$', 'F1     the rule: one line, all, none',
             '       arrows choose, + - change', '       BORN, SURVIVE: 0 to 8 switch',
             '       a number of neighbours', 'F2 F3  next preset, next family',
             'F4     draw: 8 2 4 6 move, 5 draws', 'F5     pause, run',
             '.      one step', 'ENTER  start again (a new soup)', '<-     clear',
             'EXIT   quit (the rules are kept)']
    out += strings('HELPTXT', help_) + f'        .equ NHELP, {len(help_)}\n'
    out += '''SRC_LOAD:       .asciz "IFERR 'CellsData' RCL THEN DROP Data \\"\\" END"
@ CellsData is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'CellsData' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { CellsData } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'CellsData' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
        .align 2
'''
    open(os.path.join(SRC, 'data.s'), 'w').write(out)


if __name__ == '__main__':
    main()
