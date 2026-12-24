@ ============================================================================
@  Bolt for DB48x / DB50x
@  A side-scrolling platform game in native ARM code.
@ ============================================================================
@
@  HOW TO LOAD IT
@  --------------
@  tools/build.py assembles this source on a PC and writes the release
@  files to dist/: Bolt.48s, the program for Merge state or the library
@  folder, and Bolt_src.txt, this source without its comments, which ASM
@  assembles on the calculator. See README.md.
@
@  Needs the DB48x firmware that runs native code from RPL memory (the v3
@  assembler patch).
@
@  HOW TO PLAY
@  -----------
@  Bolt the robot runs and jumps through three levels to the flag at the
@  end of each one. 4 and 6 move (1 and 3 too), 8, 7, 9, ENTER, + or the
@  up arrow jump: hold the key to jump higher. Keep running to go faster.
@  Jump on crawlers to squash them. Jump on a snail and it hides in its
@  shell: touch the shell to kick it, it knocks out everything in its way.
@  Hit + blocks from below for coins, or a battery that makes Bolt big:
@  big Bolt breaks bricks and survives one hit. 100 coins give a life.
@  R/S or EXIT pauses (EXIT again quits to the title).
@  The best score is kept in the variable BoltData. 0 switches the sound
@  on or off (kept in BoltData too).
@
@  HOW IT WORKS
@  ------------
@  The game runs 60 physics steps a second whatever the frame rate. A
@  frame shows everything part of the way between the last two steps, so
@  motion stays smooth when frames and steps don't line up. Each line of
@  the play area (screen lines 16 to 239) is built in a small buffer
@  (draw.s) and compared with the screen buffer, which always holds what
@  the LCD shows: only the lines that changed are sent. When nothing has
@  moved, nothing is drawn or sent, and the program sleeps until the
@  next step.
@
@  The source files, joined in this order by tools/build.py:
@    head.s    this file: constants, memory map, start, main loop, quit
@    play.s    a level: timing, keys, the hero, blocks, camera
@    objs.s    enemies, items, the sprite list
@    draw.s    the line renderer, text, keys and power
@    screens.s title, level intro, pause, game over, the end
@    data.s    tiles, sprites, font, levels (made by tools/gendata.py)
@
@  Calling convention as in Chess: r11 = work area (never changes),
@  r9 = DB48x API table, r4-r8 and r10 saved by whoever uses them.
@  DMCP's address, and that of its system data (SDB), depend on the
@  calculator: start reads the CPUID register and keeps both in the work
@  area (U_DMCP, U_SDB), and calls add the entry's offset to U_DMCP.
@ ============================================================================

        .syntax unified
        .thumb

@ DMCP entry points: offsets in the system library's table, added to U_DMCP
        .equ DMCP_DM42N, 0x08000301 @ DMCP on the DM42n and DM32
        .equ DMCP_DM42, 0x08000201 @ DMCP on the original DM42
        .equ LCD_POWER_ON, 24
        .equ LCD_POWER_OFF, 28
        .equ LCD_WRITE_LINE, 32  @ Send one line to the LCD
        .equ LINE_ADDR, 40       @ Address of a screen buffer line
        .equ BUZZER_ON, 244      @ Beeper on: r0 = frequency in mHz
        .equ BUZZER_OFF, 248     @ Beeper off
        .equ FORCED_REFRESH, 52  @ Send the whole screen
        .equ RTC_WAKEUP_DELAY, 228
        .equ KEY_EMPTY, 380      @ 1 if no key is waiting
        .equ KEY_POP, 392        @ Next key event (0 = release)
        .equ SYS_TIMER_DISABLE, 500
        .equ SYS_DELAY, 516      @ Wait r0 milliseconds
        .equ CURRENT_MS, 524     @ Milliseconds since power-up
        .equ SYS_CRITICAL_START, 528
        .equ SYS_CRITICAL_END, 532
        .equ SYS_SLEEP, 536
        .equ READ_KEY, 592       @ Keys held now: r0 = &k1, r1 = &k2
        .equ LCD_REFRESH_WAIT, 648
        .equ SDB_DM42N, 0x20000000 @ DMCP system data: calc_state is first
        .equ SDB_DM42, 0x10002000 @ (on the DM42n / DM32, original DM42)
        .equ ST_RUNNING, 0x2
        .equ ST_SUSPENDED, 0x4
        .equ ST_OFF, 0x10
        .equ ST_PGM_END, 0x200
        .equ ST_CLK_WKUP_ENABLE, 0x400
        .equ ST_CLK_WKUP_FLAG, 0x1000
        .equ ST_POWER_CHANGE, 0x8000

@ Key codes
        .equ K_ENTER, 13
        .equ K_UP, 18
        .equ K_7, 19
        .equ K_8, 20
        .equ K_9, 21
        .equ K_4, 24
        .equ K_6, 26
        .equ K_MUL, 27
        .equ K_1, 29
        .equ K_3, 31
        .equ K_EXIT, 33
        .equ K_0, 34
        .equ K_RS, 36
        .equ K_ADD, 37

@ ----------------------------------------------------------------------------
@  MEMORY MAP of the work area (offsets from r11)
@ ----------------------------------------------------------------------------
        .equ LINEBUF, 0         @ 15 words: one screen line being built
        .equ ROWC, 64           @ 27 bytes: tiles of the row being drawn
        .equ OBJS, 96           @ NOBJ objects of OSIZE bytes
        .equ NOBJ, 16
        .equ OSIZE, 32
        .equ DLIST, 608         @ Sprite list: NDL entries of DLSIZE bytes
        .equ NDL, 24
        .equ DLSIZE, 24
        .equ CHG, 1184          @ One bit per map tile: hit or taken
        .equ CHGSIZE, 400
@ Object fields (also used for the hero, see HERO)
        .equ O_TYPE, 0          @ 0 free, see T_ below
        .equ O_X, 4             @ Position of the sprite corner, 1/256 px
        .equ O_Y, 8
        .equ O_VX, 12           @ Speed, 1/256 px per step
        .equ O_VY, 16
        .equ O_STATE, 20
        .equ O_TIMER, 24
        .equ O_AUX, 28
        .equ HERO, 1600         @ The hero as an object (32 bytes)
@ Variables
        .equ U_BASE, 1632       @ Address of the code (labels are offsets)
        .equ U_LCD, 1636        @ Screen line 0
        .equ U_LEVEL, 1640      @ Level number 0..NLEVELS-1
        .equ U_LW, 1644         @ Width of the level in tiles
        .equ U_MAP, 1648        @ Address of the map
        .equ U_LREC, 1652       @ Address of the level's LEVELTAB entry
        .equ U_SPAWN, 1656      @ Next object of the level to appear
        .equ U_CAMX, 1660       @ Camera: world x of the screen's left edge
        .equ H_BIG, 1664        @ 1 when the hero is big
        .equ H_FACE, 1668       @ 0 facing right, 1 left
        .equ H_GND, 1672        @ 1 when standing on something
        .equ H_STATE, 1676      @ 0 playing, 1 dying, 2 sliding down the
                                @ pole, 3 walking to the fort, 4 inside
        .equ H_TIMER, 1680      @ Steps in the current state
        .equ H_INV, 1684        @ Steps left without harm (after a hit)
        .equ H_ANIM, 1688       @ Walking animation
        .equ H_JBUF, 1692       @ Jump pressed recently (steps left)
        .equ H_COYOTE, 1696     @ Left the ground recently (steps left)
        .equ U_SCORE, 1700
        .equ U_COINS, 1704
        .equ U_LIVES, 1708
        .equ U_TIME, 1712       @ Time left
        .equ U_TTICK, 1716      @ Steps to the next time unit
        .equ U_HUD, 1720        @ 1: the score line must be redrawn
        .equ U_BEST, 1724       @ Best score
        .equ U_BESTNEW, 1728    @ 1: store BoltData when quitting
        .equ U_HELD, 1732       @ Keys held: 1 left, 2 right, 4 jump
        .equ U_JPRESS, 1736     @ A jump key was pressed
        .equ U_EVT, 1740        @ 1 EXIT, 2 R/S pressed
        .equ U_LAST, 1744       @ Time of the last frame (ms)
        .equ U_ACC, 1748        @ Time not yet simulated, in 1/3 ms
        .equ U_TICKS, 1752      @ Steps since the level started
        .equ U_BUMPC, 1756      @ Block bumping up: column (-1 none),
        .equ U_BUMPR, 1760      @ row,
        .equ U_BUMPT, 1764      @ and steps left
        .equ U_FLAGY, 1768      @ Flag on the pole: world y
        .equ U_NDL, 1772        @ Entries in the sprite list
        .equ U_K1, 1776         @ read_key results
        .equ U_K2, 1780
        .equ U_MODE, 1784       @ Colour for fill_rect: 0 white, 1 black
        .equ U_CKPT, 1788       @ 1 once the checkpoint is passed
        .equ U_CLKWK, 1792      @ Clock wakeup bit when we started
        .equ U_RESULT, 1796     @ End of the level: 1 lost a life,
                                @ 2 reached the fort, 3 quit
        .equ U_HC, 1800         @ Block hit by the head: column, row
        .equ U_HR, 1804
        .equ U_FRAMES, 1808     @ Frames drawn (for testing)
        .equ U_PCAMX, 1812      @ Camera at the start of the last step
        .equ U_MAPCHG, 1816     @ 1: a tile changed since the last frame
        .equ U_DCAM, 1820       @ Camera as drawn (between two steps)
        .equ U_BUF, 1824        @ 40-byte text buffer
        .equ U_ALPHA, 1864      @ How far between two steps: 0..255
        .equ U_FULL, 1868       @ 1: draw everything and send the screen
        .equ U_SENT, 1872       @ Lines sent (for testing)
        .equ U_SND, 1876        @ 1: sound on
        .equ U_MPTR, 1880       @ Music: next note (0 = no music),
        .equ U_MLOOP, 1884      @ start of the tune,
        .equ U_MT, 1888         @ steps left of the note,
        .equ U_MNOTE, 1892      @ the note
        .equ U_SPTR, 1896       @ Effect: next note (0 = none),
        .equ U_ST, 1900         @ steps left,
        .equ U_SNOTE, 1904      @ the note
        .equ U_CUR, 1908        @ What the beeper plays now (0 = silent)
        .equ U_HURRY, 1912      @ 1: little time left, music faster
        .equ U_JLAST, 1916      @ Last time a jump key was seen (ms)
        .equ PREV, 1920         @ Positions at the start of the last step:
                                @ x, y for each object, then the hero
        .equ PHERO, PREV + 8 * NOBJ
        .equ SDL, 2064          @ The last frame's sprite list, its
        .equ SDL_N, SDL + NDL * DLSIZE @ length and camera, to tell when
        .equ SDL_CAM, SDL_N + 4 @ nothing has changed
        .equ U_DMCP, 2648       @ DMCP for this calculator (see here)
        .equ U_SDB, 2652        @ DMCP's system data for this calculator
        .equ WORK, 3072

@ Object types
        .equ T_CRAWL, 1         @ Crawler: walks, squashed when stomped
        .equ T_SNAIL, 2         @ Snail: becomes a shell when stomped
        .equ T_SHELL, 3         @ Shell: state 0 still, 1 sliding
        .equ T_BATT, 4          @ Battery: state 0 rising, 1 moving
        .equ T_COIN, 5          @ Coin jumping out of a block
        .equ T_DEBRIS, 6        @ Piece of a broken brick
        .equ T_DEAD, 7          @ Knocked out, falling (AUX = sprite)

@ Physics, in 1/256 pixel per step (60 steps a second)
        .equ WALK_MAX, 400      @ Top speed reached quickly
        .equ RUN_MAX, 656       @ Top speed after a run-up
        .equ ACC_LOW, 10        @ Acceleration up to WALK_MAX
        .equ ACC_HIGH, 5        @ and above it
        .equ DECEL, 13          @ Slowing down, no key held
        .equ SKID, 26           @ Turning around on the ground
        .equ JUMP_V, 1150       @ Jump speed, plus an eighth of the run speed
        .equ G_HOLD, 36         @ Gravity going up with the key held
        .equ G_FALL, 112        @ Gravity otherwise
        .equ FALL_MAX, 1024     @ Fastest fall: 4 pixels a step
        .equ STOMP_V, 768       @ Bounce off an enemy (more with jump held)
        .equ G_OBJ, 80          @ Gravity of coins, debris, knocked out

@ ----------------------------------------------------------------------------
@  Entry point. DB48x calls this with r0 = r9 = the native API table.
@ ----------------------------------------------------------------------------
start:
        push {r3-r11, lr}
        mov r9, r0
        sub sp, sp, #WORK
        mov r11, sp
        movs r0, #0             @ Clear the work area
        movs r1, #0
st_clear:
        str r0, [r11, r1]
        adds r1, #4
        cmp r1, #WORK
        blt st_clear
        adr r0, here            @ Labels are offsets from the start:
        ldr r1, =here           @ real address of here - offset of here
        subs r0, r0, r1         @ = real address of offset 0
        str r0, [r11, #U_BASE]
        b here
        .align 2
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
        movs r0, #0
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #LINE_ADDR
        blx r3
        str r0, [r11, #U_LCD]
        ldr r1, [r11, #U_SDB]   @ No clock wakeups while we run
        ldr r0, [r1]
        and r2, r0, #ST_CLK_WKUP_ENABLE
        str r2, [r11, #U_CLKWK]
        bic r0, r0, #ST_CLK_WKUP_ENABLE
        str r0, [r1]
        bl load_best
        bl flush_keys

@ Title, then a game, then the title again
main_title:
        bl title_screen         @ 0 quit, 1 play
        cmp r0, #0
        beq main_quit
        movs r0, #0             @ A new game
        str r0, [r11, #U_SCORE]
        str r0, [r11, #U_COINS]
        str r0, [r11, #U_LEVEL]
        str r0, [r11, #U_CKPT]
        str r0, [r11, #H_BIG]
        movs r0, #3
        str r0, [r11, #U_LIVES]
main_level:
        bl level_intro
        bl play_level           @ -> U_RESULT
        ldr r0, [r11, #U_RESULT]
        cmp r0, #3
        beq main_over           @ Quit to the title
        cmp r0, #2
        beq main_next
        movs r0, #0             @ Lost a life: small again
        str r0, [r11, #H_BIG]
        ldr r0, [r11, #U_LIVES]
        subs r0, #1
        str r0, [r11, #U_LIVES]
        bne main_level          @ Lives left: try again
        bl game_over_screen
        b main_over
main_next:
        movs r0, #0             @ Next level from its start
        str r0, [r11, #U_CKPT]
        ldr r0, [r11, #U_LEVEL]
        adds r0, #1
        str r0, [r11, #U_LEVEL]
        cmp r0, #NLEVELS
        blt main_level
        bl the_end_screen       @ All levels done
main_over:
        bl keep_best
        b main_title

@ keep_best: the score becomes the best score if it is higher
keep_best:
        ldr r0, [r11, #U_SCORE]
        ldr r1, [r11, #U_BEST]
        cmp r0, r1
        it ls
        bxls lr
        str r0, [r11, #U_BEST]
        movs r0, #1
        str r0, [r11, #U_BESTNEW]
        bx lr

@ load_best: U_BEST and U_SND from the data object in BoltData: the best
@ score, then the sound setting, 4 bytes each. Without it (or with a
@ DB48X older than API 5, which has no data objects): 0, sound on.
load_best:
        push {r4, lr}
        sub sp, sp, #8
        movs r0, #1
        str r0, [r11, #U_SND]
        movs r0, #0
        str r0, [r11, #U_BEST]
        ldr r0, [r9]            @ API version
        cmp r0, #5
        blt lb_done
        ldr r0, =SRC_LOAD       @ Leaves BoltData, or an empty data object
        ldr r1, [r11, #U_BASE]
        add r0, r1
        mov r4, r0
        bl cstrlen
        mov r1, r0
        mov r0, r4
        rpl Evaluate
        cmp r0, #0
        bne lb_done
        movs r0, #1
        mov r1, sp
        add r2, sp, #4
        rpl DataBytes
        cmp r0, #0
        bne lb_drop
        ldr r1, [sp, #4]
        cmp r1, #8
        blt lb_drop
        ldr r1, [sp]
        ldr r0, [r1]            @ Unaligned word loads are fine
        str r0, [r11, #U_BEST]
        ldr r0, [r1, #4]
        cmp r0, #0
        it ne
        movne r0, #1
        str r0, [r11, #U_SND]
lb_drop:
        ldr r0, =SRC_DROP
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #4
        rpl Evaluate
lb_done:
        add sp, sp, #8
        pop {r4, pc}

@ cstrlen: r0 = address of a zero-terminated text -> r0 = its length
cstrlen:
        mov r1, r0
cl_loop:
        ldrb r2, [r1], #1
        cmp r2, #0
        bne cl_loop
        subs r0, r1, r0
        subs r0, #1
        bx lr

@ Quitting. Storing a variable moves objects in RPL memory, our code
@ included, so the store is the very last thing we do: push the best
@ score in a data object and jump to Evaluate with 'BoltData' STO.
@ Evaluate then returns straight to DB48x.
main_quit:
        bl sound_silence
        bl clear_screen
        bl refresh
        ldr r1, [r11, #U_SDB]   @ Clock wakeups back as they were
        ldr r0, [r1]
        ldr r2, [r11, #U_CLKWK]
        orr r0, r0, r2
        str r0, [r1]
        ldr r0, [r11, #U_BESTNEW]
        cmp r0, #0
        beq mq_plain
        ldr r0, [r9]            @ No data objects before API 5
        cmp r0, #5
        blt mq_plain
        movs r0, #8             @ A data object with the best score and
        rpl NewData             @ the sound setting (fails when memory is
        cmp r0, #0              @ full)
        bne mq_plain
        movs r0, #1
        mov r1, sp              @ (WORK's first words are free by now)
        add r2, sp, #4
        rpl DataBytes
        cmp r0, #0
        bne mq_plain
        ldr r1, [sp]
        ldr r0, [r11, #U_BEST]
        str r0, [r1]
        ldr r0, [r11, #U_SND]
        str r0, [r1, #4]
        ldr r0, =SRC_SAVE
mq_eval:                        @ r0 = label of the command to evaluate
        ldr r1, [r11, #U_BASE]
        add r0, r1
        mov r4, r0
        bl cstrlen
        mov r1, r0
        mov r0, r4
        ldr r12, [r9, #Evaluate]
        add sp, sp, #WORK
        pop {r3-r11, lr}
        bx r12
mq_plain:                       @ Nothing to store: DB48x's screen back
        ldr r0, =SRC_REDRAW
        b mq_eval
        .ltorg

SRC_LOAD:       .asciz "IFERR 'BoltData' RCL THEN DROP Data \"\" END"
SRC_DROP:       .asciz "DROP"
@ 0 FREEZE: DB48x redraws its whole screen (header, stack, menu), which
@ the game drew over
@ BoltData is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'BoltData' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { BoltData } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'BoltData' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
SRC_REDRAW:     .asciz "0 FREEZE"
        .align 2
