@ ============================================================================
@  Drawing the play area, line by line
@ ============================================================================
@  The screen is 400 x 240, 1 bit per pixel, black = clear bit. Line y of
@  DMCP's buffer starts at U_LCD + 52 * y: 50 bytes of pixels stored right
@  to left (pixel x is bit 399 - x of the line, read as a little-endian
@  400-bit number), then DMCP's 2-byte header for the next line.
@
@  A line is built in LINEBUF, 15 words read as one 480-bit number where
@  pixel x is bit 431 - x (the screen's numbering plus 32, so that tiles
@  sticking out on the left have room). A 16-pixel row of a tile or a
@  sprite, bit 15 = leftmost, is placed at x by shifting it left by
@  416 - x: it lands in one or two words. Ink bits are 1 while building;
@  the line is inverted as it is copied to the screen (words 1 to 12
@  and half of word 13 = the screen's 50 bytes).

@ ----------------------------------------------------------------------------
@  render_frame: draw the play area, and send the lines that changed
@  1. Where things are: the physics runs in steps of 1/60 s, and a frame
@     usually falls between two steps. U_ACC says how far (0..50), so
@     everything is drawn that fraction of the way from where it was at
@     the start of the step (snapshot) to where it is now. Motion stays
@     smooth whatever the frame rate.
@  2. Nothing changed (same sprite list, camera, tiles, score line):
@     nothing is drawn or sent at all.
@  3. Otherwise each line is built off-screen in LINEBUF and compared
@     with the screen buffer, which always holds what the LCD shows.
@     Only the lines that differ are copied and sent (LCD_write_line).
@     With U_FULL set (a new screen), everything is copied and the
@     whole screen is sent at once.
@    r4 x of the next tile    r5 row cache or sprite entry
@    r6 count    r7 tile picture row address    r8 world y
@    r10 screen y    lr scratch
@ ----------------------------------------------------------------------------
render_frame:
        push {r4-r8, r10, r11, lr}
        ldr r0, [r11, #U_ACC]   @ Fraction of a step: acc * 256 / 50
        lsl r0, r0, #8
        movs r1, #50
        udiv r0, r0, r1
        cmp r0, #255
        it gt
        movgt r0, #255
        str r0, [r11, #U_ALPHA]
        ldr r1, [r11, #U_PCAMX] @ Camera as drawn
        ldr r2, [r11, #U_CAMX]
        sub r2, r2, r1
        mul r2, r2, r0
        add r1, r1, r2, asr #8
        str r1, [r11, #U_DCAM]
        bl build_dlist
        ldr r0, [r11, #U_FULL]  @ Anything to do?
        ldr r1, [r11, #U_HUD]
        orr r0, r0, r1
        ldr r1, [r11, #U_MAPCHG]
        orrs r0, r0, r1
        bne rf_draw
        bl same_frame
        cmp r0, #0
        bne frame_done          @ Same picture as on the screen
rf_draw:
        bl save_frame
        movs r0, #0
        str r0, [r11, #U_MAPCHG]
        ldr r0, [r11, #U_HUD]
        cmp r0, #0
        beq rf_lines
        bl draw_hud
        movs r0, #0
        str r0, [r11, #U_HUD]
        ldr r0, [r11, #U_FULL]
        cmp r0, #0
        bne rf_lines
        movs r0, #0             @ Send the score line
        movs r1, #15
        bl send_lines
rf_lines:
        movs r10, #16
rf_line:
        sub r8, r10, #16        @ r8 = world y
        ands r0, r8, #15
        bne rf_clear
        lsr r0, r8, #4          @ A new row of tiles
        bl build_row
rf_clear:
        movs r0, #0
        movs r1, #0
        movs r2, #0
        movs r3, #0
        stm r11, {r0-r3}        @ LINEBUF = 0: 15 words
        add r12, r11, #16
        stm r12, {r0-r3}
        add r12, r11, #32
        stm r12, {r0-r3}
        add r12, r11, #48
        stm r12, {r0-r2}
@ Tiles
        ldr r7, =TILEGFX        @ r7 = row (y mod 16) of tile 0
        ldr r0, [r11, #U_BASE]
        add r7, r0
        and r0, r8, #15
        add r7, r7, r0, lsl #1
        ldr r4, [r11, #U_DCAM]  @ r4 = x of the first tile: 0 to -15
        and r4, r4, #15
        neg r4, r4
        add r5, r11, #ROWC
        movs r6, #26
rf_tile:
        ldrb r0, [r5], #1
        cmp r0, #0
        beq rf_tnext
        lsl r0, r0, #5
        ldrh r0, [r7, r0]       @ The tile's row of pixels
        rsb r1, r4, #416        @ Shift = 416 - x
        lsr r2, r1, #5          @ Word,
        and r1, r1, #31         @ bit in the word
        add r2, r11, r2, lsl #2
        ldr r3, [r2]
        lsl r12, r0, r1
        orr r3, r3, r12
        str r3, [r2]
        rsb r1, r1, #32         @ What spills into the next word
        lsr r12, r0, r1         @ (a shift by 32 gives 0)
        ldr r3, [r2, #4]
        orr r3, r3, r12
        str r3, [r2, #4]
rf_tnext:
        adds r4, #16
        subs r6, #1
        bne rf_tile
@ Sprites: mask clears, ink sets
        add r5, r11, #DLIST
        ldr r6, [r11, #U_NDL]
rf_spr:
        cmp r6, #0
        beq rf_copy
        ldr r0, [r5, #4]        @ Row of the sprite on this line?
        sub r0, r8, r0
        ldr r1, [r5, #8]
        cmp r0, r1
        bhs rf_snext            @ (unsigned: above it is huge)
        ldr r3, [r5, #20]
        lsrs r2, r3, #16        @ Hidden part
        beq rf_sclip
        cmp r8, r2
        bge rf_snext
rf_sclip:
        tst r3, #2              @ Upside down
        itt ne
        subne r0, r1, r0
        subne r0, #1
        ldr r1, [r5, #12]
        add r1, r1, r0, lsl #1
        ldrh r7, [r1]           @ r7 = ink
        ldr r1, [r5, #16]
        add r1, r1, r0, lsl #1
        ldrh r4, [r1]           @ r4 = mask
        tst r3, #1              @ Mirrored: reverse the 16 bits
        beq rf_sput
        rbit r7, r7
        lsr r7, r7, #16
        rbit r4, r4
        lsr r4, r4, #16
rf_sput:
        ldr r0, [r5]
        rsb r0, r0, #416
        lsr r1, r0, #5
        and r0, r0, #31
        add r1, r11, r1, lsl #2
        ldr r2, [r1]
        lsl r3, r4, r0
        bic r2, r2, r3
        lsl r3, r7, r0
        orr r2, r2, r3
        str r2, [r1]
        rsb r0, r0, #32
        ldr r2, [r1, #4]
        lsr r3, r4, r0
        bic r2, r2, r3
        lsr r3, r7, r0
        orr r2, r2, r3
        str r2, [r1, #4]
rf_snext:
        adds r5, #DLSIZE
        subs r6, #1
        b rf_spr
@ Compare with the screen and copy, inverted (ink 1 -> black 0). Pixels
@ are bytes 4 to 53 of LINEBUF, bytes 0 to 49 of the screen line: 25
@ halfwords. (The screen buffer may start at an odd address: the
@ processor handles halfword accesses there.)
rf_copy:
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r10, r1, r0
        add r1, r11, #4
        movs r2, #25
        movs r4, #0             @ r4 = 1 if the line changed
rf_cmp:
        ldrh r3, [r1], #2
        mvn r3, r3
        uxth r3, r3
        ldrh r12, [r0]
        cmp r3, r12
        itt ne
        strhne r3, [r0]
        movne r4, #1
        adds r0, #2
        subs r2, #1
        bne rf_cmp
        cmp r4, #0
        beq rf_nline
        ldr r0, [r11, #U_FULL]  @ (a full frame is sent at the end)
        cmp r0, #0
        bne rf_nline
        mov r0, r10
        bl write_line
rf_nline:
        add r10, r10, #1
        cmp r10, #240
        blt rf_line
        ldr r0, [r11, #U_FRAMES]
        adds r0, #1
        str r0, [r11, #U_FRAMES]
        ldr r0, [r11, #U_FULL]
        cmp r0, #0
        beq frame_done
        movs r0, #0
        str r0, [r11, #U_FULL]
        bl refresh
frame_done:
        pop {r4-r8, r10, r11, pc}

@ same_frame: -> r0 = 1 if the sprite list and camera are those of the
@ frame on the screen
same_frame:
        ldr r0, [r11, #U_DCAM]
        ldr r1, [r11, #SDL_CAM]
        cmp r0, r1
        bne sf_no
        ldr r2, [r11, #U_NDL]
        ldr r1, [r11, #SDL_N]
        cmp r1, r2
        bne sf_no
        movs r3, #DLSIZE
        mul r2, r2, r3
        add r0, r11, #DLIST
        add r1, r11, #SDL
sf_loop:
        cmp r2, #0
        beq sf_yes
        subs r2, #4
        ldr r3, [r0, r2]
        ldr r12, [r1, r2]
        cmp r3, r12
        beq sf_loop
sf_no:
        movs r0, #0
        bx lr
sf_yes:
        movs r0, #1
        bx lr

@ save_frame: keep the sprite list and camera of the frame being drawn
save_frame:
        ldr r0, [r11, #U_DCAM]
        str r0, [r11, #SDL_CAM]
        ldr r2, [r11, #U_NDL]
        str r2, [r11, #SDL_N]
        movs r3, #DLSIZE
        mul r2, r2, r3
        add r0, r11, #DLIST
        add r1, r11, #SDL
svf_loop:
        cmp r2, #0
        it eq
        bxeq lr
        subs r2, #4
        ldr r3, [r0, r2]
        str r3, [r1, r2]
        b svf_loop

@ write_line: r0 = screen line: send that line to the LCD. DMCP's
@ LCD_write_line takes the line's 2-byte header, just before its
@ pixels: byte 0 = 1 (write), byte 1 = line number from the bottom
@ (240 - y). Byte 0 goes back to 0 afterwards, as DB48x does.
write_line:
        push {r4, lr}
        ldr r1, [r11, #U_LCD]
        movs r2, #52
        mla r4, r0, r2, r1
        subs r4, #2
        movs r1, #1
        strb r1, [r4]
        rsb r1, r0, #240
        strb r1, [r4, #1]
        ldr r1, [r11, #U_SENT]
        adds r1, #1
        str r1, [r11, #U_SENT]
        mov r0, r4
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_WRITE_LINE
        blx r3
        movs r1, #0
        strb r1, [r4]
        pop {r4, pc}

@ send_lines: r0 = first line, r1 = last line: send them
send_lines:
        push {r4, r5, r6, lr}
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
        pop {r4, r5, r6, pc}
        .ltorg

@ build_row: r0 = row: the tiles of that row across the screen in ROWC
@ (the bumped block is left out: it is drawn as a sprite)
@    r4 row    r5 column    r6 count    r7 cache
build_row:
        push {r4-r8, lr}
        mov r4, r0
        ldr r5, [r11, #U_DCAM]
        asr r5, r5, #4
        movs r6, #26
        add r7, r11, #ROWC
br_loop:
        mov r0, r5
        mov r1, r4
        bl tile_at
        ldr r1, [r11, #U_BUMPC]
        cmp r1, r5
        bne br_put
        ldr r1, [r11, #U_BUMPR]
        cmp r1, r4
        it eq
        moveq r0, #0
br_put:
        strb r0, [r7], #1
        adds r5, #1
        subs r6, #1
        bne br_loop
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  draw_hud: the score line, screen lines 0 to 15
@  SCORE 000000   $*00   BOLT*3   WORLD 1-1   TIME 400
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
        add r0, r11, #U_BUF     @ SCORE 000000
        ldr r1, =STR_SCORE
        bl put_str
        ldr r1, [r11, #U_SCORE]
        movs r2, #6
        bl put_numz
        movs r0, #4
        bl hud_buf
        add r0, r11, #U_BUF     @ $*00
        ldr r1, =STR_COINS
        bl put_str
        ldr r1, [r11, #U_COINS]
        movs r2, #2
        bl put_numz
        movs r0, #120
        bl hud_buf
        add r0, r11, #U_BUF     @ BOLT*3
        ldr r1, =STR_LIVES
        bl put_str
        ldr r1, [r11, #U_LIVES]
        movs r2, #1
        bl put_numz
        movs r0, #172
        bl hud_buf
        add r0, r11, #U_BUF     @ WORLD 1-1
        bl put_world
        movs r0, #240
        bl hud_buf
        add r0, r11, #U_BUF     @ TIME 400
        ldr r1, =STR_TIME
        bl put_str
        ldr r1, [r11, #U_TIME]
        movs r2, #3
        bl put_numz
        movs r0, #328
        bl hud_buf
        pop {r4, pc}

@ hud_buf: r0 = x: draw U_BUF on the score line
hud_buf:
        movs r1, #4
        add r2, r11, #U_BUF
        movs r3, #1
        b draw_text

@ put_world: r0 = where to write: WORLD 1-1 for the current level
put_world:
        push {r4, lr}
        ldr r1, =STR_WORLD
        bl put_str
        ldr r1, [r11, #U_LEVEL] @ The name: 3 characters in LEVELNAMES
        add r1, r1, r1, lsl #1
        ldr r2, =LEVELNAMES
        add r1, r2
        ldr r2, [r11, #U_BASE]
        add r1, r2
        movs r3, #3
pw_copy:
        ldrb r2, [r1], #1
        strb r2, [r0], #1
        subs r3, #1
        bne pw_copy
        strb r3, [r0]
        pop {r4, pc}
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

@ ----------------------------------------------------------------------------
@  draw_sprite: r0 = x, r1 = y, r2 = sprite number, r3 = size (screens)
@  Mask pixels white, ink pixels black, each size x size.
@    r4 x    r5 y    r6 ink    r7 mask    r8 rows left    r10 size
@ ----------------------------------------------------------------------------
draw_sprite:
        push {r4-r8, r10, r11, lr}
        mov r4, r0
        mov r5, r1
        mov r10, r3
        ldr r0, =SPRTAB
        ldr r1, [r11, #U_BASE]
        add r0, r1
        add r0, r0, r2, lsl #3
        ldr r6, [r0]
        add r6, r1
        ldr r8, [r0, #4]
        add r7, r6, r8, lsl #1
ds_row:
        ldrh r0, [r7], #2       @ Mask in the top half, ink in the bottom
        ldrh r1, [r6], #2
        orr r0, r1, r0, lsl #16
        str r0, [sp, #-8]!
        movs r0, #0             @ Column
        str r0, [sp, #4]
ds_col:
        ldr r0, [sp, #4]
        cmp r0, #16
        bge ds_nrow
        ldr r1, [sp]
        rsb r2, r0, #31         @ Mask bit for this column
        lsr r2, r1, r2
        tst r2, #1
        beq ds_next
        rsb r2, r0, #15         @ Ink bit
        lsr r2, r1, r2
        and r2, r2, #1
        str r2, [r11, #U_MODE]
        mul r0, r0, r10
        add r0, r0, r4
        mov r1, r5
        mov r2, r10
        mov r3, r10
        bl fill_rect
ds_next:
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        b ds_col
ds_nrow:
        add sp, sp, #8
        add r5, r5, r10
        subs r8, #1
        bne ds_row
        pop {r4-r8, r10, r11, pc}
        .ltorg

@ ============================================================================
@  Keys, time and power
@ ============================================================================

@ poll_keys: take the key presses waiting (EXIT, R/S, 0, jump) and read
@ which keys are held now (U_HELD: 1 left, 2 right, 4 jump).
@ DMCP repeats a key that is held, and the held-key scan can miss a key
@ now and then. So a jump counts (U_JPRESS) only when a jump key is seen,
@ in the buffer or held, after none was seen for 60 ms: holding the key
@ never jumps again, and a quick tap between two scans is not lost.
@    r4 key    r5 1 if a jump key press was in the buffer
poll_keys:
        push {r4, r5, r6, lr}
        movs r5, #0
pk_loop:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pk_held
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        mov r4, r0
        cmp r4, #K_EXIT
        itt eq
        moveq r1, #1
        streq r1, [r11, #U_EVT]
        cmp r4, #K_RS
        itt eq
        moveq r1, #2
        streq r1, [r11, #U_EVT]
        cmp r4, #K_0            @ 0: sound on or off
        it eq
        bleq toggle_sound
        mov r0, r4
        bl key_bits
        tst r0, #4
        it ne
        movne r5, #1
        b pk_loop
pk_held:
        movs r0, #0
        str r0, [r11, #U_K1]
        str r0, [r11, #U_K2]
        add r0, r11, #U_K1
        add r1, r0, #4
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #READ_KEY
        blx r3
        ldr r0, [r11, #U_K1]
        bl key_bits
        mov r4, r0
        ldr r0, [r11, #U_K2]
        bl key_bits
        orr r0, r0, r4
        str r0, [r11, #U_HELD]
        tst r0, #4              @ A jump key seen now?
        it ne
        movne r5, #1
        cmp r5, #0
        beq pk_done
        bl now_ms
        ldr r1, [r11, #U_JLAST]
        str r0, [r11, #U_JLAST]
        subs r0, r0, r1         @ After 60 ms with none: a new press
        cmp r0, #60
        itt gt
        movgt r1, #1
        strgt r1, [r11, #U_JPRESS]
pk_done:
        pop {r4, r5, r6, pc}

@ key_bits: r0 = key code -> r0 = 1 left, 2 right, 4 jump, 0 other
key_bits:
        cmp r0, #K_4
        it ne
        cmpne r0, #K_1
        beq kb_left
        cmp r0, #K_6
        it ne
        cmpne r0, #K_3
        beq kb_right
        cmp r0, #K_8
        it ne
        cmpne r0, #K_7
        beq kb_jump
        cmp r0, #K_9
        it ne
        cmpne r0, #K_ENTER
        beq kb_jump
        cmp r0, #K_ADD
        it ne
        cmpne r0, #K_UP
        beq kb_jump
        cmp r0, #K_MUL
        beq kb_jump
        movs r0, #0
        bx lr
kb_left:
        movs r0, #1
        bx lr
kb_right:
        movs r0, #2
        bx lr
kb_jump:
        movs r0, #4
        bx lr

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
