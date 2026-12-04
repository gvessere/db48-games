@ ============================================================================
@  Keys and time
@ ============================================================================
wait_key:                       @ -> r0 = next key pressed
        push {r4, lr}
wk_loop:
        bl power_wait           @ Sleep until there is a key
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #0
        ble wk_loop
        cmp r0, #44             @ Ignore releases and odd codes
        bgt wk_loop
        pop {r4, pc}

@ Wait for a key in the lowest power state, and handle the auto-off
@ timer, like DB48x's power_check(): when DMCP asks us to stop
@ (STAT_PGM_END), invert the screen so that it shows we are off, switch
@ the LCD off and sleep. Only EXIT (ON) wakes the calculator up then;
@ that key is dropped and the screen comes back as it was.
power_wait:
        push {r4, r5, lr}
        ldr r4, =SDB
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END
        beq pw_keys
        tst r5, #ST_SUSPENDED   @ Off already: sleep on
        bne pw_sleep
        b pw_state
pw_keys:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        beq pw_state            @ A key is waiting
pw_sleep:
        ldr r0, [r4]
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        ldr r3, =SYS_SLEEP      @ Until a key, a timer or the clock
        blx r3
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other
        tst r5, #ST_SUSPENDED
        bne pw_loop
        bl invert_screen        @ Switch off
        ldr r3, =LCD_REFRESH_WAIT
        blx r3
        ldr r3, =SYS_CRITICAL_START
        blx r3
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0
        ldr r3, =LCD_POWER_OFF
        blx r3
        bl timers_off
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        ldr r3, =SYS_CRITICAL_END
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
        ldr r3, =LCD_POWER_ON   @ Back on: restore the screen
        blx r3
        ldr r3, =RTC_WAKEUP_DELAY
        blx r3
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys           @ The key that woke us up
        bl invert_screen
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, pc}

timers_off:
        push {r4, lr}
        movs r0, #0
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        movs r0, #1
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        pop {r4, pc}

invert_screen:                  @ Invert every pixel and show it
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
        ldr r3, =FORCED_REFRESH
        bx r3

flush_keys:                     @ Drop keys typed in a hurry
        push {r4, lr}
fk_loop:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne fk_done
        ldr r3, =KEY_POP
        blx r3
        b fk_loop
fk_done:
        pop {r4, pc}

now_ms:
        ldr r3, =CURRENT_MS
        bx r3

@ Called by the search every 1024 positions: EXIT stops it, and so does
@ thinking for more than 30 seconds
poll:
        push {r4, lr}
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pl_time
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #K_EXIT
        beq pl_stop
pl_time:
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        movw r1, #30000
        cmp r0, r1
        blo pl_done
pl_stop:
        movs r0, #1
        str r0, [r11, #ABORT]
pl_done:
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Screen: pixel (x, y) is bit (399 - x) of line y, and black is a clear bit
@ ============================================================================
plot:                           @ r0 = x, r1 = y, r2 = 1 black / 0 white
        cmp r0, #400            @ Uses r0, r1, r3, r12
        it hs
        bxhs lr
        cmp r1, #240
        it hs
        bxhs lr
        ldr r3, [r11, #U_LCD]
        movs r12, #52
        mla r3, r1, r12, r3
        movw r1, #399
        sub r0, r1, r0
        add r3, r3, r0, lsr #3
        and r0, r0, #7
        movs r1, #1
        lsls r1, r0
        ldrb r0, [r3]
        cmp r2, #0
        ite ne
        bicne r0, r0, r1
        orreq r0, r0, r1
        strb r0, [r3]
        bx lr

fill_rect:                      @ r0 = x, r1 = y, r2 = w, r3 = h,
        push {r4-r8, r10, lr}   @ colour in U_MODE: 0 white, 1 black,
        cmp r2, #0              @ 2 grey (1 pixel in 4), 3 dots (black
        ble fr_done             @ on every other pixel, rest untouched)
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
        mla r0, r5, r1, r0      @ Line address
        movw r1, #399
        sub r1, r1, r4          @ Bit number of the first pixel
        add r10, r0, r1, lsr #3 @ r10 = byte
        and r1, r1, #7
        movs r2, #1
        lsl r12, r2, r1         @ r12 = bit in it
        mov r3, r6              @ r3 = pixels left
        add r2, r4, r5          @ r2 = x + y for the patterns
fr_x:
        ldrb r0, [r10]
        cmp r8, #1
        beq fr_black
        blo fr_white
        cmp r8, #2
        bne fr_dots
        tst r2, #3
        beq fr_black
fr_white:
        orr r0, r0, r12         @ White is a set bit
        b fr_store
fr_dots:
        tst r2, #1
        bne fr_next
fr_black:
        bic r0, r0, r12
fr_store:
        strb r0, [r10]
fr_next:
        adds r2, #1
        lsrs r12, r12, #1       @ Next pixel to the right is the
        bne fr_same             @ next lower bit
        mov r12, #0x80
        sub r10, r10, #1
fr_same:
        subs r3, #1
        bne fr_x
        adds r5, #1
        b fr_y
fr_done:
        pop {r4-r8, r10, pc}

set_mode:                       @ r0 = colour
        str r0, [r11, #U_MODE]
        bx lr

rect_c:                         @ fill_rect with colour r12
        str r12, [r11, #U_MODE]
        b fill_rect

outline:                        @ r0 = x, r1 = y, r2 = w, r3 = h, colour r12
        push {r4-r7, lr}        @ One-pixel frame
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        str r12, [r11, #U_MODE]
        movs r3, #1
        bl fill_rect
        mov r0, r4
        add r1, r5, r7
        subs r1, #1
        mov r2, r6
        movs r3, #1
        bl fill_rect
        mov r0, r4
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        add r0, r4, r6
        subs r0, #1
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        pop {r4-r7, pc}

draw_mask:                      @ r0 = x, r1 = y, r2 = rows of 32 bits,
        push {r4-r8, r10, lr}   @ r3 = row count. Draws the set bits
        mov r4, r0              @ in the colour U_MODE (bit 0 leftmost)
        mov r5, r1
        mov r6, r2
        mov r7, r3
dm_row:
        cmp r7, #0
        beq dm_done
        ldr r10, [r6], #4
        mov r8, r4
dm_bit:
        cmp r10, #0
        beq dm_next
        tst r10, #1
        beq dm_skip
        mov r0, r8
        mov r1, r5
        ldr r2, [r11, #U_MODE]
        bl plot
dm_skip:
        lsr r10, r10, #1
        add r8, r8, #1
        b dm_bit
dm_next:
        adds r5, #1
        subs r7, #1
        b dm_row
dm_done:
        pop {r4-r8, r10, pc}

draw_piece:                     @ r0 = x, r1 = y, r2 = piece code
        push {r4-r6, lr}        @ Outline in the other colour, then the body
        mov r4, r0
        mov r5, r1
        mov r6, r2
        and r0, r6, #8
        movs r1, #1
        cmp r0, #0
        it ne
        movne r1, #0
        str r1, [r11, #U_MODE]
        and r0, r6, #7
        subs r0, #1
        movs r1, #104
        mul r0, r0, r1
        ldr r2, =HALOS
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        subs r0, r4, #1
        subs r1, r5, #1
        movs r3, #26
        bl draw_mask
        and r0, r6, #8
        movs r1, #0
        cmp r0, #0
        it ne
        movne r1, #1
        str r1, [r11, #U_MODE]
        and r0, r6, #7
        subs r0, #1
        movs r1, #96
        mul r0, r0, r1
        ldr r2, =SPRITES
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        mov r0, r4
        mov r1, r5
        movs r3, #24
        bl draw_mask
        pop {r4-r6, pc}

clear_screen:                   @ Whole screen white
        ldr r0, [r11, #U_LCD]
        movs r1, #240
        mvn r2, #0
cs_line:
        movs r3, #0
cs_byte:
        strb r2, [r0, r3]
        adds r3, #1
        cmp r3, #50
        blt cs_byte
        adds r0, #52
        subs r1, #1
        bne cs_line
        bx lr

refresh:
        ldr r3, =FORCED_REFRESH
        bx r3

write_line:                     @ r0 = screen line to send, done
        push {r4, lr}           @ the same way as DB48x itself
        ldr r1, [r11, #U_LCD]
        movs r2, #52
        mla r4, r0, r2, r1
        subs r4, #2             @ r4 = line header
        movs r1, #1
        strb r1, [r4]
        rsb r1, r0, #240
        strb r1, [r4, #1]       @ Line number, counted from the bottom
        mov r0, r4
        ldr r3, =LCD_WRITE_LINE
        blx r3
        movs r1, #0
        strb r1, [r4]
        pop {r4, pc}

send_lines:                     @ r0 = first line, r1 = last line
        push {r4, r5, lr}
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #239
        it gt
        movgt r1, #239
        mov r4, r0
        mov r5, r1
sl_loop:
        cmp r4, r5
        bgt sl_done
        mov r0, r4
        bl write_line
        adds r4, #1
        b sl_loop
sl_done:
        pop {r4, r5, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Text: 6x13 font. flags: 1 bold, 2 white on black, 4 double size
@ ----------------------------------------------------------------------------
draw_char:                      @ r0 = x, r1 = y, r2 = character, r3 = flags
        push {r4-r8, r10, lr}
        sub sp, sp, #12
        mov r4, r0
        mov r5, r1
        subs r2, #32
        cmp r2, #94
        bls dc_ok
        movs r2, #0
dc_ok:
        movs r0, #FH
        mul r2, r2, r0
        and r0, r3, #1          @ Extra bold (double size only): each row
        str r0, [sp, #8]        @ OR'ed with itself moved one pixel
        ldr r0, =FONT
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r6, r2, r0          @ r6 = glyph
        lsr r8, r3, #1
        and r8, r8, #1          @ r8 = 1 for white on black
        tst r3, #4
        beq dc_scale
        movs r7, #2             @ r7 = pixel size
        b dc_big
dc_scale:                       @ Normal size: write the pixels directly
        movs r7, #FH
dc_srow:
        ldrb r10, [r6], #1
        cmp r8, #0
        it ne
        eorne r10, r10, #FMASK
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r5, r1, r0
        movw r1, #399
        sub r1, r1, r4
        add r2, r0, r1, lsr #3
        and r1, r1, #7
        movs r3, #1
        lsl r12, r3, r1
        movs r3, #FW
dc_spix:
        ldrb r0, [r2]
        tst r10, #1
        ite ne
        bicne r0, r0, r12
        orreq r0, r0, r12
        strb r0, [r2]
        lsr r10, r10, #1
        lsrs r12, r12, #1
        bne dc_ssame
        mov r12, #0x80
        subs r2, #1
dc_ssame:
        subs r3, #1
        bne dc_spix
        adds r5, #1
        subs r7, #1
        bne dc_srow
        add sp, sp, #12
        pop {r4-r8, r10, pc}
dc_big:
        movs r0, #FH
        str r0, [sp]
dc_row:
        ldrb r10, [r6], #1
        ldr r0, [sp, #8]
        cmp r0, #0
        beq dc_bnb
        orr r10, r10, r10, lsl #1
        and r10, r10, #FMASK
dc_bnb:
        movs r0, #0
        str r0, [sp, #4]
dc_col:
        ldr r0, [sp, #4]
        cmp r0, #FW
        bge dc_nrow
        lsr r1, r10, r0
        and r1, r1, #1
        eor r1, r1, r8
        str r1, [r11, #U_MODE]
        mul r0, r0, r7
        add r0, r4, r0
        mov r1, r5
        mov r2, r7
        mov r3, r7
        bl fill_rect
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        b dc_col
dc_nrow:
        add r5, r5, r7
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dc_row
        add sp, sp, #12
        pop {r4-r8, r10, pc}

draw_text:                      @ r0 = x, r1 = y, r2 = text address,
        push {r4-r7, lr}        @ r3 = flags -> r0 = x after the text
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
        adds r4, #FW
        tst r7, #4
        it ne
        addne r4, #FW
        b dt_loop
dt_done:
        mov r0, r4
        pop {r4-r7, pc}

text_at:                        @ Same with r2 = label of the text
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b draw_text

buf_at:                         @ Same with the text in U_BUF
        add r2, r11, #U_BUF
        b draw_text

@ Building text in a buffer: r0 = where to write, returns the new end
put_str:                        @ r1 = label of a text
        ldr r2, [r11, #U_BASE]
        add r1, r2
ps_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ps_done
        strb r2, [r0], #1
        b ps_loop
ps_done:
        strb r2, [r0]
        bx lr

put_num:                        @ r1 = number >= 0
        push {r4, lr}
        movs r2, #0             @ Count of digits pushed
pn_div:
        movs r3, #10
        udiv r12, r1, r3
        mls r3, r12, r3, r1
        adds r3, #48
        push {r3}
        adds r2, #1
        mov r1, r12
        cmp r1, #0
        bne pn_div
pn_out:
        pop {r3}
        strb r3, [r0], #1
        subs r2, #1
        bne pn_out
        movs r3, #0
        strb r3, [r0]
        pop {r4, pc}

put_sq:                         @ r1 = 0x88 square, like e4
        and r2, r1, #7
        adds r2, #97
        strb r2, [r0], #1
        lsr r2, r1, #4
        rsb r2, r2, #56
        strb r2, [r0], #1
        movs r2, #0
        strb r2, [r0]
        bx lr

put_move:                       @ r1 = history entry: move | type << 16
        push {r4, r5, lr}       @ | capture << 19 | check << 20
        mov r4, r1
        mov r5, r0
        ubfx r0, r4, #16, #3    @ r0 = piece type
        and r1, r4, #0x7F       @ from
        ubfx r2, r4, #7, #7     @ to
        cmp r0, #6
        bne pm_normal
        subs r3, r2, r1
        cmp r3, #2
        beq pm_short
        cmn r3, #2
        bne pm_normal
        ldr r1, =STR_OOO
        b pm_castle
pm_short:
        ldr r1, =STR_OO
pm_castle:
        mov r0, r5
        bl put_str
        b pm_check
pm_normal:
        cmp r0, #1
        beq pm_from
        ldr r3, [r11, #U_BASE]
        ldr r12, =PLETTERS
        add r3, r12
        ldrb r3, [r3, r0]
        strb r3, [r5], #1
pm_from:
        mov r0, r5
        and r1, r4, #0x7F
        bl put_sq
        movs r1, #45            @ -
        tst r4, #0x80000
        it ne
        movne r1, #120          @ x
        strb r1, [r0], #1
        ubfx r1, r4, #7, #7
        bl put_sq
        ubfx r1, r4, #16, #3
        cmp r1, #1
        bne pm_check
        ubfx r1, r4, #11, #3    @ Row of the target
        cmp r1, #0
        it ne
        cmpne r1, #7
        bne pm_check
        movs r1, #61            @ =Q
        strb r1, [r0], #1
        movs r1, #81
        strb r1, [r0], #1
pm_check:
        tst r4, #0x100000
        beq pm_done
        movs r1, #43            @ +
        strb r1, [r0], #1
pm_done:
        movs r1, #0
        strb r1, [r0]
        pop {r4, r5, pc}

put_score:                      @ r1 = score in centipawns
        push {r4, lr}
        movs r2, #43            @ +
        cmp r1, #0
        bge psc_pos
        movs r2, #45            @ -
        rsbs r1, r1, #0
psc_pos:
        strb r2, [r0], #1
        movw r2, #29000
        cmp r1, r2
        blt psc_cp
        movs r2, #35            @ #n: mate in n moves
        strb r2, [r0], #1
        movw r2, #MATE
        sub r1, r2, r1
        adds r1, #1
        lsrs r1, r1, #1
        bl put_num
        pop {r4, pc}
psc_cp:
        mov r4, r1
        movs r2, #100
        udiv r1, r4, r2
        bl put_num
        movs r2, #46            @ .
        strb r2, [r0], #1
        movs r2, #100
        udiv r1, r4, r2
        mls r1, r1, r2, r4
        movs r2, #10
        udiv r1, r1, r2
        adds r1, #48
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Board drawing
@ ============================================================================
sq_xy:                          @ r0 = board square 0..63 -> r0 = x, r1 = y
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        and r1, r0, #7
        movs r2, #SQ
        mul r1, r1, r2
        adds r1, #BX
        lsrs r0, r0, #3
        mul r0, r0, r2
        adds r0, #BY
        mov r2, r0
        mov r0, r1
        mov r1, r2
        bx lr

to88:                           @ r0 = 0..63 -> 0x88 square
        lsr r1, r0, #3
        and r0, r0, #7
        orr r0, r0, r1, lsl #4
        bx lr

from88:                         @ r0 = 0x88 square -> 0..63
        lsr r1, r0, #4
        and r0, r0, #7
        orr r0, r0, r1, lsl #3
        bx lr

cursor_sq:                      @ -> r0 = board square under the cursor
        ldr r0, [r11, #U_CUR]
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bx lr

render_square:                  @ r0 = board square 0..63
        push {r4-r8, lr}
        mov r4, r0
        bl sq_xy
        mov r5, r0              @ r5 = x
        mov r6, r1              @ r6 = y
        lsr r0, r4, #3          @ Dark if row + column is odd
        add r0, r0, r4
        and r12, r0, #1
        lsl r12, r12, #1        @ 0 white or 2 grey
        mov r0, r5
        mov r1, r6
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        mov r0, r4
        bl to88
        ldrb r7, [r11, r0]      @ r7 = piece
        ldr r0, [r11, #U_HIDE]
        cmp r0, r4
        beq rs_marks
        cmp r7, #0
        beq rs_marks
        adds r0, r5, #2
        adds r1, r6, #2
        mov r2, r7
        bl draw_piece
rs_marks:
        ldr r8, [r11, #U_LAST]  @ Last move: corners
        cmp r8, #0
        beq rs_hint
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_corner
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_hint
rs_corner:
        mov r0, r5
        mov r1, r6
        bl draw_corners
rs_hint:
        ldr r0, [r11, #U_HINTN] @ Best suggestion: dotted frame
        cmp r0, #0
        beq rs_target
        ldr r8, [r11, #U_HINTM]
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_dots
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_target
rs_dots:
        adds r0, r5, #1
        adds r1, r6, #1
        movs r2, #SQ - 2
        movs r3, #SQ - 2
        movs r12, #3
        bl outline
        adds r0, r5, #2
        adds r1, r6, #2
        movs r2, #SQ - 4
        movs r3, #SQ - 4
        movs r12, #3
        bl outline
rs_target:
        ldr r0, [r11, #U_TGT0]  @ Legal target of the picked piece
        cmp r4, #32
        blt rs_tbit
        ldr r0, [r11, #U_TGT1]
rs_tbit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq rs_sel
        cmp r7, #0
        bne rs_tcap
        adds r0, r5, #11        @ Empty: a dot
        adds r1, r6, #12
        movs r2, #6
        movs r3, #4
        movs r12, #1
        bl rect_c
        adds r0, r5, #12
        adds r1, r6, #11
        movs r2, #4
        movs r3, #6
        movs r12, #1
        bl rect_c
        b rs_sel
rs_tcap:
        mov r0, r5              @ Capture: triangles in the corners
        mov r1, r6
        bl draw_triangles
rs_sel:
        ldr r0, [r11, #U_SEL]   @ Picked: double frame
        cmp r0, r4
        bne rs_cursor
        mov r0, r5
        mov r1, r6
        movs r2, #SQ
        movs r3, #SQ
        movs r12, #1
        bl outline
        adds r0, r5, #3
        adds r1, r6, #3
        movs r2, #SQ - 6
        movs r3, #SQ - 6
        movs r12, #1
        bl outline
rs_cursor:
        bl cursor_sq            @ Cursor: thick frame
        cmp r0, r4
        bne rs_done
        movs r7, #0
rs_cloop:
        add r0, r5, r7
        add r1, r6, r7
        rsb r2, r7, #SQ / 2
        lsl r2, r2, #1
        mov r3, r2
        movs r12, #1
        bl outline
        adds r7, #1
        cmp r7, #3
        blt rs_cloop
rs_done:
        pop {r4-r8, pc}

draw_corners:                   @ r0 = x, r1 = y of a square
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        adds r0, r4, #1
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        pop {r4, r5, pc}

draw_triangles:                 @ r0 = x, r1 = y: corner triangles
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        movs r6, #0             @ r6 = row in the triangle
dtr_loop:
        rsb r2, r6, #7          @ Width of this row
        mov r0, r4
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        mov r0, r4
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        adds r6, #1
        cmp r6, #7
        blt dtr_loop
        pop {r4-r6, pc}

refresh_square:                 @ r0 = board square: draw and send it
        push {r4, lr}
        mov r4, r0
        bl render_square
        mov r0, r4
        bl sq_xy
        mov r0, r1
        add r1, r1, #SQ - 1
        bl send_lines
        pop {r4, pc}

draw_board:
        push {r4, lr}
        movs r0, #BX - 2
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #0
        bl rect_c
        movs r0, #BX - 2
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #1
        bl outline
        movs r4, #0
db_loop:
        mov r0, r4
        bl render_square
        adds r4, #1
        cmp r4, #64
        blt db_loop
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Sliding a piece: r0 = piece, r1 = from, r2 = to, r3 = square to show
@  empty while it moves (all board squares 0..63)
@ ----------------------------------------------------------------------------
        .equ A_PIECE, 0
        .equ A_X0, 4
        .equ A_Y0, 8
        .equ A_X1, 12
        .equ A_Y1, 16
        .equ A_T0, 20
        .equ A_PX, 24
        .equ A_PY, 28
        .equ A_X, 32
        .equ A_Y, 36
        .equ A_T, 40
slide:
        push {r4-r8, lr}
        sub sp, sp, #48
        str r0, [sp, #A_PIECE]
        str r3, [r11, #U_HIDE]
        mov r4, r2
        mov r0, r1
        bl sq_xy
        adds r0, #2
        adds r1, #2
        str r0, [sp, #A_X0]
        str r1, [sp, #A_Y0]
        str r0, [sp, #A_PX]
        str r1, [sp, #A_PY]
        mov r0, r4
        bl sq_xy
        adds r0, #2
        adds r1, #2
        str r0, [sp, #A_X1]
        str r1, [sp, #A_Y1]
        bl now_ms
        str r0, [sp, #A_T0]
sd_frame:
        bl now_ms
        ldr r1, [sp, #A_T0]
        subs r0, r0, r1         @ r0 = time since the start
        movw r1, #ANIM_MS
        cmp r0, r1
        it hi
        movhi r0, r1
        str r0, [sp, #A_T]
        lsl r0, r0, #8          @ f = t / duration, 0..256
        udiv r0, r0, r1
        mul r1, r0, r0          @ Ease in and out: 3f^2 - 2f^3
        movw r2, #768
        sub r2, r2, r0, lsl #1
        mul r1, r1, r2
        lsr r6, r1, #16         @ r6 = eased f, 0..256
        ldr r0, [sp, #A_X0]
        ldr r1, [sp, #A_X1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_X]
        ldr r0, [sp, #A_Y0]
        ldr r1, [sp, #A_Y1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_Y]
        ldr r0, [sp, #A_PX]     @ Repaint under the old and new spots
        ldr r1, [sp, #A_PY]
        bl repaint_under
        ldr r0, [sp, #A_X]
        ldr r1, [sp, #A_Y]
        bl repaint_under
        ldr r0, [sp, #A_X]
        ldr r1, [sp, #A_Y]
        ldr r2, [sp, #A_PIECE]
        bl draw_piece
        ldr r0, [sp, #A_PY]     @ Send the lines that changed
        ldr r1, [sp, #A_Y]
        cmp r0, r1
        ite lt
        movlt r4, r0
        movge r4, r1
        ite lt
        movlt r5, r1
        movge r5, r0
        subs r0, r4, #1
        adds r1, r5, #24
        bl send_lines
        ldr r0, [sp, #A_X]
        str r0, [sp, #A_PX]
        ldr r0, [sp, #A_Y]
        str r0, [sp, #A_PY]
        ldr r0, [sp, #A_T]
        movw r1, #ANIM_MS
        cmp r0, r1
        blo sd_frame
        mvn r0, #0
        str r0, [r11, #U_HIDE]
        add sp, sp, #48
        pop {r4-r8, pc}

repaint_under:                  @ r0 = x, r1 = y of a piece: redraw the
        push {r4-r8, lr}        @ squares it covers (with its outline)
        subs r0, #1 + BX
        subs r1, #1 + BY
        movs r2, #SQ
        udiv r4, r0, r2         @ r4 = first column
        adds r0, #25
        udiv r5, r0, r2         @ r5 = last column
        udiv r6, r1, r2         @ r6 = first row
        adds r1, #25
        udiv r7, r1, r2         @ r7 = last row
        cmp r5, #7
        it gt
        movgt r5, #7
        cmp r7, #7
        it gt
        movgt r7, #7
ru_row:
        cmp r6, r7
        bgt ru_done
        mov r8, r4
ru_col:
        cmp r8, r5
        bgt ru_nrow
        add r0, r8, r6, lsl #3  @ Screen square -> board square
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bl render_square
        add r8, r8, #1
        b ru_col
ru_nrow:
        adds r6, #1
        b ru_row
ru_done:
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  Side panel
@ ============================================================================
status_text:                    @ -> r2 = label of the status line
        ldr r0, [r11, #U_MSG]
        cmp r0, #1
        bne st1
        ldr r2, =STR_THINK
        bx lr
st1:
        cmp r0, #2
        bne st2
        ldr r2, =STR_EXIT
        bx lr
st2:
        cmp r0, #3
        bne st3
        ldr r2, =STR_ILLEGAL
        bx lr
st3:
        cmp r0, #4
        bne st4
        ldr r2, =STR_LOOKING
        bx lr
st4:
        ldrb r1, [r11, #SIDE]
        ldr r3, [r11, #U_HUMAN]
        ldr r0, [r11, #U_STATUS]
        cmp r0, #3
        bne st4b
        ldr r2, =STR_DRAW
        bx lr
st4b:
        cmp r0, #4
        bne st4c
        ldr r2, =STR_TOOLONG
        bx lr
st4c:
        cmp r3, #16
        beq st_two
        cmp r0, #2
        bne st6
        ldr r2, =STR_WIN
        cmp r1, r3
        it eq
        ldreq r2, =STR_LOSE
        bx lr
st6:
        cmp r0, #1
        bne st7
        ldr r2, =STR_CHECK
        cmp r1, r3
        it eq
        ldreq r2, =STR_CHECKYOU
        bx lr
st7:
        ldr r2, =STR_EMPTY
        cmp r1, r3
        it eq
        ldreq r2, =STR_YOURMOVE
        bx lr
st_two:                         @ Two players: name the side
        cmp r0, #2
        bne st_t1
        ldr r2, =STR_BWINS      @ White to move and mated
        cmp r1, #0
        it ne
        ldrne r2, =STR_WWINS
        bx lr
st_t1:
        cmp r0, #1
        bne st_t0
        ldr r2, =STR_CHECKW
        cmp r1, #0
        it ne
        ldrne r2, =STR_CHECKB
        bx lr
st_t0:
        ldr r2, =STR_WMOVE
        cmp r1, #0
        it ne
        ldrne r2, =STR_BMOVE
        bx lr
        .ltorg

draw_panel:
        push {r4-r8, lr}
        movs r0, #PX0
        movs r1, #0
        movs r2, #400 - PX0
        movs r3, #240
        movs r12, #0
        bl rect_c
        movs r0, #PX            @ Title
        movs r1, #2
        ldr r2, =STR_CHESS
        movs r3, #5
        bl text_at
        add r0, r11, #U_BUF     @ You: White  Level 2, or Two players
        ldr r2, [r11, #U_HUMAN]
        cmp r2, #16
        bne dp_you
        ldr r1, =STR_TWO
        bl put_str
        b dp_line2
dp_you:
        ldr r1, =STR_YOU
        bl put_str
        ldr r1, =STR_WHITE
        ldr r2, [r11, #U_HUMAN]
        cmp r2, #0
        it ne
        ldrne r1, =STR_BLACK
        bl put_str
        ldr r1, =STR_LV
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        bl put_num
dp_line2:
        movs r0, #PX
        movs r1, #34
        movs r3, #0
        bl buf_at
        bl status_text          @ Status
        movs r0, #PX
        movs r1, #51
        movs r3, #0
        bl text_at

        @ Moves: the last five full moves, replayed from the start so
        @ that each one is written as it was played. The replay ends
        @ on the current position.
        ldr r4, [r11, #U_NHIST] @ r4 = plies played
        adds r0, r4, #1
        lsrs r5, r0, #1         @ r5 = full moves
        subs r5, #5
        it lt
        movlt r5, #0            @ r5 = first full move shown
        lsl r7, r5, #1          @ r7 = ply
        mov r0, r7
        bl goto_ply
        movs r6, #69            @ r6 = y
dp_mloop:
        cmp r7, r4
        bge dp_hints
        add r0, r11, #U_BUF     @ "12. Ng1-f3 Nb8-c6"
        lsr r1, r7, #1
        adds r1, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        mov r0, r7
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        mov r8, r0
        adds r7, #1
        cmp r7, r4
        bge dp_mdraw
        movs r1, #32
        strb r1, [r8], #1
        mov r0, r7
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        adds r7, #1
dp_mdraw:
        movs r0, #PX
        mov r1, r6
        movs r3, #0
        bl buf_at
        adds r6, #15
        b dp_mloop

dp_hints:
        ldr r4, [r11, #U_HINTN]
        cmp r4, #0
        beq dp_keys
        movs r0, #PX
        movs r1, #146
        ldr r2, =STR_HINTS
        movs r3, #0
        bl text_at
        movs r5, #0
dp_hloop:
        add r0, r11, #U_BUF
        adds r1, r5, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        add r0, r11, #U_HINTM
        ldr r0, [r0, r5, lsl #2]
        bl move_entry
        mov r1, r0
        mov r0, r8
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_HINTS
        ldr r1, [r1, r5, lsl #2]
        bl put_score
        movs r0, #PX
        movs r1, #15
        mul r1, r5, r1
        adds r1, #161
        movs r3, #0
        bl buf_at
        adds r5, #1
        cmp r5, r4
        blt dp_hloop
dp_keys:
        movs r0, #PX
        movs r1, #210
        ldr r2, =STR_KEYS1
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #225
        ldr r2, =STR_KEYS2
        movs r3, #0
        bl text_at
        pop {r4-r8, pc}
        .ltorg

move_entry:                     @ r0 = move -> r0 = entry as in the
        push {r4, lr}           @ history, for the current position
        mov r4, r0
        and r1, r4, #0x7F
        ldrb r2, [r11, r1]      @ Moving piece
        and r2, r2, #7
        orr r4, r4, r2, lsl #16
        ubfx r1, r0, #7, #7
        ldrb r3, [r11, r1]
        cmp r3, #0
        bne me_cap
        cmp r2, #1              @ A pawn changing file captures
        bne me_done
        and r3, r0, #7
        and r1, r1, #7
        cmp r1, r3
        beq me_done
me_cap:
        orr r4, r4, #0x80000
me_done:
        mov r0, r4
        pop {r4, pc}
        .ltorg

draw_all:                       @ Board and panel, whole screen
        push {r4, lr}
        bl clear_screen
        bl draw_board
        bl draw_panel
        bl refresh
        pop {r4, pc}

refresh_panel:
        push {r4, lr}
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ ============================================================================
@  Title screen -> r0 = 1 to play, 0 to quit
@ ============================================================================
title_screen:
        push {r4-r6, lr}
ts_draw:
        bl clear_screen
        movs r0, #200 - TITLE_W / 2
        movs r1, #6
        ldr r2, =TITLE
        ldr r3, [r11, #U_BASE]
        add r2, r3
        movs r3, #TITLE_H
        movs r12, #1
        str r12, [r11, #U_MODE]
        bl draw_mask_wide
        movs r0, #200 - 101     @ Credits
        movs r1, #48
        ldr r2, =STR_BY
        movs r3, #1
        bl text_at
        movs r0, #86            @ A rank of pieces
        movs r1, #74
        movs r2, #8 * SQ + 4
        movs r3, #SQ + 4
        movs r12, #1
        bl outline
        movs r4, #0
ts_rank:
        movs r0, #SQ
        mul r5, r4, r0
        adds r5, #88            @ r5 = x
        and r12, r4, #1
        lsl r12, r12, #1
        mov r0, r5
        movs r1, #76
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        ldr r0, [r11, #U_BASE]
        ldr r1, =TRANK
        add r0, r1
        ldrb r2, [r0, r4]
        adds r0, r5, #2
        movs r1, #78
        bl draw_piece
        adds r4, #1
        cmp r4, #8
        blt ts_rank

        movs r0, #60            @ Play as: 1 White  2 Black  3 Two players
        movs r1, #116
        ldr r2, =STR_PLAYAS
        movs r3, #0
        bl text_at
        ldr r4, [r11, #U_NEWSIDE]
        movs r0, #130
        movs r1, #116
        ldr r2, =STR_1W
        movs r3, #2
        cmp r4, #0
        it ne
        movne r3, #0
        bl text_at
        movs r0, #188
        movs r1, #116
        ldr r2, =STR_2B
        movs r3, #2
        cmp r4, #8
        it ne
        movne r3, #0
        bl text_at
        movs r0, #246
        movs r1, #116
        ldr r2, =STR_3P
        movs r3, #2
        cmp r4, #16
        it ne
        movne r3, #0
        bl text_at
        movs r0, #60            @ Level
        movs r1, #136
        ldr r2, =STR_LEVEL
        movs r3, #0
        bl text_at
        movs r0, #130
        movs r1, #136
        ldr r2, [r11, #U_LEVEL]
        adds r2, #48
        movs r3, #2
        bl draw_char
        movs r0, #148
        movs r1, #136
        ldr r2, =STR_PLUSMINUS
        movs r3, #0
        bl text_at
        movs r5, #160           @ ENTER, and F1 if a game is waiting
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_nosave
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_CONTINUE
        movs r3, #0
        bl text_at
        adds r5, #16
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_NEWGAME
        movs r3, #0
        bl text_at
        b ts_quitline
ts_nosave:
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_START
        movs r3, #0
        bl text_at
ts_quitline:
        adds r5, #16
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_QUIT
        movs r3, #0
        bl text_at
        movs r0, #200 - 122
        movs r1, #218
        ldr r2, =STR_HELP
        movs r3, #0
        bl text_at
        bl refresh

ts_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq ts_quit
        cmp r0, #K_ENTER
        beq ts_enter
        cmp r0, #K_F1
        beq ts_f1
        cmp r0, #K_1
        bne ts_k2
        movs r1, #0
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k2:
        cmp r0, #K_2
        bne ts_k3
        movs r1, #8
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k3:
        cmp r0, #K_3
        bne ts_kup
        movs r1, #16
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_kup:
        ldr r1, [r11, #U_LEVEL]
        cmp r0, #K_ADD
        it ne
        cmpne r0, #K_UP
        bne ts_kdn
        cmp r1, #5
        it lt
        addlt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_kdn:
        cmp r0, #K_SUB
        it ne
        cmpne r0, #K_DOWN
        bne ts_key
        cmp r1, #1
        it gt
        subgt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_enter:                       @ ENTER: continue if a game is waiting
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_play
        movs r0, #2
        pop {r4-r6, pc}
ts_f1:                          @ F1: new game, only offered then
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_key
ts_play:
        movs r0, #1
        pop {r4-r6, pc}
ts_quit:
        movs r0, #0
        pop {r4-r6, pc}

draw_mask_wide:                 @ r0 = x, r1 = y, r2 = bitmap with
        push {r4-r8, lr}        @ TITLE_WPR words per row, r3 = rows
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dmw_row:
        movs r8, #0
dmw_word:
        add r0, r4, r8, lsl #5
        mov r1, r5
        add r2, r6, r8, lsl #2
        movs r3, #1
        bl draw_mask
        add r8, r8, #1
        cmp r8, #TITLE_WPR
        blt dmw_word
        adds r5, #1
        add r6, r6, #TITLE_WPR * 4
        subs r7, #1
        bne dmw_row
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  The game
@ ============================================================================
new_game:
        push {r4, lr}
        ldr r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl start_position
        bl reset_state
        pop {r4, pc}

start_position:                 @ Board at the start of a game
        push {r4, lr}
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        add r0, r11, #TEXT
        movs r2, #70
sp_copy:
        ldrb r3, [r1], #1
        strb r3, [r0], #1
        subs r2, #1
        bne sp_copy
        bl parse
        pop {r4, pc}

goto_ply:                       @ r0 = n: position after the first n
        push {r4, r5, lr}       @ moves of the history
        mov r4, r0
        bl start_position
        movs r5, #0
gp_loop:
        cmp r5, r4
        bge gp_done
        add r0, r11, #HIST
        ldrh r0, [r0, r5, lsl #1]
        bl make
        adds r5, #1
        b gp_loop
gp_done:
        pop {r4, r5, pc}

entry_step:                     @ r0 = ply: play that move of the history
        push {r4, lr}           @ -> r0 = its entry (piece, capture, check)
        add r1, r11, #HIST
        ldrh r0, [r1, r0, lsl #1]
        mov r4, r0
        bl move_entry
        mov r1, r4
        mov r4, r0
        mov r0, r1
        bl make
        bl in_check
        cmp r0, #0
        it ne
        orrne r4, r4, #0x100000
        mov r0, r4
        pop {r4, pc}

reset_state:                    @ Fresh game state for the position
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_LAST]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        str r0, [r11, #U_HIDE]
        ldr r1, [r11, #U_HUMAN] @ Face your own pieces: turned for
        movs r0, #0             @ Black, cursor on your king's pawn
        movs r2, #52
        cmp r1, #8
        itt eq
        moveq r0, #1
        moveq r2, #51
        str r0, [r11, #U_FLIP]
        str r2, [r11, #U_CUR]
        bx lr

game_status:                    @ Status of the position: also a draw
        push {r4, lr}           @ (4) when the history is full
        bl status
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        blt gs_done
        cmp r0, #2
        it lt
        movlt r0, #4
gs_done:
        str r0, [r11, #U_STATUS]
        pop {r4, pc}

my_turn:                        @ -> r0 = 1 if a player moves now
        ldr r1, [r11, #U_HUMAN]
        movs r0, #1
        cmp r1, #16             @ Two players: always
        it eq
        bxeq lr
        ldrb r2, [r11, #SIDE]
        cmp r1, r2
        it ne
        movne r0, #0
        bx lr

game:
        push {r4-r8, lr}
gm_new_pos:
        bl game_status
        bl draw_all
gm_turn:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        bl my_turn
        cmp r0, #0
        bne gm_input
        movs r0, #1             @ My move
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl think
        movs r1, #0
        str r1, [r11, #U_MSG]
        cmp r0, #0
        beq gm_new_pos
        bl play_move
        b gm_new_pos

gm_input:
        bl wait_key
        mov r4, r0
        cmp r4, #K_EXIT
        bne gm_noexit
        ldr r0, [r11, #U_EXITARM]
        cmp r0, #0
        bne gm_leave
        movs r0, #1
        str r0, [r11, #U_EXITARM]
        movs r0, #2
        str r0, [r11, #U_MSG]
        bl refresh_panel
        b gm_input
gm_noexit:
        ldr r0, [r11, #U_EXITARM]
        ldr r1, [r11, #U_MSG]
        orrs r0, r0, r1
        beq gm_keys
        movs r0, #0             @ Clear the message
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        bl refresh_panel
gm_keys:
        cmp r4, #K_F3
        bne gm_kundo
        ldr r0, [r11, #U_FLIP]
        eor r0, r0, #1
        str r0, [r11, #U_FLIP]
        ldr r0, [r11, #U_CUR]
        rsb r0, r0, #63
        str r0, [r11, #U_CUR]
        bl draw_all
        b gm_input
gm_kundo:
        cmp r4, #K_F2
        it ne
        cmpne r4, #K_BSP
        bne gm_khint
        ldr r0, [r11, #U_SEL]
        cmp r0, #0
        blt gm_undo
        bl unpick
        b gm_input
gm_undo:
        bl take_back
        b gm_new_pos
gm_khint:
        cmp r4, #K_F1
        it ne
        cmpne r4, #K_ADD
        bne gm_kplay
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        movs r0, #4
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl suggest
        movs r0, #0
        str r0, [r11, #U_MSG]
        bl draw_all
        b gm_input
gm_kplay:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        ldr r5, [r11, #U_CUR]   @ Cursor keys
        mov r6, r5
        cmp r4, #K_8
        it ne
        cmpne r4, #K_UP
        bne gm_kdown
        cmp r5, #8
        it ge
        subge r6, #8
        b gm_move_cursor
gm_kdown:
        cmp r4, #K_2
        it ne
        cmpne r4, #K_DOWN
        bne gm_kleft
        cmp r5, #56
        it lt
        addlt r6, #8
        b gm_move_cursor
gm_kleft:
        cmp r4, #K_4
        bne gm_kright
        ands r0, r5, #7
        it ne
        subne r6, #1
        b gm_move_cursor
gm_kright:
        cmp r4, #K_6
        bne gm_kpick
        and r0, r5, #7
        cmp r0, #7
        it lt
        addlt r6, #1
        b gm_move_cursor
gm_kpick:
        cmp r4, #K_5
        it ne
        cmpne r4, #K_ENTER
        bne gm_input
        bl pick
        cmp r0, #0
        beq gm_input
        b gm_new_pos
gm_move_cursor:
        cmp r6, r5
        beq gm_input
        str r6, [r11, #U_CUR]
        ldr r0, [r11, #U_FLIP]  @ Redraw the old and new squares
        cmp r0, #0
        it ne
        rsbne r5, r5, #63
        mov r0, r5
        bl refresh_square
        bl cursor_sq
        bl refresh_square
        b gm_input
gm_leave:
        pop {r4-r8, pc}
        .ltorg

unpick:                         @ Drop the picked piece
        push {r4, lr}
        mvn r0, #0
        str r0, [r11, #U_SEL]
        movs r0, #0
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        bl draw_board
        bl refresh
        pop {r4, pc}

pick:                           @ 5 or ENTER -> r0 = 1 if a move was made
        push {r4-r6, lr}
        bl cursor_sq
        mov r4, r0              @ r4 = square
        bl to88
        mov r5, r0              @ r5 = 0x88 square
        ldrb r0, [r11, r5]
        cmp r0, #0
        beq pk_target
        and r0, r0, #8
        ldrb r1, [r11, #SIDE]   @ The side to move (always yours
        cmp r0, r1              @ when you can pick)
        bne pk_target
        str r4, [r11, #U_SEL]   @ One of yours: pick it
        mov r0, r4
        bl targets
        bl draw_board
        bl refresh
        movs r0, #0
        pop {r4-r6, pc}
pk_target:
        ldr r6, [r11, #U_SEL]
        cmp r6, #0
        blt pk_no
        ldr r0, [r11, #U_TGT0]
        cmp r4, #32
        blt pk_bit
        ldr r0, [r11, #U_TGT1]
pk_bit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq pk_illegal
        mov r0, r6
        bl to88
        orr r0, r0, r5, lsl #7
        bl play_move
        movs r0, #1
        pop {r4-r6, pc}
pk_illegal:
        movs r0, #3
        str r0, [r11, #U_MSG]
        bl refresh_panel
pk_no:
        movs r0, #0
        pop {r4-r6, pc}

targets:                        @ r0 = square 0..63: legal targets
        push {r4-r8, lr}
        bl to88
        mov r8, r0
        movs r0, #0
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
tg_loop:
        cmp r4, r5
        bhs tg_done
        ldrh r6, [r4]
        adds r4, #2
        and r0, r6, #0x7F
        cmp r0, r8
        bne tg_loop
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne tg_un
        lsr r0, r6, #7
        bl from88
        movs r1, #1
        and r2, r0, #31
        lsls r1, r2
        add r2, r11, #U_TGT0
        cmp r0, #32
        it ge
        addge r2, #4
        ldr r3, [r2]
        orrs r3, r1
        str r3, [r2]
tg_un:
        mov r0, r6
        mov r1, r7
        bl unmake
        b tg_loop
tg_done:
        pop {r4-r8, pc}

play_move:                      @ r0 = move: slide, make, record
        push {r4-r7, lr}
        mov r4, r0
        and r0, r4, #0x7F
        bl from88
        mov r6, r0              @ r6 = from 0..63
        lsr r0, r4, #7
        bl from88
        mov r7, r0              @ r7 = to 0..63
        bl clear_marks          @ Clean board, piece lifted
        str r6, [r11, #U_HIDE]
        bl draw_board
        bl refresh
        and r0, r4, #0x7F
        ldrb r0, [r11, r0]
        mov r1, r6
        mov r2, r7
        mov r3, r6
        bl slide
        mov r0, r4
        bl make
        ldr r0, [r11, #U_NHIST] @ Every move is kept (the game ends
        add r1, r11, #HIST      @ before the history is full)
        strh r4, [r1, r0, lsl #1]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        str r4, [r11, #U_LAST]
        bl clear_marks
        pop {r4-r7, pc}

clear_marks:
        movs r0, #0
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        bx lr

take_back:                      @ Undo your last move (and my reply)
        push {r4, lr}
        bl undo_one
        cmp r0, #0
        beq tb_done
        bl my_turn
        cmp r0, #0
        bne tb_done
        bl undo_one
tb_done:
        pop {r4, pc}

undo_one:                       @ -> r0 = 0 if nothing to undo
        push {r4-r7, lr}
        ldr r4, [r11, #U_NHIST]
        cmp r4, #0
        beq uo_none
        subs r4, #1
        str r4, [r11, #U_NHIST]
        add r1, r11, #HIST
        ldrh r5, [r1, r4, lsl #1] @ r5 = move to take back
        mov r0, r4              @ Replay the game up to before it
        bl goto_ply
        and r0, r5, #0x7F       @ Slide back: to -> from
        bl from88
        mov r6, r0
        lsr r0, r5, #7
        bl from88
        mov r7, r0
        and r0, r5, #0x7F
        ldrb r0, [r11, r0]
        mov r1, r7
        mov r2, r6
        mov r3, r6
        bl slide
        movs r0, #0             @ Previous move becomes the last one
        cmp r4, #0
        beq uo_last
        add r1, r11, #HIST
        subs r2, r4, #1
        ldrh r0, [r1, r2, lsl #1]
uo_last:
        str r0, [r11, #U_LAST]
        bl clear_marks
        movs r0, #1
        pop {r4-r7, pc}
uo_none:
        movs r0, #0
        pop {r4-r7, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Thinking: iterative deepening up to the level -> r0 = move
@ ----------------------------------------------------------------------------
think:
        push {r4-r6, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        str r0, [r11, #NODES]
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        ldr r4, [r11, #U_LEVEL]
        movs r5, #1
th_loop:
        mov r0, r5
        ldr r1, =-INF
        ldr r2, =INF
        movs r3, #0
        bl search
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne th_done
        ldr r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        bl now_ms               @ Don't start a new pass after 8 s
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        movw r1, #8000
        cmp r0, r1
        bhi th_done
        adds r5, #1
        cmp r5, r4
        ble th_loop
th_done:
        bl flush_keys
        ldr r0, [r11, #U_BDONE]
        cmp r0, #0
        it eq
        ldreq r0, [r11, #BEST]
        pop {r4-r6, pc}

@ Suggestions: the three best moves, searched 3 plies deep. Each move is
@ searched with the third best score so far as its lower bound
suggest:
        push {r4-r8, r10, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #NODES]
        add r4, r11, #MOVES
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        str r5, [r11, #MSP]
sg_loop:
        cmp r4, r5
        bhs sg_done
        ldrh r6, [r4]
        adds r4, #2
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne sg_un
        ldr r10, =-INF          @ r10 = score to beat
        ldr r0, [r11, #U_HINTN]
        cmp r0, #3
        blt sg_search
        ldr r10, [r11, #U_HINTS + 8]
sg_search:
        movs r0, #2
        ldr r1, =-INF
        rsbs r2, r10, #0
        movs r3, #1
        bl search
        rsbs r8, r0, #0         @ r8 = score of this move
        mov r0, r6
        mov r1, r7
        bl unmake
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne sg_done
        cmp r8, r10
        ble sg_loop
        mov r0, r6              @ Insert in the sorted list
        mov r1, r8
        bl add_hint
        b sg_loop
sg_un:
        mov r0, r6
        mov r1, r7
        bl unmake
        b sg_loop
sg_done:
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        bl flush_keys
        pop {r4-r8, r10, pc}

add_hint:                       @ r0 = move, r1 = score
        push {r4-r6, lr}
        ldr r4, [r11, #U_HINTN]
        cmp r4, #3
        it lt
        addlt r4, #1
        str r4, [r11, #U_HINTN]
        subs r4, #1             @ r4 = slot, moving up while better
ah_loop:
        cmp r4, #0
        beq ah_put
        add r2, r11, #U_HINTS
        subs r3, r4, #1
        ldr r5, [r2, r3, lsl #2]
        cmp r1, r5
        ble ah_put
        str r5, [r2, r4, lsl #2]
        add r2, r11, #U_HINTM
        ldr r5, [r2, r3, lsl #2]
        str r5, [r2, r4, lsl #2]
        subs r4, #1
        b ah_loop
ah_put:
        add r2, r11, #U_HINTS
        str r1, [r2, r4, lsl #2]
        add r2, r11, #U_HINTM
        str r0, [r2, r4, lsl #2]
        pop {r4-r6, pc}
        .ltorg

@ ============================================================================
@  Texts and tables
@ ============================================================================
STR_CHESS:      .asciz "Chess"
STR_BY:         .asciz "by Gery Vessere & Claude Code"
STR_PLAYAS:     .asciz "Play as"
STR_1W:         .asciz "1 White"
STR_2B:         .asciz "2 Black"
STR_3P:         .asciz "3 Two players"
STR_LEVEL:      .asciz "Level"
STR_PLUSMINUS:  .asciz "+ / -"
STR_START:      .asciz "ENTER   start a game"
STR_QUIT:       .asciz "EXIT    quit"
STR_HELP:       .asciz "In game: F1 hints  F2 undo  F3 flip"
STR_YOU:        .asciz "You: "
STR_WHITE:      .asciz "White"
STR_BLACK:      .asciz "Black"
STR_LV:         .asciz "  Level "
STR_TWO:        .asciz "Two players"
STR_THINK:      .asciz "Thinking..."
STR_EXIT:       .asciz "EXIT again to leave"
STR_ILLEGAL:    .asciz "Not a legal move"
STR_LOOKING:    .asciz "Looking for moves..."
STR_WIN:        .asciz "Checkmate, you win!"
STR_LOSE:       .asciz "Checkmate, I win"
STR_WWINS:      .asciz "Mate, White wins!"
STR_BWINS:      .asciz "Mate, Black wins!"
STR_DRAW:       .asciz "Stalemate, draw"
STR_TOOLONG:    .asciz "Draw: game too long"
STR_CHECK:      .asciz "Check!"
STR_CHECKYOU:   .asciz "Check! Your move"
STR_CHECKW:     .asciz "Check! White moves"
STR_CHECKB:     .asciz "Check! Black moves"
STR_YOURMOVE:   .asciz "Your move"
STR_WMOVE:      .asciz "White to move"
STR_BMOVE:      .asciz "Black to move"
STR_EMPTY:      .asciz ""
STR_HINTS:      .asciz "Suggestions"
STR_KEYS1:      .asciz "F1 hint  F2 undo"
STR_KEYS2:      .asciz "F3 flip  EXIT menu"
STR_OO:         .asciz "O-O"
STR_OOO:        .asciz "O-O-O"
STR_STARTPOS:   .asciz "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNRwKQkq-"
PLETTERS:       .byte 32, 80, 78, 66, 82, 81, 75, 32
TRANK:          .byte 4, 2, 3, 5, 6, 3, 2, 4
        .align 2
