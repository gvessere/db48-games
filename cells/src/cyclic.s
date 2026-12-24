@ ============================================================================
@  CYCLIC: a cell in state n goes to n + 1 (after the last, 0) when at least
@  T cells around it are in state n + 1 already
@ ============================================================================
@  A byte per cell, with a border of CPAD cells that repeats the other
@  side. While stepping, the low half of the byte is the old state, the high
@  half the new one.

@ cyc_first: -> r0 = address of cell (0, 0)
cyc_first:
        ldr r0, [r11, #U_GRID]
        movw r1, #CPAD * CSTR + CPAD
        add r0, r1
        bx lr

cyc_start:
        push {r4-r7, lr}
        bl cyc_first
        mov r4, r0
        movs r5, #CH
cys_row:
        movs r6, #CW
cys_cell:
        bl rnd
        lsr r0, r0, #8          @ 0..states - 1
        ldr r1, [r11, #S_CN]
        udiv r2, r0, r1
        mls r0, r2, r1, r0
        strb r0, [r4], #1
        subs r6, #1
        bne cys_cell
        adds r4, #2 * CPAD
        subs r5, #1
        bne cys_row
        pop {r4-r7, pc}

@ cyc_wrap: the border
cyc_wrap:
        push {r4-r6, lr}
        bl cyc_first
        movs r1, #CH
cyw_row:
        movs r2, #CPAD
cyw_side:
        subs r2, #1
        add r3, r0, r2
        ldrb r4, [r3]           @ Left cells to the right border,
        strb r4, [r3, #CW]
        ldrb r4, [r3, #CW - CPAD] @ right ones to the left border
        strb r4, [r3, #-CPAD]
        cmp r2, #0
        bne cyw_side
        add r0, r0, #CSTR
        subs r1, #1
        bne cyw_row
        ldr r0, [r11, #U_GRID]  @ The last rows above the first, and the
        movw r1, #CH * CSTR     @ first below the last
        add r2, r0, r1
        movw r3, #CPAD * CSTR
cyw_top:
        subs r3, #1
        ldrb r4, [r2, r3]
        strb r4, [r0, r3]
        cmp r3, #0
        bne cyw_top
        movw r3, #CPAD * CSTR
        add r0, r3
        add r2, r2, r3
cyw_bottom:
        subs r3, #1
        ldrb r4, [r0, r3]
        strb r4, [r2, r3]
        cmp r3, #0
        bne cyw_bottom
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  cyc_step
@    r4 cell    r5 offsets of the neighbours    r6 cells left in the row
@    r7 states    r8 threshold    r10 end of the offsets    r12 next state
@ ----------------------------------------------------------------------------
cyc_step:
        push {r3-r11, lr}
        bl cyc_wrap
        add r5, r11, #OFFS      @ The neighbours: a square or a diamond
        ldr r4, [r11, #S_CR]
        neg r2, r4              @ r2 = dy, r3 = dx
cyp_dy:
        neg r3, r4
cyp_dx:
        orrs r0, r2, r3
        beq cyp_skip            @ (not the cell itself)
        ldr r1, [r11, #S_CS]
        cmp r1, #0
        beq cyp_in
        cmp r2, #0
        ite lt
        neglt r0, r2
        movge r0, r2
        cmp r3, #0
        ite lt
        sublt r0, r0, r3
        addge r0, r0, r3
        cmp r0, r4
        bgt cyp_skip
cyp_in:
        movs r0, #CSTR
        mla r0, r2, r0, r3
        strh r0, [r5], #2
cyp_skip:
        adds r3, #1
        cmp r3, r4
        ble cyp_dx
        adds r2, #1
        cmp r2, r4
        ble cyp_dy
        mov r10, r5
        ldr r7, [r11, #S_CN]
        ldr r8, [r11, #S_CT]
        bl cyc_first
        mov r4, r0
        movs r0, #CH
        str r0, [sp]
        add r9, r11, #OFFS
cyp_row:
        movs r6, #CW
cyp_cell:
        ldrb r3, [r4]
        and r3, r3, #15         @ (the high half is 0 already)
        add r12, r3, #1
        cmp r12, r7
        it ge
        movge r12, #0
        mov r2, r8
        mov r5, r9
cyp_near:
        ldrsh r0, [r5], #2
        ldrb r0, [r4, r0]
        and r0, r0, #15
        cmp r0, r12
        beq cyp_hit
cyp_more:
        cmp r5, r10
        bne cyp_near
        orr r3, r3, r3, lsl #4  @ Stays
        strb r3, [r4], #1
        subs r6, #1
        bne cyp_cell
        b cyp_rnext
cyp_hit:
        subs r2, #1
        bne cyp_more
        orr r3, r3, r12, lsl #4 @ Goes on
        strb r3, [r4], #1
        subs r6, #1
        bne cyp_cell
cyp_rnext:
        adds r4, #2 * CPAD
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne cyp_row
        ldr r4, [r11, #U_GRID]  @ The new states, everywhere
        ldr r5, =CSTR * (CH + 2 * CPAD) / 4
        ldr r6, =0x0F0F0F0F
cyp_new:
        ldr r0, [r4]
        and r0, r6, r0, lsr #4
        str r0, [r4], #4
        subs r5, #1
        bne cyp_new
        pop {r3-r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  cyc_draw: 2 x 2 pixels a cell. The greys go up, then down again, so that
@  the last state is close to the first.
@    r4 cell    r5 byte of the screen    r6 pixel row    r7 count
@    r8 the 16 states' patterns on this pixel row (in U_BUF)
@ ----------------------------------------------------------------------------
cyc_draw:
        push {r4-r8, lr}
        movs r6, #0
cyd_row:
        movs r7, #0             @ The patterns
cyd_pat:
        lsl r0, r7, #5
        ldr r1, [r11, #S_CN]
        cmp r1, #5              @ (few states: just from white to black)
        itt lt
        lsrlt r0, r0, #1
        sublt r1, r1, #1
        udiv r0, r0, r1
        cmp r0, #16
        it gt
        rsbgt r0, r0, #32
        cmp r0, #0
        it lt
        movlt r0, #0
        mov r1, r6
        bl shade
        add r1, r11, #U_BUF
        strb r0, [r1, r7]
        adds r7, #1
        cmp r7, #16
        blt cyd_pat
        add r8, r11, #U_BUF
        bl cyc_first
        lsr r1, r6, #1
        movs r2, #CSTR
        mla r4, r1, r2, r0
        ldr r5, [r11, #U_FB]
        movs r2, #52
        mla r5, r6, r2, r5
        adds r5, #50
        movs r7, #CW / 4
cyd_byte:
        ldr r0, [r4], #4        @ Four cells: 2 bits of each one's pattern
        and r1, r0, #15
        ldrb r2, [r8, r1]
        and r2, r2, #0xC0
        ubfx r1, r0, #8, #4
        ldrb r3, [r8, r1]
        and r3, r3, #0x30
        orr r2, r2, r3
        ubfx r1, r0, #16, #4
        ldrb r3, [r8, r1]
        and r3, r3, #0x0C
        orr r2, r2, r3
        ubfx r1, r0, #24, #4
        ldrb r3, [r8, r1]
        and r3, r3, #0x03
        orr r2, r2, r3
        strb r2, [r5, #-1]!
        subs r7, #1
        bne cyd_byte
        adds r6, #1
        cmp r6, #GRIDH
        blt cyd_row
        pop {r4-r8, pc}

@ cyc_toggle: r0, r1 = pixel: the cells around it get new random states
cyc_toggle:
        push {r4-r7, lr}
        lsr r4, r0, #1
        lsr r5, r1, #1
        subs r4, #5
        subs r5, #5
        movs r6, #121           @ 11 x 11
cyt_loop:
        subs r6, #1
        movs r0, #11
        udiv r1, r6, r0
        mls r0, r1, r0, r6
        adds r0, r0, r4
        adds r1, r1, r5
        cmp r0, #CW
        bhs cyt_next
        cmp r1, #CH
        bhs cyt_next
        movs r2, #CSTR
        mla r7, r1, r2, r0
        bl rnd
        lsr r0, r0, #8
        ldr r1, [r11, #S_CN]
        udiv r2, r0, r1
        mls r0, r2, r1, r0
        push {r0, r1}
        bl cyc_first
        add r1, r0, r7
        pop {r0, r2}
        strb r0, [r1]
cyt_next:
        cmp r6, #0
        bne cyt_loop
        pop {r4-r7, pc}
        .ltorg
