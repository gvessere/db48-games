@ ============================================================================
@  Go for DB48x / DB50x
@  The game of Go on a 9 x 9 board, against the calculator or between two
@  players, in native ARM code.
@ ============================================================================
@  Rules: area scoring (stones and surrounded points), komi 6.5 for White, no
@  suicide, no position may come back (superko). Two passes end the game;
@  the dead stones are then found by playing the position out many times.
@
@  Source files, joined in this order by tools/build.py:
@    head.s          this file: the work area, the scratch memory
@    common/sys.s    start, memory, keys, power (shared)
@    game.s          the game: moves, history, undo, the machine's turn
@    engine.s        the board, legal moves, random games
@    search.s        the tree search
@    ui.s            title, board, panel, animations, keys, engine log
@    players.s       player names (as in Chess)
@    records.s       past games, replay, resuming, the Go9Data variable
@    common/gfx.s    back buffer, text (shared)
@    data.s          generated: tables, texts, font
@ ============================================================================
        .equ KOMI_LESS, 6       @ Black wins with more than this (komi 6.5)
        .equ HISTMAX, 300       @ Longest game, in moves
        .equ RESIGN, 121        @ "Moves" beside the points: 0 pass
        .equ PATHMAX, 40        @ Deepest way down the tree
        .equ PLAYMAX, 8         @ Known players
        .equ NAMEMAX, 12        @ Longest name that can be typed
        .equ RECCAP, 4096       @ Bytes for the games of this run
        .equ ELN, 12            @ Engine log: lines, characters a line
        .equ ELSZ, 44

        .equ U_TURN, APPVARS    @ Search: colour to move
        .equ U_GAMES, U_TURN + 4 @ games played,
        .equ U_NNODES, U_TURN + 8 @ nodes used,
        .equ U_MAXND, U_TURN + 12 @ and at most
        .equ U_ATROOT, U_TURN + 16
        .equ U_ROOT, U_TURN + 20 @ States: the game's position,
        .equ U_SIM, U_TURN + 24 @ the one played on,
        .equ U_TEST, U_TURN + 28 @ one to try a move
        .equ U_TREE, U_TURN + 32
        .equ U_OWN, U_TURN + 36 @ Who has each point at the end (halfwords)
        .equ U_AMAF, U_TURN + 40
        .equ U_HHASH, U_TURN + 44 @ The game's positions (superko)
        .equ U_RECS, U_TURN + 48 @ Records of this run,
        .equ U_RECLEN, U_TURN + 52 @ their bytes,
        .equ U_LOGN, U_TURN + 56 @ and number
        .equ U_KEEPBUF, U_TURN + 60 @ The game put aside during a replay
        .equ U_NHIST, U_TURN + 64 @ Moves played,
        .equ U_HTOP, U_TURN + 68 @ and that can be redone up to
        .equ U_STATUS, U_TURN + 72 @ 0 going on, 1 two passes, 2 resigned,
                                @ 3 too long
        .equ U_HUMAN, U_TURN + 76 @ Your colour, 0 for two players
        .equ U_NEWSIDE, U_TURN + 80 @ The same for the next game
        .equ U_LEVEL, U_TURN + 84 @ 1 to 10
        .equ U_HLEVEL, U_TURN + 88 @ Level of the suggestions
        .equ U_SAVED, U_TURN + 92 @ 1: a game is unfinished
        .equ U_SCORE, U_TURN + 96 @ At the end: Black - White (without komi)
        .equ U_CUR, U_TURN + 100 @ Cursor: p, 0 for none
        .equ U_HINTN, U_TURN + 104 @ Suggestions shown
        .equ U_HINTM, U_TURN + 108 @ 3 moves
        .equ U_HINTP, U_TURN + 120 @ 3 percentages
        .equ U_SHOWOWN, U_TURN + 132 @ 1: who has what is shown (OWN)
        .equ U_THINK, U_TURN + 136 @ 1 the machine thinks, 2 for a hint
        .equ U_EXITARM, U_TURN + 140 @ EXIT (1) or . (2) pressed once
        .equ U_REPLAY, U_TURN + 144
        .equ U_RPLEN, U_TURN + 148
        .equ U_MSCROLL, U_TURN + 152
        .equ U_ELVIEW, U_TURN + 156 @ 1: the log is shown
        .equ U_ELW, U_TURN + 160 @ Lines written to it
        .equ U_ELOG, U_TURN + 164 @ Its lines
        .equ U_HSTORED, U_TURN + 168 @ Records in Go9Data: number,
        .equ U_DPTR, U_TURN + 172 @ place, bytes,
        .equ U_DSLEN, U_TURN + 176
        .equ U_NREM, U_TURN + 180 @ how many of them were taken out,
        .equ REMOVED, U_TURN + 184 @ and which (512 bits)
        .equ U_HSEL, U_TURN + 248 @ Row chosen in the list of games
        .equ U_NPLAY, U_TURN + 252 @ Known players
        .equ U_SEL1, U_TURN + 256 @ Chosen (you, or Black; White): -1 Guest
        .equ U_SEL2, U_TURN + 260
        .equ U_CAPS, U_TURN + 264
        .equ U_ANX, U_TURN + 268 @ A stone on its way: x, y,
        .equ U_ANY, U_TURN + 272
        .equ U_ANC, U_TURN + 276 @ colour (0: none)
        .equ U_FADER, U_TURN + 280 @ Captured stones shrinking: radius,
        .equ U_FADEC, U_TURN + 284 @ colour (0: none)
        .equ U_T0, U_TURN + 288 @ Start of a search,
        .equ U_TSHOW, U_TURN + 292 @ last time its status was shown
        .equ U_RAWSCR, U_TURN + 296 @ The scratch object's first byte
        .equ U_RTC, U_TURN + 300 @ (12 bytes)
        .equ U_RTCD, U_RTC + 8
        .equ U_PATTAB, U_TURN + 312 @ 65536 bits: the shapes to play
        .equ U_GDATE, U_TURN + 316 @ When the game started: 16 characters + 0
        .equ B_NAME, U_TURN + 336 @ The game's players: 15 characters + 0
        .equ W_NAME, U_TURN + 352
        .equ U_RESULT, U_TURN + 368 @ Its result, 11 + 0
        .equ U_NAMEBUF, U_TURN + 380
        .equ PLAYERS, U_TURN + 396 @ 16 bytes each
        .equ FADED, PLAYERS + 16 * PLAYMAX @ Points just captured (121 bits)
        .equ PATH, FADED + 16   @ The way down the tree
        .equ HIST, PATH + 4 * PATHMAX @ The moves: a byte each
        .equ WORK, HIST + HISTMAX + 4

@ The scratch memory, after the back buffer
        .equ FIXED, 3 * 2048 + 244 + 124 + 4 * HISTMAX + 8 + RECCAP + 400 + ELN * ELSZ + 8192
        .equ SCRMIN, 12480 + FIXED + 20000
        .equ SCRMAX, 12480 + FIXED + 72000

@ The screen
        .equ BX, 27             @ Top left point of the board
        .equ BY, 14
        .equ CELL, 24
        .equ STONE, 11          @ Radius
        .equ PX, 242            @ Panel's left
        .equ ANIM_MS, 260
        .equ FADE_MS, 200
        .equ K_RS, 36
        .equ K_SHIFT, 28
        .equ RTC_READ, 204
