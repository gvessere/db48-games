@ ============================================================================
@  The game: start, moves, history, the machine's turn
@ ============================================================================
app_main:
        push {r4, lr}
        ldr r0, [r11, #U_TMP]   @ (the scratch object's first byte: where
        str r0, [r11, #U_RAWSCR] @ sys_quit writes Go9Data)
        ldr r0, [r11, #U_SCR]   @ Where things are in the scratch memory
        add r0, r0, #FBSIZE
        str r0, [r11, #U_ROOT]
        add r0, r0, #2048
        str r0, [r11, #U_SIM]
        add r0, r0, #2048
        str r0, [r11, #U_TEST]
        add r0, r0, #2048
        str r0, [r11, #U_OWN]
        add r0, r0, #244
        str r0, [r11, #U_AMAF]
        add r0, r0, #124
        str r0, [r11, #U_HHASH]
        addw r0, r0, #4 * HISTMAX + 8
        str r0, [r11, #U_RECS]
        add r0, r0, #RECCAP
        str r0, [r11, #U_KEEPBUF]
        add r0, r0, #400
        str r0, [r11, #U_ELOG]
        addw r0, r0, #ELN * ELSZ
        str r0, [r11, #U_PATTAB]
        add r0, r0, #8192
        str r0, [r11, #U_TREE]
        ldr r1, [r11, #U_SCR]   @ Nodes that fit in the rest (at most
        ldr r2, [r11, #U_SCRLEN] @ 65000: numbers are halfwords)
        add r1, r2
        subs r1, r1, r0
        movs r2, #NDSIZE
        udiv r1, r1, r2
        subs r1, #1
        str r1, [r11, #U_MAXND]
        bl make_patterns
        bl rnd_seed
        movs r0, #3
        str r0, [r11, #U_LEVEL]
        movs r0, #5
        str r0, [r11, #U_HLEVEL]
        movs r0, #1
        str r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl load_data            @ Go9Data: players, records, the game
        bl players_default
am_title:
        bl title_screen         @ 0 quit, 1 new game, 2 continue
        cmp r0, #0
        beq am_quit
        cmp r0, #2
        beq am_play
        ldr r0, [r11, #U_SAVED] @ The unfinished game goes to the records
        cmp r0, #0
        it ne
        blne log_game
        bl new_game
am_play:
        bl game
        bl unfinished
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        bne am_title
        bl log_game             @ A finished one too
        b am_title
am_quit:
        pop {r4, pc}

@ new_game: a fresh game for the side and players chosen, dated now
new_game:
        push {r4, lr}
        ldr r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl empty_board
        movs r0, #0
        str r0, [r11, #U_HTOP]
        movs r0, #60            @ The cursor, in the middle
        str r0, [r11, #U_CUR]
        bl set_game_names
        bl set_game_date
        pop {r4, pc}

@ empty_board: no stones, no moves
empty_board:
        push {r4, r10, r11, lr}
        ldr r10, [r11, #U_ROOT]
        bl st_init
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_STATUS]
        str r0, [r11, #U_SHOWOWN]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_MSCROLL]
        str r0, [r11, #U_EXITARM]
        ldr r1, [r11, #U_HHASH]
        str r0, [r1]
        pop {r4, r10, r11, pc}

@ side_to_move: -> r0 = 1 Black, 2 White
side_to_move:
        ldr r0, [r11, #U_NHIST]
        and r0, r0, #1
        adds r0, #1
        bx lr

@ may_play: r0 = p, a point -> r0 = 1 if the side to move can play there
may_play:
        push {r4, r5, r10, r11, lr}
        lsl r4, r0, #4
        ldr r10, [r11, #U_ROOT]
        ldrb r0, [r10, r4]
        cmp r0, #0
        bne mp_no
        bl side_to_move
        mov r5, r0
        mov r1, r0
        mov r0, r4
        bl legal
        cmp r0, #0
        beq mp_no
        mov r0, r4
        mov r1, r5
        bl superko
        eor r0, r0, #1
        pop {r4, r5, r10, r11, pc}
mp_no:
        movs r0, #0
        pop {r4, r5, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  do_move: r0 = p, 0 (pass) or RESIGN: the side to move does it (it must be
@  allowed): board, history, positions, status. -> r0 = stones captured
@    r4 the move    r5 colour    r6 captured
@ ----------------------------------------------------------------------------
do_move:
        push {r4-r6, r10, r11, lr}
        mov r4, r0
        bl side_to_move
        mov r5, r0
        movs r6, #0
        ldr r10, [r11, #U_ROOT]
        ldr r0, [r11, #U_NHIST] @ In the history. Another move than the one
        addw r1, r11, #HIST     @ that was there: nothing to redo any more
        ldrb r2, [r1, r0]
        strb r4, [r1, r0]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_HTOP]
        cmp r2, r4
        it ne
        movne r1, r0
        cmp r1, r0
        it lt
        movlt r1, r0
        str r1, [r11, #U_HTOP]
        cmp r4, #RESIGN
        beq dm_resign
        cmp r4, #0
        beq dm_pass
        lsl r0, r4, #4
        mov r1, r5
        bl play
        mov r6, r0
        b dm_hash
dm_resign:
        movs r0, #2
        str r0, [r11, #U_STATUS]
        b dm_done
dm_pass:
        str r4, [r10, #S_LASTP]
        str r4, [r10, #S_KO]
        ldr r0, [r10, #S_PASSES]
        adds r0, #1
        str r0, [r10, #S_PASSES]
        cmp r0, #2
        itt ge
        movge r0, #1
        strge r0, [r11, #U_STATUS]
dm_hash:
        bl state_hash
        ldr r1, [r11, #U_HHASH]
        ldr r2, [r11, #U_NHIST]
        str r0, [r1, r2, lsl #2]
        cmp r2, #HISTMAX
        itt ge
        movge r0, #3
        strge r0, [r11, #U_STATUS]
dm_done:
        mov r0, r6
        pop {r4-r6, r10, r11, pc}

@ goto_ply: r0 = n: the position after the first n moves of the history
goto_ply:
        push {r4, r5, lr}
        mov r4, r0
        bl empty_board
gt_loop:
        ldr r0, [r11, #U_NHIST]
        cmp r0, r4
        bge gt_done
        addw r1, r11, #HIST
        ldrb r0, [r1, r0]
        bl do_move
        b gt_loop
gt_done:
        bl game_over_score
        pop {r4, r5, pc}

@ unfinished: U_SAVED = 1 if there are moves and the game is not over
unfinished:
        movs r1, #0
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        bne uf_set
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0
        it ne
        movne r1, #1
uf_set:
        str r1, [r11, #U_SAVED]
        bx lr

@ last_move: -> r0 = the last move's point, 0 if none
last_move:
        ldr r1, [r11, #U_NHIST]
        cmp r1, #0
        beq la_none
        subs r1, #1
        addw r0, r11, #HIST
        ldrb r0, [r0, r1]
        cmp r0, #RESIGN
        it ne
        bxne lr
la_none:
        movs r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  game_over_score: when two passes ended the game (or it is too long):
@  who has what (estimate), and U_SCORE; shown on the board
@ ----------------------------------------------------------------------------
game_over_score:
        push {r4, lr}
        ldr r0, [r11, #U_STATUS]
        cmp r0, #1
        it ne
        cmpne r0, #3
        bne go_done
        mov r0, #400
        bl estimate
        bl settle
        str r0, [r11, #U_SCORE]
        movs r0, #1
        str r0, [r11, #U_SHOWOWN]
go_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  settle: the final count, from OWN: a group whose points mostly end up
@  the other's is dead, and taken off; then an empty region that touches one
@  colour only belongs to it. OWN becomes +-400, or 0 for nobody's points.
@  -> r0 = Black - White
@    r4 board    r5 point    r6 marks (in AMAF): the colours a point is, or
@    its region touches (1 Black, 2 White)    r7 OWN    r8 changes, count
@ ----------------------------------------------------------------------------
settle:
        push {r4-r8, lr}
        ldr r4, [r11, #U_ROOT]
        ldr r6, [r11, #U_AMAF]
        ldr r7, [r11, #U_OWN]
        movs r5, #0
se_point:
        lsl r0, r5, #4
        ldrb r2, [r4, r0]
        cmp r2, #3
        it eq
        moveq r2, #0
        cmp r2, #0
        beq se_mark
        movs r3, #0             @ r3 = the sum of OWN over its group
        mov r1, r0
se_ring:
        lsr r12, r1, #4
        ldrsh r12, [r7, r12, lsl #1]
        add r3, r3, r12
        add r1, r1, r4
        ldrh r1, [r1, #P_NXT]
        cmp r1, r0
        bne se_ring
        cmp r2, #2
        it eq
        negeq r3, r3
        cmp r3, #0
        it lt
        movlt r2, #0            @ Dead
se_mark:
        strb r2, [r6, r5]
        adds r5, #1
        cmp r5, #121
        blt se_point
se_again:                       @ Colours spread over the empty points until
        movs r8, #0             @ nothing changes (from stones left on the
        movs r5, #12            @ board, never through them)
se_spread:
        lsl r0, r5, #4
        ldrb r0, [r4, r0]
        cmp r0, #3
        beq se_snext
        ldrb r1, [r6, r5]
        cmp r0, r1              @ (a living stone stays as it is)
        it eq
        cmpeq r0, #0
        beq se_look
        cmp r0, r1
        beq se_snext
se_look:
        add r3, r6, r5
        mov r2, r1
        ldrb r0, [r3, #1]
        orr r2, r2, r0
        ldrb r0, [r3, #-1]
        orr r2, r2, r0
        ldrb r0, [r3, #11]
        orr r2, r2, r0
        ldrb r0, [r3, #-11]
        orr r2, r2, r0
        cmp r2, r1
        itt ne
        movne r8, #1
        strbne r2, [r3]
se_snext:
        adds r5, #1
        cmp r5, #109
        blt se_spread
        cmp r8, #0
        bne se_again
        movs r5, #12
se_count:
        lsl r0, r5, #4
        ldrb r0, [r4, r0]
        cmp r0, #3
        beq se_cnext
        ldrb r1, [r6, r5]
        movs r0, #0
        cmp r1, #1
        itt eq
        addeq r8, r8, #1
        moveq r0, #400
        cmp r1, #2
        ittt eq
        subeq r8, r8, #1
        moveq r0, #400
        negeq r0, r0
        strh r0, [r7, r5, lsl #1]
se_cnext:
        adds r5, #1
        cmp r5, #109
        blt se_count
        mov r0, r8
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  estimate: r0 = games: the position is played out that many times: OWN says
@  who mostly ends up with each point. -> r0 = Black - White, each point
@  counted for who has it more than 60 % of the time. A stone that the other
@  has is dead. Points in between (dame) count for nobody.
@    r4 games left    r5 games    r6 point    r7 difference
@ ----------------------------------------------------------------------------
estimate:
        push {r4-r7, r10, r11, lr}
        mov r4, r0
        mov r5, r0
        ldr r1, [r11, #U_OWN]
        movs r2, #0
        movs r0, #61
es_clear:
        str r2, [r1], #4
        subs r0, #1
        bne es_clear
        ldr r10, [r11, #U_SIM]
es_game:
        ldr r0, [r11, #U_SIM]
        ldr r1, [r11, #U_ROOT]
        bl st_copy
        movs r0, #0
        str r0, [r10, #S_PASSES]
        and r0, r4, #1          @ (each side moves first in turn)
        adds r0, #1
        bl playout
        subs r4, #1
        bne es_game
        mov r0, r5
        bl own_sum
        pop {r4-r7, r10, r11, pc}

@ own_sum: r0 = games -> r0 = Black - White from OWN, r1 = points that
@ neither has 80 % of the time (uses r2, r3, r12)
own_sum:
        push {r4-r7, lr}
        movs r1, #5
        udiv r5, r0, r1         @ 60 % of the games: |OWN| >= games / 5
        add r12, r5, r5, lsl #1 @ 80 %: 3 / 5
        ldr r2, [r11, #U_OWN]
        ldr r3, [r11, #U_ROOT]
        movs r6, #12
        movs r7, #0
        movs r1, #0
ow_loop:
        lsl r0, r6, #4
        ldrb r0, [r3, r0]
        cmp r0, #3
        beq ow_next
        ldrsh r0, [r2, r6, lsl #1]
        cmp r0, r5
        it ge
        addge r7, r7, #1
        cmp r0, #0
        it lt
        neglt r4, r0
        it ge
        movge r4, r0
        cmp r4, r12
        it lt
        addlt r1, r1, #1
        cmn r0, r5
        it le
        suble r7, r7, #1
ow_next:
        adds r6, #1
        cmp r6, #109
        blt ow_loop
        mov r0, r7
        pop {r4-r7, pc}
        .ltorg

@ ============================================================================
@  Thinking
@ ============================================================================
@ Levels: games, milliseconds (0: only the other one counts)
        .align 2
LEVELS: .word 40, 0, 150, 0, 500, 0, 1500, 0
        .word 60000, 2000, 60000, 5000, 60000, 10000
        .word 60000, 20000, 60000, 40000, 60000, 60000

@ ----------------------------------------------------------------------------
@  think: r0 = level: search the position for the side to move, showing what
@  goes on; EXIT stops it (with what it has), F5 shows or leaves the log
@    r4 games at most    r5 time at most
@ ----------------------------------------------------------------------------
think:
        push {r4-r6, lr}
        subs r0, #1
        ldr r1, =LEVELS
        ldr r2, [r11, #U_BASE]
        add r1, r2
        add r1, r1, r0, lsl #3
        ldr r4, [r1]
        ldr r5, [r1, #4]
        bl now_ms
        str r0, [r11, #U_T0]
        movs r1, #0
        str r1, [r11, #U_TSHOW]
        bl side_to_move
        bl search_start
th_loop:
        movs r0, #8
        bl search_some
        ldr r0, [r11, #U_GAMES]
        cmp r0, r4
        bge th_done
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r6, r0, r1
        cmp r5, #0
        beq th_show
        cmp r6, r5
        bge th_done
        lsr r1, r5, #2          @ After a quarter of the time, stop if no
        cmp r6, r1              @ other move can still catch up
        blt th_show
        bl decided
        cmp r0, #0
        bne th_done
th_show:
        ldr r1, [r11, #U_TSHOW]
        subs r1, r6, r1
        cmp r1, #250
        blt th_key
        str r6, [r11, #U_TSHOW]
        bl draw_all
th_key:
        bl key_waiting
        cmp r0, #0
        beq th_loop
        bl get_key
        cmp r0, #K_EXIT
        beq th_stop
        cmp r0, #K_F5
        bne th_loop
        ldr r0, [r11, #U_ELVIEW]
        eor r0, r0, #1
        str r0, [r11, #U_ELVIEW]
        bl draw_all
        b th_loop
th_stop:
        ldr r0, [r11, #U_GAMES] @ (never without a few games)
        cmp r0, #40
        blt th_loop
th_done:
        bl log_search
        pop {r4-r6, pc}

@ decided: r6 = time so far, r5 = time at most -> r0 = 1 if the best move
@ leads the second by more games than there is time for
decided:
        push {r4, r5, lr}
        movs r0, #0
        bl top_child
        ldrh r4, [r0, #N_N]
        movs r0, #1
        bl top_child
        cmp r0, #0
        beq de_yes
        ldrh r0, [r0, #N_N]
        subs r4, r4, r0
        ldr r0, [r11, #U_GAMES] @ Games still to come: games (T - t) / t
        subs r1, r5, r6
        mul r0, r0, r1
        udiv r0, r0, r6
        cmp r4, r0
        ite gt
        movgt r0, #1
        movle r0, #0
        pop {r4, r5, pc}
de_yes:
        movs r0, #1
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  machine_choice: think, then -> r0 = the move: a point, 0 (pass), RESIGN
@  It passes when every point (but one at most) is settled, or when you
@  passed and it wins as things are; it resigns when it wins less than
@  5 % of its games, after move 30.
@    r4 best move    r5 colour    r6 difference
@ ----------------------------------------------------------------------------
machine_choice:
        push {r4-r6, lr}
        movs r0, #1
        str r0, [r11, #U_THINK]
        bl draw_all
        ldr r0, [r11, #U_LEVEL]
        bl think
        movs r0, #0
        str r0, [r11, #U_THINK]
        bl top_child
        mov r4, r0
        bl side_to_move
        mov r5, r0
        ldr r0, [r11, #U_GAMES]
        bl own_sum
        mov r6, r0
        cmp r1, #1
        ble mc_pass
        cmp r6, #KOMI_LESS      @ r0 = who wins as things are
        ite gt
        movgt r0, #1
        movle r0, #2
        cmp r0, r5
        bne mc_losing
        ldr r1, [r11, #U_ROOT]
        ldr r1, [r1, #S_PASSES]
        cmp r1, #0
        bne mc_pass
        b mc_play
mc_losing:
        ldr r0, [r11, #U_NHIST]
        cmp r0, #30
        blt mc_play
        ldr r0, [r11, #U_GAMES]
        cmp r0, #300
        blt mc_play
        mov r0, r4
        bl win_pct
        cmp r0, #5
        bge mc_play
        movs r0, #RESIGN
        pop {r4-r6, pc}
mc_play:
        ldrb r0, [r4, #N_MV]
        pop {r4-r6, pc}
mc_pass:
        movs r0, #0
        pop {r4-r6, pc}

@ suggest: think at the suggestions' level: the three best moves
suggest:
        push {r4, r5, lr}
        movs r0, #2
        str r0, [r11, #U_THINK]
        movs r0, #0
        str r0, [r11, #U_HINTN]
        bl draw_all
        ldr r0, [r11, #U_HLEVEL]
        bl think
        movs r0, #0
        str r0, [r11, #U_THINK]
        movs r4, #0
su_loop:
        mov r0, r4
        bl top_child
        cmp r0, #0
        beq su_done
        ldrh r1, [r0, #N_N]
        cmp r1, #0
        beq su_done
        add r5, r11, r4, lsl #2
        ldrb r1, [r0, #N_MV]
        str r1, [r5, #U_HINTM]
        bl win_pct
        str r0, [r5, #U_HINTP]
        adds r4, #1
        str r4, [r11, #U_HINTN]
        cmp r4, #3
        blt su_loop
su_done:
        pop {r4, r5, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  log_search: a line in the engine log:  12 W1 F5 57% 5120 games 2.0s
@    r4 write position    r5 best
@ ----------------------------------------------------------------------------
log_search:
        push {r4, r5, lr}
        ldr r0, [r11, #U_ELW]
        adds r1, r0, #1
        str r1, [r11, #U_ELW]
        movs r1, #ELN
        udiv r2, r0, r1
        mls r0, r2, r1, r0
        movs r1, #ELSZ
        ldr r4, [r11, #U_ELOG]
        mla r4, r0, r1, r4
        movs r0, #0
        bl top_child
        mov r5, r0
        ldr r1, [r11, #U_NHIST]
        adds r1, #1
        mov r0, r4
        bl put_num
        ldr r1, =STR_LOGB
        ldr r2, [r11, #U_TURN]
        cmp r2, #2
        it eq
        ldreq r1, =STR_LOGW
        ldr r2, [r11, #U_THINK]
        cmp r2, #2
        it eq
        ldreq r1, =STR_LOGH
        bl put_str
        ldrb r1, [r5, #N_MV]
        bl put_move
        movs r1, #' '
        strb r1, [r0], #1
        mov r4, r0
        mov r0, r5
        bl win_pct
        mov r1, r0
        mov r0, r4
        bl put_num
        ldr r1, =STR_PCT
        bl put_str
        ldr r1, [r11, #U_GAMES]
        bl put_num
        ldr r1, =STR_GAMES
        bl put_str
        mov r4, r0
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r1, r0, r1
        movs r2, #100
        udiv r1, r1, r2
        mov r0, r4
        movs r2, #1
        bl put_fix
        ldr r1, =STR_S
        bl put_str
        pop {r4, r5, pc}
        .ltorg
STR_LOGB:       .asciz " B "
STR_LOGW:       .asciz " W "
STR_LOGH:       .asciz " hint "
STR_PCT:        .asciz "% "
STR_GAMES:      .asciz " games "
STR_S:          .asciz " s"
        .align 2
