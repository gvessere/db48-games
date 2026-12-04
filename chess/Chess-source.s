@ ============================================================================
@  Chess for DB48x / DB50x - by Gery Vessere & Claude Code
@  The whole game in native ARM code: engine, screen, keys, animation.
@ ============================================================================
@  Load: "Chess.txt" RCL ASM 'Chess' STO       Run: Chess
@  Needs the firmware that runs native code from RPL memory (v3).
@  Title screen: 1 White, 2 Black, 3 two players, + and - set the level,
@  ENTER starts (or continues an unfinished game), F1 new game, EXIT quits.
@  In game: 8 2 4 6 (or the arrows) move the cursor, 5 or ENTER picks a
@  piece and then its target. F1 or + shows three suggestions, F2 or
@  backspace takes back moves (back to the start), F3 turns the board,
@  EXIT twice goes back to the title. EXIT while I think makes me move now.
@  Pawns always promote to queens.
@  Variables: ChessGame keeps an unfinished game, ChessLog the moves of
@  every game played. Both are written when you quit.
@  While waiting for a key the calculator sleeps, and when the auto-off
@  time is up it switches off like DB48x does (screen inverted): press
@  EXIT to resume.
@  Screen and keys go through DMCP, the same way as HPTRISV.
@  For DM32/DM42n. For an original DM42 use DMCP = 0x08000201
@  and SDB = 0x10002000
@ ============================================================================

        .syntax unified
        .thumb

        .equ DMCP, 0x08000301
        .equ LCD_WRITE_LINE, DMCP + 32
        .equ LINE_ADDR, DMCP + 40
        .equ FORCED_REFRESH, DMCP + 52
        .equ KEY_EMPTY, DMCP + 380
        .equ KEY_POP, DMCP + 392
        .equ SYS_DELAY, DMCP + 516
        .equ CURRENT_MS, DMCP + 524
        .equ LCD_POWER_ON, DMCP + 24
        .equ LCD_POWER_OFF, DMCP + 28
        .equ RTC_WAKEUP_DELAY, DMCP + 228
        .equ SYS_TIMER_DISABLE, DMCP + 500
        .equ SYS_CRITICAL_START, DMCP + 528
        .equ SYS_CRITICAL_END, DMCP + 532
        .equ SYS_SLEEP, DMCP + 536
        .equ LCD_REFRESH_WAIT, DMCP + 648
        .equ SDB, 0x20000000    @ DMCP system data: calc_state is first
        .equ ST_RUNNING, 0x2    @ calc_state bits, as in dmcp.h
        .equ ST_SUSPENDED, 0x4
        .equ ST_OFF, 0x10
        .equ ST_PGM_END, 0x200
        .equ ST_CLK_WKUP_ENABLE, 0x400
        .equ ST_CLK_WKUP_FLAG, 0x1000
        .equ ST_POWER_CHANGE, 0x8000

        .equ K_ENTER, 13
        .equ K_BSP, 17
        .equ K_UP, 18
        .equ K_8, 20
        .equ K_DOWN, 23
        .equ K_4, 24
        .equ K_5, 25
        .equ K_6, 26
        .equ K_1, 29
        .equ K_2, 30
        .equ K_3, 31
        .equ K_SUB, 32
        .equ K_EXIT, 33
        .equ K_ADD, 37
        .equ K_F1, 38
        .equ K_F2, 39
        .equ K_F3, 40

@ Work area on the stack, addressed through r11
@ Engine part (same layout as chess.s)
        .equ SIDE, 128
        .equ CASTLE, 129
        .equ EPSQ, 130
        .equ KINGS, 132
        .equ NODES, 136
        .equ BEST, 140
        .equ MSP, 144
        .equ ABORT, 156
        .equ TEXT, 168
@ Game and screen
        .equ U_BASE, 256        @ Address of the code (labels are offsets)
        .equ U_LCD, 260         @ Screen line 0
        .equ U_CUR, 264         @ Cursor, as a square on the screen 0..63
        .equ U_SEL, 268         @ Picked square (board 0..63), -1 if none
        .equ U_HUMAN, 272       @ Your colour, 0 or 8, 16 for two players
        .equ U_LEVEL, 276       @ 1..5
        .equ U_FLIP, 280        @ 1 if the board is turned around
        .equ U_NHIST, 284       @ Moves in the history
        .equ U_LAST, 288        @ Last move, 0 if none
        .equ U_STATUS, 292      @ 0 ok, 1 check, 2 mate, 3 stalemate, 4 too long
        .equ U_HINTN, 296       @ Number of suggestions shown
        .equ U_HINTM, 300       @ 3 suggested moves
        .equ U_HINTS, 312       @ and their scores
        .equ U_TGT0, 324        @ Legal targets of the picked piece,
        .equ U_TGT1, 328        @ one bit per board square
        .equ U_HIDE, 332        @ Square drawn empty during a slide
        .equ U_T0, 336          @ Time the search started
        .equ U_BDONE, 340       @ Best move of the last full iteration
        .equ U_EXITARM, 344     @ EXIT was pressed once
        .equ U_MODE, 348        @ Drawing colour: 0 white 1 black 2 grey 3 dots
        .equ U_MSG, 352         @ Message on the status line
        .equ U_LOGN, 356        @ 1 if a ChessLog text waits on the stack
        .equ U_BUF, 360         @ 64-byte text buffer
        .equ U_SAVED, 424       @ 1 if a game is unfinished
        .equ U_NEWSIDE, 428     @ Your colour for a new game
        .equ U_TLEN, 432        @ Length for PopText
        .equ U_CWPOS, 436       @ Text being built: bytes in SAVEBUF,
        .equ U_CWN, 440         @ and texts already pushed
        .equ U_CLKWK, 444       @ Clock wakeup bit when we started
        .equ MOVES, 512
        .equ MLIMIT, 1472
        .equ HIST, 1536         @ Every move of the game, 2 bytes each
        .equ HISTMAX, 600
        .equ WORK, 2752
        .equ SAVEBUF, MOVES + 512 @ Text buffer, 512 bytes
        .equ CWMAX, 440         @ Push the text when it gets this long

        .equ INF, 32000
        .equ MATE, 30000
        .equ MAXPLY, 24

@ Screen layout
        .equ FW, 7              @ Font: 7x14 bold
        .equ FH, 14
        .equ FMASK, 0x7F
        .equ BX, 8              @ Board left
        .equ BY, 8              @ Board top
        .equ SQ, 28             @ Square size
        .equ PX0, 238           @ Panel left edge (cleared area)
        .equ PX, 244            @ Panel text column
        .equ ANIM_MS, 260       @ Duration of a slide

@ ----------------------------------------------------------------------------
@  Entry point
@ ----------------------------------------------------------------------------
start:
        push {r3-r11, lr}
        sub sp, sp, #WORK
        mov r11, sp
        adr r0, here            @ Labels are offsets from the start,
        ldr r1, =here           @ so find where the code starts
        subs r0, r0, r1
        str r0, [r11, #U_BASE]
        b here
        .align 2
here:
        movs r0, #0
        ldr r3, =LINE_ADDR
        blx r3
        str r0, [r11, #U_LCD]
        movs r0, #2
        str r0, [r11, #U_LEVEL]
        movs r0, #0
        str r0, [r11, #U_HUMAN]
        str r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_LOGN]
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        ldr r1, =SDB            @ No clock wakeups while we run: the
        ldr r0, [r1]            @ calculator only wakes up for keys
        and r2, r0, #ST_CLK_WKUP_ENABLE
        str r2, [r11, #U_CLKWK]
        bic r0, r0, #ST_CLK_WKUP_ENABLE
        str r0, [r1]
        bl new_game             @ A board for the replays below
        bl load_game            @ An unfinished game from last time?
        bl flush_keys
main_title:
        bl title_screen         @ 0 quit, 1 new game, 2 continue
        cmp r0, #0
        beq main_quit
        cmp r0, #2
        beq main_play
        ldr r0, [r11, #U_SAVED] @ Starting over: the unfinished game
        cmp r0, #0              @ goes to ChessLog
        beq main_new
        bl log_game
main_new:
        bl new_game
main_play:
        bl game
        bl unfinished
        ldr r0, [r11, #U_SAVED] @ A finished game goes to ChessLog
        cmp r0, #0
        bne main_title
        bl log_game
        b main_title
main_quit:
        bl clear_screen
        bl refresh
        ldr r1, =SDB            @ Clock wakeups back as they were
        ldr r0, [r1]
        ldr r2, [r11, #U_CLKWK]
        orr r0, r0, r2
        str r0, [r1]
        ldr r4, [r11, #U_LOGN]  @ r4 = 1 if games wait for ChessLog
        ldr r0, [r11, #U_SAVED] @ Save the game, or forget the old one.
        cmp r0, #0              @ Storing moves our code in RPL memory,
        beq mq_purge            @ so it is a jump to Evaluate, last
        bl build_save
        cmp r0, #0
        bne mq_error
        ldr r0, =SRC_SAVE
        movs r1, #SRC_SAVE_END - SRC_SAVE
        cmp r4, #0
        beq mq_tail
        ldr r0, =SRC_SAVELOG
        movs r1, #SRC_SAVELOG_END - SRC_SAVELOG
        b mq_tail
mq_purge:
        ldr r0, =SRC_PURGE
        movs r1, #SRC_PURGE_END - SRC_PURGE
        cmp r4, #0
        beq mq_tail
        ldr r0, =SRC_PURGELOG
        movs r1, #SRC_PURGELOG_END - SRC_PURGELOG
mq_tail:
        ldr r2, [r11, #U_BASE]
        add r0, r2
        ldr r12, [r9, #Evaluate]
        add sp, sp, #WORK
        pop {r3-r11, lr}
        bx r12                  @ Evaluate returns to DB48x directly
mq_error:
        add sp, sp, #WORK
        pop {r3-r11, pc}
        .ltorg

@ ============================================================================
@  Engine (from chess.s)
@ ============================================================================
@ ----------------------------------------------------------------------------
@  search: r0 depth, r1 alpha, r2 beta, r3 ply -> r0 score (side to move)
@  depth <= 0 is the quiescence search (captures and promotions only)
@  Locals: [sp] list start, [sp+4] legal count, [sp+8] move, [sp+12] undo,
@          [sp+16] score, [sp+20] no more captures to pick
@ ----------------------------------------------------------------------------
search:
        push {r4-r8, r10, lr}
        sub sp, sp, #24
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        ldr r0, [r11, #NODES]
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22
        bne s_noint
        bl poll
s_noint:
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_ret0
        cmp r4, #0
        bgt s_full
        bl eval
        cmp r0, r6
        blt s_q1
        mov r5, r6
        b s_ret
s_q1:
        cmp r0, r5
        ble s_q2
        mov r5, r0
s_q2:
        cmp r7, #MAXPLY
        bge s_ret
        movs r1, #1
        b s_gen
s_full:
        movs r1, #0
s_gen:
        ldr r0, [r11, #MSP]
        str r0, [sp]
        mov r8, r0
        bl gen
        mov r10, r0
        str r10, [r11, #MSP]
        movs r0, #0
        str r0, [sp, #4]
        str r0, [sp, #12]
        str r0, [sp, #20]
        cmp r7, #0
        bne s_loop
        ldr r1, [r11, #BEST]
        mov r0, r8
s_rf:
        cmp r0, r10
        bhs s_loop
        ldrh r2, [r0]
        cmp r2, r1
        beq s_rfswap
        adds r0, #2
        b s_rf
s_rfswap:
        ldrh r3, [r8]
        strh r2, [r8]
        strh r3, [r0]
        movs r0, #1
        str r0, [sp, #12]
s_loop:
        cmp r8, r10
        bhs s_end
        ldr r0, [sp, #20]
        cmp r0, #0
        bne s_take
        cmp r7, #0
        bne s_pick
        ldr r0, [sp]
        cmp r0, r8
        bne s_pick
        ldr r0, [sp, #12]
        cmp r0, #1
        beq s_take
s_pick:
        mov r0, r8
        movs r1, #0
        mov r2, r8
s_pk:
        cmp r0, r10
        bhs s_pkd
        ldrh r3, [r0]
        lsr r12, r3, #7
        ldrb r12, [r11, r12]
        and r12, r12, #7
        lsl r12, r12, #4
        and lr, r3, #0x7F
        ldrb lr, [r11, lr]
        and lr, lr, #7
        sub r12, r12, lr
        cmp r12, r1
        ble s_pkn
        mov r1, r12
        mov r2, r0
s_pkn:
        adds r0, #2
        b s_pk
s_pkd:
        cmp r1, #0
        bne s_pks
        movs r0, #1
        str r0, [sp, #20]
        b s_take
s_pks:
        ldrh r0, [r2]
        ldrh r1, [r8]
        strh r0, [r8]
        strh r1, [r2]
s_take:
        ldrh r0, [r8]
        add r8, r8, #2
        str r0, [sp, #8]
        bl make
        str r0, [sp, #12]
        bl illegal_check
        cmp r0, #0
        bne s_illegal
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        sub r0, r4, #1
        rsbs r1, r6, #0
        rsbs r2, r5, #0
        add r3, r7, #1
        bl search
        rsbs r0, r0, #0
        str r0, [sp, #16]
        ldr r0, [sp, #8]
        ldr r1, [sp, #12]
        bl unmake
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne s_end
        ldr r0, [sp, #16]
        cmp r0, r5
        ble s_loop
        mov r5, r0
        cmp r7, #0
        bne s_nb
        ldr r1, [sp, #8]
        str r1, [r11, #BEST]
s_nb:
        cmp r5, r6
        blt s_loop
        b s_end
s_illegal:
        ldr r0, [sp, #8]
        ldr r1, [sp, #12]
        bl unmake
        b s_loop
s_end:
        ldr r0, [sp]
        str r0, [r11, #MSP]
        cmp r4, #0
        ble s_ret
        ldr r0, [sp, #4]
        cmp r0, #0
        bne s_ret
        bl in_check
        cmp r0, #0
        beq s_ret0
        ldr r5, =-MATE
        add r5, r5, r7
        b s_ret
s_ret0:
        movs r5, #0
s_ret:
        mov r0, r5
        add sp, sp, #24
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  status: -> r0 status of the side to move (0 ok, 1 check, 2 mate, 3 stale)
@ ----------------------------------------------------------------------------
status:
        push {r4-r8, lr}
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        movs r6, #0
st_loop:
        cmp r4, r5
        bhs st_done
        ldrh r7, [r4]
        adds r4, #2
        mov r0, r7
        bl make
        mov r8, r0
        bl illegal_check
        cmp r0, #0
        bne st_un
        adds r6, #1
st_un:
        mov r0, r7
        mov r1, r8
        bl unmake
        cmp r6, #0
        beq st_loop
st_done:
        bl in_check
        cmp r6, #0
        bne st_ret
        cmp r0, #0
        beq st_stale
        movs r0, #2
        b st_ret
st_stale:
        movs r0, #3
st_ret:
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  illegal_check: r0 = 1 if the side that just moved left its king attacked
@  in_check:      r0 = 1 if the side to move is in check
@ ----------------------------------------------------------------------------
illegal_check:
        push {r4, lr}
        ldrb r1, [r11, #SIDE]
        eor r2, r1, #8
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

in_check:
        push {r4, lr}
        ldrb r2, [r11, #SIDE]
        eor r1, r2, #8
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  attacked: r0 square, r1 attacking colour (0 or 8) -> r0 = 1 if attacked
@ ----------------------------------------------------------------------------
attacked:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        cmp r5, #0
        bne at_pb
        add r2, r4, #15
        add r3, r4, #17
        movs r6, #1
        b at_p
at_pb:
        sub r2, r4, #15
        sub r3, r4, #17
        movs r6, #9
at_p:
        tst r2, #0x88
        bne at_p2
        ldrb r0, [r11, r2]
        cmp r0, r6
        beq at_yes
at_p2:
        tst r3, #0x88
        bne at_n
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_n:
        adr r1, ndirs
        movs r2, #8
        orr r6, r5, #2
at_nl:
        ldrsb r3, [r1], #1
        add r3, r3, r4
        tst r3, #0x88
        bne at_nn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_nn:
        subs r2, #1
        bne at_nl
        adr r1, dirs
        movs r2, #8
        orr r6, r5, #6
at_kl:
        ldrsb r3, [r1], #1
        add r3, r3, r4
        tst r3, #0x88
        bne at_kn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_kn:
        subs r2, #1
        bne at_kl
        adr r1, dirs
        movs r2, #8
        orr r7, r5, #5
at_sl:
        ldrsb lr, [r1], #1
        orr r6, r5, #3
        cmp r2, #4
        bgt at_s0
        orr r6, r5, #4
at_s0:
        mov r3, r4
at_sr:
        add r3, r3, lr
        tst r3, #0x88
        bne at_sn
        ldrb r0, [r11, r3]
        cmp r0, #0
        beq at_sr
        cmp r0, r6
        beq at_yes
        cmp r0, r7
        beq at_yes
at_sn:
        subs r2, #1
        bne at_sl
        movs r0, #0
        pop {r4-r7, pc}
at_yes:
        movs r0, #1
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  gen: r0 output pointer, r1 = 1 for captures and promotions only
@       -> r0 end of the list. Moves are pseudo-legal.
@ ----------------------------------------------------------------------------
gen:
        push {r4-r8, r10, lr}
        mov r4, r0
        mov r10, r1
        ldrb r6, [r11, #SIDE]
        movs r5, #0
g_sq:
        tst r5, #0x88
        beq g_on
        adds r5, #8
        cmp r5, #128
        bhs g_done
g_on:
        add r0, r11, #MLIMIT
        cmp r4, r0
        bhs g_done
        ldrb r7, [r11, r5]
        cmp r7, #0
        beq g_next
        and r0, r7, #8
        cmp r0, r6
        bne g_next
        and r8, r7, #7
        cmp r8, #1
        beq g_pawn
        cmp r8, #2
        beq g_knight
        cmp r8, #6
        beq g_king
        adr r1, dirs
        movs r3, #1
        movs r2, #4
        cmp r8, #3
        beq g_dir
        cmp r8, #5
        bne g_rook
        movs r2, #8
        b g_dir
g_rook:
        adds r1, #4
        b g_dir
g_knight:
        adr r1, ndirs
        movs r2, #8
        movs r3, #0
        b g_dir
g_king:
        adr r1, dirs
        movs r2, #8
        movs r3, #0
g_dir:
        ldrsb lr, [r1], #1
        mov r12, r5
g_ray:
        add r12, r12, lr
        tst r12, #0x88
        bne g_dnext
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_empty
        and r0, r0, #8
        cmp r0, r6
        beq g_dnext
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_dnext
g_empty:
        cmp r10, #0
        bne g_e2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_e2:
        cmp r3, #0
        bne g_ray
g_dnext:
        subs r2, #1
        bne g_dir
        cmp r8, #6
        beq g_castle
g_next:
        adds r5, #1
        cmp r5, #128
        blo g_sq
g_done:
        mov r0, r4
        pop {r4-r8, r10, pc}

@ Castling: r8 = home row base (0x70 white, 0x00 black), r7 = rights
g_castle:
        cmp r10, #0
        bne g_next
        ldrb r7, [r11, #CASTLE]
        mov r8, #0x70
        cmp r6, #0
        beq g_cw
        mov r8, #0
        lsr r7, r7, #2
g_cw:
        ands r7, r7, #3
        beq g_next
        add r0, r8, #4
        cmp r5, r0
        bne g_next
        mov r0, r5
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        tst r7, #1
        beq g_cq
        add r0, r11, r8
        ldrb r1, [r0, #5]
        ldrb r2, [r0, #6]
        orrs r1, r1, r2
        bne g_cq
        add r0, r8, #5
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_cq
        add r0, r8, #6
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
g_cq:
        tst r7, #2
        beq g_next
        add r0, r11, r8
        ldrb r1, [r0, #3]
        ldrb r2, [r0, #2]
        orrs r1, r1, r2
        ldrb r2, [r0, #1]
        orrs r1, r1, r2
        bne g_next
        add r0, r8, #3
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        add r0, r8, #2
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
        b g_next

@ Pawns: r1 = forward step, r2 = start row
g_pawn:
        cmp r6, #0
        bne g_pb
        movs r1, #0
        subs r1, #16
        movs r2, #6
        b g_p0
g_pb:
        movs r1, #16
        movs r2, #1
g_p0:
        add r12, r5, r1
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap
        lsr r3, r12, #4
        cmp r3, #0
        beq g_ppro
        cmp r3, #7
        beq g_ppro
        cmp r10, #0
        bne g_pcap
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        lsr r3, r5, #4
        cmp r3, r2
        bne g_pcap
        add r12, r12, r1
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pcap
g_ppro:
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pcap:
        add r12, r5, r1
        sub r12, r12, #1
        movs r3, #2
g_pc1:
        tst r12, #0x88
        bne g_pc2
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_pep
        and r0, r0, #8
        cmp r0, r6
        beq g_pc2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pc2
g_pep:
        ldrb r0, [r11, #EPSQ]
        cmp r0, r12
        bne g_pc2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_pc2:
        add r12, r12, #2
        subs r3, #1
        bne g_pc1
        b g_next

@ ----------------------------------------------------------------------------
@  make: r0 move -> r0 undo = captured | castle<<8 | ep<<16 | kind<<24
@  kind: 0 normal, 1 en passant, 2 castling, 3 promotion
@ ----------------------------------------------------------------------------
make:
        push {r4-r8, lr}
        and r1, r0, #0x7F
        lsr r2, r0, #7
        ldrb r3, [r11, r1]
        ldrb r4, [r11, r2]
        ldrb r5, [r11, #CASTLE]
        ldrb r6, [r11, #EPSQ]
        orr r7, r4, r5, lsl #8
        orr r7, r7, r6, lsl #16
        strb r3, [r11, r2]
        movs r0, #0
        strb r0, [r11, r1]
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
        and r0, r3, #7
        cmp r0, #1
        bne mk_np
        sub r0, r2, r1
        cmp r0, #32
        beq mk_dbl
        cmn r0, #32
        beq mk_dbl
        cmp r2, r6
        bne mk_promo
        cmp r4, #0
        bne mk_promo
        and r0, r1, #0x70
        and r12, r2, #0x0F
        orr r0, r0, r12
        ldrb r12, [r11, r0]
        orr r7, r7, r12
        movs r12, #0
        strb r12, [r11, r0]
        orr r7, r7, #0x01000000
        b mk_rights
mk_dbl:
        add r0, r1, r2
        lsr r0, r0, #1
        strb r0, [r11, #EPSQ]
        b mk_rights
mk_promo:
        lsr r0, r2, #4
        cmp r0, #0
        beq mk_pq
        cmp r0, #7
        bne mk_rights
mk_pq:
        and r0, r3, #8
        orr r0, r0, #5
        strb r0, [r11, r2]
        orr r7, r7, #0x03000000
        b mk_rights
mk_np:
        cmp r0, #6
        bne mk_rights
        and r0, r3, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
        sub r0, r2, r1
        cmp r0, #2
        beq mk_ck
        cmn r0, #2
        bne mk_rights
        sub r0, r1, #4
        sub r12, r1, #1
        b mk_cr
mk_ck:
        add r0, r1, #3
        add r12, r1, #1
mk_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
        orr r7, r7, #0x02000000
mk_rights:
        cmp r5, #0
        beq mk_side
        adr r0, ctab
        movs r3, #6
mk_rl:
        ldrb r12, [r0], #1
        ldrb lr, [r0], #1
        cmp r12, r1
        beq mk_rc
        cmp r12, r2
        bne mk_rn
mk_rc:
        bic r5, r5, lr
mk_rn:
        subs r3, #1
        bne mk_rl
        strb r5, [r11, #CASTLE]
mk_side:
        ldrb r0, [r11, #SIDE]
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        mov r0, r7
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  unmake: r0 move, r1 undo
@ ----------------------------------------------------------------------------
unmake:
        push {r4-r6, lr}
        and r2, r0, #0x7F
        lsr r3, r0, #7
        ldrb r4, [r11, r3]
        lsr r5, r1, #24
        cmp r5, #3
        bne um_1
        and r4, r4, #8
        orr r4, r4, #1
um_1:
        strb r4, [r11, r2]
        and r6, r1, #0xFF
        cmp r5, #1
        bne um_2
        movs r0, #0
        strb r0, [r11, r3]
        and r0, r2, #0x70
        and r12, r3, #0x0F
        orr r0, r0, r12
        strb r6, [r11, r0]
        b um_3
um_2:
        strb r6, [r11, r3]
        cmp r5, #2
        bne um_3
        sub r0, r3, r2
        cmp r0, #2
        bne um_cq
        add r0, r2, #1
        add r12, r2, #3
        b um_cr
um_cq:
        sub r0, r2, #1
        sub r12, r2, #4
um_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
um_3:
        and r0, r4, #7
        cmp r0, #6
        bne um_4
        and r0, r4, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
um_4:
        lsr r0, r1, #8
        strb r0, [r11, #CASTLE]
        lsr r0, r1, #16
        strb r0, [r11, #EPSQ]
        ldrb r0, [r11, #SIDE]
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  eval: -> r0 material + piece-square score for the side to move
@ ----------------------------------------------------------------------------
eval:
        push {r4-r7, lr}
        movs r4, #0
        adr r5, pst
        adr r6, pval
        movs r1, #0
ev_l:
        tst r1, #0x88
        beq ev_on
        adds r1, #8
        cmp r1, #128
        bhs ev_done
ev_on:
        ldrb r2, [r11, r1]
        cmp r2, #0
        beq ev_n
        and r3, r2, #7
        lsr r7, r1, #1
        and r7, r7, #0x38
        and r0, r1, #7
        orr r7, r7, r0
        tst r2, #8
        beq ev_w
        eor r7, r7, #0x38
ev_w:
        sub r0, r3, #1
        add r12, r5, r0, lsl #6
        ldrsb r12, [r12, r7]
        lsl r0, r0, #1
        ldrh r0, [r6, r0]
        add r0, r0, r12
        tst r2, #8
        beq ev_add
        subs r4, r4, r0
        b ev_n
ev_add:
        adds r4, r4, r0
ev_n:
        adds r1, #1
        b ev_l
ev_done:
        ldrb r0, [r11, #SIDE]
        cmp r0, #0
        beq ev_r
        rsbs r4, r4, #0
ev_r:
        mov r0, r4
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  parse: position text -> board. r0 = 0 if OK
@ ----------------------------------------------------------------------------
parse:
        push {r4-r7, lr}
        add r4, r11, #TEXT
        movs r0, #0xFF
        strb r0, [r11, #KINGS]
        strb r0, [r11, #KINGS+1]
        movs r5, #0
pa_l:
        ldrb r0, [r4, r5]
        adr r1, pchars
        movs r2, #0
pa_f:
        ldrb r3, [r1, r2]
        cmp r3, #0
        beq pa_none
        cmp r3, r0
        beq pa_hit
        adds r2, #1
        b pa_f
pa_none:
        movs r6, #0
        b pa_put
pa_hit:
        adr r1, pcodes
        ldrb r6, [r1, r2]
pa_put:
        lsl r7, r5, #1
        and r7, r7, #0x70
        and r0, r5, #7
        orr r7, r7, r0
        strb r6, [r11, r7]
        and r0, r6, #7
        cmp r0, #6
        bne pa_nk
        and r0, r6, #8
        add r0, r11, r0, lsr #3
        strb r7, [r0, #KINGS]
pa_nk:
        adds r5, #1
        cmp r5, #64
        blo pa_l
        ldrb r0, [r4, #64]
        movs r1, #0
        cmp r0, #98
        bne pa_s
        movs r1, #8
pa_s:
        strb r1, [r11, #SIDE]
        movs r6, #0
        movs r5, #65
pa_c:
        ldrb r0, [r4, r5]
        cmp r0, #75
        bne pa_c1
        orr r6, r6, #1
pa_c1:
        cmp r0, #81
        bne pa_c2
        orr r6, r6, #2
pa_c2:
        cmp r0, #107
        bne pa_c3
        orr r6, r6, #4
pa_c3:
        cmp r0, #113
        bne pa_c4
        orr r6, r6, #8
pa_c4:
        adds r5, #1
        cmp r5, #69
        blo pa_c
        strb r6, [r11, #CASTLE]
        ldrb r0, [r4, #69]
        subs r0, #97
        cmp r0, #7
        bhi pa_noep
        ldrb r1, [r11, #SIDE]
        cmp r1, #0
        bne pa_epb
        adds r0, #0x20
        b pa_ep
pa_epb:
        adds r0, #0x50
pa_ep:
        strb r0, [r11, #EPSQ]
        b pa_k
pa_noep:
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
pa_k:
        movs r0, #1
        ldrb r1, [r11, #KINGS]
        cmp r1, #0xFF
        beq pa_ret
        ldrb r1, [r11, #KINGS+1]
        cmp r1, #0xFF
        beq pa_ret
        movs r0, #0
pa_ret:
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  Tables
@ ----------------------------------------------------------------------------
        .align 2
dirs:   .byte -17, -15, 15, 17, -16, -1, 1, 16
ndirs:  .byte -33, -31, -18, -14, 14, 18, 31, 33
ctab:   .byte 0x74, 3, 0x04, 12, 0x77, 1, 0x70, 2, 0x07, 4, 0x00, 8
pval:   .hword 100, 320, 330, 500, 900, 0
pchars: .byte 80, 78, 66, 82, 81, 75, 112, 110, 98, 114, 113, 107, 0
pcodes: .byte 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14
        .align 2
@ Piece-square tables, rank 8 first, from White's side
pst:
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte  50, 50, 50, 50, 50, 50, 50, 50
        .byte  10, 10, 20, 30, 30, 20, 10, 10
        .byte   5,  5, 10, 25, 25, 10,  5,  5
        .byte   0,  0,  0, 20, 20,  0,  0,  0
        .byte   5, -5,-10,  0,  0,-10, -5,  5
        .byte   5, 10, 10,-20,-20, 10, 10,  5
        .byte   0,  0,  0,  0,  0,  0,  0,  0

        .byte -50,-40,-30,-30,-30,-30,-40,-50
        .byte -40,-20,  0,  0,  0,  0,-20,-40
        .byte -30,  0, 10, 15, 15, 10,  0,-30
        .byte -30,  5, 15, 20, 20, 15,  5,-30
        .byte -30,  0, 15, 20, 20, 15,  0,-30
        .byte -30,  5, 10, 15, 15, 10,  5,-30
        .byte -40,-20,  0,  5,  5,  0,-20,-40
        .byte -50,-40,-30,-30,-30,-30,-40,-50

        .byte -20,-10,-10,-10,-10,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5, 10, 10,  5,  0,-10
        .byte -10,  5,  5, 10, 10,  5,  5,-10
        .byte -10,  0, 10, 10, 10, 10,  0,-10
        .byte -10, 10, 10, 10, 10, 10, 10,-10
        .byte -10,  5,  0,  0,  0,  0,  5,-10
        .byte -20,-10,-10,-10,-10,-10,-10,-20

        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte   5, 10, 10, 10, 10, 10, 10,  5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte   0,  0,  0,  5,  5,  0,  0,  0

        .byte -20,-10,-10, -5, -5,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5,  5,  5,  5,  0,-10
        .byte  -5,  0,  5,  5,  5,  5,  0, -5
        .byte   0,  0,  5,  5,  5,  5,  0, -5
        .byte -10,  5,  5,  5,  5,  5,  0,-10
        .byte -10,  0,  5,  0,  0,  0,  0,-10
        .byte -20,-10,-10, -5, -5,-10,-10,-20

        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -30,-40,-40,-50,-50,-40,-40,-30
        .byte -20,-30,-30,-40,-40,-30,-30,-20
        .byte -10,-20,-20,-20,-20,-20,-20,-10
        .byte  20, 20,  0,  0,  0,  0, 20, 20
        .byte  20, 30, 10,  0,  0, 10, 30, 20
        .ltorg

@ ============================================================================
@  Keys and time
@ ============================================================================
wait_key:                       @ -> r0 = next key pressed
        push {r4, lr}
wk_loop:
        bl power_wait           @ Sleep until there is a key
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #0
        ble wk_loop
        cmp r0, #44             @ Ignore releases and odd codes
        bgt wk_loop
        pop {r4, pc}

@ Wait for a key in the lowest power state, and handle the auto-off
@ timer, like DB48x's power_check(): when DMCP asks us to stop
@ (STAT_PGM_END), invert the screen so that it shows we are off, switch
@ the LCD off and sleep. Only EXIT (ON) wakes the calculator up then;
@ that key is dropped and the screen comes back as it was.
power_wait:
        push {r4, r5, lr}
        ldr r4, =SDB
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END
        beq pw_keys
        tst r5, #ST_SUSPENDED   @ Off already: sleep on
        bne pw_sleep
        b pw_state
pw_keys:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        beq pw_state            @ A key is waiting
pw_sleep:
        ldr r0, [r4]
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        ldr r3, =SYS_SLEEP      @ Until a key, a timer or the clock
        blx r3
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other
        tst r5, #ST_SUSPENDED
        bne pw_loop
        bl invert_screen        @ Switch off
        ldr r3, =LCD_REFRESH_WAIT
        blx r3
        ldr r3, =SYS_CRITICAL_START
        blx r3
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0
        ldr r3, =LCD_POWER_OFF
        blx r3
        bl timers_off
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        ldr r3, =SYS_CRITICAL_END
        blx r3
        b pw_loop
pw_other:
        tst r5, #ST_CLK_WKUP_FLAG
        beq pw_power
        ldr r0, [r4]
        bic r0, r0, #ST_CLK_WKUP_FLAG
        str r0, [r4]
        b pw_loop
pw_power:
        tst r5, #ST_POWER_CHANGE
        beq pw_awake
        ldr r0, [r4]
        bic r0, r0, #ST_POWER_CHANGE
        str r0, [r4]
        bl timers_off
        b pw_loop
pw_awake:
        ldr r0, [r4]
        orr r0, r0, #ST_RUNNING
        str r0, [r4]
        tst r0, #ST_OFF
        beq pw_done
        ldr r3, =LCD_POWER_ON   @ Back on: restore the screen
        blx r3
        ldr r3, =RTC_WAKEUP_DELAY
        blx r3
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys           @ The key that woke us up
        bl invert_screen
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, pc}

timers_off:
        push {r4, lr}
        movs r0, #0
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        movs r0, #1
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        pop {r4, pc}

invert_screen:                  @ Invert every pixel and show it
        ldr r0, [r11, #U_LCD]
        movs r1, #240
is_line:
        movs r2, #0
is_byte:
        ldrb r3, [r0, r2]
        mvn r3, r3
        strb r3, [r0, r2]
        adds r2, #1
        cmp r2, #50
        blt is_byte
        adds r0, #52
        subs r1, #1
        bne is_line
        ldr r3, =FORCED_REFRESH
        bx r3

flush_keys:                     @ Drop keys typed in a hurry
        push {r4, lr}
fk_loop:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne fk_done
        ldr r3, =KEY_POP
        blx r3
        b fk_loop
fk_done:
        pop {r4, pc}

now_ms:
        ldr r3, =CURRENT_MS
        bx r3

@ Called by the search every 1024 positions: EXIT stops it, and so does
@ thinking for more than 30 seconds
poll:
        push {r4, lr}
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pl_time
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #K_EXIT
        beq pl_stop
pl_time:
        bl now_ms
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        movw r1, #30000
        cmp r0, r1
        blo pl_done
pl_stop:
        movs r0, #1
        str r0, [r11, #ABORT]
pl_done:
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Screen: pixel (x, y) is bit (399 - x) of line y, and black is a clear bit
@ ============================================================================
plot:                           @ r0 = x, r1 = y, r2 = 1 black / 0 white
        cmp r0, #400            @ Uses r0, r1, r3, r12
        it hs
        bxhs lr
        cmp r1, #240
        it hs
        bxhs lr
        ldr r3, [r11, #U_LCD]
        movs r12, #52
        mla r3, r1, r12, r3
        movw r1, #399
        sub r0, r1, r0
        add r3, r3, r0, lsr #3
        and r0, r0, #7
        movs r1, #1
        lsls r1, r0
        ldrb r0, [r3]
        cmp r2, #0
        ite ne
        bicne r0, r0, r1
        orreq r0, r0, r1
        strb r0, [r3]
        bx lr

fill_rect:                      @ r0 = x, r1 = y, r2 = w, r3 = h,
        push {r4-r8, r10, lr}   @ colour in U_MODE: 0 white, 1 black,
        cmp r2, #0              @ 2 grey (1 pixel in 4), 3 dots (black
        ble fr_done             @ on every other pixel, rest untouched)
        cmp r3, #0
        ble fr_done
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r7, r1, r3
        ldr r8, [r11, #U_MODE]
fr_y:
        cmp r5, r7
        bge fr_done
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r5, r1, r0      @ Line address
        movw r1, #399
        sub r1, r1, r4          @ Bit number of the first pixel
        add r10, r0, r1, lsr #3 @ r10 = byte
        and r1, r1, #7
        movs r2, #1
        lsl r12, r2, r1         @ r12 = bit in it
        mov r3, r6              @ r3 = pixels left
        add r2, r4, r5          @ r2 = x + y for the patterns
fr_x:
        ldrb r0, [r10]
        cmp r8, #1
        beq fr_black
        blo fr_white
        cmp r8, #2
        bne fr_dots
        tst r2, #3
        beq fr_black
fr_white:
        orr r0, r0, r12         @ White is a set bit
        b fr_store
fr_dots:
        tst r2, #1
        bne fr_next
fr_black:
        bic r0, r0, r12
fr_store:
        strb r0, [r10]
fr_next:
        adds r2, #1
        lsrs r12, r12, #1       @ Next pixel to the right is the
        bne fr_same             @ next lower bit
        mov r12, #0x80
        sub r10, r10, #1
fr_same:
        subs r3, #1
        bne fr_x
        adds r5, #1
        b fr_y
fr_done:
        pop {r4-r8, r10, pc}

set_mode:                       @ r0 = colour
        str r0, [r11, #U_MODE]
        bx lr

rect_c:                         @ fill_rect with colour r12
        str r12, [r11, #U_MODE]
        b fill_rect

outline:                        @ r0 = x, r1 = y, r2 = w, r3 = h, colour r12
        push {r4-r7, lr}        @ One-pixel frame
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
        str r12, [r11, #U_MODE]
        movs r3, #1
        bl fill_rect
        mov r0, r4
        add r1, r5, r7
        subs r1, #1
        mov r2, r6
        movs r3, #1
        bl fill_rect
        mov r0, r4
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        add r0, r4, r6
        subs r0, #1
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        pop {r4-r7, pc}

draw_mask:                      @ r0 = x, r1 = y, r2 = rows of 32 bits,
        push {r4-r8, r10, lr}   @ r3 = row count. Draws the set bits
        mov r4, r0              @ in the colour U_MODE (bit 0 leftmost)
        mov r5, r1
        mov r6, r2
        mov r7, r3
dm_row:
        cmp r7, #0
        beq dm_done
        ldr r10, [r6], #4
        mov r8, r4
dm_bit:
        cmp r10, #0
        beq dm_next
        tst r10, #1
        beq dm_skip
        mov r0, r8
        mov r1, r5
        ldr r2, [r11, #U_MODE]
        bl plot
dm_skip:
        lsr r10, r10, #1
        add r8, r8, #1
        b dm_bit
dm_next:
        adds r5, #1
        subs r7, #1
        b dm_row
dm_done:
        pop {r4-r8, r10, pc}

draw_piece:                     @ r0 = x, r1 = y, r2 = piece code
        push {r4-r6, lr}        @ Outline in the other colour, then the body
        mov r4, r0
        mov r5, r1
        mov r6, r2
        and r0, r6, #8
        movs r1, #1
        cmp r0, #0
        it ne
        movne r1, #0
        str r1, [r11, #U_MODE]
        and r0, r6, #7
        subs r0, #1
        movs r1, #104
        mul r0, r0, r1
        ldr r2, =HALOS
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        subs r0, r4, #1
        subs r1, r5, #1
        movs r3, #26
        bl draw_mask
        and r0, r6, #8
        movs r1, #0
        cmp r0, #0
        it ne
        movne r1, #1
        str r1, [r11, #U_MODE]
        and r0, r6, #7
        subs r0, #1
        movs r1, #96
        mul r0, r0, r1
        ldr r2, =SPRITES
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        mov r0, r4
        mov r1, r5
        movs r3, #24
        bl draw_mask
        pop {r4-r6, pc}

clear_screen:                   @ Whole screen white
        ldr r0, [r11, #U_LCD]
        movs r1, #240
        mvn r2, #0
cs_line:
        movs r3, #0
cs_byte:
        strb r2, [r0, r3]
        adds r3, #1
        cmp r3, #50
        blt cs_byte
        adds r0, #52
        subs r1, #1
        bne cs_line
        bx lr

refresh:
        ldr r3, =FORCED_REFRESH
        bx r3

write_line:                     @ r0 = screen line to send, done
        push {r4, lr}           @ the same way as DB48x itself
        ldr r1, [r11, #U_LCD]
        movs r2, #52
        mla r4, r0, r2, r1
        subs r4, #2             @ r4 = line header
        movs r1, #1
        strb r1, [r4]
        rsb r1, r0, #240
        strb r1, [r4, #1]       @ Line number, counted from the bottom
        mov r0, r4
        ldr r3, =LCD_WRITE_LINE
        blx r3
        movs r1, #0
        strb r1, [r4]
        pop {r4, pc}

send_lines:                     @ r0 = first line, r1 = last line
        push {r4, r5, lr}
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #239
        it gt
        movgt r1, #239
        mov r4, r0
        mov r5, r1
sl_loop:
        cmp r4, r5
        bgt sl_done
        mov r0, r4
        bl write_line
        adds r4, #1
        b sl_loop
sl_done:
        pop {r4, r5, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Text: 6x13 font. flags: 1 bold, 2 white on black, 4 double size
@ ----------------------------------------------------------------------------
draw_char:                      @ r0 = x, r1 = y, r2 = character, r3 = flags
        push {r4-r8, r10, lr}
        sub sp, sp, #12
        mov r4, r0
        mov r5, r1
        subs r2, #32
        cmp r2, #94
        bls dc_ok
        movs r2, #0
dc_ok:
        movs r0, #FH
        mul r2, r2, r0
        and r0, r3, #1          @ Extra bold (double size only): each row
        str r0, [sp, #8]        @ OR'ed with itself moved one pixel
        ldr r0, =FONT
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r6, r2, r0          @ r6 = glyph
        lsr r8, r3, #1
        and r8, r8, #1          @ r8 = 1 for white on black
        tst r3, #4
        beq dc_scale
        movs r7, #2             @ r7 = pixel size
        b dc_big
dc_scale:                       @ Normal size: write the pixels directly
        movs r7, #FH
dc_srow:
        ldrb r10, [r6], #1
        cmp r8, #0
        it ne
        eorne r10, r10, #FMASK
        ldr r0, [r11, #U_LCD]
        movs r1, #52
        mla r0, r5, r1, r0
        movw r1, #399
        sub r1, r1, r4
        add r2, r0, r1, lsr #3
        and r1, r1, #7
        movs r3, #1
        lsl r12, r3, r1
        movs r3, #FW
dc_spix:
        ldrb r0, [r2]
        tst r10, #1
        ite ne
        bicne r0, r0, r12
        orreq r0, r0, r12
        strb r0, [r2]
        lsr r10, r10, #1
        lsrs r12, r12, #1
        bne dc_ssame
        mov r12, #0x80
        subs r2, #1
dc_ssame:
        subs r3, #1
        bne dc_spix
        adds r5, #1
        subs r7, #1
        bne dc_srow
        add sp, sp, #12
        pop {r4-r8, r10, pc}
dc_big:
        movs r0, #FH
        str r0, [sp]
dc_row:
        ldrb r10, [r6], #1
        ldr r0, [sp, #8]
        cmp r0, #0
        beq dc_bnb
        orr r10, r10, r10, lsl #1
        and r10, r10, #FMASK
dc_bnb:
        movs r0, #0
        str r0, [sp, #4]
dc_col:
        ldr r0, [sp, #4]
        cmp r0, #FW
        bge dc_nrow
        lsr r1, r10, r0
        and r1, r1, #1
        eor r1, r1, r8
        str r1, [r11, #U_MODE]
        mul r0, r0, r7
        add r0, r4, r0
        mov r1, r5
        mov r2, r7
        mov r3, r7
        bl fill_rect
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        b dc_col
dc_nrow:
        add r5, r5, r7
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dc_row
        add sp, sp, #12
        pop {r4-r8, r10, pc}

draw_text:                      @ r0 = x, r1 = y, r2 = text address,
        push {r4-r7, lr}        @ r3 = flags -> r0 = x after the text
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dt_loop:
        ldrb r2, [r6], #1
        cmp r2, #0
        beq dt_done
        mov r0, r4
        mov r1, r5
        mov r3, r7
        bl draw_char
        adds r4, #FW
        tst r7, #4
        it ne
        addne r4, #FW
        b dt_loop
dt_done:
        mov r0, r4
        pop {r4-r7, pc}

text_at:                        @ Same with r2 = label of the text
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b draw_text

buf_at:                         @ Same with the text in U_BUF
        add r2, r11, #U_BUF
        b draw_text

@ Building text in a buffer: r0 = where to write, returns the new end
put_str:                        @ r1 = label of a text
        ldr r2, [r11, #U_BASE]
        add r1, r2
ps_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ps_done
        strb r2, [r0], #1
        b ps_loop
ps_done:
        strb r2, [r0]
        bx lr

put_num:                        @ r1 = number >= 0
        push {r4, lr}
        movs r2, #0             @ Count of digits pushed
pn_div:
        movs r3, #10
        udiv r12, r1, r3
        mls r3, r12, r3, r1
        adds r3, #48
        push {r3}
        adds r2, #1
        mov r1, r12
        cmp r1, #0
        bne pn_div
pn_out:
        pop {r3}
        strb r3, [r0], #1
        subs r2, #1
        bne pn_out
        movs r3, #0
        strb r3, [r0]
        pop {r4, pc}

put_sq:                         @ r1 = 0x88 square, like e4
        and r2, r1, #7
        adds r2, #97
        strb r2, [r0], #1
        lsr r2, r1, #4
        rsb r2, r2, #56
        strb r2, [r0], #1
        movs r2, #0
        strb r2, [r0]
        bx lr

put_move:                       @ r1 = history entry: move | type << 16
        push {r4, r5, lr}       @ | capture << 19 | check << 20
        mov r4, r1
        mov r5, r0
        ubfx r0, r4, #16, #3    @ r0 = piece type
        and r1, r4, #0x7F       @ from
        ubfx r2, r4, #7, #7     @ to
        cmp r0, #6
        bne pm_normal
        subs r3, r2, r1
        cmp r3, #2
        beq pm_short
        cmn r3, #2
        bne pm_normal
        ldr r1, =STR_OOO
        b pm_castle
pm_short:
        ldr r1, =STR_OO
pm_castle:
        mov r0, r5
        bl put_str
        b pm_check
pm_normal:
        cmp r0, #1
        beq pm_from
        ldr r3, [r11, #U_BASE]
        ldr r12, =PLETTERS
        add r3, r12
        ldrb r3, [r3, r0]
        strb r3, [r5], #1
pm_from:
        mov r0, r5
        and r1, r4, #0x7F
        bl put_sq
        movs r1, #45            @ -
        tst r4, #0x80000
        it ne
        movne r1, #120          @ x
        strb r1, [r0], #1
        ubfx r1, r4, #7, #7
        bl put_sq
        ubfx r1, r4, #16, #3
        cmp r1, #1
        bne pm_check
        ubfx r1, r4, #11, #3    @ Row of the target
        cmp r1, #0
        it ne
        cmpne r1, #7
        bne pm_check
        movs r1, #61            @ =Q
        strb r1, [r0], #1
        movs r1, #81
        strb r1, [r0], #1
pm_check:
        tst r4, #0x100000
        beq pm_done
        movs r1, #43            @ +
        strb r1, [r0], #1
pm_done:
        movs r1, #0
        strb r1, [r0]
        pop {r4, r5, pc}

put_score:                      @ r1 = score in centipawns
        push {r4, lr}
        movs r2, #43            @ +
        cmp r1, #0
        bge psc_pos
        movs r2, #45            @ -
        rsbs r1, r1, #0
psc_pos:
        strb r2, [r0], #1
        movw r2, #29000
        cmp r1, r2
        blt psc_cp
        movs r2, #35            @ #n: mate in n moves
        strb r2, [r0], #1
        movw r2, #MATE
        sub r1, r2, r1
        adds r1, #1
        lsrs r1, r1, #1
        bl put_num
        pop {r4, pc}
psc_cp:
        mov r4, r1
        movs r2, #100
        udiv r1, r4, r2
        bl put_num
        movs r2, #46            @ .
        strb r2, [r0], #1
        movs r2, #100
        udiv r1, r4, r2
        mls r1, r1, r2, r4
        movs r2, #10
        udiv r1, r1, r2
        adds r1, #48
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        pop {r4, pc}
        .ltorg

@ ============================================================================
@  Board drawing
@ ============================================================================
sq_xy:                          @ r0 = board square 0..63 -> r0 = x, r1 = y
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        and r1, r0, #7
        movs r2, #SQ
        mul r1, r1, r2
        adds r1, #BX
        lsrs r0, r0, #3
        mul r0, r0, r2
        adds r0, #BY
        mov r2, r0
        mov r0, r1
        mov r1, r2
        bx lr

to88:                           @ r0 = 0..63 -> 0x88 square
        lsr r1, r0, #3
        and r0, r0, #7
        orr r0, r0, r1, lsl #4
        bx lr

from88:                         @ r0 = 0x88 square -> 0..63
        lsr r1, r0, #4
        and r0, r0, #7
        orr r0, r0, r1, lsl #3
        bx lr

cursor_sq:                      @ -> r0 = board square under the cursor
        ldr r0, [r11, #U_CUR]
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bx lr

render_square:                  @ r0 = board square 0..63
        push {r4-r8, lr}
        mov r4, r0
        bl sq_xy
        mov r5, r0              @ r5 = x
        mov r6, r1              @ r6 = y
        lsr r0, r4, #3          @ Dark if row + column is odd
        add r0, r0, r4
        and r12, r0, #1
        lsl r12, r12, #1        @ 0 white or 2 grey
        mov r0, r5
        mov r1, r6
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        mov r0, r4
        bl to88
        ldrb r7, [r11, r0]      @ r7 = piece
        ldr r0, [r11, #U_HIDE]
        cmp r0, r4
        beq rs_marks
        cmp r7, #0
        beq rs_marks
        adds r0, r5, #2
        adds r1, r6, #2
        mov r2, r7
        bl draw_piece
rs_marks:
        ldr r8, [r11, #U_LAST]  @ Last move: corners
        cmp r8, #0
        beq rs_hint
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_corner
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_hint
rs_corner:
        mov r0, r5
        mov r1, r6
        bl draw_corners
rs_hint:
        ldr r0, [r11, #U_HINTN] @ Best suggestion: dotted frame
        cmp r0, #0
        beq rs_target
        ldr r8, [r11, #U_HINTM]
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_dots
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_target
rs_dots:
        adds r0, r5, #1
        adds r1, r6, #1
        movs r2, #SQ - 2
        movs r3, #SQ - 2
        movs r12, #3
        bl outline
        adds r0, r5, #2
        adds r1, r6, #2
        movs r2, #SQ - 4
        movs r3, #SQ - 4
        movs r12, #3
        bl outline
rs_target:
        ldr r0, [r11, #U_TGT0]  @ Legal target of the picked piece
        cmp r4, #32
        blt rs_tbit
        ldr r0, [r11, #U_TGT1]
rs_tbit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq rs_sel
        cmp r7, #0
        bne rs_tcap
        adds r0, r5, #11        @ Empty: a dot
        adds r1, r6, #12
        movs r2, #6
        movs r3, #4
        movs r12, #1
        bl rect_c
        adds r0, r5, #12
        adds r1, r6, #11
        movs r2, #4
        movs r3, #6
        movs r12, #1
        bl rect_c
        b rs_sel
rs_tcap:
        mov r0, r5              @ Capture: triangles in the corners
        mov r1, r6
        bl draw_triangles
rs_sel:
        ldr r0, [r11, #U_SEL]   @ Picked: double frame
        cmp r0, r4
        bne rs_cursor
        mov r0, r5
        mov r1, r6
        movs r2, #SQ
        movs r3, #SQ
        movs r12, #1
        bl outline
        adds r0, r5, #3
        adds r1, r6, #3
        movs r2, #SQ - 6
        movs r3, #SQ - 6
        movs r12, #1
        bl outline
rs_cursor:
        bl cursor_sq            @ Cursor: thick frame
        cmp r0, r4
        bne rs_done
        movs r7, #0
rs_cloop:
        add r0, r5, r7
        add r1, r6, r7
        rsb r2, r7, #SQ / 2
        lsl r2, r2, #1
        mov r3, r2
        movs r12, #1
        bl outline
        adds r7, #1
        cmp r7, #3
        blt rs_cloop
rs_done:
        pop {r4-r8, pc}

draw_corners:                   @ r0 = x, r1 = y of a square
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        adds r0, r4, #1
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        pop {r4, r5, pc}

draw_triangles:                 @ r0 = x, r1 = y: corner triangles
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        movs r6, #0             @ r6 = row in the triangle
dtr_loop:
        rsb r2, r6, #7          @ Width of this row
        mov r0, r4
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        mov r0, r4
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        adds r6, #1
        cmp r6, #7
        blt dtr_loop
        pop {r4-r6, pc}

refresh_square:                 @ r0 = board square: draw and send it
        push {r4, lr}
        mov r4, r0
        bl render_square
        mov r0, r4
        bl sq_xy
        mov r0, r1
        add r1, r1, #SQ - 1
        bl send_lines
        pop {r4, pc}

draw_board:
        push {r4, lr}
        movs r0, #BX - 2
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #0
        bl rect_c
        movs r0, #BX - 2
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #1
        bl outline
        movs r4, #0
db_loop:
        mov r0, r4
        bl render_square
        adds r4, #1
        cmp r4, #64
        blt db_loop
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Sliding a piece: r0 = piece, r1 = from, r2 = to, r3 = square to show
@  empty while it moves (all board squares 0..63)
@ ----------------------------------------------------------------------------
        .equ A_PIECE, 0
        .equ A_X0, 4
        .equ A_Y0, 8
        .equ A_X1, 12
        .equ A_Y1, 16
        .equ A_T0, 20
        .equ A_PX, 24
        .equ A_PY, 28
        .equ A_X, 32
        .equ A_Y, 36
        .equ A_T, 40
slide:
        push {r4-r8, lr}
        sub sp, sp, #48
        str r0, [sp, #A_PIECE]
        str r3, [r11, #U_HIDE]
        mov r4, r2
        mov r0, r1
        bl sq_xy
        adds r0, #2
        adds r1, #2
        str r0, [sp, #A_X0]
        str r1, [sp, #A_Y0]
        str r0, [sp, #A_PX]
        str r1, [sp, #A_PY]
        mov r0, r4
        bl sq_xy
        adds r0, #2
        adds r1, #2
        str r0, [sp, #A_X1]
        str r1, [sp, #A_Y1]
        bl now_ms
        str r0, [sp, #A_T0]
sd_frame:
        bl now_ms
        ldr r1, [sp, #A_T0]
        subs r0, r0, r1         @ r0 = time since the start
        movw r1, #ANIM_MS
        cmp r0, r1
        it hi
        movhi r0, r1
        str r0, [sp, #A_T]
        lsl r0, r0, #8          @ f = t / duration, 0..256
        udiv r0, r0, r1
        mul r1, r0, r0          @ Ease in and out: 3f^2 - 2f^3
        movw r2, #768
        sub r2, r2, r0, lsl #1
        mul r1, r1, r2
        lsr r6, r1, #16         @ r6 = eased f, 0..256
        ldr r0, [sp, #A_X0]
        ldr r1, [sp, #A_X1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_X]
        ldr r0, [sp, #A_Y0]
        ldr r1, [sp, #A_Y1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_Y]
        ldr r0, [sp, #A_PX]     @ Repaint under the old and new spots
        ldr r1, [sp, #A_PY]
        bl repaint_under
        ldr r0, [sp, #A_X]
        ldr r1, [sp, #A_Y]
        bl repaint_under
        ldr r0, [sp, #A_X]
        ldr r1, [sp, #A_Y]
        ldr r2, [sp, #A_PIECE]
        bl draw_piece
        ldr r0, [sp, #A_PY]     @ Send the lines that changed
        ldr r1, [sp, #A_Y]
        cmp r0, r1
        ite lt
        movlt r4, r0
        movge r4, r1
        ite lt
        movlt r5, r1
        movge r5, r0
        subs r0, r4, #1
        adds r1, r5, #24
        bl send_lines
        ldr r0, [sp, #A_X]
        str r0, [sp, #A_PX]
        ldr r0, [sp, #A_Y]
        str r0, [sp, #A_PY]
        ldr r0, [sp, #A_T]
        movw r1, #ANIM_MS
        cmp r0, r1
        blo sd_frame
        mvn r0, #0
        str r0, [r11, #U_HIDE]
        add sp, sp, #48
        pop {r4-r8, pc}

repaint_under:                  @ r0 = x, r1 = y of a piece: redraw the
        push {r4-r8, lr}        @ squares it covers (with its outline)
        subs r0, #1 + BX
        subs r1, #1 + BY
        movs r2, #SQ
        udiv r4, r0, r2         @ r4 = first column
        adds r0, #25
        udiv r5, r0, r2         @ r5 = last column
        udiv r6, r1, r2         @ r6 = first row
        adds r1, #25
        udiv r7, r1, r2         @ r7 = last row
        cmp r5, #7
        it gt
        movgt r5, #7
        cmp r7, #7
        it gt
        movgt r7, #7
ru_row:
        cmp r6, r7
        bgt ru_done
        mov r8, r4
ru_col:
        cmp r8, r5
        bgt ru_nrow
        add r0, r8, r6, lsl #3  @ Screen square -> board square
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bl render_square
        add r8, r8, #1
        b ru_col
ru_nrow:
        adds r6, #1
        b ru_row
ru_done:
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  Side panel
@ ============================================================================
status_text:                    @ -> r2 = label of the status line
        ldr r0, [r11, #U_MSG]
        cmp r0, #1
        bne st1
        ldr r2, =STR_THINK
        bx lr
st1:
        cmp r0, #2
        bne st2
        ldr r2, =STR_EXIT
        bx lr
st2:
        cmp r0, #3
        bne st3
        ldr r2, =STR_ILLEGAL
        bx lr
st3:
        cmp r0, #4
        bne st4
        ldr r2, =STR_LOOKING
        bx lr
st4:
        ldrb r1, [r11, #SIDE]
        ldr r3, [r11, #U_HUMAN]
        ldr r0, [r11, #U_STATUS]
        cmp r0, #3
        bne st4b
        ldr r2, =STR_DRAW
        bx lr
st4b:
        cmp r0, #4
        bne st4c
        ldr r2, =STR_TOOLONG
        bx lr
st4c:
        cmp r3, #16
        beq st_two
        cmp r0, #2
        bne st6
        ldr r2, =STR_WIN
        cmp r1, r3
        it eq
        ldreq r2, =STR_LOSE
        bx lr
st6:
        cmp r0, #1
        bne st7
        ldr r2, =STR_CHECK
        cmp r1, r3
        it eq
        ldreq r2, =STR_CHECKYOU
        bx lr
st7:
        ldr r2, =STR_EMPTY
        cmp r1, r3
        it eq
        ldreq r2, =STR_YOURMOVE
        bx lr
st_two:                         @ Two players: name the side
        cmp r0, #2
        bne st_t1
        ldr r2, =STR_BWINS      @ White to move and mated
        cmp r1, #0
        it ne
        ldrne r2, =STR_WWINS
        bx lr
st_t1:
        cmp r0, #1
        bne st_t0
        ldr r2, =STR_CHECKW
        cmp r1, #0
        it ne
        ldrne r2, =STR_CHECKB
        bx lr
st_t0:
        ldr r2, =STR_WMOVE
        cmp r1, #0
        it ne
        ldrne r2, =STR_BMOVE
        bx lr
        .ltorg

draw_panel:
        push {r4-r8, lr}
        movs r0, #PX0
        movs r1, #0
        movs r2, #400 - PX0
        movs r3, #240
        movs r12, #0
        bl rect_c
        movs r0, #PX            @ Title
        movs r1, #2
        ldr r2, =STR_CHESS
        movs r3, #5
        bl text_at
        add r0, r11, #U_BUF     @ You: White  Level 2, or Two players
        ldr r2, [r11, #U_HUMAN]
        cmp r2, #16
        bne dp_you
        ldr r1, =STR_TWO
        bl put_str
        b dp_line2
dp_you:
        ldr r1, =STR_YOU
        bl put_str
        ldr r1, =STR_WHITE
        ldr r2, [r11, #U_HUMAN]
        cmp r2, #0
        it ne
        ldrne r1, =STR_BLACK
        bl put_str
        ldr r1, =STR_LV
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        bl put_num
dp_line2:
        movs r0, #PX
        movs r1, #34
        movs r3, #0
        bl buf_at
        bl status_text          @ Status
        movs r0, #PX
        movs r1, #51
        movs r3, #0
        bl text_at

        @ Moves: the last five full moves, replayed from the start so
        @ that each one is written as it was played. The replay ends
        @ on the current position.
        ldr r4, [r11, #U_NHIST] @ r4 = plies played
        adds r0, r4, #1
        lsrs r5, r0, #1         @ r5 = full moves
        subs r5, #5
        it lt
        movlt r5, #0            @ r5 = first full move shown
        lsl r7, r5, #1          @ r7 = ply
        mov r0, r7
        bl goto_ply
        movs r6, #69            @ r6 = y
dp_mloop:
        cmp r7, r4
        bge dp_hints
        add r0, r11, #U_BUF     @ "12. Ng1-f3 Nb8-c6"
        lsr r1, r7, #1
        adds r1, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        mov r0, r7
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        mov r8, r0
        adds r7, #1
        cmp r7, r4
        bge dp_mdraw
        movs r1, #32
        strb r1, [r8], #1
        mov r0, r7
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        adds r7, #1
dp_mdraw:
        movs r0, #PX
        mov r1, r6
        movs r3, #0
        bl buf_at
        adds r6, #15
        b dp_mloop

dp_hints:
        ldr r4, [r11, #U_HINTN]
        cmp r4, #0
        beq dp_keys
        movs r0, #PX
        movs r1, #146
        ldr r2, =STR_HINTS
        movs r3, #0
        bl text_at
        movs r5, #0
dp_hloop:
        add r0, r11, #U_BUF
        adds r1, r5, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        add r0, r11, #U_HINTM
        ldr r0, [r0, r5, lsl #2]
        bl move_entry
        mov r1, r0
        mov r0, r8
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_HINTS
        ldr r1, [r1, r5, lsl #2]
        bl put_score
        movs r0, #PX
        movs r1, #15
        mul r1, r5, r1
        adds r1, #161
        movs r3, #0
        bl buf_at
        adds r5, #1
        cmp r5, r4
        blt dp_hloop
dp_keys:
        movs r0, #PX
        movs r1, #210
        ldr r2, =STR_KEYS1
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #225
        ldr r2, =STR_KEYS2
        movs r3, #0
        bl text_at
        pop {r4-r8, pc}
        .ltorg

move_entry:                     @ r0 = move -> r0 = entry as in the
        push {r4, lr}           @ history, for the current position
        mov r4, r0
        and r1, r4, #0x7F
        ldrb r2, [r11, r1]      @ Moving piece
        and r2, r2, #7
        orr r4, r4, r2, lsl #16
        ubfx r1, r0, #7, #7
        ldrb r3, [r11, r1]
        cmp r3, #0
        bne me_cap
        cmp r2, #1              @ A pawn changing file captures
        bne me_done
        and r3, r0, #7
        and r1, r1, #7
        cmp r1, r3
        beq me_done
me_cap:
        orr r4, r4, #0x80000
me_done:
        mov r0, r4
        pop {r4, pc}
        .ltorg

draw_all:                       @ Board and panel, whole screen
        push {r4, lr}
        bl clear_screen
        bl draw_board
        bl draw_panel
        bl refresh
        pop {r4, pc}

refresh_panel:
        push {r4, lr}
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ ============================================================================
@  Title screen -> r0 = 1 to play, 0 to quit
@ ============================================================================
title_screen:
        push {r4-r6, lr}
ts_draw:
        bl clear_screen
        movs r0, #200 - TITLE_W / 2
        movs r1, #6
        ldr r2, =TITLE
        ldr r3, [r11, #U_BASE]
        add r2, r3
        movs r3, #TITLE_H
        movs r12, #1
        str r12, [r11, #U_MODE]
        bl draw_mask_wide
        movs r0, #200 - 101     @ Credits
        movs r1, #48
        ldr r2, =STR_BY
        movs r3, #1
        bl text_at
        movs r0, #86            @ A rank of pieces
        movs r1, #74
        movs r2, #8 * SQ + 4
        movs r3, #SQ + 4
        movs r12, #1
        bl outline
        movs r4, #0
ts_rank:
        movs r0, #SQ
        mul r5, r4, r0
        adds r5, #88            @ r5 = x
        and r12, r4, #1
        lsl r12, r12, #1
        mov r0, r5
        movs r1, #76
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        ldr r0, [r11, #U_BASE]
        ldr r1, =TRANK
        add r0, r1
        ldrb r2, [r0, r4]
        adds r0, r5, #2
        movs r1, #78
        bl draw_piece
        adds r4, #1
        cmp r4, #8
        blt ts_rank

        movs r0, #60            @ Play as: 1 White  2 Black  3 Two players
        movs r1, #116
        ldr r2, =STR_PLAYAS
        movs r3, #0
        bl text_at
        ldr r4, [r11, #U_NEWSIDE]
        movs r0, #130
        movs r1, #116
        ldr r2, =STR_1W
        movs r3, #2
        cmp r4, #0
        it ne
        movne r3, #0
        bl text_at
        movs r0, #188
        movs r1, #116
        ldr r2, =STR_2B
        movs r3, #2
        cmp r4, #8
        it ne
        movne r3, #0
        bl text_at
        movs r0, #246
        movs r1, #116
        ldr r2, =STR_3P
        movs r3, #2
        cmp r4, #16
        it ne
        movne r3, #0
        bl text_at
        movs r0, #60            @ Level
        movs r1, #136
        ldr r2, =STR_LEVEL
        movs r3, #0
        bl text_at
        movs r0, #130
        movs r1, #136
        ldr r2, [r11, #U_LEVEL]
        adds r2, #48
        movs r3, #2
        bl draw_char
        movs r0, #148
        movs r1, #136
        ldr r2, =STR_PLUSMINUS
        movs r3, #0
        bl text_at
        movs r5, #160           @ ENTER, and F1 if a game is waiting
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_nosave
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_CONTINUE
        movs r3, #0
        bl text_at
        adds r5, #16
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_NEWGAME
        movs r3, #0
        bl text_at
        b ts_quitline
ts_nosave:
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_START
        movs r3, #0
        bl text_at
ts_quitline:
        adds r5, #16
        movs r0, #60
        mov r1, r5
        ldr r2, =STR_QUIT
        movs r3, #0
        bl text_at
        movs r0, #200 - 122
        movs r1, #218
        ldr r2, =STR_HELP
        movs r3, #0
        bl text_at
        bl refresh

ts_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq ts_quit
        cmp r0, #K_ENTER
        beq ts_enter
        cmp r0, #K_F1
        beq ts_f1
        cmp r0, #K_1
        bne ts_k2
        movs r1, #0
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k2:
        cmp r0, #K_2
        bne ts_k3
        movs r1, #8
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k3:
        cmp r0, #K_3
        bne ts_kup
        movs r1, #16
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_kup:
        ldr r1, [r11, #U_LEVEL]
        cmp r0, #K_ADD
        it ne
        cmpne r0, #K_UP
        bne ts_kdn
        cmp r1, #5
        it lt
        addlt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_kdn:
        cmp r0, #K_SUB
        it ne
        cmpne r0, #K_DOWN
        bne ts_key
        cmp r1, #1
        it gt
        subgt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_enter:                       @ ENTER: continue if a game is waiting
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_play
        movs r0, #2
        pop {r4-r6, pc}
ts_f1:                          @ F1: new game, only offered then
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq ts_key
ts_play:
        movs r0, #1
        pop {r4-r6, pc}
ts_quit:
        movs r0, #0
        pop {r4-r6, pc}

draw_mask_wide:                 @ r0 = x, r1 = y, r2 = bitmap with
        push {r4-r8, lr}        @ TITLE_WPR words per row, r3 = rows
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dmw_row:
        movs r8, #0
dmw_word:
        add r0, r4, r8, lsl #5
        mov r1, r5
        add r2, r6, r8, lsl #2
        movs r3, #1
        bl draw_mask
        add r8, r8, #1
        cmp r8, #TITLE_WPR
        blt dmw_word
        adds r5, #1
        add r6, r6, #TITLE_WPR * 4
        subs r7, #1
        bne dmw_row
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  The game
@ ============================================================================
new_game:
        push {r4, lr}
        ldr r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl start_position
        bl reset_state
        pop {r4, pc}

start_position:                 @ Board at the start of a game
        push {r4, lr}
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        add r0, r11, #TEXT
        movs r2, #70
sp_copy:
        ldrb r3, [r1], #1
        strb r3, [r0], #1
        subs r2, #1
        bne sp_copy
        bl parse
        pop {r4, pc}

goto_ply:                       @ r0 = n: position after the first n
        push {r4, r5, lr}       @ moves of the history
        mov r4, r0
        bl start_position
        movs r5, #0
gp_loop:
        cmp r5, r4
        bge gp_done
        add r0, r11, #HIST
        ldrh r0, [r0, r5, lsl #1]
        bl make
        adds r5, #1
        b gp_loop
gp_done:
        pop {r4, r5, pc}

entry_step:                     @ r0 = ply: play that move of the history
        push {r4, lr}           @ -> r0 = its entry (piece, capture, check)
        add r1, r11, #HIST
        ldrh r0, [r1, r0, lsl #1]
        mov r4, r0
        bl move_entry
        mov r1, r4
        mov r4, r0
        mov r0, r1
        bl make
        bl in_check
        cmp r0, #0
        it ne
        orrne r4, r4, #0x100000
        mov r0, r4
        pop {r4, pc}

reset_state:                    @ Fresh game state for the position
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_LAST]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        str r0, [r11, #U_HIDE]
        ldr r1, [r11, #U_HUMAN] @ Face your own pieces: turned for
        movs r0, #0             @ Black, cursor on your king's pawn
        movs r2, #52
        cmp r1, #8
        itt eq
        moveq r0, #1
        moveq r2, #51
        str r0, [r11, #U_FLIP]
        str r2, [r11, #U_CUR]
        bx lr

game_status:                    @ Status of the position: also a draw
        push {r4, lr}           @ (4) when the history is full
        bl status
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        blt gs_done
        cmp r0, #2
        it lt
        movlt r0, #4
gs_done:
        str r0, [r11, #U_STATUS]
        pop {r4, pc}

my_turn:                        @ -> r0 = 1 if a player moves now
        ldr r1, [r11, #U_HUMAN]
        movs r0, #1
        cmp r1, #16             @ Two players: always
        it eq
        bxeq lr
        ldrb r2, [r11, #SIDE]
        cmp r1, r2
        it ne
        movne r0, #0
        bx lr

game:
        push {r4-r8, lr}
gm_new_pos:
        bl game_status
        bl draw_all
gm_turn:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        bl my_turn
        cmp r0, #0
        bne gm_input
        movs r0, #1             @ My move
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl think
        movs r1, #0
        str r1, [r11, #U_MSG]
        cmp r0, #0
        beq gm_new_pos
        bl play_move
        b gm_new_pos

gm_input:
        bl wait_key
        mov r4, r0
        cmp r4, #K_EXIT
        bne gm_noexit
        ldr r0, [r11, #U_EXITARM]
        cmp r0, #0
        bne gm_leave
        movs r0, #1
        str r0, [r11, #U_EXITARM]
        movs r0, #2
        str r0, [r11, #U_MSG]
        bl refresh_panel
        b gm_input
gm_noexit:
        ldr r0, [r11, #U_EXITARM]
        ldr r1, [r11, #U_MSG]
        orrs r0, r0, r1
        beq gm_keys
        movs r0, #0             @ Clear the message
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        bl refresh_panel
gm_keys:
        cmp r4, #K_F3
        bne gm_kundo
        ldr r0, [r11, #U_FLIP]
        eor r0, r0, #1
        str r0, [r11, #U_FLIP]
        ldr r0, [r11, #U_CUR]
        rsb r0, r0, #63
        str r0, [r11, #U_CUR]
        bl draw_all
        b gm_input
gm_kundo:
        cmp r4, #K_F2
        it ne
        cmpne r4, #K_BSP
        bne gm_khint
        ldr r0, [r11, #U_SEL]
        cmp r0, #0
        blt gm_undo
        bl unpick
        b gm_input
gm_undo:
        bl take_back
        b gm_new_pos
gm_khint:
        cmp r4, #K_F1
        it ne
        cmpne r4, #K_ADD
        bne gm_kplay
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        movs r0, #4
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl suggest
        movs r0, #0
        str r0, [r11, #U_MSG]
        bl draw_all
        b gm_input
gm_kplay:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input
        ldr r5, [r11, #U_CUR]   @ Cursor keys
        mov r6, r5
        cmp r4, #K_8
        it ne
        cmpne r4, #K_UP
        bne gm_kdown
        cmp r5, #8
        it ge
        subge r6, #8
        b gm_move_cursor
gm_kdown:
        cmp r4, #K_2
        it ne
        cmpne r4, #K_DOWN
        bne gm_kleft
        cmp r5, #56
        it lt
        addlt r6, #8
        b gm_move_cursor
gm_kleft:
        cmp r4, #K_4
        bne gm_kright
        ands r0, r5, #7
        it ne
        subne r6, #1
        b gm_move_cursor
gm_kright:
        cmp r4, #K_6
        bne gm_kpick
        and r0, r5, #7
        cmp r0, #7
        it lt
        addlt r6, #1
        b gm_move_cursor
gm_kpick:
        cmp r4, #K_5
        it ne
        cmpne r4, #K_ENTER
        bne gm_input
        bl pick
        cmp r0, #0
        beq gm_input
        b gm_new_pos
gm_move_cursor:
        cmp r6, r5
        beq gm_input
        str r6, [r11, #U_CUR]
        ldr r0, [r11, #U_FLIP]  @ Redraw the old and new squares
        cmp r0, #0
        it ne
        rsbne r5, r5, #63
        mov r0, r5
        bl refresh_square
        bl cursor_sq
        bl refresh_square
        b gm_input
gm_leave:
        pop {r4-r8, pc}
        .ltorg

unpick:                         @ Drop the picked piece
        push {r4, lr}
        mvn r0, #0
        str r0, [r11, #U_SEL]
        movs r0, #0
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        bl draw_board
        bl refresh
        pop {r4, pc}

pick:                           @ 5 or ENTER -> r0 = 1 if a move was made
        push {r4-r6, lr}
        bl cursor_sq
        mov r4, r0              @ r4 = square
        bl to88
        mov r5, r0              @ r5 = 0x88 square
        ldrb r0, [r11, r5]
        cmp r0, #0
        beq pk_target
        and r0, r0, #8
        ldrb r1, [r11, #SIDE]   @ The side to move (always yours
        cmp r0, r1              @ when you can pick)
        bne pk_target
        str r4, [r11, #U_SEL]   @ One of yours: pick it
        mov r0, r4
        bl targets
        bl draw_board
        bl refresh
        movs r0, #0
        pop {r4-r6, pc}
pk_target:
        ldr r6, [r11, #U_SEL]
        cmp r6, #0
        blt pk_no
        ldr r0, [r11, #U_TGT0]
        cmp r4, #32
        blt pk_bit
        ldr r0, [r11, #U_TGT1]
pk_bit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq pk_illegal
        mov r0, r6
        bl to88
        orr r0, r0, r5, lsl #7
        bl play_move
        movs r0, #1
        pop {r4-r6, pc}
pk_illegal:
        movs r0, #3
        str r0, [r11, #U_MSG]
        bl refresh_panel
pk_no:
        movs r0, #0
        pop {r4-r6, pc}

targets:                        @ r0 = square 0..63: legal targets
        push {r4-r8, lr}
        bl to88
        mov r8, r0
        movs r0, #0
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
tg_loop:
        cmp r4, r5
        bhs tg_done
        ldrh r6, [r4]
        adds r4, #2
        and r0, r6, #0x7F
        cmp r0, r8
        bne tg_loop
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne tg_un
        lsr r0, r6, #7
        bl from88
        movs r1, #1
        and r2, r0, #31
        lsls r1, r2
        add r2, r11, #U_TGT0
        cmp r0, #32
        it ge
        addge r2, #4
        ldr r3, [r2]
        orrs r3, r1
        str r3, [r2]
tg_un:
        mov r0, r6
        mov r1, r7
        bl unmake
        b tg_loop
tg_done:
        pop {r4-r8, pc}

play_move:                      @ r0 = move: slide, make, record
        push {r4-r7, lr}
        mov r4, r0
        and r0, r4, #0x7F
        bl from88
        mov r6, r0              @ r6 = from 0..63
        lsr r0, r4, #7
        bl from88
        mov r7, r0              @ r7 = to 0..63
        bl clear_marks          @ Clean board, piece lifted
        str r6, [r11, #U_HIDE]
        bl draw_board
        bl refresh
        and r0, r4, #0x7F
        ldrb r0, [r11, r0]
        mov r1, r6
        mov r2, r7
        mov r3, r6
        bl slide
        mov r0, r4
        bl make
        ldr r0, [r11, #U_NHIST] @ Every move is kept (the game ends
        add r1, r11, #HIST      @ before the history is full)
        strh r4, [r1, r0, lsl #1]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        str r4, [r11, #U_LAST]
        bl clear_marks
        pop {r4-r7, pc}

clear_marks:
        movs r0, #0
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        bx lr

take_back:                      @ Undo your last move (and my reply)
        push {r4, lr}
        bl undo_one
        cmp r0, #0
        beq tb_done
        bl my_turn
        cmp r0, #0
        bne tb_done
        bl undo_one
tb_done:
        pop {r4, pc}

undo_one:                       @ -> r0 = 0 if nothing to undo
        push {r4-r7, lr}
        ldr r4, [r11, #U_NHIST]
        cmp r4, #0
        beq uo_none
        subs r4, #1
        str r4, [r11, #U_NHIST]
        add r1, r11, #HIST
        ldrh r5, [r1, r4, lsl #1] @ r5 = move to take back
        mov r0, r4              @ Replay the game up to before it
        bl goto_ply
        and r0, r5, #0x7F       @ Slide back: to -> from
        bl from88
        mov r6, r0
        lsr r0, r5, #7
        bl from88
        mov r7, r0
        and r0, r5, #0x7F
        ldrb r0, [r11, r0]
        mov r1, r7
        mov r2, r6
        mov r3, r6
        bl slide
        movs r0, #0             @ Previous move becomes the last one
        cmp r4, #0
        beq uo_last
        add r1, r11, #HIST
        subs r2, r4, #1
        ldrh r0, [r1, r2, lsl #1]
uo_last:
        str r0, [r11, #U_LAST]
        bl clear_marks
        movs r0, #1
        pop {r4-r7, pc}
uo_none:
        movs r0, #0
        pop {r4-r7, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Thinking: iterative deepening up to the level -> r0 = move
@ ----------------------------------------------------------------------------
think:
        push {r4-r6, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        str r0, [r11, #NODES]
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        ldr r4, [r11, #U_LEVEL]
        movs r5, #1
th_loop:
        mov r0, r5
        ldr r1, =-INF
        ldr r2, =INF
        movs r3, #0
        bl search
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne th_done
        ldr r0, [r11, #BEST]
        str r0, [r11, #U_BDONE]
        bl now_ms               @ Don't start a new pass after 8 s
        ldr r1, [r11, #U_T0]
        subs r0, r0, r1
        movw r1, #8000
        cmp r0, r1
        bhi th_done
        adds r5, #1
        cmp r5, r4
        ble th_loop
th_done:
        bl flush_keys
        ldr r0, [r11, #U_BDONE]
        cmp r0, #0
        it eq
        ldreq r0, [r11, #BEST]
        pop {r4-r6, pc}

@ Suggestions: the three best moves, searched 3 plies deep. Each move is
@ searched with the third best score so far as its lower bound
suggest:
        push {r4-r8, r10, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #NODES]
        add r4, r11, #MOVES
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        str r5, [r11, #MSP]
sg_loop:
        cmp r4, r5
        bhs sg_done
        ldrh r6, [r4]
        adds r4, #2
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne sg_un
        ldr r10, =-INF          @ r10 = score to beat
        ldr r0, [r11, #U_HINTN]
        cmp r0, #3
        blt sg_search
        ldr r10, [r11, #U_HINTS + 8]
sg_search:
        movs r0, #2
        ldr r1, =-INF
        rsbs r2, r10, #0
        movs r3, #1
        bl search
        rsbs r8, r0, #0         @ r8 = score of this move
        mov r0, r6
        mov r1, r7
        bl unmake
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne sg_done
        cmp r8, r10
        ble sg_loop
        mov r0, r6              @ Insert in the sorted list
        mov r1, r8
        bl add_hint
        b sg_loop
sg_un:
        mov r0, r6
        mov r1, r7
        bl unmake
        b sg_loop
sg_done:
        add r0, r11, #MOVES
        str r0, [r11, #MSP]
        bl flush_keys
        pop {r4-r8, r10, pc}

add_hint:                       @ r0 = move, r1 = score
        push {r4-r6, lr}
        ldr r4, [r11, #U_HINTN]
        cmp r4, #3
        it lt
        addlt r4, #1
        str r4, [r11, #U_HINTN]
        subs r4, #1             @ r4 = slot, moving up while better
ah_loop:
        cmp r4, #0
        beq ah_put
        add r2, r11, #U_HINTS
        subs r3, r4, #1
        ldr r5, [r2, r3, lsl #2]
        cmp r1, r5
        ble ah_put
        str r5, [r2, r4, lsl #2]
        add r2, r11, #U_HINTM
        ldr r5, [r2, r3, lsl #2]
        str r5, [r2, r4, lsl #2]
        subs r4, #1
        b ah_loop
ah_put:
        add r2, r11, #U_HINTS
        str r1, [r2, r4, lsl #2]
        add r2, r11, #U_HINTM
        str r0, [r2, r4, lsl #2]
        pop {r4-r6, pc}
        .ltorg

@ ============================================================================
@  Texts and tables
@ ============================================================================
STR_CHESS:      .asciz "Chess"
STR_BY:         .asciz "by Gery Vessere & Claude Code"
STR_PLAYAS:     .asciz "Play as"
STR_1W:         .asciz "1 White"
STR_2B:         .asciz "2 Black"
STR_3P:         .asciz "3 Two players"
STR_LEVEL:      .asciz "Level"
STR_PLUSMINUS:  .asciz "+ / -"
STR_START:      .asciz "ENTER   start a game"
STR_QUIT:       .asciz "EXIT    quit"
STR_HELP:       .asciz "In game: F1 hints  F2 undo  F3 flip"
STR_YOU:        .asciz "You: "
STR_WHITE:      .asciz "White"
STR_BLACK:      .asciz "Black"
STR_LV:         .asciz "  Level "
STR_TWO:        .asciz "Two players"
STR_THINK:      .asciz "Thinking..."
STR_EXIT:       .asciz "EXIT again to leave"
STR_ILLEGAL:    .asciz "Not a legal move"
STR_LOOKING:    .asciz "Looking for moves..."
STR_WIN:        .asciz "Checkmate, you win!"
STR_LOSE:       .asciz "Checkmate, I win"
STR_WWINS:      .asciz "Mate, White wins!"
STR_BWINS:      .asciz "Mate, Black wins!"
STR_DRAW:       .asciz "Stalemate, draw"
STR_TOOLONG:    .asciz "Draw: game too long"
STR_CHECK:      .asciz "Check!"
STR_CHECKYOU:   .asciz "Check! Your move"
STR_CHECKW:     .asciz "Check! White moves"
STR_CHECKB:     .asciz "Check! Black moves"
STR_YOURMOVE:   .asciz "Your move"
STR_WMOVE:      .asciz "White to move"
STR_BMOVE:      .asciz "Black to move"
STR_EMPTY:      .asciz ""
STR_HINTS:      .asciz "Suggestions"
STR_KEYS1:      .asciz "F1 hint  F2 undo"
STR_KEYS2:      .asciz "F3 flip  EXIT menu"
STR_OO:         .asciz "O-O"
STR_OOO:        .asciz "O-O-O"
STR_STARTPOS:   .asciz "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNRwKQkq-"
PLETTERS:       .byte 32, 80, 78, 66, 82, 81, 75, 32
TRANK:          .byte 4, 2, 3, 5, 6, 3, 2, 4
        .align 2

@ ============================================================================
@  The variables: ChessGame (an unfinished game) and ChessLog (all games)
@ ============================================================================
@  ChessGame is CHESS2, your side (w, b, or 2 for two players), the level,
@  the board flip (0 or 1), then every move as two characters: '0' plus
@  the square number (a8 is 0, h1 is 63) for where it starts and ends.
@  Older saves (the start position, then four characters like e2e4 per
@  move) are read too.
@  ChessLog gets one entry per game: who played and the result, then the
@  moves, like "1. e2-e4 e7-e5 2. Ng1-f3 Nb8-c6".
@  Reading a variable only creates temporaries, so it is done at the start.
@  Storing one moves this code, so quit does it last, as a jump to Evaluate.
@  Texts are built in SAVEBUF in parts of up to CWMAX bytes, pushed on the
@  RPL stack and joined with +, which also only creates temporaries.

load_game:                      @ Load ChessGame if there is one
        push {r4-r8, lr}
        movs r0, #0
        str r0, [r11, #U_SAVED]
        rpl Depth
        mov r4, r0
        ldr r0, =SRC_LOAD
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #SRC_LOAD_END - SRC_LOAD
        rpl Evaluate
        cmp r0, #0
        bne lg_done
        rpl Depth               @ Nothing new on the stack: no game
        cmp r0, r4
        ble lg_done
        movw r0, #WORK - HIST + 8
        str r0, [r11, #U_TLEN]  @ Read into the history area: each move
        add r0, r11, #HIST - 8  @ is stored behind the place it is read
        add r1, r11, #U_TLEN
        rpl PopText
        cmp r0, #0
        bne lg_done
        ldr r5, [r11, #U_TLEN]  @ r5 = length
        movw r0, #WORK - HIST + 8
        cmp r5, r0
        bgt lg_done
        add r6, r11, #HIST - 8  @ r6 = text
        ldr r1, =STR_SAVEHDR    @ CHESS2?
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
lg_hdr:
        ldrb r0, [r6, r2]
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne lg_v1
        adds r2, #1
        cmp r2, #6
        blt lg_hdr

        cmp r5, #9              @ CHESS2 + side, level, flip
        blt lg_done
        ldrb r0, [r6, #6]
        bl side_of_char
        ldrb r0, [r6, #7]
        ldrb r1, [r6, #8]
        bl level_flip
        movs r7, #9             @ Moves: two characters each
lg_move2:
        adds r0, r7, #2
        cmp r0, r5
        bgt lg_end
        ldrb r0, [r6, r7]
        subs r0, #48
        cmp r0, #63
        bhi lg_end
        bl to88
        mov r8, r0
        adds r0, r7, #1
        ldrb r0, [r6, r0]
        subs r0, #48
        cmp r0, #63
        bhi lg_end
        bl to88
        orr r0, r8, r0, lsl #7
        bl load_move
        cmp r0, #0
        beq lg_end
        adds r7, #2
        b lg_move2

lg_v1:                          @ Older save: it must start from the
        cmp r5, #77             @ start position, with no moves dropped
        blt lg_done
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
lg_v1pos:
        ldrb r0, [r6, r2]
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne lg_done
        adds r2, #1
        cmp r2, #70
        blt lg_v1pos
lg_v1off:
        ldrb r0, [r6, r2]
        cmp r2, #73
        blt lg_v1next
        cmp r0, #48             @ 0000 plies dropped
        bne lg_done
lg_v1next:
        adds r2, #1
        cmp r2, #77
        blt lg_v1off
        ldrb r0, [r6, #70]
        bl side_of_char
        ldrb r0, [r6, #71]
        ldrb r1, [r6, #72]
        bl level_flip
        movs r7, #77            @ Moves: four characters each
lg_move1:
        adds r0, r7, #4
        cmp r0, r5
        bgt lg_end
        add r0, r6, r7
        bl parse_sq
        mov r8, r0
        cmp r8, #0
        blt lg_end
        add r0, r6, r7
        adds r0, #2
        bl parse_sq
        cmp r0, #0
        blt lg_end
        orr r0, r8, r0, lsl #7
        bl load_move
        cmp r0, #0
        beq lg_end
        adds r7, #4
        b lg_move1
lg_end:
        bl game_status
        bl unfinished
lg_done:
        pop {r4-r8, pc}

side_of_char:                   @ r0 = w, b or 2: set the side and start
        push {r4, lr}           @ a game from the start position
        movs r1, #0
        cmp r0, #98             @ b
        it eq
        moveq r1, #8
        cmp r0, #50             @ 2
        it eq
        moveq r1, #16
        str r1, [r11, #U_HUMAN]
        str r1, [r11, #U_NEWSIDE]
        bl start_position
        bl reset_state
        pop {r4, pc}

level_flip:                     @ r0 = level digit, r1 = flip digit
        subs r0, #48
        cmp r0, #1
        blt lf_flip
        cmp r0, #5
        bgt lf_flip
        str r0, [r11, #U_LEVEL]
lf_flip:
        subs r1, #48
        and r1, r1, #1
        str r1, [r11, #U_FLIP]
        bx lr

load_move:                      @ r0 = move: play it if it is legal and
        push {r4, lr}           @ the history has room -> r0 = 0 if not
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        bge lm_no
        bl find_legal
        cmp r0, #0
        beq lm_no
        mov r4, r0
        bl make
        ldr r0, [r11, #U_NHIST]
        add r1, r11, #HIST
        strh r4, [r1, r0, lsl #1]
        adds r0, #1
        str r0, [r11, #U_NHIST]
        str r4, [r11, #U_LAST]
        movs r0, #1
        pop {r4, pc}
lm_no:
        movs r0, #0
        pop {r4, pc}

parse_sq:                       @ r0 = text like e2 -> r0 = 0x88 square,
        ldrb r1, [r0]           @ -1 if it is not a square
        subs r1, #97
        cmp r1, #7
        bhi ps_bad
        ldrb r2, [r0, #1]
        rsb r2, r2, #56         @ Row: '8' is 0
        cmp r2, #7
        bhi ps_bad
        orr r0, r1, r2, lsl #4
        bx lr
ps_bad:
        mvn r0, #0
        bx lr

find_legal:                     @ r0 = move -> r0 = move if legal, else 0
        push {r4-r8, lr}
        mov r8, r0
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        movs r6, #0
fl_loop:
        cmp r4, r5
        bhs fl_done
        ldrh r0, [r4]
        adds r4, #2
        cmp r0, r8
        bne fl_loop
        bl make
        mov r7, r0
        bl illegal_check
        mov r6, r0
        mov r0, r8
        mov r1, r7
        bl unmake
        cmp r6, #0
        ite eq
        moveq r6, r8
        movne r6, #0
fl_done:
        mov r0, r6
        pop {r4-r8, pc}

unfinished:                     @ U_SAVED = 1 if a game is in progress
        movs r2, #0
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge uf_set
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0
        it ne
        movne r2, #1
uf_set:
        str r2, [r11, #U_SAVED]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  Building a text on the RPL stack
@ ----------------------------------------------------------------------------
cw_begin:
        movs r0, #0
        str r0, [r11, #U_CWPOS]
        str r0, [r11, #U_CWN]
        bx lr

cw_char:                        @ r0 = character to add
        push {r4, lr}
        ldr r1, [r11, #U_CWPOS]
        add r2, r11, #SAVEBUF
        strb r0, [r2, r1]
        adds r1, #1
        str r1, [r11, #U_CWPOS]
        cmp r1, #CWMAX
        blt cwc_done
        bl cw_flush
cwc_done:
        pop {r4, pc}

cw_text:                        @ r0 = address of a text ending with 0
        push {r4, lr}
        mov r4, r0
cwt_loop:
        ldrb r0, [r4], #1
        cmp r0, #0
        beq cwt_done
        bl cw_char
        b cwt_loop
cwt_done:
        pop {r4, pc}

cw_label:                       @ r0 = label of a text ending with 0
        ldr r1, [r11, #U_BASE]
        add r0, r1
        b cw_text

cw_flush:                       @ Push what is in SAVEBUF, and join it to
        push {r4, lr}           @ the part pushed before
        ldr r1, [r11, #U_CWPOS]
        cmp r1, #0
        beq cwf_done
        add r0, r11, #SAVEBUF
        rpl PushText
        ldr r0, [r11, #U_CWN]
        cmp r0, #0
        beq cwf_first
        bl eval_plus
cwf_first:
        ldr r0, [r11, #U_CWN]
        adds r0, #1
        str r0, [r11, #U_CWN]
        movs r0, #0
        str r0, [r11, #U_CWPOS]
cwf_done:
        pop {r4, pc}

cw_end:                         @ The text is now on the RPL stack
        push {r4, lr}
        bl cw_flush
        ldr r0, [r11, #U_CWN]
        cmp r0, #0
        bne cwe_done
        add r0, r11, #SAVEBUF   @ Nothing written: an empty text
        movs r1, #0
        rpl PushText
cwe_done:
        movs r0, #0
        pop {r4, pc}

eval_plus:                      @ Join the two texts on the stack
        push {r4, lr}
        ldr r0, =SRC_PLUS
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #1
        rpl Evaluate
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  ChessGame and ChessLog texts
@ ----------------------------------------------------------------------------
build_save:                     @ Push the ChessGame text -> r0 = 0
        push {r4-r6, lr}
        bl cw_begin
        ldr r0, =STR_SAVEHDR
        bl cw_label
        ldr r1, [r11, #U_HUMAN]
        movs r0, #119           @ w
        cmp r1, #8
        it eq
        moveq r0, #98           @ b
        cmp r1, #16
        it eq
        moveq r0, #50           @ 2
        bl cw_char
        ldr r0, [r11, #U_LEVEL]
        adds r0, #48
        bl cw_char
        ldr r0, [r11, #U_FLIP]
        adds r0, #48
        bl cw_char
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
bs_mv:
        cmp r5, r4
        bge bs_done
        add r0, r11, #HIST
        ldrh r6, [r0, r5, lsl #1]
        and r0, r6, #0x7F
        bl from88
        adds r0, #48
        bl cw_char
        lsr r0, r6, #7
        bl from88
        adds r0, #48
        bl cw_char
        adds r5, #1
        b bs_mv
bs_done:
        bl cw_end
        pop {r4-r6, pc}

log_game:                       @ Add the game to the ChessLog text that
        push {r4-r8, lr}        @ waits on the RPL stack
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0              @ No moves: nothing to log
        beq lgm_done
        bl cw_begin
        ldr r4, [r11, #U_HUMAN] @ Who played
        cmp r4, #16
        bne lgm_vs
        ldr r0, =STR_LOG2P
        bl cw_label
        b lgm_result
lgm_vs:
        ldr r0, =STR_LOGW       @ White: You  Black: Chess level 2
        bl cw_label
        cmp r4, #0
        bne lgm_wchess
        ldr r0, =STR_LOGYOU
        bl cw_label
        ldr r0, =STR_LOGB
        bl cw_label
        bl log_chess
        b lgm_result
lgm_wchess:
        bl log_chess
        ldr r0, =STR_LOGB
        bl cw_label
        ldr r0, =STR_LOGYOU
        bl cw_label
lgm_result:
        ldr r0, =STR_LOGRES     @   Result: 1-0
        bl cw_label
        ldr r1, [r11, #U_STATUS]
        ldr r0, =STR_UNFIN      @ Left unfinished
        cmp r1, #2
        blt lgm_res
        ldr r0, =STR_DRAWN
        bne lgm_res
        ldrb r2, [r11, #SIDE]   @ Mate: the side to move lost
        ldr r0, =STR_WWON
        cmp r2, #0
        it eq
        ldreq r0, =STR_BWON
lgm_res:
        bl cw_label
        movs r0, #10
        bl cw_char

        movs r0, #0             @ The moves, replayed from the start
        bl goto_ply
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
lgm_mv:
        cmp r5, r4
        bge lgm_end
        tst r5, #1
        bne lgm_black
        cmp r5, #0              @ A new line every 6 full moves
        beq lgm_num
        movs r0, #12
        udiv r1, r5, r0
        mls r1, r1, r0, r5
        movs r0, #32
        cmp r1, #0
        it eq
        moveq r0, #10
        bl cw_char
lgm_num:
        add r0, r11, #U_BUF     @ 12.
        lsr r1, r5, #1
        adds r1, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        add r0, r11, #U_BUF
        bl cw_text
lgm_black:
        movs r0, #32
        bl cw_char
        mov r0, r5
        bl entry_step
        mov r1, r0
        add r0, r11, #U_BUF
        bl put_move
        add r0, r11, #U_BUF
        bl cw_text
        adds r5, #1
        b lgm_mv
lgm_end:
        movs r0, #10
        bl cw_char
        movs r0, #10
        bl cw_char
        bl cw_end
        ldr r0, [r11, #U_LOGN]  @ Join it to the games logged before
        cmp r0, #0
        beq lgm_first
        bl eval_plus
lgm_first:
        movs r0, #1
        str r0, [r11, #U_LOGN]
lgm_done:
        pop {r4-r8, pc}

log_chess:                      @ "Chess level 2"
        push {r4, lr}
        ldr r0, =STR_LOGCHESS
        bl cw_label
        ldr r0, [r11, #U_LEVEL]
        adds r0, #48
        bl cw_char
        pop {r4, pc}
        .ltorg

SRC_LOAD:       .ascii "IFERR 'ChessGame' RCL THEN DROP END"
SRC_LOAD_END:
SRC_SAVE:       .ascii "'ChessGame' STO"
SRC_SAVE_END:
SRC_SAVELOG:    .ascii "'ChessGame' STO IFERR 'ChessLog' RCL SWAP + THEN DROP END 'ChessLog' STO"
SRC_SAVELOG_END:
SRC_PURGE:      .ascii "IFERR 'ChessGame' PURGE THEN DROP END"
SRC_PURGE_END:
SRC_PURGELOG:   .ascii "IFERR 'ChessGame' PURGE THEN DROP END IFERR 'ChessLog' RCL SWAP + THEN DROP END 'ChessLog' STO"
SRC_PURGELOG_END:
SRC_PLUS:       .ascii "+"
STR_SAVEHDR:    .asciz "CHESS2"
STR_CONTINUE:   .asciz "ENTER   continue your game"
STR_NEWGAME:    .asciz "F1      start a new game"
STR_LOG2P:      .asciz "White and Black: two players"
STR_LOGW:       .asciz "White: "
STR_LOGB:       .asciz "  Black: "
STR_LOGYOU:     .asciz "You"
STR_LOGCHESS:   .asciz "Chess level "
STR_LOGRES:     .asciz "  Result: "
STR_WWON:       .asciz "1-0"
STR_BWON:       .asciz "0-1"
STR_DRAWN:      .asciz "1/2-1/2"
STR_UNFIN:      .asciz "* (unfinished)"
        .align 2

        .align 2
@ Font: X11 misc-fixed 7x14 bold (public domain). 14 bytes per character,
@ from space to tilde, bit 0 is the leftmost pixel
FONT:
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x0C0C0C0C, 0x000C0C0C, 0x00000C0C, 0x36363600
        .word 0x00000036, 0x00000000, 0x00000000, 0x3F1E1E1E, 0x1E3F1E1E, 0x00001E1E, 0x1E0C0000, 0x1C0E2D2D
        .word 0x1E2D2D2C, 0x0000000C, 0x0E1B3B36, 0x361C0408, 0x00001B37, 0x361C0000, 0x361C3636, 0x361B1B3B
        .word 0x0C000000, 0x000C0C0C, 0x00000000, 0x00000000, 0x0C183000, 0x0606060C, 0x0C0C0606, 0x06003018
        .word 0x3018180C, 0x30303030, 0x060C1818, 0x2D2D0000, 0x2D1E0C1E, 0x0000002D, 0x00000000, 0x0C0C0000
        .word 0x0C0C3F0C, 0x0000000C, 0x00000000, 0x00000000, 0x181C0000, 0x00000C18, 0x00000000, 0x00003F00
        .word 0x00000000, 0x00000000, 0x00000000, 0x0C0C0000, 0x30000000, 0x18183030, 0x060C0C0C, 0x03030306
        .word 0x331E0000, 0x33333333, 0x1E333333, 0x00000000, 0x0C0F0E0C, 0x0C0C0C0C, 0x00003F0C, 0x331E0000
        .word 0x18183033, 0x3F03060C, 0x00000000, 0x3033331E, 0x3330301C, 0x00001E33, 0x18100000, 0x1B1E1C18
        .word 0x18183F1B, 0x00000000, 0x1F03033F, 0x33303033, 0x00001E33, 0x361C0000, 0x331F0333, 0x1E333333
        .word 0x00000000, 0x181B333F, 0x0C0C0C0C, 0x00000C0C, 0x331E0000, 0x1E1E3333, 0x1E333333, 0x00000000
        .word 0x3333331E, 0x33303E33, 0x00000E1B, 0x00000000, 0x00000C0C, 0x000C0C00, 0x00000000, 0x18180000
        .word 0x1C000000, 0x000C1818, 0x30000000, 0x03060C18, 0x30180C06, 0x00000000, 0x00000000, 0x3F00003F
        .word 0x00000000, 0x03000000, 0x30180C06, 0x03060C18, 0x00000000, 0x1833331E, 0x000C0C0C, 0x00000C0C
        .word 0x361C0000, 0x2F2F2F3B, 0x3C063B2F, 0x00000000, 0x33333F1E, 0x333F3333, 0x00003333, 0x331F0000
        .word 0x331F1333, 0x1F333333, 0x00000000, 0x0333331E, 0x33030303, 0x00001E33, 0x1B0F0000, 0x33333333
        .word 0x0F1B3333, 0x00000000, 0x0303033F, 0x0303031F, 0x00003F03, 0x033F0000, 0x031F0303, 0x03030303
        .word 0x00000000, 0x0333331E, 0x33333B03, 0x00001E33, 0x33330000, 0x333F3333, 0x33333333, 0x00000000
        .word 0x0C0C0C3F, 0x0C0C0C0C, 0x00003F0C, 0x30300000, 0x30303030, 0x0E1B3330, 0x00000000, 0x070F1B33
        .word 0x1B0F0F07, 0x00003333, 0x03030000, 0x03030303, 0x3F030303, 0x00000000, 0x3F333321, 0x3333333F
        .word 0x00003333, 0x33330000, 0x3B373737, 0x33333B3B, 0x00000000, 0x3333331E, 0x33333333, 0x00001E33
        .word 0x331F0000, 0x1F333333, 0x03030303, 0x00000000, 0x3333331E, 0x3B373333, 0x20301E33, 0x331F0000
        .word 0x1B1F3333, 0x33333333, 0x00000000, 0x0633331E, 0x33180C0C, 0x00001E33, 0x0C3F0000, 0x0C0C0C0C
        .word 0x0C0C0C0C, 0x00000000, 0x33333333, 0x33333333, 0x00001E33, 0x33330000, 0x33333333, 0x0C1E1E33
        .word 0x00000000, 0x33333333, 0x3F3F3F33, 0x0000123F, 0x33330000, 0x0C0C1E1E, 0x33331E1E, 0x00000000
        .word 0x1E333333, 0x0C0C0C1E, 0x00000C0C, 0x303F0000, 0x0C0C1818, 0x3F030606, 0x3E000000, 0x06060606
        .word 0x06060606, 0x3E060606, 0x03030300, 0x0C0C0606, 0x3018180C, 0x3E003030, 0x30303030, 0x30303030
        .word 0x3E303030, 0x00331E0C, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x3F3F0000
        .word 0x180C0600, 0x00000000, 0x00000000, 0x00000000, 0x1E000000, 0x33363833, 0x00003E33, 0x03030000
        .word 0x33331F03, 0x1F333333, 0x00000000, 0x1E000000, 0x03030333, 0x00001E33, 0x30300000, 0x33333E30
        .word 0x3E333333, 0x00000000, 0x1E000000, 0x033F3333, 0x00001E33, 0x3C180000, 0x0C3F0C0C, 0x0C0C0C0C
        .word 0x00000000, 0x2E000000, 0x0E1B1B3B, 0x1E331F02, 0x03030000, 0x33331F03, 0x33333333, 0x00000000
        .word 0x0C000C0C, 0x0C0C0C0C, 0x00000C0C, 0x30300000, 0x30303000, 0x30303030, 0x00001C36, 0x13030303
        .word 0x1B0F0F1B, 0x00002333, 0x0C0C0000, 0x0C0C0C0C, 0x0C0C0C0C, 0x00000000, 0x1B000000, 0x3F3F3F3F
        .word 0x0000333F, 0x00000000, 0x33331F00, 0x33333333, 0x00000000, 0x1E000000, 0x33333333, 0x00001E33
        .word 0x00000000, 0x33331F00, 0x1F333333, 0x00000303, 0x3E000000, 0x33333333, 0x30303E33, 0x00000000
        .word 0x33331F00, 0x03030303, 0x00000000, 0x1E000000, 0x180C0633, 0x00001E33, 0x0C0C0000, 0x0C0C3F0C
        .word 0x380C0C0C, 0x00000000, 0x33000000, 0x33333333, 0x00003E33, 0x00000000, 0x33333300, 0x0C0C1E1E
        .word 0x00000000, 0x33000000, 0x3F3F3F33, 0x0000123F, 0x00000000, 0x1E333300, 0x33331E0C, 0x00000000
        .word 0x33000000, 0x1C363633, 0x0E1B181C, 0x00000000, 0x18303F00, 0x3F03060C, 0x38000000, 0x0C0C0C0C
        .word 0x0C0C060C, 0x380C0C0C, 0x0C0C0C00, 0x0C0C0C0C, 0x0C0C0C0C, 0x0E000C0C, 0x18181818, 0x18183018
        .word 0x0E181818, 0x3D2F2200, 0x00000011, 0x00000000, 0x00000000
        .align 2
@ Pieces P N B R Q K: 24 rows of 24 pixels, bit 0 leftmost
SPRITES:
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00003C00, 0x00007E00, 0x0000FF00, 0x0000FF00
        .word 0x0000FF00, 0x00007E00, 0x00003C00, 0x0000FF00, 0x0000FF00, 0x00003C00, 0x00007E00, 0x00007E00
        .word 0x0000FF00, 0x0001FF80, 0x0003FFC0, 0x0007FFE0, 0x000FFFF0, 0x000FFFF0, 0x00000000, 0x00000000
        .word 0x00000000, 0x00000000, 0x00006800, 0x0000FC00, 0x0001FE00, 0x0003FF00, 0x0007FF80, 0x000FFDC0
        .word 0x000FFFE0, 0x001FFFF0, 0x001FFFF8, 0x001FFE78, 0x001FFF30, 0x001FFF80, 0x000FFFC0, 0x0007FFC0
        .word 0x0003FFE0, 0x0001FFE0, 0x0003FFF0, 0x000FFFF0, 0x001FFFF8, 0x001FFFF8, 0x00000000, 0x00000000
        .word 0x00000000, 0x00001800, 0x00003C00, 0x00001800, 0x00003C00, 0x00007E00, 0x0000FF00, 0x0001EF80
        .word 0x0001F780, 0x0001FB80, 0x0001FF80, 0x0000FF00, 0x00007E00, 0x0000FF00, 0x00007E00, 0x00007E00
        .word 0x0000FF00, 0x0001FF80, 0x0003FFC0, 0x0007E7E0, 0x001F81F8, 0x001F00F8, 0x00000000, 0x00000000
        .word 0x00000000, 0x00000000, 0x00000000, 0x00073CE0, 0x00073CE0, 0x0007FFE0, 0x0007FFE0, 0x0003FFC0
        .word 0x0001FF80, 0x0001FF80, 0x0001FF80, 0x0001FF80, 0x0001FF80, 0x0001FF80, 0x0001FF80, 0x0001FF80
        .word 0x0003FFC0, 0x0007FFE0, 0x000FFFF0, 0x000FFFF0, 0x001FFFF8, 0x001FFFF8, 0x00000000, 0x00000000
        .word 0x00000000, 0x0030180C, 0x0030180C, 0x00111888, 0x001399C8, 0x00193C98, 0x0019BD98, 0x000DBDB0
        .word 0x000FFFF0, 0x000FFFF0, 0x0007FFE0, 0x0007FFE0, 0x0003FFC0, 0x0003FFC0, 0x0001FF80, 0x0003FFC0
        .word 0x0007FFE0, 0x0007FFE0, 0x000FFFF0, 0x000FFFF0, 0x001FFFF8, 0x001FFFF8, 0x00000000, 0x00000000
        .word 0x00001800, 0x00001800, 0x00007E00, 0x00007E00, 0x00001800, 0x00001800, 0x000799E0, 0x000FDBF0
        .word 0x001FDBF8, 0x001FE7F8, 0x001FFFF8, 0x001FFFF8, 0x000FFFF0, 0x0007FFE0, 0x0003FFC0, 0x0001FF80
        .word 0x0001FF80, 0x0003FFC0, 0x0007FFE0, 0x0007FFE0, 0x000FFFF0, 0x000FFFF0, 0x00000000, 0x00000000
@ Outlines: the pieces grown by one pixel, 26 rows from (-1, -1)
HALOS:
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x0000FC00, 0x0001FE00, 0x0003FF00, 0x0003FF00
        .word 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0001FE00
        .word 0x0003FF00, 0x0007FF80, 0x000FFFC0, 0x001FFFE0, 0x003FFFF0, 0x003FFFF0, 0x003FFFF0, 0x003FFFF0
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x0001F800, 0x0003FC00, 0x0007FE00, 0x000FFF00
        .word 0x001FFF80, 0x003FFFC0, 0x003FFFE0, 0x007FFFF0, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8
        .word 0x007FFFF0, 0x007FFFC0, 0x003FFFE0, 0x001FFFE0, 0x000FFFF0, 0x003FFFF0, 0x007FFFF8, 0x007FFFF8
        .word 0x007FFFF8, 0x007FFFF8, 0x00000000, 0x00000000, 0x00000000, 0x00007800, 0x0000FC00, 0x0000FC00
        .word 0x0000FC00, 0x0001FE00, 0x0003FF00, 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x0007FF80
        .word 0x0007FF80, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0003FF00, 0x0007FF80, 0x000FFFC0, 0x001FFFE0
        .word 0x007FFFF8, 0x007FFFF8, 0x007F87F8, 0x007F03F8, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000, 0x001FFFE0, 0x001FFFE0, 0x001FFFE0, 0x001FFFE0, 0x001FFFE0, 0x001FFFE0, 0x000FFFC0
        .word 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x0007FF80, 0x000FFFC0, 0x001FFFE0
        .word 0x003FFFF0, 0x003FFFF0, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x00000000, 0x00000000
        .word 0x00000000, 0x00F0783C, 0x00F0783C, 0x00F77BBC, 0x00FFFFFC, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8
        .word 0x007FFFF8, 0x003FFFF0, 0x003FFFF0, 0x003FFFF0, 0x001FFFE0, 0x001FFFE0, 0x000FFFC0, 0x000FFFC0
        .word 0x001FFFE0, 0x001FFFE0, 0x003FFFF0, 0x003FFFF0, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8
        .word 0x00000000, 0x00000000, 0x00007800, 0x00007800, 0x0001FE00, 0x0001FE00, 0x0001FE00, 0x0001FE00
        .word 0x001FFFE0, 0x003FFFF0, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8, 0x007FFFF8
        .word 0x003FFFF0, 0x001FFFE0, 0x000FFFC0, 0x000FFFC0, 0x001FFFE0, 0x001FFFE0, 0x003FFFF0, 0x003FFFF0
        .word 0x003FFFF0, 0x003FFFF0, 0x00000000, 0x00000000
@ Title lettering, 153 x 37 pixels, 5 words per row
        .equ TITLE_W, 153
        .equ TITLE_H, 37
        .equ TITLE_WPR, 5
TITLE:
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x03FF0000, 0x0007FF80, 0x00000000, 0x00000000, 0x00000000
        .word 0x3FFFE000, 0x0007FF80, 0x00000000, 0x00000000, 0x00000000
        .word 0xFFFFF800, 0x0007FF81, 0x00000000, 0x00000000, 0x00000000
        .word 0xFC07FE00, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0xF001FF00, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0xE000FF80, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0xC0007FC0, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0xC0003FC0, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0x80003FE0, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0x80003FE0, 0x0007F803, 0x00000000, 0x00000000, 0x00000000
        .word 0x80001FF0, 0x3F87F803, 0x03FC0000, 0x00FFF000, 0x0003FFC0
        .word 0x00001FF0, 0xFFE7F800, 0x0FFF8000, 0x07FFFE00, 0x001FFFF8
        .word 0x00001FF8, 0xFFF7F800, 0x3FFFE001, 0x07FFFF00, 0x001FFFFC
        .word 0x00001FF8, 0xFFFFF800, 0x7F8FF003, 0x07E07F80, 0x001F81FE
        .word 0x00001FF8, 0xFC1FF800, 0x7F07F803, 0x07803F80, 0x001E00FE
        .word 0x00001FF8, 0xFC0FF800, 0xFE03F803, 0x07801FC0, 0x001E007F
        .word 0x00001FF8, 0xF80FF800, 0xFE03FC07, 0x07001FC1, 0x001C007F
        .word 0x00001FF8, 0xF807F800, 0xFE03FC07, 0x07003FC1, 0x001C00FF
        .word 0x00001FF8, 0xF807F800, 0xFE03FE07, 0x00007FC1, 0x000001FF
        .word 0x00001FF8, 0xF807F800, 0xFE03FE07, 0x0003FFC3, 0x00000FFF
        .word 0x00001FF8, 0xF807F800, 0xFE03FE07, 0x003FFF83, 0x0000FFFE
        .word 0x00001FF8, 0xF807F800, 0xFFFFFE07, 0x00FFFF83, 0x0003FFFE
        .word 0x00001FF8, 0xF807F800, 0xFFFFFE07, 0x03FFFF03, 0x000FFFFC
        .word 0x00001FF0, 0xF807F800, 0xFFFFFE07, 0x07FFFE03, 0x001FFFF8
        .word 0x80001FF0, 0xF807F807, 0x0003FE07, 0x07FFF800, 0x001FFFE0
        .word 0xC0003FE0, 0xF807F807, 0x0003FE07, 0x0FFF8000, 0x003FFE00
        .word 0xC0003FE0, 0xF807F807, 0x0003FE07, 0x0FF80000, 0x003FE000
        .word 0xC0003FC0, 0xF807F803, 0xC003FC07, 0x0FF001C1, 0x003FC007
        .word 0xE0007FC0, 0xF807F803, 0xE003FC07, 0x0FF001C1, 0x003FC007
        .word 0xF000FF80, 0xF807F801, 0xE007F807, 0x0FF003C1, 0x003FC00F
        .word 0xF801FF00, 0xF807F800, 0xF00FF807, 0x07F003C0, 0x001FC00F
        .word 0x7E07FE00, 0xF807F800, 0x7C1FF007, 0x07FC0FC0, 0x001FF03F
        .word 0x3FFFF800, 0xFF3FFF00, 0x3FFFE03F, 0x03FFFFC0, 0x000FFFFF
        .word 0x1FFFE000, 0xFF3FFF00, 0x1FFF803F, 0x00FFFFC0, 0x0003FFFF
        .word 0x03FF0000, 0xFF3FFF00, 0x03FC003F, 0x003FFE00, 0x0000FFF8
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000

