@ ============================================================================
@  common/vars.s: key codes and the shared part of the work area
@ ============================================================================
        .equ K_ENTER, 13
        .equ K_BSP, 17
        .equ K_UP, 18
        .equ K_7, 19
        .equ K_8, 20
        .equ K_9, 21
        .equ K_DIV, 22
        .equ K_DOWN, 23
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
        .equ K_DOT, 35
        .equ K_ADD, 37
        .equ K_F1, 38
        .equ K_F2, 39
        .equ K_F3, 40
        .equ K_F4, 41
        .equ K_F5, 42
        .equ K_F6, 43

        .equ U_BASE, 0          @ Address of the code (labels are offsets)
        .equ U_LCD, 4           @ Screen line 0 (what the LCD shows)
        .equ U_DMCP, 8          @ DMCP for this calculator
        .equ U_SDB, 12          @ DMCP's system data
        .equ U_CLKWK, 16        @ Clock wakeup bit when we started
        .equ U_FB, 20           @ Back buffer (gfx.s)
        .equ U_SCR, 24          @ Scratch memory
        .equ U_SCRLEN, 28       @ and its size
        .equ U_SAVE, 32         @ 1: store the settings when quitting
        .equ U_LOADED, 36       @ 1: settings were found
        .equ U_RND, 40          @ Random number state
        .equ U_K1, 44           @ Keys held
        .equ U_K2, 48
        .equ U_KHELD, 52        @ The key pressed and not let go yet, 0: none,
        .equ U_KNEXT, 56        @ when it comes again
        .equ U_KPEND, 60        @ A key found by key_waiting, 0 if none
        .equ U_TMP, 64          @ 2 words
        .equ U_FRAMES, 72       @ Frames shown (for testing)
        .equ U_SENT, 76         @ Lines sent (for testing)
        .equ U_PSEL, 80         @ Parameter chosen in the panel
        .equ U_PTAB, 84         @ The panel's table (label)
        .equ U_PNUM, 88         @ and its number of parameters
        .equ U_SAVELEN, 92      @ Bytes of settings to store
        .equ U_BUF, 96          @ 80-byte text buffer
        .equ U_KMISS, 176       @ Since when the scan misses it (0: it is seen)
        .equ APPVARS, 184       @ The program's own variables start here
        .equ MENUY, 220         @ First line of the menu
