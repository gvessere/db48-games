@ ============================================================================
@  The variables: ChessGame (an unfinished game) and ChessLog (all games)
@ ============================================================================
@  ChessGame is CHESS2, your side (w, b, or 2 for two players), the level,
@  the board flip (0 or 1), then every move as two characters: '0' plus
@  the square number (a8 is 0, h1 is 63) for where it starts and ends.
@  Older saves (the start position, then four characters like e2e4 per
@  move) are read too.
@  ChessLog gets one entry per game: who played and the result, then the
@  moves, like 1. e2-e4 e7-e5 2. Ng1-f3 Nb8-c6
@  Reading a variable only creates temporaries, so it is done at the start.
@  Storing one moves this code, so quit does it last, as a jump to Evaluate.
@  Texts are built in SAVEBUF in parts of up to CWMAX bytes, pushed on the
@  RPL stack and joined with +, which also only creates temporaries.
@
@  Example: a game where White played e2-e4 and Black e7-e5, level 2,
@  board not turned, you as White, is saved as
@      CHESS2w20dT<L
@  because e2 is square 52, written as character '0' + 52 = d, e4 is 36
@  (T), e7 is 12 (<) and e5 is 28 (L).
@  Each square is one character from '0' (a8) to 'o' (h1), so a whole
@  600-ply game takes about 1.2 KB.
@
@  Talking to DB48x: the rpl pseudo-instruction calls a service of the
@  native API table (r9). The ones used here:
@    Depth            -> r0 = number of objects on the RPL stack
@    Evaluate         r0 = RPL source text, r1 = its length: run it,
@                     -> r0 = 0 if it worked
@    PushText         r0 = bytes, r1 = length: push a text object
@    PopText          r0 = buffer, r1 = address of its size (updated with
@                     the length read): pop a text object into the buffer
@  All of them may create objects in RPL memory, which is fine (see the
@  notes in head.s): only STO and PURGE are kept for the very end.
@ ============================================================================

@ ----------------------------------------------------------------------------
@  load_game: read ChessGame, if there is one, and replay its moves
@  Evaluates IFERR 'ChessGame' RCL THEN DROP END: if the variable exists
@  its text ends up on the stack, if not the stack is left as it was
@  (that is how we tell, by comparing the depth). The text is popped
@  into the history area, 8 bytes before HIST: each move read (2 or 4
@  characters) is written as a 2-byte halfword at HIST + 2 * n, which is
@  always behind the characters still to be read, so text and history
@  can share the space.
@  Every move is checked with find_legal: a damaged text just stops the
@  replay at the first bad move. Sets U_SAVED if a game is in progress.
@    r4 depth before    r5 text length    r6 text    r7 read position
@    r8 from square while reading a move
@ ----------------------------------------------------------------------------
load_game:                      @ Load ChessGame if there is one
        push {r4-r8, lr}
        movs r0, #0
        str r0, [r11, #U_SAVED]
        rpl Depth
        mov r4, r0              @ r4 = stack depth before
        ldr r0, =SRC_LOAD
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #SRC_LOAD_END - SRC_LOAD
        rpl Evaluate
        cmp r0, #0
        bne lg_done             @ Some error: no game
        rpl Depth               @ Nothing new on the stack: no game
        cmp r0, r4
        ble lg_done
        movw r0, #WORK - HIST + 8 @ Room from HIST - 8 to the end of WORK
        str r0, [r11, #U_TLEN]  @ Read into the history area: each move
        add r0, r11, #HIST - 8  @ is stored behind the place it is read
        add r1, r11, #U_TLEN
        rpl PopText
        cmp r0, #0
        bne lg_done             @ Not a text, or too long
        ldr r5, [r11, #U_TLEN]  @ r5 = length
        movw r0, #WORK - HIST + 8
        cmp r5, r0
        bgt lg_done
        add r6, r11, #HIST - 8  @ r6 = text
        ldr r1, =STR_SAVEHDR    @ CHESS2?
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
lg_hdr:
        ldrb r0, [r6, r2]       @ Compare the first 6 characters
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne lg_v1               @ Different: maybe the older format
        adds r2, #1
        cmp r2, #6
        blt lg_hdr

        cmp r5, #9              @ CHESS2 + side, level, flip
        blt lg_done
        ldrb r0, [r6, #6]       @ Side, and a fresh start position
        bl side_of_char
        ldrb r0, [r6, #7]       @ Level and flip
        ldrb r1, [r6, #8]
        bl level_flip
        movs r7, #9             @ Moves: two characters each
lg_move2:
        adds r0, r7, #2         @ A whole move left in the text?
        cmp r0, r5
        bgt lg_end
        ldrb r0, [r6, r7]       @ From: character - '0' = square 0..63
        subs r0, #48
        cmp r0, #63
        bhi lg_end              @ (unsigned: also below '0')
        bl to88
        mov r8, r0
        adds r0, r7, #1         @ To
        ldrb r0, [r6, r0]
        subs r0, #48
        cmp r0, #63
        bhi lg_end
        bl to88
        orr r0, r8, r0, lsl #7  @ Move = from | to << 7
        bl load_move            @ Play it if legal
        cmp r0, #0
        beq lg_end
        adds r7, #2
        b lg_move2

@ The older format (version 1): the 70-character position text, side,
@ level, flip, 4 digits of plies dropped, then moves like e2e4. Only
@ saves that start at the start position with nothing dropped can be
@ replayed (the new history has no other starting point).
lg_v1:                          @ Older save: it must start from the
        cmp r5, #77             @ start position, with no moves dropped
        blt lg_done
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
lg_v1pos:
        ldrb r0, [r6, r2]       @ The position must be the start one
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne lg_done
        adds r2, #1
        cmp r2, #70
        blt lg_v1pos
lg_v1off:
        ldrb r0, [r6, r2]       @ Characters 73..76 must be 0000
        cmp r2, #73
        blt lg_v1next
        cmp r0, #48             @ 0000 plies dropped
        bne lg_done
lg_v1next:
        adds r2, #1
        cmp r2, #77
        blt lg_v1off
        ldrb r0, [r6, #70]      @ Side
        bl side_of_char
        ldrb r0, [r6, #71]      @ Level and flip
        ldrb r1, [r6, #72]
        bl level_flip
        movs r7, #77            @ Moves: four characters each
lg_move1:
        adds r0, r7, #4
        cmp r0, r5
        bgt lg_end
        add r0, r6, r7          @ From, like e2
        bl parse_sq
        mov r8, r0
        cmp r8, #0
        blt lg_end
        add r0, r6, r7          @ To, like e4
        adds r0, #2
        bl parse_sq
        cmp r0, #0
        blt lg_end
        orr r0, r8, r0, lsl #7
        bl load_move
        cmp r0, #0
        beq lg_end
        adds r7, #4
        b lg_move1
lg_end:
        bl game_status          @ Status of the position reached,
        bl unfinished           @ and is the game still going?
lg_done:
        pop {r4-r8, pc}

@ side_of_char: r0 = w, b or 2 (two players): set the side, then a fresh
@ game from the start position for the moves to be replayed on
side_of_char:                   @ r0 = w, b or 2: set the side and start
        push {r4, lr}           @ a game from the start position
        movs r1, #0             @ w (or anything else): White
        cmp r0, #98             @ b
        it eq
        moveq r1, #8
        cmp r0, #50             @ 2
        it eq
        moveq r1, #16
        str r1, [r11, #U_HUMAN]
        str r1, [r11, #U_NEWSIDE]
        bl start_position
        bl reset_state
        pop {r4, pc}

@ level_flip: r0 = level digit, r1 = flip digit (characters): set them,
@ ignoring a level outside 1..5
level_flip:                     @ r0 = level digit, r1 = flip digit
        subs r0, #48
        cmp r0, #1
        blt lf_flip
        cmp r0, #5
        bgt lf_flip
        str r0, [r11, #U_LEVEL]
lf_flip:
        subs r1, #48
        and r1, r1, #1
        str r1, [r11, #U_FLIP]
        bx lr

@ load_move: r0 = move: if it is legal here and the history has room,
@ play it and add it to the history -> r0 = 1, else r0 = 0
load_move:                      @ r0 = move: play it if it is legal and
        push {r4, lr}           @ the history has room -> r0 = 0 if not
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        bge lm_no
        bl find_legal
        cmp r0, #0
        beq lm_no
        mov r4, r0
        bl make
        ldr r0, [r11, #U_NHIST]
        add r1, r11, #HIST
        strh r4, [r1, r0, lsl #1]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        str r4, [r11, #U_LAST]
        movs r0, #1
        pop {r4, pc}
lm_no:
        movs r0, #0
        pop {r4, pc}

@ parse_sq: r0 = address of two characters like e2 -> r0 = 0x88 square,
@ or -1 if they are not a square
parse_sq:                       @ r0 = text like e2 -> r0 = 0x88 square,
        ldrb r1, [r0]           @ -1 if it is not a square
        subs r1, #97            @ File a..h -> 0..7
        cmp r1, #7
        bhi ps_bad
        ldrb r2, [r0, #1]
        rsb r2, r2, #56         @ Row: '8' is 0
        cmp r2, #7
        bhi ps_bad
        orr r0, r1, r2, lsl #4
        bx lr
ps_bad:
        mvn r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  find_legal: r0 = move -> r0 = the move if it is legal in the current
@  position, 0 if not. Looks for it among the generated moves, then
@  checks that it does not leave the king in check.
@    r4 scan pointer    r5 end of the list    r6 result    r7 undo
@    r8 the move looked for
@ ----------------------------------------------------------------------------
find_legal:                     @ r0 = move -> r0 = move if legal, else 0
        push {r4-r8, lr}
        mov r8, r0
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        movs r6, #0             @ Not found yet
fl_loop:
        cmp r4, r5
        bhs fl_done
        ldrh r0, [r4]
        adds r4, #2
        cmp r0, r8
        bne fl_loop
        bl make                 @ Found: try it
        mov r7, r0
        bl illegal_check
        mov r6, r0
        mov r0, r8
        mov r1, r7
        bl unmake
        cmp r6, #0
        ite eq
        moveq r6, r8            @ King safe: legal
        movne r6, #0
fl_done:
        mov r0, r6
        pop {r4-r8, pc}

@ unfinished: U_SAVED = 1 if a game is in progress (at least one move
@ played and not over), 0 otherwise
unfinished:                     @ U_SAVED = 1 if a game is in progress
        movs r2, #0
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge uf_set              @ Over (mate, stalemate, too long)
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0
        it ne
        movne r2, #1
uf_set:
        str r2, [r11, #U_SAVED]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  Building a text on the RPL stack
@ ----------------------------------------------------------------------------
@  A text can be longer than any buffer we have (a long game log), so
@  it is built in pieces: characters go into SAVEBUF, and every CWMAX
@  bytes the piece is pushed with PushText. From the second piece on,
@  the new piece is joined to the previous one with + (Evaluate), so at
@  any time there is just one partial text on the stack. cw_end pushes
@  the last piece and leaves the whole text on the stack.
@  U_CWPOS = bytes in SAVEBUF, U_CWN = pieces pushed so far.
@  Only used when no search is running (SAVEBUF shares MOVES).

@ cw_begin: start a new text
cw_begin:
        movs r0, #0
        str r0, [r11, #U_CWPOS]
        str r0, [r11, #U_CWN]
        bx lr

@ cw_char: r0 = character to add (pushes the piece when full)
cw_char:                        @ r0 = character to add
        push {r4, lr}
        ldr r1, [r11, #U_CWPOS]
        add r2, r11, #SAVEBUF
        strb r0, [r2, r1]
        adds r1, #1
        str r1, [r11, #U_CWPOS]
        cmp r1, #CWMAX
        blt cwc_done
        bl cw_flush
cwc_done:
        pop {r4, pc}

@ cw_text: r0 = address of a zero-terminated text to add
cw_text:                        @ r0 = address of a text ending with 0
        push {r4, lr}
        mov r4, r0
cwt_loop:
        ldrb r0, [r4], #1
        cmp r0, #0
        beq cwt_done
        bl cw_char
        b cwt_loop
cwt_done:
        pop {r4, pc}

@ cw_label: like cw_text, for a text in the program (label offset)
cw_label:                       @ r0 = label of a text ending with 0
        ldr r1, [r11, #U_BASE]
        add r0, r1
        b cw_text

@ cw_flush: push the piece in SAVEBUF (if any) and join it on
cw_flush:                       @ Push what is in SAVEBUF, and join it to
        push {r4, lr}           @ the part pushed before
        ldr r1, [r11, #U_CWPOS] @ r1 = length
        cmp r1, #0
        beq cwf_done            @ Nothing to push
        add r0, r11, #SAVEBUF
        rpl PushText
        ldr r0, [r11, #U_CWN]
        cmp r0, #0
        beq cwf_first           @ First piece: nothing to join to
        bl eval_plus
cwf_first:
        ldr r0, [r11, #U_CWN]
        adds r0, #1
        str r0, [r11, #U_CWN]
        movs r0, #0             @ SAVEBUF is empty again
        str r0, [r11, #U_CWPOS]
cwf_done:
        pop {r4, pc}

@ cw_end: finish the text: it is then on the RPL stack (an empty text
@ if nothing was written) -> r0 = 0
cw_end:                         @ The text is now on the RPL stack
        push {r4, lr}
        bl cw_flush
        ldr r0, [r11, #U_CWN]
        cmp r0, #0
        bne cwe_done
        add r0, r11, #SAVEBUF   @ Nothing written: an empty text
        movs r1, #0
        rpl PushText
cwe_done:
        movs r0, #0
        pop {r4, pc}

@ eval_plus: evaluate + : joins the two texts on top of the RPL stack
eval_plus:                      @ Join the two texts on the stack
        push {r4, lr}
        ldr r0, =SRC_PLUS
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #1             @ One character
        rpl Evaluate
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  ChessGame and ChessLog texts
@ ----------------------------------------------------------------------------

@ build_save: push the ChessGame text for the current game -> r0 = 0
@ (format at the top of this file). main_quit then stores it.
@    r4 plies    r5 ply    r6 move
build_save:                     @ Push the ChessGame text -> r0 = 0
        push {r4-r6, lr}
        bl cw_begin
        ldr r0, =STR_SAVEHDR    @ CHESS2
        bl cw_label
        ldr r1, [r11, #U_HUMAN] @ Side: w, b or 2
        movs r0, #119           @ w
        cmp r1, #8
        it eq
        moveq r0, #98           @ b
        cmp r1, #16
        it eq
        moveq r0, #50           @ 2
        bl cw_char
        ldr r0, [r11, #U_LEVEL] @ Level digit
        adds r0, #48
        bl cw_char
        ldr r0, [r11, #U_FLIP]  @ Flip digit
        adds r0, #48
        bl cw_char
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
bs_mv:
        cmp r5, r4
        bge bs_done
        add r0, r11, #HIST
        ldrh r6, [r0, r5, lsl #1]
        and r0, r6, #0x7F       @ From: '0' + square 0..63
        bl from88
        adds r0, #48
        bl cw_char
        lsr r0, r6, #7          @ To
        bl from88
        adds r0, #48
        bl cw_char
        adds r5, #1
        b bs_mv
bs_done:
        bl cw_end
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  log_game: add the current game to the ChessLog text waiting on the
@  RPL stack (nothing for a game without moves). The first game logged
@  in this run starts the text, later ones are joined to it with +, and
@  U_LOGN says that a text is waiting. At quit, main_quit adds it to the
@  ChessLog variable (or creates it).
@  An entry looks like:
@    White: You  Black: Chess level 2  Result: 1-0
@    1. e2-e4 e7-e5 2. Ng1-f3 Nb8-c6 ... (6 full moves per line)
@    (blank line)
@  The moves are written by replaying the game from the start with
@  entry_step, which gives the piece, capture and check of each move.
@    r4 side, then plies    r5 ply
@ ----------------------------------------------------------------------------
log_game:                       @ Add the game to the ChessLog text that
        push {r4-r8, lr}        @ waits on the RPL stack
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0              @ No moves: nothing to log
        beq lgm_done
        bl cw_begin
        ldr r4, [r11, #U_HUMAN] @ Who played
        cmp r4, #16
        bne lgm_vs
        ldr r0, =STR_LOG2P
        bl cw_label
        b lgm_result
lgm_vs:
        ldr r0, =STR_LOGW       @ White: You  Black: Chess level 2
        bl cw_label
        cmp r4, #0
        bne lgm_wchess
        ldr r0, =STR_LOGYOU     @ You played White
        bl cw_label
        ldr r0, =STR_LOGB
        bl cw_label
        bl log_chess
        b lgm_result
lgm_wchess:
        bl log_chess            @ You played Black
        ldr r0, =STR_LOGB
        bl cw_label
        ldr r0, =STR_LOGYOU
        bl cw_label
lgm_result:
        ldr r0, =STR_LOGRES     @   Result: 1-0
        bl cw_label
        ldr r1, [r11, #U_STATUS]
        ldr r0, =STR_UNFIN      @ Left unfinished
        cmp r1, #2
        blt lgm_res
        ldr r0, =STR_DRAWN      @ 3 stalemate, 4 too long: a draw
        bne lgm_res
        ldrb r2, [r11, #SIDE]   @ Mate: the side to move lost
        ldr r0, =STR_WWON
        cmp r2, #0
        it eq
        ldreq r0, =STR_BWON
lgm_res:
        bl cw_label
        movs r0, #10            @ New line
        bl cw_char

        movs r0, #0             @ The moves, replayed from the start
        bl goto_ply
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
lgm_mv:
        cmp r5, r4
        bge lgm_end
        tst r5, #1
        bne lgm_black           @ Black's move: no number before it
        cmp r5, #0              @ A new line every 6 full moves
        beq lgm_num             @ (nothing before the very first)
        movs r0, #12
        udiv r1, r5, r0         @ r1 = ply mod 12
        mls r1, r1, r0, r5
        movs r0, #32            @ space,
        cmp r1, #0
        it eq
        moveq r0, #10           @ or new line every 12 plies
        bl cw_char
lgm_num:
        add r0, r11, #U_BUF     @ 12.
        lsr r1, r5, #1
        adds r1, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        add r0, r11, #U_BUF
        bl cw_text
lgm_black:
        movs r0, #32            @ space, then the move
        bl cw_char
        mov r0, r5
        bl entry_step
        mov r1, r0
        add r0, r11, #U_BUF
        bl put_move
        add r0, r11, #U_BUF
        bl cw_text
        adds r5, #1
        b lgm_mv
lgm_end:
        movs r0, #10            @ End the last line, and a blank line
        bl cw_char              @ between games
        movs r0, #10
        bl cw_char
        bl cw_end
        ldr r0, [r11, #U_LOGN]  @ Join it to the games logged before
        cmp r0, #0
        beq lgm_first
        bl eval_plus
lgm_first:
        movs r0, #1
        str r0, [r11, #U_LOGN]
lgm_done:
        pop {r4-r8, pc}

@ log_chess: add Chess level N (the machine's name in the log)
log_chess:                      @ Chess level 2
        push {r4, lr}
        ldr r0, =STR_LOGCHESS
        bl cw_label
        ldr r0, [r11, #U_LEVEL]
        adds r0, #48
        bl cw_char
        pop {r4, pc}
        .ltorg

@ RPL commands run by Evaluate. Each has an _END label so that the
@ length is END - start (they are not zero-terminated).
@ SRC_LOAD: recall ChessGame, or nothing if it does not exist
SRC_LOAD:       .ascii "IFERR 'ChessGame' RCL THEN DROP END"
SRC_LOAD_END:
@ SRC_SAVE: store the text on the stack in ChessGame
SRC_SAVE:       .ascii "'ChessGame' STO"
SRC_SAVE_END:
@ SRC_SAVELOG: the stack holds the log text (level 2) and the game text
@ (level 1). Store the game, then add the log to ChessLog: if ChessLog
@ exists, recall it, swap and join (old text first), otherwise the
@ IFERR drops the error and the new text is stored on its own.
SRC_SAVELOG:    .ascii "'ChessGame' STO IFERR 'ChessLog' RCL SWAP + THEN DROP END 'ChessLog' STO"
SRC_SAVELOG_END:
@ SRC_PURGE: no unfinished game: remove ChessGame (if there is one)
SRC_PURGE:      .ascii "IFERR 'ChessGame' PURGE THEN DROP END"
SRC_PURGE_END:
@ SRC_PURGELOG: the same, and add the log text on the stack to ChessLog
SRC_PURGELOG:   .ascii "IFERR 'ChessGame' PURGE THEN DROP END IFERR 'ChessLog' RCL SWAP + THEN DROP END 'ChessLog' STO"
SRC_PURGELOG_END:
SRC_PLUS:       .ascii "+"
@ Header of the ChessGame text
STR_SAVEHDR:    .asciz "CHESS2"
@ Title screen lines when a game is waiting
STR_CONTINUE:   .asciz "ENTER   continue your game"
STR_NEWGAME:    .asciz "F1      start a new game"
@ Pieces of the ChessLog header line
STR_LOG2P:      .asciz "White and Black: two players"
STR_LOGW:       .asciz "White: "
STR_LOGB:       .asciz "  Black: "
STR_LOGYOU:     .asciz "You"
STR_LOGCHESS:   .asciz "Chess level "
STR_LOGRES:     .asciz "  Result: "
STR_WWON:       .asciz "1-0"
STR_BWON:       .asciz "0-1"
STR_DRAWN:      .asciz "1/2-1/2"
STR_UNFIN:      .asciz "* (unfinished)"
        .align 2
