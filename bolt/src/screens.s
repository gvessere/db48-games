@ ============================================================================
@  Screens: title, level intro, pause, game over, the end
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
        movs r1, #14            @ BOLT, big
        ldr r2, =STR_TITLE
        movs r3, #6
        bl text_mid
        movs r1, #66
        ldr r2, =STR_SUB
        movs r3, #1
        bl text_mid
        movs r0, #0             @ A strip of ground with the cast on it
        movs r1, #128
        bl ground_strip
        movs r0, #176           @ Bolt in the middle,
        movs r1, #80
        movs r2, #SPR_HERO_S_STAND
        movs r3, #3
        bl draw_sprite
        movs r0, #80            @ a crawler on the left,
        movs r1, #96
        movs r2, #SPR_CRAWL
        movs r3, #2
        bl draw_sprite
        movs r0, #288           @ a snail on the right
        movs r1, #80
        movs r2, #SPR_SNAIL1
        movs r3, #2
        bl draw_sprite
        movs r1, #150
        ldr r2, =STR_START
        movs r3, #1
        bl text_mid
        movs r1, #164
        ldr r2, =STR_QUIT
        movs r3, #1
        bl text_mid
        add r0, r11, #U_BUF     @ TOP 000000
        ldr r1, =STR_TOP
        bl put_str
        ldr r1, [r11, #U_BEST]
        movs r2, #6
        bl put_numz
        ldr r1, =STR_SNDON      @    0 SOUND ON / OFF
        ldr r2, [r11, #U_SND]
        cmp r2, #0
        it eq
        ldreq r1, =STR_SNDOFF
        bl put_str
        movs r1, #184
        add r2, r11, #U_BUF
        movs r3, #1
        bl buf_mid
        movs r1, #204
        ldr r2, =STR_KEYS
        movs r3, #1
        bl text_mid
        movs r1, #224
        ldr r2, =STR_BY
        movs r3, #1
        bl text_mid
        bl refresh
        bl flush_keys
ts_key:
        bl wait_key_music       @ The title tune plays meanwhile
        cmp r0, #K_ENTER
        beq ts_play
        cmp r0, #K_0            @ 0: sound on or off
        bne ts_exit
        bl toggle_sound
        b ts_draw
ts_exit:
        cmp r0, #K_EXIT
        bne ts_key
        movs r0, #0
        pop {r4, pc}
ts_play:
        movs r0, #1
        pop {r4, pc}

@ ground_strip: r0 = x, r1 = y: a row of ground tiles across the screen
ground_strip:
        push {r4, r5, r6, lr}
        mov r4, r0
        mov r5, r1
gs_loop:
        mov r0, r4
        mov r1, r5
        movs r2, #1
        bl draw_tile
        adds r4, #16
        cmp r4, #400
        blt gs_loop
        pop {r4, r5, r6, pc}

@ draw_tile: r0 = x, r1 = y, r2 = tile (screens: ink black, rest white)
@    r4 x    r5 y    r6 rows    r7 row bits    r8 column
draw_tile:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        ldr r6, =TILEGFX
        ldr r0, [r11, #U_BASE]
        add r6, r0
        add r6, r6, r2, lsl #5
        movs r0, #16
        str r0, [sp, #-8]!
dtl_row:
        ldrh r7, [r6], #2
        movs r8, #0
dtl_col:
        rsb r0, r8, #15
        lsr r0, r7, r0
        and r0, r0, #1
        str r0, [r11, #U_MODE]
        add r0, r4, r8
        mov r1, r5
        movs r2, #1
        movs r3, #1
        bl fill_rect
        adds r8, #1
        cmp r8, #16
        blt dtl_col
        adds r5, #1
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dtl_row
        add sp, sp, #8
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  level_intro: WORLD 1-1 and the lives left, white on black, for a
@  moment
@ ----------------------------------------------------------------------------
level_intro:
        push {r4, lr}
        bl fill_black
        add r0, r11, #U_BUF
        bl put_world
        movs r1, #80
        add r2, r11, #U_BUF
        movs r3, #0x12          @ Size 2, white
        bl buf_mid
        movs r0, #160
        movs r1, #120
        movs r2, #SPR_HERO_S_STAND
        movs r3, #2
        bl draw_sprite
        add r0, r11, #U_BUF     @ * 3
        ldr r1, =STR_TIMES
        bl put_str
        ldr r1, [r11, #U_LIVES]
        movs r2, #1
        cmp r1, #10
        it ge
        movge r2, #2
        bl put_numz
        movs r0, #200
        movs r1, #128
        add r2, r11, #U_BUF
        movs r3, #0x12
        bl draw_text
        bl refresh
        ldr r0, =MUS_START
        bl music_play
        mov r0, #1800
        bl wait_music
        bl music_stop
        bl flush_keys
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  pause_screen: -> r0 = 1 to quit to the title, 0 to go on
@  A box over the game. ENTER or R/S goes on, EXIT quits. While the
@  calculator waits here, it can switch itself off (power_wait).
@ ----------------------------------------------------------------------------
pause_screen:
        push {r4, lr}
        bl sound_silence
        movs r0, #100
        movs r1, #70
        mov r2, #200
        movs r3, #100
        movs r12, #1
        bl rect_c
        movs r0, #103
        movs r1, #73
        movs r2, #194
        movs r3, #94
        movs r12, #0
        bl rect_c
        movs r1, #84
        ldr r2, =STR_PAUSED
        movs r3, #2
        bl text_mid
        movs r1, #116
        ldr r2, =STR_RESUME
        movs r3, #1
        bl text_mid
        movs r1, #136
        ldr r2, =STR_QUITGAME
        movs r3, #1
        bl text_mid
        bl refresh
        bl flush_keys
ps_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq ps_quit
        cmp r0, #K_ENTER
        it ne
        cmpne r0, #K_RS
        bne ps_key
        bl flush_keys
        movs r0, #0
        pop {r4, pc}
ps_quit:
        movs r0, #1
        pop {r4, pc}

@ game_over_screen: GAME OVER for two seconds
game_over_screen:
        push {r4, lr}
        bl fill_black
        movs r1, #96
        ldr r2, =STR_GAMEOVER
        movs r3, #0x13
        bl text_mid
        bl refresh
        ldr r0, =MUS_OVER
        bl music_play
        mov r0, #3200
        bl wait_music
        bl music_stop
        bl flush_keys
        pop {r4, pc}

@ the_end_screen: all levels done
the_end_screen:
        push {r4, lr}
        ldr r0, =MUS_END
        bl music_play
        bl clear_screen
        movs r1, #40
        ldr r2, =STR_WELL
        movs r3, #2
        bl text_mid
        movs r1, #72
        ldr r2, =STR_ALL
        movs r3, #1
        bl text_mid
        movs r0, #176
        movs r1, #96
        movs r2, #SPR_HERO_B_STAND
        movs r3, #1
        bl draw_sprite
        movs r0, #208
        movs r1, #112
        movs r2, #SPR_BATTERY
        movs r3, #1
        bl draw_sprite
        add r0, r11, #U_BUF
        ldr r1, =STR_SCORE
        bl put_str
        ldr r1, [r11, #U_SCORE]
        movs r2, #6
        bl put_numz
        movs r1, #150
        add r2, r11, #U_BUF
        movs r3, #2
        bl buf_mid
        movs r1, #200
        ldr r2, =STR_PRESS
        movs r3, #1
        bl text_mid
        bl refresh
        bl flush_keys
te_key:
        bl wait_key_music
        cmp r0, #K_ENTER
        it ne
        cmpne r0, #K_EXIT
        bne te_key
        bl music_stop
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Texts
@ ============================================================================
STR_TITLE:      .asciz "BOLT"
STR_SUB:        .asciz "A PLATFORM ADVENTURE FOR DB48X"
STR_START:      .asciz "ENTER  START"
STR_QUIT:       .asciz "EXIT   QUIT "
STR_TOP:        .asciz "TOP "
STR_SNDON:      .asciz "    0 SOUND ON"
STR_SNDOFF:     .asciz "    0 SOUND OFF"
STR_KEYS:       .asciz "4 6 MOVE  8 + ENTER JUMP  R/S PAUSE"
STR_BY:         .asciz "BY GERY VESSERE & CLAUDE CODE"
STR_SCORE:      .asciz "SCORE "
STR_COINS:      .asciz "$*"
STR_LIVES:      .asciz "BOLT*"
STR_TIME:       .asciz "TIME "
STR_WORLD:      .asciz "WORLD "
STR_TIMES:      .asciz "* "
STR_PAUSED:     .asciz "PAUSED"
STR_RESUME:     .asciz "ENTER  RESUME"
STR_QUITGAME:   .asciz "EXIT   QUIT "
STR_GAMEOVER:   .asciz "GAME OVER"
STR_WELL:       .asciz "WELL DONE, BOLT!"
STR_ALL:        .asciz "ALL THREE LEVELS CLEARED"
STR_PRESS:      .asciz "PRESS ENTER"
        .align 2
