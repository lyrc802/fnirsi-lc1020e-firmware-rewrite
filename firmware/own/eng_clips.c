/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_clips.c - the clips' Short and Open, measured by the engine (notes: clips-calibration.md). A state of amp.s
 * (AM_ST = AS_CLIP), so stop, stall, leaving the screen and the settings are handled as for the resistors.
 *   Open:  one point a frequency, 1.1 V, range 100 kohm, the largest current gain the spikes of the generator's steps allow
 *   Short: one point a gain c6 0..4 from 10 kHz on, below that the gain does not matter; range 100 ohm; each gain filled as
 *          far as autorange would (1750 counts), at 1.1 V at most
 *   Both, last: the gain steps at 1 kHz (eng.h ne_gstep): the clips shorted set the current, open the voltage, so two gains
 *          at the same drive tell the step between them without any part; low - high - low takes a drift out
 * What is kept is V / I as measured, with its cell and amplitudes: nothing corrected, so new gains do not make it stale. */
#include "eng.h"

#ifndef NE_HOST
#define NK_FRAMES       8U              /* 0.1 s each: at least so many */
#define NK_MS           15000U          /* a point takes at most so long */
#define NK_LONG         5000U           /* and is kept after so long, however steady */
#define NK_SE_OPEN      1.5e-4f         /* steady enough: relative (0.0005 pF of 3.5); */
#define NK_SE_OLOW      1.0e-3f         /*   below 1 kHz */
#define NK_CUT          64U             /* counts from a rail: the amplifier cuts off (eng_isr.c NE_CUT) */
#define NK_LOW          2U              /* Short: the first so many frequencies at gain 0 only */
#define NK_GAINS        5U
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

static const uint32_t nk_open[10] = { 20, 50, 100, 1000, 10000, 20000, 30000, 50000, 70000, 100000 };
static const float nk_se[NK_GAINS] = { 2e-5f, 2e-5f, 3e-5f, 5e-5f, 8e-5f };     /* Short, by gain, ohm: the leads move more */
static const uint32_t nk_short[8] = { 100, 1000, 10000, 20000, 30000, 50000, 70000, 100000 };

_Static_assert(sizeof(struct ne_clip) == 40 && sizeof(struct ne_clips) <= 0x800 && sizeof(struct ne_cliprec) <= 0x800, "ne_clips");
_Static_assert(sizeof nk_open / 4U == NE_CLIP_NO && NK_LOW + (sizeof nk_short / 4U - NK_LOW) * NK_GAINS == NE_CLIP_NS, "points");
_Static_assert(sizeof ((struct ne_clips *)0)->st / sizeof(struct ne_gstep) == NE_CLIP_STEPS, "steps");

/* nk_go - the point as it stands: cell and level locked, everything of before dropped. */
static void nk_go(struct ne_clips *k)
{
    const struct ne_clip *p = &k->p[k->n];
    union { float f; uint32_t u; } l = { p->level };

    NE_W(V_FREQ) = p->f;
    NE_W(OWN_OCAL + OCS_LOCK) = p->c5 | (uint32_t)p->c6 << 8 | (uint32_t)p->c8 << 16 | LOCK_ON;
    NE_W(OWN_OCAL + OCS_DAMP) = l.u;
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
        if (j >= 10U)
            return 0;
        nk_put(p, nk_open[j], 0, j ? k->p[j - 1U].c6 : 7U, 3, NK_LEVEL);
        return 1;
    }
    if (j >= NK_LOW) {
        g = (j - NK_LOW) % NK_GAINS;
        j = NK_LOW + (j - NK_LOW) / NK_GAINS;
    }
    if (j >= 8U)
        return 0;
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
    uint32_t g = k->sn / 3U;
    float level;

    if (k->sn >= NE_CLIP_STEPS || !(a > 0.0f))
        return 0;
    level = full[k->sn % 3U] * b->level / (a * (float)(2U << g));
    g += k->sub == 1U;
    nk_put(&k->p[k->n], 1000, k->open ? g : 0U, k->open ? 0U : g, k->open ? 3U : 0U, level < NK_LEVEL ? level : NK_LEVEL);
    return 1;
}

/* nk_amp - the amplitude of V (Open) or I (Short) over the last NK_STEP_N frames of the point as set; 0 = not there yet. */
static float nk_amp(const struct ne_clips *k)
{
    const struct ne_clip *p = &k->p[k->n];
    const struct ne_eng *e = NE;
    const struct ne_core *c = &e->core;
    const union { float f; uint32_t u; } l = { p->level };
    float a = 0.0f;

    if (!e->m.own || c->state != (uint16_t)e->state || c->codes != (p->c5 | p->c6 << 3 | p->c8 << 6) || e->m.drive != l.u ||
        !c->ready || c->nl < NK_STEP_N || (int32_t)(c->last[c->nl - NK_STEP_N].tick - 100U - c->gate) < 0)
        return 0.0f;
    for (uint32_t j = c->nl - NK_STEP_N; j < c->nl; j++) {
        const struct ne_cf x = k->open ? c->last[j].v : c->last[j].i;

        a += __builtin_sqrtf(x.r * x.r + x.i * x.i);
    }
    return a / (float)NK_STEP_N;
}

/* nk_step - once per pass while the gain steps run; 0 = they are done. */
static int nk_step(struct ne_clips *k)
{
    const float a = nk_amp(k);

    if (!(a > 0.0f)) {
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
        k->st[k->sn].lo = 0.5f * (k->sa + a);
        k->st[k->sn].hi = k->sh;
        k->sub = 0;
        k->sn++;
    }
    if (!nk_step_put(k))
        return 0;
    nk_go(k);
    return 1;
}

/* ---- the record ---- */

/* nk_good - page holds a record. */
static int nk_good(uint32_t page)
{
    const struct ne_cliprec *r = clip_page(page);

    return (r->magic == NE_CLIPREC_MAGIC && r->crc == clip_crc(&r->seq, sizeof *r - 8U)) ||
           (r->magic == NE_CLIPREC_OLD && r->crc == clip_crc(&r->seq, __builtin_offsetof(struct ne_cliprec, st) - 8U));
}

/* nk_rec - the record in use of a set of leads (0 = Kelvin clips, 1 = probes), 0 = none. Looked for once. */
static const struct ne_cliprec *nk_rec(uint32_t set)
{
    struct ne_eng *e = NE;
    const uint32_t a = 2U * set;
    const struct ne_cliprec *r = clip_page(a), *q = clip_page(a + 1U);

    if (e->magic != NE_MAGIC)
        return 0;
    if (!e->clip[set]) {
        const int i = nk_good(a), j = nk_good(a + 1U);

        e->clip[set] = (uint8_t)(!i && !j ? 0xFFU : j && (!i || (int32_t)(q->seq - r->seq) > 0) ? a + 2U : a + 1U);
    }
    return e->clip[set] == 0xFFU ? 0 : clip_page(e->clip[set] - 1U);
}

/* nk_keep - the run just done into the flash, with the other half of the record in use. Returns ne_clips.save. */
static uint32_t nk_keep(const struct ne_clips *k)
{
    const uint32_t set = NE_W(V_PROBES) == 1U;
    const struct ne_cliprec *old = nk_rec(set);
    struct ne_cliprec *r = NE_CLIPREC;
    const uint32_t page = old && old == clip_page(2U * set) ? 2U * set + 1U : 2U * set;
    const uint32_t *w = (const uint32_t *)old;
    uint32_t n;

    for (uint32_t j = 0; j < sizeof *r / 4U; j++)
        ((uint32_t *)r)[j] = old ? w[j] : 0U;
    if (r->magic != NE_CLIPREC_MAGIC)
        for (uint32_t j = 0; j < NE_CLIP_STEPS; j++)
            r->st[0][j] = r->st[1][j] = (struct ne_gstep){ 0.0f, 0.0f };
    r->magic = NE_CLIPREC_MAGIC;
    r->seq++;
    if (k->open)
        r->no = NE_CLIP_NO;
    else
        r->ns = NE_CLIP_NS;
    for (uint32_t j = 0; j < k->n; j++)
        (k->open ? r->o : r->s)[j] = k->p[j];
    for (uint32_t j = 0; j < NE_CLIP_STEPS; j++)
        r->st[k->open][j] = k->st[j];
    r->crc = clip_crc(&r->seq, sizeof *r - 8U);
    n = clip_write(page, r, sizeof *r);
    NE->clip[set] = 0;
    return n ? 0x100U + n : 2U;
}

/* nk_true - a point with the correction its cell has now (none yet: as measured). */
static struct ne_cf nk_true(const struct ne_clip *p)
{
    const struct ne_cf g = clip_gain(p->c5, (uint32_t)p->c8 << 3 | p->c6, p->f), z = p->z;

    if (g.r == 0.0f && g.i == 0.0f)
        return z;
    return (struct ne_cf){ z.r * g.r - z.i * g.i, z.r * g.i + z.i * g.r };
}

/* ne_clip_zy - the clips at f for the current gain c = 8 c8 + c6: o = Zs, Yo. Between two frequencies the Short's R and L
 * and the Open's C and loss are blended evenly in f, beyond the last ones they stay. */
int ne_clip_zy(float f, uint32_t c, uint32_t set, float *o)
{
    const struct ne_cliprec *r = nk_rec(set);
    const uint32_t g = c >= 8U ? 0U : c < NK_GAINS ? c : NK_GAINS - 1U;
    struct ne_cf a, b;
    float w, x, fa, fb;
    uint32_t j;

    if (!r || r->ns != NE_CLIP_NS || r->no != NE_CLIP_NO || NE->opt & NE_O_OLDCLIPS)
        return 0;
    for (j = 0; j < NE_CLIP_NO - 2U && f > (float)nk_open[j + 1U]; j++)
        ;
    fa = (float)nk_open[j];
    fb = (float)nk_open[j + 1U];
    w = f <= fa ? 0.0f : f >= fb ? 1.0f : (f - fa) / (fb - fa);
    a = nk_true(&r->o[j]);
    b = nk_true(&r->o[j + 1U]);
    x = (1.0f - w) / (fa * (a.r * a.r + a.i * a.i));    /* 1 / Z per Hz */
    o[2] = a.r * x;
    o[3] = -a.i * x;
    x = w / (fb * (b.r * b.r + b.i * b.i));
    o[2] = (o[2] + b.r * x) * f;
    o[3] = (o[3] - b.i * x) * f;

    for (j = 0; j < sizeof nk_short / 4U - 2U && f > (float)nk_short[j + 1U]; j++)
        ;
    fa = (float)nk_short[j];
    fb = (float)nk_short[j + 1U];
    w = f <= fa ? 0.0f : f >= fb ? 1.0f : (f - fa) / (fb - fa);
    a = nk_true(&r->s[j < NK_LOW ? j : NK_LOW + (j - NK_LOW) * NK_GAINS + g]);
    j++;
    b = nk_true(&r->s[j < NK_LOW ? j : NK_LOW + (j - NK_LOW) * NK_GAINS + g]);
    o[0] = a.r + w * (b.r - a.r);
    o[1] = (j == 1U ? b.i / fb : a.i / fa + w * (b.i / fb - a.i / fa)) * f;     /* (100 Hz's own X is noise) */
    return 1;
}

/* ne_clip_begin - over USB for now: 0 = the Short, 1 = the Open. Returns 0 = not now. */
int ne_clip_begin(uint32_t what)
{
    struct ne_clips *k = NE_CLIPS;

    if (NE_W(V_SCREEN) != 1U || NE_W(OWN_OCAL + OCS_LOCK) || !ne_mine())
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
    for (uint32_t j = 0; j < NE_CLIP_STEPS; j++)
        k->st[j] = (struct ne_gstep){ 0.0f, 0.0f };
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
    amp_clip_end(k->why = 1);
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

    if (k->n >= (k->open ? NE_CLIP_NO : NE_CLIP_NS)) {
        if (!nk_step(k))
            nk_done(k);
        return;
    }
    if (!e->m.own || c->state != (uint16_t)e->state || NE_F(OWN_OCAL + OCS_RAW + RW_TAMP) != p->level) {
        if (ms > NK_MS)
            amp_clip_end(k->why = 2);
        return;
    }
    if (ne_get(e->head - 1U, &s) > 0 && s.state == (uint16_t)e->state) {
        const int v = s.vmax > 4095U - NK_CUT || s.vmin < NK_CUT, i = s.imax > 4095U - NK_CUT || s.imin < NK_CUT;
        uint8_t *g = k->open ? &p->c6 : &p->c5;         /* the gain that is free to go down; the other channel: the level */

        if (v || i) {                                   /* too large: the same point again, lower */
            if (k->open ? i : v) {
                if (*g) {
                    --*g;
                    nk_go(k);
                    return;
                }
            }
            p->level *= 0.85f;
            if (!k->open)
                k->full = p->level * (float)(1U << p->c6);
            if (p->level < 0.03f)
                amp_clip_end(k->why = 3);
            else
                nk_go(k);
            return;
        }
    }
    n = ne_core_est(c, &z, &se);
    if (n < NK_FRAMES) {
        if (ms > NK_MS)
            amp_clip_end(k->why = 2);
        return;
    }
    size = k->open ? 1.0f : __builtin_sqrtf(z.r * z.r + z.i * z.i);
    lim = !k->open ? nk_se[p->c6] : p->f < 1000U ? NK_SE_OLOW : NK_SE_OPEN;
    if (ms < NK_LONG && (se.r * size > lim || se.i * size > lim))
        return;
    l = &c->last[c->nl - 1U];
    p->z = z;
    p->se = se;
    p->av = __builtin_sqrtf(l->v.r * l->v.r + l->v.i * l->v.i);
    p->ai = __builtin_sqrtf(l->i.r * l->i.r + l->i.i * l->i.i);
    p->n = (uint16_t)n;
    p->ms10 = (uint16_t)(ms / 10U);
    k->n++;
    k->took = NE_TICK - k->t0;
    if (nk_next(k) || nk_step_put(k))
        nk_go(k);
    else
        nk_done(k);
}
#else
int ne_clip_begin(uint32_t what) { (void)what; return 0; }
#endif
