@ ============================================================================
@  Past games, replay, resuming; Go9Data
@ ============================================================================
@  Everything kept between runs is one data object in the variable Go9Data:
@    "GOD1"      what it is
@    game        side (your colour, 0 two players) and level, a byte each;
@                then a record of the unfinished game, or two bytes 0
@    players     how many (a byte), then each name: its length (a byte) and
@                characters, the last one chosen first
@    records     every game played, oldest first, up to the end
@  A record: 2-byte length of what follows; the date and time, Black, White
@  and the result (each a 1-byte length and characters); the moves (2-byte
@  length, a byte each: the point, 11 row + column, 0 pass, 121 resigns).
@
@  The stored records are read where they are, in the variable (nothing
@  moves while we run). Those of this run are in the scratch memory
@  (U_RECS). Resuming a game takes its record out: a stored one is only
@  marked in REMOVED. Quitting puts it all together in the tree's memory,
@  copies it to the front of the scratch object, cuts that object to size
@  and stores it as Go9Data: so storing needs no more memory.

@ rd16: r0 = address -> r0 = the 2-byte number there. wr16: writes r1
rd16:
        ldrb r1, [r0]
        ldrb r0, [r0, #1]
        orr r0, r1, r0, lsl #8
        bx lr
wr16:
        strb r1, [r0]
        lsr r1, r1, #8
        strb r1, [r0, #1]
        bx lr

@ copy_bytes: r0 = destination, r1 = source, r2 = count -> r0 = its end
copy_bytes:
        cmp r2, #0
        it le
        bxle lr
cb_loop:
        ldrb r3, [r1], #1
        strb r3, [r0], #1
        subs r2, #1
        bne cb_loop
        bx lr

@ put_field: r0 = where to write, r1 = a text: its length and characters
@ -> r0 = end
put_field:
        push {r4, r5, lr}
        mov r4, r0
        mov r5, r1
        mov r0, r1
        bl cstrlen
        strb r0, [r4], #1
        mov r2, r0
        mov r0, r4
        mov r1, r5
        bl copy_bytes
        pop {r4, r5, pc}

@ get_field: r0 = a field, r1 = destination, r2 = room: up to r2
@ characters and a zero -> r0 = the next field
get_field:
        ldrb r3, [r0], #1
        add r12, r0, r3
        cmp r3, r2
        it gt
        movgt r3, r2
        movs r2, #0
        strb r2, [r1, r3]
gf_loop:
        cmp r3, #0
        beq gf_done
        ldrb r2, [r0], #1
        strb r2, [r1], #1
        subs r3, #1
        b gf_loop
gf_done:
        mov r0, r12
        bx lr

@ put_record: r0 = where to write: the game as a record (at most 370 bytes)
@ -> r0 = end
put_record:
        push {r4, r5, lr}
        mov r4, r0
        bl set_result
        adds r0, r4, #2
        addw r1, r11, #U_GDATE
        bl put_field
        addw r1, r11, #B_NAME
        bl put_field
        addw r1, r11, #W_NAME
        bl put_field
        addw r1, r11, #U_RESULT
        bl put_field
        mov r5, r0
        ldr r1, [r11, #U_NHIST]
        bl wr16
        adds r0, r5, #2
        addw r1, r11, #HIST
        ldr r2, [r11, #U_NHIST]
        bl copy_bytes
        mov r5, r0
        subs r1, r5, r4
        subs r1, #2
        mov r0, r4
        bl wr16
        mov r0, r5
        pop {r4, r5, pc}

@ read_record: r0 = a record: date, players, result, and its moves replayed
@ on the board (up to the first one that is not allowed)
@    r4 moves left    r5 where
read_record:
        push {r4-r6, lr}
        adds r0, #2
        addw r1, r11, #U_GDATE
        movs r2, #16
        bl get_field
        addw r1, r11, #B_NAME
        movs r2, #15
        bl get_field
        addw r1, r11, #W_NAME
        movs r2, #15
        bl get_field
        addw r1, r11, #U_RESULT
        movs r2, #11
        bl get_field
        mov r5, r0
        bl rd16
        mov r4, r0
        adds r5, #2
        bl empty_board
        movs r0, #0
        str r0, [r11, #U_HTOP]
rr_move:
        cmp r4, #0
        beq rr_done
        subs r4, #1
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        bne rr_done
        ldrb r6, [r5], #1
        cmp r6, #0
        it ne
        cmpne r6, #RESIGN
        beq rr_do
        cmp r6, #RESIGN
        bhs rr_done
        mov r0, r6
        bl may_play
        cmp r0, #0
        beq rr_done
rr_do:
        mov r0, r6
        bl do_move
        b rr_move
rr_done:
        ldr r0, [r11, #U_NHIST]
        str r0, [r11, #U_HTOP]
        bl game_over_score
        pop {r4-r6, pc}

@ set_result: U_RESULT = B+3.5, W+R, or * while the game is going on
set_result:
        push {r4, lr}
        addw r4, r11, #U_RESULT
        ldr r0, [r11, #U_STATUS]
        cmp r0, #0
        beq sr_none
        cmp r0, #2
        beq sr_resign
        ldr r1, [r11, #U_SCORE] @ Points x 10: 10 (B - W) - 65
        movs r2, #10
        mul r1, r1, r2
        subs r1, #65
        movs r0, #'B'
        cmp r1, #0
        itt lt
        movlt r0, #'W'
        neglt r1, r1
        strb r0, [r4], #1
        movs r0, #'+'
        strb r0, [r4], #1
        mov r0, r4
        movs r2, #1
        bl put_fix
        pop {r4, pc}
sr_resign:                      @ (the one to move now won)
        bl side_to_move
        cmp r0, #1
        ite eq
        moveq r0, #'B'
        movne r0, #'W'
        strb r0, [r4], #1
        movs r0, #'+'
        strb r0, [r4], #1
        movs r0, #'R'
        b sr_last
sr_none:
        movs r0, #'*'
sr_last:
        strb r0, [r4], #1
        movs r0, #0
        strb r0, [r4]
        pop {r4, pc}
        .ltorg

@ log_game: the game into this run's records (not without moves). If they
@ are full, the oldest of them make room.
log_game:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0
        beq lo_done
lo_room:
        ldr r1, [r11, #U_RECLEN]
        movw r0, #RECCAP - 372
        cmp r1, r0
        ble lo_put
        ldr r0, [r11, #U_RECS]
        bl cut_record
        b lo_room
lo_put:
        ldr r0, [r11, #U_RECS]
        add r0, r0, r1
        bl put_record
        ldr r1, [r11, #U_RECS]
        subs r0, r0, r1
        str r0, [r11, #U_RECLEN]
        ldr r0, [r11, #U_LOGN]
        adds r0, #1
        str r0, [r11, #U_LOGN]
        movs r0, #0
        str r0, [r11, #U_SAVED]
lo_done:
        pop {r4, pc}

@ cut_record: r0 = a record of this run: taken out
cut_record:
        push {r4, r5, lr}
        mov r4, r0
        bl rd16
        adds r5, r0, #2
        ldr r0, [r11, #U_RECS]
        ldr r1, [r11, #U_RECLEN]
        add r0, r0, r1
        add r1, r4, r5
        subs r2, r0, r1
        mov r0, r4
        bl copy_bytes
        ldr r0, [r11, #U_RECLEN]
        subs r0, r0, r5
        str r0, [r11, #U_RECLEN]
        ldr r0, [r11, #U_LOGN]
        subs r0, #1
        str r0, [r11, #U_LOGN]
        pop {r4, r5, pc}

@ total_games: -> r0
total_games:
        ldr r0, [r11, #U_HSTORED]
        ldr r1, [r11, #U_NREM]
        subs r0, r0, r1
        ldr r1, [r11, #U_LOGN]
        add r0, r0, r1
        bx lr

@ find_record: r0 = game number, 0 the oldest -> r0 = its record, r1 = its
@ number among the stored ones, -1 if it is one of this run; r0 = 0: none
@    r4 games to skip    r5 record    r6 number    r7 how many
find_record:
        push {r4-r7, lr}
        mov r4, r0
        ldr r5, [r11, #U_DPTR]
        ldr r7, [r11, #U_HSTORED]
        movs r6, #0
fr_stored:
        cmp r6, r7
        bge fr_new
        mov r0, r6
        bl is_removed
        cmp r0, #0
        bne fr_snext
        cmp r4, #0
        beq fr_found
        subs r4, #1
fr_snext:
        mov r0, r5
        bl rd16
        add r5, r5, r0
        adds r5, #2
        adds r6, #1
        b fr_stored
fr_found:
        mov r0, r5
        mov r1, r6
        pop {r4-r7, pc}
fr_new:
        ldr r5, [r11, #U_RECS]
        ldr r0, [r11, #U_LOGN]
        cmp r4, r0
        bge fr_none
fr_nloop:
        cmp r4, #0
        beq fr_nfound
        mov r0, r5
        bl rd16
        add r5, r5, r0
        adds r5, #2
        subs r4, #1
        b fr_nloop
fr_nfound:
        mov r0, r5
        mvn r1, #0
        pop {r4-r7, pc}
fr_none:
        movs r0, #0
        pop {r4-r7, pc}

@ is_removed: r0 = number of a stored record -> r0 = 1 if it was taken out
is_removed:
        addw r1, r11, #REMOVED
        lsr r2, r0, #3
        ldrb r1, [r1, r2]
        and r0, r0, #7
        lsr r0, r1, r0
        and r0, r0, #1
        bx lr

@ ----------------------------------------------------------------------------
@  load_data: Go9Data: players, where the records are, the unfinished game
@    r4 where    r5 end    r6 the game's record    r7 count
@ ----------------------------------------------------------------------------
load_data:
        push {r4-r8, lr}
        ldr r0, =SRC_LOAD
        bl eval
        cmp r0, #0
        bne ld_done
        movs r0, #1
        add r1, r11, #U_TMP
        add r2, r11, #U_TMP + 4
        rpl DataBytes
        cmp r0, #0
        bne ld_drop
        ldr r4, [r11, #U_TMP]
        ldr r5, [r11, #U_TMP + 4]
        cmp r5, #9
        blt ld_drop
        add r5, r5, r4
        ldr r0, [r4], #4
        ldr r1, =0x31444F47     @ GOD1
        cmp r0, r1
        bne ld_drop
        ldrb r0, [r4], #1
        cmp r0, #2
        itt ls
        strls r0, [r11, #U_HUMAN]
        strls r0, [r11, #U_NEWSIDE]
        ldrb r0, [r4], #1
        subs r1, r0, #1
        cmp r1, #9
        it ls
        strls r0, [r11, #U_LEVEL]
        mov r6, r4              @ The game: later (it uses the board)
        mov r0, r4
        bl rd16
        adds r4, #2
        add r4, r4, r0
        ldrb r7, [r4], #1       @ Players
        str r7, [r11, #U_NPLAY]
        addw r8, r11, #PLAYERS
ld_player:
        cmp r7, #0
        beq ld_records
        mov r0, r4
        mov r1, r8
        movs r2, #15
        bl get_field
        mov r4, r0
        add r8, r8, #16
        subs r7, #1
        b ld_player
ld_records:
        str r4, [r11, #U_DPTR]
ld_rec:
        adds r0, r4, #2
        cmp r0, r5
        bgt ld_counted
        mov r0, r4
        bl rd16
        add r0, r0, r4
        adds r0, #2
        cmp r0, r5
        bgt ld_counted
        mov r4, r0
        adds r7, #1
        cmp r7, #512            @ (as many as REMOVED has bits)
        blt ld_rec
ld_counted:
        str r7, [r11, #U_HSTORED]
        ldr r0, [r11, #U_DPTR]
        subs r0, r4, r0
        str r0, [r11, #U_DSLEN]
        mov r0, r6
        bl rd16
        cmp r0, #0
        beq ld_drop
        mov r0, r6
        bl read_record
        bl unfinished
        movs r0, #60
        str r0, [r11, #U_CUR]
ld_drop:
        ldr r0, =SRC_DROP
        bl eval
ld_done:
        pop {r4-r8, pc}

@ load_settings: (Go9Data is read later, by load_data)
load_settings:
        bx lr

@ ----------------------------------------------------------------------------
@  sys_quit: Go9Data written and stored: the last thing the program does
@    r4 start    r5 where    r6 stored record    r7 its number    r8 end of
@    the memory
@ ----------------------------------------------------------------------------
sys_quit:
        ldr r4, [r11, #U_TREE]
        ldr r8, [r11, #U_SCR]
        ldr r0, [r11, #U_SCRLEN]
        add r8, r8, r0
        ldr r0, =0x31444F47
        str r0, [r4]
        ldr r0, [r11, #U_NEWSIDE] @ The side: the game's, or the choice
        ldr r1, [r11, #U_SAVED]
        cmp r1, #0
        it ne
        ldrne r0, [r11, #U_HUMAN]
        strb r0, [r4, #4]
        ldr r0, [r11, #U_LEVEL]
        strb r0, [r4, #5]
        movs r0, #0
        strb r0, [r4, #6]
        strb r0, [r4, #7]
        add r5, r4, #8
        cmp r1, #0
        beq qu_players
        add r0, r4, #6
        bl put_record
        mov r5, r0
qu_players:
        mov r0, r5
        bl put_players
        mov r5, r0
        ldr r6, [r11, #U_DPTR]
        movs r7, #0
        ldr r0, [r11, #U_RECLEN] @ (room for this run's records)
        subs r8, r8, r0
qu_stored:
        ldr r0, [r11, #U_HSTORED]
        cmp r7, r0
        bge qu_new
        mov r0, r6
        bl rd16
        adds r2, r0, #2
        mov r1, r6
        add r6, r6, r2
        mov r0, r7
        push {r1, r2}
        bl is_removed
        pop {r1, r2}
        adds r7, #1
        cmp r0, #0
        bne qu_stored
        add r0, r5, r2          @ (when they no longer fit, the oldest are
        cmp r0, r8              @ skipped)
        bhs qu_stored
        mov r0, r5
        bl copy_bytes
        mov r5, r0
        b qu_stored
qu_new:
        mov r0, r5
        ldr r1, [r11, #U_RECS]
        ldr r2, [r11, #U_RECLEN]
        bl copy_bytes
        subs r5, r0, r4         @ r5 = its length
        ldr r0, [r11, #U_RAWSCR]
        mov r1, r4
        mov r2, r5
        bl copy_bytes
        movs r0, #1
        mov r1, r5
        rpl ResizeData
        ldr r1, =SRC_SAVE
        cmp r0, #0
        ite eq
        moveq r0, r1
        ldrne r0, =SRC_LOST
        b sq_eval
        .ltorg

@ ============================================================================
@  The list of past games
@ ============================================================================
@ history_screen: newest first; -> r0 = 1 if a game was resumed
@    r4 total    r5 first row of the page    r6 row    r7 y
        .equ HROWMAX, 6
history_screen:
        push {r4-r7, lr}
        movs r0, #0
        str r0, [r11, #U_HSEL]
hs_again:
        bl total_games
        movs r4, r0
        bne hs_draw
        bl fb_clear
        movs r1, #90
        ldr r2, =STR_NOGAMES
        movs r3, #2
        bl text_mid
        bl present
        bl wait_key
        movs r0, #0
        pop {r4-r7, pc}
hs_draw:
        ldr r0, [r11, #U_HSEL]
        cmp r0, r4
        it ge
        subge r0, r4, #1
        str r0, [r11, #U_HSEL]
        movs r1, #HROWMAX
        udiv r5, r0, r1
        mul r5, r5, r1
        bl fb_clear
        add r0, r11, #U_BUF
        ldr r1, =STR_PASTGAMES
        bl put_str
        mov r1, r4
        bl put_num
        movs r1, #')'
        strb r1, [r0], #1
        movs r1, #0
        strb r1, [r0]
        movs r0, #4
        movs r1, #3
        movs r3, #1
        bl text_buf
        mov r6, r5
        movs r7, #23
hs_row:
        add r0, r5, #HROWMAX
        cmp r6, r0
        it lt
        cmplt r6, r4
        bge hs_foot
        mov r0, r6
        mov r1, r7
        bl draw_hrow
        adds r6, #1
        adds r7, #33
        b hs_row
hs_foot:
        movs r0, #4
        movs r1, #223
        ldr r2, =STR_HISTKEYS
        movs r3, #1
        bl text_at
        bl present
hs_key:
        bl wait_key
        ldr r1, [r11, #U_HSEL]
        cmp r0, #K_EXIT
        beq hs_done
        cmp r0, #K_8
        it ne
        cmpne r0, #K_UP
        itt eq
        subeq r1, r1, #1
        beq hs_set
        cmp r0, #K_2
        it ne
        cmpne r0, #K_DOWN
        itt eq
        addeq r1, r1, #1
        beq hs_set
        cmp r0, #K_4
        itt eq
        subeq r1, r1, #HROWMAX
        beq hs_set
        cmp r0, #K_6
        itt eq
        addeq r1, r1, #HROWMAX
        beq hs_set
        sub r2, r4, r1          @ Game number: total - 1 - row
        subs r2, #1
        cmp r0, #K_F1
        bne hs_view
        mov r0, r2
        bl resume_game
        cmp r0, #0
        beq hs_again
        movs r0, #1
        pop {r4-r7, pc}
hs_view:
        cmp r0, #K_5
        it ne
        cmpne r0, #K_ENTER
        bne hs_key
        mov r0, r2
        bl replay
        b hs_again
hs_set:
        cmp r1, #0
        it lt
        movlt r1, #0
        cmp r1, r4
        it ge
        subge r1, r4, #1
        str r1, [r11, #U_HSEL]
        b hs_draw
hs_done:
        movs r0, #0
        pop {r4-r7, pc}

@ draw_hrow: r0 = row, r1 = y: a game on two lines: date and result, then
@ Black - White
@    r4 field    r5 y    r6 flags
draw_hrow:
        push {r4-r8, lr}
        mov r5, r1
        movs r6, #1
        ldr r1, [r11, #U_HSEL]
        cmp r0, r1
        bne dh_find
        mov r7, r0
        movs r6, #17
        movs r0, #0
        subs r1, r5, #1
        mov r2, #400
        movs r3, #33
        mvn r12, #0
        bl rect
        mov r0, r7
dh_find:
        mov r7, r0
        bl total_games
        subs r0, r0, r7
        subs r0, #1
        bl find_record
        cmp r0, #0
        beq dh_done
        adds r4, r0, #2
        mov r0, r4              @ Date
        add r1, r11, #U_BUF
        movs r2, #16
        bl get_field
        mov r4, r0
        movs r0, #4
        mov r1, r5
        mov r3, r6
        bl text_buf
        mov r0, r4              @ Black - White
        add r1, r11, #U_BUF
        movs r2, #15
        bl get_field
        mov r4, r0
        add r0, r11, #U_BUF
        bl cstrlen
        add r1, r11, #U_BUF
        add r0, r0, r1
        ldr r1, =STR_VS
        bl put_str
        mov r1, r0
        mov r0, r4
        movs r2, #15
        bl get_field
        mov r4, r0
        movs r0, #22
        add r1, r5, #16
        mov r3, r6
        bl text_buf
        mov r0, r4              @ Result
        add r1, r11, #U_BUF
        movs r2, #11
        bl get_field
        mov r0, #300
        mov r1, r5
        mov r3, r6
        bl text_buf
dh_done:
        pop {r4-r8, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  resume_game: r0 = game number: go on with it -> r0 = 1, or 0 if not
@  A finished game asks first. The game in progress goes to the records.
@  Your side and the level come from the names (Go level N is the machine).
@    r4 game number    r5 stored number
@ ----------------------------------------------------------------------------
resume_game:
        push {r4-r6, lr}
        mov r4, r0
        bl find_record
        cmp r0, #0
        beq rg_no
        adds r0, #2             @ Its result: the fourth field
        movs r5, #3
rg_skip:
        ldrb r1, [r0], #1
        add r0, r0, r1
        subs r5, #1
        bne rg_skip
        addw r1, r11, #U_NAMEBUF
        movs r2, #11
        bl get_field
        addw r0, r11, #U_NAMEBUF
        ldrb r0, [r0]
        cmp r0, #'*'
        beq rg_go
        bl confirm_over
        cmp r0, #0
        beq rg_no
rg_go:
        ldr r0, [r11, #U_SAVED]
        cmp r0, #0
        beq rg_find
        bl total_games
        adds r5, r0, #1
        bl log_game             @ (at the end of the list: r4 stays right, but
        bl total_games          @ for the old ones it had to drop)
        subs r0, r5, r0
        subs r4, r4, r0
rg_find:
        mov r0, r4
        bl find_record
        cmp r0, #0
        beq rg_no
        mov r6, r0
        mov r5, r1
        bl read_record
        cmp r5, #0
        blt rg_cut
        addw r1, r11, #REMOVED  @ A stored one: marked
        lsr r2, r5, #3
        ldrb r0, [r1, r2]
        and r3, r5, #7
        movs r5, #1
        lsl r5, r5, r3
        orr r0, r0, r5
        strb r0, [r1, r2]
        ldr r0, [r11, #U_NREM]
        adds r0, #1
        str r0, [r11, #U_NREM]
        b rg_side
rg_cut:
        mov r0, r6
        bl cut_record
rg_side:
        movs r5, #0             @ Who is the machine?
        addw r0, r11, #B_NAME
        bl machine_level
        cmp r0, #0
        itt ne
        strne r0, [r11, #U_LEVEL]
        movne r5, #2
        addw r0, r11, #W_NAME
        bl machine_level
        cmp r0, #0
        itt ne
        strne r0, [r11, #U_LEVEL]
        movne r5, #1
        str r5, [r11, #U_HUMAN]
        bl unfinished
        movs r0, #60
        str r0, [r11, #U_CUR]
        movs r0, #1
        pop {r4-r6, pc}
rg_no:
        movs r0, #0
        pop {r4-r6, pc}

@ machine_level: r0 = a name -> r0 = N if it is Go level N, else 0
machine_level:
        ldr r1, =STR_MACHINE
        ldr r2, [r11, #U_BASE]
        add r1, r2
ml_cmp:
        ldrb r2, [r1], #1
        cmp r2, #0
        beq ml_digit
        ldrb r3, [r0], #1
        cmp r2, r3
        beq ml_cmp
ml_no:
        movs r0, #0
        bx lr
ml_digit:
        ldrb r1, [r0]
        ldrb r2, [r0, #1]
        subs r1, #'0'
        cmp r1, #9
        bhi ml_no
        cmp r2, #'0'            @ (10)
        it eq
        moveq r1, #10
        mov r0, r1
        bx lr

@ confirm_over: the game to resume is over (result in U_NAMEBUF)
@ -> r0 = 1 for ENTER, 0 for EXIT
confirm_over:
        push {r4, lr}
        bl fb_clear
        movs r1, #30
        ldr r2, =STR_OVER
        movs r3, #2
        bl text_mid
        add r0, r11, #U_BUF
        ldr r1, =STR_RESULTC
        bl put_str
        addw r1, r11, #U_NAMEBUF
        bl put_cstr
        movs r1, #80
        movs r3, #1
        bl buf_mid
        movs r1, #115
        ldr r2, =STR_OVERHELP1
        movs r3, #1
        bl text_mid
        movs r0, #90
        movs r1, #155
        ldr r2, =STR_OVERHELP2
        movs r3, #1
        bl text_at
        movs r0, #90
        movs r1, #175
        ldr r2, =STR_OVERHELP3
        movs r3, #1
        bl text_at
        bl present
co_key:
        bl wait_key
        cmp r0, #K_EXIT
        beq ml_no2
        cmp r0, #K_ENTER
        bne co_key
        movs r0, #1
        pop {r4, pc}
ml_no2:
        movs r0, #0
        pop {r4, pc}
        .ltorg

@ ----------------------------------------------------------------------------
@  replay: r0 = game number. The game in progress is put aside meanwhile.
@  6 next, 4 back, 8 start, 2 end, 5 or ENTER plays it by itself until a
@  key, EXIT the list
@    r4 key    r5 1 if a game was put aside    r6 record
@ ----------------------------------------------------------------------------
replay:
        push {r4-r6, lr}
        bl find_record
        cmp r0, #0
        beq rp_none
        mov r6, r0
        ldr r5, [r11, #U_SAVED]
        cmp r5, #0
        beq rp_read
        ldr r0, [r11, #U_KEEPBUF]
        bl put_record
rp_read:
        mov r0, r6
        bl read_record
        bl set_result
        ldr r0, [r11, #U_NHIST]
        str r0, [r11, #U_RPLEN]
        movs r0, #1
        str r0, [r11, #U_REPLAY]
        movs r0, #0
        str r0, [r11, #U_CUR]
        bl goto_ply
rp_draw:
        bl draw_all
rp_key:
        bl wait_key
        mov r4, r0
        cmp r4, #K_EXIT
        beq rp_leave
        cmp r4, #K_6
        bne rp_back
        bl rp_next
        b rp_draw
rp_back:
        cmp r4, #K_4
        bne rp_home
        ldr r0, [r11, #U_NHIST]
        cmp r0, #0
        beq rp_key
        subs r0, #1
        bl goto_ply
        b rp_draw
rp_home:
        cmp r4, #K_8
        it ne
        cmpne r4, #K_UP
        bne rp_end
        movs r0, #0
        bl goto_ply
        b rp_draw
rp_end:
        cmp r4, #K_2
        it ne
        cmpne r4, #K_DOWN
        bne rp_auto
        ldr r0, [r11, #U_RPLEN]
        bl goto_ply
        b rp_draw
rp_auto:
        cmp r4, #K_5
        it ne
        cmpne r4, #K_ENTER
        bne rp_key
rp_aloop:
        ldr r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_RPLEN]
        cmp r0, r1
        bge rp_draw
        bl rp_next
        bl draw_all
        movs r4, #35            @ Time to look at it: 0.7 s
rp_wait:
        bl key_waiting
        cmp r0, #0
        bne rp_draw2
        movs r0, #20
        bl wait_ms
        subs r4, #1
        bne rp_wait
        b rp_aloop
rp_draw2:
        bl get_key
        b rp_draw
rp_leave:
        movs r0, #0
        str r0, [r11, #U_REPLAY]
        str r0, [r11, #U_SHOWOWN]
        cmp r5, #0
        beq rp_fresh
        ldr r0, [r11, #U_KEEPBUF]
        bl read_record
        bl unfinished
rp_cursor:
        movs r0, #60
        str r0, [r11, #U_CUR]
rp_none:
        pop {r4-r6, pc}
rp_fresh:
        bl empty_board
        b rp_cursor

@ rp_next: the next move of the history, if any, with its animation
rp_next:
        push {r4, lr}
        ldr r0, [r11, #U_NHIST]
        ldr r1, [r11, #U_RPLEN]
        cmp r0, r1
        bge rn_done
        addw r1, r11, #HIST
        ldrb r0, [r1, r0]
        bl play_move
rn_done:
        pop {r4, pc}
        .ltorg
