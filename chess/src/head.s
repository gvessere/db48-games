@ ============================================================================
@  Chess for DB48x / DB50x - by Gery Vessere & Claude Code
@  The whole game in native ARM code: engine, screen, keys, animation.
@ ============================================================================
@
@  HOW TO LOAD IT
@  --------------
@  On the calculator:   "Chess.txt" RCL ASM 'Chess' STO    then run Chess
@  (Chess.txt is the compact copy of this source made by tools/minify.py.)
@  From a PC:           tools/cross.py makes Chess.48s, a state file that
@                       defines Chess directly: use Merge state on the
@                       calculator, no ASM step needed.
@
@  Needs the DB48x firmware that runs native code from RPL memory (the v3
@  assembler patch). Older builds copy native code into the small C heap
@  and stop with Out of memory.
@
@  HOW TO PLAY
@  -----------
@  Title screen: 1 White, 2 Black, 3 two players, + and - set the level,
@  ENTER starts (or continues an unfinished game), F1 new game, EXIT quits.
@  In game: 8 2 4 6 (or the arrows) move the cursor, 5 or ENTER picks a
@  piece and then its target. F1 or + shows three suggestions, F2 or
@  backspace takes back moves (back to the start), F3 turns the board,
@  EXIT twice goes back to the title. EXIT while I think makes me move now.
@  Pawns always promote to queens.
@
@  Variables: ChessGame keeps an unfinished game, ChessLog the moves of
@  every game played. Both are written when you quit.
@  While waiting for a key the calculator sleeps, and when the auto-off
@  time is up it switches off like DB48x does (screen inverted): press
@  EXIT to resume.
@
@  HOW THE PROGRAM IS ORGANISED
@  ----------------------------
@  The source is five files joined in this order by tools/build.sh:
@    head.s    this file: constants, the memory map, start and quit
@    engine.s  the chess engine: board, move generation, search
@    ui.s      keys, power, drawing, the board, the panel, the game loop
@    save.s    the ChessGame and ChessLog variables
@    data.s    font, piece pictures and title lettering (generated)
@
@  HOW IT RUNS ON THE CALCULATOR
@  -----------------------------
@  DB48x calls the code like a C function (ARM AAPCS calling convention):
@  r0 and r9 hold the address of a table of DB48x services (the native
@  API: PushText, PopText, Evaluate and so on, used through the rpl
@  pseudo-instruction). The code runs from wherever the Code object sits
@  in RPL memory, so it must be position independent: every address of
@  our own data is computed at run time from U_BASE (see start below).
@
@  The screen, the keyboard, timers and power are driven by calling DMCP,
@  the SwissMicros system library, at fixed addresses in flash: DMCP
@  keeps a table of entry points at its base address, and each function
@  is at a fixed offset from it (the same offsets as in HPTRISV).
@
@  All the program's variables live in one block on the processor stack
@  (WORK bytes), and register r11 points to its start for the whole run.
@  So [r11, #U_LEVEL] is the level, [r11, #HIST] the move history, etc.
@  The first 128 bytes are the chess board itself (0x88 layout, see
@  engine.s), which is why squares can be read with ldrb rX, [r11, sq].
@
@  Register use, everywhere in the program:
@    r11  the work area (never changed after start)
@    r9   the DB48x API table (kept as DB48x gave it, used by rpl)
@    r0-r3, r12, lr  scratch, as in any C function
@    r4-r8, r10  saved by each routine that uses them (push/pop)
@
@  For DM32/DM42n. For an original DM42 use DMCP = 0x08000201
@  and SDB = 0x10002000 (tools/cross.py --dm42 does this for you).
@ ============================================================================

        .syntax unified         @ Modern ARM syntax: one form for 16-bit and
        .thumb                  @ 32-bit instructions, Thumb-2 code (Cortex-M4)

@ ----------------------------------------------------------------------------
@  DMCP entry points. DMCP is the base of the system library's function
@  table; the +1 makes the address odd, which tells blx to stay in Thumb
@  mode. Each function is called with   ldr r3, =NAME   blx r3
@ ----------------------------------------------------------------------------
        .equ DMCP, 0x08000301
        .equ LCD_WRITE_LINE, DMCP + 32  @ Send one prepared line to the LCD
        .equ LINE_ADDR, DMCP + 40       @ Address of a line of the screen buffer
        .equ FORCED_REFRESH, DMCP + 52  @ Send the whole screen buffer
        .equ KEY_EMPTY, DMCP + 380      @ 1 if no key is waiting
        .equ KEY_POP, DMCP + 392        @ Take the next key code (0 if none)
        .equ SYS_DELAY, DMCP + 516      @ Wait some milliseconds
        .equ CURRENT_MS, DMCP + 524     @ Milliseconds since power-up
        .equ LCD_POWER_ON, DMCP + 24    @ Display power on
        .equ LCD_POWER_OFF, DMCP + 28   @ Display power off
        .equ RTC_WAKEUP_DELAY, DMCP + 228 @ Settle the clock after waking up
        .equ SYS_TIMER_DISABLE, DMCP + 500 @ Stop one of the system timers
        .equ SYS_CRITICAL_START, DMCP + 528 @ No interrupts until _END
        .equ SYS_CRITICAL_END, DMCP + 532
        .equ SYS_SLEEP, DMCP + 536      @ Low-power sleep until an event
        .equ LCD_REFRESH_WAIT, DMCP + 648 @ Wait until the LCD is updated

@ DMCP's system data block starts with calc_state, a word of flags that
@ DMCP and the program use to agree on power states (see power_wait).
        .equ SDB, 0x20000000    @ DMCP system data: calc_state is first
        .equ ST_RUNNING, 0x2    @ calc_state bits, as in dmcp.h
        .equ ST_SUSPENDED, 0x4  @ We have switched off (LCD off)
        .equ ST_OFF, 0x10       @ The calculator is off
        .equ ST_PGM_END, 0x200  @ Set by DMCP when auto-off time is up
        .equ ST_CLK_WKUP_ENABLE, 0x400 @ Wake up every second for the clock
        .equ ST_CLK_WKUP_FLAG, 0x1000  @ The clock woke us up
        .equ ST_POWER_CHANGE, 0x8000   @ USB power came or went

@ ----------------------------------------------------------------------------
@  Key codes, as returned by DMCP's key_pop. A key press gives its code,
@  releasing it gives 0, which the program ignores.
@ ----------------------------------------------------------------------------
        .equ K_ENTER, 13
        .equ K_BSP, 17          @ Backspace
        .equ K_UP, 18
        .equ K_8, 20
        .equ K_DOWN, 23
        .equ K_4, 24
        .equ K_5, 25
        .equ K_6, 26
        .equ K_1, 29
        .equ K_2, 30
        .equ K_3, 31
        .equ K_SUB, 32          @ The - key
        .equ K_EXIT, 33         @ EXIT, which is also ON
        .equ K_ADD, 37          @ The + key
        .equ K_F1, 38
        .equ K_F2, 39
        .equ K_F3, 40

@ ----------------------------------------------------------------------------
@  MEMORY MAP of the work area on the stack, addressed through r11.
@  Offsets are in bytes from r11.
@ ----------------------------------------------------------------------------
@  0..127    the board: 128 bytes in 0x88 layout (see engine.s)
@ Engine part (same layout as chess.s)
        .equ SIDE, 128          @ Side to move: 0 White, 8 Black
        .equ CASTLE, 129        @ Castling rights: 1 K, 2 Q, 4 k, 8 q
        .equ EPSQ, 130          @ En passant target square, 0xFF if none
        .equ KINGS, 132         @ 2 bytes: square of the white, black king
        .equ NODES, 136         @ Positions searched (to poll the keys)
        .equ BEST, 140          @ Best move found at the root of the search
        .equ MSP, 144           @ Move stack pointer: free space in MOVES
        .equ ABORT, 156         @ 1 when the search must stop now
        .equ TEXT, 168          @ 70-byte position text for parse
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
@ Big areas
        .equ MOVES, 512         @ Move lists of the search, 2 bytes a move,
        .equ MLIMIT, 1472       @ up to here (gen stops before it)
        .equ HIST, 1536         @ Every move of the game, 2 bytes each
        .equ HISTMAX, 600       @ Longest game kept (plies)
        .equ WORK, 2752         @ Size of the whole work area
        .equ SAVEBUF, MOVES + 512 @ Text buffer, 512 bytes (shares MOVES:
                                @ only used when no search is running)
        .equ CWMAX, 440         @ Push the text when it gets this long

@ Search constants. Scores are in centipawns (a pawn is 100).
        .equ INF, 32000         @ Bigger than any score
        .equ MATE, 30000        @ Mate score, minus the plies to reach it
        .equ MAXPLY, 24         @ Deepest ply of the capture search

@ Screen layout. The screen is 400 x 240 pixels, 1 bit per pixel.
        .equ FW, 7              @ Font: 7x14 bold
        .equ FH, 14
        .equ FMASK, 0x7F        @ The FW bits of a font row
        .equ BX, 8              @ Board left
        .equ BY, 8              @ Board top
        .equ SQ, 28             @ Square size
        .equ PX0, 238           @ Panel left edge (cleared area)
        .equ PX, 244            @ Panel text column
        .equ ANIM_MS, 260       @ Duration of a slide

@ ----------------------------------------------------------------------------
@  Entry point
@  DB48x calls this with r0 = r9 = native API table and lr = where to
@  return. It returns nothing on the stack (the game is run for its
@  effects), but it may leave a command to DB48x by tail-calling
@  Evaluate (see main_quit).
@ ----------------------------------------------------------------------------
start:
        push {r3-r11, lr}       @ Save what C code expects kept (r3 keeps
                                @ the stack 8-byte aligned: 10 registers)
        sub sp, sp, #WORK       @ Make room for the work area...
        mov r11, sp             @ ...and point r11 at it for the whole run
        adr r0, here            @ Labels are offsets from the start,
        ldr r1, =here           @ so find where the code starts
        subs r0, r0, r1         @ (real address of here) minus (offset of
                                @ here) = real address of offset 0
        str r0, [r11, #U_BASE]  @ Add U_BASE to a label to get its address
        b here
        .align 2                @ adr needs a word-aligned target
here:
        movs r0, #0             @ Where is line 0 of the screen buffer?
        ldr r3, =LINE_ADDR
        blx r3
        str r0, [r11, #U_LCD]
        movs r0, #2             @ Defaults: level 2,
        str r0, [r11, #U_LEVEL]
        movs r0, #0
        str r0, [r11, #U_HUMAN] @ you play White,
        str r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_LOGN]  @ nothing for ChessLog yet
        add r0, r11, #MOVES     @ The move stack starts empty
        str r0, [r11, #MSP]
        ldr r1, =SDB            @ No clock wakeups while we run: the
        ldr r0, [r1]            @ calculator only wakes up for keys
        and r2, r0, #ST_CLK_WKUP_ENABLE
        str r2, [r11, #U_CLKWK] @ (remember the bit to restore it at quit)
        bic r0, r0, #ST_CLK_WKUP_ENABLE
        str r0, [r1]
        bl new_game             @ A board for the replays below
        bl load_game            @ An unfinished game from last time?
        bl flush_keys           @ Forget keys pressed while loading

@ Main loop: title screen, then a game, then back to the title
main_title:
        bl title_screen         @ 0 quit, 1 new game, 2 continue
        cmp r0, #0
        beq main_quit
        cmp r0, #2
        beq main_play           @ Continue: the game is still in memory
        ldr r0, [r11, #U_SAVED] @ Starting over: the unfinished game
        cmp r0, #0              @ goes to ChessLog
        beq main_new
        bl log_game
main_new:
        bl new_game             @ Start position, new side and settings
main_play:
        bl game                 @ Play until the player leaves (EXIT EXIT)
        bl unfinished           @ Set U_SAVED: is the game still going?
        ldr r0, [r11, #U_SAVED] @ A finished game goes to ChessLog
        cmp r0, #0
        bne main_title          @ Unfinished: kept, offered next time
        bl log_game
        b main_title

@ Quitting. Storing a variable (STO) moves objects in RPL memory, and our
@ own Code object can move with them while it runs. So nothing is stored
@ while we run: the texts to store are pushed on the RPL stack, and the
@ very last thing we do is jump to Evaluate with a small RPL command that
@ stores them. Evaluate then returns straight to DB48x, not to us.
main_quit:
        bl clear_screen         @ Leave a blank screen, DB48x redraws it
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
        bl build_save           @ Push the ChessGame text
        cmp r0, #0
        bne mq_error            @ Could not push it (memory): just leave
        ldr r0, =SRC_SAVE       @ r0, r1 = command text and its length:
        movs r1, #SRC_SAVE_END - SRC_SAVE @ store ChessGame,
        cmp r4, #0
        beq mq_tail
        ldr r0, =SRC_SAVELOG    @ or store ChessGame and add to ChessLog
        movs r1, #SRC_SAVELOG_END - SRC_SAVELOG
        b mq_tail
mq_purge:
        ldr r0, =SRC_PURGE      @ No game to keep: purge ChessGame,
        movs r1, #SRC_PURGE_END - SRC_PURGE
        cmp r4, #0
        beq mq_tail
        ldr r0, =SRC_PURGELOG   @ or purge it and add to ChessLog
        movs r1, #SRC_PURGELOG_END - SRC_PURGELOG
mq_tail:
        ldr r2, [r11, #U_BASE]  @ Label offset -> real address
        add r0, r2
        ldr r12, [r9, #Evaluate] @ Address of DB48x's Evaluate service
        add sp, sp, #WORK       @ Free the work area and restore the
        pop {r3-r11, lr}        @ registers, with lr = DB48x's return
        bx r12                  @ Evaluate returns to DB48x directly
mq_error:
        add sp, sp, #WORK
        pop {r3-r11, pc}        @ Plain return to DB48x
        .ltorg                  @ Constants loaded by ldr rX, =value
