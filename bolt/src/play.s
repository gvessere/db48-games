@ ============================================================================
@  A level: timing, the hero, blocks, the camera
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
        ldr r0, =MUS_MAIN       @ The level's tune
        bl music_play
pl_restart:
        bl clear_screen
        movs r0, #1
        str r0, [r11, #U_HUD]
        str r0, [r11, #U_FULL]  @ The whole screen is new
        movs r0, #0
        str r0, [r11, #U_ACC]
        str r0, [r11, #U_EVT]
        str r0, [r11, #U_JPRESS]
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
@  load_level: set up level U_LEVEL, from its start or its checkpoint
@ ----------------------------------------------------------------------------
load_level:
        push {r4-r6, lr}
        ldr r0, [r11, #U_LEVEL]
        movs r1, #20
        ldr r4, =LEVELTAB
        mla r4, r0, r1, r4
        ldr r5, [r11, #U_BASE]
        add r4, r5              @ r4 = level record
        str r4, [r11, #U_LREC]
        ldrh r0, [r4]
        str r0, [r11, #U_LW]
        ldr r0, [r4, #12]
        add r0, r5
        str r0, [r11, #U_MAP]
        add r0, r11, #CHG       @ Nothing hit or taken yet
        movs r1, #0
        movw r2, #CHGSIZE
ll_chg:
        subs r2, #4
        str r1, [r0, r2]
        bne ll_chg
        add r0, r11, #OBJS      @ No objects
        movs r2, #NOBJ * OSIZE
ll_obj:
        subs r2, #4
        str r1, [r0, r2]
        bne ll_obj
        ldrh r6, [r4, #2]       @ r6 = start column (or checkpoint)
        ldr r0, [r11, #U_CKPT]
        cmp r0, #0
        it ne
        ldrhne r6, [r4, #4]
        add r0, r11, #HERO      @ The hero, standing on the ground
        movs r1, #0
        movs r2, #OSIZE
ll_hero:
        subs r2, #4
        str r1, [r0, r2]
        bne ll_hero
        lsl r1, r6, #12         @ x = column * 16 pixels * 256
        str r1, [r0, #O_X]
        movs r1, #192 - 16      @ y = ground - height
        ldr r2, [r11, #H_BIG]
        cmp r2, #0
        it ne
        movne r1, #192 - 32
        lsl r1, r1, #8
        str r1, [r0, #O_Y]
        movs r0, #0
        str r0, [r11, #H_FACE]
        str r0, [r11, #H_STATE]
        str r0, [r11, #H_TIMER]
        str r0, [r11, #H_INV]
        str r0, [r11, #H_ANIM]
        str r0, [r11, #H_JBUF]
        str r0, [r11, #H_COYOTE]
        str r0, [r11, #U_TICKS]
        str r0, [r11, #U_BUMPT]
        str r0, [r11, #U_RESULT]
        movs r0, #1
        str r0, [r11, #H_GND]
        str r0, [r11, #U_HUD]
        mvn r0, #0
        str r0, [r11, #U_BUMPC]
        movs r0, #48            @ Flag at the top of the pole
        str r0, [r11, #U_FLAGY]
        ldrh r0, [r4, #10]      @ Time
        str r0, [r11, #U_TIME]
        movs r0, #24
        str r0, [r11, #U_TTICK]
        lsl r0, r6, #4          @ Camera 3 tiles left of the hero
        subs r0, #48
        it lt
        movlt r0, #0
        str r0, [r11, #U_CAMX]
        ldr r1, [r4, #16]       @ Objects: skip those behind the camera
        add r1, r5
ll_skip:
        ldrb r2, [r1]
        cmp r2, #255
        beq ll_sdone
        lsl r2, r2, #4
        cmp r2, r0
        bge ll_sdone
        adds r1, #4
        b ll_skip
ll_sdone:
        str r1, [r11, #U_SPAWN]
        bl spawn_check          @ Those on screen appear now
        bl snapshot             @ Nothing moving between steps yet
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  tick: one step of the game (1/60 s)
@ ----------------------------------------------------------------------------
tick:
        push {r4, lr}
        bl snapshot
        bl sound_tick
        ldr r0, [r11, #U_TICKS]
        adds r0, #1
        str r0, [r11, #U_TICKS]
        bl hero_update
        ldr r0, [r11, #H_STATE] @ Everything stops while the hero dies
        cmp r0, #1
        beq tk_done
        bl objs_update
        bl camera_update
        bl spawn_check
        ldr r0, [r11, #U_BUMPT] @ Bumped block comes back down
        cmp r0, #0
        beq tk_time
        subs r0, #1
        str r0, [r11, #U_BUMPT]
        bne tk_time
        mvn r0, #0
        str r0, [r11, #U_BUMPC]
tk_time:
        ldr r0, [r11, #H_STATE] @ The clock runs while playing
        cmp r0, #0
        bne tk_done
        ldr r0, [r11, #U_TTICK]
        subs r0, #1
        str r0, [r11, #U_TTICK]
        bne tk_done
        movs r0, #24            @ One time unit every 24 steps
        str r0, [r11, #U_TTICK]
        movs r0, #1
        str r0, [r11, #U_HUD]
        ldr r0, [r11, #U_TIME]
        subs r0, #1
        str r0, [r11, #U_TIME]
        cmp r0, #100            @ 100 left: a warning, and faster music
        bne tk_notyet
        movs r1, #1
        str r1, [r11, #U_HURRY]
        ldr r0, =SFX_HURRY
        bl sfx_play
        b tk_done
tk_notyet:
        cmp r0, #0
        bgt tk_done
        bl hero_die             @ Out of time
tk_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  camera_update: the camera only moves right, keeping the hero left of
@  the middle, and stops at the end of the level. Also notes the
@  checkpoint.
@ ----------------------------------------------------------------------------
camera_update:
        add r2, r11, #HERO
        ldr r0, [r2, #O_X]
        asr r0, r0, #8          @ Hero x in pixels
        ldr r3, [r11, #U_LREC]  @ Checkpoint passed?
        ldrh r1, [r3, #4]
        lsl r1, r1, #4
        cmp r0, r1
        itt ge
        movge r1, #1
        strge r1, [r11, #U_CKPT]
        subs r0, #176
        ldr r1, [r11, #U_CAMX]
        cmp r0, r1
        it le
        bxle lr
        ldr r1, [r11, #U_LW]    @ No further than width * 16 - 400
        lsl r1, r1, #4
        sub r1, r1, #400
        cmp r0, r1
        it gt
        movgt r0, r1
        str r0, [r11, #U_CAMX]
        bx lr

@ ----------------------------------------------------------------------------
@  hero_kind: -> r0 = address of the hero's KINDS entry (small or big)
@ ----------------------------------------------------------------------------
hero_kind:
        ldr r0, [r11, #H_BIG]
        lsl r0, r0, #2          @ KIND_HERO_S = 0, KIND_HERO_B = 1
        ldr r1, =KINDS
        add r0, r1
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bx lr

@ ----------------------------------------------------------------------------
@  hero_update: one step of the hero, according to H_STATE
@    r4 hero    r5 direction (-1, 0, 1)    r6 vx    r7 on the ground
@ ----------------------------------------------------------------------------
hero_update:
        push {r4-r8, lr}
        add r4, r11, #HERO
        ldr r0, [r11, #H_STATE]
        cmp r0, #1
        beq hu_dying
        cmp r0, #2
        beq hu_pole
        cmp r0, #3
        beq hu_walk
        cmp r0, #4
        beq hu_inside
        ldr r0, [r11, #U_HELD]  @ Direction from the keys held
        movs r5, #0
        tst r0, #1
        it ne
        subne r5, #1
        tst r0, #2
        it ne
        addne r5, #1
        ldr r6, [r4, #O_VX]
        ldr r7, [r11, #H_GND]
        cmp r5, #0
        bne hu_dir
        cmp r7, #0              @ No direction: slow down on the ground,
        beq hu_jump             @ keep going in the air
        cmp r6, #0
        beq hu_jump
        bgt hu_decr
        adds r6, #DECEL         @ Moving left: towards 0
        cmp r6, #0
        it gt
        movgt r6, #0
        b hu_vx
hu_decr:
        subs r6, #DECEL
        it lt
        movlt r6, #0
        b hu_vx
hu_dir:
        cmp r7, #0
        beq hu_air
        movs r0, #0             @ On the ground, facing that way
        cmp r5, #0
        it lt
        movlt r0, #1
        str r0, [r11, #H_FACE]
        mul r0, r6, r5          @ Moving against the key: skid
        cmp r0, #0
        bge hu_accel
        movs r0, #SKID
        mla r6, r5, r0, r6
        b hu_vx
hu_accel:
        cmp r6, #0              @ r0 = speed
        ite ge
        movge r0, r6
        rsblt r0, r6, #0
        movs r1, #ACC_LOW       @ Quick up to walking speed, slower after
        cmp r0, #WALK_MAX
        it ge
        movge r1, #ACC_HIGH
        mla r6, r5, r1, r6
        b hu_clamp
hu_air:
        movs r0, #ACC_LOW       @ In the air: some control
        mla r6, r5, r0, r6
hu_clamp:
        movw r0, #RUN_MAX
        cmp r6, r0
        it gt
        movgt r6, r0
        cmn r6, r0
        it lt
        neglt r6, r0
hu_vx:
        str r6, [r4, #O_VX]
hu_jump:
        ldr r0, [r11, #U_JPRESS] @ A jump key press is remembered for
        cmp r0, #0              @ 6 steps, so a jump pressed just before
        beq hu_jb               @ landing still happens
        movs r0, #6
        str r0, [r11, #H_JBUF]
        movs r0, #0
        str r0, [r11, #U_JPRESS]
hu_jb:
        ldr r0, [r11, #H_JBUF]
        cmp r0, #0
        beq hu_grav
        subs r0, #1
        str r0, [r11, #H_JBUF]
        ldr r1, [r11, #H_COYOTE] @ On the ground, or just left it
        orrs r1, r1, r7
        beq hu_grav
        ldr r0, [r4, #O_VX]     @ Jump: faster when running
        cmp r0, #0
        it lt
        neglt r0, r0
        lsr r0, r0, #3
        movw r1, #JUMP_V
        add r0, r0, r1
        neg r0, r0
        str r0, [r4, #O_VY]
        movs r0, #0
        str r0, [r11, #H_JBUF]
        str r0, [r11, #H_COYOTE]
        str r0, [r11, #H_GND]
        movs r7, #0
        ldr r0, =SFX_JUMP
        bl sfx_play
hu_grav:
        ldr r0, [r4, #O_VY]     @ Gravity, weaker going up with jump held
        movs r1, #G_FALL
        cmp r0, #0
        bge hu_g
        ldr r2, [r11, #U_HELD]
        tst r2, #4
        it ne
        movne r1, #G_HOLD
hu_g:
        add r0, r0, r1
        cmp r0, #FALL_MAX
        it gt
        movgt r0, #FALL_MAX
        str r0, [r4, #O_VY]
        bl hero_kind
        mov r1, r0
        mov r0, r4
        bl phys_move            @ -> r0 flags: 1 wall, 2 floor, 4 ceiling
        mov r8, r0
        tst r8, #1
        itt ne
        movne r0, #0
        strne r0, [r4, #O_VX]
        ldr r0, [r4, #O_X]      @ Not left of the screen
        asr r0, r0, #8
        adds r0, #3
        ldr r1, [r11, #U_CAMX]
        cmp r0, r1
        bge hu_floor
        subs r1, #3
        lsl r1, r1, #8
        str r1, [r4, #O_X]
        ldr r0, [r4, #O_VX]
        cmp r0, #0
        itt lt
        movlt r0, #0
        strlt r0, [r4, #O_VX]
hu_floor:
        tst r8, #2
        beq hu_nofloor
        movs r0, #1
        str r0, [r11, #H_GND]
        movs r0, #6
        str r0, [r11, #H_COYOTE]
        b hu_ceil
hu_nofloor:
        movs r0, #0
        str r0, [r11, #H_GND]
        ldr r0, [r11, #H_COYOTE]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r11, #H_COYOTE]
hu_ceil:
        tst r8, #4              @ Head against a block: hit it
        beq hu_anim
        movs r0, #64
        str r0, [r4, #O_VY]
        ldr r0, [r11, #U_HC]
        ldr r1, [r11, #U_HR]
        bl hit_block
hu_anim:
        ldr r0, [r4, #O_VX]     @ Legs move with the distance walked
        cmp r0, #0
        it lt
        neglt r0, r0
        ldr r1, [r11, #H_ANIM]
        add r1, r1, r0
        cmp r0, #0
        it eq
        moveq r1, #0
        str r1, [r11, #H_ANIM]
        bl hero_tiles           @ Coins and the pole
        ldr r0, [r4, #O_Y]      @ Fell into a pit
        asr r0, r0, #8
        cmp r0, #224
        it gt
        blgt hero_die
        ldr r0, [r11, #H_INV]
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r11, #H_INV]
        pop {r4-r8, pc}

@ Dying: frozen for half a second, then up and down off the screen
hu_dying:
        ldr r0, [r11, #H_TIMER]
        adds r0, #1
        str r0, [r11, #H_TIMER]
        cmp r0, #30
        blt hu_done
        bgt hu_dfall
        ldr r1, [r4, #O_Y]      @ Jump up (unless already in the pit)
        cmp r1, #224 << 8
        bge hu_dfall
        movw r1, #-JUMP_V & 0xFFFF
        sxth r1, r1
        str r1, [r4, #O_VY]
hu_dfall:
        ldr r1, [r4, #O_VY]
        adds r1, #G_OBJ
        str r1, [r4, #O_VY]
        ldr r2, [r4, #O_Y]
        add r2, r2, r1
        str r2, [r4, #O_Y]
        cmp r0, #60
        blt hu_done
        cmp r2, #260 << 8       @ Well below the screen: the end
        blt hu_done
        movs r0, #1
        str r0, [r11, #U_RESULT]
hu_done:
        pop {r4-r8, pc}

@ Sliding down the pole, and the flag with it
hu_pole:
        bl hero_kind
        ldrb r5, [r0, #3]       @ r5 = height
        ldr r0, [r4, #O_Y]
        asr r1, r0, #8
        add r1, r1, r5          @ Feet
        movs r6, #0             @ r6 = 1 when the hero is down
        cmp r1, #176
        bge hu_pdown
        add r0, r0, #512        @ 2 pixels a step
        rsb r2, r5, #176        @ but not past the block at the bottom
        lsl r2, r2, #8
        cmp r0, r2
        it gt
        movgt r0, r2
        str r0, [r4, #O_Y]
        b hu_pflag
hu_pdown:
        movs r6, #1
hu_pflag:
        ldr r0, [r11, #U_FLAGY]
        cmp r0, #160
        bge hu_pwait
        adds r0, #2
        str r0, [r11, #U_FLAGY]
        b hu_done
hu_pwait:
        cmp r6, #0
        beq hu_done
        ldr r0, [r11, #H_TIMER] @ Both down: a short wait, then walk
        adds r0, #1
        str r0, [r11, #H_TIMER]
        cmp r0, #20
        blt hu_done
        movs r0, #3
        str r0, [r11, #H_STATE]
        movs r0, #0
        str r0, [r11, #H_TIMER]
        ldr r0, [r11, #U_LREC]  @ Over to the right side of the pole
        ldrh r0, [r0, #6]
        lsl r0, r0, #4
        adds r0, #6
        lsl r0, r0, #8
        str r0, [r4, #O_X]
        ldr r0, =MUS_CLEAR      @ Fanfare
        bl music_play
        b hu_done

@ Walking to the fort's gate
hu_walk:
        movs r0, #0
        str r0, [r11, #H_FACE]
        mov r0, #256
        str r0, [r4, #O_VX]
        ldr r0, [r4, #O_VY]
        adds r0, #G_FALL
        cmp r0, #FALL_MAX
        it gt
        movgt r0, #FALL_MAX
        str r0, [r4, #O_VY]
        bl hero_kind
        mov r1, r0
        mov r0, r4
        bl phys_move
        tst r0, #2
        ite ne
        movne r1, #1
        moveq r1, #0
        str r1, [r11, #H_GND]
        ldr r0, [r4, #O_X]
        ldr r1, [r11, #H_ANIM]
        add r1, r1, #256
        str r1, [r11, #H_ANIM]
        asr r0, r0, #8
        ldr r1, [r11, #U_LREC]
        ldrh r1, [r1, #8]
        lsl r1, r1, #4
        cmp r0, r1
        blt hu_done
        movs r0, #4             @ Inside
        str r0, [r11, #H_STATE]
        movs r0, #0
        str r0, [r11, #H_TIMER]
        b hu_done

@ Inside the fort: time left becomes points, then the level is over
hu_inside:
        ldr r0, [r11, #U_TIME]
        cmp r0, #0
        beq hu_iwait
        movs r1, #3             @ 3 units a step, 50 points each
        cmp r0, r1
        it lt
        movlt r1, r0
        subs r0, r0, r1
        str r0, [r11, #U_TIME]
        movs r0, #50
        mul r0, r0, r1
        bl add_score
        b hu_done
hu_iwait:
        ldr r0, [r11, #H_TIMER]
        adds r0, #1
        str r0, [r11, #H_TIMER]
        cmp r0, #90
        blt hu_done
        movs r0, #2
        str r0, [r11, #U_RESULT]
        b hu_done
        .ltorg

@ ----------------------------------------------------------------------------
@  hero_box: -> r0 left, r1 right, r2 top, r3 bottom (pixels, inclusive)
@ ----------------------------------------------------------------------------
hero_box:
        push {r4, lr}
        bl hero_kind
        mov r12, r0
        add r4, r11, #HERO
        ldr r0, [r4, #O_X]
        asr r0, r0, #8
        ldrb r1, [r12, #1]
        add r1, r1, r0
        ldrb r2, [r12]
        add r0, r0, r2
        ldr r3, [r4, #O_Y]
        asr r3, r3, #8
        ldrb r2, [r12, #2]
        add r2, r2, r3
        ldrb r12, [r12, #3]
        add r3, r3, r12
        subs r3, #1
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  hero_tiles: take the coins the hero touches, catch the pole
@    r4 left column    r5 right column    r6 row    r7 last row
@ ----------------------------------------------------------------------------
hero_tiles:
        push {r4-r8, lr}
        bl hero_box
        asr r4, r0, #4
        asr r5, r1, #4
        asr r6, r2, #4
        asr r7, r3, #4
ht_row:
        cmp r6, r7
        bgt ht_done
        mov r8, r4
ht_col:
        cmp r8, r5
        bgt ht_nrow
        mov r0, r8
        mov r1, r6
        bl tile_at
        cmp r0, #11
        bne ht_pole
        mov r0, r8              @ A coin
        mov r1, r6
        bl chg_set
        bl add_coin
        b ht_next
ht_pole:
        cmp r0, #12
        it ne
        cmpne r0, #13
        bne ht_next
        bl start_pole
        b ht_done
ht_next:
        add r8, r8, #1
        b ht_col
ht_nrow:
        adds r6, #1
        b ht_row
ht_done:
        pop {r4-r8, pc}

@ start_pole: the hero catches the flagpole. Points for the height.
start_pole:
        push {r4, lr}
        bl music_stop
        ldr r0, =SFX_FLAG
        bl sfx_play
        add r4, r11, #HERO
        movs r0, #2
        str r0, [r11, #H_STATE]
        movs r0, #0
        str r0, [r11, #H_TIMER]
        str r0, [r4, #O_VX]
        str r0, [r4, #O_VY]
        str r0, [r11, #H_FACE]
        ldr r0, [r11, #U_LREC]  @ Against the pole, on its left
        ldrh r0, [r0, #6]
        lsl r0, r0, #4
        subs r0, #9
        lsl r0, r0, #8
        str r0, [r4, #O_X]
        bl hero_box             @ Height above the bottom block
        rsb r0, r3, #175
        movw r1, #5000
        cmp r0, #128
        bge sp_score
        movw r1, #2000
        cmp r0, #96
        bge sp_score
        mov r1, #800
        cmp r0, #64
        bge sp_score
        mov r1, #400
        cmp r0, #32
        bge sp_score
        movs r1, #100
sp_score:
        mov r0, r1
        bl add_score
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  hero_die: lose a life (the animation is in hu_dying)
@  hero_hurt: an enemy touched the hero: big becomes small, small dies
@ ----------------------------------------------------------------------------
hero_die:
        ldr r0, [r11, #H_STATE]
        cmp r0, #0
        it ne
        bxne lr
        movs r0, #1
        str r0, [r11, #H_STATE]
        movs r0, #0
        str r0, [r11, #H_TIMER]
        add r1, r11, #HERO
        str r0, [r1, #O_VX]
        str r0, [r1, #O_VY]
        ldr r2, [r11, #H_BIG]   @ Shown small: move the top down
        cmp r2, #0
        beq hd_sound
        str r0, [r11, #H_BIG]
        ldr r0, [r1, #O_Y]
        add r0, r0, #16 << 8
        str r0, [r1, #O_Y]
hd_sound:
        movs r0, #0             @ The music stops for the sad tune
        str r0, [r11, #U_MPTR]
        ldr r0, =SFX_DEATH
        b sfx_play

hero_hurt:
        ldr r0, [r11, #H_INV]
        cmp r0, #0
        it ne
        bxne lr
        ldr r0, [r11, #H_BIG]
        cmp r0, #0
        beq hero_die
        movs r0, #0
        str r0, [r11, #H_BIG]
        add r1, r11, #HERO
        ldr r0, [r1, #O_Y]
        add r0, r0, #16 << 8
        str r0, [r1, #O_Y]
        movs r0, #120           @ Two seconds of blinking
        str r0, [r11, #H_INV]
        ldr r0, =SFX_SHRINK
        b sfx_play

@ hero_grow: the battery makes the hero big (top goes up 16 pixels)
hero_grow:
        ldr r0, [r11, #H_BIG]
        cmp r0, #0
        bne hg_sound
        movs r0, #1
        str r0, [r11, #H_BIG]
        add r1, r11, #HERO
        ldr r0, [r1, #O_Y]
        sub r0, r0, #16 << 8
        str r0, [r1, #O_Y]
hg_sound:
        ldr r0, =SFX_GROW
        b sfx_play

@ ----------------------------------------------------------------------------
@  Score, coins
@ ----------------------------------------------------------------------------
add_score:                      @ r0 = points
        ldr r1, [r11, #U_SCORE]
        add r1, r1, r0
        ldr r2, =999999
        cmp r1, r2
        it gt
        movgt r1, r2
        str r1, [r11, #U_SCORE]
        movs r0, #1
        str r0, [r11, #U_HUD]
        bx lr

add_coin:                       @ One coin, 200 points, a life per 100
        push {r4, lr}
        ldr r4, =SFX_COIN
        ldr r0, [r11, #U_COINS]
        adds r0, #1
        cmp r0, #100
        blt ac_store
        ldr r4, =SFX_ONEUP
        movs r0, #0
        ldr r1, [r11, #U_LIVES]
        cmp r1, #99
        it lt
        addlt r1, #1
        str r1, [r11, #U_LIVES]
ac_store:
        str r0, [r11, #U_COINS]
        mov r0, r4
        bl sfx_play
        movs r0, #200
        bl add_score
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  hit_block: r0 = column, r1 = row: the hero's head hit this block
@    r4 column    r5 row    r6 tile
@ ----------------------------------------------------------------------------
hit_block:
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        bl tile_at
        mov r6, r0
        cmp r6, #2
        beq hb_brick
        cmp r6, #3
        it ne
        cmpne r6, #14
        beq hb_coin
        cmp r6, #4
        beq hb_batt
        ldr r0, =SFX_BUMP       @ Anything else: just a thud
        bl sfx_play
        pop {r4-r6, pc}
hb_brick:
        ldr r0, [r11, #H_BIG]
        cmp r0, #0
        beq hb_small            @ Small: the brick only moves
        mov r0, r4              @ Big: it breaks
        mov r1, r5
        bl chg_set
        mov r0, r4
        mov r1, r5
        bl kill_on_block
        mov r0, r4
        mov r1, r5
        bl spawn_debris
        ldr r0, =SFX_BREAK
        bl sfx_play
        movs r0, #50
        bl add_score
        pop {r4-r6, pc}
hb_small:
        ldr r0, =SFX_BUMP
        bl sfx_play
        b hb_bump
hb_coin:
        mov r0, r4
        mov r1, r5
        bl chg_set              @ Used up
        bl obj_new              @ A coin jumps out
        cmp r0, #0
        beq hb_cadd
        movs r1, #T_COIN
        str r1, [r0, #O_TYPE]
        lsl r1, r4, #12
        str r1, [r0, #O_X]
        sub r1, r5, #1
        lsl r1, r1, #12
        str r1, [r0, #O_Y]
        movw r1, #-1200 & 0xFFFF
        sxth r1, r1
        str r1, [r0, #O_VY]
hb_cadd:
        bl add_coin
        b hb_bump
hb_batt:
        ldr r0, =SFX_SPROUT
        bl sfx_play
        mov r0, r4
        mov r1, r5
        bl chg_set
        bl obj_new              @ A battery rises out of it
        cmp r0, #0
        beq hb_bump
        movs r1, #T_BATT
        str r1, [r0, #O_TYPE]
        lsl r1, r4, #12
        str r1, [r0, #O_X]
        lsl r1, r5, #12
        str r1, [r0, #O_Y]
        lsl r1, r5, #4          @ Hidden below the block's top
        str r1, [r0, #O_AUX]
        movs r1, #32
        str r1, [r0, #O_TIMER]
hb_bump:
        str r4, [r11, #U_BUMPC]
        str r5, [r11, #U_BUMPR]
        movs r0, #10
        str r0, [r11, #U_BUMPT]
        mov r0, r4
        mov r1, r5
        bl kill_on_block
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  The map
@ ----------------------------------------------------------------------------
@  Tile (c, r) is nibble r * W + c of the map, low nibble first. A set
@  bit in CHG means the tile was hit or taken: a brick is gone, a coin is
@  taken, a + block or a brick with a coin is used.
@  Outside the level: solid to the left and right, empty above and below.

@ tile_at: r0 = column, r1 = row -> r0 = tile. Uses r0-r3, r12.
tile_at:
        cmp r1, #14
        bhs ta_empty            @ (unsigned: negative rows too)
        ldr r2, [r11, #U_LW]
        cmp r0, r2
        bhs ta_wall             @ (and negative columns)
        mla r2, r1, r2, r0      @ r2 = index
        ldr r3, [r11, #U_MAP]
        lsr r12, r2, #1
        ldrb r0, [r3, r12]
        tst r2, #1
        it ne
        lsrne r0, r0, #4
        and r0, r0, #15
        add r3, r11, #CHG       @ Hit or taken?
        lsr r12, r2, #3
        ldrb r3, [r3, r12]
        and r12, r2, #7
        lsr r3, r3, r12
        tst r3, #1
        it eq
        bxeq lr
        cmp r0, #2              @ Brick: gone. Coin: taken.
        it ne
        cmpne r0, #11
        beq ta_empty
        movs r0, #5             @ + block, brick with a coin: used
        bx lr
ta_empty:
        movs r0, #0
        bx lr
ta_wall:
        movs r0, #6
        bx lr

@ solid_at: r0 = column, r1 = row -> r0 = 1 if the tile is solid
solid_at:
        push {r4, lr}
        bl tile_at
        ldr r1, =SOLIDT
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldrb r0, [r1, r0]
        pop {r4, pc}

@ chg_set: r0 = column, r1 = row: mark the tile as hit or taken
chg_set:
        ldr r2, [r11, #U_LW]
        mla r2, r1, r2, r0
        add r3, r11, #CHG
        lsr r12, r2, #3
        ldrb r0, [r3, r12]
        and r1, r2, #7
        movs r2, #1
        lsl r2, r2, r1
        orr r0, r0, r2
        strb r0, [r3, r12]
        movs r0, #1             @ Redraw at the next frame
        str r0, [r11, #U_MAPCHG]
        bx lr

@ ----------------------------------------------------------------------------
@  snapshot: remember where everything is at the start of a step, so
@  that frames drawn between two steps can show it part of the way
@  (see render_frame)
@ ----------------------------------------------------------------------------
snapshot:
        add r0, r11, #OBJS
        add r1, r11, #PREV
        movs r2, #NOBJ
sn_loop:
        ldr r3, [r0, #O_X]
        str r3, [r1]
        ldr r3, [r0, #O_Y]
        str r3, [r1, #4]
        adds r0, #OSIZE
        adds r1, #8
        subs r2, #1
        bne sn_loop
        add r0, r11, #HERO      @ (r1 = PHERO now)
        ldr r3, [r0, #O_X]
        str r3, [r1]
        ldr r3, [r0, #O_Y]
        str r3, [r1, #4]
        ldr r0, [r11, #U_CAMX]
        str r0, [r11, #U_PCAMX]
        bx lr

@ ----------------------------------------------------------------------------
@  phys_move: r0 = body (hero or object), r1 = its KINDS entry (box left,
@  right, top offsets and height) -> r0 = flags: 1 hit a wall, 2 standing
@  on something, 4 head hit a block (column, row in U_HC, U_HR)
@  Moves by the speed, one axis after the other, and stops at solid
@  tiles. The speed is not changed for walls (the caller decides: stop
@  or turn around), it is set to 0 for floors and ceilings.
@  Standing still on a floor counts as landing on it every step: the
@  floor test looks at the pixel row just below the feet.
@    r4 body    r5 left    r6 right    r7 top    r8 height    r10 flags
@ ----------------------------------------------------------------------------
phys_move:
        push {r4-r8, r10, r11, lr}
        mov r4, r0
        ldrb r5, [r1]
        ldrb r6, [r1, #1]
        ldrb r7, [r1, #2]
        ldrb r8, [r1, #3]
        movs r10, #0
        ldr r0, [r4, #O_X]      @ Across
        ldr r1, [r4, #O_VX]
        add r0, r0, r1
        str r0, [r4, #O_X]
        cmp r1, #0
        beq pm_vert
        blt pm_left
        asr r0, r0, #8          @ Moving right: the column of the right edge
        add r0, r0, r6
        asr r0, r0, #4
        push {r0, r1}
        bl col_hits
        pop {r1, r2}
        cmp r0, #0
        beq pm_vert
        lsl r1, r1, #4          @ Against it: right edge = column * 16 - 1
        subs r1, #1
        sub r1, r1, r6
        lsl r1, r1, #8
        str r1, [r4, #O_X]
        orr r10, r10, #1
        b pm_vert
pm_left:
        asr r0, r0, #8          @ Moving left: the column of the left edge
        add r0, r0, r5
        asr r0, r0, #4
        push {r0, r1}
        bl col_hits
        pop {r1, r2}
        cmp r0, #0
        beq pm_vert
        adds r1, #1             @ Left edge = (column + 1) * 16
        lsl r1, r1, #4
        sub r1, r1, r5
        lsl r1, r1, #8
        str r1, [r4, #O_X]
        orr r10, r10, #1
pm_vert:
        ldr r0, [r4, #O_Y]      @ Down or up
        ldr r1, [r4, #O_VY]
        add r0, r0, r1
        str r0, [r4, #O_Y]
        cmp r1, #0
        blt pm_up
        asr r0, r0, #8          @ The row just below the feet
        add r0, r0, r8
        asr r0, r0, #4
        push {r0, r1}
        bl row_hits
        pop {r1, r2}
        cmp r0, #0
        beq pm_done
        lsl r1, r1, #4          @ Standing on it: feet on its top
        sub r1, r1, r8
        lsl r1, r1, #8
        str r1, [r4, #O_Y]
        movs r0, #0
        str r0, [r4, #O_VY]
        orr r10, r10, #2
        b pm_done
pm_up:
        asr r0, r0, #8          @ The row of the head
        add r0, r0, r7
        asr r0, r0, #4
        push {r0, r1}
        bl row_hits
        pop {r1, r2}
        cmp r0, #0
        beq pm_done
        str r1, [r11, #U_HR]
        adds r0, r1, #1         @ Head just below it
        lsl r0, r0, #4
        sub r0, r0, r7
        lsl r0, r0, #8
        str r0, [r4, #O_Y]
        movs r0, #0
        str r0, [r4, #O_VY]
        orr r10, r10, #4
        ldr r0, [r4, #O_X]      @ Which block: the one above the middle if
        asr r0, r0, #8          @ it is solid, else the other one
        add r1, r5, r6
        add r0, r0, r1, lsr #1
        asr r0, r0, #4
        str r0, [r11, #U_HC]
        ldr r1, [r11, #U_HR]
        bl solid_at
        cmp r0, #0
        bne pm_done
        ldr r0, [r4, #O_X]
        asr r0, r0, #8
        add r0, r0, r5
        asr r0, r0, #4
        ldr r1, [r11, #U_HC]    @ The middle is not solid: if the middle
        cmp r0, r1              @ is in the left column, the block is the
        it eq                   @ right one, and the other way round
        addeq r0, #1
        str r0, [r11, #U_HC]
pm_done:
        mov r0, r10
        pop {r4-r8, r10, r11, pc}

@ col_hits: r0 = column -> r0 = 1 if a solid tile is in that column on
@ the rows of the body r4 (box top r7 to bottom, height r8)
col_hits:
        push {r5, r6, r10, lr}
        mov r5, r0
        ldr r1, [r4, #O_Y]
        asr r1, r1, #8
        add r6, r1, r7
        asr r6, r6, #4          @ r6 = top row
        add r10, r1, r8
        sub r10, r10, #1
        asr r10, r10, #4        @ r10 = bottom row
ch_loop:
        cmp r6, r10
        bgt ch_no
        mov r0, r5
        mov r1, r6
        bl solid_at
        cmp r0, #0
        bne ch_yes
        adds r6, #1
        b ch_loop
ch_no:
        movs r0, #0
ch_yes:
        pop {r5, r6, r10, pc}

@ row_hits: r0 = row -> r0 = 1 if a solid tile is in that row under the
@ left or right edge of the body r4 (box r5 to r6)
row_hits:
        push {r7, r8, r10, lr}
        mov r10, r0
        ldr r1, [r4, #O_X]
        asr r1, r1, #8
        add r7, r1, r5
        asr r7, r7, #4
        add r8, r1, r6
        asr r8, r8, #4
        mov r0, r7
        mov r1, r10
        bl solid_at
        cmp r0, #0
        bne rh_done
        mov r0, r8
        mov r1, r10
        bl solid_at
rh_done:
        pop {r7, r8, r10, pc}
        .ltorg
