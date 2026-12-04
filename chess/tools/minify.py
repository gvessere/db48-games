#!/usr/bin/env python3
# Make the compact load file: no comments, no indentation, short names.
import re, sys
src = open(sys.argv[1]).read()
lines = []
for l in src.split('\n'):
    if '"' in l:
        a, q, rest = l.partition('"')
        b, q2, c = rest.partition('"')
        c = c.split('@')[0]
        l = a + '"' + b + '"' + c
    else:
        l = l.split('@')[0]
    l = l.strip()
    if l:
        lines.append(l)
# Symbols: labels and .equ names
names = []
for l in lines:
    m = re.match(r'^([A-Za-z_]\w*):', l)
    if m: names.append(m.group(1))
    m = re.match(r'^\.equ\s+(\w+)\s*,', l)
    if m: names.append(m.group(1))
names = sorted(set(names), key=lambda n: -len(n))
digits = '0123456789abcdefghijklmnopqrstuvwxyz'
def short(i):
    s = ''
    while True:
        s = digits[i % 36] + s
        i //= 36
        if i == 0: break
    return 'Z' + s
mapping = {n: short(i) for i, n in enumerate(sorted(set(names)))}
pat = re.compile(r'\b(' + '|'.join(re.escape(n) for n in names) + r')\b')
out = []
for l in lines:
    if '"' in l:
        a, q, rest = l.partition('"')
        b, q2, c = rest.partition('"')
        a = pat.sub(lambda m: mapping[m.group(1)], a)
        out.append(a + '"' + b + '"' + c)
        continue
    l = pat.sub(lambda m: mapping[m.group(1)], l)
    l = re.sub(r'\s*,\s*', ',', l)
    l = re.sub(r'\s*([-+*/<>|&])\s*', r'\1', l) if not l.startswith('.') or l.startswith('.equ') else l
    l = re.sub(r'\s+', ' ', l)
    l = re.sub(r'0x0*([0-9A-Fa-f])', r'0x\1', l)
    out.append(l)
head = ['@ Chess for DB48x/DB50x by Gery Vessere & Claude Code',
        '@ Load: "Chess.txt" RCL ASM \'Chess\' STO  Run: Chess',
        '@ Compact copy of Chess-source.s, same code. For DM32/DM42n; original DM42: DMCP 0x08000201, SDB 0x10002000']
text = '\n'.join(head + out) + '\n'
# DMCP line must stay findable: put the DMCP equ first with its real name comment
open(sys.argv[2], 'w').write(text)
print(len(text), 'bytes,', len(out), 'lines,', len(mapping), 'symbols')
