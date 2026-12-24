/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_clips.c - the clips' Short and Open, measured by the new engine (notes: clips-calibration.md). A state of amp.s
 * (AM_ST = AS_CLIP), so stop, stall, leaving the screen and the settings are handled as for the resistors.
 *   Open:  one point a frequency, 1.1 V, range 100 kohm, the largest current gain the spikes of the generator's steps allow
 *   Short: one point a gain c6 0..4 from 10 kHz on, below that the gain does not matter; range 100 ohm; each gain filled as
 *          far as autorange would (1750 counts), at 1.1 V at most
 * What is kept is V / I as measured, with its cell and amplitudes: nothing corrected, so new gains do not make it stale. */
#include "eng.h"

#ifndef NE_HOST
#define NK_FRAMES       8U              /* 0.1 s each: at least so many */
#define NK_MS           15000U          /* a point takes at most so long */
#define NK_SE_OPEN      1.5e-4f         /* steady enough: relative (0.0005 pF of 3.5) */
#define NK_SE_SHORT     2.0e-5f         /* ohm */
#define NK_CUT          64U             /* counts from a rail: the amplifier cuts off (eng_isr.c NE_CUT) */
#define NK_LOW          2U              /* Short: the first so many frequencies at gain 0 only */
#define NK_GAINS        5U
#define NK_LEVEL        1.1f            /* V */
#define NK_FILL         1750.0f         /* counts */

void amp_clip_start(void);              /* amp.s: settings recorded, AM_ST = AS_CLIP */
void amp_clip_end(uint32_t why);

static const uint32_t nk_open[10] = { 20, 50, 100, 1000, 10000, 20000, 30000, 50000, 70000, 100000 };
static const uint32_t nk_short[8] = { 100, 1000, 10000, 20000, 30000, 50000, 70000, 100000 };

_Static_assert(sizeof(struct ne_clip) == 40 && sizeof(struct ne_clips) <= 0x2000, "ne_clips");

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

/* ne_clip_begin - over USB for now: 0 = the Short, 1 = the Open. Returns 0 = not now. */
int ne_clip_begin(uint32_t open)
{
    struct ne_clips *k = NE_CLIPS;

    if (NE_W(V_SCREEN) != 1U || NE_W(OWN_OCAL + OCS_LOCK) || !ne_mine(NE))
        return 0;
    NE->log = 0;
    amp_clip_start();
    k->magic = NE_CLIPS_MAGIC;
    k->open = open != 0U;
    k->n = 0;
    k->why = 0;
    k->full = 0.0f;
    k->t0 = NE_TICK;
    nk_next(k);
    nk_go(k);
    return 1;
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
    float size;
    uint32_t n;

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
    if (ms < NK_MS && (se.r * size > (k->open ? NK_SE_OPEN : NK_SE_SHORT) || se.i * size > (k->open ? NK_SE_OPEN : NK_SE_SHORT)))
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
    if (nk_next(k))
        nk_go(k);
    else
        amp_clip_end(k->why = 1);
}
#endif
