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
@  Variables: ChessGame keeps an unfinished game, ChessGames every game
@  played (date and time, players, result, moves), ChessPlayers the names
@  of the players. They are all written when you quit.
@  The title screen also shows the players (4 and 5 choose them, Guest or
@  a name, or type a new one) and F2 lists the past games: pick one with
@  ENTER to replay it move by move, or F1 to resume it (F1 new game puts
@  the game in progress in that list, so it can be resumed later).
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
@    players.s the player names: the list, choosing, typing a new name
@    history.s the list of past games, their replay and resuming them
@    save.s    the ChessGame and ChessGames variables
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
        .equ RTC_READ, DMCP + 204       @ Read the clock: r0 = time, r1 = date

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
        .equ K_SHIFT, 28        @ The shift key (used when typing names)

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
        .equ U_LOGN, 356        @ Games recorded this run: their list of
                                @ records waits on the RPL stack
        .equ U_BUF, 360         @ 64-byte text buffer
        .equ U_SAVED, 424       @ 1 if a game is unfinished
        .equ U_NEWSIDE, 428     @ Your colour for a new game
        .equ U_TLEN, 432        @ Length for PopText
        .equ U_CWPOS, 436       @ Text being built: bytes in SAVEBUF,
        .equ U_CWN, 440         @ and texts already pushed
        .equ U_CLKWK, 444       @ Clock wakeup bit when we started
        .equ U_GDATE, 448       @ When the game started: YYYY-MM-DD HH:MM + 0
        .equ U_RTC, 468         @ Time from rtc_read (DMCP tm_t: hour, min,
                                @ sec, centiseconds, day of week)
        .equ U_RTCD, 476        @ Date from rtc_read (DMCP dt_t: year as a
                                @ halfword, month, day)
        .equ U_NPLAY, 480       @ Number of known players (0..PLAYMAX)
        .equ U_PDIRTY, 484      @ 1 if the player list changed (store it)
        .equ U_REPLAY, 488      @ 1 while a past game is replayed
        .equ U_RPLEN, 492       @ Plies in the game being replayed
        .equ U_HSTORED, 496     @ Games stored in ChessGames
        .equ U_HSEL, 500        @ Selected row of the game list (0 = newest)
        .equ U_HCACHE, 504      @ First row in the row cache, -1 if none
@ Big areas
        .equ MOVES, 512         @ Move lists of the search, 2 bytes a move,
        .equ MLIMIT, 1472       @ up to here (gen stops before it)
        .equ HIST, 1536         @ Every move of the game, 2 bytes each
        .equ HISTMAX, 600       @ Longest game kept (plies)
@ Player names and other things that did not fit below 512
        .equ W_NAME, 2752       @ White player of the game, 15 chars + 0
        .equ B_NAME, 2768       @ Black player of the game
        .equ PLAYERS, 2784      @ Known players, 16 bytes each, most
        .equ PLAYMAX, 10        @ recently chosen first, up to PLAYMAX
        .equ NAMEMAX, 12        @ Longest name that can be typed
        .equ U_SEL1, 2976       @ Player chosen for White (or for you):
        .equ U_SEL2, 2980       @ index in PLAYERS, -1 for Guest. SEL2 is
                                @ Black in two-player games
        .equ U_PSEL, 2984       @ Selected row of the player list
        .equ U_CAPS, 2988       @ Typing a name: 1 if the next letter is
                                @ a capital
        .equ U_RESULT, 2992     @ Result of the replayed game, 15 chars + 0
        .equ U_NAMEBUF, 3008    @ Name being typed, 15 chars + 0
        .equ U_GLIST, 3024      @ 1 if a list of game records waits on
                                @ the RPL stack (see log_game)
        .equ U_GREPL, 3028      @ 1 if that list holds all the games and
                                @ replaces ChessGames (after a resume)
        .equ WORK, 3072         @ Size of the whole work area
@ (Offsets added to r11 with add must be ARM modified immediates: a byte
@ shifted left, like 3072 = 0xC0 << 4. Those used with ldr/str need not.)
@ Areas shared while nothing else uses them
        .equ HROWS, MOVES       @ Row cache of the game list: HROWMAX rows
        .equ HROWMAX, 6         @ of 64 bytes (date, white, black, result)
        .equ LOADBUF, HIST - 64 @ A saved game is read here: the moves end
        .equ LOADCAP, W_NAME - LOADBUF @ up in HIST (1280 bytes)
        .equ SAVEBUF, MOVES + 512 @ Text buffer, 512 bytes (shares MOVES:
                                @ only used when no search is running)
        .equ CWMAX, 440         @ Push the text when it gets this long

@ Search constants. Scores are in centipawns (a pawn is 100).
        .equ INF, 32000         @ Bigger than any score
        .equ MATE, 30000        @ Mate score, minus the plies to reach it
        .equ MAXPLY, 24         @ Deepest ply of the capture search

@ Screen layout. The screen is 400 x 240 pixels, 1 bit per pixel.
        .equ FW, 9              @ Font: 9x15 bold
        .equ FH, 15
        .equ FMASK, 0x1FF       @ The FW bits of a font row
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
        str r0, [r11, #U_LOGN]  @ no game to add to ChessGames yet
        str r0, [r11, #U_GLIST]
        str r0, [r11, #U_GREPL]
        str r0, [r11, #U_REPLAY]
        add r0, r11, #MOVES     @ The move stack starts empty
        str r0, [r11, #MSP]
        ldr r1, =SDB            @ No clock wakeups while we run: the
        ldr r0, [r1]            @ calculator only wakes up for keys
        and r2, r0, #ST_CLK_WKUP_ENABLE
        str r2, [r11, #U_CLKWK] @ (remember the bit to restore it at quit)
        bic r0, r0, #ST_CLK_WKUP_ENABLE
        str r0, [r1]
        bl load_players         @ Names from ChessPlayers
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
        cmp r0, #0              @ goes to the game records
        beq main_new
        bl log_game
main_new:
        bl new_game             @ Start position, players, date and time
main_play:
        bl game                 @ Play until the player leaves (EXIT EXIT)
        bl unfinished           @ Set U_SAVED: is the game still going?
        ldr r0, [r11, #U_SAVED] @ A finished game goes to the records
        cmp r0, #0
        bne main_title          @ Unfinished: kept, offered next time
        bl log_game
        b main_title

@ Quitting. Storing a variable (STO) moves objects in RPL memory, and our
@ own Code object can move with them while it runs. So nothing is stored
@ while we run: what must be stored is pushed on the RPL stack, and the
@ very last thing we do is jump to Evaluate with an RPL command that
@ stores it all (SRC_QUIT in save.s). Evaluate then returns straight to
@ DB48x, not to us. The stack is then, from the bottom:
@    L  the new game records (a list), or 0 if no game was played.
@       After a resume (U_GREPL) it is the whole new ChessGames instead
@    P  the player list, or 0 if it did not change
@    G  the unfinished game (a text), or 0 to purge ChessGame
@ L is already there if games were played or one was resumed (U_GLIST).
@ SRC_QUIT adds L to ChessGames, SRC_QUITR stores it as ChessGames. If a push fails (no memory) the stack is not what SRC_QUIT
@ expects, so it is left as it is and nothing is stored.
@    r4 depth when we started quitting    r5 depth expected at the end
main_quit:
        bl clear_screen         @ Leave a blank screen, DB48x redraws it
        bl refresh
        ldr r1, =SDB            @ Clock wakeups back as they were
        ldr r0, [r1]
        ldr r2, [r11, #U_CLKWK]
        orr r0, r0, r2
        str r0, [r1]
        rpl Depth
        mov r4, r0
        adds r5, r4, #2         @ P and G to come,
        ldr r0, [r11, #U_GLIST]
        cmp r0, #0
        bne mq_players
        adds r5, #1             @ and L too: push 0 for it
        movs r0, #0
        rpl PushInteger
mq_players:
        bl players_push         @ P
        ldr r0, [r11, #U_SAVED] @ G: save the game, or 0 to forget the
        cmp r0, #0              @ old one
        bne mq_game
        movs r0, #0
        rpl PushInteger
        b mq_check
mq_game:
        bl build_save           @ Push the ChessGame text
mq_check:
        rpl Depth               @ Everything pushed?
        cmp r0, r5
        bne mq_error
        ldr r0, =SRC_QUIT       @ r0, r1 = command text and its length
        ldr r1, [r11, #U_GREPL] @ (SRC_QUITR when L replaces ChessGames)
        cmp r1, #0
        it ne
        ldrne r0, =SRC_QUITR
        ldr r2, [r11, #U_BASE]  @ (label offset -> real address; the
        add r0, r2              @ text ends with a zero)
        mov r4, r0
        bl cstrlen
        mov r1, r0
        mov r0, r4
        ldr r12, [r9, #Evaluate] @ Address of DB48x's Evaluate service
        add sp, sp, #WORK       @ Free the work area and restore the
        pop {r3-r11, lr}        @ registers, with lr = DB48x's return
        bx r12                  @ Evaluate returns to DB48x directly
mq_error:
        add sp, sp, #WORK
        pop {r3-r11, pc}        @ Plain return to DB48x
        .ltorg                  @ Constants loaded by ldr rX, =value

@ ============================================================================
@  Engine (from chess.s)
@ ============================================================================
@
@  THE BOARD
@  ---------
@  The board is the first 128 bytes of the work area, in the classic 0x88
@  layout: square = row * 16 + column, with row 0 = rank 8 (Black's back
@  rank) and row 7 = rank 1, column 0 = file a. Only columns 0..7 are real
@  squares: the right half of each 16-byte row is unused padding.
@
@      a8 = 0x00  b8 = 0x01 ... h8 = 0x07   (0x08..0x0F unused)
@      a7 = 0x10  ...                        ...
@      a1 = 0x70  ...           h1 = 0x77
@
@  Why 0x88: adding a direction to a square can never wrap silently
@  from one side of the board to the other. Any square off the board
@  has bit 3 (column 8..15) or bit 7 (row 8+ or negative) set, so the
@  single test   tst sq, #0x88   tells if a square is on the board.
@  Directions: -16 one rank up (towards rank 8), +16 down, -1 left, +1
@  right, and sums of these for diagonals and knight jumps.
@
@  THE PIECES
@  ----------
@  Each board byte is 0 for empty, or a piece code: type in bits 0..2
@  (1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king) plus 8 for a
@  black piece. So 1..6 are White's pieces, 9..14 Black's, and
@  (piece and 8) is the piece's colour, compared with SIDE (0 or 8).
@
@  THE MOVES
@  ---------
@  A move is 14 bits in a halfword: from | to << 7, both 0x88 squares
@  (which fit in 7 bits). Promotion is always to a queen, so a move needs
@  nothing more. Move lists are built on the move stack MOVES: MSP points
@  to the free space, each level of the search takes the space after its
@  parent's list and gives it back when it returns.
@
@  The generator gen makes pseudo-legal moves: moves that follow the
@  piece rules but may leave one's own king in check. The search makes
@  each move, calls illegal_check, and skips the move if the king is
@  attacked. This is simpler and faster than testing pins beforehand.
@
@  THE SEARCH
@  ----------
@  Negamax alpha-beta: the score is always from the point of view of the
@  side to move, so the score of a move is minus the score of the reply
@  position, and the window (alpha, beta) becomes (-beta, -alpha) one ply
@  down. At depth 0 the search goes on with captures and promotions only
@  (quiescence search) so it does not stop in the middle of an exchange.
@  The evaluation is material plus piece-square tables.
@ ============================================================================

@ ----------------------------------------------------------------------------
@  search: r0 depth, r1 alpha, r2 beta, r3 ply -> r0 score (side to move)
@  depth <= 0 is the quiescence search (captures and promotions only)
@  Locals: [sp] list start, [sp+4] legal count, [sp+8] move, [sp+12] undo,
@          [sp+16] score, [sp+20] no more captures to pick
@
@  Registers kept during the whole search:
@    r4 depth    r5 alpha (best score so far)    r6 beta    r7 ply
@    r8 next move to try in the list    r10 end of the list
@
@  Move ordering, which makes alpha-beta cut much more:
@    - at the root (ply 0), the best move of the previous iteration
@      (BEST) is tried first,
@    - then captures, best first by MVV-LVA (most valuable victim,
@      least valuable attacker): a selection sort that picks, each
@      time, the move with the highest 16 * victim - attacker, and
@      stops sorting once no capture is left ([sp+20] = 1).
@  Returns the score, or 0 if ABORT was set (the caller throws it away).
@ ----------------------------------------------------------------------------
search:
        push {r4-r8, r10, lr}
        sub sp, sp, #24         @ Room for the six locals listed above
        mov r4, r0              @ r4 = depth
        mov r5, r1              @ r5 = alpha
        mov r6, r2              @ r6 = beta
        mov r7, r3              @ r7 = ply from the root
        ldr r0, [r11, #NODES]   @ Count this position
        adds r0, #1
        str r0, [r11, #NODES]
        lsls r1, r0, #22        @ Low 10 bits zero: every 1024 positions,
        bne s_noint
        bl poll                 @ look at the keys and the clock
s_noint:
        ldr r0, [r11, #ABORT]   @ Stopped (EXIT or out of time)?
        cmp r0, #0
        bne s_ret0              @ Then return at once
        cmp r4, #0
        bgt s_full              @ depth > 0: normal search

@ Quiescence: the side to move can stand pat (keep the static score)
@ or try a capture, so the static score is a lower bound.
        bl eval                 @ r0 = static score
        cmp r0, r6              @ Already as good as beta: cut
        blt s_q1
        mov r5, r6              @ (fail hard: return beta)
        b s_ret
s_q1:
        cmp r0, r5              @ Better than alpha: it is the new alpha
        ble s_q2
        mov r5, r0
s_q2:
        cmp r7, #MAXPLY         @ Too deep: stop with what we have
        bge s_ret
        movs r1, #1             @ Generate captures and promotions only
        b s_gen
s_full:
        movs r1, #0             @ Generate all moves
s_gen:
        ldr r0, [r11, #MSP]     @ Our list starts at the free space
        str r0, [sp]            @ (remember it, to free it at the end)
        mov r8, r0              @ r8 = next move to try
        bl gen                  @ r0 = end of the list
        mov r10, r0             @ r10 = end of the list
        str r10, [r11, #MSP]    @ Children build their lists after ours
        movs r0, #0
        str r0, [sp, #4]        @ No legal move found yet
        str r0, [sp, #12]       @ (here: 1 if BEST was moved to the front)
        str r0, [sp, #20]       @ Captures still to sort
        cmp r7, #0
        bne s_loop              @ Not the root: no BEST to look for

@ At the root, find BEST in the list and swap it to the front
        ldr r1, [r11, #BEST]
        mov r0, r8
s_rf:
        cmp r0, r10
        bhs s_loop              @ Not found (first iteration): skip
        ldrh r2, [r0]
        cmp r2, r1
        beq s_rfswap
        adds r0, #2
        b s_rf
s_rfswap:
        ldrh r3, [r8]           @ Swap the first move and BEST
        strh r2, [r8]
        strh r3, [r0]
        movs r0, #1             @ Remember that the first move is BEST
        str r0, [sp, #12]

@ The move loop: pick the next move, make it, search it, unmake it
s_loop:
        cmp r8, r10
        bhs s_end               @ All moves tried
        ldr r0, [sp, #20]
        cmp r0, #0
        bne s_take              @ No captures left: take moves in order
        cmp r7, #0
        bne s_pick
        ldr r0, [sp]            @ At the root, the first move is BEST:
        cmp r0, r8              @ take it without sorting
        bne s_pick
        ldr r0, [sp, #12]
        cmp r0, #1
        beq s_take

@ Selection sort step: find the remaining move with the best capture
@ score 16 * victim - attacker (piece types 1..6), move it to r8.
s_pick:
        mov r0, r8              @ r0 = scan pointer
        movs r1, #0             @ r1 = best score found (0 = no capture)
        mov r2, r8              @ r2 = where the best move is
s_pk:
        cmp r0, r10
        bhs s_pkd
        ldrh r3, [r0]           @ r3 = move
        lsr r12, r3, #7         @ Target square
        ldrb r12, [r11, r12]    @ Piece on it (the victim, 0 if empty)
        and r12, r12, #7        @ Its type
        lsl r12, r12, #4        @ 16 * victim
        and lr, r3, #0x7F       @ From square
        ldrb lr, [r11, lr]      @ The moving piece (the attacker)
        and lr, lr, #7
        sub r12, r12, lr        @ 16 * victim - attacker
        cmp r12, r1             @ (negative for quiet moves: never picked)
        ble s_pkn
        mov r1, r12             @ Best so far
        mov r2, r0
s_pkn:
        adds r0, #2
        b s_pk
s_pkd:
        cmp r1, #0
        bne s_pks
        movs r0, #1             @ No capture left: stop sorting from now on
        str r0, [sp, #20]
        b s_take
s_pks:
        ldrh r0, [r2]           @ Swap the best capture to the front
        ldrh r1, [r8]
        strh r0, [r8]
        strh r1, [r2]
s_take:
        ldrh r0, [r8]           @ r0 = move to try
        add r8, r8, #2
        str r0, [sp, #8]
        bl make                 @ Play it, r0 = undo information
        str r0, [sp, #12]
        bl illegal_check        @ Did it leave our king in check?
        cmp r0, #0
        bne s_illegal
        ldr r0, [sp, #4]        @ One more legal move
        adds r0, #1
        str r0, [sp, #4]
        sub r0, r4, #1          @ Search the reply: depth - 1,
        rsbs r1, r6, #0         @ window (-beta, -alpha),
        rsbs r2, r5, #0
        add r3, r7, #1          @ one ply deeper
        bl search
        rsbs r0, r0, #0         @ Our score is minus the opponent's
        str r0, [sp, #16]
        ldr r0, [sp, #8]        @ Take the move back
        ldr r1, [sp, #12]
        bl unmake
        ldr r0, [r11, #ABORT]   @ Stopped meanwhile: the score is
        cmp r0, #0              @ meaningless, leave
        bne s_end
        ldr r0, [sp, #16]
        cmp r0, r5              @ Better than alpha?
        ble s_loop
        mov r5, r0              @ New best score
        cmp r7, #0
        bne s_nb
        ldr r1, [sp, #8]        @ At the root, it is the new best move
        str r1, [r11, #BEST]
s_nb:
        cmp r5, r6              @ Score >= beta: the opponent will avoid
        blt s_loop              @ this position, no need to try more
        b s_end                 @ (beta cutoff)
s_illegal:
        ldr r0, [sp, #8]        @ Illegal: take it back and go on
        ldr r1, [sp, #12]
        bl unmake
        b s_loop
s_end:
        ldr r0, [sp]            @ Give our move list back
        str r0, [r11, #MSP]
        cmp r4, #0
        ble s_ret               @ Quiescence: no legal capture is fine
        ldr r0, [sp, #4]
        cmp r0, #0
        bne s_ret               @ Some legal move was found
        bl in_check             @ No legal move: mate or stalemate
        cmp r0, #0
        beq s_ret0              @ Stalemate scores 0
        ldr r5, =-MATE          @ Mated: -MATE plus the ply, so that a
        add r5, r5, r7          @ quicker mate scores better for the winner
        b s_ret
s_ret0:
        movs r5, #0
s_ret:
        mov r0, r5              @ Return the score
        add sp, sp, #24
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  status: -> r0 status of the side to move (0 ok, 1 check, 2 mate, 3 stale)
@  Looks for one legal move (stops at the first one found). With a legal
@  move the result is in_check (0 or 1). Without one it is 2 if in check
@  (checkmate), 3 if not (stalemate).
@ ----------------------------------------------------------------------------
status:
        push {r4-r8, lr}
        ldr r4, [r11, #MSP]     @ r4 = scan pointer in a fresh list
        mov r0, r4
        movs r1, #0             @ All moves
        bl gen
        mov r5, r0              @ r5 = end of the list
        movs r6, #0             @ r6 = legal moves found
st_loop:
        cmp r4, r5
        bhs st_done
        ldrh r7, [r4]           @ r7 = move
        adds r4, #2
        mov r0, r7
        bl make
        mov r8, r0              @ r8 = undo
        bl illegal_check
        cmp r0, #0
        bne st_un
        adds r6, #1             @ Legal
st_un:
        mov r0, r7
        mov r1, r8
        bl unmake
        cmp r6, #0
        beq st_loop             @ Keep looking until one legal move
st_done:
        bl in_check             @ r0 = 1 if in check
        cmp r6, #0
        bne st_ret              @ Can move: 0 ok or 1 check
        cmp r0, #0
        beq st_stale
        movs r0, #2             @ In check and no move: mate
        b st_ret
st_stale:
        movs r0, #3             @ Not in check and no move: stalemate
st_ret:
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  illegal_check: r0 = 1 if the side that just moved left its king attacked
@  in_check:      r0 = 1 if the side to move is in check
@  KINGS holds the white king's square at +0 and the black one's at +1,
@  so colour / 8 (0 or 1) picks the right byte.
@ ----------------------------------------------------------------------------
illegal_check:
        push {r4, lr}
        ldrb r1, [r11, #SIDE]   @ r1 = side to move = the attacker
        eor r2, r1, #8          @ r2 = the side that just moved
        add r2, r11, r2, lsr #3 @ Its king's byte in KINGS
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

in_check:
        push {r4, lr}
        ldrb r2, [r11, #SIDE]   @ r2 = side to move (its king)
        eor r1, r2, #8          @ r1 = the other side = the attacker
        add r2, r11, r2, lsr #3
        ldrb r0, [r2, #KINGS]
        bl attacked
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  attacked: r0 square, r1 attacking colour (0 or 8) -> r0 = 1 if attacked
@  Looks outwards from the square, as if it were each kind of piece:
@  a pawn of ours there would capture where an enemy pawn attacks from,
@  a knight there sees the enemy knights that attack it, and so on.
@    r4 square    r5 attacker colour    r6, r7 piece codes looked for
@ ----------------------------------------------------------------------------
attacked:
        push {r4-r7, lr}
        mov r4, r0
        mov r5, r1
        cmp r5, #0
        bne at_pb
        add r2, r4, #15         @ White pawns attack upwards, so they sit
        add r3, r4, #17         @ one row below: square + 15 and + 17
        movs r6, #1             @ (white pawn)
        b at_p
at_pb:
        sub r2, r4, #15         @ Black pawns sit one row above
        sub r3, r4, #17
        movs r6, #9             @ (black pawn)
at_p:
        tst r2, #0x88           @ On the board?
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
        adr r1, ndirs           @ Knights: the eight jumps
        movs r2, #8
        orr r6, r5, #2          @ Enemy knight code
at_nl:
        ldrsb r3, [r1], #1      @ Next jump (signed byte)
        add r3, r3, r4
        tst r3, #0x88
        bne at_nn
        ldrb r0, [r11, r3]
        cmp r0, r6
        beq at_yes
at_nn:
        subs r2, #1
        bne at_nl
        adr r1, dirs            @ King: the eight neighbours
        movs r2, #8
        orr r6, r5, #6          @ Enemy king code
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
@ Sliders: walk each of the eight rays until a piece or the edge. The
@ first four directions in dirs are diagonals (bishop or queen), the
@ last four straight lines (rook or queen).
        adr r1, dirs
        movs r2, #8             @ r2 counts down 8..1: > 4 is a diagonal
        orr r7, r5, #5          @ r7 = enemy queen (both kinds of ray)
at_sl:
        ldrsb lr, [r1], #1      @ lr = direction
        orr r6, r5, #3          @ r6 = enemy bishop on diagonals,
        cmp r2, #4
        bgt at_s0
        orr r6, r5, #4          @ enemy rook on straight lines
at_s0:
        mov r3, r4
at_sr:
        add r3, r3, lr          @ Next square along the ray
        tst r3, #0x88
        bne at_sn               @ Edge: next ray
        ldrb r0, [r11, r3]
        cmp r0, #0
        beq at_sr               @ Empty: keep going
        cmp r0, r6              @ First piece met: is it an attacker?
        beq at_yes
        cmp r0, r7
        beq at_yes
at_sn:
        subs r2, #1
        bne at_sl
        movs r0, #0             @ Nothing attacks the square
        pop {r4-r7, pc}
at_yes:
        movs r0, #1
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  gen: r0 output pointer, r1 = 1 for captures and promotions only
@       -> r0 end of the list. Moves are pseudo-legal.
@  Scans the 64 squares for pieces of the side to move and writes their
@  moves. Stops early if the list would pass MLIMIT (never happens in
@  practice, but protects the history that follows MOVES).
@    r4 output pointer    r5 square    r6 side to move    r7 piece
@    r8 piece type        r10 captures-only flag
@  While generating a piece's moves:
@    r1 direction table pointer   r2 directions left   r3 1 if sliding
@    lr direction    r12 target square
@ ----------------------------------------------------------------------------
gen:
        push {r4-r8, r10, lr}
        mov r4, r0
        mov r10, r1
        ldrb r6, [r11, #SIDE]
        movs r5, #0             @ From a8
g_sq:
        tst r5, #0x88           @ Past h-file: jump to the next row
        beq g_on
        adds r5, #8
        cmp r5, #128
        bhs g_done              @ Past h1: all done
g_on:
        add r0, r11, #MLIMIT    @ List full?
        cmp r4, r0
        bhs g_done
        ldrb r7, [r11, r5]      @ r7 = piece on the square
        cmp r7, #0
        beq g_next              @ Empty
        and r0, r7, #8
        cmp r0, r6
        bne g_next              @ Not ours
        and r8, r7, #7          @ r8 = type, dispatch on it
        cmp r8, #1
        beq g_pawn
        cmp r8, #2
        beq g_knight
        cmp r8, #6
        beq g_king
        adr r1, dirs            @ Sliders: bishop takes the 4 diagonals,
        movs r3, #1             @ rook the 4 lines, queen all 8
        movs r2, #4
        cmp r8, #3
        beq g_dir               @ Bishop: dirs[0..3]
        cmp r8, #5
        bne g_rook
        movs r2, #8             @ Queen: dirs[0..7]
        b g_dir
g_rook:
        adds r1, #4             @ Rook: dirs[4..7]
        b g_dir
g_knight:
        adr r1, ndirs           @ Knight: 8 jumps, one step each
        movs r2, #8
        movs r3, #0
        b g_dir
g_king:
        adr r1, dirs            @ King: 8 directions, one step each
        movs r2, #8
        movs r3, #0
g_dir:
        ldrsb lr, [r1], #1      @ lr = next direction
        mov r12, r5
g_ray:
        add r12, r12, lr        @ Step
        tst r12, #0x88
        bne g_dnext             @ Off the board
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_empty
        and r0, r0, #8          @ A piece: ours blocks, theirs is a capture
        cmp r0, r6
        beq g_dnext
        orr r0, r5, r12, lsl #7 @ Write the capture from | to << 7
        strh r0, [r4], #2
        b g_dnext               @ A ray stops at the first piece
g_empty:
        cmp r10, #0             @ Quiet move: only in a full generation
        bne g_e2
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
g_e2:
        cmp r3, #0              @ Sliders go on along the ray
        bne g_ray
g_dnext:
        subs r2, #1
        bne g_dir
        cmp r8, #6              @ After the king's steps, try castling
        beq g_castle
g_next:
        adds r5, #1
        cmp r5, #128
        blo g_sq
g_done:
        mov r0, r4              @ Return the end of the list
        pop {r4-r8, r10, pc}

@ Castling: r8 = home row base (0x70 white, 0x00 black), r7 = rights
@ Conditions: the right is still there, the king is on e1/e8 and not in
@ check, the squares between king and rook are empty, and the square the
@ king crosses is not attacked (the landing square is checked later by
@ illegal_check, like any king move).
g_castle:
        cmp r10, #0
        bne g_next              @ Not in a captures-only list
        ldrb r7, [r11, #CASTLE]
        mov r8, #0x70           @ White: rank 1, rights in bits 0-1
        cmp r6, #0
        beq g_cw
        mov r8, #0              @ Black: rank 8, rights in bits 2-3
        lsr r7, r7, #2
g_cw:
        ands r7, r7, #3         @ r7 bit 0 king side, bit 1 queen side
        beq g_next
        add r0, r8, #4          @ King on its e-file square?
        cmp r5, r0
        bne g_next
        mov r0, r5              @ Not while in check
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        tst r7, #1              @ King side: f and g empty,
        beq g_cq
        add r0, r11, r8
        ldrb r1, [r0, #5]
        ldrb r2, [r0, #6]
        orrs r1, r1, r2
        bne g_cq
        add r0, r8, #5          @ and f not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_cq
        add r0, r8, #6          @ King e -> g
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
g_cq:
        tst r7, #2              @ Queen side: b, c and d empty,
        beq g_next
        add r0, r11, r8
        ldrb r1, [r0, #3]
        ldrb r2, [r0, #2]
        orrs r1, r1, r2
        ldrb r2, [r0, #1]
        orrs r1, r1, r2
        bne g_next
        add r0, r8, #3          @ and d not attacked
        eor r1, r6, #8
        bl attacked
        cmp r0, #0
        bne g_next
        add r0, r8, #2          @ King e -> c
        orr r0, r5, r0, lsl #7
        strh r0, [r4], #2
        b g_next

@ Pawns: r1 = forward step, r2 = start row
@ A pawn moves forward to an empty square (two from its start row if
@ both are empty), captures diagonally forward, or en passant onto
@ EPSQ. A move to the last row is a promotion: it is generated even in
@ a captures-only list, because promoting changes the material a lot.
g_pawn:
        cmp r6, #0
        bne g_pb
        movs r1, #0             @ White moves up: -16
        subs r1, #16
        movs r2, #6             @ and starts on row 6 (rank 2)
        b g_p0
g_pb:
        movs r1, #16            @ Black moves down: +16
        movs r2, #1             @ and starts on row 1 (rank 7)
g_p0:
        add r12, r5, r1         @ One step forward
        ldrb r0, [r11, r12]
        cmp r0, #0
        bne g_pcap              @ Blocked
        lsr r3, r12, #4         @ Row of the target
        cmp r3, #0
        beq g_ppro              @ Last row: promotion
        cmp r3, #7
        beq g_ppro
        cmp r10, #0
        bne g_pcap              @ Captures only: skip quiet pushes
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        lsr r3, r5, #4          @ On the start row?
        cmp r3, r2
        bne g_pcap
        add r12, r12, r1        @ Two steps, if empty too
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
        add r12, r5, r1         @ Captures: forward-left first,
        sub r12, r12, #1
        movs r3, #2             @ then forward-right (+2)
g_pc1:
        tst r12, #0x88
        bne g_pc2
        ldrb r0, [r11, r12]
        cmp r0, #0
        beq g_pep               @ Empty: maybe en passant
        and r0, r0, #8
        cmp r0, r6
        beq g_pc2               @ Our own piece
        orr r0, r5, r12, lsl #7
        strh r0, [r4], #2
        b g_pc2
g_pep:
        ldrb r0, [r11, #EPSQ]   @ The square a pawn just skipped?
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
@  Plays the move on the board and returns everything unmake needs to put
@  it back: the captured piece, the old castling rights, the old en
@  passant square and what kind of move it was. Also switches SIDE and
@  keeps KINGS up to date.
@    r1 from    r2 to    r3 moving piece    r4 piece on the target
@    r5 castling rights    r6 old en passant square    r7 undo word
@ ----------------------------------------------------------------------------
make:
        push {r4-r8, lr}
        and r1, r0, #0x7F       @ r1 = from
        lsr r2, r0, #7          @ r2 = to
        ldrb r3, [r11, r1]      @ r3 = piece moving
        ldrb r4, [r11, r2]      @ r4 = piece captured (0 if none)
        ldrb r5, [r11, #CASTLE]
        ldrb r6, [r11, #EPSQ]
        orr r7, r4, r5, lsl #8  @ Undo word: captured, castling,
        orr r7, r7, r6, lsl #16 @ en passant square (kind 0 for now)
        strb r3, [r11, r2]      @ Move the piece
        movs r0, #0
        strb r0, [r11, r1]
        movs r0, #0xFF          @ No en passant square unless a pawn
        strb r0, [r11, #EPSQ]   @ moves two squares below
        and r0, r3, #7
        cmp r0, #1
        bne mk_np               @ Not a pawn
        sub r0, r2, r1          @ Pawn: two squares forward?
        cmp r0, #32
        beq mk_dbl
        cmn r0, #32
        beq mk_dbl
        cmp r2, r6              @ To the en passant square, and the target
        bne mk_promo            @ was empty: an en passant capture
        cmp r4, #0
        bne mk_promo
        and r0, r1, #0x70       @ The captured pawn is beside us: our row,
        and r12, r2, #0x0F      @ the target's column
        orr r0, r0, r12
        ldrb r12, [r11, r0]
        orr r7, r7, r12         @ It goes in the undo word as the capture
        movs r12, #0
        strb r12, [r11, r0]     @ and leaves the board
        orr r7, r7, #0x01000000 @ kind 1
        b mk_rights
mk_dbl:
        add r0, r1, r2          @ The skipped square is halfway:
        lsr r0, r0, #1          @ (from + to) / 2
        strb r0, [r11, #EPSQ]
        b mk_rights
mk_promo:
        lsr r0, r2, #4          @ Reached row 0 or 7?
        cmp r0, #0
        beq mk_pq
        cmp r0, #7
        bne mk_rights
mk_pq:
        and r0, r3, #8          @ Becomes a queen of the same colour
        orr r0, r0, #5
        strb r0, [r11, r2]
        orr r7, r7, #0x03000000 @ kind 3
        b mk_rights
mk_np:
        cmp r0, #6
        bne mk_rights           @ Not a king either
        and r0, r3, #8          @ King: update its square in KINGS
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
        sub r0, r2, r1          @ Two squares sideways is castling
        cmp r0, #2
        beq mk_ck
        cmn r0, #2
        bne mk_rights
        sub r0, r1, #4          @ Queen side: rook a -> d
        sub r12, r1, #1
        b mk_cr
mk_ck:
        add r0, r1, #3          @ King side: rook h -> f
        add r12, r1, #1
mk_cr:
        ldrb lr, [r11, r0]      @ Move the rook too
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
        orr r7, r7, #0x02000000 @ kind 2
@ Castling rights: any move from or to e1, a1, h1, e8, a8 or h8 removes
@ the rights that square stands for (ctab lists square, rights to clear).
mk_rights:
        cmp r5, #0
        beq mk_side             @ No rights left: nothing to do
        adr r0, ctab
        movs r3, #6             @ Six entries
mk_rl:
        ldrb r12, [r0], #1      @ r12 = square
        ldrb lr, [r0], #1       @ lr = rights it controls
        cmp r12, r1
        beq mk_rc
        cmp r12, r2
        bne mk_rn
mk_rc:
        bic r5, r5, lr          @ Moved from or to it: rights gone
mk_rn:
        subs r3, #1
        bne mk_rl
        strb r5, [r11, #CASTLE]
mk_side:
        ldrb r0, [r11, #SIDE]   @ The other side's turn
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        mov r0, r7              @ Return the undo word
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  unmake: r0 move, r1 undo
@  The exact reverse of make, using the undo word it returned.
@    r2 from    r3 to    r4 piece to put back    r5 kind
@    r6 captured piece
@ ----------------------------------------------------------------------------
unmake:
        push {r4-r6, lr}
        and r2, r0, #0x7F       @ r2 = from
        lsr r3, r0, #7          @ r3 = to
        ldrb r4, [r11, r3]      @ r4 = piece now on the target
        lsr r5, r1, #24         @ r5 = kind
        cmp r5, #3
        bne um_1
        and r4, r4, #8          @ Promotion: it was a pawn
        orr r4, r4, #1
um_1:
        strb r4, [r11, r2]      @ Back to its square
        and r6, r1, #0xFF       @ r6 = captured piece
        cmp r5, #1
        bne um_2
        movs r0, #0             @ En passant: target square empty again,
        strb r0, [r11, r3]
        and r0, r2, #0x70       @ and the pawn goes back beside us
        and r12, r3, #0x0F
        orr r0, r0, r12
        strb r6, [r11, r0]
        b um_3
um_2:
        strb r6, [r11, r3]      @ Otherwise the capture (or 0) returns
        cmp r5, #2
        bne um_3
        sub r0, r3, r2          @ Castling: put the rook back
        cmp r0, #2
        bne um_cq
        add r0, r2, #1          @ King side: f -> h
        add r12, r2, #3
        b um_cr
um_cq:
        sub r0, r2, #1          @ Queen side: d -> a
        sub r12, r2, #4
um_cr:
        ldrb lr, [r11, r0]
        strb lr, [r11, r12]
        mov lr, #0
        strb lr, [r11, r0]
um_3:
        and r0, r4, #7          @ A king moved back: update KINGS
        cmp r0, #6
        bne um_4
        and r0, r4, #8
        add r0, r11, r0, lsr #3
        strb r2, [r0, #KINGS]
um_4:
        lsr r0, r1, #8          @ Old castling rights (strb keeps 8 bits)
        strb r0, [r11, #CASTLE]
        lsr r0, r1, #16         @ Old en passant square
        strb r0, [r11, #EPSQ]
        ldrb r0, [r11, #SIDE]   @ Same side to move as before
        eor r0, r0, #8
        strb r0, [r11, #SIDE]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  eval: -> r0 material + piece-square score for the side to move
@  For each piece: its value (pval) plus a bonus for its square (pst),
@  added for White and subtracted for Black, then negated if Black is
@  to move. The tables are written from White's side, rank 8 first, so
@  a white piece on 0x88 square s uses entry row * 8 + column, and a
@  black piece the mirrored row (index xor 0x38).
@    r4 total    r5 pst    r6 pval    r1 square    r7 table index
@ ----------------------------------------------------------------------------
eval:
        push {r4-r7, lr}
        movs r4, #0
        adr r5, pst
        adr r6, pval
        movs r1, #0
ev_l:
        tst r1, #0x88           @ Skip the padding half of each row
        beq ev_on
        adds r1, #8
        cmp r1, #128
        bhs ev_done
ev_on:
        ldrb r2, [r11, r1]      @ r2 = piece
        cmp r2, #0
        beq ev_n
        and r3, r2, #7          @ r3 = type
        lsr r7, r1, #1          @ 0x88 square -> 0..63:
        and r7, r7, #0x38       @ row * 8
        and r0, r1, #7          @ + column
        orr r7, r7, r0
        tst r2, #8
        beq ev_w
        eor r7, r7, #0x38       @ Black: mirror the rows
ev_w:
        sub r0, r3, #1          @ Table of this type: 64 bytes each
        add r12, r5, r0, lsl #6
        ldrsb r12, [r12, r7]    @ Square bonus (signed)
        lsl r0, r0, #1
        ldrh r0, [r6, r0]       @ Piece value
        add r0, r0, r12
        tst r2, #8
        beq ev_add
        subs r4, r4, r0         @ Black piece: minus
        b ev_n
ev_add:
        adds r4, r4, r0         @ White piece: plus
ev_n:
        adds r1, #1
        b ev_l
ev_done:
        ldrb r0, [r11, #SIDE]   @ From the side to move's point of view
        cmp r0, #0
        beq ev_r
        rsbs r4, r4, #0
ev_r:
        mov r0, r4
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  parse: position text -> board. r0 = 0 if OK
@  The text at TEXT is 70 characters:
@    64 squares, a8 to h8 then down to h1: PNBRQK for White, pnbrqk for
@       Black, anything else (we use .) for empty
@    1 side to move: w or b
@    4 castling rights: K, Q, k, q, or - for each
@    1 en passant file: a..h, or -
@  Fails (r0 = 1) if a king is missing.
@ ----------------------------------------------------------------------------
parse:
        push {r4-r7, lr}
        add r4, r11, #TEXT      @ r4 = the text
        movs r0, #0xFF          @ No kings seen yet
        strb r0, [r11, #KINGS]
        strb r0, [r11, #KINGS+1]
        movs r5, #0             @ r5 = square 0..63
pa_l:
        ldrb r0, [r4, r5]       @ Look the letter up in pchars
        adr r1, pchars
        movs r2, #0
pa_f:
        ldrb r3, [r1, r2]
        cmp r3, #0
        beq pa_none             @ End of the table: empty square
        cmp r3, r0
        beq pa_hit
        adds r2, #1
        b pa_f
pa_none:
        movs r6, #0
        b pa_put
pa_hit:
        adr r1, pcodes          @ Same position in pcodes: the piece code
        ldrb r6, [r1, r2]
pa_put:
        lsl r7, r5, #1          @ 0..63 -> 0x88: row * 16 + column
        and r7, r7, #0x70
        and r0, r5, #7
        orr r7, r7, r0
        strb r6, [r11, r7]
        and r0, r6, #7          @ Remember where the kings are
        cmp r0, #6
        bne pa_nk
        and r0, r6, #8
        add r0, r11, r0, lsr #3
        strb r7, [r0, #KINGS]
pa_nk:
        adds r5, #1
        cmp r5, #64
        blo pa_l
        ldrb r0, [r4, #64]      @ Side: b (98) is Black
        movs r1, #0
        cmp r0, #98
        bne pa_s
        movs r1, #8
pa_s:
        strb r1, [r11, #SIDE]
        movs r6, #0             @ Castling letters at 65..68
        movs r5, #65
pa_c:
        ldrb r0, [r4, r5]
        cmp r0, #75             @ K
        bne pa_c1
        orr r6, r6, #1
pa_c1:
        cmp r0, #81             @ Q
        bne pa_c2
        orr r6, r6, #2
pa_c2:
        cmp r0, #107            @ k
        bne pa_c3
        orr r6, r6, #4
pa_c3:
        cmp r0, #113            @ q
        bne pa_c4
        orr r6, r6, #8
pa_c4:
        adds r5, #1
        cmp r5, #69
        blo pa_c
        strb r6, [r11, #CASTLE]
        ldrb r0, [r4, #69]      @ En passant file a..h -> 0..7
        subs r0, #97
        cmp r0, #7
        bhi pa_noep             @ (unsigned: also catches the -)
        ldrb r1, [r11, #SIDE]
        cmp r1, #0
        bne pa_epb
        adds r0, #0x20          @ White to move: the square is on rank 6
        b pa_ep
pa_epb:
        adds r0, #0x50          @ Black to move: on rank 3
pa_ep:
        strb r0, [r11, #EPSQ]
        b pa_k
pa_noep:
        movs r0, #0xFF
        strb r0, [r11, #EPSQ]
pa_k:
        movs r0, #1             @ Both kings found?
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
@ dirs: the 4 diagonals, then the 4 straight directions (bishops use the
@ first four, rooks the last four, queens and kings all eight)
dirs:   .byte -17, -15, 15, 17, -16, -1, 1, 16
@ ndirs: the 8 knight jumps
ndirs:  .byte -33, -31, -18, -14, 14, 18, 31, 33
@ ctab: square, castling rights lost when a move starts or ends there
@ e8 -> k and q, a8 -> q, h8 -> k, a1 -> Q, h1 -> K, e1 -> K and Q
ctab:   .byte 0x74, 3, 0x04, 12, 0x77, 1, 0x70, 2, 0x07, 4, 0x00, 8
@ pval: piece values in centipawns, P N B R Q K (the king is never taken)
pval:   .hword 100, 320, 330, 500, 900, 0
@ pchars / pcodes: the letters P N B R Q K p n b r q k and their codes
pchars: .byte 80, 78, 66, 82, 81, 75, 112, 110, 98, 114, 113, 107, 0
pcodes: .byte 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14
        .align 2
@ Piece-square tables, rank 8 first, from White's side
@ One 8 x 8 table per piece type, in the order P N B R Q K, bonuses in
@ centipawns. They push pawns forward and to the centre, bring knights
@ and bishops off the edges, put rooks on the 7th rank, and keep the
@ king tucked away behind its pawns (good for the opening and middle
@ game, where a calculator engine at this depth plays most of its moves).
pst:
@ Pawns
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte  50, 50, 50, 50, 50, 50, 50, 50
        .byte  10, 10, 20, 30, 30, 20, 10, 10
        .byte   5,  5, 10, 25, 25, 10,  5,  5
        .byte   0,  0,  0, 20, 20,  0,  0,  0
        .byte   5, -5,-10,  0,  0,-10, -5,  5
        .byte   5, 10, 10,-20,-20, 10, 10,  5
        .byte   0,  0,  0,  0,  0,  0,  0,  0

@ Knights
        .byte -50,-40,-30,-30,-30,-30,-40,-50
        .byte -40,-20,  0,  0,  0,  0,-20,-40
        .byte -30,  0, 10, 15, 15, 10,  0,-30
        .byte -30,  5, 15, 20, 20, 15,  5,-30
        .byte -30,  0, 15, 20, 20, 15,  0,-30
        .byte -30,  5, 10, 15, 15, 10,  5,-30
        .byte -40,-20,  0,  5,  5,  0,-20,-40
        .byte -50,-40,-30,-30,-30,-30,-40,-50

@ Bishops
        .byte -20,-10,-10,-10,-10,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5, 10, 10,  5,  0,-10
        .byte -10,  5,  5, 10, 10,  5,  5,-10
        .byte -10,  0, 10, 10, 10, 10,  0,-10
        .byte -10, 10, 10, 10, 10, 10, 10,-10
        .byte -10,  5,  0,  0,  0,  0,  5,-10
        .byte -20,-10,-10,-10,-10,-10,-10,-20

@ Rooks
        .byte   0,  0,  0,  0,  0,  0,  0,  0
        .byte   5, 10, 10, 10, 10, 10, 10,  5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte  -5,  0,  0,  0,  0,  0,  0, -5
        .byte   0,  0,  0,  5,  5,  0,  0,  0

@ Queens
        .byte -20,-10,-10, -5, -5,-10,-10,-20
        .byte -10,  0,  0,  0,  0,  0,  0,-10
        .byte -10,  0,  5,  5,  5,  5,  0,-10
        .byte  -5,  0,  5,  5,  5,  5,  0, -5
        .byte   0,  0,  5,  5,  5,  5,  0, -5
        .byte -10,  5,  5,  5,  5,  5,  0,-10
        .byte -10,  0,  5,  0,  0,  0,  0,-10
        .byte -20,-10,-10, -5, -5,-10,-10,-20

@ King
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
@  Keys come from DMCP's key buffer: key_empty says whether a key is
@  waiting, key_pop takes the oldest one. A key press gives a code from
@  1 to 44 (see the K_ constants in head.s), a release gives 0.

@ ----------------------------------------------------------------------------
@  wait_key: -> r0 = next key pressed (1..44)
@  Sleeps in power_wait until something happens, then takes the key.
@  Releases (0) and anything above 44 are skipped.
@ ----------------------------------------------------------------------------
wait_key:                       @ -> r0 = next key pressed
        push {r4, lr}           @ (r4 only keeps the stack 8-byte aligned)
wk_loop:
        bl power_wait           @ Sleep until there is a key
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #0
        ble wk_loop             @ A release, or nothing after all
        cmp r0, #44             @ Ignore releases and odd codes
        bgt wk_loop
        pop {r4, pc}

@ Wait for a key in the lowest power state, and handle the auto-off
@ timer, like DB48x's power_check(): when DMCP asks us to stop
@ (STAT_PGM_END), invert the screen so that it shows we are off, switch
@ the LCD off and sleep. Only EXIT (ON) wakes the calculator up then,
@ that key is dropped and the screen comes back as it was.
@
@ How the power states work: DMCP and the program share the calc_state
@ word (SDB). The program clears ST_RUNNING and calls sys_sleep, which
@ stops the processor until an interrupt: a key, a timer, the clock or
@ USB power. When the auto-off delay expires DMCP sets ST_PGM_END. The
@ program then follows the same steps as DB48x: inside a critical
@ section it sets ST_SUSPENDED, switches the LCD off, stops the timers
@ and sets ST_OFF. Asleep with ST_OFF, DMCP only wakes up for the ON key
@ and clears ST_PGM_END and ST_SUSPENDED when it does. On the way back
@ the program powers the LCD on, lets the clock settle, clears ST_OFF,
@ throws the ON key away and redraws the screen (inverting it back).
@
@ Registers: r4 = address of calc_state, r5 = its value when last read
@ ----------------------------------------------------------------------------
power_wait:
        push {r4, r5, lr}
        ldr r4, =SDB
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END     @ Auto-off requested?
        beq pw_keys
        tst r5, #ST_SUSPENDED   @ Off already: sleep on
        bne pw_sleep
        b pw_state              @ Not yet off: go and switch off
pw_keys:
        ldr r3, =KEY_EMPTY      @ A key already waiting? Then no sleep
        blx r3
        cmp r0, #0
        beq pw_state            @ A key is waiting
pw_sleep:
        ldr r0, [r4]            @ Tell DMCP we are idle,
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        ldr r3, =SYS_SLEEP      @ Until a key, a timer or the clock
        blx r3
@ Something woke us up (or a key was already there): see what it was
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other            @ Neither: a normal wake-up
        tst r5, #ST_SUSPENDED
        bne pw_loop             @ Off, and still off: back to sleep
        bl invert_screen        @ Switch off
        ldr r3, =LCD_REFRESH_WAIT @ Let the inverted screen reach the LCD
        blx r3
        ldr r3, =SYS_CRITICAL_START @ No interrupts while we change state
        blx r3
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0             @ LCD off (the picture stays on screen)
        ldr r3, =LCD_POWER_OFF
        blx r3
        bl timers_off           @ No timer may wake us up
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        ldr r3, =SYS_CRITICAL_END
        blx r3
        b pw_loop               @ And sleep, now as if switched off
pw_other:
        tst r5, #ST_CLK_WKUP_FLAG @ The clock woke us: clear the flag
        beq pw_power            @ and sleep again
        ldr r0, [r4]
        bic r0, r0, #ST_CLK_WKUP_FLAG
        str r0, [r4]
        b pw_loop
pw_power:
        tst r5, #ST_POWER_CHANGE @ USB power changed: clear the flag,
        beq pw_awake            @ stop the timers, sleep again
        ldr r0, [r4]
        bic r0, r0, #ST_POWER_CHANGE
        str r0, [r4]
        bl timers_off
        b pw_loop
pw_awake:
        ldr r0, [r4]            @ Awake: running again
        orr r0, r0, #ST_RUNNING
        str r0, [r4]
        tst r0, #ST_OFF
        beq pw_done             @ We were not off: just return
        ldr r3, =LCD_POWER_ON   @ Back on: restore the screen
        blx r3
        ldr r3, =RTC_WAKEUP_DELAY
        blx r3
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys           @ The key that woke us up
        bl invert_screen        @ Un-invert: the screen is as it was
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  timers_off: stop DMCP's two system timers (0 and 1), as DB48x does
@  before sleeping, so that only a key can wake the calculator up
@ ----------------------------------------------------------------------------
timers_off:
        push {r4, lr}
        movs r0, #0
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        movs r0, #1
        ldr r3, =SYS_TIMER_DISABLE
        blx r3
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  invert_screen: flip every pixel of the screen buffer and send it
@  Each screen line is 52 bytes in the buffer: 50 bytes of pixels
@  (400 bits) and 2 bytes DMCP uses as the line header, which must not
@  be touched. Called twice, it gives back the original picture.
@ ----------------------------------------------------------------------------
invert_screen:                  @ Invert every pixel and show it
        ldr r0, [r11, #U_LCD]   @ r0 = line address
        movs r1, #240           @ r1 = lines left
is_line:
        movs r2, #0             @ r2 = byte in the line
is_byte:
        ldrb r3, [r0, r2]
        mvn r3, r3              @ Not: every bit flipped
        strb r3, [r0, r2]
        adds r2, #1
        cmp r2, #50
        blt is_byte
        adds r0, #52
        subs r1, #1
        bne is_line
        ldr r3, =FORCED_REFRESH @ Send it (tail call)
        bx r3

@ ----------------------------------------------------------------------------
@  flush_keys: throw away every key waiting in the buffer
@ ----------------------------------------------------------------------------
flush_keys:                     @ Drop keys typed in a hurry
        push {r4, lr}
fk_loop:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne fk_done             @ Empty: done
        ldr r3, =KEY_POP
        blx r3
        b fk_loop
fk_done:
        pop {r4, pc}

@ now_ms: -> r0 = milliseconds since power-up (tail call to DMCP)
now_ms:
        ldr r3, =CURRENT_MS
        bx r3

@ Called by the search every 1024 positions: EXIT stops it, and so does
@ thinking for more than 30 seconds
@ Any other key pressed while thinking is taken out of the buffer and
@ ignored. Sets ABORT = 1 to stop; search then unwinds without scores.
poll:
        push {r4, lr}
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        bne pl_time             @ No key: just check the time
        ldr r3, =KEY_POP
        blx r3
        cmp r0, #K_EXIT
        beq pl_stop             @ EXIT: play the best move found so far
pl_time:
        bl now_ms
        ldr r1, [r11, #U_T0]    @ Time since the search started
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
@  The screen buffer belongs to DMCP. Line y starts at U_LCD + 52 * y.
@  Its 50 bytes of pixels are stored right to left: the leftmost pixel
@  (x = 0) is bit 399, which is bit 7 of byte 49, and x = 399 is bit 0
@  of byte 0. So for pixel x: bit number b = 399 - x, byte b / 8, bit
@  b mod 8. A set bit is white, a clear bit is black.
@  Drawing only changes the buffer. Nothing shows until it is sent:
@  refresh sends everything, send_lines only the lines that changed
@  (much faster, used by the animations).

@ ----------------------------------------------------------------------------
@  plot: r0 = x, r1 = y, r2 = colour (1 black, 0 white): set one pixel
@  Points outside the screen are ignored. Uses only r0, r1, r3, r12, so
@  callers can keep r2 for the colour across many calls.
@ ----------------------------------------------------------------------------
plot:                           @ r0 = x, r1 = y, r2 = 1 black / 0 white
        cmp r0, #400            @ Uses r0, r1, r3, r12
        it hs                   @ (unsigned compare: negative x is huge,
        bxhs lr                 @ so it is rejected too)
        cmp r1, #240
        it hs
        bxhs lr
        ldr r3, [r11, #U_LCD]
        movs r12, #52
        mla r3, r1, r12, r3     @ r3 = line address = U_LCD + 52 * y
        movw r1, #399
        sub r0, r1, r0          @ r0 = bit number 399 - x
        add r3, r3, r0, lsr #3  @ r3 = byte
        and r0, r0, #7
        movs r1, #1
        lsls r1, r0             @ r1 = bit mask in the byte
        ldrb r0, [r3]
        cmp r2, #0
        ite ne
        bicne r0, r0, r1        @ Black: clear the bit
        orreq r0, r0, r1        @ White: set it
        strb r0, [r3]
        bx lr

@ ----------------------------------------------------------------------------
@  fill_rect: r0 = x, r1 = y, r2 = width, r3 = height
@  Fills a rectangle with the colour or pattern in U_MODE:
@    0 white, 1 black,
@    2 grey: black where (x + y) mod 4 = 0, white elsewhere (the dark
@      squares of the board),
@    3 dots: black where x + y is even, other pixels left alone (used
@      to draw dotted frames on top of what is there).
@  Walks each row from left to right, moving the bit mask down one bit
@  per pixel and to the previous byte when it runs out.
@    r4 x    r5 current y    r6 width    r7 last y + 1    r8 mode
@    r10 byte address    r12 bit mask    r3 pixels left    r2 x + y
@ ----------------------------------------------------------------------------
fill_rect:                      @ r0 = x, r1 = y, r2 = w, r3 = h,
        push {r4-r8, r10, lr}   @ colour in U_MODE: 0 white, 1 black,
        cmp r2, #0              @ 2 grey (1 pixel in 4), 3 dots (black
        ble fr_done             @ on every other pixel, rest untouched)
        cmp r3, #0
        ble fr_done             @ Nothing to fill
        mov r4, r0
        mov r5, r1
        mov r6, r2
        add r7, r1, r3          @ r7 = y past the bottom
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
        beq fr_black            @ 1: black
        blo fr_white            @ 0: white
        cmp r8, #2
        bne fr_dots             @ 3: dots
        tst r2, #3              @ 2: grey, black one pixel in four
        beq fr_black
fr_white:
        orr r0, r0, r12         @ White is a set bit
        b fr_store
fr_dots:
        tst r2, #1              @ Odd x + y: leave the pixel as it is
        bne fr_next
fr_black:
        bic r0, r0, r12
fr_store:
        strb r0, [r10]
fr_next:
        adds r2, #1
        lsrs r12, r12, #1       @ Next pixel to the right is the
        bne fr_same             @ next lower bit
        mov r12, #0x80          @ (past bit 0: bit 7 of the byte before)
        sub r10, r10, #1
fr_same:
        subs r3, #1
        bne fr_x
        adds r5, #1             @ Next row
        b fr_y
fr_done:
        pop {r4-r8, r10, pc}

@ set_mode: r0 = colour or pattern for the next drawing (see fill_rect)
set_mode:                       @ r0 = colour
        str r0, [r11, #U_MODE]
        bx lr

@ rect_c: fill_rect with the colour in r12 (saves a set_mode call)
rect_c:                         @ fill_rect with colour r12
        str r12, [r11, #U_MODE]
        b fill_rect

@ ----------------------------------------------------------------------------
@  outline: r0 = x, r1 = y, r2 = width, r3 = height, r12 = colour
@  A one-pixel frame: four thin rectangles (top, bottom, left, right)
@ ----------------------------------------------------------------------------
outline:                        @ r0 = x, r1 = y, r2 = w, r3 = h, colour r12
        push {r4-r7, lr}        @ One-pixel frame
        mov r4, r0              @ Keep x, y, w, h across the calls
        mov r5, r1
        mov r6, r2
        mov r7, r3
        str r12, [r11, #U_MODE]
        movs r3, #1             @ Top edge
        bl fill_rect
        mov r0, r4              @ Bottom edge
        add r1, r5, r7
        subs r1, #1
        mov r2, r6
        movs r3, #1
        bl fill_rect
        mov r0, r4              @ Left edge
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        add r0, r4, r6          @ Right edge
        subs r0, #1
        mov r1, r5
        movs r2, #1
        mov r3, r7
        bl fill_rect
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  draw_mask: r0 = x, r1 = y, r2 = bitmap address, r3 = rows
@  Each row of the bitmap is one word, bit 0 = leftmost pixel. Pixels
@  whose bit is set are painted in the colour U_MODE (0 or 1), the
@  others are left alone, so shapes can be drawn over the board.
@  Stops a row as soon as no set bit is left in it.
@    r4 x    r5 y    r6 bitmap    r7 rows left    r8 pixel x
@    r10 bits of the row still to draw
@ ----------------------------------------------------------------------------
draw_mask:                      @ r0 = x, r1 = y, r2 = rows of 32 bits,
        push {r4-r8, r10, lr}   @ r3 = row count. Draws the set bits
        mov r4, r0              @ in the colour U_MODE (bit 0 leftmost)
        mov r5, r1
        mov r6, r2
        mov r7, r3
dm_row:
        cmp r7, #0
        beq dm_done
        ldr r10, [r6], #4       @ Next row of bits
        mov r8, r4
dm_bit:
        cmp r10, #0
        beq dm_next             @ No more pixels in this row
        tst r10, #1
        beq dm_skip
        mov r0, r8              @ Bit set: plot it
        mov r1, r5
        ldr r2, [r11, #U_MODE]
        bl plot
dm_skip:
        lsr r10, r10, #1        @ Next bit is the next pixel to the right
        add r8, r8, #1
        b dm_bit
dm_next:
        adds r5, #1
        subs r7, #1
        b dm_row
dm_done:
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  draw_piece: r0 = x, r1 = y (top left of the 24 x 24 picture),
@  r2 = piece code (type 1..6, plus 8 for Black)
@  First the halo (the shape grown by one pixel) in the opposite colour,
@  one pixel up and left, then the piece itself in its own colour. See
@  SPRITES and HALOS in data.s.
@ ----------------------------------------------------------------------------
draw_piece:                     @ r0 = x, r1 = y, r2 = piece code
        push {r4-r6, lr}        @ Outline in the other colour, then the body
        mov r4, r0
        mov r5, r1
        mov r6, r2
        and r0, r6, #8          @ Halo colour: black for a white piece,
        movs r1, #1             @ white for a black one
        cmp r0, #0
        it ne
        movne r1, #0
        str r1, [r11, #U_MODE]
        and r0, r6, #7          @ Halo address: HALOS + 104 * (type - 1)
        subs r0, #1
        movs r1, #104
        mul r0, r0, r1
        ldr r2, =HALOS
        add r2, r0
        ldr r0, [r11, #U_BASE]  @ (label offset -> real address)
        add r2, r0
        subs r0, r4, #1
        subs r1, r5, #1
        movs r3, #26            @ 26 rows
        bl draw_mask
        and r0, r6, #8          @ Body colour: white for White, black
        movs r1, #0             @ for Black
        cmp r0, #0
        it ne
        movne r1, #1
        str r1, [r11, #U_MODE]
        and r0, r6, #7          @ Body address: SPRITES + 96 * (type - 1)
        subs r0, #1
        movs r1, #96
        mul r0, r0, r1
        ldr r2, =SPRITES
        add r2, r0
        ldr r0, [r11, #U_BASE]
        add r2, r0
        mov r0, r4
        mov r1, r5
        movs r3, #24            @ 24 rows
        bl draw_mask
        pop {r4-r6, pc}

@ clear_screen: the whole screen buffer white (not sent yet)
@ Sets the 50 pixel bytes of each of the 240 lines to 0xFF.
clear_screen:                   @ Whole screen white
        ldr r0, [r11, #U_LCD]
        movs r1, #240
        mvn r2, #0              @ r2 = 0xFFFFFFFF, strb writes 0xFF
cs_line:
        movs r3, #0
cs_byte:
        strb r2, [r0, r3]
        adds r3, #1
        cmp r3, #50
        blt cs_byte
        adds r0, #52            @ Next line (skips the 2 header bytes)
        subs r1, #1
        bne cs_line
        bx lr

@ refresh: send the whole screen buffer to the LCD (tail call)
refresh:
        ldr r3, =FORCED_REFRESH
        bx r3

@ ----------------------------------------------------------------------------
@  write_line: r0 = screen line: send that one line to the LCD
@  DMCP's LCD_write_line takes the line's 2-byte header, just before the
@  pixels: byte 0 is a command (1 = write), byte 1 the line number
@  counted from the bottom of the screen (240 - y). The command byte is
@  set back to 0 afterwards, as DB48x does.
@ ----------------------------------------------------------------------------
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

@ send_lines: r0 = first line, r1 = last line (clipped to 0..239)
@ Sends just that band of the screen: used after redrawing a few squares.
send_lines:                     @ r0 = first line, r1 = last line
        push {r4, r5, lr}
        cmp r0, #0
        it lt
        movlt r0, #0
        cmp r1, #239
        it gt
        movgt r1, #239
        mov r4, r0              @ r4 = line, r5 = last line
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
@  Text: FW x FH font (9 x 15 bold). flags: 1 extra bold (double size
@  only), 2 white on black, 4 double size
@ ----------------------------------------------------------------------------
@  Texts are zero-terminated byte strings. Characters outside space..tilde
@  are drawn as a space.

@ ----------------------------------------------------------------------------
@  draw_char: r0 = x, r1 = y, r2 = character, r3 = flags
@  Normal size writes the FW pixels of each of the FH rows straight into
@  the screen buffer (both colours, so the background is painted too).
@  Double size paints each font pixel as a 2 x 2 rectangle with fill_rect.
@  Locals: [sp] rows left (double size), [sp+4] column, [sp+8] bold flag
@    r4 x    r5 y    r6 glyph address    r7 pixel size or rows left
@    r8 1 for white on black    r10 bits of the current row
@ ----------------------------------------------------------------------------
draw_char:                      @ r0 = x, r1 = y, r2 = character, r3 = flags
        push {r4-r8, r10, lr}
        sub sp, sp, #12
        mov r4, r0
        mov r5, r1
        subs r2, #32            @ Index in the font: character - space
        cmp r2, #94
        bls dc_ok               @ (unsigned: below space is huge too)
        movs r2, #0             @ Unknown: draw a space
dc_ok:
        movs r0, #FH * 2        @ FH halfwords per character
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
        movs r7, #FH            @ r7 = rows left
dc_srow:
        ldrh r10, [r6], #2      @ Next row of the glyph
        cmp r8, #0
        beq dc_snorm
        movw r0, #FMASK         @ White on black: flip the FW pixels
        eor r10, r10, r0
dc_snorm:
        ldr r0, [r11, #U_LCD]   @ Byte and bit of pixel (x, y), as in plot
        movs r1, #52
        mla r0, r5, r1, r0
        movw r1, #399
        sub r1, r1, r4
        add r2, r0, r1, lsr #3  @ r2 = byte
        and r1, r1, #7
        movs r3, #1
        lsl r12, r3, r1         @ r12 = bit
        movs r3, #FW            @ r3 = pixels left in the row
dc_spix:
        ldrb r0, [r2]
        tst r10, #1             @ Font bit set: black, else white
        ite ne
        bicne r0, r0, r12
        orreq r0, r0, r12
        strb r0, [r2]
        lsr r10, r10, #1        @ Next font bit, next pixel to the right
        lsrs r12, r12, #1
        bne dc_ssame
        mov r12, #0x80
        subs r2, #1
dc_ssame:
        subs r3, #1
        bne dc_spix
        adds r5, #1             @ Next row
        subs r7, #1
        bne dc_srow
        add sp, sp, #12
        pop {r4-r8, r10, pc}
dc_big:
        movs r0, #FH            @ Rows left
        str r0, [sp]
dc_row:
        ldrh r10, [r6], #2
        ldr r0, [sp, #8]
        cmp r0, #0
        beq dc_bnb
        orr r10, r10, r10, lsl #1 @ Extra bold: smear one pixel right
        movw r0, #FMASK
        and r10, r10, r0
dc_bnb:
        movs r0, #0             @ Column 0
        str r0, [sp, #4]
dc_col:
        ldr r0, [sp, #4]
        cmp r0, #FW
        bge dc_nrow
        lsr r1, r10, r0         @ Font bit of this column,
        and r1, r1, #1
        eor r1, r1, r8          @ flipped for white on black,
        str r1, [r11, #U_MODE]  @ is the colour of a 2 x 2 block
        mul r0, r0, r7
        add r0, r4, r0          @ x + column * 2
        mov r1, r5
        mov r2, r7
        mov r3, r7
        bl fill_rect
        ldr r0, [sp, #4]
        adds r0, #1
        str r0, [sp, #4]
        b dc_col
dc_nrow:
        add r5, r5, r7          @ Down 2 pixels
        ldr r0, [sp]
        subs r0, #1
        str r0, [sp]
        bne dc_row
        add sp, sp, #12
        pop {r4-r8, r10, pc}

@ ----------------------------------------------------------------------------
@  draw_text: r0 = x, r1 = y, r2 = text address, r3 = flags
@  -> r0 = x just after the text. Each character advances FW pixels
@  (twice that at double size). A text that would go past the right edge
@  of the screen stops there (draw_char writes into the screen buffer
@  directly and must not go past the end of a line).
@ ----------------------------------------------------------------------------
draw_text:                      @ r0 = x, r1 = y, r2 = text address,
        push {r4-r7, lr}        @ r3 = flags -> r0 = x after the text
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dt_loop:
        ldrb r2, [r6], #1
        cmp r2, #0
        beq dt_done             @ End of the text
        adds r0, r4, #FW        @ Room for this character?
        tst r7, #4
        it ne
        addne r0, #FW
        cmp r0, #400
        bgt dt_done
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

@ text_at: like draw_text, but r2 is the label of a text in the program
text_at:                        @ Same with r2 = label of the text
        ldr r12, [r11, #U_BASE]
        add r2, r12
        b draw_text

@ buf_at: like draw_text, for the text built in U_BUF
buf_at:                         @ Same with the text in U_BUF
        add r2, r11, #U_BUF
        b draw_text

@ Building text in a buffer: r0 = where to write, returns the new end
@ All the put_ routines take r0 = where to write and return r0 = the
@ end of what they wrote, with a zero byte stored there (not counted),
@ so they can be chained: put_str, then put_num, then put_str...

@ put_str: r1 = label of a zero-terminated text to copy
put_str:                        @ r1 = label of a text
        ldr r2, [r11, #U_BASE]
        add r1, r2
@ put_cstr: the same with r1 = address of a text (not a label)
put_cstr:
ps_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ps_done
        strb r2, [r0], #1
        b ps_loop
ps_done:
        strb r2, [r0]           @ The terminating zero
        bx lr

@ put_num: r1 = number >= 0, written in decimal
@ The digits come out last first, so they are pushed on the stack and
@ popped back in the right order.
put_num:                        @ r1 = number >= 0
        push {r4, lr}
        movs r2, #0             @ Count of digits pushed
pn_div:
        movs r3, #10
        udiv r12, r1, r3        @ r12 = n / 10
        mls r3, r12, r3, r1     @ r3 = n - 10 * (n / 10) = last digit
        adds r3, #48            @ As a character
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

@ put_sq: r1 = 0x88 square, written like e4 (file letter, rank digit)
put_sq:                         @ r1 = 0x88 square, like e4
        and r2, r1, #7          @ Column 0..7 -> a..h
        adds r2, #97
        strb r2, [r0], #1
        lsr r2, r1, #4          @ Row 0..7 -> 8..1
        rsb r2, r2, #56
        strb r2, [r0], #1
        movs r2, #0
        strb r2, [r0]
        bx lr

@ ----------------------------------------------------------------------------
@  put_move: r1 = move entry: move | piece type << 16 | capture << 19 |
@  check << 20 (see entry_step and move_entry)
@  Writes the move in long algebraic notation: piece letter (none for a
@  pawn), from square, - or x, to square, =Q for a promotion, + for check.
@  Castling is written O-O or O-O-O.
@ ----------------------------------------------------------------------------
put_move:                       @ r1 = history entry: move | type << 16
        push {r4, r5, lr}       @ | capture << 19 | check << 20
        mov r4, r1
        mov r5, r0
        ubfx r0, r4, #16, #3    @ r0 = piece type
        and r1, r4, #0x7F       @ from
        ubfx r2, r4, #7, #7     @ to
        cmp r0, #6
        bne pm_normal
        subs r3, r2, r1         @ A king moving two squares: castling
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
        beq pm_from             @ Pawns have no letter
        ldr r3, [r11, #U_BASE]
        ldr r12, =PLETTERS      @ Letter of the piece type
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
        bne pm_check            @ Only pawns promote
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

@ ----------------------------------------------------------------------------
@  put_score: r1 = score in centipawns, from the side to move's view
@  Written as +1.2 or -0.5 (pawns, one decimal), or #n for a forced mate
@  in n moves (scores near MATE: MATE - score is the plies to mate).
@ ----------------------------------------------------------------------------
put_score:                      @ r1 = score in centipawns
        push {r4, lr}
        movs r2, #43            @ +
        cmp r1, #0
        bge psc_pos
        movs r2, #45            @ -
        rsbs r1, r1, #0         @ Work with the absolute value
psc_pos:
        strb r2, [r0], #1
        movw r2, #29000
        cmp r1, r2
        blt psc_cp
        movs r2, #35            @ #n: mate in n moves
        strb r2, [r0], #1
        movw r2, #MATE
        sub r1, r2, r1          @ Plies to mate,
        adds r1, #1             @ rounded up to full moves
        lsrs r1, r1, #1
        bl put_num
        pop {r4, pc}
psc_cp:
        mov r4, r1
        movs r2, #100           @ Whole pawns
        udiv r1, r4, r2
        bl put_num
        movs r2, #46            @ .
        strb r2, [r0], #1
        movs r2, #100           @ Tenths: (score mod 100) / 10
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
@  Three ways to number squares are used, take care which one:
@    0x88 square: the engine's (row * 16 + column), see engine.s
@    board square 0..63: row * 8 + column, a8 = 0, h1 = 63
@    screen square 0..63: the same on the screen, top left = 0. It equals
@      the board square, or 63 minus it when the board is turned (U_FLIP)
@  The cursor U_CUR is a screen square, so that the arrow keys move it
@  in the direction they show whichever way the board is turned.

@ sq_xy: r0 = board square 0..63 -> r0 = x, r1 = y of its top left pixel
sq_xy:                          @ r0 = board square 0..63 -> r0 = x, r1 = y
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63       @ Turned board: screen square = 63 - square
        and r1, r0, #7          @ x = BX + column * SQ
        movs r2, #SQ
        mul r1, r1, r2
        adds r1, #BX
        lsrs r0, r0, #3         @ y = BY + row * SQ
        mul r0, r0, r2
        adds r0, #BY
        mov r2, r0              @ Swap into r0 = x, r1 = y
        mov r0, r1
        mov r1, r2
        bx lr

to88:                           @ r0 = 0..63 -> 0x88 square
        lsr r1, r0, #3          @ row
        and r0, r0, #7          @ column
        orr r0, r0, r1, lsl #4  @ row * 16 + column
        bx lr

from88:                         @ r0 = 0x88 square -> 0..63
        lsr r1, r0, #4          @ row
        and r0, r0, #7          @ column
        orr r0, r0, r1, lsl #3  @ row * 8 + column
        bx lr

cursor_sq:                      @ -> r0 = board square under the cursor
        ldr r0, [r11, #U_CUR]
        ldr r1, [r11, #U_FLIP]
        cmp r1, #0
        it ne
        rsbne r0, r0, #63
        bx lr

@ ----------------------------------------------------------------------------
@  render_square: r0 = board square 0..63: redraw it in the screen buffer
@  (not sent). Layers, bottom to top:
@    1. the square, white or grey
@    2. its piece, unless it is U_HIDE (the piece is sliding away)
@    3. corner marks if it is the from or to square of the last move
@    4. a dotted double frame if it is part of the best suggestion
@    5. a dot (empty) or corner triangles (capture) if the picked piece
@       can go there
@    6. a double frame if it is the picked piece
@    7. a thick frame if the cursor is on it
@    r4 square    r5 x    r6 y    r7 piece    r8 move being tested
@ ----------------------------------------------------------------------------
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
        beq rs_marks            @ Hidden while it slides
        cmp r7, #0
        beq rs_marks            @ Empty square
        adds r0, r5, #2         @ Piece 2 pixels in from the corner
        adds r1, r6, #2
        mov r2, r7
        bl draw_piece
rs_marks:
        ldr r8, [r11, #U_LAST]  @ Last move: corners
        cmp r8, #0
        beq rs_hint
        and r0, r8, #0x7F       @ Is this square its from...
        bl from88
        cmp r0, r4
        beq rs_corner
        ubfx r0, r8, #7, #7     @ ...or its to square?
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
        ldr r8, [r11, #U_HINTM] @ The first (best) suggestion
        and r0, r8, #0x7F
        bl from88
        cmp r0, r4
        beq rs_dots
        ubfx r0, r8, #7, #7
        bl from88
        cmp r0, r4
        bne rs_target
rs_dots:
        adds r0, r5, #1         @ Two dotted frames, 1 and 2 pixels in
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
        cmp r4, #32             @ (64 bits: squares 0..31 in TGT0,
        blt rs_tbit             @ 32..63 in TGT1)
        ldr r0, [r11, #U_TGT1]
rs_tbit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq rs_sel              @ Not a target
        cmp r7, #0
        bne rs_tcap
        adds r0, r5, #11        @ Empty: a dot
        adds r1, r6, #12        @ (two crossed rectangles, a rounded dot)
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
        movs r7, #0             @ Three nested frames, 0, 1 and 2 in
rs_cloop:
        add r0, r5, r7
        add r1, r6, r7
        rsb r2, r7, #SQ / 2     @ Size SQ - 2 * r7
        lsl r2, r2, #1
        mov r3, r2
        movs r12, #1
        bl outline
        adds r7, #1
        cmp r7, #3
        blt rs_cloop
rs_done:
        pop {r4-r8, pc}

@ draw_corners: r0 = x, r1 = y of a square: four black L-shaped corner
@ marks (each two 7 x 3 rectangles), showing the last move
draw_corners:                   @ r0 = x, r1 = y of a square
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        adds r0, r4, #1         @ Top left: across
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Top left: down
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8     @ Top right: across
        adds r1, r5, #1
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4     @ Top right: down
        adds r1, r5, #1
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Bottom left: across
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        adds r0, r4, #1         @ Bottom left: up
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 8     @ Bottom right: across
        add r1, r5, #SQ - 4
        movs r2, #7
        movs r3, #3
        movs r12, #1
        bl rect_c
        add r0, r4, #SQ - 4     @ Bottom right: up
        add r1, r5, #SQ - 8
        movs r2, #3
        movs r3, #7
        movs r12, #1
        bl rect_c
        pop {r4, r5, pc}

@ draw_triangles: r0 = x, r1 = y of a square: four black triangles in the
@ corners, marking a capture. Row r of each triangle is 7 - r pixels wide.
draw_triangles:                 @ r0 = x, r1 = y: corner triangles
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        movs r6, #0             @ r6 = row in the triangle
dtr_loop:
        rsb r2, r6, #7          @ Width of this row
        mov r0, r4              @ Top left
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Top right
        add r0, r4, #SQ
        subs r0, r0, r2
        add r1, r5, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Bottom left
        mov r0, r4
        add r1, r5, #SQ - 1
        subs r1, r1, r6
        movs r3, #1
        movs r12, #1
        bl rect_c
        rsb r2, r6, #7          @ Bottom right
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

@ refresh_square: r0 = board square: redraw it and send its lines only
refresh_square:                 @ r0 = board square: draw and send it
        push {r4, lr}
        mov r4, r0
        bl render_square
        mov r0, r4
        bl sq_xy                @ r1 = top line of the square
        mov r0, r1
        add r1, r1, #SQ - 1     @ to its bottom line
        bl send_lines
        pop {r4, pc}

@ draw_board: the frame and all 64 squares (in the buffer, not sent)
draw_board:
        push {r4, lr}
        movs r0, #BX - 2        @ White margin 2 pixels around the board
        movs r1, #BY - 2
        movs r2, #8 * SQ + 4
        movs r3, #8 * SQ + 4
        movs r12, #0
        bl rect_c
        movs r0, #BX - 2        @ with a black frame on its edge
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
@  An animation of ANIM_MS milliseconds. Each frame:
@    1. computes how far along we are, f = elapsed / ANIM_MS (0..256),
@       eased with the smoothstep curve 3f^2 - 2f^3 so the piece starts
@       and stops gently,
@    2. repaints the squares under the piece's previous and new positions
@       (which wipes the old picture),
@    3. draws the piece at the new position,
@    4. sends only the screen lines between the old and new positions.
@  The board itself is not changed: the caller makes or unmakes the move
@  before or after. U_HIDE keeps the piece from also being drawn on its
@  square while it slides.
@  Locals on the stack (offsets A_...): the piece, start and end pixel
@  positions, start time, previous and current positions, elapsed time.
@ ----------------------------------------------------------------------------
        .equ A_PIECE, 0         @ Piece code
        .equ A_X0, 4            @ Start position (pixels)
        .equ A_Y0, 8
        .equ A_X1, 12           @ End position
        .equ A_Y1, 16
        .equ A_T0, 20           @ Time the slide started
        .equ A_PX, 24           @ Position in the previous frame
        .equ A_PY, 28
        .equ A_X, 32            @ Position in this frame
        .equ A_Y, 36
        .equ A_T, 40            @ Elapsed time, at most ANIM_MS
slide:
        push {r4-r8, lr}
        sub sp, sp, #48
        str r0, [sp, #A_PIECE]
        str r3, [r11, #U_HIDE]
        mov r4, r2              @ r4 = to square
        mov r0, r1
        bl sq_xy                @ Start: the from square,
        adds r0, #2             @ 2 pixels in, where pieces are drawn
        adds r1, #2
        str r0, [sp, #A_X0]
        str r1, [sp, #A_Y0]
        str r0, [sp, #A_PX]
        str r1, [sp, #A_PY]
        mov r0, r4              @ End: the to square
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
        movhi r0, r1            @ No further than the end
        str r0, [sp, #A_T]
        lsl r0, r0, #8          @ f = t / duration, 0..256
        udiv r0, r0, r1
        mul r1, r0, r0          @ Ease in and out: 3f^2 - 2f^3
        movw r2, #768           @ = f^2 * (768 - 2f), in units of 256^3,
        sub r2, r2, r0, lsl #1
        mul r1, r1, r2
        lsr r6, r1, #16         @ r6 = eased f, 0..256
        ldr r0, [sp, #A_X0]     @ x = x0 + (x1 - x0) * f / 256
        ldr r1, [sp, #A_X1]
        subs r1, r1, r0
        mul r1, r1, r6
        add r0, r0, r1, asr #8
        str r0, [sp, #A_X]
        ldr r0, [sp, #A_Y0]     @ y = y0 + (y1 - y0) * f / 256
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
        ldr r0, [sp, #A_X]      @ The piece on top, at its new spot
        ldr r1, [sp, #A_Y]
        ldr r2, [sp, #A_PIECE]
        bl draw_piece
        ldr r0, [sp, #A_PY]     @ Send the lines that changed
        ldr r1, [sp, #A_Y]
        cmp r0, r1              @ r4 = higher of the two y, r5 = lower
        ite lt
        movlt r4, r0
        movge r4, r1
        ite lt
        movlt r5, r1
        movge r5, r0
        subs r0, r4, #1         @ From one line above (the halo)
        adds r1, r5, #24        @ to the bottom of the lower picture
        bl send_lines
        ldr r0, [sp, #A_X]      @ This frame's position is the next
        str r0, [sp, #A_PX]     @ frame's previous one
        ldr r0, [sp, #A_Y]
        str r0, [sp, #A_PY]
        ldr r0, [sp, #A_T]
        movw r1, #ANIM_MS
        cmp r0, r1
        blo sd_frame            @ Until the full time has passed
        mvn r0, #0              @ Nothing hidden any more
        str r0, [r11, #U_HIDE]
        add sp, sp, #48
        pop {r4-r8, pc}

@ ----------------------------------------------------------------------------
@  repaint_under: r0 = x, r1 = y of a piece picture (24 x 24, plus its
@  one-pixel halo): redraw every board square it overlaps (1 to 4)
@  Pixel position -> range of screen columns and rows, then each screen
@  square is turned back into a board square for render_square.
@ ----------------------------------------------------------------------------
repaint_under:                  @ r0 = x, r1 = y of a piece: redraw the
        push {r4-r8, lr}        @ squares it covers (with its outline)
        subs r0, #1 + BX        @ Halo's left edge, relative to the board
        subs r1, #1 + BY
        movs r2, #SQ
        udiv r4, r0, r2         @ r4 = first column
        adds r0, #25            @ Right edge (26 pixels wide)
        udiv r5, r0, r2         @ r5 = last column
        udiv r6, r1, r2         @ r6 = first row
        adds r1, #25
        udiv r7, r1, r2         @ r7 = last row
        cmp r5, #7              @ Not past the board's edge
        it gt
        movgt r5, #7
        cmp r7, #7
        it gt
        movgt r7, #7
ru_row:
        cmp r6, r7
        bgt ru_done
        mov r8, r4              @ r8 = column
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
@  The panel is the right part of the screen, from x = PX0:
@    y = 2    the title, double size
@    y = 34   You: White  Level 2, or Two players
@    y = 51   the status line (whose move, check, mate, messages)
@    y = 69   the last five full moves, one per line, 15 pixels apart
@    y = 146  Suggestions and the three suggested moves with scores
@    y = 210  the key help, two lines
@  It is always redrawn whole (it is small) and sent with refresh.

@ ----------------------------------------------------------------------------
@  status_text: -> r2 = label of the text for the status line
@  A message (U_MSG) wins over the game status:
@    U_MSG 1 thinking, 2 EXIT again to leave, 3 not a legal move,
@          4 looking for suggestions
@  Then U_STATUS: 3 stalemate, 4 game too long, 2 mate, 1 check, 0 normal.
@  Against the machine the texts speak to you (Your move, I win...),
@  in two-player mode they name the side (White to move, Black wins...).
@    r0 message or status    r1 side to move    r3 your side (16 = two)
@ ----------------------------------------------------------------------------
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
        cmp r0, #2              @ Mate: whoever must move has lost
        bne st6
        ldr r2, =STR_WIN
        cmp r1, r3
        it eq
        ldreq r2, =STR_LOSE     @ (your turn and mated: I win)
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
        ldr r2, =STR_EMPTY      @ My turn: nothing to say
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

@ ----------------------------------------------------------------------------
@  draw_panel: redraw the whole side panel in the screen buffer
@    y = 2    the title          y = 36, 53   W: name, B: name
@    y = 72   the status line
@    y = 92   the last five full moves, or the suggestions when shown
@    y = 206  the keys
@  The panel is 156 pixels wide: 17 characters. Longer lines are cut.
@  During a replay the panel is different: see draw_rpanel (history.s).
@    r4 number of suggestions    r5 suggestion    r8 write pointer
@ ----------------------------------------------------------------------------
draw_panel:
        ldr r0, [r11, #U_REPLAY]
        cmp r0, #0
        bne draw_rpanel
        push {r4-r8, lr}
        movs r0, #PX0           @ Clear the panel area
        movs r1, #0
        movs r2, #400 - PX0
        movs r3, #240
        movs r12, #0
        bl rect_c
        movs r0, #PX            @ Title
        movs r1, #2
        ldr r2, =STR_CHESS
        movs r3, #5             @ Double size, extra bold
        bl text_at
        add r0, r11, #U_BUF     @ White: name
        ldr r1, =STR_WHITEC
        bl put_str
        add r1, r11, #W_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #36
        movs r3, #0
        bl buf_at
        add r0, r11, #U_BUF     @ Black: name
        ldr r1, =STR_BLACKC
        bl put_str
        add r1, r11, #B_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #53
        movs r3, #0
        bl buf_at
        bl status_text          @ Status
        movs r0, #PX
        movs r1, #72
        movs r3, #0
        bl text_at
        ldr r4, [r11, #U_HINTN] @ r4 = number of suggestions
        cmp r4, #0
        bne dp_hints
        movs r0, #92            @ No suggestions: the moves
        movs r1, #5
        bl draw_moves
        b dp_keys
dp_hints:
        movs r0, #PX            @ Suggestions instead of the moves
        movs r1, #92
        ldr r2, =STR_HINTS
        movs r3, #0
        bl text_at
        movs r5, #0             @ r5 = suggestion number
dp_hloop:
        add r0, r11, #U_BUF     @ 1. Ng1-f3  +0.3
        adds r1, r5, #1
        bl put_num
        movs r1, #46
        strb r1, [r0], #1
        movs r1, #32
        strb r1, [r0], #1
        mov r8, r0
        add r0, r11, #U_HINTM   @ The move,
        ldr r0, [r0, r5, lsl #2]
        bl move_entry           @ described in the current position
        mov r1, r0
        mov r0, r8
        bl put_move
        movs r1, #32
        strb r1, [r0], #1
        add r1, r11, #U_HINTS   @ and its score
        ldr r1, [r1, r5, lsl #2]
        bl put_score
        movs r0, #PX
        movs r1, #17            @ y = 109 + 17 * number
        mul r1, r5, r1
        adds r1, #109
        movs r3, #0
        bl buf_at
        adds r5, #1
        cmp r5, r4
        blt dp_hloop
dp_keys:
        movs r0, #PX            @ Key help at the bottom
        movs r1, #206
        ldr r2, =STR_KEYS1
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #223
        ldr r2, =STR_KEYS2
        movs r3, #0
        bl text_at
        pop {r4-r8, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_moves: r0 = y of the first line, r1 = number of lines: the last
@  full moves up to the position shown (U_NHIST plies), one per line,
@  like  12. Ng1-f3 Nb8-c6
@  The list is made by replaying the game: goto_ply puts the board at
@  the first ply shown, then entry_step makes each move while it
@  describes it (piece, capture, check), because those details depend on
@  the position before and after the move. The history only keeps the
@  moves themselves. When the list is done the board is back on the
@  position shown.
@    r4 plies    r5 first full move shown    r6 y    r7 ply
@    r8 write pointer in U_BUF    r10 lines
@ ----------------------------------------------------------------------------
draw_moves:
        push {r4-r8, r10, lr}
        mov r6, r0
        mov r10, r1
        ldr r4, [r11, #U_NHIST] @ r4 = plies played
        adds r0, r4, #1
        lsrs r5, r0, #1         @ r5 = full moves
        subs r5, r5, r10
        it lt
        movlt r5, #0            @ r5 = first full move shown
        lsl r7, r5, #1          @ r7 = ply
        mov r0, r7
        bl goto_ply             @ Board as it was before that ply
dmv_loop:
        cmp r7, r4
        bge dmv_done            @ All shown
        add r0, r11, #U_BUF     @ 12. Ng1-f3 Nb8-c6
        lsr r1, r7, #1          @ Move number = ply / 2 + 1
        adds r1, #1
        bl put_num
        movs r1, #46            @ .
        strb r1, [r0], #1
        movs r1, #32            @ space
        strb r1, [r0], #1
        mov r8, r0
        mov r0, r7              @ White's move: describe it and play it
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        mov r8, r0
        adds r7, #1
        cmp r7, r4
        bge dmv_draw            @ Black has not replied yet
        movs r1, #32
        strb r1, [r8], #1
        mov r0, r7              @ Black's move
        bl entry_step
        mov r1, r0
        mov r0, r8
        bl put_move
        adds r7, #1
dmv_draw:
        movs r0, #PX
        mov r1, r6
        movs r3, #0
        bl buf_at
        adds r6, #17            @ Next line
        b dmv_loop
dmv_done:
        pop {r4-r8, r10, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  move_entry: r0 = move -> r0 = the move with its description bits,
@  for a move about to be played in the current position:
@    bits 16-18 the moving piece's type, bit 19 set for a capture
@  (en passant counts: a pawn changing file is always a capture).
@  The check bit 20 is added by whoever plays the move.
@ ----------------------------------------------------------------------------
move_entry:                     @ r0 = move -> r0 = entry as in the
        push {r4, lr}           @ history, for the current position
        mov r4, r0
        and r1, r4, #0x7F
        ldrb r2, [r11, r1]      @ Moving piece
        and r2, r2, #7
        orr r4, r4, r2, lsl #16 @ Its type in bits 16-18
        ubfx r1, r0, #7, #7
        ldrb r3, [r11, r1]      @ Piece on the target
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

@ draw_all: redraw the whole screen (board and panel) and send it
draw_all:                       @ Board and panel, whole screen
        push {r4, lr}
        bl clear_screen
        bl draw_board
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ refresh_panel: redraw the panel and send the screen
refresh_panel:
        push {r4, lr}
        bl draw_panel
        bl refresh
        pop {r4, pc}

@ ============================================================================
@  Title screen -> r0 = 0 to quit, 1 for a new game, 2 to continue
@ ============================================================================
@  Layout: the word Chess, the credits, a rank of pieces as decoration,
@  then the choices:
@    y = 104  Play as  1 White  2 Black  3 Two players
@    y = 121  Level n  + / -
@    y = 138  4 Player: name   (two players: 4 White: name,
@    y = 155                    5 Black: name)
@    y = 176  ENTER and F1 (when a game is waiting) on the left,
@    y = 193  F2 and EXIT on the right
@  The selected side and the level are shown white on black. ENTER
@  continues the unfinished game if there is one (then F1 starts a new
@  one), otherwise it starts a new game. F2 lists the past games.
@  Keys: 1 2 3 choose the side (U_NEWSIDE 0, 8, 16), + - or the arrows
@  change the level (1..5), 4 and 5 choose the players. Each change
@  redraws the screen.
@    r4 side or counter    r5 x of a piece, or y of a line
@ ----------------------------------------------------------------------------
title_screen:
        push {r4-r6, lr}
ts_draw:
        bl clear_screen
        movs r0, #200 - TITLE_W / 2 @ The title, centred
        movs r1, #6
        ldr r2, =TITLE
        ldr r3, [r11, #U_BASE]
        add r2, r3
        movs r3, #TITLE_H
        movs r12, #1            @ in black
        str r12, [r11, #U_MODE]
        bl draw_mask_wide
        movs r0, #200 - 130     @ Credits
        movs r1, #46
        ldr r2, =STR_BY
        movs r3, #1
        bl text_at
        movs r0, #86            @ A rank of pieces
        movs r1, #64
        movs r2, #8 * SQ + 4
        movs r3, #SQ + 4
        movs r12, #1
        bl outline              @ Frame around eight squares
        movs r4, #0             @ r4 = square 0..7
ts_rank:
        movs r0, #SQ
        mul r5, r4, r0
        adds r5, #88            @ r5 = x
        and r12, r4, #1         @ White and grey squares in turn
        lsl r12, r12, #1
        mov r0, r5
        movs r1, #66
        movs r2, #SQ
        movs r3, #SQ
        bl rect_c
        ldr r0, [r11, #U_BASE]  @ The piece for this square (TRANK:
        ldr r1, =TRANK          @ rook knight bishop queen king ...)
        add r0, r1
        ldrb r2, [r0, r4]
        adds r0, r5, #2
        movs r1, #68
        bl draw_piece
        adds r4, #1
        cmp r4, #8
        blt ts_rank

        movs r0, #20            @ Play as: 1 White  2 Black  3 Two players
        movs r1, #104
        ldr r2, =STR_PLAYAS
        movs r3, #0
        bl text_at
        ldr r4, [r11, #U_NEWSIDE]
        movs r0, #92
        movs r1, #104
        ldr r2, =STR_1W
        movs r3, #2             @ Flags 2 (white on black) if selected
        cmp r4, #0
        it ne
        movne r3, #0
        bl text_at
        movs r0, #164
        movs r1, #104
        ldr r2, =STR_2B
        movs r3, #2
        cmp r4, #8
        it ne
        movne r3, #0
        bl text_at
        movs r0, #236
        movs r1, #104
        ldr r2, =STR_3P
        movs r3, #2
        cmp r4, #16
        it ne
        movne r3, #0
        bl text_at
        movs r0, #20            @ Level
        movs r1, #121
        ldr r2, =STR_LEVEL
        movs r3, #0
        bl text_at
        movs r0, #92            @ The level digit, white on black
        movs r1, #121
        ldr r2, [r11, #U_LEVEL]
        adds r2, #48
        movs r3, #2
        bl draw_char
        movs r0, #110
        movs r1, #121
        ldr r2, =STR_PLUSMINUS
        movs r3, #0
        bl text_at
        add r0, r11, #U_BUF     @ Players: 4 Player: name, or
        ldr r1, =STR_4PLAYER    @ 4 White: name and 5 Black: name
        cmp r4, #16
        it eq
        ldreq r1, =STR_4WHITE
        bl put_str
        ldr r1, [r11, #U_SEL1]
        bl put_player
        movs r0, #20
        movs r1, #138
        movs r3, #0
        bl buf_at
        cmp r4, #16
        bne ts_actions
        add r0, r11, #U_BUF
        ldr r1, =STR_5BLACK
        bl put_str
        ldr r1, [r11, #U_SEL2]
        bl put_player
        movs r0, #20
        movs r1, #155
        movs r3, #0
        bl buf_at
ts_actions:                     @ Two columns: ENTER and F1 on the left,
        movs r0, #20            @ F2 and EXIT on the right
        movs r1, #176
        ldr r2, =STR_START
        ldr r3, [r11, #U_SAVED] @ ENTER continues a waiting game,
        cmp r3, #0
        it ne
        ldrne r2, =STR_CONTINUE
        movs r3, #0
        bl text_at
        ldr r0, [r11, #U_SAVED] @ and F1 starts a new one then
        cmp r0, #0
        beq ts_right
        movs r0, #20
        movs r1, #193
        ldr r2, =STR_NEWGAME
        movs r3, #0
        bl text_at
ts_right:
        movs r0, #200
        movs r1, #176
        ldr r2, =STR_HISTORY
        movs r3, #0
        bl text_at
        movs r0, #200
        movs r1, #193
        ldr r2, =STR_QUIT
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
        cmp r0, #K_F2           @ F2: the past games
        bne ts_k1
        bl history_screen
        cmp r0, #0              @ A game was resumed there: play it
        beq ts_draw
        movs r0, #2
        pop {r4-r6, pc}
ts_k1:
        cmp r0, #K_1            @ 1: play White
        bne ts_k2
        movs r1, #0
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k2:
        cmp r0, #K_2            @ 2: play Black
        bne ts_k3
        movs r1, #8
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k3:
        cmp r0, #K_3            @ 3: two players
        bne ts_k4
        movs r1, #16
        str r1, [r11, #U_NEWSIDE]
        b ts_draw
ts_k4:
        cmp r0, #K_4            @ 4: choose the (White) player
        bne ts_k5
        movs r0, #1
        bl pick_player
        b ts_draw
ts_k5:
        cmp r0, #K_5            @ 5: choose the Black player
        bne ts_kup
        ldr r1, [r11, #U_NEWSIDE]
        cmp r1, #16             @ (two players only)
        bne ts_key
        movs r0, #2
        bl pick_player
        b ts_draw
ts_kup:
        ldr r1, [r11, #U_LEVEL]
        cmp r0, #K_ADD          @ + or up: level up, at most 5
        it ne
        cmpne r0, #K_UP
        bne ts_kdn
        cmp r1, #5
        it lt
        addlt r1, #1
        str r1, [r11, #U_LEVEL]
        b ts_draw
ts_kdn:
        cmp r0, #K_SUB          @ - or down: level down, at least 1
        it ne
        cmpne r0, #K_DOWN
        bne ts_key              @ Any other key: ignored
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

@ ----------------------------------------------------------------------------
@  draw_mask_wide: r0 = x, r1 = y, r2 = bitmap, r3 = rows
@  For bitmaps wider than 32 pixels (the title): each row is TITLE_WPR
@  words, drawn as TITLE_WPR one-row draw_mask calls 32 pixels apart.
@    r4 x    r5 y    r6 row address    r7 rows left    r8 word in row
@ ----------------------------------------------------------------------------
draw_mask_wide:                 @ r0 = x, r1 = y, r2 = bitmap with
        push {r4-r8, lr}        @ TITLE_WPR words per row, r3 = rows
        mov r4, r0
        mov r5, r1
        mov r6, r2
        mov r7, r3
dmw_row:
        movs r8, #0
dmw_word:
        add r0, r4, r8, lsl #5  @ x + 32 * word
        mov r1, r5
        add r2, r6, r8, lsl #2  @ address of the word
        movs r3, #1             @ one row
        bl draw_mask
        add r8, r8, #1
        cmp r8, #TITLE_WPR
        blt dmw_word
        adds r5, #1
        add r6, r6, #TITLE_WPR * 4 @ Next row of the bitmap
        subs r7, #1
        bne dmw_row
        pop {r4-r8, pc}
        .ltorg

@ ============================================================================
@  The game
@ ============================================================================
@  The history HIST keeps every move of the game as a halfword, U_NHIST
@  of them. The current position is always the start position with those
@  moves played. There is no stored undo information: to go back, the
@  game is replayed from the start (goto_ply), which takes far less than
@  a millisecond even for a long game. This keeps the history at 2 bytes
@  a move, so a whole game (HISTMAX plies) fits.

@ new_game: a fresh game for the side and players chosen on the title
@ screen, dated now
new_game:
        push {r4, lr}
        ldr r0, [r11, #U_NEWSIDE]
        str r0, [r11, #U_HUMAN]
        bl start_position
        bl reset_state
        bl set_game_names       @ Who plays (players.s)
        bl set_game_date        @ and when it started
        pop {r4, pc}

@ start_position: set up the board at the start of a game
@ Copies the 70-character start position text to TEXT and parses it.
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

@ goto_ply: r0 = n: put the board in the position after the first n moves
@ of the history (start position, then n calls to make)
goto_ply:                       @ r0 = n: position after the first n
        push {r4, r5, lr}       @ moves of the history
        mov r4, r0              @ r4 = n
        bl start_position
        movs r5, #0             @ r5 = moves played so far
gp_loop:
        cmp r5, r4
        bge gp_done
        add r0, r11, #HIST
        ldrh r0, [r0, r5, lsl #1] @ HIST + 2 * r5
        bl make
        adds r5, #1
        b gp_loop
gp_done:
        pop {r4, r5, pc}

@ entry_step: r0 = ply: play move number ply of the history on the board
@ (which must be in the position just before it) -> r0 = the move with
@ its description bits: piece and capture from move_entry before the
@ move, check (bit 20) from the position after it. Used to list moves.
entry_step:                     @ r0 = ply: play that move of the history
        push {r4, lr}           @ -> r0 = its entry (piece, capture, check)
        add r1, r11, #HIST
        ldrh r0, [r1, r0, lsl #1]
        mov r4, r0              @ r4 = move
        bl move_entry           @ Describe it first
        mov r1, r4
        mov r4, r0              @ r4 = entry
        mov r0, r1
        bl make                 @ Then play it
        bl in_check             @ Does it give check?
        cmp r0, #0
        it ne
        orrne r4, r4, #0x100000
        mov r0, r4
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  reset_state: a fresh game state for the position on the board
@  Empty history and marks, nothing picked or hidden, and the board
@  turned so that the player's pieces are at the bottom (only when
@  playing Black against the machine), with the cursor on the king's
@  pawn (e2 for White, e7 for Black, which is screen square 51 when
@  the board is turned).
@ ----------------------------------------------------------------------------
reset_state:                    @ Fresh game state for the position
        add r0, r11, #MOVES     @ Empty move stack
        str r0, [r11, #MSP]
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_LAST]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        str r0, [r11, #U_EXITARM]
        str r0, [r11, #U_MSG]
        mvn r0, #0              @ -1: none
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

@ game_status: work out U_STATUS for the position (see status in engine.s)
@ and declare a draw (4) when the history is full, so a game can never
@ outgrow HIST.
game_status:                    @ Status of the position: also a draw
        push {r4, lr}           @ (4) when the history is full
        bl status
        ldr r1, [r11, #U_NHIST]
        movw r2, #HISTMAX
        cmp r1, r2
        blt gs_done
        cmp r0, #2              @ (a mate on the last move stays a mate)
        it lt
        movlt r0, #4
gs_done:
        str r0, [r11, #U_STATUS]
        pop {r4, pc}

@ my_turn: -> r0 = 1 if a person moves now, 0 if the machine does
my_turn:                        @ -> r0 = 1 if a player moves now
        ldr r1, [r11, #U_HUMAN]
        movs r0, #1
        cmp r1, #16             @ Two players: always
        it eq
        bxeq lr
        ldrb r2, [r11, #SIDE]   @ Otherwise when the side to move is yours
        cmp r1, r2
        it ne
        movne r0, #0
        bx lr

@ ----------------------------------------------------------------------------
@  game: play until the player leaves (EXIT twice)
@  gm_new_pos runs after every change of position: it works out the
@  status and redraws everything. Then, if the game is not over and it
@  is the machine's turn, it thinks and plays. Otherwise it waits for a
@  key and handles it:
@    EXIT       first press arms (message), second press leaves
@    F3         turn the board
@    F2, BSP    drop the picked piece, or take back moves
@    F1, +      suggestions
@    8 2 4 6, arrows   move the cursor (only the two squares are redrawn)
@    5, ENTER   pick a piece, or move the picked piece here
@  Any key clears a message shown on the status line.
@    r4 key    r5 cursor before    r6 cursor after
@ ----------------------------------------------------------------------------
game:
        push {r4-r8, lr}
gm_new_pos:
        bl game_status
        bl draw_all
gm_turn:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Game over: only keys from now on
        bl my_turn
        cmp r0, #0
        bne gm_input
        movs r0, #1             @ My move
        str r0, [r11, #U_MSG]   @ (Thinking... on the status line)
        bl refresh_panel
        bl think                @ r0 = move, 0 if none found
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
        bne gm_leave            @ Second EXIT: leave
        movs r0, #1             @ First EXIT: ask for another one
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
        cmp r4, #K_F3           @ F3: turn the board around
        bne gm_kundo
        ldr r0, [r11, #U_FLIP]
        eor r0, r0, #1
        str r0, [r11, #U_FLIP]
        ldr r0, [r11, #U_CUR]   @ Keep the cursor on the same board
        rsb r0, r0, #63         @ square (it is a screen square)
        str r0, [r11, #U_CUR]
        bl draw_all
        b gm_input
gm_kundo:
        cmp r4, #K_F2           @ F2 or backspace
        it ne
        cmpne r4, #K_BSP
        bne gm_khint
        ldr r0, [r11, #U_SEL]
        cmp r0, #0
        blt gm_undo
        bl unpick               @ A piece is picked: just drop it
        b gm_input
gm_undo:
        bl take_back
        b gm_new_pos
gm_khint:
        cmp r4, #K_F1           @ F1 or +: suggestions
        it ne
        cmpne r4, #K_ADD
        bne gm_kplay
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Not when the game is over
        movs r0, #4             @ Looking for moves...
        str r0, [r11, #U_MSG]
        bl refresh_panel
        bl suggest
        movs r0, #0
        str r0, [r11, #U_MSG]
        bl draw_all             @ Board (best one framed) and the list
        b gm_input
gm_kplay:
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge gm_input            @ Game over: no more moves
        ldr r5, [r11, #U_CUR]   @ Cursor keys
        mov r6, r5
        cmp r4, #K_8            @ Up, unless on the top row
        it ne
        cmpne r4, #K_UP
        bne gm_kdown
        cmp r5, #8
        it ge
        subge r6, #8
        b gm_move_cursor
gm_kdown:
        cmp r4, #K_2            @ Down, unless on the bottom row
        it ne
        cmpne r4, #K_DOWN
        bne gm_kleft
        cmp r5, #56
        it lt
        addlt r6, #8
        b gm_move_cursor
gm_kleft:
        cmp r4, #K_4            @ Left, unless in the first column
        bne gm_kright
        ands r0, r5, #7
        it ne
        subne r6, #1
        b gm_move_cursor
gm_kright:
        cmp r4, #K_6            @ Right, unless in the last column
        bne gm_kpick
        and r0, r5, #7
        cmp r0, #7
        it lt
        addlt r6, #1
        b gm_move_cursor
gm_kpick:
        cmp r4, #K_5            @ 5 or ENTER: pick or move
        it ne
        cmpne r4, #K_ENTER
        bne gm_input
        bl pick
        cmp r0, #0
        beq gm_input
        b gm_new_pos            @ A move was played
gm_move_cursor:
        cmp r6, r5
        beq gm_input            @ Against the edge: nothing to do
        str r6, [r11, #U_CUR]
        ldr r0, [r11, #U_FLIP]  @ Redraw the old and new squares
        cmp r0, #0
        it ne
        rsbne r5, r5, #63       @ (old screen square -> board square)
        mov r0, r5
        bl refresh_square
        bl cursor_sq
        bl refresh_square
        b gm_input
gm_leave:
        pop {r4-r8, pc}
        .ltorg

@ unpick: forget the picked piece and its targets, redraw the board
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

@ ----------------------------------------------------------------------------
@  pick: 5 or ENTER on the cursor square -> r0 = 1 if a move was played
@  On a piece of the side to move: pick it (or pick another one) and
@  mark its legal targets. Elsewhere, with a piece picked: play the move
@  if the square is a legal target, or say it is not legal.
@    r4 square 0..63    r5 0x88 square    r6 picked square
@ ----------------------------------------------------------------------------
pick:                           @ 5 or ENTER -> r0 = 1 if a move was made
        push {r4-r6, lr}
        bl cursor_sq
        mov r4, r0              @ r4 = square
        bl to88
        mov r5, r0              @ r5 = 0x88 square
        ldrb r0, [r11, r5]
        cmp r0, #0
        beq pk_target           @ Empty: maybe a target
        and r0, r0, #8
        ldrb r1, [r11, #SIDE]   @ The side to move (always yours
        cmp r0, r1              @ when you can pick)
        bne pk_target           @ An enemy piece: maybe a capture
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
        blt pk_no               @ Nothing picked: ignore the key
        ldr r0, [r11, #U_TGT0]  @ Is the square one of the targets?
        cmp r4, #32
        blt pk_bit
        ldr r0, [r11, #U_TGT1]
pk_bit:
        and r1, r4, #31
        lsr r0, r0, r1
        tst r0, #1
        beq pk_illegal
        mov r0, r6              @ Yes: move = picked | square << 7
        bl to88
        orr r0, r0, r5, lsl #7
        bl play_move
        movs r0, #1
        pop {r4-r6, pc}
pk_illegal:
        movs r0, #3             @ Not a legal move
        str r0, [r11, #U_MSG]
        bl refresh_panel
pk_no:
        movs r0, #0
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  targets: r0 = board square 0..63 of a piece: set U_TGT0/U_TGT1, one
@  bit per board square it can legally move to (pseudo-legal moves from
@  gen, kept if make + illegal_check says the king is safe)
@    r4 scan pointer    r5 end of list    r6 move    r7 undo
@    r8 0x88 square of the piece
@ ----------------------------------------------------------------------------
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
        and r0, r6, #0x7F       @ Only moves of this piece
        cmp r0, r8
        bne tg_loop
        mov r0, r6
        bl make
        mov r7, r0
        bl illegal_check
        cmp r0, #0
        bne tg_un
        lsr r0, r6, #7          @ Legal: set the bit of its target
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

@ ----------------------------------------------------------------------------
@  play_move: r0 = legal move: animate it, make it, add it to the history
@  The board is redrawn first without marks and with the piece lifted
@  (U_HIDE), then the piece slides, then the move is made on the board.
@  The caller redraws the new position.
@    r4 move    r6 from 0..63    r7 to 0..63
@ ----------------------------------------------------------------------------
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
        and r0, r4, #0x7F       @ The piece that moves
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
        str r4, [r11, #U_LAST]  @ For the corner marks
        bl clear_marks
        pop {r4-r7, pc}

@ clear_marks: no suggestions, no picked piece, no targets
clear_marks:
        movs r0, #0
        str r0, [r11, #U_HINTN]
        str r0, [r11, #U_TGT0]
        str r0, [r11, #U_TGT1]
        mvn r0, #0
        str r0, [r11, #U_SEL]
        bx lr

@ take_back: undo one move, and a second one if it is then the machine's
@ turn (so you get back to your own move). In two-player mode my_turn is
@ always true, so exactly one move is taken back.
take_back:                      @ Undo your last move (and my reply)
        push {r4, lr}
        bl undo_one
        cmp r0, #0
        beq tb_done             @ Nothing left to undo
        bl my_turn
        cmp r0, #0
        bne tb_done
        bl undo_one
tb_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  undo_one: take back the last move of the history -> r0 = 0 if there
@  was none. Replays the game up to just before it, then slides the
@  piece back from its target to where it came from (the board already
@  shows it there, so the from square is hidden during the slide).
@    r4 new history length    r5 move    r6 from    r7 to
@ ----------------------------------------------------------------------------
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
        and r0, r5, #0x7F       @ The piece, now back on its from square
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
@  Searches 1 ply deep, then 2, ... up to the level. Each pass is quick
@  compared with the next, and puts the best move of the previous pass
@  first (BEST), which makes the next pass faster. The answer is the
@  best move of the last pass that finished (U_BDONE): a pass stopped
@  by EXIT or the 30 s limit (poll) is thrown away. No new pass starts
@  after 8 seconds, since it would probably not finish in time.
@    r4 level    r5 depth of this pass
@ ----------------------------------------------------------------------------
think:
        push {r4-r6, lr}
        bl now_ms
        str r0, [r11, #U_T0]    @ Start time for poll and the 8 s rule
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
        mov r0, r5              @ search(depth, -INF, INF, ply 0)
        ldr r1, =-INF
        ldr r2, =INF
        movs r3, #0
        bl search
        ldr r0, [r11, #ABORT]
        cmp r0, #0
        bne th_done             @ Stopped: keep the previous answer
        ldr r0, [r11, #BEST]    @ This pass finished: its move counts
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
        bl flush_keys           @ Keys pressed while thinking are dropped
        ldr r0, [r11, #U_BDONE]
        cmp r0, #0              @ Even the first pass was stopped: take
        it eq                   @ whatever it had found
        ldreq r0, [r11, #BEST]
        pop {r4-r6, pc}

@ Suggestions: the three best moves, searched 3 plies deep. Each move is
@ searched with the third best score so far as its lower bound
@ Each legal move is played and its reply searched 2 plies deep (3 in
@ all). Once three moves are listed, a move only needs searching well
@ enough to tell whether it beats the third one, so the search window
@ is (-INF, -third score) for the reply, which cuts most of the work.
@ The list U_HINTM / U_HINTS is kept sorted, best first, by add_hint.
@    r4 scan pointer    r5 end of the list    r6 move    r7 undo
@    r8 score of the move    r10 score to beat
@ ----------------------------------------------------------------------------
suggest:
        push {r4-r8, r10, lr}
        bl now_ms
        str r0, [r11, #U_T0]
        movs r0, #0
        str r0, [r11, #ABORT]
        str r0, [r11, #U_HINTN]
        str r0, [r11, #NODES]
        add r4, r11, #MOVES     @ The root move list at the bottom of
        mov r0, r4              @ MOVES, the search uses what follows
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
        bne sg_un               @ Illegal: skip it
        ldr r10, =-INF          @ r10 = score to beat
        ldr r0, [r11, #U_HINTN]
        cmp r0, #3
        blt sg_search           @ Fewer than three: anything goes in
        ldr r10, [r11, #U_HINTS + 8] @ else beat the third
sg_search:
        movs r0, #2             @ The reply, 2 plies deep, ply 1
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
        bne sg_done             @ EXIT or too long: show what we have
        cmp r8, r10
        ble sg_loop             @ Not good enough for the list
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

@ ----------------------------------------------------------------------------
@  add_hint: r0 = move, r1 = score: insert into the list of the three
@  best suggestions, kept sorted best first. With three already listed,
@  the last one falls off. Insertion sort: start at the last slot and
@  move worse entries down until the right place is found.
@    r4 slot    r5 entry being moved
@ ----------------------------------------------------------------------------
add_hint:                       @ r0 = move, r1 = score
        push {r4-r6, lr}
        ldr r4, [r11, #U_HINTN]
        cmp r4, #3
        it lt
        addlt r4, #1            @ One more entry, up to three
        str r4, [r11, #U_HINTN]
        subs r4, #1             @ r4 = slot, moving up while better
ah_loop:
        cmp r4, #0
        beq ah_put              @ Top of the list
        add r2, r11, #U_HINTS
        subs r3, r4, #1
        ldr r5, [r2, r3, lsl #2] @ Score of the entry above
        cmp r1, r5
        ble ah_put              @ Not better: our place is here
        str r5, [r2, r4, lsl #2] @ Better: move that entry down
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
@  Zero-terminated texts (.asciz). Labels are offsets: add U_BASE, or
@  use text_at / put_str, which do it.
@ Title screen
STR_CHESS:      .asciz "Chess"
STR_BY:         .asciz "by Gery Vessere & Claude Code"
STR_PLAYAS:     .asciz "Play as"
STR_1W:         .asciz "1 White"
STR_2B:         .asciz "2 Black"
STR_3P:         .asciz "3 Two players"
STR_LEVEL:      .asciz "Level"
STR_PLUSMINUS:  .asciz "+ / -"
STR_START:      .asciz "ENTER  start"
STR_QUIT:       .asciz "EXIT  quit"
STR_HISTORY:    .asciz "F2  past games"
STR_4PLAYER:    .asciz "4 Player: "
STR_4WHITE:     .asciz "4 White: "
STR_5BLACK:     .asciz "5 Black: "
@ Panel: the players
STR_WHITEC:     .asciz "W: "
STR_BLACKC:     .asciz "B: "
@ Status line: messages
STR_THINK:      .asciz "Thinking..."
STR_EXIT:       .asciz "EXIT again: leave"
STR_ILLEGAL:    .asciz "Not a legal move"
STR_LOOKING:    .asciz "Searching..."
@ Status line: game status
STR_WIN:        .asciz "Mate, you win!"
STR_LOSE:       .asciz "Checkmate, I win"
STR_WWINS:      .asciz "Mate, White wins!"
STR_BWINS:      .asciz "Mate, Black wins!"
STR_DRAW:       .asciz "Stalemate, draw"
STR_TOOLONG:    .asciz "Draw: too long"
STR_CHECK:      .asciz "Check!"
STR_CHECKYOU:   .asciz "Check! Your move"
STR_CHECKW:     .asciz "White in check"
STR_CHECKB:     .asciz "Black in check"
STR_YOURMOVE:   .asciz "Your move"
STR_WMOVE:      .asciz "White to move"
STR_BMOVE:      .asciz "Black to move"
STR_EMPTY:      .asciz ""
@ Panel: suggestions and keys
STR_HINTS:      .asciz "Suggestions"
STR_KEYS1:      .asciz "F1 hint  F2 undo"
STR_KEYS2:      .asciz "F3 flip EXIT menu"
@ Move notation
STR_OO:         .asciz "O-O"
STR_OOO:        .asciz "O-O-O"
@ Start position, in the format parse reads (see engine.s)
STR_STARTPOS:   .asciz "rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNRwKQkq-"
@ Piece letters by type: none (space) for pawns, N B R Q K
PLETTERS:       .byte 32, 80, 78, 66, 82, 81, 75, 32
@ The decorative rank on the title screen: R N B Q K B N R (white)
TRANK:          .byte 4, 2, 3, 5, 6, 3, 2, 4
        .align 2


@ ============================================================================
@  Players: names for the games
@ ============================================================================
@  The known players are kept in the RPL variable ChessPlayers, a list of
@  texts like { "Gery" "Sam" }, most recently chosen first. While the
@  game runs they are copied in PLAYERS (PLAYMAX entries of 16 bytes,
@  each a name of up to 15 characters and a zero), U_NPLAY of them.
@  The title screen shows who plays: U_SEL1 and U_SEL2 are indexes in
@  PLAYERS, or -1 for Guest. Against the machine U_SEL1 is you; in a
@  two-player game U_SEL1 plays White and U_SEL2 Black.
@  Choosing a player moves it to the front of the list, so next time it
@  is chosen already. The list is only written back (at quit) if it
@  changed (U_PDIRTY): a player was chosen, added or deleted.
@  A new game copies the names into W_NAME and B_NAME (the machine is
@  called Chess level N), where they stay with the game: in ChessGame
@  if it is left unfinished, and in its record in ChessGames.

@ ----------------------------------------------------------------------------
@  load_players: read ChessPlayers into PLAYERS
@  Evaluates IFERR 'ChessPlayers' RCL Explode THEN DROP 0 END, which
@  leaves the names and their count on the stack (Explode on a list), or
@  just 0 if there is no such variable. The names come off the stack last
@  first. Names past PLAYMAX are dropped. Default choice: the first two
@  players, or Guest.
@    r4 depth before    r5 number of names    r6 index
@ ----------------------------------------------------------------------------
load_players:
        push {r4-r6, lr}
        movs r0, #0
        str r0, [r11, #U_NPLAY]
        str r0, [r11, #U_PDIRTY]
        rpl Depth
        mov r4, r0
        ldr r0, =SRC_LOADP
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #SRC_LOADP_END - SRC_LOADP
        rpl Evaluate
        cmp r0, #0
        bne lp_sel
        rpl Depth               @ The count must be there
        cmp r0, r4
        ble lp_sel
        add r0, r11, #U_TLEN    @ r5 = count
        rpl PopInteger
        cmp r0, #0
        bne lp_sel
        ldr r5, [r11, #U_TLEN]
        cmp r5, #200            @ Not a sensible list: leave it alone
        bhi lp_sel
        subs r6, r5, #1         @ Last name first
lp_pop:
        cmp r6, #0
        blt lp_count
        cmp r6, #PLAYMAX
        bge lp_drop
        add r0, r11, #PLAYERS   @ PLAYERS + 16 * index
        add r0, r0, r6, lsl #4
        movs r1, #15
        bl pop_into
        b lp_next
lp_drop:
        add r0, r11, #U_BUF     @ Too many: read it and forget it
        movs r1, #0
        bl pop_into
lp_next:
        subs r6, #1
        b lp_pop
lp_count:
        cmp r5, #PLAYMAX
        it gt
        movgt r5, #PLAYMAX
        str r5, [r11, #U_NPLAY]
lp_sel:
        ldr r1, [r11, #U_NPLAY] @ Default: first player for White (or
        mvn r0, #0              @ you), second for Black, else Guest
        cmp r1, #0
        it gt
        movgt r0, #0
        str r0, [r11, #U_SEL1]
        mvn r0, #0
        cmp r1, #1
        it gt
        movgt r0, #1
        str r0, [r11, #U_SEL2]
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  players_push: push the player list for SRC_QUIT: if it changed, a list
@  of the names (pushed one by one, then n ToList), else the integer 0
@ ----------------------------------------------------------------------------
players_push:
        push {r4, r5, lr}
        ldr r0, [r11, #U_PDIRTY]
        cmp r0, #0
        bne pp_list
        movs r0, #0             @ Unchanged: 0
        rpl PushInteger
        pop {r4, r5, pc}
pp_list:
        ldr r5, [r11, #U_NPLAY]
        movs r4, #0
pp_loop:
        cmp r4, r5
        bge pp_make
        add r0, r11, #PLAYERS
        add r0, r0, r4, lsl #4
        bl push_cstr
        adds r4, #1
        b pp_loop
pp_make:
        add r0, r11, #U_BUF     @ n ToList
        mov r1, r5
        bl put_num
        ldr r1, =STR_TOLIST
        bl put_str
        add r1, r11, #U_BUF     @ r1 = length of the command
        sub r1, r0, r1
        add r0, r11, #U_BUF
        rpl Evaluate
        pop {r4, r5, pc}

@ ----------------------------------------------------------------------------
@  Small helpers for names and texts
@ ----------------------------------------------------------------------------

@ pop_into: r0 = buffer, r1 = room: pop a text from the RPL stack into the
@ buffer, keeping at most r1 bytes and a zero after them -> r0 = 0 if it
@ worked. U_TLEN is left with the full length of the text.
pop_into:
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        str r1, [r11, #U_TLEN]
        add r1, r11, #U_TLEN
        rpl PopText             @ r0 = buffer, r1 = &room
        cmp r0, #0
        bne pi_done
        ldr r1, [r11, #U_TLEN]  @ Zero after what was kept
        cmp r1, r5
        it hi
        movhi r1, r5
        movs r2, #0
        strb r2, [r4, r1]
pi_done:
        pop {r4, r5, pc}

@ cstrlen: r0 = address of a zero-terminated text -> r0 = its length
cstrlen:
        mov r1, r0
csl_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        bne csl_loop
        sub r0, r1, r0
        subs r0, #1
        bx lr

@ push_cstr: r0 = address of a zero-terminated text: push it on the RPL
@ stack as a text object -> r0 = 0 if it worked
push_cstr:
        push {r4, lr}
        mov r4, r0
        bl cstrlen
        mov r1, r0
        mov r0, r4
        rpl PushText
        pop {r4, pc}

@ copy16: r0 = destination, r1 = source: copy one 16-byte name slot
copy16:
        ldr r2, [r1]
        ldr r3, [r1, #4]
        str r2, [r0]
        str r3, [r0, #4]
        ldr r2, [r1, #8]
        ldr r3, [r1, #12]
        str r2, [r0, #8]
        str r3, [r0, #12]
        bx lr

@ same_text: r0, r1 = two zero-terminated texts -> r0 = 1 if equal
same_text:
st_cmp:
        ldrb r2, [r0], #1
        ldrb r3, [r1], #1
        cmp r2, r3
        bne st_diff
        cmp r2, #0
        bne st_cmp
        movs r0, #1
        bx lr
st_diff:
        movs r0, #0
        bx lr

@ put_player: r0 = where to write, r1 = player index (-1 for Guest):
@ write the name -> r0 = end (like the other put_ routines)
put_player:
        cmp r1, #0
        blt pp_guest
        add r2, r11, #PLAYERS
        add r1, r2, r1, lsl #4
        b put_cstr
pp_guest:
        ldr r1, =STR_GUEST
        b put_str

@ ----------------------------------------------------------------------------
@  set_game_names: the names of the new game from the choices, into
@  W_NAME and B_NAME: two players: SEL1 and SEL2. Against the machine:
@  SEL1 on your side and Chess level N on the other.
@ ----------------------------------------------------------------------------
set_game_names:
        push {r4, lr}
        ldr r4, [r11, #U_HUMAN]
        cmp r4, #16
        bne sgn_vs
        add r0, r11, #W_NAME    @ Two players
        ldr r1, [r11, #U_SEL1]
        bl put_player
        add r0, r11, #B_NAME
        ldr r1, [r11, #U_SEL2]
        bl put_player
        pop {r4, pc}
sgn_vs:
        add r0, r11, #W_NAME    @ You on your side...
        cmp r4, #0
        it ne
        addne r0, r11, #B_NAME
        ldr r1, [r11, #U_SEL1]
        bl put_player
        add r0, r11, #B_NAME    @ ...and the machine on the other
        cmp r4, #0
        it ne
        addne r0, r11, #W_NAME
        bl put_machine
        pop {r4, pc}

@ put_machine: r0 = where to write: Chess level N -> r0 = end
put_machine:
        push {r4, lr}
        ldr r1, =STR_MACHINE
        bl put_str
        ldr r1, [r11, #U_LEVEL]
        bl put_num
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  set_game_date: the date and time now, as YYYY-MM-DD HH:MM, in U_GDATE
@  DMCP's rtc_read fills a time structure (hour, minute, second... one
@  byte each) and a date structure (year as a halfword, month, day).
@ ----------------------------------------------------------------------------
set_game_date:
        push {r4, lr}
        add r0, r11, #U_RTC
        add r1, r11, #U_RTCD
        ldr r3, =RTC_READ
        blx r3
        add r4, r11, #U_GDATE
        add r0, r11, #U_RTCD    @ Year, 4 digits
        ldrh r1, [r0]
        movs r2, #100
        udiv r1, r1, r2         @ century,
        mov r0, r4
        bl put2
        add r1, r11, #U_RTCD
        ldrh r1, [r1]
        movs r2, #100           @ and year in the century
        udiv r3, r1, r2
        mls r1, r3, r2, r1
        bl put2
        movs r1, #45            @ -
        strb r1, [r0], #1
        add r1, r11, #U_RTCD
        ldrb r1, [r1, #2]       @ Month
        bl put2
        movs r1, #45
        strb r1, [r0], #1
        add r1, r11, #U_RTCD
        ldrb r1, [r1, #3]       @ Day
        bl put2
        movs r1, #32            @ space
        strb r1, [r0], #1
        add r1, r11, #U_RTC
        ldrb r1, [r1]           @ Hour
        bl put2
        movs r1, #58            @ :
        strb r1, [r0], #1
        add r1, r11, #U_RTC
        ldrb r1, [r1, #1]       @ Minute
        bl put2
        pop {r4, pc}

@ put2: r0 = where to write, r1 = 0..99: two digits, then a zero
@ -> r0 = end (after the digits)
put2:
        movs r2, #10
        udiv r3, r1, r2         @ Tens
        mls r1, r3, r2, r1      @ Units
        adds r3, #48
        strb r3, [r0], #1
        adds r1, #48
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  Changing the list. Each keeps U_SEL1 and U_SEL2 on the same players.
@ ----------------------------------------------------------------------------

@ promote: r0 = index: move that player to the front of the list
@ The entries before it move down by one.
@    r4 index    r5 entry being moved
promote:
        push {r4, r5, lr}
        mov r4, r0
        add r0, r11, #U_BUF     @ Keep the name aside
        add r1, r11, #PLAYERS
        add r1, r1, r4, lsl #4
        bl copy16
        mov r5, r4
pr_shift:
        cmp r5, #0
        beq pr_put
        add r0, r11, #PLAYERS   @ PLAYERS[r5] = PLAYERS[r5 - 1]
        add r0, r0, r5, lsl #4
        sub r1, r0, #16
        bl copy16
        subs r5, #1
        b pr_shift
pr_put:
        add r0, r11, #PLAYERS
        add r1, r11, #U_BUF
        bl copy16
        add r0, r11, #U_SEL1    @ Fix the choices
        bl pr_fix
        add r0, r11, #U_SEL1    @ (U_SEL2 = U_SEL1 + 4)
        adds r0, #4
        bl pr_fix
        movs r0, #1
        str r0, [r11, #U_PDIRTY]
        pop {r4, r5, pc}
pr_fix:                         @ r0 = address of a choice, r4 = index
        ldr r1, [r0]
        cmp r1, r4
        beq prf_front           @ The promoted player: now first
        cmp r1, #0
        blt prf_done            @ Guest: unchanged
        cmp r1, r4
        bgt prf_done            @ After it: unchanged
        adds r1, #1             @ Before it: one further down
        str r1, [r0]
        bx lr
prf_front:
        movs r1, #0
        str r1, [r0]
prf_done:
        bx lr

@ delete_player: r0 = index: remove that player from the list
@ A choice of that player becomes Guest.
@    r4 index    r5 entry being moved    r6 count
delete_player:
        push {r4-r6, lr}
        mov r4, r0
        ldr r6, [r11, #U_NPLAY]
        mov r5, r4
dp_shift:
        adds r0, r5, #1
        cmp r0, r6
        bge dp_count
        add r0, r11, #PLAYERS   @ PLAYERS[r5] = PLAYERS[r5 + 1]
        add r0, r0, r5, lsl #4
        add r1, r0, #16
        bl copy16
        adds r5, #1
        b dp_shift
dp_count:
        subs r6, #1
        str r6, [r11, #U_NPLAY]
        add r0, r11, #U_SEL1
        bl dp_fix
        add r0, r11, #U_SEL1    @ (U_SEL2 = U_SEL1 + 4)
        adds r0, #4
        bl dp_fix
        movs r0, #1
        str r0, [r11, #U_PDIRTY]
        pop {r4-r6, pc}
dp_fix:                         @ r0 = address of a choice, r4 = index
        ldr r1, [r0]
        cmp r1, r4
        bne dpf_after
        mvn r1, #0              @ The deleted player: Guest
        str r1, [r0]
        bx lr
dpf_after:
        it gt                   @ After it: one up
        subgt r1, #1
        str r1, [r0]
        bx lr

@ add_player: r0 = address of the choice to set (U_SEL1 or U_SEL2): add
@ the name in U_NAMEBUF and choose it. If the name is known already, that
@ player is chosen. If the list is full, the last player is dropped.
@    r4 choice address    r5 index
add_player:
        push {r4-r6, lr}
        mov r4, r0
        movs r5, #0             @ Known already?
ap_find:
        ldr r0, [r11, #U_NPLAY]
        cmp r5, r0
        bge ap_new
        add r0, r11, #PLAYERS
        add r0, r0, r5, lsl #4
        add r1, r11, #U_NAMEBUF
        bl same_text
        cmp r0, #0
        bne ap_choose
        adds r5, #1
        b ap_find
ap_new:
        ldr r5, [r11, #U_NPLAY] @ A new slot at the end,
        cmp r5, #PLAYMAX
        blt ap_room
        movs r5, #PLAYMAX - 1   @ or the last one when full: whoever
        ldr r0, [r11, #U_SEL1]  @ chose it becomes Guest
        cmp r0, r5
        itt eq
        mvneq r0, #0
        streq r0, [r11, #U_SEL1]
        ldr r0, [r11, #U_SEL2]
        cmp r0, r5
        itt eq
        mvneq r0, #0
        streq r0, [r11, #U_SEL2]
        b ap_copy
ap_room:
        adds r0, r5, #1
        str r0, [r11, #U_NPLAY]
ap_copy:
        add r0, r11, #PLAYERS
        add r0, r0, r5, lsl #4
        add r1, r11, #U_NAMEBUF
        bl copy16
ap_choose:
        str r5, [r4]            @ Choose it, then bring it to the front
        mov r0, r5
        bl promote
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  pick_player: r0 = 1 to choose White (or you), 2 to choose Black
@  A list of the players, then Guest, then + New player. The current
@  choice is selected first. ENTER chooses, backspace deletes a player,
@  EXIT leaves the choice as it was.
@    r4 address of the choice    r5 rows    r6 selected row    r7 which
@    r8 row being drawn    r10 y
@ ----------------------------------------------------------------------------
pick_player:
        push {r4-r8, r10, lr}
        mov r7, r0
        add r4, r11, #U_SEL1    @ U_SEL1 or U_SEL2
        cmp r7, #2
        it eq
        addeq r4, #4
        ldr r6, [r4]            @ Start on the current choice
        cmp r6, #0
        it lt
        ldrlt r6, [r11, #U_NPLAY] @ (the Guest row)
pk_draw:
        ldr r5, [r11, #U_NPLAY] @ Rows: players, Guest, New player
        adds r5, #2
        cmp r6, r5              @ (after a delete, stay in the list)
        it ge
        subge r6, r5, #1
        bl clear_screen
        ldr r2, =STR_PICKW      @ Title
        ldr r0, [r11, #U_NEWSIDE]
        cmp r0, #16
        it ne
        ldrne r2, =STR_PICKYOU
        cmp r7, #2
        it eq
        ldreq r2, =STR_PICKB
        movs r0, #20
        movs r1, #4
        movs r3, #5
        bl text_at
        movs r8, #0
        movs r10, #38
pk_row:
        cmp r8, r5
        bge pk_foot
        cmp r8, r6              @ Selected: a black bar
        bne pk_text
        movs r0, #40
        mov r1, r10
        movw r2, #320
        movs r3, #FH
        movs r12, #1
        bl rect_c
pk_text:
        add r0, r11, #U_BUF     @ The row's text
        ldr r1, [r11, #U_NPLAY]
        cmp r8, r1
        bgt pk_new
        mov r1, r8              @ A player (index), or Guest (when
        ldr r2, [r11, #U_NPLAY] @ the row is just after them)
        cmp r1, r2
        it eq
        mvneq r1, #0
        bl put_player
        b pk_put
pk_new:
        ldr r1, =STR_NEWPLAYER
        bl put_str
pk_put:
        movs r0, #48
        mov r1, r10
        movs r3, #0             @ White on black when selected
        cmp r8, r6
        it eq
        moveq r3, #2
        bl buf_at
        adds r8, #1
        adds r10, #15
        b pk_row
pk_foot:
        movs r0, #20
        movs r1, #224
        ldr r2, =STR_PICKKEYS
        movs r3, #0
        bl text_at
        bl refresh
pk_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq pk_done
        cmp r0, #K_8            @ Up
        it ne
        cmpne r0, #K_UP
        bne pk_down
        cmp r6, #0
        it gt
        subgt r6, #1
        b pk_draw
pk_down:
        cmp r0, #K_2            @ Down
        it ne
        cmpne r0, #K_DOWN
        bne pk_del
        subs r1, r5, #1
        cmp r6, r1
        it lt
        addlt r6, #1
        b pk_draw
pk_del:
        cmp r0, #K_BSP          @ Backspace: delete the player
        bne pk_ok
        ldr r1, [r11, #U_NPLAY]
        cmp r6, r1
        bge pk_key              @ (not Guest or New player)
        mov r0, r6
        bl delete_player
        b pk_draw
pk_ok:
        cmp r0, #K_5
        it ne
        cmpne r0, #K_ENTER
        bne pk_key
        ldr r1, [r11, #U_NPLAY]
        cmp r6, r1
        blt pk_player
        bgt pk_typed
        mvn r0, #0              @ Guest
        str r0, [r4]
        b pk_done
pk_player:
        str r6, [r4]            @ A player: chosen, and first in the list
        mov r0, r6
        bl promote
        b pk_done
pk_typed:
        bl name_entry           @ New player: type the name
        cmp r0, #0
        beq pk_draw             @ Cancelled: back to the list
        mov r0, r4
        bl add_player
pk_done:
        pop {r4-r8, r10, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  name_entry: type a new name in U_NAMEBUF -> r0 = 1, or 0 if cancelled
@  Letters are on the keys as in DB48x's alpha mode (KEYLETTERS below),
@  R/S is a space. The first letter of each word is a capital, the next
@  ones small; SHIFT swaps that for the next letter. Backspace erases,
@  ENTER accepts (not an empty name), EXIT cancels.
@    r4 length    r5 key
@ ----------------------------------------------------------------------------
name_entry:
        push {r4, r5, lr}
        movs r4, #0
        strb r4, [r11, #U_NAMEBUF]
        movs r0, #1             @ First letter: a capital
        str r0, [r11, #U_CAPS]
ne_draw:
        bl clear_screen
        movs r0, #20
        movs r1, #10
        ldr r2, =STR_NEWNAME
        movs r3, #5
        bl text_at
        movs r0, #50            @ The field: a frame with the name in
        movs r1, #60            @ double size and a cursor after it
        movw r2, #300
        movs r3, #40
        movs r12, #1
        bl outline
        add r0, r11, #U_BUF     @ Name and cursor
        add r1, r11, #U_NAMEBUF
        bl put_cstr
        movs r1, #95            @ _
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        movs r0, #60
        movs r1, #65
        movs r3, #4
        bl buf_at
        movs r0, #20
        movs r1, #120
        ldr r2, =STR_NAMEHELP1
        movs r3, #0
        bl text_at
        movs r0, #20
        movs r1, #140
        ldr r2, =STR_NAMEHELP2
        movs r3, #0
        bl text_at
        movs r0, #20
        movs r1, #160
        ldr r2, =STR_NAMEHELP3
        movs r3, #0
        bl text_at
        bl refresh
ne_key:
        bl wait_key
        mov r5, r0
        cmp r5, #K_EXIT
        beq ne_cancel
        cmp r5, #K_ENTER
        bne ne_bsp
        cmp r4, #0
        beq ne_key              @ Not an empty name
        movs r0, #1
        pop {r4, r5, pc}
ne_bsp:
        cmp r5, #K_BSP
        bne ne_shift
        cmp r4, #0
        beq ne_key
        subs r4, #1             @ Erase the last character
        add r0, r11, #U_NAMEBUF
        movs r1, #0
        strb r1, [r0, r4]
        bl ne_autocaps
        b ne_draw
ne_shift:
        cmp r5, #K_SHIFT        @ SHIFT: capital or small, next letter
        bne ne_char
        ldr r0, [r11, #U_CAPS]
        eor r0, r0, #1
        str r0, [r11, #U_CAPS]
        b ne_key
ne_char:
        cmp r5, #36             @ Only keys that carry a letter
        bhi ne_key
        ldr r0, =KEYLETTERS
        ldr r1, [r11, #U_BASE]
        add r0, r1
        add r0, r0, r5
        subs r0, #1             @ Letter of key r5 (keys start at 1)
        ldrb r1, [r0]
        cmp r1, #0
        beq ne_key
        cmp r4, #NAMEMAX
        bge ne_key              @ Full
        cmp r1, #32
        bne ne_letter
        cmp r4, #0              @ No space first
        beq ne_key
        b ne_add
ne_letter:
        ldr r0, [r11, #U_CAPS]
        cmp r0, #0
        it eq
        addeq r1, #32           @ Small letter
ne_add:
        add r0, r11, #U_NAMEBUF
        strb r1, [r0, r4]
        adds r4, #1
        movs r1, #0
        strb r1, [r0, r4]
        bl ne_autocaps
        b ne_draw
ne_cancel:
        movs r0, #0
        pop {r4, r5, pc}
@ ne_autocaps: a capital next if the name is empty or ends with a space
ne_autocaps:                    @ r4 = length
        movs r0, #1
        cmp r4, #0
        beq nac_set
        add r1, r11, #U_NAMEBUF
        add r1, r1, r4
        subs r1, #1             @ Last character
        ldrb r1, [r1]
        cmp r1, #32
        it ne
        movne r0, #0
nac_set:
        str r0, [r11, #U_CAPS]
        bx lr
        .ltorg

@ ----------------------------------------------------------------------------
@  Texts for the players
@ ----------------------------------------------------------------------------
@ The letter of each key in alpha mode (key code - 1 is the index), as in
@ DB48x: 0 for keys without a letter. R/S (key 36) is a space.
KEYLETTERS:
        .byte 65, 66, 67, 68, 69, 70            @ A..F  (keys 1-6)
        .byte 71, 72, 73, 74, 75, 76            @ G..L  (keys 7-12)
        .byte 0, 77, 78, 79, 0                  @ ENTER M N O BSP
        .byte 0, 80, 81, 82, 83                 @ up P Q R S (7 8 9 /)
        .byte 0, 84, 85, 86, 87                 @ down T U V W (4 5 6 x)
        .byte 0, 88, 89, 90, 0                  @ SHIFT X Y Z (1 2 3) -
        .byte 0, 0, 0, 32                       @ EXIT 0 . R/S = space
SRC_LOADP:      .ascii "IFERR 'ChessPlayers' RCL Explode THEN DROP 0 END"
SRC_LOADP_END:
STR_TOLIST:     .asciz " ToList"
STR_GUEST:      .asciz "Guest"
STR_MACHINE:    .asciz "Chess level "
STR_PICKW:      .asciz "White player"
STR_PICKB:      .asciz "Black player"
STR_PICKYOU:    .asciz "Who plays?"
STR_NEWPLAYER:  .asciz "+ New player"
STR_PICKKEYS:   .asciz "ENTER choose BSP delete EXIT back"
STR_NEWNAME:    .asciz "New player"
STR_NAMEHELP1:  .asciz "Letters are on the keys, as in ALPHA"
STR_NAMEHELP2:  .asciz "R/S space    SHIFT capital or small"
STR_NAMEHELP3:  .asciz "BSP erase    ENTER done   EXIT cancel"
        .align 2


@ ============================================================================
@  Past games: the list and the replay
@ ============================================================================
@  Every game played is recorded in the RPL variable ChessGames, a list
@  with one entry per game, oldest first. Each entry is a list of five
@  texts:  { date-and-time  white  black  result  moves }
@  for example { "2026-12-04 13:56" "Gery" "Chess level 2" "1-0" "dT<L" },
@  where the moves are written two characters per ply as in ChessGame
@  ('0' + square number of the start, then of the end, see save.s).
@  Games played in this run are not stored yet: their records wait on the
@  RPL stack in a list (U_LOGN of them, see log_game), and are added to
@  ChessGames at quit. The game list shows both, newest first: row 0 is
@  the newest game. A game number g counts from the oldest (0) instead:
@  g < U_HSTORED is entry g + 1 of ChessGames, larger g are in the list
@  waiting on the stack.
@  Resuming a game (F1 in the list) takes its record out. That is done by
@  building, on the stack, the list of every game but that one: it then
@  replaces ChessGames at quit (U_GREPL), and U_HSTORED is 0 from then on
@  since all the games are in the list on the stack.
@  Records are read with Evaluate and an RPL command built in U_BUF, like
@    IFERR 'ChessGames' RCL 12 Get Explode DROP THEN END
@  which leaves the five texts of the record on the stack (Explode puts a
@  list's items on the stack, then their count, which DROP removes).
@  Reading a stored record copies nothing: RCL and Get push references.

@ ----------------------------------------------------------------------------
@  count_games: U_HSTORED = number of games in ChessGames (0 if none)
@ ----------------------------------------------------------------------------
count_games:
        push {r4, lr}
        movs r0, #0
        str r0, [r11, #U_HSTORED]
        ldr r1, [r11, #U_GREPL] @ After a resume every game is in the
        cmp r1, #0              @ list on the stack: none to count here
        bne cg_done
        rpl Depth
        mov r4, r0
        ldr r0, =SRC_COUNT
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #SRC_COUNT_END - SRC_COUNT
        rpl Evaluate
        cmp r0, #0
        bne cg_done
        rpl Depth
        cmp r0, r4
        ble cg_done
        add r0, r11, #U_TLEN
        rpl PopInteger
        cmp r0, #0
        bne cg_done
        ldr r0, [r11, #U_TLEN]
        str r0, [r11, #U_HSTORED]
cg_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  fetch_record: r0 = game number g, r1 = 1 if the list of new records is
@  on top of the RPL stack, 2 if it is just below the top
@  -> r0 = 1 with the five texts of the record pushed, 0 if it could not
@  be read (nothing is left on the stack then)
@    r4 g    r5 level of the list    r6 depth before
@ ----------------------------------------------------------------------------
fetch_record:
        push {r4-r6, lr}
        mov r4, r0
        mov r5, r1
        rpl Depth
        mov r6, r0
        add r0, r11, #U_BUF     @ Build the command
        ldr r2, [r11, #U_HSTORED]
        cmp r4, r2
        bge fr_new
        ldr r1, =STR_FRSTORED   @ IFERR 'ChessGames' RCL <g+1>
        bl put_str
        adds r1, r4, #1
        b fr_num
fr_new:
        ldr r1, =STR_FRDUP      @ IFERR DUP <g-stored+1>, or OVER
        cmp r5, #2
        it eq
        ldreq r1, =STR_FROVER
        bl put_str
        ldr r2, [r11, #U_HSTORED]
        sub r1, r4, r2
        adds r1, #1
fr_num:
        bl put_num
        ldr r1, =STR_FREND      @  Get Explode DROP THEN END
        bl put_str
        add r1, r11, #U_BUF
        sub r1, r0, r1
        add r0, r11, #U_BUF
        rpl Evaluate
        rpl Depth               @ Exactly five more: a good record
        sub r4, r0, r6
        cmp r4, #5
        beq fr_ok
fr_drop:                        @ Anything else: drop it
        cmp r4, #0
        ble fr_bad
        ldr r0, =SRC_DROP
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #4
        rpl Evaluate
        subs r4, #1
        b fr_drop
fr_bad:
        movs r0, #0
        pop {r4-r6, pc}
fr_ok:
        movs r0, #1
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  fill_rows: r0 = first row: read the rows of a page into the row cache
@  Each row is 64 bytes at HROWS: date and time +0 (16 characters and a
@  zero), White +20 and Black +36 (up to 15 characters and a zero),
@  result +52 (up to 11). A row that cannot be read shows a question mark.
@    r4 row    r5 last row + 1    r6 slot    r7 total
@ ----------------------------------------------------------------------------
fill_rows:
        push {r4-r7, lr}
        mov r4, r0
        str r4, [r11, #U_HCACHE]
        bl total_games
        mov r7, r0
        add r5, r4, #HROWMAX
        cmp r5, r7
        it gt
        movgt r5, r7
        add r6, r11, #HROWS
frw_loop:
        cmp r4, r5
        bge frw_done
        sub r0, r7, r4          @ g = total - 1 - row
        subs r0, #1
        movs r1, #1
        bl fetch_record
        cmp r0, #0
        beq frw_bad
        mov r0, r6              @ Moves: not needed here
        movs r1, #0
        bl pop_into
        add r0, r6, #52         @ Result
        movs r1, #11
        bl pop_into
        add r0, r6, #36         @ Black
        movs r1, #15
        bl pop_into
        add r0, r6, #20         @ White
        movs r1, #15
        bl pop_into
        mov r0, r6              @ Date and time
        movs r1, #16
        bl pop_into
        b frw_next
frw_bad:
        movs r0, #63            @ ?
        strb r0, [r6]
        movs r0, #0
        strb r0, [r6, #1]
        strb r0, [r6, #20]
        strb r0, [r6, #36]
        strb r0, [r6, #52]
frw_next:
        adds r4, #1
        adds r6, #64
        b frw_loop
frw_done:
        pop {r4-r7, pc}

@ total_games: -> r0 = games stored plus games recorded in this run
total_games:
        ldr r0, [r11, #U_HSTORED]
        ldr r1, [r11, #U_LOGN]
        add r0, r0, r1
        bx lr

@ ----------------------------------------------------------------------------
@  history_screen: the list of past games, newest first -> r0 = 1 if a
@  game was resumed (the title screen then goes straight to it)
@  HROWMAX games per page, two lines each: date, time and result, then
@  White - Black. Up and
@  down move the selection, 4 and 6 go a page back or forward, ENTER
@  replays the selected game, F1 resumes it, EXIT goes back to the title
@  screen.
@  The rows of the page shown are kept in the row cache, read again only
@  when the page changes (each read leaves a little garbage in RPL
@  memory, so the list does not reread rows it already has).
@    r4 total    r5 first row of the page    r6 row    r7 y
@ ----------------------------------------------------------------------------
history_screen:
        push {r4-r7, lr}
        bl count_games
        bl total_games
        mov r4, r0
        cmp r4, #0
        bne hs_some
        bl clear_screen         @ Nothing to show
        movs r0, #20
        movs r1, #100
        ldr r2, =STR_NOGAMES
        movs r3, #5
        bl text_at
        movs r0, #20
        movs r1, #150
        ldr r2, =STR_PRESSKEY
        movs r3, #0
        bl text_at
        bl refresh
        bl wait_key
        movs r0, #0
        pop {r4-r7, pc}
hs_some:
        movs r0, #0
        str r0, [r11, #U_HSEL]
        mvn r0, #0
        str r0, [r11, #U_HCACHE]
hs_draw:
        ldr r0, [r11, #U_HSEL]  @ First row of the page
        movs r1, #HROWMAX
        udiv r5, r0, r1
        mul r5, r5, r1
        ldr r0, [r11, #U_HCACHE]
        cmp r0, r5
        beq hs_paint
        mov r0, r5              @ Not in the cache: read the page
        bl fill_rows
hs_paint:
        bl clear_screen
        add r0, r11, #U_BUF     @ Past games (N)
        ldr r1, =STR_PASTGAMES
        bl put_str
        mov r1, r4
        bl put_num
        movs r1, #41            @ )
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        movs r0, #4
        movs r1, #4
        movs r3, #0
        bl buf_at
        mov r6, r5
        movs r7, #26
hs_row:
        add r0, r5, #HROWMAX
        cmp r6, r0
        bge hs_foot
        cmp r6, r4
        bge hs_foot
        mov r0, r6
        mov r1, r7
        bl draw_hrow
        adds r6, #1
        adds r7, #33
        b hs_row
hs_foot:
        movs r0, #4
        movs r1, #224
        ldr r2, =STR_HISTKEYS
        movs r3, #0
        bl text_at
        bl refresh
hs_key:
        bl wait_key
        ldr r1, [r11, #U_HSEL]
        cmp r0, #K_EXIT
        beq hs_done
        cmp r0, #K_8            @ Up: a newer game
        it ne
        cmpne r0, #K_UP
        bne hs_down
        cmp r1, #0
        it gt
        subgt r1, #1
        b hs_set
hs_down:
        cmp r0, #K_2            @ Down: an older game
        it ne
        cmpne r0, #K_DOWN
        bne hs_pgup
        subs r2, r4, #1
        cmp r1, r2
        it lt
        addlt r1, #1
        b hs_set
hs_pgup:
        cmp r0, #K_4            @ 4: a page of newer games
        bne hs_pgdn
        subs r1, #HROWMAX
        cmp r1, #0
        it lt
        movlt r1, #0
        b hs_set
hs_pgdn:
        cmp r0, #K_6            @ 6: a page of older games
        bne hs_play
        adds r1, #HROWMAX
        subs r2, r4, #1
        cmp r1, r2
        it gt
        movgt r1, r2
        b hs_set
hs_play:
        cmp r0, #K_F1           @ F1: resume it
        bne hs_view
        sub r0, r4, r1          @ g = total - 1 - row
        subs r0, #1
        bl resume_game
        cmp r0, #0
        bne hs_resumed
        mvn r0, #0              @ Not resumed: the screens it showed used
        str r0, [r11, #U_HCACHE] @ the cache memory
        b hs_draw
hs_view:
        cmp r0, #K_5            @ ENTER or 5: replay it
        it ne
        cmpne r0, #K_ENTER
        bne hs_key
        sub r0, r4, r1          @ g = total - 1 - row
        subs r0, #1
        bl replay
        mvn r0, #0              @ The replay used the cache memory
        str r0, [r11, #U_HCACHE]
        b hs_draw
hs_set:
        str r1, [r11, #U_HSEL]
        b hs_draw
hs_done:
        movs r0, #0
        pop {r4-r7, pc}
hs_resumed:
        movs r0, #1
        pop {r4-r7, pc}

@ ----------------------------------------------------------------------------
@  draw_hrow: r0 = row, r1 = y: one game of the list, from the row cache,
@  on two lines: date and time at x = 4 with the result at x = 300, then
@  White - Black at x = 22. The selected game is white on a black bar.
@    r4 cache slot    r5 y    r6 flags
@ ----------------------------------------------------------------------------
draw_hrow:
        push {r4-r6, lr}
        mov r5, r1
        ldr r2, [r11, #U_HCACHE] @ Slot = HROWS + 64 * (row - first)
        sub r2, r0, r2
        add r4, r11, #HROWS
        add r4, r4, r2, lsl #6
        movs r6, #0
        ldr r1, [r11, #U_HSEL]
        cmp r0, r1
        bne dh_text
        movs r6, #2             @ Selected
        movs r0, #0
        subs r1, r5, #1
        movw r2, #400
        movs r3, #33
        movs r12, #1
        bl rect_c
dh_text:
        movs r0, #4             @ Date and time
        mov r1, r5
        mov r2, r4
        mov r3, r6
        bl draw_text
        movw r0, #300           @ Result
        mov r1, r5
        add r2, r4, #52
        mov r3, r6
        bl draw_text
        add r0, r11, #U_BUF     @ White - Black
        add r1, r4, #20
        bl put_cstr
        ldr r1, =STR_VS
        bl put_str
        add r1, r4, #36
        bl put_cstr
        movs r0, #22
        adds r1, r5, #16
        mov r3, r6
        bl buf_at
        pop {r4-r6, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  resume_game: r0 = game number: continue that game -> r0 = 1 if done,
@  0 if not (the record could not be read, or the game was over and the
@  player did not confirm)
@  1. The record is read once to see its result: a finished game (any
@     result but *) is shown with its result and needs ENTER to go on.
@  2. A game in progress is recorded first, as unfinished, so it can be
@     resumed later in the same way (it is added at the end of the list,
@     so game numbers do not change).
@  3. The record is read again and becomes the game: moves into HIST,
@     players, start time. The side and the level come from the names:
@     Chess level N as White means you played Black at level N, as Black
@     you played White, and two names mean two players.
@  4. Its record is taken out: every game is put in one list on the stack
@     (ChessGames + the new records), the list is opened with Explode,
@     the record is taken out of the middle with ROLL DROP and the rest
@     made a list again. That list replaces ChessGames at quit.
@    r4 game number    r5 total games    r6 length of the moves
@ ----------------------------------------------------------------------------
resume_game:
        push {r4-r6, lr}
        mov r4, r0
        mov r0, r4              @ 1. Its result
        movs r1, #1
        bl fetch_record
        cmp r0, #0
        beq rg_no
        add r0, r11, #U_BUF     @ (moves: not now)
        movs r1, #0
        bl pop_into
        add r0, r11, #U_RESULT
        movs r1, #15
        bl pop_into
        add r0, r11, #U_BUF     @ (players and date: not now)
        movs r1, #0
        bl pop_into
        add r0, r11, #U_BUF
        movs r1, #0
        bl pop_into
        add r0, r11, #U_BUF
        movs r1, #0
        bl pop_into
        add r0, r11, #U_RESULT  @ Finished? (anything but *)
        ldrb r1, [r0]
        cmp r1, #42
        bne rg_over
        ldrb r1, [r0, #1]
        cmp r1, #0
        beq rg_go
rg_over:
        bl confirm_over
        cmp r0, #0
        beq rg_no
rg_go:
        ldr r0, [r11, #U_SAVED] @ 2. Record the game in progress
        cmp r0, #0
        beq rg_load
        bl log_game
rg_load:
        mov r0, r4              @ 3. The record becomes the game
        movs r1, #1
        bl fetch_record
        cmp r0, #0
        beq rg_no
        add r0, r11, #HIST      @ Moves, straight into the history
        movw r1, #HISTMAX * 2
        bl pop_into
        ldr r6, [r11, #U_TLEN]
        movw r0, #HISTMAX * 2
        cmp r6, r0
        it gt
        movgt r6, r0
        add r0, r11, #U_RESULT
        movs r1, #15
        bl pop_into
        add r0, r11, #B_NAME
        movs r1, #15
        bl pop_into
        add r0, r11, #W_NAME
        movs r1, #15
        bl pop_into
        add r0, r11, #U_GDATE
        movs r1, #16
        bl pop_into
        add r0, r11, #W_NAME    @ Side and level from the names
        bl machine_level
        cmp r0, #0
        beq rg_wplayer
        str r0, [r11, #U_LEVEL] @ The machine played White
        movs r0, #8
        b rg_side
rg_wplayer:
        add r0, r11, #B_NAME
        bl machine_level
        cmp r0, #0
        beq rg_two
        str r0, [r11, #U_LEVEL] @ The machine played Black
        movs r0, #0
        b rg_side
rg_two:
        movs r0, #16            @ Two players
rg_side:
        str r0, [r11, #U_HUMAN]
        bl start_position
        bl reset_state
        mov r0, r6
        bl load_pairs
        bl game_status
        bl unfinished
        bl total_games          @ 4. Take its record out
        mov r5, r0
        ldr r0, =SRC_ALL0       @ Every game in one list: ChessGames
        movs r1, #SRC_ALL0_END - SRC_ALL0 @ alone,
        ldr r2, [r11, #U_GLIST]
        cmp r2, #0
        beq rg_all
        ldr r0, =SRC_ALL        @ or ChessGames + the new records,
        movs r1, #SRC_ALL_END - SRC_ALL
        ldr r2, [r11, #U_GREPL]
        cmp r2, #0
        beq rg_all
        movs r1, #0             @ or the list there already
rg_all:
        cmp r1, #0
        beq rg_cut
        ldr r2, [r11, #U_BASE]
        add r0, r2
        rpl Evaluate
rg_cut:
        add r0, r11, #U_BUF     @ Explode DROP k ROLL DROP n-1 ToList,
        ldr r1, =STR_CUT1       @ k = total - g: where the record is
        bl put_str              @ once the list is opened
        sub r1, r5, r4
        bl put_num
        ldr r1, =STR_CUT2
        bl put_str
        subs r1, r5, #1
        bl put_num
        ldr r1, =STR_TOLIST
        bl put_str
        add r1, r11, #U_BUF
        sub r1, r0, r1
        add r0, r11, #U_BUF
        rpl Evaluate
        movs r0, #1             @ From now on all the games are in that
        str r0, [r11, #U_GLIST] @ list, which replaces ChessGames
        str r0, [r11, #U_GREPL]
        subs r0, r5, #1
        str r0, [r11, #U_LOGN]
        movs r0, #0
        str r0, [r11, #U_HSTORED]
        movs r0, #1
        pop {r4-r6, pc}
rg_no:
        movs r0, #0
        pop {r4-r6, pc}

@ machine_level: r0 = a player's name -> r0 = N if it is Chess level N,
@ 0 if it is a person
machine_level:
        push {r4, lr}
        ldr r1, =STR_MACHINE    @ Chess level
        ldr r2, [r11, #U_BASE]
        add r1, r2
ml_cmp:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ml_digit            @ All of it matched
        ldrb r3, [r0], #1
        cmp r2, r3
        beq ml_cmp
        movs r0, #0
        pop {r4, pc}
ml_digit:
        ldrb r0, [r0]           @ Then the level digit 1..5
        subs r0, #48
        cmp r0, #1
        blt ml_none
        cmp r0, #5
        ble ml_done
ml_none:
        movs r0, #0
ml_done:
        pop {r4, pc}

@ confirm_over: the game to resume is finished (result in U_RESULT): say
@ so -> r0 = 1 if ENTER (resume anyway), 0 if EXIT
confirm_over:
        push {r4, lr}
        bl clear_screen
        movs r0, #20
        movs r1, #40
        ldr r2, =STR_OVER
        movs r3, #5
        bl text_at
        add r0, r11, #U_BUF     @ Result: 1-0
        ldr r1, =STR_RESULTC
        bl put_str
        add r1, r11, #U_RESULT
        bl put_cstr
        movs r0, #20
        movs r1, #90
        movs r3, #0
        bl buf_at
        movs r0, #20
        movs r1, #120
        ldr r2, =STR_OVERHELP1
        movs r3, #0
        bl text_at
        movs r0, #20
        movs r1, #160
        ldr r2, =STR_OVERHELP2
        movs r3, #0
        bl text_at
        movs r0, #20
        movs r1, #177
        ldr r2, =STR_OVERHELP3
        movs r3, #0
        bl text_at
        bl refresh
co_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq co_no
        cmp r0, #K_ENTER
        bne co_key
        movs r0, #1
        pop {r4, pc}
co_no:
        movs r0, #0
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  replay: r0 = game number: replay that game
@  The game in progress (if any) is kept as a ChessGame text on the RPL
@  stack meanwhile, and read back at the end, since the replay uses the
@  same board, history and names. The record's moves are read into HIST
@  and checked one by one from the start position (as when a saved game
@  is loaded); U_RPLEN is how many were legal. The board then goes back
@  to the start and U_NHIST counts the plies shown: stepping forward is
@  play_move with the next move of the history (which writes the same
@  move again), stepping back is undo_one, as in a game.
@  Keys: 6 next move, 4 back, 8 or up to the start, 2 or down to the
@  end, 5 or ENTER plays the moves one after the other until a key is
@  pressed, F3 turns the board, EXIT goes back to the list.
@    r4 game number, then key    r5 1 if a game in progress was kept
@ ----------------------------------------------------------------------------
replay:
        push {r4-r6, lr}
        mov r4, r0
        ldr r5, [r11, #U_SAVED]
        cmp r5, #0
        beq rp_fetch
        bl build_save           @ Keep the game in progress
rp_fetch:
        mov r0, r4              @ The list of new records is on top, or
        movs r1, #1             @ under the kept game
        cmp r5, #0
        it ne
        movne r1, #2
        bl fetch_record
        cmp r0, #0
        beq rp_restore
        add r0, r11, #HIST      @ Moves, straight into the history
        movw r1, #HISTMAX * 2
        bl pop_into
        ldr r6, [r11, #U_TLEN]  @ r6 = their length
        movw r0, #HISTMAX * 2
        cmp r6, r0
        it gt
        movgt r6, r0
        add r0, r11, #U_RESULT
        movs r1, #15
        bl pop_into
        add r0, r11, #B_NAME
        movs r1, #15
        bl pop_into
        add r0, r11, #W_NAME
        movs r1, #15
        bl pop_into
        add r0, r11, #U_GDATE
        movs r1, #16
        bl pop_into
        movs r0, #16            @ Show it as a two-player game, White
        str r0, [r11, #U_HUMAN] @ at the bottom
        bl start_position
        bl reset_state
        mov r0, r6              @ Check and keep the moves
        bl load_pairs
        ldr r0, [r11, #U_NHIST]
        str r0, [r11, #U_RPLEN]
        movs r0, #1
        str r0, [r11, #U_REPLAY]
        mvn r0, #0              @ No cursor
        str r0, [r11, #U_CUR]
        bl rp_start
rp_draw:
        bl draw_all
rp_key:
        bl wait_key
        mov r4, r0
        cmp r4, #K_EXIT
        beq rp_leave
        cmp r4, #K_6            @ Next
        bne rp_back
        bl rp_next
        b rp_draw
rp_back:
        cmp r4, #K_4            @ Back
        bne rp_home
        bl undo_one
        b rp_draw
rp_home:
        cmp r4, #K_8            @ Start
        it ne
        cmpne r4, #K_UP
        bne rp_end
        bl rp_start
        b rp_draw
rp_end:
        cmp r4, #K_2            @ End
        it ne
        cmpne r4, #K_DOWN
        bne rp_flip
        ldr r0, [r11, #U_RPLEN]
        bl goto_ply
        ldr r0, [r11, #U_RPLEN]
        str r0, [r11, #U_NHIST]
        movs r1, #0             @ Last move: the final one
        cmp r0, #0
        beq rp_last
        add r1, r11, #HIST
        subs r0, #1
        ldrh r1, [r1, r0, lsl #1]
rp_last:
        str r1, [r11, #U_LAST]
        b rp_draw
rp_flip:
        cmp r4, #K_F3           @ Turn the board around
        bne rp_auto
        ldr r0, [r11, #U_FLIP]
        eor r0, r0, #1
        str r0, [r11, #U_FLIP]
        b rp_draw
rp_auto:
        cmp r4, #K_5            @ Play the moves until a key is pressed
        it ne
        cmpne r4, #K_ENTER
        bne rp_key
rp_aloop:
        ldr r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_RPLEN]
        cmp r0, r1
        bge rp_draw             @ The end
        bl rp_next
        bl draw_all
        ldr r0, [r11, #U_NHIST] @ That was the last move: stop now
        ldr r1, [r11, #U_RPLEN]
        cmp r0, r1
        bge rp_key
        movw r0, #900           @ Time to look at it
        bl wait_or_key
        cmp r0, #0
        beq rp_aloop
        b rp_draw               @ A key: stop
rp_leave:
        movs r0, #0
        str r0, [r11, #U_REPLAY]
rp_restore:
        cmp r5, #0              @ Back to the game in progress,
        beq rp_fresh
        bl parse_saved          @ which is on top of the stack
        pop {r4-r6, pc}
rp_fresh:
        bl new_game             @ or a fresh board
        pop {r4-r6, pc}

@ rp_start: replay: back to the start position
rp_start:
        push {r4, lr}
        movs r0, #0
        bl goto_ply
        movs r0, #0
        str r0, [r11, #U_NHIST]
        str r0, [r11, #U_LAST]
        pop {r4, pc}

@ rp_next: replay: play the next move, if any
rp_next:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_RPLEN]
        cmp r0, r1
        bge rpn_done
        add r1, r11, #HIST
        ldrh r0, [r1, r0, lsl #1]
        bl play_move
rpn_done:
        pop {r4, pc}

@ wait_or_key: r0 = milliseconds: wait that long, or until a key is
@ pressed -> r0 = 1 if a key was pressed (it is taken out of the buffer)
@    r4 time left
wait_or_key:
        push {r4, lr}
        mov r4, r0
wok_loop:
        ldr r3, =KEY_EMPTY
        blx r3
        cmp r0, #0
        beq wok_key
        cmp r4, #0
        ble wok_none
        movs r0, #20
        ldr r3, =SYS_DELAY
        blx r3
        subs r4, #20
        b wok_loop
wok_key:
        ldr r3, =KEY_POP
        blx r3
        movs r0, #1
        pop {r4, pc}
wok_none:
        movs r0, #0
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  draw_rpanel: the side panel during a replay (draw_panel comes here)
@    y = 2    Replay, double size
@    y = 36   date and time of the game
@    y = 53   W: name         y = 70   B: name
@    y = 87   Result: 1-0     y = 104  Ply n of N
@    y = 123  the last three full moves up to the position shown
@    y = 189  the keys, three lines
@ ----------------------------------------------------------------------------
draw_rpanel:
        push {r4, lr}
        movs r0, #PX0           @ Clear the panel area
        movs r1, #0
        movs r2, #400 - PX0
        movs r3, #240
        movs r12, #0
        bl rect_c
        movs r0, #PX
        movs r1, #2
        ldr r2, =STR_REPLAY
        movs r3, #5
        bl text_at
        movs r0, #PX            @ Date
        movs r1, #36
        add r2, r11, #U_GDATE
        movs r3, #0
        bl draw_text
        add r0, r11, #U_BUF     @ White: name
        ldr r1, =STR_WHITEC
        bl put_str
        add r1, r11, #W_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #53
        movs r3, #0
        bl buf_at
        add r0, r11, #U_BUF     @ Black: name
        ldr r1, =STR_BLACKC
        bl put_str
        add r1, r11, #B_NAME
        bl put_cstr
        movs r0, #PX
        movs r1, #70
        movs r3, #0
        bl buf_at
        add r0, r11, #U_BUF     @ Result: 1-0
        ldr r1, =STR_RESULTC
        bl put_str
        add r1, r11, #U_RESULT
        bl put_cstr
        movs r0, #PX
        movs r1, #87
        movs r3, #0
        bl buf_at
        add r0, r11, #U_BUF     @ Ply n of N
        ldr r1, =STR_PLY
        bl put_str
        ldr r1, [r11, #U_NHIST]
        bl put_num
        ldr r1, =STR_OF
        bl put_str
        ldr r1, [r11, #U_RPLEN]
        bl put_num
        movs r0, #PX
        movs r1, #104
        movs r3, #0
        bl buf_at
        movs r0, #123           @ The moves
        movs r1, #3
        bl draw_moves
        movs r0, #PX            @ Keys
        movs r1, #189
        ldr r2, =STR_RKEYS1
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #206
        ldr r2, =STR_RKEYS2
        movs r3, #0
        bl text_at
        movs r0, #PX
        movs r1, #223
        ldr r2, =STR_RKEYS3
        movs r3, #0
        bl text_at
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  Texts for the game list and the replay
@ ----------------------------------------------------------------------------
SRC_COUNT:      .ascii "IFERR 'ChessGames' RCL Size THEN DROP 0 END"
SRC_COUNT_END:
SRC_DROP:       .ascii "DROP"
STR_FRSTORED:   .asciz "IFERR 'ChessGames' RCL "
STR_FRDUP:      .asciz "IFERR DUP "
STR_FROVER:     .asciz "IFERR OVER "
STR_FREND:      .asciz " Get Explode DROP THEN END"
STR_NOGAMES:    .asciz "No games yet"
STR_PRESSKEY:   .asciz "Press a key"
STR_PASTGAMES:  .asciz "Past games ("
STR_HISTKEYS:   .asciz "ENTER replay  F1 resume  EXIT back"
STR_VS:         .asciz " - "
SRC_ALL0:       .ascii "IFERR 'ChessGames' RCL THEN DROP 0 ToList END"
SRC_ALL0_END:
SRC_ALL:        .ascii "IFERR 'ChessGames' RCL SWAP + THEN DROP END"
SRC_ALL_END:
STR_CUT1:       .asciz "Explode DROP "
STR_CUT2:       .asciz " ROLL DROP "
STR_OVER:       .asciz "Game over"
STR_OVERHELP1:  .asciz "Undo moves (F2) to play on from earlier."
STR_OVERHELP2:  .asciz "ENTER  resume it anyway"
STR_OVERHELP3:  .asciz "EXIT   back to the list"
STR_REPLAY:     .asciz "Replay"
STR_RESULTC:    .asciz "Result: "
STR_PLY:        .asciz "Ply "
STR_OF:         .asciz " of "
STR_RKEYS1:     .asciz "4 6 back, next"
STR_RKEYS2:     .asciz "8 2 start, end"
STR_RKEYS3:     .asciz "5 play EXIT list"
        .align 2

@ ============================================================================
@  The variables: ChessGame (an unfinished game) and ChessGames (records)
@ ============================================================================
@  ChessGame is a text: CHESS3, your side (w, b, or 2 for two players),
@  the level, the board flip (0 or 1), the date and time the game started
@  (YYYY-MM-DD HH:MM, 16 characters), the White player's name and a |,
@  the Black player's name and a |, then every move as two characters:
@  '0' plus the square number (a8 is 0, h1 is 63) for where it starts and
@  ends. Older saves are read too: CHESS2 (no date and names, the moves
@  right after the flip) and the first format (the start position, then
@  four characters like e2e4 per move).
@  ChessGames gets one record per game, see history.s.
@  Reading a variable only creates temporaries, so it is done at the start.
@  Storing one moves this code, so quit does it last, as a jump to Evaluate.
@  Texts are built in SAVEBUF in parts of up to CWMAX bytes, pushed on the
@  RPL stack and joined with +, which also only creates temporaries.
@
@  Example: a game where White played e2-e4 and Black e7-e5, level 2,
@  board not turned, Gery as White against the machine, is saved as
@      CHESS3w202026-12-04 13:56Gery|Chess level 2|dT<L
@  because e2 is square 52, written as character '0' + 52 = d, e4 is 36
@  (T), e7 is 12 (<) and e5 is 28 (L).
@  Each square is one character from '0' (a8) to 'o' (h1), so a whole
@  600-ply game takes about 1.2 KB.
@
@  Talking to DB48x: the rpl pseudo-instruction calls a service of the
@  native API table (r9). The ones used here:
@    Depth            -> r0 = number of objects on the RPL stack
@    Evaluate         r0 = RPL source text, r1 = its length: run it,
@                     -> r0 = 0 if it worked
@    PushText         r0 = bytes, r1 = length: push a text object
@    PopText          r0 = buffer, r1 = address of its size (updated with
@                     the length read): pop a text object into the buffer
@    PushInteger      r0 = value: push an integer
@    PopInteger       r0 = address of a word: pop an integer into it
@  All of them may create objects in RPL memory, which is fine (see the
@  notes in head.s): only STO and PURGE are kept for the very end.
@ ============================================================================

@ ----------------------------------------------------------------------------
@  load_game: read ChessGame, if there is one, and replay its moves
@  Evaluates IFERR 'ChessGame' RCL THEN DROP END: if the variable exists
@  its text ends up on the stack, if not the stack is left as it was
@  (that is how we tell, by comparing the depth). parse_saved does the
@  rest. Sets U_SAVED if a game is in progress.
@    r4 depth before
@ ----------------------------------------------------------------------------
load_game:                      @ Load ChessGame if there is one
        push {r4, lr}
        movs r0, #0
        str r0, [r11, #U_SAVED]
        rpl Depth
        mov r4, r0              @ r4 = stack depth before
        ldr r0, =SRC_LOAD
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #SRC_LOAD_END - SRC_LOAD
        rpl Evaluate
        cmp r0, #0
        bne lg_done             @ Some error: no game
        rpl Depth               @ Nothing new on the stack: no game
        cmp r0, r4
        ble lg_done
        bl parse_saved
lg_done:
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  parse_saved: pop a ChessGame text from the RPL stack and load it:
@  side, level, flip, date, names and every move, each checked with
@  find_legal (a damaged text just stops at the first bad move). Also used
@  to get the game in progress back after a replay.
@  The text is read into LOADBUF, which ends where the work area's names
@  start. The moves must end up as halfwords in HIST, which starts 64
@  bytes into LOADBUF: in the CHESS2 and CHESS3 formats the moves are
@  first moved up so that they start exactly at HIST, then converted in
@  place (each pair of characters becomes a halfword at the same place,
@  load_pairs). In the first format a move takes 4 characters, so the
@  text is always ahead of the halfwords written and is read where it is.
@    r5 text length    r6 text    r7 read position    r8 from square
@ ----------------------------------------------------------------------------
parse_saved:
        push {r4-r8, lr}
        add r0, r11, #LOADBUF
        movw r1, #LOADCAP
        bl pop_into
        cmp r0, #0
        bne psv_done             @ Not a text
        ldr r5, [r11, #U_TLEN]  @ r5 = length
        movw r0, #LOADCAP
        cmp r5, r0
        bgt psv_done             @ Too long for us
        add r6, r11, #LOADBUF   @ r6 = text
        ldr r1, =STR_SAVEHDR    @ CHESS?
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
psv_hdr:
        ldrb r0, [r6, r2]       @ Compare the first 5 characters
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne psv_v1               @ Different: maybe the first format
        adds r2, #1
        cmp r2, #5
        blt psv_hdr
        cmp r5, #9              @ CHESSn + side, level, flip
        blt psv_done
        ldrb r0, [r6, #6]       @ Side, and a fresh start position
        bl side_of_char
        ldrb r0, [r6, #7]       @ Level and flip
        ldrb r1, [r6, #8]
        bl level_flip
        ldrb r0, [r6, #5]
        cmp r0, #51             @ CHESS3: date and names follow
        beq psv_v3
        bl set_game_names       @ CHESS2: the names chosen now, and
        bl set_game_date        @ dated now
        movs r7, #9             @ Moves after the flip
        b psv_moves
psv_v3:
        cmp r5, #25             @ Date and time: 16 characters
        blt psv_done
        add r0, r11, #U_GDATE
        movs r1, #0
psv_date:
        adds r2, r1, #9
        ldrb r2, [r6, r2]
        strb r2, [r0, r1]
        adds r1, #1
        cmp r1, #16
        blt psv_date
        movs r2, #0
        strb r2, [r0, r1]
        add r0, r6, #25         @ White's name, up to the |
        add r1, r11, #W_NAME
        add r2, r6, r5
        bl copy_field
        add r1, r11, #B_NAME    @ Black's name
        add r2, r6, r5
        bl copy_field
        sub r7, r0, r6          @ The moves start after them
psv_moves:
        subs r4, r5, r7         @ r4 = length of the moves
        add r0, r11, #HIST      @ Move them up to HIST
        add r1, r6, r7
        mov r2, r4
        bl move_up
        mov r0, r4              @ And replay them
        bl load_pairs
        b psv_end

@ The first format: the 70-character position text, side, level, flip,
@ 4 digits of plies dropped, then moves like e2e4. Only saves that start
@ at the start position with nothing dropped can be replayed (the new
@ history has no other starting point).
psv_v1:                          @ Older save: it must start from the
        cmp r5, #77             @ start position, with no moves dropped
        blt psv_done
        ldr r1, =STR_STARTPOS
        ldr r0, [r11, #U_BASE]
        add r1, r0
        movs r2, #0
psv_v1pos:
        ldrb r0, [r6, r2]       @ The position must be the start one
        ldrb r3, [r1, r2]
        cmp r0, r3
        bne psv_done
        adds r2, #1
        cmp r2, #70
        blt psv_v1pos
psv_v1off:
        ldrb r0, [r6, r2]       @ Characters 73..76 must be 0000
        cmp r2, #73
        blt psv_v1next
        cmp r0, #48             @ 0000 plies dropped
        bne psv_done
psv_v1next:
        adds r2, #1
        cmp r2, #77
        blt psv_v1off
        ldrb r0, [r6, #70]      @ Side
        bl side_of_char
        ldrb r0, [r6, #71]      @ Level and flip
        ldrb r1, [r6, #72]
        bl level_flip
        bl set_game_names       @ Names chosen now, dated now
        bl set_game_date
        movs r7, #77            @ Moves: four characters each
psv_move1:
        adds r0, r7, #4
        cmp r0, r5
        bgt psv_end
        add r0, r6, r7          @ From, like e2
        bl parse_sq
        mov r8, r0
        cmp r8, #0
        blt psv_end
        add r0, r6, r7          @ To, like e4
        adds r0, #2
        bl parse_sq
        cmp r0, #0
        blt psv_end
        orr r0, r8, r0, lsl #7
        bl load_move
        cmp r0, #0
        beq psv_end
        adds r7, #4
        b psv_move1
psv_end:
        bl game_status          @ Status of the position reached,
        bl unfinished           @ and is the game still going?
psv_done:
        pop {r4-r8, pc}

@ copy_field: r0 = text, r1 = destination, r2 = end of the text: copy up
@ to the next | (at most 15 characters are kept, then a zero)
@ -> r0 = just after the | (or the end of the text)
copy_field:
        push {r4, lr}
        movs r4, #0             @ Characters kept
cf_loop:
        cmp r0, r2
        bhs cf_end
        ldrb r3, [r0], #1
        cmp r3, #124            @ |
        beq cf_end
        cmp r4, #15
        bge cf_loop
        strb r3, [r1, r4]
        adds r4, #1
        b cf_loop
cf_end:
        movs r3, #0
        strb r3, [r1, r4]
        pop {r4, pc}

@ move_up: r0 = destination, r1 = source, r2 = count, destination at or
@ above the source: copy the bytes, the last one first, so that the
@ overlap is safe
move_up:
        cmp r2, #0
        it le
        bxle lr
mu_loop:
        subs r2, #1
        ldrb r3, [r1, r2]
        strb r3, [r0, r2]
        bne mu_loop
        bx lr

@ ----------------------------------------------------------------------------
@  load_pairs: r0 = length: the moves at HIST, two characters each ('0' +
@  square of the start, then of the end), replayed from the position on
@  the board. Each legal move is made and kept as a halfword at HIST + 2n,
@  which is where its two characters were, so the text is converted in
@  place. Stops at the first character pair that is not a legal move.
@    r4 read position    r5 length    r6 from square
@ ----------------------------------------------------------------------------
load_pairs:
        push {r4-r6, lr}
        mov r5, r0
        movs r4, #0
lpr_loop:
        adds r0, r4, #2         @ A whole move left?
        cmp r0, r5
        bgt lpr_done
        add r1, r11, #HIST      @ From: character - '0' = square 0..63
        ldrb r0, [r1, r4]
        subs r0, #48
        cmp r0, #63
        bhi lpr_done            @ (unsigned: also below '0')
        bl to88
        mov r6, r0
        add r1, r11, #HIST      @ To
        adds r2, r4, #1
        ldrb r0, [r1, r2]
        subs r0, #48
        cmp r0, #63
        bhi lpr_done
        bl to88
        orr r0, r6, r0, lsl #7  @ Move = from | to << 7
        bl load_move            @ Play it if legal (writes HIST + r4)
        cmp r0, #0
        beq lpr_done
        adds r4, #2
        b lpr_loop
lpr_done:
        pop {r4-r6, pc}
        .ltorg

@ side_of_char: r0 = w, b or 2 (two players): set the side, then a fresh
@ game from the start position for the moves to be replayed on
side_of_char:                   @ r0 = w, b or 2: set the side and start
        push {r4, lr}           @ a game from the start position
        movs r1, #0             @ w (or anything else): White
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

@ level_flip: r0 = level digit, r1 = flip digit (characters): set them,
@ ignoring a level outside 1..5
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

@ load_move: r0 = move: if it is legal here and the history has room,
@ play it and add it to the history -> r0 = 1, else r0 = 0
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

@ parse_sq: r0 = address of two characters like e2 -> r0 = 0x88 square,
@ or -1 if they are not a square
parse_sq:                       @ r0 = text like e2 -> r0 = 0x88 square,
        ldrb r1, [r0]           @ -1 if it is not a square
        subs r1, #97            @ File a..h -> 0..7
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

@ ----------------------------------------------------------------------------
@  find_legal: r0 = move -> r0 = the move if it is legal in the current
@  position, 0 if not. Looks for it among the generated moves, then
@  checks that it does not leave the king in check.
@    r4 scan pointer    r5 end of the list    r6 result    r7 undo
@    r8 the move looked for
@ ----------------------------------------------------------------------------
find_legal:                     @ r0 = move -> r0 = move if legal, else 0
        push {r4-r8, lr}
        mov r8, r0
        ldr r4, [r11, #MSP]
        mov r0, r4
        movs r1, #0
        bl gen
        mov r5, r0
        movs r6, #0             @ Not found yet
fl_loop:
        cmp r4, r5
        bhs fl_done
        ldrh r0, [r4]
        adds r4, #2
        cmp r0, r8
        bne fl_loop
        bl make                 @ Found: try it
        mov r7, r0
        bl illegal_check
        mov r6, r0
        mov r0, r8
        mov r1, r7
        bl unmake
        cmp r6, #0
        ite eq
        moveq r6, r8            @ King safe: legal
        movne r6, #0
fl_done:
        mov r0, r6
        pop {r4-r8, pc}

@ unfinished: U_SAVED = 1 if a game is in progress (at least one move
@ played and not over), 0 otherwise
unfinished:                     @ U_SAVED = 1 if a game is in progress
        movs r2, #0
        ldr r0, [r11, #U_STATUS]
        cmp r0, #2
        bge uf_set              @ Over (mate, stalemate, too long)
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
@  A text can be longer than any buffer we have (a long game log), so
@  it is built in pieces: characters go into SAVEBUF, and every CWMAX
@  bytes the piece is pushed with PushText. From the second piece on,
@  the new piece is joined to the previous one with + (Evaluate), so at
@  any time there is just one partial text on the stack. cw_end pushes
@  the last piece and leaves the whole text on the stack.
@  U_CWPOS = bytes in SAVEBUF, U_CWN = pieces pushed so far.
@  Only used when no search is running (SAVEBUF shares MOVES).

@ cw_begin: start a new text
cw_begin:
        movs r0, #0
        str r0, [r11, #U_CWPOS]
        str r0, [r11, #U_CWN]
        bx lr

@ cw_char: r0 = character to add (pushes the piece when full)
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

@ cw_text: r0 = address of a zero-terminated text to add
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

@ cw_label: like cw_text, for a text in the program (label offset)
cw_label:                       @ r0 = label of a text ending with 0
        ldr r1, [r11, #U_BASE]
        add r0, r1
        b cw_text

@ cw_flush: push the piece in SAVEBUF (if any) and join it on
cw_flush:                       @ Push what is in SAVEBUF, and join it to
        push {r4, lr}           @ the part pushed before
        ldr r1, [r11, #U_CWPOS] @ r1 = length
        cmp r1, #0
        beq cwf_done            @ Nothing to push
        add r0, r11, #SAVEBUF
        rpl PushText
        ldr r0, [r11, #U_CWN]
        cmp r0, #0
        beq cwf_first           @ First piece: nothing to join to
        bl eval_plus
cwf_first:
        ldr r0, [r11, #U_CWN]
        adds r0, #1
        str r0, [r11, #U_CWN]
        movs r0, #0             @ SAVEBUF is empty again
        str r0, [r11, #U_CWPOS]
cwf_done:
        pop {r4, pc}

@ cw_end: finish the text: it is then on the RPL stack (an empty text
@ if nothing was written) -> r0 = 0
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

@ eval_plus: evaluate + : joins the two texts on top of the RPL stack
eval_plus:                      @ Join the two texts on the stack
        push {r4, lr}
        ldr r0, =SRC_PLUS
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #1             @ One character
        rpl Evaluate
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  ChessGame text and game records
@ ----------------------------------------------------------------------------

@ build_save: push the ChessGame text for the current game -> r0 = 0
@ (format at the top of this file). main_quit then stores it.
@    r4 plies    r5 ply    r6 move
build_save:                     @ Push the ChessGame text -> r0 = 0
        push {r4-r6, lr}
        bl cw_begin
        ldr r0, =STR_SAVEHDR    @ CHESS3
        bl cw_label
        ldr r1, [r11, #U_HUMAN] @ Side: w, b or 2
        movs r0, #119           @ w
        cmp r1, #8
        it eq
        moveq r0, #98           @ b
        cmp r1, #16
        it eq
        moveq r0, #50           @ 2
        bl cw_char
        ldr r0, [r11, #U_LEVEL] @ Level digit
        adds r0, #48
        bl cw_char
        ldr r0, [r11, #U_FLIP]  @ Flip digit
        adds r0, #48
        bl cw_char
        add r0, r11, #U_GDATE   @ Date and time
        bl cw_text
        add r0, r11, #W_NAME    @ Names, each followed by |
        bl cw_text
        movs r0, #124
        bl cw_char
        add r0, r11, #B_NAME
        bl cw_text
        movs r0, #124
        bl cw_char
        bl cw_moves             @ The moves
        bl cw_end
        pop {r4-r6, pc}

@ cw_moves: add every move of the history, two characters each
cw_moves:
        push {r4-r6, lr}
        ldr r4, [r11, #U_NHIST]
        movs r5, #0
cwm_loop:
        cmp r5, r4
        bge cwm_done
        add r0, r11, #HIST
        ldrh r6, [r0, r5, lsl #1]
        and r0, r6, #0x7F       @ From: '0' + square 0..63
        bl from88
        adds r0, #48
        bl cw_char
        lsr r0, r6, #7          @ To
        bl from88
        adds r0, #48
        bl cw_char
        adds r5, #1
        b cwm_loop
cwm_done:
        pop {r4-r6, pc}

@ ----------------------------------------------------------------------------
@  log_game: record the current game (nothing for a game without moves)
@  Pushes the five texts of the record (date and time, White, Black,
@  result, moves), makes them a list with 5 ToList, and adds it to the
@  list of records waiting on the stack: the first game of the run makes
@  that list (1 ToList), the next ones are added to it (1 ToList +).
@  main_quit adds the waiting list to ChessGames.
@    r4 depth before
@ ----------------------------------------------------------------------------
log_game:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0              @ No moves: nothing to record
        beq lgm_done
        rpl Depth
        mov r4, r0
        add r0, r11, #U_GDATE   @ Date and time
        bl push_cstr
        add r0, r11, #W_NAME    @ Players
        bl push_cstr
        add r0, r11, #B_NAME
        bl push_cstr
        ldr r1, [r11, #U_STATUS] @ Result
        ldr r0, =STR_UNFIN      @ Left unfinished: *
        cmp r1, #2
        blt lgm_res
        ldr r0, =STR_DRAWN      @ 3 stalemate, 4 too long: a draw
        bne lgm_res
        ldrb r2, [r11, #SIDE]   @ Mate: the side to move lost
        ldr r0, =STR_WWON
        cmp r2, #0
        it eq
        ldreq r0, =STR_BWON
lgm_res:
        ldr r1, [r11, #U_BASE]
        add r0, r1
        bl push_cstr
        bl cw_begin             @ Moves
        bl cw_moves
        bl cw_end
        rpl Depth               @ All five there?
        sub r0, r0, r4
        cmp r0, #5
        bne lgm_done            @ (no memory: give up on this record)
        ldr r0, =SRC_LOG1       @ The first record of this run,
        movs r1, #SRC_LOG1_END - SRC_LOG1
        ldr r2, [r11, #U_GLIST]
        cmp r2, #0
        beq lgm_eval
        ldr r0, =SRC_LOGN       @ or one more
        movs r1, #SRC_LOGN_END - SRC_LOGN
lgm_eval:
        ldr r2, [r11, #U_BASE]
        add r0, r2
        rpl Evaluate
        ldr r0, [r11, #U_LOGN]
        adds r0, #1
        str r0, [r11, #U_LOGN]
        movs r0, #1             @ The list is on the stack now
        str r0, [r11, #U_GLIST]
lgm_done:
        pop {r4, pc}
        .ltorg

@ RPL commands run by Evaluate. Each has an _END label so that the
@ length is END - start (they are not zero-terminated).
@ SRC_LOAD: recall ChessGame, or nothing if it does not exist
SRC_LOAD:       .ascii "IFERR 'ChessGame' RCL THEN DROP END"
SRC_LOAD_END:
@ SRC_LOG1, SRC_LOGN: make a record of the five texts on the stack, and
@ start the list of new records with it, or add it to that list
SRC_LOG1:       .ascii "5 ToList 1 ToList"
SRC_LOG1_END:
SRC_LOGN:       .ascii "5 ToList 1 ToList +"
SRC_LOGN_END:
@ SRC_QUIT: the last thing the program does (see main_quit). The stack
@ holds L (new records or 0), P (players or 0) and G (game text or 0).
@ G: store it in ChessGame, or 0: purge ChessGame (if there is one).
@ P: store it in ChessPlayers, or 0: nothing.
@ L: add it to ChessGames (oldest first), or create it, or 0: nothing.
@ If ChessGames exists, RCL SWAP + makes old + new. If not, the error
@ puts the name back on the stack, DROP removes it and the new records
@ are stored alone.
SRC_QUIT:       .ascii "IF DUP 0 == THEN DROP IFERR 'ChessGame' PURGE THEN DROP END "
                .ascii "ELSE 'ChessGame' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE 'ChessPlayers' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE "
                .asciz "IFERR 'ChessGames' RCL SWAP + THEN DROP END 'ChessGames' STO END"
@ SRC_QUITR: the same, but after a resume L holds every game and simply
@ becomes ChessGames
SRC_QUITR:      .ascii "IF DUP 0 == THEN DROP IFERR 'ChessGame' PURGE THEN DROP END "
                .ascii "ELSE 'ChessGame' STO END "
                .ascii "IF DUP 0 == THEN DROP ELSE 'ChessPlayers' STO END "
                .asciz "IF DUP 0 == THEN DROP ELSE 'ChessGames' STO END"
SRC_PLUS:       .ascii "+"
@ Header of the ChessGame text
STR_SAVEHDR:    .asciz "CHESS3"
@ Title screen lines when a game is waiting
STR_CONTINUE:   .asciz "ENTER  continue"
STR_NEWGAME:    .asciz "F1  new game"
@ Results in the records
STR_WWON:       .asciz "1-0"
STR_BWON:       .asciz "0-1"
STR_DRAWN:      .asciz "1/2-1/2"
STR_UNFIN:      .asciz "*"
        .align 2

@ ============================================================================
@  Pictures and font. This file is made by tools/gendata.py: edit that
@  script (and tools/sprites.py for the pieces), not this file.
@ ============================================================================
@  All bitmaps use the same convention: a row of pixels is a number, bit 0
@  is the leftmost pixel, a set bit is a pixel to draw. The drawing code
@  (draw_mask, draw_char in ui.s) chooses the colour.
        .align 2
@ Font: X11 misc-fixed 9x15 bold (public domain). 15 halfwords per character,
@ from space to tilde, bit 0 is the leftmost pixel
@ Character c starts at FONT + 30 * (c - 32). Each halfword is one row,
@ top row first, using its low 9 bits (FW = 9, FMASK = 0x1FF). The rows
@ are packed two to a word, lowest first, which is how the processor
@ reads them back with ldrh.
FONT:
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00180000, 0x00180018, 0x00180018, 0x00180018, 0x00000018, 0x00000018, 0x00000000, 0x00000000
        .word 0x006C006C, 0x0000006C, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x006C006C, 0x006C00FE, 0x00FE006C, 0x006C006C, 0x00000000, 0x00000000, 0x00000000, 0x007C0010
        .word 0x001600D6, 0x007C001E, 0x00D000F0, 0x007C00D6, 0x00000010, 0x00000000, 0x00C20000, 0x00670067
        .word 0x00180032, 0x004C0018, 0x00E600E6, 0x00000043, 0x00000000, 0x00000000, 0x0036001C, 0x001E0036
        .word 0x009E000C, 0x006300F3, 0x00DE0073, 0x00000000, 0x00000000, 0x00180000, 0x00180018, 0x00000018
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00600000, 0x00180030, 0x000C0018, 0x000C000C
        .word 0x0018000C, 0x00300018, 0x00000060, 0x00000000, 0x0018000C, 0x00300030, 0x00600060, 0x00600060
        .word 0x00300030, 0x000C0018, 0x00000000, 0x00000000, 0x00000000, 0x006C0000, 0x00FE0038, 0x006C0038
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00180000, 0x00180018, 0x001800FF, 0x00180018
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00380038
        .word 0x00300030, 0x00000018, 0x00000000, 0x00000000, 0x00000000, 0x000000FF, 0x00000000, 0x00000000
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x003C0018, 0x00000018
        .word 0x00000000, 0x00C00000, 0x00600060, 0x00180030, 0x000C0018, 0x00060006, 0x00000003, 0x00000000
        .word 0x00000000, 0x003C0018, 0x00C30066, 0x00C300C3, 0x006600C3, 0x0018003C, 0x00000000, 0x00000000
        .word 0x00180000, 0x001E001C, 0x00180018, 0x00180018, 0x00180018, 0x0000007E, 0x00000000, 0x00000000
        .word 0x0066003C, 0x00C000C3, 0x00300060, 0x000C0018, 0x00FF0006, 0x00000000, 0x00000000, 0x003E0000
        .word 0x00C00063, 0x00380060, 0x00C00060, 0x006300C0, 0x0000003E, 0x00000000, 0x00000000, 0x00700060
        .word 0x006C0078, 0x00630066, 0x006000FF, 0x00600060, 0x00000000, 0x00000000, 0x007F0000, 0x00030003
        .word 0x0067003B, 0x00C000C0, 0x006600C3, 0x0000003C, 0x00000000, 0x00000000, 0x0066003C, 0x00030043
        .word 0x0067003B, 0x00C300C3, 0x003C0066, 0x00000000, 0x00000000, 0x00FF0000, 0x00C000C0, 0x00300060
        .word 0x00180030, 0x00180018, 0x00000018, 0x00000000, 0x00000000, 0x0066003C, 0x006600C3, 0x0066003C
        .word 0x00C300C3, 0x003C0066, 0x00000000, 0x00000000, 0x003C0000, 0x00C30066, 0x00E600C3, 0x00C000DC
        .word 0x006600C2, 0x0000003C, 0x00000000, 0x00000000, 0x00000000, 0x00180000, 0x0018003C, 0x00000000
        .word 0x003C0018, 0x00000018, 0x00000000, 0x00000000, 0x00000000, 0x003C0018, 0x00000018, 0x00380000
        .word 0x00300038, 0x00180030, 0x00000000, 0x00300060, 0x000C0018, 0x00060006, 0x0018000C, 0x00600030
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00FF0000, 0x00000000, 0x000000FF, 0x00000000
        .word 0x00000000, 0x00000000, 0x000C0006, 0x00300018, 0x00600060, 0x00180030, 0x0006000C, 0x00000000
        .word 0x00000000, 0x007C0000, 0x00C600C6, 0x006000C0, 0x00180030, 0x00180000, 0x00000018, 0x00000000
        .word 0x00000000, 0x0066003C, 0x00F300C3, 0x00DB00DB, 0x00030073, 0x007C00C6, 0x00000000, 0x00000000
        .word 0x00180000, 0x0066003C, 0x00C300C3, 0x00FF00C3, 0x00C300C3, 0x000000C3, 0x00000000, 0x00000000
        .word 0x0063003F, 0x006300C3, 0x0063003F, 0x00C300C3, 0x003F0063, 0x00000000, 0x00000000, 0x007C0000
        .word 0x008300C6, 0x00030003, 0x00030003, 0x00C60083, 0x0000007C, 0x00000000, 0x00000000, 0x0063003F
        .word 0x00C300C3, 0x00C300C3, 0x00C300C3, 0x003F0063, 0x00000000, 0x00000000, 0x00FE0000, 0x00060006
        .word 0x007E0006, 0x00060006, 0x00060006, 0x000000FE, 0x00000000, 0x00000000, 0x000300FF, 0x00030003
        .word 0x0003003F, 0x00030003, 0x00030003, 0x00000000, 0x00000000, 0x007C0000, 0x000300C6, 0x00030003
        .word 0x00C300E3, 0x00C600C3, 0x0000007C, 0x00000000, 0x00000000, 0x00C300C3, 0x00C300C3, 0x00C300FF
        .word 0x00C300C3, 0x00C300C3, 0x00000000, 0x00000000, 0x007E0000, 0x00180018, 0x00180018, 0x00180018
        .word 0x00180018, 0x0000007E, 0x00000000, 0x00000000, 0x00600078, 0x00600060, 0x00600060, 0x00620060
        .word 0x001C0036, 0x00000000, 0x00000000, 0x00C30000, 0x00330063, 0x000F001B, 0x001B000F, 0x00630033
        .word 0x000000C3, 0x00000000, 0x00000000, 0x00060006, 0x00060006, 0x00060006, 0x00060006, 0x00FE0006
        .word 0x00000000, 0x00000000, 0x00C30000, 0x00FF00E7, 0x00DB00DB, 0x00C300DB, 0x00C300C3, 0x000000C3
        .word 0x00000000, 0x00000000, 0x00C700C3, 0x00CF00CF, 0x00DB00DB, 0x00E300F3, 0x00C300E3, 0x00000000
        .word 0x00000000, 0x003C0000, 0x00C30066, 0x00C300C3, 0x00C300C3, 0x006600C3, 0x0000003C, 0x00000000
        .word 0x00000000, 0x00C3007F, 0x00C300C3, 0x0003007F, 0x00030003, 0x00030003, 0x00000000, 0x00000000
        .word 0x003C0000, 0x00C30066, 0x00C300C3, 0x00DB00C3, 0x006600F3, 0x000000BC, 0x00000000, 0x00000000
        .word 0x00C3007F, 0x00C300C3, 0x001F007F, 0x00630033, 0x00C300C3, 0x00000000, 0x00000000, 0x007E0000
        .word 0x000300C3, 0x007E0003, 0x00C000C0, 0x00C300C0, 0x0000007E, 0x00000000, 0x00000000, 0x001800FF
        .word 0x00180018, 0x00180018, 0x00180018, 0x00180018, 0x00000000, 0x00000000, 0x00C30000, 0x00C300C3
        .word 0x00C300C3, 0x00C300C3, 0x006600C3, 0x0000003C, 0x00000000, 0x00000000, 0x00C300C3, 0x006600C3
        .word 0x00660066, 0x003C003C, 0x00180018, 0x00000000, 0x00000000, 0x00C30000, 0x00C300C3, 0x00DB00C3
        .word 0x00DB00DB, 0x00E700FF, 0x000000C3, 0x00000000, 0x00000000, 0x00C300C3, 0x003C0066, 0x00180018
        .word 0x0066003C, 0x00C300C3, 0x00000000, 0x00000000, 0x00C30000, 0x006600C3, 0x0018003C, 0x00180018
        .word 0x00180018, 0x00000018, 0x00000000, 0x00000000, 0x00C000FE, 0x006000C0, 0x00180030, 0x0006000C
        .word 0x00FE0006, 0x00000000, 0x00000000, 0x000C007C, 0x000C000C, 0x000C000C, 0x000C000C, 0x000C000C
        .word 0x007C000C, 0x00000000, 0x00000000, 0x00060003, 0x000C0006, 0x00180018, 0x00600030, 0x00C00060
        .word 0x00000000, 0x00000000, 0x0060007C, 0x00600060, 0x00600060, 0x00600060, 0x00600060, 0x007C0060
        .word 0x00000000, 0x00000000, 0x003C0018, 0x00420066, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00FF0000, 0x00000000
        .word 0x000C0000, 0x00300018, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000, 0x00000000, 0x00C6007C, 0x00FE00C0, 0x00E300C3, 0x000000DE, 0x00000000, 0x00000000
        .word 0x00030003, 0x003B0003, 0x00C30067, 0x00C300C3, 0x003B0067, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000, 0x00C6007C, 0x00030003, 0x00C60003, 0x0000007C, 0x00000000, 0x00000000, 0x00C000C0
        .word 0x00DC00C0, 0x00C300E6, 0x00C300C3, 0x00DC00E6, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x0066003C, 0x00FF00C3, 0x00C60003, 0x0000007C, 0x00000000, 0x00000000, 0x00CC0078, 0x000C00CC
        .word 0x003F000C, 0x000C000C, 0x000C000C, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00E300BE
        .word 0x00630063, 0x0003003E, 0x00C3007E, 0x007E00C3, 0x00000000, 0x00030003, 0x003B0003, 0x00C30067
        .word 0x00C300C3, 0x00C300C3, 0x00000000, 0x00000000, 0x00180000, 0x00000018, 0x0018001C, 0x00180018
        .word 0x00180018, 0x0000007E, 0x00000000, 0x00000000, 0x00C000C0, 0x00F00000, 0x00C000C0, 0x00C000C0
        .word 0x00C600C0, 0x00C600C6, 0x0000007C, 0x00060000, 0x00060006, 0x00360066, 0x001E001E, 0x00660036
        .word 0x000000C6, 0x00000000, 0x00000000, 0x0018001C, 0x00180018, 0x00180018, 0x00180018, 0x007E0018
        .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00DB006D, 0x00DB00DB, 0x00DB00DB, 0x000000DB
        .word 0x00000000, 0x00000000, 0x00000000, 0x003B0000, 0x00C30067, 0x00C300C3, 0x00C300C3, 0x00000000
        .word 0x00000000, 0x00000000, 0x00000000, 0x0066003C, 0x00C300C3, 0x006600C3, 0x0000003C, 0x00000000
        .word 0x00000000, 0x00000000, 0x003B0000, 0x00C30067, 0x00C300C3, 0x003B0067, 0x00030003, 0x00000003
        .word 0x00000000, 0x00000000, 0x00E600DC, 0x00C300C3, 0x00E600C3, 0x00C000DC, 0x00C000C0, 0x00000000
        .word 0x00000000, 0x007B0000, 0x000600CE, 0x00060006, 0x00060006, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000, 0x00C3007E, 0x007E0003, 0x00C300C0, 0x0000007E, 0x00000000, 0x00000000, 0x000C0000
        .word 0x003F000C, 0x000C000C, 0x000C000C, 0x007800CC, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00C300C3, 0x00C300C3, 0x00E600C3, 0x000000DC, 0x00000000, 0x00000000, 0x00000000, 0x00C30000
        .word 0x006600C3, 0x003C0066, 0x0018003C, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00C300C3
        .word 0x00DB00DB, 0x00FF00DB, 0x00000066, 0x00000000, 0x00000000, 0x00000000, 0x00C30000, 0x003C0066
        .word 0x003C0018, 0x00C30066, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00C300C3, 0x00C300C3
        .word 0x00E600C3, 0x00C000DC, 0x003E0063, 0x00000000, 0x00000000, 0x007E0000, 0x00300060, 0x000C0018
        .word 0x007E0006, 0x00000000, 0x00000000, 0x00180070, 0x00180018, 0x000C0018, 0x0018000C, 0x00180018
        .word 0x00700018, 0x00000000, 0x00000000, 0x00180018, 0x00180018, 0x00180018, 0x00180018, 0x00180018
        .word 0x00000000, 0x00000000, 0x0030001C, 0x00300030, 0x00600030, 0x00300060, 0x00300030, 0x001C0030
        .word 0x00000000, 0x00000000, 0x00DB00CE, 0x00000073, 0x00000000, 0x00000000, 0x00000000, 0x00000000
        .word 0x00000000
        .align 2
@ Pieces P N B R Q K: 24 rows of 24 pixels, bit 0 leftmost
@ One word per row, 24 rows per piece, so piece type t (1 pawn .. 6 king)
@ starts at SPRITES + 96 * (t - 1). These are the solid shapes: draw_piece
@ paints them white for White and black for Black.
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
@ draw_piece first paints this halo in the opposite colour, one pixel up
@ and left of the piece, then the piece on top: so a white piece gets a
@ black border and stays visible on the light squares, and a black piece
@ a white border on the grey squares. 26 words per piece: HALOS +
@ 104 * (t - 1).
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
@ The word Chess on the title screen, drawn by draw_mask_wide: each row
@ is TITLE_WPR words side by side, 32 pixels per word, left to right.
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

