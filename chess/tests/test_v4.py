# Players, game records with date and time, the game list and the replay,
# plus saves (CHESS3, CHESS2, first format), undo and power from test_v3.
import chess, random, sys, os
from test_game import *
OUT = os.path.join(ROOT, 'build')
code = build()

def fen_to_state(fen):                   # Position text of the first format
    b = chess.Board(fen); s = ''
    for rank in range(7, -1, -1):
        for f in range(8):
            p = b.piece_at(rank * 8 + f); s += p.symbol() if p else '.'
    s += 'w' if b.turn else 'b'
    for side, k in ((True, 'K'), (True, 'Q'), (False, 'k'), (False, 'q')):
        r = b.has_kingside_castling_rights(side) if k in 'Kk' else b.has_queenside_castling_rights(side)
        s += k if r else '-'
    return s + (chr(97 + b.ep_square % 8) if b.ep_square is not None else '-')

def boardmap(g): return to_fen_board(read_state(g)['board'])

def play_keys(g, b, m):
    st = read_state(g)
    g.run(keys_to(g, st, t_of(m.from_square)) + [K['K5']]); st = read_state(g)
    assert st['sel'] == t_of(m.from_square), 'pick failed'
    g.run(keys_to(g, st, t_of(m.to_square)) + [K['ENTER']]); b.push(m)

def random_moves(g, n, seed, b=None, vs=False):
    random.seed(seed); b = b or chess.Board()
    for _ in range(n):
        if vs: sync(b, read_state(g))
        if b.is_game_over(): break
        ms = [m for m in b.legal_moves if not m.promotion or m.promotion == chess.QUEEN]
        play_keys(g, b, random.choice(ms))
        if vs: sync(b, read_state(g))
        assert boardmap(g) == pyboard_map(b)
    return b

def ok(g):
    assert not g.rerrors, g.rerrors

# Typing a name: G=7 E=5 R=21 Y=30 (keys as in alpha mode), S=22 A=1 M=14
GERY = [7, 5, 21, 30]
SAM = [22, 1, 14]
SHIFT, RS = 28, 36

# 1. Add two players from the title screen; names typed with the letters
g = Game(code); g.start()
g.run([K['K4']]); g.save(OUT + '/v_pick.png')      # player list: Guest, + New player
g.run([K['K2'], K['K2'], K['ENTER']])               # + New player (row 1 after Guest)
g.run(GERY); g.save(OUT + '/v_name.png')
g.run([K['ENTER']])                                 # Gery chosen
g.run([K['K3'], K['K5'], K['DOWN'], K['ENTER']])    # two players, Black: + New player
g.run(SAM + [RS] + [SHIFT, 30, 2]); g.save(OUT + '/v_name2.png')   # Sam yb: after a space SHIFT makes it small
g.run([K['BSP'], K['BSP'], K['BSP'], K['ENTER']])   # erase ' Yb' -> Sam
g.save(OUT + '/v_title_players.png')
# 2. Play a two-player game to a mate (fool's mate), then a game vs Chess
g.run([K['ENTER']])
b = chess.Board()
for u in ('f2f3', 'e7e5', 'g2g4', 'd8h4'):
    play_keys(g, b, chess.Move.from_uci(u))
st = read_state(g); assert st['status'] == 2, st['status']
g.save(OUT + '/v_mate.png')
g.run([K['EXIT'], K['EXIT']])                       # leave: recorded
g.now = (2026, 12, 5, 9, 7)
g.run([K['K1'], K['ENTER']])                        # Gery as White vs Chess level 2
b2 = random_moves(g, 6, 2, vs=True)
g.run([K['EXIT'], K['EXIT']])                       # unfinished: kept
g.run([K['EXIT']])                                  # quit
ok(g); assert g.rpl == [], g.rpl
print('1-2 vars:', {k: (v if k != 'ChessGames' else v) for k, v in g.rvars.items()})
assert g.rvars['ChessPlayers'] == ['Sam', 'Gery'], g.rvars['ChessPlayers']   # last chosen first
recs = g.rvars['ChessGames']
assert len(recs) == 1 and recs[0][:4] == ['2026-12-04 13:56', 'Gery', 'Sam', '0-1'], recs
assert g.rvars['ChessGame'].startswith('CHESS3w202026-12-05 09:07Gery|Chess level 2|')

# 3. Next run: players remembered (Gery first), the game continues with its
#    names, a new game replaces it and both get recorded
saved = dict(g.rvars)
g = Game(code, rvars=dict(saved)); g.start(); ok(g)
g.save(OUT + '/v_title_saved.png')
g.run([K['ENTER']])                                 # continue
st = read_state(g)
assert st['nhist'] == len(b2.move_stack) and boardmap(g) == pyboard_map(b2)
g.save(OUT + '/v_continue.png')
random_moves(g, 4, 3, b=b2, vs=True)
g.run([K['EXIT'], K['EXIT']])
g.now = (2026, 12, 6, 20, 30)
over = b2.is_game_over()                            # (that game may have ended)
g.run([K['K2'], K['ENTER'] if over else K['F1']])   # new game as Black: old one recorded
b3 = random_moves(g, 3, 4, vs=True)
g.run([K['EXIT'], K['EXIT'], K['EXIT']])
ok(g); assert g.rpl == []
recs = g.rvars['ChessGames']
print('3 records:', [r[:4] + [len(r[4])] for r in recs])
assert len(recs) == 2
assert recs[1][:4] == ['2026-12-05 09:07', 'Gery', 'Chess level 2', b2.result() if over else '*']
assert len(recs[1][4]) == 2 * len(b2.move_stack)
assert g.rvars['ChessGame'].startswith('CHESS3b212026-12-06 20:30Chess level 2|Sam|')

# 4. The game list: stored games and games of this run, newest first;
#    replay the fool's mate step by step, then the end, then the start
saved = dict(g.rvars)
g = Game(code, rvars=dict(saved)); g.start()
g.run([K['ENTER']]); random_moves(g, 2, 5, b=b3, vs=True)  # continue a bit
g.run([K['EXIT'], K['EXIT']])
g.run([K['K3'], K['F1']]); random_moves(g, 2, 6)   # finish nothing: two players
g.run([K['EXIT'], K['EXIT']])                       # unfinished two-player game kept
g.run([K['F2']]); g.save(OUT + '/v_list.png')
# rows: 0 the game recorded in this run (Sam as Black, replaced by F1),
# then the stored ones newest first: 1 Gery-Chess (12-05), 2 the fool's mate
g.run([K['DOWN'], K['DOWN'], K['DOWN'], K['ENTER']])
g.save(OUT + '/v_replay0.png')
st = read_state(g); assert st['nhist'] == 0 and boardmap(g) == pyboard_map(chess.Board())
g.run([K['K6'], K['K6']]); fm = chess.Board(); [fm.push_uci(u) for u in ('f2f3', 'e7e5')]
assert boardmap(g) == pyboard_map(fm)
g.run([K['K4']]); fm.pop(); assert boardmap(g) == pyboard_map(fm) and read_state(g)['nhist'] == 1
g.run([K['K2']]); g.save(OUT + '/v_replay_end.png')
fm = chess.Board(); [fm.push_uci(u) for u in ('f2f3', 'e7e5', 'g2g4', 'd8h4')]
assert boardmap(g) == pyboard_map(fm) and read_state(g)['nhist'] == 4
g.run([K['K8']]); assert read_state(g)['nhist'] == 0
g.run([K['K5']])                                    # autoplay to the end
for _ in range(1000):
    if read_state(g)['nhist'] == 4: break
    g.run([])
assert read_state(g)['nhist'] == 4
g.run([K['EXIT']])                                  # back to the list
g.run([K['UP'], K['UP'], K['UP'], K['ENTER']])      # the newest: logged this run
st = read_state(g); g.run([K['K2']]); assert read_state(g)['nhist'] == len(b3.move_stack)
g.run([K['EXIT'], K['EXIT']])                       # list, title
g.save(OUT + '/v_title_after.png')
g.run([K['ENTER']])                                 # the kept two-player game is intact
st = read_state(g); assert st['nhist'] == 2, st['nhist']
g.run([K['EXIT'], K['EXIT'], K['EXIT']])
ok(g); assert g.rpl == []
assert len(g.rvars['ChessGames']) == 3
assert g.rvars['ChessGame'].startswith('CHESS32')
print('4 list and replay: OK')

# 5. Delete a player; a choice of the deleted player becomes Guest
g = Game(code, rvars=dict(g.rvars)); g.start()
g.run([K['K4'], K['BSP'], K['EXIT']])               # delete the first (selected) player
g.run([K['EXIT']])
assert g.rvars['ChessPlayers'] == ['Gery'], g.rvars['ChessPlayers']
print('5 delete player: OK')

# 6. Older saves still load: CHESS2 and the first format
g = Game(code, rvars={'ChessGame': 'CHESS2w20' + 'dT<L'}); g.start(); g.run([K['ENTER']])
b = chess.Board(); [b.push_uci(x) for x in ('e2e4', 'e7e5')]
assert boardmap(g) == pyboard_map(b) and read_state(g)['nhist'] == 2
old = fen_to_state(chess.STARTING_FEN) + 'w20' + '0000' + 'e2e4e7e5g1f3b8c6'
g = Game(code, rvars={'ChessGame': old}); g.start(); g.run([K['ENTER']])
b = chess.Board(); [b.push_uci(x) for x in ('e2e4', 'e7e5', 'g1f3', 'b8c6')]
assert boardmap(g) == pyboard_map(b) and read_state(g)['nhist'] == 4
print('6 older saves: OK')

# 7. Undo back to the start in a long two-player game, and a 140-ply save
g = Game(code); g.start(); g.run([K['K3'], K['ENTER']])
b = random_moves(g, 140, 3)
for i in range(len(b.move_stack)):
    g.run([K['F2']])
assert read_state(g)['nhist'] == 0 and boardmap(g) == pyboard_map(chess.Board())
b = random_moves(g, 130, 4)
g.run([K['EXIT'], K['EXIT'], K['EXIT']]); ok(g)
txt = g.rvars['ChessGame']
g = Game(code, rvars={'ChessGame': txt}); g.start(); g.run([K['ENTER']])
assert read_state(g)['nhist'] == len(b.move_stack) and boardmap(g) == pyboard_map(b)
print('7 long game, undo, save:', len(b.move_stack), 'plies OK')

# 8. Auto power-off while waiting for a key, then EXIT wakes it up
before = g.image().tobytes()
g.calc_state(set_bits=0x200); g.run([])
assert not g.lcd_on and g.calc_state() & 0x14 == 0x14
g.calc_state(clear_bits=0x204); g.run([K['EXIT']])
assert g.lcd_on and g.image().tobytes() == before
print('8 auto-off and wake: OK')
