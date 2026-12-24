@ ============================================================================
@  Goo for DB48x / DB50x
@  A tank of soft blobs that flow, pile up, stick, merge and split, with
@  every parameter of the physics changed while it runs. Native ARM code.
@ ============================================================================
@  Each blob is a ring of NP points, simulated as in Mochi (its blob.s):
@  60 steps a second of Verlet motion in single-precision floating point,
@  then a few passes that pull the edges back to their length, the area
@  back to its size (the pressure inside), the shape a little towards a
@  circle, and push the points out of the walls. New here:
@    - blobs collide outline against outline (a point inside another
@      blob's polygon goes out through the nearest edge, which gives way),
@      so they pack like a liquid
@    - bounce, viscosity, stickiness between blobs, heat (warm blobs rise)
@    - the walls are the tank and thick lines (scenes), one can turn
@
@  Source files, joined in this order by tools/build.py:
@    head.s            this file: the work area
@    defs.s            generated: constants in the work area
@    common/sys.s      start, quit, settings, keys (shared)
@    main.s            the main loop, keys, presets, scenes
@    phys.s            the physics
@    draw.s            drawing
@    common/gfx.s      back buffer, text, menu and panel (shared)
@    data.s            generated: tables, presets, scenes, font
@ ============================================================================
        .equ NP, 16             @ Points around a blob
        .equ MAXB, 24           @ Blobs at most
@ A blob's record: floats
        .equ PX, 0              @ Positions now
        .equ PY, 64
        .equ OX, 128            @ Positions one step ago
        .equ OY, 192
        .equ GX, 256            @ Scratch: slope of the area
        .equ GY, 320
        .equ CNX, 384           @ Direction out of the wall touched (0, 0:
        .equ CNY, 448           @ none)
        .equ B_R, 512           @ Radius now (grows towards RW),
        .equ B_RW, 516          @ radius wanted
        .equ B_CX, 520          @ Centre
        .equ B_CY, 524
        .equ B_VX, 528          @ Mean speed (pixels per step)
        .equ B_VY, 532
        .equ B_L0, 536          @ Edge length and area wanted
        .equ B_AW, 540
        .equ B_X0, 544          @ Its bounding box
        .equ B_X1, 548
        .equ B_Y0, 552
        .equ B_Y1, 556
        .equ B_T, 560           @ Temperature 0..1
        .equ B_ALIVE, 564       @ (integers) 1 if this record is a blob
        .equ B_WAIT, 568        @ Steps before it may merge
        .equ B_SHADE, 572       @ Grey
        .equ BXY, 576           @ Outline on the screen: NP pairs of words
        .equ BSIZE, BXY + 8 * NP

@ The work area
        .equ KC, APPVARS        @ Constants (floats, see defs.s)
        .equ NKC, 27
        .equ V_G, KC + 4 * NKC @ Physics, from the parameters (floats)
        .equ V_GX, V_G + 4      @ gravity as a vector
        .equ V_GY, V_G + 8
        .equ V_KE, V_G + 12     @ edges, area, circle
        .equ V_KA, V_G + 16
        .equ V_KS, V_G + 20
        .equ V_VISC, V_G + 24
        .equ V_FRIC, V_G + 28
        .equ V_BNC, V_G + 32
        .equ V_STK, V_G + 36
        .equ V_HEAT, V_G + 40
        .equ V_KICKX, V_G + 44  @ Push given to every blob this step
        .equ V_KICKY, V_G + 48
        .equ V_BLAST, V_G + 52  @ and away from the centre
        .equ V_TMP, V_G + 56    @ 4 floats
        .equ SAVEBLK, V_G + 72  @ --- the settings
        .equ S_MAGIC, SAVEBLK
        .equ S_GRAV, SAVEBLK + 4 @ Parameters (integers, see gendata.py)
        .equ S_DIR, SAVEBLK + 8 @ Direction of gravity, in 15 degree steps
        .equ S_STIFF, SAVEBLK + 12
        .equ S_PRES, SAVEBLK + 16
        .equ S_ROUND, SAVEBLK + 20
        .equ S_VISC, SAVEBLK + 24
        .equ S_FRIC, SAVEBLK + 28
        .equ S_BNC, SAVEBLK + 32
        .equ S_STK, SAVEBLK + 36
        .equ S_HEAT, SAVEBLK + 40
        .equ S_MERGE, SAVEBLK + 44
        .equ S_SIZE, SAVEBLK + 48
        .equ S_COUNT, SAVEBLK + 52
        .equ S_STIR, SAVEBLK + 56
        .equ S_SCENE, SAVEBLK + 60
        .equ S_FACES, SAVEBLK + 64
        .equ S_PRESET, SAVEBLK + 68
        .equ S_PANEL, SAVEBLK + 72 @ Panel: 0 none, 1 one line, 2 all
        .equ SAVELEN, 76
        .equ U_BLOBS, SAVEBLK + SAVELEN @ --- Address of the blobs
        .equ U_PAUSE, U_BLOBS + 4
        .equ U_LAST, U_BLOBS + 8 @ Time of the last frame (ms)
        .equ U_ACC, U_BLOBS + 12 @ Time not yet simulated, in 1/3 ms
        .equ U_ANGLE, U_BLOBS + 16 @ The stirrer's angle (0..1023)
        .equ U_NOBS, U_BLOBS + 20 @ Thick lines of the scene
        .equ U_OLDSIZE, U_BLOBS + 24
        .equ U_OLDCNT, U_BLOBS + 28
        .equ U_NMSG, U_BLOBS + 32 @ Frames left of the message
        .equ U_MSG, U_BLOBS + 36 @ and its text (address)
        .equ U_NALIVE, U_BLOBS + 40
        .equ OBS, U_BLOBS + 44  @ x0, y0, x1, y1, radius (floats)
        .equ OSIZE, 20
        .equ MAXOBS, 8
        .equ XS, OBS + OSIZE * MAXOBS @ Crossings of a line and an outline
        .equ NXS, 12
        .equ QUAD, XS + 4 * NXS @ 4 corners (drawing a thick line)
        .equ WORK, QUAD + 36    @ (a multiple of 8)

        .equ SCRMIN, FBSZ + MAXB * BSIZE
        .equ SCRMAX, SCRMIN
        .equ FBSZ, 52 * 240
        .equ SAVEMAGIC, 0x316F6F47 @ "Goo1"
        .equ TANKH, 219         @ The tank: 400 x 219, the menu below
        .equ WAITM, 90          @ Steps before a split blob merges again
