@ ============================================================================
@  The search: Monte Carlo tree search with RAVE
@ ============================================================================
@  From the position, thousands of games are played. The first moves of each
@  follow a tree of the moves tried so far, always the one that looks best;
@  then the game goes on at random (playout), and its result is added to
@  every move of the tree that was on its way. Good moves win more often, so
@  they are tried more, and the tree grows where it matters.
@  RAVE ("all moves as first"): a move is also credited with the games
@  where the same player played it later on. That is a rough hint, but there
@  are many of them early on. How much it counts fades as a move gets
@  results of its own:  b = R / (R + N + R N / 400).
@
@  A node (NDSIZE bytes) is a move in the tree:
@    N_N    half  games through it          N_W    half  won by its player
@    N_R    half  RAVE games (with a prior) N_RW   half  and those won
@    N_CH   half  number of its first child (they are one after another)
@    N_NCH  byte  children (0: not looked further yet)
@    N_MV   byte  the point p, 0 for a pass
        .equ N_N, 0
        .equ N_W, 2
        .equ N_R, 4
        .equ N_RW, 6
        .equ N_CH, 8
        .equ N_NCH, 10
        .equ N_MV, 11
        .equ NDSIZE, 12
        .equ GROWN, 8           @ Games through a node before it gets children,
                                @ and 1 more for every 64 played so far: the
                                @ memory goes to the moves that matter

@ ----------------------------------------------------------------------------
@  search_start: r0 = colour to move: the tree with the legal moves of the
@  game's position (U_ROOT) only
@  search_some: r0 = games to play. -> U_GAMES counts them
@ ----------------------------------------------------------------------------
search_start:
        push {r4, r5, r10, r11, lr}
        str r0, [r11, #U_TURN]
        mov r4, r0
        ldr r5, [r11, #U_TREE]
        movs r0, #0
        str r0, [r5]
        str r0, [r5, #4]
        str r0, [r5, #8]
        str r0, [r11, #U_GAMES]
        movs r0, #1
        str r0, [r11, #U_NNODES]
        ldr r1, [r11, #U_OWN]
        movs r2, #0
        movs r0, #61
ss_own:
        str r2, [r1], #4
        subs r0, #1
        bne ss_own
        ldr r0, [r11, #U_SIM]
        ldr r1, [r11, #U_ROOT]
        bl st_copy
        ldr r10, [r11, #U_SIM]
        movs r0, #1             @ (check superko here, at the root)
        str r0, [r11, #U_ATROOT]
        mov r0, r5
        mov r1, r4
        bl expand
        movs r0, #0
        str r0, [r11, #U_ATROOT]
        pop {r4, r5, r10, r11, pc}

search_some:
        push {r4, r10, r11, lr}
        mov r4, r0
so_loop:
        bl one_game
        ldr r0, [r11, #U_GAMES]
        adds r0, #1
        str r0, [r11, #U_GAMES]
        subs r4, #1
        bne so_loop
        pop {r4, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  one_game: down the tree, a random game, and its result up again
@    r4 node    r5 colour to move    r6 the way down (PATH)    r7 winner
@ ----------------------------------------------------------------------------
one_game:
        push {r4-r8, r10, r11, lr}
        ldr r0, [r11, #U_SIM]
        mov r10, r0
        ldr r1, [r11, #U_ROOT]
        bl st_copy
        ldr r0, [r11, #U_AMAF]
        movs r1, #0
        movs r2, #31
og_clear:
        str r1, [r0], #4
        subs r2, #1
        bne og_clear
        ldr r4, [r11, #U_TREE]
        ldr r5, [r11, #U_TURN]
        add r6, r11, #PATH
        str r4, [r6], #4
og_down:
        ldrb r0, [r4, #N_NCH]
        cmp r0, #0
        beq og_leaf
        mov r0, r4
        bl best_child
        mov r4, r0
        str r4, [r6], #4
        ldrb r0, [r4, #N_MV]
        cmp r0, #0
        beq og_pass
        ldr r1, [r11, #U_AMAF]
        ldrb r2, [r1, r0]
        cmp r2, #0
        it eq
        strbeq r5, [r1, r0]
        lsl r0, r0, #4
        mov r1, r5
        bl play
        b og_deeper
og_pass:
        str r0, [r10, #S_LASTP]
        str r0, [r10, #S_KO]
        ldr r0, [r10, #S_PASSES]
        adds r0, #1
        str r0, [r10, #S_PASSES]
og_deeper:
        rsb r5, r5, #3
        add r0, r11, #PATH + 4 * PATHMAX - 4
        cmp r6, r0
        blo og_down
og_leaf:
        ldr r0, [r10, #S_PASSES]
        cmp r0, #2
        bge og_over
        ldr r1, [r11, #U_GAMES] @ Visited enough: it gets its children (used
        lsr r1, r1, #6          @ from the next time on)
        adds r1, #GROWN
        ldrh r0, [r4, #N_N]
        cmp r0, r1
        blo og_random
        ldrb r0, [r4, #N_NCH]
        cmp r0, #0
        bne og_random
        mov r0, r4
        mov r1, r5
        bl expand
og_random:
        mov r0, r5
        bl playout
        b og_result
og_over:
        bl count_area
        cmp r0, #KOMI_LESS
        ite gt
        movgt r0, #1
        movle r0, #2
og_result:
        mov r7, r0
@ The result, from the end of the way to the root. r5 = the colour to move
@ after the node: the node's own move was the other's
og_up:
        ldr r4, [r6, #-4]!
        ldrh r0, [r4, #N_N]
        adds r0, #1
        strh r0, [r4, #N_N]
        cmp r7, r5
        ittt ne
        ldrhne r0, [r4, #N_W]
        addne r0, r0, #1
        strhne r0, [r4, #N_W]
        ldrb r3, [r4, #N_NCH]   @ RAVE: its children that r5 played anywhere
        cmp r3, #0              @ in this game
        beq og_uplast
        ldrh r1, [r4, #N_CH]
        ldr r2, [r11, #U_TREE]
        movs r0, #NDSIZE
        mla r1, r1, r0, r2
        ldr r2, [r11, #U_AMAF]
        cmp r7, r5
        ite eq
        moveq r8, #1
        movne r8, #0
og_rave:
        ldrb r0, [r1, #N_MV]
        ldrb r0, [r2, r0]
        cmp r0, r5
        bne og_rnext
        ldrh r0, [r1, #N_R]
        adds r0, #1
        strh r0, [r1, #N_R]
        ldrh r0, [r1, #N_RW]
        add r0, r0, r8
        strh r0, [r1, #N_RW]
og_rnext:
        adds r1, #NDSIZE
        subs r3, #1
        bne og_rave
og_uplast:
        rsb r5, r5, #3
        add r0, r11, #PATH
        cmp r6, r0
        bne og_up
        pop {r4-r8, r10, r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  best_child: r0 = a node with children -> r0 = the one to try: the highest
@  value (1 - b) W / N + b RW / R, from a random one on (for ties)
@    r4 child    r5 children left    r6 end    r7 first    r8 best
@    s8 its value    s9 1 / 400
@ ----------------------------------------------------------------------------
best_child:
        push {r4-r8, lr}
        ldrb r5, [r0, #N_NCH]
        ldrh r7, [r0, #N_CH]
        ldr r2, [r11, #U_TREE]
        movs r1, #NDSIZE
        mla r7, r7, r1, r2
        mla r6, r5, r1, r7
        bl rnd
        umull r1, r4, r0, r5
        movs r1, #NDSIZE
        mla r4, r4, r1, r7
        mov r8, r4
        vldr s8, bc_minus
        vldr s9, bc_k
        vldr s10, bc_one
bc_loop:
        ldrh r0, [r4, #N_R]
        vmov s0, r0
        vcvt.f32.s32 s0, s0     @ R
        ldrh r1, [r4, #N_RW]
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vdiv.f32 s1, s1, s0     @ RAVE's value
        ldrh r0, [r4, #N_N]
        cmp r0, #0
        beq bc_test
        vmov s2, r0
        vcvt.f32.s32 s2, s2     @ N
        ldrh r1, [r4, #N_W]
        vmov s3, r1
        vcvt.f32.s32 s3, s3
        vdiv.f32 s3, s3, s2     @ its own
        vmul.f32 s4, s0, s2     @ b = R / (R + N + R N / 400)
        vmul.f32 s4, s4, s9
        vadd.f32 s4, s4, s0
        vadd.f32 s4, s4, s2
        vdiv.f32 s4, s0, s4
        vsub.f32 s1, s1, s3
        vmla.f32 s3, s1, s4
        vmov.f32 s1, s3
bc_test:
        vcmp.f32 s1, s8
        vmrs APSR_nzcv, fpscr
        itt gt
        vmovgt.f32 s8, s1
        movgt r8, r4
        adds r4, #NDSIZE
        cmp r4, r6
        it eq
        moveq r4, r7
        subs r5, #1
        bne bc_loop
        mov r0, r8
        pop {r4-r8, pc}
        .align 2
bc_minus:       .word 0xBF800000
bc_one:         .word 0x3F800000
bc_k:           .word 0x3B23D70A @ 1 / 400

@ ----------------------------------------------------------------------------
@  expand: r0 = a node, r1 = colour to move, r10 = the position there: its
@  children, one for each sensible move (if there is room in the tree), with
@  a prior: some games won and lost beforehand, in N_R and N_RW
@    r4 colour    r5 the node    r6 o    r7 next child    r8 empty points left
@    [sp] prior games, #4 won
@ ----------------------------------------------------------------------------
expand:
        push {r4-r8, lr}
        sub sp, sp, #8
        mov r5, r0
        mov r4, r1
        ldr r0, [r11, #U_NNODES]
        ldr r8, [r10, #S_NEMP]
        add r1, r0, r8
        adds r1, #1
        ldr r2, [r11, #U_MAXND]
        cmp r1, r2
        bgt ex_done
        strh r0, [r5, #N_CH]
        ldr r7, [r11, #U_TREE]
        movs r1, #NDSIZE
        mla r7, r0, r1, r7
ex_point:
        cmp r8, #0
        beq ex_pass
        subs r8, #1
        addw r0, r10, #EMPL
        ldrb r6, [r0, r8]
        lsl r6, r6, #4
        mov r0, r6
        mov r1, r4
        bl is_eye
        cmp r0, #0
        bne ex_point
        mov r0, r6
        bl legal
        cmp r0, #0
        beq ex_point
        ldr r0, [r11, #U_ATROOT]
        cmp r0, #0
        beq ex_prior
        mov r0, r6
        mov r1, r4
        bl superko
        cmp r0, #0
        bne ex_point
ex_prior:
        bl prior
        movs r2, #0
        str r2, [r7]
        strh r0, [r7, #N_R]
        strh r1, [r7, #N_RW]
        str r2, [r7, #N_CH]
        lsr r0, r6, #4
        strb r0, [r7, #N_MV]
        adds r7, #NDSIZE
        b ex_point
ex_pass:                        @ A pass, if there is nothing else, or after
        ldr r0, [r11, #U_TREE]  @ the other's pass
        ldrh r1, [r5, #N_CH]
        movs r2, #NDSIZE
        mla r6, r1, r2, r0      @ r6 = the first child
        cmp r6, r7
        beq ex_addpass
        ldr r0, [r10, #S_PASSES]
        cmp r0, #0
        beq ex_count
ex_addpass:
        movs r0, #0
        str r0, [r7]
        str r0, [r7, #N_CH]
        movs r0, #10
        strh r0, [r7, #N_R]
        movs r0, #4
        strh r0, [r7, #N_RW]
        adds r7, #NDSIZE
ex_count:
        sub r0, r7, r6
        movs r1, #NDSIZE
        udiv r0, r0, r1
        strb r0, [r5, #N_NCH]
        ldr r1, [r11, #U_NNODES]
        add r1, r1, r0
        str r1, [r11, #U_NNODES]
ex_done:
        add sp, sp, #8
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  prior: r4 = colour, r6 = o: what the move looks like -> r0 = games,
@  r1 = won
@    r5 games    r7 won    r8 entry
@ ----------------------------------------------------------------------------
prior:
        push {r5, r7, r8, lr}
        movs r5, #10
        movs r7, #5
        add r8, r10, r6
        bl takes                @ It takes stones: good
        cmp r0, #0
        itt ne
        addne r5, r5, #20
        addne r7, r7, #20
        bne pi_saves
        mov r0, r6              @ It leaves its group without air: bad
        bl gives_air
        cmp r0, #0
        beq pi_noair
pi_saves:
        bl saves                @ It saves a group: good
        cmp r0, #0
        itt ne
        addne r5, r5, #15
        addne r7, r7, #15
        mov r0, r6              @ A good shape: good
        bl shape_at
        cmp r0, #0
        itt ne
        addne r5, r5, #10
        addne r7, r7, #10
        b pi_near
pi_noair:
        mov r0, r6
        bl empties_at
        cmp r0, #2
        it lt
        addlt r5, r5, #12
pi_near:
        ldr r0, [r10, #S_LASTP] @ Near the last move: good
        cmp r0, #0
        beq pi_line
        lsr r0, r0, #4
        lsr r1, r6, #4
        bl distance
        cmp r0, #4
        bge pi_line
        rsb r0, r0, #4
        lsl r0, r0, #2
        add r5, r5, r0
        add r7, r7, r0
pi_line:                        @ On the first line or the second, with
        lsr r0, r6, #4          @ nothing around: bad; on the third: good
        movs r1, #11
        udiv r2, r0, r1
        mls r3, r2, r1, r0
        rsb r0, r2, #10
        cmp r2, r0
        it gt
        movgt r2, r0
        rsb r0, r3, #10
        cmp r3, r0
        it gt
        movgt r3, r0
        cmp r2, r3
        it gt
        movgt r2, r3            @ r2 = line, 1 to 5
        cmp r2, #3
        bgt pi_done
        ldrb r0, [r8, #16]      @ Any stone around? (borders are 3)
        ldrb r1, [r8, #-16]
        bl pi_stone
        bne pi_done
        ldrb r0, [r8, #176]
        ldrb r1, [r8, #-176]
        bl pi_stone
        bne pi_done
        ldrb r0, [r8, #160]
        ldrb r1, [r8, #-160]
        bl pi_stone
        bne pi_done
        ldrb r0, [r8, #192]
        ldrb r1, [r8, #-192]
        bl pi_stone
        bne pi_done
        cmp r2, #1
        it eq
        addeq r5, r5, #15
        cmp r2, #2
        it eq
        addeq r5, r5, #6
        cmp r2, #3
        itt eq
        addeq r5, r5, #6
        addeq r7, r7, #6
pi_done:
        mov r0, r5
        mov r1, r7
        pop {r5, r7, r8, pc}
pi_stone:                       @ r0, r1 = two colours: flags ne if one is
        cmp r0, #3              @ a stone
        it eq
        moveq r0, #0
        cmp r1, #3
        it eq
        moveq r1, #0
        orrs r0, r0, r1
        bx lr

@ distance: r0, r1 = two points p -> r0 = the larger of the differences of
@ row and column, plus half the smaller (uses r2, r3)
distance:
        push {r4, r5, lr}
        movs r4, #11
        udiv r2, r0, r4
        mls r0, r2, r4, r0
        udiv r3, r1, r4
        mls r1, r3, r4, r1
        subs r2, r2, r3
        it mi
        negmi r2, r2
        subs r0, r0, r1
        it mi
        negmi r0, r0
        cmp r0, r2
        ite ge
        addge r0, r0, r2, lsr #1
        addlt r0, r2, r0, lsr #1
        pop {r4, r5, pc}

@ takes: r4 = colour, r6 = o -> r0 = 1 if the move captures
@ saves: 1 if one of our groups beside it is in atari
takes:
        rsb r1, r4, #3
        b tk_go
saves:
        mov r1, r4
tk_go:
        push {r5, r7, r8, lr}
        mov r5, r1
        movs r7, #4
        movs r8, #16
tk_loop:
        add r0, r6, r8
        add r1, r10, r0
        ldrb r1, [r1]
        cmp r1, r5
        bne tk_next
        bl atari_point
        cmp r0, #0
        bne tk_yes
tk_next:
        cmp r7, #3              @ 16, -16, 176, -176
        ite eq
        moveq r8, #176
        negne r8, r8
        subs r7, #1
        bne tk_loop
        movs r0, #0
        pop {r5, r7, r8, pc}
tk_yes:
        movs r0, #1
        pop {r5, r7, r8, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Superko: a move may not bring back a position that was there before
@  A position's number (hash) adds up one number for each stone.
@ ----------------------------------------------------------------------------
@ state_hash: r10 = a state -> r0 (uses r1-r3, r12)
state_hash:
        push {r4, lr}
        add r1, r10, #12 * 16
        movs r2, #12
        movs r0, #0
        ldr r4, =0x9E3779B1
sh_loop:
        ldrb r3, [r1], #16
        cmp r3, #0
        it ne
        cmpne r3, #3
        beq sh_next
        lsl r3, r3, #7
        add r3, r3, r2
        mul r3, r3, r4
        eor r3, r3, r3, lsr #15
        mul r3, r3, r4
        add r0, r0, r3
sh_next:
        adds r2, #1
        cmp r2, #109
        blt sh_loop
        pop {r4, pc}

@ superko: r0 = o, r1 = colour, a legal move in the state r10 -> r0 = 1 if
@ the position after it was there before in the game (HHASH, U_NHIST + 1 of
@ them)
superko:
        push {r4-r7, r10, r11, lr}
        mov r4, r0
        mov r5, r1
        ldr r0, [r11, #U_TEST]
        mov r1, r10
        bl st_copy
        ldr r10, [r11, #U_TEST]
        mov r0, r4
        mov r1, r5
        bl play
        bl state_hash
        ldr r1, [r11, #U_HHASH]
        ldr r2, [r11, #U_NHIST]
        adds r2, #1
sk_loop:
        ldr r3, [r1], #4
        cmp r3, r0
        beq sk_yes
        subs r2, #1
        bne sk_loop
sk_no:
        movs r0, #0
        pop {r4-r7, r10, r11, pc}
sk_yes:
        movs r0, #1
        pop {r4-r7, r10, r11, pc}
        .ltorg

@ top_child: r0 = rank (0 = most games) -> r0 = that child of the root, 0 if
@ there is none
@    r4 rank    r5 bound (games, address)    r6 best    r7 its games
top_child:
        push {r4-r8, lr}
        mov r4, r0
        mvn r5, #0              @ Those before it had r5 games, or as many
        mvn r8, #0              @ and a lower address than r8
tc_rank:
        ldr r2, [r11, #U_TREE]
        ldrb r3, [r2, #N_NCH]
        ldrh r1, [r2, #N_CH]
        movs r0, #NDSIZE
        mla r1, r1, r0, r2
        movs r6, #0
        mvn r7, #0
tc_loop:
        cmp r3, #0
        beq tc_end
        ldrh r0, [r1, #N_N]
        cmp r0, r5
        bhi tc_next
        bne tc_can
        cmp r1, r8
        bls tc_next
tc_can:
        cmp r0, r7
        ble tc_next
        mov r7, r0
        mov r6, r1
tc_next:
        adds r1, #NDSIZE
        subs r3, #1
        b tc_loop
tc_end:
        mov r5, r7
        mov r8, r6
        cmp r6, #0
        beq tc_done
        subs r4, #1
        bpl tc_rank
tc_done:
        mov r0, r6
        pop {r4-r8, pc}

@ win_pct: r0 = a node -> r0 = % of games won by its player
win_pct:
        ldrh r1, [r0, #N_N]
        ldrh r0, [r0, #N_W]
        cmp r1, #0
        itt eq
        moveq r0, #1
        moveq r1, #2
        movs r2, #100
        mul r0, r0, r2
        add r0, r0, r1, lsr #1
        udiv r0, r0, r1
        bx lr
        .ltorg
