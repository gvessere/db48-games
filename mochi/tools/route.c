/* The physics of one Mochi, operation for operation what src/play.s and
   src/blob.s do (single precision, vmla = two roundings: compile with
   -ffp-contract=off), and a search for a way through a level (see
   route.py). */
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define NP 24
typedef struct {
    float px[NP], py[NP], ox[NP], oy[NP], nx[NP], ny[NP];
    float r, cx, cy, vx, vy, jx, jy, gnx, gny, mass, sn, cs;
    int32_t air, tilt, charge, idle, event; /* event: 1 flower, 2 urchin */
    uint32_t taken[8];
} S;
static const float *K, *TT, *U;
static const uint16_t *fmap, *obj;
static const int8_t *blk;
static int GW, GH, LW, NOBJ;
enum { G, DAMP, VMAX, KE, KA, FRIC, RP, KS, JUMPV, JUMPC, JUMPMAX, SQUASH, RMIN, RSTEP, LFAC,
       AFAC, INVQ, INVC, HALF, ONE, EPS, CAMK, GROW, KSQ, LOOK, HURTV, K16, ZERO, SQX, SQY,
       JUMPUP, K4096, RU };

void setup(const float *k, const float *tt, const float *u, const uint16_t *m, const int8_t *b,
           const uint16_t *o, int gw, int gh, int lw, int nobj)
{ K = k; TT = tt; U = u; fmap = m; blk = b; obj = o; GW = gw; GH = gh; LW = lw; NOBJ = nobj; }
int state_size(void) { return sizeof(S); }

static int sample(int i, int j)
{ return blk[(fmap[(j >> 2) * GW + (i >> 3)] & 0x7FFF) * 32 + (j & 3) * 8 + (i & 7)]; }

static float field(float x, float y, float *gx, float *gy)
{
    float c = K[INVC];
    x *= c; y *= c;
    int i = (int)x, j = (int)y, m = (LW >> 3) - 1;
    if (i > m) i = m;
    if (i < 0) i = 0;
    if (j > GH - 2) j = GH - 2;
    if (j < 0) j = 0;
    x -= i; y -= j;
    if (x < 0) x = 0;
    if (x > 1) x = 1;
    if (y < 0) y = 0;
    if (y > 1) y = 1;
    float a = sample(i, j), b = sample(i + 1, j), d = sample(i, j + 1), e = sample(i + 1, j + 1);
    b -= a; e -= d;
    float t = b * x, u = e * x;
    a += t; d += u;
    float s = e - b;
    t = s * y; b += t;
    d -= a;
    t = d * y; a += t;
    s = K[INVQ];
    float s2 = s * c;
    *gx = b * s2; *gy = d * s2;
    return a * s;
}

static void unit(float *x, float *y)
{
    float a = *x * *x, b = *y * *y;
    a += b; a = sqrtf(a); a += K[EPS];
    *x /= a; *y /= a;
}

static void centre(const S *s, float *cx, float *cy)
{
    float a = 0, b = 0;
    for (int k = 0; k < NP; k++) { a += s->px[k]; b += s->py[k]; }
    *cx = a / (float)NP; *cy = b / (float)NP;
}

static void edges(S *s, float l0)
{
    for (int k = 0; k < NP; k++) {
        int m = k + 1 == NP ? 0 : k + 1;
        float dx = s->px[m] - s->px[k], dy = s->py[m] - s->py[k];
        float l = dx * dx, t = dy * dy;
        l += t; l = sqrtf(l); l += K[EPS];
        float c = l - l0;
        c /= l; c *= K[KE];
        dx *= c; dy *= c;
        s->px[k] += dx; s->py[k] += dy; s->px[m] -= dx; s->py[m] -= dy;
    }
}

static void area(S *s, float aw)
{
    float A = 0, q = 0, gx[NP], gy[NP], t;
    for (int k = 0; k < NP; k++) {
        int m = k + 1 == NP ? 0 : k + 1, l = k ? k - 1 : NP - 1;
        t = s->px[k] * s->py[m]; A += t;
        t = s->px[m] * s->py[k]; A -= t;
        t = s->py[m] - s->py[l]; gx[k] = t * K[HALF];
        t = s->px[l] - s->px[m]; gy[k] = t * K[HALF];
        t = gx[k] * gx[k]; q += t;
        t = gy[k] * gy[k]; q += t;
    }
    A *= K[HALF];
    t = aw - A; q += K[EPS];
    t /= q; t *= K[KA];
    for (int k = 0; k < NP; k++) {
        float a = t * gx[k], b = t * gy[k];
        s->px[k] += a; s->py[k] += b;
    }
}

static void shape(S *s, float *mx, float *my)
{
    float cx, cy, c = 0, d = 0, t;
    centre(s, &cx, &cy);
    *mx = cx; *my = cy;
    float lx = s->px[NP - 1] - cx, ly = s->py[NP - 1] - cy;
    int fold = 0;
    for (int k = 0; k < NP; k++) {
        float x = s->px[k] - cx, y = s->py[k] - cy, qx = U[2 * k], qy = U[2 * k + 1];
        t = x * qx; c += t;
        t = y * qy; c += t;
        t = qx * y; d += t;
        t = qy * x; d -= t;
        float f = lx * y;
        t = ly * x; f -= t;
        if (f < 0) fold = 1;
        lx = x; ly = y;
    }
    float n = c * c;
    t = d * d; n += t;
    n = sqrtf(n); n += K[EPS];
    n = s->r / n;
    c *= n; d *= n;
    float pull = K[KS], sa = K[ONE], sb = K[ONE];
    if (s->charge) { pull = K[KSQ]; sa = K[SQX]; sb = K[SQY]; }
    t = K[RMIN] / s->r; t *= t; pull *= t;
    if (fold) { t = K[KS] + K[KS]; if (pull < t) pull = t; }
    float ax = -s->gnx, ay = -s->gny;
    for (int k = 0; k < NP; k++) {
        float qx = U[2 * k], qy = U[2 * k + 1], x, y, a, b;
        x = c * qx; t = d * qy; x -= t;
        y = d * qx; t = c * qy; y += t;
        a = x * ay; t = y * ax; a -= t;
        b = x * ax; t = y * ay; b += t;
        a *= sa; b *= sb;
        x = a * ay; t = b * ax; x += t; x += cx;
        y = b * ay; t = a * ax; y -= t; y += cy;
        x -= s->px[k]; y -= s->py[k];
        t = x * pull; s->px[k] += t;
        t = y * pull; s->py[k] += t;
    }
}

static void ground(S *s, float cx, float cy)
{
    for (int k = 0; k < NP; k++) {
        float gx, gy, d = field(s->px[k], s->py[k], &gx, &gy), t;
        if (d >= K[RP]) continue;
        float n = gx * gx;
        t = gy * gy; n += t; n = sqrtf(n);
        if (!(n > K[EPS])) { gx = 0; gy = -1; n = 1; }
        gx /= n; gy /= n;
        d = K[RP] - d;
        float x = cx - s->px[k], y = cy - s->py[k], v = gx * x;
        t = gy * y; v += t; v += 4;
        if (v < 0) {                    /* Past the middle of a thin ledge */
            v = x * x; t = y * y; v += t; v = sqrtf(v);
            gx = x / v; gy = y / v; d = 4;
        }
        t = gx * d; s->px[k] += t;
        t = gy * d; s->py[k] += t;
        s->nx[k] = gx; s->ny[k] = gy;
    }
}

static void spans(S *s)
{
    for (int k = NP - 1, m = 0; m < NP; k = m++) {
        float ex = s->px[m] - s->px[k], ey = s->py[m] - s->py[k], l = ex * ex, t = ey * ey, gx, gy;
        l += t;
        if (l <= K[K16]) continue;
        float x = s->px[k] + s->px[m], y = s->py[k] + s->py[m];
        x *= K[HALF]; y *= K[HALF];
        float o = K[RP] - field(x, y, &gx, &gy);
        if (o <= 0) continue;
        if (o > 2) o = 2;
        x = s->py[k] - s->py[m]; y = s->px[m] - s->px[k];
        l = x * x; t = y * y; l += t; l = sqrtf(l);
        x /= l; y /= l;
        for (int e = 0; e < 2; e++) {
            int i = e ? m : k;
            t = x * o; s->px[i] += t;
            t = y * o; s->py[i] += t;
            if (s->nx[i] == 0 && s->ny[i] == 0) { s->nx[i] = x; s->ny[i] = y; }
        }
    }
}

static int on_ice(float x, float y)
{
    int i = (int)x >> 6, j = (int)y >> 5;
    if (j > (GH - 1) >> 2) j = (GH - 1) >> 2;
    if (j < 0) j = 0;
    return fmap[j * GW + i] >> 15;
}

static void friction(S *s)
{
    float ice = K[FRIC] / K[K16];
    ice /= K[K16];
    int hit = 0;
    for (int k = 0; k < NP; k++) {
        float nx = s->nx[k], ny = s->ny[k], t;
        if (nx == 0 && ny == 0) continue;
        hit = 1;
        float vx = s->px[k] - s->ox[k], vy = s->py[k] - s->oy[k], v = vx * nx;
        t = vy * ny; v += t;
        t = v * nx; vx -= t;
        t = v * ny; vy -= t;
        float f = on_ice(s->px[k], s->py[k]) ? ice : K[FRIC];
        t = vx * f; s->ox[k] += t;
        t = vy * f; s->oy[k] += t;
    }
    s->air = hit ? 0 : s->air + 1 > 99 ? 99 : s->air + 1;
}

/* One step; keys: 1 left, 2 right, 4 jump */
void mochi_step(S *s, int keys)
{
    float t;
    int want = 0;
    if ((keys & 3) == 3) keys = 4;
    if (keys & 1) want -= 12;
    if (keys & 2) want += 12;
    if (s->tilt < want) s->tilt++;
    else if (s->tilt > want) s->tilt--;
    float a = 0, b = 0;
    for (int k = 0; k < NP; k++) { a += s->nx[k]; b += s->ny[k]; }
    float n = a * a;
    t = b * b; n += t;
    if (!(n < K[HALF] * K[HALF])) { unit(&a, &b); s->gnx = a; s->gny = b; }
    s->sn = TT[2 * (s->tilt + 12)]; s->cs = TT[2 * (s->tilt + 12) + 1];
    if (keys & 4) { if (s->charge < 255) s->charge++; }
    else if (s->charge) {
        float v = K[JUMPV], h = s->charge;
        t = h * K[JUMPC]; v += t;
        if (v > K[JUMPMAX]) v = K[JUMPMAX];
        s->charge = 0;
        if (s->air < 6) {
            float x = s->gnx, y = s->gny, u = K[ONE] - K[JUMPUP];
            x *= u; y *= u;
            t = s->sn * K[JUMPUP]; x -= t;
            t = s->cs * K[JUMPUP]; y -= t;
            unit(&x, &y);
            s->jx = x * v; s->jy = y * v;
            s->air = 99;
        }
    }
    s->idle = keys || s->charge ? 0 : s->idle + 1;
    /* blob_step */
    t = sqrtf(s->mass); t *= K[RU]; t -= s->r; t *= K[GROW]; s->r += t;
    float l0 = s->r * K[LFAC], aw = s->r * s->r;
    aw *= K[AFAC];
    if (s->charge) aw *= K[SQUASH];
    float gx = K[G] * s->sn, gy = K[G] * s->cs, jx = s->jx, jy = s->jy;
    s->jx = s->jy = 0;
    for (int k = 0; k < NP; k++) {
        float x = s->px[k], y = s->py[k], vx = x - s->ox[k], vy = y - s->oy[k], m = K[VMAX];
        vx *= K[DAMP]; vy *= K[DAMP];
        if (vx > m) vx = m;
        if (vx < -m) vx = -m;
        if (vy > m) vy = m;
        if (vy < -m) vy = -m;
        s->ox[k] = x - jx; s->oy[k] = y - jy;
        x += vx; x += gx; y += vy; y += gy;
        s->px[k] = x; s->py[k] = y;
        s->nx[k] = s->ny[k] = 0;
    }
    for (int p = 4; p; p--) {
        edges(s, l0); area(s, aw); shape(s, &a, &b); ground(s, a, b);
        if (p & 1) spans(s);
    }
    friction(s);
    centre(s, &s->cx, &s->cy);
    a = b = 0;
    for (int k = 0; k < NP; k++) {
        t = s->px[k] - s->ox[k]; a += t;
        t = s->py[k] - s->oy[k]; b += t;
    }
    s->vx = a / (float)NP; s->vy = b / (float)NP;
    /* objects */
    float r = s->r;
    static const int near[6] = {0, 9, 12, 12, 16, 8};
    for (int i = 0; i < NOBJ; i++) {
        const uint16_t *o = obj + 4 * i;
        float x = o[1], y = o[2], q = near[o[0]];
        x -= s->cx;
        if (x > 60 || x < -60) continue;
        y -= s->cy;
        n = x * x; t = y * y; n += t;
        q += r; q *= q;
        if (n >= q) continue;
        if (o[0] == 1 && !(s->taken[i >> 5] >> (i & 31) & 1)) {
            s->taken[i >> 5] |= 1u << (i & 31);
            s->mass += 1;
            if (s->mass > 22) s->mass = 22;
        }
        else if (o[0] == 2) s->event = 2;
        else if (o[0] == 4) { if (!s->event) s->event = 1; }
        else if (o[0] == 5 && !(s->vy < -1)) { s->jy = -(s->vy + 9.5f); s->air = 99; }
    }
}
void mochi_steps(S *s, const uint8_t *keys, int n) { for (int i = 0; i < n; i++) mochi_step(s, keys[i]); }

/* ---- The search: an archive of places reached (cells of CELL pixels,
   by direction of motion), each with the quickest state found there; a
   place is picked, near the front most often, some keys are tried from
   it, and the new places it leads to are kept. */
typedef struct { S s; int parent, t, visits, dist; uint8_t keys[96]; int n; } N;
static N *node;
static int nnode;
static uint64_t rs = 88172645463325252ull;
static uint32_t rnd(void) { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return rs >> 16; }
#define CELL 24
#define NOISE 48

/* dist: for each cell of 8 pixels, steps to the flower (-1: ground);
   -> number of keys of the way found (in out), 0 if none; far: the least
   distance reached; idea of the effort: *tries. With target >= 0, getting
   that near is enough. */
int mochi_search(const S *start, const int32_t *dist, int dw, int dh, int maxtries, int maxnode,
           int margin, uint8_t *out, int maxout, int *far, int *tries, float *farxy, uint32_t seed, int target)
{
    int cw = dw * 8 / CELL + 1, ch = dh * 8 / CELL + 1, best = -1;
    int32_t *cell = malloc(sizeof(int32_t) * cw * ch * 4);
    memset(cell, -1, sizeof(int32_t) * cw * ch * 4);
    node = malloc(sizeof(N) * (size_t)maxnode);
    rs = 88172645463325252ull + seed * 7919ull;
    node[0].s = *start; node[0].parent = -1; node[0].t = 0; node[0].visits = 0; node[0].n = 0;
    node[0].dist = 1 << 30;
    nnode = 1; *far = 1 << 30;
    int end = 0, bestt = 1 << 30, tr;
    for (tr = 0; tr < maxtries && nnode < maxnode; tr++) {
        /* Pick: the best of a few, by distance (or, 1 time in 4, by visits) */
        int p = -1, mode = rnd() % 4;
        for (int q = 0; q < 12; q++) {
            int c = nnode > 4000 && rnd() % 3 ? nnode - 1 - rnd() % 4000 : rnd() % nnode;
            if (p < 0) { p = c; continue; }
            float a = node[c].dist + 25.f * node[c].visits, b = node[p].dist + 25.f * node[p].visits;
            if (mode == 0 ? node[c].visits < node[p].visits : a < b) p = c;
        }
        node[p].visits++;
        S s = node[p].s;
        uint8_t keys[96];
        int n = 0, len = 24 + rnd() % 72;
        while (n < len) {
            int k = rnd() % 8, m = 6 + rnd() % 30;
            k = k < 4 ? 2 : k < 6 ? 1 : 0;
            if (rnd() % 3 == 0) {               /* A jump, then on */
                k |= 4;
                m = 4 + rnd() % 44;
            }
            while (m-- && n < 96) {
                keys[n] = (k & 3) | (k & 4);
                mochi_step(&s, keys[n++]);
                if (s.event || s.idle > 90) goto stop;
                if (n % 12 == 0 && n >= 12) {
                    int x = (int)s.cx, y = (int)s.cy, cx = x / 8, cy = y / 8;
                    if (cx < 0 || cy < 0 || cx >= dw || cy >= dh) goto stop;
                    int d = dist[cy * dw + cx];
                    if (d < 0) continue;
                    if (d <= target) { s.event = 1; goto stop; }
                    int id = ((y / CELL) * cw + x / CELL) * 4 + (s.vx > 1 ? 2 : s.vx < -1 ? 1 : 0) + (s.charge ? 0 : 0);
                    int t = node[p].t + n, o = cell[id];
                    if ((o < 0 || t + 6 < node[o].t) && nnode < maxnode && t < maxout) {
                        N *z = &node[nnode];
                        z->s = s; z->parent = p; z->t = t; z->visits = 0; z->dist = d; z->n = n;
                        memcpy(z->keys, keys, n);
                        cell[id] = nnode++;
                        if (d < *far) { *far = d; farxy[0] = s.cx; farxy[1] = s.cy; }
                    }
                }
            }
        }
stop:
        if (s.event == 1 && node[p].t + n < bestt) {
            bestt = node[p].t + n; best = p;
            memcpy(out, keys, n);
            end = n;
            if (margin-- <= 0) break;
        }
    }
    *tries = tr;
    int total = 0;
    if (best >= 0 && bestt <= maxout) {
        memmove(out + node[best].t, out, end);
        for (int p = best; p > 0; p = node[p].parent)
            memcpy(out + node[p].t - node[p].n, node[p].keys, node[p].n);
        total = bestt;
    }
    free(cell); free(node);
    return total;
}
