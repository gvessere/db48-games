#!/usr/bin/env python3
# Engine checks in the emulator, against python-chess:
#   - make keeps the position state (hash keys, material and squares,
#     phase and bishops, fifty-move count) equal to what init_hash works
#     out from the board, along random games
#   - unmake puts everything back
#   - legal move generation matches python-chess (perft to depth 3), and
#     the captures-only and quiet-only lists split the full one in two
#   - see (does a capture lose material?) agrees with a full static
#     exchange written here
#   - the search finds mates and wins material in test positions, and
#     sees draws by repetition
#   - game_status declares draws by threefold repetition and fifty moves
#   - the first search of a game clears its scratch area, the next keeps it
#   - the program carries the version of the build (shown on the title
#     screen)
#
#   python3 tests/test_engine.py
import os, sys, random, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bench import Engine, OFF, fen_text, sq88_name
import chess

STATE = ['HASH1', 'HASH2', 'PSQS', 'COUNTS', 'HMC']


def to88(sq):
    return (7 - chess.square_rank(sq)) * 16 + chess.square_file(sq)


def emove(m):
    return to88(m.from_square) | to88(m.to_square) << 7


def state(e):
    return [e.word(OFF[n]) for n in STATE]


def board_bytes(e):
    return bytes(e.mu.mem_read(e.r11, 136))


def check_state(e, where):
    before = state(e)
    hmc = before[4]
    e.call('init_hash')
    after = state(e)
    assert after[:4] == before[:4], (where, before, after)
    assert after[4] == hmc


def random_games(e, games=12, plies=120):
    rnd = random.Random(1)
    n = 0
    for g in range(games):
        b = chess.Board()
        e.set_position(b.fen())
        for p in range(plies):
            moves = [m for m in b.legal_moves
                     if not m.promotion or m.promotion == chess.QUEEN]
            if not moves:
                break
            m = rnd.choice(moves)
            saved = board_bytes(e), state(e)
            undo = e.call('make', emove(m))
            check_state(e, (g, p, b.fen(), m.uci()))
            assert e.word(OFF['HMC']) == (b.halfmove_clock + 1
                                          if not (b.is_capture(m) or
                                                  b.piece_type_at(m.from_square) == chess.PAWN)
                                          else 0), (b.fen(), m)
            # unmake puts back the board and the whole state
            e.call('unmake', emove(m), undo)
            assert (board_bytes(e), state(e)) == saved, (b.fen(), m.uci())
            e.call('make', emove(m))
            b.push(m)
            assert e.mu.mem_read(e.r11, 128) == expected_board(b), b.fen()
            n += 1
    print(f'make/unmake state: {n} moves OK')


def expected_board(b):
    out = bytearray(128)
    for sq, p in b.piece_map().items():
        out[to88(sq)] = p.piece_type | (8 if p.color == chess.BLACK else 0)
    return out


def legal_moves(e):
    """Legal moves of the engine: gen, then make + illegal_check"""
    base = e.r11 + OFF['MOVES']
    e.word(OFF['MSP'], base)
    end = e.call('gen', base, 0)
    out = []
    for a in range(base, end, 2):
        mv = struct.unpack('<H', bytes(e.mu.mem_read(a, 2)))[0]
        u = e.call('make', mv)
        bad = e.call('illegal_check')
        e.call('unmake', mv, u)
        if not bad:
            out.append(mv)
    return out


def gen_list(e, mode):
    base = e.r11 + OFF['MOVES']
    e.word(OFF['MSP'], base)
    end = e.call('gen', base, mode)
    return list(struct.unpack(f'<{(end - base) // 2}H',
                              bytes(e.mu.mem_read(base, end - base))))


def check_split(e, games=30, plies=100):
    """gen mode 1 (captures, promotions) + mode 4 (the rest) = mode 0"""
    rnd = random.Random(5)
    n = 0
    for g in range(games):
        b = chess.Board()
        e.set_position(b.fen())
        for p in range(plies):
            if b.is_game_over():
                break
            for c in (0, 2):
                full = gen_list(e, c)
                caps = gen_list(e, 1 | c)
                quiet = gen_list(e, 4 | c)
                assert sorted(caps + quiet) == sorted(full), b.fen()
                assert len(set(full)) == len(full)
            n += 1
            moves = [m for m in b.legal_moves
                     if not m.promotion or m.promotion == chess.QUEEN]
            m = rnd.choice(moves)
            e.call('make', emove(m))
            b.push(m)
    print(f'gen split: {n} positions OK')


def check_mstat(e, games=30, plies=100):
    """mstat (legal? check?) against illegal_check and in_check"""
    rnd = random.Random(2)
    n = 0
    for g in range(games):
        b = chess.Board()
        e.set_position(b.fen())
        for p in range(plies):
            if b.is_game_over():
                break
            incheck = e.call('in_check')
            base = e.r11 + OFF['MOVES']
            e.word(OFF['MSP'], base)
            for mode in (0, 2):
                end = e.call('gen', base, mode)
                for a in range(base, end, 2):
                    mv = struct.unpack('<H', bytes(e.mu.mem_read(a, 2)))[0]
                    u = e.call('make', mv)
                    got = e.call('mstat', mv, u, incheck)
                    if e.call('illegal_check'):
                        want = 2
                    else:
                        want = e.call('in_check')
                    e.call('unmake', mv, u)
                    if mode == 2 and (u >> 24) & 3 == 2 and got == 2:
                        continue        # castling tests left to mstat
                    assert got == want, (b.fen(), sq88_name(mv & 0x7F) +
                                         sq88_name(mv >> 7), got, want)
                    n += 1
            moves = [m for m in b.legal_moves
                     if not m.promotion or m.promotion == chess.QUEEN]
            m = rnd.choice(moves)
            e.call('make', emove(m))
            b.push(m)
    print(f'mstat: {n} moves OK')


def perft(e, b, depth):
    if depth == 0:
        return 1
    mine = sorted(legal_moves(e))
    theirs = sorted(emove(m) for m in b.legal_moves
                    if not m.promotion or m.promotion == chess.QUEEN)
    assert mine == theirs, (b.fen(), set(mine) ^ set(theirs))
    n = 0
    for m in b.legal_moves:
        if m.promotion and m.promotion != chess.QUEEN:
            continue
        u = e.call('make', emove(m))
        b.push(m)
        n += perft(e, b, depth - 1)
        b.pop()
        e.call('unmake', emove(m), u)
    return n


def perfts(e):
    for fen, d in [
            (chess.STARTING_FEN, 3),
            ('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1', 2),
            ('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1', 3),
            ('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1', 2),
            ('rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8', 2)]:
        b = chess.Board(fen)
        e.set_position(fen)
        n = perft(e, b, d)
        print(f'perft {d} {n:6d}  {fen}')


def best(e, fen, depth):
    e.set_position(fen)
    mv, nodes, _ = e.think(depth)
    return sq88_name(mv & 0x7F) + sq88_name(mv >> 7), nodes


def tactics(e):
    cases = [
        # mate in 1 and 2 (checked with python-chess)
        ('6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1', 4, {'d1d8'}),
        ('r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4', 3, {'h5f7'}),
        ('r2qkb1r/pp2nppp/3p4/2pNN1B1/2BnP3/3P4/PPP2PPP/R2bK2R w KQkq - 1 1', 4, {'d5f6'}),
        # win a piece / the queen
        ('r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 2 3', 3, {'f3f7'}),
        ('4k3/8/8/3q4/8/8/3R4/3K4 w - - 0 1', 4, {'d2d5'}),
        ('k7/8/1K6/8/8/8/8/7R w - - 0 1', 4, {'h1h8'}),
    ]
    for fen, d, want in cases:
        mv, nodes = best(e, fen, d)
        print(f'{"OK " if mv in want else "BAD"} d{d} {mv} (want {"/".join(want)}) '
              f'nodes {nodes}  {fen}')
        assert mv in want


def levels(e):
    """Level 10 in saves (':') and in names (Chess level 10)"""
    buf = e.r11 + OFF['U_BUF']
    for name, want in ((b'Chess level 10\0', 10), (b'Chess level 7\0', 7),
                       (b'Chess level 1\0', 1), (b'Chess level 0\0', 0),
                       (b'Gery\0', 0)):
        e.mu.mem_write(buf, name)
        assert e.call('machine_level', buf) == want, name
    for ch, want in ((':', 10), ('9', 9), ('1', 1), (';', 1)):
        e.word(OFF['U_LEVEL'], 1)
        e.call('level_flip', ord(ch), ord('0'))
        assert e.word(OFF['U_LEVEL']) == want, ch
    e.word(OFF['U_LEVEL'], 10)
    e.call('put_machine', buf)
    assert bytes(e.mu.mem_read(buf, 14)) == b'Chess level 10'
    print('levels 1..10 in saves and names OK')


def manual_scratch(e, gply, hmc):
    """Set up a scratch area by hand (what with_scratch does), for calling
    search directly"""
    scr = 0x20140000
    e.word(OFF['U_SCR'], scr)
    e.word(OFF['U_TTB'], scr + OFF['FIXED'])
    e.word(OFF['U_TTMASK'], 1023)
    e.mu.mem_write(scr, b'\0' * (OFF['FIXED'] + 8192))
    e.word(OFF['U_MBASE'], scr + OFF['SC_MOVES'])
    e.word(OFF['MSP'], scr + OFF['SC_MOVES'])
    e.word(OFF['U_MLIM'], scr + OFF['SC_MOVES'] + 2048 - 440)
    e.word(OFF['U_SDELTA'], OFF['SC_SCORES'] - OFF['SC_MOVES'])
    e.word(OFF['U_GPLY'], gply)
    e.word(OFF['HMC'], hmc)
    e.word(OFF['ABORT'], 0)
    e.word(OFF['BEST'], 0)
    e.word(OFF['U_NOISE'], 0)
    e.word(OFF['U_TLIM'], 10**9)
    return scr


def repetition(e):
    """Going back to a position of the game is a draw for the search"""
    # White, a queen down, can repeat a position of the game with Nc3
    fen = '3q2k1/8/8/8/8/8/8/1N5K w - - 0 1'
    e.set_position(fen)
    m = emove(chess.Move.from_uci('b1c3'))
    u = e.call('make', m)
    h = e.word(OFF['HASH1'])
    e.call('unmake', m, u)
    INF = 32000
    for seen in (False, True):
        e.set_position(fen)
        scr = manual_scratch(e, 10, 10)
        if seen:        # the position after Nc3 was there 4 plies earlier
            e.mu.mem_write(scr + OFF['SC_REP'] + 4 * 7, struct.pack('<I', h & 0xFFFFFFFF))
        sc = e.call('search', 3, -INF & 0xFFFFFFFF, INF, 0)
        sc = sc - (1 << 32) if sc >= 1 << 31 else sc
        best = e.word(OFF['BEST'])
        u = sq88_name(best & 0x7F) + sq88_name(best >> 7)
        print(f'repetition {"known" if seen else "unknown"}: {u} {sc}')
        if seen:
            assert u == 'b1c3' and sc == 0, (u, sc)
        else:
            assert sc < -500
    e.word(OFF['MSP'], e.r11 + OFF['MOVES'])
    e.word(OFF['U_MLIM'], e.r11 + OFF['MLIMIT'])
    # A game from the start: prep replays its moves for the repetition
    # keys and leaves the board as it was
    e.set_position(chess.STARTING_FEN)
    b = chess.Board()
    for i, u in enumerate(['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1b5', 'a7a6']):
        mv = emove(chess.Move.from_uci(u))
        e.mu.mem_write(e.r11 + OFF['HIST'] + 2 * i, struct.pack('<H', mv))
        e.call('make', mv)
        b.push_uci(u)
    e.word(OFF['U_NHIST'], 6)
    before = board_bytes(e), state(e)
    e.think(3)
    assert e.word(OFF['U_GPLY']) == 6
    assert (board_bytes(e), state(e)) == before
    print('repetition OK')


SEEVAL = {None: 100, chess.PAWN: 100, chess.KNIGHT: 320, chess.BISHOP: 330,
          chess.ROOK: 500, chess.QUEEN: 900, chess.KING: 20000}


def ref_see(b, m):
    """Static exchange as see does it: least valuable attacker first
    (bishops, rooks, queens by the first piece on each ray, x-rays
    through pieces that took), pins ignored, each side may stop"""
    b = b.copy()
    to = m.to_square
    gain = [SEEVAL[b.piece_type_at(to)]]
    p = b.remove_piece_at(m.from_square)
    cur, side = SEEVAL[p.piece_type], not p.color
    while True:
        att = [(b.piece_type_at(s), s) for s in b.attackers(side, to)]
        if not att:
            break
        t, s = min(att)
        gain.append(cur - gain[-1])
        if max(-gain[-2], gain[-1]) < 0:
            break
        cur = SEEVAL[t]
        b.remove_piece_at(s)
        side = not side
    for d in range(len(gain) - 1, 0, -1):
        gain[d - 1] = -max(-gain[d - 1], gain[d])
    return gain[0]


def check_see(e, games=40, plies=80):
    """see on every capture along random games, against ref_see >= 0"""
    rnd = random.Random(3)
    n = neg = 0
    for g in range(games):
        b = chess.Board()
        e.set_position(b.fen())
        for p in range(plies):
            if b.is_game_over():
                break
            for m in b.legal_moves:
                if not b.is_capture(m) or (m.promotion and
                                           m.promotion != chess.QUEEN):
                    continue
                before = board_bytes(e)
                got = e.call('see', emove(m))
                assert board_bytes(e) == before, (b.fen(), m.uci())
                want = int(ref_see(b, m) >= 0)
                assert got == want, (b.fen(), m.uci(), got, want)
                n += 1
                neg += not got
            moves = [m for m in b.legal_moves
                     if not m.promotion or m.promotion == chess.QUEEN]
            m = rnd.choice(moves)
            e.call('make', emove(m))
            b.push(m)
    print(f'see: {n} captures OK ({neg} lose material)')


def game_draws(e):
    """game_status: U_STATUS 5 on the third repetition, 6 after fifty
    moves, and the board left as it was"""
    def play(ucis, start=chess.STARTING_FEN):
        e.set_position(chess.STARTING_FEN)
        b = chess.Board()
        for i, u in enumerate(ucis):
            m = chess.Move.from_uci(u)
            mv = emove(m)
            e.mu.mem_write(e.r11 + OFF['HIST'] + 2 * i, struct.pack('<H', mv))
            e.call('make', mv)
            b.push(m)
        e.word(OFF['U_NHIST'], len(ucis))
        before = board_bytes(e), state(e)
        e.call('game_status')
        assert (board_bytes(e), state(e)) == before
        return e.word(OFF['U_STATUS']), b

    shuffle = ['g1f3', 'g8f6', 'f3g1', 'f6g8']
    for n in range(1, 10):
        st, b = play(['e2e4', 'e7e5'] + (shuffle * 3)[:n])
        want = 5 if b.is_repetition(3) else 0
        assert st == want, (n, st, want)
    st, b = play(['e2e4', 'e7e5'] + shuffle * 2)
    assert st == 5 and b.can_claim_threefold_repetition()
    # After d7d5 White can take en passant: that position is another one
    ep = ['e2e4', 'g8f6', 'e4e5', 'd7d5']
    shuffle2 = ['g1f3', 'b8c6', 'f3g1', 'c6b8']
    for n in range(1, 13):
        st, b = play(ep + (shuffle2 * 3)[:n])
        want = 5 if b.is_repetition(3) else 0
        assert st == want, ('ep', n, st, want)
    # The same squares, but castling rights lost on the way: no repetition
    st, b = play(['e2e4', 'e7e5', 'e1e2', 'e8e7', 'e2e1', 'e7e8',
                  'e1e2', 'e8e7', 'e2e1', 'e7e8'])
    assert st == 0 and not b.is_repetition(3), st
    st, b = play(['e2e4', 'e7e5', 'e1e2', 'e8e7', 'e2e1', 'e7e8',
                  'e1e2', 'e8e7', 'e2e1', 'e7e8', 'e1e2', 'e8e7',
                  'e2e1', 'e7e8'])
    assert st == 5 and b.is_repetition(3), st
    # Fifty moves: knights wander without repeating three times
    rnd = random.Random(4)
    b = chess.Board()
    ucis = ['e2e4', 'e7e5']
    b.push_uci('e2e4'); b.push_uci('e7e5')
    while b.halfmove_clock < 100:
        moves = [m for m in b.legal_moves
                 if b.piece_type_at(m.from_square) in (chess.KNIGHT, chess.KING)
                 and not b.is_capture(m)]
        rnd.shuffle(moves)
        for m in moves:
            b.push(m)
            if not b.is_repetition(3):
                break
            b.pop()
        else:
            break
        ucis.append(b.peek().uci())
        st, _ = play(ucis)
        want = 6 if b.halfmove_clock >= 100 else int(b.is_check())
        assert st == want, (len(ucis), b.halfmove_clock, st)
    assert st == 6
    e.word(OFF['U_NHIST'], 0)
    print('game draws: repetition and fifty moves OK')


def scratch_kept():
    """prep is told the area is new on the first search (history and hash
    table cleared, not left with what the flash held) and kept after"""
    from emu import CODE, UC_HOOK_CODE
    from unicorn.arm_const import UC_ARM_REG_R0
    e = Engine()
    seen = []

    def h(mu, addr, size, ud):
        if addr - CODE == e.sym['prep']:
            seen.append(mu.reg_read(UC_ARM_REG_R0))
    e.hook(UC_HOOK_CODE, h)
    e.set_position(chess.STARTING_FEN)
    e.think(2)
    e.think(2)
    assert seen == [0, 1], seen
    print('scratch area: new, then kept OK')


def version_text():
    """The build put the version (gamebuild.version) in STR_VERSION"""
    from emu import ROOT, build
    sys.path.insert(0, os.path.join(ROOT, '..', 'tools'))
    import gamebuild
    from match import symbols_of
    code = build()
    v = gamebuild.version(ROOT)
    at = symbols_of(os.path.join(ROOT, 'build', 'chess.o'))['STR_VERSION']
    assert code[at:at + len(v) + 1] == v.encode() + b'\0', (v, code[at:at + 32])
    print(f'version: {v} OK')


def main():
    version_text()
    scratch_kept()
    e = Engine()
    random_games(e)
    check_split(e)
    check_mstat(e)
    check_see(e)
    perfts(e)
    tactics(e)
    levels(e)
    repetition(e)
    game_draws(e)
    print('engine OK')


if __name__ == '__main__':
    main()
