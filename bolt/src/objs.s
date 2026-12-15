@ ============================================================================
@  Objects: enemies, items, coins, debris
@ ============================================================================
@  NOBJ slots of OSIZE bytes at OBJS, fields O_ (see head.s). Type 0 is a
@  free slot. Enemies appear when the camera comes near the column given
@  in the level's object list, and disappear when they fall off the
@  bottom or are left far behind.

@ obj_new: -> r0 = a free object, cleared, or 0 if all are in use
obj_new:
        add r0, r11, #OBJS
        movs r1, #NOBJ
on_loop:
        ldr r2, [r0, #O_TYPE]
        cmp r2, #0
        beq on_found
        adds r0, #OSIZE
        subs r1, #1
        bne on_loop
        movs r0, #0
        bx lr
on_found:
        sub r1, r0, r11         @ No previous position: drawn where it is
        subs r1, #OBJS
        lsr r1, r1, #5
        add r2, r11, #PREV
        add r2, r2, r1, lsl #3
        mov r1, #0x80000000
        str r1, [r2]
        movs r1, #0
        movs r2, #OSIZE
on_clr:
        subs r2, #4
        str r1, [r0, r2]
        bne on_clr
        bx lr

@ obj_kind: r0 = object -> r0 = address of its KINDS entry
obj_kind:
        ldr r1, [r0, #O_TYPE]
        movs r0, #KIND_CRAWL
        cmp r1, #T_SNAIL
        it eq
        moveq r0, #KIND_SNAIL
        cmp r1, #T_SHELL
        it eq
        moveq r0, #KIND_SHELL
        cmp r1, #T_BATT
        it eq
        moveq r0, #KIND_ITEM
        ldr r1, =KINDS
        add r0, r1, r0, lsl #2
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bx lr

@ obj_box: r0 = object -> r0 left, r1 right, r2 top, r3 bottom (pixels)
obj_box:
        push {r4, lr}
        mov r4, r0
        bl obj_kind
        mov r12, r0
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

@ alive: r0 = object -> r0 = 1 if it is an enemy that can be hit
alive:
        ldr r1, [r0, #O_TYPE]
        cmp r1, #T_SNAIL
        beq al_yes
        cmp r1, #T_SHELL
        beq al_yes
        cmp r1, #T_CRAWL
        bne al_no
        ldr r1, [r0, #O_STATE]  @ A squashed crawler is not
        cmp r1, #0
        bne al_no
al_yes:
        movs r0, #1
        bx lr
al_no:
        movs r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  spawn_check: bring in the level's objects the camera is reaching
@    r4 list pointer    r5 limit (pixels)
@ ----------------------------------------------------------------------------
spawn_check:
        push {r4-r6, lr}
        ldr r4, [r11, #U_SPAWN]
        ldr r5, [r11, #U_CAMX]
        add r5, r5, #416
sc_loop:
        ldrb r6, [r4]
        cmp r6, #255
        beq sc_done
        lsl r0, r6, #4
        cmp r0, r5
        bgt sc_done
        bl obj_new
        cmp r0, #0
        beq sc_next             @ No room: it never comes
        ldrb r1, [r4, #2]       @ Kind = type (1 crawler, 2 snail)
        str r1, [r0, #O_TYPE]
        lsl r2, r6, #12
        str r2, [r0, #O_X]
        ldrb r2, [r4, #1]       @ Standing on the floor of its row
        adds r2, #1
        lsl r2, r2, #4
        subs r2, #16
        cmp r1, #T_SNAIL        @ (a snail is 24 pixels tall)
        it eq
        subeq r2, #8
        lsl r2, r2, #8
        str r2, [r0, #O_Y]
        mvn r1, #127            @ Walking left at half a pixel a step
        str r1, [r0, #O_VX]
sc_next:
        adds r4, #4
        b sc_loop
sc_done:
        str r4, [r11, #U_SPAWN]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  objs_update: one step for every object
@    r4 object    r5 objects left
@ ----------------------------------------------------------------------------
objs_update:
        push {r4-r6, lr}
        add r4, r11, #OBJS
        movs r5, #NOBJ
ou_loop:
        ldr r0, [r4, #O_TYPE]
        cmp r0, #T_CRAWL
        beq ou_walker
        cmp r0, #T_SNAIL
        beq ou_walker
        cmp r0, #T_SHELL
        beq ou_shell
        cmp r0, #T_BATT
        beq ou_batt
        cmp r0, #T_COIN
        beq ou_coin
        cmp r0, #T_DEBRIS
        it ne
        cmpne r0, #T_DEAD
        beq ou_fall
ou_next:
        adds r4, #OSIZE
        subs r5, #1
        bne ou_loop
        bl walkers_meet
        pop {r4-r6, pc}

ou_walker:
        cmp r0, #T_CRAWL        @ Squashed crawler: stays a moment
        bne ou_wmove
        ldr r1, [r4, #O_STATE]
        cmp r1, #0
        beq ou_wmove
        ldr r1, [r4, #O_TIMER]
        subs r1, #1
        str r1, [r4, #O_TIMER]
        bne ou_next
        b ou_free
ou_wmove:
        bl obj_fall_move        @ Gravity, walls turn it around
        bl obj_gone
        cmp r0, #0
        bne ou_free
        mov r0, r4
        bl hero_contact
        b ou_next

ou_shell:
        bl obj_fall_move
        bl obj_gone
        cmp r0, #0
        bne ou_free
        ldr r0, [r4, #O_STATE]
        cmp r0, #0
        bne ou_slide
        ldr r0, [r4, #O_TIMER]  @ A still shell: the snail comes out
        subs r0, #1             @ after a while
        str r0, [r4, #O_TIMER]
        bne ou_scontact
        movs r0, #T_SNAIL
        str r0, [r4, #O_TYPE]
        ldr r0, [r4, #O_Y]
        sub r0, r0, #8 << 8
        str r0, [r4, #O_Y]
        mvn r0, #127
        str r0, [r4, #O_VX]
        b ou_next
ou_slide:
        ldr r0, [r4, #O_AUX]    @ Just kicked: harmless for a moment
        cmp r0, #0
        itt gt
        subgt r0, #1
        strgt r0, [r4, #O_AUX]
        mov r0, r4
        bl shell_hits
ou_scontact:
        mov r0, r4
        bl hero_contact
        b ou_next

ou_batt:
        ldr r0, [r4, #O_STATE]
        cmp r0, #0
        bne ou_bmove
        ldr r0, [r4, #O_Y]      @ Rising out of its block
        subs r0, #128
        str r0, [r4, #O_Y]
        ldr r0, [r4, #O_TIMER]
        subs r0, #1
        str r0, [r4, #O_TIMER]
        bne ou_btake
        movs r0, #1             @ Out: moves right
        str r0, [r4, #O_STATE]
        movs r0, #0
        str r0, [r4, #O_AUX]
        mov r0, #256
        str r0, [r4, #O_VX]
        b ou_btake
ou_bmove:
        bl obj_fall_move
        bl obj_gone
        cmp r0, #0
        bne ou_free
ou_btake:
        ldr r0, [r11, #H_STATE] @ Touching the hero?
        cmp r0, #0
        bne ou_next
        mov r0, r4
        bl touches_hero
        cmp r0, #0
        beq ou_next
        bl hero_grow
        mov r0, #1000
        bl add_score
        b ou_free

ou_coin:
        ldr r0, [r4, #O_VY]     @ Up and back down into the block
        adds r0, #G_OBJ
        str r0, [r4, #O_VY]
        ldr r1, [r4, #O_Y]
        add r1, r1, r0
        str r1, [r4, #O_Y]
        cmp r0, #500
        bge ou_free
        b ou_next

ou_fall:
        ldr r0, [r4, #O_VY]     @ Debris, knocked out enemies: fall away
        adds r0, #G_OBJ
        str r0, [r4, #O_VY]
        ldr r1, [r4, #O_Y]
        add r1, r1, r0
        str r1, [r4, #O_Y]
        ldr r0, [r4, #O_X]
        ldr r2, [r4, #O_VX]
        add r0, r0, r2
        str r0, [r4, #O_X]
        cmp r1, #250 << 8
        blt ou_next
ou_free:
        movs r0, #0
        str r0, [r4, #O_TYPE]
        b ou_next
        .ltorg

@ obj_fall_move: object r4 falls and moves (phys_move); a wall turns it
@ around
obj_fall_move:
        push {r4, lr}
        ldr r0, [r4, #O_VY]
        adds r0, #G_FALL
        cmp r0, #FALL_MAX
        it gt
        movgt r0, #FALL_MAX
        str r0, [r4, #O_VY]
        mov r0, r4
        bl obj_kind
        mov r1, r0
        mov r0, r4
        bl phys_move
        tst r0, #1
        beq ofm_done
        ldr r0, [r4, #O_VX]
        neg r0, r0
        str r0, [r4, #O_VX]
ofm_done:
        pop {r4, pc}

@ obj_gone: -> r0 = 1 if object r4 fell off the bottom or is far off
@ the screen
obj_gone:
        ldr r0, [r4, #O_Y]
        cmp r0, #240 << 8
        bge og_yes
        ldr r0, [r4, #O_X]
        asr r0, r0, #8
        ldr r1, [r11, #U_CAMX]
        subs r0, r0, r1
        cmn r0, #64
        blt og_yes
        cmp r0, #500
        bgt og_yes
        movs r0, #0
        bx lr
og_yes:
        movs r0, #1
        bx lr

@ touches_hero: r0 = object -> r0 = 1 if its box and the hero's overlap
touches_hero:
        push {r4-r8, lr}
        bl obj_box
        mov r5, r0
        mov r6, r1
        mov r7, r2
        mov r8, r3
        bl hero_box
        cmp r0, r6              @ hero left > object right: no
        bgt th_no
        cmp r5, r1              @ object left > hero right: no
        bgt th_no
        cmp r2, r8
        bgt th_no
        cmp r7, r3
        bgt th_no
        movs r0, #1
        pop {r4-r8, pc}
th_no:
        movs r0, #0
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  hero_contact: r0 = enemy: what happens when it touches the hero
@  A still shell is kicked away. Coming down on an enemy stomps it.
@  Anything else hurts the hero.
@    r4 enemy    r5 its top    r6 hero bottom
@ ----------------------------------------------------------------------------
hero_contact:
        push {r4-r6, lr}
        mov r4, r0
        ldr r0, [r11, #H_STATE]
        cmp r0, #0
        bne hc_done
        mov r0, r4
        bl alive
        cmp r0, #0
        beq hc_done
        mov r0, r4
        bl touches_hero
        cmp r0, #0
        beq hc_done
        mov r0, r4
        bl obj_box
        mov r5, r2              @ r5 = enemy top
        add r6, r0, r1          @ (r6 = enemy middle x * 2 for the kick)
        bl hero_box
        add r0, r0, r1          @ r0 = hero middle * 2
        ldr r1, [r4, #O_TYPE]
        cmp r1, #T_SHELL
        bne hc_stomp
        ldr r2, [r4, #O_STATE]
        cmp r2, #0
        bne hc_stomp
        mov r1, #768            @ Kick the shell away from the hero
        cmp r0, r6
        it gt
        neggt r1, r1
        str r1, [r4, #O_VX]
        movs r1, #1
        str r1, [r4, #O_STATE]
        movs r1, #12
        str r1, [r4, #O_AUX]
        mov r0, #400
        bl add_score
        ldr r0, =SFX_KICK
        bl sfx_play
        add r1, r11, #HERO      @ Landed on it: a small bounce
        ldr r0, [r1, #O_VY]
        cmp r0, #0
        ble hc_done
        ldr r0, =-STOMP_V
        str r0, [r1, #O_VY]
        b hc_done
hc_stomp:
        add r1, r11, #HERO      @ Coming down, feet near its top?
        ldr r0, [r1, #O_VY]
        cmp r0, #0
        ble hc_hurt
        sub r3, r3, r5          @ (r3 = hero bottom from hero_box)
        cmp r3, #10
        bge hc_hurt
        ldr r0, [r4, #O_TYPE]
        cmp r0, #T_CRAWL
        bne hc_snail
        movs r0, #1             @ Crawler: squashed
        str r0, [r4, #O_STATE]
        movs r0, #30
        str r0, [r4, #O_TIMER]
        movs r0, #0
        str r0, [r4, #O_VX]
        b hc_bounce
hc_snail:
        cmp r0, #T_SNAIL
        bne hc_shell
        movs r0, #T_SHELL       @ Snail: into its shell
        str r0, [r4, #O_TYPE]
        ldr r0, [r4, #O_Y]
        add r0, r0, #8 << 8
        str r0, [r4, #O_Y]
hc_shell:
        movs r0, #0             @ (a sliding shell stops)
        str r0, [r4, #O_STATE]
        str r0, [r4, #O_VX]
        mov r0, #400
        str r0, [r4, #O_TIMER]
hc_bounce:
        ldr r0, =SFX_STOMP
        bl sfx_play
        movs r0, #100
        bl add_score
        add r1, r11, #HERO      @ Bounce, higher with jump held
        ldr r0, =-STOMP_V
        ldr r2, [r11, #U_HELD]
        tst r2, #4
        itt ne
        movwne r0, #-JUMP_V & 0xFFFF
        sxthne r0, r0
        str r0, [r1, #O_VY]
        movs r0, #0
        str r0, [r11, #H_GND]
        b hc_done
hc_hurt:
        ldr r0, [r4, #O_TYPE]   @ A shell just kicked does no harm
        cmp r0, #T_SHELL
        bne hc_ouch
        ldr r0, [r4, #O_AUX]
        cmp r0, #0
        bgt hc_done
hc_ouch:
        bl hero_hurt
hc_done:
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  shell_hits: r0 = sliding shell: knock out every enemy it touches
@    r4 shell    r5-r8 its box    r10 other object    lr count
@ ----------------------------------------------------------------------------
shell_hits:
        push {r4-r8, r10, r11, lr}
        mov r4, r0
        bl obj_box
        mov r5, r0
        mov r6, r1
        mov r7, r2
        mov r8, r3
        add r10, r11, #OBJS
        movs r0, #NOBJ
        push {r0, r1}
sh_loop:
        cmp r10, r4
        beq sh_next
        mov r0, r10
        bl alive
        cmp r0, #0
        beq sh_next
        mov r0, r10
        bl obj_box
        cmp r0, r6
        bgt sh_next
        cmp r5, r1
        bgt sh_next
        cmp r2, r8
        bgt sh_next
        cmp r7, r3
        bgt sh_next
        mov r0, r10
        bl knock_out
        ldr r0, =SFX_STOMP
        bl sfx_play
        movs r0, #200
        bl add_score
sh_next:
        add r10, r10, #OSIZE
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne sh_loop
        pop {r0, r1}
        pop {r4-r8, r10, r11, pc}

@ knock_out: r0 = enemy: it flips over and falls off the screen
knock_out:
        ldr r1, [r0, #O_TYPE]
        movs r2, #SPR_CRAWL
        cmp r1, #T_SNAIL
        it eq
        moveq r2, #SPR_SNAIL1
        cmp r1, #T_SHELL
        it eq
        moveq r2, #SPR_SHELL
        str r2, [r0, #O_AUX]
        movs r1, #T_DEAD
        str r1, [r0, #O_TYPE]
        ldr r1, =-STOMP_V
        str r1, [r0, #O_VY]
        movs r1, #96
        str r1, [r0, #O_VX]
        bx lr

@ kill_on_block: r0 = column, r1 = row of a block hit from below: the
@ enemies standing on it are knocked out
@    r4 object    r5 objects left    r6 block x    r7 block top
kill_on_block:
        push {r4-r8, lr}
        lsl r6, r0, #4
        lsl r7, r1, #4
        add r4, r11, #OBJS
        movs r5, #NOBJ
kb_loop:
        mov r0, r4
        bl alive
        cmp r0, #0
        beq kb_next
        mov r0, r4
        bl obj_box
        adds r3, #1             @ Feet on the block's top (give or take)
        subs r3, r3, r7
        adds r3, #3
        cmp r3, #6
        bhi kb_next
        add r2, r6, #15         @ and across it
        cmp r0, r2
        bgt kb_next
        cmp r1, r6
        blt kb_next
        mov r0, r4
        bl knock_out
        movs r0, #100
        bl add_score
kb_next:
        adds r4, #OSIZE
        subs r5, #1
        bne kb_loop
        pop {r4-r8, pc}

@ spawn_debris: r0 = column, r1 = row: four pieces fly out of a brick
@    r4 piece number    r5 x    r6 y
spawn_debris:
        push {r4-r6, lr}
        lsl r5, r0, #12
        lsl r6, r1, #12
        movs r4, #0
sd_loop:
        bl obj_new
        cmp r0, #0
        beq sd_done
        movs r1, #T_DEBRIS
        str r1, [r0, #O_TYPE]
        and r1, r4, #1          @ Left or right half
        lsl r2, r1, #11         @ (8 pixels)
        add r2, r2, r5
        str r2, [r0, #O_X]
        mov r2, #256            @ and flying that way
        cmp r1, #0
        it eq
        negeq r2, r2
        str r2, [r0, #O_VX]
        lsr r1, r4, #1          @ Top or bottom half
        lsl r2, r1, #11
        add r2, r2, r6
        str r2, [r0, #O_Y]
        movw r2, #-1280 & 0xFFFF
        cmp r1, #0
        it ne
        movwne r2, #-768 & 0xFFFF
        sxth r2, r2
        str r2, [r0, #O_VY]
        adds r4, #1
        cmp r4, #4
        blt sd_loop
sd_done:
        pop {r4-r6, pc}

@ walkers_meet: two walking enemies that bump into each other turn back
@    r4 first    r5 count    r6 second    r7 count    r8 first's box
walkers_meet:
        push {r4-r8, r10, r11, lr}
        sub sp, sp, #8
        add r4, r11, #OBJS
        movs r5, #NOBJ
wm_outer:
        ldr r0, [r4, #O_TYPE]
        cmp r0, #T_CRAWL
        it ne
        cmpne r0, #T_SNAIL
        bne wm_onext
        mov r0, r4
        bl alive
        cmp r0, #0
        beq wm_onext
        mov r0, r4
        bl obj_box
        mov r8, r0              @ left
        mov r10, r1             @ right
        str r2, [sp]            @ top, bottom
        str r3, [sp, #4]
        add r6, r4, #OSIZE      @ The objects after it
        subs r7, r5, #1
wm_inner:
        cmp r7, #0
        beq wm_onext
        ldr r0, [r6, #O_TYPE]
        cmp r0, #T_CRAWL
        it ne
        cmpne r0, #T_SNAIL
        bne wm_inext
        mov r0, r6
        bl alive
        cmp r0, #0
        beq wm_inext
        mov r0, r6
        bl obj_box
        cmp r0, r10
        bgt wm_inext
        cmp r8, r1
        bgt wm_inext
        ldr r12, [sp, #4]
        cmp r2, r12
        bgt wm_inext
        ldr r12, [sp]
        cmp r12, r3
        bgt wm_inext
        ldr r0, [r4, #O_VX]     @ The left one goes left, the right one
        cmp r0, #0              @ goes right
        it lt
        neglt r0, r0
        ldr r1, [r6, #O_VX]
        cmp r1, #0
        it lt
        neglt r1, r1
        ldr r2, [r4, #O_X]
        ldr r3, [r6, #O_X]
        cmp r2, r3
        ite lt
        neglt r0, r0
        negge r1, r1
        str r0, [r4, #O_VX]
        str r1, [r6, #O_VX]
wm_inext:
        adds r6, #OSIZE
        subs r7, #1
        b wm_inner
wm_onext:
        adds r4, #OSIZE
        subs r5, #1
        bne wm_outer
        add sp, sp, #8
        pop {r4-r8, r10, r11, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  The sprite list for the frame: the bumped block, the flag, the
@  objects, then the hero on top
@ ----------------------------------------------------------------------------
@  An entry (DLSIZE bytes): screen x, world y, height, ink rows address,
@  mask rows address, flags (bit 0 mirror, bit 1 upside down, bits 16-31
@  hide the rows at this world y and below, 0 for none).

@ dl_add: r0 = world x, r1 = world y (pixels), r2 = sprite number, or
@ 256 + tile number for a tile, r3 = flags
dl_add:
        push {r4, r5, r6, lr}
        ldr r12, [r11, #U_DCAM]
        sub r0, r0, r12         @ Screen x: on screen at all?
        cmn r0, #15
        blt da_done
        cmp r0, #400
        bge da_done
        ldr r12, [r11, #U_NDL]
        cmp r12, #NDL
        bge da_done
        adds r4, r12, #1
        str r4, [r11, #U_NDL]
        movs r4, #DLSIZE
        add r5, r11, #DLIST
        mla r12, r12, r4, r5    @ r12 = entry
        str r0, [r12]
        str r1, [r12, #4]
        str r3, [r12, #20]
        ldr r5, [r11, #U_BASE]
        cmp r2, #256
        bge da_tile
        ldr r4, =SPRTAB         @ Sprite: label and height from SPRTAB
        add r4, r5
        add r4, r4, r2, lsl #3
        ldr r0, [r4]
        add r0, r5
        str r0, [r12, #12]
        ldr r1, [r4, #4]
        str r1, [r12, #8]
        add r0, r0, r1, lsl #1  @ The mask follows the ink
        str r0, [r12, #16]
        b da_done
da_tile:
        sub r2, r2, #256        @ Tile: its picture, and a full mask
        ldr r0, =TILEGFX
        add r0, r5
        add r0, r0, r2, lsl #5
        str r0, [r12, #12]
        movs r0, #16
        str r0, [r12, #8]
        ldr r0, =FULLMASK
        add r0, r5
        str r0, [r12, #16]
da_done:
        pop {r4, r5, r6, pc}

@ build_dlist: make the sprite list for this frame
@    r4 object    r5 objects left    r6 sprite    r7 flags
build_dlist:
        push {r4-r8, lr}
        movs r0, #0
        str r0, [r11, #U_NDL]
        ldr r4, [r11, #U_BUMPT] @ The bumped block: up and back down
        cmp r4, #0
        beq bd_flag
        ldr r0, [r11, #U_BUMPC]
        ldr r1, [r11, #U_BUMPR]
        bl tile_at
        add r2, r0, #256
        rsb r3, r4, #10         @ Height: min(10 - t, t), up to 5 pixels
        cmp r3, r4
        it gt
        movgt r3, r4
        ldr r0, [r11, #U_BUMPC]
        lsl r0, r0, #4
        ldr r1, [r11, #U_BUMPR]
        lsl r1, r1, #4
        sub r1, r1, r3
        movs r3, #0
        bl dl_add
bd_flag:
        ldr r0, [r11, #U_LREC]  @ The flag, just left of the pole
        ldrh r0, [r0, #6]
        lsl r0, r0, #4
        subs r0, #9
        ldr r1, [r11, #U_FLAGY]
        movs r2, #SPR_FLAG
        movs r3, #0
        bl dl_add
        add r4, r11, #OBJS
        movs r5, #NOBJ
        ldr r8, [r11, #U_TICKS]
bd_loop:
        ldr r0, [r4, #O_TYPE]
        cmp r0, #0
        beq bd_next
        movs r7, #0
        cmp r0, #T_CRAWL
        bne bd_2
        movs r6, #SPR_CRAWL     @ Crawler: legs move by mirroring it
        ubfx r7, r8, #3, #1
        ldr r1, [r4, #O_STATE]
        cmp r1, #0
        itt ne
        movne r6, #SPR_CRAWL_FLAT
        movne r7, #0
        b bd_add
bd_2:
        cmp r0, #T_SNAIL
        bne bd_3
        ubfx r6, r8, #3, #1     @ Snail: two pictures, faces where it goes
        adds r6, #SPR_SNAIL1
        ldr r1, [r4, #O_VX]
        cmp r1, #0
        it gt
        movgt r7, #1
        b bd_add
bd_3:
        cmp r0, #T_SHELL
        bne bd_4
        movs r6, #SPR_SHELL
        b bd_add
bd_4:
        cmp r0, #T_BATT
        bne bd_5
        movs r6, #SPR_BATTERY   @ Rising: hidden below the block's top
        ldr r7, [r4, #O_AUX]
        lsl r7, r7, #16
        b bd_add
bd_5:
        cmp r0, #T_COIN
        bne bd_6
        ubfx r6, r8, #2, #1     @ Coin: spins
        adds r6, #SPR_COIN1
        b bd_add
bd_6:
        cmp r0, #T_DEBRIS
        bne bd_7
        movs r6, #SPR_DEBRIS
        ubfx r7, r8, #2, #1
        b bd_add
bd_7:
        ldr r6, [r4, #O_AUX]    @ Knocked out: upside down
        movs r7, #2
bd_add:
        rsb r0, r5, #NOBJ       @ Position between the two steps
        add r1, r11, #PREV
        add r1, r1, r0, lsl #3
        mov r0, r4
        bl lerp_pos
        mov r2, r6
        mov r3, r7
        bl dl_add
bd_next:
        adds r4, #OSIZE
        subs r5, #1
        bne bd_loop
@ The hero
        ldr r0, [r11, #H_STATE]
        cmp r0, #4
        beq bd_done             @ Inside the fort
        ldr r1, [r11, #H_INV]   @ Blinking after a hit
        cmp r1, #0
        beq bd_hero
        tst r8, #4
        bne bd_done
bd_hero:
        add r4, r11, #HERO
        ldr r5, [r11, #H_BIG]
        cmp r0, #1
        bne bd_alive
        movs r6, #SPR_HERO_S_DEAD
        b bd_hadd
bd_alive:
        movs r6, #SPR_HERO_S_STAND @ Standing,
        cmp r0, #2
        beq bd_size             @ (holding the pole)
        ldr r1, [r11, #H_GND]
        cmp r1, #0
        bne bd_ground
        movs r6, #SPR_HERO_S_JUMP @ in the air,
        b bd_size
bd_ground:
        ldr r1, [r4, #O_VX]
        cmp r1, #0
        beq bd_size
        ldr r1, [r11, #H_ANIM]  @ or walking
        ubfx r1, r1, #11, #1
        add r6, r1, #SPR_HERO_S_WALK1
bd_size:
        cmp r5, #0              @ Big: the same pictures, big
        it ne
        addne r6, #SPR_HERO_B_STAND - SPR_HERO_S_STAND
        cmp r6, #SPR_HERO_B_STAND + 4 @ (there is no big dying picture)
        it eq
        subeq r6, #1
bd_hadd:
        mov r0, r4
        add r1, r11, #PHERO
        bl lerp_pos
        mov r2, r6
        ldr r3, [r11, #H_FACE]
        bl dl_add
bd_done:
        pop {r4-r8, pc}
        .ltorg

@ lerp_pos: r0 = object, r1 = its PREV entry -> r0 = x, r1 = y in
@ pixels, U_ALPHA / 256 of the way from the previous step to now
lerp_pos:
        push {r4, r5, r6, lr}
        ldr r12, [r11, #U_ALPHA]
        ldr r2, [r0, #O_X]
        ldr r3, [r0, #O_Y]
        ldr r4, [r1]
        ldr r5, [r1, #4]
        cmp r4, #0x80000000     @ New this step: where it is
        beq lp_done
        sub r2, r2, r4
        mul r2, r2, r12
        add r2, r4, r2, asr #8
        sub r3, r3, r5
        mul r3, r3, r12
        add r3, r5, r3, asr #8
lp_done:
        asr r0, r2, #8
        asr r1, r3, #8
        pop {r4, r5, r6, pc}
