@ ============================================================================
@  common/settings.s: a program's settings, kept in a variable
@ ============================================================================
@  SAVELEN bytes (at most) at r11 + SAVEBLK, whose first word is SAVEMAGIC,
@  in a data object. SRC_LOAD and SRC_SAVE are the RPL commands, with the
@  variable's name.

@ sys_quit: the settings are stored if U_SAVE is set. Storing moves objects
@ in RPL memory, our code included, so it is the last thing done: Evaluate
@ returns straight to DB48x.
sys_quit:
        bl scratch_drop
        ldr r0, [r11, #U_SAVE]
        cmp r0, #0
        beq sys_plain
        ldr r0, [r11, #U_SAVELEN]
        rpl NewData
        cmp r0, #0
        bne sys_plain
        movs r0, #1
        add r1, r11, #U_TMP
        add r2, r11, #U_TMP + 4
        rpl DataBytes
        ldr r1, [r11, #U_TMP]
        cmp r0, #0
        bne sys_plain
        add r0, r11, #SAVEBLK
        ldr r2, [r11, #U_SAVELEN]
sq_copy:
        ldrb r3, [r0], #1
        strb r3, [r1], #1
        subs r2, #1
        bne sq_copy
        ldr r0, =SRC_SAVE
        b sq_eval
@ load_settings: the saved settings into SAVEBLK, if the variable exists
@ and starts with SAVEMAGIC -> U_LOADED = 1
load_settings:
        push {r4, lr}
        movw r0, #SAVELEN
        str r0, [r11, #U_SAVELEN]
        ldr r0, =SRC_LOAD       @ Leaves the data, or an empty data object
        bl eval
        cmp r0, #0
        bne ls_done
        movs r0, #1
        add r1, r11, #U_TMP
        add r2, r11, #U_TMP + 4
        rpl DataBytes
        cmp r0, #0
        bne ls_drop
        ldr r2, [r11, #U_TMP + 4]
        cmp r2, #8
        blt ls_drop
        movw r0, #SAVELEN
        cmp r2, r0
        bgt ls_drop
        ldr r1, [r11, #U_TMP]
        ldr r0, [r1]
        ldr r3, =SAVEMAGIC
        cmp r0, r3
        bne ls_drop
        str r2, [r11, #U_SAVELEN]
        add r0, r11, #SAVEBLK
ls_copy:
        ldrb r3, [r1], #1
        strb r3, [r0], #1
        subs r2, #1
        bne ls_copy
        movs r0, #1
        str r0, [r11, #U_LOADED]
ls_drop:
        ldr r0, =SRC_DROP
        bl eval
ls_done:
        pop {r4, pc}
        .ltorg

