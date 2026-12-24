#!/usr/bin/env python3
"""Generates src/defs.s and src/data.s: constants, tables, the parameters,
presets and scenes of Goo, the texts and the font."""
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'common'))
from gen import common_data, f32, params, strings, words     # noqa: E402

NP = 16
K = [('ZERO', 0), ('HALF', .5), ('ONE', 1), ('EPS', 1e-4), ('DAMP', .998),
     ('VMAX', 7), ('LFAC', 2 * math.sin(math.pi / NP)),
     ('AFAC', NP / 2 * math.sin(2 * math.pi / NP)), ('GROW', .06),
     ('RP', 1.5), ('XMAX', 400 - 1.5), ('YMAX', 219 - 1.5), ('INVNP', 1 / NP),
     ('16', 16), ('P01', .01), ('P003', .003), ('INVH', 1 / 219),
     ('1P1', 1.12), ('CX', 200), ('CY', 109), ('IMPACT', 2.2), ('INSET', 2.2),
     ('RCAP', 42), ('TWO', 2), ('CLOSE', .16),
     ('DEEP', 9), ('UNFOLD', .15)]
SCENES = ['TANK', 'PEGS', 'SLOPES', 'STIR', 'FUNNEL']
OBS = [[],
       [(70, 120, 70, 120, 11), (150, 165, 150, 165, 11), (200, 95, 200, 95, 13),
        (250, 165, 250, 165, 11), (330, 120, 330, 120, 11)],
       [(-5, 70, 230, 110, 4), (170, 178, 405, 138, 4)],
       [(110, 116, 290, 116, 5)],
       [(-5, 60, 168, 128, 4), (405, 60, 232, 128, 4),
        (200, 188, 200, 188, 12)]]
# name, offset, lowest, highest, step, decimals (or the names)
PARAMS = [('GRAVITY', 'S_GRAV', 0, 60, 2, 2), ('DIRECTION', 'S_DIR', 0, 0, 1, None),
          ('STIFFNESS', 'S_STIFF', 0, 100, 5, 0), ('PRESSURE', 'S_PRES', 0, 100, 5, 0),
          ('ROUNDNESS', 'S_ROUND', 0, 100, 5, 0), ('VISCOSITY', 'S_VISC', 0, 100, 5, 0),
          ('FRICTION', 'S_FRIC', 0, 100, 5, 0), ('BOUNCE', 'S_BNC', 0, 100, 5, 0),
          ('STICKINESS', 'S_STK', 0, 100, 5, 0), ('HEAT', 'S_HEAT', 0, 100, 5, 0),
          ('MERGE', 'S_MERGE', 0, 0, 1, ['OFF', 'ON']), ('SIZE', 'S_SIZE', 6, 40, 1, 0),
          ('BLOBS', 'S_COUNT', 1, 24, 1, 0), ('STIR', 'S_STIR', -20, 20, 1, 0),
          ('SCENE', 'S_SCENE', 0, 0, 1, SCENES), ('FACES', 'S_FACES', 0, 0, 1, ['OFF', 'ON'])]
PRESETS = [ # grav dir stif pres round visc fric bnc stk heat merge size cnt stir scene faces
    ('WATER',  (22, 0, 20, 90,  2,  5,  5, 10,  5,  0, 0, 21, 24,  6, 3, 0)),
    ('JELLY',  (20, 0, 45, 60, 15,  0, 60, 25,  0,  0, 0, 24, 10,  0, 1, 1)),
    ('HONEY',  (14, 0, 10, 80,  0, 60, 80,  0, 60,  0, 1, 14, 22,  0, 2, 0)),
    ('RUBBER', (24, 0, 90, 90, 60,  0, 20, 90,  0,  0, 0, 18, 12,  0, 4, 1)),
    ('LAVA LAMP', (6, 0, 15, 80,  5, 20,  5,  0, 15, 100, 1, 18, 12, 0, 0, 0)),
    ('FLOATING', (0, 0, 35, 80, 10,  0,  0, 80, 0,   0, 0, 19, 14,  8, 3, 1))]


def main():
    defs = '@ (made by tools/gendata.py) Constants in the work area\n'
    for i, (n, v) in enumerate(K):
        defs += f'        .equ K_{n}, KC + {4 * i}\n'
    head = open(os.path.join(SRC, 'head.s')).read()
    assert int(re.search(r'NKC, (\d+)', head).group(1)) == len(K), len(K)
    defs += f'        .equ NPAR, {len(PARAMS)}\n        .equ NPRESET, {len(PRESETS)}\n'
    defs += f'        .equ NSCENE, {len(SCENES)}\n'
    open(os.path.join(SRC, 'defs.s'), 'w').write(defs)

    out = common_data() + 'KCONST:\n' + words([f32(v) for _, v in K])
    out += '@ Unit circle at a blob\'s points (cos, sin)\nUNIT:\n'
    out += words([f32(f(2 * math.pi * k / NP)) for k in range(NP)
                  for f in (math.cos, math.sin)])
    out += '@ sin and cos of 24 directions, 15 degrees apart\nDIRS:\n'
    out += words([f32(round(f(2 * math.pi * k / 24), 7)) for k in range(24)
                  for f in (math.sin, math.cos)])
    out += '@ sin of 256 angles (the stirrer; 320 so that cos is 64 further)\nSINES:\n'
    out += words([f32(round(math.sin(2 * math.pi * k / 256), 7)) for k in range(320)])
    out += '@ Scenes: number of thick lines, then x0 y0 x1 y1 radius\nSCENETAB:\n'
    out += '        .word ' + ', '.join(f'SCN{i}' for i in range(len(OBS))) + '\n'
    for i, o in enumerate(OBS):
        out += f'SCN{i}:\n        .word {len(o)}\n' + words([f32(v) for r in o for v in r])
    dirs = ['DOWN'] + [f'{15 * k}' for k in range(1, 12)] + ['UP'] + \
        [f'-{15 * (24 - k)}' for k in range(13, 24)]
    out += params('PARTAB', [p[:5] + ((dirs if p[5] is None else p[5]),) for p in PARAMS])
    out += 'PRESETS:\n'
    for n, v in PRESETS:
        assert len(v) == len(PARAMS)
        out += '        .hword ' + ', '.join(map(str, v)) + '\n'
    out += strings('PRENAMES', [n for n, _ in PRESETS])
    out += strings('MENU', ['PARAMS', 'PRESET', 'SPLIT', 'SCENE', 'PAUSE', 'HELP'])
    out += strings('MENUP', ['PARAMS', 'PRESET', 'SPLIT', 'SCENE', 'RUN', 'HELP'])
    help_ = ['Goo $VERSION$', '4 6    lean gravity left, right',
             '5      gravity straight down', '8 2    kick the blobs up, down',
             '7 9    kick them left, right', '0      blast from the centre',
             '+ -    one more, one less blob', 'F1     parameters: one line, all, none',
             '       arrows choose, + - change', 'F3     split the biggest blob',
             'ENTER  start the scene again', 'EXIT   quit (settings are kept)']
    out += strings('HELPTXT', help_) + f'        .equ NHELP, {len(help_)}\n'
    out += '''SRC_LOAD:       .asciz "IFERR 'GooData' RCL THEN DROP Data \\"\\" END"
@ GooData is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'GooData' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { GooData } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'GooData' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
        .align 2
'''
    open(os.path.join(SRC, 'data.s'), 'w').write(out)


if __name__ == '__main__':
    main()
