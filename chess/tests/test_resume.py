# Resume past games from the list (F1): a game in progress is recorded
# first, the resumed game's record is taken out, a finished game asks first.
import chess, random
from test_game import *
from demo_screens import moves_text, game
code = build()

def boardmap(g): return to_fen_board(read_state(g)['board'])
def word(g, off): return struct.unpack('<i', bytes(g.mu.mem_read(read_state(g)['r11'] + off, 4)))[0]
def text(g, off): return bytes(g.mu.mem_read(read_state(g)['r11'] + off, 16)).split(b'\0')[0].decode()

finished = game(1, 41, ('e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5'))
vs_machine = game(2, 15, ('d2d4', 'd7d5'))      # 15 plies: Black (you) to move
son = game(3, 10)
records = [['2026-12-01 18:40', 'Gery', 'Bianka', '1-0', moves_text(finished)],
           ['2026-12-03 20:15', 'Chess level 3', 'Gery', '*', moves_text(vs_machine)]]
son_save = 'CHESS32202026-12-06 15:20Seva|Sao|' + moves_text(son)

# 1. Your son's two-player game is in progress. You resume your game
#    against Chess (the newest row) with F1: it starts straight away.
g = Game(code, rvars={'ChessGames': [list(r) for r in records], 'ChessGame': son_save,
                      'ChessPlayers': ['Gery', 'Seva', 'Sao']})
g.start()
g.run([K['F2']])
g.run([K['F1']])
st = read_state(g)
assert boardmap(g) == pyboard_map(vs_machine) and st['nhist'] == len(vs_machine.move_stack)
assert word(g, 272) == 8 and word(g, 276) == 3, (word(g, 272), word(g, 276))   # you are Black, level 3
assert (text(g, 2752), text(g, 2768), text(g, 448)) == ('Chess level 3', 'Gery', '2026-12-03 20:15')
g.save(ROOT + '/build/r_resumed.png')
print('1 resumed: you as Black against Chess level 3,', st['nhist'], 'plies')
# Play a move, then leave: the list now has your son's game (recorded as
# unfinished) and the finished one, not the game you resumed
b = vs_machine.copy()
m = next(iter(b.legal_moves))
st = read_state(g); g.run(keys_to(g, st, t_of(m.from_square)) + [K['K5']])
st = read_state(g); g.run(keys_to(g, st, t_of(m.to_square)) + [K['ENTER']]); b.push(m); sync(b, read_state(g))
g.run([K['EXIT'], K['EXIT'], K['F2']])
g.save(ROOT + '/build/r_list.png')
assert word(g, 496) == 0 and word(g, 356) == 2, (word(g, 496), word(g, 356))   # all in the list: 2 games
# 2. Resume your son's game (newest row): your game is recorded first
g.run([K['F1']])
st = read_state(g)
assert boardmap(g) == pyboard_map(son) and word(g, 272) == 16
assert (text(g, 2752), text(g, 2768)) == ('Seva', 'Sao')
print('2 resumed the two-player game Seva against Sao')
# 3. A finished game asks first: EXIT changes nothing, ENTER resumes it
g.run([K['EXIT'], K['EXIT'], K['F2']])
g.run([K['DOWN'], K['F1']])              # rows: Chess-Gery (yours, just recorded), Gery-Bianka
g.save(ROOT + '/build/r_over.png')
g.run([K['EXIT']])                        # back to the list, nothing changed
assert word(g, 356) == 2 and boardmap(g) == pyboard_map(son)
g.run([K['F1'], K['ENTER']])
assert boardmap(g) == pyboard_map(finished) and text(g, 2752) == 'Gery' and text(g, 2768) == 'Bianka'
g.run([K['F2']])                          # undo works on a resumed game
fin = finished.copy(); fin.pop()
assert boardmap(g) == pyboard_map(fin)
print('3 finished game: asked first, then resumed; undo works')
# 4. Quit: ChessGames holds every game once, ChessGame the one being played
g.run([K['EXIT'], K['EXIT'], K['EXIT']])
assert not g.rerrors and g.rpl == [], (g.rerrors, g.rpl)
recs = g.rvars['ChessGames']
print('4 ChessGames:', [(r[0], r[1], r[2], r[3], len(r[4]) // 2) for r in recs])
assert [(r[1], r[2]) for r in recs] == [('Chess level 3', 'Gery'), ('Seva', 'Sao')]
assert len(recs[0][4]) == 2 * len(b.move_stack) and recs[1][4] == moves_text(son)
sv = g.rvars['ChessGame']      # two players (2), level digit unused there
assert sv[:7] == 'CHESS32' and sv[9:] .startswith('2026-12-01 18:40Gery|Bianka|'), sv[:44]
assert sv.endswith(moves_text(fin))
print('all resume tests passed')
