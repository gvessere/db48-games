@ ============================================================================
@  The main loop, keys, presets, the drawing cursor
@ ============================================================================
app_main:
        push {r4, lr}
        ldr r0, [r11, #U_SCR]
        add r0, r0, #FBSIZE
        str r0, [r11, #U_GRID]
        bl rnd_seed
        ldr r0, [r11, #U_LOADED]
        cmp r0, #0
        bne am_ready
        movs r4, #NFAM - 1      @ Every family's first preset, LIFE last
am_first:
        str r4, [r11, #S_FAM]
        movs r0, #0
        bl set_preset
        subs r4, #1
        bpl am_first
        movs r0, #1
        str r0, [r11, #S_PANEL]
am_ready:
        ldr r0, =SAVEMAGIC
        str r0, [r11, #S_MAGIC]
        movs r0, #1
        str r0, [r11, #U_SAVE]
        bl set_family
        bl again
am_loop:
        bl get_key
        cmp r0, #0
        beq am_time
        cmp r0, #K_EXIT
        beq am_exit
        bl do_key
        b am_loop
am_exit:                        @ (leaves the drawing first)
        ldr r0, [r11, #U_DRAW]
        cmp r0, #0
        beq am_done
        movs r0, #0
        str r0, [r11, #U_DRAW]
        b am_loop
am_time:
        ldr r0, [r11, #U_PAUSE]
        ldr r1, [r11, #U_DRAW]
        orrs r0, r0, r1
        bne am_still
        bl now_ms               @ Time for a generation?
        ldr r1, [r11, #U_NEXT]
        subs r2, r1, r0
        cmp r2, #0
        ble am_step
        cmp r2, #20
        it gt
        movgt r2, #20
        mov r0, r2
        bl wait_ms
        b am_loop
am_step:
        ldr r1, [r11, #S_SPEED] @ The next one, from now
        ldr r2, =SPEEDS
        ldr r3, [r11, #U_BASE]
        add r2, r3
        ldrh r1, [r2, r1, lsl #1]
        add r0, r0, r1
        str r0, [r11, #U_NEXT]
        bl step
        bl draw_frame
        b am_loop
am_still:
        bl draw_frame
        bl wait_key
        cmp r0, #K_EXIT
        beq am_exit
        bl do_key
        b am_loop
am_done:
        pop {r4, pc}
        .ltorg
SPEEDS:         .hword 1000, 500, 200, 100, 50, 0
        .align 2

@ ----------------------------------------------------------------------------
@  do_key: r0 = a key
@ ----------------------------------------------------------------------------
do_key:
        push {r4, r5, lr}
        mov r4, r0
        ldr r1, [r11, #U_DRAW]
        cmp r1, #0
        beq dk_panel
        bl draw_key
        cmp r0, #0
        bne dk_done
dk_panel:
        ldr r1, [r11, #S_PANEL]
        cmp r1, #0
        beq dk_keys
        mov r0, r4
        bl key_digit            @ BORN, SURVIVE: a digit switches a bit
        cmp r0, #8
        bhi dk_pkey
        mov r5, r0
        ldr r0, [r11, #U_PSEL]
        bl panel_entry
        ldrsh r1, [r0, #P_DEC]
        cmp r1, #8
        bne dk_pkey
        ldr r1, [r0, #P_OFF]
        ldr r2, [r11, r1]
        movs r3, #1
        lsl r3, r3, r5
        eor r2, r2, r3
        str r2, [r11, r1]
        b dk_done
dk_pkey:
        mov r0, r4
        bl panel_key
        cmp r0, #0
        bne dk_done
dk_keys:
        cmp r4, #K_F1
        bne dk_f2
        ldr r0, [r11, #S_PANEL]
        adds r0, #1
        cmp r0, #3
        it ge
        movge r0, #0
        str r0, [r11, #S_PANEL]
        b dk_done
dk_f2:
        cmp r4, #K_F2
        bne dk_f3
        ldr r1, [r11, #S_FAM]
        add r1, r11, r1, lsl #2
        ldr r0, [r1, #S_PRE]
        adds r0, #1
        bl set_preset
        bl again
        b dk_done
dk_f3:
        cmp r4, #K_F3
        bne dk_f4
        ldr r0, [r11, #S_FAM]
        adds r0, #1
        cmp r0, #NFAM
        it ge
        movge r0, #0
        str r0, [r11, #S_FAM]
        bl set_family
        bl again
        b dk_done
dk_f4:
        cmp r4, #K_F4
        bne dk_f5
        ldr r0, [r11, #U_DRAW]
        eor r0, r0, #1
        str r0, [r11, #U_DRAW]
        b dk_done
dk_f5:
        cmp r4, #K_F5
        bne dk_f6
        ldr r0, [r11, #U_DRAW]  @ (RUN also ends the drawing)
        cmp r0, #0
        beq dk_pause
        movs r0, #0
        str r0, [r11, #U_DRAW]
        str r0, [r11, #U_PAUSE]
        b dk_done
dk_pause:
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
        bne dk_bsp
        bl again
        b dk_done
dk_bsp:
        cmp r4, #K_BSP
        bne dk_dot
        bl clear_grid
        bl tables
        b dk_done
dk_dot:
        cmp r4, #K_DOT
        bne dk_done
        movs r0, #1
        str r0, [r11, #U_PAUSE]
        bl step
dk_done:
        pop {r4, r5, pc}
        .ltorg

@ key_digit: r0 = key -> r0 = its digit, 99 if it is not one (uses r1-r3)
key_digit:
        ldr r1, =DIGITS
        ldr r2, [r11, #U_BASE]
        add r1, r2
        movs r2, #0
kd_loop:
        ldrb r3, [r1, r2]
        cmp r3, r0
        beq kd_found
        adds r2, #1
        cmp r2, #10
        blt kd_loop
        movs r2, #99
kd_found:
        mov r0, r2
        bx lr
DIGITS:         .byte K_0, K_1, K_2, K_3, K_4, K_5, K_6, K_7, K_8, K_9
        .align 2

@ fam_entry: -> r0 = address of this family's FAMTAB entry, r1 = U_BASE
fam_entry:
        ldr r0, [r11, #S_FAM]
        movs r1, #24
        mul r0, r0, r1
        ldr r1, =FAMTAB
        add r0, r1
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bx lr
        .ltorg

@ set_family: the panel for the family S_FAM, and its name shown
set_family:
        push {r4, lr}
        bl fam_entry
        ldr r1, [r0]
        str r1, [r11, #U_PTAB]
        ldr r1, [r0, #4]
        str r1, [r11, #U_PNUM]
        movs r1, #0
        str r1, [r11, #U_PSEL]
        ldr r0, [r11, #S_FAM]
        ldr r1, =FAMNAMES
        bl show_name
        movs r0, #FW * 2        @ The cursor, in the middle
        str r0, [r11, #U_CX]
        movs r0, #GRIDH / 2
        str r0, [r11, #U_CY]
        pop {r4, pc}

@ show_name: r0 = number, r1 = label of a list of texts: it is shown for
@ a second or two
show_name:
        ldr r2, [r11, #U_BASE]
        add r1, r2
sn_next:
        cmp r0, #0
        beq sn_found
sn_char:
        ldrb r2, [r1], #1
        cmp r2, #0
        bne sn_char
        subs r0, #1
        b sn_next
sn_found:
        str r1, [r11, #U_MSG]
        movs r0, #40
        str r0, [r11, #U_NMSG]
        bx lr
        .ltorg

@ set_preset: r0 = number (goes round) in this family: its parameters
@    r4 number    r5 family    r6 values
set_preset:
        push {r4-r6, lr}
        mov r4, r0
        bl fam_entry
        mov r5, r0
        ldr r0, [r5, #12]
        cmp r4, r0
        it ge
        movge r4, #0
        ldr r0, [r11, #S_FAM]
        add r0, r11, r0, lsl #2
        str r4, [r0, #S_PRE]
        ldr r6, [r5, #8]
        add r6, r1
        ldr r2, [r5, #4]        @ Values a preset: parameters - 1 (speed),
        adds r3, r2, #1         @ start, speed
        mul r3, r3, r4
        add r6, r6, r3, lsl #1
        ldr r0, [r5, #20]       @ (the first one's place)
        add r0, r11
        subs r2, #1
sp_loop:
        ldrsh r3, [r6], #2
        str r3, [r0], #4
        subs r2, #1
        bne sp_loop
        ldrsh r3, [r6, #2]
        str r3, [r11, #S_SPEED]
        mov r0, r4
        ldr r1, [r5, #16]
        bl show_name
        pop {r4-r6, pc}

@ preset_start: -> r0 = how this family's preset starts
preset_start:
        push {r4, lr}
        ldr r0, [r11, #S_FAM]
        add r0, r11, r0, lsl #2
        ldr r4, [r0, #S_PRE]
        bl fam_entry
        ldr r2, [r0, #8]
        add r2, r1
        ldr r3, [r0, #4]
        adds r1, r3, #1
        mla r1, r1, r4, r3
        subs r1, #1
        ldrsh r0, [r2, r1, lsl #1]
        pop {r4, pc}

@ again: a new start for this family
again:
        push {r4, lr}
        bl clear_grid
        bl tables
        movs r0, #0
        str r0, [r11, #U_GEN]
        ldr r0, [r11, #S_FAM]
        cmp r0, #1
        blt ag_life
        beq ag_cyclic
        cmp r0, #3
        blt ag_line
        beq ag_lenia
        bl react_start
        pop {r4, pc}
ag_life:
        bl life_start
        pop {r4, pc}
ag_cyclic:
        bl cyc_start
        pop {r4, pc}
ag_line:
        bl line_start
        pop {r4, pc}
ag_lenia:
        bl lenia_start
        pop {r4, pc}

clear_grid:
        push {r4, lr}
        ldr r0, [r11, #U_GRID]
        ldr r1, =GRIDMEM
        movs r2, #0
        str r2, [r11, #U_KR]    @ (LENIA's tables are there too)
        str r2, [r11, #U_STAMP]
cg_loop:
        subs r1, #4
        str r2, [r0, r1]
        bne cg_loop
        ldr r0, [r11, #S_FAM]   @ (REACTION: "empty" is all A, no B)
        cmp r0, #4
        it eq
        bleq react_clear
        pop {r4, pc}
        .ltorg

@ step: one generation
step:
        push {r4, lr}
        ldr r0, [r11, #U_GEN]
        adds r0, #1
        str r0, [r11, #U_GEN]
        ldr r0, [r11, #S_FAM]
        cmp r0, #1
        blt st_life
        beq st_cyclic
        cmp r0, #3
        blt st_line
        beq st_lenia
        bl react_step
        pop {r4, pc}
st_life:
        bl life_step
        pop {r4, pc}
st_cyclic:
        bl cyc_step
        pop {r4, pc}
st_line:
        movs r4, #2             @ (at MAX, two lines a frame)
        ldr r0, [r11, #S_SPEED]
        cmp r0, #5
        it ne
        movne r4, #1
st_lines:
        bl line_step
        subs r4, #1
        bne st_lines
        pop {r4, pc}
st_lenia:
        bl tables
        bl lenia_step
        pop {r4, pc}

@ tables: what is worked out from the parameters, when they changed
tables:
        ldr r0, [r11, #S_FAM]
        cmp r0, #3
        beq lenia_tables
        bx lr

@ ----------------------------------------------------------------------------
@  draw_frame: the grid, the cursor, the menu, the rule
@ ----------------------------------------------------------------------------
draw_frame:
        push {r4, lr}
        ldr r0, [r11, #S_FAM]
        cmp r0, #1
        blt df_life
        beq df_cyclic
        cmp r0, #3
        blt df_life
        bl field_draw
        b df_over
df_cyclic:
        bl cyc_draw
        b df_over
df_life:
        bl life_draw
df_over:
        ldr r0, [r11, #U_DRAW]
        cmp r0, #0
        it ne
        blne draw_cursor
        ldr r2, =MENU
        ldr r0, [r11, #U_PAUSE]
        ldr r1, [r11, #U_DRAW]
        orrs r0, r0, r1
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
        ldr r0, [r11, #U_NMSG]
        cmp r0, #0
        beq df_show
        subs r0, #1
        str r0, [r11, #U_NMSG]
        ldr r0, [r11, #U_MSG]   @ Its name
        bl name_box
df_show:
        bl present
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Drawing: 8 2 4 6 move the cursor, 5 draws or erases
@ ----------------------------------------------------------------------------
@ draw_key: r0 = key -> r0 = 1 if it was one of these
draw_key:
        push {r4, r5, lr}
        ldr r1, [r11, #U_CX]
        ldr r2, [r11, #U_CY]
        ldr r3, [r11, #S_FAM]   @ One cell: 1, 2 or 4 pixels
        movs r4, #1
        cmp r3, #1
        it eq
        moveq r4, #2
        cmp r3, #3
        it ge
        movge r4, #4
        cmp r0, #K_5
        beq ky_dot
        cmp r0, #K_4
        beq ky_left
        cmp r0, #K_6
        beq ky_right
        cmp r0, #K_8
        beq ky_up
        cmp r0, #K_2
        beq ky_down
        movs r0, #0
        pop {r4, r5, pc}
ky_left:
        sub r1, r1, r4
        b ky_set
ky_right:
        add r1, r1, r4
        b ky_set
ky_up:
        sub r2, r2, r4
        b ky_set
ky_down:
        add r2, r2, r4
ky_set:
        cmp r1, #0
        it lt
        addlt r1, r1, #400
        cmp r1, #400
        it ge
        subge r1, r1, #400
        cmp r2, #0
        it lt
        addlt r2, r2, #GRIDH
        cmp r2, #GRIDH
        it ge
        subge r2, r2, #GRIDH
        str r1, [r11, #U_CX]
        str r2, [r11, #U_CY]
        b ky_yes
ky_dot:
        mov r0, r1
        mov r1, r2
        cmp r3, #1
        beq ky_cyc
        cmp r3, #3
        beq ky_lenia
        bgt ky_react
        bl life_toggle
        b ky_yes
ky_cyc:
        bl cyc_toggle
        b ky_yes
ky_lenia:
        lsr r0, r0, #2
        lsr r1, r1, #2
        bl lenia_glider
        b ky_yes
ky_react:
        lsr r0, r0, #2
        lsr r1, r1, #2
        bl react_drop
ky_yes:
        movs r0, #1
        pop {r4, r5, pc}

@ draw_cursor: the cursor, and in LIFE a magnified view of the cells
@ around it (24 x 16 cells of 6 pixels), on the side away from it
@    r4 cell x    r5 cell y    r6 left of the box    r7, r8 cell on the screen
draw_cursor:
        push {r4-r8, lr}
        ldr r0, [r11, #S_FAM]
        cmp r0, #0
        beq dcu_zoom
        ldr r4, [r11, #U_CX]    @ A small cross
        ldr r5, [r11, #U_CY]
        subs r0, r4, #6
        subs r1, r5, #1
        movs r2, #15
        movs r3, #5
        bl box
        subs r0, r4, #1
        subs r1, r5, #6
        movs r2, #5
        movs r3, #15
        bl box
        pop {r4-r8, pc}
dcu_zoom:
        ldr r0, [r11, #U_CX]
        cmp r0, #200
        ite lt
        movlt r6, #246
        movge r6, #6
        subs r0, r6, #3
        movs r1, #116
        movs r2, #150
        movs r3, #102
        bl box
        movs r8, #0
dcu_y:
        movs r7, #0
dcu_x:
        ldr r0, [r11, #U_CX]    @ The cell, going round the grid
        add r0, r0, r7
        subs r0, #12
        bpl dcu_x1
        add r0, r0, #416
dcu_x1:
        ldr r1, [r11, #U_CY]
        add r1, r1, r8
        subs r1, #8
        it mi
        addmi r1, r1, #GRIDH
        cmp r1, #GRIDH
        it ge
        subge r1, r1, #GRIDH
        bl life_get
        mov r12, r0
        movs r0, #6
        mla r0, r7, r0, r6
        movs r1, #6
        mul r1, r8, r1
        adds r1, #119
        movs r2, #5
        movs r3, #5
        cmp r12, #0
        beq dcu_dot
        mvn r12, #0
        bl rect
        b dcu_next
dcu_dot:
        adds r0, #2
        adds r1, #2
        movs r2, #1
        movs r3, #1
        mvn r12, #0
        bl rect
dcu_next:
        adds r7, #1
        cmp r7, #24
        blt dcu_x
        adds r8, #1
        cmp r8, #16
        blt dcu_y
        movw r0, #12 * 6 - 2    @ The cell under the cursor: a frame
        add r0, r0, r6
        movs r1, #119 + 8 * 6 - 2
        movs r2, #9
        movs r3, #1
        mvn r12, #0
        bl rect
        movw r0, #12 * 6 - 2
        add r0, r0, r6
        movs r1, #119 + 8 * 6 + 6
        movs r2, #9
        movs r3, #1
        mvn r12, #0
        bl rect
        movw r0, #12 * 6 - 2
        add r0, r0, r6
        movs r1, #119 + 8 * 6 - 2
        movs r2, #1
        movs r3, #9
        mvn r12, #0
        bl rect
        movw r0, #12 * 6 + 6
        add r0, r0, r6
        movs r1, #119 + 8 * 6 - 2
        movs r2, #1
        movs r3, #9
        mvn r12, #0
        bl rect
        pop {r4-r8, pc}
        .ltorg

@ help_screen: the keys, until one is pressed
help_screen:
        push {r4, lr}
        ldr r2, =HELPTXT
        movs r3, #NHELP
        bl help_page
        pop {r4, pc}
        .ltorg
