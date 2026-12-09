@ ============================================================================
@  Engine
@ ============================================================================
@
@  THE BOARD
@  ---------
@  The board is the first 128 bytes of the work area, in the classic 0x88
@  layout: square = row * 16 + column, with row 0 = rank 8 (Black's back
@  rank) and row 7 = rank 1, column 0 = file a. Only columns 0..7 are real
@  squares: the right half of each 16-byte row is unused padding.
@
@      a8 = 0x00  b8 = 0x01 ... h8 = 0x07   (0x08..0x0F unused)
@      a7 = 0x10  ...                        ...
@      a1 = 0x70  ...           h1 = 0x77
@
@  Why 0x88: adding a direction to a square can never wrap silently
@  from one side of the board to the other. Any square off the board
@  has bit 3 (column 8..15) or bit 7 (row 8+ or negative) set, so the
@  single test   tst sq, #0x88   tells if a square is on the board.
@  Directions: -16 one rank up (towards rank 8), +16 down, -1 left, +1
@  right, and sums of these for diagonals and knight jumps.
@
@  THE PIECES
@  ----------
@  Each board byte is 0 for empty, or a piece code: type in bits 0..2
@  (1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king) plus 8 for a
@  black piece. So 1..6 are White's pieces, 9..14 Black's, and
@  (piece and 8) is the piece's colour, compared with SIDE (0 or 8).
@
@  THE MOVES
@  ---------
@  A move is 14 bits in a halfword: from | to << 7, both 0x88 squares
@  (which fit in 7 bits). Promotion is always to a queen, so a move needs
@  nothing more. Move lists are built on a move stack: MSP points to the
@  free space, each level of the search takes the space after its
@  parent's list and gives it back when it returns.
@
@  The generator gen makes pseudo-legal moves: moves that follow the
@  piece rules but may leave one's own king in check. The search makes
@  each move and asks mstat whether it left the king attacked (and
@  whether it gives check), and skips it if so.
@
@  THE POSITION STATE
@  ------------------
@  Along with the board, make keeps nine words up to date (HASH1 to OCCB
@  in head.s), so that nothing has to look at the whole board again:
@    HASH1, HASH2  a 64-bit hash key of the position (Zobrist hashing):
@                  the exclusive or of one key per piece on its square,
@                  plus keys for the castling rights, the en passant
@                  file and the side to move. Moving a piece changes the
@                  key with two exclusive ors. The keys are not stored:
@                  zx works them out from the piece and the square
@    PSQS          material and square bonuses of the whole board, for
@                  the middle game and the end game at once (evaldata.s)
@    COUNTS        how much material each side has (the game phase) and
@                  how many bishops
@    HMC           plies since the last capture or pawn move (50 moves)
@    OCCW, OCCB    the squares of each side's pieces, one bit a square:
@                  gen goes through them instead of the 64 squares
@  unmake_board only puts the board back: the search saves the nine
@  words before a move and copies them back after it, which is faster
@  than undoing each change. unmake (used outside the search) works
@  them out again from the board.
@
@  THE SEARCH
@  ----------
@  Negamax alpha-beta: the score is always from the point of view of the
@  side to move, so the score of a move is minus the score of the reply
@  position, and the window (alpha, beta) becomes (-beta, -alpha) one ply
@  down. Scores never leave the window (fail hard). think_core deepens
@  one ply at a time until the time or the depth of the level runs out.
@  What makes it fast:
@    - a hash table remembers, for positions already searched, the best
@      move and how deep and good it was: often enough to answer at
@      once, and otherwise the best move is tried first
@    - without a hash table move, the captures are listed first and the
@      other moves only if no capture cuts off (staged generation)
@    - moves are tried best first: the hash table move, then captures
@      (most valuable victim, least valuable attacker), then two killer
@      moves per ply (quiet moves that cut off before at that ply), the
@      countermove (the quiet move that last refuted the move just
@      played), then the other quiet moves by their history score (how
@      often each piece moving to each square has cut off), and last the
@      captures that lose material by static exchange (see)
@    - principal variation search: after the first move, the others are
@      only tested against a zero window (can it beat alpha at all?),
@      searched properly only when they can
@    - null move: if the side to move could pass and still be above
@      beta, the position is good enough: cut without a full search
@    - late move reductions: quiet moves late in the list are searched
@      less, by about ln(depth) ln(move number) / 2.25 plies, and again
@      in full if they turn out good
@    - futility pruning: near the leaves, quiet moves are skipped when
@      the position is far below alpha, and late move pruning skips the
@      quiet moves after the first 3 + depth²
@    - check extension: a position in check is searched one ply more
@    - the root search starts with a narrow window around the previous
@      score (aspiration), widened only if the score falls outside
@  Draws by repetition and by the fifty-move rule score 0. At depth 0
@  qsearch goes on with captures and promotions only, so that the
@  evaluation is not taken in the middle of an exchange, leaving out
@  those that lose material by static exchange.
@ ============================================================================

@ Frame of search, offsets from sp
        .equ SF_LIST, 0         @ Start of our move list
        .equ SF_SAVE, 4         @ The position state (STATEW bytes)
        .equ SF_LEGAL, 40       @ Legal moves tried so far
        .equ SF_MV, 44          @ Move being tried
        .equ SF_UNDO, 48        @ and its undo word
        .equ SF_BEST, 52        @ Best move found (0 if none beat alpha)
        .equ SF_OALPHA, 56      @ Alpha at the start (for the hash table)
        .equ SF_EV, 60          @ Static evaluation
        .equ SF_TTM, 64         @ Move from the hash table
        .equ SF_MSC, 68         @ Ordering score of the move being tried
        .equ SF_CF, 72          @ Flags for the reply: ply + 1, check
        .equ SF_FUT, 76         @ 1 if quiet moves may be skipped
        .equ SF_NEP, 80         @ En passant square saved by the null move
        .equ SF_SC, 84          @ Score of the move
        .equ SF_R, 88           @ Plies taken off by the reduction
        .equ SF_PRE, 92         @ 1 if the hash move is in front, unscored
        .equ SF_SCORED, 96      @ 1 once the moves have ordering scores
        .equ SF_PREV, 100       @ The move that led here (U_PREV)
        .equ SF_STAGE, 104      @ 0 all moves listed, 1 captures so far,
                                @ 2 the other moves added
        .equ SF_SIZE, 112
        .equ MATEX, 29800       @ Scores beyond this are mates
        .equ QUIET, 19000       @ Ordering scores below this: quiet moves
        .equ SEECHK, 19600      @ Captures see must look at (score_list)
        .equ ASPW, 40           @ Half width of the aspiration window

@ ----------------------------------------------------------------------------
@  search: r0 depth, r1 alpha, r2 beta, r3 flags -> r0 score
@  flags: the ply (distance from the root) in bits 0..7, F_CHECK if the
@  side to move is in check, F_NONULL right after a null move.
@  depth <= 0 is qsearch. Returns 0 if ABORT was set (thrown away).
@    r4 depth    r5 alpha    r6 beta    r7 flags
@    r8 next move to try in the list    r10 end of the list
@ ----------------------------------------------------------------------------
search:
        tst r3, #F_CHECK        @ In check: one ply more
        it ne
        addne r0, r0, #1
        cmp r0, #0
        ble qsearch
        push {r4-r8, r10, lr}
        sub sp, sp, #SF_SIZE
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        ldr r0, [r11, #U_PREV]
        str r0, [sp, #SF_PREV]
        ldr r0, [r11, #NODES]   @ Count this position
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22        @ Every 1024 positions, look at the keys
        bne s_np                @ and the clock
        bl poll
s_np:
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_ret0
        uxtb r12, r7            @ r12 = ply
        ldr r3, [r11, #U_SCR]
        ldr r1, [r11, #U_GPLY]
        add r1, r1, r12         @ r1 = index of this position in SC_REP
        ldr r0, [r11, #HASH1]
        cmp r12, #0
        beq s_rec               @ The root is never a draw here
        ldr r2, [r11, #HMC]     @ Fifty moves (100 plies) without a
        cmp r2, #100            @ capture or a pawn move: draw
        bge s_ret0
        cmp r2, #4              @ Repetition: the same position earlier,
        blt s_mdp               @ same side to move, since the last
        add lr, r3, #SC_REP     @ capture or pawn move
        sub r8, r1, #4
s_rep:
        and r10, r8, #255
        ldr r10, [lr, r10, lsl #2]
        cmp r10, r0
        beq s_ret0
        sub r8, r8, #2
        subs r2, #2
        cmp r2, #4
        bge s_rep
s_mdp:
        ldr r2, =-MATE          @ Mate distance: being mated here scores
        add r2, r2, r12         @ -MATE + ply, mating MATE - ply - 1 at
        cmp r5, r2              @ best, so the window can shrink
        it lt
        movlt r5, r2
        rsb r2, r2, #0
        subs r2, #1
        cmp r6, r2
        it gt
        movgt r6, r2
        cmp r5, r6
        bge s_ret
s_rec:
        add r2, r3, #SC_REP     @ Write this position in SC_REP
        and r1, r1, #255
        str r0, [r2, r1, lsl #2]
        cmp r12, #MAXPLY
        bge s_evret

@ Hash table: word 0 = HASH2 with the depth in its low 7 bits and the
@ search number (U_TGEN) in bits 7-8, word 1 = move | bound << 14 |
@ score << 16. Bound 1 exact, 2 lower, 3 upper.
        ldr r1, [r11, #U_TTMASK]
        and r1, r1, r0
        ldr r2, [r11, #U_TTB]
        add r2, r2, r1, lsl #3  @ r2 = our entry
        ldr r1, [r11, #HASH2]
        ldrd r0, r3, [r2]
        eor r1, r1, r0
        mov r10, #0             @ r10 = its move, 0 if none
        lsrs r1, r1, #9         @ (key bits only)
        bne s_nott              @ Another position
        ubfx r10, r3, #0, #14
        cmp r12, #0
        beq s_nott              @ The root always searches
        and r1, r0, #0x7F
        cmp r1, r4
        blt s_nott              @ Not searched deep enough
        asr r1, r3, #16         @ Its score, mates counted from here
        movw r2, #MATEX
        cmp r1, r2
        it gt
        subgt r1, r1, r12
        cmn r1, r2
        it lt
        addlt r1, r1, r12
        ubfx r2, r3, #14, #2
        cmp r2, #2
        beq s_ttlo
        bhi s_ttup
        cmp r1, r5              @ Exact: the answer, within the window
        ble s_ret
        cmp r1, r6
        bge s_retbeta
        mov r5, r1
        b s_ret
s_ttlo:
        cmp r1, r6              @ At least this: enough if >= beta
        bge s_retbeta
        b s_nott
s_ttup:
        cmp r1, r5              @ At most this: enough if <= alpha
        ble s_ret
s_nott:
        cmp r12, #0             @ At the root, the best move of the last
        bne s_tm                @ iteration comes first
        ldr r0, [r11, #BEST]
        cmp r0, #0
        it ne
        movne r10, r0
s_tm:
        str r10, [sp, #SF_TTM]
        add r0, r11, #HASH1     @ Save the position state
        add r1, sp, #SF_SAVE
        bl copy_state
        movs r0, #0
        str r0, [sp, #SF_FUT]
        tst r7, #F_CHECK
        bne s_gen               @ In check: no pruning
        bl eval
        str r0, [sp, #SF_EV]
        sub r1, r6, r5
        cmp r1, #1
        bne s_gen               @ Principal variation: no pruning
        cmp r4, #3              @ Near the leaves and well above beta
        bgt s_nul               @ (by 120 a ply): good enough
        movs r1, #120
        mul r1, r1, r4
        sub r1, r0, r1
        cmp r1, r6
        bge s_retbeta
        cmp r4, #2              @ Well below alpha (150 a ply): quiet
        bgt s_nul               @ moves will not help (futility)
        movs r1, #150
        mul r1, r1, r4
        add r1, r1, r0
        cmp r1, r5
        bgt s_nul
        movs r1, #1
        str r1, [sp, #SF_FUT]
s_nul:
        tst r7, #F_NONULL       @ Null move: let the other side play
        bne s_gen               @ twice. Not twice in a row, not without
        cmp r4, #2              @ pieces (zugzwang), only if we stand
        blt s_gen               @ above beta
        cmp r0, r6
        blt s_gen
        ldr r1, [r11, #COUNTS]
        ldrb r2, [r11, #SIDE]
        lsr r1, r1, r2
        tst r1, #0xFF
        beq s_gen
        ldrb r0, [r11, #EPSQ]
        str r0, [sp, #SF_NEP]
        cmp r0, #0xFF
        beq s_nu1
        and r0, r0, #7          @ No en passant after it
        add r0, r0, #2064
        bl zx
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
s_nu1:
        bl flip_side
        movs r0, #0             @ (and no repetition through it)
        str r0, [r11, #HMC]
        sub r0, r4, #3          @ Searched 2 plies less, 3 when deep
        cmp r4, #6
        it ge
        subge r0, r0, #1
        movs r1, #0             @ No move led there (no countermove)
        str r1, [r11, #U_PREV]
        rsb r1, r6, #0          @ Window (-beta, -beta + 1)
        adds r2, r1, #1
        uxtb r3, r7
        adds r3, #1
        orr r3, r3, #F_NONULL
        bl search
        rsb r8, r0, #0
        ldrb r0, [r11, #SIDE]   @ Back to our move
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        ldr r0, [sp, #SF_NEP]
        strb r0, [r11, #EPSQ]
        add r0, sp, #SF_SAVE
        add r1, r11, #HASH1
        bl copy_state
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_ret0
        cmp r8, r6
        bge s_retbeta

@ The moves
s_gen:
        ldr r0, [r11, #MSP]     @ Our list starts at the free space
        str r0, [sp, #SF_LIST]
        mov r8, r0
        ldr r2, [sp, #SF_TTM]   @ With a hash move, all the moves at once
        cmp r2, #0              @ (castling checked in mstat). Without,
        ite eq                  @ the captures and promotions first: the
        moveq r1, #1            @ others are only listed (s_quiet) when
        movne r1, #2            @ these run out, or only losing captures
        and r3, r1, #1          @ are left, and often a capture cuts off
        str r3, [sp, #SF_STAGE] @ before
        bl gen
        mov r10, r0
        str r10, [r11, #MSP]    @ Replies build their lists after ours
        movs r0, #0
        str r0, [sp, #SF_LEGAL]
        str r0, [sp, #SF_BEST]
        str r0, [sp, #SF_PRE]
        str r0, [sp, #SF_SCORED]
        str r5, [sp, #SF_OALPHA]
        ldr r2, [sp, #SF_TTM]   @ The hash move goes first, before the
        cmp r2, #0              @ others are even scored: often it cuts
        beq s_loop              @ off and they never are
        mov r0, r8
s_tf:
        cmp r0, r10
        bhs s_loop              @ Not in the list (another position)
        ldrh r1, [r0], #2
        cmp r1, r2
        bne s_tf
        ldrh r1, [r8]           @ Swap it to the front
        strh r2, [r8]
        strh r1, [r0, #-2]
        movs r0, #1
        str r0, [sp, #SF_PRE]
s_loop:
        cmp r8, r10
        bhs s_more
        ldr r0, [sp, #SF_PRE]
        cmp r0, #0
        beq s_sc
        movs r0, #0
        str r0, [sp, #SF_PRE]
        ldrh r0, [r8]           @ The hash move
        movw r1, #30000
        b s_have
s_sc:
        ldr r0, [sp, #SF_SCORED]
        cmp r0, #0
        bne s_pick
        movs r0, #1
        str r0, [sp, #SF_SCORED]
        str r8, [sp, #SF_SC]    @ Score the moves left
s_scl:
        ldr r0, [sp, #SF_PREV]  @ (from SF_SC on) with the countermove
        movs r2, #0             @ of the move that led here, if any
        cbz r0, s_sc1
        bl cm_slot
        ldrh r2, [r0]
s_sc1:
        ldr r0, [sp, #SF_SC]
        mov r1, r10
        uxtb r3, r7
        bl score_list
s_pick:
        mov r0, r8
        mov r1, r10
        bl pick_move            @ r0 = best move left, r1 = its score
        cmp r1, #0              @ Only losing captures left before the
        bge s_pk                @ other moves are listed: list them
        ldr r2, [sp, #SF_STAGE]
        cmp r2, #1
        beq s_quiet
s_pk:
        movw r2, #SEECHK
        subs r2, r1, r2
        cmp r2, #100
        bhs s_have              @ (unsigned: below SEECHK too)
        bl see                  @ A capture that may lose material
        ldr r12, [r11, #U_SDELTA]
        cmp r0, #0
        bne s_seeok
        ldrh r0, [r8]           @ It does: (victim - piece) / 16 as score
        lsr r1, r0, #7          @ (below zero), pick again
        ldrb r1, [r11, r1]
        and r1, r1, #7
        and r0, r0, #0x7F
        ldrb r0, [r11, r0]
        and r0, r0, #7
        adr r2, seeval
        ldrh r1, [r2, r1, lsl #1]
        ldrh r0, [r2, r0, lsl #1]
        sub r0, r1, r0
        asr r0, r0, #4
        strh r0, [r8, r12]
        b s_pick
s_seeok:
        ldrh r0, [r8]
        ldrsh r1, [r8, r12]
s_have:
        add r8, r8, #2
        str r0, [sp, #SF_MV]
        str r1, [sp, #SF_MSC]
        bl make
        str r0, [sp, #SF_UNDO]
        mov r1, r0
        ldr r0, [sp, #SF_MV]
        and r2, r7, #F_CHECK
        bl mstat
        cmp r0, #2
        beq s_undo              @ Leaves our king in check
        ldr r1, [sp, #SF_LEGAL]
        adds r1, #1
        str r1, [sp, #SF_LEGAL]
        uxtb r3, r7             @ r0 = 1 if the move gives check
        adds r3, #1
        orr r3, r3, r0, lsl #8
        str r3, [sp, #SF_CF]
        mov r12, #0             @ r12 = reduction
        ldr r1, [sp, #SF_MSC]
        movw r2, #QUIET
        cmp r1, r2
        bge s_srch              @ Hash move, capture, promotion: in full
        cmp r0, #0
        bne s_srch              @ Checks too
        ldr r2, [sp, #SF_LEGAL]
        ldr r1, [sp, #SF_FUT]
        cmp r1, #0
        beq s_lmr
        cmp r2, #1
        bgt s_undo              @ Futile quiet move: skip it
s_lmr:
        tst r7, #F_CHECK        @ Not at the root, nor in check:
        bne s_srch
        tst r7, #0xFF
        beq s_srch
        sub r1, r6, r5
        cmp r1, #1
        bne s_lr
        cmp r4, #3              @ Late move pruning (not on the principal
        bgt s_lr                @ variation): near the leaves, quiet
        mul r1, r4, r4          @ moves after the first 3 + depth² are
        adds r1, #3             @ skipped
        cmp r2, r1
        bgt s_undo
s_lr:
        cmp r4, #3              @ Late move reductions: quiet moves after
        blt s_srch              @ the third, by 1/2 + ln(depth) ln(n) /
        cmp r2, #3              @ 2.25 plies (lntab is 16 ln), one less
        ble s_srch              @ on the principal variation, leaving at
        adr r1, lntab           @ least one ply
        mov r3, r4
        cmp r3, #63
        it gt
        movgt r3, #63
        ldrb r3, [r1, r3]
        mov r12, r2
        cmp r12, #63
        it gt
        movgt r12, #63
        ldrb r12, [r1, r12]
        mul r12, r12, r3
        movs r3, #114           @ 65536 / (256 * 2.25)
        mul r12, r12, r3
        add r12, r12, #32768
        lsr r12, r12, #16
        sub r1, r6, r5
        cmp r1, #1
        it ne
        subne r12, r12, #1
        sub r1, r4, #2
        cmp r12, r1
        it gt
        movgt r12, r1
s_srch:
        ldr r0, [sp, #SF_LEGAL]
        cmp r0, #1
        bne s_zw
        sub r0, r4, #1          @ The first move: full window
        rsb r1, r6, #0
        rsb r2, r5, #0
        ldr r3, [sp, #SF_CF]
        ldr r12, [sp, #SF_MV]
        str r12, [r11, #U_PREV]
        bl search
        rsb r0, r0, #0
        b s_got
s_zw:
        str r12, [sp, #SF_R]    @ The others: can it beat alpha?
        sub r0, r4, #1
        sub r0, r0, r12
        mvn r1, r5              @ Window (-alpha - 1, -alpha)
        rsb r2, r5, #0
        ldr r3, [sp, #SF_CF]
        ldr r12, [sp, #SF_MV]
        str r12, [r11, #U_PREV]
        bl search
        rsb r0, r0, #0
        cmp r0, r5
        ble s_got               @ No
        ldr r1, [sp, #SF_R]
        cmp r1, #0
        beq s_pv
        sub r0, r4, #1          @ Reduced: try again at full depth
        mvn r1, r5
        rsb r2, r5, #0
        ldr r3, [sp, #SF_CF]
        ldr r12, [sp, #SF_MV]
        str r12, [r11, #U_PREV]
        bl search
        rsb r0, r0, #0
        cmp r0, r5
        ble s_got
s_pv:
        cmp r0, r6              @ Between alpha and beta: search it with
        bge s_got               @ the full window for its real score
        sub r0, r4, #1
        rsb r1, r6, #0
        rsb r2, r5, #0
        ldr r3, [sp, #SF_CF]
        ldr r12, [sp, #SF_MV]
        str r12, [r11, #U_PREV]
        bl search
        rsb r0, r0, #0
s_got:
        str r0, [sp, #SF_SC]
        ldr r0, [sp, #SF_MV]    @ Take the move back
        ldr r1, [sp, #SF_UNDO]
        bl unmake_board
        add r0, sp, #SF_SAVE
        add r1, r11, #HASH1
        bl copy_state
        ldr r0, [r11, #ABORT]   @ Stopped meanwhile: the score means
        cmp r0, #0              @ nothing, leave
        bne s_abort
        ldr r0, [sp, #SF_SC]
        cmp r0, r5
        ble s_loop
        mov r5, r0              @ Better than alpha: our best move
        ldr r1, [sp, #SF_MV]
        str r1, [sp, #SF_BEST]
        uxtb r2, r7
        cmp r2, #0
        it eq
        streq r1, [r11, #BEST]  @ (at the root, the move to play)
        cmp r5, r6
        blt s_loop
        ldr r2, [sp, #SF_MSC]   @ Beta cutoff. A quiet move becomes a
        movw r3, #QUIET         @ killer and gains history
        cmp r2, r3
        bge s_cut
        lsr r2, r1, #7          @ (a losing capture is not quiet)
        ldrb r2, [r11, r2]
        cmp r2, #0
        bne s_cut
        mov r0, r1
        mov r1, r4
        uxtb r2, r7
        ldr r3, [sp, #SF_PREV]
        bl good_quiet
s_cut:
        ldr r0, [sp, #SF_LIST]  @ Give the list back
        str r0, [r11, #MSP]
        mov r0, r6              @ Store: at least beta
        movs r1, #2
        ldr r2, [sp, #SF_BEST]
        bl tt_put
        b s_retbeta
s_undo:
        ldr r0, [sp, #SF_MV]
        ldr r1, [sp, #SF_UNDO]
        bl unmake_board
        add r0, sp, #SF_SAVE
        add r1, r11, #HASH1
        bl copy_state
        b s_loop
s_more:
        ldr r0, [sp, #SF_STAGE] @ The list is done: the other moves now,
        cmp r0, #1              @ if only the captures were listed
        bne s_end
s_quiet:
        movs r0, #2
        str r0, [sp, #SF_STAGE]
        mov r0, r10             @ After the captures (all tried, or the
        str r0, [sp, #SF_SC]    @ losing ones left), scored on their own
        movs r1, #6
        bl gen
        mov r10, r0
        str r10, [r11, #MSP]
        movs r0, #1
        str r0, [sp, #SF_SCORED]
        cmp r8, r10
        blo s_scl
s_end:
        ldr r0, [sp, #SF_LIST]
        str r0, [r11, #MSP]
        ldr r0, [sp, #SF_LEGAL]
        cmp r0, #0
        bne s_store
        tst r7, #F_CHECK        @ No legal move: mate or stalemate
        beq s_ret0
        ldr r5, =-MATE          @ Mated: -MATE plus the ply, so that a
        uxtb r0, r7             @ quicker mate scores better for the
        add r5, r5, r0          @ winner
        b s_ret
s_store:
        ldr r1, [sp, #SF_OALPHA] @ Store: exact if alpha rose, else at
        mov r0, r5              @ most alpha (keep the old best move)
        ldr r2, [sp, #SF_BEST]
        cmp r5, r1
        ite gt
        movgt r1, #1
        movle r1, #3
        cmp r2, #0
        it eq
        ldreq r2, [sp, #SF_TTM]
        bl tt_put
        b s_ret
s_evret:
        bl eval                 @ Too deep: the evaluation, in the window
        mov r1, r0
        cmp r1, r5
        ble s_ret
        cmp r1, r6
        bge s_retbeta
        mov r5, r1
        b s_ret
s_abort:
        ldr r0, [sp, #SF_LIST]
        str r0, [r11, #MSP]
s_ret0:
        movs r5, #0
        b s_ret
s_retbeta:
        mov r5, r6
s_ret:
        mov r0, r5
        add sp, sp, #SF_SIZE
        pop {r4-r8, r10, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  qsearch: r1 alpha, r2 beta, r3 flags -> r0 score (captures only)
@  The side to move may stand pat (keep the evaluation) or capture. The
@  captures are tried most valuable victim first. Captures that cannot
@  bring the score near alpha even if nothing is taken back are not
@  tried at all (delta pruning).
@    r4 evaluation, then the score of a capture    r5 alpha    r6 beta
@    r7 flags (as for search)    r8 next move    r10 end of the list
@ ----------------------------------------------------------------------------
        .equ QF_LIST, 0
        .equ QF_SAVE, 4
        .equ QF_MV, 40
        .equ QF_UNDO, 44
        .equ QF_SIZE, 48
qsearch:
        push {r4-r8, r10, lr}
        sub sp, sp, #QF_SIZE
        mov r5, r1
        mov r6, r2
        mov r7, r3
        ldr r0, [r11, #NODES]
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22
        bne q_np
        bl poll
q_np:
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne q_ret0
        bl eval
        mov r4, r0
        cmp r4, r6
        bge q_retbeta
        cmp r4, r5
        it gt
        movgt r5, r4
        movw r0, #1100          @ Even winning a queen would not reach
        add r0, r0, r4          @ alpha: stop here
        cmp r0, r5
        blt q_ret
        uxtb r0, r7
        cmp r0, #MAXPLY
        bge q_ret
        add r0, r11, #HASH1     @ Save the position state
        add r1, sp, #QF_SAVE
        bl copy_state
        ldr r0, [r11, #MSP]
        str r0, [sp, #QF_LIST]
        mov r8, r0
        movs r1, #1             @ Captures and promotions
        bl gen
        mov r10, r0
        str r10, [r11, #MSP]
@ Ordering scores: 16 * victim - attacker + 8, promotions + 128, and -1
@ for the hopeless captures: evaluation + victim + 200 still <= alpha
        ldr lr, [r11, #U_SDELTA]
        mov r0, r8
q_sc:
        cmp r0, r10
        bhs q_loop
        ldrh r1, [r0]
        lsr r2, r1, #7          @ r2 = to
        ldrb r3, [r11, r2]      @ r3 = victim (0 for en passant)
        and r1, r1, #0x7F
        ldrb r1, [r11, r1]      @ r1 = attacker
        and r3, r3, #7
        and r1, r1, #7
        rsb r12, r1, r3, lsl #4
        add r12, r12, #8
        cmp r1, #1
        bne q_dp
        lsr r1, r2, #4          @ A pawn to the last row: promotion
        cmp r1, #0
        it ne
        cmpne r1, #7
        bne q_dp
        add r12, r12, #128
        b q_put
q_dp:
        adr r2, qval
        ldrh r2, [r2, r3, lsl #1]
        add r2, r2, r4
        add r2, r2, #200
        cmp r2, r5
        ble q_hope
        adr r2, seeval          @ Taking with a piece worth more than
        ldrh r1, [r2, r1, lsl #1] @ the victim: skip it if it loses
        ldrh r2, [r2, r3, lsl #1] @ material (see)
        cmp r1, r2
        ble q_put
        push {r0, r12}
        ldrh r0, [r0]
        bl see
        mov r1, r0
        pop {r0, r12}
        ldr lr, [r11, #U_SDELTA]
        cmp r1, #0
        bne q_put
q_hope:
        mvn r12, #0
q_put:
        strh r12, [r0, lr]
        adds r0, #2
        b q_sc
q_loop:
        cmp r8, r10
        bhs q_end
        mov r0, r8
        mov r1, r10
        bl pick_move
        add r8, r8, #2
        cmp r1, #0
        blt q_end               @ Only hopeless ones left
        str r0, [sp, #QF_MV]
        bl make
        str r0, [sp, #QF_UNDO]
        mov r1, r0
        ldr r0, [sp, #QF_MV]
        and r2, r7, #F_CHECK
        bl mstat
        cmp r0, #2
        beq q_un
        uxtb r3, r7
        adds r3, #1
        orr r3, r3, r0, lsl #8
        rsb r1, r6, #0
        rsb r2, r5, #0
        bl qsearch
        rsb r4, r0, #0
        ldr r0, [sp, #QF_MV]
        ldr r1, [sp, #QF_UNDO]
        bl unmake_board
        add r0, sp, #QF_SAVE
        add r1, r11, #HASH1
        bl copy_state
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne q_abort
        cmp r4, r6
        bge q_cut
        cmp r4, r5
        it gt
        movgt r5, r4
        b q_loop
q_un:
        ldr r0, [sp, #QF_MV]
        ldr r1, [sp, #QF_UNDO]
        bl unmake_board
        add r0, sp, #QF_SAVE
        add r1, r11, #HASH1
        bl copy_state
        b q_loop
q_cut:
        mov r5, r6
q_end:
        ldr r0, [sp, #QF_LIST]
        str r0, [r11, #MSP]
        b q_ret
q_abort:
        ldr r0, [sp, #QF_LIST]
        str r0, [r11, #MSP]
q_ret0:
        movs r5, #0
        b q_ret
q_retbeta:
        mov r5, r6
q_ret:
        mov r0, r5
        add sp, sp, #QF_SIZE
        pop {r4-r8, r10, pc}
@ qval: what a capture of each piece type wins (0 is en passant: a pawn)
qval:   .hword 100, 100, 320, 330, 500, 900, 0, 0
@ lntab: 16 ln(n) for n = 0..63 (0 for 0), for late move reductions
lntab:
        .byte 0, 0, 11, 18, 22, 26, 29, 31, 33, 35, 37, 38, 40, 41, 42, 43
        .byte 44, 45, 46, 47, 48, 49, 49, 50, 51, 52, 52, 53, 53, 54, 54, 55
        .byte 55, 56, 56, 57, 57, 58, 58, 59, 59, 59, 60, 60, 61, 61, 61, 62
        .byte 62, 62, 63, 63, 63, 64, 64, 64, 64, 65, 65, 65, 66, 66, 66, 66
@ seeval: the same for see, with the king worth more than everything
seeval: .hword 100, 100, 320, 330, 500, 900, 20000, 0

@ ----------------------------------------------------------------------------
@  see: r0 capture -> r0 1 if it does not lose material, 0 if it does
@  Static exchange: plays out the captures on the target square, each
@  side taking with its least valuable piece (lva), and stops as soon as
@  the answer is known. swap is what the side that just took stands to
@  lose if its piece is taken back, less what it won; res is 1 while the
@  side that made the first capture comes out even or ahead. A side
@  only takes when that is not worse for it than stopping. The pieces
@  that took are lifted off the board, so that the pieces behind them
@  (x-rays) join in, and put back at the end. Pins are ignored.
@    r4 target    r5 swap    r6 res    r7 pieces off    r8 side to take
@    sp: the pieces off (square | piece << 8, 32 halfwords)
@ ----------------------------------------------------------------------------
see:
        push {r4-r8, lr}
        sub sp, sp, #64
        lsr r4, r0, #7          @ r4 = to
        and r1, r0, #0x7F       @ r1 = from
        adr r12, seeval
        ldrb r2, [r11, r4]      @ The victim (0: en passant, a pawn)
        and r2, r2, #7
        ldrh r5, [r12, r2, lsl #1]
        ldrb r2, [r11, r1]      @ The piece taking
        and r3, r2, #7
        ldrh r3, [r12, r3, lsl #1]
        subs r5, r3, r5         @ Worth no more than the victim: even if
        ble se_yes              @ taken back, no loss
        and r8, r2, #8
        orr r3, r1, r2, lsl #8
        strh r3, [sp]
        movs r7, #1
        movs r3, #0
        strb r3, [r11, r1]      @ Lift it off its square
        movs r6, #1
se_loop:
        eor r8, r8, #8          @ The other side's turn to take
        mov r0, r4
        mov r1, r8
        bl lva                  @ r0 square, r1 piece (r0 < 0: none)
        cmp r0, #0
        blt se_back
        eor r6, r6, #1
        and r2, r1, #7
        adr r12, seeval
        ldrh r2, [r12, r2, lsl #1]
        subs r5, r2, r5
        cmp r5, r6
        blt se_back             @ Settled
        orr r3, r0, r1, lsl #8
        mov r12, sp
        strh r3, [r12, r7, lsl #1]
        adds r7, #1
        movs r3, #0
        strb r3, [r11, r0]
        cmp r7, #31
        blt se_loop
se_back:
        mov r12, sp             @ Put the pieces back
se_rs:
        subs r7, #1
        ldrh r3, [r12, r7, lsl #1]
        and r0, r3, #0x7F
        lsr r3, r3, #8
        strb r3, [r11, r0]
        cmp r7, #0
        bne se_rs
        mov r0, r6
        add sp, sp, #64
        pop {r4-r8, pc}
se_yes:
        movs r0, #1
        add sp, sp, #64
        pop {r4-r8, pc}


@ ----------------------------------------------------------------------------
@  pick_move: r0 first move, r1 end -> r0 move, r1 score
@  Finds the move with the best ordering score from r0 on (the first one
@  if several have it), and swaps it (and its score) to the front: one
@  step of a selection sort, so that moves are only sorted as far as the
@  search gets before a cutoff. Scores are at the move's address +
@  U_SDELTA. From 8 moves on, the scores are read two at a time (words,
@  maybe unaligned): SSUB16 compares both halves at once and SEL keeps
@  the better score of each half, and the pair number where it was, so
@  ties keep the first one as one at a time does.
@    r4 where the best score is    r3 best score    r2 scan pointer
@    r5 best pair of scores    r6 their pair numbers    r7 pair number
@    r8 scratch    r12 end of the pairs
@ ----------------------------------------------------------------------------
pick_move:
        push {r4-r8}
        ldr r12, [r11, #U_SDELTA]
        add r1, r1, r12         @ r1 = end of the scores
        add r4, r0, r12         @ r4 = where the best score is
        sub r2, r1, r4
        cmp r2, #16
        bge pm_simd
        ldrsh r3, [r4]          @ r3 = best score
        add r2, r4, #2
pm_l:
        cmp r2, r1
        bhs pm_d
        ldrsh r5, [r2], #2
        cmp r5, r3
        ble pm_l
        mov r3, r5
        sub r4, r2, #2
        b pm_l
pm_simd:
        bic r2, r2, #3
        add r12, r4, r2         @ r12 = end of the pairs
        ldr r5, [r4]            @ The first pair is the best so far
        movs r6, #0
        ldr r7, =0x00010001
        add r2, r4, #4
pm_sl:
        ldr r3, [r2], #4
        ssub16 r8, r5, r3       @ GE: ours at least as good, keep it
        sel r5, r5, r3
        sel r6, r6, r7
        add r7, r7, #0x00010001
        cmp r2, r12
        blo pm_sl
        sxth r3, r5             @ Low half: even moves, pair * 2
        uxth r8, r6
        add r4, r4, r8, lsl #2
        asr r5, r5, #16         @ High half: odd moves, pair * 2 + 1
        lsr r6, r6, #16
        cmp r5, r3
        blt pm_tail
        bgt pm_hi
        cmp r6, r8              @ Equal: the first of the two
        bhs pm_tail
pm_hi:
        mov r3, r5
        ldr r4, [r11, #U_SDELTA]
        add r4, r4, r0
        add r4, r4, r6, lsl #2
        add r4, r4, #2
pm_tail:
        cmp r12, r1             @ An odd one left at the end
        bhs pm_d
        ldrsh r5, [r12]
        cmp r5, r3
        ble pm_d
        mov r3, r5
        mov r4, r12
pm_d:
        ldr r12, [r11, #U_SDELTA]
        add r2, r0, r12
        cmp r4, r2
        beq pm_first            @ Already in front
        ldrh r5, [r2]           @ Swap the scores
        strh r3, [r2]
        strh r5, [r4]
        sub r4, r4, r12         @ and the moves
        ldrh r5, [r4]
        ldrh r1, [r0]
        strh r5, [r0]
        strh r1, [r4]
        mov r0, r5
        b pm_ret
pm_first:
        ldrh r0, [r0]
pm_ret:
        mov r1, r3
        pop {r4-r8}
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  score_list: r0 first move, r1 end, r2 countermove (0 if none), r3 ply
@  Gives each move its ordering score: captures 20000 + 16 * victim -
@  attacker, promotions 19500, killers 18000 and 17000, the countermove
@  16500, other quiet moves their history score (below 16384). Captures
@  with a piece worth more than the victim get SEECHK + 16 * victim -
@  attacker: when search picks one, it asks see, and one that loses
@  material goes back with (victim - attacker) / 16 (below zero). The
@  hash move is not in the list any more (search tries it first).
@    r4 move pointer    r5 end    r6 countermove    r7 killers of the ply
@    r8 history table   lr U_SDELTA
@ ----------------------------------------------------------------------------
score_list:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        ldr r8, [r11, #U_SCR]
        add r7, r8, #SC_KILL
        add r7, r7, r3, lsl #2
        ldr lr, [r11, #U_SDELTA]
so_l:
        cmp r4, r5
        bhs so_done
        ldrh r0, [r4]
        lsr r1, r0, #7          @ r1 = to
        ldrb r2, [r11, r1]      @ r2 = victim
        and r3, r0, #0x7F
        ldrb r3, [r11, r3]      @ r3 = piece moving
        cbz r2, so_quiet
        and r2, r2, #7
        and r3, r3, #7
        adr r12, seeval         @ Taking with a piece worth more than
        ldrh r1, [r12, r3, lsl #1] @ the victim may lose material:
        ldrh r12, [r12, r2, lsl #1] @ ask see
        cmp r1, r12
        bgt so_see
so_cap:
        rsb r3, r3, r2, lsl #4
        movw r12, #20000
        add r3, r3, r12
        b so_put
so_see:
        rsb r3, r3, r2, lsl #4  @ (search asks see when it gets there)
        movw r12, #SEECHK
        add r3, r3, r12
        b so_put
so_quiet:
        and r12, r3, #7
        cmp r12, #1
        bne so_k
        lsr r12, r1, #4         @ Pawn to the last row
        cmp r12, #0
        it ne
        cmpne r12, #7
        beq so_promo
        ldrb r12, [r11, #EPSQ]  @ Pawn to the en passant square
        cmp r12, r1
        beq so_ep
so_k:
        ldrh r12, [r7]
        cmp r12, r0
        beq so_k1
        ldrh r12, [r7, #2]
        cmp r12, r0
        beq so_k2
        cmp r6, r0
        beq so_cm
        and r3, r3, #15         @ History: piece * 64 + square
        lsr r12, r1, #1
        and r12, r12, #0x38
        and r1, r1, #7
        orr r12, r12, r1
        add r12, r12, r3, lsl #6
        ldrh r3, [r8, r12, lsl #1]
        b so_put
so_cm:
        movw r3, #16500
        b so_put
so_promo:
        movw r3, #19500
        b so_put
so_ep:
        movw r3, #20015
        b so_put
so_k1:
        movw r3, #18000
        b so_put
so_k2:
        movw r3, #17000
so_put:
        strh r3, [r4, lr]
        adds r4, #2
        b so_l
so_done:
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  good_quiet: r0 quiet move that cut off, r1 depth, r2 ply, r3 the move
@  that led here (0 if none)
@  It becomes the first killer of the ply (the old first one the
@  second) and the countermove of r3, and its history score grows by
@  depth squared. All history scores are halved when one reaches 16384,
@  to keep them below 17000.
@ ----------------------------------------------------------------------------
good_quiet:
        cbz r3, gq_nocm
        push {r0, r1, r2, lr}
        mov r0, r3
        bl cm_slot
        mov r3, r0
        pop {r0, r1, r2, r12}
        mov lr, r12
        strh r0, [r3]
gq_nocm:
        ldr r3, [r11, #U_SCR]
        add r12, r3, #SC_KILL
        add r12, r12, r2, lsl #2
        ldrh r2, [r12]
        cmp r2, r0
        beq gq_h
        strh r2, [r12, #2]
        strh r0, [r12]
gq_h:
        and r2, r0, #0x7F       @ The piece (on its square again)
        ldrb r2, [r11, r2]
        and r2, r2, #15
        lsr r0, r0, #7
        lsr r12, r0, #1
        and r12, r12, #0x38
        and r0, r0, #7
        orr r12, r12, r0
        add r12, r12, r2, lsl #6
        mul r1, r1, r1
        ldrh r0, [r3, r12, lsl #1]
        add r0, r0, r1
        strh r0, [r3, r12, lsl #1]
        cmp r0, #16384
        blo gq_ret
        mov r0, r3              @ Halve them all
        b hist_halve
gq_ret:
        bx lr

@ ----------------------------------------------------------------------------
@  hist_halve: r0 scratch area: halve the history scores
@  Two halfwords a word; the countermoves (SC_CMOVE) are left alone.
@ ----------------------------------------------------------------------------
hist_halve:
        add r1, r0, #SC_KILL
        add r2, r0, #SC_CMOVE
hh_l:
        cmp r0, r2
        bne hh_h
        add r0, r0, #SC_CMEND - SC_CMOVE
hh_h:
        ldr r3, [r0]
        lsr r3, r3, #1
        bic r3, r3, #0x8000
        str r3, [r0], #4
        cmp r0, r1
        blo hh_l
        bx lr

@ ----------------------------------------------------------------------------
@  cm_slot: r0 move of the other side -> r0 address of its countermove
@  Row 8 of SC_HIST for the moves of Black (White to move), row 7 for
@  those of White, by the square the move went to. Uses r1.
@ ----------------------------------------------------------------------------
cm_slot:
        lsr r0, r0, #7          @ r0 = to, 0x88
        lsr r1, r0, #1
        and r1, r1, #0x38
        and r0, r0, #7
        orr r0, r0, r1          @ 0..63
        ldrb r1, [r11, #SIDE]
        rsb r1, r1, #8          @ 8 if White is to move: row 8
        add r0, r0, r1, lsl #3
        ldr r1, [r11, #U_SCR]
        add r1, r1, #SC_CMOVE
        add r0, r1, r0, lsl #1
        bx lr

@ ----------------------------------------------------------------------------
@  tt_put: r0 score, r1 bound, r2 move: store the position in the hash
@  table. Reads the caller's r4 (depth) and r7 (ply in its low byte).
@  An entry of another position is only replaced if it comes from an
@  earlier search, or was not searched more than 2 plies deeper. Mate scores are stored as counted from
@  this position (tt probing in search counts them back from the root).
@ ----------------------------------------------------------------------------
tt_put:
        push {r5, r6}
        ldr r12, [r11, #HASH1]
        ldr r3, [r11, #U_TTMASK]
        and r12, r12, r3
        ldr r3, [r11, #U_TTB]
        add r12, r3, r12, lsl #3 @ r12 = the entry
        ldr r3, [r12]
        ldr r5, [r11, #HASH2]
        eor r6, r3, r5
        lsrs r6, r6, #9
        beq tp_ok               @ Same position: replace
        ubfx r6, r3, #7, #2     @ From an earlier search: replace
        push {r0}
        ldr r0, [r11, #U_TGEN]
        cmp r6, r0
        pop {r0}
        bne tp_ok
        and r3, r3, #0x7F
        add r6, r4, #2
        cmp r3, r6
        bgt tp_done             @ Much deeper: keep it
tp_ok:
        movw r3, #MATEX
        uxtb r6, r7
        cmp r0, r3
        it gt
        addgt r0, r0, r6
        cmn r0, r3
        it lt
        sublt r0, r0, r6
        bfc r5, #0, #9
        and r6, r4, #0x7F
        orr r5, r5, r6
        ldr r6, [r11, #U_TGEN]
        orr r5, r5, r6, lsl #7
        ubfx r2, r2, #0, #14
        orr r2, r2, r1, lsl #14
        orr r2, r2, r0, lsl #16
        strd r5, r2, [r12]
tp_done:
        pop {r5, r6}
        bx lr

@ ----------------------------------------------------------------------------
@  think_core: iterative deepening -> r0 best move
@  Searches 1 ply deep, then 2, ... up to U_MAXD, each pass starting
@  with the best move of the previous one. From depth 4 the window is
@  the last score +- ASPW, opened up if the score falls outside. No new
@  pass starts after U_TSOFT; poll stops a pass at U_TLIM, and then the
@  best move of the last finished pass is played (U_BDONE).
@  Called through with_scratch.
@    r4 alpha    r5 depth    r6 last score    r7 beta    r8 root flags
@ ----------------------------------------------------------------------------
think_core:
        push {r4-r8, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        str r0, [r11, #NODES]
        ldr r0, [r11, #U_MBASE]
        str r0, [r11, #MSP]
        bl note_hash
        bl in_check
        lsl r8, r0, #8          @ Ply 0, maybe in check
        movs r5, #1
        movs r6, #0
tc_pass:
        str r5, [r11, #U_DEPTH] @ On the status line: d5 and the best
        movs r0, #100           @ move so far
        bl note_depth
        ldr r4, =-INF
        ldr r7, =INF
        cmp r5, #4
        blt tc_try
        sub r4, r6, #ASPW
        add r7, r6, #ASPW
tc_try:
        movs r0, #0             @ (no countermove at the root)
        str r0, [r11, #U_PREV]
        mov r0, r5
        mov r1, r4
        mov r2, r7
        mov r3, r8
        bl search
        ldr r1, [r11, #ABORT]
        cmp r1, #0
        bne tc_done
        cmp r0, r4
        bgt tc_hi
        ldr r1, =-INF           @ Fell below the window: open it down
        cmp r4, r1
        beq tc_ok
        mov r4, r1
        b tc_try
tc_hi:
        cmp r0, r7
        blt tc_ok
        ldr r1, =INF            @ Above: open it up
        cmp r7, r1
        beq tc_ok
        mov r7, r1
        b tc_try
tc_ok:
        mov r6, r0
        ldr r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        mov r1, r6              @ In the log: the pass, its move, score,
        movs r2, #100           @ positions and time (d is 100)
        bl note_pass
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        ldr r1, [r11, #U_TSOFT]
        cmp r0, r1
        bhs tc_done
        adds r5, #1
        ldr r0, [r11, #U_MAXD]
        cmp r5, r0
        ble tc_pass
tc_done:
        ldr r0, [r11, #U_BDONE]
        cmp r0, #0              @ Even the first pass was stopped: take
        it eq                   @ whatever it found
        ldreq r0, [r11, #BEST]
        pop {r4-r8, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  suggest_core: the three best moves in U_HINTM, U_HINTS
@  Each legal move is played and the reply searched, one pass deeper at
@  a time like think_core, with the settings of the suggestion level
@  (U_MAXD, U_TSOFT, U_TLIM, U_NOISE). Once three moves are listed, a
@  move only needs searching well enough to tell whether it beats the
@  third one, so the window for the reply is (-INF, -third score).
@  add_hint keeps the list sorted, best first. A pass stopped by time or
@  EXIT is thrown away: the list of the last finished pass stays.
@  Called through with_scratch.
@    r4 scan pointer    r5 end of the list    r6 move    r7 undo
@    r8 score of the move    r10 score to beat
@    [sp] the position state, [sp + SG_KEEP] the list of the last pass
@    [sp + SG_LIST] start of the moves
@ ----------------------------------------------------------------------------
        .equ SG_KEEP, STATEW
        .equ SG_LIST, STATEW + 28
        .equ SG_SIZE, STATEW + 32
suggest_core:
        push {r4-r8, r10, lr}
        sub sp, sp, #SG_SIZE
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #NODES]
        str r0, [r11, #U_DEPTH]
        bl note_hash
        add r0, r11, #HASH1     @ Save the position state
        mov r1, sp
        bl copy_state
        ldr r0, [r11, #HASH1]
        ldr r1, [r11, #U_SCR]   @ The root position in SC_REP
        add r1, r1, #SC_REP
        ldr r2, [r11, #U_GPLY]
        and r2, r2, #255
        str r0, [r1, r2, lsl #2]
        ldr r4, [r11, #U_MBASE]
        str r4, [sp, #SG_LIST]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        str r5, [r11, #MSP]
sg_pass:
        ldr r0, [r11, #U_DEPTH] @ Next pass: h1, h2...
        adds r0, #1
        str r0, [r11, #U_DEPTH]
        movs r0, #104
        bl note_depth
        add r0, r11, #U_HINTN   @ Keep the last pass's list
        add r1, sp, #SG_KEEP
        movs r2, #28
        bl sg_copy
        movs r0, #0
        str r0, [r11, #U_HINTN]
        ldr r4, [sp, #SG_LIST]
sg_loop:
        cmp r4, r5
        bhs sg_end
        ldrh r6, [r4]
        adds r4, #2
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne sg_un
        bl in_check
        lsl r8, r0, #8
        orr r8, r8, #1          @ Ply 1
        ldr r10, =-INF
        ldr r0, [r11, #U_HINTN]
        cmp r0, #3
        blt sg_s
        ldr r10, [r11, #U_HINTS + 8]
sg_s:
        ldr r0, [r11, #U_DEPTH] @ The reply: one ply less
        subs r0, #1
        ldr r1, =-INF
        rsb r2, r10, #0
        mov r3, r8
        movs r12, #0
        str r12, [r11, #U_PREV]
        bl search
        rsb r8, r0, #0
        mov r0, r6
        mov r1, r7
        bl unmake_board
        mov r0, sp
        add r1, r11, #HASH1
        bl copy_state
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne sg_stop
        cmp r8, r10
        ble sg_loop
        mov r0, r6
        mov r1, r8
        bl add_hint
        b sg_loop
sg_un:
        mov r0, r6
        mov r1, r7
        bl unmake_board
        mov r0, sp
        add r1, r11, #HASH1
        bl copy_state
        b sg_loop
sg_end:
        ldr r0, [r11, #U_HINTM] @ Pass finished: log its best move
        ldr r1, [r11, #U_HINTS]
        ldr r2, [r11, #U_HINTN]
        cmp r2, #0
        it eq
        moveq r0, #0
        movs r2, #104
        bl note_pass
        bl now_ms               @ No new pass after U_TSOFT
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        ldr r1, [r11, #U_TSOFT]
        cmp r0, r1
        bhs sg_done
        ldr r0, [r11, #U_DEPTH]
        ldr r1, [r11, #U_MAXD]
        cmp r0, r1
        blt sg_pass
        b sg_done
sg_stop:
        ldr r0, [r11, #U_DEPTH] @ Stopped: the last pass's list, unless
        cmp r0, #1              @ this was the first pass
        beq sg_done
        add r0, sp, #SG_KEEP
        add r1, r11, #U_HINTN
        movs r2, #28
        bl sg_copy
sg_done:
        add sp, sp, #SG_SIZE
        pop {r4-r8, r10, pc}

@ sg_copy: r0 source, r1 destination, r2 bytes (a multiple of 4)
sg_copy:
        ldr r3, [r0], #4
        str r3, [r1], #4
        subs r2, #4
        bne sg_copy
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  with_scratch: r0 = routine (label offset) -> r0 = what it returns
@  Runs a search routine with its scratch area (U_SCR, see SC_ in
@  head.s) and a hash table as big as memory allows, then gives them
@  back. The work area on the stack is too small for them, and native
@  code has no way to allocate memory. But a text object pushed on the
@  RPL stack is memory too: we push one of the right size (copied from
@  the start of the flash, whatever is there), find where it is, and use
@  its bytes. FreeMemory tells how big it can be, keeping RESERVE free.
@  Nothing else is allocated while the search runs, so it cannot move.
@  The text is found by its first 16 bytes, which are those of the
@  flash: we look for them after our own code, where new objects go,
@  and clear them once found, so that an old copy is never found again.
@  The text then stays on the RPL stack (U_KEEP) and the next search uses
@  it again, hash table included: nothing else uses the RPL stack during
@  a game, so it does not move. It is known again by a signature in the
@  16 bytes before the area. release_scratch drops it (PopText) when the
@  game is left. If memory is too short, the scratch area is taken on
@  our stack instead, with a hash table of one entry, for one search.
@    r4 routine    r5 1 if the text is on the RPL stack    r6 1 if on
@    our stack    r7 hash table bytes    r8 1 if kept from last time
@ ----------------------------------------------------------------------------
with_scratch:
        push {r4-r8, lr}
        sub sp, sp, #8
        mov r4, r0
        movs r5, #0
        movs r6, #0
        movs r8, #0
        ldr r0, [r11, #U_KEEP]  @ Still there from the last search?
        cmp r0, #0
        beq ws_new
        movs r0, #0
        str r0, [r11, #U_KEEP]
        ldr r12, [r11, #U_SCR]  @ Check the signature before it
        sub r12, r12, #16
        adr r0, ws_sig
        ldm r0, {r0, r1}
        ldm r12, {r2, r3}
        cmp r0, r2
        it eq
        cmpeq r1, r3
        bne ws_new
        ldr r0, [r12, #8]
        cmp r0, r11
        bne ws_new
        ldr r0, [r12, #12]
        ldr r1, [r11, #U_BASE]
        cmp r0, r1
        bne ws_new
        movs r5, #1             @ Yes: use it again, hash table and all
        movs r8, #1
        ldr r0, [r11, #U_MBASE] @ (move lists in it again)
        add r0, r0, #2048 - 440
        str r0, [r11, #U_MLIM]
        b ws_run
ws_new:
        adr r0, src_free        @ How much memory is free?
        movs r1, #10
        rpl Evaluate
        cmp r0, #0
        bne ws_low
        mov r0, sp
        rpl PopInteger
        cmp r0, #0
        bne ws_low
        ldr r7, [sp]
        movw r0, #RESERVE + FIXED + 64
        subs r7, r7, r0         @ What is left for the hash table
        cmp r7, #2048
        blt ws_low
        mov r0, #65536          @ At most 64 KB (8192 entries)
        cmp r7, r0
        it gt
        movgt r7, r0
        clz r0, r7              @ The largest power of two not above it
        mov r1, #0x80000000
        lsr r7, r1, r0
        add r1, r7, #FIXED + 64
        mov r0, #0x08000000
        rpl PushText
        cmp r0, #0
        bne ws_low
        movs r5, #1
        mov r12, #0x08000000    @ The 16 bytes to look for
        ldm r12, {r1, r2, r3, r8}
        ldr r12, [r11, #U_BASE] @ From the end of our code
        ldr r0, =CODE_END
        add r12, r12, r0
        add lr, r12, #0x40000
ws_scan:
        ldr r0, [r12]
        cmp r0, r1
        bne ws_next
        ldr r0, [r12, #4]
        cmp r0, r2
        bne ws_next
        ldr r0, [r12, #8]
        cmp r0, r3
        bne ws_next
        ldr r0, [r12, #12]
        cmp r0, r8
        beq ws_found
ws_next:
        add r12, r12, #1
        cmp r12, lr
        blo ws_scan
        bl pop_scratch          @ Not found (should not happen)
        movs r5, #0
        b ws_low
ws_found:
        movs r0, #0             @ Forget the mark
        movs r8, #0             @ (r8 held a word of it: a new area,
        str r0, [r12]           @ to be cleared, not one kept)
        str r0, [r12, #4]
        str r0, [r12, #8]
        str r0, [r12, #12]
        add r12, r12, #23       @ The area starts after it, aligned
        bic r12, r12, #7
        str r12, [r11, #U_SCR]
        adr r0, ws_sig          @ Our signature in the 16 bytes before
        ldm r0, {r0, r1}        @ it, to know it again next time
        ldr r2, [r11, #U_BASE]
        sub r3, r12, #16
        stm r3, {r0, r1}
        str r11, [r3, #8]
        str r2, [r3, #12]
        add r0, r12, #FIXED
        str r0, [r11, #U_TTB]
        lsr r7, r7, #3
        subs r7, #1
        str r7, [r11, #U_TTMASK]
        add r0, r12, #SC_MOVES  @ Long move lists in the scratch area
        str r0, [r11, #U_MBASE]
        add r1, r0, #2048 - 440
        str r1, [r11, #U_MLIM]
        add r1, r12, #SC_SCORES
        sub r1, r1, r0
        str r1, [r11, #U_SDELTA]
        b ws_run
ws_low:
        sub sp, sp, #STACKSCR   @ Low memory: on our stack, the move
        movs r6, #1             @ lists in MOVES, one hash table entry
        add r0, sp, #7
        bic r0, r0, #7
        str r0, [r11, #U_SCR]
        add r1, r0, #SC_MOVES
        str r1, [r11, #U_TTB]
        movs r1, #0
        str r1, [r11, #U_TTMASK]
        add r1, r0, #SC_SCORES
        add r0, r11, #MOVES
        str r0, [r11, #U_MBASE]
        sub r1, r1, r0
        str r1, [r11, #U_SDELTA]
        add r0, r11, #MLIMIT
        str r0, [r11, #U_MLIM]
ws_run:
        mov r0, r8
        bl prep
        ldr r0, [r11, #U_BASE]
        add r0, r0, r4
        orr r0, r0, #1
        blx r0
        mov r4, r0
        cmp r6, #0
        beq ws_nf
        add sp, sp, #STACKSCR
ws_nf:
        add r0, r11, #MOVES     @ Move lists back in MOVES
        str r0, [r11, #MSP]
        add r0, r11, #MLIMIT
        str r0, [r11, #U_MLIM]
        str r5, [r11, #U_KEEP]  @ The text stays for the next search
        mov r0, r4
        add sp, sp, #8
        pop {r4-r8, pc}
src_free:
        .ascii "FreeMemory"
        .align 2
ws_sig: .word 0x53534843, 0x48534148 @ "CHSSHASH"

@ release_scratch: drop the scratch text kept on the RPL stack, if any,
@ so that the RPL stack is as the rest of the program expects it. Called
@ when a game is left (and at quit). Changes no register.
release_scratch:
        push {r0-r3, r12, lr}
        ldr r0, [r11, #U_KEEP]
        cmp r0, #0
        beq rsc_done
        movs r0, #0
        str r0, [r11, #U_KEEP]
        ldr r1, [r11, #U_SCR]   @ Clear the signature: a copy left in
        sub r1, r1, #16         @ free memory must not be taken for it
        str r0, [r1]
        str r0, [r1, #4]
        str r0, [r1, #8]
        str r0, [r1, #12]
        bl pop_scratch
rsc_done:
        pop {r0-r3, r12, pc}

@ pop_scratch: drop the scratch text from the RPL stack (PopText, 0 bytes)
pop_scratch:
        push {r4, lr}
        sub sp, sp, #8
        movs r0, #0
        str r0, [sp]
        add r0, sp, #4
        mov r1, sp
        rpl PopText
        add sp, sp, #8
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  prep: r0 = 1 if the scratch area is kept from the last search, 0 if
@  new: get it ready for a search
@  A new one: clears the history, the killers and the hash table. A kept
@  one: clears the killers, halves the history scores and makes the hash
@  table entries older (U_TGEN), so that the new search replaces them
@  first; the table is cleared only if the evaluation noise changed
@  (another level), since its scores would not fit. Then prep fills
@  SC_REP with the keys of the positions of the game, for repetitions:
@  the game is replayed from the start (as goto_ply does). If that does
@  not lead to the position on the board (it always should), the board
@  is put back as it was and earlier positions are ignored.
@    r4 scratch area    r5 saved position    r6 plies    r7 ply
@ ----------------------------------------------------------------------------
prep:
        push {r4-r7, lr}
        ldr r4, [r11, #U_SCR]
        cmp r0, #0
        beq pr_fresh
        add r1, r4, #SC_KILL    @ Kept from the last search: no killers
        add r2, r4, #SC_REP     @ (they belong to plies of that search),
        movs r0, #0
pr_k:
        str r0, [r1], #4
        cmp r1, r2
        blo pr_k
        mov r0, r4              @ history halved,
        bl hist_halve
        ldr r0, [r11, #U_TGEN]  @ the hash table entries now older,
        adds r0, #1
        and r0, r0, #3
        str r0, [r11, #U_TGEN]
        ldr r0, [r11, #U_NOISE] @ and kept unless the evaluation noise
        ldr r1, [r11, #U_TTNOISE] @ changed
        cmp r0, r1
        beq pr_board
        b pr_tt
pr_fresh:
        movs r0, #0
        str r0, [r11, #U_TGEN]
        mov r1, r4
        add r2, r4, #SC_REP
pr_c1:
        str r0, [r1], #4
        cmp r1, r2
        blo pr_c1
pr_tt:
        ldr r0, [r11, #U_NOISE]
        str r0, [r11, #U_TTNOISE]
        movs r0, #0
        ldr r1, [r11, #U_TTB]
        ldr r2, [r11, #U_TTMASK]
        adds r2, #1
        add r2, r1, r2, lsl #3
pr_c2:
        str r0, [r1], #4
        str r0, [r1], #4
        cmp r1, r2
        blo pr_c2
pr_board:
        add r5, r4, #SC_BOARD   @ Save the position: the board and the
        mov r0, r5              @ fields after it (136 bytes), then the
        mov r1, r11             @ position state (STATEW bytes)
        movs r2, #136
        bl copy_words
        add r0, r5, #136
        add r1, r11, #HASH1
        movs r2, #STATEW
        bl copy_words
        ldr r6, [r11, #U_NHIST]
        bl start_position
        movs r7, #0
pr_r:
        cmp r7, r6
        bge pr_rd
        ldr r0, [r11, #HASH1]
        add r1, r4, #SC_REP
        and r2, r7, #255
        str r0, [r1, r2, lsl #2]
        add r0, r11, #HIST
        ldrh r0, [r0, r7, lsl #1]
        bl make
        adds r7, #1
        b pr_r
pr_rd:
        ldr r0, [r11, #HASH1]   @ Back where we were?
        ldr r1, [r5, #136]
        cmp r0, r1
        bne pr_bad
        ldr r0, [r11, #HASH2]
        ldr r1, [r5, #140]
        cmp r0, r1
        bne pr_bad
        str r6, [r11, #U_GPLY]
        pop {r4-r7, pc}
pr_bad:
        mov r0, r11             @ No: put the position back, forget the
        mov r1, r5              @ game before it
        movs r2, #136
        bl copy_words
        add r0, r11, #HASH1
        add r1, r5, #136
        movs r2, #STATEW
        bl copy_words
        movs r0, #0
        str r0, [r11, #HMC]
        str r0, [r11, #U_GPLY]
        pop {r4-r7, pc}

@ copy_state: r0 source, r1 destination: the STATEW bytes of a position
@ state (9 words). Changes r0-r3 and r12.
copy_state:
        ldmia r0!, {r2, r3, r12}
        stmia r1!, {r2, r3, r12}
        ldmia r0!, {r2, r3, r12}
        stmia r1!, {r2, r3, r12}
        ldmia r0!, {r2, r3, r12}
        stmia r1!, {r2, r3, r12}
        bx lr

@ copy_words: r0 destination, r1 source, r2 bytes (a multiple of 4)
copy_words:
        ldr r3, [r1], #4
        str r3, [r0], #4
        subs r2, #4
        bne copy_words
        bx lr

@ ----------------------------------------------------------------------------
@  status: -> r0 status of the side to move (0 ok, 1 check, 2 mate, 3 stale)
@  Looks for one legal move (stops at the first one found). With a legal
@  move the result is in_check (0 or 1). Without one it is 2 if in check
@  (checkmate), 3 if not (stalemate).
@ ----------------------------------------------------------------------------
status:
        push {r4-r8, lr}
        ldr r4, [r11, #MSP]     @ r4 = scan pointer in a fresh list
        mov r0, r4
        movs r1, #0             @ All moves
        bl gen
        mov r5, r0              @ r5 = end of the list
        movs r6, #0             @ r6 = legal moves found
st_loop:
        cmp r4, r5
        bhs st_done
        ldrh r7, [r4]           @ r7 = move
        adds r4, #2
        mov r0, r7
        bl make
        mov r8, r0              @ r8 = undo
        bl illegal_check
        cmp r0, #0
        bne st_un
        adds r6, #1             @ Legal
st_un:
        mov r0, r7
        mov r1, r8
        bl unmake
        cmp r6, #0
        beq st_loop             @ Keep looking until one legal move
st_done:
        bl in_check             @ r0 = 1 if in check
        cmp r6, #0
        bne st_ret              @ Can move: 0 ok or 1 check
        cmp r0, #0
        beq st_stale
        movs r0, #2             @ In check and no move: mate
        b st_ret
st_stale:
        movs r0, #3             @ Not in check and no move: stalemate
st_ret:
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  lva: r0 square, r1 side (0 or 8) -> r0 square of the least valuable
@  piece of that side attacking it (-1 if none), r1 that piece
@  Pawns, then knights, then the sliders (the cheapest of the first
@  pieces met on the eight rays), then the king.
@    r4 square    r5 side    r6 first queen    r7 slider type wanted
@ ----------------------------------------------------------------------------
lva:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        cmp r5, #0
        bne lv_pb
        add r2, r4, #15         @ White pawns sit one row below
        add r3, r4, #17
        movs r1, #1
        b lv_p
lv_pb:
        sub r2, r4, #15
        sub r3, r4, #17
        movs r1, #9
lv_p:
        tst r2, #0x88
        bne lv_p2
        ldrb r0, [r11, r2]
        cmp r0, r1
        bne lv_p2
        mov r0, r2
        pop {r4-r7, pc}
lv_p2:
        tst r3, #0x88
        bne lv_n
        ldrb r0, [r11, r3]
        cmp r0, r1
        bne lv_n
        mov r0, r3
        pop {r4-r7, pc}
lv_n:
        adr r12, ndirs          @ Knights
        movs r2, #8
        orr r1, r5, #2
lv_nl:
        ldrsb r3, [r12], #1
        add r3, r3, r4
        tst r3, #0x88
        bne lv_nn
        ldrb r0, [r11, r3]
        cmp r0, r1
        bne lv_nn
        mov r0, r3
        pop {r4-r7, pc}
lv_nn:
        subs r2, #1
        bne lv_nl
        mvn r6, #0              @ Sliders, diagonals first: the first
        adr r12, dirs           @ bishop is the cheapest, then the first
        movs r2, #8             @ rook; else the first queen (r6, -1 if
lv_sl:                          @ none). r2: 8..5 diagonals, 4..1 lines
        ldrsb lr, [r12], #1
        mov r3, r4
lv_sr:
        add r3, r3, lr
        tst r3, #0x88
        bne lv_sn
        ldrb r0, [r11, r3]
        cmp r0, #0
        beq lv_sr
        eor r1, r0, r5          @ First piece met: its type if ours
        cmp r1, #5
        beq lv_q
        cmp r2, #4
        ite gt
        movgt r7, #3
        movle r7, #4
        cmp r1, r7
        bne lv_sn
        mov r1, r0
        mov r0, r3
        pop {r4-r7, pc}
lv_q:
        cmp r6, #0
        it lt
        movlt r6, r3
lv_sn:
        subs r2, #1
        bne lv_sl
        cmp r6, #0
        blt lv_k
        mov r0, r6
        ldrb r1, [r11, r6]
        pop {r4-r7, pc}
lv_k:
        adr r12, dirs           @ The king
        movs r2, #8
        orr r1, r5, #6
lv_kl:
        ldrsb r3, [r12], #1
        add r3, r3, r4
        tst r3, #0x88
        bne lv_kn
        ldrb r0, [r11, r3]
        cmp r0, r1
        bne lv_kn
        mov r0, r3
        pop {r4-r7, pc}
lv_kn:
        subs r2, #1
        bne lv_kl
        mvn r0, #0
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  illegal_check: r0 = 1 if the side that just moved left its king attacked
@  in_check:      r0 = 1 if the side to move is in check
@  KINGS holds the white king's square at +0 and the black one's at +1,
@  so colour / 8 (0 or 1) picks the right byte.
@ ----------------------------------------------------------------------------
illegal_check:
        push {r4, lr}
        ldrb r1, [r11, #SIDE]   @ r1 = side to move = the attacker
        eor r2, r1, #8          @ r2 = the side that just moved
        add r2, r11, r2, lsr #3 @ Its king's byte in KINGS
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

in_check:
        push {r4, lr}
        ldrb r2, [r11, #SIDE]   @ r2 = side to move (its king)
        eor r1, r2, #8          @ r1 = the other side = the attacker
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  attacked: r0 square, r1 attacking colour (0 or 8) -> r0 = 1 if attacked
@  Looks outwards from the square, as if it were each kind of piece:
@  a pawn of ours there would capture where an enemy pawn attacks from,
@  a knight there sees the enemy knights that attack it, and so on.
@    r4 square    r5 attacker colour    r6, r7 piece codes looked for
@ ----------------------------------------------------------------------------
attacked:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        cmp r5, #0
        bne at_pb
        add r2, r4, #15         @ White pawns attack upwards, so they sit
        add r3, r4, #17         @ one row below: square + 15 and + 17
        movs r6, #1             @ (white pawn)
        b at_p
at_pb:
        sub r2, r4, #15         @ Black pawns sit one row above
        sub r3, r4, #17
        movs r6, #9             @ (black pawn)
at_p:
        tst r2, #0x88           @ On the board?
        bne at_p2
        ldrb r0, [r11, r2]
        cmp r0, r6
        beq at_yes
at_p2:
        tst r3, #0x88
        bne at_n
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_n:
        adr r1, ndirs           @ Knights: the eight jumps
        movs r2, #8
        orr r6, r5, #2          @ Enemy knight code
at_nl:
        ldrsb r3, [r1], #1      @ Next jump (signed byte)
        add r3, r3, r4
        tst r3, #0x88
        bne at_nn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_nn:
        subs r2, #1
        bne at_nl
        adr r1, dirs            @ King: the eight neighbours
        movs r2, #8
        orr r6, r5, #6          @ Enemy king code
at_kl:
        ldrsb r3, [r1], #1
        add r3, r3, r4
        tst r3, #0x88
        bne at_kn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_kn:
        subs r2, #1
        bne at_kl
@ Sliders: walk each of the eight rays until a piece or the edge. The
@ first four directions in dirs are diagonals (bishop or queen), the
@ last four straight lines (rook or queen).
        adr r1, dirs
        movs r2, #8             @ r2 counts down 8..1: > 4 is a diagonal
        orr r7, r5, #5          @ r7 = enemy queen (both kinds of ray)
at_sl:
        ldrsb lr, [r1], #1      @ lr = direction
        orr r6, r5, #3          @ r6 = enemy bishop on diagonals,
        cmp r2, #4
        bgt at_s0
        orr r6, r5, #4          @ enemy rook on straight lines
at_s0:
        mov r3, r4
at_sr:
        add r3, r3, lr          @ Next square along the ray
        tst r3, #0x88
        bne at_sn               @ Edge: next ray
        ldrb r0, [r11, r3]
        cmp r0, #0
        beq at_sr               @ Empty: keep going
        cmp r0, r6              @ First piece met: is it an attacker?
        beq at_yes
        cmp r0, r7
        beq at_yes
at_sn:
        subs r2, #1
        bne at_sl
        movs r0, #0             @ Nothing attacks the square
        pop {r4-r7, pc}
at_yes:
        movs r0, #1
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  gen: r0 output pointer, r1 mode -> r0 end of the list
@  mode bit 0: captures and promotions only. Bit 1: castling without its
@  attack tests (the search makes them in mstat, only for the castling
@  moves it tries). Bit 2: the other moves only (no captures, no
@  promotions), so that bits 0 and 2 split the moves in two. Moves are
@  pseudo-legal.
@  Goes through the pieces of the side to move with the bits of OCCW or
@  OCCB (lowest bit first: rbit reverses the bits, clz counts the zeros
@  in front), and writes their moves. Makes no list (returns r0) if it
@  would start after U_MLIM: a list can take 440 bytes, and that much
@  must stay free to protect what follows the move lists.
@    r4 output pointer    r5 square    r6 side to move    r7 piece
@    r8 piece type        r10 mode
@    [sp] bits of the pieces left in this word, [sp + 4] those of the
@    next word, [sp + 8] number of the first square of this word,
@    [sp + 12] square of the piece (0..63)
@  While generating a slider's moves:
@    r1 direction table pointer   r2 directions left
@    lr direction    r12 target square
@  Knights and kings take their squares from natt and katt instead.
@ ----------------------------------------------------------------------------
gen:
        push {r4-r8, r10, lr}
        sub sp, sp, #16
        mov r4, r0
        mov r10, r1
        ldr r0, [r11, #U_MLIM]  @ Room?
        cmp r4, r0
        bhi g_done
        ldrb r6, [r11, #SIDE]
        add r0, r11, #OCCW      @ Our pieces: OCCW, or OCCB for Black
        add r0, r0, r6
        ldr r1, [r0]
        str r1, [sp]
        ldr r1, [r0, #4]
        str r1, [sp, #4]
        movs r1, #0
        str r1, [sp, #8]
g_next:
        ldr r0, [sp]            @ Next piece of this word
        cmp r0, #0
        beq g_word
        rbit r1, r0             @ r1 = number of its bit
        clz r1, r1
        sub r2, r0, #1          @ Take the bit out
        and r0, r0, r2
        str r0, [sp]
        ldr r2, [sp, #8]
        add r1, r1, r2          @ r1 = square 0..63
        str r1, [sp, #12]
        and r5, r1, #0x38       @ r5 = 0x88 square: row * 16 + column
        add r5, r5, r1
        ldrb r7, [r11, r5]      @ r7 = the piece
        and r8, r7, #7          @ r8 = type, dispatch on it
        cmp r8, #1
        beq g_pawn
        cmp r8, #2
        beq g_knight
        cmp r8, #6
        beq g_king
        adr r1, dirs            @ Sliders: bishop takes the 4 diagonals,
        movs r2, #4             @ rook the 4 lines, queen all 8
        cmp r8, #3
        beq g_dir               @ Bishop: dirs[0..3]
        cmp r8, #5
        bne g_rook
        movs r2, #8             @ Queen: dirs[0..7]
        b g_dir
g_word:
        ldr r0, [sp, #8]        @ The second word, if not done yet
        cmp r0, #0
        bne g_done
        movs r0, #32
        str r0, [sp, #8]
        ldr r0, [sp, #4]
        str r0, [sp]
        b g_next
g_rook:
        adds r1, #4             @ Rook: dirs[4..7]
        b g_dir
g_knight:
        adr r1, natt            @ Knight: its squares from natt
        b g_jump
g_king:
        adr r1, katt            @ King: from katt, then castling
g_jump:
        ldr r0, [sp, #12]       @ r2, r3 = the squares it attacks, minus
        add r1, r1, r0, lsl #3  @ ours (or only theirs in a captures-only
        ldrd r2, r3, [r1]       @ list)
        add r1, r11, #OCCW
        tst r10, #1
        bne g_jcap
        tst r10, #4
        bne g_jq
        add r1, r1, r6
        ldrd r0, r1, [r1]
        bic r2, r2, r0
        bic r3, r3, r1
        b g_jw
g_jq:
        ldrd r0, r12, [r1]      @ Quiet moves only: empty squares
        bic r2, r2, r0
        bic r3, r3, r12
        ldrd r0, r12, [r1, #8]
        bic r2, r2, r0
        bic r3, r3, r12
        b g_jw
g_jcap:
        eor r0, r6, #8
        add r1, r1, r0
        ldrd r0, r1, [r1]
        and r2, r2, r0
        and r3, r3, r1
g_jw:
        mov lr, #0              @ lr = number of the first square of r2
g_jl:
        cmp r2, #0
        beq g_jn
        rbit r0, r2             @ Next square
        clz r0, r0
        sub r12, r2, #1
        and r2, r2, r12
        add r0, r0, lr
        and r12, r0, #0x38      @ To 0x88
        add r0, r0, r12
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
        b g_jl
g_jn:
        cmp lr, #0              @ Then the second word
        bne g_jd
        mov r2, r3
        mov lr, #32
        b g_jl
g_jd:
        cmp r8, #6
        beq g_castle
        b g_next
g_dir:
        ldrsb lr, [r1], #1      @ lr = next direction
        mov r12, r5
        tst r10, #1
        bne g_cray              @ Slider, captures only
g_fray:
        add r12, r12, lr        @ Slider, all moves: step along the ray
        tst r12, #0x88
        bne g_dnext             @ Off the board
        ldrb r0, [r11, r12]
        cbnz r0, g_hit          @ A piece: the ray stops
        orr r0, r5, r12, lsl #7 @ Empty: write the move from | to << 7
        strh r0, [r4], #2
        b g_fray
g_cray:
        add r12, r12, lr        @ Captures only: the first piece
        tst r12, #0x88
        bne g_dnext
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_cray
g_hit:
        tst r10, #4             @ (no captures in a quiet list)
        bne g_dnext
        and r0, r0, #8          @ Ours blocks, theirs is a capture
        cmp r0, r6
        beq g_dnext
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_dnext
g_dnext:
        subs r2, #1
        bne g_dir
        b g_next
g_done:
        mov r0, r4              @ Return the end of the list
        add sp, sp, #16
        pop {r4-r8, r10, pc}

@ Castling: r8 = home row base (0x70 white, 0x00 black), r7 = rights
@ Conditions: the right is still there, the king is on e1/e8 and not in
@ check, the squares between king and rook are empty, and the square the
@ king crosses is not attacked (the landing square is checked later by
@ illegal_check, like any king move). In mode bit 1 the attacks are
@ left to mstat.
g_castle:
        tst r10, #1
        bne g_next              @ Not in a captures-only list
        ldrb r7, [r11, #CASTLE]
        mov r8, #0x70           @ White: rank 1, rights in bits 0-1
        cmp r6, #0
        beq g_cw
        mov r8, #0              @ Black: rank 8, rights in bits 2-3
        lsr r7, r7, #2
g_cw:
        ands r7, r7, #3         @ r7 bit 0 king side, bit 1 queen side
        beq g_next
        add r0, r8, #4          @ King on its e-file square?
        cmp r5, r0
        bne g_next
        tst r10, #2
        bne g_ck0
        mov r0, r5              @ Not while in check
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
g_ck0:
        tst r7, #1              @ King side: f and g empty,
        beq g_cq
        add r0, r11, r8
        ldrb r1, [r0, #5]
        ldrb r2, [r0, #6]
        orrs r1, r1, r2
        bne g_cq
        tst r10, #2
        bne g_ck1
        add r0, r8, #5          @ and f not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_cq
g_ck1:
        add r0, r8, #6          @ King e -> g
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
g_cq:
        tst r7, #2              @ Queen side: b, c and d empty,
        beq g_next
        add r0, r11, r8
        ldrb r1, [r0, #3]
        ldrb r2, [r0, #2]
        orrs r1, r1, r2
        ldrb r2, [r0, #1]
        orrs r1, r1, r2
        bne g_next
        tst r10, #2
        bne g_cq1
        add r0, r8, #3          @ and d not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
g_cq1:
        add r0, r8, #2          @ King e -> c
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
        b g_next

@ Pawns: r1 = forward step, r2 = start row
@ A pawn moves forward to an empty square (two from its start row if
@ both are empty), captures diagonally forward, or en passant onto
@ EPSQ. A move to the last row is a promotion: it is generated even in
@ a captures-only list, because promoting changes the material a lot.
g_pawn:
        cmp r6, #0
        bne g_pb
        movs r1, #0             @ White moves up: -16
        subs r1, #16
        movs r2, #6             @ and starts on row 6 (rank 2)
        b g_p0
g_pb:
        movs r1, #16            @ Black moves down: +16
        movs r2, #1             @ and starts on row 1 (rank 7)
g_p0:
        add r12, r5, r1         @ One step forward
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap              @ Blocked
        lsr r3, r12, #4         @ Row of the target
        cmp r3, #0
        beq g_ppro              @ Last row: promotion
        cmp r3, #7
        beq g_ppro
        tst r10, #1
        bne g_pcap              @ Captures only: skip quiet pushes
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        lsr r3, r5, #4          @ On the start row?
        cmp r3, r2
        bne g_pcap
        add r12, r12, r1        @ Two steps, if empty too
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pcap
g_ppro:
        tst r10, #4             @ (not in a quiet list)
        bne g_next
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pcap:
        tst r10, #4             @ Quiet list: no captures
        bne g_next
        add r12, r5, r1         @ Captures: forward-left first,
        sub r12, r12, #1
        movs r3, #2             @ then forward-right (+2)
g_pc1:
        tst r12, #0x88
        bne g_pc2
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_pep               @ Empty: maybe en passant
        and r0, r0, #8
        cmp r0, r6
        beq g_pc2               @ Our own piece
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pc2
g_pep:
        ldrb r0, [r11, #EPSQ]   @ The square a pawn just skipped?
        cmp r0, r12
        bne g_pc2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pc2:
        add r12, r12, #2
        subs r3, #1
        bne g_pc1
        b g_next

@ ----------------------------------------------------------------------------
@  make: r0 move -> r0 undo word
@  undo = captured | castling << 8 | hmc & 15 << 12 | en passant << 16
@         | kind << 24 | hmc >> 4 << 28
@  kind: 0 normal, 1 en passant, 2 castling, 3 promotion
@  Plays the move on the board and returns what unmake needs to put it
@  back. Also switches SIDE, keeps KINGS up to date, and updates the
@  position state (HASH1, HASH2, PSQS, COUNTS, HMC): psqz for each piece
@  that leaves or reaches a square, zx for the other keys.
@    r4 from    r5 to    r6 piece moving    r7 piece captured
@    r8 undo word    r10 piece arriving (a queen after a promotion)
@ ----------------------------------------------------------------------------
make:
        push {r4-r8, r10, lr}
        and r4, r0, #0x7F
        lsr r5, r0, #7
        ldrb r6, [r11, r4]
        ldrb r7, [r11, r5]
        mov r10, r6
        ldrb r0, [r11, #CASTLE]
        ldrb r1, [r11, #EPSQ]
        ldr r2, [r11, #HMC]
        orr r8, r7, r0, lsl #8
        orr r8, r8, r1, lsl #16
        and r3, r2, #15
        orr r8, r8, r3, lsl #12
        and r3, r2, #0xF0
        orr r8, r8, r3, lsl #24
        adds r2, #1             @ One more ply, or 0 after a capture or
        and r3, r6, #7          @ a pawn move
        cmp r3, #1
        it eq
        moveq r2, #0
        cmp r7, #0
        it ne
        movne r2, #0
        str r2, [r11, #HMC]
        cmp r1, #0xFF           @ The old en passant square goes
        beq mk_1
        and r0, r1, #7
        add r0, r0, #2064
        bl zx
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
mk_1:
        strb r6, [r11, r5]      @ Move the piece
        movs r0, #0
        strb r0, [r11, r4]
        mov r0, r6              @ It leaves its square
        mov r1, r4
        movs r2, #1
        bl psqz
        cmp r7, #0
        beq mk_2
        mov r0, r7              @ The captured piece leaves the board
        mov r1, r5
        movs r2, #1
        bl psqz
        adr r0, cnt
        ldr r0, [r0, r7, lsl #2]
        ldr r1, [r11, #COUNTS]
        sub r1, r1, r0
        str r1, [r11, #COUNTS]
mk_2:
        and r0, r6, #7
        cmp r0, #1
        bne mk_np               @ Not a pawn
        sub r0, r5, r4          @ Pawn: two squares forward?
        cmp r0, #32
        beq mk_dbl
        cmn r0, #32
        beq mk_dbl
        ubfx r0, r8, #16, #8    @ To the old en passant square, and the
        cmp r5, r0              @ target was empty: en passant
        bne mk_promo
        cmp r7, #0
        bne mk_promo
        and r0, r4, #0x70       @ The pawn taken is beside us: our row,
        and r1, r5, #0x0F       @ the target's column
        orr r1, r0, r1
        ldrb r0, [r11, r1]
        orr r8, r8, r0          @ It goes in the undo word as the capture
        movs r2, #0
        strb r2, [r11, r1]      @ and leaves the board
        orr r8, r8, #0x01000000 @ kind 1
        movs r2, #1
        bl psqz
        b mk_add
mk_dbl:
        add r0, r4, r5          @ The skipped square is halfway
        lsr r0, r0, #1
        strb r0, [r11, #EPSQ]
        and r0, r0, #7
        add r0, r0, #2064
        bl zx
        b mk_add
mk_promo:
        lsr r0, r5, #4          @ Reached row 0 or 7?
        cmp r0, #0
        it ne
        cmpne r0, #7
        bne mk_add
        and r10, r6, #8         @ Becomes a queen of the same colour
        orr r10, r10, #5
        strb r10, [r11, r5]
        orr r8, r8, #0x03000000 @ kind 3
        adr r0, cnt
        ldr r0, [r0, r10, lsl #2]
        ldr r1, [r11, #COUNTS]
        add r1, r1, r0
        str r1, [r11, #COUNTS]
        b mk_add
mk_np:
        cmp r0, #6
        bne mk_add              @ Not a king either
        and r0, r6, #8          @ King: update its square in KINGS
        add r0, r11, r0, lsr #3
        strb r5, [r0, #KINGS]
        sub r0, r5, r4          @ Two squares sideways is castling
        cmp r0, #2
        beq mk_ck
        cmn r0, #2
        bne mk_add
        sub r0, r4, #4          @ Queen side: rook a -> d
        sub r1, r4, #1
        b mk_cr
mk_ck:
        add r0, r4, #3          @ King side: rook h -> f
        add r1, r4, #1
mk_cr:
        ldrb r2, [r11, r0]      @ Move the rook too
        strb r2, [r11, r1]
        movs r3, #0
        strb r3, [r11, r0]
        orr r8, r8, #0x02000000 @ kind 2
        push {r1, r2}
        mov r1, r0
        mov r0, r2
        movs r2, #1
        bl psqz
        pop {r1, r2}
        mov r0, r2
        movs r2, #0
        bl psqz
mk_add:
        mov r0, r10             @ The piece arrives
        mov r1, r5
        movs r2, #0
        bl psqz
@ Castling rights: any move from or to e1, a1, h1, e8, a8 or h8 removes
@ the rights that square stands for (ctab lists square, rights to clear).
        ubfx r1, r8, #8, #4     @ r1 = old rights
        cmp r1, #0
        beq mk_side
        mov r7, r1              @ r7 = new rights
        adr r0, ctab
        movs r3, #6
mk_rl:
        ldrb r2, [r0], #1
        ldrb r12, [r0], #1
        cmp r2, r4
        it ne
        cmpne r2, r5
        it eq
        biceq r7, r7, r12
        subs r3, #1
        bne mk_rl
        cmp r7, r1
        beq mk_side
        strb r7, [r11, #CASTLE]
        add r0, r1, #2048       @ Change of key
        bl zx
        add r0, r7, #2048
        bl zx
mk_side:
        bl flip_side            @ The other side's turn
        mov r0, r8
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  unmake_board: r0 move, r1 undo
@  The reverse of make for the board, KINGS, CASTLE, EPSQ and SIDE, but
@  not the position state: the search copies that back itself.
@    r2 from    r3 to    r4 piece to put back    r5 kind
@    r6 captured piece
@ ----------------------------------------------------------------------------
unmake_board:
        push {r4-r6, lr}
        and r2, r0, #0x7F
        lsr r3, r0, #7
        ldrb r4, [r11, r3]
        ubfx r5, r1, #24, #2
        cmp r5, #3
        bne um_1
        and r4, r4, #8          @ Promotion: it was a pawn
        orr r4, r4, #1
um_1:
        strb r4, [r11, r2]      @ Back to its square
        and r6, r1, #0xFF
        cmp r5, #1
        bne um_2
        movs r0, #0             @ En passant: target square empty again,
        strb r0, [r11, r3]
        and r0, r2, #0x70       @ and the pawn goes back beside us
        and r12, r3, #0x0F
        orr r0, r0, r12
        strb r6, [r11, r0]
        b um_3
um_2:
        strb r6, [r11, r3]      @ Otherwise the capture (or 0) returns
        cmp r5, #2
        bne um_3
        sub r0, r3, r2          @ Castling: put the rook back
        cmp r0, #2
        bne um_cq
        add r0, r2, #1          @ King side: f -> h
        add r12, r2, #3
        b um_cr
um_cq:
        sub r0, r2, #1          @ Queen side: d -> a
        sub r12, r2, #4
um_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
um_3:
        and r0, r4, #7          @ A king moved back: update KINGS
        cmp r0, #6
        bne um_4
        and r0, r4, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
um_4:
        ubfx r0, r1, #8, #4     @ Old castling rights
        strb r0, [r11, #CASTLE]
        ubfx r0, r1, #16, #8    @ Old en passant square
        strb r0, [r11, #EPSQ]
        ldrb r0, [r11, #SIDE]   @ Same side to move as before
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  unmake: r0 move, r1 undo
@  unmake_board, then the half-move clock from the undo word and the rest
@  of the position state worked out again from the board (init_hash).
@  Used by the game, not by the search.
@ ----------------------------------------------------------------------------
unmake:
        push {r4, lr}
        mov r4, r1
        bl unmake_board
        ubfx r0, r4, #12, #4
        lsr r1, r4, #28
        orr r0, r0, r1, lsl #4
        str r0, [r11, #HMC]
        pop {r4, lr}
        b init_hash

@ ----------------------------------------------------------------------------
@  init_hash: work out HASH1, HASH2, PSQS and COUNTS from the board
@    r4 square    r5 piece
@ ----------------------------------------------------------------------------
init_hash:
        push {r4, r5, lr}
        movs r0, #0
        str r0, [r11, #HASH1]
        str r0, [r11, #HASH2]
        str r0, [r11, #PSQS]
        str r0, [r11, #COUNTS]
        str r0, [r11, #OCCW]
        str r0, [r11, #OCCW + 4]
        str r0, [r11, #OCCB]
        str r0, [r11, #OCCB + 4]
        movs r4, #0
ih_l:
        tst r4, #0x88           @ Skip the padding half of each row
        beq ih_on
        adds r4, #8
        cmp r4, #128
        bhs ih_done
ih_on:
        ldrb r5, [r11, r4]
        cbz r5, ih_n
        mov r0, r5
        mov r1, r4
        movs r2, #0
        bl psqz
        adr r0, cnt
        ldr r0, [r0, r5, lsl #2]
        ldr r1, [r11, #COUNTS]
        add r1, r1, r0
        str r1, [r11, #COUNTS]
ih_n:
        adds r4, #1
        b ih_l
ih_done:
        ldrb r0, [r11, #CASTLE]
        add r0, r0, #2048
        bl zx
        ldrb r0, [r11, #EPSQ]
        cmp r0, #0xFF
        beq ih_s
        and r0, r0, #7
        add r0, r0, #2064
        bl zx
ih_s:
        ldrb r0, [r11, #SIDE]
        cmp r0, #0
        it ne
        blne side_key
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  psqz: r0 piece, r1 square (0x88), r2 = 0 it arrives, 1 it leaves
@  Updates PSQS with the piece's psqt entry (negative for Black, and
@  negated again when it leaves), the square's bit in OCCW or OCCB, and
@  the hash key with zx of piece * 128 + square. Changes r0-r3 and r12.
@ ----------------------------------------------------------------------------
psqz:
        push {r4, lr}
        add r4, r1, r0, lsl #7  @ r4 = its key number for zx
        lsr r12, r1, #1         @ 0x88 square -> 0..63
        and r12, r12, #0x38
        and r1, r1, #7
        orr r12, r12, r1
        and r1, r0, #8          @ Flip its bit in OCCW or OCCB (8 bytes
        lsr r3, r12, #5         @ further): word n / 32, bit n mod 32
        add r1, r1, r3, lsl #2
        add r1, r1, r11
        and r3, r12, #31
        mov lr, #1
        lsl r3, lr, r3
        ldr lr, [r1, #OCCW]
        eor lr, lr, r3
        str lr, [r1, #OCCW]
        and r3, r0, #7          @ Table of this type: 64 words each
        sub r3, r3, #1
        tst r0, #8
        itt ne
        eorne r12, r12, #0x38   @ Black: mirror the rows,
        eorne r2, r2, #1        @ and count it negative
        add r12, r12, r3, lsl #6
        adr r1, psqt
        ldr r1, [r1, r12, lsl #2]
        cmp r2, #0
        it ne
        rsbne r1, r1, #0
        ldr r3, [r11, #PSQS]
        add r3, r3, r1
        str r3, [r11, #PSQS]
        mov r0, r4
        pop {r4, lr}
@ (falls through to zx)

@ ----------------------------------------------------------------------------
@  zx: r0 key number -> HASH1 ^= key 1, HASH2 ^= key 2
@  Key numbers: piece * 128 + square for the pieces (128..1911), 2048 +
@  castling rights, 2064 + en passant file, 2080 for Black to move
@  (zside). The keys are not stored but made from the number by two
@  integer hash functions (multiply, mix the high bits down, again), so
@  that no table is needed. Changes r0-r3 only.
@ ----------------------------------------------------------------------------
zx:
        ldr r1, =0x9E3779B1
        mul r2, r0, r1
        eor r2, r2, r2, lsr #16
        ldr r1, =0x85EBCA6B
        mul r2, r2, r1
        eor r2, r2, r2, lsr #13
        ldr r1, =0xC2B2AE35
        mul r3, r0, r1
        eor r3, r3, r3, lsr #15
        ldr r1, =0x27D4EB2F
        mul r3, r3, r1
        eor r3, r3, r3, lsr #16
        ldr r0, [r11, #HASH1]
        eor r0, r0, r2
        str r0, [r11, #HASH1]
        ldr r0, [r11, #HASH2]
        eor r0, r0, r3
        str r0, [r11, #HASH2]
        bx lr

@ flip_side: the other side to move (SIDE and the hash key)
@ side_key: the hash key part only. Both change r0-r2 and r12.
flip_side:
        ldrb r0, [r11, #SIDE]
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
side_key:
        adr r12, zside
        ldrd r0, r1, [r12]
        ldr r2, [r11, #HASH1]
        eor r2, r2, r0
        str r2, [r11, #HASH1]
        ldr r2, [r11, #HASH2]
        eor r2, r2, r1
        str r2, [r11, #HASH2]
        bx lr

@ ----------------------------------------------------------------------------
@  eval: -> r0 score for the side to move
@  PSQS holds the middle game (mg) and end game (eg) scores of the board
@  for White. The phase (24 with all pieces, 0 with kings and pawns only)
@  blends them: (mg * phase + eg * (24 - phase)) / 24, the division done
@  as * 2731 / 65536. Plus a bishop pair bonus and 10 for having the
@  move. Low levels add noise: up to U_NOISE either way, the same every
@  time for a position (it comes from its hash key).
@ ----------------------------------------------------------------------------
eval:
        ldr r0, [r11, #PSQS]
        sxth r1, r0             @ r1 = eg
        sub r0, r0, r1
        asr r0, r0, #16         @ r0 = mg
        ldr r2, [r11, #COUNTS]
        and r3, r2, #0xFF       @ r3 = phase
        ubfx r12, r2, #8, #8
        add r3, r3, r12
        cmp r3, #24
        it gt
        movgt r3, #24
        ubfx r12, r2, #16, #8   @ White's bishops
        cmp r12, #2
        itt ge
        addge r0, r0, #30
        addge r1, r1, #50
        lsr r12, r2, #24        @ Black's
        cmp r12, #2
        itt ge
        subge r0, r0, #30
        subge r1, r1, #50
        mul r0, r0, r3
        rsb r3, r3, #24
        mla r0, r1, r3, r0
        movw r1, #2731
        mul r0, r0, r1
        asr r0, r0, #16
        ldrb r1, [r11, #SIDE]
        cmp r1, #0
        it ne
        rsbne r0, r0, #0
        adds r0, #10
        ldr r1, [r11, #U_NOISE]
        cmp r1, #0
        it eq
        bxeq lr
        ldr r2, [r11, #HASH1]
        ubfx r2, r2, #8, #8
        subs r2, #128
        mul r2, r2, r1
        add r0, r0, r2, asr #7
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  mstat: r0 move just made, r1 its undo word, r2 nonzero if the side
@  that moved was in check -> r0 = 0 legal, 1 legal and gives check,
@  2 illegal (leaves the mover's king attacked)
@  attacked looks all around a square, which is slow, so mstat only
@  calls it for the rare cases: we were in check, the king moved (or
@  castled: gen left its tests to us in mode 2), en passant. Otherwise
@  the move can only expose our king if the piece left a line through
@  it (ltab): then one walk along that line (stab) tells if an enemy
@  rook, bishop or queen is behind. Same for the other king: a check by
@  the piece itself (ltab, cmask, and for a slider a walk to the king)
@  or a discovered one (a walk from the king through from).
@    r4 from    r5 to    r6 kind    r7 piece now on the target
@    r3 side to move (the other side)    r12 ltab + 119    r8 stab + 119
@ ----------------------------------------------------------------------------
mstat:
        push {r4-r8, lr}
        and r4, r0, #0x7F
        lsr r5, r0, #7
        ubfx r6, r1, #24, #2
        ldrb r7, [r11, r5]
        ldrb r3, [r11, #SIDE]
        adr r12, ltab
        add r12, r12, #119
        adr r8, stab
        add r8, r8, #119
        cmp r6, #2
        beq ms_castle
        cmp r2, #0
        bne ms_full             @ Was in check
        cmp r6, #1
        beq ms_full             @ En passant
        and r0, r7, #7
        cmp r0, #6
        beq ms_full             @ The king moved
        eor r0, r3, #8          @ r0 = our king
        add r0, r11, r0, lsr #3
        ldrb r0, [r0, #KINGS]
        sub r1, r4, r0          @ On a line through from?
        ldrb r2, [r12, r1]
        ands r2, r2, #3
        beq ms_legal
        ldrsb r1, [r8, r1]      @ Walk from the king through from
ms_pw:
        add r0, r0, r1
        tst r0, #0x88
        bne ms_legal
        ldrb lr, [r11, r0]
        cmp lr, #0
        beq ms_pw
        and r0, lr, #8          @ The first piece: an enemy slider of
        cmp r0, r3              @ the line's kind?
        bne ms_legal
        and lr, lr, #7
        cmp lr, #5
        beq ms_illegal
        tst r2, #1              @ Bishop on a diagonal, rook on a line
        ite ne
        movne r2, #3
        moveq r2, #4
        cmp lr, r2
        beq ms_illegal
        b ms_legal
ms_castle:
        cmp r2, #0              @ Castling: not out of check, not across
        bne ms_illegal          @ an attacked square
        add r0, r4, r5
        lsr r0, r0, #1
        mov r1, r3
        bl attacked
        cmp r0, #0
        bne ms_illegal
ms_full:
        bl illegal_check
        cmp r0, #0
        bne ms_illegal
        ldrb r3, [r11, #SIDE]   @ (illegal_check changed r3 and r12)
        adr r12, ltab
        add r12, r12, #119
ms_legal:
        cmp r6, #0
        bne ms_chk              @ Castling, en passant, promotion
        add r0, r11, r3, lsr #3 @ r0 = the other king
        ldrb r0, [r0, #KINGS]
        sub r1, r4, r0          @ A line from it through from?
        ldrb r2, [r12, r1]
        ands r2, r2, #3
        beq ms_direct
        ldrsb r1, [r8, r1]      @ Walk: the first piece one of our
        mov lr, r0              @ sliders of the line's kind?
ms_dw:
        add lr, lr, r1
        tst lr, #0x88
        bne ms_direct
        ldrb r2, [r11, lr]
        cmp r2, #0
        beq ms_dw
        and r1, r2, #8
        cmp r1, r3
        beq ms_direct           @ Theirs
        and r2, r2, #7
        cmp r2, #5
        beq ms_yes
        sub r1, r4, r0          @ (line kind again)
        ldrb r1, [r12, r1]
        tst r1, #1
        ite ne
        movne r1, #3
        moveq r1, #4
        cmp r2, r1
        beq ms_yes
ms_direct:
        sub r1, r0, r5          @ Does the piece attack the king?
        ldrb r2, [r12, r1]
        adr lr, cmask
        and r7, r7, #15
        ldrb lr, [lr, r7]
        tst r2, lr
        beq ms_none
        and r7, r7, #7
        cmp r7, #3              @ Pawn or knight: yes
        blo ms_yes
        ldrsb r1, [r8, r1]      @ Slider: is the way to the king clear?
        mov lr, r5
ms_sw:
        add lr, lr, r1
        cmp lr, r0
        beq ms_yes
        ldrb r2, [r11, lr]
        cmp r2, #0
        beq ms_sw
ms_none:
        movs r0, #0
        pop {r4-r8, pc}
ms_yes:
        movs r0, #1
        pop {r4-r8, pc}
ms_chk:
        bl in_check
        pop {r4-r8, pc}
ms_illegal:
        movs r0, #2
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  parse: position text -> board. r0 = 0 if OK
@  The text at TEXT is 70 characters:
@    64 squares, a8 to h8 then down to h1: PNBRQK for White, pnbrqk for
@       Black, anything else (we use .) for empty
@    1 side to move: w or b
@    4 castling rights: K, Q, k, q, or - for each
@    1 en passant file: a..h, or -
@  Fails (r0 = 1) if a king is missing.
@ ----------------------------------------------------------------------------
parse:
        push {r4-r7, lr}
        add r4, r11, #TEXT      @ r4 = the text
        movs r0, #0xFF          @ No kings seen yet
        strb r0, [r11, #KINGS]
        strb r0, [r11, #KINGS+1]
        movs r5, #0             @ r5 = square 0..63
pa_l:
        ldrb r0, [r4, r5]       @ Look the letter up in pchars
        adr r1, pchars
        movs r2, #0
pa_f:
        ldrb r3, [r1, r2]
        cmp r3, #0
        beq pa_none             @ End of the table: empty square
        cmp r3, r0
        beq pa_hit
        adds r2, #1
        b pa_f
pa_none:
        movs r6, #0
        b pa_put
pa_hit:
        adr r1, pcodes          @ Same position in pcodes: the piece code
        ldrb r6, [r1, r2]
pa_put:
        lsl r7, r5, #1          @ 0..63 -> 0x88: row * 16 + column
        and r7, r7, #0x70
        and r0, r5, #7
        orr r7, r7, r0
        strb r6, [r11, r7]
        and r0, r6, #7          @ Remember where the kings are
        cmp r0, #6
        bne pa_nk
        and r0, r6, #8
        add r0, r11, r0, lsr #3
        strb r7, [r0, #KINGS]
pa_nk:
        adds r5, #1
        cmp r5, #64
        blo pa_l
        ldrb r0, [r4, #64]      @ Side: b (98) is Black
        movs r1, #0
        cmp r0, #98
        bne pa_s
        movs r1, #8
pa_s:
        strb r1, [r11, #SIDE]
        movs r6, #0             @ Castling letters at 65..68
        movs r5, #65
pa_c:
        ldrb r0, [r4, r5]
        cmp r0, #75             @ K
        bne pa_c1
        orr r6, r6, #1
pa_c1:
        cmp r0, #81             @ Q
        bne pa_c2
        orr r6, r6, #2
pa_c2:
        cmp r0, #107            @ k
        bne pa_c3
        orr r6, r6, #4
pa_c3:
        cmp r0, #113            @ q
        bne pa_c4
        orr r6, r6, #8
pa_c4:
        adds r5, #1
        cmp r5, #69
        blo pa_c
        strb r6, [r11, #CASTLE]
        ldrb r0, [r4, #69]      @ En passant file a..h -> 0..7
        subs r0, #97
        cmp r0, #7
        bhi pa_noep             @ (unsigned: also catches the -)
        ldrb r1, [r11, #SIDE]
        cmp r1, #0
        bne pa_epb
        adds r0, #0x20          @ White to move: the square is on rank 6
        b pa_ep
pa_epb:
        adds r0, #0x50          @ Black to move: on rank 3
pa_ep:
        strb r0, [r11, #EPSQ]
        b pa_k
pa_noep:
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
pa_k:
        movs r0, #1             @ Both kings found?
        ldrb r1, [r11, #KINGS]
        cmp r1, #0xFF
        beq pa_ret
        ldrb r1, [r11, #KINGS+1]
        cmp r1, #0xFF
        beq pa_ret
        movs r0, #0             @ A new position: no moves since a
        str r0, [r11, #HMC]     @ capture, and its state from scratch
        bl init_hash
        movs r0, #0
pa_ret:
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  Tables
@ ----------------------------------------------------------------------------
        .align 2
@ dirs: the 4 diagonals, then the 4 straight directions (bishops use the
@ first four, rooks the last four, queens and kings all eight)
dirs:   .byte -17, -15, 15, 17, -16, -1, 1, 16
@ ndirs: the 8 knight jumps
ndirs:  .byte -33, -31, -18, -14, 14, 18, 31, 33
@ ctab: square, castling rights lost when a move starts or ends there
@ e8 -> k and q, a8 -> q, h8 -> k, a1 -> Q, h1 -> K, e1 -> K and Q
ctab:   .byte 0x74, 3, 0x04, 12, 0x77, 1, 0x70, 2, 0x07, 4, 0x00, 8
@ pchars / pcodes: the letters P N B R Q K p n b r q k and their codes
pchars: .byte 80, 78, 66, 82, 81, 75, 112, 110, 98, 114, 113, 107, 0
pcodes: .byte 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14
        .ltorg
