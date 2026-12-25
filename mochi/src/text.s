@ ============================================================================
@  The score line, discs; then rectangles, text, keys,
@  time and power (the same as in Bolt)
@ ============================================================================

@ ----------------------------------------------------------------------------
@  draw_hud: the score line, screen lines 0 to 15
@  BERRIES 12/30   SCORE 001200   TIME 1:05
@ ----------------------------------------------------------------------------
draw_hud:
        push {r4, lr}
        movs r0, #0
        movs r1, #0
        mov r2, #400
        movs r3, #15
        movs r12, #0
        bl rect_c
        movs r0, #0             @ A line under it
        movs r1, #15
        mov r2, #400
        movs r3, #1
        movs r12, #1
        bl rect_c
        add r0, r11, #U_BUF     @ BERRIES 012/030
        ldr r1, =STR_BERRIES
        bl put_str
        ldr r1, [r11, #U_EATEN]
        movs r2, #3
        bl put_numz
        movs r1, #'/'
        strb r1, [r0], #1
        ldr r1, [r11, #U_BERRIES]
        movs r2, #3
        bl put_numz
        movs r0, #4
        bl hud_buf
        add r0, r11, #U_BUF     @ SCORE 001200: the game's, and 100 a
        ldr r1, =STR_SCORE      @ berry in this level
        bl put_str
        ldr r1, [r11, #U_EATEN]
        movs r2, #100
        ldr r3, [r11, #U_SCORE]
        mla r1, r1, r2, r3
        movs r2, #6
        bl put_numz
        movs r0, #140
        bl hud_buf
        add r0, r11, #U_BUF     @ TIME 1:05
        ldr r1, =STR_TIME
        bl put_str
        bl put_time
        movs r0, #248
        bl hud_buf
        pop {r4, pc}

@ hud_buf: r0 = x: draw U_BUF on the score line
hud_buf:
        movs r1, #4
        add r2, r11, #U_BUF
        movs r3, #1
        b draw_text

@ put_time: r0 = where to write: the level's time, m:ss (at most 9:59)
put_time:
        push {r4, lr}
        ldr r1, [r11, #U_TICKS]
        movs r2, #60
        udiv r1, r1, r2         @ Seconds
        movw r2, #599
        cmp r1, r2
        it gt
        movgt r1, r2
        movs r2, #60
        udiv r4, r1, r2         @ Minutes
        mls r1, r4, r2, r1
        adds r4, #'0'
        strb r4, [r0], #1
        movs r2, #':'
        strb r2, [r0], #1
        movs r2, #2
        bl put_numz
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  draw_disc: r0 = centre x, r1 = centre y, r2 = radius, r3 = colour
@  (0 white, 1 black): a filled disc, row by row (the screens)
@    r4 x    r5 y    r6 radius    r7 colour    r8 dy
@ ----------------------------------------------------------------------------
draw_disc:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        neg r8, r2
dd_row:
        mul r0, r6, r6          @ Half width = sqrt(r^2 - dy^2 + r / 2)
        mls r0, r8, r8, r0
        add r0, r0, r6, lsr #1
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vsqrt.f32 s0, s0
        vcvt.s32.f32 s0, s0
        vmov r2, s0
        sub r0, r4, r2
        add r1, r5, r8
        lsl r2, r2, #1
        adds r2, #1
        movs r3, #1
        mov r12, r7
        bl rect_c
        adds r8, #1
        cmp r8, r6
        ble dd_row
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  Pixels, rectangles, text (screens and score line)
@ ============================================================================

@ fill_rect: r0 = x, r1 = y, r2 = width, r3 = height, in U_MODE colour
@ (0 white, 1 black). Clipped to the screen.
@    r4 x    r5 y    r6 width    r7 last y + 1    r8 colour
fill_rect:
        push {r4-r8, r10, r11, lr}
        cmp r0, #0              @ Clip left and top
        itt lt
        addlt r2, r2, r0
        movlt r0, #0
        cmp r1, #0
        itt lt
        addlt r3, r3, r1
        movlt r1, #0
        add r12, r0, r2         @ and right and bottom
        cmp r12, #400
        itt gt
        movgt r2, #400
        subgt r2, r2, r0
        add r12, r1, r3
        cmp r12, #240
        itt gt
        movgt r3, #240
        subgt r3, r3, r1
        cmp r2, #0
        ble fr_done
        cmp r3, #0
        ble fr_done
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r7, r1, r3
        ldr r8, [r11, #U_MODE]
fr_y:
        cmp r5, r7
        bge fr_done
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r5, r1, r0
        movw r1, #399
        sub r1, r1, r4
        add r10, r0, r1, lsr #3
        and r1, r1, #7
        movs r2, #1
        lsl r12, r2, r1
        mov r3, r6
fr_x:
        ldrb r0, [r10]
        cmp r8, #0
        ite eq
        orreq r0, r0, r12       @ White: set
        bicne r0, r0, r12       @ Black: clear
        strb r0, [r10]
        lsrs r12, r12, #1
        bne fr_same
        mov r12, #0x80
        sub r10, r10, #1
fr_same:
        subs r3, #1
        bne fr_x
        adds r5, #1
        b fr_y
fr_done:
        pop {r4-r8, r10, r11, pc}

@ rect_c: fill_rect with the colour in r12
rect_c:
        str r12, [r11, #U_MODE]
        b fill_rect

@ clear_screen: all white (not sent). fill_black: all black.
clear_screen:
        movs r12, #0
        b cs_fill
fill_black:
        movs r12, #1
cs_fill:
        movs r0, #0
        movs r1, #0
        mov r2, #400
        movs r3, #240
        b rect_c

@ refresh: send the whole screen
refresh:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #FORCED_REFRESH
        bx r3

@ ----------------------------------------------------------------------------
@  draw_char: r0 = x, r1 = y, r2 = character, r3 = flags: bits 0-3 the
@  size (1 = 8x8 pixels, 2 = 16x16, ...), bit 4 white instead of black.
@  Only the character's own pixels are drawn.
@    r4 x    r5 y    r6 glyph    r7 size    r8 row bits    r10 column
@ ----------------------------------------------------------------------------
draw_char:
        push {r4-r8, r10, r11, lr}
        mov r4, r0
        mov r5, r1
        subs r2, #32
        cmp r2, #63
        bls dc_ok
        cmp r2, #90 - 32 + 32   @ Small letters: as capitals
        bhi dc_space
        subs r2, #32
        b dc_ok
dc_space:
        movs r2, #0
dc_ok:
        ldr r6, =FONT8
        ldr r0, [r11, #U_BASE]
        add r6, r0
        add r6, r6, r2, lsl #3
        and r7, r3, #15
        ubfx r0, r3, #4, #1
        eor r0, r0, #1          @ Colour: 1 black, 0 white
        str r0, [r11, #U_MODE]
        movs r0, #8
        str r0, [sp, #-8]!      @ Rows left
dc_row:
        ldrb r8, [r6], #1
        mov r10, r4
dc_col:
        cmp r8, #0
        beq dc_nrow
        tst r8, #0x80
        beq dc_skip
        mov r0, r10
        mov r1, r5
        mov r2, r7
        mov r3, r7
        bl fill_rect
dc_skip:
        lsl r8, r8, #1
        and r8, r8, #0xFF
        add r10, r10, r7
        b dc_col
dc_nrow:
        add r5, r5, r7
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dc_row
        add sp, sp, #8
        pop {r4-r8, r10, r11, pc}

@ draw_text: r0 = x, r1 = y, r2 = text address, r3 = flags (as
@ draw_char) -> r0 = x after the text
draw_text:
        push {r4-r7, r8, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dt_loop:
        ldrb r2, [r6], #1
        cmp r2, #0
        beq dt_done
        mov r0, r4
        mov r1, r5
        mov r3, r7
        bl draw_char
        and r0, r7, #15
        add r4, r4, r0, lsl #3
        b dt_loop
dt_done:
        mov r0, r4
        pop {r4-r7, r8, pc}

@ text_at: draw_text with r2 = label of a text in the program
text_at:
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b draw_text

@ text_mid: r1 = y, r2 = label, r3 = flags: the text centred
text_mid:
        ldr r12, [r11, #U_BASE]
        add r2, r12
@ buf_mid: the same for a text at address r2
buf_mid:
        push {r4-r6, lr}
        mov r4, r1
        mov r5, r2
        mov r6, r3
        mov r0, r2
        bl cstrlen
        and r1, r6, #15         @ Width = length * 8 * size
        mul r0, r0, r1
        lsl r0, r0, #3
        rsb r0, r0, #400
        asr r0, r0, #1
        mov r1, r4
        mov r2, r5
        mov r3, r6
        bl draw_text
        pop {r4-r6, pc}

@ put_str: r0 = where to write, r1 = label of a text -> r0 = end (a zero
@ is stored there). put_cstr: the same with r1 = an address.
put_str:
        ldr r2, [r11, #U_BASE]
        add r1, r2
put_cstr:
        ldrb r2, [r1], #1
        strb r2, [r0], #1
        cmp r2, #0
        bne put_cstr
        subs r0, #1
        bx lr

@ put_numz: r0 = where to write, r1 = number, r2 = digits (with leading
@ zeros) -> r0 = end
put_numz:
        add r0, r0, r2
        movs r3, #0
        strb r3, [r0]
        mov r12, r0
pn_loop:
        movs r3, #10
        udiv r3, r1, r3
        add r3, r3, r3, lsl #2  @ r1 - 10 * (r1 / 10)
        sub r3, r1, r3, lsl #1
        adds r3, #48
        strb r3, [r12, #-1]!
        movs r3, #10
        udiv r1, r1, r3
        subs r2, #1
        bne pn_loop
        bx lr

@ ============================================================================
@  Keys, time and power
@ ============================================================================

@ now_ms: -> r0 = milliseconds since power-up
now_ms:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #CURRENT_MS
        bx r3

@ wait_ms: r0 = milliseconds to wait
wait_ms:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_DELAY
        bx r3

@ wait_key: -> r0 = next key pressed (sleeps meanwhile, see power_wait)
wait_key:
        push {r4, lr}
wk_loop:
        bl power_wait
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        cmp r0, #0
        ble wk_loop
        cmp r0, #44
        bgt wk_loop
        pop {r4, pc}

@ flush_keys: forget the keys waiting
flush_keys:
        push {r4, lr}
fk_loop:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne fk_done
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        b fk_loop
fk_done:
        pop {r4, pc}

@ power_wait: sleep until a key comes, and switch off when DMCP's
@ auto-off time is up, as DB48x does (screen inverted while off, ON
@ wakes it up). Same as in Chess, see there for the details.
power_wait:
        push {r4, r5, r6, lr}
        ldr r4, [r11, #U_SDB]
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END
        beq pw_keys
        tst r5, #ST_SUSPENDED
        bne pw_sleep
        b pw_state
pw_keys:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        beq pw_state
pw_sleep:
        ldr r0, [r4]
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_SLEEP
        blx r3
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other
        tst r5, #ST_SUSPENDED
        bne pw_loop
        bl sound_silence
        bl invert_screen
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_REFRESH_WAIT
        blx r3
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_CRITICAL_START
        blx r3
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_POWER_OFF
        blx r3
        bl timers_off
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_CRITICAL_END
        blx r3
        b pw_loop
pw_other:
        tst r5, #ST_CLK_WKUP_FLAG
        beq pw_power
        ldr r0, [r4]
        bic r0, r0, #ST_CLK_WKUP_FLAG
        str r0, [r4]
        b pw_loop
pw_power:
        tst r5, #ST_POWER_CHANGE
        beq pw_awake
        ldr r0, [r4]
        bic r0, r0, #ST_POWER_CHANGE
        str r0, [r4]
        bl timers_off
        b pw_loop
pw_awake:
        ldr r0, [r4]
        orr r0, r0, #ST_RUNNING
        str r0, [r4]
        tst r0, #ST_OFF
        beq pw_done
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_POWER_ON
        blx r3
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #RTC_WAKEUP_DELAY
        blx r3
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys
        bl invert_screen
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, r6, pc}

timers_off:
        push {r4, lr}
        movs r0, #0
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_TIMER_DISABLE
        blx r3
        movs r0, #1
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_TIMER_DISABLE
        blx r3
        pop {r4, pc}

@ invert_screen: flip every pixel and send the screen
invert_screen:
        ldr r0, [r11, #U_LCD]
        movs r1, #240
is_line:
        movs r2, #0
is_byte:
        ldrb r3, [r0, r2]
        mvn r3, r3
        strb r3, [r0, r2]
        adds r2, #1
        cmp r2, #50
        blt is_byte
        adds r0, #52
        subs r1, #1
        bne is_line
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #FORCED_REFRESH
        bx r3
        .ltorg
