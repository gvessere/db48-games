@ ============================================================================
@  Screens: title, level intro, level clear, pause, the end
@ ============================================================================

@ ----------------------------------------------------------------------------
@  title_screen: -> r0 = 1 to play, 0 to quit
@ ----------------------------------------------------------------------------
title_screen:
        push {r4, lr}
        ldr r0, =MUS_TITLE
        bl music_play
ts_draw:
        bl clear_screen
        movs r1, #14            @ MOCHI, big
        ldr r2, =STR_TITLE
        movs r3, #5
        bl text_mid
        mov r0, #200            @ Mochi itself, sitting on a line
        movs r1, #132
        movs r2, #8
        bl big_blob
        movs r0, #0
        movs r1, #172
        mov r2, #400
        movs r3, #2
        movs r12, #1
        bl rect_c
        movs r1, #186
        ldr r2, =STR_HELP1
        movs r3, #1
        bl text_mid
        movs r1, #198
        ldr r2, =STR_HELP2
        movs r3, #1
        bl text_mid
        movs r1, #210
        ldr r2, =STR_HELP3
        movs r3, #1
        bl text_mid
        add r0, r11, #U_BUF     @ BEST 012345    SOUND ON
        ldr r1, =STR_BEST
        bl put_str
        ldr r1, [r11, #U_BEST]
        movs r2, #6
        bl put_numz
        ldr r1, =STR_SOUND
        bl put_str
        ldr r1, =STR_ON
        ldr r2, [r11, #U_SND]
        cmp r2, #0
        it eq
        ldreq r1, =STR_OFF
        bl put_str
        movs r1, #226
        add r2, r11, #U_BUF
        movs r3, #1
        bl buf_mid
        ldr r0, =STR_VERSION    @ The version, small, at the bottom left
        ldr r1, [r11, #U_BASE]
        add r2, r0, r1
        movs r0, #2
        movs r1, #2
        movs r3, #1
        bl draw_text
        bl refresh
ts_key:
        bl wait_key_music
        cmp r0, #K_EXIT
        beq ts_quit
        cmp r0, #K_0
        bne ts_play
        bl toggle_sound
        b ts_draw
ts_play:
        bl key_bits             @ ENTER or any jump key plays
        tst r0, #4
        beq ts_key
        bl music_stop
        movs r0, #1
        pop {r4, pc}
ts_quit:
        bl music_stop
        movs r0, #0
        pop {r4, pc}

@ big_blob: r0 = x, r1 = y of the centre, r2 = radius / 5: Mochi, big
@    r4 x    r5 y    r6 radius / 5
big_blob:
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r2, r6, r6, lsl #2  @ The body: radius 5 u
        movs r3, #1
        bl draw_disc
        sub r0, r4, r6, lsl #1  @ Eyes: white, radius u, at +-2 u, -u
        sub r1, r5, r6
        mov r2, r6
        movs r3, #0
        bl draw_disc
        add r0, r4, r6, lsl #1
        sub r1, r5, r6
        mov r2, r6
        movs r3, #0
        bl draw_disc
        sub r0, r4, r6, lsl #1  @ Pupils: black, radius u / 2, looking
        add r0, r0, r6, lsr #2  @ a little right and down
        sub r1, r5, r6
        add r1, r1, r6, lsr #2
        lsr r2, r6, #1
        movs r3, #1
        bl draw_disc
        add r0, r4, r6, lsl #1
        add r0, r0, r6, lsr #2
        sub r1, r5, r6
        add r1, r1, r6, lsr #2
        lsr r2, r6, #1
        movs r3, #1
        bl draw_disc
        sub r0, r4, r6          @ A smile: white, 2 u wide
        add r1, r5, r6, lsl #1
        lsl r2, r6, #1
        lsr r3, r6, #2
        movs r12, #0
        bl rect_c
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  level_intro: LEVEL 1, its name, how many berries
@ ----------------------------------------------------------------------------
level_intro:
        push {r4, lr}
        bl clear_screen
        add r0, r11, #U_BUF     @ LEVEL 1
        ldr r1, =STR_LEVEL
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        adds r1, #1
        movs r2, #1
        bl put_numz
        movs r1, #64
        add r2, r11, #U_BUF
        movs r3, #3
        bl buf_mid
        ldr r0, [r11, #U_LEVEL] @ Its name
        ldr r4, =LEVELTAB
        add r4, r4, r0, lsl #5
        ldr r0, [r11, #U_BASE]
        add r4, r0
        ldr r2, [r4, #24]
        add r2, r0
        movs r1, #104
        movs r3, #2
        bl buf_mid
        add r0, r11, #U_BUF     @ 30 BERRIES TO FIND
        ldrh r1, [r4, #20]
        movs r2, #2
        bl put_numz
        ldr r1, =STR_TOFIND
        bl put_str
        movs r1, #150
        add r2, r11, #U_BUF
        movs r3, #1
        bl buf_mid
        mov r0, #200            @ and Mochi
        movs r1, #194
        movs r2, #4
        bl big_blob
        bl refresh
        ldr r0, =MUS_START
        bl music_play
        mov r0, #1600
        bl wait_music
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  level_clear_screen: the level's score: 100 a berry, 1000 more for all
@  of them, and 20 a second under three minutes
@    r4 berries score    r5 all bonus    r6 time bonus    r7 y
@ ----------------------------------------------------------------------------
level_clear_screen:
        push {r4-r8, lr}
        ldr r4, [r11, #U_EATEN]
        movs r0, #100
        mul r4, r4, r0
        movs r5, #0
        ldr r0, [r11, #U_EATEN]
        ldr r1, [r11, #U_BERRIES]
        cmp r0, r1
        it ge
        movge r5, #1000
        ldr r0, [r11, #U_TICKS]
        movs r1, #60
        udiv r0, r0, r1
        str r0, [r11, #U_SECS]
        rsbs r6, r0, #180
        it lt
        movlt r6, #0
        movs r0, #20
        mul r6, r6, r0
        add r0, r4, r5
        add r0, r0, r6
        str r0, [r11, #U_LSCORE]
        ldr r1, [r11, #U_SCORE]
        add r1, r0
        str r1, [r11, #U_SCORE]
        bl clear_screen
        movs r1, #24
        ldr r2, =STR_CLEAR
        movs r3, #3
        bl text_mid
        add r0, r11, #U_BUF     @ BERRIES 25/30     2500
        ldr r1, =STR_BERRIES
        bl put_str
        ldr r1, [r11, #U_EATEN]
        movs r2, #2
        bl put_numz
        movs r1, #'/'
        strb r1, [r0], #1
        ldr r1, [r11, #U_BERRIES]
        movs r2, #2
        bl put_numz
        mov r1, r4
        movs r7, #80
        bl score_row
        cmp r5, #0              @ ALL THE BERRIES!   1000
        beq lc_time
        add r0, r11, #U_BUF
        ldr r1, =STR_ALL
        bl put_str
        mov r1, r5
        movs r7, #96
        bl score_row
lc_time:
        add r0, r11, #U_BUF     @ TIME 1:23        1940
        ldr r1, =STR_TIME
        bl put_str
        bl put_time
        mov r1, r6
        movs r7, #112
        bl score_row
        add r0, r11, #U_BUF     @ LEVEL           5440
        ldr r1, =STR_LEVELS
        bl put_str
        ldr r1, [r11, #U_LSCORE]
        movs r7, #136
        bl score_row
        add r0, r11, #U_BUF     @ SCORE          12345
        ldr r1, =STR_SCORE
        bl put_str
        ldr r1, [r11, #U_SCORE]
        movs r7, #152
        bl score_row
        mov r0, #200
        movs r1, #198
        movs r2, #4
        bl big_blob
        bl refresh
        ldr r0, =MUS_CLEAR
        bl music_play
        mov r0, #800
        bl wait_music
        bl flush_keys
        bl wait_key_music
        bl music_stop
        pop {r4-r8, pc}

@ score_row: U_BUF holds the label (r0 its end), r1 = points, r7 = y:
@ the label at x 96 and the points right-aligned at x 304
score_row:
        push {r4, lr}
        mov r4, r1
        movs r0, #96
        mov r1, r7
        add r2, r11, #U_BUF
        movs r3, #1
        bl draw_text
        add r0, r11, #U_BUF
        mov r1, r4
        movs r2, #6
        bl put_numz
        mov r0, #256
        mov r1, r7
        add r2, r11, #U_BUF
        movs r3, #1
        bl draw_text
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  pause_screen: -> r0 = 1 to quit the level, 0 to go on
@ ----------------------------------------------------------------------------
pause_screen:
        push {r4, lr}
        bl sound_silence
        ldr r0, =SFX_PAUSE
        bl sfx_play
ps_draw:
        mov r0, #96             @ A box over the play area
        movs r1, #84
        mov r2, #208
        movs r3, #76
        movs r12, #1
        bl rect_c
        mov r0, #98
        movs r1, #86
        mov r2, #204
        movs r3, #72
        movs r12, #0
        bl rect_c
        movs r1, #94
        ldr r2, =STR_PAUSED
        movs r3, #2
        bl text_mid
        movs r1, #118
        ldr r2, =STR_GOON
        movs r3, #1
        bl text_mid
        movs r1, #130
        ldr r2, =STR_QUIT
        movs r3, #1
        bl text_mid
        ldr r2, =STR_SNDON
        ldr r0, [r11, #U_SND]
        cmp r0, #0
        it eq
        ldreq r2, =STR_SNDOFF
        movs r1, #142
        movs r3, #1
        bl text_mid
        bl refresh
        bl flush_keys
ps_key:
        bl wait_key_music
        cmp r0, #K_0
        bne ps_exit
        bl toggle_sound
        b ps_draw
ps_exit:
        cmp r0, #K_EXIT
        ite eq
        moveq r0, #1
        movne r0, #0
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  the_end_screen: all three levels done
@ ----------------------------------------------------------------------------
the_end_screen:
        push {r4, lr}
        bl clear_screen
        movs r1, #20
        ldr r2, =STR_END
        movs r3, #4
        bl text_mid
        movs r1, #64
        ldr r2, =STR_THANKS
        movs r3, #1
        bl text_mid
        add r0, r11, #U_BUF
        ldr r1, =STR_SCORE
        bl put_str
        ldr r1, [r11, #U_SCORE]
        movs r2, #6
        bl put_numz
        movs r1, #84
        add r2, r11, #U_BUF
        movs r3, #2
        bl buf_mid
        add r0, r11, #U_BUF
        ldr r1, =STR_BEST
        bl put_str
        ldr r1, [r11, #U_BEST]
        movs r2, #6
        bl put_numz
        movs r1, #108
        add r2, r11, #U_BUF
        movs r3, #1
        bl buf_mid
        mov r0, #200
        movs r1, #172
        movs r2, #8
        bl big_blob
        bl refresh
        ldr r0, =MUS_END
        bl music_play
        mov r0, #1000
        bl wait_music
        bl flush_keys
        bl wait_key_music
        bl music_stop
        pop {r4, pc}
        .ltorg

@ no_memory_screen: not enough RPL memory for the scratch area: say so,
@ wait for a key
no_memory_screen:
        push {r4, lr}
        bl clear_screen
        movs r1, #90
        ldr r2, =STR_NOMEM
        movs r3, #2
        bl text_mid
        movs r1, #130
        ldr r2, =STR_NOMEM2
        movs r3, #1
        bl text_mid
        bl refresh
        bl flush_keys
        bl wait_key
        pop {r4, pc}
        .ltorg

STR_NOMEM:      .asciz "NOT ENOUGH MEMORY"
STR_NOMEM2:     .asciz "MOCHI NEEDS ABOUT 12 KB OF FREE MEMORY"
STR_TITLE:      .asciz "MOCHI"
STR_HELP1:      .asciz "4 6: TILT   8: SQUASH, LET GO: JUMP   2: SPLIT"
STR_HELP2:      .asciz "BERRIES MAKE MOCHI BIG - TOUCHING MOCHIS MERGE"
STR_HELP3:      .asciz "ENTER: PLAY    0: SOUND    EXIT: QUIT"
STR_BEST:       .asciz "BEST "
STR_SOUND:      .asciz "    SOUND "
STR_ON:         .asciz "ON"
STR_OFF:        .asciz "OFF"
STR_LEVEL:      .asciz "LEVEL "
STR_TOFIND:     .asciz " BERRIES TO FIND"
STR_CLEAR:      .asciz "LEVEL CLEAR!"
STR_BERRIES:    .asciz "BERRIES "
STR_ALL:        .asciz "ALL OF THEM!"
STR_TIME:       .asciz "TIME "
STR_LEVELS:     .asciz "LEVEL"
STR_SCORE:      .asciz "SCORE "
STR_PAUSED:     .asciz "PAUSED"
STR_GOON:       .asciz "ANY KEY: GO ON"
STR_QUIT:       .asciz "EXIT: QUIT THE LEVEL"
STR_SNDON:      .asciz "0: SOUND (ON)"
STR_SNDOFF:     .asciz "0: SOUND (OFF)"
STR_END:        .asciz "THE END"
STR_THANKS:     .asciz "MOCHI MADE IT HOME. THANK YOU FOR PLAYING!"
STR_VERSION:    .asciz "MOCHI $VERSION$"
        .align 2
