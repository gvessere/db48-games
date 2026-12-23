@ ============================================================================
@  The engine: the board, random games, and the tree search
@ ============================================================================
@  A board (a "state") is STSIZE bytes at r10. Points are numbered on an 11 x 11
@  grid with a border: p = 11 row + column, rows and columns 1 to 9 on the
@  board. Each has a 16-byte entry, so a point is usually given as the
@  offset of its entry, o = 16 p, and its neighbours are at o +- 16 and
@  o +- 176:
@    P_COL   byte   0 empty, 1 Black, 2 White, 3 border
@    P_SZ    byte   stones in the group (at the group's head)
@    P_GID   half   offset of the group's head
@    P_NXT   half   next stone of the group (in a ring)
@    P_LC    half   the group's liberties: how many (at the head)
@    P_LS    half   the sum of their numbers p
@    P_EP    byte   an empty point's place in the list of empty points
@    P_LQ    word   the sum of p^2
@  Liberties are counted once for each stone that touches them. A group is in
@  atari if they are all the same point, that is if LC LQ = LS^2 (the mean
@  of the squares is the square of the mean), and the point is LS / LC. No
@  group is ever searched stone by stone, except when it is captured or
@  joined to a bigger one.
@
@  After the points: the list of empty points (EMPL, S_NEMP of them), the
@  point forbidden by ko, the last move, passes in a row, stones captured.
        .equ P_COL, 0
        .equ P_SZ, 1
        .equ P_GID, 2
        .equ P_NXT, 4
        .equ P_LC, 6
        .equ P_LS, 8
        .equ P_EP, 10
        .equ P_LQ, 12
        .equ EMPL, 1936
        .equ S_NEMP, 2020
        .equ S_KO, 2024         @ (0: none)
        .equ S_LASTP, 2028      @ (0: none, or a pass)
        .equ S_PASSES, 2032
        .equ S_CAPB, 2036       @ Stones captured by Black, by White
        .equ S_CAPW, 2040
        .equ S_ONE, 2044        @ The stone captured last (for ko)
        .equ STSIZE, 2048

@ st_init: r10 = a state: an empty board
st_init:
        push {r4-r6, lr}
        movs r0, #0
        movw r1, #STSIZE
si_clear:
        subs r1, #4
        str r0, [r10, r1]
        bne si_clear
        movs r4, #0             @ r4 = p
        mov r5, r10
si_point:
        movs r2, #11
        udiv r0, r4, r2         @ Row, column: 1 to 9?
        mls r1, r0, r2, r4
        subs r0, #1
        cmp r0, #9
        bhs si_border
        subs r1, #1
        cmp r1, #9
        bhs si_border
        ldr r0, [r10, #S_NEMP]
        strb r0, [r5, #P_EP]
        addw r1, r10, #EMPL
        strb r4, [r1, r0]
        adds r0, #1
        str r0, [r10, #S_NEMP]
        b si_next
si_border:
        movs r0, #3
        strb r0, [r5]
si_next:
        adds r5, #16
        adds r4, #1
        cmp r4, #121
        blt si_point
        pop {r4-r6, pc}

@ st_copy: r0 = destination, r1 = source: copy a state
st_copy:
        push {r4-r10, lr}
        movs r12, #STSIZE / 32
sc_loop:
        ldm r1!, {r2-r9}
        stm r0!, {r2-r9}
        subs r12, #1
        bne sc_loop
        pop {r4-r10, pc}

@ ----------------------------------------------------------------------------
@  play: r0 = o, r1 = colour: put a stone on an empty point (the move must
@  be legal). -> r0 = stones captured
@    r4 the point's entry    r5 colour    r6 p    r7 the other colour
@    r8 p^2    r9 stones captured    r1, r2, r3 the new stone's liberties
@ ----------------------------------------------------------------------------
play:
        push {r4-r9, lr}
        add r4, r10, r0
        mov r5, r1
        lsr r6, r0, #4
        rsb r7, r1, #3
        mul r8, r6, r6
        movs r9, #0
        str r0, [r10, #S_LASTP]
        str r9, [r10, #S_KO]
        str r9, [r10, #S_PASSES]
        ldrb r2, [r4, #P_EP]    @ Out of the list of empty points: the
        ldr r3, [r10, #S_NEMP]  @ last one takes its place
        subs r3, #1
        str r3, [r10, #S_NEMP]
        addw r12, r10, #EMPL
        ldrb r3, [r12, r3]
        strb r3, [r12, r2]
        add r3, r10, r3, lsl #4
        strb r2, [r3, #P_EP]
        strb r5, [r4]           @ A group of one stone
        movs r2, #1
        strb r2, [r4, #P_SZ]
        strh r0, [r4, #P_GID]
        strh r0, [r4, #P_NXT]
        movs r1, #0
        movs r2, #0
        movs r3, #0
        ldrb r0, [r4, #16]    @ right: empty, a liberty; a stone, its
        cmp r0, #0              @ group loses this one
        bne pl_sright
        add r12, r6, #1
        adds r1, #1
        add r2, r2, r12
        mla r3, r12, r12, r3
        b pl_nright
pl_sright:
        cmp r0, #3
        beq pl_nright
        ldrh r12, [r4, #16 + P_GID]
        add r12, r12, r10
        ldrh r0, [r12, #P_LC]
        subs r0, #1
        strh r0, [r12, #P_LC]
        ldrh r0, [r12, #P_LS]
        subs r0, r0, r6
        strh r0, [r12, #P_LS]
        ldr r0, [r12, #P_LQ]
        subs r0, r0, r8
        str r0, [r12, #P_LQ]
pl_nright:
        ldrb r0, [r4, #-16]    @ left: empty, a liberty; a stone, its
        cmp r0, #0              @ group loses this one
        bne pl_sleft
        sub r12, r6, #1
        adds r1, #1
        add r2, r2, r12
        mla r3, r12, r12, r3
        b pl_nleft
pl_sleft:
        cmp r0, #3
        beq pl_nleft
        ldrh r12, [r4, #-16 + P_GID]
        add r12, r12, r10
        ldrh r0, [r12, #P_LC]
        subs r0, #1
        strh r0, [r12, #P_LC]
        ldrh r0, [r12, #P_LS]
        subs r0, r0, r6
        strh r0, [r12, #P_LS]
        ldr r0, [r12, #P_LQ]
        subs r0, r0, r8
        str r0, [r12, #P_LQ]
pl_nleft:
        ldrb r0, [r4, #176]    @ below: empty, a liberty; a stone, its
        cmp r0, #0              @ group loses this one
        bne pl_sbelow
        add r12, r6, #11
        adds r1, #1
        add r2, r2, r12
        mla r3, r12, r12, r3
        b pl_nbelow
pl_sbelow:
        cmp r0, #3
        beq pl_nbelow
        ldrh r12, [r4, #176 + P_GID]
        add r12, r12, r10
        ldrh r0, [r12, #P_LC]
        subs r0, #1
        strh r0, [r12, #P_LC]
        ldrh r0, [r12, #P_LS]
        subs r0, r0, r6
        strh r0, [r12, #P_LS]
        ldr r0, [r12, #P_LQ]
        subs r0, r0, r8
        str r0, [r12, #P_LQ]
pl_nbelow:
        ldrb r0, [r4, #-176]    @ above: empty, a liberty; a stone, its
        cmp r0, #0              @ group loses this one
        bne pl_sabove
        sub r12, r6, #11
        adds r1, #1
        add r2, r2, r12
        mla r3, r12, r12, r3
        b pl_nabove
pl_sabove:
        cmp r0, #3
        beq pl_nabove
        ldrh r12, [r4, #-176 + P_GID]
        add r12, r12, r10
        ldrh r0, [r12, #P_LC]
        subs r0, #1
        strh r0, [r12, #P_LC]
        ldrh r0, [r12, #P_LS]
        subs r0, r0, r6
        strh r0, [r12, #P_LS]
        ldr r0, [r12, #P_LQ]
        subs r0, r0, r8
        str r0, [r12, #P_LQ]
pl_nabove:
        strh r1, [r4, #P_LC]
        strh r2, [r4, #P_LS]
        str r3, [r4, #P_LQ]
        ldrb r0, [r4, #16]    @ Our group right: joined
        cmp r0, r5
        bne pl_jright
        ldrh r2, [r4, #16 + P_GID]
        ldrh r3, [r4, #P_GID]
        cmp r2, r3
        it ne
        blne merge
pl_jright:
        ldrb r0, [r4, #-16]    @ Our group left: joined
        cmp r0, r5
        bne pl_jleft
        ldrh r2, [r4, #-16 + P_GID]
        ldrh r3, [r4, #P_GID]
        cmp r2, r3
        it ne
        blne merge
pl_jleft:
        ldrb r0, [r4, #176]    @ Our group below: joined
        cmp r0, r5
        bne pl_jbelow
        ldrh r2, [r4, #176 + P_GID]
        ldrh r3, [r4, #P_GID]
        cmp r2, r3
        it ne
        blne merge
pl_jbelow:
        ldrb r0, [r4, #-176]    @ Our group above: joined
        cmp r0, r5
        bne pl_jabove
        ldrh r2, [r4, #-176 + P_GID]
        ldrh r3, [r4, #P_GID]
        cmp r2, r3
        it ne
        blne merge
pl_jabove:
        ldrb r0, [r4, #16]    @ Theirs right, without liberties: captured
        cmp r0, r7
        bne pl_cright
        ldrh r0, [r4, #16 + P_GID]
        add r1, r10, r0
        ldrh r1, [r1, #P_LC]
        cmp r1, #0
        it eq
        bleq capture
pl_cright:
        ldrb r0, [r4, #-16]    @ Theirs left, without liberties: captured
        cmp r0, r7
        bne pl_cleft
        ldrh r0, [r4, #-16 + P_GID]
        add r1, r10, r0
        ldrh r1, [r1, #P_LC]
        cmp r1, #0
        it eq
        bleq capture
pl_cleft:
        ldrb r0, [r4, #176]    @ Theirs below, without liberties: captured
        cmp r0, r7
        bne pl_cbelow
        ldrh r0, [r4, #176 + P_GID]
        add r1, r10, r0
        ldrh r1, [r1, #P_LC]
        cmp r1, #0
        it eq
        bleq capture
pl_cbelow:
        ldrb r0, [r4, #-176]    @ Theirs above, without liberties: captured
        cmp r0, r7
        bne pl_cabove
        ldrh r0, [r4, #-176 + P_GID]
        add r1, r10, r0
        ldrh r1, [r1, #P_LC]
        cmp r1, #0
        it eq
        bleq capture
pl_cabove:
        cmp r9, #0
        beq pl_done
        cmp r5, #1
        ite eq
        addweq r1, r10, #S_CAPB
        addwne r1, r10, #S_CAPW
        ldr r0, [r1]
        add r0, r0, r9
        str r0, [r1]
        cmp r9, #1              @ Ko: one stone took one stone, and has
        bne pl_done             @ only that liberty
        ldrh r0, [r4, #P_GID]
        add r1, r10, r0
        ldrb r2, [r1, #P_SZ]
        ldrh r3, [r1, #P_LC]
        cmp r2, #1
        it eq
        cmpeq r3, #1
        itt eq
        ldreq r0, [r10, #S_ONE]
        streq r0, [r10, #S_KO]
pl_done:
        mov r0, r9
        pop {r4-r9, pc}

@ merge: r2, r3 = heads (offsets) of two groups of one colour: the smaller
@ joins the bigger (uses r0-r3, r12, lr)
merge:
        push {r4, r5, lr}
        add r0, r10, r2
        add r1, r10, r3
        ldrb r4, [r0, #P_SZ]
        ldrb r5, [r1, #P_SZ]
        cmp r4, r5
        bge mg_order
        mov r12, r0             @ r0, r2 = the bigger
        mov r0, r1
        mov r1, r12
        mov r2, r3
mg_order:
        add r4, r4, r5
        strb r4, [r0, #P_SZ]
        ldrh r4, [r0, #P_LC]
        ldrh r5, [r1, #P_LC]
        add r4, r4, r5
        strh r4, [r0, #P_LC]
        ldrh r4, [r0, #P_LS]
        ldrh r5, [r1, #P_LS]
        add r4, r4, r5
        strh r4, [r0, #P_LS]
        ldr r4, [r0, #P_LQ]
        ldr r5, [r1, #P_LQ]
        add r4, r4, r5
        str r4, [r0, #P_LQ]
        mov r12, r1             @ The new head for each stone of the smaller
mg_loop:
        strh r2, [r12, #P_GID]
        ldrh r4, [r12, #P_NXT]
        add r12, r10, r4
        cmp r12, r1
        bne mg_loop
        ldrh r4, [r0, #P_NXT]   @ The two rings become one
        ldrh r5, [r1, #P_NXT]
        strh r5, [r0, #P_NXT]
        strh r4, [r1, #P_NXT]
        pop {r4, r5, pc}

@ capture: r0 = head of a group of the other colour than r5: its stones
@ become empty points, liberties of the stones of r5 around; r9 counts them
@    r4 stone    r6 first one    r7 next    r8 p    lr p^2
capture:
        push {r4, r6-r8, lr}
        mov r6, r0
        add r4, r10, r0
cp_stone:
        ldrh r7, [r4, #P_NXT]
        sub r0, r4, r10
        str r0, [r10, #S_ONE]
        lsr r8, r0, #4
        mul lr, r8, r8
        movs r0, #0
        strb r0, [r4]
        ldr r0, [r10, #S_NEMP]
        strb r0, [r4, #P_EP]
        addw r1, r10, #EMPL
        strb r8, [r1, r0]
        adds r0, #1
        str r0, [r10, #S_NEMP]
        add r9, r9, #1
        ldrb r0, [r4, #16]
        cmp r0, r5
        bne cp_right
        ldrh r1, [r4, #16 + P_GID]
        add r1, r1, r10
        ldrh r0, [r1, #P_LC]
        adds r0, #1
        strh r0, [r1, #P_LC]
        ldrh r0, [r1, #P_LS]
        add r0, r0, r8
        strh r0, [r1, #P_LS]
        ldr r0, [r1, #P_LQ]
        add r0, r0, lr
        str r0, [r1, #P_LQ]
cp_right:
        ldrb r0, [r4, #-16]
        cmp r0, r5
        bne cp_left
        ldrh r1, [r4, #-16 + P_GID]
        add r1, r1, r10
        ldrh r0, [r1, #P_LC]
        adds r0, #1
        strh r0, [r1, #P_LC]
        ldrh r0, [r1, #P_LS]
        add r0, r0, r8
        strh r0, [r1, #P_LS]
        ldr r0, [r1, #P_LQ]
        add r0, r0, lr
        str r0, [r1, #P_LQ]
cp_left:
        ldrb r0, [r4, #176]
        cmp r0, r5
        bne cp_below
        ldrh r1, [r4, #176 + P_GID]
        add r1, r1, r10
        ldrh r0, [r1, #P_LC]
        adds r0, #1
        strh r0, [r1, #P_LC]
        ldrh r0, [r1, #P_LS]
        add r0, r0, r8
        strh r0, [r1, #P_LS]
        ldr r0, [r1, #P_LQ]
        add r0, r0, lr
        str r0, [r1, #P_LQ]
cp_below:
        ldrb r0, [r4, #-176]
        cmp r0, r5
        bne cp_above
        ldrh r1, [r4, #-176 + P_GID]
        add r1, r1, r10
        ldrh r0, [r1, #P_LC]
        adds r0, #1
        strh r0, [r1, #P_LC]
        ldrh r0, [r1, #P_LS]
        add r0, r0, r8
        strh r0, [r1, #P_LS]
        ldr r0, [r1, #P_LQ]
        add r0, r0, lr
        str r0, [r1, #P_LQ]
cp_above:
        add r4, r10, r7
        cmp r7, r6
        bne cp_stone
        pop {r4, r6-r8, pc}

@ legal: r0 = o (an empty point), r1 = colour -> r0 = 1 if it can be
@ played: not the ko point, and the stone has a liberty, joins a group
@ that has another one, or captures (keeps r1; uses r2, r3, r12)
legal:
        ldr r2, [r10, #S_KO]
        cmp r0, r2
        beq le_no
        add r0, r0, r10
        ldrb r2, [r0, #16]
        cmp r2, #0
        beq le_yes
        ldrb r2, [r0, #-16]
        cmp r2, #0
        beq le_yes
        ldrb r2, [r0, #176]
        cmp r2, #0
        beq le_yes
        ldrb r2, [r0, #-176]
        cmp r2, #0
        beq le_yes
        ldrb r2, [r0, #16]
        cmp r2, #3
        beq le_right
        ldrh r3, [r0, #16 + P_GID]
        add r3, r3, r10
        ldrh r12, [r3, #P_LC]
        push {r4}
        ldr r4, [r3, #P_LQ]
        mul r12, r12, r4
        pop {r4}
        ldrh r3, [r3, #P_LS]
        mls r12, r3, r3, r12    @ (0 in atari)
        cmp r12, #0             @ Ours and not in atari, or theirs and in
        ite eq                  @ atari
        moveq r3, #0
        movne r3, #1
        cmp r2, r1
        it ne
        eorne r3, r3, #1
        cmp r3, #0
        bne le_yes
le_right:
        ldrb r2, [r0, #-16]
        cmp r2, #3
        beq le_left
        ldrh r3, [r0, #-16 + P_GID]
        add r3, r3, r10
        ldrh r12, [r3, #P_LC]
        push {r4}
        ldr r4, [r3, #P_LQ]
        mul r12, r12, r4
        pop {r4}
        ldrh r3, [r3, #P_LS]
        mls r12, r3, r3, r12    @ (0 in atari)
        cmp r12, #0             @ Ours and not in atari, or theirs and in
        ite eq                  @ atari
        moveq r3, #0
        movne r3, #1
        cmp r2, r1
        it ne
        eorne r3, r3, #1
        cmp r3, #0
        bne le_yes
le_left:
        ldrb r2, [r0, #176]
        cmp r2, #3
        beq le_below
        ldrh r3, [r0, #176 + P_GID]
        add r3, r3, r10
        ldrh r12, [r3, #P_LC]
        push {r4}
        ldr r4, [r3, #P_LQ]
        mul r12, r12, r4
        pop {r4}
        ldrh r3, [r3, #P_LS]
        mls r12, r3, r3, r12    @ (0 in atari)
        cmp r12, #0             @ Ours and not in atari, or theirs and in
        ite eq                  @ atari
        moveq r3, #0
        movne r3, #1
        cmp r2, r1
        it ne
        eorne r3, r3, #1
        cmp r3, #0
        bne le_yes
le_below:
        ldrb r2, [r0, #-176]
        cmp r2, #3
        beq le_above
        ldrh r3, [r0, #-176 + P_GID]
        add r3, r3, r10
        ldrh r12, [r3, #P_LC]
        push {r4}
        ldr r4, [r3, #P_LQ]
        mul r12, r12, r4
        pop {r4}
        ldrh r3, [r3, #P_LS]
        mls r12, r3, r3, r12    @ (0 in atari)
        cmp r12, #0             @ Ours and not in atari, or theirs and in
        ite eq                  @ atari
        moveq r3, #0
        movne r3, #1
        cmp r2, r1
        it ne
        eorne r3, r3, #1
        cmp r3, #0
        bne le_yes
le_above:
le_no:
        movs r0, #0
        bx lr
le_yes:
        movs r0, #1
        bx lr

@ is_eye: r0 = o (an empty point), r1 = colour -> r0 = 1 if it is an eye of
@ that colour: only its stones beside it, and at most one of the other's
@ on the corners (none on the edge) (keeps r1; uses r2, r3)
is_eye:
        add r0, r0, r10
        ldrb r2, [r0, #16]
        cmp r2, r1
        it ne
        cmpne r2, #3
        bne le_no
        ldrb r2, [r0, #-16]
        cmp r2, r1
        it ne
        cmpne r2, #3
        bne le_no
        ldrb r2, [r0, #176]
        cmp r2, r1
        it ne
        cmpne r2, #3
        bne le_no
        ldrb r2, [r0, #-176]
        cmp r2, r1
        it ne
        cmpne r2, #3
        bne le_no
        movs r3, #0             @ Bad corners + 4 x (the edge seen)
        rsb r12, r1, #3
        ldrb r2, [r0, #160]
        cmp r2, r12
        it eq
        addeq r3, r3, #1
        cmp r2, #3
        it eq
        orreq r3, r3, #8
        ldrb r2, [r0, #-160]
        cmp r2, r12
        it eq
        addeq r3, r3, #1
        cmp r2, #3
        it eq
        orreq r3, r3, #8
        ldrb r2, [r0, #192]
        cmp r2, r12
        it eq
        addeq r3, r3, #1
        cmp r2, #3
        it eq
        orreq r3, r3, #8
        ldrb r2, [r0, #-192]
        cmp r2, r12
        it eq
        addeq r3, r3, #1
        cmp r2, #3
        it eq
        orreq r3, r3, #8
        lsr r2, r3, #3
        and r3, r3, #7
        add r3, r3, r2
        cmp r3, #2
        blt le_yes
        b le_no

@ atari_point: r0 = o of a stone -> r0 = the only liberty of its group (o),
@ 0 if it has more (uses r1-r3)
atari_point:
        add r0, r0, r10
        ldrh r0, [r0, #P_GID]
        add r0, r0, r10
        ldrh r1, [r0, #P_LC]
        ldrh r2, [r0, #P_LS]
        ldr r3, [r0, #P_LQ]
        mul r3, r3, r1
        mls r3, r2, r2, r3
        cmp r3, #0
        itte eq
        udiveq r0, r2, r1
        lsleq r0, r0, #4
        movne r0, #0
        bx lr

@ empties_at: r0 = o -> r0 = empty points beside it (uses r1, r2)
empties_at:
        add r1, r10, r0
        movs r0, #0
        ldrb r2, [r1, #16]
        cmp r2, #0
        it eq
        addeq r0, r0, #1
        ldrb r2, [r1, #-16]
        cmp r2, #0
        it eq
        addeq r0, r0, #1
        ldrb r2, [r1, #176]
        cmp r2, #0
        it eq
        addeq r0, r0, #1
        ldrb r2, [r1, #-176]
        cmp r2, #0
        it eq
        addeq r0, r0, #1
        bx lr

@ ----------------------------------------------------------------------------
@  playout: r0 = colour to move, r10 = a state (used up): a game of quick
@  moves to the end -> r0 = 1 if Black wins, 2 if White does
@  A move: 1. take the stones just played if they are in atari; 2. save a
@  group that the last move put in atari, if that gives it air; 3. one of
@  the good shapes (make_patterns) around the last move; 4. at random,
@  anywhere legal but in our own eyes; 5. pass.
@  AMAF gets, for each point, who played there first (if nobody did yet);
@  OWN counts who has it at the end.
@    r4 colour    r5 moves left    r6 move    r7, r8 scratch
@ ----------------------------------------------------------------------------
playout:
        push {r4-r8, lr}
        mov r4, r0
        movs r5, #200
po_move:
        ldr r6, [r10, #S_LASTP]
        cmp r6, #0
        beq po_random
        mov r0, r6              @ 1. Stones just played, in atari?
        bl atari_point
        cmp r0, #0
        beq po_save
        mov r7, r0
        mov r1, r4
        bl legal
        cmp r0, #0
        beq po_save
        mov r6, r7
        b po_play
po_save:                        @ 2. Our groups beside them
        add r1, r10, r6
        ldrb r0, [r1, #16]
        cmp r0, r4
        bne po_vright
        add r0, r6, #16
        bl po_try
        cmp r0, #0
        bne po_found
po_vright:
        add r1, r10, r6
        ldrb r0, [r1, #-16]
        cmp r0, r4
        bne po_vleft
        sub r0, r6, #16
        bl po_try
        cmp r0, #0
        bne po_found
po_vleft:
        add r1, r10, r6
        ldrb r0, [r1, #176]
        cmp r0, r4
        bne po_vbelow
        add r0, r6, #176
        bl po_try
        cmp r0, #0
        bne po_found
po_vbelow:
        add r1, r10, r6
        ldrb r0, [r1, #-176]
        cmp r0, r4
        bne po_vabove
        sub r0, r6, #176
        bl po_try
        cmp r0, #0
        bne po_found
po_vabove:
        bl po_shape             @ 3. A good shape beside the last move
        cmp r0, #0
        bne po_found
po_random:                      @ 4. From a random place in the list on
        ldr r7, [r10, #S_NEMP]
        cmp r7, #0
        beq po_pass
        bl rnd
        umull r1, r8, r0, r7    @ r8 = 0 .. r7 - 1
po_try1:
        addw r0, r10, #EMPL
        ldrb r6, [r0, r8]
        lsl r6, r6, #4
        mov r0, r6
        mov r1, r4
        bl is_eye
        cmp r0, #0
        bne po_no
        mov r0, r6
        bl legal
        cmp r0, #0
        beq po_no
        bl empties_at6          @ (a stone without air: 1 time in 4)
        cmp r0, #2
        bge po_play
        mov r0, r6
        bl gives_air
        cmp r0, #0
        bne po_play
        ldr r0, [r11, #U_RND]
        tst r0, #0x300
        beq po_play
po_no:
        add r8, r8, #1
        ldr r0, [r10, #S_NEMP]
        cmp r8, r0
        it ge
        movge r8, #0
        subs r7, #1
        bne po_try1
po_pass:                        @ 5. Pass: the end after two
        movs r0, #0
        str r0, [r10, #S_LASTP]
        str r0, [r10, #S_KO]
        ldr r0, [r10, #S_PASSES]
        adds r0, #1
        str r0, [r10, #S_PASSES]
        cmp r0, #2
        bge po_end
        b po_next
po_found:
        mov r6, r0
po_play:
        ldr r1, [r11, #U_AMAF]
        lsr r0, r6, #4
        ldrb r2, [r1, r0]
        cmp r2, #0
        it eq
        strbeq r4, [r1, r0]
        mov r0, r6
        mov r1, r4
        bl play
po_next:
        rsb r4, r4, #3
        subs r5, #1
        bne po_move
po_end:
        bl count_area
        cmp r0, #KOMI_LESS      @ Black - White > komi?
        ite gt
        movgt r0, #1
        movle r0, #2
        pop {r4-r8, pc}

@ empties_at6: empties_at with r0 = r6
empties_at6:
        mov r0, r6
        b empties_at

@ shape_at: r0 = o, an empty point -> r0 = 1 if what is around it is one of
@ the shapes (uses r1-r3)
shape_at:
        add r0, r0, r10
        ldrb r1, [r0, #-192]
        ldrb r2, [r0, #-176]
        orr r1, r1, r2, lsl #2
        ldrb r2, [r0, #-160]
        orr r1, r1, r2, lsl #4
        ldrb r2, [r0, #-16]
        orr r1, r1, r2, lsl #6
        ldrb r2, [r0, #16]
        orr r1, r1, r2, lsl #8
        ldrb r2, [r0, #160]
        orr r1, r1, r2, lsl #10
        ldrb r2, [r0, #176]
        orr r1, r1, r2, lsl #12
        ldrb r2, [r0, #192]
        orr r1, r1, r2, lsl #14
        ldr r0, [r11, #U_PATTAB]
        lsr r2, r1, #3
        ldrb r0, [r0, r2]
        and r1, r1, #7
        lsr r0, r0, r1
        and r0, r0, #1
        bx lr

@ po_shape: r6 = the last move, r4 = colour -> r0 = a point beside it with a
@ good shape, legal and with air; 0 if there is none. From a random one of
@ the 8 on.
@    r5 left    r7 which    r8 the point
po_shape:
        push {r5, r7, r8, lr}
        bl rnd
        and r7, r0, #7
        movs r5, #8
ph_loop:
        ldr r1, =AROUND
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldrsh r0, [r1, r7, lsl #1]
        add r8, r6, r0
        ldrb r1, [r10, r8]
        cmp r1, #0
        bne ph_next
        mov r0, r8
        bl shape_at
        cmp r0, #0
        beq ph_next
        mov r0, r8
        mov r1, r4
        bl legal
        cmp r0, #0
        beq ph_next
        mov r0, r8
        bl gives_air
        cmp r0, #0
        beq ph_next
        mov r0, r8
        pop {r5, r7, r8, pc}
ph_next:
        adds r7, #1
        and r7, r7, #7
        subs r5, #1
        bne ph_loop
        movs r0, #0
        pop {r5, r7, r8, pc}
        .ltorg
AROUND: .hword -192, -176, -160, -16, 16, 160, 176, 192

@ make_patterns: the table U_PATTAB: a bit for each of the 65536 ways the 8
@ points around one can be (2 bits each: its colour), 1 for the shapes
@ of PATS. A shape is a word, 4 bits for each of the 8 points: the
@ colours it can have. All the ways it allows are gone through.
@    r4 shape    r5 left    r6 table    r7 way (16 bits)
make_patterns:
        push {r4-r8, lr}
        ldr r6, [r11, #U_PATTAB]
        movs r0, #0
        mov r1, #8192
mk_clear:
        subs r1, #4
        str r0, [r6, r1]
        bne mk_clear
        ldr r8, =PATS
        ldr r0, [r11, #U_BASE]
        add r8, r0
        movs r5, #NPATS
mk_shape:
        ldr r4, [r8], #4
        movs r7, #0
        movs r3, #0
        bl mk_cell
        subs r5, #1
        bne mk_shape
        pop {r4-r8, pc}
@ mk_cell: the ways for the points from number r3 on, given r7 before
mk_cell:
        cmp r3, #8
        beq mk_set
        push {r3, r7, lr}
        movs r2, #0             @ r2 = colour
mk_col:
        ldr r3, [sp]
        lsl r0, r3, #2
        lsr r0, r4, r0
        lsr r0, r0, r2
        tst r0, #1
        beq mk_next
        ldr r7, [sp, #4]
        lsl r0, r3, #1
        lsl r0, r2, r0
        orr r7, r7, r0
        adds r3, #1
        push {r2}
        bl mk_cell
        pop {r2}
mk_next:
        adds r2, #1
        cmp r2, #4
        blt mk_col
        pop {r3, r7, pc}
mk_set:
        lsr r0, r7, #3
        ldrb r1, [r6, r0]
        and r12, r7, #7
        movs r2, #1
        lsl r2, r2, r12
        orr r1, r1, r2
        strb r1, [r6, r0]
        bx lr

@ po_try: r0 = one of our stones: if its group is in atari and playing its
@ liberty gives it two at least -> r0 = that point, else 0
po_try:
        push {r7, lr}
        bl atari_point
        cmp r0, #0
        beq pt_done
        mov r7, r0
        mov r1, r4
        bl legal
        cmp r0, #0
        beq pt_done
        mov r0, r7
        bl gives_air
        cmp r0, #0
        it ne
        movne r0, r7
pt_done:
        pop {r7, pc}

@ gives_air: r0 = o, r4 = colour: a stone there has two empty points beside
@ it, or joins a group with more than one liberty and has one
@ -> r0 = 1 or 0
gives_air:
        push {r5, r6, lr}
        mov r5, r0
        bl empties_at
        cmp r0, #2
        bge ga_yes
        mov r6, r0
        add r1, r10, r5
        ldrb r0, [r1, #16]
        cmp r0, r4
        bne ga_right
        add r0, r5, #16
        bl atari_point
        cmp r0, #0
        beq ga_yes
ga_right:
        add r1, r10, r5
        ldrb r0, [r1, #-16]
        cmp r0, r4
        bne ga_left
        sub r0, r5, #16
        bl atari_point
        cmp r0, #0
        beq ga_yes
ga_left:
        add r1, r10, r5
        ldrb r0, [r1, #176]
        cmp r0, r4
        bne ga_below
        add r0, r5, #176
        bl atari_point
        cmp r0, #0
        beq ga_yes
ga_below:
        add r1, r10, r5
        ldrb r0, [r1, #-176]
        cmp r0, r4
        bne ga_above
        sub r0, r5, #176
        bl atari_point
        cmp r0, #0
        beq ga_yes
ga_above:
        movs r0, #0
        pop {r5, r6, pc}
ga_yes:
        movs r0, #1
        pop {r5, r6, pc}

@ count_area: -> r0 = points of Black (stones and the empty points only
@ Black touches) - points of White; OWN[p] += 1 for Black, -= 1 for White
@    r4 entry    r5 p    r6 difference    r7 OWN
count_area:
        push {r4-r7, lr}
        add r4, r10, #12 * 16
        movs r5, #12
        movs r6, #0
        ldr r7, [r11, #U_OWN]
ca_point:
        ldrb r0, [r4]
        cmp r0, #3
        beq ca_next
        cmp r0, #0
        bne ca_owner
        ldrb r0, [r4, #16]      @ Who touches it: 1, 2, or 3 for both (or
        ldrb r1, [r4, #-16]     @ the border, taken out first)
        cmp r0, #3
        it eq
        moveq r0, #0
        cmp r1, #3
        it ne
        orrne r0, r0, r1
        ldrb r1, [r4, #176]
        cmp r1, #3
        it ne
        orrne r0, r0, r1
        ldrb r1, [r4, #-176]
        cmp r1, #3
        it ne
        orrne r0, r0, r1
ca_owner:
        ldrsh r1, [r7, r5, lsl #1]
        cmp r0, #1
        itt eq
        addeq r6, r6, #1
        addeq r1, r1, #1
        cmp r0, #2
        itt eq
        subeq r6, r6, #1
        subeq r1, r1, #1
        strh r1, [r7, r5, lsl #1]
ca_next:
        adds r4, #16
        adds r5, #1
        cmp r5, #109
        blt ca_point
        mov r0, r6
        pop {r4-r7, pc}
        .ltorg
