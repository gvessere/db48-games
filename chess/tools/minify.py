# Compact assembler source for Chess: no comments, no indentation, short
# names. Used by tools/build.py, which adds the header lines.
import re

DIGITS = '0123456789abcdefghijklmnopqrstuvwxyz'


def short(i):
    s = ''
    while True:
        s = DIGITS[i % 36] + s
        i //= 36
        if i == 0:
            return 'Z' + s


def split_quoted(l):
    """before "text" after, with the quotes kept out of the parts."""
    a, _, rest = l.partition('"')
    b, _, c = rest.partition('"')
    return a, b, c


def minify(src):
    lines = []
    for l in src.split('\n'):
        if '"' in l:
            a, b, c = split_quoted(l)
            l = a + '"' + b + '"' + c.split('@')[0]
        else:
            l = l.split('@')[0]
        l = l.strip()
        if l:
            lines.append(l)

    # Symbols: labels and .equ names, longest first for the pattern
    names = []
    for l in lines:
        m = re.match(r'^([A-Za-z_]\w*):', l)
        if m:
            names.append(m.group(1))
        m = re.match(r'^\.equ\s+(\w+)\s*,', l)
        if m:
            names.append(m.group(1))
    names = sorted(set(names), key=lambda n: -len(n))
    mapping = {n: short(i) for i, n in enumerate(sorted(names))}
    pat = re.compile(r'\b(' + '|'.join(re.escape(n) for n in names) + r')\b')

    def rename(t):
        return pat.sub(lambda m: mapping[m.group(1)], t)

    out = []
    for l in lines:
        if '"' in l:
            a, b, c = split_quoted(l)
            out.append(rename(a) + '"' + b + '"' + c)
            continue
        l = rename(l)
        l = re.sub(r'\s*,\s*', ',', l)
        if not l.startswith('.') or l.startswith('.equ'):
            l = re.sub(r'\s*([-+*/<>|&])\s*', r'\1', l)
        l = re.sub(r'\s+', ' ', l)
        l = re.sub(r'0x0*([0-9A-Fa-f])', r'0x\1', l)
        out.append(l)
    return '\n'.join(out) + '\n'
