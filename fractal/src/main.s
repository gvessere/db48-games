@ ============================================================================
@  The main loop, keys, moving and zooming, the picture's passes
@ ============================================================================
app_main:
        push {r4, lr}
        ldr r0, [r11, #U_SCR]
        add r0, r0, #FBSIZE
        str r0, [r11, #U_IMG]
        ldr r0, =PARTAB
        str r0, [r11, #U_PTAB]
        movs r0, #NPAR
        str r0, [r11, #U_PNUM]
        ldr r0, [r11, #U_LOADED]
        cmp r0, #0
        bne am_ready
        movs r0, #4
        str r0, [r11, #S_DETAIL]
        movs r0, #1
        str r0, [r11, #S_INFO]
        movs r0, #0
        bl go_place
am_ready:
        ldr r0, =SAVEMAGIC
        str r0, [r11, #S_MAGIC]
        movs r0, #1
        str r0, [r11, #U_SAVE]
        bl redraw_all
am_loop:
        ldr r0, [r11, #U_STEP]
        cmp r0, #0
        bne am_work
        bl show                 @ The picture is finished: wait for a key
        bl wait_key
        b am_key
am_work:
        bl key_waiting          @ Between two lines of the picture: a key?
        cmp r0, #0
        bne am_get
        bl held_repeat
        cmp r0, #0
        bne am_get
        bl work_line
        bl now_ms               @ Shown every 0.1 s
        ldr r1, [r11, #U_SHOWN]
        subs r1, r0, r1
        cmp r1, #100
        blt am_loop
        bl show
        b am_loop
am_get:
        bl get_key
am_key:
        cmp r0, #0
        beq am_loop
        cmp r0, #K_EXIT
        beq am_done
        bl do_key
        b am_loop
am_done:
        pop {r4, pc}
        .ltorg

@ held_repeat: -> r0 = 1 if a key that repeats is held and due again
held_repeat:
        push {r4, lr}
        ldr r0, [r11, #U_KLAST]
        bl repeats
        cmp r0, #0
        beq hr_no
        bl now_ms
        ldr r1, [r11, #U_KNEXT]
        cmp r0, r1
        blt hr_no
        bl held_keys
        ldr r0, [r11, #U_KLAST]
        ldr r1, [r11, #U_K1]
        cmp r0, r1
        ite eq
        moveq r0, #1
        movne r0, #0
        pop {r4, pc}
hr_no:
        movs r0, #0
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  do_key: r0 = a key
@ ----------------------------------------------------------------------------
do_key:
        push {r4, lr}
        mov r4, r0
        ldr r1, [r11, #S_PANEL]
        cmp r1, #0
        beq dk_keys
        bl panel_key
        cmp r0, #0
        beq dk_keys
        cmp r0, #2              @ A parameter changed: another picture
        beq dk_again
        bl show
        b dk_done
dk_keys:
        cmp r4, #K_4
        beq dk_left
        cmp r4, #K_6
        beq dk_right
        cmp r4, #K_8
        beq dk_up
        cmp r4, #K_2
        beq dk_down
        cmp r4, #K_ADD
        it ne
        cmpne r4, #K_MUL
        beq dk_in
        cmp r4, #K_SUB
        it ne
        cmpne r4, #K_DIV
        beq dk_out
        cmp r4, #K_F1
        beq dk_f1
        cmp r4, #K_F2
        beq dk_f2
        cmp r4, #K_F3
        beq dk_f3
        cmp r4, #K_F4
        beq dk_f4
        cmp r4, #K_F5
        beq dk_f5
        cmp r4, #K_F6
        beq dk_f6
        cmp r4, #K_ENTER
        beq dk_home
        cmp r4, #K_DOT
        it ne
        cmpne r4, #K_0
        beq dk_info
        b dk_done
dk_left:
        mvn r0, #31
        bl move_x
        b dk_done
dk_right:
        movs r0, #32
        bl move_x
        b dk_done
dk_up:
        mvn r0, #31
        bl move_y
        b dk_done
dk_down:
        movs r0, #32
        bl move_y
        b dk_done
dk_in:
        ldr r0, [r11, #S_Z]
        cmp r0, #MAXZ
        bge dk_done
        adds r0, #1
        b dk_zoom
dk_out:
        ldr r0, [r11, #S_Z]
        cmp r0, #0
        beq dk_done
        subs r0, #1
dk_zoom:
        str r0, [r11, #S_Z]
        b dk_again
dk_f1:
        ldr r0, [r11, #S_PANEL]
        adds r0, #1
        cmp r0, #3
        it ge
        movge r0, #0
        str r0, [r11, #S_PANEL]
        bl show
        b dk_done
dk_f2:
        ldr r0, [r11, #S_PLACE]
        adds r0, #1
        cmp r0, #NPLACE
        it ge
        movge r0, #0
        bl go_place
        b dk_again
dk_f3:
        ldr r0, [r11, #S_KIND]
        adds r0, #1
        cmp r0, #NKIND
        it ge
        movge r0, #0
        str r0, [r11, #S_KIND]
        b dk_home
dk_f4:
        bl toggle_julia
        b dk_again
dk_f5:
        ldr r0, [r11, #S_SHADE]
        adds r0, #1
        cmp r0, #3
        it ge
        movge r0, #0
        str r0, [r11, #S_SHADE]
        b dk_again
dk_f6:
        bl help_screen
        bl show
        b dk_done
dk_info:
        ldr r0, [r11, #S_INFO]
        adds r0, #1
        cmp r0, #3
        it ge
        movge r0, #0
        str r0, [r11, #S_INFO]
        bl show
        b dk_done
dk_home:                        @ The whole fractal: its first view
        movs r0, #0
        str r0, [r11, #S_Z]
        str r0, [r11, #S_X]
        str r0, [r11, #S_Y]
        str r0, [r11, #S_X + 4]
        str r0, [r11, #S_Y + 4]
        ldr r1, [r11, #S_JULIA]
        cmp r1, #0
        bne dk_again
        ldr r1, =HOMES
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldr r0, [r11, #S_KIND]
        add r1, r1, r0, lsl #3
        ldr r0, [r1]
        str r0, [r11, #S_X + 4]
        ldr r0, [r1, #4]
        str r0, [r11, #S_Y + 4]
dk_again:
        bl redraw_all
dk_done:
        pop {r4, pc}
        .ltorg
        .align 2
@ First views: x, y (high words) of the centres
HOMES:  .word 0xF599999A, 0, 0xF8CCCCCD, 0xF8000000, 0xFE666667, 0, 0xF6666667, 0

@ toggle_julia: the Julia set of the point at the centre; or back
toggle_julia:
        push {r4, lr}
        ldr r0, [r11, #S_JULIA]
        eor r0, r0, #1
        str r0, [r11, #S_JULIA]
        cmp r0, #0
        beq tj_back
        ldrd r0, r1, [r11, #S_X]
        strd r0, r1, [r11, #S_CX]
        strd r0, r1, [r11, #S_MX]
        ldrd r0, r1, [r11, #S_Y]
        strd r0, r1, [r11, #S_CY]
        strd r0, r1, [r11, #S_MY]
        ldr r0, [r11, #S_Z]
        str r0, [r11, #S_MZ]
        movs r0, #0
        movs r1, #0
        strd r0, r1, [r11, #S_X]
        strd r0, r1, [r11, #S_Y]
        str r0, [r11, #S_Z]
        pop {r4, pc}
tj_back:
        ldrd r0, r1, [r11, #S_MX]
        strd r0, r1, [r11, #S_X]
        ldrd r0, r1, [r11, #S_MY]
        strd r0, r1, [r11, #S_Y]
        ldr r0, [r11, #S_MZ]
        str r0, [r11, #S_Z]
        pop {r4, pc}

@ go_place: r0 = number: that place (see PLACES in data.s)
go_place:
        push {r4, r5, r6, lr}
        str r0, [r11, #S_PLACE]
        mov r5, r0
        ldr r4, =PLACES
        ldr r1, [r11, #U_BASE]
        add r4, r1
        movs r2, #PLSIZE
        mla r4, r0, r2, r4
        ldrh r0, [r4]
        str r0, [r11, #S_KIND]
        ldrh r0, [r4, #2]
        str r0, [r11, #S_JULIA]
        ldrh r0, [r4, #4]
        str r0, [r11, #S_SHADE]
        ldrh r0, [r4, #6]
        str r0, [r11, #S_CONT]
        ldrh r0, [r4, #8]
        str r0, [r11, #S_Z]
        ldrd r0, r1, [r4, #16]
        strd r0, r1, [r11, #S_X]
        ldrd r0, r1, [r4, #24]
        strd r0, r1, [r11, #S_Y]
        ldrd r0, r1, [r4, #32]
        strd r0, r1, [r11, #S_CX]
        strd r0, r1, [r11, #S_MX]
        ldrd r0, r1, [r4, #40]
        strd r0, r1, [r11, #S_CY]
        strd r0, r1, [r11, #S_MY]
        movs r0, #6
        str r0, [r11, #S_MZ]
        ldr r0, =PLNAMES        @ Its name, shown for a while
        ldr r1, [r11, #U_BASE]
        add r0, r1
gp_name:
        cmp r5, #0
        beq gp_show
gp_char:
        ldrb r1, [r0], #1
        cmp r1, #0
        bne gp_char
        subs r5, #1
        b gp_name
gp_show:
        str r0, [r11, #U_MSG]
        movs r0, #1
        str r0, [r11, #U_NMSG]
        pop {r4, r5, r6, pc}
        .ltorg

@ ============================================================================
@  Moving: the picture slides by 32 pixels, only the new strip is worked out
@  (all of it if it was not finished)
@ ============================================================================
@ pixel_size: U_DX = one pixel: 2^53 / 2^(Z / 2), x 3/4 when Z is odd
pixel_size:
        ldr r0, [r11, #S_Z]
        movs r2, #0
        movs r3, #1
        lsl r3, r3, #21         @ (r3:r2 = 2^53)
        tst r0, #1
        it ne
        movne r3, #0x180000
        lsr r0, r0, #1
        cmp r0, #21
        bgt ps_low
        rsb r1, r0, #32
        lsr r2, r2, r0
        lsl r1, r3, r1
        orr r2, r2, r1
        lsr r3, r3, r0
        b ps_store
ps_low:                         @ (more than 21 places)
        cmp r0, #32
        bge ps_lower
        rsb r1, r0, #32
        lsl r2, r3, r1
        lsr r3, r3, r0
        b ps_store
ps_lower:
        subs r0, #32
        lsr r2, r3, r0
        movs r3, #0
ps_store:
        strd r2, r3, [r11, #U_DX]
        bx lr

@ times_dx: r0 = a signed number -> r1:r0 = that many pixels (uses r2, r3)
times_dx:
        push {r4, r5, r6, lr}
        mov r4, r0
        cmp r4, #0
        it lt
        neglt r0, r0
        ldrd r2, r3, [r11, #U_DX]
        umull r5, r1, r2, r0
        mla r1, r3, r0, r1
        mov r0, r5
        cmp r4, #0
        bge td_done
        negs r0, r0
        mvn r1, r1
        it eq
        addeq r1, r1, #1
td_done:
        pop {r4, r5, r6, pc}

@ move_x: r0 = 32 or -32 pixels
@    r4 pixels    r5 line    r6 count    r7 word
move_x:
        push {r4-r7, lr}
        mov r4, r0
        bl times_dx
        ldrd r2, r3, [r11, #S_X]
        adds r2, r2, r0
        adc r3, r3, r1
        strd r2, r3, [r11, #S_X]
        ldr r0, [r11, #U_STEP]
        cmp r0, #0
        bne mv_all
        ldr r5, [r11, #U_IMG]
        movs r6, #IMGH
mx_line:
        cmp r4, #0
        blt mx_left
        movs r7, #48            @ To the right: pixels go to higher bits
mx_r:
        subs r7, #4
        ldr r0, [r5, r7]
        add r1, r5, r7
        str r0, [r1, #4]
        cmp r7, #0
        bne mx_r
        b mx_next
mx_left:
        movs r7, #0
mx_l:
        add r1, r5, r7
        ldr r0, [r1, #4]
        str r0, [r1]
        adds r7, #4
        cmp r7, #48
        blt mx_l
mx_next:
        adds r5, #52
        subs r6, #1
        bne mx_line
        movs r0, #0
        movs r1, #IMGH
        str r0, [r11, #U_Y0]
        str r1, [r11, #U_Y1]
        cmp r4, #0
        ite gt
        movgt r0, #368
        movle r0, #0
        add r1, r0, #32
        str r0, [r11, #U_X0]
        str r1, [r11, #U_X1]
        bl start_passes
        pop {r4-r7, pc}
mv_all:
        bl redraw_all
        pop {r4-r7, pc}

@ move_y: r0 = 32 or -32 pixels
move_y:
        push {r4-r7, lr}
        mov r4, r0
        bl times_dx
        ldrd r2, r3, [r11, #S_Y]
        adds r2, r2, r0
        adc r3, r3, r1
        strd r2, r3, [r11, #S_Y]
        ldr r0, [r11, #U_STEP]
        cmp r0, #0
        bne mv_all
        ldr r5, [r11, #U_IMG]
        ldr r6, =52 * (IMGH - 32) @ Bytes kept
        cmp r4, #0
        blt my_up
        add r7, r5, #52 * 32
my_d:
        ldr r0, [r7], #4
        str r0, [r5], #4
        subs r6, #4
        bne my_d
        movs r0, #IMGH - 32
        b my_part
my_up:
        add r7, r5, #52 * 32
my_u:
        subs r6, #4
        ldr r0, [r5, r6]
        str r0, [r7, r6]
        bne my_u
        movs r0, #0
my_part:
        str r0, [r11, #U_Y0]
        adds r0, #32
        str r0, [r11, #U_Y1]
        movs r0, #0
        str r0, [r11, #U_X0]
        mov r0, #400
        str r0, [r11, #U_X1]
        bl start_passes
        pop {r4-r7, pc}
        .ltorg

@ ============================================================================
@  The picture
@ ============================================================================
@ redraw_all: start the whole picture again
redraw_all:
        movs r0, #0
        str r0, [r11, #U_X0]
        str r0, [r11, #U_Y0]
        mov r0, #400
        str r0, [r11, #U_X1]
        movs r0, #IMGH
        str r0, [r11, #U_Y1]
@ start_passes: start on the part U_X0..U_Y1
start_passes:
        push {r4, lr}
        bl pixel_size
        ldr r0, [r11, #S_Z]     @ Iterations: (32 + 16 Z/2) DETAIL
        lsr r0, r0, #1
        lsl r0, r0, #4
        adds r0, #32
        ldr r1, [r11, #S_DETAIL]
        mul r0, r0, r1
        str r0, [r11, #U_MAXIT]
        movs r0, #8
        str r0, [r11, #U_STEP]
        ldr r0, [r11, #U_Y0]
        str r0, [r11, #U_ROW]
        bl now_ms               @ (the first pass is shown when it is done)
        str r0, [r11, #U_SHOWN]
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  work_line: one line of the pass under way
@    r4 x    r5 y    r6 step    r7 1 if every second point is done already
@ ----------------------------------------------------------------------------
work_line:
        push {r4-r8, lr}
        ldr r6, [r11, #U_STEP]
        ldr r5, [r11, #U_ROW]
        subs r0, r5, #IMGH / 2  @ y = centre + (row - 108) pixels
        bl times_dx
        ldrd r2, r3, [r11, #S_Y]
        adds r2, r2, r0
        adc r3, r3, r1
        strd r2, r3, [r11, #U_PY]
        movs r7, #0             @ Lines of the pass before: every second
        lsl r0, r6, #1          @ point is done (but in the first pass)
        subs r0, #1
        tst r5, r0
        bne wl_start
        cmp r6, #8
        it ne
        movne r7, #1
wl_start:
        ldr r4, [r11, #U_X0]
        cmp r7, #0
        it ne
        addne r4, r4, r6
        sub r0, r4, #200
        bl times_dx
        ldrd r2, r3, [r11, #S_X]
        adds r2, r2, r0
        adc r3, r3, r1
        strd r2, r3, [r11, #U_PX]
        lsl r8, r6, r7          @ r8 = from a point to the next
        mov r0, r8
        bl times_dx
        strd r0, r1, [r11, #U_SX]
wl_point:
        ldr r0, [r11, #U_X1]
        cmp r4, r0
        bge wl_next
        bl point                @ -> grey
        mov r3, r0
        mov r0, r4
        mov r1, r5
        mov r2, r6
        bl block
        ldrd r0, r1, [r11, #U_PX]
        ldrd r2, r3, [r11, #U_SX]
        adds r0, r0, r2
        adc r1, r1, r3
        strd r0, r1, [r11, #U_PX]
        add r4, r4, r8
        b wl_point
wl_next:
        add r5, r5, r6
        ldr r0, [r11, #U_Y1]
        cmp r5, r0
        blt wl_row
        ldr r5, [r11, #U_Y0]    @ The next pass
        lsr r6, r6, #1
        str r6, [r11, #U_STEP]
        cmp r6, #0
        ittt eq
        ldreq r0, [r11, #U_PASSES]
        addeq r0, r0, #1
        streq r0, [r11, #U_PASSES]
        cmp r6, #4
        it eq
        bleq show
wl_row:
        str r5, [r11, #U_ROW]
        pop {r4-r8, pc}

@ block: r0 = x, r1 = y, r2 = size (8, 4, 2, 1), r3 = grey 0..64: a square
@ of the picture (all in one byte across)
block:
        push {r4-r6, lr}
        ldr r4, [r11, #U_IMG]
        movs r5, #52
        mla r4, r1, r5, r4
        adds r4, #49
        sub r4, r4, r0, lsr #3
        ldr r5, =GREYS
        ldr r6, [r11, #U_BASE]
        add r5, r6
        add r5, r5, r3, lsl #3  @ r5 = the grey's 8 lines
        movs r6, #1             @ r6 = the bits: size of them, pixel x & 7
        lsl r6, r6, r2          @ on the left
        subs r6, #1
        and r0, r0, #7
        rsb r0, r0, #8
        subs r0, r0, r2
        lsl r6, r6, r0
bk_line:
        and r0, r1, #7
        ldrb r3, [r5, r0]
        ldrb r0, [r4]
        eor r3, r3, r0
        and r3, r3, r6
        eor r0, r0, r3
        strb r0, [r4], #52
        adds r1, #1
        subs r2, #1
        bne bk_line
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  show: the picture, with the menu, the parameters and where we are over it
@ ----------------------------------------------------------------------------
show:
        push {r4, r5, lr}
        ldr r4, [r11, #U_IMG]
        ldr r5, [r11, #U_FB]
        ldr r2, =52 * IMGH / 16
sh_copy:
        ldr r0, [r4], #4
        ldr r1, [r4], #4
        str r0, [r5], #4
        str r1, [r5], #4
        ldr r0, [r4], #4
        ldr r1, [r4], #4
        str r0, [r5], #4
        str r1, [r5], #4
        subs r2, #1
        bne sh_copy
        movs r0, #0
        movs r1, #IMGH
        mov r2, #400
        movs r3, #240 - IMGH
        movs r12, #0
        bl rect
        ldr r2, =MENU
        ldr r0, [r11, #S_JULIA]
        cmp r0, #0
        it ne
        ldrne r2, =MENUJ
        bl draw_menu
        ldr r0, [r11, #S_PANEL]
        cmp r0, #0
        beq sh_info
        cmp r0, #1
        bne sh_all
        movs r0, #3
        movs r1, #3
        bl panel_line
        b sh_info
sh_all:
        movs r0, #3
        movs r1, #3
        bl panel_draw
sh_info:
        ldr r0, [r11, #S_INFO]
        cmp r0, #0
        beq sh_msg
        cmp r0, #2
        bne sh_where
        mov r0, #192            @ The cross: white with a black middle
        movs r1, #IMGH / 2 - 1
        movs r2, #17
        movs r3, #3
        bl box
        movs r0, #199
        movs r1, #IMGH / 2 - 8
        movs r2, #3
        movs r3, #17
        bl box
sh_where:
        bl where_text
sh_msg:
        ldr r0, [r11, #U_NMSG]
        cmp r0, #0
        beq sh_send
        ldr r0, [r11, #U_STEP]  @ The place's name, until it is all drawn
        cmp r0, #0
        beq sh_msgoff
        ldr r0, [r11, #U_MSG]
        bl name_box
        b sh_send
sh_msgoff:
        movs r0, #0
        str r0, [r11, #U_NMSG]
sh_send:
        bl present
        bl now_ms
        str r0, [r11, #U_SHOWN]
        pop {r4, r5, pc}
        .ltorg

@ where_text: two lines at the bottom of the picture:
@   X -0.743643887037  2^10.0
@   Y  0.131825904205  IT 384
@    r4 decimals    r5 end of the text    r6 y
where_text:
        push {r4, r5, r6, lr}
        ldr r0, [r11, #S_Z]     @ Decimals: 4, and 3 more for every 10
        lsr r0, r0, #1          @ halvings
        add r0, r0, r0, lsl #1
        movs r1, #10
        udiv r0, r0, r1
        adds r4, r0, #4
        add r0, r4, #18         @ A white ground for them
        add r2, r0, r0, lsl #3
        movs r0, #0
        movs r1, #IMGH - 34
        movs r3, #34
        movs r12, #0
        bl rect
        ldr r1, =STR_X
        add r2, r11, #S_X
        bl wt_coord
        ldr r1, =STR_ZOOM
        bl put_str
        ldr r1, [r11, #S_Z]
        add r1, r1, r1, lsl #2
        movs r2, #1
        bl put_fix
        movs r0, #3
        movs r1, #IMGH - 32
        movs r3, #1
        bl text_buf
        ldr r1, =STR_Y
        add r2, r11, #S_Y
        bl wt_coord
        ldr r1, =STR_IT
        bl put_str
        ldr r1, [r11, #U_MAXIT]
        bl put_num
        movs r0, #3
        movs r1, #IMGH - 16
        movs r3, #1
        bl text_buf
        pop {r4, r5, r6, pc}
wt_coord:                       @ r1 = label, r2 = number: into U_BUF
        push {r2, lr}
        add r0, r11, #U_BUF
        bl put_str
        pop {r1, lr}
        ldr r2, [r1, #4]        @ (a space where the - would be)
        cmp r2, #0
        ittt ge
        movge r2, #' '
        strbge r2, [r0]
        addge r0, r0, #1
        mov r2, r4
        b put_q60
        .ltorg
STR_X:          .asciz "X "
STR_Y:          .asciz "Y "
STR_ZOOM:       .asciz "  2^"
STR_IT:         .asciz "  IT "
        .align 2

@ put_q60: r0 = where to write, r1 = address of a Q4.60 number, r2 =
@ decimals -> r0 = end
@    r4, r5 what is left (low, high)    r6 digits left
put_q60:
        push {r4-r7, lr}
        mov r6, r2
        ldr r4, [r1]
        ldr r5, [r1, #4]
        cmp r5, #0
        bge pq_pos
        movs r3, #'-'
        strb r3, [r0], #1
        negs r4, r4
        mvn r5, r5
        it eq
        addeq r5, r5, #1
pq_pos:
        cmp r6, #11             @ (0.65 as 0.6500, not 0.6499: numbers are
        bge pq_int              @ a hair below what they stand for)
        adds r4, r4, #0x100000
        adc r5, r5, #0
pq_int:
        lsr r3, r5, #28
        adds r3, #'0'
        strb r3, [r0], #1
        movs r3, #'.'
        strb r3, [r0], #1
pq_loop:
        bic r5, r5, #0xF0000000
        movs r3, #10
        umull r4, r7, r4, r3
        mla r5, r5, r3, r7
        lsr r3, r5, #28
        adds r3, #'0'
        strb r3, [r0], #1
        subs r6, #1
        bne pq_loop
        movs r3, #0
        strb r3, [r0]
        pop {r4-r7, pc}

@ help_screen: the keys, until one is pressed
help_screen:
        push {r4, lr}
        ldr r2, =HELPTXT
        movs r3, #NHELP
        bl help_page
        pop {r4, pc}
        .ltorg
