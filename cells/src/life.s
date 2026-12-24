@ ============================================================================
@  LIFE: two-state and "Generations" rules, 32 cells at a time; and LINE,
@  the one-dimensional rules
@ ============================================================================
@  A cell's state is a 3-bit number kept in three bit planes: 0 dead, 1
@  alive, 2 and more dying (they count for nothing, and can't be born
@  again until they are gone). A row is 13 words; the cell shown at x is bit
@  399 - x of its row, as on the screen; bits 400 to 415 are not shown.
@
@  Counting neighbours for 32 cells at once: for each row, the sum of
@  every three cells side by side is worked out as two words (its low and
@  high bits). Adding those of the rows above, here and below gives how
@  many of the 3 x 3 cells are alive, 0 to 9, as four words n0 to n3. The
@  cell itself is counted, so a rule "survives with k" looks for k + 1.

@ life_get: r0 = x (0..415), r1 = y -> r0 = 1 if alive (uses r1-r3)
life_get:
        movw r2, #399
        subs r0, r2, r0
        it mi
        addmi r0, r0, #416
        ldr r2, [r11, #U_GRID]
        movs r3, #LSTR
        mla r1, r1, r3, r2
        lsr r2, r0, #5
        ldr r1, [r1, r2, lsl #2]
        and r0, r0, #31
        lsr r0, r1, r0
        and r0, r0, #1
        bx lr

@ life_set: r0 = x (0..399), r1 = y, r2 = 1 alive, 0 dead
life_set:
        push {r4-r6, lr}
        movw r3, #399
        subs r0, r3, r0
        ldr r3, [r11, #U_GRID]
        movs r4, #LSTR
        mla r1, r1, r4, r3
        lsr r3, r0, #5
        add r1, r1, r3, lsl #2
        and r0, r0, #31
        movs r3, #1
        lsl r3, r3, r0
        ldr r5, =PLANE
        ldr r4, [r1]
        bic r4, r4, r3
        cmp r2, #0
        it ne
        orrne r4, r4, r3
        str r4, [r1]
        ldr r4, [r1, r5]
        bic r4, r4, r3
        str r4, [r1, r5]
        add r1, r1, r5
        ldr r4, [r1, r5]
        bic r4, r4, r3
        str r4, [r1, r5]
        pop {r4-r6, pc}

@ life_toggle: r0 = x, r1 = y
life_toggle:
        push {r4, r5, r6, lr}
        mov r4, r0
        mov r5, r1
        bl life_get
        eor r2, r0, #1
        mov r0, r4
        mov r1, r5
        bl life_set
        pop {r4, r5, r6, pc}

@ random_word: r0 = % of ones -> r0 = 32 random bits
@    r4 threshold (of 256)    r5 result    r6 count
random_word:
        push {r4-r6, lr}
        lsl r4, r0, #8
        movs r1, #100
        udiv r4, r4, r1
        movs r5, #0
        movs r6, #8
rw_loop:
        bl rnd
        movs r2, #4
rw_byte:
        uxtb r1, r0
        lsr r0, r0, #8
        lsl r5, r5, #1
        cmp r1, r4
        it lt
        orrlt r5, r5, #1
        subs r2, #1
        bne rw_byte
        subs r6, #1
        bne rw_loop
        mov r0, r5
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  life_start: a new start, as the preset says: 0 a soup, 1 a small one,
@  2 the glider gun, 3 one cell
@ ----------------------------------------------------------------------------
life_start:
        push {r4-r6, lr}
        bl preset_start
        cmp r0, #2
        beq lis_gun
        bgt lis_one
        ldr r4, [r11, #U_GRID]
        ldr r5, =PLANE
        add r5, r4
        movs r6, #4             @ Every word, or 16 of them in the middle
        cmp r0, #0
        beq lis_soup
        ldr r0, =100 * LSTR + 24
        add r4, r0
        add r5, r4, #16 * LSTR
        movs r6, #LSTR
lis_soup:
        ldr r0, [r11, #S_DENS]
        bl random_word
        str r0, [r4]
        add r4, r4, r6
        cmp r4, r5
        blo lis_soup
        pop {r4-r6, pc}
lis_gun:
        ldr r4, =GUN
        ldr r0, [r11, #U_BASE]
        add r4, r0
lis_cell:
        ldrb r0, [r4], #1
        cmp r0, #255
        beq lis_done
        ldrb r1, [r4], #1
        add r0, r0, #170
        add r1, r1, #90
        movs r2, #1
        bl life_set
        b lis_cell
lis_one:
        movs r0, #200
        movs r1, #GRIDH / 2
        movs r2, #1
        bl life_set
lis_done:
        pop {r4-r6, pc}
        .ltorg

@ life_sum: r0 = row, r1 = where: for its 13 words, the low bits of the
@ sums of three cells, then (52 bytes further) the high bits
@    r4 plane 0    r5, r6 planes 1, 2    r7 count    r8 word before
@    r2 this word    r3 the next one
life_sum:
        push {r4-r8, r10, r11, lr}
        ldr r4, [r11, #U_GRID]
        movs r2, #LSTR
        mla r4, r0, r2, r4
        ldr r2, =PLANE
        add r5, r4, r2
        add r6, r5, r2
        ldr r8, [r4, #48]       @ Alive: state 1
        ldr r0, [r5, #48]
        bic r8, r8, r0
        ldr r0, [r6, #48]
        bic r8, r8, r0
        ldr r2, [r4], #4
        ldr r0, [r5], #4
        bic r2, r2, r0
        ldr r0, [r6], #4
        bic r2, r2, r0
        mov r10, r2             @ (the first word, for the end)
        movs r7, #13
lsu_loop:
        cmp r7, #1
        beq lsu_last
        ldr r3, [r4], #4
        ldr r0, [r5], #4
        bic r3, r3, r0
        ldr r0, [r6], #4
        bic r3, r3, r0
        b lsu_sum
lsu_last:
        mov r3, r10
lsu_sum:
        lsl r12, r2, #1         @ The cells beside each cell
        orr r12, r12, r8, lsr #31
        lsr r0, r2, #1
        orr r0, r0, r3, lsl #31
        eor r11, r12, r0
        and r12, r12, r0
        eor r0, r11, r2         @ Low bit
        and r11, r11, r2
        orr r12, r12, r11       @ High bit
        str r12, [r1, #52]
        str r0, [r1], #4
        mov r8, r2
        mov r2, r3
        subs r7, #1
        bne lsu_loop
        pop {r4-r8, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  life_step: one generation, in place: only the sums of the rows around
@  are kept from the old one
@    r0-r3 the counts n0..n3    r5, r4 scratch    r6 rules    r7 one rule
@    r8 word (x 4)    r9 the row    r10 alive    r12 dead    lr next alive
@    [sp] sums above, #4 here, #8 below, #12 row number
@ ----------------------------------------------------------------------------
life_step:
        push {r4-r11, lr}
        sub sp, sp, #20
        add r2, r11, #RULES     @ The rule, as a list: how many to look
        movs r1, #0             @ for, + 16 for a dead cell, + 32 for an
lst_rule:                       @ alive one
        ldr r3, [r11, #S_BORN]
        lsr r3, r3, r1
        and r3, r3, #1
        lsl r0, r3, #4
        ldr r3, [r11, #S_SURV]
        lsl r3, r3, #1
        lsr r3, r3, r1
        and r3, r3, #1
        orrs r0, r0, r3, lsl #5
        it ne
        orrne r0, r0, r1
        it ne
        strbne r0, [r2], #1
        adds r1, #1
        cmp r1, #10
        blt lst_rule
        movs r0, #255
        strb r0, [r2]
        ldr r0, [r11, #S_STATES] @ CMASK: the bits of the number of states,
        mvn r0, r0              @ inverted, each spread over a word
        sbfx r1, r0, #0, #1
        str r1, [r11, #CMASK]
        sbfx r1, r0, #1, #1
        str r1, [r11, #CMASK + 4]
        sbfx r1, r0, #2, #1
        str r1, [r11, #CMASK + 8]
        add r4, r11, #ROWS
        str r4, [sp]
        movs r0, #GRIDH - 1     @ Sums of the last row (above the first)
        mov r1, r4
        bl life_sum
        add r1, r4, #104
        str r1, [sp, #4]
        movs r0, #0
        bl life_sum
        add r1, r4, #208
        str r1, [sp, #8]
        movs r0, #0             @ and of the first, kept for the end
        add r1, r4, #312
        bl life_sum
        movs r0, #0
        str r0, [sp, #12]
        ldr r9, [r11, #U_GRID]
lst_row:
        ldr r0, [sp, #12]
        adds r0, #1
        cmp r0, #GRIDH
        blt lst_below
        add r1, r11, #ROWS + 256
        adds r1, #56
        str r1, [sp, #8]
        b lst_go
lst_below:
        ldr r1, [sp, #8]
        bl life_sum
lst_go:
        movs r8, #0
lst_word:
        ldr r4, [sp]
        add r4, r4, r8
        ldr r0, [r4]
        ldr r5, [sp, #4]
        add r5, r5, r8
        ldr r1, [r5]
        ldr r6, [sp, #8]
        add r6, r6, r8
        ldr r2, [r6]
        eor r3, r0, r1          @ Low bits: n0, carry r7
        and r7, r0, r1
        and r12, r3, r2
        orr r7, r7, r12
        eor r0, r3, r2
        ldr r1, [r4, #52]       @ High bits and the carry: four of them
        ldr r2, [r5, #52]
        ldr r3, [r6, #52]
        eor r12, r1, r2
        and r1, r1, r2
        and r2, r12, r3
        orr r2, r2, r1          @ t = two or more of the three
        eor r12, r12, r3
        eor r1, r12, r7         @ n1
        and r12, r12, r7        @ u
        and r3, r2, r12         @ n3
        eor r2, r2, r12         @ n2
        ldr r4, =PLANE
        add r5, r9, r8
        ldr r10, [r5]
        ldr r6, [r5, r4]
        ldr r7, [r5, r4, lsl #1]
        orr r7, r7, r6
        orr r12, r10, r7
        mvn r12, r12            @ Dead: 0 0 0
        bic r10, r10, r7        @ Alive: 1 0 0
        mov lr, #0
        add r6, r11, #RULES
lst_match:
        ldrb r7, [r6], #1
        cmp r7, #255
        beq lst_next
        sbfx r5, r7, #0, #1     @ r5 = 0 where the count is this one
        eor r5, r5, r0
        sbfx r4, r7, #1, #1
        eor r4, r4, r1
        orr r5, r5, r4
        sbfx r4, r7, #2, #1
        eor r4, r4, r2
        orr r5, r5, r4
        sbfx r4, r7, #3, #1
        eor r4, r4, r3
        orr r5, r5, r4
        tst r7, #16
        itt ne
        bicne r4, r12, r5
        orrne lr, lr, r4
        tst r7, #32
        itt ne
        bicne r4, r10, r5
        orrne lr, lr, r4
        b lst_match
lst_next:
        orr r12, r12, lr        @ Dying: not dead, not alive next time:
        ldr r7, =PLANE          @ the state + 1, back to 0 at the end
        add r5, r9, r8
        ldr r0, [r5]
        ldr r1, [r5, r7]
        ldr r2, [r5, r7, lsl #1]
        and r3, r0, r1
        eor r2, r2, r3
        eor r1, r1, r0
        mvn r0, r0
        ldr r4, [r11, #CMASK]
        eor r3, r0, r4
        ldr r4, [r11, #CMASK + 4]
        eor r4, r4, r1
        and r3, r3, r4
        ldr r4, [r11, #CMASK + 8]
        eor r4, r4, r2
        and r3, r3, r4          @ r3 = the state is now the number of states
        orr r12, r12, r3
        bic r0, r0, r12
        bic r1, r1, r12
        bic r2, r2, r12
        orr r0, r0, lr
        str r0, [r5]
        str r1, [r5, r7]
        str r2, [r5, r7, lsl #1]
        add r8, r8, #4
        cmp r8, #52
        blt lst_word
        ldr r0, [sp]            @ Next row: here becomes above, below here
        ldr r1, [sp, #4]
        ldr r2, [sp, #8]
        str r1, [sp]
        str r2, [sp, #4]
        str r0, [sp, #8]
        add r9, r9, #LSTR
        ldr r0, [sp, #12]
        adds r0, #1
        str r0, [sp, #12]
        cmp r0, #GRIDH
        blt lst_row
        add sp, sp, #20
        pop {r4-r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  life_draw: the planes to the screen: alive black, dying grey
@ ----------------------------------------------------------------------------
life_draw:
        push {r4-r8, lr}
        ldr r4, [r11, #U_GRID]
        ldr r5, [r11, #U_FB]
        ldr r6, =PLANE
        movs r7, #0
lsd_row:
        ldr r8, =0xAAAAAAAA     @ Dying cells: every other pixel
        tst r7, #1
        it ne
        lsrne r8, r8, #1
        movs r3, #13
lsd_word:
        add r2, r4, r6
        ldr r0, [r2, r6]
        ldr r1, [r2]
        orr r1, r1, r0
        ldr r0, [r4], #4
        bic r0, r0, r1
        and r1, r1, r8
        orr r0, r0, r1
        str r0, [r5], #4
        subs r3, #1
        bne lsd_word
        adds r7, #1
        cmp r7, #GRIDH
        blt lsd_row
        pop {r4-r8, pc}

@ ============================================================================
@  LINE: each row of the picture is one generation, the newest at the
@  bottom
@ ============================================================================
line_start:
        push {r4-r6, lr}
        ldr r4, [r11, #U_GRID]
        ldr r0, =(GRIDH - 1) * LSTR
        add r4, r0
        ldr r0, [r11, #S_LSTART]
        cmp r0, #0
        bne lns_random
        movs r0, #0x80
        str r0, [r4, #24]
        pop {r4-r6, pc}
lns_random:
        movs r5, #13
lns_loop:
        movs r0, #50
        bl random_word
        str r0, [r4], #4
        subs r5, #1
        bne lns_loop
        pop {r4-r6, pc}

@ line_step: the picture goes up a line, then the new last row: a cell's
@ next state is bit (4 left + 2 itself + right) of the rule
@    r4 new row    r5 old row    r6 rule    r8 word (x 4)
@    r1 left    r2 itself    r3 right    lr result
line_step:
        push {r4-r8, r10, r11, lr}
        ldr r4, [r11, #U_GRID]
        add r5, r4, #LSTR
        ldr r6, =(GRIDH - 1) * LSTR / 4
lnp_up:
        ldr r0, [r5], #4
        str r0, [r4], #4
        subs r6, #1
        bne lnp_up
        sub r5, r4, #LSTR       @ (r4 = the last row, r5 the one before)
        ldr r6, [r11, #S_RULE]
        movs r8, #0
lnp_word:
        ldr r2, [r5, r8]
        cmp r8, #48
        ite eq
        moveq r0, #0
        addne r0, r8, #4
        ldr r1, [r5, r0]        @ Left: the bit above
        lsl r1, r1, #31
        orr r1, r1, r2, lsr #1
        cmp r8, #0
        ite eq
        moveq r0, #48
        subne r0, r8, #4
        ldr r3, [r5, r0]        @ Right: the bit below
        lsr r3, r3, #31
        orr r3, r3, r2, lsl #1
        mov lr, #0
        movs r7, #7
lnp_case:
        lsr r0, r6, r7
        tst r0, #1
        beq lnp_cnext
        sbfx r0, r7, #2, #1
        eor r0, r0, r1
        sbfx r12, r7, #1, #1
        eor r12, r12, r2
        orr r0, r0, r12
        sbfx r12, r7, #0, #1
        eor r12, r12, r3
        orr r0, r0, r12
        mvn r0, r0
        orr lr, lr, r0
lnp_cnext:
        subs r7, #1
        bpl lnp_case
        str lr, [r4, r8]
        adds r8, #4
        cmp r8, #52
        blt lnp_word
        pop {r4-r8, r10, r11, pc}
        .ltorg
