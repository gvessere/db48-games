@ ============================================================================
@  LENIA and REACTION: cells with continuous values, 0..32767 (halfwords)
@ ============================================================================

@ field_wrap: r0 = a grid with its border, r1 = the border's width: the
@ border repeats the other side (100 x 55 cells inside)
@    r4 row    r5 width x 2    r6 bytes a row    r7 count
field_wrap:
        push {r4-r8, lr}
        lsl r5, r1, #1
        movw r6, #2 * FW
        add r6, r6, r5, lsl #1
        mla r4, r1, r6, r0      @ First row inside (at its border)
        movs r7, #FH
fw_row:
        mov r3, r5
        movw r8, #2 * FW
        add r8, r8, r4
fw_side:
        subs r3, #2
        ldrh r2, [r8, r3]       @ Left border = the last cells
        strh r2, [r4, r3]
        add r2, r4, r5          @ Right border = the first ones
        ldrh r2, [r2, r3]
        add r12, r8, r5
        strh r2, [r12, r3]
        cmp r3, #0
        bne fw_side
        add r4, r4, r6
        subs r7, #1
        bne fw_row
        mul r7, r1, r6          @ Top and bottom borders, whole rows
        movs r3, #FH
        mul r3, r3, r6
        add r3, r3, r0
        mov r2, r7
fw_top:
        subs r2, #2
        ldrh r1, [r3, r2]
        strh r1, [r0, r2]
        cmp r2, #0
        bne fw_top
        add r0, r0, r7
        add r3, r3, r7
        mov r2, r7
fw_bottom:
        subs r2, #2
        ldrh r1, [r0, r2]
        strh r1, [r3, r2]
        cmp r2, #0
        bne fw_bottom
        pop {r4-r8, pc}

@ ============================================================================
@  LENIA (after Bert Chan): U = the mean of the cells around, weighted by a
@  smooth ring; each cell grows by dt G(U), where the growth G is a bump
@  around MU of width SIGMA, from -1 (starving or crowded) to +1.
@    ring    (4 r (1 - r))^4             r = distance / radius
@    G(u) =  2 (1 - (u - mu)^2 / 9 s^2)^4 - 1  (-1 where that is negative)
@ ============================================================================
@ lenia_tables: the growth table (GMAX values for u = 0 .. 0.5) and the
@ kernel, if the parameters changed. The kernel is a list of rows: offset
@ of the row's first cell (a halfword, in bytes), number of groups of four
@ cells (a halfword), then their weights (halfwords, 32768 in all)
@    s16 mu    s17 1 / 9 s^2    s18 dt x 32767    s19 1    s20 -1
lenia_tables:
        push {r4-r8, lr}
        ldr r0, [r11, #S_LR]
        ldr r1, [r11, #S_LMU]
        orr r0, r0, r1, lsl #4
        ldr r1, [r11, #S_LSG]
        orr r0, r0, r1, lsl #13
        ldr r1, [r11, #S_LDT]
        orr r0, r0, r1, lsl #23
        ldr r1, [r11, #U_STAMP]
        cmp r0, r1
        beq lt_done
        str r0, [r11, #U_STAMP]
        ldr r4, [r11, #U_GRID]  @ Where things are
        ldr r0, =LSIZE
        add r4, r0
        str r4, [r11, #U_NEW]
        ldr r0, =2 * FW * FH
        add r4, r0
        str r4, [r11, #U_GTAB]
        add r0, r4, #2 * GMAX
        str r0, [r11, #U_KERN]
        vldr s19, lt_one
        vneg.f32 s20, s19
        vldr s0, lt_001
        ldr r0, [r11, #S_LMU]
        vmov s16, r0
        vcvt.f32.s32 s16, s16
        vmul.f32 s16, s16, s0
        ldr r0, [r11, #S_LSG]
        vmov s17, r0
        vcvt.f32.s32 s17, s17
        vldr s1, lt_0001x3
        vmul.f32 s17, s17, s1   @ 3 s
        vmul.f32 s17, s17, s17
        vdiv.f32 s17, s19, s17
        ldr r0, [r11, #S_LDT]
        vmov s18, r0
        vcvt.f32.s32 s18, s18
        vldr s1, lt_327
        vmul.f32 s18, s18, s1
        vldr s2, lt_step        @ s1 = u
        vldr s1, lt_half
        vmul.f32 s1, s1, s2
        movw r5, #GMAX
lt_grow:
        vsub.f32 s3, s1, s16
        vmul.f32 s3, s3, s3
        vmul.f32 s3, s3, s17
        vsub.f32 s3, s19, s3
        vcmp.f32 s3, #0.0
        vmrs APSR_nzcv, fpscr
        itte gt
        vmulgt.f32 s3, s3, s3
        vmulgt.f32 s3, s3, s3
        vsuble.f32 s3, s3, s3
        vadd.f32 s3, s3, s3
        vadd.f32 s3, s3, s20
        vmul.f32 s3, s3, s18
        vcvt.s32.f32 s3, s3
        vmov r0, s3
        strh r0, [r4], #2
        vadd.f32 s1, s1, s2
        subs r5, #1
        bne lt_grow
@ The kernel, twice: first only for its sum (s8), then written with weights
@ that add up to 32768
        vldr s9, lt_one
        movs r6, #0             @ r6 = pass
lt_pass:
        ldr r4, [r11, #U_KERN]
        vsub.f32 s8, s9, s9
        ldr r7, [r11, #S_LR]
        neg r5, r7              @ r5 = dy
lt_row:
        mul r0, r7, r7          @ Widest dx with dx^2 + dy^2 < R^2
        mls r0, r5, r5, r0
        cmp r0, #0
        ble lt_rnext
        movs r1, #0
lt_wide:
        adds r1, #1
        mul r2, r1, r1
        cmp r2, r0
        blt lt_wide
        subs r1, #1
        mov r8, r1              @ r8 = it; cells: 2 r8 + 1, in fours
        lsl r2, r1, #1
        adds r2, #4
        lsr r2, r2, #2
        movs r0, #LSTRB
        mul r0, r0, r5
        sub r0, r0, r1, lsl #1
        cmp r6, #0
        beq lt_nohead
        strh r0, [r4], #2
        strh r2, [r4], #2
lt_nohead:
        lsl r2, r2, #2          @ r2 = weights to write, r1 = dx
        neg r1, r1
lt_cell:
        movs r3, #0
        cmp r1, r8
        bgt lt_put              @ (beyond the ring: 0)
        mul r0, r5, r5
        mla r0, r1, r1, r0
        vmov s0, r0             @ r = distance / R
        vcvt.f32.s32 s0, s0
        vsqrt.f32 s0, s0
        vmov s1, r7
        vcvt.f32.s32 s1, s1
        vdiv.f32 s0, s0, s1
        vsub.f32 s1, s9, s0
        vmul.f32 s0, s0, s1
        vadd.f32 s0, s0, s0
        vadd.f32 s0, s0, s0
        vmul.f32 s0, s0, s0
        vmul.f32 s0, s0, s0
        vadd.f32 s8, s8, s0
        vmul.f32 s0, s0, s10
        vcvt.s32.f32 s0, s0
        vmov r3, s0
lt_put:
        cmp r6, #0
        it ne
        strhne r3, [r4], #2
        adds r1, #1
        subs r2, #1
        bne lt_cell
lt_rnext:
        adds r5, #1
        cmp r5, r7
        ble lt_row
        cmp r6, #0
        bne lt_end
        vldr s10, lt_32768
        vdiv.f32 s10, s10, s8
        movs r6, #1
        b lt_pass
lt_end:
        movs r0, #0             @ End of the list
        str r0, [r4]
lt_done:
        pop {r4-r8, pc}
        .align 2
lt_one:         .word 0x3F800000
lt_half:        .word 0x3F000000
lt_001:         .word 0x3A83126F @ 0.001
lt_0001x3:      .word 0x399D4952 @ 0.0003
lt_327:         .word 0x43A3D5C3 @ 327.67
lt_step:        .word 0x3A000000 @ 1 / 2048
lt_32768:       .word 0x47000000
        .ltorg

@ lenia_first: -> r0 = address of cell (0, 0)
lenia_first:
        ldr r0, [r11, #U_GRID]
        ldr r1, =LPAD * LSTRB + 2 * LPAD
        add r0, r1
        bx lr

@ lenia_start: three gliders, or a soup of random patches
lenia_start:
        push {r4-r8, lr}
        ldr r0, [r11, #S_LSTA]
        cmp r0, #0
        bne lns_soup
        movs r0, #22
        movs r1, #28
        bl lenia_glider
        movs r0, #75
        movs r1, #14
        bl lenia_glider
        movs r0, #76
        movs r1, #44
        bl lenia_glider
        pop {r4-r8, pc}
lns_soup:
        movs r4, #26            @ Patches of about the radius' size
lns_patch:
        bl rnd
        ubfx r5, r0, #3, #10    @ r5, r6 = corner
        movs r1, #FW
        mul r5, r5, r1
        lsr r5, r5, #10
        ubfx r6, r0, #13, #10
        movs r1, #FH
        mul r6, r6, r1
        lsr r6, r6, #10
        ldr r7, [r11, #S_LR]
        mul r7, r7, r7          @ r7 = cells left (R x R)
lns_cell:
        subs r7, #1
        ldr r2, [r11, #S_LR]
        udiv r1, r7, r2
        mls r0, r1, r2, r7
        add r0, r0, r5
        add r1, r1, r6
        cmp r0, #FW
        it ge
        subge r0, r0, #FW
        cmp r1, #FH
        it ge
        subge r1, r1, #FH
        movs r2, #LSTRB
        mul r1, r1, r2
        add r8, r1, r0, lsl #1
        bl rnd
        lsr r2, r0, #17
        push {r2, r3}
        bl lenia_first
        pop {r2, r3}
        strh r2, [r0, r8]
        cmp r7, #0
        bne lns_cell
        subs r4, #1
        bne lns_patch
        bl lenia_wrap
        pop {r4-r8, pc}

lenia_wrap:
        ldr r0, [r11, #U_GRID]
        movs r1, #LPAD
        b field_wrap

@ ----------------------------------------------------------------------------
@  lenia_glider: r0 = x, r1 = y: a creature there, scaled to the radius,
@  turned one of 8 ways at random
@    r4, r5 centre    r6, r7 dx, dy    r8 half size    r10 way    r12 radius
@ ----------------------------------------------------------------------------
lenia_glider:
        push {r4-r8, r10, r11, lr}
        mov r4, r0
        mov r5, r1
        bl rnd
        ubfx r10, r0, #11, #3
        ldr r12, [r11, #S_LR]
        movs r0, #12
        mul r0, r0, r12
        movs r1, #9
        udiv r8, r0, r1
        neg r7, r8
lg_y:
        neg r6, r8
lg_x:
        movs r2, #9             @ Its place in the 25 x 25 picture
        mul r0, r6, r2
        sdiv r0, r0, r12
        mul r1, r7, r2
        sdiv r1, r1, r12
        tst r10, #1
        it ne
        negne r0, r0
        tst r10, #2
        it ne
        negne r1, r1
        tst r10, #4
        ittt ne
        movne r2, r0
        movne r0, r1
        movne r1, r2
        adds r0, #12
        adds r1, #12
        movs r2, #GSIDE
        mla r0, r1, r2, r0
        ldr r1, =ORB
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldrb r3, [r1, r0]
        cmp r3, #0
        beq lg_next
        lsl r3, r3, #7
        add r0, r4, r6
        cmp r0, #0
        it lt
        addlt r0, r0, #FW
        cmp r0, #FW
        it ge
        subge r0, r0, #FW
        add r1, r5, r7
        cmp r1, #0
        it lt
        addlt r1, r1, #FH
        cmp r1, #FH
        it ge
        subge r1, r1, #FH
        movs r2, #LSTRB
        mul r1, r1, r2
        add r2, r1, r0, lsl #1
        bl lenia_first
        strh r3, [r0, r2]
lg_next:
        adds r6, #1
        cmp r6, r8
        ble lg_x
        adds r7, #1
        cmp r7, r8
        ble lg_y
        bl lenia_wrap
        pop {r4-r8, r10, r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  lenia_step: one time step. Where all is empty within the radius (most of
@  the grid, with a few gliders), the cells stay empty and are skipped:
@  ROWS holds a flag per row and per column.
@    r0 sum    r1 kernel    r2 cells under a kernel row    r3-r6 four cells
@    and their weights    r7 groups left    r8 the cell    r9 kernel rows
@    left (header)    r10 where the new value goes    [sp] x, #4 y
@ ----------------------------------------------------------------------------
lenia_step:
        push {r4-r11, lr}
        sub sp, sp, #12
        bl lenia_flags
        bl lenia_first
        mov r8, r0
        ldr r10, [r11, #U_NEW]
        movs r0, #0
        str r0, [sp, #4]
lsp_row:
        ldr r0, [sp, #4]        @ Nothing near this row?
        add r1, r11, #ROWS + 256
        ldrb r0, [r1, r0]
        cmp r0, #0
        bne lsp_cells
        movs r1, #FW / 2
lsp_zero:
        str r0, [r10], #4
        subs r1, #1
        bne lsp_zero
        add r8, r8, #2 * FW
        b lsp_rnext
lsp_cells:
        movs r0, #0
        str r0, [sp]
lsp_cell:
        ldr r1, [sp]
        add r2, r11, #ROWS
        adds r2, #100
        ldrb r0, [r2, r1]
        cmp r0, #0
        beq lsp_put
        movs r0, #0
        ldr r1, [r11, #U_KERN]
        ldr r9, [r1], #4
lsp_krow:
        sxth r2, r9
        add r2, r2, r8
        lsr r7, r9, #16
lsp_four:
        ldr r3, [r2], #4        @ (not aligned: allowed for ldr)
        ldr r5, [r1], #4
        ldr r4, [r2], #4
        ldr r6, [r1], #4
        smlad r0, r3, r5, r0
        smlad r0, r4, r6, r0
        subs r7, #1
        bne lsp_four
        ldr r9, [r1], #4
        cmp r9, #0
        bne lsp_krow
        lsr r0, r0, #19         @ u, in 1/2048
        cmp r0, #GMAX
        it ge
        movwge r0, #GMAX - 1
        ldr r1, [r11, #U_GTAB]
        ldrsh r0, [r1, r0, lsl #1]
        ldrsh r1, [r8]
        add r0, r0, r1
        cmp r0, #0
        it lt
        movlt r0, #0
        movw r1, #32767
        cmp r0, r1
        it gt
        movgt r0, r1
lsp_put:
        strh r0, [r10], #2
        add r8, r8, #2
        ldr r0, [sp]
        adds r0, #1
        str r0, [sp]
        cmp r0, #FW
        blt lsp_cell
lsp_rnext:
        add r8, r8, #LSTRB - 2 * FW
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        cmp r0, #FH
        blt lsp_row
        bl lenia_first          @ The new values in place of the old
        ldr r1, [r11, #U_NEW]
        movs r2, #FH
lsp_crow:
        movs r3, #FW / 2
lsp_copy:
        ldr r4, [r1], #4
        str r4, [r0], #4
        subs r3, #1
        bne lsp_copy
        adds r0, #LSTRB - 2 * FW
        subs r2, #1
        bne lsp_crow
        bl lenia_wrap
        add sp, sp, #12
        pop {r4-r11, pc}
        .ltorg

@ lenia_flags: ROWS + 0: 100 flags, column not empty; + 100: column with
@ one of those within the radius; + 200: 55 flags, row not empty (up to
@ + 256); + 256: rows with one within the radius
@    r4 cell    r5 y    r6 x    r7 column flags    r8 radius
lenia_flags:
        push {r4-r8, lr}
        add r7, r11, #ROWS
        movs r0, #0
        movs r1, #100
lf_clear:
        subs r1, #1
        strb r0, [r7, r1]
        bne lf_clear
        bl lenia_first
        mov r4, r0
        movs r5, #0
lf_row:
        movs r6, #0
        movs r2, #0
lf_cell:
        ldrh r0, [r4], #2
        orr r2, r2, r0
        cmp r0, #0
        itt ne
        movne r1, #1
        strbne r1, [r7, r6]
        adds r6, #1
        cmp r6, #FW
        blt lf_cell
        cmp r2, #0
        it ne
        movne r2, #1
        add r1, r7, #200
        strb r2, [r1, r5]
        add r4, r4, #LSTRB - 2 * FW
        adds r5, #1
        cmp r5, #FH
        blt lf_row
        mov r0, r7              @ Spread by the radius, going round
        movs r1, #FW
        add r2, r7, #100
        bl lf_spread
        add r0, r7, #200
        movs r1, #FH
        add r2, r7, #256
        bl lf_spread
        pop {r4-r8, pc}
@ lf_spread: r0 = flags, r1 = how many, r2 = where the spread ones go
lf_spread:
        push {r4-r8, lr}
        ldr r8, [r11, #S_LR]
        subs r3, r1, #1         @ (from the end: row 54's flag and row 0's
lf_one:                         @ spread one share a byte)
        neg r4, r8
        movs r5, #0
lf_near:
        add r6, r3, r4
        cmp r6, #0
        it lt
        addlt r6, r6, r1
        cmp r6, r1
        it ge
        subge r6, r6, r1
        ldrb r7, [r0, r6]
        orr r5, r5, r7
        adds r4, #1
        cmp r4, r8
        ble lf_near
        strb r5, [r2, r3]
        subs r3, #1
        bpl lf_one
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  REACTION (Gray-Scott): two chemicals. B eats A to make more B (A + 2 B
@  gives 3 B), A is fed at rate F, B is taken away at rate F + K, and both
@  spread, A faster:
@    A += Da lap(A) - A B^2 + F (1 - A)
@    B += Db lap(B) + A B^2 - (F + K) B
@  A's grid is at U_GRID, B's RSIZE bytes further.
@ ============================================================================
react_clear:
        ldr r0, [r11, #U_GRID]
        ldr r1, =RSIZE
        ldr r2, =0x7FFF7FFF
rcl_loop:
        subs r1, #4
        str r2, [r0, r1]
        bne rcl_loop
        bx lr

react_start:
        push {r4, lr}
        movs r4, #14
rst_loop:
        bl rnd
        ubfx r1, r0, #3, #10
        movs r2, #FH
        mul r1, r1, r2
        lsr r1, r1, #10
        ubfx r0, r0, #15, #10
        movs r2, #FW
        mul r0, r0, r2
        lsr r0, r0, #10
        bl react_drop
        subs r4, #1
        bne rst_loop
        pop {r4, pc}

@ react_drop: r0 = x, r1 = y: a drop of B, 5 x 5 cells
react_drop:
        push {r4-r8, lr}
        mov r4, r0
        mov r5, r1
        movs r6, #25
        ldr r7, [r11, #U_GRID]
        adds r7, #RSTRB + 2
        ldr r8, =RSIZE
rd_loop:
        subs r6, #1
        movs r0, #5
        udiv r1, r6, r0
        mls r0, r1, r0, r6
        add r0, r0, r4
        add r1, r1, r5
        cmp r0, #FW
        bhs rd_next
        cmp r1, #FH
        bhs rd_next
        movs r2, #RSTRB
        mul r1, r1, r2
        add r0, r1, r0, lsl #1
        add r0, r0, r7
        movw r1, #16000
        strh r1, [r0]
        movw r1, #10000
        strh r1, [r0, r8]
rd_next:
        cmp r6, #0
        bne rd_loop
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  react_step: one step, or 8 at full speed. In place: the old values of
@  the row above are kept in ROWS (A, then B at + 208), the old one on the
@  left in r5, r6.
@    r8 A's cell    r10 B's cell    r7 the row above    r9 cells left
@    r0 A    r1 B    r2 A B^2    r3, r4 scratch
@    s0..s3: Da, Db, F, F + K (x 32768)
@ ----------------------------------------------------------------------------
react_step:
        push {r3-r11, lr}
        movw r1, #1000
        ldr r0, [r11, #S_RDU]
        bl rs_rate
        vmov s0, r0
        ldr r0, [r11, #S_RDV]
        bl rs_rate
        vmov s1, r0
        movw r1, #10000
        ldr r0, [r11, #S_RF]
        bl rs_rate
        vmov s2, r0
        ldr r0, [r11, #S_RF]
        ldr r2, [r11, #S_RK]
        add r0, r2
        bl rs_rate
        vmov s3, r0
        ldr r0, [r11, #S_SPEED]
        cmp r0, #5
        ite eq
        moveq r0, #8
        movne r0, #1
        str r0, [sp]
rs_again:
        ldr r0, [r11, #U_GRID]
        movs r1, #1
        bl field_wrap
        ldr r0, [r11, #U_GRID]
        ldr r1, =RSIZE
        add r0, r1
        movs r1, #1
        bl field_wrap
        ldr r8, [r11, #U_GRID]  @ The row above the first
        ldr r10, =RSIZE
        add r10, r10, r8
        add r7, r11, #ROWS
        movs r3, #RSTRB
rs_above:
        subs r3, #2
        ldrh r0, [r8, r3]
        strh r0, [r7, r3]
        ldrh r0, [r10, r3]
        add r2, r7, #208
        strh r0, [r2, r3]
        cmp r3, #0
        bne rs_above
        add r8, r8, #RSTRB + 2
        add r10, r10, #RSTRB + 2
        mov lr, #FH
rs_row:
        add r7, r11, #ROWS + 2
        ldrsh r5, [r8, #-2]
        ldrsh r6, [r10, #-2]
        mov r9, #FW
rs_cell:
        ldrsh r0, [r8]
        ldrsh r1, [r10]
        mul r2, r0, r1
        lsr r2, r2, #15
        mul r2, r2, r1
        lsr r2, r2, #15
        ldrsh r3, [r8, #2]      @ A: the four around - 4 A
        add r5, r5, r3
        ldrsh r3, [r8, #RSTRB]
        add r5, r5, r3
        ldrsh r3, [r7]
        add r5, r5, r3
        sub r5, r5, r0, lsl #2
        vmov r4, s0
        mul r5, r5, r4
        rsb r3, r0, #32512
        adds r3, #255
        vmov r4, s2
        mla r5, r3, r4, r5
        add r3, r0, r5, asr #15
        sub r3, r3, r2
        usat r3, #15, r3
        strh r3, [r8], #2
        strh r0, [r7]
        mov r5, r0
        ldrsh r3, [r10, #2]     @ B
        add r6, r6, r3
        ldrsh r3, [r10, #RSTRB]
        add r6, r6, r3
        ldrsh r3, [r7, #208]
        add r6, r6, r3
        sub r6, r6, r1, lsl #2
        vmov r4, s1
        mul r6, r6, r4
        vmov r4, s3
        mls r6, r1, r4, r6
        add r3, r1, r6, asr #15
        add r3, r3, r2
        usat r3, #15, r3
        strh r3, [r10], #2
        strh r1, [r7, #208]
        mov r6, r1
        adds r7, #2
        subs r9, r9, #1
        bne rs_cell
        add r8, r8, #4
        add r10, r10, #4
        subs lr, lr, #1
        bne rs_row
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne rs_again
        ldr r0, [r11, #U_GRID]  @ (the border, for the drawing)
        ldr r1, =RSIZE
        add r0, r1
        movs r1, #1
        bl field_wrap
        pop {r3-r11, pc}
rs_rate:                        @ r0 / r1 -> x 32768
        lsl r0, r0, #15
        udiv r0, r0, r1
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  field_draw: a grid of 100 x 55 values as 400 x 220 pixels: every pixel's
@  value is interpolated between the 4 cells around, and compared with an
@  8 x 8 pattern of thresholds (ordered dither)
@    r4, r5 cells above and below    r6 byte of the screen    r7 thresholds
@    r8 value on the left x 4    r10 line    r12 byte being made
@    lr cells left    [sp] line in the cell, #4 bytes a row, #8 gain
@ ----------------------------------------------------------------------------
field_draw:
        push {r4-r11, lr}
        sub sp, sp, #20
        ldr r0, [r11, #S_FAM]
        cmp r0, #3
        bne fd_react
        bl lenia_first
        movw r1, #LSTRB
        movs r2, #2             @ Gain x 2: LENIA as it is, B x 2.5
        b fd_set
fd_react:
        ldr r0, [r11, #U_GRID]
        ldr r1, =RSIZE + RSTRB + 2
        add r0, r1
        movw r1, #RSTRB
        movs r2, #5
fd_set:
        str r0, [sp, #12]
        str r1, [sp, #4]
        str r2, [sp, #8]
        movs r10, #0
fd_line:
        lsr r0, r10, #2         @ The two rows of cells
        ldr r1, [sp, #4]
        ldr r4, [sp, #12]
        mla r4, r0, r1, r4
        add r5, r4, r1
        and r0, r10, #3
        str r0, [sp]
        ldr r6, [r11, #U_FB]
        movs r1, #52
        mla r6, r10, r1, r6
        adds r6, #50
        ldr r7, =BAYER8
        ldr r0, [r11, #U_BASE]
        add r7, r0
        and r0, r10, #7
        add r7, r7, r0, lsl #4
        bl fd_value
        mov r8, r0
        movs r12, #0
        mov lr, #FW
fd_cell:
        ldrsh r0, [r4], #2      @ (fd_value, in line)
        ldrsh r1, [r5], #2
        sub r1, r1, r0
        ldr r2, [sp]
        mul r1, r1, r2
        add r0, r1, r0, lsl #2
        ldr r2, [sp, #8]
        mul r0, r0, r2
        lsr r0, r0, #1
        orrs r1, r0, r8
        beq fd_white
        sub r1, r0, r8          @ Step per pixel (x 16)
        lsl r2, r8, #2
        ldrh r3, [r7]
        cmp r2, r3, lsl #4
        adc r12, r12, r12
        add r2, r2, r1
        ldrh r3, [r7, #2]
        cmp r2, r3, lsl #4
        adc r12, r12, r12
        add r2, r2, r1
        ldrh r3, [r7, #4]
        cmp r2, r3, lsl #4
        adc r12, r12, r12
        add r2, r2, r1
        ldrh r3, [r7, #6]
        cmp r2, r3, lsl #4
        adc r12, r12, r12
        b fd_next
fd_white:
        lsl r12, r12, #4
fd_next:
        mov r8, r0
        subs lr, lr, #1
        tst lr, #1              @ The other half of the thresholds; every
        itee ne                 @ second time, a byte is done
        addne r7, r7, #8
        subeq r7, r7, #8
        strbeq r12, [r6, #-1]!
        cmp lr, #0
        bne fd_cell
        add r10, r10, #1
        cmp r10, #GRIDH
        blt fd_line
        add sp, sp, #20
        pop {r4-r11, pc}
@ fd_value: the first cell's value on this line x 4 -> r0
fd_value:
        ldrsh r0, [r4], #2
        ldrsh r1, [r5], #2
        sub r1, r1, r0
        ldr r2, [sp]
        mul r1, r1, r2
        add r0, r1, r0, lsl #2
        ldr r2, [sp, #8]
        mul r0, r0, r2
        lsr r0, r0, #1
        bx lr
        .ltorg
