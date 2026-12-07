import chess, random, struct, sys
from emu import *

STACK_LOW = 0x20070000

def read_state(g):
    mu = g.mu
    r11 = mu.reg_read(UC_ARM_REG_R11)
    mem = bytes(mu.mem_read(r11, 600))
    w = lambda o: struct.unpack('<i', mem[o:o + 4])[0]
    board = {}
    for t in range(64):
        p = mem[(t >> 3) * 16 + (t & 7)]
        if p:
            board[t] = p
    return dict(r11=r11, board=board, side=mem[128], cur=w(264), sel=w(268), flip=w(280),
                nhist=w(284), status=w(292), hintn=w(296), hints=[w(300 + 4 * i) for i in range(3)])

def to_fen_board(b):
    # board text index t: row = t>>3 (rank 8 first)
    sym = {1: 'P', 2: 'N', 3: 'B', 4: 'R', 5: 'Q', 6: 'K'}
    out = {}
    for t, p in b.items():
        s = sym[p & 7]
        out[chess.square(t & 7, 7 - (t >> 3))] = s.lower() if p & 8 else s
    return out

def pyboard_map(b):
    return {sq: p.symbol() for sq, p in b.piece_map().items()}

def keys_to(g, st, target_t):
    # cursor is a screen square; screen square = board t, or 63-t when flipped
    want = 63 - target_t if st['flip'] else target_t
    cur = st['cur']
    ks = []
    r0, c0, r1, c1 = cur >> 3, cur & 7, want >> 3, want & 7
    ks += [K['K8']] * (r0 - r1) if r0 > r1 else [K['K2']] * (r1 - r0)
    ks += [K['K4']] * (c0 - c1) if c0 > c1 else [K['K6']] * (c1 - c0)
    return ks

def t_of(sq):  # python-chess square -> text index
    return (7 - chess.square_rank(sq)) * 8 + chess.square_file(sq)

def sync(b, st):
    if not (b.is_checkmate() or b.is_stalemate()) and st['nhist'] > len(b.move_stack):
        after = to_fen_board(st['board'])
        found = None
        for em in b.legal_moves:
            if em.promotion and em.promotion != chess.QUEEN: continue
            b.push(em)
            if pyboard_map(b) == after: found = em
            b.pop()
            if found: break
        assert found, ('engine move not legal / not found', b.fen())
        b.push(found)

def play(seed, human_black, level, nmoves=40):
    random.seed(seed)
    g = Game(CODE_BIN)
    g.mu.mem_write(STACK_LOW, b'\xa5' * (0x20080000 - STACK_LOW))
    g.start()
    keys = []
    if human_black: keys.append(K['K2'])
    keys += [K['SUB']] * 5 + [K['ADD']] * (level - 1) + [K['ENTER']]
    g.run(keys)
    b = chess.Board()
    for i in range(nmoves):
        st = read_state(g)
        sync(b, st)
        if (b.is_checkmate() or b.is_stalemate()):
            break
        human_turn = (b.turn == chess.WHITE) != human_black
        assert human_turn, 'engine should have moved'
        r = random.random()
        if r < 0.08 and len(b.move_stack) >= 2:
            g.run([K['F2']])              # undo
            b.pop()
            if (b.turn == chess.WHITE) == human_black:
                b.pop()
            st = read_state(g)
            assert to_fen_board(st['board']) == pyboard_map(b), 'undo mismatch'
            continue
        if r < 0.14:
            g.run([K['F1']])              # hints must be legal
            st = read_state(g)
            for k in range(st['hintn']):
                m = st['hints'][k]
                f, t = m & 0x7F, (m >> 7) & 0x7F
                mv = chess.Move(chess.square(f & 7, 7 - (f >> 4)), chess.square(t & 7, 7 - (t >> 4)))
                if b.piece_at(mv.from_square).piece_type == chess.PAWN and chess.square_rank(mv.to_square) in (0, 7):
                    mv.promotion = chess.QUEEN
                assert mv in b.legal_moves, ('bad hint', mv)
        if r < 0.17:
            g.run([K['F4']])
        legal = [m for m in b.legal_moves if not m.promotion or m.promotion == chess.QUEEN]
        m = random.choice(legal)
        st = read_state(g)
        ks = keys_to(g, st, t_of(m.from_square)) + [K['K5']]
        g.run(ks)
        st = read_state(g)
        assert st['sel'] == t_of(m.from_square), ('pick failed', st['sel'])
        ks = keys_to(g, st, t_of(m.to_square)) + [K['ENTER']]
        n_before = len(b.move_stack)
        g.run(ks)
        b.push(m)
        st = read_state(g)
        sync(b, st)
        assert to_fen_board(st['board']) == pyboard_map(b), ('board mismatch', b.fen())
        exp = 2 if b.is_checkmate() else 3 if b.is_stalemate() else 1 if b.is_check() else 0
        assert st['status'] == exp, ('status', st['status'], exp, b.fen())
    # leave: EXIT twice to the title, EXIT to quit
    g.run([K['EXIT'], K['EXIT'], K['EXIT']])
    assert g.done, 'did not quit'
    stack = bytes(g.mu.mem_read(STACK_LOW, 0x20080000 - STACK_LOW))
    used = len(stack) - next(i for i, v in enumerate(stack) if v != 0xa5)
    assert g.mu.reg_read(UC_ARM_REG_SP) == STACK_TOP and g.mu.reg_read(UC_ARM_REG_R11) == 0xBB \
        and g.mu.reg_read(UC_ARM_REG_R9) == TABLE, 'registers not restored'
    return b, used

if __name__ == '__main__':
    CODE_BIN = build()
    for seed, hb, lv in [(1, False, 1), (2, True, 2), (3, False, 3), (7, False, 5)]:
        b, used = play(seed, hb, lv, 12 if lv == 5 else (90 if seed == 21 else 40))
        print(f'seed {seed} human {"black" if hb else "white"} level {lv}: {len(b.move_stack)} plies, '
              f'{b.result(claim_draw=False)} {"over" if (b.is_checkmate() or b.is_stalemate()) else ""}  stack {used} bytes', flush=True)
