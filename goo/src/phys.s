@ ============================================================================
@  The physics
@ ============================================================================
@  All routines take a blob in r10 and keep it.

@ ----------------------------------------------------------------------------
@  goo_step: one step of 1/60 s for everything: motion; then three passes
@  of the constraints of each blob, with the collisions between blobs
@  after the first and the last; then friction and bounce on the walls,
@  stickiness, merging.
@    r4 count    r5 pass
@ ----------------------------------------------------------------------------
goo_step:
        push {r4, r5, r10, r11, lr}
        ldr r0, [r11, #U_ANGLE] @ The stirrer turns
        ldr r1, [r11, #S_STIR]
        add r0, r0, r1
        ubfx r0, r0, #0, #10
        str r0, [r11, #U_ANGLE]
        bl apply_params
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
gs_move:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        it ne
        blne blob_move
        add r10, r10, #BSIZE
        subs r4, #1
        bne gs_move
        movs r0, #0             @ (kicks are given once)
        str r0, [r11, #V_KICKX]
        str r0, [r11, #V_KICKY]
        str r0, [r11, #V_BLAST]
        movs r5, #3
gs_pass:
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
gs_shape:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq gs_snext
        bl blob_edges
        bl blob_area
        bl blob_shape
        bl blob_ends
        bl blob_walls
gs_snext:
        add r10, r10, #BSIZE
        subs r4, #1
        bne gs_shape
        cmp r5, #2
        it ne
        blne collide_all
        subs r5, #1
        bne gs_pass
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
        movs r5, #0
gs_end:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq gs_enext
        bl blob_ends
        bl blob_walls           @ (collisions may have pushed it out)
        bl blob_contact
        bl blob_centre
        ldr r0, [r10, #B_ALIVE]
        add r5, r5, r0
gs_enext:
        add r10, r10, #BSIZE
        subs r4, #1
        bne gs_end
        str r5, [r11, #U_NALIVE]
        bl pairs
        pop {r4, r5, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  blob_move: gravity (less, or upwards, for a warm blob), kicks, motion
@    s16, s17 acceleration    s18, s19 mean speed    s20 viscosity
@    s21 damping    s22, s23 +-VMAX
@ ----------------------------------------------------------------------------
blob_move:
        push {r4, r5, lr}
        vldr s0, [r10, #B_RW]   @ The radius grows (or shrinks)
        vldr s1, [r10, #B_R]
        vsub.f32 s0, s0, s1
        vldr s2, [r11, #K_GROW]
        vmla.f32 s1, s0, s2
        vstr s1, [r10, #B_R]
        vldr s2, [r11, #K_LFAC]
        vmul.f32 s3, s1, s2
        vstr s3, [r10, #B_L0]
        vmul.f32 s3, s1, s1
        vldr s2, [r11, #K_AFAC]
        vmul.f32 s3, s3, s2
        vstr s3, [r10, #B_AW]
        vldr s0, [r10, #B_CY]   @ Temperature: warm at the bottom, cold at
        vldr s1, [r11, #K_INVH] @ the top; the blob follows slowly
        vmul.f32 s0, s0, s1
        vldr s1, [r10, #B_T]
        vsub.f32 s0, s0, s1
        vldr s2, [r11, #K_P003]
        vmla.f32 s1, s0, s2
        vstr s1, [r10, #B_T]
        vldr s2, [r11, #V_HEAT] @ Gravity x (1 - 2 heat T)
        vldr s3, [r11, #K_ONE]
        vmls.f32 s3, s1, s2
        vldr s16, [r11, #V_GX]
        vldr s17, [r11, #V_GY]
        vmul.f32 s16, s16, s3
        vmul.f32 s17, s17, s3
        vldr s0, [r11, #V_KICKX]
        vldr s1, [r11, #V_KICKY]
        vadd.f32 s16, s16, s0
        vadd.f32 s17, s17, s1
        ldr r0, [r11, #V_BLAST]
        cmp r0, #0
        beq bm_go
        vldr s0, [r10, #B_CX]   @ Away from the tank's centre
        vldr s1, [r11, #K_CX]
        vsub.f32 s0, s0, s1
        vldr s1, [r10, #B_CY]
        vldr s2, [r11, #K_CY]
        vsub.f32 s1, s1, s2
        bl unit_vec
        vldr s2, [r11, #V_BLAST]
        vmla.f32 s16, s0, s2
        vmla.f32 s17, s1, s2
bm_go:
        vldr s18, [r10, #B_VX]
        vldr s19, [r10, #B_VY]
        vldr s20, [r11, #V_VISC]
        vldr s21, [r11, #K_DAMP]
        vldr s22, [r11, #K_VMAX]
        vneg.f32 s23, s22
        mov r4, r10
        movs r5, #NP
bm_loop:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        vldr s2, [r4, #OX]
        vldr s3, [r4, #OY]
        vsub.f32 s2, s0, s2     @ Speed
        vsub.f32 s3, s1, s3
        vsub.f32 s4, s18, s2    @ Viscosity: towards the blob's mean speed
        vsub.f32 s5, s19, s3
        vmla.f32 s2, s4, s20
        vmla.f32 s3, s5, s20
        vmul.f32 s2, s2, s21
        vmul.f32 s3, s3, s21
        vadd.f32 s2, s2, s16
        vadd.f32 s3, s3, s17
        vcmp.f32 s2, s22
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s2, s22
        vcmp.f32 s2, s23
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s2, s23
        vcmp.f32 s3, s22
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s3, s22
        vcmp.f32 s3, s23
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s3, s23
        vstr s0, [r4, #OX]
        vstr s1, [r4, #OY]
        vadd.f32 s0, s0, s2
        vadd.f32 s1, s1, s3
        vstr s0, [r4, #PX]
        vstr s1, [r4, #PY]
        movs r0, #0             @ No wall touched yet
        str r0, [r4, #CNX]
        str r0, [r4, #CNY]
        adds r4, #4
        subs r5, #1
        bne bm_loop
        pop {r4, r5, pc}

@ unit_vec: s0, s1 = a vector -> its direction, length 1 (uses s2, s3)
unit_vec:
        vmul.f32 s2, s0, s0
        vmla.f32 s2, s1, s1
        vsqrt.f32 s2, s2
        vldr s3, [r11, #K_EPS]
        vadd.f32 s2, s2, s3
        vdiv.f32 s0, s0, s2
        vdiv.f32 s1, s1, s2
        bx lr

@ blob_edges: each edge back to its length B_L0, both ends moving
blob_edges:
        push {r4, lr}
        vpush {s16-s18}
        vldr s16, [r10, #B_L0]
        vldr s17, [r11, #V_KE]
        vldr s18, [r11, #K_EPS]
        movs r2, #0
be_loop:
        add r0, r10, r2, lsl #2
        adds r3, r2, #1         @ (the last point joins the first)
        cmp r3, #NP
        it eq
        moveq r3, #0
        add r1, r10, r3, lsl #2
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vldr s2, [r1, #PX]
        vldr s3, [r1, #PY]
        vsub.f32 s4, s2, s0     @ d = p(k + 1) - p(k)
        vsub.f32 s5, s3, s1
        vmul.f32 s6, s4, s4     @ Its length
        vmla.f32 s6, s5, s5
        vsqrt.f32 s6, s6
        vadd.f32 s6, s6, s18
        vsub.f32 s7, s6, s16    @ c = (length - wanted) / length * KE / 2
        vdiv.f32 s7, s7, s6
        vmul.f32 s7, s7, s17
        vmul.f32 s4, s4, s7
        vmul.f32 s5, s5, s7
        vadd.f32 s0, s0, s4
        vadd.f32 s1, s1, s5
        vsub.f32 s2, s2, s4
        vsub.f32 s3, s3, s5
        vstr s0, [r0, #PX]
        vstr s1, [r0, #PY]
        vstr s2, [r1, #PX]
        vstr s3, [r1, #PY]
        adds r2, #1
        cmp r2, #NP
        blt be_loop
        vpop {s16-s18}
        pop {r4, pc}

@ blob_area: the area back to B_AW: every point moves along the slope of
@ the area, all by the same factor
blob_area:
        vldr s8, [r11, #K_ZERO]
        vmov.f32 s9, s8
        vldr s10, [r11, #K_HALF]
        movs r3, #0
ba_area:
        add r0, r10, r3, lsl #2 @ area += x(k) y(k+1) - x(k+1) y(k)
        adds r2, r3, #1
        cmp r2, #NP
        it eq
        moveq r2, #0
        add r2, r10, r2, lsl #2
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vldr s2, [r2, #PX]
        vldr s3, [r2, #PY]
        vmla.f32 s8, s0, s3
        vmls.f32 s8, s2, s1
        subs r1, r3, #1         @ slope = ((y(k+1) - y(k-1)) / 2,
        it mi                   @         (x(k-1) - x(k+1)) / 2)
        addmi r1, #NP
        add r1, r10, r1, lsl #2
        vldr s4, [r1, #PX]
        vldr s5, [r1, #PY]
        vsub.f32 s6, s3, s5
        vmul.f32 s6, s6, s10
        vsub.f32 s7, s4, s2
        vmul.f32 s7, s7, s10
        vstr s6, [r0, #GX]
        vstr s7, [r0, #GY]
        vmla.f32 s9, s6, s6
        vmla.f32 s9, s7, s7
        adds r3, #1
        cmp r3, #NP
        blt ba_area
        vmul.f32 s8, s8, s10    @ (the sum is twice the area)
        vldr s0, [r10, #B_AW]   @ lambda = (wanted - area) / sum * KA
        vsub.f32 s0, s0, s8
        vldr s1, [r11, #K_EPS]
        vadd.f32 s9, s9, s1
        vdiv.f32 s0, s0, s9
        vldr s1, [r11, #V_KA]
        vmul.f32 s0, s0, s1
        movs r3, #0
ba_move:
        add r0, r10, r3, lsl #2
        vldr s1, [r0, #PX]
        vldr s2, [r0, #PY]
        vldr s3, [r0, #GX]
        vldr s4, [r0, #GY]
        vmla.f32 s1, s0, s3
        vmla.f32 s2, s0, s4
        vstr s1, [r0, #PX]
        vstr s2, [r0, #PY]
        adds r3, #1
        cmp r3, #NP
        blt ba_move
        bx lr

@ blob_shape: every point a little towards its place on a circle of radius
@ B_R around the centre, turned as the blob is turned (see Mochi)
@    r0 point    r1 unit circle    r2 count    s8, s9 centre
@    s10 r cos    s11 r sin    s12 pull
@ An outline that folds over itself (squashed: going round, a point is
@ behind the one before, seen from the centre) has the pull UNFOLD at least
@    r3 1 if so    s4, s5 the point before
blob_shape:
        vldr s12, [r11, #V_KS]
        push {r4, lr}
        bl centre_now
        ldr r1, =UNIT
        ldr r0, [r11, #U_BASE]
        add r1, r0
        mov r4, r1
        vldr s10, [r11, #K_ZERO]
        vmov.f32 s11, s10
        vldr s4, [r10, #PX + 4 * NP - 4]
        vldr s5, [r10, #PY + 4 * NP - 4]
        vsub.f32 s4, s4, s8
        vsub.f32 s5, s5, s9
        mov r0, r10
        movs r3, #0
        movs r2, #NP
bsh_fit:
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vsub.f32 s0, s0, s8
        vsub.f32 s1, s1, s9
        vldr s2, [r1]
        vldr s3, [r1, #4]
        vmla.f32 s10, s0, s2
        vmla.f32 s10, s1, s3
        vmla.f32 s11, s2, s1
        vmls.f32 s11, s3, s0
        vmul.f32 s6, s4, s1
        vmls.f32 s6, s5, s0
        vmov.f32 s4, s0
        vmov.f32 s5, s1
        vcmp.f32 s6, #0.0
        vmrs APSR_nzcv, fpscr
        it lt
        movlt r3, #1
        adds r0, #4
        adds r1, #8
        subs r2, #1
        bne bsh_fit
        cmp r3, #0
        beq bsh_pull
        vldr s0, [r11, #K_UNFOLD]
        vcmp.f32 s12, s0
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s12, s0
bsh_pull:
        vcmp.f32 s12, #0.0
        vmrs APSR_nzcv, fpscr
        it eq
        popeq {r4, pc}
        vmul.f32 s0, s10, s10
        vmla.f32 s0, s11, s11
        vsqrt.f32 s0, s0
        vldr s1, [r11, #K_EPS]
        vadd.f32 s0, s0, s1
        vldr s1, [r10, #B_R]
        vdiv.f32 s0, s1, s0
        vmul.f32 s10, s10, s0
        vmul.f32 s11, s11, s0
        mov r0, r10
        movs r2, #NP
bsh_move:
        vldr s2, [r4]
        vldr s3, [r4, #4]
        vmul.f32 s4, s10, s2
        vmls.f32 s4, s11, s3
        vmul.f32 s5, s11, s2
        vmla.f32 s5, s10, s3
        vadd.f32 s4, s4, s8
        vadd.f32 s5, s5, s9
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vsub.f32 s4, s4, s0
        vsub.f32 s5, s5, s1
        vmla.f32 s0, s4, s12
        vmla.f32 s1, s5, s12
        vstr s0, [r0, #PX]
        vstr s1, [r0, #PY]
        adds r0, #4
        adds r4, #8
        subs r2, #1
        bne bsh_move
        pop {r4, pc}
        .ltorg

@ centre_now: -> s8, s9 = mean of the points (uses r0, r2, s0, s1)
centre_now:
        vldr s8, [r11, #K_ZERO]
        vmov.f32 s9, s8
        mov r0, r10
        movs r2, #NP
cn_loop:
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vadd.f32 s8, s8, s0
        vadd.f32 s9, s9, s1
        adds r0, #4
        subs r2, #1
        bne cn_loop
        vldr s0, [r11, #K_INVNP]
        vmul.f32 s8, s8, s0
        vmul.f32 s9, s9, s0
        bx lr

@ ----------------------------------------------------------------------------
@  blob_walls: points out of the tank's walls and of the thick lines; the
@  direction out is kept for friction and bounce. Also works out the
@  blob's bounding box.
@    r4 point    r6 count    r7 line    r8 lines left
@    s0, s1 the point    s16-s19 box    s20 RP    s21 XMAX    s22 YMAX
@ ----------------------------------------------------------------------------
blob_walls:
        push {r4, r6-r8, lr}
        vldr s20, [r11, #K_RP]
        vldr s21, [r11, #K_XMAX]
        vldr s22, [r11, #K_YMAX]
        vldr s23, [r11, #K_ZERO]
        vldr s24, [r11, #K_ONE]
        vneg.f32 s25, s24
        vmov.f32 s16, s21
        vmov.f32 s17, s23
        vmov.f32 s18, s21
        vmov.f32 s19, s23
        mov r4, r10
        movs r6, #NP
bw_loop:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        add r7, r11, #OBS
        ldr r8, [r11, #U_NOBS]
bw_line:
        cmp r8, #0
        beq bw_tank
        vldr s2, [r7]           @ a, e = b - a
        vldr s3, [r7, #4]
        vldr s4, [r7, #8]
        vldr s5, [r7, #12]
        vldr s6, [r7, #16]
        vadd.f32 s6, s6, s20    @ Radius + RP
        vsub.f32 s4, s4, s2
        vsub.f32 s5, s5, s3
        vsub.f32 s2, s0, s2     @ d = p - a
        vsub.f32 s3, s1, s3
        vmul.f32 s7, s4, s4     @ t = d . e / e . e, in 0..1
        vmla.f32 s7, s5, s5
        vcmp.f32 s7, #0.0
        vmrs APSR_nzcv, fpscr
        beq bw_near             @ (a disc)
        vmul.f32 s8, s2, s4
        vmla.f32 s8, s3, s5
        vcmp.f32 s8, #0.0
        vmrs APSR_nzcv, fpscr
        ble bw_near
        vcmp.f32 s8, s7
        vmrs APSR_nzcv, fpscr
        ite ge
        vmovge.f32 s8, s24
        vdivlt.f32 s8, s8, s7
        vmls.f32 s2, s4, s8     @ d = p - nearest point of the line
        vmls.f32 s3, s5, s8
bw_near:
        vmul.f32 s7, s2, s2
        vmla.f32 s7, s3, s3
        vmul.f32 s8, s6, s6
        vcmp.f32 s7, s8
        vmrs APSR_nzcv, fpscr
        bge bw_lnext
        vsqrt.f32 s7, s7        @ Inside: out along d
        vldr s8, [r11, #K_EPS]
        vadd.f32 s7, s7, s8
        vdiv.f32 s2, s2, s7
        vdiv.f32 s3, s3, s7
        vsub.f32 s6, s6, s7
        vmla.f32 s0, s2, s6
        vmla.f32 s1, s3, s6
        vstr s2, [r4, #CNX]
        vstr s3, [r4, #CNY]
bw_lnext:
        adds r7, #OSIZE
        subs r8, #1
        b bw_line
bw_tank:
        vcmp.f32 s0, s20        @ The tank: left, right, top, bottom
        vmrs APSR_nzcv, fpscr
        ittt lt
        vmovlt.f32 s0, s20
        vstrlt s24, [r4, #CNX]
        vstrlt s23, [r4, #CNY]
        vcmp.f32 s0, s21
        vmrs APSR_nzcv, fpscr
        ittt gt
        vmovgt.f32 s0, s21
        vstrgt s25, [r4, #CNX]
        vstrgt s23, [r4, #CNY]
        vcmp.f32 s1, s20
        vmrs APSR_nzcv, fpscr
        ittt lt
        vmovlt.f32 s1, s20
        vstrlt s23, [r4, #CNX]
        vstrlt s24, [r4, #CNY]
        vcmp.f32 s1, s22
        vmrs APSR_nzcv, fpscr
        ittt gt
        vmovgt.f32 s1, s22
        vstrgt s23, [r4, #CNX]
        vstrgt s25, [r4, #CNY]
        vstr s0, [r4, #PX]
        vstr s1, [r4, #PY]
        vcmp.f32 s0, s16        @ The bounding box
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s16, s0
        vcmp.f32 s0, s17
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s17, s0
        vcmp.f32 s1, s18
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s18, s1
        vcmp.f32 s1, s19
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s19, s1
        adds r4, #4
        subs r6, #1
        bne bw_loop
        vstr s16, [r10, #B_X0]
        vstr s17, [r10, #B_X1]
        vstr s18, [r10, #B_Y0]
        vstr s19, [r10, #B_Y1]
        pop {r4, r6-r8, pc}

@ ----------------------------------------------------------------------------
@  blob_ends: the ends of the thick lines (and the discs) out of the blob.
@  blob_walls only moves the blob's points: a disc smaller than the gap
@  between two of them would go in through the edge. The edge nearest to
@  the end moves away from it, or, if the end is inside, back over it
@  (at most 4 pixels at a time), each of its points by how near it is.
@    r4 end    r6 ends left    r7 line    r8 lines left
@    s16, s17 the end    s18 radius + RP    s19 distance squared, best so far
@    s20 its t    s21, s22 from the edge to the end    s23, s24 the edge
@    r1, r2 the points of the edge
@ ----------------------------------------------------------------------------
blob_ends:
        push {r4, r6-r8, lr}
        add r7, r11, #OBS
        ldr r8, [r11, #U_NOBS]
bk_line:
        cmp r8, #0
        beq bk_done
        mov r4, r7
        movs r6, #2
bk_end:
        vldr s16, [r4]
        vldr s17, [r4, #4]
        vldr s18, [r7, #16]
        vldr s0, [r11, #K_RP]
        vadd.f32 s18, s18, s0
        vldr s0, [r11, #K_TWO]  @ Away from the blob's box (as it was at
        vadd.f32 s0, s0, s18    @ the last blob_walls)?
        vldr s1, [r10, #B_X0]
        vsub.f32 s1, s1, s0
        vcmp.f32 s16, s1
        vmrs APSR_nzcv, fpscr
        blt bk_next
        vldr s1, [r10, #B_X1]
        vadd.f32 s1, s1, s0
        vcmp.f32 s16, s1
        vmrs APSR_nzcv, fpscr
        bgt bk_next
        vldr s1, [r10, #B_Y0]
        vsub.f32 s1, s1, s0
        vcmp.f32 s17, s1
        vmrs APSR_nzcv, fpscr
        blt bk_next
        vldr s1, [r10, #B_Y1]
        vadd.f32 s1, s1, s0
        vcmp.f32 s17, s1
        vmrs APSR_nzcv, fpscr
        bgt bk_next
        vldr s19, [r10, #B_AW]  @ (more than any distance squared)
        vadd.f32 s19, s19, s19
        vldr s15, [r11, #K_ONE]
        vldr s14, [r11, #K_EPS]
        vldr s13, [r11, #K_ZERO]
        movs r1, #0
        add r0, r10, #4 * NP - 4 @ Each edge, from the last point
        mov r3, r10
        movs r12, #NP
bk_edge:
        vldr s0, [r0, #PX]
        vldr s1, [r0, #PY]
        vldr s2, [r3, #PX]
        vldr s3, [r3, #PY]
        vsub.f32 s2, s2, s0     @ e
        vsub.f32 s3, s3, s1
        vsub.f32 s4, s16, s0    @ d = end - its first point
        vsub.f32 s5, s17, s1
        vmul.f32 s6, s2, s2     @ t = d . e / e . e, in 0..1
        vmla.f32 s6, s3, s3
        vadd.f32 s6, s6, s14
        vmul.f32 s7, s4, s2
        vmla.f32 s7, s5, s3
        vcmp.f32 s7, #0.0
        vmrs APSR_nzcv, fpscr
        it le
        vmovle.f32 s7, s13
        ble bk_t
        vcmp.f32 s7, s6
        vmrs APSR_nzcv, fpscr
        ite ge
        vmovge.f32 s7, s15
        vdivlt.f32 s7, s7, s6
bk_t:
        vmls.f32 s4, s2, s7     @ From the nearest point to the end
        vmls.f32 s5, s3, s7
        vmul.f32 s6, s4, s4
        vmla.f32 s6, s5, s5
        vcmp.f32 s6, s19
        vmrs APSR_nzcv, fpscr
        bge bk_enext
        vmov.f32 s19, s6
        vmov.f32 s20, s7
        vmov.f32 s21, s4
        vmov.f32 s22, s5
        vmov.f32 s23, s2
        vmov.f32 s24, s3
        mov r1, r0
        mov r2, r3
bk_enext:
        mov r0, r3
        adds r3, #4
        subs r12, #1
        bne bk_edge
        cmp r1, #0
        beq bk_next
        vsqrt.f32 s19, s19      @ The distance, negative inside; s21, s22
        vadd.f32 s0, s19, s14   @ = the direction out of the blob
        vdiv.f32 s21, s21, s0
        vdiv.f32 s22, s22, s0
        vmul.f32 s0, s21, s24
        vmls.f32 s0, s22, s23
        vcmp.f32 s0, #0.0
        vmrs APSR_nzcv, fpscr
        ittt lt
        vneglt.f32 s19, s19
        vneglt.f32 s21, s21
        vneglt.f32 s22, s22
        vsub.f32 s0, s18, s19   @ How far to move the edge
        vcmp.f32 s0, #0.0
        vmrs APSR_nzcv, fpscr
        ble bk_next
        vldr s1, [r11, #K_TWO]
        vadd.f32 s1, s1, s1
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s0, s1
        vsub.f32 s2, s15, s20   @ Shares 1 - t and t, over the sum of their
        vmul.f32 s3, s2, s2     @ squares: the nearest point moves by s0
        vmla.f32 s3, s20, s20
        vdiv.f32 s0, s0, s3
        vmul.f32 s2, s2, s0
        vmul.f32 s3, s20, s0
        vldr s4, [r1, #PX]
        vldr s5, [r1, #PY]
        vmls.f32 s4, s21, s2
        vmls.f32 s5, s22, s2
        vstr s4, [r1, #PX]
        vstr s5, [r1, #PY]
        vldr s4, [r2, #PX]
        vldr s5, [r2, #PY]
        vmls.f32 s4, s21, s3
        vmls.f32 s5, s22, s3
        vstr s4, [r2, #PX]
        vstr s5, [r2, #PY]
bk_next:
        vldr s0, [r7]           @ A disc has only one end
        vldr s1, [r7, #8]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bne bk_other
        vldr s0, [r7, #4]
        vldr s1, [r7, #12]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        beq bk_lnext
bk_other:
        adds r4, #8
        subs r6, #1
        bne bk_end
bk_lnext:
        adds r7, #OSIZE
        subs r8, #1
        b bk_line
bk_done:
        pop {r4, r6-r8, pc}

@ ----------------------------------------------------------------------------
@  blob_contact: points on a wall: they lose FRIC of their sliding speed,
@  and bounce: they leave the wall at BNC times the speed at which the
@  blob came to it
@ ----------------------------------------------------------------------------
blob_contact:
        vldr s8, [r11, #V_FRIC]
        vldr s9, [r11, #V_BNC]
        vldr s10, [r10, #B_VX]
        vldr s11, [r10, #B_VY]
        vldr s12, [r11, #K_HALF]
        vneg.f32 s12, s12
        mov r0, r10
        movs r1, #NP
bco_loop:
        ldr r2, [r0, #CNX]
        ldr r3, [r0, #CNY]
        orrs r2, r2, r3
        beq bco_next
        vldr s0, [r0, #CNX]     @ n
        vldr s1, [r0, #CNY]
        vldr s2, [r0, #PX]
        vldr s3, [r0, #PY]
        vldr s4, [r0, #OX]
        vldr s5, [r0, #OY]
        vsub.f32 s2, s2, s4     @ v
        vsub.f32 s3, s3, s5
        vmul.f32 s6, s2, s0     @ t = v - (v . n) n
        vmla.f32 s6, s3, s1
        vmls.f32 s2, s6, s0
        vmls.f32 s3, s6, s1
        vmla.f32 s4, s2, s8     @ One step ago += t FRIC: slower
        vmla.f32 s5, s3, s8
        vmul.f32 s7, s10, s0    @ The blob's speed towards the wall
        vmla.f32 s7, s11, s1
        vcmp.f32 s7, s12
        vmrs APSR_nzcv, fpscr
        bge bco_store
        vmul.f32 s7, s7, s9     @ One step ago += n (speed out now
        vadd.f32 s7, s7, s6     @ - speed out wanted)
        vmla.f32 s4, s0, s7
        vmla.f32 s5, s1, s7
bco_store:
        vstr s4, [r0, #OX]
        vstr s5, [r0, #OY]
bco_next:
        adds r0, #4
        subs r1, #1
        bne bco_loop
        bx lr

@ ----------------------------------------------------------------------------
@  blob_centre: B_CX, B_CY = mean of the points, B_VX, B_VY = their mean
@  speed. With merging on, a big blob whose speed changes suddenly (a hard
@  landing) splits. If the numbers went wrong, the blob starts again.
@ ----------------------------------------------------------------------------
blob_centre:
        push {r4, lr}
        bl centre_now
        vstr s8, [r10, #B_CX]
        vstr s9, [r10, #B_CY]
        vldr s10, [r11, #K_ZERO]
        vmov.f32 s11, s10
        mov r0, r10
        movs r2, #NP
bc_loop:
        vldr s0, [r0, #OX]
        vldr s1, [r0, #OY]
        vadd.f32 s10, s10, s0
        vadd.f32 s11, s11, s1
        adds r0, #4
        subs r2, #1
        bne bc_loop
        vldr s0, [r11, #K_INVNP]
        vmls.f32 s8, s10, s0
        vmls.f32 s9, s11, s0
        vldr s2, [r10, #B_VX]
        vldr s3, [r10, #B_VY]
        vstr s8, [r10, #B_VX]
        vstr s9, [r10, #B_VY]
        ldr r0, [r10, #B_CX]    @ Not a number, or infinite?
        ubfx r0, r0, #23, #8
        cmp r0, #250
        it ge
        blge spawn_blob
        ldr r0, [r10, #B_WAIT]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r10, #B_WAIT]
        bgt bc_done
        ldr r0, [r11, #S_MERGE]
        cmp r0, #0
        beq bc_done
        vsub.f32 s0, s8, s2     @ Change of speed
        vsub.f32 s1, s9, s3
        vmul.f32 s0, s0, s0
        vmla.f32 s0, s1, s1
        vldr s1, [r11, #K_IMPACT]
        vmul.f32 s1, s1, s1
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        it ge
        blge split_blob
bc_done:
        pop {r4, pc}

@ ============================================================================
@  Between blobs
@ ============================================================================
@ collide_all: for every two blobs whose boxes meet: the points of each
@ that are inside the other go out (collide)
@    r6, r7 the blobs    r8, r4 counters
collide_all:
        push {r4, r6-r8, r10, r11, lr}
        ldr r6, [r11, #U_BLOBS]
        movs r8, #MAXB
ca_i:
        ldr r0, [r6, #B_ALIVE]
        cmp r0, #0
        beq ca_inext
        add r7, r6, #BSIZE
        subs r4, r8, #1
ca_j:
        cmp r4, #0
        beq ca_inext
        ldr r0, [r7, #B_ALIVE]
        cmp r0, #0
        beq ca_jnext
        bl boxes_meet
        beq ca_jnext
        vldr s28, [r11, #K_ZERO]
        mov r10, r7
        mov r0, r6
        bl collide
        mov r10, r6
        mov r0, r7
        bl collide
        vldr s0, [r11, #K_DEEP] @ A point was deep in the other: the whole
        vcmp.f32 s28, s0        @ blobs go apart, by a quarter of the depth
        vmrs APSR_nzcv, fpscr   @ each, 2 pixels at most
        ble ca_jnext
        vldr s0, [r6, #B_CX]
        vldr s1, [r6, #B_CY]
        vldr s2, [r7, #B_CX]
        vldr s3, [r7, #B_CY]
        vsub.f32 s0, s2, s0
        vsub.f32 s1, s3, s1
        bl unit_vec
        vsqrt.f32 s2, s28
        vldr s3, [r11, #K_HALF]
        vmul.f32 s2, s2, s3
        vmul.f32 s2, s2, s3
        vldr s3, [r11, #K_TWO]
        vcmp.f32 s2, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s2, s3
        vmul.f32 s0, s0, s2
        vmul.f32 s1, s1, s2
        bl apart
ca_jnext:
        add r7, r7, #BSIZE
        subs r4, #1
        b ca_j
ca_inext:
        add r6, r6, #BSIZE
        subs r8, #1
        bne ca_i
        pop {r4, r6-r8, r10, r11, pc}

@ apart: moves the whole blobs r6 by -(s0, s1) and r7 by (s0, s1); their
@ speeds stay (uses r0-r2, s0-s3)
apart:
        vldr s2, [r6, #B_CX]
        vldr s3, [r6, #B_CY]
        vsub.f32 s2, s2, s0
        vsub.f32 s3, s3, s1
        vstr s2, [r6, #B_CX]
        vstr s3, [r6, #B_CY]
        vldr s2, [r7, #B_CX]
        vldr s3, [r7, #B_CY]
        vadd.f32 s2, s2, s0
        vadd.f32 s3, s3, s1
        vstr s2, [r7, #B_CX]
        vstr s3, [r7, #B_CY]
        mov r0, r6
        mov r1, r7
        movs r2, #2 * NP        @ (PX and OX, then PY and OY)
ap_point:
        vldr s2, [r0, #PX]
        vldr s3, [r1, #PX]
        vsub.f32 s2, s2, s0
        vadd.f32 s3, s3, s0
        vstr s2, [r0, #PX]
        vstr s3, [r1, #PX]
        vldr s2, [r0, #OX]
        vldr s3, [r1, #OX]
        vsub.f32 s2, s2, s0
        vadd.f32 s3, s3, s0
        vstr s2, [r0, #OX]
        vstr s3, [r1, #OX]
        adds r0, #4
        adds r1, #4
        subs r2, #1
        cmp r2, #NP
        it eq
        vmoveq.f32 s0, s1
        cmp r2, #0
        bne ap_point
        bx lr

@ boxes_meet: r6, r7 = blobs -> flags ne if their boxes meet (uses r0)
boxes_meet:
        vldr s0, [r6, #B_X0]
        vldr s1, [r7, #B_X1]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bge bx_no
        vldr s0, [r7, #B_X0]
        vldr s1, [r6, #B_X1]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bge bx_no
        vldr s0, [r6, #B_Y0]
        vldr s1, [r7, #B_Y1]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bge bx_no
        vldr s0, [r7, #B_Y0]
        vldr s1, [r6, #B_Y1]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bge bx_no
        movs r0, #1
        bx lr
bx_no:
        movs r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  collide: r0 = a blob: its points that are inside the blob r10 go out
@  through r10's nearest edge on the side of the blob they belong to (the
@  nearest of all could be behind r10's middle: they would go on through it
@  and the two blobs stay one in the other): half the way for the point,
@  half for the edge (shared between its two ends)
@    s24, s25 from r10's centre to the blob's    s26, s27 r10's centre
@    r4 point    r5 count    r1 edge's start    r2 its end    r3 edges
@    r12 odd if inside    s0, s1 the point
@ ----------------------------------------------------------------------------
collide:
        push {r4-r8, lr}
        mov r4, r0
        movs r5, #NP
        vldr s16, [r10, #B_X0]
        vldr s17, [r10, #B_X1]
        vldr s18, [r10, #B_Y0]
        vldr s19, [r10, #B_Y1]
        vldr s20, [r11, #K_HALF]
        vldr s21, [r11, #K_ONE]
        vldr s22, [r11, #K_ZERO]
        vldr s26, [r10, #B_CX]
        vldr s27, [r10, #B_CY]
        vldr s24, [r4, #B_CX]
        vldr s25, [r4, #B_CY]
        vsub.f32 s24, s24, s26
        vsub.f32 s25, s25, s27
        vldr s23, [r10, #B_AW]  @ (more than any distance squared)
        vadd.f32 s23, s23, s23
co_loop:
        vldr s0, [r4, #PX]      @ In the box?
        vcmp.f32 s0, s16
        vmrs APSR_nzcv, fpscr
        ble co_next
        vcmp.f32 s0, s17
        vmrs APSR_nzcv, fpscr
        bge co_next
        vldr s1, [r4, #PY]
        vcmp.f32 s1, s18
        vmrs APSR_nzcv, fpscr
        ble co_next
        vcmp.f32 s1, s19
        vmrs APSR_nzcv, fpscr
        bge co_next
@ Inside the outline? Count the edges crossed going right
        mov r1, r10
        add r2, r10, #4 * NP - 4 @ (from the last point to the first)
        movs r3, #NP
        movs r12, #0
        vldr s3, [r2, #PY]
        vldr s2, [r2, #PX]
        vcmp.f32 s3, s1         @ r6 = 1 if the edge's start is below p,
        vmrs APSR_nzcv, fpscr   @ r7 its end
        ite gt
        movgt r6, #1
        movle r6, #0
co_cross:
        vldr s5, [r1, #PY]
        vldr s4, [r1, #PX]
        vcmp.f32 s5, s1
        vmrs APSR_nzcv, fpscr
        ite gt
        movgt r7, #1
        movle r7, #0
        cmp r6, r7
        beq co_cnext
        vsub.f32 s6, s4, s2     @ (p.x - a.x)(b.y - a.y) against
        vsub.f32 s7, s5, s3     @ (p.y - a.y)(b.x - a.x)
        vsub.f32 s8, s0, s2
        vsub.f32 s9, s1, s3
        vmul.f32 s8, s8, s7
        vmls.f32 s8, s9, s6
        vcmp.f32 s8, #0.0
        vmrs APSR_nzcv, fpscr
        ite lt
        movlt r6, #1
        movge r6, #0
        eor r6, r6, r7          @ (the sign depends on the way up or down)
        eor r12, r12, r6
        eor r12, r12, #1
co_cnext:
        mov r6, r7
        vmov.f32 s2, s4
        vmov.f32 s3, s5
        adds r1, #4
        subs r3, #1
        bne co_cross
        cmp r12, #0
        beq co_next
@ The nearest point of the outline, then the nearer of its two edges:
@ q = a + t e; s10 = least distance squared
        vmov.f32 s10, s23
        mov r1, r10
        movs r3, #NP
        movs r6, #0
co_vert:
        vldr s6, [r1, #PX]
        vldr s7, [r1, #PY]
        vsub.f32 s8, s6, s26    @ On the side of the other blob?
        vsub.f32 s9, s7, s27
        vmul.f32 s8, s8, s24
        vmla.f32 s8, s9, s25
        vcmp.f32 s8, #0.0
        vmrs APSR_nzcv, fpscr
        blt co_vnext
        vsub.f32 s6, s6, s0
        vsub.f32 s7, s7, s1
        vmul.f32 s6, s6, s6
        vmla.f32 s6, s7, s7
        vcmp.f32 s6, s10
        vmrs APSR_nzcv, fpscr
        itt lt
        vmovlt.f32 s10, s6
        movlt r6, r1
co_vnext:
        adds r1, #4
        subs r3, #1
        bne co_vert
        cmp r6, #0
        beq co_next
        mov r1, r6              @ The edge that ends there, then the one
        cmp r1, r10             @ that starts there
        it eq
        addeq r1, r1, #4 * NP
        subs r1, #4
        vmov.f32 s10, s23
        movs r6, #0             @ r6, r7 = the edge found
        movs r3, #2
co_near:
        adds r2, r1, #4
        add r7, r10, #4 * NP
        cmp r2, r7
        it eq
        moveq r2, r10
        vldr s2, [r1, #PX]
        vldr s3, [r1, #PY]
        vldr s4, [r2, #PX]
        vldr s5, [r2, #PY]
        vsub.f32 s4, s4, s2     @ e
        vsub.f32 s5, s5, s3
        vsub.f32 s6, s0, s2     @ d = p - a
        vsub.f32 s7, s1, s3
        vmul.f32 s8, s6, s4
        vmla.f32 s8, s7, s5
        vmul.f32 s9, s4, s4
        vmla.f32 s9, s5, s5
        vldr s11, [r11, #K_EPS]
        vadd.f32 s9, s9, s11
        vdiv.f32 s8, s8, s9     @ t, in 0..1
        vcmp.f32 s8, s22
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s8, s22
        vcmp.f32 s8, s21
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s8, s21
        vmls.f32 s6, s4, s8     @ p - q
        vmls.f32 s7, s5, s8
        vmul.f32 s9, s6, s6
        vmla.f32 s9, s7, s7
        vcmp.f32 s9, s10
        vmrs APSR_nzcv, fpscr
        bge co_nnext
        vmov.f32 s10, s9
        vmov.f32 s12, s6
        vmov.f32 s13, s7
        vmov.f32 s14, s8
        mov r6, r1
        mov r8, r2
co_nnext:
        mov r1, r2
        subs r3, #1
        bne co_near
        cmp r6, #0
        beq co_next
        vcmp.f32 s10, s28       @ (s28: the deepest)
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s28, s10
        vmul.f32 s12, s12, s20  @ Half of p - q
        vmul.f32 s13, s13, s20
        vsub.f32 s0, s0, s12    @ The point goes to q by half,
        vsub.f32 s1, s1, s13
        vstr s0, [r4, #PX]
        vstr s1, [r4, #PY]
        vldr s2, [r8, #PX]      @ the edge comes to p: its end by t,
        vldr s3, [r8, #PY]
        vmla.f32 s2, s12, s14
        vmla.f32 s3, s13, s14
        vstr s2, [r8, #PX]
        vstr s3, [r8, #PY]
        vsub.f32 s14, s21, s14  @ its start by 1 - t
        vldr s2, [r6, #PX]
        vldr s3, [r6, #PY]
        vmla.f32 s2, s12, s14
        vmla.f32 s3, s13, s14
        vstr s2, [r6, #PX]
        vstr s3, [r6, #PY]
co_next:
        adds r4, #4
        subs r5, #1
        bne co_loop
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  pairs: blobs close to each other: they stick (each is drawn to the
@  other and takes a part of its speed), and merge if they may
@    r6, r7 the blobs    r8, r4 counters
@ ----------------------------------------------------------------------------
pairs:
        push {r4, r6-r8, r10, r11, lr}
        ldr r6, [r11, #U_BLOBS]
        movs r8, #MAXB
pa_i:
        add r7, r6, #BSIZE
        subs r4, r8, #1
        beq pa_done
pa_j:
        ldr r0, [r6, #B_ALIVE]  @ (either may have merged away meanwhile)
        ldr r1, [r7, #B_ALIVE]
        ands r0, r0, r1
        beq pa_jnext
        vldr s0, [r6, #B_CX]    @ d = centre j - centre i
        vldr s1, [r6, #B_CY]
        vldr s2, [r7, #B_CX]
        vldr s3, [r7, #B_CY]
        vsub.f32 s0, s2, s0
        vsub.f32 s1, s3, s1
        vldr s4, [r6, #B_R]     @ Closer than 1.12 (ri + rj)?
        vldr s5, [r7, #B_R]
        vadd.f32 s4, s4, s5
        vldr s5, [r11, #K_1P1]
        vmul.f32 s4, s4, s5
        vmul.f32 s4, s4, s4
        vmul.f32 s5, s0, s0
        vmla.f32 s5, s1, s1
        vcmp.f32 s5, s4
        vmrs APSR_nzcv, fpscr
        bge pa_jnext
        vldr s6, [r11, #K_CLOSE] @ Centres much too close (tangled): the
        vmul.f32 s6, s6, s4     @ whole blobs go apart, half a pixel each
        vcmp.f32 s5, s6
        vmrs APSR_nzcv, fpscr
        bge pa_merge
        bl unit_vec
        vldr s2, [r11, #K_HALF]
        vmul.f32 s0, s0, s2
        vmul.f32 s1, s1, s2
        bl apart
        b pa_jnext
pa_merge:
        ldr r0, [r11, #S_MERGE]
        cmp r0, #0
        beq pa_stick
        ldr r0, [r6, #B_WAIT]
        ldr r1, [r7, #B_WAIT]
        orrs r0, r0, r1
        bne pa_stick
        vldr s4, [r6, #B_RW]    @ Merge, if the result is not too big
        vldr s5, [r7, #B_RW]
        vmul.f32 s4, s4, s4
        vmla.f32 s4, s5, s5
        vsqrt.f32 s4, s4
        vldr s5, [r11, #K_RCAP]
        vcmp.f32 s4, s5
        vmrs APSR_nzcv, fpscr
        bgt pa_stick
        vldr s5, [r6, #B_RW]    @ The smaller goes into the bigger
        vldr s6, [r7, #B_RW]
        movs r0, #0
        vcmp.f32 s5, s6
        vmrs APSR_nzcv, fpscr
        blt pa_into
        vstr s4, [r6, #B_RW]
        str r0, [r7, #B_ALIVE]
        b pa_jnext
pa_into:
        vstr s4, [r7, #B_RW]
        str r0, [r6, #B_ALIVE]
        b pa_jnext
pa_stick:
        vldr s8, [r11, #V_STK]
        vcmp.f32 s8, #0.0
        vmrs APSR_nzcv, fpscr
        beq pa_jnext
        bl unit_vec
        vldr s2, [r11, #K_P01]  @ Push along d: 0.08 x stickiness
        vmul.f32 s2, s2, s8
        vldr s3, [r11, #K_16]
        vldr s4, [r11, #K_HALF]
        vmul.f32 s3, s3, s4
        vmul.f32 s2, s2, s3
        vmul.f32 s0, s0, s2
        vmul.f32 s1, s1, s2
        vldr s2, [r7, #B_VX]    @ and 0.08 x stickiness of the difference
        vldr s3, [r6, #B_VX]    @ of speeds
        vsub.f32 s2, s2, s3
        vldr s4, [r7, #B_VY]
        vldr s5, [r6, #B_VY]
        vsub.f32 s4, s4, s5
        vldr s3, [r11, #K_P01]
        vmul.f32 s3, s3, s8
        vldr s5, [r11, #K_16]
        vmul.f32 s3, s3, s5
        vldr s5, [r11, #K_HALF]
        vmul.f32 s3, s3, s5
        vmla.f32 s0, s2, s3
        vmla.f32 s1, s4, s3
        mov r0, r6              @ i one way, j the other (moving where
        mov r1, r7              @ they were changes their speed)
        movs r2, #NP
pa_push:
        vldr s2, [r0, #OX]
        vldr s3, [r0, #OY]
        vsub.f32 s2, s2, s0
        vsub.f32 s3, s3, s1
        vstr s2, [r0, #OX]
        vstr s3, [r0, #OY]
        vldr s2, [r1, #OX]
        vldr s3, [r1, #OY]
        vadd.f32 s2, s2, s0
        vadd.f32 s3, s3, s1
        vstr s2, [r1, #OX]
        vstr s3, [r1, #OY]
        adds r0, #4
        adds r1, #4
        subs r2, #1
        bne pa_push
pa_jnext:
        add r7, r7, #BSIZE
        subs r4, #1
        bne pa_j
        add r6, r6, #BSIZE
        subs r8, #1
        b pa_i
pa_done:
        pop {r4, r6-r8, r10, r11, pc}

@ ============================================================================
@  Making blobs, splitting
@ ============================================================================
@ free_blob: -> r0 = a free record, 0 if there is none (uses r1, r2)
free_blob:
        ldr r0, [r11, #U_BLOBS]
        movs r1, #MAXB
fb_loop:
        ldr r2, [r0, #B_ALIVE]
        cmp r2, #0
        it eq
        bxeq lr
        add r0, r0, #BSIZE
        subs r1, #1
        bne fb_loop
        movs r0, #0
        bx lr

@ spawn_blob: r10 = a record: a new blob, of a size around S_SIZE
spawn_blob:
        push {r4, r5, lr}
        ldr r0, [r11, #U_BLOBS] @ Its place: by its number, on a grid of
        sub r0, r10, r0         @ 6 x 4, a little moved
        movw r1, #BSIZE
        udiv r4, r0, r1
        movs r0, #5             @ (5 n mod 24: spread out)
        mul r4, r4, r0
        movs r0, #24
        udiv r1, r4, r0
        mls r4, r1, r0, r4
        movs r0, #6
        udiv r5, r4, r0         @ r5 = row, r4 = column
        mls r4, r5, r0, r4
        movs r0, #62
        mul r4, r4, r0
        adds r4, #38
        movs r0, #40
        mul r5, r5, r0
        adds r5, #22
        bl rnd
        ubfx r1, r0, #4, #4
        add r4, r4, r1
        ubfx r1, r0, #9, #3
        add r5, r5, r1
        ubfx r0, r0, #14, #6    @ Radius: S_SIZE x (0.8 to 1.2)
        adds r0, #128
        ldr r1, [r11, #S_SIZE]
        mul r0, r0, r1
        movs r1, #160
        vmov s22, r0
        vcvt.f32.s32 s22, s22
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vdiv.f32 s22, s22, s1
        vmov s16, r4
        vcvt.f32.s32 s16, s16
        vmov s17, r5
        vcvt.f32.s32 s17, s17
        vldr s19, [r11, #K_ZERO]
        vmov.f32 s20, s19
        vldr s21, [r11, #K_HALF]
        vldr s18, [r11, #K_TWO] @ It starts small and grows
        bl make_blob
        vstr s22, [r10, #B_RW]
        pop {r4, r5, pc}

@ make_blob: r10 = a record, s16, s17 = centre, s18 = radius, s19, s20 =
@ speed, s21 = temperature: a round blob there
make_blob:
        push {r4, r5, lr}
        vpush {s16-s25}
        vstr s18, [r10, #B_RW]
        vstr s18, [r10, #B_R]
        vstr s16, [r10, #B_CX]
        vstr s17, [r10, #B_CY]
        vstr s19, [r10, #B_VX]
        vstr s20, [r10, #B_VY]
        vstr s21, [r10, #B_T]
        ldr r5, =UNIT
        ldr r0, [r11, #U_BASE]
        add r5, r0
        mov r4, r10
        movs r1, #NP
mb_loop:
        vldr s0, [r5]
        vldr s1, [r5, #4]
        vmov.f32 s2, s16
        vmla.f32 s2, s0, s18
        vmov.f32 s3, s17
        vmla.f32 s3, s1, s18
        vstr s2, [r4, #PX]
        vstr s3, [r4, #PY]
        vsub.f32 s2, s2, s19
        vsub.f32 s3, s3, s20
        vstr s2, [r4, #OX]
        vstr s3, [r4, #OY]
        movs r0, #0
        str r0, [r4, #CNX]
        str r0, [r4, #CNY]
        adds r4, #4
        adds r5, #8
        subs r1, #1
        bne mb_loop
        bl rnd
        ubfx r0, r0, #9, #3     @ Its grey: 1 to 8 (of 16)
        adds r0, #1
        str r0, [r10, #B_SHADE]
        movs r0, #WAITM
        str r0, [r10, #B_WAIT]
        movs r0, #1
        str r0, [r10, #B_ALIVE]
        bl blob_walls
        vpop {s16-s25}
        pop {r4, r5, pc}
        .ltorg

@ split_biggest: the biggest blob in two (F3)
split_biggest:
        push {r4, r10, r11, lr}
        ldr r1, [r11, #U_BLOBS]
        movs r2, #MAXB
        mov r10, r1
        vldr s0, [r11, #K_ZERO]
sb_find:
        ldr r0, [r1, #B_ALIVE]
        cmp r0, #0
        beq sb_next
        vldr s1, [r1, #B_RW]
        vcmp.f32 s1, s0
        vmrs APSR_nzcv, fpscr
        itt gt
        vmovgt.f32 s0, s1
        movgt r10, r1
sb_next:
        add r1, r1, #BSIZE
        subs r2, #1
        bne sb_find
        bl split_blob
        pop {r4, r10, r11, pc}

@ split_blob: r10 = a blob: in two halves side by side across its motion,
@ if there is a free record and it is not too small
@    r4 the other half    s16-s21 as for make_blob    s22, s23 aside
split_blob:
        push {r4, r5, lr}
        vldr s18, [r10, #B_RW]
        vcvt.s32.f32 s0, s18
        vmov r0, s0
        cmp r0, #9
        blt sb_done
        bl free_blob
        movs r4, r0
        beq sb_done
        vldr s0, [r11, #K_HALF] @ Radius / sqrt 2
        vsqrt.f32 s0, s0
        vmul.f32 s18, s18, s0
        vldr s0, [r10, #B_VY]   @ Aside: across the speed, or level
        vneg.f32 s0, s0
        vldr s1, [r10, #B_VX]
        vabs.f32 s2, s0
        vabs.f32 s3, s1
        vadd.f32 s2, s2, s3
        vldr s3, [r11, #K_HALF]
        vcmp.f32 s2, s3
        vmrs APSR_nzcv, fpscr
        itt lt
        vldrlt s0, [r11, #K_ONE]
        vldrlt s1, [r11, #K_ZERO]
        bl unit_vec
        vmov.f32 s22, s0
        vmov.f32 s23, s1
        vldr s21, [r10, #B_T]
        vldr s16, [r10, #B_CX]
        vldr s17, [r10, #B_CY]
        vldr s19, [r10, #B_VX]
        vldr s20, [r10, #B_VY]
        vldr s0, [r11, #K_1P1]  @ They part at 1.1 pixels a step
        vmla.f32 s16, s22, s18
        vmla.f32 s17, s23, s18
        vmla.f32 s19, s22, s0
        vmla.f32 s20, s23, s0
        ldr r5, [r10, #B_SHADE]
        push {r10, r11}
        bl make_blob
        pop {r10, r11}
        str r5, [r10, #B_SHADE]
        vldr s0, [r11, #K_TWO]
        vldr s1, [r11, #K_1P1]
        vmul.f32 s1, s1, s0
        vmul.f32 s0, s0, s18
        vmls.f32 s16, s22, s0
        vmls.f32 s17, s23, s0
        vmls.f32 s19, s22, s1
        vmls.f32 s20, s23, s1
        push {r10, r11}
        mov r10, r4
        bl make_blob
        str r5, [r10, #B_SHADE]
        pop {r10, r11}
sb_done:
        pop {r4, r5, pc}
        .ltorg
