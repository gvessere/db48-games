# Compact assembler source for Bolt: no comments, no indentation, short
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
    a, _, rest = l.partition('"')
    b, _, c = rest.partition('"')
    return a, b, c


def minify(src):
    lines = []
    for l in src.split('\n'):
        if l.strip().startswith('@'):
            continue
        if '"' in l:
            a, b, c = split_quoted(l)
            l = a + '"' + b + '"' + c.split('@')[0]
        else:
            l = l.split('@')[0]
        l = l.strip()
        if l:
            lines.append(l)
    names = set()
    for l in lines:
        m = re.match(r'^([A-Za-z_]\w*):', l)
        if m:
            names.add(m.group(1))
        m = re.match(r'^\.equ\s+(\w+)\s*,', l)
        if m and m.group(1) not in ('DMCP', 'SDB'):    # the build sets these
            names.add(m.group(1))
    mapping = {n: short(i) for i, n in enumerate(sorted(names))}
    pat = re.compile(r'\b(' + '|'.join(re.escape(n) for n in
                                       sorted(names, key=lambda n: -len(n))) + r')\b')
    out = []
    for l in lines:
        if '"' in l:
            a, b, c = split_quoted(l)
            out.append(pat.sub(lambda m: mapping[m.group(1)], a) + '"' + b + '"' + c)
            continue
        l = pat.sub(lambda m: mapping[m.group(1)], l)
        l = re.sub(r'\s*,\s*', ',', l)
        l = re.sub(r'\s+', ' ', l)
        out.append(l)
    text = '\n'.join(out) + '\n'
    for bad in ('cbz', 'cbnz', 'it hi'):     # forms the calculator's ASM rejects
        if re.search(r'(^|\n)' + bad + r'\b', text):
            raise SystemExit(f'build: {bad} is not accepted by the calculator\'s ASM')
    return text
