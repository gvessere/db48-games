@ ============================================================================
@  Unpacking a level's ground: the map of blocks and the blocks of samples
@  (see blob.s), packed by tools/pack.py, which explains how. The game
@  keeps one level unpacked, in the scratch area.
@ ============================================================================
        .equ UP_X, 0            @ Block across, down
        .equ UP_Y, 4
        .equ UP_ROWS, 8         @ Rows of blocks
        .equ UP_SAME, 12        @ 1 if the last block was as the one before
        .equ UP_ICE, 16         @ 0x8000 if this one is ice
        .equ UP_OUT, 20         @ Where the next sample goes
        .equ UP_L, 24           @ Samples (or blocks) on the left,
        .equ UP_U, 28           @ above,
        .equ UP_C, 32           @ above left
        .equ UP_J, 36           @ Sample down
        .equ UP_LOCALS, 40

@ ----------------------------------------------------------------------------
@  unpack_level: r0 = a packed level: its map to U_FIELD, its blocks to
@  U_BLK (U_GW, U_GH known). The probabilities are kept where the blobs
@  will be, and wiped after.
@    r4 range    r5 code    r6 next byte    r7 probabilities    r8 map
@    r9 blocks so far    r10 sample across
@ ----------------------------------------------------------------------------
unpack_level:
        push {r4-r11, lr}
        sub sp, sp, #UP_LOCALS
        ldr r5, [r0], #4        @ (big endian)
        rev r5, r5
        mov r6, r0
        mvn r4, #0
        ldr r7, [r11, #U_BLOBS]
        ldr r1, =UP_NPROB
        mov r2, #1024
        mov r0, r7
up_init:
        strh r2, [r0], #2
        subs r1, #1
        bne up_init
        ldr r8, [r11, #U_FIELD]
        ldr r0, [r11, #U_BLK]
        str r0, [sp, #UP_OUT]
        movs r9, #0
        movs r0, #0
        str r0, [sp, #UP_SAME]
        str r0, [sp, #UP_Y]
        ldr r0, [r11, #U_GH]
        adds r0, #3
        lsr r0, r0, #2
        str r0, [sp, #UP_ROWS]
up_row:
        movs r0, #0
        str r0, [sp, #UP_X]
up_block:
        movs r0, #0             @ The blocks around, 0 outside
        movs r1, #0
        movs r2, #0
        ldr r3, [sp, #UP_X]
        cmp r3, #0
        it ne
        ldrhne r0, [r8, #-2]
        ldr r12, [sp, #UP_Y]
        cmp r12, #0
        beq up_around
        ldr r12, [r11, #U_GW]
        sub r12, r8, r12, lsl #1
        ldrh r1, [r12]
        cmp r3, #0
        it ne
        ldrhne r2, [r12, #-2]
up_around:
        str r1, [sp, #UP_U]
        str r2, [sp, #UP_C]
        str r0, [sp, #UP_L]
        lsr r0, r0, #15         @ Ice?
        bl up_bit
        lsl r0, r0, #15
        str r0, [sp, #UP_ICE]
        ldr r0, [sp, #UP_SAME]  @ As on the left?
        adds r0, #UP_PLEFT
        bl up_bit
        str r0, [sp, #UP_SAME]
        cmp r0, #0
        beq up_above
        ldr r0, [sp, #UP_L]
        b up_put
up_above:
        ldr r1, [sp, #UP_U]     @ As above?
        ldr r2, [sp, #UP_C]
        eor r1, r1, r2
        lsls r1, r1, #17
        ite eq
        moveq r0, #UP_PUP + 1
        movne r0, #UP_PUP
        bl up_bit
        cmp r0, #0
        beq up_other
        ldr r0, [sp, #UP_U]
        b up_put
up_other:
        movs r0, #UP_PNEW
        bl up_bit
        cmp r0, #0
        bne up_new
        movs r0, #UP_PNUM       @ One seen before: its number
        movs r1, #9
        bl up_tree
up_put:
        bfc r0, #15, #1
        ldr r1, [sp, #UP_ICE]
        orr r0, r0, r1
        strh r0, [r8], #2
up_next:
        ldr r0, [sp, #UP_X]
        adds r0, #1
        str r0, [sp, #UP_X]
        ldr r1, [r11, #U_GW]
        cmp r0, r1
        blt up_block
        ldr r0, [sp, #UP_Y]
        adds r0, #1
        str r0, [sp, #UP_Y]
        ldr r1, [sp, #UP_ROWS]
        cmp r0, r1
        blt up_row
        movs r0, #0             @ Wipe the probabilities
        ldr r1, =UP_NPROB
up_wipe:
        strh r0, [r7], #2
        subs r1, #1
        bne up_wipe
        add sp, sp, #UP_LOCALS
        pop {r4-r11, pc}

@ A new block: 4 rows of 8 samples
up_new:
        ldr r1, [sp, #UP_ICE]
        orr r0, r9, r1
        add r9, r9, #1
        strh r0, [r8], #2       @ (sample finds it by the map)
        ldr r0, [sp, #UP_Y]
        lsl r0, r0, #2
        str r0, [sp, #UP_J]
up_line:
        ldr r10, [sp, #UP_X]
        lsl r10, r10, #3
up_sample:
        movs r0, #48            @ L: 48 outside
        cmp r10, #0
        beq up_gotl
        sub r0, r10, #1
        ldr r1, [sp, #UP_J]
        bl sample
up_gotl:
        str r0, [sp, #UP_L]
        ldr r1, [sp, #UP_J]     @ U: as L outside
        cmp r1, #0
        beq up_gotu
        mov r0, r10
        subs r1, #1
        bl sample
        str r0, [sp, #UP_U]
        cmp r10, #0             @ C: as U outside
        beq up_gotc
        sub r0, r10, #1
        ldr r1, [sp, #UP_J]
        subs r1, #1
        bl sample
        b up_gotc
up_gotu:
        str r0, [sp, #UP_U]
up_gotc:
        ldr r1, [sp, #UP_L]     @ r0 = C, r1 = L, r2 = U
        ldr r2, [sp, #UP_U]
        subs r3, r1, r0         @ How rough: |L - C| + |U - C|
        it lt
        rsblt r3, r3, #0
        subs r12, r2, r0
        it lt
        rsblt r12, r12, #0
        add r3, r3, r12
        adds r3, #7
        lsr r3, r3, #3
        cmp r3, #7
        it gt
        movgt r3, #7
        add r12, r1, r2         @ The guess: L + U - C, between L and U
        sub r12, r12, r0
        cmp r1, r2
        itt gt
        eorgt r1, r1, r2        @ (r1 the lower, r2 the higher)
        eorgt r2, r2, r1
        it gt
        eorgt r1, r1, r2
        cmp r12, r1
        it lt
        movlt r12, r1
        cmp r12, r2
        it gt
        movgt r12, r2
        str r12, [sp, #UP_L]
        mov r0, #UP_PSAMPLE     @ The error
        add r0, r0, r3, lsl #7
        movs r1, #7
        bl up_tree
        ldr r1, [sp, #UP_L]
        add r0, r0, r1
        sbfx r0, r0, #0, #7
        ldr r1, [sp, #UP_OUT]
        strb r0, [r1], #1
        str r1, [sp, #UP_OUT]
        add r10, r10, #1
        tst r10, #7
        bne up_sample
        ldr r0, [sp, #UP_J]
        adds r0, #1
        str r0, [sp, #UP_J]
        tst r0, #3
        bne up_line
        b up_next

@ up_bit: r0 = a question's number -> r0 = 0 or 1 (uses r1-r3, r12)
up_bit:
        add r3, r7, r0, lsl #1
        ldrh r1, [r3]
        lsr r2, r4, #11         @ The part of the range that means 0
        mul r2, r2, r1
        cmp r5, r2
        bhs up_one
        mov r4, r2
        rsb r12, r1, #2048
        add r1, r1, r12, lsr #4
        movs r0, #0
        b up_shift
up_one:
        sub r5, r5, r2
        sub r4, r4, r2
        sub r1, r1, r1, lsr #4
        movs r0, #1
up_shift:
        strh r1, [r3]
        cmp r4, #0x1000000
        it hs
        bxhs lr
        lsl r4, r4, #8
        ldrb r1, [r6], #1
        orr r5, r1, r5, lsl #8
        bx lr

@ up_tree: r0 = first question's number, r1 = bits -> r0 = the number
up_tree:
        push {r8, r9, r10, lr}
        mov r8, r0
        movs r9, #1
        mov r10, r1
ut_loop:
        add r0, r8, r9
        bl up_bit
        add r9, r0, r9, lsl #1
        subs r10, r10, #1
        bne ut_loop
        clz r1, r9              @ (without its top bit)
        add r1, r1, #1
        lsl r0, r9, r1
        lsr r0, r0, r1
        pop {r8, r9, r10, pc}
        .ltorg
