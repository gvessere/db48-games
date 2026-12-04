@ ============================================================================
@  Engine (from chess.s)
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
@  nothing more. Move lists are built on the move stack MOVES: MSP points
@  to the free space, each level of the search takes the space after its
@  parent's list and gives it back when it returns.
@
@  The generator gen makes pseudo-legal moves: moves that follow the
@  piece rules but may leave one's own king in check. The search makes
@  each move, calls illegal_check, and skips the move if the king is
@  attacked. This is simpler and faster than testing pins beforehand.
@
@  THE SEARCH
@  ----------
@  Negamax alpha-beta: the score is always from the point of view of the
@  side to move, so the score of a move is minus the score of the reply
@  position, and the window (alpha, beta) becomes (-beta, -alpha) one ply
@  down. At depth 0 the search goes on with captures and promotions only
@  (quiescence search) so it does not stop in the middle of an exchange.
@  The evaluation is material plus piece-square tables.
@ ============================================================================

@ ----------------------------------------------------------------------------
@  search: r0 depth, r1 alpha, r2 beta, r3 ply -> r0 score (side to move)
@  depth <= 0 is the quiescence search (captures and promotions only)
@  Locals: [sp] list start, [sp+4] legal count, [sp+8] move, [sp+12] undo,
@          [sp+16] score, [sp+20] no more captures to pick
@
@  Registers kept during the whole search:
@    r4 depth    r5 alpha (best score so far)    r6 beta    r7 ply
@    r8 next move to try in the list    r10 end of the list
@
@  Move ordering, which makes alpha-beta cut much more:
@    - at the root (ply 0), the best move of the previous iteration
@      (BEST) is tried first,
@    - then captures, best first by MVV-LVA (most valuable victim,
@      least valuable attacker): a selection sort that picks, each
@      time, the move with the highest 16 * victim - attacker, and
@      stops sorting once no capture is left ([sp+20] = 1).
@  Returns the score, or 0 if ABORT was set (the caller throws it away).
@ ----------------------------------------------------------------------------
search:
        push {r4-r8, r10, lr}
        sub sp, sp, #24         @ Room for the six locals listed above
        mov r4, r0              @ r4 = depth
        mov r5, r1              @ r5 = alpha
        mov r6, r2              @ r6 = beta
        mov r7, r3              @ r7 = ply from the root
        ldr r0, [r11, #NODES]   @ Count this position
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22        @ Low 10 bits zero: every 1024 positions,
        bne s_noint
        bl poll                 @ look at the keys and the clock
s_noint:
        ldr r0, [r11, #ABORT]   @ Stopped (EXIT or out of time)?
        cmp r0, #0
        bne s_ret0              @ Then return at once
        cmp r4, #0
        bgt s_full              @ depth > 0: normal search

@ Quiescence: the side to move can stand pat (keep the static score)
@ or try a capture, so the static score is a lower bound.
        bl eval                 @ r0 = static score
        cmp r0, r6              @ Already as good as beta: cut
        blt s_q1
        mov r5, r6              @ (fail hard: return beta)
        b s_ret
s_q1:
        cmp r0, r5              @ Better than alpha: it is the new alpha
        ble s_q2
        mov r5, r0
s_q2:
        cmp r7, #MAXPLY         @ Too deep: stop with what we have
        bge s_ret
        movs r1, #1             @ Generate captures and promotions only
        b s_gen
s_full:
        movs r1, #0             @ Generate all moves
s_gen:
        ldr r0, [r11, #MSP]     @ Our list starts at the free space
        str r0, [sp]            @ (remember it, to free it at the end)
        mov r8, r0              @ r8 = next move to try
        bl gen                  @ r0 = end of the list
        mov r10, r0             @ r10 = end of the list
        str r10, [r11, #MSP]    @ Children build their lists after ours
        movs r0, #0
        str r0, [sp, #4]        @ No legal move found yet
        str r0, [sp, #12]       @ (here: 1 if BEST was moved to the front)
        str r0, [sp, #20]       @ Captures still to sort
        cmp r7, #0
        bne s_loop              @ Not the root: no BEST to look for

@ At the root, find BEST in the list and swap it to the front
        ldr r1, [r11, #BEST]
        mov r0, r8
s_rf:
        cmp r0, r10
        bhs s_loop              @ Not found (first iteration): skip
        ldrh r2, [r0]
        cmp r2, r1
        beq s_rfswap
        adds r0, #2
        b s_rf
s_rfswap:
        ldrh r3, [r8]           @ Swap the first move and BEST
        strh r2, [r8]
        strh r3, [r0]
        movs r0, #1             @ Remember that the first move is BEST
        str r0, [sp, #12]

@ The move loop: pick the next move, make it, search it, unmake it
s_loop:
        cmp r8, r10
        bhs s_end               @ All moves tried
        ldr r0, [sp, #20]
        cmp r0, #0
        bne s_take              @ No captures left: take moves in order
        cmp r7, #0
        bne s_pick
        ldr r0, [sp]            @ At the root, the first move is BEST:
        cmp r0, r8              @ take it without sorting
        bne s_pick
        ldr r0, [sp, #12]
        cmp r0, #1
        beq s_take

@ Selection sort step: find the remaining move with the best capture
@ score 16 * victim - attacker (piece types 1..6), move it to r8.
s_pick:
        mov r0, r8              @ r0 = scan pointer
        movs r1, #0             @ r1 = best score found (0 = no capture)
        mov r2, r8              @ r2 = where the best move is
s_pk:
        cmp r0, r10
        bhs s_pkd
        ldrh r3, [r0]           @ r3 = move
        lsr r12, r3, #7         @ Target square
        ldrb r12, [r11, r12]    @ Piece on it (the victim, 0 if empty)
        and r12, r12, #7        @ Its type
        lsl r12, r12, #4        @ 16 * victim
        and lr, r3, #0x7F       @ From square
        ldrb lr, [r11, lr]      @ The moving piece (the attacker)
        and lr, lr, #7
        sub r12, r12, lr        @ 16 * victim - attacker
        cmp r12, r1             @ (negative for quiet moves: never picked)
        ble s_pkn
        mov r1, r12             @ Best so far
        mov r2, r0
s_pkn:
        adds r0, #2
        b s_pk
s_pkd:
        cmp r1, #0
        bne s_pks
        movs r0, #1             @ No capture left: stop sorting from now on
        str r0, [sp, #20]
        b s_take
s_pks:
        ldrh r0, [r2]           @ Swap the best capture to the front
        ldrh r1, [r8]
        strh r0, [r8]
        strh r1, [r2]
s_take:
        ldrh r0, [r8]           @ r0 = move to try
        add r8, r8, #2
        str r0, [sp, #8]
        bl make                 @ Play it, r0 = undo information
        str r0, [sp, #12]
        bl illegal_check        @ Did it leave our king in check?
        cmp r0, #0
        bne s_illegal
        ldr r0, [sp, #4]        @ One more legal move
        adds r0, #1
        str r0, [sp, #4]
        sub r0, r4, #1          @ Search the reply: depth - 1,
        rsbs r1, r6, #0         @ window (-beta, -alpha),
        rsbs r2, r5, #0
        add r3, r7, #1          @ one ply deeper
        bl search
        rsbs r0, r0, #0         @ Our score is minus the opponent's
        str r0, [sp, #16]
        ldr r0, [sp, #8]        @ Take the move back
        ldr r1, [sp, #12]
        bl unmake
        ldr r0, [r11, #ABORT]   @ Stopped meanwhile: the score is
        cmp r0, #0              @ meaningless, leave
        bne s_end
        ldr r0, [sp, #16]
        cmp r0, r5              @ Better than alpha?
        ble s_loop
        mov r5, r0              @ New best score
        cmp r7, #0
        bne s_nb
        ldr r1, [sp, #8]        @ At the root, it is the new best move
        str r1, [r11, #BEST]
s_nb:
        cmp r5, r6              @ Score >= beta: the opponent will avoid
        blt s_loop              @ this position, no need to try more
        b s_end                 @ (beta cutoff)
s_illegal:
        ldr r0, [sp, #8]        @ Illegal: take it back and go on
        ldr r1, [sp, #12]
        bl unmake
        b s_loop
s_end:
        ldr r0, [sp]            @ Give our move list back
        str r0, [r11, #MSP]
        cmp r4, #0
        ble s_ret               @ Quiescence: no legal capture is fine
        ldr r0, [sp, #4]
        cmp r0, #0
        bne s_ret               @ Some legal move was found
        bl in_check             @ No legal move: mate or stalemate
        cmp r0, #0
        beq s_ret0              @ Stalemate scores 0
        ldr r5, =-MATE          @ Mated: -MATE plus the ply, so that a
        add r5, r5, r7          @ quicker mate scores better for the winner
        b s_ret
s_ret0:
        movs r5, #0
s_ret:
        mov r0, r5              @ Return the score
        add sp, sp, #24
        pop {r4-r8, r10, pc}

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
@  gen: r0 output pointer, r1 = 1 for captures and promotions only
@       -> r0 end of the list. Moves are pseudo-legal.
@  Scans the 64 squares for pieces of the side to move and writes their
@  moves. Stops early if the list would pass MLIMIT (never happens in
@  practice, but protects the history that follows MOVES).
@    r4 output pointer    r5 square    r6 side to move    r7 piece
@    r8 piece type        r10 captures-only flag
@  While generating a piece's moves:
@    r1 direction table pointer   r2 directions left   r3 1 if sliding
@    lr direction    r12 target square
@ ----------------------------------------------------------------------------
gen:
        push {r4-r8, r10, lr}
        mov r4, r0
        mov r10, r1
        ldrb r6, [r11, #SIDE]
        movs r5, #0             @ From a8
g_sq:
        tst r5, #0x88           @ Past h-file: jump to the next row
        beq g_on
        adds r5, #8
        cmp r5, #128
        bhs g_done              @ Past h1: all done
g_on:
        add r0, r11, #MLIMIT    @ List full?
        cmp r4, r0
        bhs g_done
        ldrb r7, [r11, r5]      @ r7 = piece on the square
        cmp r7, #0
        beq g_next              @ Empty
        and r0, r7, #8
        cmp r0, r6
        bne g_next              @ Not ours
        and r8, r7, #7          @ r8 = type, dispatch on it
        cmp r8, #1
        beq g_pawn
        cmp r8, #2
        beq g_knight
        cmp r8, #6
        beq g_king
        adr r1, dirs            @ Sliders: bishop takes the 4 diagonals,
        movs r3, #1             @ rook the 4 lines, queen all 8
        movs r2, #4
        cmp r8, #3
        beq g_dir               @ Bishop: dirs[0..3]
        cmp r8, #5
        bne g_rook
        movs r2, #8             @ Queen: dirs[0..7]
        b g_dir
g_rook:
        adds r1, #4             @ Rook: dirs[4..7]
        b g_dir
g_knight:
        adr r1, ndirs           @ Knight: 8 jumps, one step each
        movs r2, #8
        movs r3, #0
        b g_dir
g_king:
        adr r1, dirs            @ King: 8 directions, one step each
        movs r2, #8
        movs r3, #0
g_dir:
        ldrsb lr, [r1], #1      @ lr = next direction
        mov r12, r5
g_ray:
        add r12, r12, lr        @ Step
        tst r12, #0x88
        bne g_dnext             @ Off the board
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_empty
        and r0, r0, #8          @ A piece: ours blocks, theirs is a capture
        cmp r0, r6
        beq g_dnext
        orr r0, r5, r12, lsl #7 @ Write the capture from | to << 7
        strh r0, [r4], #2
        b g_dnext               @ A ray stops at the first piece
g_empty:
        cmp r10, #0             @ Quiet move: only in a full generation
        bne g_e2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_e2:
        cmp r3, #0              @ Sliders go on along the ray
        bne g_ray
g_dnext:
        subs r2, #1
        bne g_dir
        cmp r8, #6              @ After the king's steps, try castling
        beq g_castle
g_next:
        adds r5, #1
        cmp r5, #128
        blo g_sq
g_done:
        mov r0, r4              @ Return the end of the list
        pop {r4-r8, r10, pc}

@ Castling: r8 = home row base (0x70 white, 0x00 black), r7 = rights
@ Conditions: the right is still there, the king is on e1/e8 and not in
@ check, the squares between king and rook are empty, and the square the
@ king crosses is not attacked (the landing square is checked later by
@ illegal_check, like any king move).
g_castle:
        cmp r10, #0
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
        mov r0, r5              @ Not while in check
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        tst r7, #1              @ King side: f and g empty,
        beq g_cq
        add r0, r11, r8
        ldrb r1, [r0, #5]
        ldrb r2, [r0, #6]
        orrs r1, r1, r2
        bne g_cq
        add r0, r8, #5          @ and f not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_cq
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
        add r0, r8, #3          @ and d not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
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
        cmp r10, #0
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
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pcap:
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
@  make: r0 move -> r0 undo = captured | castle<<8 | ep<<16 | kind<<24
@  kind: 0 normal, 1 en passant, 2 castling, 3 promotion
@  Plays the move on the board and returns everything unmake needs to put
@  it back: the captured piece, the old castling rights, the old en
@  passant square and what kind of move it was. Also switches SIDE and
@  keeps KINGS up to date.
@    r1 from    r2 to    r3 moving piece    r4 piece on the target
@    r5 castling rights    r6 old en passant square    r7 undo word
@ ----------------------------------------------------------------------------
make:
        push {r4-r8, lr}
        and r1, r0, #0x7F       @ r1 = from
        lsr r2, r0, #7          @ r2 = to
        ldrb r3, [r11, r1]      @ r3 = piece moving
        ldrb r4, [r11, r2]      @ r4 = piece captured (0 if none)
        ldrb r5, [r11, #CASTLE]
        ldrb r6, [r11, #EPSQ]
        orr r7, r4, r5, lsl #8  @ Undo word: captured, castling,
        orr r7, r7, r6, lsl #16 @ en passant square (kind 0 for now)
        strb r3, [r11, r2]      @ Move the piece
        movs r0, #0
        strb r0, [r11, r1]
        movs r0, #0xFF          @ No en passant square unless a pawn
        strb r0, [r11, #EPSQ]   @ moves two squares below
        and r0, r3, #7
        cmp r0, #1
        bne mk_np               @ Not a pawn
        sub r0, r2, r1          @ Pawn: two squares forward?
        cmp r0, #32
        beq mk_dbl
        cmn r0, #32
        beq mk_dbl
        cmp r2, r6              @ To the en passant square, and the target
        bne mk_promo            @ was empty: an en passant capture
        cmp r4, #0
        bne mk_promo
        and r0, r1, #0x70       @ The captured pawn is beside us: our row,
        and r12, r2, #0x0F      @ the target's column
        orr r0, r0, r12
        ldrb r12, [r11, r0]
        orr r7, r7, r12         @ It goes in the undo word as the capture
        movs r12, #0
        strb r12, [r11, r0]     @ and leaves the board
        orr r7, r7, #0x01000000 @ kind 1
        b mk_rights
mk_dbl:
        add r0, r1, r2          @ The skipped square is halfway:
        lsr r0, r0, #1          @ (from + to) / 2
        strb r0, [r11, #EPSQ]
        b mk_rights
mk_promo:
        lsr r0, r2, #4          @ Reached row 0 or 7?
        cmp r0, #0
        beq mk_pq
        cmp r0, #7
        bne mk_rights
mk_pq:
        and r0, r3, #8          @ Becomes a queen of the same colour
        orr r0, r0, #5
        strb r0, [r11, r2]
        orr r7, r7, #0x03000000 @ kind 3
        b mk_rights
mk_np:
        cmp r0, #6
        bne mk_rights           @ Not a king either
        and r0, r3, #8          @ King: update its square in KINGS
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
        sub r0, r2, r1          @ Two squares sideways is castling
        cmp r0, #2
        beq mk_ck
        cmn r0, #2
        bne mk_rights
        sub r0, r1, #4          @ Queen side: rook a -> d
        sub r12, r1, #1
        b mk_cr
mk_ck:
        add r0, r1, #3          @ King side: rook h -> f
        add r12, r1, #1
mk_cr:
        ldrb lr, [r11, r0]      @ Move the rook too
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
        orr r7, r7, #0x02000000 @ kind 2
@ Castling rights: any move from or to e1, a1, h1, e8, a8 or h8 removes
@ the rights that square stands for (ctab lists square, rights to clear).
mk_rights:
        cmp r5, #0
        beq mk_side             @ No rights left: nothing to do
        adr r0, ctab
        movs r3, #6             @ Six entries
mk_rl:
        ldrb r12, [r0], #1      @ r12 = square
        ldrb lr, [r0], #1       @ lr = rights it controls
        cmp r12, r1
        beq mk_rc
        cmp r12, r2
        bne mk_rn
mk_rc:
        bic r5, r5, lr          @ Moved from or to it: rights gone
mk_rn:
        subs r3, #1
        bne mk_rl
        strb r5, [r11, #CASTLE]
mk_side:
        ldrb r0, [r11, #SIDE]   @ The other side's turn
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        mov r0, r7              @ Return the undo word
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  unmake: r0 move, r1 undo
@  The exact reverse of make, using the undo word it returned.
@    r2 from    r3 to    r4 piece to put back    r5 kind
@    r6 captured piece
@ ----------------------------------------------------------------------------
unmake:
        push {r4-r6, lr}
        and r2, r0, #0x7F       @ r2 = from
        lsr r3, r0, #7          @ r3 = to
        ldrb r4, [r11, r3]      @ r4 = piece now on the target
        lsr r5, r1, #24         @ r5 = kind
        cmp r5, #3
        bne um_1
        and r4, r4, #8          @ Promotion: it was a pawn
        orr r4, r4, #1
um_1:
        strb r4, [r11, r2]      @ Back to its square
        and r6, r1, #0xFF       @ r6 = captured piece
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
        lsr r0, r1, #8          @ Old castling rights (strb keeps 8 bits)
        strb r0, [r11, #CASTLE]
        lsr r0, r1, #16         @ Old en passant square
        strb r0, [r11, #EPSQ]
        ldrb r0, [r11, #SIDE]   @ Same side to move as before
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  eval: -> r0 material + piece-square score for the side to move
@  For each piece: its value (pval) plus a bonus for its square (pst),
@  added for White and subtracted for Black, then negated if Black is
@  to move. The tables are written from White's side, rank 8 first, so
@  a white piece on 0x88 square s uses entry row * 8 + column, and a
@  black piece the mirrored row (index xor 0x38).
@    r4 total    r5 pst    r6 pval    r1 square    r7 table index
@ ----------------------------------------------------------------------------
eval:
        push {r4-r7, lr}
        movs r4, #0
        adr r5, pst
        adr r6, pval
        movs r1, #0
ev_l:
        tst r1, #0x88           @ Skip the padding half of each row
        beq ev_on
        adds r1, #8
        cmp r1, #128
        bhs ev_done
ev_on:
        ldrb r2, [r11, r1]      @ r2 = piece
        cmp r2, #0
        beq ev_n
        and r3, r2, #7          @ r3 = type
        lsr r7, r1, #1          @ 0x88 square -> 0..63:
        and r7, r7, #0x38       @ row * 8
        and r0, r1, #7          @ + column
        orr r7, r7, r0
        tst r2, #8
        beq ev_w
        eor r7, r7, #0x38       @ Black: mirror the rows
ev_w:
        sub r0, r3, #1          @ Table of this type: 64 bytes each
        add r12, r5, r0, lsl #6
        ldrsb r12, [r12, r7]    @ Square bonus (signed)
        lsl r0, r0, #1
        ldrh r0, [r6, r0]       @ Piece value
        add r0, r0, r12
        tst r2, #8
        beq ev_add
        subs r4, r4, r0         @ Black piece: minus
        b ev_n
ev_add:
        adds r4, r4, r0         @ White piece: plus
ev_n:
        adds r1, #1
        b ev_l
ev_done:
        ldrb r0, [r11, #SIDE]   @ From the side to move's point of view
        cmp r0, #0
        beq ev_r
        rsbs r4, r4, #0
ev_r:
        mov r0, r4
        pop {r4-r7, pc}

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
@ pval: piece values in centipawns, P N B R Q K (the king is never taken)
pval:   .hword 100, 320, 330, 500, 900, 0
@ pchars / pcodes: the letters P N B R Q K p n b r q k and their codes
pchars: .byte 80, 78, 66, 82, 81, 75, 112, 110, 98, 114, 113, 107, 0
pcodes: .byte 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14
        .align 2
@ Piece-square tables, rank 8 first, from White's side
@ One 8 x 8 table per piece type, in the order P N B R Q K, bonuses in
@ centipawns. They push pawns forward and to the centre, bring knights
@ and bishops off the edges, put rooks on the 7th rank, and keep the
@ king tucked away behind its pawns (good for the opening and middle
@ game, where a calculator engine at this depth plays most of its moves).
pst:
@ Pawns
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte  50, 50, 50, 50, 50, 50, 50, 50
        .byte  10, 10, 20, 30, 30, 20, 10, 10
        .byte   5,  5, 10, 25, 25, 10,  5,  5
        .byte   0,  0,  0, 20, 20,  0,  0,  0
        .byte   5, -5,-10,  0,  0,-10, -5,  5
        .byte   5, 10, 10,-20,-20, 10, 10,  5
        .byte   0,  0,  0,  0,  0,  0,  0,  0

@ Knights
        .byte -50,-40,-30,-30,-30,-30,-40,-50
        .byte -40,-20,  0,  0,  0,  0,-20,-40
        .byte -30,  0, 10, 15, 15, 10,  0,-30
        .byte -30,  5, 15, 20, 20, 15,  5,-30
        .byte -30,  0, 15, 20, 20, 15,  0,-30
        .byte -30,  5, 10, 15, 15, 10,  5,-30
        .byte -40,-20,  0,  5,  5,  0,-20,-40
        .byte -50,-40,-30,-30,-30,-30,-40,-50

@ Bishops
        .byte -20,-10,-10,-10,-10,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5, 10, 10,  5,  0,-10
        .byte -10,  5,  5, 10, 10,  5,  5,-10
        .byte -10,  0, 10, 10, 10, 10,  0,-10
        .byte -10, 10, 10, 10, 10, 10, 10,-10
        .byte -10,  5,  0,  0,  0,  0,  5,-10
        .byte -20,-10,-10,-10,-10,-10,-10,-20

@ Rooks
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte   5, 10, 10, 10, 10, 10, 10,  5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte   0,  0,  0,  5,  5,  0,  0,  0

@ Queens
        .byte -20,-10,-10, -5, -5,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5,  5,  5,  5,  0,-10
        .byte  -5,  0,  5,  5,  5,  5,  0, -5
        .byte   0,  0,  5,  5,  5,  5,  0, -5
        .byte -10,  5,  5,  5,  5,  5,  0,-10
        .byte -10,  0,  5,  0,  0,  0,  0,-10
        .byte -20,-10,-10, -5, -5,-10,-10,-20

@ King
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -20,-30,-30,-40,-40,-30,-30,-20
        .byte -10,-20,-20,-20,-20,-20,-20,-10
        .byte  20, 20,  0,  0,  0,  0, 20, 20
        .byte  20, 30, 10,  0,  0, 10, 30, 20
        .ltorg
