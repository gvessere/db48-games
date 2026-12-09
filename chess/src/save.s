@ ============================================================================
@  The variables: ChessGame (an unfinished game) and ChessGames (records)
@ ============================================================================
@  ChessGame is a text: CHESS3, your side (w, b, or 2 for two players),
@  the level, the board flip (0 or 1), the date and time the game started
@  (YYYY-MM-DD HH:MM, 16 characters), the White player's name and a |,
@  the Black player's name and a |, then every move as two characters:
@  '0' plus the square number (a8 is 0, h1 is 63) for where it starts and
@  ends. Older saves are read too: CHESS2 (no date and names, the moves
@  right after the flip) and the first format (the start position, then
@  four characters like e2e4 per move).
@  ChessGames gets one record per game, see history.s.
@  Reading a variable only creates temporaries, so it is done at the start.
@  Storing one moves this code, so quit does it last, as a jump to Evaluate.
@  Texts are built in SAVEBUF in parts of up to CWMAX bytes, pushed on the
@  RPL stack and joined with +, which also only creates temporaries.
@
@  Example: a game where White played e2-e4 and Black e7-e5, level 2,
@  board not turned, Gery as White against the machine, is saved as
@      CHESS3w202026-12-04 13:56Gery|Chess level 2|dT<L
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
@    PushInteger      r0 = value: push an integer
@    PopInteger       r0 = address of a word: pop an integer into it
@  All of them may create objects in RPL memory, which is fine (see the
@  notes in head.s): only STO and PURGE are kept for the very end.
@ ============================================================================

@ ----------------------------------------------------------------------------
@  load_game: read ChessGame, if there is one, and replay its moves
@  Evaluates IFERR 'ChessGame' RCL THEN DROP END: if the variable exists
@  its text ends up on the stack, if not the stack is left as it was
@  (that is how we tell, by comparing the depth). parse_saved does the
@  rest. Sets U_SAVED if a game is in progress.
@    r4 depth before
@ ----------------------------------------------------------------------------
load_game:                      @ Load ChessGame if there is one
        push {r4, lr}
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
        bl parse_saved
lg_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  parse_saved: pop a ChessGame text from the RPL stack and load it:
@  side, level, flip, date, names and every move, each checked with
@  find_legal (a damaged text just stops at the first bad move). Also used
@  to get the game in progress back after a replay.
@  The text is read into LOADBUF, which ends where the work area's names
@  start. The moves must end up as halfwords in HIST, which starts 64
@  bytes into LOADBUF: in the CHESS2 and CHESS3 formats the moves are
@  first moved up so that they start exactly at HIST, then converted in
@  place (each pair of characters becomes a halfword at the same place,
@  load_pairs). In the first format a move takes 4 characters, so the
@  text is always ahead of the halfwords written and is read where it is.
@    r5 text length    r6 text    r7 read position    r8 from square
@ ----------------------------------------------------------------------------
parse_saved:
        push {r4-r8, lr}
        add r0, r11, #LOADBUF
        movw r1, #LOADCAP
        bl pop_into
        cmp r0, #0
        bne psv_done             @ Not a text
        ldr r5, [r11, #U_TLEN]  @ r5 = length
        movw r0, #LOADCAP
        cmp r5, r0
        bgt psv_done             @ Too long for us
        add r6, r11, #LOADBUF   @ r6 = text
        ldr r1, =STR_SAVEHDR    @ CHESS?
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
psv_hdr:
        ldrb r0, [r6, r2]       @ Compare the first 5 characters
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne psv_v1               @ Different: maybe the first format
        adds r2, #1
        cmp r2, #5
        blt psv_hdr
        cmp r5, #9              @ CHESSn + side, level, flip
        blt psv_done
        ldrb r0, [r6, #6]       @ Side, and a fresh start position
        bl side_of_char
        ldrb r0, [r6, #7]       @ Level and flip
        ldrb r1, [r6, #8]
        bl level_flip
        ldrb r0, [r6, #5]
        cmp r0, #51             @ CHESS3: date and names follow
        beq psv_v3
        bl set_game_names       @ CHESS2: the names chosen now, and
        bl set_game_date        @ dated now
        movs r7, #9             @ Moves after the flip
        b psv_moves
psv_v3:
        cmp r5, #25             @ Date and time: 16 characters
        blt psv_done
        add r0, r11, #U_GDATE
        movs r1, #0
psv_date:
        adds r2, r1, #9
        ldrb r2, [r6, r2]
        strb r2, [r0, r1]
        adds r1, #1
        cmp r1, #16
        blt psv_date
        movs r2, #0
        strb r2, [r0, r1]
        add r0, r6, #25         @ White's name, up to the |
        add r1, r11, #W_NAME
        add r2, r6, r5
        bl copy_field
        add r1, r11, #B_NAME    @ Black's name
        add r2, r6, r5
        bl copy_field
        sub r7, r0, r6          @ The moves start after them
psv_moves:
        subs r4, r5, r7         @ r4 = length of the moves
        add r0, r11, #HIST      @ Move them up to HIST
        add r1, r6, r7
        mov r2, r4
        bl move_up
        mov r0, r4              @ And replay them
        bl load_pairs
        b psv_end

@ The first format: the 70-character position text, side, level, flip,
@ 4 digits of plies dropped, then moves like e2e4. Only saves that start
@ at the start position with nothing dropped can be replayed (the new
@ history has no other starting point).
psv_v1:                          @ Older save: it must start from the
        cmp r5, #77             @ start position, with no moves dropped
        blt psv_done
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
psv_v1pos:
        ldrb r0, [r6, r2]       @ The position must be the start one
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne psv_done
        adds r2, #1
        cmp r2, #70
        blt psv_v1pos
psv_v1off:
        ldrb r0, [r6, r2]       @ Characters 73..76 must be 0000
        cmp r2, #73
        blt psv_v1next
        cmp r0, #48             @ 0000 plies dropped
        bne psv_done
psv_v1next:
        adds r2, #1
        cmp r2, #77
        blt psv_v1off
        ldrb r0, [r6, #70]      @ Side
        bl side_of_char
        ldrb r0, [r6, #71]      @ Level and flip
        ldrb r1, [r6, #72]
        bl level_flip
        bl set_game_names       @ Names chosen now, dated now
        bl set_game_date
        movs r7, #77            @ Moves: four characters each
psv_move1:
        adds r0, r7, #4
        cmp r0, r5
        bgt psv_end
        add r0, r6, r7          @ From, like e2
        bl parse_sq
        mov r8, r0
        cmp r8, #0
        blt psv_end
        add r0, r6, r7          @ To, like e4
        adds r0, #2
        bl parse_sq
        cmp r0, #0
        blt psv_end
        orr r0, r8, r0, lsl #7
        bl load_move
        cmp r0, #0
        beq psv_end
        adds r7, #4
        b psv_move1
psv_end:
        bl game_status          @ Status of the position reached,
        bl unfinished           @ and is the game still going?
psv_done:
        pop {r4-r8, pc}

@ copy_field: r0 = text, r1 = destination, r2 = end of the text: copy up
@ to the next | (at most 15 characters are kept, then a zero)
@ -> r0 = just after the | (or the end of the text)
copy_field:
        push {r4, lr}
        movs r4, #0             @ Characters kept
cf_loop:
        cmp r0, r2
        bhs cf_end
        ldrb r3, [r0], #1
        cmp r3, #124            @ |
        beq cf_end
        cmp r4, #15
        bge cf_loop
        strb r3, [r1, r4]
        adds r4, #1
        b cf_loop
cf_end:
        movs r3, #0
        strb r3, [r1, r4]
        pop {r4, pc}

@ move_up: r0 = destination, r1 = source, r2 = count, destination at or
@ above the source: copy the bytes, the last one first, so that the
@ overlap is safe
move_up:
        cmp r2, #0
        it le
        bxle lr
mu_loop:
        subs r2, #1
        ldrb r3, [r1, r2]
        strb r3, [r0, r2]
        bne mu_loop
        bx lr

@ ----------------------------------------------------------------------------
@  load_pairs: r0 = length: the moves at HIST, two characters each ('0' +
@  square of the start, then of the end), replayed from the position on
@  the board. Each legal move is made and kept as a halfword at HIST + 2n,
@  which is where its two characters were, so the text is converted in
@  place. Stops at the first character pair that is not a legal move.
@    r4 read position    r5 length    r6 from square
@ ----------------------------------------------------------------------------
load_pairs:
        push {r4-r6, lr}
        mov r5, r0
        movs r4, #0
lpr_loop:
        adds r0, r4, #2         @ A whole move left?
        cmp r0, r5
        bgt lpr_done
        add r1, r11, #HIST      @ From: character - '0' = square 0..63
        ldrb r0, [r1, r4]
        subs r0, #48
        cmp r0, #63
        bhi lpr_done            @ (unsigned: also below '0')
        bl to88
        mov r6, r0
        add r1, r11, #HIST      @ To
        adds r2, r4, #1
        ldrb r0, [r1, r2]
        subs r0, #48
        cmp r0, #63
        bhi lpr_done
        bl to88
        orr r0, r6, r0, lsl #7  @ Move = from | to << 7
        bl load_move            @ Play it if legal (writes HIST + r4)
        cmp r0, #0
        beq lpr_done
        adds r4, #2
        b lpr_loop
lpr_done:
        pop {r4-r6, pc}
        .ltorg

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
@ ignoring a level outside 1..10 (level 10 is written ':', the character
@ after 9)
level_flip:                     @ r0 = level digit, r1 = flip digit
        subs r0, #48
        cmp r0, #1
        blt lf_flip
        cmp r0, #10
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
@  ChessGame text and game records
@ ----------------------------------------------------------------------------

@ build_save: push the ChessGame text for the current game -> r0 = 0
@ (format at the top of this file). main_quit then stores it.
@    r4 plies    r5 ply    r6 move
build_save:                     @ Push the ChessGame text -> r0 = 0
        push {r4-r6, lr}
        bl cw_begin
        ldr r0, =STR_SAVEHDR    @ CHESS3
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
        ldr r0, [r11, #U_LEVEL] @ Level digit (':' for 10)
        adds r0, #48
        bl cw_char
        ldr r0, [r11, #U_FLIP]  @ Flip digit
        adds r0, #48
        bl cw_char
        add r0, r11, #U_GDATE   @ Date and time
        bl cw_text
        add r0, r11, #W_NAME    @ Names, each followed by |
        bl cw_text
        movs r0, #124
        bl cw_char
        add r0, r11, #B_NAME
        bl cw_text
        movs r0, #124
        bl cw_char
        bl cw_moves             @ The moves
        bl cw_end
        pop {r4-r6, pc}

@ cw_moves: add every move of the history, two characters each
cw_moves:
        push {r4-r6, lr}
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
cwm_loop:
        cmp r5, r4
        bge cwm_done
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
        b cwm_loop
cwm_done:
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  log_game: record the current game (nothing for a game without moves)
@  Pushes the five texts of the record (date and time, White, Black,
@  result, moves), makes them a list with 5 ToList, and adds it to the
@  list of records waiting on the stack: the first game of the run makes
@  that list (1 ToList), the next ones are added to it (1 ToList +).
@  main_quit adds the waiting list to ChessGames.
@    r4 depth before
@ ----------------------------------------------------------------------------
log_game:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0              @ No moves: nothing to record
        beq lgm_done
        rpl Depth
        mov r4, r0
        add r0, r11, #U_GDATE   @ Date and time
        bl push_cstr
        add r0, r11, #W_NAME    @ Players
        bl push_cstr
        add r0, r11, #B_NAME
        bl push_cstr
        ldr r1, [r11, #U_STATUS] @ Result
        ldr r0, =STR_UNFIN      @ Left unfinished: *
        cmp r1, #2
        blt lgm_res
        ldr r0, =STR_DRAWN      @ 3 to 6 (stalemate, too long,
                                @ repetition, fifty moves): a draw
        bne lgm_res
        ldrb r2, [r11, #SIDE]   @ Mate: the side to move lost
        ldr r0, =STR_WWON
        cmp r2, #0
        it eq
        ldreq r0, =STR_BWON
lgm_res:
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bl push_cstr
        bl cw_begin             @ Moves
        bl cw_moves
        bl cw_end
        rpl Depth               @ All five there?
        sub r0, r0, r4
        cmp r0, #5
        bne lgm_done            @ (no memory: give up on this record)
        ldr r0, =SRC_LOG1       @ The first record of this run,
        movs r1, #SRC_LOG1_END - SRC_LOG1
        ldr r2, [r11, #U_GLIST]
        cmp r2, #0
        beq lgm_eval
        ldr r0, =SRC_LOGN       @ or one more
        movs r1, #SRC_LOGN_END - SRC_LOGN
lgm_eval:
        ldr r2, [r11, #U_BASE]
        add r0, r2
        rpl Evaluate
        ldr r0, [r11, #U_LOGN]
        adds r0, #1
        str r0, [r11, #U_LOGN]
        movs r0, #1             @ The list is on the stack now
        str r0, [r11, #U_GLIST]
lgm_done:
        pop {r4, pc}
        .ltorg

@ RPL commands run by Evaluate. Each has an _END label so that the
@ length is END - start (they are not zero-terminated).
@ SRC_LOAD: recall ChessGame, or nothing if it does not exist
SRC_LOAD:       .ascii "IFERR 'ChessGame' RCL THEN DROP END"
SRC_LOAD_END:
@ SRC_LOG1, SRC_LOGN: make a record of the five texts on the stack, and
@ start the list of new records with it, or add it to that list
SRC_LOG1:       .ascii "5 ToList 1 ToList"
SRC_LOG1_END:
SRC_LOGN:       .ascii "5 ToList 1 ToList +"
SRC_LOGN_END:
@ SRC_QUIT: the last thing the program does (see main_quit). The stack
@ holds L (new records or 0), P (players or 0) and G (game text or 0).
@ G: store it in ChessGame, or 0: purge ChessGame (if there is one).
@ P: store it in ChessPlayers, or 0: nothing.
@ L: add it to ChessGames (oldest first), or create it, or 0: nothing.
@ If ChessGames exists, RCL SWAP + makes old + new. If not, the error
@ puts the name back on the stack, DROP removes it and the new records
@ are stored alone.
SRC_QUIT:       .ascii "IF DUP 0 == THEN DROP IFERR 'ChessGame' PURGE THEN DROP END "
                .ascii "ELSE 'ChessGame' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE 'ChessPlayers' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE "
                .asciz "IFERR 'ChessGames' RCL SWAP + THEN DROP END 'ChessGames' STO END"
@ SRC_QUITR: the same, but after a resume L holds every game and simply
@ becomes ChessGames
SRC_QUITR:      .ascii "IF DUP 0 == THEN DROP IFERR 'ChessGame' PURGE THEN DROP END "
                .ascii "ELSE 'ChessGame' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE 'ChessPlayers' STO END "
                .asciz "IF DUP 0 == THEN DROP ELSE 'ChessGames' STO END"
SRC_PLUS:       .ascii "+"
@ Header of the ChessGame text
STR_SAVEHDR:    .asciz "CHESS3"
@ Title screen lines when a game is waiting
STR_CONTINUE:   .asciz "ENTER  continue"
STR_NEWGAME:    .asciz "F1  new game"
@ Results in the records
STR_WWON:       .asciz "1-0"
STR_BWON:       .asciz "0-1"
STR_DRAWN:      .asciz "1/2-1/2"
STR_UNFIN:      .asciz "*"
        .align 2
