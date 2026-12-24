#!/usr/bin/env python3
# Go: the rules against a plain Python board; and everything around the
# game: names, undo, redo, area, end and dead stones, resigning, records,
# list, replay, resuming, Go9Data, power, the ASM build.
import os
import random
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'common'))
from harness import *       # noqa: E402,F403
from goref import Board, name, point     # noqa: E402

c = Checks()
SHOTS = os.environ.get('SHOTS')


def shot(g, n):
    if SHOTS:
        g.save(os.path.join(SHOTS, n + '.png'), 1)


def state(g):
    return bytes(g.mu.mem_read(g.get('U_ROOT') & 0xFFFFFFFF, 2048))


def stones(g):
    st = state(g)
    return [st[16 * (11 * r + k)] for r in range(1, 10) for k in range(1, 10)]


def text(g, off):
    return bytes(g.mu.mem_read(g.r11() + g.O[off], 16)).split(b'\0')[0].decode()


def keys(g, *names, ms=60):
    for n in names:
        g.key(n, ms)


def go_to(g, p):
    """The cursor to the point p, with the keys"""
    q = g.get('U_CUR')
    for _ in range(abs(p // 11 - q // 11)):
        g.key('K2' if p > q else 'K8', 45)
    q = g.get('U_CUR')
    for _ in range(abs(p - q)):
        g.key('K6' if p > q else 'K4', 45)
    assert g.get('U_CUR') == p


def play(g, b, *moves, ms=600):
    for m in moves:
        p = point(m)
        if p:
            go_to(g, p)
            g.key('K5', ms)
        else:
            g.key('K0', ms)
        b.play(p)


def two(g):
    """A new two-player game"""
    g.key('K3'); g.key('F1' if g.get('U_SAVED') else 'ENTER', 200)


g = load('go9')
g.run(ms=300)
shot(g, 'title')
# --- the rules
keys(g, 'K3', 'ENTER')
rng = random.Random(9)
bad = moves = 0
for game in range(8):
    g.call('empty_board')
    b = Board()
    while b.passes < 2 and len(b.seen) < 280:
        ok = [p for p in b.c if g.call('may_play', p)]
        ref = [p for p in b.c if b.after(p)]
        bad += ok != ref
        go = [p for p in ref if not b.eye(p)]
        p = rng.choice(go) if go else 0
        g.call('do_move', p)
        b.play(p)
        moves += 1
        bad += stones(g) != list(b.c.values())
    st = state(g)
    bad += list(struct.unpack_from('<2I', st, g.sym and 2036)) != b.caps[1:]
c('rules: legal moves, captures, superko', bad == 0, f'{moves} moves, {bad} wrong')
# --- names: Ada = keys 1 4 1, Sam = 22 1 14, as in alpha mode
g = load('go9')
g.run(ms=300)
keys(g, 'K3', 'K4', 'K2', 'K2', 'ENTER')
for k in (1, 4, 1):
    g.tap(1, k, 30); g.run(ms=60)
shot(g, 'name')
keys(g, 'ENTER', 'K5', 'DOWN', 'DOWN', 'ENTER')
for k in (22, 1, 14):
    g.tap(1, k, 30); g.run(ms=60)
g.key('ENTER')
c('two new players', g.get('U_NPLAY') == 2)
shot(g, 'title2')
# --- a two-player game with a capture, undo, redo
two(g)
c('their names', (text(g, 'B_NAME'), text(g, 'W_NAME')) == ('Ada', 'Sam'), (text(g, 'B_NAME'), text(g, 'W_NAME')))
b = Board()
play(g, b, 'E5', 'E6', 'D6', 'A1', 'F6', 'B1', 'E7')
c('a stone captured, shown', stones(g) == list(b.c.values()) and b.caps[1] == 1)
shot(g, 'capture')
before = stones(g)
keys(g, 'F2', 'F2', 'F2')
c('undo', g.get('U_NHIST') == 4 and sum(1 for v in stones(g) if v) == 4)
g.key('F3', 700); g.key('F3', 700); g.key('F3', 900)
c('redo', stones(g) == before and g.get('U_NHIST') == 7)
go_to(g, point('E5')); g.key('K5')
c('no move on a stone', g.get('U_NHIST') == 7)
g.key('F4', 200)
c('F4 shows the area', g.get('U_SHOWOWN') == 1); g.key('F4')
# --- a finished game: a wall each, one dead white stone in Black's side
g.key('EXIT'); g.key('EXIT', 200)
c('left unfinished', g.get('U_SAVED') == 1)
two(g)
b = Board()
wall = []
for r in range(1, 10):
    wall += [f'D{r}', f'E{r}']
play(g, b, *wall, ms=450)
play(g, b, 'pass', 'B5', 'pass', 'pass', ms=450)
g.run(ms=300)
c('two passes end the game', g.get('U_STATUS') == 1)
c('the dead stone does not count: 36 to 45', g.get('U_SCORE') == -9, g.get('U_SCORE'))
g.call('set_result')
c('result', text(g, 'U_RESULT') == 'W+15.5', text(g, 'U_RESULT'))
shot(g, 'over')
g.key('EXIT'); g.key('EXIT', 200)
# --- against the machine: it answers, hints, log, resigning
g.now = (2026, 12, 24, 9, 30)
keys(g, 'K1', 'SUB')
g.key('ENTER', 300)
g.run(ms=300)
g.key('K5', 3000)
c('the machine answers', g.get('U_NHIST') == 2 and text(g, 'W_NAME') == 'Go level 2', text(g, 'W_NAME'))
for k in range(4):                              # hints at a small level
    g.key('K7')
c('7 makes the hints weaker', g.get('U_HLEVEL') == 1)
g.key('F1', 2000)
c('three suggestions', g.get('U_HINTN') == 3)
shot(g, 'hints')
g.key('F5'); shot(g, 'log')
c('log', g.get('U_ELW') == 2 and g.get('U_ELVIEW') == 1); g.key('F5')
g.key('F2')
c('undo takes back both moves', g.get('U_NHIST') == 0)
g.key('F3', 1500)
c('redo plays both', g.get('U_NHIST') == 2)
g.key('DOT'); g.key('DOT', 300)
c('. . resigns', g.get('U_STATUS') == 2)
g.call('set_result'); c('result', text(g, 'U_RESULT') == 'W+R', text(g, 'U_RESULT'))
g.key('EXIT'); g.key('EXIT', 200)
c('three games recorded', g.get('U_LOGN') == 3)
# --- the list, a replay
g.key('F2', 200)
shot(g, 'list')
keys(g, 'K2', 'ENTER')                          # the finished one
g.run(ms=200)
c('replay starts at move 0', g.get('U_REPLAY') == 1 and g.get('U_NHIST') == 0 and g.get('U_RPLEN') == 22, g.get('U_RPLEN'))
g.key('K6', 600); g.key('K6', 600)
c('6 plays the next move', g.get('U_NHIST') == 2)
g.key('K4')
c('4 goes back', g.get('U_NHIST') == 1)
g.key('K5', 4000); g.key('K1', 1200)
c('5 plays by itself, a key stops it', 3 <= g.get('U_NHIST') < 22, g.get('U_NHIST'))
shot(g, 'replay')
g.key('K2', 400)
c('2: the end, with the area', g.get('U_NHIST') == 22 and g.get('U_SHOWOWN') == 1)
g.key('EXIT', 200)
# --- resume the first game (row 2)
keys(g, 'K2', 'K2', 'F1')
g.run(ms=300)
c('resumed', stones(g) == before and g.get('U_NHIST') == 7 and g.get('U_LOGN') == 2, (g.get('U_NHIST'), g.get('U_LOGN')))
play(g, Board(), 'J9')
g.key('EXIT'); g.key('EXIT', 200)
g.tap(5, K['EXIT'], 30); g.run(ms=500)
c('quit', g.done and g.rpl == [], g.rpl)
d = g.rvars.get('Go9Data', b'')
c('Go9Data', d[:4] == b'GOD1' and len(d) < 500, len(d))
c('stack', STACK_TOP - g.minsp < 4000, STACK_TOP - g.minsp)
c('the LCD shows the buffer', g.mismatch == 0)
# --- the next run
h = load('go9', rvars=g.rvars)
h.run(ms=400)
c('the game waits', h.get('U_SAVED') == 1 and h.get('U_HSTORED') == 2 and h.get('U_NPLAY') == 2)
shot(h, 'continue')
h.key('ENTER', 300)
c('continues', h.get('U_NHIST') == 8 and text(h, 'B_NAME') == 'Ada')
h.key('EXIT'); h.key('EXIT', 200)
h.key('F2', 200); h.key('K2'); h.key('F1', 300)  # the older stored one: over
h.key('ENTER', 500)
c('a finished game resumed anyway', h.get('U_NREM') == 1 and h.get('U_NHIST') == 22 and h.get('U_LOGN') == 1,
  (h.get('U_NREM'), h.get('U_NHIST'), h.get('U_LOGN')))
keys(h, 'F2', 'F2')
h.key('EXIT'); h.key('EXIT', 200); h.key('EXIT', 500)
c('quit', h.done)
i = load('go9', rvars=h.rvars)
i.run(ms=400)
c('and all is kept', i.get('U_HSTORED') == 2 and i.get('U_NHIST') == 20 and i.get('U_SAVED') == 1,
  (i.get('U_HSTORED'), i.get('U_NHIST')))
i.key('F2', 200)
shot(i, 'list2')
i.key('EXIT'); i.key('EXIT', 400)
# --- a machine against itself through a whole game, at level 1
j = load('go9')
j.run(ms=300)
keys(j, 'K2', 'SUB', 'SUB')
j.key('ENTER', 2500)
c('as White: the machine begins', j.get('U_NHIST') == 1)
n = 0
while not j.get('U_STATUS') and n < 150:
    j.put('U_HUMAN', 1 + (j.get('U_NHIST') & 1) ^ 0)
    j.put('U_HUMAN', 3 - j.get('U_HUMAN'))      # (never your turn)
    j.key('K1', 1500)
    n += 1
c('the machine finishes games', j.get('U_STATUS') in (1, 2), f"{j.get('U_NHIST')} moves, status {j.get('U_STATUS')}")
shot(j, 'machine')
# --- little memory
os.environ['CALC_FREE'] = '30000'
m = load('go9')
m.run(ms=300)
c('too little memory: an RPL error, nothing on the stack',
  m.done and m.rpl_error == 'Not enough memory' and not m.rpl, (m.rpl_error, m.rpl))
del os.environ['CALC_FREE']
code = calc_asm('go9')
if code:
    a, b = load('go9'), load('go9', code=code)
    for x in (a, b):
        x.run(ms=300); x.put('U_RND', 5)
        x.key('ENTER', 300); x.put('U_RND', 5); x.key('K5', 2500)
    c("the calculator's ASM gives a program that plays the same", a.shown == b.shown and stones(a) == stones(b), f'{len(code)} bytes')
c.done()
