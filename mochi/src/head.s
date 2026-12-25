@ ============================================================================
@  Mochi for DB48x / DB50x
@  A soft blob rolls through a world you tilt, in native ARM code.
@ ============================================================================
@
@  HOW TO LOAD IT
@  --------------
@  tools/build.py assembles this source on a PC and writes the release
@  files to dist/: Mochi.48s, the program for Merge state or the library
@  folder, and Mochi_src.txt, this source without its comments, which ASM
@  assembles on the calculator. See README.md.
@
@  HOW TO PLAY
@  -----------
@  You don't move Mochi: you tilt the world, and Mochi rolls. Hold 4 to
@  tilt left, 6 to tilt right. Hold 8 (or ENTER) and Mochi squashes down;
@  let go and it jumps, higher the longer it was held. Berries make Mochi
@  bigger; spiny urchins make it smaller, or send it back to the last
@  flag when it is as small as it gets. Reach the flower at the end of
@  each of the three levels. R/S or EXIT pauses, 0 turns the sound on or
@  off. The best score and the sound are kept in MochiData.
@
@  HOW IT WORKS
@  ------------
@  The blob is a ring of 16 points, simulated 60 times a second with
@  single-precision floating point (blob.s): Verlet motion, then four
@  passes that pull the edges back to their length, the area back to its
@  size (the pressure inside), the shape a little towards a circle, and
@  push points out of the ground. Friction at the contacts makes the
@  ring roll. Tilting turns the direction of gravity.
@
@  The ground is not made of tiles: it is a signed distance field, the
@  distance to the nearest edge sampled every 8 pixels (tools/levels.py
@  makes it from smooth shapes). The points collide with it (the slope of
@  the field gives the direction out), and the renderer draws it (draw.s):
@  each line of the screen interpolates the field between samples, white
@  where it is positive, a black edge just inside, and hatching deeper.
@  So the hills are smooth curves however the camera moves.
@
@  Each frame is built line by line in a small buffer and compared with
@  the screen buffer: only the lines that changed are sent to the LCD.
@  A frame shows everything part of the way between the last two physics
@  steps, so the motion is smooth whatever the frame rate.
@
@  The source files, joined in this order by tools/build.py:
@    head.s     this file: constants, memory map, start, main loop, quit
@    play.s     a level: timing, keys, objects, camera
@    blob.s     the blobs' physics, splitting and merging, the field
@    scratch.s  memory for the blobs, borrowed from RPL memory
@    unpack.s   unpacking a level
@    draw.s     rendering the play area: ground, blob, sprites
@    text.s     rectangles, text, the score line
@    screens.s  title, level intro, level clear, pause, the end
@    sound.s    music and sound effects on the beeper
@    data.s     levels, sprites, font, tunes, physics constants
@               (made by tools/gendata.py)
@
@  Registers: r11 = work area (never changes), r9 = DB48x API table,
@  r4-r8 and r10 saved by whoever uses them. Floating point: s0-s15 are
@  scratch, s16-s31 are saved at start and restored when quitting, so
@  the routines here use them freely (DMCP preserves them).
@ ============================================================================

        .syntax unified
        .thumb
        .fpu fpv4-sp-d16

@ DMCP entry points: offsets in the system library's table, added to U_DMCP
        .equ DMCP_DM42N, 0x08000301 @ DMCP on the DM42n and DM32
        .equ DMCP_DM42, 0x08000201 @ DMCP on the original DM42
        .equ LCD_POWER_ON, 24
        .equ LCD_POWER_OFF, 28
        .equ LCD_WRITE_LINE, 32  @ Send one line to the LCD
        .equ LINE_ADDR, 40       @ Address of a screen buffer line
        .equ FORCED_REFRESH, 52  @ Send the whole screen
        .equ RTC_WAKEUP_DELAY, 228
        .equ BUZZER_ON, 244      @ Beeper on: r0 = frequency in mHz
        .equ BUZZER_OFF, 248     @ Beeper off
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
        .equ K_5, 25
        .equ K_6, 26
        .equ K_MUL, 27
        .equ K_1, 29
        .equ K_2, 30
        .equ K_3, 31
        .equ K_SUB, 32
        .equ K_EXIT, 33
        .equ K_0, 34
        .equ K_RS, 36
        .equ K_ADD, 37

@ ----------------------------------------------------------------------------
@  MEMORY MAP of the work area (offsets from r11)
@  Floating-point values first: VLDR and VSTR reach 1020 bytes at most.
@ ----------------------------------------------------------------------------
        .equ NP, 24             @ Points around a blob
        .equ MAXB, 8            @ Blobs at most (Mochi split up)
        .equ MERGE_WAIT, 180    @ Steps after a split before they merge
@ A blob's record (BSIZE bytes, in the scratch area, see blob.s): floats
@ first (VLDR reaches 1020 bytes from the record's start)
        .equ PX, 0              @ Positions now: NP floats each
        .equ PY, 96
        .equ OX, 192            @ Positions one step ago
        .equ OY, 288
        .equ CNX, 384           @ Normal of the ground a point touches
        .equ CNY, 480           @ (0, 0 if it touches nothing)
        .equ QX, 576            @ Positions at the start of the step
        .equ QY, 672            @ (to draw between steps)
        .equ GX, 768            @ Scratch: area slope of each point
        .equ GY, 864
        .equ B_X0, GX           @ Between blobs, there: the bounding box
        .equ B_X1, GX + 4
        .equ B_Y0, GX + 8
        .equ B_Y1, GX + 12
        .equ B_R, 960           @ Radius now (grows towards RU sqrt(mass))
        .equ B_CX, 964          @ Centre (mean of the points)
        .equ B_CY, 968
        .equ B_VX, 972          @ and speed (pixels per step)
        .equ B_VY, 976
        .equ B_JX, 980          @ Impulse to give this step (jump, hurt)
        .equ B_JY, 984
        .equ B_L0, 988          @ Edge length wanted
        .equ B_AW, 992          @ Area wanted
        .equ B_ROT, 996         @ Shape matching: cos * r, sin * r
        .equ B_ROTS, 1000
        .equ B_GNX, 1004        @ Direction out of the ground last touched
        .equ B_GNY, 1008
        .equ B_MASS, 1012       @ Mass, in berries
        .equ B_AIR, 1020        @ Steps since it touched the ground
        .equ B_HURT, 1024       @ Steps left without harm (after a sting)
        .equ B_ALIVE, 1028      @ 1 if this record is a blob
        .equ B_BY0, 1032        @ Screen rows it covers as drawn: first,
        .equ B_BY1, 1036        @ last + 1 (0, 0: not drawn)
        .equ B_SX, 1040         @ Its centre on the screen
        .equ B_SY, 1044
        .equ B_LOOK, 1048       @ Idle: 0 eyes as it rolls, 1 looking
                                @ left, 2 right
        .equ BXY, 1056          @ Its points on the screen: NP pairs of
                                @ words, x and y in 1/16 pixel
        .equ BSIZE, BXY + 8 * NP
@ Constants, copied from KCONST in data.s at start (floats)
        .equ KC, 0
        .equ K_G, KC + 0        @ Gravity, pixels per step per step
        .equ K_DAMP, KC + 4     @ Speed kept each step
        .equ K_VMAX, KC + 8     @ Fastest a point moves in a step
        .equ K_KE, KC + 12      @ Edge stiffness (x 0.5)
        .equ K_KA, KC + 16      @ Area stiffness
        .equ K_FRIC, KC + 20    @ Sliding speed lost at a contact
        .equ K_RP, KC + 24      @ Points stay this far out of the ground
        .equ K_KS, KC + 28      @ Pull towards a circle per pass
        .equ K_JUMPV, KC + 32   @ Jump speed,
        .equ K_JUMPC, KC + 36   @ more per step held,
        .equ K_JUMPMAX, KC + 40 @ at most
        .equ K_SQUASH, KC + 44  @ Area while squashed
        .equ K_RMIN, KC + 48    @ Radius when smallest
        .equ K_RSTEP, KC + 52   @ more per size step
        .equ K_LFAC, KC + 56    @ Edge length / radius
        .equ K_AFAC, KC + 60    @ Area / radius squared
        .equ K_INVQ, KC + 64    @ 1 / QUANT: field units to pixels
        .equ K_INVC, KC + 68    @ 1 / CELL
        .equ K_HALF, KC + 72    @ 0.5
        .equ K_ONE, KC + 76     @ 1
        .equ K_EPS, KC + 80     @ A tiny number (no division by zero)
        .equ K_CAMK, KC + 84    @ Camera: part of the way per step
        .equ K_GROW, KC + 88    @ Radius: part of the way per step
        .equ K_KSQ, KC + 92     @ Pull towards a circle while squashed
        .equ K_LOOK, KC + 96    @ Camera looks ahead: steps of speed
        .equ K_HURTV, KC + 100  @ Pushed away by an urchin at this speed
        .equ K_16, KC + 104     @ 16 (screen coordinates in 1/16 pixel)
        .equ K_ZERO, KC + 108   @ 0
        .equ K_SQX, KC + 112    @ Squashed: wider across gravity by this,
        .equ K_SQY, KC + 116    @ flatter along it by this
        .equ K_JUMPUP, KC + 120 @ Part of a jump straight up
        .equ K_4096, KC + 124   @ 4096 (the renderer's fixed point)
        .equ K_RU, KC + 128     @ Radius of a blob of mass 1
        .equ K_SPLITV, KC + 132 @ Speed of the pieces flying apart
        .equ K_HOP, KC + 136    @ Idle hop: speed,
        .equ K_HOPS, KC + 140   @ and how much of it sideways
        .equ NKC, 36            @ Number of constants
@ Floating-point state
        .equ F_CX, 144          @ All the blobs: centre (by mass),
        .equ F_CY, 148
        .equ F_VX, 152          @ speed,
        .equ F_VY, 156
        .equ F_MASS, 160        @ mass
        .equ F_CAMX, 164        @ Camera: the world point at the centre of
        .equ F_CAMY, 168        @ the play area
        .equ F_PCAMX, 172       @ and one step ago
        .equ F_PCAMY, 176
        .equ F_SN, 180          @ Gravity's direction in the world: sin
        .equ F_CS, 184          @ and cos of the tilt
        .equ F_TMP, 188         @ Scratch
        .equ F_PSN, 192         @ Tilt one step ago (sin, cos)
        .equ F_PCS, 196
        .equ F_RCX, 200         @ As drawn this frame: camera,
        .equ F_RCY, 204
        .equ F_RSN, 208         @ tilt,
        .equ F_RCS, 212
        .equ F_CYS, 216         @ screen y of the camera (with the jolt)
        .equ F_GNX, 220         @ Direction out of the ground of the
        .equ F_GNY, 224         @ biggest blob (the world jolts along it)
        .equ F_CXS, 228         @ Screen x of the camera (with the jolt)
@ Line buffer: 15 words, one screen line being built (see draw.s)
        .equ LINEBUF, 256
@ Integer state
        .equ U_BASE, 320        @ Address of the code (labels are offsets)
        .equ U_LCD, 324         @ Screen line 0
        .equ U_DMCP, 328        @ DMCP for this calculator
        .equ U_SDB, 332         @ DMCP's system data for this calculator
        .equ U_CLKWK, 336       @ Clock wakeup bit when we started
        .equ U_LEVEL, 340       @ Level number 0..NLEVELS-1
        .equ U_LREC, 344        @ Address of the level's LEVELTAB entry
        .equ U_FIELD, 348       @ Address of its block map (see blob.s)
        .equ U_GW, 352          @ Blocks across
        .equ U_GH, 356          @ Samples down
        .equ U_LW, 360          @ Width of the level in pixels
        .equ U_LH, 364          @ Height
        .equ U_OBJ, 368         @ Address of its objects
        .equ U_NOBJ, 372        @ How many
        .equ U_IDLE, 376        @ Steps with no key held (the idle
                                @ animation: looking round, hops)
        .equ U_Y0, 380          @ Lines drawn: U_Y0 to U_Y1 - 1 (the
                                @ play area, or the title's stage)
        .equ U_TILT, 384        @ Tilt -TILTS..TILTS
        .equ U_CHARGE, 388      @ Steps the jump key has been held
        .equ U_GATHER, 392      @ Steps left of the Mochis pulling
                                @ together (merge key)
        .equ U_SIZE, 396        @ Size 0..SIZE_MAX (berries kept)
        .equ U_EATEN, 400       @ Berries eaten in this level
        .equ U_BERRIES, 404     @ Berries in this level
        .equ U_HURT, 408        @ Steps left without harm (after a hit)
        .equ U_SPAWNX, 412      @ Where to start again (the last flag)
        .equ U_SPAWNY, 416
        .equ U_RESULT, 420      @ End of the level: 1 reached the flower,
                                @ 3 quit
        .equ U_GOALT, 424       @ Steps since the flower was reached
        .equ U_TICKS, 428       @ Steps since the level started
        .equ U_SCORE, 432       @ Score of the game
        .equ U_BEST, 436        @ Best score
        .equ U_BESTNEW, 440     @ 1: store MochiData when quitting
        .equ U_HELD, 444        @ Keys held: 1 left, 2 right, 4 jump
        .equ U_EVT, 448         @ 1 EXIT, 2 R/S pressed
        .equ U_LAST, 452        @ Time of the last frame (ms)
        .equ U_ACC, 456         @ Time not yet simulated, in 1/3 ms
        .equ U_DEMO, 460        @ 1: the title's stage (no score line)
        .equ U_HUD, 464         @ 1: the score line must be redrawn
        .equ U_Y1, 468
        .equ U_FULL, 472        @ 1: send the whole screen
        .equ U_FRAMES, 476      @ Frames drawn (for testing)
        .equ U_SENT, 480        @ Lines sent (for testing)
        .equ U_MODE, 484        @ Colour for fill_rect: 0 white, 1 black
        .equ U_K1, 488         @ read_key results
        .equ U_K2, 492
        .equ U_GA, 496         @ The ground's field at the corners of
        .equ U_GB, 500         @ the cells above and below this line
        .equ U_BX0, 504        @ Blob as drawn: rows covered (screen),
        .equ U_BY0, 508        @ first and last + 1
        .equ U_BY1, 512
        .equ U_ICEF, 516       @ Inside the ice, 8 pixels of this line:
                               @ its plain part (its bands: U_ICEG)
        .equ U_NDL, 520        @ Entries in the sprite list
        .equ U_SND, 524        @ 1: sound on
        .equ U_MPTR, 528       @ Music: next note (0 = no music),
        .equ U_MLOOP, 532      @ start of the tune,
        .equ U_MT, 536         @ steps left of the note,
        .equ U_MNOTE, 540      @ the note
        .equ U_SPTR, 544       @ Effect: next note (0 = none),
        .equ U_ST, 548         @ steps left,
        .equ U_SNOTE, 552      @ the note
        .equ U_CUR, 556        @ What the beeper plays now (0 = silent)
        .equ U_JLAST, 560      @ Last time a jump key was seen (ms)
        .equ U_HURRY, 564      @ (unused: the music never hurries)
        .equ U_LSCORE, 568     @ Score of the level just played
        .equ U_SECS, 572       @ Its time in seconds
        .equ U_BUF, 576        @ 48-byte text buffer
        .equ NDL, 96            @ Sprite list (in the scratch area, at
        .equ DLSIZE, 20         @ U_DL): NDL entries of DLSIZE bytes
        .equ XS, 624            @ Crossings of a line with a blob's
        .equ NXS, 16            @ outline: NXS words
        .equ U_SCR, XS + 4 * NXS @ The scratch area (see scratch.s): its
        .equ U_BLOBS, U_SCR + 4 @ blobs, MAXB records,
        .equ U_DL, U_SCR + 8    @ and the sprite list
        .equ U_MERGET, U_SCR + 12 @ Steps before blobs may merge
        .equ U_SPLITQ, U_SCR + 16 @ 1: the split key was pressed
        .equ U_NBLOB, U_SCR + 20 @ Blobs alive
        .equ U_BLK, U_SCR + 24  @ The level's blocks of samples (see blob.s)
        .equ U_M0, U_BLK + 4    @ Drawing a line of ground: the block map
        .equ U_M1, U_BLK + 8    @ entries of the upper and lower samples,
        .equ U_ROFF0, U_BLK + 12 @ and the samples' rows in their blocks
        .equ U_ROFF1, U_BLK + 16 @ (x 8)
        .equ U_TAKEN, U_BLK + 24 @ 256 bits: berry eaten, flag reached
        .equ U_WX0, U_TAKEN + 32 @ Drawing: world x, y (1/4096 pixel) of
        .equ U_WY0, U_WX0 + 4   @ screen x 0 on the line of the camera,
        .equ U_SN12, U_WX0 + 8  @ sin and cos of the tilt (x 4096),
        .equ U_CS12, U_WX0 + 12
        .equ U_DX8, U_WX0 + 16  @ world step for 8 pixels across the
        .equ U_DY8, U_WX0 + 20  @ screen,
        .equ U_HS, U_WX0 + 24   @ x + y step for one pixel (hatching),
        .equ U_CYS, U_WX0 + 28  @ screen y of the camera (and x: U_CXS),
        .equ U_HP, U_WX0 + 32   @ hatching: x + y at the cell's start,
        .equ U_IMAX, U_WX0 + 36 @ last sample column and row that have a
        .equ U_JMAX, U_WX0 + 40 @ next one
        .equ U_BUMP, U_WX0 + 44 @ The world's jolt: screen offset now,
        .equ U_BUMPT, U_WX0 + 48 @ steps since the jump (-1: none)
        .equ U_CXS, U_WX0 + 52
        .equ U_SPRI, U_WX0 + 56 @ The mushroom that just threw a blob up:
        .equ U_SPRT, U_WX0 + 60 @ its object number, and steps left of it
        .equ U_ICEG, U_WX0 + 64 @ Bands of light in the ice (see U_ICEF)
        .equ WORK, U_WX0 + 72

@ Sprite list entry
        .equ D_X, 0             @ Screen x of the left edge
        .equ D_Y, 4             @ Screen y of the top row
        .equ D_H, 8             @ Rows
        .equ D_INK, 12          @ Address of the ink rows (halfwords)
        .equ D_MASK, 16         @ Address of the mask rows

@ Object types (see tools/levels.py)
        .equ O_BERRY, 1
        .equ O_SPIKE, 2
        .equ O_FLAG, 3
        .equ O_GOAL, 4
        .equ O_SPRING, 5        @ A mushroom: it throws a blob up
        .equ PAR, 300           @ Seconds: a level done faster gives points
        .equ OSIZE, 8           @ Object record: type, x, y (halfwords)

@ Screen
        .equ TOP, 16            @ First line of the play area
        .equ VIEW_H, 224        @ Lines in the play area
        .equ RESERVE, 4096      @ RPL memory always left free (scratch.s)
        .equ TS_Y0, 42          @ The title's stage: these lines
        .equ TS_Y1, 178
        .equ HURT_STEPS, 90     @ No harm for 1.5 s after a hit

@ ----------------------------------------------------------------------------
@  Entry point. DB48x calls this with r0 = r9 = the native API table.
@ ----------------------------------------------------------------------------
start:
        push {r3-r11, lr}
        vpush {s16-s31}
        mov r9, r0
        sub sp, sp, #WORK
        mov r11, sp
        movs r0, #0             @ Clear the work area
        movw r1, #WORK
st_clear:
        subs r1, #4
        str r0, [r11, r1]
        bne st_clear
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
        ldr r0, =KCONST         @ The physics constants, where VLDR
        ldr r1, [r11, #U_BASE]  @ reaches them
        add r0, r1
        add r1, r11, #KC
        movs r2, #NKC
st_kc:
        ldr r3, [r0], #4
        str r3, [r1], #4
        subs r2, #1
        bne st_kc
        bl scratch_get          @ Memory for the blobs (first: see
        cmp r0, #0              @ scratch.s)
        bne st_nomem
        bl load_best
        b main_mem
st_nomem:                       @ An RPL error (nothing was drawn or pushed)
        bl clock_back
        ldr r0, =SRC_NOMEM
        b mq_eval
main_mem:
        bl flush_keys

@ Title, then a game, then the title again
main_title:
        bl title_screen         @ 0 quit, 1 play
        cmp r0, #0
        beq main_quit
        movs r0, #0             @ A new game
        str r0, [r11, #U_SCORE]
        str r0, [r11, #U_LEVEL]
        ldr r0, =START_MASS     @ (a float)
        str r0, [r11, #F_MASS]
main_level:
        bl level_intro
        bl play_level           @ -> U_RESULT
        ldr r0, [r11, #U_RESULT]
        cmp r0, #3
        beq main_over           @ Quit to the title
        bl level_clear_screen   @ Score for the level
        ldr r0, [r11, #U_LEVEL]
        adds r0, #1
        str r0, [r11, #U_LEVEL]
        cmp r0, #NLEVELS
        blt main_level
        bl keep_best
        bl the_end_screen       @ All levels done
        b main_title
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

@ load_best: U_BEST and U_SND from the data object in MochiData: the best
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
        ldr r0, =SRC_LOAD       @ Leaves MochiData, or an empty data object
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

@ clock_back: clock wakeups back as they were
clock_back:
        ldr r1, [r11, #U_SDB]
        ldr r0, [r1]
        ldr r2, [r11, #U_CLKWK]
        orr r0, r0, r2
        str r0, [r1]
        bx lr

@ Quitting. Storing a variable moves objects in RPL memory, our code
@ included, so the store is the very last thing we do: push the best
@ score and the sound setting, and jump to Evaluate with the stores.
@ Evaluate then returns straight to DB48x.
main_quit:
        bl scratch_drop
        bl sound_silence
        bl clear_screen
        bl refresh
        bl clock_back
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
        sub sp, sp, #8
        movs r0, #1
        mov r1, sp
        add r2, sp, #4
        rpl DataBytes
        ldr r1, [sp]
        add sp, sp, #8
        cmp r0, #0
        bne mq_plain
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
        vpop {s16-s31}
        pop {r3-r11, lr}
        bx r12
mq_plain:                       @ Nothing to store: DB48x's screen back
        ldr r0, =SRC_REDRAW
        b mq_eval
        .ltorg

SRC_LOAD:       .asciz "IFERR 'MochiData' RCL THEN DROP Data \"\" END"
SRC_DROP:       .asciz "DROP"
SRC_NOMEM:      .asciz "\"Not enough memory\" DOERR"
@ 0 FREEZE: DB48x redraws its whole screen (header, stack, menu), which
@ the game drew over
@ MochiData is stored where it was found (RCL also looks in the enclosing
@ directories, STO does not): up to that directory, STO, and back. Not
@ found anywhere: in the current directory
SRC_SAVE:       .ascii "PATH SWAP IFERR 'MochiData' RCL THEN DROP ELSE DROP WHILE IFERR "
                .ascii "PATH { MochiData } + RCL THEN DROP PATH SIZE 1 > ELSE DROP 0 END "
                .ascii "REPEAT UPDIR END END IFERR 'MochiData' STO THEN DROP SWAP END "
                .ascii "WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP "
                .asciz "0 FREEZE"
SRC_REDRAW:     .asciz "0 FREEZE"
        .align 2

        .equ GROW, 128          @ One row of cell corners: 53 halfwords,
        .equ GR_MIN, 108        @ then their lowest and highest
        .equ LVMAP, MAXB * BSIZE + NDL * DLSIZE + 2 * GROW @ In the scratch
                                @ area: the level's ground, unpacked: its
                                @ map of blocks, then the blocks
        .equ SCRATCH, LVMAP + LVSIZE @ Bytes of scratch area (LVSIZE: what the
                                @ biggest level takes, in data.s)
