@ ============================================================================
@  Cells for DB48x / DB50x
@  A laboratory of cellular automata: the Game of Life and its relatives,
@  spirals, one-dimensional rules, Lenia (a continuous Life) and
@  reaction-diffusion, with every rule edited while it runs.
@ ============================================================================
@  Five families (S_FAM), each with its own parameters, presets and grid:
@    0 LIFE      416 x 220 cells of 1 pixel (400 shown), 32 cells at a time;
@                born / survive counts, and 2 to 8 states (life.s)
@    1 CYCLIC    200 x 110 cells of 2 pixels: a cell goes to the next state
@                when enough neighbours are already there (cyclic.s)
@    2 LINE      one-dimensional rules 0 to 255, scrolling up (life.s)
@    3 LENIA     100 x 55 cells with values 0..1: a smooth ring-shaped
@                neighbourhood and a smooth growth curve (fields.s)
@    4 REACTION  100 x 55 cells of two chemicals, Gray-Scott (fields.s)
@  All the grids are joined left to right and top to bottom.
@
@  Source files, joined in this order by tools/build.py: head.s, defs.s
@  (generated), common/sys.s, main.s, life.s, fields.s, cyclic.s,
@  common/gfx.s, data.s (generated).
@ ============================================================================
        .equ GRIDH, 220         @ Lines of the picture (the menu is below)
        .equ LSTR, 52           @ LIFE: bytes a row (13 words, 416 cells)
        .equ PLANE, LSTR * GRIDH @ and bytes a bit plane
        .equ CW, 200            @ CYCLIC: cells across, down, and the border
        .equ CH, 110            @ around the grid (so that neighbours need
        .equ CPAD, 3            @ no wrapping)
        .equ CSTR, CW + 2 * CPAD
        .equ FW, 100            @ LENIA, REACTION: cells across and down
        .equ FH, 55
        .equ LPAD, 13           @ LENIA's border: the biggest radius
        .equ LSTRB, 2 * FW + 4 * LPAD @ bytes a row
        .equ LSIZE, LSTRB * (FH + 2 * LPAD)
        .equ RSTRB, 2 * FW + 4  @ REACTION: border 1
        .equ RSIZE, RSTRB * (FH + 2)
        .equ GMAX, 1024         @ Entries of LENIA's growth table

        .equ SAVEBLK, APPVARS   @ --- the settings
        .equ S_MAGIC, SAVEBLK
        .equ S_FAM, SAVEBLK + 4
        .equ S_PANEL, SAVEBLK + 8
        .equ S_SPEED, SAVEBLK + 12
        .equ S_BORN, SAVEBLK + 16 @ LIFE: bit n: born with n neighbours
        .equ S_SURV, SAVEBLK + 20 @ bit n: survives with n
        .equ S_STATES, SAVEBLK + 24
        .equ S_DENS, SAVEBLK + 28 @ % of live cells in a new soup
        .equ S_CN, SAVEBLK + 32 @ CYCLIC: states,
        .equ S_CT, SAVEBLK + 36 @ neighbours needed,
        .equ S_CR, SAVEBLK + 40 @ range,
        .equ S_CS, SAVEBLK + 44 @ 0 square, 1 cross
        .equ S_RULE, SAVEBLK + 48 @ LINE: rule,
        .equ S_LSTART, SAVEBLK + 52 @ start: 0 one cell, 1 random
        .equ S_LR, SAVEBLK + 56 @ LENIA: radius,
        .equ S_LMU, SAVEBLK + 60 @ growth centre and width (1/1000,
        .equ S_LSG, SAVEBLK + 64 @ 1/10000),
        .equ S_LDT, SAVEBLK + 68 @ time step (1/100),
        .equ S_LSTA, SAVEBLK + 72 @ start: 0 gliders, 1 soup
        .equ S_RF, SAVEBLK + 76 @ REACTION: feed, kill (1/10000),
        .equ S_RK, SAVEBLK + 80
        .equ S_RDU, SAVEBLK + 84 @ diffusion of both (1/1000)
        .equ S_RDV, SAVEBLK + 88
        .equ S_PRE, SAVEBLK + 92 @ Preset last chosen in each family (5)
        .equ SAVELEN, 112
        .equ U_GRID, SAVEBLK + SAVELEN @ --- The grid's memory
        .equ U_GRID2, U_GRID + 4
        .equ U_GTAB, U_GRID + 8 @ LENIA: growth table, kernel
        .equ U_KERN, U_GRID + 12
        .equ U_NEW, U_GRID + 16 @ LENIA: next values
        .equ U_PAUSE, U_GRID + 20
        .equ U_DRAW, U_GRID + 24 @ 1: drawing with the cursor
        .equ U_CX, U_GRID + 28
        .equ U_CY, U_GRID + 32
        .equ U_GEN, U_GRID + 36 @ Generations so far
        .equ U_NEXT, U_GRID + 40 @ Time of the next one
        .equ U_NMSG, U_GRID + 44
        .equ U_MSG, U_GRID + 48
        .equ U_STAMP, U_GRID + 52 @ Parameters the tables were made for:
        .equ U_KR, U_GRID + 56  @ kernel's radius
        .equ RULES, U_GRID + 60 @ LIFE: count + 1, flags: 20 bytes
        .equ CMASK, U_GRID + 80 @ 3 words
        .equ ROWS, U_GRID + 96  @ Rows of sums, 5 x 2 x 52 bytes
        .equ OFFS, ROWS         @ CYCLIC: offsets of the neighbours (48)
        .equ WORK, ROWS + 520 + 8

        .equ GRIDMEM, 36400
        .equ SCRMIN, 12480 + GRIDMEM
        .equ SCRMAX, SCRMIN
        .equ SAVEMAGIC, 0x316C6C43 @ "Cll1"
        .equ NFAM, 5
