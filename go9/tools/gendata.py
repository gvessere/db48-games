#!/usr/bin/env python3
"""Generates src/data.s: the texts and the font of Go."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'common'))
from gen import common_data, strings, words        # noqa: E402

TEXTS = dict(
    GO='Go', REPLAY='Replay', PASS='pass', RESIGN='resign', TAKEN='Taken ', TO=' : ', DOT='. ', OF=' of ',
    COLON=': ', VS=' - ', HLEVEL='7 9 hint level ',
    KEYS1='5 play   0 pass', KEYS2='F1 hint  F2 undo', KEYS3='F3 redo  F4 area', KEYS4='F5 log EXIT menu',
    TKEYS1='F5 log', TKEYS2='EXIT move now',
    RKEYS1='4 6 back, next', RKEYS2='8 2 start, end', RKEYS3='5 plays them', RKEYS4='EXIT the list',
    BMOVES='Black to move', WMOVES='White to move', EXITAGAIN='EXIT again: menu', RESIGNAGAIN='. again: resign',
    PASSED='Pass. Your turn', OVERC='Over: ', NOW='Now: ', THINKING='Thinking...',
    LOG='Engine log (F5 back)', PLAYAS='Play as', **{'1B': '1 Black', '2W': '2 White', '3P': '3 Two players'},
    LEVEL='Level   ', PLUSMINUS='  + -  ', **{'4PLAYER': '4 Player: ', '4BLACK': '4 Black: ', '5WHITE': '5 White: '},
    START='ENTER  start', CONTINUE='ENTER  continue', NEWGAME='F1     new game', HISTORY='F2    past games',
    QUIT='EXIT  quit', VERSION='$VERSION$', NOGAMES='No games yet', PASTGAMES='Past games (',
    HISTKEYS='ENTER replay  F1 resume  EXIT back', OVER='Game over', RESULTC='Result: ',
    OVERHELP1='Undo moves (F2) to play on from earlier.', OVERHELP2='ENTER  resume it anyway',
    OVERHELP3='EXIT   back to the list')
# Good shapes for the random games: 3 x 3 patterns around the point to play (the
# ones of MoGo, as written in Petr Baudis' michi): X and O the two colours
# (either way round), . empty, x not X, o not O, ? anything, blank the border
PATTERNS = [('XOX', '...', '???'), ('XO.', '...', '?.?'), ('XO?', 'X..', 'x.?'), ('.O.', 'X..', '...'),
            ('XO?', 'O.o', '?o?'), ('XO?', 'O.X', '???'), ('?X?', 'O.O', 'ooo'), ('OX?', 'o.O', '???'),
            ('X.?', 'O.?', '   '), ('OX?', 'X.O', '   '), ('?X?', 'x.O', '   '), ('?XO', 'x.x', '   '),
            ('?OX', 'X.O', '   ')]
# Colours a cell can have, as bits: 0 empty, 1 X, 2 O, 3 border
CELLS = {'.': 1, 'X': 2, 'O': 4, ' ': 8, 'x': 13, 'o': 11, '?': 15}


def patterns():
    """Every pattern turned, mirrored and with colours swapped, as words of 8
    cells of 4 bits: top left, top, top right, left, right, bottom left..."""
    out = set()
    for pat in PATTERNS:
        a = [[CELLS[c] for c in r] for r in pat]
        for _ in range(2):
            for _ in range(2):
                for _ in range(4):
                    a = [list(r) for r in zip(*a[::-1])]
                    v = [a[r][k] for r in range(3) for k in range(3) if (r, k) != (1, 1)]
                    out.add(sum(m << (4 * i) for i, m in enumerate(v)))
                a = [r[::-1] for r in a]
            a = [[m & 9 | (m & 2) << 1 | (m & 4) >> 1 for m in r] for r in a]
    return sorted(out)


LEVELS = ['40 games', '150 games', '500 games', '1500 games', '2 s', '5 s', '10 s', '20 s', '40 s', '60 s']


def main():
    out = common_data()
    for k, v in TEXTS.items():
        out += f'STR_{k}:\t.asciz "{v}"\n'
    out += '        .align 2\n' + strings('LEVELTXT', [f'({x} a move)' for x in LEVELS])
    pats = patterns()
    out += f'        .equ NPATS, {len(pats)}\n@ Shapes (see patterns in tools/gendata.py)\nPATS:\n' + words(pats)
    out += '''SRC_LOAD:       .asciz "IFERR 'Go9Data' RCL THEN DROP Data \\"\\" END"
@ Go9Data is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'Go9Data' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { Go9Data } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'Go9Data' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
SRC_LOST:       .asciz "DROP 0 FREEZE"
        .align 2
'''
    open(os.path.join(SRC, 'data.s'), 'w').write(out)


if __name__ == '__main__':
    main()
