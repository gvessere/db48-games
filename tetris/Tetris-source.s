@ TETRIS for DB50x, provided to you by Gery Vessere & Claude Code.
@ Smooth Tetris in native ARM code,
@ after HPTris on the HP48. Two views: upright, or turned 90 degrees
@ (screen on the left, keys on the right). Press . to switch at any time.
@ Load: "TETRIS.TXT" RCL ASM 'TETRIS' STO   Run: TETRIS
@ Keys can be changed for each view on the setup screen (F1 before a
@ game). Upright: 4 6 move, 8 or up rotate right, 7 or 5 rotate left,
@ 9 rotate 180, 2 or down soft drop. Turned: 7 1 move, 4 rotate right,
@ 5 rotate left, 2 rotate 180, down soft drop. Both: ENTER or 0 hard
@ drop, . view, R/S pause, EXIT quit, + - start level.
@ Rotation: SRS (Tetris Guideline, with wall kicks and SRS+ 180 kicks) or
@ Classic (NES); IRS: hold a rotate key as a piece appears to turn it.
@ Settings and best score: variable TetrisCfg, saved when you quit.
@ Needs the special build of DB48x with the built-in assembler:
@ https://github.com/gvessere/db48x/tree/built-in-assembler
@ Storing a variable can move this code, so the only STO is the very last
@ thing it does (a tail call to Evaluate). DM32/DM42n; DM42: DMCP = 0x08000201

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
        K_BSP   = 17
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
        VT_HX   = 70            @ Key help: center x, first line,
        VT_HY   = 72
        VT_HMOD = 74            @ 1 line or 2 lines per key, and
        VT_HSTP = 76            @ the spacing of entries
        VT_SIZE = 80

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
        S_KUP   = 548           @ 48 halfwords: ms each key has been up
        S_KACT  = 644           @ 48 bytes: 1 once a press was acted on
        S_KEYS  = 692           @ 2 x 14 bytes: keys per view, 2 per action
        S_RS    = 720           @ Rotation system: 0 SRS, 1 Classic
        S_IRS   = 724           @ 1: initial rotation on
        S_SEL   = 728           @ Line selected on the setup screen
        S_KICKY = 732           @ Row tried by a wall kick
        S_MUTE  = 736           @ 1: no music on the start screen
        S_MPOS  = 740           @ Next note of the music
        S_MNEXT = 744           @ Time to start it (ms)
        S_MOFF  = 748           @ Time to silence the current note
        STATE   = 752

        @ Actions, in the order of the key table
        A_LEFT  = 0
        A_RIGHT = 1
        A_CW    = 2
        A_CCW   = 3
        A_180   = 4
        A_SOFT  = 5
        A_HARD  = 6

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
        bl      default_keys
        bl      load_cfg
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
        movs    r0, #0
        str     r0, [r11, #S_MPOS]      @ Music from the start
        bl      draw_panels

ready:
        bl      render_well
        ldr     r0, =OV_START
        bl      draw_overlay
        bl      refresh
        bl      music_key               @ Wait for a key, playing the theme
        cmp     r0, #K_EXIT
        beq     quit
        cmp     r0, #K_ENTER
        beq     play
        cmp     r0, #K_DOT
        bne     ready_setup
        bl      toggle_view
        b       ready
ready_setup:
        cmp     r0, #K_F1
        bne     ready_up
        bl      setup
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
        bl      keys_reset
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
        mov     r0, r4
        bl      input
        cmp     r0, #1
        beq     quit
        cmp     r0, #2
        beq     game_over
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
        movs    r4, #6                  @ Push the settings, last first:
quit_push:                              @ 7 words of keys,
        addw    r0, r11, #S_KEYS
        ldr     r0, [r0, r4, lsl #2]
        rpl     PushInteger             @ Adds a temporary: the code stays put
        cmp     r0, #0
        bne     quit_error
        subs    r4, #1
        bpl     quit_push
        ldr     r0, [r11, #S_IRS]       @ the options,
        ldr     r1, [r11, #S_RS]
        orr     r0, r1, r0, lsl #1
        ldr     r1, [r11, #S_MUTE]
        orr     r0, r0, r1, lsl #2
        rpl     PushInteger
        cmp     r0, #0
        bne     quit_error
        ldr     r0, [r11, #S_BEST]      @ and the best score
        rpl     PushInteger
        cmp     r0, #0
        bne     quit_error
        adr     r0, src_cfgsave         @ Make them a list in TetrisCfg
        movs    r1, #41                 @ Length of src_cfgsave
        ldr     ip, [r9, #Evaluate]
        add     sp, sp, #STATE
        pop     {r4-r11, lr}
        bx      ip                      @ STO moves this code: Evaluate returns
quit_error:                             @ straight to the firmware
        add     sp, sp, #STATE
        pop     {r4-r11, pc}
        .align  2
src_cfgsave:
        .ascii  "{ } 1 9 START SWAP + NEXT 'TetrisCfg' STO"
        .align  2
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

clear_screen:                           @ The whole screen white
        mov     r0, r10
        movs    r1, #240
        mvn     r2, #0
cs_line:
        movs    r3, #50
        mov     ip, r0
cs_byte:
        strb    r2, [ip], #1
        subs    r3, #1
        bne     cs_byte
        adds    r0, #52
        subs    r1, #1
        bne     cs_line
        bx      lr

draw_background:                        @ The screen layout of this view
        push    {r4-r7, lr}
        bl      clear_screen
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
        bl      draw_keyhelp
        pop     {r4-r7, pc}

@ ---------------------------------------------------------------------------
@   Keys
@ ---------------------------------------------------------------------------
handle_key:                             @ r0 = key pressed -> r0 = 0 go on,
        push    {r4, r5, lr}            @ 1 quit, 2 game over
        mov     r4, r0
        bl      key_action
        cmp     r0, #0
        blt     hk_fixed
        cmp     r0, #A_LEFT
        beq     hk_left
        cmp     r0, #A_RIGHT
        beq     hk_right
        cmp     r0, #A_CW
        beq     hk_cw
        cmp     r0, #A_CCW
        beq     hk_ccw
        cmp     r0, #A_180
        beq     hk_180
        cmp     r0, #A_HARD
        beq     hk_hard
        b       hk_ok                   @ Soft drop works while held
hk_left:
        mvn     r0, #0
        b       hk_shift
hk_right:
        movs    r0, #1
hk_shift:
        bl      try_shift
        movs    r0, #170                @ Delay before auto-repeat
        str     r0, [r11, #S_DAS]
        b       hk_ok
hk_cw:
        movs    r0, #1
        b       hk_turn
hk_ccw:
        movs    r0, #3
        b       hk_turn
hk_180:
        movs    r0, #2
hk_turn:
        bl      try_rotate
        b       hk_ok
hk_hard:
        bl      hard_drop
        bl      lock_piece
        pop     {r4, r5, pc}
hk_fixed:                               @ Keys that cannot be changed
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
        bl      keys_reset              @ The key that resumed does nothing
        movs    r0, #1
        str     r0, [r11, #S_FULL]
        ldr     r3, =CURRENT_MS
        blx     r3
        str     r0, [r11, #S_LAST]
hk_ok:
        movs    r0, #0
        pop     {r4, r5, pc}

key_action:                             @ r0 = key -> r0 = action, or -1
        cmp     r0, #0
        ble     ka_none
        ldr     r1, [r11, #S_VIEW]
        movs    r2, #14
        mul     r1, r1, r2
        addw    r1, r1, #S_KEYS
        add     r1, r11                 @ r1 = this view's key table
        movs    r2, #0
ka_loop:
        ldrb    r3, [r1, r2]
        cmp     r3, r0
        beq     ka_found
        adds    r2, #1
        cmp     r2, #14
        blt     ka_loop
ka_none:
        mvn     r0, #0
        bx      lr
ka_found:
        lsrs    r0, r2, #1              @ Two keys per action
        bx      lr

input:                                  @ r0 = elapsed ms -> r0 = 0 go on,
        push    {r4-r8, lr}             @ 1 quit, 2 game over
        mov     r4, r0                  @ Each press acts once, whether the
        addw    r5, r11, #S_KACT        @ key buffer or the scan of the keys
        addw    r6, r11, #S_KUP         @ held sees it first. A key counts as
in_queue:                               @ released after 30 ms up, so a scan
        ldr     r3, =KEY_EMPTY          @ that misses a held key now and then
        blx     r3                      @ does not make it act again
        cmp     r0, #0
        bne     in_scan
        ldr     r3, =KEY_POP
        blx     r3
        cmp     r0, #0                  @ 0 is a release
        ble     in_queue
        cmp     r0, #48
        bhs     in_queue
        ldrb    r1, [r5, r0]
        cmp     r1, #0
        bne     in_queue                @ Already acted on
        bl      in_press
        cmp     r0, #0
        bne     in_ret
        b       in_queue
in_scan:
        movs    r0, #0
        str     r0, [r11, #S_K1]
        str     r0, [r11, #S_K2]
        add     r0, r11, #S_K1
        add     r1, r11, #S_K2
        ldr     r3, =READ_KEY
        blx     r3
        movs    r7, #1                  @ r7 = key
in_key:
        ldr     r0, [r11, #S_K1]
        cmp     r0, r7
        beq     in_down
        ldr     r0, [r11, #S_K2]
        cmp     r0, r7
        beq     in_down
        ldrh    r0, [r6, r7, lsl #1]    @ Up: count the time
        add     r0, r4
        movw    r1, #60000
        cmp     r0, r1
        bls     in_up_store
        mov     r0, r1
in_up_store:
        strh    r0, [r6, r7, lsl #1]
        cmp     r0, #30
        blo     in_next
        movs    r0, #0                  @ Released: the next press counts
        strb    r0, [r5, r7]
        b       in_next
in_down:
        movs    r0, #0
        strh    r0, [r6, r7, lsl #1]
        ldrb    r0, [r5, r7]
        cmp     r0, #0
        bne     in_next
        mov     r0, r7                  @ A press the buffer did not report
        bl      in_press
        cmp     r0, #0
        bne     in_ret
in_next:
        adds    r7, #1
        cmp     r7, #48
        blt     in_key
        mov     r0, r4
        bl      in_held
        movs    r0, #0
in_ret:
        pop     {r4-r8, pc}

in_press:                               @ r0 = key: mark it, then act
        push    {r4, lr}
        addw    r1, r11, #S_KACT
        movs    r2, #1
        strb    r2, [r1, r0]
        addw    r1, r11, #S_KUP
        movs    r2, #0
        strh    r2, [r1, r0, lsl #1]
        bl      handle_key
        pop     {r4, pc}

in_held:                                @ r0 = elapsed ms. Auto-repeat and
        push    {r4-r6, lr}             @ soft drop from the keys held now
        mov     r4, r0
        movs    r5, #0                  @ r5 = direction
        movs    r6, #0                  @ r6 = soft drop
        ldr     r0, [r11, #S_K1]
        bl      key_action
        bl      ih_add
        ldr     r0, [r11, #S_K2]
        bl      key_action
        bl      ih_add
        str     r6, [r11, #S_SOFT]
        cmp     r5, #0
        beq     ih_done
        ldr     r6, [r11, #S_DAS]
        subs    r6, r6, r4
ih_repeat:
        cmp     r6, #0
        bgt     ih_store
        mov     r0, r5
        bl      try_shift
        adds    r6, #40                 @ Auto-repeat every 40 ms
        b       ih_repeat
ih_store:
        str     r6, [r11, #S_DAS]
ih_done:
        pop     {r4-r6, pc}
ih_add:                                 @ r0 = action of a held key; adds
        cmp     r0, #A_LEFT             @ to r5 (direction) and r6 (soft)
        it      eq
        subeq   r5, #1
        cmp     r0, #A_RIGHT
        it      eq
        addeq   r5, #1
        cmp     r0, #A_SOFT
        it      eq
        moveq   r6, #1
        bx      lr

keys_reset:                             @ Every key must be released before
        addw    r0, r11, #S_KACT        @ it acts: keys still held from the
        addw    r1, r11, #S_KUP         @ start screen or the pause do nothing
        movs    r2, #48
        movs    r3, #1
        mov     ip, #0
kr_loop:
        strb    r3, [r0], #1
        strh    ip, [r1], #2
        subs    r2, #1
        bne     kr_loop
        str     ip, [r11, #S_K1]
        str     ip, [r11, #S_K2]
        bx      lr

music_key:                              @ -> r0 = next key pressed, playing
        push    {r4-r6, lr}             @ the Tetris theme meanwhile
        ldr     r0, [r11, #S_MUTE]
        cmp     r0, #0
        beq     mk_start
        bl      wait_key
        pop     {r4-r6, pc}
mk_start:
        ldr     r3, =CURRENT_MS         @ Resume the tune at S_MPOS now
        blx     r3
        str     r0, [r11, #S_MNEXT]
        add     r0, r0, #0x10000000     @ Nothing to silence yet
        str     r0, [r11, #S_MOFF]
mk_loop:
        ldr     r3, =KEY_EMPTY
        blx     r3
        cmp     r0, #0
        bne     mk_time
        ldr     r3, =KEY_POP
        blx     r3
        cmp     r0, #0
        ble     mk_loop                 @ A key release
        mov     r4, r0
        ldr     r3, =BUZZER_OFF
        blx     r3
        mov     r0, r4
        pop     {r4-r6, pc}
mk_time:
        ldr     r3, =CURRENT_MS
        blx     r3
        mov     r4, r0                  @ r4 = now
        ldr     r1, [r11, #S_MOFF]      @ End of the note: a short silence
        subs    r1, r4, r1              @ before the next one
        bmi     mk_next
        add     r0, r4, #0x10000000
        str     r0, [r11, #S_MOFF]
        ldr     r3, =BUZZER_OFF
        blx     r3
mk_next:
        ldr     r1, [r11, #S_MNEXT]
        subs    r1, r4, r1
        bmi     mk_wait
        ldr     r0, [r11, #S_DATA]      @ Time for the next note
        ldr     r1, =MUSIC
        add     r0, r1
        ldr     r5, [r11, #S_MPOS]
        add     r0, r0, r5, lsl #2
        ldrh    r6, [r0, #2]            @ r6 = length in ms
        cmp     r6, #0
        bne     mk_note
        str     r6, [r11, #S_MPOS]      @ End of the tune: again
        b       mk_next
mk_note:
        ldrh    r0, [r0]                @ r0 = frequency in Hz, 0 for rest
        adds    r5, #1
        str     r5, [r11, #S_MPOS]
        ldr     r1, [r11, #S_MNEXT]
        add     r1, r6
        str     r1, [r11, #S_MNEXT]
        subs    r1, #25                 @ Silent for the last 25 ms
        str     r1, [r11, #S_MOFF]
        cmp     r0, #0
        beq     mk_rest
        movw    r1, #1000               @ The buzzer wants mHz
        mul     r0, r0, r1
        ldr     r3, =BUZZER_ON
        blx     r3
        b       mk_wait
mk_rest:
        ldr     r3, =BUZZER_OFF
        blx     r3
mk_wait:
        movs    r0, #5
        ldr     r3, =SYS_DELAY
        blx     r3
        b       mk_loop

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
        ldr     r0, [r11, #S_RS]        @ 28 shapes per rotation system
        movs    r2, #28
        mla     r1, r0, r2, r1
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

try_rotate:                             @ r0 = 1 right, 3 left, 2 half turn
        push    {r4-r8, lr}             @ -> r0 = 1 if it turned
        mov     r8, r0
        ldr     r1, [r11, #S_ROT]
        add     r4, r1, r0
        and     r4, r4, #3              @ r4 = new rotation
        ldr     r0, [r11, #S_PIECE]
        add     r1, r4, r0, lsl #2
        bl      piece_mask
        mov     r5, r0                  @ r5 = new shape
        ldr     r0, [r11, #S_RS]        @ Classic: no kicks
        cmp     r0, #0
        bne     tr_classic
        ldr     r6, [r11, #S_DATA]
        ldr     r1, [r11, #S_ROT]       @ r1 = starting state
        cmp     r8, #2
        bne     tr_quarter
        ldr     r0, =KICK180            @ SRS+ half turn: 6 positions
        add     r6, r0
        movs    r0, #12
        mla     r6, r1, r0, r6
        movs    r7, #6
        b       tr_loop
tr_quarter:
        ldr     r0, =KICKS              @ SRS: 5 positions, I has its own
        add     r6, r0
        ldr     r0, [r11, #S_PIECE]
        cmp     r0, #0
        ite     eq
        moveq   r0, #4
        movne   r0, #0
        add     r0, r1                  @ 4 * class + state
        lsls    r0, r0, #1
        cmp     r8, #3
        it      eq
        addeq   r0, #1                  @ then right or left
        movs    r1, #10
        mla     r6, r0, r1, r6
        movs    r7, #5
        b       tr_loop
tr_classic:
        adr     r6, kick_none
        movs    r7, #1
tr_loop:
        ldrsb   r1, [r6], #1            @ Columns to the right
        ldrsb   r2, [r6], #1            @ Rows down
        ldr     r0, [r11, #S_PX]
        add     r1, r0
        str     r1, [r11, #S_KICK]
        ldr     r0, [r11, #S_PY]
        add     r2, r0, r2, lsl #4      @ 16 units per row
        str     r2, [r11, #S_KICKY]
        mov     r0, r5
        bl      fits
        cmp     r0, #0
        bne     tr_ok
        subs    r7, #1
        bne     tr_loop
        movs    r0, #0
        pop     {r4-r8, pc}
tr_ok:
        str     r4, [r11, #S_ROT]
        ldr     r0, [r11, #S_KICK]
        str     r0, [r11, #S_PX]
        ldr     r0, [r11, #S_KICKY]
        str     r0, [r11, #S_PY]
        movs    r0, #0
        str     r0, [r11, #S_LOCK]
        movs    r0, #1
        pop     {r4-r8, pc}
        .align  2
kick_none:
        .byte   0, 0, 0, 0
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
        ldr     r0, [r11, #S_RS]        @ Just above the well: SRS pieces
        cmp     r0, #0                  @ sit in rows 0-1 of their box,
        ite     eq                      @ Classic ones in rows 1-2
        mvneq   r0, #2 * CELL - 1
        mvnne   r0, #3 * CELL - 1
        str     r0, [r11, #S_PY]
        movs    r0, #1
        str     r0, [r11, #S_ACT]
        ldr     r0, [r11, #S_IRS]       @ IRS: a rotate key held now turns
        cmp     r0, #0                  @ the new piece before it falls
        beq     sp_done
        ldr     r0, [r11, #S_K1]
        bl      irs_turn
        cmp     r0, #0
        bne     sp_turn
        ldr     r0, [r11, #S_K2]
        bl      irs_turn
        cmp     r0, #0
        beq     sp_done
sp_turn:
        bl      try_rotate
sp_done:
        pop     {r4, pc}

irs_turn:                               @ r0 = key held -> r0 = turn or 0
        push    {r4, lr}
        bl      key_action
        cmp     r0, #A_CW
        beq     it_cw
        cmp     r0, #A_CCW
        beq     it_ccw
        cmp     r0, #A_180
        beq     it_180
        movs    r0, #0
        pop     {r4, pc}
it_cw:
        movs    r0, #1
        pop     {r4, pc}
it_ccw:
        movs    r0, #3
        pop     {r4, pc}
it_180:
        movs    r0, #2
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

default_keys:                           @ Keys and options before any saved
        push    {r4, lr}                @ settings are read
        ldr     r0, [r11, #S_DATA]
        ldr     r1, =DEFKEYS
        add     r0, r1
        addw    r1, r11, #S_KEYS
        movs    r2, #28
dk_loop:
        ldrb    r3, [r0], #1
        strb    r3, [r1], #1
        subs    r2, #1
        bne     dk_loop
        movs    r0, #0
        str     r0, [r11, #S_RS]
        movs    r0, #1
        str     r0, [r11, #S_IRS]
        pop     {r4, pc}

load_cfg:                               @ TetrisCfg: best score, options,
        push    {r4-r6, lr}             @ then 7 words of keys
        sub     sp, #40
        rpl     Depth
        mov     r4, r0
        adr     r0, src_cfgload
        movs    r1, #45                 @ Length of src_cfgload
        rpl     Evaluate
        cmp     r0, #0
        bne     lc_done
        rpl     Depth
        cmp     r0, r4
        ble     lc_done
        mov     r0, sp
        rpl     PopInteger              @ Number of items
        cmp     r0, #0
        bne     lc_done
        ldr     r5, [sp]
        cmp     r5, #9
        bne     lc_discard
        movs    r6, #8                  @ Items come off last first
lc_pop:
        add     r0, sp, r6, lsl #2
        rpl     PopInteger
        cmp     r0, #0
        bne     lc_done
        subs    r6, #1
        bpl     lc_pop
        ldr     r0, [sp]                @ Best score
        cmp     r0, #0
        blt     lc_opts
        str     r0, [r11, #S_BEST]
        str     r0, [r11, #S_LBEST]
lc_opts:
        ldr     r0, [sp, #4]            @ Options
        and     r1, r0, #1
        str     r1, [r11, #S_RS]
        lsrs    r0, r0, #1
        and     r1, r0, #1
        str     r1, [r11, #S_IRS]
        lsrs    r0, r0, #1              @ Bit 2: music off
        and     r0, r0, #1
        str     r0, [r11, #S_MUTE]
        add     r0, sp, #8              @ Keys, 28 bytes
        addw    r1, r11, #S_KEYS
        movs    r2, #28
lc_keys:
        ldrb    r3, [r0], #1
        cmp     r3, #48
        it      hs
        movhs   r3, #0
        strb    r3, [r1], #1
        subs    r2, #1
        bne     lc_keys
        b       lc_done
lc_discard:                             @ Not ours: drop what came out
        cmp     r5, #0
        ble     lc_done
        mov     r0, sp
        rpl     PopInteger
        cmp     r0, #0
        bne     lc_done
        subs    r5, #1
        b       lc_discard
lc_done:
        add     sp, #40
        pop     {r4-r6, pc}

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
src_cfgload:
        .ascii  "IFERR 'TetrisCfg' RCL FromObj THEN DROP 0 END"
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
        bne     ci_more
        movs    r0, #43
        bx      lr
ci_more:
        cmp     r0, #62                 @ >
        bne     ci_less
        movs    r0, #44
        bx      lr
ci_less:
        cmp     r0, #60                 @ <
        bne     ci_letter
        movs    r0, #45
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

@ ---------------------------------------------------------------------------
@   Setup screen: keys for the current view, rotation system, IRS
@ ---------------------------------------------------------------------------
setup:
        push    {r4-r6, lr}
        movs    r0, #0
        str     r0, [r11, #S_SEL]
su_draw:
        bl      draw_setup
        bl      refresh
su_key:
        bl      wait_key
        cmp     r0, #K_EXIT
        beq     su_exit
        cmp     r0, #K_UP
        bne     su_down
        ldr     r1, [r11, #S_SEL]
        adds    r1, #9                  @ Up: one line back, wrapping
        b       su_sel
su_down:
        cmp     r0, #K_DOWN
        bne     su_view
        ldr     r1, [r11, #S_SEL]
        adds    r1, #1
su_sel:
        movs    r2, #10
        udiv    r3, r1, r2
        mls     r1, r3, r2, r1
        str     r1, [r11, #S_SEL]
        b       su_draw
su_view:
        cmp     r0, #K_DOT              @ The other view's keys
        bne     su_enter
        bl      toggle_view
        b       su_draw
su_enter:
        cmp     r0, #K_ENTER
        bne     su_bsp
        ldr     r1, [r11, #S_SEL]
        cmp     r1, #7
        bne     su_enter_irs
        ldr     r0, [r11, #S_RS]        @ SRS or Classic
        eor     r0, r0, #1
        str     r0, [r11, #S_RS]
        b       su_draw
su_enter_irs:
        cmp     r1, #8
        bne     su_enter_mus
        ldr     r0, [r11, #S_IRS]       @ IRS on or off
        eor     r0, r0, #1
        str     r0, [r11, #S_IRS]
        b       su_draw
su_enter_mus:
        cmp     r1, #9
        bne     su_bind
        ldr     r0, [r11, #S_MUTE]      @ Music on or off
        eor     r0, r0, #1
        str     r0, [r11, #S_MUTE]
        b       su_draw
su_bind:
        movs    r0, #11                 @ First key for the action
        bl      draw_prompt
        bl      wait_key
        bl      fixed_key
        beq     su_draw                 @ EXIT, . and R/S cannot be used
        mov     r4, r0
        bl      unbind                  @ A key does one thing only
        bl      sel_slot
        strb    r4, [r0]
        bl      draw_setup
        movs    r0, #13                 @ Second key, or none
        bl      draw_prompt
        bl      wait_key
        cmp     r0, #K_BSP
        beq     su_none
        bl      fixed_key
        beq     su_draw
        mov     r4, r0
        bl      sel_slot
        ldrb    r1, [r0]
        cmp     r1, r4                  @ Same key twice: just one
        beq     su_draw
        mov     r0, r4
        bl      unbind
        bl      sel_slot
        strb    r4, [r0, #1]
        b       su_draw
su_none:
        bl      sel_slot
        movs    r1, #0
        strb    r1, [r0, #1]
        b       su_draw
su_bsp:
        cmp     r0, #K_BSP              @ Clear both keys of the line
        bne     su_key
        ldr     r1, [r11, #S_SEL]
        cmp     r1, #7
        bge     su_key
        bl      sel_slot
        movs    r1, #0
        strb    r1, [r0]
        strb    r1, [r0, #1]
        b       su_draw
su_exit:
        ldr     r0, [r11, #S_VIEW]
        bl      set_view
        pop     {r4-r6, pc}

fixed_key:                              @ r0 = key: Z set for EXIT, . or R/S
        cmp     r0, #K_EXIT
        it      ne
        cmpne   r0, #K_DOT
        it      ne
        cmpne   r0, #K_RUN
        bx      lr

view_keys:                              @ -> r0 = this view's key table
        ldr     r0, [r11, #S_VIEW]
        movs    r1, #14
        mul     r0, r0, r1
        addw    r0, r0, #S_KEYS
        add     r0, r11
        bx      lr

sel_slot:                               @ -> r0 = keys of the selected line
        push    {r4, lr}
        bl      view_keys
        ldr     r1, [r11, #S_SEL]
        add     r0, r0, r1, lsl #1
        pop     {r4, pc}

unbind:                                 @ r0 = key: remove it everywhere in
        push    {r4, lr}                @ this view
        mov     r4, r0
        bl      view_keys
        movs    r1, #0
        movs    r3, #0
ub_loop:
        ldrb    r2, [r0, r1]
        cmp     r2, r4
        it      eq
        strbeq  r3, [r0, r1]
        adds    r1, #1
        cmp     r1, #14
        blt     ub_loop
        pop     {r4, pc}

screen_wh:                              @ -> r0 = width, r1 = height
        ldr     r1, [r11, #S_ROTV]      @ as the player sees the screen
        cmp     r1, #0
        itete   eq
        movweq  r0, #400
        movne   r0, #240
        moveq   r1, #240
        movwne  r1, #400
        bx      lr

nth_rec:                                @ r0 = offset of a string list,
        ldr     r2, [r11, #S_DATA]      @ r1 = n -> r0 = address of string n
        add     r0, r2                  @ (a length byte, then characters)
nr_loop:
        cmp     r1, #0
        beq     nr_done
        ldrb    r2, [r0]
        add     r0, r2
        adds    r0, #1
        subs    r1, #1
        b       nr_loop
nr_done:
        bx      lr

text_rec:                               @ r0 = center x, r1 = y, r2 = string
        ldrb    r3, [r2], #1
        orr     r3, r3, #0x100
        b       draw_text

key_name:                               @ r0 = key -> r0 = name, r1 = length
        ldr     r1, [r11, #S_DATA]
        ldr     r2, =KEYNAMES
        add     r1, r2
        add     r0, r1, r0, lsl #2
        movs    r1, #4
kn_trim:
        cmp     r1, #0
        beq     kn_done
        add     r3, r0, r1
        ldrb    r2, [r3, #-1]
        cmp     r2, #32
        bne     kn_done
        subs    r1, #1
        b       kn_trim
kn_done:
        bx      lr

draw_name:                              @ r0 = center x, r1 = y, r2 = key
        push    {r4, r5, lr}
        mov     r4, r0
        mov     r5, r1
        mov     r0, r2
        bl      key_name
        cmp     r1, #0
        bne     dnm_text
        adr     r0, dash_char           @ No key
        movs    r1, #1
dnm_text:
        mov     r2, r0
        orr     r3, r1, #0x100
        mov     r0, r4
        mov     r1, r5
        bl      draw_text
        pop     {r4, r5, pc}
        .align  2
dash_char:
        .byte   45, 0, 0, 0

draw_setup:                             @ The whole setup screen
        push    {r4-r8, lr}
        bl      clear_screen
        movs    r0, #0
        str     r0, [r11, #S_CLIP]
        bl      screen_wh
        mov     r4, r0                  @ r4 = width
        mov     r5, r1                  @ r5 = height
        ldr     r0, =SET_TEXT           @ Title: which view
        ldr     r1, [r11, #S_VIEW]
        bl      nth_rec
        mov     r2, r0
        lsrs    r0, r4, #1
        movs    r1, #8
        bl      text_rec
        movs    r6, #0                  @ r6 = line
ds_row:
        movs    r0, #15
        movs    r1, #30
        mla     r7, r6, r0, r1          @ r7 = y
        ldr     r0, =SET_LABELS
        mov     r1, r6
        bl      nth_rec
        mov     r2, r0
        movs    r1, #5
        udiv    r0, r4, r1              @ Label at 1/5 of the width
        mov     r1, r7
        bl      text_rec
        ldr     r0, [r11, #S_SEL]       @ Marker on the selected line
        cmp     r0, r6
        bne     ds_vals
        movs    r0, #4
        mov     r1, r7
        movs    r2, #44
        movs    r3, #1
        bl      draw_char
ds_vals:
        cmp     r6, #7
        bge     ds_opt
        bl      view_keys               @ Two keys at 3/5 and 4/5
        add     r8, r0, r6, lsl #1
        movs    r1, #3
        mul     r0, r4, r1
        movs    r1, #5
        udiv    r0, r0, r1
        mov     r1, r7
        ldrb    r2, [r8]
        bl      draw_name
        lsls    r0, r4, #2
        movs    r1, #5
        udiv    r0, r0, r1
        mov     r1, r7
        ldrb    r2, [r8, #1]
        bl      draw_name
        b       ds_next
ds_opt:
        cmp     r6, #7
        bne     ds_irs
        ldr     r1, [r11, #S_RS]        @ SRS or CLASSIC
        adds    r1, #2
        b       ds_val
ds_irs:
        cmp     r6, #8
        bne     ds_mus
        ldr     r1, [r11, #S_IRS]       @ ON or OFF
        eor     r1, r1, #1
        adds    r1, #4
        b       ds_val
ds_mus:
        ldr     r1, [r11, #S_MUTE]      @ ON or OFF
        adds    r1, #4
ds_val:
        ldr     r0, =SET_TEXT
        bl      nth_rec
        mov     r2, r0
        movs    r1, #3
        mul     r0, r4, r1
        movs    r1, #5
        udiv    r0, r0, r1
        mov     r1, r7
        bl      text_rec
ds_next:
        adds    r6, #1
        cmp     r6, #10
        blt     ds_row
        movs    r6, #0                  @ Help at the bottom
ds_help:
        ldr     r0, =SET_TEXT
        adds    r1, r6, #6
        bl      nth_rec
        mov     r2, r0
        lsrs    r0, r4, #1
        sub     r1, r5, #62
        movs    r3, #12
        mla     r1, r6, r3, r1
        bl      text_rec
        adds    r6, #1
        cmp     r6, #5
        blt     ds_help
        pop     {r4-r8, pc}

draw_prompt:                            @ r0 = first of two help strings
        push    {r4-r6, lr}             @ shown in place of the help
        mov     r6, r0
        bl      screen_wh
        mov     r4, r0
        mov     r5, r1
        movs    r0, #0
        str     r0, [r11, #S_COLOR]
        movs    r0, #3
        sub     r1, r5, #64
        sub     r2, r4, #6
        movs    r3, #60
        bl      fill_rect
        ldr     r0, =SET_TEXT
        mov     r1, r6
        bl      nth_rec
        mov     r2, r0
        lsrs    r0, r4, #1
        sub     r1, r5, #56
        bl      text_rec
        ldr     r0, =SET_TEXT
        adds    r1, r6, #1
        bl      nth_rec
        mov     r2, r0
        lsrs    r0, r4, #1
        sub     r1, r5, #40
        bl      text_rec
        bl      refresh
        pop     {r4-r6, pc}

draw_keyhelp:                           @ The keys of this view, in the side
        push    {r4-r8, lr}             @ panel: one or two lines per key
        sub     sp, #16
        mov     r8, sp                  @ r8 = text buffer
        ldr     r4, [r11, #S_VP]
        ldrh    r5, [r4, #VT_HY]        @ r5 = y
        movs    r6, #0                  @ r6 = entry
kh_entry:
        cmp     r6, #7
        blt     kh_bound
        ite     eq                      @ Then the fixed keys: view, quit
        moveq   r0, #K_DOT
        movne   r0, #K_EXIT
        b       kh_have
kh_bound:
        bl      view_keys
        add     r0, r0, r6, lsl #1
        ldrb    r1, [r0]                @ First key, or else the second
        cmp     r1, #0
        it      eq
        ldrbeq  r1, [r0, #1]
        mov     r0, r1
kh_have:
        cmp     r0, #0
        beq     kh_next                 @ No key for this action
        bl      key_name
        mov     r7, r1                  @ r7 = length so far
        movs    r2, #0
kh_copy:
        cmp     r2, r7
        bge     kh_label
        ldrb    r3, [r0, r2]
        strb    r3, [r8, r2]
        adds    r2, #1
        b       kh_copy
kh_label:
        ldrh    r0, [r4, #VT_HMOD]
        cmp     r0, #1
        bne     kh_two
        movs    r3, #32                 @ One line: key, space, label
        strb    r3, [r8, r7]
        adds    r7, #1
        ldr     r0, =HELP_LABELS
        mov     r1, r6
        bl      nth_rec
        ldrb    r1, [r0], #1
        movs    r2, #0
kh_copy2:
        cmp     r2, r1
        bge     kh_one
        ldrb    r3, [r0, r2]
        add     ip, r8, r7
        strb    r3, [ip, r2]
        adds    r2, #1
        b       kh_copy2
kh_one:
        add     r3, r7, r1
        orr     r3, r3, #0x100
        ldrh    r0, [r4, #VT_HX]
        mov     r1, r5
        mov     r2, r8
        bl      draw_text
        b       kh_next
kh_two:
        orr     r3, r7, #0x100          @ Two lines: key, then label
        ldrh    r0, [r4, #VT_HX]
        mov     r1, r5
        mov     r2, r8
        bl      draw_text
        ldr     r0, =HELP_LABELS
        mov     r1, r6
        bl      nth_rec
        mov     r2, r0
        ldrh    r0, [r4, #VT_HX]
        add     r1, r5, #10
        bl      text_rec
kh_next:
        ldrh    r0, [r4, #VT_HSTP]
        add     r5, r0
        adds    r6, #1
        cmp     r6, #9
        blt     kh_entry
        add     sp, #16
        pop     {r4-r8, pc}
        .ltorg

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
@ ---- Data generated by tools/gendata.py ----
 .align 2
SPEEDS:
 .word 0x520042,0x7D0066,0xBE009A,0x12700EC,0x1CB016F,0x2B0022D,0x4190354,0x666051F
 .word 0xA3D07F0,0xF5C0CCD
MASKS:
 .word 0x444400F0,0x22220F00,0x660066,0x660066,0x2620072,0x2320270,0x4620036,0x2310360
 .word 0x2640063,0x1320630,0x2260071,0x3220470,0x6220074,0x2230170,0x44440F00,0x44440F00
 .word 0x6600660,0x6600660,0x2320270,0x2620072,0x4620360,0x4620360,0x2640630,0x2640630
 .word 0x3220470,0x2260071,0x2230170,0x6220074
KICKS:
 .word 0xFF0000,0x200FFFF,0x2FF,0xFF010001,0x2010200,0x10000,0xFE000101,0xFE01
 .word 0x1010001,0xFE01FE00,0x10000,0x200FF01,0x201,0xFFFF00FF,0x2FF0200,0xFF0000
 .word 0xFE0001FF,0xFEFF,0x1FF00FF,0xFEFFFE00,0xFE0000,0x1FE0001,0xFE01,0x200FF
 .word 0x102FEFF,0xFF0000,0xFEFF0002,0x102,0xFF0002,0x2FFFF02,0x20000,0xFF0200FF
 .word 0x2FF,0xFE0001,0xFFFE0201,0x10000,0x20100FE,0xFFFE,0x100FE,0xFE0101FE
KICK180:
 .word 0xFF000000,0xFFFFFF01,0xFF0001,0x10000,0xFF01FE01,0xFF00FE00,0x1000000,0x10101FF
 .word 0x100FF,0xFF0000,0xFFFFFEFF,0xFF00FE00
DEFKEYS:
 .word 0x1A0018,0x19131214,0x171E0015,0x13220D,0x18001D,0x1E0019,0x220D0017
KEYNAMES:
 .word 0x20202020,0x20202B24,0x20564E49,0x54525153,0x20474F4C,0x20204E4C,0x20514558,0x204F5453
 .word 0x204C4352,0x204E4452,0x204E4953,0x20534F43,0x204E4154,0x20544E45,0x50415753,0x20534843
 .word 0x20584545,0x20505342,0x20205055,0x20202037,0x20202038,0x20202039,0x20564944,0x4E574F44
 .word 0x20202034,0x20202035,0x20202036,0x204C554D,0x54464853,0x20202031,0x20202032,0x20202033
 .word 0x20425553,0x54495845,0x20202030,0x2020202E,0x20205352,0x20444441,0x20203146,0x20203246
 .word 0x20203346,0x20203446,0x20203546,0x20203646,0x20202020,0x20202020,0x20202020,0x20202020
TILES:
 .word 0x66CC9933,0x66CC9933,0x552255,0x552255,0xAA55AA55,0xAA55AA55,0x99CC6633,0x99CC6633
 .word 0xFF00AAFF,0xAAFF0055,0xFF4949FF,0x49FF4949,0xAA11AA55,0xAA11AA55
MUSIC:
 .word 0x17C0293,0xBE01EE,0xBE020B,0x17C024B,0xBE020B,0xBE01EE,0x17C01B8,0xBE01B8
 .word 0xBE020B,0x17C0293,0xBE024B,0xBE020B,0x23A01EE,0xBE020B,0x17C024B,0x17C0293
 .word 0x17C020B,0x17C01B8,0x17C01B8,0x17C0000,0xBE0000,0x17C024B,0xBE02BA,0x17C0370
 .word 0xBE0310,0xBE02BA,0x23A0293,0xBE020B,0x17C0293,0xBE024B,0xBE020B,0x17C01EE
 .word 0xBE01EE,0xBE020B,0x17C024B,0x17C0293,0x17C020B,0x17C01B8,0x17C01B8,0x17C0000
 .word 0x17C0293,0xBE01EE,0xBE020B,0x17C024B,0xBE020B,0xBE01EE,0x17C01B8,0xBE01B8
 .word 0xBE020B,0x17C0293,0xBE024B,0xBE020B,0x23A01EE,0xBE020B,0x17C024B,0x17C0293
 .word 0x17C020B,0x17C01B8,0x17C01B8,0x17C0000,0xBE0000,0x17C024B,0xBE02BA,0x17C0370
 .word 0xBE0310,0xBE02BA,0x23A0293,0xBE020B,0x17C0293,0xBE024B,0xBE020B,0x17C01EE
 .word 0xBE01EE,0xBE020B,0x17C024B,0x17C0293,0x17C020B,0x17C01B8,0x17C01B8,0x17C0000
 .word 0x2F80293,0x2F8020B,0x2F8024B,0x2F801EE,0x2F8020B,0x2F801B8,0x2F8019F,0x2F801EE
 .word 0x2F80293,0x2F8020B,0x2F8024B,0x2F801EE,0x17C020B,0x17C0293,0x2F80370,0x474033F
 .word 0x17C0000,0x0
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
 .word 0x1F01,0xE1F1F00,0x40E,0x8040201,0x2040810,0x4081001,0x4020102,0x1008
VIEW_N:
 .hword 0,11,73,10,4,4,230,27,14,76,60,104,23,30,17,88,205,100,205,152,200,22,80,50,240,47
 .hword K_4,K_6,K_8,K_UP,K_5,K_2,K_DOWN
 .hword PRIMS_N, TEXTS_N, 34,124,1,12, 0
VIEW_R:
 .hword 1,16,40,72,72,40,200,9,40,50,170,140,190,17,184,47,88,17,88,47,8,18,68,47,42,42
 .hword K_7,K_1,K_4,K_4,K_NONE,K_DOWN,K_DOWN
 .hword PRIMS_R, TEXTS_R, 18,80,2,23, 0
PRIMS_N:
 .word 0x0,0xF00190,0x60002,0x380006,0x20034,0x3E0006,0x340038,0x60002
 .word 0x380076,0x20074,0x40042,0xE80002,0x460001,0x20004,0x100E4,0x400B8
 .word 0xE40002,0xBC0001,0x20004,0x100E8,0xE60046,0x20074,0x420001,0x7C00EA
 .word 0x10002,0x600C2,0x46005C,0xC20002,0x5C0050,0x20030,0x8400C2,0x30005C
 .word 0x1220002,0x680006,0x200AE,0xB800C2,0x3200C8,0x12C0002,0x20016,0x30200
 .word 0xE0159,0x6010006,0x1350003,0x30092,0x30300,0x0,0x0,0xFF
TEXTS_N:
 .word 0xB0022,0x454C0501,0x4C4556,0x430022,0x494C0501,0x53454E,0xA00F0,0x454E0401
 .word 0xF05458,0x5010055,0x524F4353,0xF00045,0x4010089,0x54534542,0x460156,0x52500B01
 .word 0x4449564F,0x54204445,0x156004F,0x6010052,0x20554F59,0x1565942,0xC010064,0x59524547
 .word 0x53455620,0x45524553,0x700156,0x20260D01,0x55414C43,0x43204544,0x45444F,0xBF0126
 .word 0x45540604,0x53495E54,0xFFFF
PRIMS_R:
 .word 0x0,0x19000F0,0x40002,0x4C0004,0x20041,0x40052,0x410052,0xA60002
 .word 0x460004,0x20041,0x460022,0x1480002,0x260001,0x20046,0x10144,0x4600C8
 .word 0x1440002,0xCC0001,0x20046,0x10148,0x1880026,0x200A4,0x220001,0xAC018C
 .word 0x10002,0x480004,0x144001D,0xD20002,0x1A0048,0x20144,0x0,0x0
 .word 0xFF
TEXTS_R:
 .word 0x7002A,0x454E0401,0x7B5458,0x5010007,0x524F4353,0x7B0045,0x4010025,0x54534542
 .word 0x700C9,0x454C0501,0x4C4556,0x2500C9,0x494C0501,0x53454E,0x6400DF,0x540103
 .word 0x9000DF,0x450103,0xBC00DF,0x540103,0xE800DF,0x5E0103,0x11400DF,0x490103
 .word 0x14000DF,0x530103,0xFFFF
OV_START:
 .word 0x45540609,0x53495254,0x4F52500F,0x45444956,0x4F542044,0x554F5920,0x2059420F,0x59524547
 .word 0x53455620,0x45524553,0x4320260D,0x4455414C,0x4F432045,0x9004544,0x202D202B,0x4556454C
 .word 0x202E064C,0x57454956,0x20314608,0x55544553,0x4E450B50,0x20524554,0x52415453,0x54
OV_OVER:
 .word 0x41470904,0x4F20454D,0x524556,0x544E450B,0x41205245,0x4E494147,0x49584509,0x55512054
 .word 0x5449
OV_PAUSE:
 .word 0x41500603,0x44455355,0x4E410700,0x454B2059,0x59
SET_LABELS:
 .word 0x46454C04,0x49520554,0x8544847,0x41544F52,0x52204554,0x544F5208,0x20455441,0x4F520A4C
 .word 0x45544154,0x30383120,0x464F5309,0x52442054,0x4809504F,0x20445241,0x504F5244,0x544F5208
 .word 0x4F495441,0x5249034E,0x554D0553,0x434953
SET_TEXT:
 .word 0x52505511,0x54484749,0x45495620,0x454B2057,0x54105359,0x454E5255,0x49562044,0x4B205745
 .word 0x3535945,0x7535253,0x53414C43,0x2434953,0x4F034E4F,0x550F4646,0x4F442050,0x20204E57
 .word 0x454C4553,0x450D5443,0x5245544E,0x48432020,0x45474E41,0x5053420A,0x4C432020,0xC524145
 .word 0x544F202E,0x20524548,0x57454956,0x4958450A,0x44202054,0xB454E4F,0x53455250,0x20412053
 .word 0xC59454B,0x54495845,0x41432020,0x4C45434E,0x4552500F,0x41205353,0x444E3220,0x59454B20
 .word 0x50534216,0x4F4E2020,0x2020454E,0x49584520,0x4B202054,0x504545
HELP_LABELS:
 .word 0x3E013C01,0x544F5203,0x544F5204,0x3831034C,0x4F530430,0x44045446,0x4504F52,0x57454956
 .word 0x444E4503
 .align 2
