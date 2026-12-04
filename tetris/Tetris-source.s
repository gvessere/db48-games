@ TETRIS for DB50x, provided to you by Gery Vessere & Claude Code.
@ Smooth Tetris in native ARM code,
@ after HPTris on the HP48. Two views: upright, or turned 90 degrees
@ (screen on the left, keys on the right). Press . to switch at any time.
@ Load: "TETRIS.TXT" RCL ASM 'TETRIS' STO   Run: TETRIS
@ Upright: 4 6 move, 8 or up rotate, 5 back, 2 or down soft drop
@ Turned:  7 1 move, 4 rotate, down soft drop
@ Both: ENTER or 0 hard drop, R/S pause, EXIT quit, + - start level.
@ Best score: variable TetrisBest, saved when you quit.
@ The code runs from RPL memory, so the only STO is the very last thing
@ it does (a tail call to Evaluate). DM32/DM42n; DM42: DMCP = 0x08000201

        DMCP            = 0x08000301
        LCD_WRITE_LINE  = DMCP + 32     @ void LCD_write_line(uint8_t *line)
        LINE_ADDR       = DMCP + 40     @ uint8_t *lcd_line_addr(int y)
        CLEAR_BUF       = DMCP + 44     @ void lcd_clear_buf()
        FORCED_REFRESH  = DMCP + 52     @ void lcd_forced_refresh()
        BUZZER_ON       = DMCP + 244    @ void start_buzzer_freq(uint32_t mHz)
        BUZZER_OFF      = DMCP + 248    @ void stop_buzzer()
        KEY_EMPTY       = DMCP + 380    @ int key_empty()
        KEY_POP         = DMCP + 392    @ int key_pop()
        SYS_DELAY       = DMCP + 516    @ void sys_delay(uint32_t ms)
        CURRENT_MS      = DMCP + 524    @ uint32_t sys_current_ms()
        READ_KEY        = DMCP + 592    @ int read_key(int *k1, int *k2)

        K_SIGMA = 1
        K_ENTER = 13
        K_UP    = 18
        K_7     = 19
        K_8     = 20
        K_DOWN  = 23
        K_4     = 24
        K_1     = 29
        K_5     = 25
        K_6     = 26
        K_2     = 30
        K_SUB   = 32
        K_EXIT  = 33
        K_0     = 34
        K_DOT   = 35
        K_RUN   = 36
        K_ADD   = 37
        K_F1    = 38
        K_NONE  = 255           @ No key

        CELL    = 16            @ Game positions are in 1/16 of a cell

        @ View table (halfwords), one per view, see gen3.py
        VT_ROT  = 0             @ 1 for the turned view
        VT_CELL = 2             @ Cell size in pixels
        VT_CX0  = 4             @ Left of the well (column 0)
        VT_Y0   = 6             @ Top of the well (row 0)
        VT_CLIP = 8             @ Cells above this are not drawn
        VT_BGL0 = 10            @ Well background: screen lines,
        VT_BGL1 = 12
        VT_BGB0 = 14            @ first byte and number of bytes
        VT_BGNB = 16
        VT_OVX  = 18            @ Message box
        VT_OVY  = 20
        VT_OVW  = 22
        VT_LVX  = 24            @ Numbers
        VT_LVY  = 26
        VT_LNX  = 28
        VT_LNY  = 30
        VT_SCX  = 32
        VT_SCY  = 34
        VT_BEX  = 36
        VT_BEY  = 38
        VT_NXX  = 40            @ Next piece box and its center
        VT_NXY  = 42
        VT_NXW  = 44
        VT_NXH  = 46
        VT_NXCX = 48
        VT_NXCY = 50
        VT_KL   = 52            @ Keys
        VT_KR   = 54
        VT_KROT = 56
        VT_KRO2 = 58
        VT_KBAK = 60
        VT_KSFT = 62
        VT_KSF2 = 64
        VT_PRIM = 66            @ Screen layout: rectangles,
        VT_TEXT = 68            @ and text
        VT_SIZE = 72

        @ Game state, on the stack, addressed through r11
        B_ID    = 0             @ 200 bytes: piece number in each cell
        B_TYPE  = 200           @ 200 bytes: piece type in each cell
        S_PX    = 400           @ Column of the falling piece's 4x4 box
        S_PY    = 404           @ Row of the box in 1/16 cells
        S_FRAC  = 408           @ Fraction of that, in 1/4096
        S_PIECE = 412
        S_ROT   = 416
        S_NEXT  = 420
        S_SCORE = 424
        S_LINES = 428
        S_LEVEL = 432
        S_BEST  = 436
        S_SEED  = 440
        S_LAST  = 444           @ Time of last frame (ms)
        S_ACT   = 448           @ 1 while a piece is falling
        S_DAS   = 452           @ Time to next auto-repeat (ms)
        S_LOCK  = 456           @ Time spent resting on the stack
        S_LOCKT = 460           @ Total resting time for this piece
        S_NID   = 464           @ Next piece number
        S_START = 468           @ Starting level
        S_DATA  = 472           @ Address of the code (labels are offsets)
        S_CLIP  = 476           @ Top line where cells may be drawn
        S_K1    = 480
        S_K2    = 484
        S_SOFT  = 488           @ Soft drop key held
        S_SROW  = 492           @ Row hidden while rows above slide down
        S_SOFF  = 496           @ Slide offset in 1/16 cells
        S_FULL  = 500           @ Send the whole screen next frame
        S_PTOP  = 504           @ Lines the piece covered last frame
        S_PBOT  = 508
        S_COLOR = 512           @ Color for fill_rect
        S_VIEW  = 516           @ 0 upright, 1 turned
        S_VP    = 520           @ Address of the view table
        S_VC    = 524           @ Cell size in pixels
        S_ROTV  = 528           @ 1 if turned
        S_CX0   = 532
        S_Y0    = 536
        S_LBEST = 540           @ Best score in TetrisBest when we started
        S_KICK  = 544           @ Column tried by a wall kick
        S_ABS   = 548           @ 48 halfwords: ms each key has been up
        STATE   = 648

        push    {r4-r11, lr}
        mov     r9, r0
        sub     sp, sp, #STATE
        mov     r11, sp
        movs    r0, #0
        movs    r1, #0
clear_state:
        str     r0, [r11, r1]
        adds    r1, #4
        cmp     r1, #STATE
        blt     clear_state

        adr     r0, here                @ Labels are offsets from the start,
        ldr     r1, =here               @ so find where the code starts
        subs    r0, r0, r1
        str     r0, [r11, #S_DATA]
        b       here
        .align  2
here:
        movs    r0, #99
        str     r0, [r11, #S_SROW]
        movs    r0, #1
        str     r0, [r11, #S_START]
        str     r0, [r11, #S_LEVEL]

        movs    r0, #0
        ldr     r3, =LINE_ADDR
        blx     r3
        mov     r10, r0                 @ r10 = screen line 0
        bl      load_best
        ldr     r3, =CURRENT_MS
        blx     r3
        movw    r1, #0x9E37
        movt    r1, #0x79B9
        eors    r0, r1
        orr     r0, r0, #1
        str     r0, [r11, #S_SEED]
        bl      rand7
        str     r0, [r11, #S_NEXT]
        movs    r0, #0
        bl      set_view

@ ---------------------------------------------------------------------------
@   New game: pick the level, then play
@ ---------------------------------------------------------------------------
new_game:
        movs    r0, #0
        movs    r1, #0
clear_board:
        str     r0, [r11, r1]
        adds    r1, #4
        cmp     r1, #400
        blt     clear_board
        str     r0, [r11, #S_SCORE]
        str     r0, [r11, #S_LINES]
        str     r0, [r11, #S_ACT]
        movs    r0, #1
        str     r0, [r11, #S_NID]
        ldr     r0, [r11, #S_START]
        str     r0, [r11, #S_LEVEL]
        bl      draw_panels

ready:
        bl      render_well
        ldr     r0, =OV_START
        bl      draw_overlay
        bl      refresh
        bl      wait_key
        cmp     r0, #K_EXIT
        beq     quit
        cmp     r0, #K_ENTER
        beq     play
        cmp     r0, #K_DOT
        bne     ready_up
        bl      toggle_view
        b       ready
ready_up:
        ldr     r1, [r11, #S_START]
        cmp     r0, #K_ADD
        it      ne
        cmpne   r0, #K_UP
        bne     ready_down
        adds    r1, #1
        cmp     r1, #20
        it      gt
        movgt   r1, #20
        b       ready_set
ready_down:
        cmp     r0, #K_SUB
        it      ne
        cmpne   r0, #K_DOWN
        bne     ready
        subs    r1, #1
        cmp     r1, #1
        it      lt
        movlt   r1, #1
ready_set:
        str     r1, [r11, #S_START]
        str     r1, [r11, #S_LEVEL]
        bl      draw_panels
        b       ready

play:
        bl      keys_up
        bl      spawn
        bl      draw_panels
        ldr     r3, =CURRENT_MS
        blx     r3
        str     r0, [r11, #S_LAST]

game_loop:
        ldr     r3, =CURRENT_MS
        blx     r3
        ldr     r1, [r11, #S_LAST]
        str     r0, [r11, #S_LAST]
        subs    r4, r0, r1              @ r4 = milliseconds since last frame
        cmp     r4, #100                @ At most 100 ms per frame
        bls     events
        movs    r4, #100
events:
        ldr     r3, =KEY_EMPTY
        blx     r3
        cmp     r0, #0
        bne     events_done
        ldr     r3, =KEY_POP
        blx     r3
        bl      handle_key
        cmp     r0, #1
        beq     quit
        cmp     r0, #2
        beq     game_over
        b       events
events_done:
        mov     r0, r4
        bl      held_keys
        mov     r0, r4
        bl      gravity
        cmp     r0, #2
        beq     game_over
        bl      render_well
        bl      refresh_game
        b       game_loop

@ ---------------------------------------------------------------------------
@   Game over: fill the well, show the score, offer another game
@ ---------------------------------------------------------------------------
game_over:
        movs    r0, #0
        str     r0, [r11, #S_ACT]
        bl      keep_best
        bl      draw_panels
        movs    r4, #19                 @ Fill rows from the bottom
fill_row:
        movs    r0, #10
        mul     r5, r4, r0
        movs    r6, #0
fill_cell:
        adds    r0, r5, r6
        and     r1, r4, #1
        adds    r1, #250                @ One piece number per row
        strb    r1, [r11, r0]
        adds    r0, #200
        and     r1, r4, #3
        adds    r1, #1
        strb    r1, [r11, r0]
        adds    r6, #1
        cmp     r6, #10
        blt     fill_cell
        bl      render_well
        bl      refresh
        movs    r0, #12
        ldr     r3, =SYS_DELAY
        blx     r3
        subs    r4, #1
        bpl     fill_row
        bl      flush_keys
over_wait:
        bl      render_well
        ldr     r0, =OV_OVER
        bl      draw_overlay
        bl      refresh
        bl      wait_key
        cmp     r0, #K_EXIT
        beq     quit
        cmp     r0, #K_DOT
        bne     over_enter
        bl      toggle_view
        b       over_wait
over_enter:
        cmp     r0, #K_ENTER
        bne     over_wait
        b       new_game

quit:
        bl      keep_best
        ldr     r3, =CLEAR_BUF
        blx     r3
        bl      refresh
        ldr     r0, [r11, #S_BEST]      @ New best score: save it last
        ldr     r1, [r11, #S_LBEST]
        cmp     r0, r1
        ble     quit_done
        rpl     PushInteger             @ Adds a temporary: the code stays put
        cmp     r0, #0
        bne     quit_error
        adr     r0, src_save
        movs    r1, #16                 @ Length of src_save
        ldr     ip, [r9, #Evaluate]
        add     sp, sp, #STATE
        pop     {r4-r11, lr}
        bx      ip                      @ STO moves this code: Evaluate returns
quit_done:                              @ straight to the firmware
        movs    r0, #0
quit_error:
        add     sp, sp, #STATE
        pop     {r4-r11, pc}
        .ltorg

@ ---------------------------------------------------------------------------
@   Views
@ ---------------------------------------------------------------------------
toggle_view:
        ldr     r0, [r11, #S_VIEW]
        eor     r0, r0, #1
set_view:                               @ r0 = view: redraw everything for it
        push    {r4, lr}
        str     r0, [r11, #S_VIEW]
        ldr     r1, [r11, #S_DATA]
        ldr     r2, =VIEW_N
        add     r1, r2
        movs    r2, #VT_SIZE
        mla     r4, r0, r2, r1
        str     r4, [r11, #S_VP]
        ldrh    r0, [r4, #VT_CELL]
        str     r0, [r11, #S_VC]
        ldrh    r0, [r4, #VT_ROT]
        str     r0, [r11, #S_ROTV]
        ldrh    r0, [r4, #VT_CX0]
        str     r0, [r11, #S_CX0]
        ldrh    r0, [r4, #VT_Y0]
        str     r0, [r11, #S_Y0]
        bl      draw_background
        bl      draw_panels
        pop     {r4, pc}

draw_background:                        @ The screen layout of this view
        push    {r4-r7, lr}
        mov     r0, r10                 @ All white first
        movs    r1, #240
        mvn     r2, #0
dbg_line:
        movs    r3, #50
        mov     ip, r0
dbg_byte:
        strb    r2, [ip], #1
        subs    r3, #1
        bne     dbg_byte
        adds    r0, #52
        subs    r1, #1
        bne     dbg_line
        movs    r0, #0
        str     r0, [r11, #S_CLIP]

        ldr     r4, [r11, #S_VP]        @ Rectangles: x, y, w, h, kind
        ldrh    r0, [r4, #VT_PRIM]
        ldr     r4, [r11, #S_DATA]
        add     r4, r0
dbg_prim:
        ldrh    r5, [r4, #8]            @ r5 = kind
        cmp     r5, #255
        beq     dbg_texts
        cmp     r5, #3
        beq     dbg_piece
        ldrh    r0, [r4]
        ldrh    r1, [r4, #2]
        ldrh    r2, [r4, #4]
        ldrh    r3, [r4, #6]
        and     r6, r5, #1
        cmp     r5, #2
        it      eq
        moveq   r6, #1                  @ Boxes start black
        str     r6, [r11, #S_COLOR]
        bl      fill_rect
        cmp     r5, #2
        bne     dbg_next
        movs    r0, #0                  @ then white inside
        str     r0, [r11, #S_COLOR]
        ldrh    r0, [r4]
        ldrh    r1, [r4, #2]
        ldrh    r2, [r4, #4]
        ldrh    r3, [r4, #6]
        adds    r0, #2
        adds    r1, #2
        subs    r2, #4
        subs    r3, #4
        bl      fill_rect
        b       dbg_next
dbg_piece:
        ldrh    r0, [r4, #4]            @ Piece picture
        ldrh    r1, [r4, #6]
        and     r2, r1, #3
        add     r1, r2, r0, lsl #2
        bl      piece_mask
        ldrh    r1, [r4]
        ldrh    r2, [r4, #2]
        ldrb    r3, [r4, #7]
        bl      draw_mask
dbg_next:
        adds    r4, #10
        b       dbg_prim

dbg_texts:
        ldr     r4, [r11, #S_VP]        @ Text: x, y, scale, length, chars
        ldrh    r0, [r4, #VT_TEXT]
        ldr     r4, [r11, #S_DATA]
        add     r4, r0
dbg_text:
        ldrh    r0, [r4]
        movw    r1, #0xFFFF
        cmp     r0, r1
        beq     dbg_done
        ldrh    r1, [r4, #2]
        ldrb    r3, [r4, #4]            @ Scale
        ldrb    r5, [r4, #5]            @ Length
        add     r2, r4, #6
        orr     r3, r5, r3, lsl #8
        bl      draw_text
        adds    r4, #7
        add     r4, r5
        bic     r4, r4, #1              @ Records are halfword aligned
        b       dbg_text
dbg_done:
        pop     {r4-r7, pc}

@ ---------------------------------------------------------------------------
@   Keys
@ ---------------------------------------------------------------------------
handle_key:                             @ r0 = key -> r0 = 0 go on, 1 quit,
        push    {r4, r5, lr}            @ 2 game over
        mov     r4, r0
        cmp     r4, #48                 @ A press only counts if the key
        bhs     hk_new                  @ has been up for 60 ms; otherwise
        add     r1, r11, #S_ABS         @ it is a repeat from the keyboard
        ldrh    r1, [r1, r4, lsl #1]    @ buffer while the key is held
        cmp     r1, #60
        blo     hk_ok
hk_new:
        ldr     r5, [r11, #S_VP]
        ldrh    r0, [r5, #VT_KL]
        cmp     r4, r0
        bne     hk_right
        mvn     r0, #0
        b       hk_shift
hk_right:
        ldrh    r0, [r5, #VT_KR]
        cmp     r4, r0
        bne     hk_rot
        movs    r0, #1
hk_shift:
        bl      try_shift
        movs    r0, #170                @ Delay before auto-repeat
        str     r0, [r11, #S_DAS]
        b       hk_ok
hk_rot:
        ldrh    r0, [r5, #VT_KROT]
        ldrh    r1, [r5, #VT_KRO2]
        cmp     r4, r0
        it      ne
        cmpne   r4, r1
        bne     hk_rotb
        movs    r0, #1
        bl      try_rotate
        b       hk_ok
hk_rotb:
        ldrh    r0, [r5, #VT_KBAK]
        cmp     r4, r0
        bne     hk_drop
        movs    r0, #3
        bl      try_rotate
        b       hk_ok
hk_drop:
        cmp     r4, #K_ENTER
        it      ne
        cmpne   r4, #K_0
        bne     hk_view
        bl      hard_drop
        bl      lock_piece
        pop     {r4, r5, pc}
hk_view:
        cmp     r4, #K_DOT
        bne     hk_exit
        bl      toggle_view
        b       hk_ok
hk_exit:
        cmp     r4, #K_EXIT
        bne     hk_pause
        movs    r0, #1
        pop     {r4, r5, pc}
hk_pause:
        cmp     r4, #K_RUN
        bne     hk_ok
        bl      flush_keys
hk_pause_show:
        bl      render_well
        ldr     r0, =OV_PAUSE
        bl      draw_overlay
        bl      refresh
        bl      wait_key
        cmp     r0, #K_DOT
        bne     hk_resume
        bl      toggle_view
        b       hk_pause_show
hk_resume:
        bl      keys_up
        movs    r0, #1
        str     r0, [r11, #S_FULL]
        ldr     r3, =CURRENT_MS
        blx     r3
        str     r0, [r11, #S_LAST]
hk_ok:
        movs    r0, #0
        pop     {r4, r5, pc}

held_keys:                              @ r0 = elapsed ms. Auto-repeat and
        push    {r4-r8, lr}             @ soft drop from the keys held now
        mov     r4, r0
        movs    r0, #0
        str     r0, [r11, #S_K1]
        str     r0, [r11, #S_K2]
        add     r0, r11, #S_K1
        add     r1, r11, #S_K2
        ldr     r3, =READ_KEY
        blx     r3
        add     r0, r11, #S_ABS         @ Every key: time since last seen
        movs    r1, #48
        movw    r2, #60000
hk_age:
        ldrh    r3, [r0]
        add     r3, r4
        cmp     r3, r2                  @ Stop counting at 60 s
        bls     hk_aged
        mov     r3, r2
hk_aged:
        strh    r3, [r0], #2
        subs    r1, #1
        bne     hk_age
        add     r0, r11, #S_ABS         @ Keys held now: zero
        movs    r3, #0
        ldr     r1, [r11, #S_K1]
        cmp     r1, #48
        it      lo
        strhlo  r3, [r0, r1, lsl #1]
        ldr     r2, [r11, #S_K2]
        cmp     r2, #48
        it      lo
        strhlo  r3, [r0, r2, lsl #1]
        ldr     r7, [r11, #S_VP]
        movs    r5, #0                  @ r5 = direction
        movs    r6, #0                  @ r6 = soft drop
        ldrh    r3, [r7, #VT_KL]
        cmp     r1, r3
        it      ne
        cmpne   r2, r3
        it      eq
        subeq   r5, #1
        ldrh    r3, [r7, #VT_KR]
        cmp     r1, r3
        it      ne
        cmpne   r2, r3
        it      eq
        addeq   r5, #1
        ldrh    r3, [r7, #VT_KSFT]
        cmp     r1, r3
        it      ne
        cmpne   r2, r3
        it      eq
        moveq   r6, #1
        ldrh    r3, [r7, #VT_KSF2]
        cmp     r1, r3
        it      ne
        cmpne   r2, r3
        it      eq
        moveq   r6, #1
        str     r6, [r11, #S_SOFT]
        cmp     r5, #0
        beq     hd_done
        ldr     r6, [r11, #S_DAS]
        subs    r6, r6, r4
hd_repeat:
        cmp     r6, #0
        bgt     hd_store
        mov     r0, r5
        bl      try_shift
        adds    r6, #40                 @ Auto-repeat every 40 ms
        b       hd_repeat
hd_store:
        str     r6, [r11, #S_DAS]
hd_done:
        pop     {r4-r8, pc}

keys_up:                                @ Count every key as long released
        add     r0, r11, #S_ABS
        movs    r1, #48
        movw    r2, #60000
ku_loop:
        strh    r2, [r0], #2
        subs    r1, #1
        bne     ku_loop
        bx      lr

wait_key:                               @ -> r0 = next key pressed
        push    {r4, lr}
wk_loop:
        ldr     r3, =KEY_EMPTY
        blx     r3
        cmp     r0, #0
        beq     wk_pop
        movs    r0, #10
        ldr     r3, =SYS_DELAY
        blx     r3
        b       wk_loop
wk_pop:
        ldr     r3, =KEY_POP
        blx     r3
        cmp     r0, #0
        ble     wk_loop
        pop     {r4, pc}

flush_keys:                             @ Drop keys typed in a hurry
        push    {r4, lr}
fk_loop:
        ldr     r3, =KEY_EMPTY
        blx     r3
        cmp     r0, #0
        bne     fk_done
        ldr     r3, =KEY_POP
        blx     r3
        b       fk_loop
fk_done:
        pop     {r4, pc}

@ ---------------------------------------------------------------------------
@   Moving the piece
@ ---------------------------------------------------------------------------
cur_mask:                               @ -> r0 = cells of the falling piece
        ldr     r0, [r11, #S_PIECE]
        ldr     r1, [r11, #S_ROT]
        add     r1, r1, r0, lsl #2
piece_mask:                             @ r1 = 4 * piece + rotation
        ldr     r0, [r11, #S_DATA]
        ldr     r2, =MASKS
        add     r0, r2
        ldrh    r0, [r0, r1, lsl #1]
        bx      lr

fits:                                   @ r0 = mask, r1 = column, r2 = row
        push    {r4-r8, lr}             @ in 1/16 -> r0 = 1 if it fits
        mov     r4, r0
        mov     r5, r1
        adds    r2, #4 * CELL           @ Allow 4 rows above the well
        movs    r3, #CELL
        udiv    r6, r2, r3              @ r6 = row of the top edge
        adds    r2, #CELL - 1
        udiv    r7, r2, r3              @ r7 = row of the bottom edge
        subs    r6, #4
        subs    r7, #4
        mov     r8, #0
fits_loop:
        lsr     r0, r4, r8
        tst     r0, #1
        beq     fits_next
        and     r0, r8, #3
        add     r0, r5                  @ r0 = column
        cmp     r0, #9
        bhi     fits_no                 @ Also catches negative columns
        lsr     r1, r8, #2
        add     r2, r1, r6
        add     r3, r1, r7
        cmp     r3, #19
        bgt     fits_no
        cmp     r2, #0
        blt     fits_low
        movs    r1, #10
        mla     r1, r2, r1, r0
        ldrb    r1, [r11, r1]
        cmp     r1, #0
        bne     fits_no
fits_low:
        cmp     r3, #0
        blt     fits_next
        movs    r1, #10
        mla     r1, r3, r1, r0
        ldrb    r1, [r11, r1]
        cmp     r1, #0
        bne     fits_no
fits_next:
        add     r8, r8, #1
        cmp     r8, #16
        blt     fits_loop
        movs    r0, #1
        pop     {r4-r8, pc}
fits_no:
        movs    r0, #0
        pop     {r4-r8, pc}

try_shift:                              @ r0 = -1 or 1
        push    {r4, lr}
        ldr     r4, [r11, #S_PX]
        add     r4, r0
        bl      cur_mask
        mov     r1, r4
        ldr     r2, [r11, #S_PY]
        bl      fits
        cmp     r0, #0
        beq     ts_done
        str     r4, [r11, #S_PX]
        movs    r0, #0
        str     r0, [r11, #S_LOCK]
ts_done:
        pop     {r4, pc}

try_rotate:                             @ r0 = 1 clockwise, 3 back
        push    {r4-r7, lr}
        ldr     r1, [r11, #S_ROT]
        add     r4, r1, r0
        and     r4, r4, #3              @ r4 = new rotation
        ldr     r0, [r11, #S_PIECE]
        add     r1, r4, r0, lsl #2
        bl      piece_mask
        mov     r5, r0                  @ r5 = new mask
        adr     r6, kicks
        movs    r7, #5
tr_loop:
        ldrsb   r1, [r6], #1
        ldr     r0, [r11, #S_PX]
        add     r1, r0
        str     r1, [r11, #S_KICK]      @ Candidate column
        mov     r0, r5
        ldr     r2, [r11, #S_PY]
        bl      fits
        cmp     r0, #0
        bne     tr_ok
        subs    r7, #1
        bne     tr_loop
        pop     {r4-r7, pc}
tr_ok:
        str     r4, [r11, #S_ROT]
        ldr     r0, [r11, #S_KICK]
        str     r0, [r11, #S_PX]
        movs    r0, #0
        str     r0, [r11, #S_LOCK]
        pop     {r4-r7, pc}
        .align  2
kicks:  .byte   0, 0xFF, 1, 0xFE, 2, 0, 0, 0
        .ltorg

hard_drop:
        push    {r4-r6, lr}
        bl      cur_mask
        mov     r5, r0
        ldr     r4, [r11, #S_PY]
        mov     r6, r4
hdr_loop:
        mov     r0, r5
        ldr     r1, [r11, #S_PX]
        adds    r2, r4, #1
        bl      fits
        cmp     r0, #0
        beq     hdr_done
        adds    r4, #1
        b       hdr_loop
hdr_done:
        str     r4, [r11, #S_PY]
        subs    r0, r4, r6              @ 2 points per row dropped
        lsrs    r0, r0, #4
        ldr     r1, [r11, #S_SCORE]
        add     r1, r1, r0, lsl #1
        str     r1, [r11, #S_SCORE]
        pop     {r4-r6, pc}

gravity:                                @ r0 = elapsed ms -> r0 = 2 if over
        push    {r4-r7, lr}
        mov     r4, r0
        ldr     r1, [r11, #S_LEVEL]
        cmp     r1, #20
        it      gt
        movgt   r1, #20
        subs    r1, #1
        ldr     r0, [r11, #S_DATA]
        ldr     r2, =SPEEDS
        add     r0, r2
        ldrh    r5, [r0, r1, lsl #1]    @ r5 = speed in 1/4096 unit per ms
        ldr     r0, [r11, #S_SOFT]
        cmp     r0, #0
        beq     gr_speed
        movw    r0, #1311               @ Soft drop: at least 20 rows/s
        cmp     r5, r0
        it      lt
        movlt   r5, r0
gr_speed:
        ldr     r6, [r11, #S_FRAC]
        mla     r6, r5, r4, r6
        bl      cur_mask
        mov     r7, r0
gr_fall:
        cmp     r6, #4096
        blo     gr_rest
        mov     r0, r7
        ldr     r1, [r11, #S_PX]
        ldr     r2, [r11, #S_PY]
        adds    r2, #1
        bl      fits
        cmp     r0, #0
        beq     gr_stop
        ldr     r0, [r11, #S_PY]
        adds    r0, #1
        str     r0, [r11, #S_PY]
        sub     r6, r6, #4096
        movs    r0, #0
        str     r0, [r11, #S_LOCK]
        str     r0, [r11, #S_LOCKT]
        b       gr_fall
gr_stop:
        movs    r6, #0
gr_rest:
        str     r6, [r11, #S_FRAC]
        mov     r0, r7
        ldr     r1, [r11, #S_PX]
        ldr     r2, [r11, #S_PY]
        adds    r2, #1
        bl      fits
        cmp     r0, #0
        bne     gr_none                 @ Still falling
        ldr     r0, [r11, #S_SOFT]      @ Soft drop locks on landing
        cmp     r0, #0
        bne     gr_lock
        ldr     r0, [r11, #S_LOCK]
        add     r0, r4
        str     r0, [r11, #S_LOCK]
        ldr     r1, [r11, #S_LOCKT]
        add     r1, r4
        str     r1, [r11, #S_LOCKT]
        cmp     r0, #400                @ Lock after 0.4 s of rest,
        bge     gr_lock
        movw    r0, #2500               @ or 2.5 s of sliding around
        cmp     r1, r0
        blt     gr_none
gr_lock:
        bl      lock_piece
        pop     {r4-r7, pc}
gr_none:
        movs    r0, #0
        pop     {r4-r7, pc}

@ ---------------------------------------------------------------------------
@   Locking, clearing lines, new pieces
@ ---------------------------------------------------------------------------
lock_piece:                             @ -> r0 = 2 if game over
        push    {r4-r8, lr}
        bl      cur_mask
        mov     r4, r0
        ldr     r0, [r11, #S_PY]
        adds    r0, #4 * CELL
        lsrs    r5, r0, #4
        subs    r5, #4                  @ r5 = top row
        ldr     r6, [r11, #S_PX]
        movs    r7, #0                  @ r7 = 1 if part is above the well
        mov     r8, #0
lp_loop:
        lsr     r0, r4, r8
        tst     r0, #1
        beq     lp_next
        lsr     r0, r8, #2
        add     r0, r5                  @ r0 = row
        cmp     r0, #0
        itt     lt
        movlt   r7, #1
        blt     lp_next
        movs    r1, #10
        and     r2, r8, #3
        add     r2, r6
        mla     r0, r0, r1, r2          @ r0 = cell index
        ldr     r1, [r11, #S_NID]
        strb    r1, [r11, r0]
        adds    r0, #200
        ldr     r1, [r11, #S_PIECE]
        strb    r1, [r11, r0]
lp_next:
        add     r8, r8, #1
        cmp     r8, #16
        blt     lp_loop
        movs    r0, #0
        str     r0, [r11, #S_ACT]
        ldr     r0, [r11, #S_NID]
        adds    r0, #1
        cmp     r0, #249                @ 250-251 are for the game over fill
        it      gt
        movgt   r0, #1
        str     r0, [r11, #S_NID]
        ldr     r0, [r11, #S_SCORE]
        adds    r0, #10                 @ 10 points per piece, as on the HP48
        str     r0, [r11, #S_SCORE]
        cmp     r7, #0
        beq     lp_ok
        movs    r0, #2
        pop     {r4-r8, pc}
lp_ok:
        bl      clear_lines
        bl      spawn
        bl      draw_panels
        movs    r0, #0
        pop     {r4-r8, pc}

row_full:                               @ r0 = row -> r0 = 1 if full
        movs    r1, #10
        mul     r1, r0, r1
        add     r2, r1, #10
rf_loop:
        ldrb    r3, [r11, r1]
        cmp     r3, #0
        beq     rf_no
        adds    r1, #1
        cmp     r1, r2
        blt     rf_loop
        movs    r0, #1
        bx      lr
rf_no:
        movs    r0, #0
        bx      lr

clear_lines:
        push    {r4-r8, lr}
        movs    r4, #0                  @ r4 = bit mask of full rows
        movs    r5, #0                  @ r5 = number of full rows
        movs    r6, #0
cl_scan:
        mov     r0, r6
        bl      row_full
        cmp     r0, #0
        beq     cl_scan_next
        movs    r0, #1
        lsls    r0, r6
        orrs    r4, r0
        adds    r5, #1
cl_scan_next:
        adds    r6, #1
        cmp     r6, #20
        blt     cl_scan
        cmp     r5, #0
        beq     cl_done

        @ Flash the full rows three times, with a beep
        ldr     r0, =1100000
        cmp     r5, #4
        it      eq
        ldreq   r0, =1650000            @ Higher note for four rows
        ldr     r3, =BUZZER_ON
        blx     r3
        movs    r7, #3
cl_flash:
        bl      render_well
        mov     r0, r4
        bl      flash_rows
        bl      refresh
        movs    r0, #45
        ldr     r3, =SYS_DELAY
        blx     r3
        ldr     r3, =BUZZER_OFF
        blx     r3
        bl      render_well
        bl      refresh
        movs    r0, #45
        ldr     r3, =SYS_DELAY
        blx     r3
        subs    r7, #1
        bne     cl_flash

        @ Remove rows from the top down, sliding the stack smoothly
        movs    r6, #0
cl_remove:
        lsr     r0, r4, r6
        tst     r0, #1
        beq     cl_remove_next
        str     r6, [r11, #S_SROW]
        movs    r7, #3
cl_slide:
        str     r7, [r11, #S_SOFF]
        bl      render_well
        bl      refresh
        adds    r7, #4
        cmp     r7, #CELL
        blt     cl_slide
        movs    r0, #10                 @ Move rows above down by one
        mul     r1, r6, r0
        adds    r1, #9                  @ r1 = last cell of the row
cl_shift:
        cmp     r1, #10
        blt     cl_top
        sub     r2, r1, #10
        ldrb    r3, [r11, r2]
        strb    r3, [r11, r1]
        add     r2, #200
        ldrb    r3, [r11, r2]
        add     r2, r1, #200
        strb    r3, [r11, r2]
        subs    r1, #1
        b       cl_shift
cl_top:
        movs    r3, #0
        movs    r1, #0
cl_top_loop:
        strb    r3, [r11, r1]
        adds    r1, #1
        cmp     r1, #10
        blt     cl_top_loop
        movs    r0, #99
        str     r0, [r11, #S_SROW]
        movs    r0, #0
        str     r0, [r11, #S_SOFF]
cl_remove_next:
        adds    r6, #1
        cmp     r6, #20
        blt     cl_remove

        @ Score: 100, 300, 500, 800 times the level
        adr     r0, line_points
        ldrh    r0, [r0, r5, lsl #1]
        ldr     r1, [r11, #S_LEVEL]
        ldr     r2, [r11, #S_SCORE]
        mla     r2, r0, r1, r2
        str     r2, [r11, #S_SCORE]
        ldr     r0, [r11, #S_LINES]
        add     r0, r5
        str     r0, [r11, #S_LINES]
        movs    r1, #10                 @ One level every 10 lines
        udiv    r0, r0, r1
        ldr     r1, [r11, #S_START]
        add     r0, r1
        ldr     r1, [r11, #S_LEVEL]
        cmp     r0, r1
        it      gt
        strgt   r0, [r11, #S_LEVEL]
cl_done:
        pop     {r4-r8, pc}
        .align  2
line_points:
        .hword  0, 100, 300, 500, 800, 0

flash_rows:                             @ r0 = mask of rows to paint black
        push    {r4, r5, lr}
        mov     r4, r0
        movs    r5, #0
fr_row:
        lsr     r0, r4, r5
        tst     r0, #1
        beq     fr_next
        movs    r0, #1
        str     r0, [r11, #S_COLOR]
        ldr     r3, [r11, #S_VC]
        ldr     r1, [r11, #S_Y0]
        mla     r1, r5, r3, r1
        ldr     r0, [r11, #S_CX0]
        movs    r2, #10
        mul     r2, r2, r3
        bl      fill_rect
fr_next:
        adds    r5, #1
        cmp     r5, #20
        blt     fr_row
        pop     {r4, r5, pc}

spawn:
        push    {r4, lr}
        ldr     r0, [r11, #S_NEXT]
        str     r0, [r11, #S_PIECE]
        bl      rand7
        ldr     r1, [r11, #S_PIECE]     @ Re-roll once to avoid repeats
        cmp     r0, r1
        it      eq
        bleq    rand7
        str     r0, [r11, #S_NEXT]
        movs    r0, #0
        str     r0, [r11, #S_ROT]
        str     r0, [r11, #S_FRAC]
        str     r0, [r11, #S_LOCK]
        str     r0, [r11, #S_LOCKT]
        movs    r0, #3
        str     r0, [r11, #S_PX]
        mvn     r0, #2 * CELL - 1       @ Two rows above the well
        str     r0, [r11, #S_PY]
        movs    r0, #1
        str     r0, [r11, #S_ACT]
        pop     {r4, pc}

rand7:                                  @ -> r0 = 0..6 (xorshift32)
        ldr     r0, [r11, #S_SEED]
        eor     r0, r0, r0, lsl #13
        eor     r0, r0, r0, lsr #17
        eor     r0, r0, r0, lsl #5
        str     r0, [r11, #S_SEED]
        lsrs    r0, r0, #8
        movs    r1, #7
        udiv    r2, r0, r1
        mls     r0, r2, r1, r0
        bx      lr

@ ---------------------------------------------------------------------------
@   Best score, kept in the RPL variable TetrisBest. It is read when the
@   game starts (RCL only adds temporaries, the code stays put), kept in
@   S_BEST while playing, and stored by quit as its last action.
@ ---------------------------------------------------------------------------
load_best:
        push    {r4, lr}
        sub     sp, #8
        rpl     Depth
        mov     r4, r0
        adr     r0, src_load
        movs    r1, #38                 @ Length of src_load
        rpl     Evaluate
        cmp     r0, #0
        bne     lb_done
        rpl     Depth
        cmp     r0, r4
        ble     lb_done
        mov     r0, sp
        rpl     PopInteger
        cmp     r0, #0
        bne     lb_done
        ldr     r0, [sp]
        cmp     r0, #0
        itt     ge
        strge   r0, [r11, #S_BEST]
        strge   r0, [r11, #S_LBEST]
lb_done:
        add     sp, #8
        pop     {r4, pc}

keep_best:                              @ Best score so far, in memory only
        ldr     r0, [r11, #S_SCORE]
        ldr     r1, [r11, #S_BEST]
        cmp     r0, r1
        it      gt
        strgt   r0, [r11, #S_BEST]
        bx      lr
        .align  2
src_load:
        .ascii  "IFERR 'TetrisBest' RCL THEN DROP 0 END"
        .align  2
src_save:
        .ascii  "'TetrisBest' STO"
        .align  2
        .ltorg

@ ---------------------------------------------------------------------------
@   Drawing. Coordinates are as the player sees them; put_bits maps them
@   to the panel, where a 1 bit is white.
@ ---------------------------------------------------------------------------
refresh:
        ldr     r3, =FORCED_REFRESH
        bx      r3

refresh_game:                           @ Send only the lines the falling
        push    {r4-r6, lr}             @ piece covers now or covered last
        bl      cur_mask                @ frame, unless more has changed
        bl      mask_extent             @ r0 = cols, r1 = rows, r2 = col0,
        ldr     r6, [r11, #S_VC]        @ r3 = row0
        ldr     ip, [r11, #S_ROTV]
        cmp     ip, #0
        beq     rg_upright
        ldr     r4, [r11, #S_PX]        @ Turned: screen lines are columns
        add     r4, r2
        ldr     r2, [r11, #S_CX0]
        mla     r4, r4, r6, r2          @ r4 = first line
        mla     r5, r0, r6, r4
        subs    r5, #1                  @ r5 = last line
        b       rg_range
rg_upright:
        ldr     r4, [r11, #S_PY]
        mul     r4, r4, r6
        asrs    r4, r4, #4
        ldr     r2, [r11, #S_Y0]
        add     r4, r2
        mla     r4, r3, r6, r4          @ r4 = top line of the piece
        mla     r5, r1, r6, r4
        subs    r5, #1                  @ r5 = bottom line
rg_range:
        ldr     r0, [r11, #S_PTOP]
        ldr     r1, [r11, #S_PBOT]
        str     r4, [r11, #S_PTOP]
        str     r5, [r11, #S_PBOT]
        ldr     r2, [r11, #S_FULL]
        cmp     r2, #0
        bne     rg_full
        cmp     r0, r4
        it      lt
        movlt   r4, r0
        cmp     r1, r5
        it      gt
        movgt   r5, r1
        ldr     r2, [r11, #S_VP]        @ Stay inside the well area
        ldrh    r0, [r2, #VT_BGL0]
        ldrh    r1, [r2, #VT_BGL1]
        subs    r1, #1
        cmp     r4, r0
        it      lt
        movlt   r4, r0
        cmp     r5, r1
        it      gt
        movgt   r5, r1
rg_loop:
        cmp     r4, r5
        bgt     rg_done
        mov     r0, r4
        bl      write_line
        adds    r4, #1
        b       rg_loop
rg_full:
        movs    r0, #0
        str     r0, [r11, #S_FULL]
        bl      refresh
rg_done:
        pop     {r4-r6, pc}

write_line:                             @ r0 = screen line to send, done
        push    {r4, lr}                @ the same way as DB48x itself
        movs    r1, #52
        mla     r4, r0, r1, r10
        subs    r4, #2                  @ r4 = line header
        movs    r1, #1
        strb    r1, [r4]
        rsb     r1, r0, #240
        strb    r1, [r4, #1]            @ Line number, counted from the bottom
        mov     r0, r4
        ldr     r3, =LCD_WRITE_LINE
        blx     r3
        movs    r1, #0
        strb    r1, [r4]
        pop     {r4, pc}

put_bits:                               @ r0 = x, r1 = y, r2 = pixels
        push    {r4, r5, lr}            @ (bit 0 first, 1 = black),
        cmp     r3, #0                  @ r3 = count
        beq     pb_done
        ldr     r4, [r11, #S_ROTV]
        cmp     r4, #0
        beq     pb_upright
        and     r4, r1, #7              @ Turned: x is the screen line,
        mov     lr, #1                  @ y the bit in it
        lsl     lr, lr, r4
        movs    r4, #52
        mla     r0, r0, r4, r10
        add     r0, r0, r1, lsr #3
pbr_loop:
        ldrb    r4, [r0]
        tst     r2, #1
        ite     ne
        bicne   r4, r4, lr              @ Black is a clear bit
        orreq   r4, r4, lr
        strb    r4, [r0]
        adds    r0, #52
        lsrs    r2, r2, #1
        subs    r3, #1
        bne     pbr_loop
        pop     {r4, r5, pc}
pb_upright:
        movs    r4, #52
        mla     r1, r1, r4, r10         @ r1 = line address
        movw    r4, #399
        subs    r0, r4, r0              @ r0 = bit position in the line
pb_loop:
        add     ip, r1, r0, lsr #3
        ldrb    r4, [ip]
        and     r5, r0, #7
        mov     lr, #1
        lsl     lr, lr, r5
        tst     r2, #1
        ite     ne
        bicne   r4, r4, lr              @ Black is a clear bit
        orreq   r4, r4, lr
        strb    r4, [ip]
        subs    r0, #1
        lsrs    r2, r2, #1
        subs    r3, #1
        bne     pb_loop
pb_done:
        pop     {r4, r5, pc}

fill_rect:                              @ r0 = x, r1 = y, r2 = width,
        push    {r4-r7, lr}             @ r3 = height, color in S_COLOR
        mov     r4, r0
        mov     r5, r1
        mov     r6, r2
        mov     r7, r3
frc_row:
        movs    r3, #0                  @ r3 = x offset
frc_chunk:
        push    {r3}
        sub     r2, r6, r3
        cmp     r2, #32
        it      gt
        movgt   r2, #32
        add     r0, r4, r3
        mov     r3, r2
        mov     r1, r5
        ldr     r2, [r11, #S_COLOR]
        rsbs    r2, r2, #0              @ 0 or all ones
        bl      put_bits
        pop     {r3}
        adds    r3, #32
        cmp     r3, r6
        blt     frc_chunk
        adds    r5, #1
        subs    r7, #1
        bne     frc_row
        pop     {r4-r7, pc}

blit_cell:                              @ r0 = x, r1 = y, r2 = open sides
        push    {r4-r8, lr}             @ (1 left, 2 right, 4 top, 8 bottom),
        mov     r4, r0                  @ r3 = piece type
        mov     r5, r1
        mov     r6, r2                  @ r6 = open sides
        ldr     r7, [r11, #S_DATA]
        ldr     r0, =TILES
        add     r7, r0
        add     r7, r7, r3, lsl #3      @ r7 = 8x8 fill pattern
        mov     r8, #0                  @ r8 = row in the cell
bc_row:
        ldr     r0, [r11, #S_CLIP]
        cmp     r5, r0
        blt     bc_skip
        ldr     r3, [r11, #S_VC]        @ r3 = cell size
        movs    r1, #0                  @ r1 = black pixels
        movs    r2, #0                  @ r2 = white pixels
        tst     r6, #1                  @ Closed sides get a black edge
        itt     eq                      @ and a white line inside it;
        orreq   r1, r1, #1              @ right and bottom edges are 2 wide
        orreq   r2, r2, #2
        tst     r6, #2
        bne     bc_top
        sub     ip, r3, #2
        movs    r0, #3
        lsl     r0, r0, ip
        orrs    r1, r0
        sub     ip, r3, #3
        movs    r0, #1
        lsl     r0, r0, ip
        orrs    r2, r0
bc_top:
        movs    r0, #1                  @ ip = a full row
        lsl     r0, r0, r3
        sub     ip, r0, #1
        tst     r6, #4
        bne     bc_bottom
        cmp     r8, #0
        it      eq
        moveq   r1, ip
        cmp     r8, #1
        it      eq
        moveq   r2, ip
bc_bottom:
        tst     r6, #8
        bne     bc_fill
        sub     r0, r3, #2
        cmp     r8, r0
        it      ge
        movge   r1, ip
        sub     r0, r3, #3
        cmp     r8, r0
        it      eq
        moveq   r2, ip
bc_fill:
        and     r0, r5, #7
        ldrb    r0, [r7, r0]
        orr     r0, r0, r0, lsl #8
        orr     r0, r0, r0, lsl #16
        and     r3, r4, #7
        lsr     r0, r0, r3              @ Pattern aligned on the screen
        orr     r2, r2, r1
        bic     r0, r0, r2              @ Pattern where not black or white
        orr     r2, r0, r1
        mov     r0, r4
        mov     r1, r5
        ldr     r3, [r11, #S_VC]
        bl      put_bits
bc_skip:
        adds    r5, #1
        add     r8, r8, #1
        ldr     r0, [r11, #S_VC]
        cmp     r8, r0
        blt     bc_row
        pop     {r4-r8, pc}

draw_mask:                              @ r0 = mask, r1 = x, r2 = y,
        push    {r4-r8, lr}             @ r3 = type: draw a whole piece
        mov     r4, r0
        mov     r5, r1
        mov     r6, r2
        mov     r7, r3
        mov     r8, #0
dm_loop:
        lsr     r0, r4, r8
        tst     r0, #1
        beq     dm_next
        movs    r2, #0                  @ r2 = sides joined to the piece
        and     r3, r8, #3
        cmp     r3, #0
        beq     dm_r
        sub     r1, r8, #1
        lsr     r0, r4, r1
        tst     r0, #1
        it      ne
        orrne   r2, r2, #1
dm_r:
        cmp     r3, #3
        beq     dm_t
        add     r1, r8, #1
        lsr     r0, r4, r1
        tst     r0, #1
        it      ne
        orrne   r2, r2, #2
dm_t:
        cmp     r8, #4
        blt     dm_b
        sub     r1, r8, #4
        lsr     r0, r4, r1
        tst     r0, #1
        it      ne
        orrne   r2, r2, #4
dm_b:
        cmp     r8, #12
        bge     dm_draw
        add     r1, r8, #4
        lsr     r0, r4, r1
        tst     r0, #1
        it      ne
        orrne   r2, r2, #8
dm_draw:
        ldr     r1, [r11, #S_VC]
        mla     r0, r3, r1, r5          @ x + cell * column
        lsr     r3, r8, #2
        mla     r1, r3, r1, r6          @ y + cell * row
        mov     r3, r7
        bl      blit_cell
dm_next:
        add     r8, r8, #1
        cmp     r8, #16
        blt     dm_loop
        pop     {r4-r8, pc}

render_well:                            @ Redraw the whole well
        push    {r4-r8, lr}
        ldr     ip, [r11, #S_VP]        @ Background: diagonal lines
        ldrh    r4, [ip, #VT_BGL0]
        ldrh    r5, [ip, #VT_BGL1]
        ldrh    r6, [ip, #VT_BGB0]
        ldrh    r7, [ip, #VT_BGNB]
rw_bg:
        movs    r0, #52
        mla     r0, r4, r0, r10
        add     r0, r6
        rsb     r1, r4, #7
        and     r1, r1, #7
        movs    r2, #1
        lsls    r2, r1
        mvns    r2, r2                  @ Black is a clear bit
        mov     r1, r7
rw_bg_byte:
        strb    r2, [r0], #1
        subs    r1, #1
        bne     rw_bg_byte
        adds    r4, #1
        cmp     r4, r5
        blt     rw_bg

        ldrh    r0, [ip, #VT_CLIP]
        str     r0, [r11, #S_CLIP]
        movs    r4, #0                  @ r4 = row
        movs    r6, #0                  @ r6 = cell index
rw_row:
        movs    r5, #0                  @ r5 = column
rw_cell:
        ldrb    r7, [r11, r6]           @ r7 = piece number
        cmp     r7, #0
        beq     rw_next
        ldr     r0, [r11, #S_SROW]
        cmp     r4, r0
        beq     rw_next                 @ Row being removed
        movs    r2, #0
        cmp     r5, #0
        beq     rw_r
        sub     r0, r6, #1
        ldrb    r0, [r11, r0]
        cmp     r0, r7
        it      eq
        orreq   r2, r2, #1
rw_r:
        cmp     r5, #9
        beq     rw_t
        add     r0, r6, #1
        ldrb    r0, [r11, r0]
        cmp     r0, r7
        it      eq
        orreq   r2, r2, #2
rw_t:
        cmp     r4, #0
        beq     rw_b
        sub     r0, r6, #10
        ldrb    r0, [r11, r0]
        cmp     r0, r7
        it      eq
        orreq   r2, r2, #4
rw_b:
        cmp     r4, #19
        beq     rw_draw
        add     r0, r6, #10
        ldrb    r0, [r11, r0]
        cmp     r0, r7
        it      eq
        orreq   r2, r2, #8
rw_draw:
        ldr     r3, [r11, #S_VC]
        ldr     r0, [r11, #S_CX0]
        mla     r0, r5, r3, r0          @ x
        ldr     r1, [r11, #S_Y0]
        mla     r1, r4, r3, r1          @ y
        ldr     r8, [r11, #S_SROW]
        cmp     r4, r8
        bge     rw_type
        ldr     r8, [r11, #S_SOFF]      @ Rows above a removed row slide
        mul     r8, r8, r3
        add     r1, r1, r8, lsr #4
rw_type:
        add     r3, r6, #200
        ldrb    r3, [r11, r3]
        bl      blit_cell
rw_next:
        adds    r6, #1
        adds    r5, #1
        cmp     r5, #10
        blt     rw_cell
        adds    r4, #1
        cmp     r4, #20
        blt     rw_row

        ldr     r0, [r11, #S_ACT]       @ The falling piece
        cmp     r0, #0
        beq     rw_done
        bl      cur_mask
        ldr     r3, [r11, #S_VC]
        ldr     r1, [r11, #S_PX]
        ldr     r2, [r11, #S_CX0]
        mla     r1, r1, r3, r2
        ldr     r2, [r11, #S_PY]
        mul     r2, r2, r3
        asrs    r2, r2, #4
        ldr     r3, [r11, #S_Y0]
        add     r2, r3
        ldr     r3, [r11, #S_PIECE]
        bl      draw_mask
rw_done:
        pop     {r4-r8, pc}

draw_overlay:                           @ r0 = offset of the box's text:
        push    {r4-r8, lr}             @ line count, then length + chars
        ldr     r4, [r11, #S_DATA]
        add     r4, r0
        ldrb    r8, [r4], #1            @ r8 = number of lines
        ldr     ip, [r11, #S_VP]
        ldrh    r5, [ip, #VT_OVX]
        ldrh    r6, [ip, #VT_OVY]
        ldrh    r7, [ip, #VT_OVW]
        movs    r0, #12                 @ Frame: black, white, black, white
        movs    r1, #14
        mla     r0, r8, r0, r1
        push    {r0}                    @ [sp] = height
        movs    r0, #0
dov_frame:
        push    {r0}
        and     r1, r0, #1
        eor     r1, r1, #1
        str     r1, [r11, #S_COLOR]
        adr     r1, frame_insets
        ldrb    r3, [r1, r0]            @ r3 = inset
        add     r0, r5, r3
        add     r1, r6, r3
        sub     r2, r7, r3, lsl #1
        ldr     ip, [sp, #4]
        sub     r3, ip, r3, lsl #1
        bl      fill_rect
        pop     {r0}
        adds    r0, #1
        cmp     r0, #4
        blt     dov_frame
        pop     {r0}
        adds    r6, #8                  @ First text line
        add     r5, r5, r7, lsr #1      @ Center
dov_line:
        ldrb    r3, [r4], #1            @ Length
        mov     r0, r5
        mov     r1, r6
        mov     r2, r4
        add     r4, r3
        orr     r3, r3, #0x100          @ Scale 1
        bl      draw_text
        adds    r6, #12
        subs    r8, #1
        bne     dov_line
        pop     {r4-r8, pc}
        .align  2
frame_insets:
        .byte   0, 2, 4, 5

char_index:                             @ r0 = character -> r0 = glyph
        cmp     r0, #94                 @ ^ is a mirrored R
        bne     ci_amp
        movs    r0, #40
        bx      lr
ci_amp:
        cmp     r0, #38                 @ &
        bne     ci_sigma
        movs    r0, #41
        bx      lr
ci_sigma:
        cmp     r0, #36                 @ $ is a sigma
        bne     ci_arrow
        movs    r0, #42
        bx      lr
ci_arrow:
        cmp     r0, #33                 @ ! is a down arrow
        bne     ci_letter
        movs    r0, #43
        bx      lr
ci_letter:
        cmp     r0, #65                 @ A-Z from 14
        blt     ci_digit
        subs    r0, #51
        bx      lr
ci_digit:
        cmp     r0, #48                 @ 0-9 from 4
        blt     ci_sign
        subs    r0, #44
        bx      lr
ci_sign:
        cmp     r0, #46                 @ . is 3, - is 2, + is 1, else space
        it      eq
        moveq   r0, #3
        beq     ci_done
        cmp     r0, #45
        it      eq
        moveq   r0, #2
        beq     ci_done
        cmp     r0, #43
        ite     eq
        moveq   r0, #1
        movne   r0, #0
ci_done:
        bx      lr

draw_text:                              @ r0 = center x, r1 = y, r2 = chars,
        push    {r4-r8, lr}             @ r3 = length + 256 * scale
        mov     r4, r2
        and     r5, r3, #255            @ r5 = length
        lsr     r6, r3, #8              @ r6 = scale
        mov     r7, r1
        movs    r1, #6
        mul     r1, r1, r6
        mul     r2, r1, r5
        sub     r2, r6                  @ Width
        sub     r8, r0, r2, lsr #1      @ r8 = x
dt_loop:
        cmp     r5, #0
        beq     dt_done
        ldrb    r0, [r4], #1
        bl      char_index
        mov     r2, r0
        mov     r0, r8
        mov     r1, r7
        mov     r3, r6
        bl      draw_char
        movs    r0, #6
        mla     r8, r0, r6, r8
        subs    r5, #1
        b       dt_loop
dt_done:
        pop     {r4-r8, pc}

draw_char:                              @ r0 = x, r1 = y, r2 = glyph,
        push    {r4-r8, lr}             @ r3 = scale: the 5x9 HP48 font
        sub     sp, #8
        mov     r4, r0
        mov     r5, r1
        ldr     r6, [r11, #S_DATA]
        ldr     r0, =FONT
        add     r6, r0
        movs    r0, #9
        mla     r6, r2, r0, r6          @ r6 = glyph rows
        mov     r7, r3                  @ r7 = scale
        mov     r8, #9                  @ r8 = rows left
dc_row:
        ldrb    r0, [r6], #1
        movs    r2, #0                  @ r2 = row, each pixel widened
        movs    r1, #0                  @ r1 = pixel
        mov     ip, #0                  @ ip = its first bit
        movs    r3, #1
        lsls    r3, r7
        subs    r3, #1                  @ r3 = scale bits
dc_bit:
        lsr     lr, r0, r1
        tst     lr, #1
        itt     ne
        lslne   lr, r3, ip
        orrne   r2, r2, lr
        adds    r1, #1
        add     ip, ip, r7
        cmp     r1, #5
        blt     dc_bit
        str     r2, [sp]
        str     r7, [sp, #4]            @ Repeat the row scale times
dc_line:
        ldr     r2, [sp]
        mov     r0, r4
        mov     r1, r5
        movs    r3, #5
        mul     r3, r3, r7
        bl      put_bits
        adds    r5, #1
        ldr     r0, [sp, #4]
        subs    r0, #1
        str     r0, [sp, #4]
        bne     dc_line
        subs    r8, r8, #1
        bne     dc_row
        add     sp, #8
        pop     {r4-r8, pc}

draw_number:                            @ r0 = x, r1 = y, r2 = value,
        push    {r4-r8, lr}             @ r3 = digits, with leading zeros
        mov     r4, r0
        mov     r5, r1
        mov     r6, r2
        subs    r7, r3, #1
dn_loop:
        movs    r1, #10
        udiv    r8, r6, r1
        mls     r2, r8, r1, r6          @ r2 = last digit
        mov     r6, r8
        adds    r2, #4                  @ Glyph of the digit
        movs    r1, #12
        mla     r0, r7, r1, r4
        mov     r1, r5
        movs    r3, #2                  @ Double size
        bl      draw_char
        subs    r7, #1
        bpl     dn_loop
        pop     {r4-r8, pc}

draw_panels:                            @ Level, lines, score, best, next
        push    {r4, lr}
        movs    r0, #1
        str     r0, [r11, #S_FULL]
        movs    r0, #0
        str     r0, [r11, #S_CLIP]
        ldr     r4, [r11, #S_VP]
        ldrh    r0, [r4, #VT_LVX]
        ldrh    r1, [r4, #VT_LVY]
        ldr     r2, [r11, #S_LEVEL]
        movs    r3, #2
        bl      draw_number
        ldrh    r0, [r4, #VT_LNX]
        ldrh    r1, [r4, #VT_LNY]
        ldr     r2, [r11, #S_LINES]
        movs    r3, #3
        bl      draw_number
        ldrh    r0, [r4, #VT_SCX]
        ldrh    r1, [r4, #VT_SCY]
        ldr     r2, [r11, #S_SCORE]
        movs    r3, #6
        bl      draw_number
        ldrh    r0, [r4, #VT_BEX]
        ldrh    r1, [r4, #VT_BEY]
        ldr     r2, [r11, #S_BEST]
        movs    r3, #6
        bl      draw_number

        movs    r0, #0                  @ Clear the next box
        str     r0, [r11, #S_COLOR]
        ldrh    r0, [r4, #VT_NXX]
        ldrh    r1, [r4, #VT_NXY]
        ldrh    r2, [r4, #VT_NXW]
        ldrh    r3, [r4, #VT_NXH]
        bl      fill_rect

        ldr     r0, [r11, #S_NEXT]      @ Center the next piece in it
        lsls    r1, r0, #2
        bl      piece_mask
        push    {r0}
        bl      mask_extent             @ r0 = columns, r1 = rows,
        ldr     ip, [r11, #S_VC]        @ r2 = first column, r3 = first row
        mul     r0, r0, ip
        mul     r1, r1, ip
        mul     r2, r2, ip
        mul     r3, r3, ip
        ldrh    lr, [r4, #VT_NXCX]      @ x = center - width/2 - offset
        sub     r0, lr, r0, lsr #1
        subs    r0, r0, r2
        ldrh    lr, [r4, #VT_NXCY]
        sub     r1, lr, r1, lsr #1
        subs    r2, r1, r3
        mov     r1, r0
        pop     {r0}
        ldr     r3, [r11, #S_NEXT]
        bl      draw_mask
        pop     {r4, pc}

mask_extent:                            @ r0 = mask -> r0 = columns,
        push    {r4-r7, lr}             @ r1 = rows, r2 = col0, r3 = row0
        movs    r4, #3                  @ r4 = min col, r5 = max col
        movs    r5, #0
        movs    r6, #3                  @ r6 = min row, r7 = max row
        movs    r7, #0
        movs    r1, #0
me_loop:
        lsr     r2, r0, r1
        tst     r2, #1
        beq     me_next
        and     r2, r1, #3
        cmp     r2, r4
        it      lt
        movlt   r4, r2
        cmp     r2, r5
        it      gt
        movgt   r5, r2
        lsrs    r2, r1, #2
        cmp     r2, r6
        it      lt
        movlt   r6, r2
        cmp     r2, r7
        it      gt
        movgt   r7, r2
me_next:
        adds    r1, #1
        cmp     r1, #16
        blt     me_loop
        subs    r0, r5, r4
        adds    r0, #1
        subs    r1, r7, r6
        adds    r1, #1
        mov     r2, r4
        mov     r3, r6
        pop     {r4-r7, pc}

        .ltorg
@ ---- Data generated by gen3.py ----
 .align 2
SPEEDS:
 .word 0x520042,0x7D0066,0xBE009A,0x12700EC,0x1CB016F,0x2B0022D,0x4190354,0x666051F
 .word 0xA3D07F0,0xF5C0CCD
MASKS:
 .word 0x444400F0,0x444400F0,0x660066,0x660066,0x2620072,0x2320270,0x4620360,0x4620360
 .word 0x2640630,0x2640630,0x2260071,0x3220470,0x6220074,0x2230170
TILES:
 .word 0x66CC9933,0x66CC9933,0x552255,0x552255,0xAA55AA55,0xAA55AA55,0x99CC6633,0x99CC6633
 .word 0xFF00AAFF,0xAAFF0055,0xFF4949FF,0x49FF4949,0xAA11AA55,0xAA11AA55
FONT:
 .word 0x0,0x0,0x4000000,0x4041F04,0x0,0x1F000000,0x0,0x0
 .word 0x6060000,0x1911110E,0x11111315,0x406040E,0x4040404,0x110E0E04,0x2040810,0xE1F0101
 .word 0xE101011,0xE111010,0x90A0C08,0x808081F,0x1011F08,0x1010100F,0x20C0E11,0x110F0101
 .word 0x1F0E1111,0x4081010,0x2020202,0x1111110E,0x1111110E,0x11110E0E,0x10101E11,0x110E0608
 .word 0x111F1111,0xF111111,0xF111111,0xF111111,0x101110E,0x11010101,0x11110F0E,0x11111111
 .word 0x11F0F11,0x10F0101,0x1F1F0101,0xF010101,0x1010101,0x101110E,0x11111901,0x1111111E
 .word 0x11111F11,0x40E1111,0x4040404,0x100E0404,0x10101010,0xE111111,0x5091111,0x11090503
 .word 0x1010111,0x1010101,0x1B111F01,0x11151515,0x11111111,0x15151313,0x11111919,0x1111110E
 .word 0x11111111,0x11110F0E,0x1010F11,0x110E0101,0x11111111,0xF160915,0xF111111,0x11110905
 .word 0x101110E,0x1110100E,0x4041F0E,0x4040404,0x11110404,0x11111111,0x110E1111,0x11111111
 .word 0x4040A0A,0x11111111,0x1B151515,0x11111111,0x110A040A,0x11111111,0x4040A11,0x1F040404
 .word 0x4080811,0x1F110202,0x1111111E,0x1112141E,0x5050211,0x9150205,0x1F001609,0x2040201
 .word 0x1F01,0xE1F1F00,0x40E
VIEW_N:
 .hword 0,11,73,10,4,4,230,27,14,76,60,104,23,30,17,88,205,100,205,152,200,22,80,50,240,47
 .hword K_4,K_6,K_8,K_UP,K_5,K_2,K_DOWN
 .hword PRIMS_N, TEXTS_N, 0
VIEW_R:
 .hword 1,16,40,72,72,40,200,9,40,50,170,140,190,17,184,47,88,17,88,47,8,18,68,47,42,42
 .hword K_7,K_1,K_4,K_4,K_NONE,K_DOWN,K_DOWN
 .hword PRIMS_R, TEXTS_R, 0
PRIMS_N:
 .word 0x0,0xF00190,0x60002,0x380006,0x20034,0x3E0006,0x340038,0x60002
 .word 0x380076,0x20074,0x40042,0xE80002,0x460001,0x20004,0x100E4,0x400B8
 .word 0xE40002,0xBC0001,0x20004,0x100E8,0xE60046,0x20074,0x420001,0x7C00EA
 .word 0x10002,0x600C2,0x46005C,0xC20002,0x5C0050,0x20030,0x8400C2,0x30005C
 .word 0x1220002,0x680006,0x200AE,0xB800C2,0x3200C8,0x12C0002,0x20016,0x30200
 .word 0xE0159,0x6010006,0x1350003,0x30092,0x30300,0x0,0x0,0xFF
TEXTS_N:
 .word 0xB0022,0x454C0501,0x4C4556,0x430022,0x494C0501,0x53454E,0x7C0022,0x20340301
 .word 0x220036,0x4010086,0x45564F4D,0x920022,0x20380301,0x220035,0x401009C,0x4E525554
 .word 0xA80022,0x320101,0xB20022,0x4F530401,0x225446,0x50100BE,0x45544E45,0x220052
 .word 0x40100C8,0x504F5244,0xD40022,0x202E0601,0x57454956,0xDE0022,0x58450401,0xF05449
 .word 0x401000A,0x5458454E,0x5500F0,0x43530501,0x45524F,0x8900F0,0x45420401,0x1565453
 .word 0xB010046,0x564F5250,0x44454449,0x4F5420,0x520156,0x4F590601,0x59422055,0x640156
 .word 0x45470C01,0x56205952,0x45535345,0x1564552,0xD010070,0x4C432026,0x45445541,0x444F4320
 .word 0x1260045,0x60400BF,0x5E544554,0xFFFF5349
PRIMS_R:
 .word 0x0,0x19000F0,0x40002,0x4C0004,0x20041,0x40052,0x410052,0xA60002
 .word 0x460004,0x20041,0x460022,0x1480002,0x260001,0x20046,0x10144,0x4600C8
 .word 0x1440002,0xCC0001,0x20046,0x10148,0x1880026,0x200A4,0x220001,0xAC018C
 .word 0x10002,0x480004,0x144001D,0xD20002,0x1A0048,0x20144,0x0,0x0
 .word 0xFF
TEXTS_R:
 .word 0x7002A,0x454E0401,0x7B5458,0x5010007,0x524F4353,0x7B0045,0x4010025,0x54534542
 .word 0x700C9,0x454C0501,0x4C4556,0x2500C9,0x494C0501,0x53454E,0x500012,0x20370301
 .word 0x120031,0x401005A,0x45564F4D,0x6A0012,0x340101,0x740012,0x55540401,0x124E52
 .word 0x1010084,0x120021,0x401008E,0x54464F53,0x9E0012,0x4E450301,0x120054,0x40100A8
 .word 0x504F5244,0xB30012,0x2E0101,0xC20012,0x49560401,0x125745,0x40100D2,0x54495845
 .word 0xDC0012,0x55510401,0xDF5449,0x1030064,0xDF0054,0x1030090,0xDF0045,0x10300BC
 .word 0xDF0054,0x10300E8,0xDF005E,0x1030114,0xDF0049,0x1030140,0xFFFF0053
OV_START:
 .word 0x45540608,0x53495254,0x4F52500F,0x45444956,0x4F542044,0x554F5920,0x2059420F,0x59524547
 .word 0x53455620,0x45524553,0x4320260D,0x4455414C,0x4F432045,0x9004544,0x202D202B,0x4556454C
 .word 0x202E064C,0x57454956,0x544E450B,0x53205245,0x54524154
OV_OVER:
 .word 0x41470904,0x4F20454D,0x524556,0x544E450B,0x41205245,0x4E494147,0x49584509,0x55512054
 .word 0x5449
OV_PAUSE:
 .word 0x41500603,0x44455355,0x4E410700,0x454B2059,0x59
 .align 2
