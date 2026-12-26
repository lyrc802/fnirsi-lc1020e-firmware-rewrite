/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_cal.c - the calibration of the whole meter: kept in the flash, taken out of every reading; and holding one gain and one
 * test level, which the calibration and the tools on the Mac need.
 *
 * What is kept is what the fit found (fit.s, eng_tab.c), as it found it. A reading Z is wrong by a factor e^(V + I + v - i):
 *   V, I   one number for each of the 8 gains of the voltage side and for each of the 32 (4 resistors x 8) of the current side,
 *   v, i   (c1 + c2 a) a, a = signal in counts / 1000 - 1.141: what a gain changes with the size of its signal,
 * each for 100 Hz, 1, 10 and 100 kHz, each as size (ln) and angle (rad). So everything is added up as it stands, and one e^x at
 * the end gives the correction; nothing is a table with steps.
 *   Other frequencies: 1 kHz's numbers and the frequency term of the gain (fcal.s), the curve between its two neighbors.
 *   With the offset on: its term too (fcal.s), but not for a capacitor, which lets no DC through.
 *
 * In the flash: two copies, written in turn, so a power cut leaves the one before; the newest good one counts at a start.
 * The writing itself is in clips.s (this file knows no flash address: check_never_brick A9). */
#include "eng.h"
#ifndef NE_HOST
#pragma GCC optimize ("Os")             /* a few times a second */

#define GC_MAGIC        0x314C4143U     /* "CAL1" */
#define GC_PAGE         24U             /* clips.s clip_page: the first of the 2 x 2 pages */
#define GC_BIG          0.6931472f      /* a gain is never off by more than twice, */
#define GC_TURN         1.0471976f      /*   nor its angle by more than 60 degrees: then it counts as not known */
#define GC_HOLD_MS      30000U          /* held over USB: let go when nothing is heard for so long */

typedef struct ne_cf cf;

struct gc_range {                       /* the signals the curves were measured with, counts x 16 */
    uint16_t vlo[8], vhi[8], ilo[8], ihi[8];
};
struct gc_rec {
    uint32_t magic, crc;                /* of all that follows */
    uint32_t seq, kind;                 /* a copy's number; where its scale comes from (fit.s FT_GK) */
    struct ne_sol s[4][2];              /* 100 Hz, 1, 10, 100 kHz: size, angle */
    struct gc_range r[4];
};
_Static_assert(sizeof(struct gc_rec) == 2640, "gc_rec");

#define GC              ((const struct gc_rec *)NE_W(OWN_GC + GC_REC))          /* the copy in use, 0 = none */
#define GC_STAGE        ((struct gc_rec *)PSRAM_BASE)
#define GC_RAWF(o)      NE_F(OWN_GC + GC_RAW + (o))

const void *clip_page(uint32_t page);                                   /* clips.s */
uint32_t clip_write(uint32_t page, const void *x, uint32_t bytes);
uint32_t clip_crc(const void *x, uint32_t bytes);
uint32_t ne_a_term(uint32_t c5, uint32_t cell, uint32_t hz, cf *t);     /* eng_shim.s */
uint32_t ne_a_ofs(uint32_t c5, uint32_t c8, uint32_t c6, cf *o);
uint32_t ne_a_ctl(void);
void ne_a_fcal(uint32_t hz, uint32_t *w);
uint32_t usb_dtr(void);
void meas_restart_dac(void);

/* ---- kept ---- */

static const struct gc_rec *gc_copy(uint32_t n)
{
    return clip_page(GC_PAGE + 2U * n);
}

/* gc_load - the newest good copy is in use from now on. */
static void gc_load(void)
{
    const struct gc_rec *use = 0;

    for (uint32_t n = 0; n < 2U; n++) {
        const struct gc_rec *r = gc_copy(n);

        if (r->magic == GC_MAGIC && r->crc == clip_crc(&r->seq, sizeof *r - 8U) && (!use || (int32_t)(r->seq - use->seq) > 0))
            use = r;
    }
    NE_W(OWN_GC + GC_REC) = (uint32_t)(uintptr_t)use;
}

/* gc_start - at every start, before the first reading (ctl.s). */
void gc_start(void)
{
    gc_load();
}

/* gc_none - 1: no calibration was ever kept here (one that is there but damaged is not "none"). */
uint32_t gc_none(void)
{
    return gc_copy(0)->magic != GC_MAGIC && gc_copy(1)->magic != GC_MAGIC;
}

/* gc_kind - where the one in use comes from (FT_GK), 0 = there is none. */
uint32_t gc_kind(void)
{
    return GC ? GC->kind : 0U;
}

/* gc_whole - only what is known in size and angle counts from here on, and nothing that cannot be. 0 = a curve makes no sense. */
static int gc_whole(struct gc_rec *n)
{
    for (uint32_t q = 0; q < 4U; q++) {
        struct ne_sol *a = &n->s[q][0], *b = &n->s[q][1];
        const struct gc_range *r = &n->r[q];

        a->nuok &= b->nuok;
        a->zok &= b->zok;
        for (uint32_t j = 0; j < 40U; j++) {            /* nu[8] and z[32] follow each other */
            if (__builtin_fabsf(((const float *)a)[j]) < GC_BIG && __builtin_fabsf(((const float *)b)[j]) < GC_TURN)
                continue;
            if (j < 8U)
                a->nuok &= (uint8_t)~(1U << j);
            else
                a->zok &= ~(1U << (j - 8U));
        }
        for (uint32_t j = 0; j < 8U; j++) {
            if (r->vlo[j] >= r->vhi[j])
                a->cvok &= (uint8_t)~(1U << j);
            if (r->ilo[j] >= r->ihi[j])
                a->ciok &= (uint8_t)~(1U << j);
            for (uint32_t i = 0; i < 2U; i++) {
                if (!(b->cvok >> j & 1U))
                    b->cv[j][i] = 0.0f;
                if (!(b->ciok >> j & 1U))
                    b->ci[j][i] = 0.0f;
                if (!(__builtin_fabsf(a->cv[j][i]) < 1.0f && __builtin_fabsf(a->ci[j][i]) < 1.0f &&
                      __builtin_fabsf(b->cv[j][i]) < 1.0f && __builtin_fabsf(b->ci[j][i]) < 1.0f))
                    return 0;
            }
        }
    }
    return 1;
}

/* gc_save - what the fit left in its memory is kept, and used from now on -> AW_FITOK, AW_FITBAD or AW_FITWR. */
uint32_t gc_save(uint32_t kind)
{
    struct gc_rec *const n = GC_STAGE;
    const uint32_t to = GC == gc_copy(0), at = GC_PAGE + 2U * to;

    for (uint32_t j = 0; j < (sizeof n->s + sizeof n->r) / 4U; j++)
        ((uint32_t *)n->s)[j] = ((const uint32_t *)FT_SETS)[j];
    if (!gc_whole(n))
        return AW_FITBAD;
    n->magic = GC_MAGIC;
    n->seq = GC ? GC->seq + 1U : 1U;
    n->kind = kind;
    n->crc = clip_crc(&n->seq, sizeof *n - 8U);
    for (uint32_t j = 0; j < 2U; j++) {                 /* the second page first: the mark is the last word of all */
        if (clip_write(at + 1U, (const uint8_t *)n + FLASH_PAGE, sizeof *n - FLASH_PAGE) || clip_write(at, n, FLASH_PAGE))
            continue;
        gc_load();
        if (GC == gc_copy(to))
            return AW_FITOK;
    }
    gc_load();
    return AW_FITWR;
}

/* ---- taken out of a reading ---- */

/* ne_exp - e^x for the small x of a correction. */
cf ne_exp(cf x)
{
    cf p = { 1.0f, 0.0f };

    for (float k = 8.0f; k > 0.5f; k -= 1.0f)
        p = (cf){ 1.0f + (x.r * p.r - x.i * p.i) / k, (x.r * p.i + x.i * p.r) / k };
    return p;
}

static uint32_t gc_place(uint32_t hz)                   /* 100, 120 and 60 Hz share one */
{
    return hz == 100000U ? 3U : hz == 10000U ? 2U : hz == 1000U ? 1U : 0U;
}

/* gc_cell - ln of the correction of a gain pair (c5; cell = 8 c8 + c6) at place q, without the curves; 0 = not known. */
static int gc_cell(uint32_t q, uint32_t c5, uint32_t cell, cf *y)
{
    const struct ne_sol *s = GC ? GC->s[q] : 0;

    if (!s || !(s->nuok >> c5 & s->zok >> cell & 1U))
        return 0;
    y->r = -(s[0].nu[c5] + s[0].z[cell]);
    y->i = -(s[1].nu[c5] + s[1].z[cell]);
    return 1;
}

/* gc_1k - the same at 1 kHz, for the fit of the frequency terms (fq.s) and the clips. */
int gc_1k(uint32_t c5, uint32_t cell, cf *y)
{
    return gc_cell(1, c5, cell, y);
}

/* gc_bend - ln of the curves' part at place q for signals of v and i counts; 0 (and 0 0) outside what was measured. */
static int gc_bend(uint32_t q, uint32_t codes, float v, float i, cf *y)
{
    const uint32_t c5 = codes & 7U, c6 = codes >> 8 & 7U, p = q ? q : 1U;      /* 100 Hz: 1 kHz's curves */
    const struct gc_rec *g = GC;
    const struct ne_sol *s;
    const struct gc_range *r;
    float d[2];

    *y = (cf){ 0.0f, 0.0f };
    if (!g)
        return 0;
    s = g->s[p];
    r = &g->r[p];
    if (!(g->s[q][0].nuok >> c5 & s->cvok >> c5 & s->ciok >> c6 & 1U))
        return 0;
    if (!(16.0f * v >= r->vlo[c5] && 16.0f * v <= r->vhi[c5] && 16.0f * i >= r->ilo[c6] && 16.0f * i <= r->ihi[c6]))
        return 0;                                       /* (not a number: neither) */
    v = v * 0.001f - 1.141f;
    i = i * 0.001f - 1.141f;
    for (uint32_t k = 0; k < 2U; k++)
        d[k] = (s[k].ci[c6][0] + s[k].ci[c6][1] * i) * i - (s[k].cv[c5][0] + s[k].cv[c5][1] * v) * v;
    *y = (cf){ d[0], d[1] };
    return 1;
}

/* gc_lnl - the curves' part at any frequency: between two places by the weight the readings use (own_fcal). */
cf gc_lnl(uint32_t hz, uint32_t codes, float v, float i)
{
    struct { uint32_t a, b, own; float w, f; } c;
    cf y, z;

    ne_a_fcal(hz, &c.a);
    gc_bend(gc_place(c.a), codes, v, i, &y);
    if (c.w != 0.0f) {
        gc_bend(gc_place(c.b), codes, v, i, &z);
        y = (cf){ y.r + c.w * (z.r - y.r), y.i + c.w * (z.i - y.i) };
    }
    return y;
}

/* gc_part - ln of the correction at place q, curves and all -> what gc_flags says of it. */
static uint32_t gc_part(uint32_t q, uint32_t c5, uint32_t cell, uint32_t codes, cf *y)
{
    cf d;

    if (!gc_cell(q, c5, cell, y))
        return GF_NONE;
    if (!gc_bend(q, codes, GC_RAWF(RW_AV), GC_RAWF(RW_AI), &d))
        return GF_ON;
    *y = (cf){ y->r + d.r, y->i + d.i };
    return GF_ON | GF_BEND;
}

/* gc_gain - z = a reading as it was measured (the raw record holds its gains and signals) -> 1, f = its correction; 0 = none. */
uint32_t gc_gain(cf z, cf *f)
{
    const uint32_t codes = NE_W(OWN_GC + GC_RAW + RW_C5), hz = NE_W(V_FREQ), func = NE_W(V_FUNC);
    const uint32_t c5 = codes & 7U, c6 = codes >> 8 & 7U, c8 = codes >> 16 & 3U, cell = 8U * c8 + c6;
    struct { uint32_t a, b, own; float w, f; } c;
    uint32_t fl = 0;
    float n;
    cf y, t;

    if (GC && !NE_W(OWN_AMP + AM_ST)) {                 /* (a calibration wants its readings as they are) */
        if (hz != 1000U && ne_a_term(c5, cell, hz, &t) && gc_cell(1, c5, cell, &y)) {
            fl = GF_ON | GF_TERM;
            y = (cf){ y.r - t.r, y.i - t.i };
            if (gc_bend(1, codes, GC_RAWF(RW_AV), GC_RAWF(RW_AI), &t)) {
                t = gc_lnl(hz, codes, GC_RAWF(RW_AV), GC_RAWF(RW_AI));
                y = (cf){ y.r + t.r, y.i + t.i };
                fl |= GF_BEND;
            }
        } else {
            ne_a_fcal(hz, &c.a);
            fl = gc_part(gc_place(c.a), c5, cell, codes, &y);
            if (fl != GF_NONE && c.w != 0.0f) {
                fl &= gc_part(gc_place(c.b), c5, cell, codes, &t);
                y = (cf){ y.r + c.w * (t.r - y.r), y.i + c.w * (t.i - y.i) };
                if (!(fl & GF_ON))
                    fl = GF_NONE;
            }
        }
    }
    NE_W(OWN_GC + GC_FL) = fl;
    if (!(fl & GF_ON))
        return 0;
    if (NE_F(V_BIAS) != 0.0f && func != 2U && (func & 1U || __builtin_fabsf(z.r) + z.i >= 0.0f) && ne_a_ofs(c5, c8, c6, &t))
        y = (cf){ y.r - t.r, y.i - t.i };               /* (R, L; Z only when it is no capacitor) */
    *f = ne_exp(y);
    n = GC_RAWF(RW_SI) / (64.0f * GC_RAWF(RW_AI) * GC_RAWF(RW_AI));
    if (n <= 0.0625f) {                                 /* slices turned by their own current: its noise makes Z too small */
        f->r *= 1.0f + n;
        f->i *= 1.0f + n;
    }
    return 1;
}

/* clip_gain - the correction of a gain pair at a frequency, without the curves; 0 0 = not known (eng_clips.c). */
cf clip_gain(uint32_t c5, uint32_t cell, uint32_t hz)
{
    cf y, t = { 0.0f, 0.0f };

    if ((hz != 1000U && !ne_a_term(c5, cell, hz, &t)) || !gc_1k(c5, cell, &y))
        return (cf){ 0.0f, 0.0f };
    return ne_exp((cf){ y.r - t.r, y.i - t.i });
}

/* ---- one gain, one test level held ---- */

/* gc_free - all automatic again. */
static void gc_free(void)
{
    NE_W(OWN_GC + GC_LOCK) = 0;
    NE_W(OWN_GC + GC_DAMP) = 0;
}

/* gc_key - a key was pressed: nothing is held any more, and a running calibration stops (amp.s). */
void gc_key(void)
{
    gc_free();
    NE_W(OWN_AMP + AM_KEY) = 1;
}

/* gc_barred - 1: not in this state of the meter (another screen, switched off, the old calibration of FNIRSI's). */
static int gc_barred(void)
{
    return NE_W(V_SCREEN) != 1U || NE_W(V_CAL_RUN) || ne_a_ctl() & (NC_OFF | NC_CAL);
}

/* gc_drive - the generator is about to start (eng_hw.c): the test level held (a float's bits), 0 = the one set on the screen. */
uint32_t gc_drive(void)
{
    return NE_W(OWN_GC + GC_LOCK) && !gc_barred() ? NE_W(OWN_GC + GC_DAMP) : 0U;
}

/* gc_step - once per main-loop pass: what is held is let go when it has no place any more. */
void gc_step(void)
{
    if (NE_W(OWN_GC + GC_LOCK) && (gc_barred() || (!NE_W(OWN_AMP + AM_ST) &&    /* a calibration holds and lets go by itself */
                                                   (!usb_dtr() || NE_TICK - NE_W(OWN_GC + GC_TICK) >= GC_HOLD_MS))))
        gc_free();
    if (NE_W(OWN_GC + GC_LOCK))
        return;
    NE_W(OWN_GC + GC_DAMP) = 0;
    if (NE->m.drive && !NE_W(V_CAL_RUN) && !(ne_a_ctl() & NC_CAL))
        meas_restart_dac();                             /* the level on the screen again */
}

/* gc_usb - over USB (eng_usb.c): what 1 = hold the gains x (c5 | c6 << 8 | c8 << 16; all ones: let go), 2 = hold the test level
 * x (a float's bits, 0.05 .. 2.34 V, while gains are held; 0: the one on the screen), 3 = nothing, just look. -> S_... */
uint32_t gc_usb(uint32_t what, uint32_t x)
{
    const union { uint32_t u; float f; } v = { x };
    const uint32_t ctl = ne_a_ctl();
    const int off = (what == 1U && x == 0xFFFFFFU) || (what == 2U && !x);

    if (what < 3U && !off) {
        if (what == 1U ? (x & ~0x030707U) != 0U : !(v.f >= 0.05f && v.f <= 2.34f))
            return S_BAD_ARG;
        if (NE_W(OWN_AMP + AM_ST))
            return S_BUSY;
        if (NE_W(V_CAL_RUN) || ctl & NC_CAL)
            return S_SAFETY;
        if (gc_barred() || (what == 2U && !NE_W(OWN_GC + GC_LOCK)))
            return S_NOT_NOW;
    }
    if (what == 1U && off)
        gc_key();
    else if (what == 1U)
        NE_W(OWN_GC + GC_LOCK) = x | LOCK_ON;
    else if (what == 2U) {
        NE_W(OWN_GC + GC_DAMP) = x;
        if (x || (NE->m.drive && !gc_barred() && !NE_W(OWN_AMP + AM_ST)))
            meas_restart_dac();
    }
    if (NE_W(OWN_GC + GC_LOCK))
        NE_W(OWN_GC + GC_TICK) = NE_TICK;
    return S_OK;
}

/* gc_busy - may a calibration or a write to the flash start now? 0 = yes, else S_...; key = 1: a key pressed over USB is no reason. */
uint32_t gc_busy(uint32_t key)
{
    const uint32_t ctl = ne_a_ctl();

    if (ctl & NC_OFF)
        return S_NOT_NOW;
    if (NE_W(V_CAL_RUN) || ctl & NC_CAL)
        return S_SAFETY;
    if ((ctl & NC_JOB && !(key && ctl & NC_KEY)) || NE_W(OWN_AMP + AM_ST) || NE_W(own_save_flags) & SF_REWRITE_A)
        return S_BUSY;
    return 0;
}

/* gc_flags - for the MEASURE record over USB: GF_.. of the reading shown, + 4 = gains are held. */
uint32_t gc_flags(void)
{
    return NE_W(OWN_GC + GC_FL) | (NE_W(OWN_GC + GC_LOCK) ? GF_HELD : 0U);
}
#endif
