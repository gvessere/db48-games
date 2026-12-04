# Make the demo screenshots for the README (screenshots.png): title screen,
# player list, a game, the list of past games and a replay, with the
# players Gery, Sao, Seva and Bianka.
import chess, random, os
from test_game import *
from PIL import Image

OUT = os.path.join(ROOT, 'build')
code = build()

def t_index(sq):        # python-chess square -> square 0..63, a8 = 0
    return (7 - chess.square_rank(sq)) * 8 + chess.square_file(sq)

def moves_text(b):      # two characters per ply, as in ChessGame
    return ''.join(chr(48 + t_index(m.from_square)) + chr(48 + t_index(m.to_square))
                   for m in b.move_stack)

def game(seed, plies, ucis=()):
    b = chess.Board()
    for u in ucis:
        b.push_uci(u)
    random.seed(seed)
    while len(b.move_stack) < plies and not b.is_game_over():
        ms = [m for m in b.legal_moves if not m.promotion or m.promotion == chess.QUEEN]
        caps = [m for m in ms if b.is_capture(m)]
        b.push(random.choice(caps if caps and random.random() < 0.5 else ms))
    return b

ITALIAN = ('e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'c2c3', 'g8f6', 'd2d4', 'e5d4')
SICILIAN = ('e2e4', 'c7c5', 'g1f3', 'd7d6', 'd2d4', 'c5d4', 'f3d4', 'g8f6', 'b1c3', 'a7a6')
SCHOLAR = ('e2e4', 'e7e5', 'f1c4', 'b8c6', 'd1h5', 'g8f6', 'h5f7')
records = [
    ['2026-11-28 19:05', 'Gery', 'Bianka', '1-0', moves_text(game(1, 41, ITALIAN))],
    ['2026-11-30 21:12', 'Sao', 'Seva', '0-1', moves_text(game(2, 56, SICILIAN))],
    ['2026-12-01 18:40', 'Bianka', 'Chess level 3', '1/2-1/2', moves_text(game(3, 64))],
    ['2026-12-02 20:15', 'Seva', 'Gery', '1-0', moves_text(game(0, 7, SCHOLAR))],
    ['2026-12-03 17:30', 'Gery', 'Sao', '0-1', moves_text(game(5, 48, ITALIAN))],
    ['2026-12-04 13:56', 'Seva', 'Chess level 2', '*', moves_text(game(6, 22))],
]
players = ['Sao', 'Seva', 'Gery', 'Bianka']
inprog = game(7, 18, SICILIAN)
saved = 'CHESS32202026-12-04 20:41Gery|Bianka|' + moves_text(inprog)
shots = []

# 1. Title screen: two players, Sao against Seva
g = Game(code, rvars={'ChessPlayers': list(players), 'ChessGames': list(records), 'ChessGame': saved})
g.start(); g.run([K['K3']]); shots.append(g.image())
# 2. The player list
g.run([K['K4']]); shots.append(g.image())
g.run([K['EXIT']])
# 3. The game in progress: Gery against Bianka, with suggestions
g.run([K['ENTER']]); shots.append(g.image())
g.run([K['F1']]); shots.append(g.image())
g.run([K['EXIT'], K['EXIT']])
# 4. The list of past games
g.run([K['F2']]); shots.append(g.image())
# 5. Replay of Gery against Bianka, part way through
g.run([K['DOWN']] * 5 + [K['ENTER']] + [K['K6']] * 23); shots.append(g.image())
assert not g.rerrors, g.rerrors

W, H = 400, 240
sheet = Image.new('L', (2 * W + 12, 3 * H + 24), 255)
for i, im in enumerate(shots):
    sheet.paste(im, ((i % 2) * (W + 12), (i // 2) * (H + 12)))
sheet.save(os.path.join(ROOT, 'screenshots.png'))
for i, im in enumerate(shots):
    im.save(os.path.join(OUT, f'demo{i + 1}.png'))
print('screenshots.png:', len(shots), 'screens')
