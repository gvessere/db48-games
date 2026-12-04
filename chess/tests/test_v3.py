import chess, random, sys
from test_game import *
def fen_to_state(fen):                   # Position text of the older save format
    b = chess.Board(fen); s = ''
    for rank in range(7, -1, -1):
        for f in range(8):
            p = b.piece_at(rank * 8 + f); s += p.symbol() if p else '.'
    s += 'w' if b.turn else 'b'
    for side, k in ((True, 'K'), (True, 'Q'), (False, 'k'), (False, 'q')):
        r = b.has_kingside_castling_rights(side) if k in 'Kk' else b.has_queenside_castling_rights(side)
        s += k if r else '-'
    return s + (chr(97 + b.ep_square % 8) if b.ep_square is not None else '-')
code = build()
def boardmap(g): return to_fen_board(read_state(g)['board'])
def play_keys(g, b, m):
    st = read_state(g)
    g.run(keys_to(g, st, t_of(m.from_square)) + [K['K5']]); st = read_state(g)
    assert st['sel'] == t_of(m.from_square), 'pick failed'
    g.run(keys_to(g, st, t_of(m.to_square)) + [K['ENTER']]); b.push(m)

def two_player_game(g, plies, seed):
    random.seed(seed); b = chess.Board()
    for _ in range(plies):
        if b.is_checkmate() or b.is_stalemate(): break
        ms = [m for m in b.legal_moves if not m.promotion or m.promotion == chess.QUEEN]
        play_keys(g, b, random.choice(ms))
        st = read_state(g)
        assert boardmap(g) == pyboard_map(b) and st['nhist'] == len(b.move_stack)
    return b

# 1. Two players, a 140-ply game: nobody plays for you, full history kept
g = Game(code); g.start()
g.run([K['K3'], K['ENTER']])
b = two_player_game(g, 140, 3)
st = read_state(g)
print('1 two players:', len(b.move_stack), 'plies, nhist', st['nhist'], 'engine never moved')
g.save(os.path.join(ROOT, 'build', 'v_two.png'))
# 2. Undo every move back to the start (one ply at a time in two-player mode)
n = len(b.move_stack)
for i in range(n):
    g.run([K['F2']]); b.pop()
    if i % 25 == 0 or i == n - 1:
        assert boardmap(g) == pyboard_map(b), ('undo', i)
st = read_state(g)
assert st['nhist'] == 0 and boardmap(g) == pyboard_map(chess.Board())
print('2 undo back to the start: OK,', n, 'undos')
g.save(os.path.join(ROOT, 'build', 'v_undo0.png'))

# 3. Replay a long game, leave, quit: ChessGame keeps all of it
b = two_player_game(g, 130, 4)
g.run([K['EXIT'], K['EXIT'], K['EXIT']])
txt = g.rvars['ChessGame']
print('3 saved', len(b.move_stack), 'plies in', len(txt), 'chars:', txt[:20] + '...', g.rlog[-1])
assert txt.startswith('CHESS2') and len(txt) == 9 + 2 * len(b.move_stack)
assert g.rlog[-1] == ("'ChessGame' STO", 'tail call') and 'ChessLog' not in g.rvars
# 4. Load it back: same position, all moves, and undo works
g = Game(code, rvars={'ChessGame': txt}); g.start(); g.save(os.path.join(ROOT, 'build', 'v_title_saved.png'))
g.run([K['ENTER']])
st = read_state(g)
assert st['nhist'] == len(b.move_stack) and boardmap(g) == pyboard_map(b) and st['flip'] == 0
for i in range(3):
    g.run([K['F2']]); b.pop()
assert boardmap(g) == pyboard_map(b)
print('4 loaded', st['nhist'], 'plies, two players, undo OK')
g.save(os.path.join(ROOT, 'build', 'v_loaded.png'))
# 5. F1 new game: the old one goes to ChessLog as unfinished; play to a
#    finish against the machine, leave: logged; quit: log stored, save purged
g.run([K['EXIT'], K['EXIT']])           # back to the title, game unfinished
g.run([K['K1'], K['SUB'], K['SUB'], K['SUB'], K['SUB'], K['F1']])  # white, level 1, new game
random.seed(9); b = chess.Board()
while not (b.is_checkmate() or b.is_stalemate()) and len(b.move_stack) < 200:
    st = read_state(g); sync(b, st)
    if b.is_checkmate() or b.is_stalemate(): break
    ms = [m for m in b.legal_moves if not m.promotion or m.promotion == chess.QUEEN]
    play_keys(g, b, random.choice(ms)); sync(b, read_state(g))
    assert boardmap(g) == pyboard_map(b)
print('5 game vs Chess level 1:', len(b.move_stack), 'plies,', 'mate' if b.is_checkmate() else 'other')
g.run([K['EXIT'], K['EXIT']])           # leave the finished game: logged
g.run([K['EXIT']])                      # quit
print('  quit:', g.rlog[-1])
assert g.rlog[-1][0].startswith("IFERR 'ChessGame' PURGE") and 'ChessLog' in g.rlog[-1][0] and g.rlog[-1][1] == 'tail call'
log = g.rvars['ChessLog']
assert 'ChessGame' not in g.rvars and g.rpl == []
print('  ChessLog:', len(log), 'chars, 2 games')
print('----- first lines of each game -----')
for part in log.strip('\n').split('\n\n'):
    print('\n'.join(part.split('\n')[:3])); print('...')
# 6. Existing ChessLog: new games are added after it
g = Game(code, rvars={'ChessLog': 'OLD GAMES\n\n'}); g.start()
g.run([K['K3'], K['ENTER']]); b = two_player_game(g, 6, 1)
g.run([K['EXIT'], K['EXIT'], K['F1'], K['EXIT'], K['EXIT'], K['EXIT']])
print('6 log appended:', repr(g.rvars['ChessLog'][:70]))
assert g.rvars['ChessLog'].startswith('OLD GAMES\n\nWhite and Black: two players  Result: * (unfinished)\n1. ')

# 7. Older save format (start position + e2e4-style moves) still loads
old = fen_to_state(chess.STARTING_FEN) + 'w20' + '0000' + 'e2e4e7e5g1f3b8c6'
g = Game(code, rvars={'ChessGame': old}); g.start(); g.run([K['ENTER']])
b = chess.Board(); [b.push_uci(x) for x in ('e2e4', 'e7e5', 'g1f3', 'b8c6')]
assert boardmap(g) == pyboard_map(b) and read_state(g)['nhist'] == 4
print('7 older save format: OK')

# 8. Auto power-off while waiting for a key, then EXIT wakes it up
g = Game(code); g.start(); g.run([K['ENTER']])
before = g.image().tobytes()
g.calc_state(set_bits=0x200)            # DMCP: auto-off time is up
g.run([])
off = g.image().tobytes()
st = g.calc_state()
print('8 auto-off: LCD on =', g.lcd_on, 'calc_state', hex(st), 'screen inverted =',
      all(a == 255 - b for a, b in zip(off, before)))
assert not g.lcd_on and st & 0x14 == 0x14 and g.idle
g.calc_state(clear_bits=0x204)          # DMCP: ON/EXIT pressed
g.run([K['EXIT']])
st = g.calc_state(); s2 = read_state(g)
print('  woken up: LCD on =', g.lcd_on, 'calc_state', hex(st), 'screen restored =', g.image().tobytes() == before,
      'EXIT not taken as a move key =', s2['status'] == 0)
assert g.lcd_on and not st & 0x10 and g.image().tobytes() == before
# the game goes on
g.run([K['K5'], K['K8'], K['K8'], K['K5']])
assert read_state(g)['nhist'] == 2
print('  game goes on after waking up: OK, sleeps so far', g.sleeps)
