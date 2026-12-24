@ ============================================================================
@  The main loop, keys, presets and scenes
@ ============================================================================
app_main:
        push {r4, lr}
        ldr r0, [r11, #U_SCR]   @ The blobs, after the back buffer
        add r0, r0, #FBSIZE
        str r0, [r11, #U_BLOBS]
        ldr r0, =KCONST
        ldr r1, [r11, #U_BASE]
        add r0, r1
        add r1, r11, #KC
        movs r2, #NKC
am_kc:
        ldr r3, [r0], #4
        str r3, [r1], #4
        subs r2, #1
        bne am_kc
        ldr r0, =PARTAB
        str r0, [r11, #U_PTAB]
        movs r0, #NPAR
        str r0, [r11, #U_PNUM]
        bl rnd_seed
        ldr r0, [r11, #U_LOADED]
        cmp r0, #0
        bne am_ready
        movs r0, #0
        bl set_preset
        movs r0, #1             @ (the first time: one line of it)
        str r0, [r11, #S_PANEL]
am_ready:
        ldr r0, =SAVEMAGIC
        str r0, [r11, #S_MAGIC]
        movs r0, #1
        str r0, [r11, #U_SAVE]
        bl start_scene
        bl now_ms
        str r0, [r11, #U_LAST]
@ The loop: keys, the steps of 1/60 s that are due (at most 3: when the
@ processor cannot follow, time slows down), a frame
am_loop:
        bl get_key
        cmp r0, #0
        beq am_time
        cmp r0, #K_EXIT
        beq am_done
        bl do_key
        b am_loop
am_time:
        bl apply_params
        bl now_ms
        ldr r1, [r11, #U_LAST]
        subs r2, r0, r1
        cmp r2, #5              @ (not even a third of a step: rest)
        bge am_go
        movs r0, #4
        bl wait_ms
        b am_time
am_go:
        str r0, [r11, #U_LAST]
        add r2, r2, r2, lsl #1
        ldr r4, [r11, #U_ACC]
        add r4, r4, r2
        cmp r4, #150
        it gt
        movgt r4, #150
        cmp r4, #50
        bge am_steps
        str r4, [r11, #U_ACC]
        movs r0, #5
        bl wait_ms
        b am_loop
am_steps:
        subs r4, #50
        ldr r0, [r11, #U_PAUSE]
        cmp r0, #0
        it eq
        bleq goo_step
        cmp r4, #50
        bge am_steps
        str r4, [r11, #U_ACC]
        bl draw_frame
        b am_loop
am_done:
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  do_key: r0 = a key
@ ----------------------------------------------------------------------------
do_key:
        push {r4, r5, lr}
        mov r4, r0
        ldr r1, [r11, #S_PANEL]
        cmp r1, #0
        beq dk_keys
        bl panel_key
        cmp r0, #0
        bne dk_done
dk_keys:
        cmp r4, #K_F1
        bne dk_f2
        ldr r0, [r11, #S_PANEL]
        adds r0, #1             @ None, one line, all
        cmp r0, #3
        it ge
        movge r0, #0
        str r0, [r11, #S_PANEL]
        b dk_done
dk_f2:
        cmp r4, #K_F2
        bne dk_f3
        ldr r0, [r11, #S_PRESET]
        adds r0, #1
        cmp r0, #NPRESET
        it ge
        movge r0, #0
        bl set_preset
        bl start_scene
        b dk_done
dk_f3:
        cmp r4, #K_F3
        bne dk_f4
        bl split_biggest
        b dk_done
dk_f4:
        cmp r4, #K_F4
        bne dk_f5
        ldr r0, [r11, #S_SCENE]
        adds r0, #1
        cmp r0, #NSCENE
        it ge
        movge r0, #0
        str r0, [r11, #S_SCENE]
        b dk_done
dk_f5:
        cmp r4, #K_F5
        bne dk_f6
        ldr r0, [r11, #U_PAUSE]
        eor r0, r0, #1
        str r0, [r11, #U_PAUSE]
        b dk_done
dk_f6:
        cmp r4, #K_F6
        bne dk_enter
        bl help_screen
        b dk_done
dk_enter:
        cmp r4, #K_ENTER
        bne dk_lean
        bl start_scene
        b dk_done
dk_lean:                        @ 4, 6: gravity turns 15 degrees
        ldr r0, [r11, #S_DIR]
        cmp r4, #K_4
        it eq
        subeq r0, r0, #1
        cmp r4, #K_6
        it eq
        addeq r0, r0, #1
        cmp r4, #K_5
        it eq
        moveq r0, #0
        cmp r0, #0
        it lt
        movlt r0, #23
        cmp r0, #24
        it ge
        movge r0, #0
        str r0, [r11, #S_DIR]
        vldr s0, [r11, #K_VMAX] @ 8 2 7 9: a kick; 0: a blast
        vneg.f32 s1, s0
        cmp r4, #K_8
        it eq
        vstreq s1, [r11, #V_KICKY]
        cmp r4, #K_2
        it eq
        vstreq s0, [r11, #V_KICKY]
        cmp r4, #K_7
        it eq
        vstreq s1, [r11, #V_KICKX]
        cmp r4, #K_9
        it eq
        vstreq s0, [r11, #V_KICKX]
        cmp r4, #K_0
        it eq
        vstreq s0, [r11, #V_BLAST]
        ldr r0, [r11, #S_COUNT] @ + -: more or fewer blobs
        cmp r4, #K_ADD
        it eq
        addeq r0, r0, #1
        cmp r4, #K_SUB
        it eq
        subeq r0, r0, #1
        cmp r0, #1
        it lt
        movlt r0, #1
        cmp r0, #MAXB
        it gt
        movgt r0, #MAXB
        str r0, [r11, #S_COUNT]
dk_done:
        pop {r4, r5, pc}
        .ltorg

@ set_preset: r0 = number: its parameters, and its name shown for a while
set_preset:
        push {r4, lr}
        str r0, [r11, #S_PRESET]
        mov r4, r0
        ldr r1, =PRESETS
        ldr r2, [r11, #U_BASE]
        add r1, r2
        movs r2, #2 * NPAR
        mla r1, r0, r2, r1
        add r2, r11, #S_GRAV
        movs r3, #NPAR
sp_loop:
        ldrsh r0, [r1], #2
        str r0, [r2], #4
        subs r3, #1
        bne sp_loop
        ldr r0, =PRENAMES       @ Its name: the r4-th text
        ldr r1, [r11, #U_BASE]
        add r0, r1
sp_name:
        cmp r4, #0
        beq sp_show
sp_char:
        ldrb r1, [r0], #1
        cmp r1, #0
        bne sp_char
        subs r4, #1
        b sp_name
sp_show:
        str r0, [r11, #U_MSG]
        movs r0, #60
        str r0, [r11, #U_NMSG]
        pop {r4, pc}

@ start_scene: S_COUNT new blobs, at places spread over the upper tank
start_scene:
        push {r4-r6, r10, r11, lr}
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
        movs r0, #0
ss_clear:
        str r0, [r10, #B_ALIVE]
        add r10, r10, #BSIZE
        subs r4, #1
        bne ss_clear
        str r0, [r11, #U_OLDCNT]
        str r0, [r11, #U_NALIVE]
        str r0, [r11, #U_ANGLE]
        ldr r0, [r11, #S_SIZE]
        str r0, [r11, #U_OLDSIZE]
        bl apply_params
        pop {r4-r6, r10, r11, pc}

@ ----------------------------------------------------------------------------
@  apply_params: the parameters into the physics' floats, the scene's
@  lines, and as many blobs, of the size, as wanted
@ ----------------------------------------------------------------------------
apply_params:
        push {r4-r6, r10, r11, lr}
        vldr s8, [r11, #K_P01]  @ value / 100
        ldr r0, [r11, #S_GRAV]
        bl ap_pct
        vstr s0, [r11, #V_G]
        ldr r1, =DIRS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        ldr r0, [r11, #S_DIR]
        add r1, r1, r0, lsl #3
        vldr s1, [r1]
        vmul.f32 s1, s1, s0
        vstr s1, [r11, #V_GX]
        vldr s1, [r1, #4]
        vmul.f32 s1, s1, s0
        vstr s1, [r11, #V_GY]
        vldr s9, [r11, #K_HALF]
        ldr r0, [r11, #S_STIFF] @ (each edge moves both its ends: half)
        bl ap_pct
        vmul.f32 s0, s0, s9
        vstr s0, [r11, #V_KE]
        ldr r0, [r11, #S_PRES]
        bl ap_pct
        vstr s0, [r11, #V_KA]
        ldr r0, [r11, #S_ROUND]
        bl ap_pct
        vmul.f32 s0, s0, s9
        vstr s0, [r11, #V_KS]
        ldr r0, [r11, #S_VISC]
        bl ap_pct
        vmul.f32 s0, s0, s9
        vstr s0, [r11, #V_VISC]
        ldr r0, [r11, #S_FRIC]
        bl ap_pct
        vstr s0, [r11, #V_FRIC]
        ldr r0, [r11, #S_BNC]
        bl ap_pct
        vstr s0, [r11, #V_BNC]
        ldr r0, [r11, #S_STK]
        bl ap_pct
        vstr s0, [r11, #V_STK]
        ldr r0, [r11, #S_HEAT]
        bl ap_pct
        vldr s1, [r11, #K_TWO]
        vmul.f32 s0, s0, s1
        vstr s0, [r11, #V_HEAT]
@ The scene's thick lines
        ldr r1, =SCENETAB
        ldr r3, [r11, #U_BASE]
        add r1, r3
        ldr r0, [r11, #S_SCENE]
        ldr r1, [r1, r0, lsl #2]
        add r1, r3
        ldr r4, [r1], #4
        str r4, [r11, #U_NOBS]
        add r2, r11, #OBS
        add r4, r4, r4, lsl #2
ap_obs:
        cmp r4, #0
        beq ap_stir
        ldr r3, [r1], #4
        str r3, [r2], #4
        subs r4, #1
        b ap_obs
ap_stir:
        ldr r0, [r11, #S_SCENE] @ Scene 3: its line turns
        cmp r0, #3
        bne ap_size
        ldr r2, =SINES
        ldr r3, [r11, #U_BASE]
        add r2, r3
        ldr r0, [r11, #U_ANGLE]
        ubfx r0, r0, #2, #8
        add r2, r2, r0, lsl #2
        vldr s2, [r2]           @ sin, cos
        add r2, r2, #256
        vldr s3, [r2]
        movs r0, #88            @ Half its length
        vmov s4, r0
        vcvt.f32.s32 s4, s4
        vldr s5, [r11, #K_CX]
        movs r0, #116
        vmov s6, r0
        vcvt.f32.s32 s6, s6
        vmul.f32 s2, s2, s4
        vmul.f32 s3, s3, s4
        vsub.f32 s0, s5, s3
        vstr s0, [r11, #OBS]
        vsub.f32 s0, s6, s2
        vstr s0, [r11, #OBS + 4]
        vadd.f32 s0, s5, s3
        vstr s0, [r11, #OBS + 8]
        vadd.f32 s0, s6, s2
        vstr s0, [r11, #OBS + 12]
ap_size:
        ldr r0, [r11, #S_SIZE]  @ Another size: all radii in proportion
        ldr r1, [r11, #U_OLDSIZE]
        cmp r0, r1
        beq ap_count
        str r0, [r11, #U_OLDSIZE]
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vmov s1, r1
        vcvt.f32.s32 s1, s1
        vdiv.f32 s0, s0, s1
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
ap_radius:
        vldr s1, [r10, #B_RW]
        vmul.f32 s1, s1, s0
        vstr s1, [r10, #B_RW]
        add r10, r10, #BSIZE
        subs r4, #1
        bne ap_radius
ap_count:
        ldr r0, [r11, #S_COUNT] @ More or fewer blobs wanted than before
        ldr r1, [r11, #U_OLDCNT]
        str r0, [r11, #U_OLDCNT]
        subs r4, r0, r1
        beq ap_done
        blt ap_fewer
ap_more:
        bl free_blob
        cmp r0, #0
        beq ap_done
        mov r10, r0
        bl spawn_blob
        subs r4, #1
        bne ap_more
        b ap_done
ap_fewer:                       @ The last ones go
        ldr r10, [r11, #U_BLOBS]
        ldr r0, =(MAXB - 1) * BSIZE
        add r10, r0
        movs r5, #MAXB - 1
ap_find:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq ap_prev
        movs r0, #0
        str r0, [r10, #B_ALIVE]
        adds r4, #1
        beq ap_done
ap_prev:
        sub r10, r10, #BSIZE
        subs r5, #1
        bgt ap_find
ap_done:
        pop {r4-r6, r10, r11, pc}

@ ap_pct: r0 = integer, s8 = 0.01 -> s0 = r0 / 100
ap_pct:
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        vmul.f32 s0, s0, s8
        bx lr
        .ltorg

@ help_screen: the keys, until one is pressed
help_screen:
        push {r4, lr}
        ldr r2, =HELPTXT
        movs r3, #NHELP
        bl help_page
        bl now_ms
        str r0, [r11, #U_LAST]
        pop {r4, pc}
        .ltorg
