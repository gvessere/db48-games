@ ============================================================================
@  Drawing
@ ============================================================================
@ ----------------------------------------------------------------------------
@  draw_frame: the scene's lines, the blobs, the menu, the panel
@    r4 count    r5 line of the scene    r10 blob
@ ----------------------------------------------------------------------------
draw_frame:
        push {r4, r5, r10, r11, lr}
        bl fb_clear
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
df_blob:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        it ne
        blne draw_blob
        add r10, r10, #BSIZE
        subs r4, #1
        bne df_blob
        add r5, r11, #OBS
        ldr r4, [r11, #U_NOBS]
df_line:
        cmp r4, #0
        beq df_menu
        bl draw_thick
        adds r5, #OSIZE
        subs r4, #1
        b df_line
df_menu:
        ldr r2, =MENU
        ldr r0, [r11, #U_PAUSE]
        cmp r0, #0
        it ne
        ldrne r2, =MENUP
        bl draw_menu
        ldr r0, [r11, #S_PANEL]
        cmp r0, #0
        beq df_msg
        cmp r0, #1
        bne df_all
        movs r0, #3
        movs r1, #3
        bl panel_line
        b df_msg
df_all:
        movs r0, #3
        movs r1, #3
        bl panel_draw
df_msg:
        ldr r0, [r11, #U_NMSG]  @ The preset's name for a second
        cmp r0, #0
        beq df_show
        subs r0, #1
        str r0, [r11, #U_NMSG]
        ldr r0, [r11, #U_MSG]
        bl name_box
df_show:
        bl present
        pop {r4, r5, r10, r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_blob: r10 = a blob: black, then its grey a little inside, so that
@  a black outline is left; then its eyes
@    r4 point    r5 count    r6 where    s16, s17 centre    s18 16
@ ----------------------------------------------------------------------------
draw_blob:
        push {r4-r8, lr}
        vldr s16, [r10, #B_CX]
        vldr s17, [r10, #B_CY]
        vldr s18, [r11, #K_16]
        vldr s19, [r11, #K_INSET]
        vldr s20, [r11, #K_ZERO]
        movs r7, #0             @ r7 = 0: the outline, 1: the inside
db_pass:
        mov r4, r10
        add r6, r10, #BXY
        movs r5, #NP
db_point:
        vldr s0, [r4, #PX]
        vldr s1, [r4, #PY]
        cmp r7, #0
        beq db_put
        vsub.f32 s2, s16, s0    @ Towards the centre by INSET
        vsub.f32 s3, s17, s1
        vmul.f32 s4, s2, s2
        vmla.f32 s4, s3, s3
        vsqrt.f32 s4, s4
        vldr s5, [r11, #K_ONE]
        vadd.f32 s4, s4, s5
        vdiv.f32 s4, s19, s4
        vmla.f32 s0, s2, s4
        vmla.f32 s1, s3, s4
db_put:
        vmul.f32 s0, s0, s18    @ In 1/16 pixel
        vmul.f32 s1, s1, s18
        vcvt.s32.f32 s0, s0
        vcvt.s32.f32 s1, s1
        vmov r0, s0
        vmov r1, s1
        str r0, [r6], #4
        str r1, [r6], #4
        adds r4, #4
        subs r5, #1
        bne db_point
        add r0, r10, #BXY
        movs r1, #NP
        cmp r7, #0
        ite eq
        moveq r2, #16
        ldrne r2, [r10, #B_SHADE]
        bl fill_poly
        adds r7, #1
        cmp r7, #2
        blt db_pass
        ldr r0, [r11, #S_FACES]
        cmp r0, #0
        beq db_done
@ Eyes: at -r/4 above the centre, r/3 to each side, looking where it goes
        vldr s0, [r10, #B_R]
        vcvt.s32.f32 s0, s0
        vmov r8, s0
        cmp r8, #8
        blt db_done
        vcvt.s32.f32 s0, s16
        vmov r4, s0
        vcvt.s32.f32 s0, s17
        vmov r5, s0
        sub r5, r5, r8, lsr #2
        movs r0, #5
        udiv r6, r8, r0         @ Radius of an eye
        movs r0, #3
        udiv r7, r8, r0
        sub r4, r4, r7
        bl db_eye
        add r4, r4, r7, lsl #1
        bl db_eye
db_done:
        pop {r4-r8, pc}
@ db_eye: r4, r5 = its centre, r6 = its radius
db_eye:
        push {r7, lr}
        mov r0, r4
        mov r1, r5
        adds r2, r6, #1
        mvn r3, #0
        bl disc
        mov r0, r4
        mov r1, r5
        mov r2, r6
        movs r3, #0
        bl disc
        vldr s0, [r10, #B_VX]   @ The pupil: up to 1 or 2 pixels off
        vldr s1, [r10, #B_VY]
        vcvt.s32.f32 s0, s0
        vcvt.s32.f32 s1, s1
        vmov r0, s0
        vmov r1, s1
        lsr r2, r6, #1
        neg r3, r2
        cmp r0, r2
        it gt
        movgt r0, r2
        cmp r0, r3
        it lt
        movlt r0, r3
        cmp r1, r2
        it gt
        movgt r1, r2
        cmp r1, r3
        it lt
        movlt r1, r3
        add r0, r0, r4
        add r1, r1, r5
        mvn r3, #0
        bl disc
        pop {r7, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_thick: r5 = a line of the scene: two discs and what is between
@ ----------------------------------------------------------------------------
draw_thick:
        push {r4, r6, r7, lr}
        vldr s16, [r5]
        vldr s17, [r5, #4]
        vldr s18, [r5, #8]
        vldr s19, [r5, #12]
        vldr s20, [r5, #16]
        vsub.f32 s0, s18, s16
        vsub.f32 s1, s19, s17
        vcvt.s32.f32 s2, s20
        vmov r7, s2
        vcvt.s32.f32 s2, s16
        vmov r0, s2
        vcvt.s32.f32 s2, s17
        vmov r1, s2
        mov r2, r7
        mvn r3, #0
        bl disc                 @ (uses s0: worked out again below)
        vsub.f32 s0, s18, s16
        vsub.f32 s1, s19, s17
        vabs.f32 s2, s0
        vabs.f32 s3, s1
        vadd.f32 s2, s2, s3
        vcmp.f32 s2, #0.0
        vmrs APSR_nzcv, fpscr
        beq dl_done
        bl unit_vec
        vmul.f32 s21, s0, s20   @ Along it x radius; across: (-y, x)
        vmul.f32 s22, s1, s20
        add r6, r11, #QUAD
        vsub.f32 s0, s16, s22
        vadd.f32 s1, s17, s21
        bl dl_corner
        vsub.f32 s0, s18, s22
        vadd.f32 s1, s19, s21
        bl dl_corner
        vadd.f32 s0, s18, s22
        vsub.f32 s1, s19, s21
        bl dl_corner
        vadd.f32 s0, s16, s22
        vsub.f32 s1, s17, s21
        bl dl_corner
        add r0, r11, #QUAD
        movs r1, #4
        movs r2, #16
        bl fill_poly
        vcvt.s32.f32 s2, s18
        vmov r0, s2
        vcvt.s32.f32 s2, s19
        vmov r1, s2
        mov r2, r7
        mvn r3, #0
        bl disc
dl_done:
        pop {r4, r6, r7, pc}
dl_corner:
        vldr s2, [r11, #K_16]
        vmul.f32 s0, s0, s2
        vmul.f32 s1, s1, s2
        vcvt.s32.f32 s0, s0
        vcvt.s32.f32 s1, s1
        vmov r0, s0
        vmov r1, s1
        str r0, [r6], #4
        str r1, [r6], #4
        bx lr

@ ----------------------------------------------------------------------------
@  fill_poly: r0 = points (pairs of words, x and y in 1/16 pixel), r1 =
@  how many, r2 = grey 0..16: the polygon, filled in the tank
@  For each screen line, where the middle of its row of pixels crosses
@  the outline, sorted; filled between the 1st and 2nd crossing, ...
@    r4 point    r5 next    r6 count    r7 crossings    r8 y (1/16 pixel)
@    r9 (saved) points    r10 line
@ ----------------------------------------------------------------------------
fill_poly:
        push {r4-r11, lr}
        sub sp, sp, #20
        str r1, [sp]            @ [sp] number of points, #4 last line,
        str r2, [sp, #8]        @ #8 grey, #12 end of the points
        mov r9, r0
        add r3, r0, r1, lsl #3
        str r3, [sp, #12]
        ldr r4, =0x7FFFFFFF     @ Lines covered
        movs r5, #0
fp_range:
        ldr r2, [r0, #4]
        cmp r2, r4
        it lt
        movlt r4, r2
        cmp r2, r5
        it gt
        movgt r5, r2
        adds r0, #8
        cmp r0, r3
        bne fp_range
        asr r10, r4, #4
        cmp r10, #0
        it lt
        movlt r10, #0
        asr r5, r5, #4
        cmp r5, #TANKH - 1
        it gt
        movgt r5, #TANKH - 1
        str r5, [sp, #4]
fp_line:
        ldr r0, [sp, #4]
        cmp r10, r0
        bgt fp_done
        lsl r8, r10, #4
        adds r8, #8
        movs r7, #0
        ldr r5, [sp, #12]       @ From the last point to the first, then on
        sub r4, r5, #8
        mov r5, r9
        ldr r1, [r4, #4]        @ r1 = y0
fp_edge:
        ldr r3, [r5, #4]        @ r3 = y1
        cmp r1, r8              @ One end above the line, the other not?
        ite le
        movle r0, #1
        movgt r0, #0
        cmp r3, r8
        ite le
        movle r2, #1
        movgt r2, #0
        cmp r0, r2
        beq fp_next
        cmp r7, #NXS
        bge fp_next
        ldr r0, [r4]            @ x = x0 + (y - y0) (x1 - x0) / (y1 - y0)
        ldr r2, [r5]
        sub r2, r2, r0
        sub r12, r8, r1
        mul r2, r2, r12
        sub r6, r3, r1
        sdiv r2, r2, r6
        add r0, r0, r2
        add r6, r11, #XS        @ Insert it, sorted
        add r2, r6, r7, lsl #2
fp_ins:
        cmp r2, r6
        beq fp_put
        ldr r12, [r2, #-4]
        cmp r12, r0
        ble fp_put
        str r12, [r2], #-4
        b fp_ins
fp_put:
        str r0, [r2]
        adds r7, #1
fp_next:
        mov r1, r3
        mov r4, r5
        adds r5, #8
        ldr r0, [sp, #12]
        cmp r5, r0
        bne fp_edge
        add r4, r11, #XS
fp_fill:
        cmp r7, #2
        blt fp_nline
        ldr r0, [sp, #8]
        mov r1, r10
        bl shade
        mov r3, r0
        ldr r0, [r4], #4
        ldr r1, [r4], #4
        adds r0, #8
        asr r0, r0, #4
        adds r1, #8
        asr r1, r1, #4
        mov r2, r10
        bl span
        subs r7, #2
        b fp_fill
fp_nline:
        add r10, r10, #1
        b fp_line
fp_done:
        add sp, sp, #20
        pop {r4-r11, pc}
        .ltorg
