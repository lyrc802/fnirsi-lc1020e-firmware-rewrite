/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_clips.c - the Short and Open of the leads in use (Kelvin clips, probes, socket: "clips" below), measured by the engine
 * (notes: clips-calibration.md, calibration-flow.md). A state of amp.s (AM_ST = AS_CLIP), so stop, stall, leaving the screen
 * and the settings are handled as for the resistors.
 *   Open:  one point a frequency, 1.1 V, range 100 kohm, the largest current gain the spikes of the generator's steps allow;
 *          then 50, 70, 100 kHz in range 10 kohm (the range's own delay; what the two ranges differ by is the cable, nk_cable)
 *   Short: one point a gain c6 0..4 from 10 kHz on, below that the gain does not matter; range 100 ohm; each gain filled as
 *          far as autorange would (1750 counts), at 1.1 V at most; then 70, 100 kHz in range 1 kohm (its delay)
 *   Both, last: the gain steps at 1 kHz (eng.h ne_gstep): the clips shorted set the current, open the voltage, so two gains
 *          at the same drive tell the step between them, size and angle, without any part (the generator and the converters
 *          start in the same phase every time); low - high - low takes a drift out
 *   Short of the socket, then: V gain 5 at three levels, 20 Hz .. 11 kHz, and the V gains 4, 6, 7 at 9 kHz: what the meter
 *          adds to V by itself (eng_path.c)
 *   Open of the socket, then: the V gains 0 .. 4 at 30, 50, 70, 100 kHz, all at one drive and one current gain: what goes with
 *          the V gain beside the part (eng_path.c struct ne_side)
 * What is kept is V / I as measured, with its cell and amplitudes: nothing corrected, so new gains do not make it stale. */
#include "eng.h"

#ifndef NE_HOST
#define NK_FRAMES       8U              /* 0.1 s each: at least so many */
#define NK_MS           15000U          /* a point takes at most so long */
#define NK_LONG         5000U           /* and is kept after so long, however steady */
#define NK_SE_OPEN      1.5e-4f         /* steady enough: relative (0.0005 pF of 3.5); */
#define NK_SE_OLOW      1.0e-3f         /*   below 1 kHz */
#define NK_SHORT_MAX    5.0f            /* ohm: anything above is no Short, */
#define NK_OPEN_MIN     1e7f            /*   anything below at 20 Hz no Open */
#define NK_CUT          64U             /* counts from a rail: the amplifier cuts off (eng_isr.c NE_CUT) */
#define NK_LOW          2U              /* Short: the first so many frequencies at gain 0 only */
#define NK_GAINS        5U
#define NK_OX_GAIN      4U              /* Open in range 10 kohm: c6 from here down (the seven resistors tell its gain there) */
#define NK_SX_SE        1e-4f           /* Short in range 1 kohm: steady enough, ohm */
#define NK_LEVEL        1.1f            /* V */
#define NK_FILL         1750.0f         /* counts */
#define NK_STEP_N       5U              /* a gain step: frames a turn, */
#define NK_STEP_MS      3000U           /*   and so long at most, then it counts as not measured */

void amp_clip_start(void);              /* amp.s: settings recorded, AM_ST = AS_CLIP */
void amp_clip_end(uint32_t why);
struct ne_cf clip_gain(uint32_t c5, uint32_t c, uint32_t f);    /* clips.s: the correction of a cell; 0 0 = none */
const void *clip_page(uint32_t page);
uint32_t clip_write(uint32_t page, const void *x, uint32_t bytes);
uint32_t clip_crc(const void *x, uint32_t bytes);
struct ne_cf clip_gain_at(uint32_t c5, uint32_t c, uint32_t f, float v, float i);       /* eng_cal.c: the same with the curves */
struct ne_cf ne_exp(struct ne_cf x);    /* eng_cal.c */
struct ne_cf gc_lnl(uint32_t hz, uint32_t codes, float v, float i);
uint32_t clip_set(void);                /* the leads in use: 0 = Kelvin clips, 1 = probes, 2 = socket */

static const uint32_t nk_open[13] = { 20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000, 50000, 69231, 100000 };
static const float nk_se[NK_GAINS] = { 2e-5f, 2e-5f, 3e-5f, 5e-5f, 8e-5f };     /* Short, by gain, ohm: the leads move more */
static const uint32_t nk_short[8] = { 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000 };

/* the points for ne_path_fit: frequencies and levels at V gain 5, then the other V gains at 9 kHz */
static const uint16_t nk_xf[6] = { 20, 100, 1000, 7000, 9000, 11000 };
static const float nk_xl[3] = { 0.1f, 0.35f, 1.1f };
static const uint8_t nk_xg[3] = { 4, 6, 7 };
#define NK_X5           18U
#define NK_X_SE         0.01f           /* counts */
#define NK_X_LEFT       4.0f            /* more is left of the fit: something else than this form, nothing is corrected */
static const uint32_t nk_yf[NE_SIDE_NF] = { 30000, 50000, 69231, 100000 };      /* the points for ne_side_fit */
#define NK_YO           6U              /* where the Open itself has the first of them */
#define NK_Y_LEVEL      0.06f           /* V: gain 4 has 1700 counts */
#define NK_Y_C6         7U
#define NK_Y_MID        500.0f          /* counts that every current gain's curve knows */
#define NK_LEAK         5e-3f           /* the leak at 100 kHz: more cannot be */
#define NK_K_MIN        1e-3f           /* x at 100 kHz, range 100 kohm: a cable that does less is none */
#define NK_NONE         0xFFU           /* ne_clips.xn */

_Static_assert(__builtin_offsetof(struct ne_side, hold) == SD_HOLD && sizeof(struct ne_side) <= SIDE_SIZE, "ne_side");
_Static_assert(NE_CLIP_NX == NK_X5 + 2U * sizeof nk_xg, "ne_path's points");
_Static_assert(sizeof(struct ne_clip) == 40 && sizeof(struct ne_clips) <= 0x800 && sizeof(struct ne_cliprec) <= 0x800, "ne_clips");
_Static_assert(sizeof nk_open / 4U == NE_CLIP_NO && NK_LOW + (sizeof nk_short / 4U - NK_LOW) * NK_GAINS == NE_CLIP_NSX, "points");
_Static_assert(sizeof(struct ne_clippt) == 20, "ne_clippt: a hole in the layout");
_Static_assert(sizeof ((struct ne_clips *)0)->st / sizeof(struct ne_gstep) == NE_CLIP_STEPS, "steps");

/* nk_go - the point as it stands: cell and level locked, everything of before dropped. */
static void nk_go(struct ne_clips *k)
{
    const struct ne_clip *p = &k->p[k->n];
    union { float f; uint32_t u; } l = { p->level };

    NE_W(V_FREQ) = p->f;
    NE_W(OWN_GC + GC_LOCK) = p->c5 | (uint32_t)p->c6 << 8 | (uint32_t)p->c8 << 16 | LOCK_ON;
    NE_W(OWN_GC + GC_DAMP) = l.u;
    meas_restart_dac();
    ne_point();
    k->t = NE_TICK;
}

static void nk_put(struct ne_clip *p, uint32_t f, uint32_t c5, uint32_t c6, uint32_t c8, float level)
{
    p->f = f;
    p->c5 = (uint8_t)c5;
    p->c6 = (uint8_t)c6;
    p->c8 = (uint8_t)c8;
    p->pad = 0;
    p->level = level;
}

/* nk_next - the point after the last one kept; 0 = there is none. */
static int nk_next(struct ne_clips *k)
{
    struct ne_clip *p = &k->p[k->n];
    uint32_t j = k->n, g = 0;
    float full;

    if (k->open) {
        if (j >= NE_CLIP_NO)
            return 0;
        nk_put(p, nk_open[j], 0, j == NE_CLIP_NOX ? NK_OX_GAIN : j ? k->p[j - 1U].c6 : 7U, j < NE_CLIP_NOX ? 3 : 2, NK_LEVEL);
        return 1;
    }
    if (j >= NE_CLIP_NSX) {                              /* range 1 kohm: ten times the counts */
        if (j >= NE_CLIP_NS)
            return 0;
        full = k->full > 0.0f ? k->full * 0.1f : 0.1f;
        nk_put(p, nk_short[j - NE_CLIP_NSX + 6U], 7, 0, 1, full < NK_LEVEL ? full : NK_LEVEL);
        return 1;
    }
    if (j >= NK_LOW) {
        g = (j - NK_LOW) % NK_GAINS;
        j = NK_LOW + (j - NK_LOW) / NK_GAINS;
    }
    if (k->n == 1U && p[-1].ai > 0.0f && !k->full)       /* the first point tells how much current a volt gives */
        k->full = p[-1].level * NK_FILL / p[-1].ai;
    full = k->full > 0.0f ? k->full / (float)(1U << g) : NK_LEVEL;
    nk_put(p, nk_short[j], 7, g, 0, full < NK_LEVEL ? full : NK_LEVEL);
    return 1;
}

/* ---- the gain steps ---- */

/* nk_step_put - the next turn of the gain steps goes to p[n]; 0 = all done. */
static int nk_step_put(struct ne_clips *k)
{
    static const float full[3] = { 1700.0f, 1100.0f, 700.0f };
    const struct ne_clip *b = &k->p[k->open ? 3U : 1U];         /* the 1 kHz point tells how many counts a volt gives */
    const float a = k->open ? b->av / (float)(1U << b->c5) : b->ai / (float)(1U << b->c6);
    const int hf = k->sn >= NE_CLIP_STEPS1;
    uint32_t g = hf ? k->sn - NE_CLIP_STEPS1 : k->sn / 3U;
    float level;

    if (k->sn >= NE_CLIP_STEPS || !(a > 0.0f))
        return 0;
    level = full[hf ? 1U : k->sn % 3U] * b->level / (a * (float)(2U << g));
    g += k->sub == 1U;
    nk_put(&k->p[k->n], hf ? 10000 : 1000, k->open ? g : 0U, k->open ? 0U : g, k->open ? 3U : 0U, level < NK_LEVEL ? level : NK_LEVEL);
    return 1;
}

static float nk_abs(struct ne_cf a)
{
    return __builtin_sqrtf(a.r * a.r + a.i * a.i);
}

/* nk_sig - V (Open) or I (Short) over the last NK_STEP_N frames of the point as set, counts; 0 0 = not there yet. */
static struct ne_cf nk_sig(const struct ne_clips *k)
{
    const struct ne_clip *p = &k->p[k->n];
    const struct ne_eng *e = NE;
    const struct ne_core *c = &e->core;
    const union { float f; uint32_t u; } l = { p->level };
    struct ne_cf a = { 0.0f, 0.0f };

    if (!e->m.own || c->state != (uint16_t)e->state || c->codes != (p->c5 | p->c6 << 3 | p->c8 << 6) || e->m.drive != l.u ||
        !c->ready || c->nl < NK_STEP_N || (int32_t)(c->last[c->nl - NK_STEP_N].tick - 100U - c->gate) < 0)
        return a;
    for (uint32_t j = c->nl - NK_STEP_N; j < c->nl; j++) {
        const struct ne_cf x = k->open ? c->last[j].v : c->last[j].i;

        a.r += x.r / (float)NK_STEP_N;
        a.i += x.i / (float)NK_STEP_N;
    }
    return a;
}

/* nk_ratio - a step from its three turns, low, high, low again. */
static __attribute__((noinline)) void nk_ratio(struct ne_gstep *o, struct ne_cf a, struct ne_cf h, struct ne_cf b)
{
    const struct ne_cf lo = { 0.5f * (a.r + b.r), 0.5f * (a.i + b.i) }, q = ne_div(h, lo);
    const float t = q.i / q.r;

    o->lo = nk_abs(lo);
    o->hi = nk_abs(h);
    o->ang = t - t * t * t / 3.0f;                      /* (a few mrad) */
}

/* nk_step - once per pass while the gain steps run; 0 = they are done. */
static __attribute__((noinline)) int nk_step(struct ne_clips *k)
{
    const struct ne_cf a = nk_sig(k);

    if (!(nk_abs(a) > 0.0f)) {
        if (NE_TICK - k->t < NK_STEP_MS)
            return 1;
        k->sub = 0;
        k->sn++;                                        /* (stays 0, 0) */
    } else if (!k->sub) {
        k->sa = a;
        k->sub = 1;
    } else if (k->sub == 1U) {
        k->sh = a;
        k->sub = 2;
    } else {
        nk_ratio(&k->st[k->sn], k->sa, k->sh, a);
        k->sub = 0;
        k->sn++;
    }
    if (!nk_step_put(k))
        return 0;
    nk_go(k);
    return 1;
}

/* ---- the points beyond ---- */

static uint32_t nk_extras(const struct ne_clips *k)
{
    return k->xn == NK_NONE ? 0U : k->open ? NE_CLIP_NY : NE_CLIP_NX;
}

/* nk_extra_put - the next point for ne_path or ne_side goes to p[n]; 0 = there is none. */
static int nk_extra_put(struct ne_clips *k)
{
    const uint32_t j = k->xn, five = j < NK_X5;
    const float l = nk_xl[five ? j % 3U : j & 1U];

    if (j >= nk_extras(k))
        return 0;
    if (k->open) {
        nk_put(&k->p[k->n], nk_yf[j / 5U], j % 5U, NK_Y_C6, 3, NK_Y_LEVEL);
        return 1;
    }
    nk_put(&k->p[k->n], five ? nk_xf[j / 3U] : 9000, five ? 5U : nk_xg[(j - NK_X5) / 2U], 0, 0, l < k->full ? l : k->full);
    return 1;
}

/* nk_path - all are there: the numbers. Points j of the Short itself at V gain 7 tell the short's R and L from the leak. */
static void nk_path(struct ne_clips *k)
{
    static const uint8_t own[3] = { 1, NE_CLIP_SPT(2), NE_CLIP_SPT(3) };
    struct ne_pathpt *const q = (struct ne_pathpt *)NE_CLIPREC;
    struct ne_clip *const p = &k->p[k->n];
    const float a = k->p[1].ai / k->p[1].level;                 /* counts of current a volt */

    for (uint32_t j = 0; j < NE_CLIP_NX + sizeof own; j++) {
        const struct ne_clip *c = p;
        float g;

        if (j < NE_CLIP_NX) {
            k->xn = j;
            nk_extra_put(k);
            p->z = k->x[j];
        } else
            c = &k->p[own[j - NE_CLIP_NX]];
        q[j].khz = (float)c->f * 1e-3f;
        q[j].l = fit_ln(c->level / 0.35f);
        q[j].ai = a * c->level;
        q[j].c5 = c->c5;
        g = q[j].ai * 0.01f * (float)(1U << c->c5);
        q[j].v = (struct ne_cf){ g * c->z.r, g * c->z.i };
    }
    k->xn = NE_CLIP_NX;
    ne_path_fit(&k->path, q, NE_CLIP_NX + sizeof own);
}

/* ---- the record ---- */

/* nk_good - page holds a record. */
static int nk_good(uint32_t page)
{
    const struct ne_cliprec *r = clip_page(page);

    return r->magic == NE_CLIPREC_MAGIC && (r->crc == clip_crc(&r->seq, sizeof *r - 8U) ||
                                            r->crc == clip_crc(&r->seq, __builtin_offsetof(struct ne_cliprec, path) - 8U));
}

/* nk_rec - the record in use of a set of leads (clip_set), 0 = none. Looked for once. */
static const struct ne_cliprec *nk_rec(uint32_t set)
{
    struct ne_eng *e = NE;
    const uint32_t a = 2U * set, live = e->magic == NE_MAGIC;           /* (at power-on the calibration asks before the engine runs) */
    uint32_t n = live ? e->clip[set] : 0U;

    if (!n) {
        const struct ne_cliprec *r = clip_page(a), *q = clip_page(a + 1U);
        const int i = nk_good(a), j = nk_good(a + 1U);

        n = !i && !j ? 0xFFU : j && (!i || (int32_t)(q->seq - r->seq) > 0) ? a + 2U : a + 1U;
        if (live)
            e->clip[set] = (uint8_t)n;
    }
    return n == 0xFFU ? 0 : clip_page(n - 1U);
}

/* nk_keep - the run just done into the flash, with the other half of the record in use. Returns ne_clips.save. */
static uint32_t nk_keep(const struct ne_clips *k)
{
    const uint32_t set = clip_set();
    const struct ne_cliprec *old = nk_rec(set);
    struct ne_cliprec *r = NE_CLIPREC;
    const uint32_t page = old && old == clip_page(2U * set) ? 2U * set + 1U : 2U * set;
    const uint32_t *w = (const uint32_t *)old;
    uint32_t n;

    for (uint32_t j = 0; j < sizeof *r / 4U; j++)
        ((uint32_t *)r)[j] = old ? w[j] : 0U;
    r->magic = NE_CLIPREC_MAGIC;
    r->seq++;
    if (k->open) {
        r->no = NE_CLIP_NO;
        for (uint32_t j = 0; j < NE_CLIP_NY; j++)
            r->y[j] = k->xn == NE_CLIP_NY ? k->y[j] : (struct ne_openpt){ { 0.0f, 0.0f }, 0, 0 };
    } else {
        r->ns = NE_CLIP_NS;
        r->path = k->path;
    }
    for (uint32_t j = 0; j < k->n; j++) {
        const struct ne_clip *p = &k->p[j];

        (k->open ? r->o : r->s)[j] = (struct ne_clippt){ (uint8_t)(p->c5 | p->c6 << 3 | p->c8 << 6), 0,
                                                         (uint16_t)(p->level * 1e4f + 0.5f), p->z, p->av, p->ai };
    }
    for (uint32_t j = 0; j < NE_CLIP_STEPS; j++)
        r->st[k->open][j] = k->st[j];
    r->crc = clip_crc(&r->seq, sizeof *r - 8U);
    n = clip_write(page, r, sizeof *r);
    NE->clip[set] = 0;
    return n ? 0x100U + n : 2U;
}

/* ne_clip_path - what the meter adds to V, from the socket's Short; 0 = not measured, or its fit left more than it should. */
const struct ne_path *ne_clip_path(void)
{
    const struct ne_cliprec *r = nk_rec(2);

    return r && r->path.left > 0.0f && r->path.left < NK_X_LEFT ? &r->path : 0;     /* (erased: not a number) */
}

struct ne_cf ne_clip_pt(const struct ne_clippt *p, float f)
{
    return ne_path_z(ne_clip_path(), p->z, f, p->cell & 7U, fit_ln((float)p->level * (1e-4f / 0.35f)), p->av, p->ai);
}

/* nk_true - a point with the correction its cell has now (none yet: as measured). */
static struct ne_cf nk_true(const struct ne_clippt *p, uint32_t f)
{
    const struct ne_cf g = clip_gain(p->cell & 7U, p->cell >> 3, f), z = ne_clip_pt(p, ne_node(f));

    if (g.r == 0.0f && g.i == 0.0f)
        return z;
    return ne_mul(z, g);
}

/* ne_clip_k - K of 1 - K R f^2, what the capacitance at the input of the current amplifier makes of a reading in range R (from the
 * same Open in the ranges 100 and 10 kohm): of the socket, for the calibration from the table (eng_tab.c). */
struct ne_cf ne_clip_k(const struct ne_cf *hi, const struct ne_cf *lo)
{
    struct ne_cf s = { 0.0f, 0.0f };
    float w = 0.0f;

    for (uint32_t j = 0; j < NE_CLIP_NO - NE_CLIP_NOX; j++) {
        const float f = ne_node(nk_open[NE_CLIP_NOX + j]) * 1e-5f, u = f * f;
        const struct ne_cf q = ne_div(hi[j], lo[j]);
        const struct ne_cf k = ne_div((struct ne_cf){ 1.0f - q.r, -q.i }, (struct ne_cf){ 1e5f - 1e4f * q.r, -1e4f * q.i });

        s.r += u * k.r;                                 /* K x 1e10 x f^4 */
        s.i += u * k.i;
        w += u * u;
    }
    w = 1e-10f / w;
    return (struct ne_cf){ s.r * w, s.i * w };
}

/* nk_seen - a point of the Open as a reading of the same signals is corrected: with the curves; the socket's without, as the resistors
 * of the calibration were read. */
static struct ne_cf nk_seen(const struct ne_clippt *p, uint32_t f, uint32_t set)
{
    const struct ne_cf g = clip_gain_at(p->cell & 7U, p->cell >> 3, f, p->av, p->ai);

    if (set == 2U || (g.r == 0.0f && g.i == 0.0f))
        return nk_true(p, f);
    return ne_mul(ne_clip_pt(p, ne_node(f)), g);
}

/* nk_cable - the cable on the input of the current amplifier makes every reading 1 - x of what it is: x = a R f^2 / (1 + j b f), R the
 * range resistor, a and b real (an amplifier with one more pole). From the Open in the ranges 100 and 10 kohm: the same leads, so
 * what is left between the two is the cable: x = (1 - q) / (1 - q / 10), and f^2 / x = 1 / a + j f b / a, a straight line, weights f^4.
 * -> 1 / a, b / a (R in 100 kohm, f in 100 kHz); 0 0 = no cable (the socket: what it has is the meter's own). */
static struct ne_cf nk_cable(const struct ne_cliprec *r, uint32_t set)
{
    struct ne_cf s = { 0.0f, 0.0f };
    float w = 0.0f, wi = 0.0f;

    if (set == 2U)
        return s;
    for (uint32_t j = 0; j < NE_CLIP_NO - NE_CLIP_NOX; j++) {
        const uint32_t hz = nk_open[NE_CLIP_NOX + j];
        const float f = ne_node(hz) * 1e-5f, u = f * f;
        const struct ne_cf q = ne_div(nk_seen(&r->o[NE_CLIP_NOX - 3U + j], hz, set), nk_seen(&r->o[NE_CLIP_NOX + j], hz, set));
        const struct ne_cf d = { 1.0f - q.r, -q.i };
        struct ne_cf y;

        if (!(nk_abs(d) > NK_K_MIN * u))
            return (struct ne_cf){ 0.0f, 0.0f };
        y = ne_div((struct ne_cf){ u * (1.0f - 0.1f * q.r), -0.1f * u * q.i }, d);
        s.r += u * u * y.r;
        s.i += u * u * f * y.i;
        w += u * u;
        wi += u * u * u;
    }
    return (struct ne_cf){ s.r / w, s.i / wi };
}

/* ne_clip_rec - the points of a set of leads, when its Short and its Open are both there. */
const struct ne_cliprec *ne_clip_rec(uint32_t set)
{
    const struct ne_cliprec *r = nk_rec(set);

    return r && r->ns == NE_CLIP_NS && r->no == NE_CLIP_NO ? r : 0;
}

/* nk_factor - what a reading at f in range c8 is to be multiplied by, 1 / (1 - x), k of nk_cable. */
static struct ne_cf nk_factor(struct ne_cf k, uint32_t c8, float f)
{
    static const float r[4] = { 1e-3f, 1e-2f, 1e-1f, 1.0f };
    const float g = 1e-5f * f;
    const struct ne_cf n = { k.r, k.i * g };

    if (k.r == 0.0f && k.i == 0.0f)
        return (struct ne_cf){ 1.0f, 0.0f };
    return ne_div(n, (struct ne_cf){ n.r - r[c8] * g * g, n.i });
}

/* ---- what goes with the gains (eng_path.c struct ne_side) ---- */

/* nk_leak - from the Short of the socket: at one frequency its ohms grow with the current gain, as the leak's part of V does. */
static int nk_leak(struct ne_side *s, const struct ne_cliprec *r)
{
    struct ne_cf x[sizeof nk_short / 4U - NK_LOW];
    float khz[sizeof nk_short / 4U - NK_LOW];

    for (uint32_t j = 0; j < sizeof khz / 4U; j++) {
        const uint32_t f = nk_short[NK_LOW + j];
        const struct ne_clippt *p = &r->s[NK_LOW + j * NK_GAINS];
        struct ne_cf z[NK_GAINS], mz = { 0.0f, 0.0f };
        float o[NK_GAINS], w = 0.0f, mo, b = 0.0f;

        for (uint32_t g = 0; g < NK_GAINS; g++) {
            if (clip_gain(p[g].cell & 7U, p[g].cell >> 3, f).r == 0.0f)
                return 0;
            z[g] = nk_true(&p[g], f);
            o[g] = nk_abs(z[g]) * p[g].ai / p[g].av;    /* ohm for as many counts of V as of I */
            w += 1.0f / o[g];
            mz.r += z[g].r / o[g];
            mz.i += z[g].i / o[g];
        }
        mo = (float)NK_GAINS / w;
        x[j] = (struct ne_cf){ 0.0f, 0.0f };
        for (uint32_t g = 0; g < NK_GAINS; g++) {
            const float d = o[g] - mo;

            x[j].r += d / o[g] * (z[g].r - mz.r / w);
            x[j].i += d / o[g] * (z[g].i - mz.i / w);
            b += d * d / o[g];
        }
        x[j].r /= b;
        x[j].i /= b;
        khz[j] = ne_node(f) * 1e-3f;
    }
    ne_side_leak(s, x, khz, sizeof khz / 4U);
    return __builtin_fabsf(s->leak[0]) + __builtin_fabsf(s->leak[1]) < NK_LEAK;
}

/* nk_side - from the Open of the socket: what 1 / Z of the V gains 1 .. 4 is more than that of gain 0. The current gain is the same one in all
 * five and falls out of the ratio, so any the resistors know with all five will do (gain 7 itself has no curve over the signal's size). */
static int nk_side(struct ne_side *s, const struct ne_cliprec *r)
{
    struct ne_cf y[4][NE_SIDE_NF];
    float khz[NE_SIDE_NF];

    for (uint32_t j = 0; j < NE_SIDE_NF; j++) {
        const uint32_t f = nk_yf[j];
        uint32_t cell = 23, ok;
        struct ne_cf y0 = { 0.0f, 0.0f }, all;          /* all: of the sockets, nS, from the Open itself: size and angle as they are */

        do {
            cell++;
            ok = 0;
            for (uint32_t k = 0; k < 5U; k++)
                ok += clip_gain(k, cell, f).r != 0.0f;
        } while (ok < 5U && cell < 31U);
        if (ok < 5U)
            return 0;
        khz[j] = ne_node(f) * 1e-3f;
        all = ne_div((struct ne_cf){ 1e9f, 0.0f }, nk_true(&r->o[NK_YO + j], f));
        for (uint32_t k = 0; k < 5U; k++) {
            const struct ne_openpt *p = &r->y[5U * j + k];
            const float av = 0.0625f * (float)p->av, ai = 0.0625f * (float)p->ai;
            struct ne_cf z;

            if (!p->ai || p->ai > 0x8000U)
                return 0;
            z = ne_mul(ne_path_z(0, p->z, ne_node(f), k, 0.0f, av, ai), clip_gain(k, cell, f));
            z = ne_mul(z, ne_exp(gc_lnl(f, k | (cell & 7U) << 8 | 3U << 16, av, NK_Y_MID)));
            if (!k) {
                y0 = z;
                continue;
            }
            z = ne_div(y0, z);
            z.r -= 1.0f;
            y[k - 1U][j] = ne_mul(z, all);
        }
    }
    ne_side_fit(s, y, khz);
    return s->left < NK_X_LEFT;
}

/* ne_side_new - all of it from the points kept, with the gains in use. They need each other, so the fit of the resistors runs three
 * times at Save: now = 1 begins the second round, the first with these out; now = 2 the third, which holds the parts' own C the second
 * found. Else (now = 0: every start, a new Short or Open, the end of a fit) only if the calibration in use was made with it. */
void ne_side_new(uint32_t now)
{
    struct ne_side *s = NE_SIDE;
    const struct ne_cliprec *r = ne_clip_rec(2);

    s->on = 0;
    s->hold = now == 2U;
    if (s->hold)
        for (uint32_t p = 0; p < 16U; p++)
            s->c[p] = s->n[p][1] > 0.0f ? s->n[p][0] / s->n[p][1] : 0.0f;
    if (!r || !(now || gc_sided()) || !nk_leak(s, r))
        return;
    s->on = NE_SIDE_LEAK;
    if (nk_side(s, r))
        s->on = NE_SIDE_LEAK | NE_SIDE_PATH;
}

/* ne_clip_dq - what the Short of a gain pair's own and the path of its V gain make of r ohm, against the pair of all gains 0: ln. */
struct ne_cf ne_clip_dq(uint32_t hz, uint32_t cell, float r)
{
    const struct ne_cf none = { 0.0f, 0.0f };
    struct ne_cf q[2], e;
    float o[6];

    if (!cell || !(r > 0.0f))
        return none;
    for (uint32_t j = 0; j < 2U; j++) {
        if (!ne_clip_zy((float)hz, j ? cell >> 3 | (cell & 7U) << 8 : 0U, 2, o))
            return none;
        q[j] = ne_div((struct ne_cf){ 1.0f, 0.0f }, (struct ne_cf){ 1.0f + r * o[2], r * o[3] });
        q[j].r += o[0] / r;
        q[j].i += o[1] / r;
    }
    e = ne_div(q[1], q[0]);
    e.r -= 1.0f;
    return (struct ne_cf){ e.r - 0.5f * (e.r * e.r - e.i * e.i), e.i - e.r * e.i };
}

/* ne_clip_zy - the clips at f for the gains c = 8 c8 + c6 | c5 << 8: o = Zs, Yo, the cable's factor. Between the frequencies measured
 * the Short's R and L and the Open's C and loss go on smooth curves, beyond the last ones they stay. */
int ne_clip_zy(float f, uint32_t c, uint32_t set, float *o)
{
    const struct ne_cliprec *r = ne_clip_rec(set);
    const uint32_t ci = c & 0xFFU, g = ci >= 8U ? 0U : ci < NK_GAINS ? ci : NK_GAINS - 1U, ns = sizeof nk_short / 4U;
    float x[NE_CLIP_NOX], y[2][NE_CLIP_NOX];
    struct ne_cf k, a;

    if (!r || NE->opt & NE_O_OLDCLIPS)
        return 0;
    if (f == 69231.0f)                                  /* (the points of the resistors: as it was set) */
        f = NE_F69;
    k = nk_cable(r, set);
    a = nk_factor(k, ci >> 3, f);
    o[4] = a.r;
    o[5] = a.i;
    for (uint32_t j = 0; j < NE_CLIP_NOX; j++) {
        const struct ne_cf z = nk_seen(&r->o[j], nk_open[j], set);
        float w;

        x[j] = ne_node(nk_open[j]);
        a = nk_factor(k, 3, x[j]);
        w = 1.0f / (x[j] * (a.r * a.r + a.i * a.i) * (z.r * z.r + z.i * z.i));  /* 1 / Z per Hz */
        y[0][j] = (z.r * a.r - z.i * a.i) * w;
        y[1][j] = -(z.r * a.i + z.i * a.r) * w;
    }
    o[2] = f * ne_curve(x, y[0], NE_CLIP_NOX, f);
    o[3] = f * ne_curve(x, y[1], NE_CLIP_NOX, f);
    a = ne_side_y(NE_SIDE, f, c >> 8);
    o[2] += a.r;
    o[3] += a.i;
    for (uint32_t j = 0; j < ns; j++) {
        const struct ne_cf z = nk_true(&r->s[j < NK_LOW ? j : NK_LOW + (j - NK_LOW) * NK_GAINS + g], nk_short[j]);

        x[j] = ne_node(nk_short[j]);
        y[0][j] = z.r;
        y[1][j] = z.i / x[j];
    }
    y[1][0] = y[1][1];                                  /* (100 Hz's own X is noise) */
    o[0] = ne_curve(x, y[0], ns, f);
    o[1] = f * ne_curve(x, y[1], ns, f);
    return 1;
}

/* ne_clip_begin - 0 = the Short, 1 = the Open, + 2 = and keep it. Returns 0 = not now. */
int ne_clip_begin(uint32_t what)
{
    struct ne_clips *k = NE_CLIPS;

    if (NE_W(V_SCREEN) != 1U || NE_W(OWN_GC + GC_LOCK) || !ne_mine())
        return 0;
    NE->log = 0;
    amp_clip_start();
    k->magic = NE_CLIPS_MAGIC;
    k->open = what & 1U;
    k->save = what >> 1 & 1U;
    k->n = 0;
    k->why = 0;
    k->full = 0.0f;
    k->sn = k->sub = 0;
    k->xn = clip_set() == 2U ? 0U : NK_NONE;
    k->path.left = 0.0f;
    for (uint32_t j = 0; j < NE_CLIP_STEPS; j++)
        k->st[j] = (struct ne_gstep){ 0.0f, 0.0f, 0.0f };
    k->t0 = NE_TICK;
    nk_next(k);
    nk_go(k);
    return 1;
}

/* nk_done - everything is measured. */
static void nk_done(struct ne_clips *k)
{
    k->took = NE_TICK - k->t0;
    if (k->save)
        k->save = nk_keep(k);
    ne_side_new(0);
    amp_clip_end(k->why = 1);
    if (k->save == 2U)
        ne_tab_begin(clip_set());
}

/* nk_lower - too large: the same point again, lower; free = it is the channel whose gain is free to go down, the other one
 * needs a lower level. */
static __attribute__((noinline)) void nk_lower(struct ne_clips *k, int free)
{
    struct ne_clip *p = &k->p[k->n];
    uint8_t *g = k->open ? &p->c6 : &p->c5;

    if (free && *g)
        *g = (uint8_t)(*g - 1U);
    else {
        p->level *= 0.85f;
        if (!k->open)
            k->full = p->level * (float)(1U << p->c6) * (p->c8 ? 10.0f : 1.0f);
        if (p->level < 0.03f) {
            amp_clip_end(k->why = 3);
            return;
        }
    }
    nk_go(k);
}

/* nk_lost - a point gives no reading: the end; one of the last ones for ne_path, ne_side: the rest is kept without them. */
static void nk_lost(struct ne_clips *k, int more)
{
    if (NE_TICK - k->t <= NK_MS)
        return;
    if (more)
        nk_done(k);
    else
        amp_clip_end(k->why = 2);
}

/* ne_clip_step - amp.s amp_step, once per main-loop pass while AM_ST = AS_CLIP. */
void ne_clip_step(void)
{
    struct ne_clips *k = NE_CLIPS;
    struct ne_clip *p = &k->p[k->n];
    struct ne_eng *e = NE;
    struct ne_core *c = &e->core;
    const uint32_t ms = NE_TICK - k->t;
    const struct ne_frame *l;
    struct ne_slice s;
    struct ne_cf z, se;
    float size, lim;
    uint32_t n;

    const int more = k->n >= (k->open ? NE_CLIP_NO : NE_CLIP_NS);      /* the points themselves are done */

    if (more && (k->sn < NE_CLIP_STEPS || !nk_extras(k))) {
        if (nk_step(k))
            return;
        k->sn = NE_CLIP_STEPS;
        if (nk_extra_put(k))
            nk_go(k);
        else
            nk_done(k);
        return;
    }
    if (!e->m.own || c->state != (uint16_t)e->state || NE_F(OWN_GC + GC_RAW + RW_TAMP) != p->level) {
        nk_lost(k, more);
        return;
    }
    if (ne_get(e->head - 1U, &s) > 0 && s.state == (uint16_t)e->state) {
        const int v = s.vmax > 4095U - NK_CUT || s.vmin < NK_CUT, i = s.imax > 4095U - NK_CUT || s.imin < NK_CUT;

        if (v || i) {
            if (more)
                nk_lost(k, more);
            else
                nk_lower(k, k->open ? i : v);
            return;
        }
    }
    n = ne_core_est(c, &z, &se);
    if (n < NK_FRAMES) {
        nk_lost(k, more);
        return;
    }
    size = k->open ? 1.0f : nk_abs(z);
    lim = more && !k->open ? NK_X_SE * 100.0f / (nk_abs(c->last[c->nl - 1U].i) * (float)(1U << p->c5)) : !k->open ? p->c8 ? NK_SX_SE : nk_se[p->c6] : p->f < 1000U ? NK_SE_OLOW : NK_SE_OPEN;
    if (ms < NK_LONG && (se.r * size > lim || se.i * size > lim))
        return;
    l = &c->last[c->nl - 1U];
    p->z = z;
    p->se = se;
    p->av = nk_abs(l->v);
    p->ai = nk_abs(l->i);
    ne_amps(z, c->k, &p->av, &p->ai);
    p->n = (uint16_t)n;
    p->ms10 = (uint16_t)(ms / 10U);
    if (more) {
        if (k->open)
            k->y[k->xn++] = (struct ne_openpt){ z, (uint16_t)(p->av * 16.0f + 0.5f), (uint16_t)(p->ai * 16.0f + 0.5f) };
        else
            k->x[k->xn++] = z;
        k->took = NE_TICK - k->t0;
        if (nk_extra_put(k))
            nk_go(k);
        else {
            if (!k->open)
                nk_path(k);
            nk_done(k);
        }
        return;
    }
    if (!k->n) {                                         /* 5 ohm for a Short, 10 Mohm for an Open: that is something else */
        size = nk_abs(z);
        if (!(k->open ? size > NK_OPEN_MIN : size < NK_SHORT_MAX)) {
            amp_clip_end(k->why = 3);
            return;
        }
    }
    k->n++;
    k->took = NE_TICK - k->t0;
    if (nk_next(k) || nk_step_put(k))
        nk_go(k);
    else
        nk_done(k);
}

/* For the screens (ampui.s). ne_clip_has - what is stored of a set of leads: bit 0 the Short, bit 1 the Open.
 * ne_clip_now - of the run: o = turns done, of how many, point, of how many, Hz, mV; returns 1 = done and stored. */
uint32_t ne_clip_has(uint32_t set)
{
    const struct ne_cliprec *r = nk_rec(set);

    return r ? (r->ns ? 1U : 0U) | (r->no ? 2U : 0U) : 0U;
}

uint32_t ne_clip_seq(uint32_t set)
{
    const struct ne_cliprec *r = nk_rec(set);

    return r ? r->seq : 0U;
}

uint32_t ne_clip_now(uint32_t *o)
{
    const struct ne_clips *k = NE_CLIPS;
    const uint32_t x = nk_extras(k), n = (k->open ? NE_CLIP_NO : NE_CLIP_NS) + x;
    const uint32_t all = n + NE_CLIP_STEPS, done = k->n + (x ? k->xn : 0U), at = done + k->sn + 1U;

    o[0] = done + 3U * k->sn + k->sub;
    o[1] = n + 3U * NE_CLIP_STEPS;
    o[2] = at < all ? at : all;
    o[3] = all;
    o[4] = k->p[k->n].f;
    o[5] = (uint32_t)(k->p[k->n].level * 1e3f + 0.5f);
    return k->why == 1U && k->save == 2U;
}
#else
uint32_t ne_clip_has(uint32_t set) { (void)set; return 0; }
uint32_t ne_clip_seq(uint32_t set) { (void)set; return 0; }
uint32_t ne_clip_now(uint32_t *o) { (void)o; return 0; }
int ne_clip_begin(uint32_t what) { (void)what; return 0; }
#endif
