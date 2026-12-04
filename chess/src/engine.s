@ ============================================================================
@  Engine (from chess.s)
@ ============================================================================
@ ----------------------------------------------------------------------------
@  search: r0 depth, r1 alpha, r2 beta, r3 ply -> r0 score (side to move)
@  depth <= 0 is the quiescence search (captures and promotions only)
@  Locals: [sp] list start, [sp+4] legal count, [sp+8] move, [sp+12] undo,
@          [sp+16] score, [sp+20] no more captures to pick
@ ----------------------------------------------------------------------------
search:
        push {r4-r8, r10, lr}
        sub sp, sp, #24
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        ldr r0, [r11, #NODES]
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22
        bne s_noint
        bl poll
s_noint:
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_ret0
        cmp r4, #0
        bgt s_full
        bl eval
        cmp r0, r6
        blt s_q1
        mov r5, r6
        b s_ret
s_q1:
        cmp r0, r5
        ble s_q2
        mov r5, r0
s_q2:
        cmp r7, #MAXPLY
        bge s_ret
        movs r1, #1
        b s_gen
s_full:
        movs r1, #0
s_gen:
        ldr r0, [r11, #MSP]
        str r0, [sp]
        mov r8, r0
        bl gen
        mov r10, r0
        str r10, [r11, #MSP]
        movs r0, #0
        str r0, [sp, #4]
        str r0, [sp, #12]
        str r0, [sp, #20]
        cmp r7, #0
        bne s_loop
        ldr r1, [r11, #BEST]
        mov r0, r8
s_rf:
        cmp r0, r10
        bhs s_loop
        ldrh r2, [r0]
        cmp r2, r1
        beq s_rfswap
        adds r0, #2
        b s_rf
s_rfswap:
        ldrh r3, [r8]
        strh r2, [r8]
        strh r3, [r0]
        movs r0, #1
        str r0, [sp, #12]
s_loop:
        cmp r8, r10
        bhs s_end
        ldr r0, [sp, #20]
        cmp r0, #0
        bne s_take
        cmp r7, #0
        bne s_pick
        ldr r0, [sp]
        cmp r0, r8
        bne s_pick
        ldr r0, [sp, #12]
        cmp r0, #1
        beq s_take
s_pick:
        mov r0, r8
        movs r1, #0
        mov r2, r8
s_pk:
        cmp r0, r10
        bhs s_pkd
        ldrh r3, [r0]
        lsr r12, r3, #7
        ldrb r12, [r11, r12]
        and r12, r12, #7
        lsl r12, r12, #4
        and lr, r3, #0x7F
        ldrb lr, [r11, lr]
        and lr, lr, #7
        sub r12, r12, lr
        cmp r12, r1
        ble s_pkn
        mov r1, r12
        mov r2, r0
s_pkn:
        adds r0, #2
        b s_pk
s_pkd:
        cmp r1, #0
        bne s_pks
        movs r0, #1
        str r0, [sp, #20]
        b s_take
s_pks:
        ldrh r0, [r2]
        ldrh r1, [r8]
        strh r0, [r8]
        strh r1, [r2]
s_take:
        ldrh r0, [r8]
        add r8, r8, #2
        str r0, [sp, #8]
        bl make
        str r0, [sp, #12]
        bl illegal_check
        cmp r0, #0
        bne s_illegal
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        sub r0, r4, #1
        rsbs r1, r6, #0
        rsbs r2, r5, #0
        add r3, r7, #1
        bl search
        rsbs r0, r0, #0
        str r0, [sp, #16]
        ldr r0, [sp, #8]
        ldr r1, [sp, #12]
        bl unmake
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_end
        ldr r0, [sp, #16]
        cmp r0, r5
        ble s_loop
        mov r5, r0
        cmp r7, #0
        bne s_nb
        ldr r1, [sp, #8]
        str r1, [r11, #BEST]
s_nb:
        cmp r5, r6
        blt s_loop
        b s_end
s_illegal:
        ldr r0, [sp, #8]
        ldr r1, [sp, #12]
        bl unmake
        b s_loop
s_end:
        ldr r0, [sp]
        str r0, [r11, #MSP]
        cmp r4, #0
        ble s_ret
        ldr r0, [sp, #4]
        cmp r0, #0
        bne s_ret
        bl in_check
        cmp r0, #0
        beq s_ret0
        ldr r5, =-MATE
        add r5, r5, r7
        b s_ret
s_ret0:
        movs r5, #0
s_ret:
        mov r0, r5
        add sp, sp, #24
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  status: -> r0 status of the side to move (0 ok, 1 check, 2 mate, 3 stale)
@ ----------------------------------------------------------------------------
status:
        push {r4-r8, lr}
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        movs r6, #0
st_loop:
        cmp r4, r5
        bhs st_done
        ldrh r7, [r4]
        adds r4, #2
        mov r0, r7
        bl make
        mov r8, r0
        bl illegal_check
        cmp r0, #0
        bne st_un
        adds r6, #1
st_un:
        mov r0, r7
        mov r1, r8
        bl unmake
        cmp r6, #0
        beq st_loop
st_done:
        bl in_check
        cmp r6, #0
        bne st_ret
        cmp r0, #0
        beq st_stale
        movs r0, #2
        b st_ret
st_stale:
        movs r0, #3
st_ret:
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  illegal_check: r0 = 1 if the side that just moved left its king attacked
@  in_check:      r0 = 1 if the side to move is in check
@ ----------------------------------------------------------------------------
illegal_check:
        push {r4, lr}
        ldrb r1, [r11, #SIDE]
        eor r2, r1, #8
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

in_check:
        push {r4, lr}
        ldrb r2, [r11, #SIDE]
        eor r1, r2, #8
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  attacked: r0 square, r1 attacking colour (0 or 8) -> r0 = 1 if attacked
@ ----------------------------------------------------------------------------
attacked:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        cmp r5, #0
        bne at_pb
        add r2, r4, #15
        add r3, r4, #17
        movs r6, #1
        b at_p
at_pb:
        sub r2, r4, #15
        sub r3, r4, #17
        movs r6, #9
at_p:
        tst r2, #0x88
        bne at_p2
        ldrb r0, [r11, r2]
        cmp r0, r6
        beq at_yes
at_p2:
        tst r3, #0x88
        bne at_n
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_n:
        adr r1, ndirs
        movs r2, #8
        orr r6, r5, #2
at_nl:
        ldrsb r3, [r1], #1
        add r3, r3, r4
        tst r3, #0x88
        bne at_nn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_nn:
        subs r2, #1
        bne at_nl
        adr r1, dirs
        movs r2, #8
        orr r6, r5, #6
at_kl:
        ldrsb r3, [r1], #1
        add r3, r3, r4
        tst r3, #0x88
        bne at_kn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_kn:
        subs r2, #1
        bne at_kl
        adr r1, dirs
        movs r2, #8
        orr r7, r5, #5
at_sl:
        ldrsb lr, [r1], #1
        orr r6, r5, #3
        cmp r2, #4
        bgt at_s0
        orr r6, r5, #4
at_s0:
        mov r3, r4
at_sr:
        add r3, r3, lr
        tst r3, #0x88
        bne at_sn
        ldrb r0, [r11, r3]
        cmp r0, #0
        beq at_sr
        cmp r0, r6
        beq at_yes
        cmp r0, r7
        beq at_yes
at_sn:
        subs r2, #1
        bne at_sl
        movs r0, #0
        pop {r4-r7, pc}
at_yes:
        movs r0, #1
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  gen: r0 output pointer, r1 = 1 for captures and promotions only
@       -> r0 end of the list. Moves are pseudo-legal.
@ ----------------------------------------------------------------------------
gen:
        push {r4-r8, r10, lr}
        mov r4, r0
        mov r10, r1
        ldrb r6, [r11, #SIDE]
        movs r5, #0
g_sq:
        tst r5, #0x88
        beq g_on
        adds r5, #8
        cmp r5, #128
        bhs g_done
g_on:
        add r0, r11, #MLIMIT
        cmp r4, r0
        bhs g_done
        ldrb r7, [r11, r5]
        cmp r7, #0
        beq g_next
        and r0, r7, #8
        cmp r0, r6
        bne g_next
        and r8, r7, #7
        cmp r8, #1
        beq g_pawn
        cmp r8, #2
        beq g_knight
        cmp r8, #6
        beq g_king
        adr r1, dirs
        movs r3, #1
        movs r2, #4
        cmp r8, #3
        beq g_dir
        cmp r8, #5
        bne g_rook
        movs r2, #8
        b g_dir
g_rook:
        adds r1, #4
        b g_dir
g_knight:
        adr r1, ndirs
        movs r2, #8
        movs r3, #0
        b g_dir
g_king:
        adr r1, dirs
        movs r2, #8
        movs r3, #0
g_dir:
        ldrsb lr, [r1], #1
        mov r12, r5
g_ray:
        add r12, r12, lr
        tst r12, #0x88
        bne g_dnext
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_empty
        and r0, r0, #8
        cmp r0, r6
        beq g_dnext
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_dnext
g_empty:
        cmp r10, #0
        bne g_e2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_e2:
        cmp r3, #0
        bne g_ray
g_dnext:
        subs r2, #1
        bne g_dir
        cmp r8, #6
        beq g_castle
g_next:
        adds r5, #1
        cmp r5, #128
        blo g_sq
g_done:
        mov r0, r4
        pop {r4-r8, r10, pc}

@ Castling: r8 = home row base (0x70 white, 0x00 black), r7 = rights
g_castle:
        cmp r10, #0
        bne g_next
        ldrb r7, [r11, #CASTLE]
        mov r8, #0x70
        cmp r6, #0
        beq g_cw
        mov r8, #0
        lsr r7, r7, #2
g_cw:
        ands r7, r7, #3
        beq g_next
        add r0, r8, #4
        cmp r5, r0
        bne g_next
        mov r0, r5
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        tst r7, #1
        beq g_cq
        add r0, r11, r8
        ldrb r1, [r0, #5]
        ldrb r2, [r0, #6]
        orrs r1, r1, r2
        bne g_cq
        add r0, r8, #5
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_cq
        add r0, r8, #6
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
g_cq:
        tst r7, #2
        beq g_next
        add r0, r11, r8
        ldrb r1, [r0, #3]
        ldrb r2, [r0, #2]
        orrs r1, r1, r2
        ldrb r2, [r0, #1]
        orrs r1, r1, r2
        bne g_next
        add r0, r8, #3
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        add r0, r8, #2
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
        b g_next

@ Pawns: r1 = forward step, r2 = start row
g_pawn:
        cmp r6, #0
        bne g_pb
        movs r1, #0
        subs r1, #16
        movs r2, #6
        b g_p0
g_pb:
        movs r1, #16
        movs r2, #1
g_p0:
        add r12, r5, r1
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap
        lsr r3, r12, #4
        cmp r3, #0
        beq g_ppro
        cmp r3, #7
        beq g_ppro
        cmp r10, #0
        bne g_pcap
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        lsr r3, r5, #4
        cmp r3, r2
        bne g_pcap
        add r12, r12, r1
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pcap
g_ppro:
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pcap:
        add r12, r5, r1
        sub r12, r12, #1
        movs r3, #2
g_pc1:
        tst r12, #0x88
        bne g_pc2
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_pep
        and r0, r0, #8
        cmp r0, r6
        beq g_pc2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pc2
g_pep:
        ldrb r0, [r11, #EPSQ]
        cmp r0, r12
        bne g_pc2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pc2:
        add r12, r12, #2
        subs r3, #1
        bne g_pc1
        b g_next

@ ----------------------------------------------------------------------------
@  make: r0 move -> r0 undo = captured | castle<<8 | ep<<16 | kind<<24
@  kind: 0 normal, 1 en passant, 2 castling, 3 promotion
@ ----------------------------------------------------------------------------
make:
        push {r4-r8, lr}
        and r1, r0, #0x7F
        lsr r2, r0, #7
        ldrb r3, [r11, r1]
        ldrb r4, [r11, r2]
        ldrb r5, [r11, #CASTLE]
        ldrb r6, [r11, #EPSQ]
        orr r7, r4, r5, lsl #8
        orr r7, r7, r6, lsl #16
        strb r3, [r11, r2]
        movs r0, #0
        strb r0, [r11, r1]
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
        and r0, r3, #7
        cmp r0, #1
        bne mk_np
        sub r0, r2, r1
        cmp r0, #32
        beq mk_dbl
        cmn r0, #32
        beq mk_dbl
        cmp r2, r6
        bne mk_promo
        cmp r4, #0
        bne mk_promo
        and r0, r1, #0x70
        and r12, r2, #0x0F
        orr r0, r0, r12
        ldrb r12, [r11, r0]
        orr r7, r7, r12
        movs r12, #0
        strb r12, [r11, r0]
        orr r7, r7, #0x01000000
        b mk_rights
mk_dbl:
        add r0, r1, r2
        lsr r0, r0, #1
        strb r0, [r11, #EPSQ]
        b mk_rights
mk_promo:
        lsr r0, r2, #4
        cmp r0, #0
        beq mk_pq
        cmp r0, #7
        bne mk_rights
mk_pq:
        and r0, r3, #8
        orr r0, r0, #5
        strb r0, [r11, r2]
        orr r7, r7, #0x03000000
        b mk_rights
mk_np:
        cmp r0, #6
        bne mk_rights
        and r0, r3, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
        sub r0, r2, r1
        cmp r0, #2
        beq mk_ck
        cmn r0, #2
        bne mk_rights
        sub r0, r1, #4
        sub r12, r1, #1
        b mk_cr
mk_ck:
        add r0, r1, #3
        add r12, r1, #1
mk_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
        orr r7, r7, #0x02000000
mk_rights:
        cmp r5, #0
        beq mk_side
        adr r0, ctab
        movs r3, #6
mk_rl:
        ldrb r12, [r0], #1
        ldrb lr, [r0], #1
        cmp r12, r1
        beq mk_rc
        cmp r12, r2
        bne mk_rn
mk_rc:
        bic r5, r5, lr
mk_rn:
        subs r3, #1
        bne mk_rl
        strb r5, [r11, #CASTLE]
mk_side:
        ldrb r0, [r11, #SIDE]
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        mov r0, r7
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  unmake: r0 move, r1 undo
@ ----------------------------------------------------------------------------
unmake:
        push {r4-r6, lr}
        and r2, r0, #0x7F
        lsr r3, r0, #7
        ldrb r4, [r11, r3]
        lsr r5, r1, #24
        cmp r5, #3
        bne um_1
        and r4, r4, #8
        orr r4, r4, #1
um_1:
        strb r4, [r11, r2]
        and r6, r1, #0xFF
        cmp r5, #1
        bne um_2
        movs r0, #0
        strb r0, [r11, r3]
        and r0, r2, #0x70
        and r12, r3, #0x0F
        orr r0, r0, r12
        strb r6, [r11, r0]
        b um_3
um_2:
        strb r6, [r11, r3]
        cmp r5, #2
        bne um_3
        sub r0, r3, r2
        cmp r0, #2
        bne um_cq
        add r0, r2, #1
        add r12, r2, #3
        b um_cr
um_cq:
        sub r0, r2, #1
        sub r12, r2, #4
um_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
um_3:
        and r0, r4, #7
        cmp r0, #6
        bne um_4
        and r0, r4, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
um_4:
        lsr r0, r1, #8
        strb r0, [r11, #CASTLE]
        lsr r0, r1, #16
        strb r0, [r11, #EPSQ]
        ldrb r0, [r11, #SIDE]
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  eval: -> r0 material + piece-square score for the side to move
@ ----------------------------------------------------------------------------
eval:
        push {r4-r7, lr}
        movs r4, #0
        adr r5, pst
        adr r6, pval
        movs r1, #0
ev_l:
        tst r1, #0x88
        beq ev_on
        adds r1, #8
        cmp r1, #128
        bhs ev_done
ev_on:
        ldrb r2, [r11, r1]
        cmp r2, #0
        beq ev_n
        and r3, r2, #7
        lsr r7, r1, #1
        and r7, r7, #0x38
        and r0, r1, #7
        orr r7, r7, r0
        tst r2, #8
        beq ev_w
        eor r7, r7, #0x38
ev_w:
        sub r0, r3, #1
        add r12, r5, r0, lsl #6
        ldrsb r12, [r12, r7]
        lsl r0, r0, #1
        ldrh r0, [r6, r0]
        add r0, r0, r12
        tst r2, #8
        beq ev_add
        subs r4, r4, r0
        b ev_n
ev_add:
        adds r4, r4, r0
ev_n:
        adds r1, #1
        b ev_l
ev_done:
        ldrb r0, [r11, #SIDE]
        cmp r0, #0
        beq ev_r
        rsbs r4, r4, #0
ev_r:
        mov r0, r4
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  parse: position text -> board. r0 = 0 if OK
@ ----------------------------------------------------------------------------
parse:
        push {r4-r7, lr}
        add r4, r11, #TEXT
        movs r0, #0xFF
        strb r0, [r11, #KINGS]
        strb r0, [r11, #KINGS+1]
        movs r5, #0
pa_l:
        ldrb r0, [r4, r5]
        adr r1, pchars
        movs r2, #0
pa_f:
        ldrb r3, [r1, r2]
        cmp r3, #0
        beq pa_none
        cmp r3, r0
        beq pa_hit
        adds r2, #1
        b pa_f
pa_none:
        movs r6, #0
        b pa_put
pa_hit:
        adr r1, pcodes
        ldrb r6, [r1, r2]
pa_put:
        lsl r7, r5, #1
        and r7, r7, #0x70
        and r0, r5, #7
        orr r7, r7, r0
        strb r6, [r11, r7]
        and r0, r6, #7
        cmp r0, #6
        bne pa_nk
        and r0, r6, #8
        add r0, r11, r0, lsr #3
        strb r7, [r0, #KINGS]
pa_nk:
        adds r5, #1
        cmp r5, #64
        blo pa_l
        ldrb r0, [r4, #64]
        movs r1, #0
        cmp r0, #98
        bne pa_s
        movs r1, #8
pa_s:
        strb r1, [r11, #SIDE]
        movs r6, #0
        movs r5, #65
pa_c:
        ldrb r0, [r4, r5]
        cmp r0, #75
        bne pa_c1
        orr r6, r6, #1
pa_c1:
        cmp r0, #81
        bne pa_c2
        orr r6, r6, #2
pa_c2:
        cmp r0, #107
        bne pa_c3
        orr r6, r6, #4
pa_c3:
        cmp r0, #113
        bne pa_c4
        orr r6, r6, #8
pa_c4:
        adds r5, #1
        cmp r5, #69
        blo pa_c
        strb r6, [r11, #CASTLE]
        ldrb r0, [r4, #69]
        subs r0, #97
        cmp r0, #7
        bhi pa_noep
        ldrb r1, [r11, #SIDE]
        cmp r1, #0
        bne pa_epb
        adds r0, #0x20
        b pa_ep
pa_epb:
        adds r0, #0x50
pa_ep:
        strb r0, [r11, #EPSQ]
        b pa_k
pa_noep:
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
pa_k:
        movs r0, #1
        ldrb r1, [r11, #KINGS]
        cmp r1, #0xFF
        beq pa_ret
        ldrb r1, [r11, #KINGS+1]
        cmp r1, #0xFF
        beq pa_ret
        movs r0, #0
pa_ret:
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  Tables
@ ----------------------------------------------------------------------------
        .align 2
dirs:   .byte -17, -15, 15, 17, -16, -1, 1, 16
ndirs:  .byte -33, -31, -18, -14, 14, 18, 31, 33
ctab:   .byte 0x74, 3, 0x04, 12, 0x77, 1, 0x70, 2, 0x07, 4, 0x00, 8
pval:   .hword 100, 320, 330, 500, 900, 0
pchars: .byte 80, 78, 66, 82, 81, 75, 112, 110, 98, 114, 113, 107, 0
pcodes: .byte 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14
        .align 2
@ Piece-square tables, rank 8 first, from White's side
pst:
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte  50, 50, 50, 50, 50, 50, 50, 50
        .byte  10, 10, 20, 30, 30, 20, 10, 10
        .byte   5,  5, 10, 25, 25, 10,  5,  5
        .byte   0,  0,  0, 20, 20,  0,  0,  0
        .byte   5, -5,-10,  0,  0,-10, -5,  5
        .byte   5, 10, 10,-20,-20, 10, 10,  5
        .byte   0,  0,  0,  0,  0,  0,  0,  0

        .byte -50,-40,-30,-30,-30,-30,-40,-50
        .byte -40,-20,  0,  0,  0,  0,-20,-40
        .byte -30,  0, 10, 15, 15, 10,  0,-30
        .byte -30,  5, 15, 20, 20, 15,  5,-30
        .byte -30,  0, 15, 20, 20, 15,  0,-30
        .byte -30,  5, 10, 15, 15, 10,  5,-30
        .byte -40,-20,  0,  5,  5,  0,-20,-40
        .byte -50,-40,-30,-30,-30,-30,-40,-50

        .byte -20,-10,-10,-10,-10,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5, 10, 10,  5,  0,-10
        .byte -10,  5,  5, 10, 10,  5,  5,-10
        .byte -10,  0, 10, 10, 10, 10,  0,-10
        .byte -10, 10, 10, 10, 10, 10, 10,-10
        .byte -10,  5,  0,  0,  0,  0,  5,-10
        .byte -20,-10,-10,-10,-10,-10,-10,-20

        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte   5, 10, 10, 10, 10, 10, 10,  5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte   0,  0,  0,  5,  5,  0,  0,  0

        .byte -20,-10,-10, -5, -5,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5,  5,  5,  5,  0,-10
        .byte  -5,  0,  5,  5,  5,  5,  0, -5
        .byte   0,  0,  5,  5,  5,  5,  0, -5
        .byte -10,  5,  5,  5,  5,  5,  0,-10
        .byte -10,  0,  5,  0,  0,  0,  0,-10
        .byte -20,-10,-10, -5, -5,-10,-10,-20

        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -20,-30,-30,-40,-40,-30,-30,-20
        .byte -10,-20,-20,-20,-20,-20,-20,-10
        .byte  20, 20,  0,  0,  0,  0, 20, 20
        .byte  20, 30, 10,  0,  0, 10, 30, 20
        .ltorg
