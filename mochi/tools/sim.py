#!/usr/bin/env python3
"""The blob's physics in Python, step for step what src/blob.s does (in
float32 there): to tune the numbers and to check the game against. The
constants here go to src/data.s (tools/gendata.py).

The blob is a ring of N points, a bag of jelly. Each step (1/60 s):
  1. Verlet: each point keeps its speed (times DAMP), plus gravity, which
     points the way the world is tilted.
  2. ITER times: the edges are pulled part of the way back to their
     length (KE: soft, so the skin stretches), the area to its size (the
     pressure inside, KA), the shape a little towards a circle turned as
     the blob is turned (KS: weak, so it wobbles), and points inside the
     ground are pushed out along the distance field's slope, and so are
     the middles of long edges. An outline folded over itself is pulled
     more towards the circle.
  3. Friction: points touching the ground lose part of their sliding
     speed, so the blob rolls instead of sliding.
A jump: while the jump key is held, the blob is pulled towards a wide,
flat ellipse (squashed); when it is let go, the ground jolts and throws
the blob off it: every point gets a speed along the mean direction out of
the ground where it touches, blended with straight up against gravity.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

N = 24              # Points around the blob
ITER = 4            # Constraint passes per step
G = 0.26            # Gravity, pixels per step per step
DAMP = 0.997        # Speed kept each step
VMAX = 10.0         # Fastest a point moves in a step (pixels)
KE = 0.35           # Edges: part of the way back to their length per pass
KA = 0.5            # Area: part of the way back to its size per pass
FRIC = 0.4          # Part of the sliding speed lost at a contact
RP = 0.5            # Points keep this far out of the ground
TILTS = 12          # Tilt steps each way
TILT_MAX = 0.42     # Radians at the last tilt step (24 degrees)
JUMP_V = 5.6        # Jump speed at once,
JUMP_CHARGE = 0.06  # more per step held (squashed),
JUMP_MAX = 8.2      # up to this
JUMP_UP = 0.0       # Part of the jump straight up (the rest: off the ground)
SQUASH_X = 1.30     # Squashed (jump key held): wider and
SQUASH_Y = 0.74     # flatter, against gravity
SQUASH = SQUASH_X * SQUASH_Y  # (so the area)
KS = 0.075          # Pull towards a circle per pass
KSQ = 1.5           # (times this while squashed)
CAMK = 0.22         # Camera: part of the way to its target per step
GROW = 0.06         # Radius: part of the way to its size per step
LOOK = 10.0         # Camera looks ahead by this many steps of speed
HURT_V = 3.5        # An urchin pushes the blob away at this speed
R_MIN, R_STEP, R_MAX = 10.0, 0.9, 28.0   # (R_MIN: the radius KS is for)
RU = 6.5            # Radius of a blob of mass 1 (radius = RU sqrt(mass))
START_MASS = 2.0    # Mochi's mass at the start (in berries)
MASS_MAX = 22.0     # Mass of a blob at most
SPLIT_V = 2.0       # Speed of the pieces flying apart
HOP_V = 2.6         # Idle hop (nothing pressed for a while): speed,
HOP_SIDE = 0.45     # and how much of it sideways
DEMO_MASS = 8.0     # Mochi on the title screen
GATHER_A = 0.4      # Merge key: pull of each Mochi towards the others
GATHER_STEPS = 240  # for at most 4 s
SIZE_MAX = round((R_MAX - R_MIN) / R_STEP)


def tilt_table():
    return [(math.sin(TILT_MAX * t / TILTS), math.cos(TILT_MAX * t / TILTS))
            for t in range(-TILTS, TILTS + 1)]


class Field:
    def __init__(self, q, cell, quant):
        self.q = q
        self.gh, self.gw = q.shape
        self.cell = cell
        self.quant = quant

    def sample(self, x, y):
        """-> distance (pixels), slope x, slope y"""
        C = self.cell
        u, v = x / C, y / C
        i, j = math.floor(u), math.floor(v)
        i = min(max(i, 0), self.gw - 2)
        j = min(max(j, 0), self.gh - 2)
        fx = min(max(u - i, 0.0), 1.0)
        fy = min(max(v - j, 0.0), 1.0)
        q = self.q
        a00, a10 = q[j, i] / self.quant, q[j, i + 1] / self.quant
        a01, a11 = q[j + 1, i] / self.quant, q[j + 1, i + 1] / self.quant
        top = a00 + (a10 - a00) * fx
        bot = a01 + (a11 - a01) * fx
        d = top + (bot - top) * fy
        gx = ((a10 - a00) * (1 - fy) + (a11 - a01) * fy) / C
        gy = (bot - top) / C
        return d, gx, gy


class Blob:
    def __init__(self, field, x, y, r=R_MIN):
        self.f = field
        self.r = r
        self.unit = [(math.cos(2 * math.pi * k / N), math.sin(2 * math.pi * k / N))
                     for k in range(N)]
        self.px = [x + r * c for c, s in self.unit]
        self.py = [y + r * s for c, s in self.unit]
        self.ox, self.oy = self.px[:], self.py[:]
        self.nx, self.ny = [0.0] * N, [0.0] * N
        self.tilt = 0
        self.charge = 0
        self.air = 99            # Steps since a point touched the ground
        self.gn = (0.0, -1.0)    # Direction out of the ground last touched
        self.tab = tilt_table()

    def rest(self):
        r = self.r
        return (2 * r * math.sin(math.pi / N),
                0.5 * N * r * r * math.sin(2 * math.pi / N))

    def centre(self):
        return sum(self.px) / N, sum(self.py) / N

    def step(self, left=False, right=False, jump=False):
        # Tilt follows the keys, one step at a time
        want = (-TILTS if left else 0) + (TILTS if right else 0)
        if self.tilt < want:
            self.tilt += 1
        elif self.tilt > want:
            self.tilt -= 1
        sn, cs = self.tab[self.tilt + TILTS]
        gx, gy = G * sn, G * cs
        # The direction out of the ground, from the last contacts
        mx, my = sum(self.nx), sum(self.ny)
        ln = math.hypot(mx, my)
        if ln > 0.1:
            self.gn = (mx / ln, my / ln)
        # Jump: squash while held, thrown off the ground when let go
        jx = jy = 0.0
        if jump:
            self.charge += 1
        elif self.charge:
            if self.air < 6:
                v = min(JUMP_V + JUMP_CHARGE * self.charge, JUMP_MAX)
                dx = self.gn[0] * (1 - JUMP_UP) - sn * JUMP_UP
                dy = self.gn[1] * (1 - JUMP_UP) - cs * JUMP_UP
                ln = math.hypot(dx, dy) + 1e-6
                jx, jy = dx / ln * v, dy / ln * v
                self.air = 99
            self.charge = 0
        L0, A0 = self.rest()
        px, py, ox, oy = self.px, self.py, self.ox, self.oy
        for k in range(N):
            vx = (px[k] - ox[k]) * DAMP
            vy = (py[k] - oy[k]) * DAMP
            vx = max(-VMAX, min(VMAX, vx))
            vy = max(-VMAX, min(VMAX, vy))
            ox[k], oy[k] = px[k] - jx, py[k] - jy
            px[k] += vx + gx
            py[k] += vy + gy
            self.nx[k] = self.ny[k] = 0.0
        # Squashed: the ellipse is wide across gravity, flat along it
        if self.charge:
            sqa, sqb = SQUASH_X, SQUASH_Y
        else:
            sqa = sqb = 1.0
        for pas in range(ITER):
            for k in range(N):              # Edges
                m = (k + 1) % N
                dx, dy = px[m] - px[k], py[m] - py[k]
                ln = math.sqrt(dx * dx + dy * dy) + 1e-6
                c = (ln - L0) / ln * 0.5 * KE
                px[k] += dx * c
                py[k] += dy * c
                px[m] -= dx * c
                py[m] -= dy * c
            A = 0.0                         # Area
            for k in range(N):
                m = (k + 1) % N
                A += px[k] * py[m] - px[m] * py[k]
            A *= 0.5
            s = 0.0
            g = []
            for k in range(N):
                a, b = (k - 1) % N, (k + 1) % N
                ux, uy = 0.5 * (py[b] - py[a]), 0.5 * (px[a] - px[b])
                g.append((ux, uy))
                s += ux * ux + uy * uy
            lam = (A0 * (SQUASH if self.charge else 1.0) - A) / (s + 1e-6) * KA
            for k in range(N):
                px[k] += lam * g[k][0]
                py[k] += lam * g[k][1]
            # Shape: towards a circle (an ellipse while squashed, its axes
            # along and across gravity), turned as the blob is turned
            cx, cy = sum(px) / N, sum(py) / N
            c = s_ = 0.0
            lx, ly = px[-1] - cx, py[-1] - cy
            folded = False      # A point behind the one before?
            for k in range(N):
                qx, qy = self.unit[k]
                rx, ry = px[k] - cx, py[k] - cy
                folded = folded or lx * ry - ly * rx < 0
                lx, ly = rx, ry
                c += rx * qx + ry * qy
                s_ += qx * ry - qy * rx
            ln = math.sqrt(c * c + s_ * s_) + 1e-9
            c, s_ = c / ln * self.r, s_ / ln * self.r
            ks = KS * (R_MIN / self.r) ** 2 * (KSQ if self.charge else 1.0)
            if folded:
                ks = max(ks, 2 * KS)
            an, bn = -self.gn[0], -self.gn[1]   # into the ground
            for k in range(N):
                qx, qy = self.unit[k]
                ox_, oy_ = c * qx - s_ * qy, s_ * qx + c * qy
                # stretch along gravity (sn, cs) by sqb, across by sqa
                a = ox_ * bn - oy_ * an        # across the ground's normal
                b = ox_ * an + oy_ * bn        # along it
                a *= sqa
                b *= sqb
                gx_ = cx + a * bn + b * an
                gy_ = cy - a * an + b * bn
                px[k] += (gx_ - px[k]) * ks
                py[k] += (gy_ - py[k]) * ks
            for k in range(N):              # Ground
                d, nx, ny = self.f.sample(px[k], py[k])
                if d < RP:
                    ln = math.sqrt(nx * nx + ny * ny)
                    if ln < 1e-4:
                        nx, ny, ln = 0.0, -1.0, 1.0
                    nx, ny, out = nx / ln, ny / ln, RP - d
                    x, y = cx - px[k], cy - py[k]
                    if nx * x + ny * y < -4:    # Past the middle of a thin
                        ln = math.hypot(x, y)   # ledge: back to the centre
                        nx, ny, out = x / ln, y / ln, 4.0
                    px[k] += nx * out
                    py[k] += ny * out
                    self.nx[k], self.ny[k] = nx, ny
            for k in range(-1, N - 1) if pas % 2 else ():   # Edges' middles
                m = k + 1
                if (px[m] - px[k]) ** 2 + (py[m] - py[k]) ** 2 <= 16:
                    continue
                d, nx, ny = self.f.sample((px[k] + px[m]) / 2, (py[k] + py[m]) / 2)
                if d >= RP:
                    continue
                out = min(RP - d, 2.0)
                nx, ny = py[k] - py[m], px[m] - px[k]   # Into the blob
                ln = math.sqrt(nx * nx + ny * ny)
                nx, ny = nx / ln, ny / ln
                for n in (k, m):
                    px[n] += nx * out
                    py[n] += ny * out
                    if self.nx[n] == 0 and self.ny[n] == 0:
                        self.nx[n], self.ny[n] = nx, ny
        touched = False
        for k in range(N):                  # Friction
            nx, ny = self.nx[k], self.ny[k]
            if nx == 0 and ny == 0:
                continue
            touched = True
            vx, vy = px[k] - ox[k], py[k] - oy[k]
            vn = vx * nx + vy * ny
            tx, ty = vx - vn * nx, vy - vn * ny
            ox[k] += tx * FRIC
            oy[k] += ty * FRIC
        self.air = 0 if touched else min(self.air + 1, 99)

    def area(self):
        A = 0.0
        for k in range(N):
            m = (k + 1) % N
            A += self.px[k] * self.py[m] - self.px[m] * self.py[k]
        return 0.5 * A

    def aspect(self):
        """width / height on the screen (along and across gravity, for
        no tilt)"""
        return (max(self.px) - min(self.px)) / (max(self.py) - min(self.py))
