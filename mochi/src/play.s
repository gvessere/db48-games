@ ============================================================================
@  A level: timing, keys, objects, the camera
@ ============================================================================

@ ----------------------------------------------------------------------------
@  play_level: play the level U_LEVEL until U_RESULT is set
@  The physics runs in steps of 1/60 s: U_ACC counts the time not yet
@  simulated in 1/3 ms, so a step is 50. After the steps that are due, a
@  frame is drawn. A long pause (slow frame) runs at most 6 steps.
@ ----------------------------------------------------------------------------
play_level:
        push {r4, lr}
        bl load_level
        movs r0, #0             @ The whole play area, with the score
        str r0, [r11, #U_DEMO]
        movs r0, #TOP
        str r0, [r11, #U_Y0]
        movs r0, #240
        str r0, [r11, #U_Y1]
        ldr r0, =MUS_LEVEL      @ The level's tune
        bl music_play
pl_restart:
        bl flush_keys
        bl clear_screen
        movs r0, #1
        str r0, [r11, #U_HUD]
        str r0, [r11, #U_FULL]  @ The whole screen is new
        movs r0, #0
        str r0, [r11, #U_ACC]
        str r0, [r11, #U_EVT]
        str r0, [r11, #U_CHARGE]
        str r0, [r11, #U_JLAST]
        bl render_frame
        bl now_ms
        str r0, [r11, #U_LAST]
pl_loop:
        ldr r1, [r11, #U_SDB]   @ Auto-off time: pause (which switches off)
        ldr r0, [r1]
        tst r0, #ST_PGM_END
        bne pl_pause
        bl poll_keys
        ldr r0, [r11, #U_EVT]
        cmp r0, #0
        bne pl_pause
        bl now_ms               @ Time since the last frame, in 1/3 ms
        ldr r1, [r11, #U_LAST]
        str r0, [r11, #U_LAST]
        subs r0, r0, r1
        add r0, r0, r0, lsl #1
        ldr r4, [r11, #U_ACC]
        add r4, r4, r0
        cmp r4, #300            @ At most 6 steps per frame
        it gt
        movgt r4, #300
        cmp r4, #50
        bge pl_steps
        str r4, [r11, #U_ACC]   @ Not time for a step yet: sleep until it
        rsb r0, r4, #52         @ is, (50 - acc) / 3 ms rounded up
        movs r1, #3
        udiv r0, r0, r1
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_DELAY
        blx r3
        b pl_loop
pl_steps:
        subs r4, #50
        bl tick
        ldr r0, [r11, #U_RESULT]
        cmp r0, #0
        bne pl_done
        cmp r4, #50
        bge pl_steps
        str r4, [r11, #U_ACC]
        bl render_frame
        b pl_loop
pl_pause:
        bl pause_screen         @ -> r0 = 1 to quit
        cmp r0, #0
        beq pl_restart
        movs r0, #3
        str r0, [r11, #U_RESULT]
pl_done:
        bl music_stop
        bl sound_silence
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  load_level: set up level U_LEVEL from its start
@  LEVELTAB entry (32 bytes): +0 blocks across, +2 samples down, +4
@  width, +6 height (pixels), +8 packed ground, +12 objects (labels), +16
@  start x, +18 start y, +20 berries, +22 objects, +24 name
@ ----------------------------------------------------------------------------
load_level:
        push {r4, r5, r6, lr}
        ldr r0, [r11, #U_LEVEL]
        ldr r4, =LEVELTAB
        add r4, r4, r0, lsl #5
        ldr r5, [r11, #U_BASE]
        add r4, r5              @ r4 = level record
        str r4, [r11, #U_LREC]
        ldrh r0, [r4]
        str r0, [r11, #U_GW]
        ldrh r0, [r4, #2]
        str r0, [r11, #U_GH]
        ldrh r0, [r4, #4]
        str r0, [r11, #U_LW]
        ldrh r0, [r4, #6]
        str r0, [r11, #U_LH]
        ldrh r0, [r4, #4]       @ Last sample column and row with a next
        lsr r0, r0, #3          @ one
        subs r0, #1
        str r0, [r11, #U_IMAX]
        ldrh r0, [r4, #2]
        subs r0, #2
        str r0, [r11, #U_JMAX]
        ldr r0, [r11, #U_SCR]   @ The ground: unpacked after the rest of
        ldr r1, =LVMAP          @ the scratch area
        add r0, r0, r1
        str r0, [r11, #U_FIELD]
        ldrh r1, [r4]
        ldrh r2, [r4, #2]
        adds r2, #3
        lsr r2, r2, #2
        mul r1, r1, r2
        add r0, r0, r1, lsl #1
        str r0, [r11, #U_BLK]
        ldr r0, [r4, #8]
        add r0, r5
        bl unpack_level
        ldr r0, [r4, #12]
        add r0, r5
        str r0, [r11, #U_OBJ]
        ldrh r0, [r4, #20]
        str r0, [r11, #U_BERRIES]
        ldrh r0, [r4, #22]
        str r0, [r11, #U_NOBJ]
        ldrh r0, [r4, #16]
        str r0, [r11, #U_SPAWNX]
        ldrh r0, [r4, #18]
        str r0, [r11, #U_SPAWNY]
        movs r0, #0
        add r1, r11, #U_TAKEN
        movs r2, #8
ll_taken:
        str r0, [r1], #4
        subs r2, #1
        bne ll_taken
        str r0, [r11, #U_SPRT]
        str r0, [r11, #U_EATEN]
        str r0, [r11, #U_TICKS]
        str r0, [r11, #U_RESULT]
        str r0, [r11, #U_GOALT]
        vldr s0, [r11, #F_MASS] @ Mochi as it was (in one piece, at most
        ldr r0, =MASS_MAX       @ MASS_MAX)
        vmov s1, r0
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s0, s1
        vstr s0, [r11, #F_MASS]
        bl blobs_spawn
        pop {r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@  tick: one step of the game (1/60 s)
@ ----------------------------------------------------------------------------
tick:
        push {r4, r5, r6, lr}
        bl sound_tick
        ldr r0, [r11, #U_TICKS]
        adds r0, #1
        str r0, [r11, #U_TICKS]
        movs r1, #60            @ A new second: the clock on the score
        udiv r2, r0, r1         @ line changes
        mls r2, r2, r1, r0
        cmp r2, #0
        itt eq
        moveq r2, #1
        streq r2, [r11, #U_HUD]
@ The keys: 4 tilts left, 6 right, the jump key (or both 4 and 6)
@ squashes; letting go jumps
        ldr r4, [r11, #U_HELD]
        ldr r0, [r11, #U_GOALT] @ At the flower: no more control
        cmp r0, #0
        it ne
        movne r4, #0
        and r1, r4, #3
        cmp r1, #3
        itt eq
        orreq r4, r4, #4
        biceq r4, r4, #3
        movs r0, #0             @ r0 = tilt wanted
        tst r4, #1
        it ne
        subne r0, r0, #TILTS
        tst r4, #2
        it ne
        addne r0, r0, #TILTS
        ldr r1, [r11, #U_TILT]  @ One tilt step at a time towards it
        cmp r1, r0
        it lt
        addlt r1, #1
        it gt
        subgt r1, #1
        str r1, [r11, #U_TILT]
        bl all_ground_normals
        vldr s0, [r11, #F_SN]   @ (the tilt of the last step, for drawing)
        vldr s1, [r11, #F_CS]
        vstr s0, [r11, #F_PSN]
        vstr s1, [r11, #F_PCS]
        ldr r2, =TILTTAB        @ Gravity's direction for this tilt
        ldr r3, [r11, #U_BASE]
        add r2, r3
        add r1, r1, #TILTS
        add r2, r2, r1, lsl #3
        vldr s0, [r2]
        vldr s1, [r2, #4]
        vstr s0, [r11, #F_SN]
        vstr s1, [r11, #F_CS]
        ldr r1, [r11, #U_CHARGE]
        tst r4, #4
        beq tk_nojump
        adds r1, #1             @ Squashing: the world sinks a little
        cmp r1, #255
        it gt
        movgt r1, #255
        str r1, [r11, #U_CHARGE]
        lsr r0, r1, #2
        cmp r0, #6
        it gt
        movgt r0, #6
        str r0, [r11, #U_BUMP]
        b tk_step
tk_nojump:
        bl bump_tick
        ldr r1, [r11, #U_CHARGE]
        cmp r1, #0
        beq tk_step
        movs r0, #0
        str r0, [r11, #U_CHARGE]
        str r0, [r11, #U_BUMPT] @ Let go: the world jolts up
        vmov s2, r1             @ Speed: JUMPV + JUMPC * steps held,
        vcvt.f32.s32 s2, s2     @ at most JUMPMAX
        vldr s3, [r11, #K_JUMPC]
        vldr s8, [r11, #K_JUMPV]
        vmla.f32 s8, s2, s3
        vldr s3, [r11, #K_JUMPMAX]
        vcmp.f32 s8, s3
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s8, s3
        push {r10}
        ldr r10, [r11, #U_BLOBS] @ Each blob on the ground (or just off
        movs r5, #MAXB          @ it) is thrown
        movs r6, #0
tk_jblob:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq tk_jnext
        ldr r0, [r10, #B_AIR]
        cmp r0, #6
        bge tk_jnext
        vldr s0, [r10, #B_GNX]  @ Direction: out of the ground (blended
        vldr s1, [r10, #B_GNY]  @ with straight up by JUMPUP)
        vldr s4, [r11, #K_JUMPUP]
        vldr s5, [r11, #K_ONE]
        vsub.f32 s5, s5, s4
        vmul.f32 s0, s0, s5
        vmul.f32 s1, s1, s5
        vldr s2, [r11, #F_SN]
        vmls.f32 s0, s2, s4
        vldr s2, [r11, #F_CS]
        vmls.f32 s1, s2, s4
        bl unit_vec
        vmul.f32 s0, s0, s8
        vmul.f32 s1, s1, s8
        vstr s0, [r10, #B_JX]
        vstr s1, [r10, #B_JY]
        movs r0, #99
        str r0, [r10, #B_AIR]
        movs r6, #1
tk_jnext:
        add r10, r10, #BSIZE
        subs r5, #1
        bne tk_jblob
        pop {r10}
        cmp r6, #0
        beq tk_step
        ldr r0, =SFX_JUMP
        bl sfx_play
tk_step:
        mov r0, r4              @ Nothing pressed for a while: Mochi
        bl idle_tick            @ looks round, hops
        bl gather_tick          @ The merge key: they pull together
        ldr r0, [r11, #U_SPLITQ] @ The split key: split
        cmp r0, #0
        beq tk_phys
        movs r0, #0
        str r0, [r11, #U_SPLITQ]
        ldr r0, [r11, #U_GOALT]
        cmp r0, #0
        it eq
        bleq blobs_split
tk_phys:
        bl blobs_step
        bl objects_update
        bl camera_update
        ldr r0, [r11, #U_GOALT] @ At the flower: the level ends after
        cmp r0, #0              @ a moment
        beq tk_done
        adds r0, #1
        str r0, [r11, #U_GOALT]
        cmp r0, #100
        itt ge
        movge r0, #1
        strge r0, [r11, #U_RESULT]
tk_done:
        pop {r4, r5, r6, pc}

@ all_ground_normals: ground_normal for each blob, and its time without
@ harm counted down
all_ground_normals:
        push {r4, r10, r11, lr}
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
agn_loop:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq agn_next
        bl ground_normal
        ldr r0, [r10, #B_HURT]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r10, #B_HURT]
agn_next:
        add r10, r10, #BSIZE
        subs r4, #1
        bne agn_loop
        pop {r4, r10, r11, pc}

@ ground_normal: r10 = a blob: B_GNX, B_GNY = the mean direction out of
@ the ground where it touched it in the last step, if it did (else as it
@ was)
ground_normal:
        push {r4, lr}
        vldr s0, [r11, #K_ZERO]
        vmov.f32 s1, s0
        movs r2, #NP
        mov r0, r10
gn_sum:
        vldr s2, [r0, #CNX]
        vadd.f32 s0, s0, s2
        vldr s2, [r0, #CNY]
        vadd.f32 s1, s1, s2
        adds r0, #4
        subs r2, #1
        bne gn_sum
        vmul.f32 s2, s0, s0     @ Touching at all?
        vmla.f32 s2, s1, s1
        vldr s3, [r11, #K_EPS]
        vldr s4, [r11, #K_HALF]
        vmul.f32 s4, s4, s4
        vcmp.f32 s2, s4
        vmrs APSR_nzcv, fpscr
        blt gn_done
        bl unit_vec
        vstr s0, [r10, #B_GNX]
        vstr s1, [r10, #B_GNY]
gn_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  idle_tick: r0 = keys held. With no key held (nor squashing, nor at
@  the flower, nor pulling together) for 2 s, the Mochis come alive:
@  each on its own 8 s round (blob k starts it 157 k steps later), it
@  looks left, then right, hops in place, then hops a little to the left
@  and to the right, and once more in place (B_LOOK for its face; small
@  jumps out of the ground, a bit sideways on the screen).
@    r4 blobs left    r5 step in the round    r6 blob number    r10 blob
@ ----------------------------------------------------------------------------
idle_tick:
        push {r4, r5, r6, r10, r11, lr}
        ldr r1, [r11, #U_CHARGE]
        orrs r0, r0, r1
        ldr r1, [r11, #U_GOALT]
        orrs r0, r0, r1
        ldr r1, [r11, #U_GATHER]
        orrs r0, r0, r1
        ldr r1, [r11, #U_IDLE]
        it eq
        addeq r1, #1
        it ne
        movne r1, #0
        str r1, [r11, #U_IDLE]
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
        movs r6, #0
it_blob:
        movs r1, #0             @ (looking where it rolls)
        str r1, [r10, #B_LOOK]
        ldr r0, [r11, #U_IDLE]
        subs r0, #120
        blt it_next
        ldr r1, [r10, #B_ALIVE]
        cmp r1, #0
        beq it_next
        movs r1, #157           @ r0 = step in its round
        mla r0, r6, r1, r0
        movw r1, #480
        udiv r2, r0, r1
        mls r0, r2, r1, r0
        cmp r0, #60             @ 0-59 left, 90-149 right
        blt it_left
        cmp r0, #90
        blt it_next
        cmp r0, #150
        blt it_right
        cmp r0, #170            @ 170 hop
        beq it_hop0
        cmp r0, #210            @ 210 hop left, looking left to 249
        beq it_hopl
        blt it_next
        cmp r0, #250
        blt it_left
        cmp r0, #260            @ 260 hop right, looking right to 299
        beq it_hopr
        blt it_next
        cmp r0, #300
        blt it_right
        cmp r0, #330            @ 330 hop
        beq it_hop0
        b it_next
it_hop0:
        movs r0, #0
        bl hop
        b it_next
it_hopl:
        mvn r0, #0
        bl hop
it_left:
        movs r1, #1
        str r1, [r10, #B_LOOK]
        b it_next
it_hopr:
        movs r0, #1
        bl hop
it_right:
        movs r1, #2
        str r1, [r10, #B_LOOK]
it_next:
        add r10, r10, #BSIZE
        adds r6, #1
        subs r4, #1
        bne it_blob
        pop {r4, r5, r6, r10, r11, pc}

@ hop: r10 = blob, r0 = -1 left, 0 straight, 1 right: if it is on the
@ ground, it hops, out of the ground and a little that way on the screen
@ (screen x is the world's (cs, -sn))
hop:
        ldr r1, [r10, #B_AIR]
        cmp r1, #3
        it ge
        bxge lr
        push {r4, lr}
        vmov s8, r0
        vcvt.f32.s32 s8, s8
        vldr s9, [r11, #K_HOPS]
        vmul.f32 s8, s8, s9
        vldr s10, [r11, #F_CS]
        vmul.f32 s10, s10, s8
        vldr s11, [r11, #F_SN]
        vmul.f32 s11, s11, s8
        vldr s0, [r10, #B_GNX]
        vldr s1, [r10, #B_GNY]
        vadd.f32 s0, s0, s10
        vsub.f32 s1, s1, s11
        bl unit_vec
        vldr s2, [r11, #K_HOP]
        vmul.f32 s0, s0, s2
        vmul.f32 s1, s1, s2
        vstr s0, [r10, #B_JX]
        vstr s1, [r10, #B_JY]
        movs r0, #99
        str r0, [r10, #B_AIR]
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  gather_tick: while U_GATHER counts down (the merge key), each blob is
@  pulled towards the centre of all of them (GATHER_A a step) and they
@  may merge at once; it stops when only one is left.
@ ----------------------------------------------------------------------------
gather_tick:
        ldr r0, [r11, #U_GATHER]
        cmp r0, #0
        it eq
        bxeq lr
        push {r4, r10, r11, lr}
        subs r0, #1
        ldr r1, [r11, #U_NBLOB]
        cmp r1, #2
        it lt
        movlt r0, #0
        str r0, [r11, #U_GATHER]
        blt gt_done
        movs r0, #0
        str r0, [r11, #U_MERGET]
        ldr r0, =GATHER_A
        vmov s8, r0
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
gt_loop:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq gt_next
        vldr s0, [r11, #F_CX]   @ Towards the centre of them all
        vldr s1, [r11, #F_CY]
        vldr s2, [r10, #B_CX]
        vldr s3, [r10, #B_CY]
        vsub.f32 s0, s0, s2
        vsub.f32 s1, s1, s3
        bl unit_vec
        vldr s2, [r10, #B_JX]   @ (added to any other push)
        vldr s3, [r10, #B_JY]
        vmla.f32 s2, s0, s8
        vmla.f32 s3, s1, s8
        vstr s2, [r10, #B_JX]
        vstr s3, [r10, #B_JY]
gt_next:
        add r10, r10, #BSIZE
        subs r4, #1
        bne gt_loop
gt_done:
        pop {r4, r10, r11, pc}
        .ltorg

@ unit_vec: s0, s1 = a vector -> the same, length 1 (or 0, 0) (uses s2, s3)
unit_vec:
        vmul.f32 s2, s0, s0
        vmla.f32 s2, s1, s1
        vsqrt.f32 s2, s2
        vldr s3, [r11, #K_EPS]
        vadd.f32 s2, s2, s3
        vdiv.f32 s0, s0, s2
        vdiv.f32 s1, s1, s2
        bx lr

@ bump_tick: the world's jolt after a jump: U_BUMP follows BUMPS, one a
@ step (pixels on the screen, up negative), then 0
bump_tick:
        ldr r0, [r11, #U_BUMPT]
        cmp r0, #0
        blt bt_none
        ldr r1, =BUMPS
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldrsb r2, [r1, r0]
        str r2, [r11, #U_BUMP]
        adds r0, #1
        cmp r0, #NBUMPS
        it ge
        movge r0, #-1
        str r0, [r11, #U_BUMPT]
        bx lr
bt_none:
        movs r0, #0
        str r0, [r11, #U_BUMP]
        bx lr
        .ltorg

BUMPS:  .byte -9, -12, -10, -7, -4, -2, 0, 1, 1, 0
        .equ NBUMPS, 10
        .align 2

@ ----------------------------------------------------------------------------
@  objects_update: what the blob touches. The blob is round enough that
@  the distance from its centre tells.
@    r4 object record    r5 index    r6 count    r7 type    r8 taken bits
@    s16 centre x    s17 centre y    s18 radius
@ ----------------------------------------------------------------------------
objects_update:
        push {r4, r10, r11, lr}
        ldr r10, [r11, #U_BLOBS]
        movs r4, #MAXB
        ldr r0, [r11, #U_SPRT]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r11, #U_SPRT]
ou_blob:
        ldr r0, [r10, #B_ALIVE]
        cmp r0, #0
        beq ou_bnext
        bl objects_blob         @ -> r0 = 1 if all was lost (start again)
        cmp r0, #0
        bne ou_bdone
ou_bnext:
        add r10, r10, #BSIZE
        subs r4, #1
        bne ou_blob
ou_bdone:
        pop {r4, r10, r11, pc}

@ objects_blob: r10 = a blob: what it touches -> r0 = 1 if the last blob
@ was lost (all starts again from the last flag), else 0
objects_blob:
        push {r4-r8, lr}
        ldr r4, [r11, #U_OBJ]
        ldr r6, [r11, #U_NOBJ]
        movs r5, #0
        vldr s16, [r10, #B_CX]
        vldr s17, [r10, #B_CY]
        vldr s18, [r10, #B_R]
ou_loop:
        cmp r5, r6
        bge ou_done
        ldrh r7, [r4]
        add r0, r11, #U_TAKEN   @ r8 = 1 if taken already
        lsr r1, r5, #3
        ldrb r0, [r0, r1]
        and r1, r5, #7
        lsr r0, r0, r1
        and r8, r0, #1
        ldrh r0, [r4, #2]       @ s0 = squared distance to the centre
        vmov s0, r0
        vcvt.f32.s32 s0, s0
        ldrh r0, [r4, #4]
        vmov s1, r0
        vcvt.f32.s32 s1, s1
        vsub.f32 s0, s0, s16
        vsub.f32 s1, s1, s17
        vstr s0, [r11, #F_TMP]  @ (the direction, for a hit)
        vmul.f32 s2, s0, s0
        vmla.f32 s2, s1, s1
        cmp r7, #O_BERRY        @ s3 = how close it has to be: radius +
        it eq
        moveq r0, #9
        cmp r7, #O_SPIKE
        it eq
        moveq r0, #12
        cmp r7, #O_FLAG
        it eq
        moveq r0, #12
        cmp r7, #O_GOAL
        it eq
        moveq r0, #16
        cmp r7, #O_SPRING
        it eq
        moveq r0, #8
        vmov s3, r0
        vcvt.f32.s32 s3, s3
        vadd.f32 s3, s3, s18
        vmul.f32 s3, s3, s3
        vcmp.f32 s2, s3
        vmrs APSR_nzcv, fpscr
        bge ou_next             @ Too far
        cmp r7, #O_BERRY
        beq ou_berry
        cmp r7, #O_SPIKE
        beq ou_spike
        cmp r7, #O_FLAG
        beq ou_flag
        cmp r7, #O_SPRING
        beq ou_spring
        ldr r0, [r11, #U_GOALT] @ The flower
        cmp r0, #0
        bne ou_next
        movs r0, #1
        str r0, [r11, #U_GOALT]
        ldr r0, =MUS_GOAL
        bl music_play
        b ou_next
ou_berry:
        cmp r8, #0
        bne ou_next
        bl take_obj
        ldr r0, [r11, #U_EATEN]
        adds r0, #1
        str r0, [r11, #U_EATEN]
        vldr s0, [r10, #B_MASS] @ A berry more of mass (at most MASS_MAX)
        vldr s1, [r11, #K_ONE]
        vadd.f32 s0, s0, s1
        ldr r0, =MASS_MAX
        vmov s1, r0
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        it gt
        vmovgt.f32 s0, s1
        vstr s0, [r10, #B_MASS]
        movs r0, #1
        str r0, [r11, #U_HUD]
        ldr r0, =SFX_BERRY
        bl sfx_play
        b ou_next
ou_spring:                      @ A mushroom: unless the blob goes up
        vldr s0, [r10, #B_VY]   @ already, it goes up at 9.5 pixels a step
        vldr s1, [r11, #K_ONE]  @ (whatever its speed), and on sideways
        vneg.f32 s1, s1
        vcmp.f32 s0, s1
        vmrs APSR_nzcv, fpscr
        blt ou_next
        movs r0, #19
        vmov s1, r0
        vcvt.f32.s32 s1, s1
        vldr s2, [r11, #K_HALF]
        vmul.f32 s1, s1, s2
        vadd.f32 s0, s0, s1
        vneg.f32 s0, s0
        vstr s0, [r10, #B_JY]
        movs r0, #99
        str r0, [r10, #B_AIR]
        str r5, [r11, #U_SPRI]
        movs r0, #12
        str r0, [r11, #U_SPRT]
        ldr r0, =SFX_SPRING
        bl sfx_play
        b ou_next
ou_flag:
        cmp r8, #0
        bne ou_next
        bl take_obj
        ldrh r0, [r4, #2]       @ Start again here from now on
        str r0, [r11, #U_SPAWNX]
        ldrh r0, [r4, #4]
        subs r0, #8
        str r0, [r11, #U_SPAWNY]
        ldr r0, =SFX_FLAG
        bl sfx_play
        b ou_next
ou_spike:
        ldr r0, [r10, #B_HURT]
        cmp r0, #0
        bne ou_next
        vldr s4, [r10, #B_MASS] @ As small as can be (START_MASS): gone
        ldr r0, =START_MASS
        vmov s5, r0
        vcmp.f32 s4, s5
        vmrs APSR_nzcv, fpscr
        ble ou_pop
        vldr s6, [r11, #K_ONE]  @ Else 3 berries smaller (not below
        vadd.f32 s7, s6, s6     @ START_MASS)
        vadd.f32 s7, s7, s6
        vsub.f32 s4, s4, s7
        vcmp.f32 s4, s5
        vmrs APSR_nzcv, fpscr
        it lt
        vmovlt.f32 s4, s5
        vstr s4, [r10, #B_MASS]
        movs r0, #HURT_STEPS
        str r0, [r10, #B_HURT]
        vldr s0, [r11, #F_TMP]  @ Pushed away from it, and up a little:
        vmul.f32 s2, s0, s0     @ direction = -(dx, dy) / distance
        vmla.f32 s2, s1, s1
        vsqrt.f32 s2, s2
        vldr s3, [r11, #K_EPS]
        vadd.f32 s2, s2, s3
        vldr s3, [r11, #K_HURTV]
        vdiv.f32 s3, s3, s2
        vnmul.f32 s0, s0, s3
        vnmul.f32 s1, s1, s3
        vldr s2, [r11, #K_HURTV] @ (and up, against gravity)
        vldr s3, [r11, #K_HALF]
        vmul.f32 s2, s2, s3
        vldr s3, [r11, #F_SN]
        vmls.f32 s0, s2, s3
        vldr s3, [r11, #F_CS]
        vmls.f32 s1, s2, s3
        vstr s0, [r10, #B_JX]
        vstr s1, [r10, #B_JY]
        movs r0, #1
        str r0, [r11, #U_HUD]
        ldr r0, =SFX_HURT
        bl sfx_play
        b ou_next
ou_pop:
        movs r0, #0             @ The blob is gone
        str r0, [r10, #B_ALIVE]
        bl blobs_total
        ldr r0, [r11, #U_NBLOB]
        cmp r0, #0
        bne ou_popped
        ldr r0, =START_MASS     @ The last one: back to the last flag
        str r0, [r11, #F_MASS]
        bl blobs_spawn
        ldr r10, [r11, #U_BLOBS]
        movs r0, #HURT_STEPS
        str r0, [r10, #B_HURT]
        ldr r0, =SFX_LOST
        bl sfx_play
        movs r0, #1
        pop {r4-r8, pc}
ou_popped:
        ldr r0, =SFX_HURT
        bl sfx_play
        movs r0, #0
        pop {r4-r8, pc}
ou_next:
        adds r4, #OSIZE
        adds r5, #1
        b ou_loop
ou_done:
        movs r0, #0
        pop {r4-r8, pc}

@ take_obj: r5 = object index: mark it taken
take_obj:
        add r0, r11, #U_TAKEN
        lsr r1, r5, #3
        ldrb r2, [r0, r1]
        and r3, r5, #7
        movs r12, #1
        lsl r12, r12, r3
        orr r2, r2, r12
        strb r2, [r0, r1]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  camera_update: the camera moves part of the way towards the blob, a
@  little ahead of where it is going. Its point is the centre of the
@  play area, around which the view turns with the tilt.
@ ----------------------------------------------------------------------------
camera_update:
        vldr s0, [r11, #F_CAMX]
        vldr s1, [r11, #F_CAMY]
        vstr s0, [r11, #F_PCAMX]
        vstr s1, [r11, #F_PCAMY]
        vldr s2, [r11, #F_VX]   @ Target: the blob, a little ahead
        vldr s3, [r11, #K_LOOK]
        vldr s4, [r11, #F_CX]
        vmla.f32 s4, s2, s3
        vldr s6, [r11, #F_CY]
        vldr s7, [r11, #K_CAMK]
        vsub.f32 s4, s4, s0     @ cam += (target - cam) * CAMK
        vmla.f32 s0, s4, s7
        vsub.f32 s6, s6, s1
        vmla.f32 s1, s6, s7
        vstr s0, [r11, #F_CAMX]
        vstr s1, [r11, #F_CAMY]
        bx lr

@ ----------------------------------------------------------------------------
@  Keys
@ ----------------------------------------------------------------------------

@ poll_keys: take the key presses waiting (EXIT, R/S, 0) and read which
@ keys are held now: U_HELD = 1 left, 2 right, 4 jump.
@ The held-key scan can miss a key now and then, and letting go of the
@ jump key jumps: so the jump key counts as held until none was seen
@ for 60 ms (a press in the buffer counts as seen).
@    r4 key    r5 held bits
poll_keys:
        push {r4, r5, r6, lr}
pk_loop:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pk_held
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        mov r4, r0
        cmp r4, #K_EXIT
        itt eq
        moveq r1, #1
        streq r1, [r11, #U_EVT]
        cmp r4, #K_RS
        itt eq
        moveq r1, #2
        streq r1, [r11, #U_EVT]
        cmp r4, #K_0            @ 0: sound on or off
        it eq
        bleq toggle_sound
        cmp r4, #K_2            @ 2: split
        itt eq
        moveq r1, #1
        streq r1, [r11, #U_SPLITQ]
        cmp r4, #K_SUB          @ -: the Mochis pull together and merge
        itt eq
        moveq r1, #GATHER_STEPS
        streq r1, [r11, #U_GATHER]
        mov r0, r4
        bl key_bits
        tst r0, #4
        beq pk_loop
        bl now_ms
        str r0, [r11, #U_JLAST]
        b pk_loop
pk_held:
        movs r0, #0
        str r0, [r11, #U_K1]
        str r0, [r11, #U_K2]
        add r0, r11, #U_K1
        add r1, r0, #4
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #READ_KEY
        blx r3
        ldr r0, [r11, #U_K1]
        bl key_bits
        mov r5, r0
        ldr r0, [r11, #U_K2]
        bl key_bits
        orr r5, r5, r0
        bl now_ms
        tst r5, #4
        it ne
        strne r0, [r11, #U_JLAST]
        and r5, r5, #3
        ldr r1, [r11, #U_JLAST]
        cmp r1, #0
        beq pk_done
        subs r0, r0, r1
        cmp r0, #60
        it lt
        orrlt r5, r5, #4
pk_done:
        str r5, [r11, #U_HELD]
        pop {r4, r5, r6, pc}

@ key_bits: r0 = key code -> r0 = 1 left, 2 right, 4 jump, 0 other
key_bits:
        cmp r0, #K_4
        it ne
        cmpne r0, #K_1
        beq kb_left
        cmp r0, #K_6
        it ne
        cmpne r0, #K_3
        beq kb_right
        cmp r0, #K_8
        it ne
        cmpne r0, #K_5
        beq kb_jump
        cmp r0, #K_7
        it ne
        cmpne r0, #K_9
        beq kb_jump
        cmp r0, #K_ENTER
        it ne
        cmpne r0, #K_ADD
        beq kb_jump
        cmp r0, #K_UP
        it ne
        cmpne r0, #K_MUL
        beq kb_jump
        movs r0, #0
        bx lr
kb_left:
        movs r0, #1
        bx lr
kb_right:
        movs r0, #2
        bx lr
kb_jump:
        movs r0, #4
        bx lr
        .ltorg
