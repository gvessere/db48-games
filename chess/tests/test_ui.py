#!/usr/bin/env python3
# In-game features: scrolling the move list, redo after undo, the
# strength of the suggestions, the engine's status line and log (also
# switched to and from while the engine thinks).
#
#   python3 tests/test_ui.py      (pictures in build/u_*.png)
import os, struct
from test_game import *
from bench import OFF

OUT = os.path.join(ROOT, 'build')
code = build()


def boardmap(g):
    return to_fen_board(read_state(g)['board'])


def word(g, name):
    r11 = g.mu.reg_read(UC_ARM_REG_R11)
    return struct.unpack('<i', bytes(g.mu.mem_read(r11 + OFF[name], 4)))[0]


def log_lines(g):
    r11 = g.mu.reg_read(UC_ARM_REG_R11)
    n = word(g, 'U_ELW')
    out = []
    for i in range(max(0, n - OFF['ELN']), n):
        a = r11 + OFF['ELOG'] + (i % OFF['ELN']) * OFF['ELSZ']
        out.append(bytes(g.mu.mem_read(a, 32)).split(b'\0')[0].decode())
    return out


def play_keys(g, b, m, extra=()):
    st = read_state(g)
    g.run(keys_to(g, st, t_of(m.from_square)) + [K['K5']])
    st = read_state(g)
    g.run(keys_to(g, st, t_of(m.to_square)) + [K['ENTER']] + list(extra))
    b.push(m)


def start(level):
    g = Game(code)
    g.mu.mem_write(STACK_LOW, b'\xa5' * (0x20080000 - STACK_LOW))
    g.start()
    g.run([K['SUB']] * 9 + [K['ADD']] * (level - 1) + [K['ENTER']])
    return g


# 1. A game against level 1: moves, then the list scrolled back
g = start(1)
b = chess.Board()
for u in ['e2e4', 'd2d4', 'g1f3', 'f1c4', 'b1c3', 'c1e3', 'd1d2', 'a2a3']:
    sync(b, read_state(g))
    m = chess.Move.from_uci(u)
    if m not in b.legal_moves:
        m = next(x for x in b.legal_moves if not x.promotion)
    play_keys(g, b, m)
sync(b, read_state(g))
st = read_state(g)
assert st['nhist'] == 16, st['nhist']
g.save(OUT + '/u_moves.png')
g.run([K['UP']] * 2)
assert word(g, 'U_MSCROLL') == 2
g.save(OUT + '/u_scrolled.png')
g.run([K['UP']] * 10)                       # at most 8 - 4 back
assert word(g, 'U_MSCROLL') == 4
g.run([K['DOWN']] * 10)
assert word(g, 'U_MSCROLL') == 0
assert boardmap(g) == pyboard_map(b)
print('1 scroll: OK')

# 2. Undo twice (two moves each: yours and the reply), redo twice
before = dict(read_state(g)['board'])
g.run([K['F2'], K['F2']])
assert read_state(g)['nhist'] == 12
assert word(g, 'U_HTOP') == 16
g.run([K['F3']])
assert read_state(g)['nhist'] == 14
g.run([K['F3']])
st = read_state(g)
assert st['nhist'] == 16 and st['board'] == before
g.run([K['F3']])                            # nothing more to redo
assert read_state(g)['nhist'] == 16
# undo, then a different move: redo is gone
g.run([K['F2']])
b.pop(); b.pop()
moves = [m for m in b.legal_moves if not m.promotion]
hist = struct.unpack('<H', bytes(g.mu.mem_read(read_state(g)['r11'] + OFF['HIST'] + 28, 2)))[0]
m = next(x for x in moves if ((7 - chess.square_rank(x.from_square)) * 16 + chess.square_file(x.from_square)) | (((7 - chess.square_rank(x.to_square)) * 16 + chess.square_file(x.to_square)) << 7) != hist)
play_keys(g, b, m)
sync(b, read_state(g))
assert word(g, 'U_HTOP') == read_state(g)['nhist'], (word(g, 'U_HTOP'), read_state(g)['nhist'])
g.run([K['F3']])
assert read_state(g)['nhist'] == len(b.move_stack)
# a game saved, then continued the next time Chess runs (its moves were
# not played in this session): undo, then redo
n = read_state(g)['nhist']
g.run([K['EXIT'], K['EXIT'], K['EXIT']])
assert g.done and 'ChessGame' in g.rvars
g = Game(code, rvars=g.rvars)
g.start()
g.run([K['ENTER']])
assert read_state(g)['nhist'] == n
before = dict(read_state(g)['board'])
g.run([K['F2']])
assert read_state(g)['nhist'] == n - 2
g.run([K['F3']])
st = read_state(g)
assert st['nhist'] == n and st['board'] == before, (st['nhist'], n)
print('2 undo and redo: OK')

# 3. Strength of the suggestions: 7 and 9, then F1
g.run([K['K9']] * 3)
assert word(g, 'U_HLEVEL') == 7
g.run([K['K7']] * 12)
assert word(g, 'U_HLEVEL') == 1
g.run([K['K9']])
g.save(OUT + '/u_hlevel.png')
g.run([K['F1']])
st = read_state(g)
assert st['hintn'] == 3
g.save(OUT + '/u_hints.png')
log = log_lines(g)
assert '-- Hints, level 2' in log, log
assert any(l.startswith('h2 ') for l in log), log
print('3 hint level: OK')

# 4. The log: F5 shows it, arrows scroll, F5 back
g.run([K['F5']])
assert word(g, 'U_ELVIEW') == 1
g.save(OUT + '/u_log.png')
g.run([K['UP']] * 3)
g.save(OUT + '/u_log_scrolled.png')
g.run([K['F5']])
assert word(g, 'U_ELVIEW') == 0
print('4 log view: OK')
for l in log_lines(g):
    print('   ', l)

# 5. Level 5: F5 while the engine thinks shows the log, F5 again
# (still thinking) draws the board from inside the search
g = start(5)
b = chess.Board()
play_keys(g, b, chess.Move.from_uci('e2e4'), extra=[K['F5'], K['F5']])
sync(b, read_state(g))
assert word(g, 'U_ELVIEW') == 0
assert boardmap(g) == pyboard_map(b)
log = log_lines(g)
assert log[0] == '-- Black move 1, level 5', log
assert log[-1].startswith('Plays '), log
for l in log:
    print('   ', l)
g.save(OUT + '/u_after_think.png')
# and staying in the log while it thinks: the move is played, the log
# stays, F5 shows the board
play_keys(g, b, next(m for m in b.legal_moves if not m.promotion), extra=[K['F5']])
sync(b, read_state(g))
assert word(g, 'U_ELVIEW') == 1
g.save(OUT + '/u_log_live.png')
g.run([K['F5']])
assert word(g, 'U_ELVIEW') == 0 and boardmap(g) == pyboard_map(b)
print('5 log while thinking: OK')

print('all UI tests passed')
