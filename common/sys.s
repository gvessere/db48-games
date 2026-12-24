@ ============================================================================
@  common/sys.s: start, quit, memory, settings, keys and power, shared by
@  Goo, Cells, Fractal and Go9
@ ============================================================================
@  A program's own head.s comes first and defines:
@    APPVARS up   its variables in the work area (offsets from r11)
@    WORK         size of the work area on the stack (a multiple of 8)
@    SCRMIN, SCRMAX  bytes of scratch memory it needs, and can use
@  and app_main, called once all is ready; the program quits when it returns.
@  What it keeps between runs is read by load_settings and written by
@  sys_quit: those of common/settings.s, or its own.
@
@  Registers: r11 = work area (never changes), r9 = DB48x API table. The
@  routines keep r4-r11; r0-r3, r12 and s0-s15 are scratch.
@
@  Our code runs from RPL memory, and the scratch memory is a data object
@  there. A garbage collection could move them, so nothing is allocated
@  while we run: the scratch memory is taken first, leaving RESERVE bytes
@  free for the few RPL commands evaluated, and storing the settings is
@  the very last thing done (a tail call to Evaluate).

        .syntax unified
        .thumb
        .fpu fpv4-sp-d16

@ DMCP entry points: offsets in the system library's table, added to U_DMCP
        .equ DMCP_DM42N, 0x08000301 @ DMCP on the DM42n and DM32
        .equ DMCP_DM42, 0x08000201 @ DMCP on the original DM42
        .equ LCD_POWER_ON, 24
        .equ LCD_POWER_OFF, 28
        .equ LCD_WRITE_LINE, 32
        .equ LINE_ADDR, 40
        .equ FORCED_REFRESH, 52
        .equ RTC_WAKEUP_DELAY, 228
        .equ KEY_EMPTY, 380
        .equ KEY_POP, 392
        .equ SYS_TIMER_DISABLE, 500
        .equ SYS_DELAY, 516
        .equ CURRENT_MS, 524
        .equ SYS_CRITICAL_START, 528
        .equ SYS_CRITICAL_END, 532
        .equ SYS_SLEEP, 536
        .equ READ_KEY, 592
        .equ LCD_REFRESH_WAIT, 648
        .equ SDB_DM42N, 0x20000000 @ DMCP system data: calc_state is first
        .equ SDB_DM42, 0x10002000
        .equ ST_RUNNING, 0x2
        .equ ST_SUSPENDED, 0x4
        .equ ST_OFF, 0x10
        .equ ST_PGM_END, 0x200
        .equ ST_CLK_WKUP_ENABLE, 0x400
        .equ ST_CLK_WKUP_FLAG, 0x1000
        .equ ST_POWER_CHANGE, 0x8000

        .equ FBSIZE, 52 * 240   @ The back buffer (gfx.s), first in the scratch memory
        .equ RESERVE, 6144      @ RPL memory always left free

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
        ldr r1, =here           @ U_BASE = the real address of offset 0
        subs r0, r0, r1
        str r0, [r11, #U_BASE]
        b here
        .align 2
here:
        ldr r0, =0xE000ED00     @ Which calculator? CPUID: a Cortex-M4 is
        ldr r0, [r0]            @ the original DM42, a Cortex-M33 the
        ubfx r0, r0, #4, #12    @ DM42n or DM32
        movw r1, #0xC24
        cmp r0, r1
        ldr r0, =DMCP_DM42N
        ldr r1, =SDB_DM42N
        bne model_set
        ldr r0, =DMCP_DM42
        ldr r1, =SDB_DM42
model_set:
        str r0, [r11, #U_DMCP]
        str r1, [r11, #U_SDB]
        movs r0, #0
        movw r3, #LINE_ADDR
        bl dmcp
        str r0, [r11, #U_LCD]
        ldr r1, [r11, #U_SDB]   @ No clock wakeups while we run
        ldr r0, [r1]
        and r2, r0, #ST_CLK_WKUP_ENABLE
        str r2, [r11, #U_CLKWK]
        bic r0, r0, #ST_CLK_WKUP_ENABLE
        str r0, [r1]
        bl scratch_get
        cmp r0, #0
        bne st_nomem
        bl load_settings
        bl flush_keys
        bl app_main
        b sys_quit
st_nomem:                       @ Not enough memory, or DB48X too old: an
        ldr r0, =SRC_NOMEM      @ RPL error (the stack is as it was)
        ldr r1, [r11, #U_BASE]
        ldr r2, [r9]
        cmp r2, #5
        it lt
        ldrlt r0, =SRC_OLD
        b sq_eval

@ sys_plain: quit with nothing to store
sys_plain:
        ldr r0, =SRC_REDRAW     @ (DB48x redraws its screen)
sq_eval:                        @ r0 = label of the command to evaluate
        mov r5, r0
        ldr r1, [r11, #U_SDB]   @ Clock wakeups back as they were
        ldr r0, [r1]
        ldr r2, [r11, #U_CLKWK]
        orr r0, r0, r2
        str r0, [r1]
        ldr r1, [r11, #U_BASE]
        add r4, r5, r1
        mov r0, r4
        bl cstrlen
        mov r1, r0
        mov r0, r4
        ldr r12, [r9, #Evaluate]
        add sp, sp, #WORK
        vpop {s16-s31}
        pop {r3-r11, lr}
        bx r12
        .ltorg

SRC_REDRAW:     .asciz "0 FREEZE"
SRC_NOMEM:      .asciz "\"Not enough memory\" DOERR"
SRC_OLD:        .asciz "\"Needs DB48X 0.10.0s3 or later\" DOERR"
SRC_FREE:       .asciz "GC DROP FreeMemory" @ (FreeMemory counts garbage as used)
SRC_DROP:       .asciz "DROP"
        .align 2

@ dmcp: call the DMCP entry whose offset is in r3 (r0-r2 its arguments)
dmcp:
        push {r4, r5, r6, lr}
        mov r4, sp              @ (DMCP wants the stack aligned on 8 bytes)
        bic r5, r4, #7
        mov sp, r5
        ldr r12, [r11, #U_DMCP]
        add r3, r3, r12
        blx r3
        mov sp, r4
        pop {r4, r5, r6, pc}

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

@ eval: r0 = label of RPL commands: evaluate them -> r0 = 0 if all went well
eval:
        push {r4, lr}
        ldr r1, [r11, #U_BASE]
        add r4, r0, r1
        mov r0, r4
        bl cstrlen
        mov r1, r0
        mov r0, r4
        rpl Evaluate
        pop {r4, pc}

@ ----------------------------------------------------------------------------
@  scratch_get: a data object of SCRMIN to SCRMAX bytes (as free memory
@  allows): U_SCR = its address (aligned), U_SCRLEN = its size; the back
@  buffer is its start (U_FB). -> r0 = 0, or 1 if there is not enough
@ ----------------------------------------------------------------------------
scratch_get:
        push {r4, lr}
        ldr r0, [r9]            @ Data objects: API 5
        cmp r0, #5
        blt sg_fail
        ldr r0, =SRC_FREE
        bl eval
        cmp r0, #0
        bne sg_fail
        add r0, r11, #U_TMP
        rpl PopInteger
        cmp r0, #0
        bne sg_fail
        ldr r4, [r11, #U_TMP]
        sub r4, r4, #RESERVE + 64
        ldr r0, =SCRMAX
        cmp r4, r0
        it gt
        movgt r4, r0
        bic r4, r4, #7
        ldr r0, =SCRMIN
        cmp r4, r0
        blt sg_fail
        add r0, r4, #8
        rpl NewData
        cmp r0, #0
        bne sg_fail
        movs r0, #1
        add r1, r11, #U_TMP
        add r2, r11, #U_TMP + 4
        rpl DataBytes
        cmp r0, #0
        bne sg_drop
        ldr r0, [r11, #U_TMP]
        adds r0, #7
        bic r0, r0, #7
        str r0, [r11, #U_SCR]
        str r0, [r11, #U_FB]
        str r4, [r11, #U_SCRLEN]
        movs r0, #0
        pop {r4, pc}
sg_drop:
        ldr r0, =SRC_DROP
        bl eval
sg_fail:
        movs r0, #1
        pop {r4, pc}

@ scratch_drop: the data object off the RPL stack
scratch_drop:
        push {r4, lr}
        ldr r0, [r11, #U_SCR]
        cmp r0, #0
        beq sd_done
        movs r0, #0
        str r0, [r11, #U_SCR]
        ldr r0, =SRC_DROP
        bl eval
sd_done:
        pop {r4, pc}

@ ============================================================================
@  Time, random numbers, keys
@ ============================================================================
@ now_ms: -> r0 = milliseconds since power-up
now_ms:
        movw r3, #CURRENT_MS
        b dmcp

@ wait_ms: r0 = milliseconds to wait
wait_ms:
        movw r3, #SYS_DELAY
        b dmcp

@ rnd: -> r0 = 32 random bits (xorshift; uses r1). rnd_seed: from the clock
rnd:
        ldr r0, [r11, #U_RND]
        eor r0, r0, r0, lsl #13
        eor r0, r0, r0, lsr #17
        eor r0, r0, r0, lsl #5
        str r0, [r11, #U_RND]
        bx lr
rnd_seed:
        push {r4, lr}
        bl now_ms
        ldr r1, =0x9E3779B9
        mul r0, r0, r1
        orr r0, r0, #1
        str r0, [r11, #U_RND]
        pop {r4, pc}

@ Two things about the keyboard: the scan of the keys held (READ_KEY) misses
@ one now and then, and DMCP itself puts a held key in the queue again and
@ again. So a key counts as held (U_KHELD) from its press until its release
@ comes in the queue, or the scan has not seen it for 80 ms; and meanwhile
@ the same key coming again in the queue is not a new press.

@ next_press: -> r0 = the next new press in the queue, 0 if there is none.
@ It becomes the key held.
next_press:
        push {r4, lr}
np_pop:
        movw r3, #KEY_EMPTY
        bl dmcp
        cmp r0, #0
        bne np_none
        movw r3, #KEY_POP
        bl dmcp
        cmp r0, #0
        blt np_pop
        beq np_release
        cmp r0, #44
        bgt np_pop
        ldr r1, [r11, #U_KHELD]
        cmp r0, r1
        beq np_pop              @ (DMCP's repeat)
        mov r4, r0
        mov r0, r1              @ While a key that repeats is held: another
        cmp r0, #0              @ one counts only if the scan sees it too
        beq np_new              @ (the queue can give a key nobody pressed)
        bl repeats
        cmp r0, #0
        beq np_new
        bl held_keys
        ldr r1, [r11, #U_K1]
        ldr r2, [r11, #U_K2]
        cmp r1, r4
        it ne
        cmpne r2, r4
        beq np_new
        ldr r0, [r11, #U_KHELD]
        cmp r1, r0
        it ne
        cmpne r2, r0
        beq np_pop
np_new:
        str r4, [r11, #U_KHELD]
        movs r0, #0
        str r0, [r11, #U_KMISS]
        bl now_ms
        add r0, r0, #350
        str r0, [r11, #U_KNEXT]
        mov r0, r4
        pop {r4, pc}
np_release:
        str r0, [r11, #U_KHELD]
        b np_pop
np_none:
        movs r0, #0
        pop {r4, pc}

@ get_key: -> r0 = the next key pressed, 0 if none. A key held down among
@ 2 4 6 8, the arrows, + and - comes again after 350 ms, then every 60 ms.
@ When DMCP wants to switch off, sleeps here (off, on again) first.
get_key:
        push {r4, lr}
        ldr r1, [r11, #U_SDB]
        ldr r0, [r1]
        tst r0, #ST_PGM_END
        it ne
        blne power_wait
        ldr r0, [r11, #U_KPEND] @ (one that key_waiting found)
        cmp r0, #0
        beq gk_queue
        movs r1, #0
        str r1, [r11, #U_KPEND]
        pop {r4, pc}
gk_queue:
        bl next_press
        cmp r0, #0
        bne gk_done
        ldr r4, [r11, #U_KHELD]
        cmp r4, #0
        beq gk_none
        bl held_keys            @ Still held?
        bl now_ms
        ldr r1, [r11, #U_K1]
        ldr r2, [r11, #U_K2]
        cmp r1, r4
        it ne
        cmpne r2, r4
        beq gk_seen
        ldr r1, [r11, #U_KMISS]
        cmp r1, #0
        itt eq
        moveq r1, r0
        streq r1, [r11, #U_KMISS]
        subs r1, r0, r1
        cmp r1, #80             @ (no repeat meanwhile: it may just have
        blt gk_none             @ been let go)
        movs r0, #0             @ Not seen for 80 ms: let go
        str r0, [r11, #U_KHELD]
        b gk_none
gk_seen:
        movs r1, #0
        str r1, [r11, #U_KMISS]
        ldr r1, [r11, #U_KNEXT]
        subs r1, r0, r1
        bmi gk_none
        adds r0, #60
        str r0, [r11, #U_KNEXT]
        mov r0, r4
        bl repeats
        cmp r0, #0
        it ne
        movne r0, r4
gk_done:
        pop {r4, pc}
gk_none:
        movs r0, #0
        pop {r4, pc}

@ repeats: r0 = key -> r0 = 1 if it repeats while held (uses r1, r2)
repeats:
        ldr r1, =0x45140000     @ Keys 18 20 24 26 30, and below 23 32 37
        ldr r2, =0x00800000
        orr r1, r1, r2
        cmp r0, #32
        beq rp_yes
        cmp r0, #37
        beq rp_yes
        cmp r0, #31
        bhi rp_no
        lsr r1, r1, r0
        and r0, r1, #1
        bx lr
rp_yes:
        movs r0, #1
        bx lr
rp_no:
        movs r0, #0
        bx lr

@ held_keys: U_K1, U_K2 = the keys held now (0: none)
held_keys:
        movs r0, #0
        str r0, [r11, #U_K1]
        str r0, [r11, #U_K2]
        add r0, r11, #U_K1
        add r1, r0, #4
        movw r3, #READ_KEY
        b dmcp

@ key_waiting: -> r0 = 1 if a key was pressed (get_key then gives it), or
@ if the calculator wants to switch off (get_key does it)
key_waiting:
        push {r4, lr}
        ldr r1, [r11, #U_SDB]
        ldr r0, [r1]
        tst r0, #ST_PGM_END
        bne kw_yes
        ldr r0, [r11, #U_KPEND]
        cmp r0, #0
        bne kw_yes
        bl next_press
        cmp r0, #0
        beq kw_no
        str r0, [r11, #U_KPEND]
kw_yes:
        movs r0, #1
        pop {r4, pc}
kw_no:
        movs r0, #0
        pop {r4, pc}

@ wait_key: -> r0 = the next key pressed (sleeps meanwhile)
wait_key:
        push {r4, lr}
wk_loop:
        bl get_key
        cmp r0, #0
        bne wk_done
        ldr r0, [r11, #U_KHELD] @ While a key is held, look again soon
        cmp r0, #0
        beq wk_sleep
        movs r0, #10
        bl wait_ms
        b wk_loop
wk_sleep:
        bl power_wait
        b wk_loop
wk_done:
        pop {r4, pc}

@ flush_keys: forget the keys waiting (one still held down stays known as
@ held, so that DMCP's repeats of it are not taken for a new press)
flush_keys:
        push {r4, lr}
fk_loop:
        bl next_press
        cmp r0, #0
        bne fk_loop
        str r0, [r11, #U_KPEND]
        pop {r4, pc}

@ power_wait: sleep until a key comes, and switch off when DMCP's auto-off
@ time is up, as DB48x does (screen inverted while off, ON wakes it up)
power_wait:
        push {r4, r5, r6, lr}
        ldr r4, [r11, #U_SDB]
pw_loop:
        ldr r5, [r4]
        tst r5, #ST_PGM_END
        beq pw_keys
        tst r5, #ST_SUSPENDED
        bne pw_sleep
        b pw_state
pw_keys:
        movw r3, #KEY_EMPTY
        bl dmcp
        cmp r0, #0
        beq pw_state
pw_sleep:
        ldr r0, [r4]
        bic r0, r0, #ST_RUNNING
        str r0, [r4]
        movw r3, #SYS_SLEEP
        bl dmcp
pw_state:
        ldr r5, [r4]
        movw r0, #ST_PGM_END | ST_SUSPENDED
        tst r5, r0
        beq pw_other
        tst r5, #ST_SUSPENDED
        bne pw_loop
        bl invert_screen
        movw r3, #LCD_REFRESH_WAIT
        bl dmcp
        movw r3, #SYS_CRITICAL_START
        bl dmcp
        ldr r0, [r4]
        orr r0, r0, #ST_SUSPENDED
        str r0, [r4]
        movs r0, #0
        movw r3, #LCD_POWER_OFF
        bl dmcp
        bl timers_off
        ldr r0, [r4]
        orr r0, r0, #ST_OFF
        str r0, [r4]
        movw r3, #SYS_CRITICAL_END
        bl dmcp
        b pw_loop
pw_other:
        tst r5, #ST_CLK_WKUP_FLAG
        beq pw_power
        ldr r0, [r4]
        bic r0, r0, #ST_CLK_WKUP_FLAG
        str r0, [r4]
        b pw_loop
pw_power:
        tst r5, #ST_POWER_CHANGE
        beq pw_awake
        ldr r0, [r4]
        bic r0, r0, #ST_POWER_CHANGE
        str r0, [r4]
        bl timers_off
        b pw_loop
pw_awake:
        ldr r0, [r4]
        orr r0, r0, #ST_RUNNING
        str r0, [r4]
        tst r0, #ST_OFF
        beq pw_done
        movw r3, #LCD_POWER_ON
        bl dmcp
        movw r3, #RTC_WAKEUP_DELAY
        bl dmcp
        ldr r0, [r4]
        bic r0, r0, #ST_OFF
        str r0, [r4]
        bl flush_keys
        bl invert_screen
pw_done:
        ldr r0, [r4]
        bic r0, r0, #ST_SUSPENDED
        str r0, [r4]
        pop {r4, r5, r6, pc}

timers_off:
        push {r4, lr}
        movs r0, #0
        movw r3, #SYS_TIMER_DISABLE
        bl dmcp
        movs r0, #1
        movw r3, #SYS_TIMER_DISABLE
        bl dmcp
        pop {r4, pc}

@ invert_screen: flip every pixel of the screen and send it
invert_screen:
        ldr r0, [r11, #U_LCD]
        movs r1, #240
is_line:
        movs r2, #0
is_byte:
        ldrb r3, [r0, r2]
        mvn r3, r3
        strb r3, [r0, r2]
        adds r2, #1
        cmp r2, #50
        blt is_byte
        adds r0, #52
        subs r1, #1
        bne is_line
        movw r3, #FORCED_REFRESH
        b dmcp
        .ltorg
