@ ============================================================================
@  Drawing the play area, line by line
@ ============================================================================
@  The screen is 400 x 240, 1 bit per pixel, black = clear bit. Line y of
@  DMCP's buffer starts at U_LCD + 52 * y: 50 bytes of pixels stored right
@  to left (pixel x is bit 399 - x of the line, read as a little-endian
@  400-bit number), then DMCP's 2-byte header for the next line.
@
@  A line is built in LINEBUF, 15 words read as one 480-bit number where
@  pixel x is bit 431 - x (the screen's numbering plus 32, so that what
@  sticks out on either side has room). Ink bits are 1 while building;
@  the line is inverted as it is copied to the screen (bytes 4 to 53 of
@  LINEBUF are the screen's 50 bytes). This is the layout of Bolt.

@ ----------------------------------------------------------------------------
@  render_frame: draw the play area, and send the lines that changed
@  1. Where things are: the physics runs in steps of 1/60 s, and a frame
@     usually falls between two steps. U_ACC says how far (0..50), so the
@     camera and the blob are drawn that fraction of the way from where
@     they were at the start of the step.
@  2. Each line is built in LINEBUF: the ground, the blob, the sprites,
@     then compared with the screen buffer (which always holds what the
@     LCD shows): only the lines that differ are copied and sent. With
@     U_FULL set (a new screen), the whole screen is sent at the end.
@    r4 point    r5 count    r6, r7 lowest and highest y    r8 sum x
@    r10 screen line    s16 fraction of the step
@ ----------------------------------------------------------------------------
render_frame:
        push {r3-r11, lr}
        ldr r0, [r11, #U_ACC]   @ Fraction of a step: acc / 50
        vmov s16, r0
        vcvt.f32.s32 s16, s16
        movs r0, #50
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vdiv.f32 s16, s16, s0
        vldr s0, [r11, #K_ONE]
        vcmp.f32 s16, s0
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s16, s0
        add r0, r11, #F_PCAMX   @ Camera and tilt as drawn: part of the
        add r1, r11, #F_CAMX    @ way from the last step
        add r2, r11, #F_RCX
        bl lerp_pair
        add r0, r11, #F_PSN
        add r1, r11, #F_SN
        add r2, r11, #F_RSN
        bl lerp_pair
        ldr r0, [r11, #U_BUMP]  @ Where the camera is on the screen: the
        vmov s4, r0             @ middle of the play area, jolted along
        vcvt.f32.s32 s4, s4     @ the ground's normal as it is on the
        vldr s0, [r11, #F_GNX]  @ screen: - jolt (n.x cs - n.y sn,
        vldr s1, [r11, #F_GNY]  @              n.x sn + n.y cs)
        vldr s2, [r11, #F_RSN]
        vldr s3, [r11, #F_RCS]
        vmul.f32 s5, s0, s3
        vmls.f32 s5, s1, s2
        vmul.f32 s6, s0, s2
        vmla.f32 s6, s1, s3
        vnmul.f32 s5, s5, s4
        vnmul.f32 s6, s6, s4
        vcvt.s32.f32 s5, s5
        vcvt.s32.f32 s6, s6
        vmov r0, s5
        adds r0, #200
        str r0, [r11, #U_CXS]
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vstr s0, [r11, #F_CXS]
        vmov r0, s6
        ldr r1, [r11, #U_Y0]    @ (the middle of the lines drawn)
        ldr r2, [r11, #U_Y1]
        add r1, r1, r2
        add r0, r0, r1, lsr #1
        str r0, [r11, #U_CYS]
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vstr s0, [r11, #F_CYS]
@ For the ground: fixed point, 1/4096 pixel. Screen pixel (x, y) shows
@ the world point camera + (x - cx) (cs, -sn) + (y - cy) (sn, cs):
@ gravity is straight down on the screen, the world turns.
        vldr s2, [r11, #K_4096]
        vldr s0, [r11, #F_RSN]
        vmul.f32 s0, s0, s2
        vcvt.s32.f32 s0, s0
        vmov r2, s0             @ r2 = sn x 4096
        vldr s0, [r11, #F_RCS]
        vmul.f32 s0, s0, s2
        vcvt.s32.f32 s0, s0
        vmov r3, s0             @ r3 = cs x 4096
        str r2, [r11, #U_SN12]
        str r3, [r11, #U_CS12]
        sub r0, r3, r2
        str r0, [r11, #U_HS]
        lsl r0, r3, #3
        str r0, [r11, #U_DX8]
        neg r0, r2
        lsl r0, r0, #3
        str r0, [r11, #U_DY8]
        vldr s0, [r11, #F_RCX]
        vmul.f32 s0, s0, s2
        vcvt.s32.f32 s0, s0
        vmov r0, s0
        ldr r1, [r11, #U_CXS]
        mls r0, r1, r3, r0      @ camera x - cx cs
        str r0, [r11, #U_WX0]
        vldr s0, [r11, #F_RCY]
        vmul.f32 s0, s0, s2
        vcvt.s32.f32 s0, s0
        vmov r0, s0
        mla r0, r1, r2, r0      @ camera y + cx sn
        str r0, [r11, #U_WY0]
@ Each blob's points on the screen, in 1/16 pixel (its BXY), the rows
@ it covers, its centre
        vldr s20, [r11, #F_RCX]
        vldr s21, [r11, #F_RCY]
        vldr s22, [r11, #F_RSN]
        vldr s23, [r11, #F_RCS]
        vldr s24, [r11, #K_16]
        vldr s25, [r11, #F_CXS]
        vldr s26, [r11, #F_CYS]
        ldr r9, [r11, #U_BLOBS]
        movs r3, #MAXB
rf_blob:
        movs r0, #0             @ (not drawn unless alive)
        str r0, [r9, #B_BY0]
        str r0, [r9, #B_BY1]
        ldr r0, [r9, #B_ALIVE]
        cmp r0, #0
        beq rf_bnext
        mov r4, r9
        add r10, r9, #BXY
        movs r5, #NP
        mov r6, #0x7FFFFFFF
        movs r7, #0
        movs r8, #0
        movs r12, #0
rf_pts:
        add r0, r4, #QX
        vldr s0, [r0]           @ Where it was + (where it is - that) *
        vldr s1, [r0, #4 * NP]  @ fraction, from the camera
        vldr s2, [r4, #PX]
        vldr s3, [r4, #PY]
        vsub.f32 s2, s2, s0
        vsub.f32 s3, s3, s1
        vmla.f32 s0, s2, s16
        vmla.f32 s1, s3, s16
        vsub.f32 s0, s0, s20
        vsub.f32 s1, s1, s21
        vmul.f32 s2, s0, s23    @ x = cx + dx cs - dy sn
        vmls.f32 s2, s1, s22
        vadd.f32 s2, s2, s25
        vmul.f32 s3, s0, s22    @ y = cy + dx sn + dy cs
        vmla.f32 s3, s1, s23
        vadd.f32 s3, s3, s26
        vmul.f32 s2, s2, s24
        vmul.f32 s3, s3, s24
        vcvt.s32.f32 s2, s2
        vcvt.s32.f32 s3, s3
        vmov r0, s2
        vmov r1, s3
        str r0, [r10], #4
        str r1, [r10], #4
        add r8, r8, r0
        add r12, r12, r1
        cmp r1, r6
        it lt
        movlt r6, r1
        cmp r1, r7
        it gt
        movgt r7, r1
        adds r4, #4
        subs r5, #1
        bne rf_pts
        movw r2, #NP * 16       @ Centre (whole pixels): sum / NP / 16
        sdiv r0, r8, r2
        str r0, [r9, #B_SX]
        sdiv r0, r12, r2
        str r0, [r9, #B_SY]
        ldr r0, [r9, #B_HURT]   @ Blinking after a sting: not drawn now
        tst r0, #4
        bne rf_bnext
        asr r6, r6, #4          @ Rows it covers
        cmp r6, #TOP
        it lt
        movlt r6, #TOP
        asr r7, r7, #4
        adds r7, #2
        cmp r7, #240
        it gt
        movgt r7, #240
        str r6, [r9, #B_BY0]
        str r7, [r9, #B_BY1]
rf_bnext:
        add r9, r9, #BSIZE
        subs r3, #1
        bne rf_blob
        bl build_dlist
@ The score line, when it changed (none on the title's stage)
        ldr r0, [r11, #U_DEMO]
        cmp r0, #0
        bne rf_lines
        ldr r0, [r11, #U_HUD]
        cmp r0, #0
        beq rf_lines
        bl draw_hud
        movs r0, #0
        str r0, [r11, #U_HUD]
        ldr r0, [r11, #U_FULL]
        cmp r0, #0
        bne rf_lines
        movs r0, #0
        movs r1, #15
        bl send_lines
rf_lines:
        ldr r10, [r11, #U_Y0]
rf_line:
        movs r0, #0             @ LINEBUF = 0: 15 words
        movs r1, #0
        movs r2, #0
        movs r3, #0
        add r12, r11, #LINEBUF
        stm r12!, {r0-r3}
        stm r12!, {r0-r3}
        stm r12!, {r0-r3}
        stm r12!, {r0-r2}
        mov r0, r10             @ The ground
        bl ground_line
        ldr r9, [r11, #U_BLOBS] @ The blobs that cover this line
        movs r5, #MAXB
rf_bl:
        ldr r0, [r9, #B_BY0]
        cmp r10, r0
        blt rf_blnext
        ldr r0, [r9, #B_BY1]
        cmp r10, r0
        bge rf_blnext
        mov r0, r9
        bl blob_line
rf_blnext:
        add r9, r9, #BSIZE
        subs r5, #1
        bne rf_bl
rf_spr:
        bl sprites_line
@ Compare with the screen and copy, inverted (ink 1 -> black 0). Pixels
@ are bytes 4 to 53 of LINEBUF, bytes 0 to 49 of the screen line: 25
@ halfwords. (The screen buffer may start at an odd address: the
@ processor handles halfword accesses there.)
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r10, r1, r0
        add r1, r11, #LINEBUF + 4
        movs r2, #25
        movs r4, #0             @ r4 = 1 if the line changed
rf_cmp:
        ldrh r3, [r1], #2
        mvn r3, r3
        uxth r3, r3
        ldrh r12, [r0]
        cmp r3, r12
        itt ne
        strhne r3, [r0]
        movne r4, #1
        adds r0, #2
        subs r2, #1
        bne rf_cmp
        cmp r4, #0
        beq rf_nline
        ldr r0, [r11, #U_FULL]  @ (a full frame is sent at the end)
        cmp r0, #0
        bne rf_nline
        mov r0, r10
        bl write_line
rf_nline:
        add r10, r10, #1
        ldr r0, [r11, #U_Y1]
        cmp r10, r0
        blt rf_line
        ldr r0, [r11, #U_FRAMES]
        adds r0, #1
        str r0, [r11, #U_FRAMES]
        ldr r0, [r11, #U_FULL]
        cmp r0, #0
        beq frame_done
        movs r0, #0
        str r0, [r11, #U_FULL]
        bl refresh
frame_done:
        pop {r3-r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  ground_line: r0 = screen line: the ground on it, into LINEBUF.
@  The screen is cut into cells of 8 x 4 pixels. The field (how far the
@  ground is, see blob.s) is worked out only at the cells' corners: a
@  row of 53 corners (x = 0, 8, ... 416) every 4 lines, U_GA the row on
@  or above this line, U_GB the one below (grid_row). (Every 8 lines
@  would be half the work, but a ledge a few pixels thick could then
@  fall between two rows.) Inside a cell it goes linearly: down the
@  cell's left and right sides first, V = A + (B - A) k / 4 on line k
@  of the cell, then along the line, D = 8 V0 +
@  (V1 - V0) n, in 1/256 pixel, n = 0..7. (The view is turned, so the
@  world point of a corner is worked out with the turn: grid_row.)
@  A pixel is ink where D <= 0 (ground) and either D > -2 pixels (the
@  black edge) or the grey has a dot there (even pixels of even lines,
@  fixed on the screen). Cells all outside (both V > 0) are white, cells
@  all deep inside take the grey at once: only cells on an edge are
@  worked out pixel by pixel. Four cells make 32 pixels, placed at once:
@  pixel x is bit 431 - x.
@    r4, r5 corner above, below    r6 k    r7 V0    r8 32 bits
@    r10 word
@ ----------------------------------------------------------------------------
ground_line:
        push {r0, r4-r10, lr}
        ldr r1, [r11, #U_Y0]    @ k = line in its cell row
        sub r6, r0, r1
        ands r6, r6, #3
        bne gl_rows
        cmp r0, r1              @ A new row of cells: the row below
        bne gl_swap             @ becomes the row above, and the next
        ldr r1, [r11, #U_GA]    @ is worked out (at the top: both)
        bl grid_row
        b gl_next
gl_swap:
        ldr r1, [r11, #U_GA]
        ldr r2, [r11, #U_GB]
        str r2, [r11, #U_GA]
        str r1, [r11, #U_GB]
gl_next:
        ldr r0, [sp]
        adds r0, #4
        ldr r1, [r11, #U_GB]
        bl grid_row
gl_rows:
        ldr r1, [sp]            @ Inside the ground: a grey of dots on
        tst r1, #1              @ even pixels of even lines
        ite eq
        moveq r1, #0xAA
        movne r1, #0
        str r1, [r11, #U_HP]
        ldr r1, [sp]            @ Inside the ice: nearly white, and bands
        and r2, r1, #3          @ of thin slanted lines
        ldr r3, =HATCH
        ldr r0, [r11, #U_BASE]
        add r3, r0
        ldrb r0, [r3, r2]
        str r0, [r11, #U_ICEG]
        ands r2, r1, #7
        ite eq
        moveq r0, #0x08
        movne r0, #0
        str r0, [r11, #U_ICEF]
        ldr r4, [r11, #U_GA]
        ldr r5, [r11, #U_GB]
        ldrsh r0, [r4, #GR_MIN] @ Both rows of corners outside the
        ldrsh r1, [r5, #GR_MIN] @ ground: the line is all white (as in
        cmp r0, #0              @ between, it goes linearly)
        it gt
        cmpgt r1, #0
        bgt gl_done
        ldrsh r0, [r4, #GR_MIN + 2] @ Both deep inside: all grey
        ldrsh r1, [r5, #GR_MIN + 2]
        cmn r0, #64
        it le
        cmnle r1, #64
        ble gl_grey
        ldrsh r7, [r4]          @ V0 at x = 0
        ldrsh r0, [r5]
        sub r0, r0, r7
        mul r0, r0, r6
        add r7, r7, r0, asr #2
        add r10, r11, #LINEBUF + 48
gl_group:
        movs r8, #0
        bl gl_cell
        bl gl_cell
        bl gl_cell
        bl gl_cell
        ldr r0, [r10]           @ Bits 431 - 32 g down: into this word
        orr r0, r0, r8, lsl #16 @ and the next
        str r0, [r10]
        ldr r0, [r10, #4]
        orr r0, r0, r8, lsr #16
        str r0, [r10, #4]
        sub r10, r10, #4
        add r0, r11, #LINEBUF
        cmp r10, r0
        bge gl_group
gl_done:
        pop {r0, r4-r10, pc}
gl_grey:                        @ The grey on pixels 0..415: bits 16..431
        ldr r0, [r11, #U_HP]    @ of LINEBUF, words 0 (top half) to 13
        orr r0, r0, r0, lsl #8  @ (bottom half)
        orr r0, r0, r0, lsl #16
        add r1, r11, #LINEBUF
        lsl r2, r0, #16
        str r2, [r1], #4
        movs r2, #12
gl_gw:
        str r0, [r1], #4
        subs r2, #1
        bne gl_gw
        lsr r2, r0, #16
        str r2, [r1]
        pop {r0, r4-r10, pc}

@ gl_cell: the next cell: 8 more bits at the bottom of r8; r7 = V0 of
@ its left end, then of the next (uses r0-r3, r12)
gl_cell:
        push {lr}
        ldrsh r0, [r4, #2]!     @ V1: down the cell's right side
        ldrsh r1, [r5, #2]!
        tst r0, #1
        bne gc_ice
        sub r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #2
        cmp r7, #0
        ble gc_in
        cmp r0, #0
        bgt gc_white
        b gc_mixed
gc_in:
        cmn r7, #64             @ V0 <= -64 and V1 <= -64: deep inside
        bgt gc_mixed
        cmn r0, #64
        bgt gc_mixed
        ldr r1, [r11, #U_HP]
        b gc_put
gc_white:
        movs r1, #0
        b gc_put
gc_mixed:
        ldr r12, [r11, #U_HP]
        lsl r2, r7, #3          @ D
        sub r3, r0, r7          @ its step
        movs r1, #0
        mov lr, #0x80
gc_px:
        cmp r2, #0
        bgt gc_next
        cmn r2, #512
        bgt gc_ink
        tst r12, lr
        beq gc_next
gc_ink:
        orr r1, r1, lr
gc_next:
        add r2, r2, r3
        lsrs lr, lr, #1
        bne gc_px
gc_put:
        orr r8, r1, r8, lsl #8
        mov r7, r0
        pop {pc}
@ Ice: the black edge (2 pixels), a white rim, a thin line 4 to 5 pixels
@ down, then the inside
gc_ice:
        ldr r12, [r11, #U_ICEF]
        tst r0, #2
        it ne
        ldrne r12, [r11, #U_ICEG]
        sub r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #2
        cmp r7, #0
        ble gi_in
        cmp r0, #0
        bgt gc_white
        b gi_mixed
gi_in:
        cmn r7, #160
        bgt gi_mixed
        cmn r0, #160
        bgt gi_mixed
        mov r1, r12
        b gc_put
gi_mixed:
        lsl r2, r7, #3          @ D, in 1/256 pixel
        sub r3, r0, r7
        movs r1, #0
        mov lr, #0x80
gi_px:
        cmp r2, #0
        bgt gi_next
        cmn r2, #512
        bgt gi_ink
        cmn r2, #1024
        bgt gi_next
        cmn r2, #1280
        bgt gi_ink
        tst r12, lr
        beq gi_next
gi_ink:
        orr r1, r1, lr
gi_next:
        add r2, r2, r3
        lsrs lr, lr, #1
        bne gi_px
        b gc_put

@ grid_row: r0 = screen line, r1 = a row of GROW bytes: the field at
@ the 53 corners x = 0, 8, ... 416 of that line, halfwords (1/32 pixel).
@ Along the line the world point moves by 8 (cs, -sn).
@ After them, their lowest and highest (GR_MIN, GR_MIN + 2).
@    r4, r5 world point (1/4096 pixel)    r6, r9 its step for 8 pixels
@    r7 where    r8 highest    r10 lowest
grid_row:
        push {r4-r10, lr}
        sub sp, sp, #8
        ldr r2, [r11, #U_CYS]   @ The world point at x = 0 on this line
        sub r0, r0, r2
        ldr r2, [r11, #U_SN12]
        ldr r4, [r11, #U_WX0]
        mla r4, r0, r2, r4
        ldr r2, [r11, #U_CS12]
        ldr r5, [r11, #U_WY0]
        mla r5, r0, r2, r5
        ldr r6, [r11, #U_DX8]
        ldr r9, [r11, #U_DY8]
        mov r7, r1
        add r1, r1, #106        @ (where the 53 end)
        str r1, [sp]
        movw r10, #0x7FFF       @ r10, r8: lowest and highest of the row
        movw r8, #0x8000
        sxth r8, r8
gr_loop:
        bl field_v
        tst r0, #1
        beq gr_put
        add r1, r4, r5, asr #1  @ Ice: bit 1 in the bands of light, that
        ubfx r1, r1, #12, #7    @ lean in the world: x + y / 2 mod 128
        cmp r1, #24
        it lt
        orrlt r0, r0, #2
        cmp r8, #0              @ (never grey at once)
        it lt
        movlt r8, #0
gr_put:
        strh r0, [r7], #2
        cmp r0, r10
        it lt
        movlt r10, r0
        cmp r0, r8
        it gt
        movgt r8, r0
        add r4, r4, r6
        add r5, r5, r9
        ldr r1, [sp]
        cmp r7, r1
        bne gr_loop
        strh r10, [r7, #2]      @ After the 53: lowest, highest (GR_MIN)
        strh r8, [r7, #4]
        add sp, sp, #8
        pop {r4-r10, pc}

@ field_v: r4, r5 = world point (1/4096 pixel) -> r0 = the field there
@ in 1/32 pixel (its two lowest bits: 0, or 1 on ice), bilinear between the 4 samples around (outside the
@ field: the nearest). The 4 samples are usually in one block (see
@ blob.s); when not, the block below or to the right is looked up too.
@ (uses r1-r3, r12)
@    r4, r5, r6, r3 the samples    r7 fx    r8 fy (0..2047)
field_v:
        push {r4-r8, lr}
        asr r0, r4, #15         @ Column i, and fx
        ubfx r2, r4, #4, #11
        ldr r12, [r11, #U_IMAX]
        cmp r0, r12
        itt gt
        movgt r0, r12
        movwgt r2, #2047
        cmp r0, #0
        itt lt
        movlt r0, #0
        movlt r2, #0
        asr r1, r5, #15         @ Row j, and fy
        ubfx r3, r5, #4, #11
        ldr r12, [r11, #U_JMAX]
        cmp r1, r12
        itt gt
        movgt r1, r12
        movwgt r3, #2047
        cmp r1, #0
        itt lt
        movlt r1, #0
        movlt r3, #0
        mov r7, r2
        mov r8, r3
        and r2, r0, #7          @ Most often the 4 samples are in one
        and r3, r1, #3          @ block (column 0..6, row 0..2 in it):
        cmp r2, #7              @ found at once, without blk_ptr
        it ne
        cmpne r3, #3
        beq fv_slow
        ldr r12, [r11, #U_GW]   @ Its block's number
        lsr r4, r1, #2
        lsr r5, r0, #3
        mla r4, r4, r12, r5
        ldr r12, [r11, #U_FIELD]
        ldrh r4, [r12, r4, lsl #1]
        lsr r1, r4, #15         @ (r1 = 1 if it is ice)
        bfc r4, #15, #1
        ldr r12, [r11, #U_BLK]  @ Sample (i, j) in it
        add r12, r12, r4, lsl #5
        add r12, r12, r3, lsl #3
        add r12, r12, r2
        ldrsb r4, [r12]         @ a00, a10, a01, a11
        ldrsb r5, [r12, #1]
        ldrsb r6, [r12, #8]
        ldrsb r3, [r12, #9]
        b fv_mix
fv_slow:
        push {r3, r9}           @ (r9: 1 if it is ice)
        bl blk_ptr              @ r2 = sample (i, j)
        mov r9, r3
        mov r12, r2
        and r3, r1, #3          @ r12, r2 = samples (i, j), (i, j + 1)
        cmp r3, #3
        itt ne
        addne r2, r12, #8       @ (same block)
        bne fv_row
        push {r0, r1}           @ (row j + 1 in the block below)
        adds r1, #1
        bl blk_ptr
        pop {r0, r1}
fv_row:
        ldrsb r4, [r12]         @ a00, a01
        ldrsb r6, [r2]
        and r3, r0, #7
        cmp r3, #7
        beq fv_col
        ldrsb r5, [r12, #1]     @ a10, a11 (same block)
        ldrsb r3, [r2, #1]
        b fv_slend
fv_col:
        push {r4, r6}           @ (column i + 1 in the blocks to the right)
        adds r0, #1
        bl blk_ptr
        ldrsb r5, [r2]          @ a10
        adds r1, #1
        bl blk_ptr
        ldrsb r3, [r2]          @ a11
        pop {r4, r6}
fv_slend:
        mov r1, r9
        pop {r2, r9}
fv_mix:
        sub r5, r5, r4          @ top = a00 2048 + (a10 - a00) fx
        mul r5, r5, r7
        add r4, r5, r4, lsl #11
        sub r3, r3, r6          @ bottom = a01 2048 + (a11 - a01) fx
        mul r3, r3, r7
        add r6, r3, r6, lsl #11
        sub r6, r6, r4          @ top 2048 + (bottom - top) fy
        mul r6, r6, r8
        add r0, r6, r4, lsl #11
        asr r0, r0, #19         @ (1/4 pixel x 2^22 -> 1/32 pixel)
        bic r0, r0, #3          @ Bit 0: ice
        orr r0, r0, r1
        pop {r4-r8, pc}

@ blk_ptr: r0 = i, r1 = j -> r2 = address of sample (i, j), r3 = 1 on ice
blk_ptr:
        ldr r2, [r11, #U_GW]    @ Its block's number
        lsr r3, r1, #2
        mul r3, r3, r2
        add r3, r3, r0, lsr #3
        ldr r2, [r11, #U_FIELD]
        ldrh r3, [r2, r3, lsl #1]
        push {r3}
        bfc r3, #15, #1
        ldr r2, [r11, #U_BLK]   @ The sample in it
        add r2, r2, r3, lsl #5
        and r3, r1, #3
        add r2, r2, r3, lsl #3
        and r3, r0, #7
        add r2, r2, r3
        pop {r3}
        lsr r3, r3, #15
        bx lr

@ lerp_pair: r0, r1 = two pairs of floats, s16 = t: r2 = the pair
@ part t of the way from the first to the second (uses s0-s3)
lerp_pair:
        vldr s0, [r0]
        vldr s1, [r0, #4]
        vldr s2, [r1]
        vldr s3, [r1, #4]
        vsub.f32 s2, s2, s0
        vsub.f32 s3, s3, s1
        vmla.f32 s0, s2, s16
        vmla.f32 s1, s3, s16
        vstr s0, [r2]
        vstr s1, [r2, #4]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  blob_line: r0 = a blob: it on screen line r10: where the line through the
@  middle of the row crosses the outline (BXY, in 1/16 pixel), sorted;
@  ink between the first and second crossing, the third and fourth...
@    r4 point    r5 next point    r6 count    r7 crossings    r8 y
@ ----------------------------------------------------------------------------
blob_line:
        push {r4-r9, lr}
        add r9, r0, #BXY
        lsl r8, r10, #4
        adds r8, #8
        mov r4, r9
        movs r6, #NP
        movs r7, #0
bl_edge:
        add r5, r4, #8
        subs r0, r6, #1         @ (the last point joins the first)
        it eq
        moveq r5, r9
        ldr r1, [r4, #4]        @ y0
        ldr r3, [r5, #4]        @ y1
        cmp r1, r8              @ One end above the line, the other not?
        ite le
        movle r0, #1
        movgt r0, #0
        cmp r3, r8
        ite le
        movle r2, #1
        movgt r2, #0
        cmp r0, r2
        beq bl_next
        cmp r7, #NXS
        bge bl_next
        ldr r0, [r4]            @ x = x0 + (y - y0) (x1 - x0) / (y1 - y0)
        ldr r2, [r5]
        sub r2, r2, r0
        sub r12, r8, r1
        mul r2, r2, r12
        sub r3, r3, r1
        sdiv r2, r2, r3
        add r0, r0, r2
        add r1, r11, #XS        @ Insert it, sorted
        mov r2, r7
bl_ins:
        cmp r2, #0
        beq bl_put
        sub r3, r2, #1
        ldr r12, [r1, r3, lsl #2]
        cmp r12, r0
        ble bl_put
        str r12, [r1, r2, lsl #2]
        mov r2, r3
        b bl_ins
bl_put:
        str r0, [r1, r2, lsl #2]
        adds r7, #1
bl_next:
        adds r4, #8
        subs r6, #1
        bne bl_edge
        add r4, r11, #XS        @ Fill between pairs
bl_fill:
        cmp r7, #2
        blt bl_done
        ldr r0, [r4], #4
        ldr r1, [r4], #4
        adds r0, #8
        asr r0, r0, #4
        adds r1, #8
        asr r1, r1, #4
        bl fill_span
        subs r7, #2
        b bl_fill
bl_done:
        pop {r4-r9, pc}

@ fill_span: r0 = first x, r1 = last x + 1: ink in LINEBUF (clipped to
@ the screen). Bits 432 - r1 to 431 - r0.
fill_span:
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #400
        it gt
        movgt r1, #400
        cmp r0, r1
        it ge
        bxge lr
        rsb r1, r1, #432        @ r1 = lowest bit
        movw r2, #431           @ r0 = highest bit
        sub r0, r2, r0
        lsr r2, r1, #5          @ Its word
        lsr r3, r0, #5
        and r1, r1, #31
        and r0, r0, #31
        mvn r12, #0
        lsl r1, r12, r1         @ Bits from the lowest up, in its word
        rsb r0, r0, #31
        lsr r0, r12, r0         @ Bits up to the highest, in its word
        add r2, r11, r2, lsl #2
        add r2, r2, #LINEBUF
        add r3, r11, r3, lsl #2
        add r3, r3, #LINEBUF
        cmp r2, r3
        bne fs_wide
        and r1, r1, r0          @ Both in one word
        ldr r0, [r2]
        orr r0, r0, r1
        str r0, [r2]
        bx lr
fs_wide:
        ldr r12, [r2]
        orr r12, r12, r1
        str r12, [r2], #4
        mvn r1, #0
fs_mid:
        cmp r2, r3
        beq fs_last
        str r1, [r2], #4
        b fs_mid
fs_last:
        ldr r12, [r2]
        orr r12, r12, r0
        str r12, [r2]
        bx lr

@ ----------------------------------------------------------------------------
@  sprites_line: the sprites of the list on screen line r10. Mask bits
@  clear (white), ink bits set (black). A 16-pixel row (bit 15 = the
@  leftmost pixel) at x goes to bit 431 - x - 15: shift left 416 - x.
@    r4 entry    r5 count    r6 ink row    r7 mask row
@ ----------------------------------------------------------------------------
sprites_line:
        push {r4-r7, lr}
        ldr r4, [r11, #U_DL]
        ldr r5, [r11, #U_NDL]
sl_spr:
        cmp r5, #0
        beq sl_done
        ldr r0, [r4, #D_Y]      @ Row of the sprite on this line?
        sub r0, r10, r0
        ldr r1, [r4, #D_H]
        cmp r0, r1
        bhs sl_next             @ (unsigned: above it is huge)
        ldr r1, [r4, #D_INK]
        ldrh r6, [r1, r0, lsl #1]
        ldr r1, [r4, #D_MASK]
        ldrh r7, [r1, r0, lsl #1]
        ldr r0, [r4, #D_X]
        rsb r0, r0, #416
        lsr r1, r0, #5
        and r0, r0, #31
        add r1, r11, r1, lsl #2
        add r1, r1, #LINEBUF
        ldr r2, [r1]
        lsl r3, r7, r0
        bic r2, r2, r3
        lsl r3, r6, r0
        orr r2, r2, r3
        str r2, [r1]
        rsb r0, r0, #32         @ (a shift by 32 gives 0)
        ldr r2, [r1, #4]
        lsr r3, r7, r0
        bic r2, r2, r3
        lsr r3, r6, r0
        orr r2, r2, r3
        str r2, [r1, #4]
sl_next:
        adds r4, #DLSIZE
        subs r5, #1
        b sl_spr
sl_done:
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  build_dlist: r0 = x of the blob's centre on screen: the sprites to
@  draw this frame: the objects on the screen, then the blob's face
@    r4 object    r5 index    r6 count    r7 type    r8 sprite
@ ----------------------------------------------------------------------------
build_dlist:
        push {r4-r10, lr}
        movs r0, #0
        str r0, [r11, #U_NDL]
        ldr r4, [r11, #U_OBJ]
        ldr r6, [r11, #U_NOBJ]
        movs r5, #0
bd_obj:
        cmp r5, r6
        bge bd_face
        ldrh r7, [r4]
        add r0, r11, #U_TAKEN   @ r3 = 1 if taken
        lsr r1, r5, #3
        ldrb r0, [r0, r1]
        and r1, r5, #7
        lsr r0, r0, r1
        and r3, r0, #1
        ldrh r0, [r4, #2]       @ On the screen: r1, r2
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        ldrh r0, [r4, #4]
        vmov s1, r0
        vcvt.f32.s32 s1, s1
        push {r3}
        bl to_screen
        pop {r3}
        cmp r7, #O_BERRY
        bne bd_spike
        cmp r3, #0              @ (eaten: gone)
        bne bd_next
        movs r0, #SP_BERRY
        bl add_sprite
        b bd_next
bd_spike:
        cmp r7, #O_SPIKE
        bne bd_flag
        mov r7, r1              @ Two halves; its spines wiggle
        mov r8, r2
        ldr r0, [r11, #U_TICKS]
        ubfx r0, r0, #4, #1
        lsl r0, r0, #1
        adds r0, #SP_SPIKE
        str r0, [sp, #-8]!
        bl add_sprite
        ldr r0, [sp], #8
        adds r0, #1
        mov r1, r7
        mov r2, r8
        bl add_sprite
        b bd_next
bd_flag:
        cmp r7, #O_FLAG
        bne bd_goal
        movs r0, #SP_FLAG
        add r0, r0, r3          @ (raised once reached)
        bl add_sprite
        b bd_next
bd_goal:
        cmp r7, #O_SPRING
        bne bd_flower
        mov r7, r1              @ A mushroom: two halves; squashed just
        mov r8, r2              @ after it threw a blob
        movs r0, #SP_SPRING
        ldr r1, [r11, #U_SPRI]
        cmp r1, r5
        bne bd_shroom
        ldr r1, [r11, #U_SPRT]
        cmp r1, #0
        it gt
        movgt r0, #SP_SPRINGS
bd_shroom:
        str r0, [sp, #-8]!
        mov r1, r7
        bl add_sprite
        ldr r0, [sp], #8
        adds r0, #1
        mov r1, r7
        mov r2, r8
        bl add_sprite
        b bd_next
bd_flower:
        mov r7, r1              @ The flower: two halves
        mov r8, r2
        ldr r0, [r11, #U_GOALT] @ (open once reached)
        cmp r0, #0
        ite eq
        moveq r0, #SP_GOAL
        movne r0, #SP_GOALO
        bl add_sprite
        ldr r0, [r11, #U_GOALT]
        cmp r0, #0
        ite eq
        moveq r0, #SP_GOAL + 1
        movne r0, #SP_GOALO + 1
        mov r1, r7
        mov r2, r8
        bl add_sprite
bd_next:
        adds r4, #OSIZE
        adds r5, #1
        b bd_obj
@ The face: two eyes and a mouth, on the upper part of the blob, looking
@ the way it rolls
bd_face:
        ldr r9, [r11, #U_BLOBS] @ Each blob's face
        movs r0, #MAXB
        str r0, [sp, #-8]!      @ (count)
bd_blob:
        ldr r0, [r9, #B_BY1]    @ Not while it blinks (nor if it is gone)
        cmp r0, #0
        beq bd_bnext
        ldr r10, [r9, #B_SX]    @ r10, r8 = its centre on the screen
        ldr r8, [r9, #B_SY]
        vldr s0, [r9, #B_R]     @ (no spots on a small one)
        vcvt.s32.f32 s0, s0
        vmov r0, s0
        cmp r0, #12
        blt bd_nospeck
@ Three light spots on the body, near its edge, turned as the body is
@ turned (the shape's fit, F_ROT): they show it rolling
        ldr r4, =UNIT
        ldr r0, [r11, #U_BASE]
        add r4, r0
        movs r5, #3
bd_speck:
        vldr s2, [r4]           @ q, one of the unit circle's points
        vldr s3, [r4, #4]
        vldr s4, [r9, #B_ROT]  @ o = (c q.x - s q.y, s q.x + c q.y)
        vldr s5, [r9, #B_ROTS]
        vmul.f32 s0, s4, s2
        vmls.f32 s0, s5, s3
        vmul.f32 s1, s5, s2
        vmla.f32 s1, s4, s3
        vldr s6, [r11, #K_HALF] @ (three quarters of the way out: o -
        vmul.f32 s6, s6, s6     @ o / 4, away from the face)
        vmls.f32 s0, s0, s6
        vmls.f32 s1, s1, s6
        vmul.f32 s2, s0, s23    @ turned onto the screen
        vmls.f32 s2, s1, s22
        vmul.f32 s3, s0, s22
        vmla.f32 s3, s1, s23
        vcvt.s32.f32 s2, s2
        vcvt.s32.f32 s3, s3
        vmov r1, s2
        vmov r2, s3
        add r1, r1, r10
        add r2, r2, r8
        movs r0, #SP_SPECK
        bl add_sprite
        adds r4, #8 * NP / 3    @ (a third of the way round)
        subs r5, #1
        bne bd_speck
bd_nospeck:
        vldr s0, [r9, #B_R]     @ r4 = radius (whole pixels)
        vcvt.s32.f32 s0, s0
        vmov r4, s0
        vldr s0, [r9, #B_VX]   @ Looking ahead: x moves by 3 * speed,
        movs r0, #3             @ at most a third of the radius
        vmov s1, r0
        vcvt.f32.s32 s1, s1
        vmul.f32 s0, s0, s1
        vcvt.s32.f32 s0, s0
        vmov r0, s0
        movs r1, #3
        sdiv r1, r4, r1
        cmp r0, r1
        it gt
        movgt r0, r1
        neg r1, r1
        cmp r0, r1
        it lt
        movlt r0, r1
        ldr r2, [r9, #B_LOOK]   @ (idle, looking round: a third of the
        cmp r2, #1              @ radius that way)
        it eq
        moveq r0, r1
        cmp r2, #2
        it eq
        rsbeq r0, r1, #0
        add r10, r10, r0        @ r10 = x of the face
        movs r7, #SP_EYE        @ r7 = the eyes: ahead, left, right,
        vldr s0, [r9, #B_VX]    @ squashed, hurt
        vldr s2, [r11, #K_HALF]
        vcmp.f32 s0, s2
        vmrs APSR_nzcv, fpscr
        it gt
        movgt r7, #SP_EYE + 2
        vneg.f32 s2, s2
        vcmp.f32 s0, s2
        vmrs APSR_nzcv, fpscr
        it lt
        movlt r7, #SP_EYE + 1
        ldr r0, [r9, #B_LOOK]   @ Idle: looking left or right
        cmp r0, #0
        it ne
        addne r7, r0, #SP_EYE
        ldr r0, [r11, #U_CHARGE]
        cmp r0, #0
        it ne
        movne r7, #SP_EYE + 3
        ldr r0, [r9, #B_HURT]
        cmp r0, #0
        it ne
        movne r7, #SP_EYE + 4
        cmp r4, #17             @ (bigger eyes on a big blob)
        it ge
        addge r7, r7, #SP_EYEB - SP_EYE
        movs r0, #23            @ Eyes at x +- 0.36 r, y - 0.25 r
        mul r0, r0, r4
        asr r5, r0, #6
        cmp r5, #3
        it lt
        movlt r5, #3
        lsl r6, r4, #4
        asr r6, r6, #6
        sub r6, r8, r6
        sub r1, r10, r5
        mov r2, r6
        mov r0, r7
        bl add_sprite
        add r1, r10, r5
        mov r2, r6
        mov r0, r7
        bl add_sprite
        movs r0, #SP_MOUTH      @ Mouth at y + 0.3 r: open in the air or
        ldr r1, [r9, #B_AIR]   @ when hurt
        cmp r1, #8
        it ge
        movge r0, #SP_MOUTH + 1
        ldr r1, [r9, #B_HURT]
        cmp r1, #0
        it ne
        movne r0, #SP_MOUTH + 1
        movs r1, #19
        mul r1, r1, r4
        asr r1, r1, #6
        add r2, r8, r1
        mov r1, r10
        bl add_sprite
bd_bnext:
        add r9, r9, #BSIZE
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne bd_blob
        add sp, sp, #8
bd_done:
        pop {r4-r10, pc}

@ to_screen: s0, s1 = a point of the world -> r1, r2 = where it is on
@ the screen (whole pixels). Needs render_frame's s20-s26: camera x, y,
@ sin, cos, -, camera's screen x, y. (uses s0-s3)
to_screen:
        vsub.f32 s0, s0, s20
        vsub.f32 s1, s1, s21
        vmul.f32 s2, s0, s23    @ x = cx + dx cs - dy sn
        vmls.f32 s2, s1, s22
        vadd.f32 s2, s2, s25
        vmul.f32 s3, s0, s22    @ y = cy + dx sn + dy cs
        vmla.f32 s3, s1, s23
        vadd.f32 s3, s3, s26
        vcvt.s32.f32 s2, s2
        vcvt.s32.f32 s3, s3
        vmov r1, s2
        vmov r2, s3
        bx lr

@ add_sprite: r0 = sprite, r1, r2 = screen position of its anchor: add
@ it to the list if it is on the screen. SPRTAB entry: ink (label),
@ rows, anchor x, anchor y (halfwords); the mask rows follow the ink.
@ (uses r0-r3, r12)
add_sprite:
        ldr r3, =SPRTAB
        ldr r12, [r11, #U_BASE]
        add r3, r12
        add r3, r3, r0, lsl #3
        add r3, r3, r0, lsl #2  @ 12 bytes an entry
        ldrh r0, [r3, #8]       @ Top left corner
        sub r1, r1, r0
        ldrh r0, [r3, #10]
        sub r2, r2, r0
        cmn r1, #16             @ On the screen?
        it lt
        bxlt lr
        cmp r1, #400
        it ge
        bxge lr
        cmp r2, #240
        it ge
        bxge lr
        ldr r0, [r3, #4]
        add r0, r0, r2
        cmp r0, #TOP
        it le
        bxle lr
        ldr r0, [r11, #U_NDL]
        cmp r0, #NDL
        it ge
        bxge lr
        adds r0, #1
        str r0, [r11, #U_NDL]
        subs r0, #1
        movs r12, #DLSIZE
        mul r0, r0, r12
        ldr r12, [r11, #U_DL]
        add r0, r0, r12
        str r1, [r0, #D_X]
        str r2, [r0, #D_Y]
        ldr r1, [r3, #4]
        str r1, [r0, #D_H]
        ldr r2, [r3]
        ldr r12, [r11, #U_BASE]
        add r2, r12
        str r2, [r0, #D_INK]
        add r2, r2, r1, lsl #1
        str r2, [r0, #D_MASK]
        bx lr

@ write_line: r0 = screen line: send that line to the LCD. DMCP's
@ LCD_write_line takes the line's 2-byte header, just before its
@ pixels: byte 0 = 1 (write), byte 1 = line number from the bottom
@ (240 - y). Byte 0 goes back to 0 afterwards, as DB48x does.
write_line:
        push {r4, lr}
        ldr r1, [r11, #U_LCD]
        movs r2, #52
        mla r4, r0, r2, r1
        subs r4, #2
        movs r1, #1
        strb r1, [r4]
        rsb r1, r0, #240
        strb r1, [r4, #1]
        ldr r1, [r11, #U_SENT]
        adds r1, #1
        str r1, [r11, #U_SENT]
        mov r0, r4
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LCD_WRITE_LINE
        blx r3
        movs r1, #0
        strb r1, [r4]
        pop {r4, pc}

@ send_lines: r0 = first line, r1 = last line: send them
send_lines:
        push {r4, r5, r6, lr}
        mov r4, r0
        mov r5, r1
sdl_loop:
        cmp r4, r5
        bgt sdl_done
        mov r0, r4
        bl write_line
        adds r4, #1
        b sdl_loop
sdl_done:
        pop {r4, r5, r6, pc}
        .ltorg
