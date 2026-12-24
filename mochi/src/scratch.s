@ ============================================================================
@  The scratch area: memory for the blobs and the sprite list
@ ============================================================================
@  The work area on our stack is too small for MAXB blobs, and native
@  code has no way to allocate memory. But a text object pushed on the
@  RPL stack is memory too (as Chess does for its hash table): we push
@  one of the right size (copied from the start of the flash, whatever is
@  there), find where it is, and use its bytes. New objects go after our
@  own code, so we look for its first 16 bytes (those of the flash) from
@  the end of our code on, and clear them once found, so that an old
@  copy is never found again. Nothing else is allocated while the game
@  runs, so the text cannot move. It is dropped (PopText) before quitting.
@
@  With DB48X API 5 or later, the scratch area is a data object made for
@  it (NewData, all zero), whose address DataBytes gives: no copy of the
@  flash, no search. It is a runtime buffer, never stored: MochiData only
@  keeps the best score and the sound setting.
@
@  Our code itself runs from a copy in RPL memory, which a garbage
@  collection would move (a crash) if anything below it has become
@  garbage, as the RPL commands we evaluate can make it. So there must
@  never be one while we run: we take the text only if FreeMemory leaves
@  RESERVE bytes free after it (for the few RPL commands we evaluate:
@  reading MochiData, storing it when quitting), and we take it first,
@  before evaluating anything else.

@ scratch_get: -> r0 = 0 and U_SCR, U_BLOBS, U_DL set; 1 if there is not
@ enough memory
scratch_get:
        push {r4-r8, lr}
        sub sp, sp, #8
        ldr r0, =SRC_FREE       @ Free memory: enough?
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #18
        rpl Evaluate
        cmp r0, #0
        bne sg_low
        mov r0, sp
        rpl PopInteger
        cmp r0, #0
        bne sg_low
        ldr r0, [sp]
        ldr r1, =SCRATCH + 64 + RESERVE
        cmp r0, r1
        blt sg_low
        ldr r0, [r9]            @ API version
        cmp r0, #5
        bge sg_data
        add sp, sp, #8
        ldr r1, =SCRATCH + 64
        mov r0, #0x08000000
        rpl PushText
        cmp r0, #0
        bne sg_fail
        mov r12, #0x08000000    @ The 16 bytes to look for
        ldm r12, {r4-r7}
        ldr r12, [r11, #U_BASE] @ From the end of our code
        ldr r0, =CODE_END
        add r12, r12, r0
        add r8, r12, #0x40000
sg_scan:
        ldr r0, [r12]
        cmp r0, r4
        bne sg_next
        ldr r0, [r12, #4]
        cmp r0, r5
        bne sg_next
        ldr r0, [r12, #8]
        cmp r0, r6
        bne sg_next
        ldr r0, [r12, #12]
        cmp r0, r7
        beq sg_found
sg_next:
        adds r12, #1
        cmp r12, r8
        blo sg_scan
        bl scratch_drop         @ Not found (should not happen)
        b sg_fail
sg_found:
        movs r0, #0             @ Forget the mark
        str r0, [r12]
        str r0, [r12, #4]
        str r0, [r12, #8]
        str r0, [r12, #12]
        add r12, r12, #23       @ The area starts after it, aligned
        bic r12, r12, #7
        movs r0, #0             @ and is cleared: the text's bytes are
        ldr r1, =SCRATCH        @ the flash's (code: no blob field may
sg_clear:                       @ start as that)
        subs r1, #4
        str r0, [r12, r1]
        bne sg_clear
        b sg_set
sg_data:                        @ API 5: a data object, already zero
        ldr r0, =SCRATCH + 8
        rpl NewData
        cmp r0, #0
        bne sg_low
        movs r0, #1
        mov r1, sp
        add r2, sp, #4
        rpl DataBytes
        cmp r0, #0
        bne sg_dfail
        ldr r12, [sp]
        add sp, sp, #8
        add r12, r12, #7        @ Aligned on 8 bytes
        bic r12, r12, #7
sg_set:
        str r12, [r11, #U_SCR]
        str r12, [r11, #U_BLOBS]
        add r12, r12, #MAXB * BSIZE
        str r12, [r11, #U_DL]
        add r12, r12, #NDL * DLSIZE
        str r12, [r11, #U_GA]   @ Two rows of the ground's cell corners
        add r12, r12, #GROW
        str r12, [r11, #U_GB]
        movs r0, #0
        pop {r4-r8, pc}
sg_dfail:
        movs r0, #1             @ Drop it (scratch_drop needs U_SCR set)
        str r0, [r11, #U_SCR]
        bl scratch_drop
sg_low:
        add sp, sp, #8
sg_fail:
        movs r0, #0
        str r0, [r11, #U_SCR]
        movs r0, #1
        pop {r4-r8, pc}

@ scratch_drop: drop the scratch text or data object from the RPL stack, if
@ there is one (changes no register but r0-r3, r12)
scratch_drop:
        push {r4, lr}
        ldr r0, [r11, #U_SCR]
        cmp r0, #0
        beq sd_done
        movs r0, #0
        str r0, [r11, #U_SCR]
        ldr r0, =SRC_DROPS
        ldr r1, [r11, #U_BASE]
        add r0, r1
        movs r1, #4
        rpl Evaluate
sd_done:
        pop {r4, pc}
        .ltorg

SRC_FREE:       .ascii "GC DROP FreeMemory" @ (FreeMemory counts garbage as used)
SRC_DROPS:      .ascii "DROP"
        .align 2
