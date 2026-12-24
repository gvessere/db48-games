@ ============================================================================
@  Fractal for DB48x / DB50x
@  Fly through the Mandelbrot set, its Julia sets and three relatives, down
@  to a magnification of a million millions, in native ARM code.
@ ============================================================================
@  Coordinates are 64-bit fixed point, 4 bits before the point and 60 after
@  (Q4.60): two words, the low one first. The view is its centre (S_X,
@  S_Y) and a zoom Z: a pixel is 2^-7 / 2^(Z / 2) wide (x 3/4 of the one
@  before when Z is odd). Up to Z = FASTZ the iteration runs on 32-bit
@  numbers (Q4.28, the high words, about 26 cycles a turn), beyond on 64
@  bits (about 90). See point.s.
@
@  The picture is made in four passes, a point every 8, 4, 2 and then 1
@  pixels, each shown as a square of its grey, so something shows at once
@  and any key can interrupt it. Moving by 32 pixels keeps what is already
@  computed and only works out the new strip. The picture has its own
@  buffer (U_IMG); the back buffer is that plus the text over it.
@
@  Source files, joined in this order by tools/build.py: head.s, defs.s
@  (generated), common/sys.s, main.s, point.s, common/gfx.s, data.s
@  (generated).
@ ============================================================================
        .equ IMGH, 216          @ Lines of the picture
        .equ FASTZ, 32          @ Last zoom done in 32 bits
        .equ MAXZ, 80           @ Deepest zoom
        .equ SAVEBLK, APPVARS   @ --- the settings
        .equ S_MAGIC, SAVEBLK
        .equ S_KIND, SAVEBLK + 4 @ 0 Mandelbrot, 1 Burning Ship, 2 Tricorn,
        .equ S_JULIA, SAVEBLK + 8 @ 3 Celtic; 1: the Julia set of S_CX, S_CY
        .equ S_SHADE, SAVEBLK + 12 @ 0 smooth, 1 bands, 2 lines
        .equ S_CONT, SAVEBLK + 16 @ How often the greys come back
        .equ S_DETAIL, SAVEBLK + 20 @ Iterations
        .equ S_INSIDE, SAVEBLK + 24 @ The set itself: 0 black, 1 white
        .equ S_Z, SAVEBLK + 28
        .equ S_X, SAVEBLK + 32  @ (two words each)
        .equ S_Y, SAVEBLK + 40
        .equ S_CX, SAVEBLK + 48
        .equ S_CY, SAVEBLK + 56
        .equ S_MX, SAVEBLK + 64 @ The view left for a Julia set
        .equ S_MY, SAVEBLK + 72
        .equ S_MZ, SAVEBLK + 80
        .equ S_PLACE, SAVEBLK + 84
        .equ S_PANEL, SAVEBLK + 88
        .equ S_INFO, SAVEBLK + 92 @ 0 nothing, 1 where we are, 2 + a cross
        .equ SAVELEN, 96
        .equ U_IMG, SAVEBLK + SAVELEN @ ---
        .equ U_MAXIT, U_IMG + 4
        .equ U_X0, U_IMG + 8    @ Part of the picture to work out: x, y
        .equ U_Y0, U_IMG + 12
        .equ U_X1, U_IMG + 16
        .equ U_Y1, U_IMG + 20
        .equ U_STEP, U_IMG + 24 @ Pass: 8, 4, 2, 1; 0 when it is done
        .equ U_ROW, U_IMG + 28  @ and line in it
        .equ U_SHOWN, U_IMG + 32 @ When it was last shown
        .equ U_NIT, U_IMG + 36  @ Iterations of the last point
        .equ U_PX, U_IMG + 40   @ The point (two words each)
        .equ U_PY, U_IMG + 48
        .equ U_DX, U_IMG + 56   @ One pixel
        .equ U_SX, U_IMG + 64   @ One pass step
        .equ U_KX, U_IMG + 72   @ Iteration: z's start and c, for 64 bits
        .equ U_KY, U_IMG + 80
        .equ U_NMSG, U_IMG + 88
        .equ U_MSG, U_IMG + 92
        .equ U_PASSES, U_IMG + 96 @ Pictures finished (for testing)
        .equ WORK, U_IMG + 104
        .equ SCRMIN, 12480 + 52 * IMGH
        .equ SCRMAX, SCRMIN
        .equ SAVEMAGIC, 0x31637246 @ "Frc1"
