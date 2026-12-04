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
