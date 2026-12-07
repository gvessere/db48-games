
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
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #RTC_READ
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
