@ ============================================================================
@  One point: how fast it escapes, and its grey
@ ============================================================================
@  z = z^2 + c over and over, until |z| > 2 or U_MAXIT times. In terms of
@  x and y:   x' = x^2 - y^2 + cx     y' = 2 x y + cy
@  The relatives change a sign: Burning Ship takes |2 x y|, Tricorn
@  - 2 x y, Celtic |x^2 - y^2|. For a Julia set, z starts at the point and c
@  is fixed; otherwise z starts at 0 (here at c, the same one step later).
@  An orbit that comes back exactly to where it was (checked against a
@  place noted every 64 turns) never escapes: no need to go on.

@ point: the point U_PX, U_PY -> r0 = grey 0 (white) to 64 (black);
@ U_NIT = iterations
point:
        push {r4-r11, lr}
        ldr r0, [r11, #S_Z]
        cmp r0, #FASTZ
        bgt pt_deep
        ldr r0, [r11, #U_PX + 4]
        ldr r1, [r11, #U_PY + 4]
        ldr r4, [r11, #S_JULIA]
        cmp r4, #0
        itee ne
        ldrne r2, [r11, #S_CX + 4]
        moveq r2, r0
        moveq r3, r1
        it ne
        ldrne r3, [r11, #S_CY + 4]
        ldr r4, [r11, #U_MAXIT]
        ldr r5, [r11, #S_KIND]
        cmp r5, #0
        bne pt_other
        ldr r6, [r11, #S_JULIA]
        cmp r6, #0
        bne pt_mandel
@ In the main cardioid or the disc on its left: never escapes
@ q = (x - 1/4)^2 + y^2:  q (q + x - 1/4) < y^2 / 4;  (x + 1)^2 + y^2 < 1/16
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vldr s2, pt_q28
        vmul.f32 s0, s0, s2
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vmul.f32 s1, s1, s2
        vmul.f32 s1, s1, s1
        vldr s3, pt_quarter
        vsub.f32 s4, s0, s3
        vmul.f32 s5, s4, s4
        vadd.f32 s5, s5, s1
        vadd.f32 s4, s4, s5
        vmul.f32 s4, s4, s5
        vmul.f32 s5, s1, s3
        vcmp.f32 s4, s5
        vmrs APSR_nzcv, fpscr
        blt pt_inside
        vldr s4, pt_onef
        vadd.f32 s0, s0, s4
        vmul.f32 s0, s0, s0
        vadd.f32 s0, s0, s1
        vmul.f32 s4, s3, s3
        vcmp.f32 s0, s4
        vmrs APSR_nzcv, fpscr
        blt pt_inside
@ The fast loop: r0, r1 = z    r2, r3 = c    r4 = turns left    r6:r5 = x^2
@ r8:r7 = y^2    r9, lr = where the orbit was
pt_mandel:
        mov r9, r0
        mov lr, r1
pt_loop:
        smull r5, r6, r0, r0
        smull r7, r8, r1, r1
        add r10, r6, r8         @ |z|^2 > 4? (Q8.24)
        cmp r10, #0x04000000
        bgt pt_out
        smull r10, r12, r0, r1
        lsl r1, r12, #5         @ 2 x y, Q8.56 -> Q4.28
        orr r1, r1, r10, lsr #27
        add r1, r1, r3
        subs r5, r5, r7
        sbc r6, r6, r8
        lsl r0, r6, #4
        orr r0, r0, r5, lsr #28
        add r0, r0, r2
        cmp r0, r9
        it eq
        cmpeq r1, lr
        beq pt_inside
        tst r4, #63
        itt eq
        moveq r9, r0
        moveq lr, r1
        subs r4, #1
        bne pt_loop
        b pt_inside
@ The relatives: the same, with r9 = kind
pt_other:
        mov r9, r5
pt_oloop:
        smull r5, r6, r0, r0
        smull r7, r8, r1, r1
        add r10, r6, r8
        cmp r10, #0x04000000
        bgt pt_out
        smull r10, r12, r0, r1
        lsl r1, r12, #5
        orr r1, r1, r10, lsr #27
        subs r5, r5, r7
        sbc r6, r6, r8
        lsl r0, r6, #4
        orr r0, r0, r5, lsr #28
        cmp r9, #2
        beq pt_tri
        bgt pt_celt
        cmp r1, #0
        it lt
        neglt r1, r1
        b pt_onext
pt_tri:
        neg r1, r1
        b pt_onext
pt_celt:
        cmp r0, #0
        it lt
        neglt r0, r0
pt_onext:
        add r1, r1, r3
        add r0, r0, r2
        subs r4, #1
        bne pt_oloop
@ It never escaped: black or white
pt_inside:
        ldr r0, [r11, #U_MAXIT]
        str r0, [r11, #U_NIT]
        ldr r0, [r11, #S_INSIDE]
        cmp r0, #0
        ite eq
        moveq r0, #64
        movne r0, #0
        pop {r4-r11, pc}

@ It escaped, with r4 turns left, at z = r0, r1 (Q4.28), c = r2, r3
@ The bare count makes steps. A smooth one: four more turns in floating
@ point, then  n + 5 - log2(log2 |z|)
pt_out:
        ldr r5, [r11, #U_MAXIT]
        subs r5, r5, r4         @ r5 = turns done
        str r5, [r11, #U_NIT]
        ldr r6, [r11, #S_SHADE]
        cmp r6, #1
        bne pt_smooth
        and r0, r5, #1          @ Bands: odd or even
        lsl r0, r0, #6
        pop {r4-r11, pc}
pt_smooth:
        vldr s8, pt_q28
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vmul.f32 s0, s0, s8
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vmul.f32 s1, s1, s8
        vmov s2, r2
        vcvt.f32.s32 s2, s2
        vmul.f32 s2, s2, s8
        vmov s3, r3
        vcvt.f32.s32 s3, s3
        vmul.f32 s3, s3, s8
        ldr r7, [r11, #S_KIND]
        movs r8, #4
pt_more:
        vmul.f32 s4, s0, s0
        vmul.f32 s5, s1, s1
        vmul.f32 s1, s0, s1
        vadd.f32 s1, s1, s1
        vsub.f32 s0, s4, s5
        cmp r7, #1
        it eq
        vabseq.f32 s1, s1
        cmp r7, #2
        it eq
        vnegeq.f32 s1, s1
        cmp r7, #3
        it eq
        vabseq.f32 s0, s0
        vadd.f32 s0, s0, s2
        vadd.f32 s1, s1, s3
        subs r8, #1
        bne pt_more
        vmul.f32 s0, s0, s0
        vmla.f32 s0, s1, s1
        bl log2f
        vldr s1, pt_halff
        vmul.f32 s0, s0, s1     @ log2 |z|
        bl log2f
        vmov s1, r5
        vcvt.f32.s32 s1, s1
        vsub.f32 s0, s1, s0     @ (+ 5: always positive)
        vldr s1, pt_five
        vadd.f32 s0, s0, s1
        vcmp.f32 s0, #0.0
        vmrs APSR_nzcv, fpscr
        it lt
        vsublt.f32 s0, s0, s0
        vsqrt.f32 s0, s0        @ t = sqrt(count) contrast / 10: the
        ldr r0, [r11, #S_CONT]  @ greys go round once per unit
        vmov s1, r0
        vcvt.f32.s32 s1, s1
        vmul.f32 s0, s0, s1
        vldr s1, pt_tenth
        vmul.f32 s0, s0, s1
        vcvt.s32.f32 s1, s0     @ Its fraction
        vcvt.f32.s32 s1, s1
        vsub.f32 s0, s0, s1
        cmp r6, #2
        beq pt_lines
        vldr s1, pt_128         @ | 128 t - 64 |
        vmul.f32 s0, s0, s1
        vcvt.s32.f32 s0, s0
        vmov r0, s0
        subs r0, #64
        it lt
        neglt r0, r0
        pop {r4-r11, pc}
pt_lines:
        vldr s1, pt_quarter
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        ite lt
        movlt r0, #64
        movge r0, #0
        pop {r4-r11, pc}

@ log2f: s0 > 0 -> s0 = log2 s0, to about 0.01 (uses r0, r1, s1, s2)
log2f:
        vmov r0, s0
        ubfx r1, r0, #23, #8
        sub r1, r1, #127        @ Exponent
        bic r0, r0, #0xFF000000
        bic r0, r0, #0x00800000
        orr r0, r0, #0x3F800000
        vmov s0, r0             @ m in 1..2: log2 m = about
        vldr s1, pt_onef        @ f (1.346 - 0.346 f), f = m - 1
        vsub.f32 s0, s0, s1
        vldr s1, pt_l1
        vldr s2, pt_l2
        vmls.f32 s1, s0, s2
        vmul.f32 s0, s0, s1
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vadd.f32 s0, s0, s1
        bx lr
        .align 2
pt_q28:         .word 0x31800000 @ 2^-28
pt_quarter:     .word 0x3E800000
pt_halff:       .word 0x3F000000
pt_onef:        .word 0x3F800000
pt_five:        .word 0x40A00000
pt_tenth:       .word 0x3DCCCCCD
pt_128:         .word 0x43000000
pt_l1:          .word 0x3FAC49BA @ 1.346
pt_l2:          .word 0x3EB126E9 @ 0.346
        .ltorg

@ ----------------------------------------------------------------------------
@  The deep loop, on 64 bits. x^2 (Q8.56) is the high half of the 128-bit
@  square: with x = a 2^32 + b, that is a a + 2 (a b) / 2^32, the rest
@  (b b) is too small to matter.
@    r1:r0 = |x|    r3:r2 = |y|    r4 turns left    r5 1 if x y < 0
@    r7:r6 = x^2    r9:r8 = y^2    r10, r12, lr scratch
@    U_KX, U_KY = c
@ ----------------------------------------------------------------------------
pt_deep:
        ldrd r0, r1, [r11, #U_PX]
        ldrd r2, r3, [r11, #U_PY]
        ldr r4, [r11, #S_JULIA]
        cmp r4, #0
        bne pd_julia
        strd r0, r1, [r11, #U_KX]
        strd r2, r3, [r11, #U_KY]
        b pt_dgo
pd_julia:
        ldrd r4, r5, [r11, #S_CX]
        strd r4, r5, [r11, #U_KX]
        ldrd r4, r5, [r11, #S_CY]
        strd r4, r5, [r11, #U_KY]
pt_dgo:
        ldr r4, [r11, #U_MAXIT]
pt_dloop:
        eor r5, r1, r3          @ Sign of x y
        cmp r1, #0
        bge pd_xpos
        rsbs r0, r0, #0
        sbc r1, r1, r1, lsl #1  @ (= 0 - r1 - borrow)
pd_xpos:
        cmp r3, #0
        bge pd_ypos
        rsbs r2, r2, #0
        sbc r3, r3, r3, lsl #1
pd_ypos:
        umull r6, r7, r1, r1
        umull r10, r12, r1, r0
        adds r10, r10, r10
        adcs r12, r12, r12
        adc r7, r7, #0
        adds r6, r6, r12
        adc r7, r7, #0
        umull r8, r9, r3, r3
        umull r10, r12, r3, r2
        adds r10, r10, r10
        adcs r12, r12, r12
        adc r9, r9, #0
        adds r8, r8, r12
        adc r9, r9, #0
        add r10, r7, r9
        cmp r10, #0x04000000
        bgt pd_out
        umull r10, r12, r1, r2  @ x y (Q8.56) = xh yh + (xh yl + xl yh)
        umull lr, r10, r0, r3   @ / 2^32: r12 = xh yl, r10 = xl yh (high
        umull r2, r3, r1, r3    @ words), r3:r2 = xh yh
        adds r2, r2, r12
        adc r3, r3, #0
        adds r2, r2, r10
        adc r3, r3, #0
        lsl r3, r3, #5          @ 2 x y in Q4.60
        orr r3, r3, r2, lsr #27
        lsl r2, r2, #5
        subs r6, r6, r8         @ x^2 - y^2 in Q4.60
        sbc r7, r7, r9
        lsl r1, r7, #4
        orr r1, r1, r6, lsr #28
        lsl r0, r6, #4
pd_back:
        ldr r8, [r11, #S_KIND]
        cmp r8, #0
        bne pd_kinds
        cmp r5, #0              @ y = 2 x y + cy
        bge pd_yadd
pd_yneg:
        rsbs r2, r2, #0
        sbc r3, r3, r3, lsl #1
pd_yadd:
        ldrd r8, r9, [r11, #U_KY]
        adds r2, r2, r8
        adc r3, r3, r9
        ldrd r8, r9, [r11, #U_KX]
        adds r0, r0, r8
        adc r1, r1, r9
        subs r4, #1
        bne pt_dloop
        b pt_inside
pd_kinds:
        cmp r8, #1
        beq pd_yadd             @ Ship: |2 x y|
        cmp r8, #2
        beq pd_tri
        cmp r1, #0              @ Celtic: |x^2 - y^2|
        bge pd_celt
        rsbs r0, r0, #0
        sbc r1, r1, r1, lsl #1
pd_celt:
        cmp r5, #0
        bge pd_yadd
        b pd_yneg
pd_tri:
        cmp r5, #0              @ Tricorn: - 2 x y
        bge pd_yneg
        b pd_yadd
pd_out:                         @ z and c, the high words, signs back
        cmp r5, #0              @ (only the sign of x y matters)
        it lt
        neglt r3, r3
        mov r0, r1
        mov r1, r3
        ldr r2, [r11, #U_KX + 4]
        ldr r3, [r11, #U_KY + 4]
        b pt_out
        .ltorg
