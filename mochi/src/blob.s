@ ============================================================================
@  The blobs: rings of NP points, and the distance field they roll on
@ ============================================================================
@  The field is the distance to the edge of the ground, sampled every 8
@  pixels, in 1/4 pixel (a signed byte), negative inside. It is stored
@  in blocks of 8 x 4 samples (32 bytes: 4 rows of 8), each block once
@  however often it is used, so the sky and the deep ground cost almost
@  nothing (distances are kept up to 12 pixels only, so most blocks away
@  from an edge are the same): sample (i, j) is byte (j & 3) * 8 + (i & 7)
@  of the block whose number is the halfword (j >> 2) * U_GW + (i >> 3)
@  of the block map U_FIELD; the blocks start at U_BLK. Bit 15 of the
@  halfword is not part of the number: it is 1 where the ground is ice,
@  slippery (blob_friction) and drawn otherwise (ground_line).
@
@  There are up to MAXB blobs: Mochi splits into small ones (key 2), and
@  they merge again when they touch (MERGE_WAIT steps after a split at
@  the earliest). Each blob is a record of BSIZE bytes in the scratch
@  area (U_BLOBS, see scratch.s): its points, and its own values (B_).
@  The physics of one blob is step for step what tools/sim.py does (that
@  one in Python, to tune). Positions are floats in pixels, y down. PX,
@  PY are the positions now, OX, OY one step ago (Verlet: the speed is
@  the difference). QX, QY keep the positions at the start of the step,
@  to draw the blob part of the way between two steps.
@  A blob's size is its mass, in berries: its radius is RU sqrt(mass),
@  so that the area adds up when blobs merge or split.

@ ----------------------------------------------------------------------------
@  blobs_spawn: one round blob at rest at (U_SPAWNX, U_SPAWNY), of mass
@  F_MASS, no tilt; the camera on it
@ ----------------------------------------------------------------------------
blobs_spawn:
        push {r4, r10, r11, lr}
        ldr r10, [r11, #U_BLOBS] @ No blobs
        movs r0, #0
        movs r1, #MAXB
bsp_clear:
        str r0, [r10, #B_ALIVE]
        add r10, r10, #BSIZE
        subs r1, #1
        bne bsp_clear
        ldr r10, [r11, #U_BLOBS] @ Then the first
        ldr r0, [r11, #U_SPAWNX]
        vmov s16, r0
        vcvt.f32.s32 s16, s16
        ldr r0, [r11, #U_SPAWNY]
        vmov s17, r0
        vcvt.f32.s32 s17, s17
        vldr s18, [r11, #F_MASS]
        vldr s19, [r11, #K_ZERO]
        vmov.f32 s20, s19
        bl blob_make
        movs r0, #0
        str r0, [r11, #U_TILT]
        str r0, [r11, #U_CHARGE]
        str r0, [r11, #U_MERGET]
        movs r0, #1
        str r0, [r11, #U_HUD]
        movs r0, #0
        str r0, [r11, #U_BUMP]
        str r0, [r11, #U_IDLE]
        str r0, [r11, #U_GATHER]
        mvn r0, #0
        str r0, [r11, #U_BUMPT]
        vldr s0, [r11, #K_ZERO] @ Straight down
        vstr s0, [r11, #F_SN]
        vstr s0, [r11, #F_PSN]
        vstr s0, [r11, #F_GNX]
        vldr s0, [r11, #K_ONE]
        vstr s0, [r11, #F_CS]
        vstr s0, [r11, #F_PCS]
        vneg.f32 s0, s0
        vstr s0, [r11, #F_GNY]
        vldr s0, [r10, #B_CX]   @ Camera on the blob at once
        vldr s1, [r10, #B_CY]
        vstr s0, [r11, #F_CAMX]
        vstr s1, [r11, #F_CAMY]
        vstr s0, [r11, #F_PCAMX]
        vstr s1, [r11, #F_PCAMY]
        bl blobs_total
        pop {r4, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  blob_make: r10 = a free blob record, s16, s17 = centre, s18 = mass,
@  s19, s20 = speed: a round blob there, alive (at its radius at once)
@    r4 point    r5 unit circle    s21 radius
@ ----------------------------------------------------------------------------
blob_make:
        push {r4, r5, r6, lr}
        vstr s18, [r10, #B_MASS]
        bl radius_wanted
        vmov.f32 s21, s0
        vstr s21, [r10, #B_R]
        ldr r5, =UNIT
        ldr r0, [r11, #U_BASE]
        add r5, r0
        mov r4, r10
        movs r0, #NP
bm_loop:
        vldr s0, [r5]
        vldr s1, [r5, #4]
        vmov.f32 s2, s16
        vmla.f32 s2, s0, s21
        vmov.f32 s3, s17
        vmla.f32 s3, s1, s21
        vstr s2, [r4, #PX]
        vstr s3, [r4, #PY]
        add r1, r4, #QX
        vstr s2, [r1]
        vstr s3, [r1, #4 * NP]
        vsub.f32 s2, s2, s19    @ One step ago: minus the speed
        vsub.f32 s3, s3, s20
        vstr s2, [r4, #OX]
        vstr s3, [r4, #OY]
        movs r1, #0
        str r1, [r4, #CNX]
        str r1, [r4, #CNY]
        adds r4, #4
        adds r5, #8
        subs r0, #1
        bne bm_loop
        movs r0, #0
        str r0, [r10, #B_HURT]
        str r0, [r10, #B_JX]
        str r0, [r10, #B_JY]
        str r0, [r10, #B_GNX]
        vldr s0, [r11, #K_ONE]  @ (out of the ground: up)
        vneg.f32 s0, s0
        vstr s0, [r10, #B_GNY]
        movs r0, #99
        str r0, [r10, #B_AIR]
        movs r0, #1
        str r0, [r10, #B_ALIVE]
        bl blob_centre
        pop {r4, r5, r6, pc}
        .ltorg

@ radius_wanted: r10 = a blob -> s0 = RU sqrt(mass) (uses s1)
radius_wanted:
        vldr s0, [r10, #B_MASS]
        vsqrt.f32 s0, s0
        vldr s1, [r11, #K_RU]
        vmul.f32 s0, s0, s1
        bx lr

@ ----------------------------------------------------------------------------
@  blob_step: r10 = a blob: one step of its physics. All the blob_
@  routines take the blob in r10 and keep it.
@    r10 the blob    r4 point (r10 + 4 k)    r5 count
@    s16 gravity x    s17 gravity y    s18 impulse x    s19 impulse y
@    s20 damping    s21 VMAX    s22 -VMAX
@ ----------------------------------------------------------------------------
blob_step:
        push {r4, r5, lr}
        bl radius_wanted        @ The radius grows (or shrinks) towards
        vldr s1, [r10, #B_R]    @ the size
        vsub.f32 s0, s0, s1
        vldr s2, [r11, #K_GROW]
        vmla.f32 s1, s0, s2
        vstr s1, [r10, #B_R]
        vldr s2, [r11, #K_LFAC] @ Edge length and area wanted
        vmul.f32 s3, s1, s2
        vstr s3, [r10, #B_L0]
        vmul.f32 s3, s1, s1
        vldr s2, [r11, #K_AFAC]
        vmul.f32 s3, s3, s2
        ldr r0, [r11, #U_CHARGE] @ (squashed while the jump key is held)
        cmp r0, #0
        beq bst_area
        vldr s2, [r11, #K_SQUASH]
        vmul.f32 s3, s3, s2
bst_area:
        vstr s3, [r10, #B_AW]
        vldr s0, [r11, #K_G]    @ Gravity
        vldr s1, [r11, #F_SN]
        vmul.f32 s16, s0, s1
        vldr s1, [r11, #F_CS]
        vmul.f32 s17, s0, s1
        vldr s18, [r10, #B_JX]  @ Impulse (jump, hit), given once
        vldr s19, [r10, #B_JY]
        movs r0, #0
        str r0, [r10, #B_JX]
        str r0, [r10, #B_JY]
        vldr s20, [r11, #K_DAMP]
        vldr s21, [r11, #K_VMAX]
        vneg.f32 s22, s21
        mov r4, r10
        movs r5, #NP
bst_move:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        add r0, r4, #QX         @ Where it was, for drawing
        vstr s0, [r0]
        vstr s1, [r0, #4 * NP]
        vldr s2, [r4, #OX]
        vldr s3, [r4, #OY]
        vsub.f32 s2, s0, s2     @ Speed, damped and limited
        vsub.f32 s3, s1, s3
        vmul.f32 s2, s2, s20
        vmul.f32 s3, s3, s20
        vcmp.f32 s2, s21
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s2, s21
        vcmp.f32 s2, s22
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s2, s22
        vcmp.f32 s3, s21
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s3, s21
        vcmp.f32 s3, s22
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s3, s22
        vsub.f32 s4, s0, s18    @ One step ago = now - impulse: the
        vsub.f32 s5, s1, s19    @ impulse becomes speed
        vstr s4, [r4, #OX]
        vstr s5, [r4, #OY]
        vadd.f32 s0, s0, s2     @ Move
        vadd.f32 s0, s0, s16
        vadd.f32 s1, s1, s3
        vadd.f32 s1, s1, s17
        vstr s0, [r4, #PX]
        vstr s1, [r4, #PY]
        movs r0, #0             @ No contact yet
        str r0, [r4, #CNX]
        str r0, [r4, #CNY]
        adds r4, #4
        subs r5, #1
        bne bst_move
        movs r5, #4             @ The constraints, four times
bst_pass:
        bl blob_edges
        bl blob_area
        bl blob_shape
        bl blob_ground
        tst r5, #1              @ (every other time is enough)
        it ne
        blne blob_spans
        subs r5, #1
        bne bst_pass
        bl blob_friction
        bl blob_centre
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  blob_edges: each edge back to its length B_L0, both ends moving
@    r0 point k    r1 point k + 1    r2 count    s16 length wanted
@    s17 one half    s18 EPS
@ ----------------------------------------------------------------------------
blob_edges:
        push {r4, lr}
        vpush {s16-s18}
        vldr s16, [r10, #B_L0]
        vldr s17, [r11, #K_KE]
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

@ ----------------------------------------------------------------------------
@  blob_area: the area back to B_AW: every point moves along the slope of
@  the area (half the perpendicular of its two neighbours' chord), all by
@  the same factor
@    r0 point k    r1 k - 1    r2 k + 1    r3 count
@    s8 area    s9 sum of squared slopes
@ ----------------------------------------------------------------------------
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
        vldr s1, [r11, #K_KA]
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

@ ----------------------------------------------------------------------------
@  blob_shape: every point a little towards where it would be on a
@  circle of radius B_R around the centre, turned as the blob is turned
@  (the turn that best fits the points: cos and sin from the sums of
@  dot and cross products with the unit circle). While squashed, the
@  circle is stretched into an ellipse wide across gravity and flat along
@  it. An outline that folds over itself (going round, a point is behind
@  the one before, seen from the centre) is pulled more, until it unfolds.
@    r0 point    r1 unit circle    r2 count    r3 1 if folded
@    s4, s5 the point before
@    s8 centre x    s9 centre y    s10 r cos    s11 r sin    s12 pull
@ ----------------------------------------------------------------------------
blob_shape:
        push {r4, lr}
        bl centre_now           @ s8, s9 = centre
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
        vldr s0, [r0, #PX]      @ r = p - centre
        vldr s1, [r0, #PY]
        vsub.f32 s0, s0, s8
        vsub.f32 s1, s1, s9
        vldr s2, [r1]           @ q = unit circle point
        vldr s3, [r1, #4]
        vmla.f32 s10, s0, s2    @ cos += r . q
        vmla.f32 s10, s1, s3
        vmla.f32 s11, s2, s1    @ sin += q x r
        vmls.f32 s11, s3, s0
        vmul.f32 s6, s4, s1     @ Behind the point before: folded over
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
        vmul.f32 s0, s10, s10   @ Normalise, times the radius
        vmla.f32 s0, s11, s11
        vsqrt.f32 s0, s0
        vldr s1, [r11, #K_EPS]
        vadd.f32 s0, s0, s1
        vldr s1, [r10, #B_R]
        vdiv.f32 s0, s1, s0
        vmul.f32 s10, s10, s0
        vmul.f32 s11, s11, s0
        vstr s10, [r10, #B_ROT]  @ (the face turns with it)
        vstr s11, [r10, #B_ROTS]
        vldr s12, [r11, #K_KS]  @ s12 = pull, s13, s14 = stretch across
        vldr s13, [r11, #K_ONE] @ and along the ground's normal (a flat
        vmov.f32 s14, s13       @ ellipse while squashed)
        ldr r0, [r11, #U_CHARGE]
        cmp r0, #0
        beq bsh_pull
        vldr s12, [r11, #K_KSQ]
        vldr s13, [r11, #K_SQX]
        vldr s14, [r11, #K_SQY]
bsh_pull:
        vldr s0, [r11, #K_RMIN] @ A bigger blob is pulled less (pull x
        vldr s1, [r10, #B_R]    @ (RMIN / r)^2): it sags more under its
        vdiv.f32 s0, s0, s1     @ weight
        vmul.f32 s0, s0, s0
        vmul.f32 s12, s12, s0
        cmp r3, #0
        beq bsh_flat
        vldr s0, [r11, #K_KS]   @ Folded: pulled by 2 KS at least
        vadd.f32 s0, s0, s0
        vcmp.f32 s12, s0
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s12, s0
bsh_flat:
        vldr s16, [r10, #B_GNX] @ Into the ground: minus the direction
        vneg.f32 s16, s16       @ out of it
        vldr s17, [r10, #B_GNY]
        vneg.f32 s17, s17
        mov r1, r4
        mov r0, r10
        movs r2, #NP
bsh_move:
        vldr s2, [r1]           @ o = (c q.x - s q.y, s q.x + c q.y)
        vldr s3, [r1, #4]
        vmul.f32 s4, s10, s2
        vmls.f32 s4, s11, s3
        vmul.f32 s5, s11, s2
        vmla.f32 s5, s10, s3
        vmul.f32 s6, s4, s17    @ a = o across the normal (n = s16, s17)
        vmls.f32 s6, s5, s16    @   = o.x n.y - o.y n.x
        vmul.f32 s7, s4, s16    @ b = o along it = o.x n.x + o.y n.y
        vmla.f32 s7, s5, s17
        vmul.f32 s6, s6, s13    @ stretched
        vmul.f32 s7, s7, s14
        vmul.f32 s4, s6, s17    @ goal = centre + (a n.y + b n.x,
        vmla.f32 s4, s7, s16    @                 b n.y - a n.x)
        vadd.f32 s4, s4, s8
        vmul.f32 s5, s7, s17
        vmls.f32 s5, s6, s16
        vadd.f32 s5, s5, s9
        vldr s0, [r0, #PX]      @ p += (goal - p) * pull
        vldr s1, [r0, #PY]
        vsub.f32 s4, s4, s0
        vsub.f32 s5, s5, s1
        vmla.f32 s0, s4, s12
        vmla.f32 s1, s5, s12
        vstr s0, [r0, #PX]
        vstr s1, [r0, #PY]
        adds r0, #4
        adds r1, #8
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
        movs r0, #NP
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vdiv.f32 s8, s8, s0
        vdiv.f32 s9, s9, s0
        bx lr

@ ----------------------------------------------------------------------------
@  blob_ground: points inside the ground (closer to its edge than RP)
@  are pushed out along the field's slope; the direction is kept for
@  friction. A point that went past the middle of a thin ledge goes back
@  towards the blob's centre: out along the slope would be through it.
@    r4 point    r6 count    s16 RP    s8, s9 centre (from blob_shape)
@ ----------------------------------------------------------------------------
blob_ground:
        push {r4, r6, lr}
        vpush {s16}
        vldr s16, [r11, #K_RP]
        mov r4, r10
        movs r6, #NP
bg_loop:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        bl field_at             @ s0 = distance, s1, s2 = slope
        vcmp.f32 s0, s16
        vmrs APSR_nzcv, fpscr
        bge bg_next
        vmul.f32 s3, s1, s1     @ Slope's length
        vmla.f32 s3, s2, s2
        vsqrt.f32 s3, s3
        vldr s4, [r11, #K_EPS]
        vcmp.f32 s3, s4
        vmrs APSR_nzcv, fpscr
        bgt bg_dir
        vldr s1, [r11, #K_ZERO] @ No slope (deep inside): straight up
        vldr s2, [r11, #K_ONE]
        vneg.f32 s2, s2
        vldr s3, [r11, #K_ONE]
bg_dir:
        vdiv.f32 s1, s1, s3
        vdiv.f32 s2, s2, s3
        vsub.f32 s0, s16, s0    @ Out by RP - distance
        vldr s3, [r4, #PX]
        vldr s4, [r4, #PY]
        vsub.f32 s5, s8, s3     @ Would that be away from its centre, by
        vsub.f32 s6, s9, s4     @ more than 4 pixels? It is past the middle
        vmul.f32 s7, s1, s5     @ of a thin ledge
        vmla.f32 s7, s2, s6
        vldr s10, [r11, #K_HALF]
        vmul.f32 s10, s10, s10
        vldr s11, [r11, #K_16]
        vmul.f32 s10, s10, s11
        vadd.f32 s7, s7, s10
        vcmp.f32 s7, #0.0
        vmrs APSR_nzcv, fpscr
        bge bg_out
        vmul.f32 s7, s5, s5     @ Back towards the centre, 4 pixels
        vmla.f32 s7, s6, s6
        vsqrt.f32 s7, s7
        vdiv.f32 s1, s5, s7
        vdiv.f32 s2, s6, s7
        vmov.f32 s0, s10
bg_out:
        vmla.f32 s3, s1, s0
        vmla.f32 s4, s2, s0
        vstr s3, [r4, #PX]
        vstr s4, [r4, #PY]
        vstr s1, [r4, #CNX]
        vstr s2, [r4, #CNY]
bg_next:
        adds r4, #4
        subs r6, #1
        bne bg_loop
        vpop {s16}
        pop {r4, r6, pc}

@ ----------------------------------------------------------------------------
@  blob_spans: a corner of the ground narrower than the gap between two
@  points would go in through the edge: the middle of each edge longer
@  than 4 pixels goes out of the ground too, with both its ends, into
@  the blob (the field's slope would not do: in the tip of a thin ledge
@  it points across the ledge, not out of the tip)
@    r4 point    r5 the next one    r6 count
@ ----------------------------------------------------------------------------
blob_spans:
        push {r4-r6, lr}
        add r4, r10, #4 * NP - 4 @ (from the last point to the first)
        mov r5, r10
        movs r6, #NP
bs_loop:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        vldr s2, [r5, #PX]
        vldr s3, [r5, #PY]
        vsub.f32 s4, s2, s0
        vsub.f32 s5, s3, s1
        vmul.f32 s4, s4, s4
        vmla.f32 s4, s5, s5
        vldr s5, [r11, #K_16]
        vcmp.f32 s4, s5
        vmrs APSR_nzcv, fpscr
        ble bs_next
        vldr s4, [r11, #K_HALF]
        vadd.f32 s0, s0, s2
        vmul.f32 s0, s0, s4
        vadd.f32 s1, s1, s3
        vmul.f32 s1, s1, s4
        bl field_at             @ s0 = distance
        vldr s3, [r11, #K_RP]
        vsub.f32 s0, s3, s0     @ Out by RP - distance
        vcmp.f32 s0, #0.0
        vmrs APSR_nzcv, fpscr
        ble bs_next
        vldr s3, [r11, #K_ONE]  @ (2 pixels at most)
        vadd.f32 s3, s3, s3
        vcmp.f32 s0, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s0, s3
        vldr s1, [r4, #PY]      @ Into the blob: e = (ex, ey) turned,
        vldr s2, [r5, #PY]      @ (-ey, ex), length 1
        vsub.f32 s1, s1, s2
        vldr s2, [r5, #PX]
        vldr s3, [r4, #PX]
        vsub.f32 s2, s2, s3
        vmul.f32 s3, s1, s1
        vmla.f32 s3, s2, s2
        vsqrt.f32 s3, s3
        vdiv.f32 s1, s1, s3
        vdiv.f32 s2, s2, s3
        mov r0, r4
        bl bs_out
        mov r0, r5
        bl bs_out
bs_next:
        mov r4, r5
        adds r5, #4
        subs r6, #1
        bne bs_loop
        pop {r4-r6, pc}
bs_out:                         @ The point r0 by s0 along s1, s2
        vldr s3, [r0, #PX]
        vldr s4, [r0, #PY]
        vmla.f32 s3, s1, s0
        vmla.f32 s4, s2, s0
        vstr s3, [r0, #PX]
        vstr s4, [r0, #PY]
        ldr r1, [r0, #CNX]      @ It touches the ground, if it did not
        ldr r2, [r0, #CNY]
        orrs r1, r1, r2
        it ne
        bxne lr
        vstr s1, [r0, #CNX]
        vstr s2, [r0, #CNY]
        bx lr

@ ----------------------------------------------------------------------------
@  blob_friction: a point touching the ground loses FRIC of its sliding
@  speed (along the ground), so the ring rolls; on ice, FRIC / 256 only.
@  B_AIR: steps since any point touched.
@    r0 point    r1 count    r2 1 if any touched    s9 FRIC / 256
@ ----------------------------------------------------------------------------
blob_friction:
        push {r4, lr}
        vldr s8, [r11, #K_FRIC]
        vldr s9, [r11, #K_16]
        vdiv.f32 s10, s8, s9
        vdiv.f32 s9, s10, s9
        mov r0, r10
        movs r1, #NP
        movs r2, #0
bf_loop:
        ldr r3, [r0, #CNX]      @ Touching? (a direction is never 0, 0)
        ldr r12, [r0, #CNY]
        orrs r3, r3, r12
        beq bf_next
        movs r2, #1
        vldr s0, [r0, #CNX]
        vldr s1, [r0, #CNY]
        vldr s2, [r0, #PX]      @ Speed
        vldr s3, [r0, #PY]
        vldr s4, [r0, #OX]
        vldr s5, [r0, #OY]
        vsub.f32 s2, s2, s4
        vsub.f32 s3, s3, s5
        vmul.f32 s6, s2, s0     @ Across the ground: vn = v . n
        vmla.f32 s6, s3, s1
        vmls.f32 s2, s6, s0     @ Along it: t = v - vn n
        vmls.f32 s3, s6, s1
        vldr s0, [r0, #PX]      @ Its block (64 x 32 pixels): ice?
        vldr s1, [r0, #PY]
        vcvt.s32.f32 s0, s0
        vcvt.s32.f32 s1, s1
        vmov r3, s0
        vmov r12, s1
        asr r3, r3, #6
        asr r12, r12, #5
        ldr r4, [r11, #U_GH]    @ (above and below the field: its edge)
        subs r4, #1
        cmp r12, r4, asr #2
        it gt
        asrgt r12, r4, #2
        cmp r12, #0
        it lt
        movlt r12, #0
        ldr r4, [r11, #U_GW]
        mla r3, r12, r4, r3
        ldr r4, [r11, #U_FIELD]
        ldrh r3, [r4, r3, lsl #1]
        vmov.f32 s0, s8
        tst r3, #0x8000
        it ne
        vmovne.f32 s0, s9
        vmla.f32 s4, s2, s0     @ One step ago += t * FRIC
        vmla.f32 s5, s3, s0
        vstr s4, [r0, #OX]
        vstr s5, [r0, #OY]
bf_next:
        adds r0, #4
        subs r1, #1
        bne bf_loop
        ldr r0, [r10, #B_AIR]
        adds r0, #1
        cmp r0, #99
        it gt
        movgt r0, #99
        cmp r2, #0
        it ne
        movne r0, #0
        str r0, [r10, #B_AIR]
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  blob_centre: B_CX, B_CY = mean of the points, B_VX, B_VY = their mean
@  speed
@ ----------------------------------------------------------------------------
blob_centre:
        push {lr}
        bl centre_now
        vstr s8, [r10, #B_CX]
        vstr s9, [r10, #B_CY]
        vldr s10, [r11, #K_ZERO]
        vmov.f32 s11, s10
        mov r0, r10
        movs r2, #NP
bc_loop:
        vldr s0, [r0, #PX]
        vldr s1, [r0, #OX]
        vsub.f32 s0, s0, s1
        vadd.f32 s10, s10, s0
        vldr s0, [r0, #PY]
        vldr s1, [r0, #OY]
        vsub.f32 s0, s0, s1
        vadd.f32 s11, s11, s0
        adds r0, #4
        subs r2, #1
        bne bc_loop
        movs r0, #NP
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vdiv.f32 s10, s10, s0
        vdiv.f32 s11, s11, s0
        vstr s10, [r10, #B_VX]
        vstr s11, [r10, #B_VY]
        pop {pc}

@ ----------------------------------------------------------------------------
@  field_at: s0 = x, s1 = y (pixels) -> s0 = distance to the edge of the
@  ground (negative inside), s1, s2 = its slope (per pixel)
@  Bilinear between the four samples around the point; outside the
@  field, the nearest samples. Uses r0-r3, r12, s0-s7.
@ ----------------------------------------------------------------------------
field_at:
        vldr s7, [r11, #K_INVC]
        vmul.f32 s0, s0, s7     @ In samples
        vmul.f32 s1, s1, s7
        vcvt.s32.f32 s2, s0     @ Cell (towards 0: clamped below anyway)
        vmov r0, s2
        vcvt.s32.f32 s2, s1
        vmov r1, s2
        ldr r2, [r11, #U_LW]
        lsr r2, r2, #3
        subs r2, #1
        cmp r0, r2              @ 0 <= i <= width / 8 - 1
        it gt
        movgt r0, r2
        cmp r0, #0
        it lt
        movlt r0, #0
        ldr r2, [r11, #U_GH]
        subs r2, #2
        cmp r1, r2              @ 0 <= j <= gh - 2
        it gt
        movgt r1, r2
        cmp r1, #0
        it lt
        movlt r1, #0
        vmov s2, r0             @ fx = u - i, fy = v - j, in 0..1
        vcvt.f32.s32 s2, s2
        vsub.f32 s0, s0, s2
        vmov s2, r1
        vcvt.f32.s32 s2, s2
        vsub.f32 s1, s1, s2
        vldr s2, [r11, #K_ZERO]
        vldr s3, [r11, #K_ONE]
        vcmp.f32 s0, s2
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s0, s2
        vcmp.f32 s0, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s0, s3
        vcmp.f32 s1, s2
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s1, s2
        vcmp.f32 s1, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s1, s3
        push {r4-r6, lr}        @ The four samples around
        mov r4, r0
        mov r5, r1
        bl sample               @ a00
        mov r6, r0
        adds r0, r4, #1
        mov r1, r5
        bl sample               @ a10
        vmov s3, r0
        mov r0, r4
        adds r1, r5, #1
        bl sample               @ a01
        vmov s4, r0
        adds r0, r4, #1
        adds r1, r5, #1
        bl sample               @ a11
        mov r3, r0
        vmov r1, s3
        vmov r2, s4
        mov r0, r6
        pop {r4-r6, lr}
        vmov s2, r0
        vcvt.f32.s32 s2, s2
        vmov s3, r1
        vcvt.f32.s32 s3, s3
        vmov s4, r2
        vcvt.f32.s32 s4, s4
        vmov s5, r3
        vcvt.f32.s32 s5, s5
        vsub.f32 s3, s3, s2     @ s3 = a10 - a00
        vsub.f32 s5, s5, s4     @ s5 = a11 - a01
        vmla.f32 s2, s3, s0     @ top = a00 + (a10 - a00) fx
        vmla.f32 s4, s5, s0     @ bottom = a01 + (a11 - a01) fx
        vsub.f32 s6, s5, s3     @ slope x = (a10 - a00)
        vmla.f32 s3, s6, s1     @   + ((a11 - a01) - (a10 - a00)) fy
        vsub.f32 s4, s4, s2     @ slope y = bottom - top
        vmla.f32 s2, s4, s1     @ d = top + (bottom - top) fy
        vldr s6, [r11, #K_INVQ]
        vmul.f32 s0, s2, s6     @ In pixels
        vmul.f32 s6, s6, s7     @ Slopes: per sample -> per pixel
        vmul.f32 s1, s3, s6
        vmul.f32 s2, s4, s6
        bx lr
        .ltorg

@ sample: r0 = i, r1 = j -> r0 = sample (i, j) of the field (uses r1-r3)
sample:
        ldr r2, [r11, #U_GW]    @ Block number
        lsr r3, r1, #2
        mul r3, r3, r2
        add r3, r3, r0, lsr #3
        ldr r2, [r11, #U_FIELD]
        ldrh r3, [r2, r3, lsl #1]
        bfc r3, #15, #1         @ (bit 15: ice)
        ldr r2, [r11, #U_BLK]   @ Its byte
        add r2, r2, r3, lsl #5
        and r1, r1, #3
        add r2, r2, r1, lsl #3
        and r0, r0, #7
        ldrsb r0, [r2, r0]
        bx lr

@ ============================================================================
@  All the blobs
@ ============================================================================

@ ----------------------------------------------------------------------------
@  blobs_step: one step for every blob: its physics, then the blobs push
@  each other apart, or merge when they may, then the totals (F_CX...)
@ ----------------------------------------------------------------------------
blobs_step:
        push {r4, r10, r11, lr}
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
bss_loop:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        it ne
        blne blob_step
        add r10, r10, #BSIZE
        subs r4, #1
        bne bss_loop
        ldr r0, [r11, #U_MERGET]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r11, #U_MERGET]
        bl blobs_pairs
        bl blobs_total
        pop {r4, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  blobs_pairs: for every two blobs (r6, r7): if they touch and may
@  merge, the smaller goes into the bigger; else the points of each that
@  are inside the other's outline are pushed out of it (collide), and
@  blobs deep in each other go apart as a whole
@    r6, r7 the two blobs    r8, r9 counters    s28 deepest, squared
@ ----------------------------------------------------------------------------
blobs_pairs:
        push {r4-r10, lr}
        vpush {s16-s28}
        ldr r0, [r11, #U_MERGET]
        cmp r0, #0
        it ne
        blne blobs_boxes
        ldr r6, [r11, #U_BLOBS]
        movs r8, #MAXB
bp_i:
        ldr r0, [r6, #B_ALIVE]
        cmp r0, #0
        beq bp_inext
        add r7, r6, #BSIZE
        subs r9, r8, #1
bp_j:
        cmp r9, #0
        beq bp_inext
        ldr r0, [r7, #B_ALIVE]
        cmp r0, #0
        beq bp_jnext
        ldr r0, [r6, #B_ALIVE]  @ (i may have merged away meanwhile)
        cmp r0, #0
        beq bp_inext
        ldr r0, [r11, #U_MERGET]
        cmp r0, #0
        bne bp_push
        vldr s0, [r6, #B_CX]    @ Distance between the centres
        vldr s1, [r6, #B_CY]
        vldr s2, [r7, #B_CX]
        vldr s3, [r7, #B_CY]
        vsub.f32 s0, s2, s0
        vsub.f32 s1, s3, s1
        vmul.f32 s4, s0, s0
        vmla.f32 s4, s1, s1
        vldr s5, [r6, #B_R]     @ against the radii
        vldr s6, [r7, #B_R]
        vadd.f32 s7, s5, s6
        vmul.f32 s7, s7, s7
        vcmp.f32 s4, s7
        vmrs APSR_nzcv, fpscr
        bge bp_jnext            @ Far apart
        mov r0, r6              @ Merge: the smaller into the bigger
        mov r1, r7
        bl blob_merge
        b bp_jnext
bp_push:
        bl boxes_meet
        beq bp_jnext
        vldr s28, [r11, #K_ZERO]
        mov r10, r7             @ Each one's points out of the other
        mov r0, r6
        bl collide
        mov r10, r6
        mov r0, r7
        bl collide
        movs r0, #9             @ A point was more than 3 pixels inside:
        vmov s0, r0             @ the whole blobs go apart, by a quarter
        vcvt.f32.s32 s0, s0     @ of the depth each, 2 pixels at most
        vcmp.f32 s28, s0
        vmrs APSR_nzcv, fpscr
        ble bp_jnext
        vldr s0, [r6, #B_CX]
        vldr s1, [r6, #B_CY]
        vldr s2, [r7, #B_CX]
        vldr s3, [r7, #B_CY]
        vsub.f32 s0, s2, s0
        vsub.f32 s1, s3, s1
        vmul.f32 s2, s0, s0
        vmla.f32 s2, s1, s1
        vsqrt.f32 s2, s2
        vldr s3, [r11, #K_EPS]
        vadd.f32 s2, s2, s3
        vsqrt.f32 s3, s28
        vldr s4, [r11, #K_HALF]
        vmul.f32 s3, s3, s4
        vmul.f32 s3, s3, s4
        vldr s4, [r11, #K_ONE]
        vadd.f32 s4, s4, s4
        vcmp.f32 s3, s4
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s3, s4
        vdiv.f32 s3, s3, s2
        vmul.f32 s0, s0, s3
        vmul.f32 s1, s1, s3
        bl apart
bp_jnext:
        add r7, r7, #BSIZE
        subs r9, #1
        b bp_j
bp_inext:
        add r6, r6, #BSIZE
        subs r8, #1
        bne bp_i
        vpop {s16-s28}
        pop {r4-r10, pc}

@ blobs_boxes: B_X0, B_X1, B_Y0, B_Y1 of every blob = its bounding box
@ (uses r0-r3, s0-s5)
blobs_boxes:
        ldr r0, [r11, #U_BLOBS]
        movs r1, #MAXB
bb_blob:
        ldr r2, [r0, #B_ALIVE]
        cmp r2, #0
        beq bb_next
        vldr s2, [r0, #PX]
        vmov.f32 s3, s2
        vldr s4, [r0, #PY]
        vmov.f32 s5, s4
        mov r2, r0
        movs r3, #NP
bb_point:
        vldr s0, [r2, #PX]
        vldr s1, [r2, #PY]
        vcmp.f32 s0, s2
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s2, s0
        vcmp.f32 s0, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s3, s0
        vcmp.f32 s1, s4
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s4, s1
        vcmp.f32 s1, s5
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s5, s1
        adds r2, #4
        subs r3, #1
        bne bb_point
        vstr s2, [r0, #B_X0]
        vstr s3, [r0, #B_X1]
        vstr s4, [r0, #B_Y0]
        vstr s5, [r0, #B_Y1]
bb_next:
        add r0, r0, #BSIZE
        subs r1, #1
        bne bb_blob
        bx lr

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


@ blob_merge: r0, r1 = two blobs that touch: the one with less mass goes
@ into the other (its mass added, its speed shared out), and is gone
blob_merge:
        push {r4, lr}
        vldr s0, [r0, #B_MASS]
        vldr s1, [r1, #B_MASS]
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        bge bmg_order
        mov r2, r0              @ r0 = the bigger
        mov r0, r1
        mov r1, r2
        vmov.f32 s2, s0
        vmov.f32 s0, s1
        vmov.f32 s1, s2
bmg_order:
        vadd.f32 s2, s0, s1
        vstr s2, [r0, #B_MASS]
        movs r2, #0
        str r2, [r1, #B_ALIVE]
        ldr r2, [r11, #U_NBLOB]
        subs r2, #1
        str r2, [r11, #U_NBLOB]
        ldr r0, =SFX_MERGE
        bl sfx_play
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  blobs_total: F_CX, F_CY, F_VX, F_VY = centre and speed of all the
@  blobs (weighted by mass), F_MASS = their mass, F_GNX, F_GNY = the
@  biggest one's direction out of the ground, U_NBLOB = how many
@    r4 count    r5 alive    r6 biggest    s16-s20 sums    s21 biggest mass
@ ----------------------------------------------------------------------------
blobs_total:
        push {r4-r6, r10, r11, lr}
        vldr s16, [r11, #K_ZERO]
        vmov.f32 s17, s16
        vmov.f32 s18, s16
        vmov.f32 s19, s16
        vmov.f32 s20, s16
        vmov.f32 s21, s16
        ldr r10, [r11, #U_BLOBS]
        mov r6, r10
        movs r4, #MAXB
        movs r5, #0
bt_loop:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq bt_next
        adds r5, #1
        vldr s0, [r10, #B_MASS]
        vadd.f32 s20, s20, s0
        vldr s1, [r10, #B_CX]
        vmla.f32 s16, s1, s0
        vldr s1, [r10, #B_CY]
        vmla.f32 s17, s1, s0
        vldr s1, [r10, #B_VX]
        vmla.f32 s18, s1, s0
        vldr s1, [r10, #B_VY]
        vmla.f32 s19, s1, s0
        vcmp.f32 s0, s21
        vmrs APSR_nzcv, fpscr
        ble bt_next
        vmov.f32 s21, s0
        mov r6, r10
bt_next:
        add r10, r10, #BSIZE
        subs r4, #1
        bne bt_loop
        str r5, [r11, #U_NBLOB]
        cmp r5, #0
        beq bt_done
        vstr s20, [r11, #F_MASS]
        vdiv.f32 s16, s16, s20
        vdiv.f32 s17, s17, s20
        vdiv.f32 s18, s18, s20
        vdiv.f32 s19, s19, s20
        vstr s16, [r11, #F_CX]
        vstr s17, [r11, #F_CY]
        vstr s18, [r11, #F_VX]
        vstr s19, [r11, #F_VY]
        vldr s0, [r6, #B_GNX]
        vldr s1, [r6, #B_GNY]
        vstr s0, [r11, #F_GNX]
        vstr s1, [r11, #F_GNY]
bt_done:
        pop {r4-r6, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  blobs_split: the biggest blob splits into as many pieces as there are
@  free records (and whole berries of mass), each with an equal share of
@  its mass, flying apart from its centre
@    r4 piece    r5 pieces    r6 record    r7 count    r8 the blob
@    s16, s17 its centre    s18 mass of a piece    s19, s20 its speed
@    s22, s23 the blob's speed    s24 how far out    s25 speed out
@ ----------------------------------------------------------------------------
blobs_split:
        push {r4-r8, r10, r11, lr}
        ldr r8, [r11, #U_BLOBS] @ r8 = the biggest, r5 = free records + 1
        ldr r6, [r11, #U_BLOBS]
        movs r7, #MAXB
        movs r5, #1
        vldr s21, [r11, #K_ZERO]
bsl_find:
        ldr r0, [r6, #B_ALIVE]
        cmp r0, #0
        it eq
        addeq r5, #1
        beq bsl_fnext
        vldr s0, [r6, #B_MASS]
        vcmp.f32 s0, s21
        vmrs APSR_nzcv, fpscr
        ble bsl_fnext
        vmov.f32 s21, s0
        mov r8, r6
bsl_fnext:
        add r6, r6, #BSIZE
        subs r7, #1
        bne bsl_find
        vcvt.s32.f32 s0, s21    @ No more pieces than whole berries
        vmov r0, s0
        cmp r5, r0
        it gt
        movgt r5, r0
        cmp r5, #2
        blt bsl_done            @ (too small, or no room)
        vmov s0, r5
        vcvt.f32.s32 s0, s0
        vdiv.f32 s18, s21, s0   @ s18 = mass of a piece
        vldr s16, [r8, #B_CX]
        vldr s17, [r8, #B_CY]
        vldr s22, [r8, #B_VX]
        vldr s23, [r8, #B_VY]
        vldr s24, [r8, #B_R]    @ Pieces start half way out, flying out
        vldr s0, [r11, #K_HALF]
        vmul.f32 s24, s24, s0
        vldr s25, [r11, #K_SPLITV]
        ldr r6, =UNIT           @ r6 = the unit circle, a step of NP / r5
        ldr r0, [r11, #U_BASE]  @ points between pieces
        add r6, r0
        movs r0, #NP * 8
        udiv r7, r0, r5
        bic r7, r7, #7
        mov r10, r8             @ The first piece is the blob itself
        movs r4, #0
bsl_piece:
        vldr s0, [r6]           @ Its direction
        vldr s1, [r6, #4]
        vpush {s16, s17}
        vmla.f32 s16, s0, s24
        vmla.f32 s17, s1, s24
        vmov.f32 s19, s22
        vmla.f32 s19, s0, s25
        vmov.f32 s20, s23
        vmla.f32 s20, s1, s25
        bl blob_make
        vpop {s16, s17}
        add r6, r6, r7
        adds r4, #1
        cmp r4, r5
        bge bsl_made
        ldr r10, [r11, #U_BLOBS] @ The next free record
bsl_free:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq bsl_piece
        add r10, r10, #BSIZE
        b bsl_free
bsl_made:
        movs r0, #MERGE_WAIT
        str r0, [r11, #U_MERGET]
        ldr r0, =SFX_SPLIT
        bl sfx_play
        bl blobs_total
bsl_done:
        pop {r4-r8, r10, r11, pc}
        .ltorg
