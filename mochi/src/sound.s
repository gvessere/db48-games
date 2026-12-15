@ ============================================================================
@  Sound: music and effects on the beeper
@ ============================================================================
@  The calculator's beeper plays one tone at a time: start_buzzer_freq takes
@  the frequency in millihertz, stop_buzzer silences it. There are two
@  channels:
@    music   a tune (MUS_ in data.s), looping or played once
@    effect  a short sound (SFX_), which takes over the beeper while it
@            plays; the music goes on underneath, silently, so it stays
@            in time, and is heard again when the effect is over
@  sound_tick moves both on by one step (1/60 s). In a level it is called
@  by tick, on the game's clock; on the screens by wait_music and
@  wait_key_music. The beeper is only told when the tone must change.
@  A tune is (note, steps) byte pairs, then 255 (loop) or 254 (stop).
@  The last step of each music note is silent, so repeated notes are
@  heard as separate notes. When time is short (U_HURRY), the music
@  plays half as fast again.

@ sound_tick: one step of music and effects
sound_tick:
        push {r4, lr}
        ldr r0, [r11, #U_SND]
        cmp r0, #0
        beq st_quiet
        ldr r1, [r11, #U_MPTR]  @ Music
        cmp r1, #0
        beq st_sfx
        ldr r0, [r11, #U_MT]
        subs r0, #1
        bgt st_mkeep
st_mread:
        ldrb r2, [r1]           @ Next note
        cmp r2, #255
        bne st_mstop
        ldr r1, [r11, #U_MLOOP] @ Loop back to the start
        b st_mread
st_mstop:
        cmp r2, #254
        bne st_mnote
        movs r1, #0             @ The end of a tune played once
        str r1, [r11, #U_MPTR]
        str r1, [r11, #U_MNOTE]
        b st_sfx
st_mnote:
        ldrb r0, [r1, #1]
        adds r1, #2
        str r1, [r11, #U_MPTR]
        str r2, [r11, #U_MNOTE]
        ldr r3, [r11, #U_HURRY] @ Hurry: two thirds of the length
        cmp r3, #0
        beq st_mkeep
        lsl r3, r0, #1
        movs r12, #3
        udiv r0, r3, r12
        cmp r0, #1
        it lt
        movlt r0, #1
st_mkeep:
        str r0, [r11, #U_MT]
st_sfx:
        ldr r1, [r11, #U_SPTR]  @ Effect
        cmp r1, #0
        beq st_out
        ldr r0, [r11, #U_ST]
        subs r0, #1
        bgt st_skeep
        ldrb r2, [r1]
        cmp r2, #254
        bhs st_send             @ Over
        ldrb r0, [r1, #1]
        adds r1, #2
        str r1, [r11, #U_SPTR]
        str r2, [r11, #U_SNOTE]
st_skeep:
        str r0, [r11, #U_ST]
        b st_out
st_send:
        movs r1, #0
        str r1, [r11, #U_SPTR]
st_out:
        ldr r1, [r11, #U_SPTR]  @ What to play: the effect if there is one,
        cmp r1, #0
        beq st_wmus
        ldr r0, [r11, #U_SNOTE]
        b st_set
st_wmus:
        movs r0, #0             @ else the music
        ldr r1, [r11, #U_MPTR]
        cmp r1, #0
        beq st_set
        ldr r0, [r11, #U_MNOTE]
        ldr r2, [r11, #U_MT]    @ (silent on the note's last step)
        cmp r2, #1
        it eq
        moveq r0, #0
st_set:
        bl buzz
        pop {r4, pc}
st_quiet:
        movs r0, #0
        bl buzz
        pop {r4, pc}

@ buzz: r0 = MIDI note, 0 for silence: tell the beeper if it changed
buzz:
        ldr r1, [r11, #U_CUR]
        cmp r0, r1
        it eq
        bxeq lr
        str r0, [r11, #U_CUR]
        cmp r0, #0
        bne bz_on
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #BUZZER_OFF
        bx r3
bz_on:
        subs r0, #NOTE_LOW
        ldr r1, =FREQS
        ldr r2, [r11, #U_BASE]
        add r1, r2
        ldr r0, [r1, r0, lsl #2]
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #BUZZER_ON
        bx r3

@ sound_silence: beeper off now (pause, switching off, between screens).
@ The music is kept: the next sound_tick plays it again.
sound_silence:
        movs r0, #0
        str r0, [r11, #U_CUR]
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #BUZZER_OFF
        bx r3

@ music_play: r0 = label of a tune: play it from its start (uses r0, r1)
music_play:
        ldr r1, [r11, #U_BASE]
        add r0, r1
        str r0, [r11, #U_MPTR]
        str r0, [r11, #U_MLOOP]
        movs r0, #0
        str r0, [r11, #U_MT]
        str r0, [r11, #U_MNOTE]
        str r0, [r11, #U_HURRY]
        bx lr

@ music_stop: no music (uses r0)
music_stop:
        movs r0, #0
        str r0, [r11, #U_MPTR]
        str r0, [r11, #U_MNOTE]
        bx lr

@ sfx_play: r0 = label of an effect: play it now (uses r0, r1)
sfx_play:
        ldr r1, [r11, #U_BASE]
        add r0, r1
        str r0, [r11, #U_SPTR]
        movs r0, #0
        str r0, [r11, #U_ST]
        bx lr

@ toggle_sound: sound on or off (the 0 key). Kept in MochiSound.
toggle_sound:
        ldr r0, [r11, #U_SND]
        eor r0, r0, #1
        str r0, [r11, #U_SND]
        movs r0, #1
        str r0, [r11, #U_BESTNEW]
        b sound_silence

@ ----------------------------------------------------------------------------
@  wait_music: r0 = milliseconds: wait that long, playing the sound
@  (jingles on the screens). Steps of 17 ms.
@    r4 time to wait    r5 start    r6 time of the next step
@ ----------------------------------------------------------------------------
wait_music:
        push {r4, r5, r6, lr}
        mov r4, r0
        bl now_ms
        mov r5, r0
        mov r6, r0
wm_loop:
        bl now_ms
        sub r1, r0, r5
        cmp r1, r4
        bge wm_done
        sub r1, r0, r6
        cmp r1, #17
        blt wm_sleep
        adds r6, #17
        bl sound_tick
        b wm_loop
wm_sleep:
        movs r0, #2
        bl wait_ms
        b wm_loop
wm_done:
        bl sound_silence
        pop {r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@  wait_key_music: -> r0 = next key pressed, playing the music meanwhile
@  When DMCP's auto-off time is up, the sound stops and wait_key does
@  the switching off (power_wait); the key that follows is returned.
@    r4 time of the next step
@ ----------------------------------------------------------------------------
wait_key_music:
        push {r4, r5, r6, lr}
        bl now_ms
        mov r4, r0
wkm_loop:
        ldr r1, [r11, #U_SDB]
        ldr r0, [r1]
        tst r0, #ST_PGM_END
        beq wkm_key
        bl sound_silence
        bl wait_key
        b wkm_done
wkm_key:
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_EMPTY
        blx r3
        cmp r0, #0
        bne wkm_time
        ldr r3, [r11, #U_DMCP]
        addw r3, r3, #KEY_POP
        blx r3
        cmp r0, #0
        ble wkm_loop
        cmp r0, #44
        bgt wkm_loop
        b wkm_done
wkm_time:
        bl now_ms
        sub r1, r0, r4
        cmp r1, #17
        blt wkm_sleep
        adds r4, #17
        bl sound_tick
        b wkm_loop
wkm_sleep:
        movs r0, #2
        bl wait_ms
        b wkm_loop
wkm_done:
        mov r4, r0
        bl sound_silence
        mov r0, r4
        pop {r4, r5, r6, pc}
        .ltorg
