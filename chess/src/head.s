@ ============================================================================
@  Chess for DB48x / DB50x - by Gery Vessere & Claude Code
@  The whole game in native ARM code: engine, screen, keys, animation.
@ ============================================================================
@
@  HOW TO LOAD IT
@  --------------
@  tools/build.py assembles this source on a PC and writes the release
@  files to dist/: Chess.48s, the program for Merge state or the library
@  folder, and Chess_src.txt, this source without its comments, which ASM
@  assembles on the calculator. See README.md.
@
@  Needs the special build of DB48x with the built-in assembler:
@  https://github.com/gvessere/db48x/tree/built-in-assembler
@
@  HOW TO PLAY
@  -----------
@  Title screen: 1 White, 2 Black, 3 two players, + and - set the level,
@  ENTER starts (or continues an unfinished game), F1 new game, EXIT quits.
@  In game: 8 2 4 6 move the cursor, 5 or ENTER picks a piece and then
@  its target, the arrows scroll the list of moves. F1 or + shows three
@  suggestions (7 and 9 make them weaker or stronger), F2 or backspace
@  takes back moves (back to the start), F3 plays them again, F4 turns
@  the board, F5 shows the engine log, EXIT twice goes back to the
@  title. EXIT while I think makes me move now.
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
@  The source is nine files joined in this order by tools/build.py:
@    head.s    this file: constants, the memory map, start and quit
@    engine.s  the chess engine: board, move generation, search
@    evaldata.s evaluation and move tables, levels (generated)
@    ui.s      keys, power, drawing, the board, the panel, the game loop
@    players.s the player names: the list, choosing, typing a new name
@    history.s the list of past games, their replay and resuming them
@    save.s    the ChessGame and ChessGames variables
@    data.s    font, piece pictures and title lettering (generated)
@    end.s     a label at the end of the program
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
@  the SwissMicros system library: DMCP keeps a table of entry points at
@  its base address in flash, and each function is at a fixed offset from
@  it (the same offsets as in Tetris). The base address, and that of
@  DMCP's system data (SDB), depend on the calculator, so start reads
@  the CPUID register and keeps both in the work area (U_DMCP, U_SDB).
@  The same program runs on any of them.
@
@  All the program's variables live in one block on the processor stack
@  (WORK bytes), and register r11 points to its start for the whole run.
@  So [r11, #U_LEVEL] is the level, [r11, #HIST] the move history, etc.
@  The first 128 bytes are the chess board itself (0x88 layout, see
@  engine.s), which is why squares can be read with ldrb rX, [r11, sq].
@  The search also uses a bigger scratch area in RPL memory, borrowed as
@  a text object for the length of a game (with_scratch in engine.s).
@
@  Register use, everywhere in the program:
@    r11  the work area (never changed after start)
@    r9   the DB48x API table (kept as DB48x gave it, used by rpl)
@    r0-r3, r12, lr  scratch, as in any C function
@    r4-r8, r10  saved by each routine that uses them (push/pop)
@ ============================================================================

        .syntax unified         @ Modern ARM syntax: one form for 16-bit and
        .thumb                  @ 32-bit instructions, Thumb-2 code (Cortex-M4)

@ ----------------------------------------------------------------------------
@  DMCP entry points: offsets in the system library's function table.
@  The base (U_DMCP, set by start) is odd, which tells blx to stay in
@  Thumb mode. Each function is called with
@      ldr r3, [r11, #U_DMCP]   addw r3, r3, #NAME   blx r3
@ ----------------------------------------------------------------------------
        .equ DMCP_DM42N, 0x08000301 @ DMCP on the DM42n and DM32
        .equ DMCP_DM42, 0x08000201 @ DMCP on the original DM42
        .equ LCD_WRITE_LINE, 32  @ Send one prepared line to the LCD
        .equ LINE_ADDR, 40       @ Address of a line of the screen buffer
        .equ FORCED_REFRESH, 52  @ Send the whole screen buffer
        .equ KEY_EMPTY, 380      @ 1 if no key is waiting
        .equ KEY_POP, 392        @ Take the next key code (0 if none)
        .equ SYS_DELAY, 516      @ Wait some milliseconds
        .equ CURRENT_MS, 524     @ Milliseconds since power-up
        .equ LCD_POWER_ON, 24    @ Display power on
        .equ LCD_POWER_OFF, 28   @ Display power off
        .equ RTC_WAKEUP_DELAY, 228 @ Settle the clock after waking up
        .equ SYS_TIMER_DISABLE, 500 @ Stop one of the system timers
        .equ SYS_CRITICAL_START, 528 @ No interrupts until _END
        .equ SYS_CRITICAL_END, 532
        .equ SYS_SLEEP, 536      @ Low-power sleep until an event
        .equ LCD_REFRESH_WAIT, 648 @ Wait until the LCD is updated
        .equ RTC_READ, 204       @ Read the clock: r0 = time, r1 = date

@ DMCP's system data block starts with calc_state, a word of flags that
@ DMCP and the program use to agree on power states (see power_wait).
        .equ SDB_DM42N, 0x20000000 @ DMCP system data: calc_state is first
        .equ SDB_DM42, 0x10002000 @ (on the DM42n / DM32, original DM42)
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
        .equ K_F4, 41
        .equ K_F5, 42
        .equ K_7, 19
        .equ K_9, 21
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
        .equ U_NOISE, 148       @ Evaluation noise of the level (centipawns)
        .equ U_GPLY, 152        @ Plies of the game before the search root
        .equ ABORT, 156         @ 1 when the search must stop now
        .equ U_SDELTA, 160      @ Move list entry + this = its ordering score
        .equ U_TTB, 164         @ Hash table: first entry
        .equ TEXT, 168          @ 70-byte position text for parse
        .equ U_MBASE, 240       @ Where the move lists of a search start
        .equ U_MLIM, 244        @ gen stops before this address
        .equ U_PREV, 248        @ Move that led to the position search is
                                @ called on (0 at the root, after a null
                                @ move): for the countermove
@ Game and screen
        .equ U_BASE, 256        @ Address of the code (labels are offsets)
        .equ U_LCD, 260         @ Screen line 0
        .equ U_CUR, 264         @ Cursor, as a square on the screen 0..63
        .equ U_SEL, 268         @ Picked square (board 0..63), -1 if none
        .equ U_HUMAN, 272       @ Your colour, 0 or 8, 16 for two players
        .equ U_LEVEL, 276       @ 1..10
        .equ U_FLIP, 280        @ 1 if the board is turned around
        .equ U_NHIST, 284       @ Moves in the history
        .equ U_LAST, 288        @ Last move, 0 if none
        .equ U_STATUS, 292      @ 0 ok, 1 check, 2 mate, 3 stalemate, 4 too long,
                                @ 5 repetition, 6 fifty moves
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
        .equ MLIMIT, 1096       @ gen makes no list starting after this
                                @ (a list takes up to 440 bytes)
        .equ HIST, 1536         @ Every move of the game, 2 bytes each
        .equ HISTMAX, 600       @ Longest game kept (plies)
        .equ U_ELW, 2736        @ Lines written to the engine log so far
        .equ U_ELV, 2740        @ Log view: lines scrolled back
        .equ U_ELVIEW, 2744     @ 1 while the log is shown instead of the board
        .equ U_HLEVEL, 2748     @ Strength of the suggestions, 1..10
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
@ The position state that make keeps up to date along with the board.
@ The search saves these nine words (STATEW bytes) and puts them back
@ after unmake_board
        .equ HASH1, 3032        @ Hash key of the position (two words, see zx)
        .equ HASH2, 3036
        .equ PSQS, 3040         @ Material and squares, mg * 65536 + eg
        .equ COUNTS, 3044       @ Phase of each side, bishops (see cnt)
        .equ HMC, 3048          @ Plies since the last capture or pawn move
        .equ OCCW, 3052         @ Squares of the white pieces: bit n is
        .equ OCCB, 3060         @ square n (0..63, a8 first), 2 words each
        .equ STATEW, 36
        .equ U_SCR, 3068        @ Scratch area of the search (see SC_)
        .equ U_TTMASK, 3072     @ Hash table entries - 1
        .equ U_TLIM, 3076       @ Search time limit (ms)
        .equ U_TSOFT, 3080      @ No new iteration after this time (ms)
        .equ U_MAXD, 3084       @ Deepest iteration
        .equ ELOG, 3088         @ Engine log: the last ELN lines, ELSZ bytes
        .equ ELN, 24            @ each (31 characters and a zero), line
        .equ ELSZ, 32           @ n at ELOG + (n mod ELN) * ELSZ
        .equ U_MSCROLL, 3856    @ Move list: full moves scrolled back
        .equ U_HTOP, 3860       @ Moves in the history that can be redone
                                @ up to (from U_NHIST)
        .equ U_DEPTH, 3864      @ Depth of the search pass under way
        .equ U_TTLOG, 3868      @ Hash table size last written to the log
        .equ U_ESTAT, 3872      @ What the engine does, on the status line
                                @ when U_MSG is 5: 24 bytes
        .equ U_EBEST, 3896      @ Best move and score so far, 16 bytes
        .equ U_KEEP, 3912       @ 1 while the scratch text stays on the RPL
                                @ stack between searches (with_scratch)
        .equ U_TGEN, 3916       @ Search number, 0..3, in hash table entries
        .equ U_TTNOISE, 3920    @ Evaluation noise of the hash table entries
        .equ U_DMCP, 3924       @ DMCP for this calculator (see here)
        .equ U_SDB, 3928        @ DMCP's system data for this calculator
        .equ WORK, 3936         @ Size of the whole work area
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
        .equ MAXPLY, 48         @ Deepest ply of the search
        .equ F_CHECK, 0x100     @ search flags with the ply: in check,
        .equ F_NONULL, 0x200    @ no null move (the last move was one)
@ Scratch area of the search, at U_SCR (see with_scratch in engine.s)
        .equ SC_HIST, 0         @ History scores, piece (16) x square (64)
        .equ SC_CMOVE, 896      @ Rows 7 and 8 of SC_HIST (no such pieces):
                                @ countermoves, the quiet move that last
                                @ refuted a move of White (row 7) or Black
                                @ (row 8) to each square
        .equ SC_CMEND, 1152
        .equ SC_KILL, 2048      @ Two killer moves per ply
        .equ SC_REP, 2304       @ Hash keys of the positions, 256 (repetitions)
        .equ SC_BOARD, 3328     @ Copy of the position (prep)
        .equ SC_SCORES, 3584    @ Ordering scores of the moves
        .equ SC_MOVES, 5632     @ Move lists (2048 bytes)
        .equ FIXED, 7680        @ Hash table, 8 bytes an entry, from here
        .equ STACKSCR, 5664     @ Scratch taken on the stack if memory is low
        .equ RESERVE, 6144      @ RPL memory always left free

@ Screen layout. The screen is 400 x 240 pixels, 1 bit per pixel.
        .equ FW, 9              @ Font: 9x15 bold
        .equ FH, 15
        .equ VERSION_LEN, $VERSION_LEN$ @ Characters in STR_VERSION (the
                                @ build puts the version there)
        .equ FMASK, 0x1FF       @ The FW bits of a font row
        .equ BX, 8              @ Board left
        .equ BY, 8              @ Board top
        .equ SQ, 28             @ Square size
        .equ PX0, 238           @ Panel left edge (cleared area)
        .equ PX, 244            @ Panel text column
        .equ MLINES, 4          @ Lines of moves in the panel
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
        ldr r0, =0xE000ED00     @ Which calculator? CPUID tells: the
        ldr r0, [r0]            @ original DM42's STM32L476 is a
        ubfx r0, r0, #4, #12    @ Cortex-M4 (part number 0xC24), the
        movw r1, #0xC24         @ DM42n's STM32U5 (and the DM32's) a
        cmp r0, r1              @ Cortex-M33
        ldr r0, =DMCP_DM42N     @ The system library (DMCP) and its
        ldr r1, =SDB_DM42N      @ data (SDB) on the DM42n / DM32,
        bne model_set
        ldr r0, =DMCP_DM42      @ or on the original DM42
        ldr r1, =SDB_DM42
model_set:
        str r0, [r11, #U_DMCP]  @ Calls add the entry offset to this
        str r1, [r11, #U_SDB]
        movs r0, #0             @ Where is line 0 of the screen buffer?
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LINE_ADDR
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
        add r0, r11, #MLIMIT
        str r0, [r11, #U_MLIM]
        movs r0, #0             @ Fifty-move count of the position
        str r0, [r11, #HMC]
        str r0, [r11, #U_ELW]   @ Empty engine log, not shown
        str r0, [r11, #U_ELV]
        str r0, [r11, #U_ELVIEW]
        str r0, [r11, #U_MSCROLL]
        str r0, [r11, #U_HTOP]
        str r0, [r11, #U_TTLOG]
        str r0, [r11, #U_KEEP]  @ No scratch text yet
        str r0, [r11, #U_TGEN]
        movs r0, #4             @ Suggestions at level 4 to begin with
        str r0, [r11, #U_HLEVEL]
        ldr r1, [r11, #U_SDB]   @ No clock wakeups while we run: the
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
        bl release_scratch      @ (the scratch text is dropped already)
        bl clear_screen         @ Leave a blank screen, DB48x redraws it
        bl refresh
        ldr r1, [r11, #U_SDB]   @ Clock wakeups back as they were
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
