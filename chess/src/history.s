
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
        ldrb r1, [r0]           @ Then the level: 1..9, or 10
        subs r1, #48
        ldrb r2, [r0, #1]
        cmp r1, #1
        bne ml_one
        cmp r2, #48
        bne ml_one
        movs r0, #10
        pop {r4, pc}
ml_one:
        mov r0, r1
        cmp r0, #1
        blt ml_none
        cmp r0, #9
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
@  pressed, F4 turns the board, EXIT goes back to the list.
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
        cmp r4, #K_F4           @ Turn the board around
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
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        beq wok_key
        cmp r4, #0
        ble wok_none
        movs r0, #20
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #SYS_DELAY
        blx r3
        subs r4, #20
        b wok_loop
wok_key:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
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
