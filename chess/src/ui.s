@ ============================================================================
@  Keys and time
@ ============================================================================
@  Keys come from DMCP's key buffer: key_empty says whether a key is
@  waiting, key_pop takes the oldest one. A key press gives a code from
@  1 to 44 (see the K_ constants in head.s), a release gives 0.

@ ----------------------------------------------------------------------------
@  wait_key: -> r0 = next key pressed (1..44)
@  Sleeps in power_wait until something happens, then takes the key.
@  Releases (0) and anything above 44 are skipped.
@ ----------------------------------------------------------------------------
wait_key:                       @ -> r0 = next key pressed
        push {r4, lr}           @ (r4 only keeps the stack 8-byte aligned)
wk_loop:
        bl power_wait           @ Sleep until there is a key
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        cmp r0, #0
        ble wk_loop             @ A release, or nothing after all
        cmp r0, #44             @ Ignore releases and odd codes
        bgt wk_loop
        pop {r4, pc}

@ Wait for a key in the lowest power state, and handle the auto-off
@ timer, like DB48x's power_check(): when DMCP asks us to stop
@ (STAT_PGM_END), invert the screen so that it shows we are off, switch
@ the LCD off and sleep. Only EXIT (ON) wakes the calculator up then,
@ that key is dropped and the screen comes back as it was.
@
@ How the power states work: DMCP and the program share the calc_state
@ word (SDB). The program clears ST_RUNNING and calls sys_sleep, which
@ stops the processor until an interrupt: a key, a timer, the clock or
@ USB power. When the auto-off delay expires DMCP sets ST_PGM_END. The
@ program then follows the same steps as DB48x: inside a critical
@ section it sets ST_SUSPENDED, switches the LCD off, stops the timers
@ and sets ST_OFF. Asleep with ST_OFF, DMCP only wakes up for the ON key
@ and clears ST_PGM_END and ST_SUSPENDED when it does. On the way back
@ the program powers the LCD on, lets the clock settle, clears ST_OFF,
@ throws the ON key away and redraws the screen (inverting it back).
@
@ Registers: r4 = address of calc_state, r5 = its value when last read
@ ----------------------------------------------------------------------------
power_wait:
        push {r4, r5, lr}
        ldr r4, [r11, #U_SDB]
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END     @ Auto-off requested?
        beq pw_keys
        tst r5, #ST_SUSPENDED   @ Off already: sleep on
        bne pw_sleep
        b pw_state              @ Not yet off: go and switch off
pw_keys:
        ldr r3, [r11, #U_DMCP]  @ A key already waiting? Then no sleep
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        beq pw_state            @ A key is waiting
pw_sleep:
        ldr r0, [r4]            @ Tell DMCP we are idle,
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        ldr r3, [r11, #U_DMCP]  @ Until a key, a timer or the clock
        addw r3, r3, #SYS_SLEEP
        blx r3
@ Something woke us up (or a key was already there): see what it was
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other            @ Neither: a normal wake-up
        tst r5, #ST_SUSPENDED
        bne pw_loop             @ Off, and still off: back to sleep
        bl invert_screen        @ Switch off
        ldr r3, [r11, #U_DMCP]    @ Let the inverted screen reach the LCD
        addw r3, r3, #LCD_REFRESH_WAIT
        blx r3
        ldr r3, [r11, #U_DMCP]      @ No interrupts while we change state
        addw r3, r3, #SYS_CRITICAL_START
        blx r3
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0             @ LCD off (the picture stays on screen)
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_POWER_OFF
        blx r3
        bl timers_off           @ No timer may wake us up
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_CRITICAL_END
        blx r3
        b pw_loop               @ And sleep, now as if switched off
pw_other:
        tst r5, #ST_CLK_WKUP_FLAG @ The clock woke us: clear the flag
        beq pw_power            @ and sleep again
        ldr r0, [r4]
        bic r0, r0, #ST_CLK_WKUP_FLAG
        str r0, [r4]
        b pw_loop
pw_power:
        tst r5, #ST_POWER_CHANGE @ USB power changed: clear the flag,
        beq pw_awake            @ stop the timers, sleep again
        ldr r0, [r4]
        bic r0, r0, #ST_POWER_CHANGE
        str r0, [r4]
        bl timers_off
        b pw_loop
pw_awake:
        ldr r0, [r4]            @ Awake: running again
        orr r0, r0, #ST_RUNNING
        str r0, [r4]
        tst r0, #ST_OFF
        beq pw_done             @ We were not off: just return
        ldr r3, [r11, #U_DMCP]  @ Back on: restore the screen
        addw r3, r3, #LCD_POWER_ON
        blx r3
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #RTC_WAKEUP_DELAY
        blx r3
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys           @ The key that woke us up
        bl invert_screen        @ Un-invert: the screen is as it was
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  timers_off: stop DMCP's two system timers (0 and 1), as DB48x does
@  before sleeping, so that only a key can wake the calculator up
@ ----------------------------------------------------------------------------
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

@ ----------------------------------------------------------------------------
@  invert_screen: flip every pixel of the screen buffer and send it
@  Each screen line is 52 bytes in the buffer: 50 bytes of pixels
@  (400 bits) and 2 bytes DMCP uses as the line header, which must not
@  be touched. Called twice, it gives back the original picture.
@ ----------------------------------------------------------------------------
invert_screen:                  @ Invert every pixel and show it
        ldr r0, [r11, #U_LCD]   @ r0 = line address
        movs r1, #240           @ r1 = lines left
is_line:
        movs r2, #0             @ r2 = byte in the line
is_byte:
        ldrb r3, [r0, r2]
        mvn r3, r3              @ Not: every bit flipped
        strb r3, [r0, r2]
        adds r2, #1
        cmp r2, #50
        blt is_byte
        adds r0, #52
        subs r1, #1
        bne is_line
        ldr r3, [r11, #U_DMCP]  @ Send it (tail call)
        addw r3, r3, #FORCED_REFRESH
        bx r3

@ ----------------------------------------------------------------------------
@  flush_keys: throw away every key waiting in the buffer
@ ----------------------------------------------------------------------------
flush_keys:                     @ Drop keys typed in a hurry
        push {r4, lr}
fk_loop:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne fk_done             @ Empty: done
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        b fk_loop
fk_done:
        pop {r4, pc}

@ now_ms: -> r0 = milliseconds since power-up (tail call to DMCP)
now_ms:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #CURRENT_MS
        bx r3

@ Called by the search every 1024 positions: EXIT stops it, and so does
@ thinking for longer than U_TLIM. F5 switches between the board and the
@ engine log, and the arrows scroll the log while it is shown. Any other
@ key pressed while thinking is taken out of the buffer and ignored.
@ Sets ABORT to stop (1 time is up, 2 EXIT); search then unwinds without
@ scores.
poll:
        push {r4, lr}
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pl_time             @ No key: just check the time
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        cmp r0, #K_EXIT
        beq pl_exit             @ EXIT: play the best move found so far
        cmp r0, #K_F5
        bne pl_arrow
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        beq pl_log
        movs r0, #0             @ Back to the board, drawn for the
        str r0, [r11, #U_ELVIEW] @ position at the root of the search
        bl redraw_in_search
        b pl_time
pl_log:
        bl show_log
        b pl_time
pl_arrow:
        bl log_keys             @ Arrows: scroll the log, if shown
pl_time:
        bl now_ms
        ldr r1, [r11, #U_T0]    @ Time since the search started
        subs r0, r0, r1
        ldr r1, [r11, #U_TLIM]
        cmp r0, r1
        blo pl_done
        movs r0, #1
        b pl_stop
pl_exit:
        movs r0, #2
pl_stop:
        str r0, [r11, #ABORT]
pl_done:
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Screen: pixel (x, y) is bit (399 - x) of line y, and black is a clear bit
@ ============================================================================
@  The screen buffer belongs to DMCP. Line y starts at U_LCD + 52 * y.
@  Its 50 bytes of pixels are stored right to left: the leftmost pixel
@  (x = 0) is bit 399, which is bit 7 of byte 49, and x = 399 is bit 0
@  of byte 0. So for pixel x: bit number b = 399 - x, byte b / 8, bit
@  b mod 8. A set bit is white, a clear bit is black.
@  Drawing only changes the buffer. Nothing shows until it is sent:
@  refresh sends everything, send_lines only the lines that changed
@  (much faster, used by the animations).

@ ----------------------------------------------------------------------------
@  plot: r0 = x, r1 = y, r2 = colour (1 black, 0 white): set one pixel
@  Points outside the screen are ignored. Uses only r0, r1, r3, r12, so
@  callers can keep r2 for the colour across many calls.
@ ----------------------------------------------------------------------------
plot:                           @ r0 = x, r1 = y, r2 = 1 black / 0 white
        cmp r0, #400            @ Uses r0, r1, r3, r12
        it hs                   @ (unsigned compare: negative x is huge,
        bxhs lr                 @ so it is rejected too)
        cmp r1, #240
        it hs
        bxhs lr
        ldr r3, [r11, #U_LCD]
        movs r12, #52
        mla r3, r1, r12, r3     @ r3 = line address = U_LCD + 52 * y
        movw r1, #399
        sub r0, r1, r0          @ r0 = bit number 399 - x
        add r3, r3, r0, lsr #3  @ r3 = byte
        and r0, r0, #7
        movs r1, #1
        lsls r1, r0             @ r1 = bit mask in the byte
        ldrb r0, [r3]
        cmp r2, #0
        ite ne
        bicne r0, r0, r1        @ Black: clear the bit
        orreq r0, r0, r1        @ White: set it
        strb r0, [r3]
        bx lr

@ ----------------------------------------------------------------------------
@  fill_rect: r0 = x, r1 = y, r2 = width, r3 = height
@  Fills a rectangle with the colour or pattern in U_MODE:
@    0 white, 1 black,
@    2 grey: black where (x + y) mod 4 = 0, white elsewhere (the dark
@      squares of the board),
@    3 dots: black where x + y is even, other pixels left alone (used
@      to draw dotted frames on top of what is there).
@  Walks each row from left to right, moving the bit mask down one bit
@  per pixel and to the previous byte when it runs out.
@    r4 x    r5 current y    r6 width    r7 last y + 1    r8 mode
@    r10 byte address    r12 bit mask    r3 pixels left    r2 x + y
@ ----------------------------------------------------------------------------
fill_rect:                      @ r0 = x, r1 = y, r2 = w, r3 = h,
        push {r4-r8, r10, lr}   @ colour in U_MODE: 0 white, 1 black,
        cmp r2, #0              @ 2 grey (1 pixel in 4), 3 dots (black
        ble fr_done             @ on every other pixel, rest untouched)
        cmp r3, #0
        ble fr_done             @ Nothing to fill
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r7, r1, r3          @ r7 = y past the bottom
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
        beq fr_black            @ 1: black
        blo fr_white            @ 0: white
        cmp r8, #2
        bne fr_dots             @ 3: dots
        tst r2, #3              @ 2: grey, black one pixel in four
        beq fr_black
fr_white:
        orr r0, r0, r12         @ White is a set bit
        b fr_store
fr_dots:
        tst r2, #1              @ Odd x + y: leave the pixel as it is
        bne fr_next
fr_black:
        bic r0, r0, r12
fr_store:
        strb r0, [r10]
fr_next:
        adds r2, #1
        lsrs r12, r12, #1       @ Next pixel to the right is the
        bne fr_same             @ next lower bit
        mov r12, #0x80          @ (past bit 0: bit 7 of the byte before)
        sub r10, r10, #1
fr_same:
        subs r3, #1
        bne fr_x
        adds r5, #1             @ Next row
        b fr_y
fr_done:
        pop {r4-r8, r10, pc}

@ set_mode: r0 = colour or pattern for the next drawing (see fill_rect)
set_mode:                       @ r0 = colour
        str r0, [r11, #U_MODE]
        bx lr

@ rect_c: fill_rect with the colour in r12 (saves a set_mode call)
rect_c:                         @ fill_rect with colour r12
        str r12, [r11, #U_MODE]
        b fill_rect

@ ----------------------------------------------------------------------------
@  outline: r0 = x, r1 = y, r2 = width, r3 = height, r12 = colour
@  A one-pixel frame: four thin rectangles (top, bottom, left, right)
@ ----------------------------------------------------------------------------
outline:                        @ r0 = x, r1 = y, r2 = w, r3 = h, colour r12
        push {r4-r7, lr}        @ One-pixel frame
        mov r4, r0              @ Keep x, y, w, h across the calls
        mov r5, r1
        mov r6, r2
        mov r7, r3
        str r12, [r11, #U_MODE]
        movs r3, #1             @ Top edge
        bl fill_rect
        mov r0, r4              @ Bottom edge
        add r1, r5, r7
        subs r1, #1
        mov r2, r6
        movs r3, #1
        bl fill_rect
        mov r0, r4              @ Left edge
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        add r0, r4, r6          @ Right edge
        subs r0, #1
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  draw_mask: r0 = x, r1 = y, r2 = bitmap address, r3 = rows
@  Each row of the bitmap is one word, bit 0 = leftmost pixel. Pixels
@  whose bit is set are painted in the colour U_MODE (0 or 1), the
@  others are left alone, so shapes can be drawn over the board.
@  Stops a row as soon as no set bit is left in it.
@    r4 x    r5 y    r6 bitmap    r7 rows left    r8 pixel x
@    r10 bits of the row still to draw
@ ----------------------------------------------------------------------------
draw_mask:                      @ r0 = x, r1 = y, r2 = rows of 32 bits,
        push {r4-r8, r10, lr}   @ r3 = row count. Draws the set bits
        mov r4, r0              @ in the colour U_MODE (bit 0 leftmost)
        mov r5, r1
        mov r6, r2
        mov r7, r3
dm_row:
        cmp r7, #0
        beq dm_done
        ldr r10, [r6], #4       @ Next row of bits
        mov r8, r4
dm_bit:
        cmp r10, #0
        beq dm_next             @ No more pixels in this row
        tst r10, #1
        beq dm_skip
        mov r0, r8              @ Bit set: plot it
        mov r1, r5
        ldr r2, [r11, #U_MODE]
        bl plot
dm_skip:
        lsr r10, r10, #1        @ Next bit is the next pixel to the right
        add r8, r8, #1
        b dm_bit
dm_next:
        adds r5, #1
        subs r7, #1
        b dm_row
dm_done:
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  draw_piece: r0 = x, r1 = y (top left of the 24 x 24 picture),
@  r2 = piece code (type 1..6, plus 8 for Black)
@  First the halo (the shape grown by one pixel) in the opposite colour,
@  one pixel up and left, then the piece itself in its own colour. See
@  SPRITES and HALOS in data.s.
@ ----------------------------------------------------------------------------
draw_piece:                     @ r0 = x, r1 = y, r2 = piece code
        push {r4-r6, lr}        @ Outline in the other colour, then the body
        mov r4, r0
        mov r5, r1
        mov r6, r2
        and r0, r6, #8          @ Halo colour: black for a white piece,
        movs r1, #1             @ white for a black one
        cmp r0, #0
        it ne
        movne r1, #0
        str r1, [r11, #U_MODE]
        and r0, r6, #7          @ Halo address: HALOS + 104 * (type - 1)
        subs r0, #1
        movs r1, #104
        mul r0, r0, r1
        ldr r2, =HALOS
        add r2, r0
        ldr r0, [r11, #U_BASE]  @ (label offset -> real address)
        add r2, r0
        subs r0, r4, #1
        subs r1, r5, #1
        movs r3, #26            @ 26 rows
        bl draw_mask
        and r0, r6, #8          @ Body colour: white for White, black
        movs r1, #0             @ for Black
        cmp r0, #0
        it ne
        movne r1, #1
        str r1, [r11, #U_MODE]
        and r0, r6, #7          @ Body address: SPRITES + 96 * (type - 1)
        subs r0, #1
        movs r1, #96
        mul r0, r0, r1
        ldr r2, =SPRITES
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        mov r0, r4
        mov r1, r5
        movs r3, #24            @ 24 rows
        bl draw_mask
        pop {r4-r6, pc}

@ clear_screen: the whole screen buffer white (not sent yet)
@ Sets the 50 pixel bytes of each of the 240 lines to 0xFF.
clear_screen:                   @ Whole screen white
        ldr r0, [r11, #U_LCD]
        movs r1, #240
        mvn r2, #0              @ r2 = 0xFFFFFFFF, strb writes 0xFF
cs_line:
        movs r3, #0
cs_byte:
        strb r2, [r0, r3]
        adds r3, #1
        cmp r3, #50
        blt cs_byte
        adds r0, #52            @ Next line (skips the 2 header bytes)
        subs r1, #1
        bne cs_line
        bx lr

@ refresh: send the whole screen buffer to the LCD (tail call)
refresh:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #FORCED_REFRESH
        bx r3

@ ----------------------------------------------------------------------------
@  write_line: r0 = screen line: send that one line to the LCD
@  DMCP's LCD_write_line takes the line's 2-byte header, just before the
@  pixels: byte 0 is a command (1 = write), byte 1 the line number
@  counted from the bottom of the screen (240 - y). The command byte is
@  set back to 0 afterwards, as DB48x does.
@ ----------------------------------------------------------------------------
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
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_WRITE_LINE
        blx r3
        movs r1, #0
        strb r1, [r4]
        pop {r4, pc}

@ send_lines: r0 = first line, r1 = last line (clipped to 0..239)
@ Sends just that band of the screen: used after redrawing a few squares.
send_lines:                     @ r0 = first line, r1 = last line
        push {r4, r5, lr}
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #239
        it gt
        movgt r1, #239
        mov r4, r0              @ r4 = line, r5 = last line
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
@  Text: FW x FH font (9 x 15 bold). flags: 1 extra bold (double size
@  only), 2 white on black, 4 double size
@ ----------------------------------------------------------------------------
@  Texts are zero-terminated byte strings. Characters outside space..tilde
@  are drawn as a space.

@ ----------------------------------------------------------------------------
@  draw_char: r0 = x, r1 = y, r2 = character, r3 = flags
@  Normal size writes the FW pixels of each of the FH rows straight into
@  the screen buffer (both colours, so the background is painted too).
@  Double size paints each font pixel as a 2 x 2 rectangle with fill_rect.
@  Locals: [sp] rows left (double size), [sp+4] column, [sp+8] bold flag
@    r4 x    r5 y    r6 glyph address    r7 pixel size or rows left
@    r8 1 for white on black    r10 bits of the current row
@ ----------------------------------------------------------------------------
draw_char:                      @ r0 = x, r1 = y, r2 = character, r3 = flags
        push {r4-r8, r10, lr}
        sub sp, sp, #12
        mov r4, r0
        mov r5, r1
        subs r2, #32            @ Index in the font: character - space
        cmp r2, #94
        bls dc_ok               @ (unsigned: below space is huge too)
        movs r2, #0             @ Unknown: draw a space
dc_ok:
        movs r0, #FH * 2        @ FH halfwords per character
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
        movs r7, #FH            @ r7 = rows left
dc_srow:
        ldrh r10, [r6], #2      @ Next row of the glyph
        cmp r8, #0
        beq dc_snorm
        movw r0, #FMASK         @ White on black: flip the FW pixels
        eor r10, r10, r0
dc_snorm:
        ldr r0, [r11, #U_LCD]   @ Byte and bit of pixel (x, y), as in plot
        movs r1, #52
        mla r0, r5, r1, r0
        movw r1, #399
        sub r1, r1, r4
        add r2, r0, r1, lsr #3  @ r2 = byte
        and r1, r1, #7
        movs r3, #1
        lsl r12, r3, r1         @ r12 = bit
        movs r3, #FW            @ r3 = pixels left in the row
dc_spix:
        ldrb r0, [r2]
        tst r10, #1             @ Font bit set: black, else white
        ite ne
        bicne r0, r0, r12
        orreq r0, r0, r12
        strb r0, [r2]
        lsr r10, r10, #1        @ Next font bit, next pixel to the right
        lsrs r12, r12, #1
        bne dc_ssame
        mov r12, #0x80
        subs r2, #1
dc_ssame:
        subs r3, #1
        bne dc_spix
        adds r5, #1             @ Next row
        subs r7, #1
        bne dc_srow
        add sp, sp, #12
        pop {r4-r8, r10, pc}
dc_big:
        movs r0, #FH            @ Rows left
        str r0, [sp]
dc_row:
        ldrh r10, [r6], #2
        ldr r0, [sp, #8]
        cmp r0, #0
        beq dc_bnb
        orr r10, r10, r10, lsl #1 @ Extra bold: smear one pixel right
        movw r0, #FMASK
        and r10, r10, r0
dc_bnb:
        movs r0, #0             @ Column 0
        str r0, [sp, #4]
dc_col:
        ldr r0, [sp, #4]
        cmp r0, #FW
        bge dc_nrow
        lsr r1, r10, r0         @ Font bit of this column,
        and r1, r1, #1
        eor r1, r1, r8          @ flipped for white on black,
        str r1, [r11, #U_MODE]  @ is the colour of a 2 x 2 block
        mul r0, r0, r7
        add r0, r4, r0          @ x + column * 2
        mov r1, r5
        mov r2, r7
        mov r3, r7
        bl fill_rect
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        b dc_col
dc_nrow:
        add r5, r5, r7          @ Down 2 pixels
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dc_row
        add sp, sp, #12
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  draw_text: r0 = x, r1 = y, r2 = text address, r3 = flags
@  -> r0 = x just after the text. Each character advances FW pixels
@  (twice that at double size). A text that would go past the right edge
@  of the screen stops there (draw_char writes into the screen buffer
@  directly and must not go past the end of a line).
@ ----------------------------------------------------------------------------
draw_text:                      @ r0 = x, r1 = y, r2 = text address,
        push {r4-r7, lr}        @ r3 = flags -> r0 = x after the text
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dt_loop:
        ldrb r2, [r6], #1
        cmp r2, #0
        beq dt_done             @ End of the text
        adds r0, r4, #FW        @ Room for this character?
        tst r7, #4
        it ne
        addne r0, #FW
        cmp r0, #400
        bgt dt_done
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

@ text_at: like draw_text, but r2 is the label of a text in the program
text_at:                        @ Same with r2 = label of the text
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b draw_text

@ buf_at: like draw_text, for the text built in U_BUF
buf_at:                         @ Same with the text in U_BUF
        add r2, r11, #U_BUF
        b draw_text

@ Building text in a buffer: r0 = where to write, returns the new end
@ All the put_ routines take r0 = where to write and return r0 = the
@ end of what they wrote, with a zero byte stored there (not counted),
@ so they can be chained: put_str, then put_num, then put_str...

@ put_str: r1 = label of a zero-terminated text to copy
put_str:                        @ r1 = label of a text
        ldr r2, [r11, #U_BASE]
        add r1, r2
@ put_cstr: the same with r1 = address of a text (not a label)
put_cstr:
ps_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ps_done
        strb r2, [r0], #1
        b ps_loop
ps_done:
        strb r2, [r0]           @ The terminating zero
        bx lr

@ put_num: r1 = number >= 0, written in decimal
@ The digits come out last first, so they are pushed on the stack and
@ popped back in the right order.
put_num:                        @ r1 = number >= 0
        push {r4, lr}
        movs r2, #0             @ Count of digits pushed
pn_div:
        movs r3, #10
        udiv r12, r1, r3        @ r12 = n / 10
        mls r3, r12, r3, r1     @ r3 = n - 10 * (n / 10) = last digit
        adds r3, #48            @ As a character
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

@ put_sq: r1 = 0x88 square, written like e4 (file letter, rank digit)
put_sq:                         @ r1 = 0x88 square, like e4
        and r2, r1, #7          @ Column 0..7 -> a..h
        adds r2, #97
        strb r2, [r0], #1
        lsr r2, r1, #4          @ Row 0..7 -> 8..1
        rsb r2, r2, #56
        strb r2, [r0], #1
        movs r2, #0
        strb r2, [r0]
        bx lr

@ ----------------------------------------------------------------------------
@  put_move: r1 = move entry: move | piece type << 16 | capture << 19 |
@  check << 20 (see entry_step and move_entry)
@  Writes the move in long algebraic notation: piece letter (none for a
@  pawn), from square, - or x, to square, =Q for a promotion, + for check.
@  Castling is written O-O or O-O-O.
@ ----------------------------------------------------------------------------
put_move:                       @ r1 = history entry: move | type << 16
        push {r4, r5, lr}       @ | capture << 19 | check << 20
        mov r4, r1
        mov r5, r0
        ubfx r0, r4, #16, #3    @ r0 = piece type
        and r1, r4, #0x7F       @ from
        ubfx r2, r4, #7, #7     @ to
        cmp r0, #6
        bne pm_normal
        subs r3, r2, r1         @ A king moving two squares: castling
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
        beq pm_from             @ Pawns have no letter
        ldr r3, [r11, #U_BASE]
        ldr r12, =PLETTERS      @ Letter of the piece type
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
        bne pm_check            @ Only pawns promote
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

@ ----------------------------------------------------------------------------
@  put_score: r1 = score in centipawns, from the side to move's view
@  Written as +1.2 or -0.5 (pawns, one decimal), or #n for a forced mate
@  in n moves (scores near MATE: MATE - score is the plies to mate).
@ ----------------------------------------------------------------------------
put_score:                      @ r1 = score in centipawns
        push {r4, lr}
        movs r2, #43            @ +
        cmp r1, #0
        bge psc_pos
        movs r2, #45            @ -
        rsbs r1, r1, #0         @ Work with the absolute value
psc_pos:
        strb r2, [r0], #1
        movw r2, #29000
        cmp r1, r2
        blt psc_cp
        movs r2, #35            @ #n: mate in n moves
        strb r2, [r0], #1
        movw r2, #MATE
        sub r1, r2, r1          @ Plies to mate,
        adds r1, #1             @ rounded up to full moves
        lsrs r1, r1, #1
        bl put_num
        pop {r4, pc}
psc_cp:
        mov r4, r1
        movs r2, #100           @ Whole pawns
        udiv r1, r4, r2
        bl put_num
        movs r2, #46            @ .
        strb r2, [r0], #1
        movs r2, #100           @ Tenths: (score mod 100) / 10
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
@  Three ways to number squares are used, take care which one:
@    0x88 square: the engine's (row * 16 + column), see engine.s
@    board square 0..63: row * 8 + column, a8 = 0, h1 = 63
@    screen square 0..63: the same on the screen, top left = 0. It equals
@      the board square, or 63 minus it when the board is turned (U_FLIP)
@  The cursor U_CUR is a screen square, so that the arrow keys move it
@  in the direction they show whichever way the board is turned.

@ sq_xy: r0 = board square 0..63 -> r0 = x, r1 = y of its top left pixel
sq_xy:                          @ r0 = board square 0..63 -> r0 = x, r1 = y
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63       @ Turned board: screen square = 63 - square
        and r1, r0, #7          @ x = BX + column * SQ
        movs r2, #SQ
        mul r1, r1, r2
        adds r1, #BX
        lsrs r0, r0, #3         @ y = BY + row * SQ
        mul r0, r0, r2
        adds r0, #BY
        mov r2, r0              @ Swap into r0 = x, r1 = y
        mov r0, r1
        mov r1, r2
        bx lr

to88:                           @ r0 = 0..63 -> 0x88 square
        lsr r1, r0, #3          @ row
        and r0, r0, #7          @ column
        orr r0, r0, r1, lsl #4  @ row * 16 + column
        bx lr

from88:                         @ r0 = 0x88 square -> 0..63
        lsr r1, r0, #4          @ row
        and r0, r0, #7          @ column
        orr r0, r0, r1, lsl #3  @ row * 8 + column
        bx lr

cursor_sq:                      @ -> r0 = board square under the cursor
        ldr r0, [r11, #U_CUR]
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bx lr

@ ----------------------------------------------------------------------------
@  render_square: r0 = board square 0..63: redraw it in the screen buffer
@  (not sent). Layers, bottom to top:
@    1. the square, white or grey
@    2. its piece, unless it is U_HIDE (the piece is sliding away)
@    3. corner marks if it is the from or to square of the last move
@    4. a dotted double frame if it is part of the best suggestion
@    5. a dot (empty) or corner triangles (capture) if the picked piece
@       can go there
@    6. a double frame if it is the picked piece
@    7. a thick frame if the cursor is on it
@    r4 square    r5 x    r6 y    r7 piece    r8 move being tested
@ ----------------------------------------------------------------------------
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
        beq rs_marks            @ Hidden while it slides
        cmp r7, #0
        beq rs_marks            @ Empty square
        adds r0, r5, #2         @ Piece 2 pixels in from the corner
        adds r1, r6, #2
        mov r2, r7
        bl draw_piece
rs_marks:
        ldr r8, [r11, #U_LAST]  @ Last move: corners
        cmp r8, #0
        beq rs_hint
        and r0, r8, #0x7F       @ Is this square its from...
        bl from88
        cmp r0, r4
        beq rs_corner
        ubfx r0, r8, #7, #7     @ ...or its to square?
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
        ldr r8, [r11, #U_HINTM] @ The first (best) suggestion
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_dots
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_target
rs_dots:
        adds r0, r5, #1         @ Two dotted frames, 1 and 2 pixels in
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
        cmp r4, #32             @ (64 bits: squares 0..31 in TGT0,
        blt rs_tbit             @ 32..63 in TGT1)
        ldr r0, [r11, #U_TGT1]
rs_tbit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq rs_sel              @ Not a target
        cmp r7, #0
        bne rs_tcap
        adds r0, r5, #11        @ Empty: a dot
        adds r1, r6, #12        @ (two crossed rectangles, a rounded dot)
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
        movs r7, #0             @ Three nested frames, 0, 1 and 2 in
rs_cloop:
        add r0, r5, r7
        add r1, r6, r7
        rsb r2, r7, #SQ / 2     @ Size SQ - 2 * r7
        lsl r2, r2, #1
        mov r3, r2
        movs r12, #1
        bl outline
        adds r7, #1
        cmp r7, #3
        blt rs_cloop
rs_done:
        pop {r4-r8, pc}

@ draw_corners: r0 = x, r1 = y of a square: four black L-shaped corner
@ marks (each two 7 x 3 rectangles), showing the last move
draw_corners:                   @ r0 = x, r1 = y of a square
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        adds r0, r4, #1         @ Top left: across
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Top left: down
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8     @ Top right: across
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4     @ Top right: down
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Bottom left: across
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Bottom left: up
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8     @ Bottom right: across
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4     @ Bottom right: up
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        pop {r4, r5, pc}

@ draw_triangles: r0 = x, r1 = y of a square: four black triangles in the
@ corners, marking a capture. Row r of each triangle is 7 - r pixels wide.
draw_triangles:                 @ r0 = x, r1 = y: corner triangles
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        movs r6, #0             @ r6 = row in the triangle
dtr_loop:
        rsb r2, r6, #7          @ Width of this row
        mov r0, r4              @ Top left
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Top right
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Bottom left
        mov r0, r4
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Bottom right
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

@ refresh_square: r0 = board square: redraw it and send its lines only
refresh_square:                 @ r0 = board square: draw and send it
        push {r4, lr}
        mov r4, r0
        bl render_square
        mov r0, r4
        bl sq_xy                @ r1 = top line of the square
        mov r0, r1
        add r1, r1, #SQ - 1     @ to its bottom line
        bl send_lines
        pop {r4, pc}

@ draw_board: the frame and all 64 squares (in the buffer, not sent)
draw_board:
        push {r4, lr}
        movs r0, #BX - 2        @ White margin 2 pixels around the board
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #0
        bl rect_c
        movs r0, #BX - 2        @ with a black frame on its edge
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
@  An animation of ANIM_MS milliseconds. Each frame:
@    1. computes how far along we are, f = elapsed / ANIM_MS (0..256),
@       eased with the smoothstep curve 3f^2 - 2f^3 so the piece starts
@       and stops gently,
@    2. repaints the squares under the piece's previous and new positions
@       (which wipes the old picture),
@    3. draws the piece at the new position,
@    4. sends only the screen lines between the old and new positions.
@  The board itself is not changed: the caller makes or unmakes the move
@  before or after. U_HIDE keeps the piece from also being drawn on its
@  square while it slides.
@  Locals on the stack (offsets A_...): the piece, start and end pixel
@  positions, start time, previous and current positions, elapsed time.
@ ----------------------------------------------------------------------------
        .equ A_PIECE, 0         @ Piece code
        .equ A_X0, 4            @ Start position (pixels)
        .equ A_Y0, 8
        .equ A_X1, 12           @ End position
        .equ A_Y1, 16
        .equ A_T0, 20           @ Time the slide started
        .equ A_PX, 24           @ Position in the previous frame
        .equ A_PY, 28
        .equ A_X, 32            @ Position in this frame
        .equ A_Y, 36
        .equ A_T, 40            @ Elapsed time, at most ANIM_MS
slide:
        push {r4-r8, lr}
        sub sp, sp, #48
        str r0, [sp, #A_PIECE]
        str r3, [r11, #U_HIDE]
        mov r4, r2              @ r4 = to square
        mov r0, r1
        bl sq_xy                @ Start: the from square,
        adds r0, #2             @ 2 pixels in, where pieces are drawn
        adds r1, #2
        str r0, [sp, #A_X0]
        str r1, [sp, #A_Y0]
        str r0, [sp, #A_PX]
        str r1, [sp, #A_PY]
        mov r0, r4              @ End: the to square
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
        movhi r0, r1            @ No further than the end
        str r0, [sp, #A_T]
        lsl r0, r0, #8          @ f = t / duration, 0..256
        udiv r0, r0, r1
        mul r1, r0, r0          @ Ease in and out: 3f^2 - 2f^3
        movw r2, #768           @ = f^2 * (768 - 2f), in units of 256^3,
        sub r2, r2, r0, lsl #1
        mul r1, r1, r2
        lsr r6, r1, #16         @ r6 = eased f, 0..256
        ldr r0, [sp, #A_X0]     @ x = x0 + (x1 - x0) * f / 256
        ldr r1, [sp, #A_X1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_X]
        ldr r0, [sp, #A_Y0]     @ y = y0 + (y1 - y0) * f / 256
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
        ldr r0, [sp, #A_X]      @ The piece on top, at its new spot
        ldr r1, [sp, #A_Y]
        ldr r2, [sp, #A_PIECE]
        bl draw_piece
        ldr r0, [sp, #A_PY]     @ Send the lines that changed
        ldr r1, [sp, #A_Y]
        cmp r0, r1              @ r4 = higher of the two y, r5 = lower
        ite lt
        movlt r4, r0
        movge r4, r1
        ite lt
        movlt r5, r1
        movge r5, r0
        subs r0, r4, #1         @ From one line above (the halo)
        adds r1, r5, #24        @ to the bottom of the lower picture
        bl send_lines
        ldr r0, [sp, #A_X]      @ This frame's position is the next
        str r0, [sp, #A_PX]     @ frame's previous one
        ldr r0, [sp, #A_Y]
        str r0, [sp, #A_PY]
        ldr r0, [sp, #A_T]
        movw r1, #ANIM_MS
        cmp r0, r1
        blo sd_frame            @ Until the full time has passed
        mvn r0, #0              @ Nothing hidden any more
        str r0, [r11, #U_HIDE]
        add sp, sp, #48
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  repaint_under: r0 = x, r1 = y of a piece picture (24 x 24, plus its
@  one-pixel halo): redraw every board square it overlaps (1 to 4)
@  Pixel position -> range of screen columns and rows, then each screen
@  square is turned back into a board square for render_square.
@ ----------------------------------------------------------------------------
repaint_under:                  @ r0 = x, r1 = y of a piece: redraw the
        push {r4-r8, lr}        @ squares it covers (with its outline)
        subs r0, #1 + BX        @ Halo's left edge, relative to the board
        subs r1, #1 + BY
        movs r2, #SQ
        udiv r4, r0, r2         @ r4 = first column
        adds r0, #25            @ Right edge (26 pixels wide)
        udiv r5, r0, r2         @ r5 = last column
        udiv r6, r1, r2         @ r6 = first row
        adds r1, #25
        udiv r7, r1, r2         @ r7 = last row
        cmp r5, #7              @ Not past the board's edge
        it gt
        movgt r5, #7
        cmp r7, #7
        it gt
        movgt r7, #7
ru_row:
        cmp r6, r7
        bgt ru_done
        mov r8, r4              @ r8 = column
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
@  The panel is the right part of the screen, from x = PX0:
@    y = 2    the title, double size
@    y = 34   You: White  Level 2, or Two players
@    y = 51   the status line (whose move, check, mate, messages)
@    y = 69   the last five full moves, one per line, 15 pixels apart
@    y = 146  Suggestions and the three suggested moves with scores
@    y = 210  the key help, two lines
@  It is always redrawn whole (it is small) and sent with refresh.

@ ----------------------------------------------------------------------------
@  status_text: -> r2 = label of the text for the status line
@  A message (U_MSG) wins over the game status:
@    U_MSG 1 thinking, 2 EXIT again to leave, 3 not a legal move,
@          4 looking for suggestions
@  Then U_STATUS: 3 stalemate, 4 game too long, 5 repetition, 6 fifty
@  moves, 2 mate, 1 check, 0 normal.
@  Against the machine the texts speak to you (Your move, I win...),
@  in two-player mode they name the side (White to move, Black wins...).
@    r0 message or status    r1 side to move    r3 your side (16 = two)
@ ----------------------------------------------------------------------------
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
        bne st4r
        ldr r2, =STR_TOOLONG
        bx lr
st4r:
        cmp r0, #5
        bne st4f
        ldr r2, =STR_REPET
        bx lr
st4f:
        cmp r0, #6
        bne st4c
        ldr r2, =STR_FIFTY
        bx lr
st4c:
        cmp r3, #16
        beq st_two
        cmp r0, #2              @ Mate: whoever must move has lost
        bne st6
        ldr r2, =STR_WIN
        cmp r1, r3
        it eq
        ldreq r2, =STR_LOSE     @ (your turn and mated: I win)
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
        ldr r2, =STR_EMPTY      @ My turn: nothing to say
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

@ ----------------------------------------------------------------------------
@  draw_panel: redraw the whole side panel in the screen buffer
@    y = 2    the title          y = 36, 53   W: name, B: name
@    y = 72   the status line (or what the engine does, U_ESTAT)
@    y = 92   MLINES full moves (the last ones unless scrolled back), or
@             the suggestions when shown
@    y = 165  the strength of the suggestions
@    y = 189  the keys
@  The panel is 156 pixels wide: 17 characters. Longer lines are cut.
@  During a replay the panel is different: see draw_rpanel (history.s).
@    r4 number of suggestions    r5 suggestion    r8 write pointer
@ ----------------------------------------------------------------------------
draw_panel:
        ldr r0, [r11, #U_REPLAY]
        cmp r0, #0
        bne draw_rpanel
        push {r4-r8, lr}
        movs r0, #PX0           @ Clear the panel area
        movs r1, #0
        movs r2, #400 - PX0
        movs r3, #240
        movs r12, #0
        bl rect_c
        movs r0, #PX            @ Title
        movs r1, #2
        ldr r2, =STR_CHESS
        movs r3, #5             @ Double size, extra bold
        bl text_at
        add r0, r11, #U_BUF     @ White: name
        ldr r1, =STR_WHITEC
        bl put_str
        add r1, r11, #W_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #36
        movs r3, #0
        bl buf_at
        add r0, r11, #U_BUF     @ Black: name
        ldr r1, =STR_BLACKC
        bl put_str
        add r1, r11, #B_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #53
        movs r3, #0
        bl buf_at
        ldr r0, [r11, #U_MSG]   @ Status: what the engine does,
        cmp r0, #5
        bne dp_stat
        movs r0, #PX
        movs r1, #72
        add r2, r11, #U_ESTAT
        movs r3, #0
        bl draw_text
        b dp_list
dp_stat:
        bl status_text          @ or the game's status
        movs r0, #PX
        movs r1, #72
        movs r3, #0
        bl text_at
dp_list:
        ldr r4, [r11, #U_HINTN] @ r4 = number of suggestions
        cmp r4, #0
        bne dp_hints
        movs r0, #92            @ No suggestions: the moves
        movs r1, #MLINES
        bl draw_moves
        b dp_keys
dp_hints:
        movs r0, #PX            @ Suggestions instead of the moves
        movs r1, #92
        ldr r2, =STR_HINTS
        movs r3, #0
        bl text_at
        movs r5, #0             @ r5 = suggestion number
dp_hloop:
        add r0, r11, #U_BUF     @ 1. Ng1-f3  +0.3
        adds r1, r5, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        add r0, r11, #U_HINTM   @ The move,
        ldr r0, [r0, r5, lsl #2]
        bl move_entry           @ described in the current position
        mov r1, r0
        mov r0, r8
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_HINTS   @ and its score
        ldr r1, [r1, r5, lsl #2]
        bl put_score
        movs r0, #PX
        movs r1, #17            @ y = 109 + 17 * number
        mul r1, r5, r1
        adds r1, #109
        movs r3, #0
        bl buf_at
        adds r5, #1
        cmp r5, r4
        blt dp_hloop
dp_keys:
        add r0, r11, #U_BUF     @ 7 9 hint level n
        ldr r1, =STR_HLEVEL
        bl put_str
        ldr r1, [r11, #U_HLEVEL]
        bl put_num
        movs r0, #PX
        movs r1, #165
        movs r3, #0
        bl buf_at
        movs r0, #PX            @ Key help at the bottom
        movs r1, #189
        ldr r2, =STR_KEYS1
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #206
        ldr r2, =STR_KEYS2
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #223
        ldr r2, =STR_KEYS3
        movs r3, #0
        bl text_at
        pop {r4-r8, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_moves: r0 = y of the first line, r1 = number of lines: the last
@  full moves up to the position shown (U_NHIST plies), one per line,
@  like  12. Ng1-f3 Nb8-c6, or earlier ones when the list is scrolled
@  back by U_MSCROLL full moves
@  The list is made by replaying the game: goto_ply puts the board at
@  the first ply shown, then entry_step makes each move while it
@  describes it (piece, capture, check), because those details depend on
@  the position before and after the move. The history only keeps the
@  moves themselves. When the list is done the board is back on the
@  position shown.
@    r4 plies    r5 first full move shown    r6 y    r7 ply
@    r8 write pointer in U_BUF    r10 lines
@ ----------------------------------------------------------------------------
draw_moves:
        push {r4-r8, r10, lr}
        mov r6, r0
        mov r10, r1
        ldr r4, [r11, #U_NHIST] @ r4 = plies played
        adds r0, r4, #1
        lsrs r5, r0, #1         @ r5 = full moves
        subs r5, r5, r10
        ldr r0, [r11, #U_MSCROLL] @ (minus those scrolled back)
        subs r5, r5, r0
        it lt
        movlt r5, #0            @ r5 = first full move shown
        lsl r7, r5, #1          @ r7 = ply
        mov r0, r7
        bl goto_ply             @ Board as it was before that ply
dmv_loop:
        cmp r7, r4
        bge dmv_done            @ All shown
        cmp r10, #0
        beq dmv_rest            @ Lines full (scrolled back)
        add r0, r11, #U_BUF     @ 12. Ng1-f3 Nb8-c6
        lsr r1, r7, #1          @ Move number = ply / 2 + 1
        adds r1, #1
        bl put_num
        movs r1, #46            @ .
        strb r1, [r0], #1
        movs r1, #32            @ space
        strb r1, [r0], #1
        mov r8, r0
        mov r0, r7              @ White's move: describe it and play it
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        mov r8, r0
        adds r7, #1
        cmp r7, r4
        bge dmv_draw            @ Black has not replied yet
        movs r1, #32
        strb r1, [r8], #1
        mov r0, r7              @ Black's move
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        adds r7, #1
dmv_draw:
        movs r0, #PX
        mov r1, r6
        movs r3, #0
        bl buf_at
        adds r6, #17            @ Next line
        subs r10, #1
        b dmv_loop
dmv_rest:
        mov r0, r4              @ Board back on the position shown
        bl goto_ply
dmv_done:
        pop {r4-r8, r10, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  move_entry: r0 = move -> r0 = the move with its description bits,
@  for a move about to be played in the current position:
@    bits 16-18 the moving piece's type, bit 19 set for a capture
@  (en passant counts: a pawn changing file is always a capture).
@  The check bit 20 is added by whoever plays the move.
@ ----------------------------------------------------------------------------
move_entry:                     @ r0 = move -> r0 = entry as in the
        push {r4, lr}           @ history, for the current position
        mov r4, r0
        and r1, r4, #0x7F
        ldrb r2, [r11, r1]      @ Moving piece
        and r2, r2, #7
        orr r4, r4, r2, lsl #16 @ Its type in bits 16-18
        ubfx r1, r0, #7, #7
        ldrb r3, [r11, r1]      @ Piece on the target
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

@ draw_all: redraw the whole screen (board and panel) and send it, or
@ the engine log while it is shown instead
draw_all:                       @ Board and panel, whole screen
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne show_log            @ (or the engine log, if shown)
        push {r4, lr}
        bl clear_screen
        bl draw_board
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ refresh_panel: redraw the panel and send the screen
refresh_panel:
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne show_log
        push {r4, lr}
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ ============================================================================
@  Title screen -> r0 = 0 to quit, 1 for a new game, 2 to continue
@ ============================================================================
@  Layout: the word Chess, the credits, a rank of pieces as decoration,
@  then the choices:
@    y = 104  Play as  1 White  2 Black  3 Two players
@    y = 121  Level n  + / -
@    y = 138  4 Player: name   (two players: 4 White: name,
@    y = 155                    5 Black: name)
@    y = 176  ENTER and F1 (when a game is waiting) on the left,
@    y = 193  F2 and EXIT on the right
@    y = 222  the version (tag and commit) in the bottom right corner
@  The selected side and the level are shown white on black. ENTER
@  continues the unfinished game if there is one (then F1 starts a new
@  one), otherwise it starts a new game. F2 lists the past games.
@  Keys: 1 2 3 choose the side (U_NEWSIDE 0, 8, 16), + - or the arrows
@  change the level (1..10), 4 and 5 choose the players. Each change
@  redraws the screen.
@    r4 side or counter    r5 x of a piece, or y of a line
@ ----------------------------------------------------------------------------
title_screen:
        push {r4-r6, lr}
ts_draw:
        bl clear_screen
        movs r0, #200 - TITLE_W / 2 @ The title, centred
        movs r1, #6
        ldr r2, =TITLE
        ldr r3, [r11, #U_BASE]
        add r2, r3
        movs r3, #TITLE_H
        movs r12, #1            @ in black
        str r12, [r11, #U_MODE]
        bl draw_mask_wide
        movs r0, #200 - 130     @ Credits
        movs r1, #46
        ldr r2, =STR_BY
        movs r3, #1
        bl text_at
        movs r0, #86            @ A rank of pieces
        movs r1, #64
        movs r2, #8 * SQ + 4
        movs r3, #SQ + 4
        movs r12, #1
        bl outline              @ Frame around eight squares
        movs r4, #0             @ r4 = square 0..7
ts_rank:
        movs r0, #SQ
        mul r5, r4, r0
        adds r5, #88            @ r5 = x
        and r12, r4, #1         @ White and grey squares in turn
        lsl r12, r12, #1
        mov r0, r5
        movs r1, #66
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        ldr r0, [r11, #U_BASE]  @ The piece for this square (TRANK:
        ldr r1, =TRANK          @ rook knight bishop queen king ...)
        add r0, r1
        ldrb r2, [r0, r4]
        adds r0, r5, #2
        movs r1, #68
        bl draw_piece
        adds r4, #1
        cmp r4, #8
        blt ts_rank

        movs r0, #20            @ Play as: 1 White  2 Black  3 Two players
        movs r1, #104
        ldr r2, =STR_PLAYAS
        movs r3, #0
        bl text_at
        ldr r4, [r11, #U_NEWSIDE]
        movs r0, #92
        movs r1, #104
        ldr r2, =STR_1W
        movs r3, #2             @ Flags 2 (white on black) if selected
        cmp r4, #0
        it ne
        movne r3, #0
        bl text_at
        movs r0, #164
        movs r1, #104
        ldr r2, =STR_2B
        movs r3, #2
        cmp r4, #8
        it ne
        movne r3, #0
        bl text_at
        movs r0, #236
        movs r1, #104
        ldr r2, =STR_3P
        movs r3, #2
        cmp r4, #16
        it ne
        movne r3, #0
        bl text_at
        movs r0, #20            @ Level
        movs r1, #121
        ldr r2, =STR_LEVEL
        movs r3, #0
        bl text_at
        movs r0, #92            @ The level, white on black: one digit,
        movs r1, #121           @ or 1 then 0 for level 10
        ldr r2, [r11, #U_LEVEL]
        adds r2, #48
        cmp r2, #58
        bne ts_lv1
        movs r2, #49
        movs r3, #2
        bl draw_char
        movs r0, #101
        movs r1, #121
        movs r2, #48
ts_lv1:
        movs r3, #2
        bl draw_char
        movs r0, #110           @ + / - after it
        ldr r1, [r11, #U_LEVEL]
        cmp r1, #10
        it eq
        moveq r0, #119
        movs r1, #121
        ldr r2, =STR_PLUSMINUS
        movs r3, #0
        bl text_at
        add r0, r11, #U_BUF     @ Players: 4 Player: name, or
        ldr r1, =STR_4PLAYER    @ 4 White: name and 5 Black: name
        cmp r4, #16
        it eq
        ldreq r1, =STR_4WHITE
        bl put_str
        ldr r1, [r11, #U_SEL1]
        bl put_player
        movs r0, #20
        movs r1, #138
        movs r3, #0
        bl buf_at
        cmp r4, #16
        bne ts_actions
        add r0, r11, #U_BUF
        ldr r1, =STR_5BLACK
        bl put_str
        ldr r1, [r11, #U_SEL2]
        bl put_player
        movs r0, #20
        movs r1, #155
        movs r3, #0
        bl buf_at
ts_actions:                     @ Two columns: ENTER and F1 on the left,
        movs r0, #20            @ F2 and EXIT on the right
        movs r1, #176
        ldr r2, =STR_START
        ldr r3, [r11, #U_SAVED] @ ENTER continues a waiting game,
        cmp r3, #0
        it ne
        ldrne r2, =STR_CONTINUE
        movs r3, #0
        bl text_at
        ldr r0, [r11, #U_SAVED] @ and F1 starts a new one then
        cmp r0, #0
        beq ts_right
        movs r0, #20
        movs r1, #193
        ldr r2, =STR_NEWGAME
        movs r3, #0
        bl text_at
ts_right:
        movs r0, #200
        movs r1, #176
        ldr r2, =STR_HISTORY
        movs r3, #0
        bl text_at
        movs r0, #200
        movs r1, #193
        ldr r2, =STR_QUIT
        movs r3, #0
        bl text_at
        movw r0, #396 - FW * VERSION_LEN @ The version, bottom right
        movs r1, #240 - FH - 3
        ldr r2, =STR_VERSION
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
        cmp r0, #K_F2           @ F2: the past games
        bne ts_k1
        bl history_screen
        cmp r0, #0              @ A game was resumed there: play it
        beq ts_draw
        movs r0, #2
        pop {r4-r6, pc}
ts_k1:
        cmp r0, #K_1            @ 1: play White
        bne ts_k2
        movs r1, #0
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k2:
        cmp r0, #K_2            @ 2: play Black
        bne ts_k3
        movs r1, #8
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k3:
        cmp r0, #K_3            @ 3: two players
        bne ts_k4
        movs r1, #16
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k4:
        cmp r0, #K_4            @ 4: choose the (White) player
        bne ts_k5
        movs r0, #1
        bl pick_player
        b ts_draw
ts_k5:
        cmp r0, #K_5            @ 5: choose the Black player
        bne ts_kup
        ldr r1, [r11, #U_NEWSIDE]
        cmp r1, #16             @ (two players only)
        bne ts_key
        movs r0, #2
        bl pick_player
        b ts_draw
ts_kup:
        ldr r1, [r11, #U_LEVEL]
        cmp r0, #K_ADD          @ + or up: level up, at most 10
        it ne
        cmpne r0, #K_UP
        bne ts_kdn
        cmp r1, #10
        it lt
        addlt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_kdn:
        cmp r0, #K_SUB          @ - or down: level down, at least 1
        it ne
        cmpne r0, #K_DOWN
        bne ts_key              @ Any other key: ignored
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

@ ----------------------------------------------------------------------------
@  draw_mask_wide: r0 = x, r1 = y, r2 = bitmap, r3 = rows
@  For bitmaps wider than 32 pixels (the title): each row is TITLE_WPR
@  words, drawn as TITLE_WPR one-row draw_mask calls 32 pixels apart.
@    r4 x    r5 y    r6 row address    r7 rows left    r8 word in row
@ ----------------------------------------------------------------------------
draw_mask_wide:                 @ r0 = x, r1 = y, r2 = bitmap with
        push {r4-r8, lr}        @ TITLE_WPR words per row, r3 = rows
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dmw_row:
        movs r8, #0
dmw_word:
        add r0, r4, r8, lsl #5  @ x + 32 * word
        mov r1, r5
        add r2, r6, r8, lsl #2  @ address of the word
        movs r3, #1             @ one row
        bl draw_mask
        add r8, r8, #1
        cmp r8, #TITLE_WPR
        blt dmw_word
        adds r5, #1
        add r6, r6, #TITLE_WPR * 4 @ Next row of the bitmap
        subs r7, #1
        bne dmw_row
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  The game
@ ============================================================================
@  The history HIST keeps every move of the game as a halfword, U_NHIST
@  of them. The current position is always the start position with those
@  moves played. There is no stored undo information: to go back, the
@  game is replayed from the start (goto_ply), which takes far less than
@  a millisecond even for a long game. This keeps the history at 2 bytes
@  a move, so a whole game (HISTMAX plies) fits.

@ new_game: a fresh game for the side and players chosen on the title
@ screen, dated now
new_game:
        push {r4, lr}
        ldr r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl start_position
        bl reset_state
        bl set_game_names       @ Who plays (players.s)
        bl set_game_date        @ and when it started
        pop {r4, pc}

@ start_position: set up the board at the start of a game
@ Copies the 70-character start position text to TEXT and parses it.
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

@ goto_ply: r0 = n: put the board in the position after the first n moves
@ of the history (start position, then n calls to make)
goto_ply:                       @ r0 = n: position after the first n
        push {r4, r5, lr}       @ moves of the history
        mov r4, r0              @ r4 = n
        bl start_position
        movs r5, #0             @ r5 = moves played so far
gp_loop:
        cmp r5, r4
        bge gp_done
        add r0, r11, #HIST
        ldrh r0, [r0, r5, lsl #1] @ HIST + 2 * r5
        bl make
        adds r5, #1
        b gp_loop
gp_done:
        pop {r4, r5, pc}

@ entry_step: r0 = ply: play move number ply of the history on the board
@ (which must be in the position just before it) -> r0 = the move with
@ its description bits: piece and capture from move_entry before the
@ move, check (bit 20) from the position after it. Used to list moves.
entry_step:                     @ r0 = ply: play that move of the history
        push {r4, lr}           @ -> r0 = its entry (piece, capture, check)
        add r1, r11, #HIST
        ldrh r0, [r1, r0, lsl #1]
        mov r4, r0              @ r4 = move
        bl move_entry           @ Describe it first
        mov r1, r4
        mov r4, r0              @ r4 = entry
        mov r0, r1
        bl make                 @ Then play it
        bl in_check             @ Does it give check?
        cmp r0, #0
        it ne
        orrne r4, r4, #0x100000
        mov r0, r4
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  reset_state: a fresh game state for the position on the board
@  Empty history and marks, nothing picked or hidden, and the board
@  turned so that the player's pieces are at the bottom (only when
@  playing Black against the machine), with the cursor on the king's
@  pawn (e2 for White, e7 for Black, which is screen square 51 when
@  the board is turned).
@ ----------------------------------------------------------------------------
reset_state:                    @ Fresh game state for the position
        add r0, r11, #MOVES     @ Empty move stack
        str r0, [r11, #MSP]
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_LAST]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        str r0, [r11, #U_HTOP]  @ Nothing to redo
        str r0, [r11, #U_MSCROLL]
        mvn r0, #0              @ -1: none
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

@ game_status: work out U_STATUS for the position (see status in engine.s)
@ and declare a draw: 6 after fifty moves (100 plies) with no capture or
@ pawn move, 5 when the position has come up for the third time (same
@ side to move, castling rights and en passant capture: rep_hash),
@ and 4 when the history is full, so a game can never outgrow HIST. A
@ mate stays a mate. Repetitions are counted by playing the game again
@ from the start (as goto_ply does), which leaves the board as it was;
@ only the last HMC plies can repeat the position, every other one.
@    r4 status    r5, r6 hash keys of the position    r7 plies    r8 ply
@    r10 times the position was seen    [sp] first ply that can repeat it
game_status:                    @ Status of the position: also a draw
        push {r4-r8, r10, lr}   @ by repetition (5), fifty moves (6) or
        sub sp, sp, #4          @ when the history is full (4)
        bl status
        mov r4, r0
        cmp r4, #2
        bge gs_full
        ldr r0, [r11, #HMC]
        cmp r0, #100
        blt gs_rep
        movs r4, #6
        b gs_full
gs_rep:
        cmp r0, #8              @ A third time takes 8 plies at least
        blt gs_full
        ldr r7, [r11, #U_NHIST]
        sub r0, r7, r0
        str r0, [sp]
        bl rep_hash
        mov r5, r0
        mov r6, r1
        bl start_position
        movs r8, #0
        movs r10, #0
gs_l:
        ldr r0, [sp]
        cmp r8, r0
        blt gs_mk
        sub r0, r7, r8
        tst r0, #1
        bne gs_mk
        bl rep_hash
        cmp r0, r5
        it eq
        cmpeq r1, r6
        bne gs_mk
        adds r10, #1
gs_mk:
        cmp r8, r7
        bge gs_end
        add r0, r11, #HIST
        ldrh r0, [r0, r8, lsl #1]
        bl make
        adds r8, #1
        b gs_l
gs_end:
        cmp r10, #3
        it ge
        movge r4, #5
gs_full:
        mov r0, r4
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        blt gs_done
        cmp r0, #2              @ (a mate on the last move stays a mate)
        it lt
        movlt r0, #4
gs_done:
        str r0, [r11, #U_STATUS]
        add sp, sp, #4
        pop {r4-r8, r10, pc}

@ rep_hash: -> r0, r1 the hash keys of the position as repetitions see
@ it: the keys count the en passant file after every double pawn move,
@ but the rules only when a pawn can take en passant, so its key is
@ taken out when no pawn of the side to move stands next to the pawn
@ that moved.
@    r4 en passant square    r5 square of the pawn that moved    r6 our pawn
rep_hash:                       @ -> r0, r1 hash keys for repetitions
        push {r4-r6, lr}
        ldrb r4, [r11, #EPSQ]
        cmp r4, #0xFF
        beq rh_keys
        ldrb r0, [r11, #SIDE]
        orr r6, r0, #1          @ Our pawn
        cmp r0, #0
        ite eq
        addeq r5, r4, #16       @ White takes on row 6 from row 5
        subne r5, r4, #16
        sub r1, r5, #1
        tst r1, #0x88
        bne rh_r
        ldrb r2, [r11, r1]
        cmp r2, r6
        beq rh_keys             @ It can: the keys as they are
rh_r:
        add r1, r5, #1
        tst r1, #0x88
        bne rh_out
        ldrb r2, [r11, r1]
        cmp r2, r6
        beq rh_keys
rh_out:
        and r0, r4, #7          @ No pawn can: without the en passant key
        add r0, r0, #2064
        bl zx
        ldr r5, [r11, #HASH1]
        ldr r6, [r11, #HASH2]
        and r0, r4, #7
        add r0, r0, #2064
        bl zx
        mov r0, r5
        mov r1, r6
        pop {r4-r6, pc}
rh_keys:
        ldr r0, [r11, #HASH1]
        ldr r1, [r11, #HASH2]
        pop {r4-r6, pc}

@ my_turn: -> r0 = 1 if a person moves now, 0 if the machine does
my_turn:                        @ -> r0 = 1 if a player moves now
        ldr r1, [r11, #U_HUMAN]
        movs r0, #1
        cmp r1, #16             @ Two players: always
        it eq
        bxeq lr
        ldrb r2, [r11, #SIDE]   @ Otherwise when the side to move is yours
        cmp r1, r2
        it ne
        movne r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  game: play until the player leaves (EXIT twice)
@  gm_new_pos runs after every change of position: it works out the
@  status and redraws everything. Then, if the game is not over and it
@  is the machine's turn, it thinks and plays. Otherwise it waits for a
@  key and handles it:
@    EXIT       first press arms (message), second press leaves
@    F5         show the engine log (then F5 or EXIT back, arrows scroll)
@    F3         play again moves taken back
@    up, down   scroll the list of moves
@    7, 9       weaker, stronger suggestions
@    F4         turn the board
@    F2, BSP    drop the picked piece, or take back moves
@    F1, +      suggestions
@    8 2 4 6    move the cursor (only the two squares are redrawn)
@    5, ENTER   pick a piece, or move the picked piece here
@  Any key clears a message shown on the status line.
@    r4 key    r5 cursor before    r6 cursor after
@ ----------------------------------------------------------------------------
game:
        push {r4-r8, lr}
gm_new_pos:
        bl game_status
        bl draw_all
gm_turn:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Game over: only keys from now on
        bl my_turn
        cmp r0, #0
        bne gm_input
        movs r0, #1             @ My move
        str r0, [r11, #U_MSG]   @ (Thinking... on the status line)
        bl refresh_panel
        bl think                @ r0 = move, 0 if none found
        movs r1, #0
        str r1, [r11, #U_MSG]
        cmp r0, #0
        beq gm_new_pos
        bl play_move
        b gm_new_pos

gm_input:
        bl wait_key
        mov r4, r0
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        beq gm_board
        cmp r4, #K_F5           @ The log is shown: F5 or EXIT go back
        it ne                   @ to the board, the arrows scroll it,
        cmpne r4, #K_EXIT       @ other keys do nothing
        bne gm_logkey
        movs r0, #0
        str r0, [r11, #U_ELVIEW]
        bl draw_all
        b gm_input
gm_logkey:
        mov r0, r4
        bl log_keys
        b gm_input
gm_board:
        cmp r4, #K_EXIT
        bne gm_noexit
        ldr r0, [r11, #U_EXITARM]
        cmp r0, #0
        bne gm_leave            @ Second EXIT: leave
        movs r0, #1             @ First EXIT: ask for another one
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
        cmp r4, #K_F5           @ F5: the engine log
        bne gm_kredo
        bl show_log
        b gm_input
gm_kredo:
        cmp r4, #K_F3           @ F3: redo moves taken back
        bne gm_kscroll
        bl redo
        cmp r0, #0
        beq gm_input
        b gm_new_pos
gm_kscroll:
        cmp r4, #K_UP           @ Arrows: scroll the list of moves
        it ne
        cmpne r4, #K_DOWN
        bne gm_klevel
        mov r0, r4
        bl scroll_moves
        b gm_input
gm_klevel:
        cmp r4, #K_7            @ 7 and 9: weaker, stronger suggestions
        it ne
        cmpne r4, #K_9
        bne gm_kflip
        ldr r0, [r11, #U_HLEVEL]
        cmp r4, #K_7
        ite eq
        subeq r0, #1
        addne r0, #1
        cmp r0, #1
        it lt
        movlt r0, #1
        cmp r0, #10
        it gt
        movgt r0, #10
        str r0, [r11, #U_HLEVEL]
        bl refresh_panel
        b gm_input
gm_kflip:
        cmp r4, #K_F4           @ F4: turn the board around
        bne gm_kundo
        ldr r0, [r11, #U_FLIP]
        eor r0, r0, #1
        str r0, [r11, #U_FLIP]
        ldr r0, [r11, #U_CUR]   @ Keep the cursor on the same board
        rsb r0, r0, #63         @ square (it is a screen square)
        str r0, [r11, #U_CUR]
        bl draw_all
        b gm_input
gm_kundo:
        cmp r4, #K_F2           @ F2 or backspace
        it ne
        cmpne r4, #K_BSP
        bne gm_khint
        ldr r0, [r11, #U_SEL]
        cmp r0, #0
        blt gm_undo
        bl unpick               @ A piece is picked: just drop it
        b gm_input
gm_undo:
        bl take_back
        b gm_new_pos
gm_khint:
        cmp r4, #K_F1           @ F1 or +: suggestions
        it ne
        cmpne r4, #K_ADD
        bne gm_kplay
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Not when the game is over
        movs r0, #4             @ Looking for moves...
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl suggest
        movs r0, #0
        str r0, [r11, #U_MSG]
        bl draw_all             @ Board (best one framed) and the list
        b gm_input
gm_kplay:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Game over: no more moves
        ldr r5, [r11, #U_CUR]   @ Cursor keys
        mov r6, r5
        cmp r4, #K_8            @ Up, unless on the top row
        bne gm_kdown
        cmp r5, #8
        it ge
        subge r6, #8
        b gm_move_cursor
gm_kdown:
        cmp r4, #K_2            @ Down, unless on the bottom row
        bne gm_kleft
        cmp r5, #56
        it lt
        addlt r6, #8
        b gm_move_cursor
gm_kleft:
        cmp r4, #K_4            @ Left, unless in the first column
        bne gm_kright
        ands r0, r5, #7
        it ne
        subne r6, #1
        b gm_move_cursor
gm_kright:
        cmp r4, #K_6            @ Right, unless in the last column
        bne gm_kpick
        and r0, r5, #7
        cmp r0, #7
        it lt
        addlt r6, #1
        b gm_move_cursor
gm_kpick:
        cmp r4, #K_5            @ 5 or ENTER: pick or move
        it ne
        cmpne r4, #K_ENTER
        bne gm_input
        bl pick
        cmp r0, #0
        beq gm_input
        b gm_new_pos            @ A move was played
gm_move_cursor:
        cmp r6, r5
        beq gm_input            @ Against the edge: nothing to do
        str r6, [r11, #U_CUR]
        ldr r0, [r11, #U_FLIP]  @ Redraw the old and new squares
        cmp r0, #0
        it ne
        rsbne r5, r5, #63       @ (old screen square -> board square)
        mov r0, r5
        bl refresh_square
        bl cursor_sq
        bl refresh_square
        b gm_input
gm_leave:
        movs r0, #0             @ (the log is not shown outside a game)
        str r0, [r11, #U_ELVIEW]
        bl release_scratch      @ Give back the memory of the hash table
        pop {r4-r8, pc}
        .ltorg

@ unpick: forget the picked piece and its targets, redraw the board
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

@ ----------------------------------------------------------------------------
@  pick: 5 or ENTER on the cursor square -> r0 = 1 if a move was played
@  On a piece of the side to move: pick it (or pick another one) and
@  mark its legal targets. Elsewhere, with a piece picked: play the move
@  if the square is a legal target, or say it is not legal.
@    r4 square 0..63    r5 0x88 square    r6 picked square
@ ----------------------------------------------------------------------------
pick:                           @ 5 or ENTER -> r0 = 1 if a move was made
        push {r4-r6, lr}
        bl cursor_sq
        mov r4, r0              @ r4 = square
        bl to88
        mov r5, r0              @ r5 = 0x88 square
        ldrb r0, [r11, r5]
        cmp r0, #0
        beq pk_target           @ Empty: maybe a target
        and r0, r0, #8
        ldrb r1, [r11, #SIDE]   @ The side to move (always yours
        cmp r0, r1              @ when you can pick)
        bne pk_target           @ An enemy piece: maybe a capture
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
        blt pk_no               @ Nothing picked: ignore the key
        ldr r0, [r11, #U_TGT0]  @ Is the square one of the targets?
        cmp r4, #32
        blt pk_bit
        ldr r0, [r11, #U_TGT1]
pk_bit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq pk_illegal
        mov r0, r6              @ Yes: move = picked | square << 7
        bl to88
        orr r0, r0, r5, lsl #7
        bl play_move
        movs r0, #1
        pop {r4-r6, pc}
pk_illegal:
        movs r0, #3             @ Not a legal move
        str r0, [r11, #U_MSG]
        bl refresh_panel
pk_no:
        movs r0, #0
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  targets: r0 = board square 0..63 of a piece: set U_TGT0/U_TGT1, one
@  bit per board square it can legally move to (pseudo-legal moves from
@  gen, kept if make + illegal_check says the king is safe)
@    r4 scan pointer    r5 end of list    r6 move    r7 undo
@    r8 0x88 square of the piece
@ ----------------------------------------------------------------------------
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
        and r0, r6, #0x7F       @ Only moves of this piece
        cmp r0, r8
        bne tg_loop
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne tg_un
        lsr r0, r6, #7          @ Legal: set the bit of its target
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

@ ----------------------------------------------------------------------------
@  play_move: r0 = legal move: animate it, make it, add it to the history
@  The board is redrawn first without marks and with the piece lifted
@  (U_HIDE), then the piece slides, then the move is made on the board.
@  The caller redraws the new position.
@    r4 move    r6 from 0..63    r7 to 0..63
@ ----------------------------------------------------------------------------
play_move:                      @ r0 = move: slide, make, record
        push {r4-r7, lr}
        mov r4, r0
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne pm_noshow           @ The log is shown: no animation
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
        and r0, r4, #0x7F       @ The piece that moves
        ldrb r0, [r11, r0]
        mov r1, r6
        mov r2, r7
        mov r3, r6
        bl slide
pm_noshow:
        mov r0, r4
        bl make
        ldr r0, [r11, #U_NHIST] @ Every move is kept (the game ends
        add r1, r11, #HIST      @ before the history is full)
        ldr r2, [r11, #U_HTOP]  @ The same move as one taken back: the
        cmp r0, r2              @ moves after it can still be redone.
        bhs pm_new              @ Otherwise they are gone
        ldrh r3, [r1, r0, lsl #1]
        cmp r3, r4
        beq pm_keep
pm_new:
        adds r2, r0, #1
        str r2, [r11, #U_HTOP]
pm_keep:
        strh r4, [r1, r0, lsl #1]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        movs r1, #0             @ The list shows the last moves again
        str r1, [r11, #U_MSCROLL]
        str r4, [r11, #U_LAST]  @ For the corner marks
        bl clear_marks
        pop {r4-r7, pc}

@ clear_marks: no suggestions, no picked piece, no targets
clear_marks:
        movs r0, #0
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        bx lr

@ take_back: undo one move, and a second one if it is then the machine's
@ turn (so you get back to your own move). In two-player mode my_turn is
@ always true, so exactly one move is taken back.
take_back:                      @ Undo your last move (and my reply)
        push {r4, lr}
        bl undo_one
        cmp r0, #0
        beq tb_done             @ Nothing left to undo
        bl my_turn
        cmp r0, #0
        bne tb_done
        bl undo_one
tb_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  undo_one: take back the last move of the history -> r0 = 0 if there
@  was none. Replays the game up to just before it, then slides the
@  piece back from its target to where it came from (the board already
@  shows it there, so the from square is hidden during the slide).
@    r4 new history length    r5 move    r6 from    r7 to
@ ----------------------------------------------------------------------------
undo_one:                       @ -> r0 = 0 if nothing to undo
        push {r4-r7, lr}
        ldr r4, [r11, #U_NHIST]
        cmp r4, #0
        beq uo_none
        ldr r0, [r11, #U_HTOP]  @ The moves from here on can be redone
        cmp r0, r4              @ (also in a game that was resumed,
        it lo                   @ whose moves were not played here)
        strlo r4, [r11, #U_HTOP]
        subs r4, #1
        str r4, [r11, #U_NHIST]
        add r1, r11, #HIST
        ldrh r5, [r1, r4, lsl #1] @ r5 = move to take back
        movs r0, #0             @ The list shows the last moves again
        str r0, [r11, #U_MSCROLL]
        mov r0, r4              @ Replay the game up to before it
        bl goto_ply
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        bne uo_noshow           @ The log is shown: no animation
        and r0, r5, #0x7F       @ Slide back: to -> from
        bl from88
        mov r6, r0
        lsr r0, r5, #7
        bl from88
        mov r7, r0
        and r0, r5, #0x7F       @ The piece, now back on its from square
        ldrb r0, [r11, r0]
        mov r1, r7
        mov r2, r6
        mov r3, r6
        bl slide
uo_noshow:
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
@  set_level: r0 = level 1..10: the search settings for it, from lvltab
@  (evaldata.s): deepest iteration, evaluation noise, and the time
@  budget: think_core and suggest_core start no new pass after half of
@  it, and poll stops at all of it.
@ ----------------------------------------------------------------------------
set_level:
        subs r0, #1
        ldr r1, =lvltab
        ldr r2, [r11, #U_BASE]
        add r1, r1, r2
        ldr r1, [r1, r0, lsl #2] @ depth | noise << 8 | seconds << 16
        uxtb r0, r1
        str r0, [r11, #U_MAXD]
        ubfx r0, r1, #8, #8
        str r0, [r11, #U_NOISE]
        ubfx r0, r1, #16, #8
        movw r2, #1000
        mul r0, r0, r2
        str r0, [r11, #U_TLIM]
        lsr r0, r0, #1
        str r0, [r11, #U_TSOFT]
        bx lr

@ think: the machine's move at its level -> r0 = move
think:
        push {r4, lr}
        ldr r0, [r11, #U_LEVEL]
        bl set_level
        movs r0, #0
        bl note_start
        ldr r0, =think_core
        bl with_scratch
        mov r4, r0
        bl note_end
        bl flush_keys           @ Keys pressed while thinking are dropped
        mov r0, r4
        pop {r4, pc}

@ suggest: the three best moves for the side to move, in U_HINTM and
@ U_HINTS (see suggest_core in engine.s), at the suggestion level
suggest:
        push {r4, lr}
        ldr r0, [r11, #U_HLEVEL]
        bl set_level
        movs r0, #0             @ Suggestions never err on purpose (and
        str r0, [r11, #U_NOISE] @ share the hash table with the machine)
        movs r0, #1
        bl note_start
        ldr r0, =suggest_core
        bl with_scratch
        movs r0, #0
        bl note_end
        bl flush_keys
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  redo: F3, play again moves taken back -> r0 = 0 if there were none
@  Moves taken back stay in HIST after U_NHIST, up to U_HTOP (play_move
@  forgets them when another move is played). Like take_back, a second
@  move is redone if it is then the machine's turn.
@ ----------------------------------------------------------------------------
redo:
        push {r4, lr}
        bl redo_one
        cmp r0, #0
        beq rd_done
        bl my_turn
        cmp r0, #0
        bne rd_one
        bl redo_one
rd_one:
        movs r0, #1
rd_done:
        pop {r4, pc}

@ redo_one: play the next move taken back, if any -> r0 = 0 if none
redo_one:
        push {r4, lr}
        ldr r1, [r11, #U_NHIST]
        ldr r2, [r11, #U_HTOP]
        movs r0, #0
        cmp r1, r2
        bhs ro_done
        add r0, r11, #HIST
        ldrh r0, [r0, r1, lsl #1]
        bl play_move
        movs r0, #1
ro_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  scroll_moves: r0 = K_UP (earlier moves) or K_DOWN (later ones)
@  Moves the list of moves in the panel by one full move. The list stops
@  at the first moves, and down to the last ones. Suggestions shown in
@  its place go away first.
@ ----------------------------------------------------------------------------
scroll_moves:
        push {r4, lr}
        ldr r1, [r11, #U_NHIST] @ r1 = how far back it can go:
        adds r1, #1             @ full moves - lines shown
        lsrs r1, r1, #1
        subs r1, #MLINES
        it lt
        movlt r1, #0
        ldr r2, [r11, #U_MSCROLL]
        cmp r0, #K_UP
        ite eq
        addeq r2, #1
        subne r2, #1
        cmp r2, r1
        it gt
        movgt r2, r1
        cmp r2, #0
        it lt
        movlt r2, #0
        str r2, [r11, #U_MSCROLL]
        ldr r0, [r11, #U_HINTN]
        cmp r0, #0
        beq sm_panel
        bl clear_marks          @ Suggestions shown: board and panel
        bl draw_all
        pop {r4, pc}
sm_panel:
        bl refresh_panel
        pop {r4, pc}

@ ============================================================================
@  What the engine does: status line and log
@ ============================================================================
@  While it thinks (or looks for suggestions), the engine reports
@  through the note_ routines below. Short news goes on the status line
@  (U_ESTAT, shown when U_MSG is 5): the depth of the pass under way,
@  the best move so far and its score, like  d7 Ng1-f3 +0.3
@  Longer lines go to the engine log, a ring of the last ELN lines,
@  which F5 shows instead of the board (also while the engine thinks):
@    -- White move 12, level 7     who thinks, and why
@    Hash table: 4096 entries      memory it could borrow (when it
@                                  changes)
@    d6 Ng1-f3 +0.3 45k 1.25s      each finished pass: depth, best move,
@                                  score, positions so far, time
@    Plays Ng1-f3 2.40s            the answer, and why it stopped if
@                                  it did not finish (time up, EXIT)
@  Suggestion passes are written h1, h2... instead of d1, d2...
@ ----------------------------------------------------------------------------

@ note_start: r0 = 0 the machine thinks, 1 suggestions: log who and why,
@ and start the status line afresh
note_start:
        push {r4, lr}
        mov r4, r0
        add r0, r11, #U_BUF
        ldr r1, =STR_NSTART
        bl put_str
        cmp r4, #0
        beq ns_move
        ldr r1, =STR_NHINTS     @ -- Hints, level 4
        bl put_str
        ldr r1, [r11, #U_HLEVEL]
        bl put_num
        b ns_log
ns_move:
        ldrb r2, [r11, #SIDE]   @ -- White move 12, level 7
        ldr r1, =STR_NWHITE
        cmp r2, #0
        it ne
        ldrne r1, =STR_NBLACK
        bl put_str
        ldr r1, =STR_NMOVE
        bl put_str
        ldr r1, [r11, #U_NHIST]
        lsrs r1, r1, #1
        adds r1, #1
        bl put_num
        ldr r1, =STR_NLEVEL
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        bl put_num
ns_log:
        add r0, r11, #U_BUF
        bl log_add
        movs r0, #0             @ No best move yet
        strb r0, [r11, #U_EBEST]
        pop {r4, pc}

@ note_hash: log how big the hash table is (called once it is there),
@ unless it is the same size as last time
note_hash:
        push {r4, lr}
        ldr r4, [r11, #U_TTMASK]
        adds r0, r4, #1
        ldr r1, [r11, #U_TTLOG]
        cmp r0, r1
        beq nh_done
        str r0, [r11, #U_TTLOG]
        add r0, r11, #U_BUF
        cmp r4, #0
        bne nh_size
        ldr r1, =STR_NOHASH     @ Low memory: no hash table
        bl put_str
        b nh_log
nh_size:
        ldr r1, =STR_HASH       @ Hash table: 4096 entries
        bl put_str
        adds r1, r4, #1
        bl put_num
        ldr r1, =STR_ENTRIES
        bl put_str
nh_log:
        add r0, r11, #U_BUF
        bl log_add
nh_done:
        pop {r4, pc}

@ note_depth: r0 = letter (d or h): a pass of depth U_DEPTH starts.
@ Status line: d7, then the best move and score so far.
note_depth:
        push {r4, lr}
        add r1, r11, #U_ESTAT
        strb r0, [r1], #1
        mov r0, r1
        ldr r1, [r11, #U_DEPTH]
        bl put_num
        ldrb r1, [r11, #U_EBEST]
        cmp r1, #0
        beq nd_show
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_EBEST
        bl put_cstr
nd_show:
        movs r0, #5
        str r0, [r11, #U_MSG]
        bl show_estat
        pop {r4, pc}

@ note_pass: r0 = best move, r1 = its score, r2 = letter: a pass of
@ depth U_DEPTH is finished. The move and score become U_EBEST, and the
@ log gets  d6 Ng1-f3 +0.3 45k 1.25s
@ The board must be the position searched (to describe the move).
note_pass:
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r0, r11, #U_EBEST
        movs r1, #0
        strb r1, [r0]
        cmp r4, #0
        beq np_log
        mov r0, r4              @ Ng1-f3 +0.3
        bl move_entry
        mov r1, r0
        add r0, r11, #U_EBEST
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        mov r1, r5
        bl put_score
np_log:
        add r0, r11, #U_BUF     @ d6
        strb r6, [r0], #1
        ldr r1, [r11, #U_DEPTH]
        bl put_num
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_EBEST
        bl put_cstr
        movs r1, #32
        strb r1, [r0], #1
        ldr r1, [r11, #NODES]   @ 45k
        movw r2, #1000
        udiv r1, r1, r2
        bl put_num
        movs r1, #107
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        bl put_time
        add r0, r11, #U_BUF
        bl log_add
        pop {r4-r6, pc}

@ note_end: r0 = the move to be played, or 0 after suggestions: log it,
@ the time taken, and why the search stopped early if it did
note_end:
        push {r4, lr}
        mov r4, r0
        add r0, r11, #U_BUF
        ldr r1, =STR_NDONE      @ Done 2.40s
        cmp r4, #0
        beq ne_time
        ldr r1, =STR_NPLAYS     @ Plays Ng1-f3 2.40s
        bl put_str
        push {r0}
        mov r0, r4
        bl move_entry
        mov r1, r0
        pop {r0}
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        b ne_t2
ne_time:
        bl put_str
ne_t2:
        bl put_time
        ldr r2, [r11, #ABORT]
        cmp r2, #0
        beq ne_log
        ldr r1, =STR_NTIME      @  time up
        cmp r2, #1
        it ne
        ldrne r1, =STR_NEXIT    @  EXIT
        bl put_str
ne_log:
        add r0, r11, #U_BUF
        bl log_add
        pop {r4, pc}
        .ltorg

@ put_time: write the time since U_T0 in seconds, like 2.40s
put_time:
        push {r4, r5, lr}
        mov r4, r0
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r5, r0, r1
        mov r0, r4
        movw r2, #1000
        udiv r1, r5, r2
        mls r5, r1, r2, r5      @ r5 = milliseconds left over
        bl put_num
        movs r1, #46            @ .
        strb r1, [r0], #1
        movs r2, #10            @ Hundredths, two digits
        udiv r5, r5, r2
        udiv r1, r5, r2
        mls r3, r1, r2, r5
        adds r1, #48
        strb r1, [r0], #1
        adds r3, #48
        strb r3, [r0], #1
        movs r1, #115           @ s
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  log_add: r0 = address of a text: add it to the engine log (cut to 31
@  characters). If the log is shown, it is redrawn with the new line
@  (or keeps showing the same lines when scrolled back).
@ ----------------------------------------------------------------------------
log_add:
        push {r4, lr}
        ldr r4, [r11, #U_ELW]
        movs r2, #ELN           @ Line ELW mod ELN
        udiv r1, r4, r2
        mls r1, r1, r2, r4
        add r2, r11, #ELOG
        add r1, r2, r1, lsl #5  @ (ELSZ = 32)
        movs r3, #ELSZ - 1
la_copy:
        ldrb r2, [r0], #1
        cmp r2, #0
        beq la_end
        strb r2, [r1], #1
        subs r3, #1
        bne la_copy
la_end:
        movs r2, #0
        strb r2, [r1]
        adds r4, #1
        str r4, [r11, #U_ELW]
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        beq la_done
        ldr r0, [r11, #U_ELV]   @ Scrolled back: stay on the same lines
        cmp r0, #0
        it ne
        addne r0, #1
        str r0, [r11, #U_ELV]
        bl show_log
la_done:
        pop {r4, pc}

@ log_keys: r0 = key: if the log is shown, the arrows scroll it
log_keys:
        ldr r1, [r11, #U_ELVIEW]
        cmp r1, #0
        it eq
        bxeq lr
        ldr r1, [r11, #U_ELV]
        cmp r0, #K_UP
        bne lk_down
        adds r1, #1             @ Up: older lines (show_log stops at
        b lk_set                @ the oldest)
lk_down:
        cmp r0, #K_DOWN
        it ne
        bxne lr
        subs r1, #1             @ Down: newer, down to the last ones
        it lt
        movlt r1, #0
lk_set:
        str r1, [r11, #U_ELV]
@ (falls through to show_log)

@ ----------------------------------------------------------------------------
@  show_log: show the engine log instead of the board, and send it
@  Title and keys on top, then the lines, the newest at the bottom, or
@  older ones when scrolled back by U_ELV lines.
@    r4 first line shown    r5 end (one after the last)    r6 y
@ ----------------------------------------------------------------------------
        .equ LOGV, 12           @ Lines on the screen
show_log:
        push {r4-r6, lr}
        movs r0, #1
        str r0, [r11, #U_ELVIEW]
        bl clear_screen
        movs r0, #4
        movs r1, #2
        ldr r2, =STR_LOGT
        movs r3, #0
        bl text_at
        movs r0, #164
        movs r1, #2
        ldr r2, =STR_LOGK
        movs r3, #0
        bl text_at
        movs r0, #0             @ A line under them
        movs r1, #19
        movw r2, #400
        movs r3, #1
        movs r12, #1
        bl rect_c
        ldr r5, [r11, #U_ELW]   @ r0 = lines kept: at most ELN
        movs r0, #ELN
        cmp r5, r0
        it lo
        movlo r0, r5
        subs r1, r0, #LOGV      @ Scrolled back at most to the oldest
        it lt
        movlt r1, #0
        ldr r2, [r11, #U_ELV]
        cmp r2, r1
        it gt
        movgt r2, r1
        str r2, [r11, #U_ELV]
        sub r4, r5, r0          @ r4 = oldest line kept
        subs r5, r5, r2         @ r5 = end of the lines shown
        sub r1, r5, #LOGV
        cmp r1, r4
        it gt
        movgt r4, r1            @ r4 = first line shown
        movs r6, #24
sl2_loop:
        cmp r4, r5
        bhs sl2_done
        movs r2, #ELN
        udiv r1, r4, r2
        mls r1, r1, r2, r4
        add r2, r11, #ELOG
        add r2, r2, r1, lsl #5
        movs r0, #4
        mov r1, r6
        movs r3, #0
        bl draw_text
        adds r6, #17
        adds r4, #1
        b sl2_loop
sl2_done:
        bl refresh
        pop {r4-r6, pc}

@ show_estat: draw the status line (U_ESTAT) and send it, unless the log
@ is shown
show_estat:
        ldr r0, [r11, #U_ELVIEW]
        cmp r0, #0
        it ne
        bxne lr
        push {r4, lr}
        movs r0, #PX0
        movs r1, #72
        movs r2, #400 - PX0
        movs r3, #17
        movs r12, #0
        bl rect_c
        movs r0, #PX
        movs r1, #72
        add r2, r11, #U_ESTAT
        movs r3, #0
        bl draw_text
        movs r0, #72
        movs r1, #89
        bl send_lines
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  redraw_in_search: board and panel, from inside the search (F5 back
@  from the log). The board then holds some position deep in the search,
@  not the one to show: prep kept a copy of that one (and of its
@  position state) in the scratch area. Swap it in, draw, swap back.
@ ----------------------------------------------------------------------------
redraw_in_search:
        push {r4, lr}
        sub sp, sp, #136 + STATEW
        mov r0, sp              @ Keep the search's position
        mov r1, r11
        movs r2, #136
        bl copy_words
        add r0, sp, #136
        add r1, r11, #HASH1
        movs r2, #STATEW
        bl copy_words
        ldr r4, [r11, #U_SCR]   @ Put the one at the root
        add r4, r4, #SC_BOARD
        mov r0, r11
        mov r1, r4
        movs r2, #136
        bl copy_words
        add r0, r11, #HASH1
        add r1, r4, #136
        movs r2, #STATEW
        bl copy_words
        bl draw_all
        mov r0, r11             @ And the search's back
        mov r1, sp
        movs r2, #136
        bl copy_words
        add r0, r11, #HASH1
        add r1, sp, #136
        movs r2, #STATEW
        bl copy_words
        add sp, sp, #136 + STATEW
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  add_hint: r0 = move, r1 = score: insert into the list of the three
@  best suggestions, kept sorted best first. With three already listed,
@  the last one falls off. Insertion sort: start at the last slot and
@  move worse entries down until the right place is found.
@    r4 slot    r5 entry being moved
@ ----------------------------------------------------------------------------
add_hint:                       @ r0 = move, r1 = score
        push {r4-r6, lr}
        ldr r4, [r11, #U_HINTN]
        cmp r4, #3
        it lt
        addlt r4, #1            @ One more entry, up to three
        str r4, [r11, #U_HINTN]
        subs r4, #1             @ r4 = slot, moving up while better
ah_loop:
        cmp r4, #0
        beq ah_put              @ Top of the list
        add r2, r11, #U_HINTS
        subs r3, r4, #1
        ldr r5, [r2, r3, lsl #2] @ Score of the entry above
        cmp r1, r5
        ble ah_put              @ Not better: our place is here
        str r5, [r2, r4, lsl #2] @ Better: move that entry down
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
@  Zero-terminated texts (.asciz). Labels are offsets: add U_BASE, or
@  use text_at / put_str, which do it.
@ Title screen
STR_CHESS:      .asciz "Chess"
STR_BY:         .asciz "by Gery Vessere & Claude Code"
STR_VERSION:    .asciz "$VERSION$"   @ Set by the build: tag and commit
STR_PLAYAS:     .asciz "Play as"
STR_1W:         .asciz "1 White"
STR_2B:         .asciz "2 Black"
STR_3P:         .asciz "3 Two players"
STR_LEVEL:      .asciz "Level"
STR_PLUSMINUS:  .asciz "+ / -"
STR_START:      .asciz "ENTER  start"
STR_QUIT:       .asciz "EXIT  quit"
STR_HISTORY:    .asciz "F2  past games"
STR_4PLAYER:    .asciz "4 Player: "
STR_4WHITE:     .asciz "4 White: "
STR_5BLACK:     .asciz "5 Black: "
@ Panel: the players
STR_WHITEC:     .asciz "W: "
STR_BLACKC:     .asciz "B: "
@ Status line: messages
STR_THINK:      .asciz "Thinking..."
STR_EXIT:       .asciz "EXIT again: leave"
STR_ILLEGAL:    .asciz "Not a legal move"
STR_LOOKING:    .asciz "Searching..."
@ Status line: game status
STR_WIN:        .asciz "Mate, you win!"
STR_LOSE:       .asciz "Checkmate, I win"
STR_WWINS:      .asciz "Mate, White wins!"
STR_BWINS:      .asciz "Mate, Black wins!"
STR_DRAW:       .asciz "Stalemate, draw"
STR_TOOLONG:    .asciz "Draw: too long"
STR_REPET:      .asciz "Draw: repetition"
STR_FIFTY:      .asciz "Draw: fifty moves"
STR_CHECK:      .asciz "Check!"
STR_CHECKYOU:   .asciz "Check! Your move"
STR_CHECKW:     .asciz "White in check"
STR_CHECKB:     .asciz "Black in check"
STR_YOURMOVE:   .asciz "Your move"
STR_WMOVE:      .asciz "White to move"
STR_BMOVE:      .asciz "Black to move"
STR_EMPTY:      .asciz ""
@ Panel: suggestions and keys
STR_HINTS:      .asciz "Suggestions"
STR_KEYS1:      .asciz "F1 hint  F2 undo"
STR_KEYS2:      .asciz "F3 redo  F4 flip"
STR_KEYS3:      .asciz "F5 log EXIT menu"
STR_HLEVEL:     .asciz "7 9 hint level "
@ Engine log
STR_LOGT:       .asciz "Engine log"
STR_LOGK:       .asciz "F5 back, up/down scroll"
STR_NSTART:     .asciz "-- "
STR_NHINTS:     .asciz "Hints, level "
STR_NWHITE:     .asciz "White"
STR_NBLACK:     .asciz "Black"
STR_NMOVE:      .asciz " move "
STR_NLEVEL:     .asciz ", level "
STR_NOHASH:     .asciz "Low memory: no hash table"
STR_HASH:       .asciz "Hash table: "
STR_ENTRIES:    .asciz " entries"
STR_NPLAYS:     .asciz "Plays "
STR_NDONE:      .asciz "Done "
STR_NTIME:      .asciz " time up"
STR_NEXIT:      .asciz " EXIT"
@ Move notation
STR_OO:         .asciz "O-O"
STR_OOO:        .asciz "O-O-O"
@ Start position, in the format parse reads (see engine.s)
STR_STARTPOS:   .asciz "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNRwKQkq-"
@ Piece letters by type: none (space) for pawns, N B R Q K
PLETTERS:       .byte 32, 80, 78, 66, 82, 81, 75, 32
@ The decorative rank on the title screen: R N B Q K B N R (white)
TRANK:          .byte 4, 2, 3, 5, 6, 3, 2, 4
        .align 2
