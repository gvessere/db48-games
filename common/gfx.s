@ ============================================================================
@  common/gfx.s: drawing in the back buffer, text, the parameter panel
@ ============================================================================
@  A frame is drawn in the back buffer (U_FB): 240 lines of 52 bytes, ink
@  bits 1, pixel x at bit 399 - x of its line (read as one little-endian
@  number, like the LCD's own buffer, but aligned). present compares it
@  with the LCD's buffer and sends only the lines that changed.
@  Patterns are 32-bit words repeated along a line: 0 white, -1 black.

@ fb_clear: the back buffer all white
fb_clear:
        push {r4, lr}
        ldr r12, [r11, #U_FB]
        movw r4, #FBSIZE / 16
        movs r0, #0
        movs r1, #0
        movs r2, #0
        movs r3, #0
fc_loop:
        stm r12!, {r0-r3}
        subs r4, #1
        bne fc_loop
        pop {r4, pc}

@ present: show the back buffer: send the lines that changed
@    r4 back line    r5 LCD line    r6 y    r7 1 if it changed
present:
        push {r4-r8, lr}
        ldr r4, [r11, #U_FB]
        ldr r5, [r11, #U_LCD]
        movs r6, #0
pr_line:
        movs r7, #0
        movs r2, #0
pr_word:
        ldr r0, [r4, r2]
        mvn r0, r0
        ldr r1, [r5, r2]        @ (not aligned: allowed for ldr)
        cmp r0, r1
        itt ne
        strne r0, [r5, r2]
        movne r7, #1
        adds r2, #4
        cmp r2, #48
        blt pr_word
        ldrh r0, [r4, r2]
        mvn r0, r0
        uxth r0, r0
        ldrh r1, [r5, r2]
        cmp r0, r1
        itt ne
        strhne r0, [r5, r2]
        movne r7, #1
        cmp r7, #0
        beq pr_next
        sub r8, r5, #2          @ DMCP's 2-byte header: 1 = write, then
        movs r1, #1             @ the line's number from the bottom
        strb r1, [r8]
        rsb r1, r6, #240
        strb r1, [r8, #1]
        mov r0, r8
        movw r3, #LCD_WRITE_LINE
        bl dmcp
        movs r1, #0
        strb r1, [r8]
        ldr r0, [r11, #U_SENT]
        adds r0, #1
        str r0, [r11, #U_SENT]
pr_next:
        adds r4, #52
        adds r5, #52
        adds r6, #1
        cmp r6, #240
        blt pr_line
        ldr r0, [r11, #U_FRAMES]
        adds r0, #1
        str r0, [r11, #U_FRAMES]
frame_done:
        pop {r4-r8, pc}

@ span: r0 = first x, r1 = last x + 1, r2 = y, r3 = pattern: a horizontal
@ line, opaque, clipped to the screen
span:
        cmp r2, #240
        it hs
        bxhs lr
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #400
        it gt
        movgt r1, #400
        cmp r0, r1
        it ge
        bxge lr
        push {r4-r7, lr}
        ldr r4, [r11, #U_FB]
        movs r5, #52
        mla r4, r2, r5, r4
        rsb r1, r1, #400        @ Lowest bit
        movw r5, #399
        sub r0, r5, r0          @ Highest bit
        lsr r2, r1, #5          @ Their words
        lsr r5, r0, #5
        and r1, r1, #31
        and r0, r0, #31
        mvn r12, #0
        lsl r1, r12, r1         @ and masks
        rsb r0, r0, #31
        lsr r0, r12, r0
        add r2, r4, r2, lsl #2
        add r5, r4, r5, lsl #2
        cmp r2, r5
        beq sp_one
        ldr r12, [r2]
        bic r12, r12, r1
        and r7, r3, r1
        orr r12, r12, r7
        str r12, [r2], #4
        b sp_test
sp_mid:
        str r3, [r2], #4
sp_test:
        cmp r2, r5
        bne sp_mid
        mvn r1, #0
sp_one:
        and r1, r1, r0
        ldr r12, [r2]
        bic r12, r12, r1
        and r7, r3, r1
        orr r12, r12, r7
        str r12, [r2]
        pop {r4-r7, pc}

@ rect: r0 = x, r1 = y, r2 = width, r3 = height, r12 = pattern
rect:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        add r6, r0, r2
        add r7, r1, r3
        mov r8, r12
re_loop:
        cmp r5, r7
        bge re_done
        mov r0, r4
        mov r1, r6
        mov r2, r5
        mov r3, r8
        bl span
        adds r5, #1
        b re_loop
re_done:
        pop {r4-r8, pc}

@ box: r0 = x, r1 = y, r2 = width, r3 = height: white with a black edge
box:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        mvn r12, #0
        bl rect
        adds r0, r4, #1
        adds r1, r5, #1
        subs r2, r6, #2
        subs r3, r7, #2
        movs r12, #0
        bl rect
        pop {r4-r8, pc}

@ disc: r0 = centre x, r1 = centre y, r2 = radius, r3 = pattern
@    r4 x    r5 y    r6 radius    r7 pattern    r8 dy
disc:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        neg r8, r2
di_row:
        mul r0, r6, r6          @ Half width = sqrt(r^2 - dy^2 + r / 2)
        mls r0, r8, r8, r0
        add r0, r0, r6, lsr #1
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vsqrt.f32 s0, s0
        vcvt.s32.f32 s0, s0
        vmov r1, s0
        sub r0, r4, r1
        add r1, r1, r4
        adds r1, #1
        add r2, r5, r8
        mov r3, r7
        bl span
        add r8, r8, #1
        cmp r8, r6
        ble di_row
        pop {r4-r8, pc}

@ shade: r0 = grey 0 (white) to 16 (black), r1 = y -> r0 = the pattern of
@ that line (4 x 4 ordered dither; uses r1, r2)
shade:
        ldr r2, =SHADES
        add r2, r2, r0, lsl #2
        ldr r0, [r11, #U_BASE]
        add r2, r0
        and r1, r1, #3
        ldrb r0, [r2, r1]
        orr r0, r0, r0, lsl #8
        orr r0, r0, r0, lsl #16
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_text: r0 = x, r1 = y, r2 = address of a text, r3 = flags: bits 0-3
@  the size (1 = 9 x 15 pixels a character, 2 = 18 x 30), bit 4 white ink
@  -> r0 = x after it. Only the ink is drawn.
@  text_at: the same with r2 = a label. text_buf: with U_BUF.
@    r4 x    r5 y    r6 text    r7 flags
@ ----------------------------------------------------------------------------
text_buf:
        add r2, r11, #U_BUF
        b draw_text
text_at:
        ldr r12, [r11, #U_BASE]
        add r2, r12
draw_text:
        push {r4-r8, lr}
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
        add r0, r0, r0, lsl #3
        add r4, r4, r0
        b dt_loop
dt_done:
        mov r0, r4
        pop {r4-r8, pc}

@ text_mid: r1 = y, r2 = label, r3 = flags: a text centred on the screen
@ buf_mid: the same with U_BUF
text_mid:
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b tm_go
buf_mid:
        add r2, r11, #U_BUF
tm_go:
        push {r4-r6, lr}
        mov r4, r1
        mov r5, r2
        mov r6, r3
        mov r0, r2
        bl cstrlen
        and r1, r6, #15
        add r1, r1, r1, lsl #3
        mul r0, r0, r1
        rsb r0, r0, #400
        asr r0, r0, #1
        mov r1, r4
        mov r2, r5
        mov r3, r6
        bl draw_text
        pop {r4-r6, pc}

@ draw_char: r0 = x, r1 = y, r2 = character, r3 = flags (see draw_text)
@    r4 glyph    r5 its word on the line    r6 shift    r7 flags    r8 rows
@    (bigger: r5 x    r6 y    r10 size    r4 the row's bits)
draw_char:
        push {r4-r8, r10, r11, lr}
        subs r2, #32
        cmp r2, #94
        it hi
        movhi r2, #0
        ldr r4, =FONTB
        ldr r12, [r11, #U_BASE]
        add r4, r12
        movs r12, #30
        mla r4, r2, r12, r4
        mov r7, r3
        movs r8, #15
        and r12, r3, #15
        cmp r12, #1
        bne dc_big
        movw r12, #391
        cmp r0, r12
        bhi dc_done
        cmp r1, #225
        bhi dc_done
        ldr r5, [r11, #U_FB]
        movs r3, #52
        mla r5, r1, r3, r5
        subs r6, r12, r0        @ The glyph's bit 0 goes to bit 391 - x
        lsr r12, r6, #5
        add r5, r5, r12, lsl #2
        and r6, r6, #31
        rsb r10, r6, #32
dc_row:
        ldrh r0, [r4], #2
        ldr r2, [r5]
        lsl r12, r0, r6
        lsr r1, r0, r10
        tst r7, #16
        ite eq
        orreq r2, r2, r12
        bicne r2, r2, r12
        str r2, [r5]
        cmp r1, #0              @ (never past the last word of the line)
        beq dc_next
        ldr r3, [r5, #4]
        tst r7, #16
        ite eq
        orreq r3, r3, r1
        bicne r3, r3, r1
        str r3, [r5, #4]
dc_next:
        adds r5, #52
        subs r8, #1
        bne dc_row
dc_done:
        pop {r4-r8, r10, r11, pc}
dc_big:                         @ Bigger: a square per pixel
        mov r5, r0
        mov r6, r1
        mov r10, r12
dc_brow:
        ldrh r0, [r4], #2
        push {r4, r5}
        lsl r4, r0, #23         @ (the leftmost pixel on top)
dc_bcol:
        cmp r4, #0
        beq dc_brown
        bpl dc_bskip
        mov r0, r5
        mov r1, r6
        mov r2, r10
        mov r3, r10
        tst r7, #16
        ite eq
        mvneq r12, #0
        movne r12, #0
        bl rect
dc_bskip:
        lsl r4, r4, #1
        add r5, r5, r10
        b dc_bcol
dc_brown:
        pop {r4, r5}
        add r6, r6, r10
        subs r8, #1
        bne dc_brow
        b dc_done
        .ltorg

@ name_box: r0 = address of a text: it is shown big, in a box at the top
@ right of the screen
name_box:
        push {r4, r5, r6, lr}
        mov r5, r0
        bl cstrlen
        add r4, r0, r0, lsl #3
        lsl r4, r4, #1          @ 18 pixels a character
        add r2, r4, #8
        movw r0, #397
        subs r0, r0, r2
        movs r1, #3
        movs r3, #34
        bl box
        movw r0, #393
        subs r0, r0, r4
        movs r1, #5
        mov r2, r5
        movs r3, #2
        bl draw_text
        pop {r4, r5, r6, pc}

@ put_str: r0 = where to write, r1 = label of a text -> r0 = its end (a
@ zero is stored there). put_cstr: r1 = an address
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

@ put_num: r0 = where to write, r1 = a signed number -> r0 = end
@ put_numz: r2 = number of digits, with leading zeros (r1 >= 0)
put_num:
        push {r4, lr}
        cmp r1, #0
        bge pu_pos
        movs r2, #'-'
        strb r2, [r0], #1
        neg r1, r1
pu_pos:
        movs r2, #1             @ Digits needed
        movs r3, #10
        mov r12, r1
pu_count:
        udiv r12, r12, r3
        cmp r12, #0
        it ne
        addne r2, r2, #1
        bne pu_count
        bl put_numz
        pop {r4, pc}
put_numz:
        push {r4, lr}
        add r0, r0, r2
        movs r3, #0
        strb r3, [r0]
        mov r12, r0
        movs r4, #10
pn_loop:
        udiv r3, r1, r4
        mls r1, r3, r4, r1
        adds r1, #48
        strb r1, [r12, #-1]!
        mov r1, r3
        subs r2, #1
        bne pn_loop
        pop {r4, pc}

@ put_fix: r0 = where to write, r1 = number, r2 = decimals: number / 10^r2
put_fix:
        push {r4-r6, lr}
        cmp r1, #0
        bge pf_pos
        movs r3, #'-'
        strb r3, [r0], #1
        neg r1, r1
pf_pos:
        mov r5, r2
        cmp r2, #0
        beq pf_int
        movs r3, #1             @ r3 = 10^r2
        movs r4, #10
pf_pow:
        mul r3, r3, r4
        subs r2, #1
        bne pf_pow
        udiv r4, r1, r3
        mls r6, r4, r3, r1
        mov r1, r4
        bl put_num
        movs r1, #'.'
        strb r1, [r0], #1
        mov r1, r6
        mov r2, r5
        bl put_numz
        pop {r4-r6, pc}
pf_int:
        bl put_num
        pop {r4-r6, pc}

@ ============================================================================
@  The menu and the parameter panel
@ ============================================================================
@ draw_menu: r2 = label of six texts, one after another ("" for none, at
@ most 7 characters): the labels of F1 to F6 along the bottom of the screen
@ (lines MENUY to 239)
@    r4 text    r5 x    r6 count
draw_menu:
        push {r4-r6, lr}
        ldr r4, [r11, #U_BASE]
        add r4, r2
        movs r0, #0
        movs r1, #MENUY
        mov r2, #400
        movs r3, #240 - MENUY
        movs r12, #0
        bl rect
        movs r5, #0
        movs r6, #6
dm_loop:
        ldrb r0, [r4]
        cmp r0, #0
        beq dm_next
        adds r0, r5, #1
        movs r1, #MENUY + 1
        movs r2, #65
        movs r3, #240 - MENUY - 1
        mvn r12, #0
        bl rect
        mov r0, r4
        bl cstrlen
        add r1, r0, r0, lsl #3
        rsb r0, r1, #67
        add r0, r5, r0, asr #1
        movs r1, #MENUY + 3
        mov r2, r4
        movs r3, #17
        bl draw_text
dm_next:
        mov r0, r4
        bl cstrlen
        add r4, r4, r0
        adds r4, #1
        adds r5, #67
        subs r6, #1
        bne dm_loop
        pop {r4-r6, pc}

@ A parameter's entry (20 bytes): name (label), offset of its value in the
@ work area, lowest, highest, step (words are signed), then decimals shown
        .equ P_NAME, 0
        .equ P_OFF, 4
        .equ P_MIN, 8           @ (halfwords from here)
        .equ P_MAX, 10
        .equ P_STEP, 12
        .equ P_DEC, 14          @ Decimals; 8: bits 0-8, 9: a list of names, at P_LIST
        .equ P_LIST, 16
        .equ PSIZE, 20
        .equ PANELW, 216        @ The panel's width, a line's height, and
        .equ PANELH, 17         @ the most lines shown (the list scrolls)
        .equ PANELN, 12

@ panel_entry: r0 = number -> r0 = address of the parameter's entry
panel_entry:
        movs r1, #PSIZE
        mul r0, r0, r1
        ldr r1, [r11, #U_PTAB]
        add r0, r1
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bx lr

@ panel_draw: r0 = x, r1 = y: the parameters U_PTAB (U_PNUM of them) and
@ their values, the chosen one (U_PSEL) inverted: PANELN of them around it,
@ if there are more. panel_line: the chosen one only
@    r4 x    r5 y    r6 number    r7 entry    r8 flags    [sp] last + 1
panel_draw:
        push {r4-r8, lr}
        ldr r8, [r11, #U_PNUM]
        ldr r6, [r11, #U_PSEL]  @ The first one shown
        subs r6, #PANELN / 2
        sub r2, r8, #PANELN
        cmp r6, r2
        it gt
        movgt r6, r2
        cmp r6, #0
        it lt
        movlt r6, #0
        cmp r8, #PANELN
        it gt
        movgt r8, #PANELN
        b pd_go
panel_line:
        push {r4-r8, lr}
        ldr r6, [r11, #U_PSEL]
        movs r8, #1
pd_go:
        mov r4, r0
        mov r5, r1
        movs r3, #PANELH
        mul r3, r3, r8
        adds r3, #4
        add r8, r8, r6
        str r8, [sp, #-8]!
        movs r2, #PANELW
        bl box
pd_loop:
        ldr r0, [sp]
        cmp r6, r0
        bge pd_done
        mov r0, r6
        bl panel_entry
        mov r7, r0
        movs r8, #1
        ldr r0, [r11, #U_PSEL]
        cmp r0, r6
        bne pd_name
        movs r8, #17
        adds r0, r4, #2
        adds r1, r5, #2
        movs r2, #PANELW - 4
        movs r3, #PANELH
        mvn r12, #0
        bl rect
pd_name:
        adds r0, r4, #6
        adds r1, r5, #3
        ldr r2, [r7, #P_NAME]
        mov r3, r8
        bl text_at
        mov r0, r7
        add r1, r11, #U_BUF
        bl panel_value
        add r0, r11, #U_BUF     @ Right-aligned
        bl cstrlen
        add r1, r0, r0, lsl #3
        add r0, r4, #PANELW - 6
        subs r0, r0, r1
        adds r1, r5, #3
        mov r3, r8
        bl text_buf
        adds r5, #PANELH
        adds r6, #1
        b pd_loop
pd_done:
        add sp, sp, #8
        pop {r4-r8, pc}

@ help_page: r2 = label of the texts, r3 = how many (at most 13): a page
@ of text, until a key is pressed
help_page:
        push {r4-r6, lr}
        ldr r4, [r11, #U_BASE]
        add r4, r2
        mov r6, r3
        bl fb_clear
        movs r5, #4
hp_loop:
        movs r0, #5
        mov r1, r5
        mov r2, r4
        movs r3, #1
        bl draw_text
        mov r0, r4
        bl cstrlen
        add r4, r4, r0
        adds r4, #1
        adds r5, #18
        subs r6, #1
        bne hp_loop
        bl present
        bl wait_key
        pop {r4-r6, pc}

@ panel_value: r0 = entry, r1 = where: writes the parameter's value
panel_value:
        push {r4, lr}
        mov r4, r0
        mov r0, r1
        ldr r2, [r4, #P_OFF]
        ldr r1, [r11, r2]
        ldrsh r2, [r4, #P_DEC]
        cmp r2, #9
        beq pv_list
        cmp r2, #8
        beq pv_bits
        bl put_fix
        pop {r4, pc}
pv_bits:                        @ The digits of the bits that are set, or -
        movs r2, #'0'
pv_bit:
        lsrs r1, r1, #1
        it cs
        strbcs r2, [r0], #1
        adds r2, #1
        cmp r1, #0
        bne pv_bit
        add r1, r11, #U_BUF
        cmp r0, r1
        itt eq
        moveq r2, #'-'
        strbeq r2, [r0], #1
        movs r2, #0
        strb r2, [r0]
        pop {r4, pc}
pv_list:                        @ The r1-th text of the list
        ldr r2, [r4, #P_LIST]
        ldr r3, [r11, #U_BASE]
        add r2, r3
pv_skip:
        cmp r1, #0
        beq pv_copy
pv_char:
        ldrb r3, [r2], #1
        cmp r3, #0
        bne pv_char
        subs r1, #1
        b pv_skip
pv_copy:
        mov r1, r2
        bl put_cstr
        pop {r4, pc}

@ panel_key: r0 = key: the arrows choose a parameter, - and + change it
@ -> r0 = 0 not for the panel, 1 another one chosen, 2 a value changed
panel_key:
        push {r4, r5, r6, lr}
        ldr r1, [r11, #U_PSEL]
        ldr r2, [r11, #U_PNUM]
        cmp r0, #K_UP
        beq pk_up
        cmp r0, #K_DOWN
        beq pk_down
        cmp r0, #K_ADD
        beq pk_add
        cmp r0, #K_SUB
        beq pk_sub
        movs r0, #0
        pop {r4, r5, r6, pc}
pk_up:
        subs r1, #1
        it mi
        submi r1, r2, #1
        b pk_sel
pk_down:
        adds r1, #1
        cmp r1, r2
        it ge
        movge r1, #0
pk_sel:
        str r1, [r11, #U_PSEL]
        movs r0, #1
        pop {r4, r5, r6, pc}
pk_add:
        movs r5, #1
        b pk_change
pk_sub:
        mvn r5, #0
pk_change:
        mov r0, r1
        bl panel_entry
        ldr r4, [r0, #P_OFF]
        ldr r1, [r11, r4]
        ldrsh r2, [r0, #P_STEP]
        mla r1, r2, r5, r1
        ldrsh r2, [r0, #P_MIN]
        ldrsh r3, [r0, #P_MAX]
        ldrsh r12, [r0, #P_DEC]
        cmp r12, #8             @ (bits change with the digit keys only)
        beq pk_digits
        cmp r12, #9             @ (a list goes round)
        bne pk_clamp
        cmp r1, r2
        it lt
        movlt r1, r3
        blt pk_store
        cmp r1, r3
        it gt
        movgt r1, r2
        b pk_store
pk_clamp:
        cmp r1, r2
        it lt
        movlt r1, r2
        cmp r1, r3
        it gt
        movgt r1, r3
pk_store:
        str r1, [r11, r4]
pk_digits:
        movs r0, #2
        pop {r4, r5, r6, pc}
        .ltorg

@ Ordered dither: grey 0..16, 4 lines each (bits repeat every 4 pixels)
SHADES:
