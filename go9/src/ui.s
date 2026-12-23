@ ============================================================================
@  The title, the board, the panel, animations, a game's keys
@ ============================================================================

@ put_move: r0 = where to write, r1 = move -> r0 = end: E5, pass, resign.
@ Columns are A to J without I, rows 1 to 9 from the bottom.
put_move:
        cmp r1, #0
        beq pm_pass
        cmp r1, #RESIGN
        beq pm_resign
        movs r2, #11
        udiv r3, r1, r2
        mls r1, r3, r2, r1
        cmp r1, #9
        ite lt
        addlt r1, r1, #'A' - 1
        addge r1, r1, #'A'
        strb r1, [r0], #1
        rsb r3, r3, #'0' + 10
        strb r3, [r0], #1
        movs r3, #0
        strb r3, [r0]
        bx lr
pm_pass:
        ldr r1, =STR_PASS
        b put_str
pm_resign:
        ldr r1, =STR_RESIGN
        b put_str

@ point_xy: r0 = p -> r0, r1 = its place on the screen (uses r2, r3)
point_xy:
        movs r2, #11
        udiv r1, r0, r2
        mls r0, r1, r2, r0
        subs r0, #1
        subs r1, #1
        movs r2, #CELL
        mul r0, r0, r2
        mul r1, r1, r2
        adds r0, #BX
        adds r1, #BY
        bx lr

@ draw_stone: r0 = x, r1 = y, r2 = colour, r3 = radius
@    r4 x    r5 y    r6 colour    r7 radius
draw_stone:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        mov r2, r3
        mvn r3, #0
        bl disc
        cmp r6, #2
        bne ds_black
        cmp r7, #2
        blt ds_done
        mov r0, r4
        mov r1, r5
        subs r2, r7, #1
        movs r3, #0
        bl disc
ds_done:
        pop {r4-r7, pc}
ds_black:                       @ A little light on a black stone
        cmp r7, #9
        blt ds_done
        subs r0, r4, #5
        subs r1, r5, #6
        movs r2, #3
        movs r3, #1
        movs r12, #0
        bl rect
        subs r0, r4, #7
        subs r1, r5, #5
        movs r2, #2
        movs r3, #2
        movs r12, #0
        bl rect
        b ds_done

@ ----------------------------------------------------------------------------
@  draw_board: the lines, the stones, marks: last move, suggestions, who has
@  what, the cursor, a stone on its way, captured stones shrinking
@    r4 p    r5 x    r6 y    r7 colour    r8 state
@ ----------------------------------------------------------------------------
draw_board:
        push {r4-r8, lr}
        movs r4, #0             @ Lines
db_lines:
        movs r0, #CELL
        mul r5, r4, r0
        add r0, r5, #BX
        movs r1, #BY
        movs r2, #1
        movs r3, #8 * CELL + 1
        mvn r12, #0
        bl rect
        movs r0, #BX
        add r1, r5, #BY
        movs r2, #8 * CELL + 1
        movs r3, #1
        mvn r12, #0
        bl rect
        add r0, r11, #U_BUF     @ Coordinates
        cmp r4, #8
        ite eq
        moveq r1, #'J'
        addne r1, r4, #'A'
        strb r1, [r0]
        movs r1, #0
        strb r1, [r0, #1]
        add r0, r5, #BX - 4
        movs r1, #224
        movs r3, #1
        bl text_buf
        add r0, r11, #U_BUF
        rsb r1, r4, #'9'
        strb r1, [r0]
        movs r0, #3
        add r1, r5, #BY - 7
        movs r3, #1
        bl text_buf
        adds r4, #1
        cmp r4, #9
        blt db_lines
        ldr r5, =HOSHI          @ The five dots
        ldr r0, [r11, #U_BASE]
        add r5, r0
        movs r4, #5
db_hoshi:
        ldrb r0, [r5], #1
        bl point_xy
        movs r2, #2
        mvn r3, #0
        bl disc
        subs r4, #1
        bne db_hoshi
        ldr r8, [r11, #U_ROOT]
        movs r4, #12
db_point:
        lsl r0, r4, #4
        ldrb r7, [r8, r0]
        cmp r7, #3
        beq db_next
        mov r0, r4
        bl point_xy
        mov r5, r0
        mov r6, r1
        cmp r7, #0
        beq db_empty
        mov r2, r7
        movs r3, #STONE
        bl draw_stone
        b db_marks
db_empty:
        ldr r2, [r11, #U_FADEC] @ Just captured: still there, smaller
        cmp r2, #0
        beq db_marks
        addw r0, r11, #FADED
        lsr r1, r4, #3
        ldrb r0, [r0, r1]
        and r1, r4, #7
        lsr r0, r0, r1
        tst r0, #1
        beq db_marks
        mov r0, r5
        mov r1, r6
        ldr r3, [r11, #U_FADER]
        bl draw_stone
db_marks:
        ldr r0, [r11, #U_SHOWOWN]
        cmp r0, #0
        beq db_next
        ldr r1, [r11, #U_OWN]   @ Whose is it? A small square, but not on
        ldrsh r0, [r1, r4, lsl #1] @ a stone of the same colour
        movs r1, #0
        cmp r0, #80
        it ge
        movge r1, #1
        cmn r0, #80
        it le
        movle r1, #2
        cmp r1, #0
        beq db_next
        cmp r1, r7
        beq db_next
        mov r7, r1
        subs r0, r5, #4
        subs r1, r6, #4
        movs r2, #9
        movs r3, #9
        bl box
        cmp r7, #1
        bne db_next
        subs r0, r5, #3
        subs r1, r6, #3
        movs r2, #7
        movs r3, #7
        mvn r12, #0
        bl rect
db_next:
        adds r4, #1
        cmp r4, #109
        blt db_point
        bl last_move            @ The last move: a ring on it
        cmp r0, #0
        beq db_hints
        lsl r1, r0, #4
        ldrb r7, [r8, r1]
        bl point_xy
        mov r5, r0
        mov r6, r1
        cmp r7, #1
        ite eq
        moveq r3, #0
        mvnne r3, #0
        movs r2, #4
        bl disc
        mov r0, r5
        mov r1, r6
        movs r2, #2
        cmp r7, #1
        ite ne
        movne r3, #0
        mvneq r3, #0
        bl disc
db_hints:
        movs r4, #0             @ Suggestions: 1 2 3 on the board
db_hint:
        ldr r0, [r11, #U_HINTN]
        cmp r4, r0
        bge db_cursor
        add r0, r11, r4, lsl #2
        ldr r0, [r0, #U_HINTM]
        cmp r0, #0
        beq db_hnext
        bl point_xy
        mov r5, r0
        mov r6, r1
        subs r0, #7
        subs r1, #9
        movs r2, #15
        movs r3, #19
        bl box
        add r2, r4, #'1'
        subs r0, r5, #4
        subs r1, r6, #7
        movs r3, #1
        bl draw_char
db_hnext:
        adds r4, #1
        b db_hint
db_cursor:
        ldr r0, [r11, #U_CUR]
        cmp r0, #0
        beq db_flying
        ldr r1, [r11, #U_THINK]
        cmp r1, #0
        bne db_flying
        bl point_xy
        bl corners
db_flying:
        ldr r2, [r11, #U_ANC]
        cmp r2, #0
        beq db_done
        ldr r0, [r11, #U_ANX]
        ldr r1, [r11, #U_ANY]
        movs r3, #STONE
        bl draw_stone
db_done:
        pop {r4-r8, pc}
        .ltorg
HOSHI:          .byte 36, 40, 60, 80, 84
        .align 2

@ corners: r0 = x, r1 = y: the cursor: four corners around a point, black
@ with a white edge
@    r4 x    r5 y    r6 corner
corners:
        push {r4-r8, lr}
        subs r4, r0, #13
        subs r5, r1, #13
        movs r6, #0
cr_loop:
        tst r6, #1              @ Left or right, top or bottom
        ite eq
        moveq r7, r4
        addne r7, r4, #19
        tst r6, #2
        ite eq
        moveq r8, r5
        addne r8, r5, #24
        mov r0, r7
        mov r1, r8
        movs r2, #8
        movs r3, #3
        mvn r12, #0
        bl rect
        tst r6, #1
        ite eq
        moveq r7, r4
        addne r7, r4, #24
        tst r6, #2
        ite eq
        moveq r8, r5
        addne r8, r5, #19
        mov r0, r7
        mov r1, r8
        movs r2, #3
        movs r3, #8
        mvn r12, #0
        bl rect
        adds r6, #1
        cmp r6, #4
        blt cr_loop
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  draw_all: the board (or the log) and the panel, shown
@ ----------------------------------------------------------------------------
draw_all:
        push {r4, lr}
        bl fb_clear
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne da_log
        bl draw_board
        bl draw_panel
        b da_show
da_log:
        bl draw_log
da_show:
        bl present
        pop {r4, pc}

@ panel_text: r1 = y, r2 = label. panel_buf: U_BUF
panel_text:
        movs r0, #PX
        movs r3, #1
        b text_at
panel_buf:
        movs r0, #PX
        movs r3, #1
        b text_buf

@ draw_panel: the right side of the screen
@    y = 0 Go or Replay    33, 50 the players    67 stones taken
@    y = 86 who moves, or what goes on    105 - 156 moves or suggestions
@    y = 175 - 226 the keys
@    r4 row    r5 y
draw_panel:
        push {r4-r6, lr}
        movs r0, #PX
        movs r1, #1
        ldr r2, =STR_GO
        ldr r3, [r11, #U_REPLAY]
        cmp r3, #0
        it ne
        ldrne r2, =STR_REPLAY
        movs r3, #2
        bl text_at
        movs r0, #PX + 6        @ Black: name
        movs r1, #40
        movs r2, #1
        movs r3, #6
        bl draw_stone
        movw r0, #PX + 16
        movs r1, #33
        addw r2, r11, #B_NAME
        movs r3, #1
        bl draw_text
        movs r0, #PX + 6        @ White: name
        movs r1, #57
        movs r2, #2
        movs r3, #6
        bl draw_stone
        movw r0, #PX + 16
        movs r1, #50
        addw r2, r11, #W_NAME
        movs r3, #1
        bl draw_text
        add r0, r11, #U_BUF     @ Taken 3 : 1
        ldr r1, =STR_TAKEN
        bl put_str
        ldr r4, [r11, #U_ROOT]
        ldr r1, [r4, #S_CAPB]
        bl put_num
        ldr r1, =STR_TO
        bl put_str
        ldr r1, [r4, #S_CAPW]
        bl put_num
        movs r1, #67
        bl panel_buf
        bl status_line
        ldr r0, [r11, #U_REPLAY]
        cmp r0, #0
        bne dp_replay
        ldr r0, [r11, #U_HINTN]
        cmp r0, #0
        bne dp_hints
        movs r0, #4
        bl draw_moves
        b dp_keys
dp_hints:                       @ 1. E5 57%
        movs r4, #0
        movs r5, #105
dp_hloop:
        add r0, r11, #U_BUF
        add r1, r4, #1
        bl put_num
        ldr r1, =STR_DOT
        bl put_str
        add r6, r11, r4, lsl #2
        ldr r1, [r6, #U_HINTM]
        bl put_move
        movs r1, #' '
        strb r1, [r0], #1
        strb r1, [r0], #1
        ldr r1, [r6, #U_HINTP]
        bl put_num
        ldr r1, =STR_PCT
        bl put_str
        mov r1, r5
        bl panel_buf
        adds r4, #1
        adds r5, #17
        ldr r0, [r11, #U_HINTN]
        cmp r4, r0
        blt dp_hloop
        add r0, r11, #U_BUF     @ 7 9 hint level 5
        ldr r1, =STR_HLEVEL
        bl put_str
        ldr r1, [r11, #U_HLEVEL]
        bl put_num
        movs r1, #156
        bl panel_buf
dp_keys:
        movs r1, #175
        ldr r2, =STR_KEYS1
        ldr r0, [r11, #U_THINK]
        cmp r0, #0
        bne dp_think
        bl panel_text
        movs r1, #192
        ldr r2, =STR_KEYS2
        bl panel_text
        movs r1, #209
        ldr r2, =STR_KEYS3
        bl panel_text
        movs r1, #225
        ldr r2, =STR_KEYS4
        bl panel_text
        pop {r4-r6, pc}
dp_think:
        movs r1, #209
        ldr r2, =STR_TKEYS1
        bl panel_text
        movs r1, #225
        ldr r2, =STR_TKEYS2
        bl panel_text
        pop {r4-r6, pc}
dp_replay:                      @ Date, result, move n of N, moves, keys
        movs r0, #3
        bl draw_moves
        movs r0, #PX
        movs r1, #156
        addw r2, r11, #U_GDATE
        movs r3, #1
        bl draw_text
        movs r1, #175
        ldr r2, =STR_RKEYS1
        bl panel_text
        movs r1, #192
        ldr r2, =STR_RKEYS2
        bl panel_text
        movs r1, #209
        ldr r2, =STR_RKEYS3
        bl panel_text
        movs r1, #225
        ldr r2, =STR_RKEYS4
        bl panel_text
        pop {r4-r6, pc}
        .ltorg

@ status_line: y = 86: white on black
status_line:
        push {r4, r5, lr}
        add r4, r11, #U_BUF
        ldr r0, [r11, #U_THINK]
        cmp r0, #0
        bne sl_think
        ldr r0, [r11, #U_REPLAY]
        cmp r0, #0
        beq sl_live
        ldr r0, [r11, #U_NHIST] @ Replay: 12 of 45  W+3.5
        mov r1, r0
        mov r0, r4
        bl put_num
        ldr r1, =STR_OF
        bl put_str
        ldr r1, [r11, #U_RPLEN]
        bl put_num
        movs r1, #' '
        strb r1, [r0], #1
        strb r1, [r0], #1
        addw r1, r11, #U_RESULT
        bl put_cstr
        b sl_draw
sl_live:
        ldr r0, [r11, #U_EXITARM]
        cmp r0, #1
        beq sl_exit
        cmp r0, #2
        beq sl_resign
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        bne sl_over
        ldr r0, [r11, #U_SHOWOWN]
        cmp r0, #0
        bne sl_area
        ldr r0, [r11, #U_ROOT]
        ldr r0, [r0, #S_PASSES]
        cmp r0, #0
        bne sl_passed
        bl side_to_move
        ldr r1, =STR_BMOVES
        cmp r0, #2
        it eq
        ldreq r1, =STR_WMOVES
        b sl_put
sl_exit:
        ldr r1, =STR_EXITAGAIN
        b sl_put
sl_resign:
        ldr r1, =STR_RESIGNAGAIN
        b sl_put
sl_passed:
        ldr r1, =STR_PASSED
        b sl_put
sl_over:
        bl set_result
        mov r0, r4
        ldr r1, =STR_OVERC
        bl put_str
        addw r1, r11, #U_RESULT
        bl put_cstr
        b sl_draw
sl_area:                        @ (F4: as things are)
        mov r0, r4
        ldr r1, =STR_NOW
        bl put_str
        mov r5, r0
        ldr r1, [r11, #U_SCORE]
        movs r2, #10
        mul r1, r1, r2
        subs r1, #65
        movs r0, #'B'
        cmp r1, #0
        itt lt
        movlt r0, #'W'
        neglt r1, r1
        strb r0, [r5], #1
        movs r0, #'+'
        strb r0, [r5], #1
        mov r0, r5
        movs r2, #1
        bl put_fix
        b sl_draw
sl_think:                       @ 5120: E5 57%
        ldr r1, =STR_THINKING
        ldr r0, [r11, #U_TSHOW]
        cmp r0, #0
        beq sl_put
        ldr r1, [r11, #U_GAMES]
        cmp r1, #0
        beq sl_put2
        mov r0, r4
        bl put_num
        ldr r1, =STR_COLON
        bl put_str
        mov r5, r0
        movs r0, #0
        bl top_child
        mov r4, r0
        ldrb r1, [r4, #N_MV]
        mov r0, r5
        bl put_move
        movs r1, #' '
        strb r1, [r0], #1
        mov r5, r0
        mov r0, r4
        bl win_pct
        mov r1, r0
        mov r0, r5
        bl put_num
        ldr r1, =STR_PCT
        bl put_str
        b sl_draw
sl_put2:
        ldr r1, =STR_THINKING
sl_put:
        mov r0, r4
        bl put_str
sl_draw:
        movs r0, #PX - 4
        movs r1, #84
        movs r2, #400 - PX + 4
        movs r3, #17
        mvn r12, #0
        bl rect
        movs r0, #PX
        movs r1, #85
        movs r3, #17
        bl text_buf
        pop {r4, r5, pc}
        .ltorg

@ draw_moves: r0 = lines: the last moves, two a line (Black's and White's),
@ scrolled back by U_MSCROLL lines:  12. E5  F4
@    r4 line    r5 y    r6 last line + 1    r7 lines
draw_moves:
        push {r4-r7, lr}
        mov r7, r0
        ldr r6, [r11, #U_NHIST]
        adds r6, #1
        lsr r6, r6, #1
        subs r4, r6, r7         @ Scrolled no further than the first line
        it mi
        movmi r4, #0
        ldr r0, [r11, #U_MSCROLL]
        cmp r0, r4
        it gt
        movgt r0, r4
        str r0, [r11, #U_MSCROLL]
        subs r4, r4, r0
        subs r6, r6, r0
        movs r5, #105
dv_line:
        cmp r4, r6
        bge dv_done
        add r0, r11, #U_BUF
        add r1, r4, #1
        bl put_num
        ldr r1, =STR_DOT
        bl put_str
        addw r1, r11, #HIST
        ldrb r1, [r1, r4, lsl #1]
        bl put_move
        lsl r2, r4, #1
        adds r2, #1
        ldr r1, [r11, #U_NHIST]
        cmp r2, r1
        bge dv_put
        movs r1, #' '
        strb r1, [r0], #1
        strb r1, [r0], #1
        addw r1, r11, #HIST
        ldrb r1, [r1, r2]
        bl put_move
dv_put:
        mov r1, r5
        bl panel_buf
        adds r4, #1
        adds r5, #17
        subs r7, #1
        bne dv_line
dv_done:
        pop {r4-r7, pc}

@ draw_log: the engine log: its last lines
@    r4 line    r5 y
draw_log:
        push {r4-r6, lr}
        movs r0, #4
        movs r1, #3
        ldr r2, =STR_LOG
        movs r3, #1
        bl text_at
        ldr r4, [r11, #U_ELW]
        subs r4, #ELN
        it mi
        movmi r4, #0
        movs r5, #24
dg_loop:
        ldr r0, [r11, #U_ELW]
        cmp r4, r0
        bge dg_done
        movs r1, #ELN
        udiv r2, r4, r1
        mls r2, r2, r1, r4
        movs r1, #ELSZ
        ldr r0, [r11, #U_ELOG]
        mla r2, r2, r1, r0
        movs r0, #4
        mov r1, r5
        movs r3, #1
        bl draw_text
        adds r4, #1
        adds r5, #16
        b dg_loop
dg_done:
        ldr r0, [r11, #U_THINK] @ and what goes on
        cmp r0, #0
        beq dg_end
        bl status_line
dg_end:
        pop {r4-r6, pc}
        .ltorg

@ ============================================================================
@  Animations
@ ============================================================================
@ ----------------------------------------------------------------------------
@  play_move: r0 = move: the stone slides from the panel to its place, the
@  move is made, the captured stones shrink away
@    r4 move    r5, r6 target    r7 start time, then colour    r8 captured
@ ----------------------------------------------------------------------------
play_move:
        push {r4-r8, lr}
        mov r4, r0
        movs r0, #0
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_MSCROLL]
        str r0, [r11, #U_SHOWOWN]
        str r0, [r11, #U_ELVIEW]
        cmp r4, #0
        it ne
        cmpne r4, #RESIGN
        beq pl2_make
        mov r0, r4
        bl point_xy
        mov r5, r0
        mov r6, r1
        bl side_to_move
        str r0, [r11, #U_ANC]
        bl now_ms
        mov r7, r0
sd_frame:
        bl now_ms
        subs r0, r0, r7
        movw r1, #ANIM_MS
        cmp r0, r1
        it gt
        movgt r0, r1
        mov r8, r0
        lsl r0, r0, #8          @ f = t / duration (of 256), eased:
        udiv r0, r0, r1         @ 3 f^2 - 2 f^3
        mul r1, r0, r0
        movw r2, #768
        sub r2, r2, r0, lsl #1
        mul r1, r1, r2
        lsr r2, r1, #16
        ldr r3, [r11, #U_ANC]   @ From beside the player's name
        cmp r3, #1
        ite eq
        moveq r3, #40
        movne r3, #57
        subs r1, r6, r3
        mul r1, r1, r2
        add r1, r3, r1, asr #8
        str r1, [r11, #U_ANY]
        movs r3, #PX + 6
        subs r0, r5, r3
        mul r0, r0, r2
        add r0, r3, r0, asr #8
        str r0, [r11, #U_ANX]
        bl draw_all
        movw r1, #ANIM_MS
        cmp r8, r1
        blt sd_frame
        movs r0, #0
        str r0, [r11, #U_ANC]
pl2_make:
        ldr r0, [r11, #U_TEST]  @ What is there now, to see what goes
        ldr r1, [r11, #U_ROOT]
        bl st_copy
        bl side_to_move
        rsb r7, r0, #3
        mov r0, r4
        bl do_move
        cmp r0, #0
        beq pl2_done
        addw r5, r11, #FADED    @ The points that were stones and are empty
        movs r0, #0
        str r0, [r5]
        str r0, [r5, #4]
        str r0, [r5, #8]
        str r0, [r5, #12]
        ldr r1, [r11, #U_TEST]
        ldr r2, [r11, #U_ROOT]
        movs r3, #12
pl2_find:
        lsl r0, r3, #4
        ldrb r12, [r2, r0]
        cmp r12, #0
        bne pl2_fnext
        ldrb r12, [r1, r0]
        cmp r12, #0
        beq pl2_fnext
        lsr r0, r3, #3
        ldrb r12, [r5, r0]
        push {r1, r2}
        and r1, r3, #7
        movs r2, #1
        lsl r2, r2, r1
        orr r12, r12, r2
        pop {r1, r2}
        strb r12, [r5, r0]
pl2_fnext:
        adds r3, #1
        cmp r3, #109
        blt pl2_find
        str r7, [r11, #U_FADEC]
        bl now_ms
        mov r7, r0
pl2_fade:
        bl now_ms
        subs r0, r0, r7
        cmp r0, #FADE_MS
        bge pl2_faded
        rsb r0, r0, #FADE_MS
        movs r1, #STONE
        mul r0, r0, r1
        movs r1, #FADE_MS
        udiv r0, r0, r1
        str r0, [r11, #U_FADER]
        bl draw_all
        b pl2_fade
pl2_faded:
        movs r0, #0
        str r0, [r11, #U_FADEC]
pl2_done:
        ldr r0, [r11, #U_REPLAY]
        cmp r0, #0
        bne pl2_score
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        beq pl2_end
        bl draw_all
pl2_score:
        bl game_over_score
pl2_end:
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  A game: the player's keys and the machine's moves, until EXIT EXIT
@ ============================================================================
game:
        push {r4, r5, lr}
        movs r0, #0
        str r0, [r11, #U_REPLAY]
        str r0, [r11, #U_EXITARM]
gm_loop:
        ldr r0, [r11, #U_STATUS] @ The machine's turn?
        cmp r0, #0
        bne gm_wait
        ldr r4, [r11, #U_HUMAN]
        cmp r4, #0
        beq gm_wait
        bl side_to_move
        cmp r0, r4
        beq gm_wait
        bl machine_choice
        bl play_move
        bl flush_keys
        b gm_loop
gm_wait:
        bl draw_all
        bl wait_key
        mov r4, r0
        ldr r5, [r11, #U_EXITARM]
        movs r0, #0
        str r0, [r11, #U_EXITARM]
        cmp r4, #K_EXIT
        beq gm_exit
        cmp r4, #K_DOT
        beq gm_resign
        cmp r4, #K_F5
        beq gm_log
        ldr r0, [r11, #U_ELVIEW] @ (the log is shown: a key closes it)
        cmp r0, #0
        bne gm_log
        ldr r0, [r11, #U_CUR]
        cmp r4, #K_8
        beq gm_up
        cmp r4, #K_2
        beq gm_down
        cmp r4, #K_4
        beq gm_left
        cmp r4, #K_6
        beq gm_right
        cmp r4, #K_UP
        beq gm_older
        cmp r4, #K_DOWN
        beq gm_newer
        cmp r4, #K_F2
        it ne
        cmpne r4, #K_BSP
        beq gm_undo
        cmp r4, #K_F3
        beq gm_redo
        cmp r4, #K_F4
        beq gm_area
        cmp r4, #K_7
        beq gm_weaker
        cmp r4, #K_9
        beq gm_stronger
        ldr r1, [r11, #U_STATUS] @ The rest: only while the game goes on
        cmp r1, #0
        bne gm_loop
        cmp r4, #K_5
        it ne
        cmpne r4, #K_ENTER
        beq gm_play
        cmp r4, #K_0
        beq gm_pass
        cmp r4, #K_F1
        it ne
        cmpne r4, #K_ADD
        beq gm_hint
        b gm_loop
gm_exit:
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne gm_log
        cmp r5, #1
        beq gm_leave
        movs r0, #1
        str r0, [r11, #U_EXITARM]
        b gm_loop
gm_leave:
        movs r0, #0
        str r0, [r11, #U_SHOWOWN]
        str r0, [r11, #U_HINTN]
        pop {r4, r5, pc}
gm_resign:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        bne gm_loop
        cmp r5, #2
        beq gm_resigned
        movs r0, #2
        str r0, [r11, #U_EXITARM]
        b gm_loop
gm_resigned:
        movs r0, #RESIGN
        bl play_move
        b gm_loop
gm_log:
        ldr r0, [r11, #U_ELVIEW]
        eor r0, r0, #1
        str r0, [r11, #U_ELVIEW]
        b gm_loop
gm_up:                          @ The cursor goes round
        subs r0, #11
        cmp r0, #11
        it lt
        addlt r0, r0, #99
        b gm_cur
gm_down:
        adds r0, #11
        cmp r0, #109
        it ge
        subge r0, r0, #99
        b gm_cur
gm_left:
        bl gm_column
        cmp r1, #1
        ite eq
        addeq r0, r0, #8
        subne r0, r0, #1
        b gm_cur
gm_right:
        bl gm_column
        cmp r1, #9
        ite eq
        subeq r0, r0, #8
        addne r0, r0, #1
gm_cur:
        str r0, [r11, #U_CUR]
        b gm_loop
gm_column:                      @ -> r1 = column of r0
        movs r2, #11
        udiv r1, r0, r2
        mls r1, r1, r2, r0
        bx lr
gm_older:
        ldr r0, [r11, #U_MSCROLL]
        adds r0, #1             @ (draw_moves keeps it in its bounds)
        str r0, [r11, #U_MSCROLL]
        b gm_loop
gm_newer:
        ldr r0, [r11, #U_MSCROLL]
        cmp r0, #0
        it gt
        subgt r0, r0, #1
        str r0, [r11, #U_MSCROLL]
        b gm_loop
gm_play:
        mov r4, r0
        bl may_play
        cmp r0, #0
        beq gm_loop
        mov r0, r4
        bl play_move
        b gm_loop
gm_pass:
        movs r0, #0
        bl play_move
        b gm_loop
gm_undo:                        @ Back to your last move (one move with two
        ldr r4, [r11, #U_NHIST] @ players)
        cmp r4, #0
        beq gm_loop
        subs r4, #1
        ldr r1, [r11, #U_HUMAN]
        cmp r1, #0
        beq gm_goto
        and r0, r4, #1
        adds r0, #1
        cmp r0, r1
        beq gm_goto
        cmp r4, #0
        beq gm_loop             @ (the machine began: nothing before)
        subs r4, #1
gm_goto:
        mov r0, r4
        bl goto_ply
        movs r0, #0
        str r0, [r11, #U_HINTN]
        b gm_loop
gm_redo:                        @ The moves taken back, again
        bl redo_one
        ldr r0, [r11, #U_HUMAN]
        cmp r0, #0
        beq gm_loop
        mov r4, r0
        bl side_to_move
        cmp r0, r4
        it ne
        blne redo_one
        b gm_loop
gm_area:                        @ Who has what, as things are
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        bne gm_loop
        ldr r0, [r11, #U_SHOWOWN]
        cmp r0, #0
        beq gm_estimate
        movs r0, #0
        str r0, [r11, #U_SHOWOWN]
        b gm_loop
gm_estimate:
        mov r0, #400
        bl estimate
        str r0, [r11, #U_SCORE]
        movs r0, #1
        str r0, [r11, #U_SHOWOWN]
        b gm_loop
gm_hint:
        bl suggest
        bl flush_keys
        b gm_loop
gm_weaker:
        mvn r1, #0
        b gm_hlevel
gm_stronger:
        movs r1, #1
gm_hlevel:
        ldr r0, [r11, #U_HLEVEL]
        add r0, r0, r1
        cmp r0, #1
        it lt
        movlt r0, #1
        cmp r0, #10
        it gt
        movgt r0, #10
        str r0, [r11, #U_HLEVEL]
        b gm_loop

@ redo_one: the next move of the history again, if there is one
redo_one:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_HTOP]
        cmp r0, r1
        bge rd_done
        addw r1, r11, #HIST
        ldrb r0, [r1, r0]
        bl play_move
rd_done:
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  The title screen -> r0 = 0 quit, 1 new game, 2 continue
@ ============================================================================
@    r4 side    r5 x, y or count
title_screen:
        push {r4-r6, lr}
        movs r0, #0
        str r0, [r11, #U_ELVIEW]
ts_draw:
        bl fb_clear
        movs r1, #2
        ldr r2, =STR_GO
        movs r3, #3
        bl text_mid
        movs r5, #0             @ A few stones on a line
ts_line:
        movs r0, #92
        movs r1, #64
        movs r2, #217
        movs r3, #1
        mvn r12, #0
        bl rect
ts_stones:
        movs r0, #CELL
        mul r0, r0, r5
        adds r0, #104
        movs r1, #54
        movs r2, #1
        movs r3, #21
        mvn r12, #0
        bl rect
        ldr r0, =TSTONES
        ldr r1, [r11, #U_BASE]
        add r0, r1
        ldrb r2, [r0, r5]
        cmp r2, #0
        beq ts_snext
        movs r0, #CELL
        mul r0, r0, r5
        adds r0, #104
        movs r1, #64
        movs r3, #STONE
        bl draw_stone
ts_snext:
        adds r5, #1
        cmp r5, #9
        blt ts_stones
        movs r0, #20            @ Play as: 1 Black  2 White  3 Two players
        movs r1, #94
        ldr r2, =STR_PLAYAS
        movs r3, #1
        bl text_at
        ldr r4, [r11, #U_NEWSIDE]
        movs r0, #92
        ldr r2, =STR_1B
        movs r3, #1
        bl ts_choice
        movs r0, #164
        ldr r2, =STR_2W
        movs r3, #2
        bl ts_choice
        movs r0, #236
        ldr r2, =STR_3P
        movs r3, #0
        bl ts_choice
        add r0, r11, #U_BUF     @ Level 3  + -   0.5 k games
        ldr r1, =STR_LEVEL
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        bl put_num
        ldr r1, =STR_PLUSMINUS
        bl put_str
        ldr r1, [r11, #U_LEVEL] @ How it plays: the n-th text
        ldr r2, =LEVELTXT
        ldr r3, [r11, #U_BASE]
        add r2, r3
ts_ltext:
        subs r1, #1
        beq ts_lput
ts_lchar:
        ldrb r3, [r2], #1
        cmp r3, #0
        bne ts_lchar
        b ts_ltext
ts_lput:
        mov r1, r2
        bl put_cstr
        movs r0, #20
        movs r1, #114
        movs r3, #1
        bl text_buf
        add r0, r11, #U_BUF     @ 4 Player: name, or 4 Black: and 5 White:
        ldr r1, =STR_4PLAYER
        cmp r4, #0
        it eq
        ldreq r1, =STR_4BLACK
        bl put_str
        ldr r1, [r11, #U_SEL1]
        bl put_player
        movs r0, #20
        movs r1, #134
        movs r3, #1
        bl text_buf
        cmp r4, #0
        bne ts_actions
        add r0, r11, #U_BUF
        ldr r1, =STR_5WHITE
        bl put_str
        ldr r1, [r11, #U_SEL2]
        bl put_player
        movs r0, #20
        movs r1, #154
        movs r3, #1
        bl text_buf
ts_actions:
        movs r0, #20
        movs r1, #180
        ldr r2, =STR_START
        ldr r3, [r11, #U_SAVED]
        cmp r3, #0
        it ne
        ldrne r2, =STR_CONTINUE
        movs r3, #1
        bl text_at
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_right
        movs r0, #20
        movs r1, #200
        ldr r2, =STR_NEWGAME
        movs r3, #1
        bl text_at
ts_right:
        movs r0, #208
        movs r1, #180
        ldr r2, =STR_HISTORY
        movs r3, #1
        bl text_at
        movs r0, #208
        movs r1, #200
        ldr r2, =STR_QUIT
        movs r3, #1
        bl text_at
        ldr r0, =STR_VERSION
        ldr r1, [r11, #U_BASE]
        add r5, r0, r1
        mov r0, r5
        bl cstrlen
        add r0, r0, r0, lsl #3
        rsb r0, r0, #396
        movs r1, #223
        mov r2, r5
        movs r3, #1
        bl draw_text
        bl present
ts_key:
        bl wait_key
        ldr r1, [r11, #U_LEVEL]
        cmp r0, #K_EXIT
        beq ts_quit
        cmp r0, #K_ENTER
        beq ts_enter
        cmp r0, #K_F1
        beq ts_f1
        cmp r0, #K_F2
        beq ts_history
        cmp r0, #K_1
        beq ts_black
        cmp r0, #K_2
        beq ts_white
        cmp r0, #K_3
        beq ts_two
        cmp r0, #K_4
        beq ts_pick1
        cmp r0, #K_5
        beq ts_pick2
        cmp r0, #K_ADD
        it ne
        cmpne r0, #K_UP
        beq ts_up
        cmp r0, #K_SUB
        it ne
        cmpne r0, #K_DOWN
        bne ts_key
        cmp r1, #1
        it gt
        subgt r1, r1, #1
        b ts_level
ts_up:
        cmp r1, #10
        it lt
        addlt r1, r1, #1
ts_level:
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_black:
        movs r0, #1
        b ts_side
ts_white:
        movs r0, #2
        b ts_side
ts_two:
        movs r0, #0
ts_side:
        str r0, [r11, #U_NEWSIDE]
        b ts_draw
ts_pick1:
        movs r0, #1
        bl pick_player
        b ts_draw
ts_pick2:
        cmp r4, #0
        bne ts_key
        movs r0, #2
        bl pick_player
        b ts_draw
ts_history:
        bl history_screen
        cmp r0, #0
        beq ts_draw
        movs r0, #2
        pop {r4-r6, pc}
ts_enter:
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_new
        movs r0, #2
        pop {r4-r6, pc}
ts_f1:
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_key
ts_new:
        movs r0, #1
        pop {r4-r6, pc}
ts_quit:
        movs r0, #0
        pop {r4-r6, pc}
ts_choice:                      @ r0 = x, r2 = label, r3 = its side: white on
        push {r5, r6, r7, lr}   @ black if it is chosen (r4)
        mov r5, r0
        mov r6, r2
        cmp r3, r4
        ite eq
        moveq r7, #17
        movne r7, #1
        bne ts_ctext
        ldr r0, [r11, #U_BASE]
        add r0, r2
        bl cstrlen
        add r2, r0, r0, lsl #3
        adds r2, #4
        subs r0, r5, #2
        movs r1, #93
        movs r3, #17
        mvn r12, #0
        bl rect
ts_ctext:
        mov r0, r5
        movs r1, #94
        mov r2, r6
        mov r3, r7
        bl text_at
        pop {r5, r6, r7, pc}
        .ltorg
TSTONES:        .byte 0, 1, 2, 1, 0, 2, 1, 2, 0
        .align 2
