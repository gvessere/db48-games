"""Generates the end of gfx.s for the programs that share it: the dither
patterns and the font."""
import struct

from font import FONT

BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def shades():
    out = []
    for g in range(17):
        for y in range(4):
            b = 0
            for x in range(8):
                if BAYER[y][x & 3] < g:
                    b |= 0x80 >> x
            out.append(b)
    return out


def rows(data, n=16):
    return ''.join('        .byte ' + ', '.join('0x%02X' % v for v in data[i:i + n])
                   + '\n' for i in range(0, len(data), n))


def words(data, n=6):
    return ''.join('        .word ' + ', '.join('0x%08X' % (v & 0xFFFFFFFF)
                                                for v in data[i:i + n])
                   + '\n' for i in range(0, len(data), n))


def f32(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def common_data():
    return ('@ (made by common/gen.py)\n' + rows(shades()) +
            '@ The font (9 x 15): characters 32 to 126, 15 halfwords each, the\n'
            '@ leftmost pixel in bit 8\nFONTB:\n' +
            ''.join('        .hword ' + ', '.join('0x%X' % v for v in FONT[i:i + 15]) + '\n'
                    for i in range(0, len(FONT), 15)) + '        .align 2\n')


def strings(label, items):
    """A list of texts, one after another (draw_menu, lists of names)."""
    return f'{label}:' + ''.join(f'\t.asciz "{s}"\n' for s in items) + '        .align 2\n'


def params(label, table):
    """A parameter table (see panel_draw in gfx.s): (name, offset, min,
    max, step, decimals or a list of names)"""
    head, tail = f'{label}:\n', ''
    for i, (name, off, lo, hi, step, dec) in enumerate(table):
        lst = '0'
        if isinstance(dec, (list, tuple)):
            lst = f'{label}_L{i}'
            tail += strings(lst, dec)
            dec, lo, hi = 9, 0, len(dec) - 1
        head += (f'        .word {label}_N{i}, {off}\n'
                 f'        .hword {lo}, {hi}, {step}, {dec}\n        .word {lst}\n')
        tail += f'{label}_N{i}: .asciz "{name}"\n        .align 2\n'
    return head + tail
