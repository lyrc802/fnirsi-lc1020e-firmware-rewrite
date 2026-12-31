/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_meas.c - the measurement engine measures by itself (engine-plan.md G and H; notes engine-measure.md):
 * ranging, changes of settings and parts, hold, corrections, publishing. On screens
 * 1 and 2, the calibration sweep of the resistors too (amp.s: it locks the cell and sets a test level) and cells
 * locked over USB, and the calibration of cal.s on screen 3 (speed 0).
 *
 * Ranging: a slice (10 ms) tells how large V and I would be at every gain, so the codes are worked out and set
 * at once, not walked to. The cell is the one the calibration has measured: the highest range whose lowest I gain
 * keeps the peak-to-peak value at 3500 counts, then the highest gains that do.
 *   a new part: from the size of the signal and its noise, slice by slice until the cell fits
 *   after that: from the largest p-p of the last 0.1 .. 0.2 s; a cell that fits 3500 .. 3600 stays
 */
#include "eng.h"

#define NM_FIT          3500.0f         /* p-p a cell is chosen for */
#define NM_HI           3600.0f         /* and up to which it is kept */
#define NM_V_MORE       70.0f           /* both so much higher for the voltage: at 3500 its gain changed at 0.25 and 0.5 V exactly, now at 0.255 and 0.51 */
#define NM_ROOM         1.3f            /* back up after a step down only with so much room; after the second not at all */
#define NM_RAIL         64.0f           /* a higher gain must leave so many counts to the rails */
#define NM_PEAK         1850.0f         /* a capacitor's current: its highest sample, reckoned (nm_peak), at most so far from the middle */
#define NM_PEAK_LOW     1150.0f         /*   where it is a bump, not the sine: tall narrow bumps read low from about 1550 seen on; 1150 (1300 up to 1.02.89): 0-3-3 at 0.6 V below 140 Hz was 0.07 .. 0.17 % off */
#define NM_PEAK_MORE    1.1f            /* seen so much higher than reckoned: something else, hum: what is seen counts */
#define NM_PEAK_V       490.0f          /* a bump at the range amplifier, counts at I gain 0 (0.4 V): the 100 kohm range distorts between 0.34 and 0.53 V */
#define NM_UNITS        875.0f          /* units of the DAC a volt of test level (eng_hw.c) */
#define NM_BUMP         1.87f           /* us: width of the current's bump at a step of the generator, without a capacitor's own time */
#define NM_BUCKET_MS    100U
#define NM_CALM_MS      1000U           /* after a step down no small step up for so long */
#define NM_PUB_MS       250U
#define NM_FAST_N       20U             /* FAST: the average grows with the part on, up to so many frames (2 s) */
#define NM_FAST_OFF     5.0f            /*   the last 0.3 s so many standard errors off it: it begins anew */
#define NM_SWEEP_MS     90U             /* the sweep in a locked cell: every frame (0.1 s), so its 8 blocks take 0.8 s, not 2 */
#define NM_OLD_MS       300U            /* the last frame must be younger */
#define NM_NONE_MS      2000U           /* so long without a reading: the no-reading set */
#define NM_CAL_N        10U             /* frames in a reading at speed 0: 1 s */
#define NM_A3           250U            /* p-p of ADC3 without the offset: the current amplifier is overdriven */
#define NM_A3_OFF       100U            /* with it: how far the middle of ADC3 (the amplifier's input) may lie from its rest: a good
                                         * range stays within 20 at any frequency and level, an overdriven one is 280 and more away */
#define NM_V_UP         1.4f            /* volts at the range resistor with the offset: a range is taken below this, */
#define NM_V_DN         1.5f            /*   left above this (it distorts from 1.7 V) */
#define NM_RS           130.0f          /* ohm, the source */
#define NM_AI           1.72e5f         /* counts of current: drive x this x 10^c8 x 2^c6 / (|Z| + 130) */
#define NM_OPEN2        1e10f           /* (100 kohm)^2: no inductor above */
#define NM_WANDER       20e-6f          /* what every reading may wander besides its scatter (E4) */
#define NM_MARK         0x200011FCU     /* 0 = the generator has been started again */
#define NM_REQ          0x200011C4U     /* not 0 = somebody wants the capture started again */
#define NM_PEAKS        0x200011CAU     /* ADC1 max, min, p-p, mid; ADC2; ADC3 */
#define NM_RES          0x20005098U     /* Xs Xp Rs Rp Cs Cp Ls Lp, then R C L |Z| X angle Q D */
#define NM_BIG          1e10f           /* overload, no reading */
#define NM_AMP_N        30U             /* slices the signal's size is taken from above 50 kHz */
#define NM_SWEEP_N      64U             /* the sweep counts each frame as so many samples (amp.s N_BLK, N_NEED: a point ends after */
#define NM_SWEEP_LOW    32U             /*   4.7 s at most), below NE_TURN_HZ as so many (9.4 s) */
#define NM_MO_SEQ       0x2CU           /* OWN_MEAS words others read (engine-spec.md 5) */
#define NM_MO_OVL       0x34U
#define NM_MO_BIAS      0x1CU

typedef struct ne_cf cf;

#ifndef NE_HOST
uint32_t gc_gain(struct ne_cf z, struct ne_cf *f);              /* eng_cal.c */
void ne_a_fcal(uint32_t freq, uint32_t *w);                     /* eng_shim.s */
uint32_t ne_a_cal(uint32_t freq, float *x);
uint32_t ne_a_lead(uint32_t a, uint32_t b, uint32_t level, float *x, float w, float f);
float meas_deg(float y, float x);
uint32_t fn_0800a030(void);             /* above this / 10 ohm nothing is connected */
void own_cmp_judge(void);
void own_ah_tail(void);                 /* the display */
void ds_hold(uint32_t on);
void fn_0800b164(void);                 /* the V gain from its byte, */
void fn_0800af58(void);                 /*   the I gain, */
void fn_080093b8(uint32_t c8);          /*   the range */
#endif

static inline float nm_max(float a, float b) { return a > b ? a : b; }
static inline float nm_abs(float x) { return __builtin_fabsf(x); }
static inline float nm_p(cf a) { return a.r * a.r + a.i * a.i; }
static inline cf nm_mul(cf a, cf b) { return (cf){ a.r * b.r - a.i * b.i, a.r * b.i + a.i * b.r }; }

/* ---- ranging ---- */

/* nm_gain - 2^(c - from) */
static float nm_gain(int c, int from)
{
    return c >= from ? (float)(1U << (c - from)) : 1.0f / (float)(1U << (from - c));
}

/* nm_fits - a channel with this p-p and these extremes, r times larger. */
static int nm_fits(float pp, float r, float lim, uint32_t lo, uint32_t hi)
{
    if (pp * r > lim)
        return 0;
    return r <= 1.0f || (r * ((float)hi - 2048.0f) < 2048.0f - NM_RAIL && r * (2048.0f - (float)lo) < 2048.0f - NM_RAIL);
}

/* what the ranging looks at: a slice, or the largest of the last buckets */
struct nm_see {
    float    pv, pi;                    /* p-p of V and I, counts */
    uint16_t vlo, vhi, ilo, ihi;
};

/* nm_pick - the codes c5 | c6 << 8 | c8 << 16 for what is seen with the codes now; the range is one of bot .. top. */
static uint32_t nm_pick(uint32_t now, const struct nm_see *s, float lim, int bot, int top)
{
    static const float ten[7] = { 1e-3f, 1e-2f, 0.1f, 1.0f, 10.0f, 100.0f, 1e3f };
    const int c5 = (int)(now & 0xFFU), c6 = (int)(now >> 8 & 0xFFU), c8 = (int)(now >> 16);
    int v, r, i;

    for (v = 7; v && !nm_fits(s->pv, nm_gain(v, c5), lim + NM_V_MORE, s->vlo, s->vhi); v--)
        ;
    for (r = top; r > bot && !nm_fits(s->pi, ten[r - c8 + 3] * nm_gain(0, c6), lim, s->ilo, s->ihi); r--)
        ;
    for (i = 7; i && !nm_fits(s->pi, ten[r - c8 + 3] * nm_gain(i, c6), lim, s->ilo, s->ihi); i--)
        ;
    return (uint32_t)v | (uint32_t)i << 8 | (uint32_t)r << 16;
}

/* nm_size - the p-p to expect of a channel at any gain, from one slice: the signal by its bin, noise 6 sigma without that
 * of the converter's steps; a signal of less than a count may not show at all. */
static float nm_size(float a, float noise, uint32_t n)
{
    float x = 2.0f * a + 6.0f * __builtin_sqrtf(nm_max(0.0f, noise - 0.1f)) + 6.0f * __builtin_sqrtf(noise / (NE_HALF_N() * (float)n));

    return a < 2.0f ? nm_max(x, 2.0f * a + 1.2f) : x;
}

/* nm_peak - a capacitor's current is a row of bumps, one at every step of the generator's table: the highest sample against the
 * sine, reckoned as a ceiling from the level, the frequency and the entries of the table, so that the same part gets the same
 * gains every time (what a slice shows changes by some % from wave to wave). 0 = not a capacitor.
 * The entries: NF_STAIRS, so that they change with the frequency only one way; fewer in the plan = taller bumps: those count.
 * tall = the tallest step against the sine: whole units of the DAC; b = the bump of one step alone, against the sine: -> *bump.
 * The limit falls from NM_PEAK (b small: the sine makes the peak) to NM_PEAK_LOW: that is in the answer already. */
static float nm_peak(const struct ne_eng *e, const struct ne_slice *s, float *bump)
{
    const union { uint32_t u; float f; } l = { e->m.drive ? e->m.drive : e->m.level };
    const struct ne_wave *const w = ne_wave(e->m.freq);
    const cf q = nm_mul((cf){ s->vr, s->vi }, (cf){ s->ir, -s->ii });
    const float ii = s->ir * s->ir + s->ii * s->ii, om = 6.2831855e-6f * s->hz;         /* rad per us */
    const float units = NM_UNITS * l.f;
    float t, x, own, b, m;
    uint32_t n;

    if (q.i >= 0.0f || -q.i < q.r || -q.i < -q.r || ii < 4.0f || !w->m || !(units > 1.0f))
        return 0.0f;
    m = (float)NF_STAIRS_HZ / s->hz < (float)NF_STAIRS ? (float)NF_STAIRS_HZ / s->hz : (float)NF_STAIRS;
    if ((float)w->m < m * (float)w->per)
        m = (float)w->m / (float)w->per;
    t = units * 6.2831855f / m;
    n = (uint32_t)t;
    t = (float)(n + ((float)n < t)) / units;
    x = -q.i * ne_factor(s->codes) / ii;                /* ohm */
    own = om * NM_BUMP;
    own = own / (own + NM_RS / x);                      /* the bump's share of the width: a large capacitor charges slowly, flat bumps */
    b = 1.13f * t / (om * NM_BUMP) * own;
    *bump = b;
    t = 1.02f + (__builtin_sqrtf(1.0f + b * b) - 1.0f) + 0.1f * (b < 1.0f ? b : 1.0f) + 0.025f / l.f * own * (s->hz > 3000.0f ? 3000.0f / s->hz : 1.0f);
    return t * NM_PEAK / (NM_PEAK_LOW + (NM_PEAK - NM_PEAK_LOW) * (b > 1.0f ? 1.0f / (b * b) : 1.0f));
}

/* nm_volts - the highest range the DC offset and the level do not overdrive (master file ch. 6). z = V / I with K;
 * known 0: only |z| >= z.r is known. */
static int nm_volts(cf z, int known, float level, int c8)
{
    const cf t = { z.r + NM_RS, z.i };
    const float a2 = nm_p(t);
    float g, v;
    int r = 3;

    if (known && (z.i < 0.0f || a2 > NM_OPEN2))
        g = nm_max(z.r, 0.0f) / nm_max(a2 - NM_RS * t.r, 1.0f);       /* a capacitor passes only what its parallel resistance does */
    else
        g = 1.0f / nm_max(t.r, NM_RS);
    v = 1e5f * (0.5f * g + 1.4142f * level / __builtin_sqrtf(a2));
    for (; r && v > (r == c8 ? NM_V_DN : NM_V_UP); r--)
        v *= 0.1f;
    return r;
}

static void nm_new(struct ne_meas *m)
{
    m->fresh = 1;
    m->pv[0] = m->pv[1] = m->pi[0] = m->pi[1] = 0;
    m->tb = NE_TICK;
    m->out = m->up = m->tries = m->held = 0;
}

/* nm_anew - far from what was there: every range is allowed again, the next reading goes out at once. Not another part. */
static void nm_anew(struct ne_meas *m)
{
    m->cap = 3;
    m->trips = 0;
    m->pub = 0;
}

static void nm_set(struct ne_eng *e, uint32_t now, uint32_t to)
{
    const uint32_t d = now ^ to;

    ne_change(NE_MS_CODES);
    NE_B(0x200011C5U) = (uint8_t)to;
    NE_B(0x200011C6U) = (uint8_t)(to >> 8);
    NE_B(0x200011C8U) = (uint8_t)(to >> 16);
    if (d & 0xFFU)
        fn_0800b164();
    if (d & 0xFF00U)
        fn_0800af58();
    if (d >> 16)
        fn_080093b8(to >> 16);
    e->w_codes = to;
    e->m.moves++;
    e->m.pv[0] = e->m.pv[1] = e->m.pi[0] = e->m.pi[1] = 0;
    e->m.tb = NE_TICK;
    e->m.out = e->m.up = 0;
}

static float nm_total(uint32_t codes)                   /* the whole gain of the current */
{
    static const float ten[4] = { 1.0f, 10.0f, 100.0f, 1e3f };

    return ten[codes >> 16 & 3U] * (float)(1U << (codes >> 8 & 7U));
}

static void nm_peaks(uint32_t a, uint32_t hi, uint32_t lo, float k)
{
    NE_H(a) = (uint16_t)hi;
    NE_H(a + 2U) = (uint16_t)lo;
    NE_H(a + 4U) = (uint16_t)((float)(hi - lo) * k + 0.5f);
    NE_H(a + 6U) = (uint16_t)((hi + lo) / 2U);
}

/* nm_range - one slice of the state now. */
static void nm_range(struct ne_eng *e, const struct ne_slice *s)
{
    struct ne_meas *m = &e->m;
    const uint32_t now = e->w_codes, t = NE_TICK, forced = NE_W(V_RANGE), bias = m->bias;
    const uint32_t hot = s->amax > s->amin ? (uint32_t)s->amax - s->amin : 0U, mid = ((uint32_t)s->amax + s->amin) / 2U;
    const int c8 = (int)(now >> 16);
    /* few samples a period miss the peaks */
    const float pk = s->k == 8U ? 16705.0f / 16384.0f : 1.0f;
    const float av = __builtin_sqrtf(s->vr * s->vr + s->vi * s->vi), ai = __builtin_sqrtf(s->ir * s->ir + s->ii * s->ii);
    const int vclip = s->vmin == 0U || s->vmax >= 4095U, iclip = s->imin == 0U || s->imax >= 4095U;
    int top = 3, bot = 0, big, a3, i;
    struct nm_see w;
    uint32_t to;

    nm_peaks(NM_PEAKS, s->vmax, s->vmin, pk);
    nm_peaks(NM_PEAKS + 8U, s->imax, s->imin, pk);
    nm_peaks(NM_PEAKS + 16U, s->amax, s->amin, 1.0f);

    if (m->tcap && (int32_t)(t - m->tcap) >= 0) {
        m->cap = 3;
        m->tcap = 0;
    }
    if (forced) {
        top = (int)forced - 1;
        bot = top;
    }
    a3 = c8 > 0 && !bias && !forced && hot > NM_A3;
    if (bias) {
        const float k = ne_factor(s->codes), err = 0.05f + 3.0f * __builtin_sqrtf(s->in / (NE_HALF_N() * (float)s->n));
        union { uint32_t u; float f; } l = { m->level };
        cf z = { l.f * NM_AI * nm_total(now) / (ai + err) - NM_RS, 0.0f };
        const int known = ai > 5.0f * err && !vclip && !iclip;
        int most;

        if (known) {
            const cf q = nm_mul((cf){ s->vr, s->vi }, (cf){ s->ir, -s->ii });

            z = (cf){ q.r * k / (ai * ai), q.i * k / (ai * ai) };
        }
        most = nm_volts(z, known, l.f, c8);
        if (most < top)
            top = most;
        bot = top < bot ? top : bot;                    /* by hand too: a lower range than an overdriven one */
        /* the volts decide; this is for a part swapped meanwhile, whose current tells nothing any more */
        if (!m->rest && (!c8 || (known && most >= c8)))
            m->rest = (uint16_t)mid;
        a3 = c8 > 0 && m->rest && (mid > m->rest ? mid - m->rest : m->rest - mid) > NM_A3_OFF;
    }
    if (a3) {                                           /* nothing measured here counts: down, then anew */
        m->cap = (uint8_t)(c8 - 1);
        m->tcap = ++m->trips < 3U ? (t + NM_CALM_MS) | 1U : 0U;
        if (m->trips > 3U)
            m->trips = 3;
        nm_set(e, now, bias ? 0U : now & 0xFFU);
        m->fresh = 1;
        m->tdown = t;
        return;
    }
    if (bias && (vclip || iclip) && now) {              /* the jump of the DC, or a part clipped in: the same without the cap */
        if (!m->fresh && ++m->out < 3U && c8 == 0)
            return;                                     /* (never overdriven there: may be a spike) */
        nm_set(e, now, 0);
        m->fresh = 1;
        m->tdown = t;
        return;
    }
    if (m->cap < top) {
        top = m->cap;
        bot = top < bot ? top : bot;
    }

    w = (struct nm_see){ nm_size(av * pk, s->vn, s->n), nm_size(ai * pk, s->in, s->n), s->vmin, s->vmax, s->imin, s->imax };
    if (!iclip) {
        float b = 0.0f, volts;
        const float most = ai * pk * nm_peak(e, s, &b), seen = nm_max((float)s->imax - 2048.0f, 2048.0f - (float)s->imin);

        if (most > 0.0f && !forced) {                   /* a range whose amplifier the bumps do not overdrive: none of the others is taken */
            for (volts = ai * pk * b / (float)(1U << (now >> 8 & 7U)), i = c8; i < 3; i++)
                volts *= 10.0f;
            for (i = 3; i > bot && volts > NM_PEAK_V; i--)
                volts *= 0.1f;
            top = i < top ? i : top;
        }
        if (most > 0.0f && seen <= most * NM_PEAK_MORE + 4.0f) {
            w.pi = nm_max(2.0f * ai * pk, most * NM_FIT / NM_PEAK);
            w.ilo = 4095U;                              /* the extremes seen set no limit (nm_fits) */
            w.ihi = 0U;
        }
    }
    if (vclip)
        w.pv = 1e9f;                                    /* its lowest gain */
    if (iclip)
        w.pi = 1e9f;
    /* V too large in its lowest gain (from 1.05 V up) is no reason: it cannot go lower, and the current would lose its play */
    big = 2.0f * nm_max(now & 0xFFU ? av * pk - 0.5f * NM_V_MORE : 0.0f, ai * pk) > NM_HI;

    if (m->fresh || big) {
        to = nm_pick(now, &w, NM_FIT, bot, top);
        /* a new part strictly, so that it gets the same cell every time; at the edge noise must not keep it jumping */
        if (!vclip && !iclip && !(m->fresh && m->tries < 3U)) {     /* V and I each for itself: V alone near its edge must not free the current's */
            const uint32_t keep = nm_pick(now, &w, NM_HI, bot, top) ^ now;

            if (!(keep & 0xFFU))
                to = (to & ~0xFFU) | (now & 0xFFU);
            if (!(keep & ~0xFFU))
                to = (to & 0xFFU) | (now & ~0xFFU);
        }
        if (to != now) {
            if (!m->fresh) {
                nm_anew(m);
                m->tries = 0;
            }
            m->tries++;
            nm_set(e, now, to);
            m->fresh = 1;
            return;
        }
        m->fresh = 0;
        m->tb = t;
    } else {
        /* as large as one batch is (1 ms at 1 kHz), as the old engine has it: over the 10 ms of a slice hum swings, and that
         * does no harm. At a rail: too large in any case, yet the signal itself is not big, so one step at a time */
        const float pv = vclip ? nm_max((float)(s->vmax - s->vmin) * pk, NM_HI + NM_V_MORE + 1.0f) : w.pv;
        const float pi = iclip ? nm_max((float)(s->imax - s->imin) * pk, NM_HI + 1.0f) : w.pi;
        const uint16_t uv = (uint16_t)(pv + 0.5f), ui = (uint16_t)(pi + 0.5f);

        m->pv[0] = uv > m->pv[0] ? uv : m->pv[0];
        m->pi[0] = ui > m->pi[0] ? ui : m->pi[0];
        if ((pv > NM_HI + NM_V_MORE && now & 0xFFU) || pi > NM_HI || vclip || iclip) {       /* noise, or DC on its way: three in a row */
            w.pv = pv;
            w.pi = pi;
            to = nm_pick(now, &w, NM_FIT, bot, top);
            if (++m->out >= 3U && to != now) {
                m->held += m->held < 2U;
                nm_set(e, now, to);
                m->tdown = t;
                return;
            }
            if (m->out > 3U)
                m->out = 3;
        } else {
            m->out = 0;
            /* far too small now, twice: something else is connected */
            to = nm_pick(now, &w, NM_FIT, bot, top);
            if (nm_total(to) >= 4.0f * nm_total(now) || (to & 0xFFU) >= (now & 0xFFU) + 2U) {
                if (++m->up >= 2U) {
                    nm_anew(m);
                    nm_set(e, now, to);
                    m->fresh = m->tries = 1;
                    return;
                }
            } else
                m->up = 0;
        }
        if (t - m->tb >= NM_BUCKET_MS) {
            const int full = m->pv[1] != 0U;

            w.pv = (float)(m->pv[0] > m->pv[1] ? m->pv[0] : m->pv[1]);
            w.pi = (float)(m->pi[0] > m->pi[1] ? m->pi[0] : m->pi[1]);
            m->pv[1] = m->pv[0];
            m->pi[1] = m->pi[0];
            m->pv[0] = m->pi[0] = 0;
            m->tb = t;
            if (full && !m->out && t - m->tdown >= NM_CALM_MS && m->held < 2U) {
                w.pv *= m->held ? NM_ROOM : 1.0f;
                w.pi *= m->held ? NM_ROOM : 1.0f;
                to = nm_pick(now, &w, NM_FIT, bot, top);
                if (to != now && nm_pick(now, &w, NM_HI, bot, top) != now &&
                    (nm_total(to) > nm_total(now) || (to & 0xFFU) > (now & 0xFFU))) {   /* only for a step up: down is for three
                                                                                         * in a row */
                    nm_set(e, now, to);
                    return;
                }
            }
        }
    }
    /* the cell stays: at a rail in it = overloaded */
    if (!vclip && !iclip) {
        m->over = m->said = 0;
        NE_W(OWN_MEAS + NM_MO_OVL) = 0;
    } else if (m->over < 3U)
        m->over++;
}

/* nm_locked - one slice in a cell that amp.s or USB holds: nothing ranges. A slice at a rail is not used anyway, so its extremes
 * do not count against the point; ADC3 only when two in a row say so (a spike comes near the limit, an overdriven amplifier
 * stays far above it). */
static void nm_locked(struct ne_meas *m, const struct ne_slice *s)
{
    const uint32_t hot = s->amax > s->amin ? (uint32_t)s->amax - s->amin : 0U;

    nm_peaks(NM_PEAKS + 16U, s->amin + (hot < m->hot ? hot : m->hot), s->amin, 1.0f);
    m->hot = (uint16_t)hot;
    m->fresh = 0;                                       /* (nothing to find: a reading may go out) */
    if (s->flags & NE_F_CLIP) {
        m->over += m->over < 3U;
        return;
    }
    m->over = 0;
    nm_peaks(NM_PEAKS, s->vmax, s->vmin, 1.0f);
    nm_peaks(NM_PEAKS + 8U, s->imax, s->imin, 1.0f);
}

/* ---- publishing ---- */

/* nm_at - an address the compiler may not take apart: (base / 4 + j) * 4 would hold a constant that looks like flash
 * (tests/check_never_brick.py A9). */
static inline uint32_t nm_at(uint32_t a)
{
    __asm__ volatile ("" : "+r" (a));
    return a;
}

static float nm_ratio(float a, float b)                 /* a / b; an infinity with the sign of a for b = 0 */
{
    return b == 0.0f ? __builtin_copysignf(__builtin_inff(), a) : a / b;
}

/* nm_out - the end of every publish. */
static void nm_out(struct ne_meas *m)
{
    const uint32_t type = NE_W(V_CMP_TYPE);

    if ((float)(fn_0800a030() / 10U) < NE_F(V_Z))
        NE_B(0x2000000BU) = 1;
    else if (NE_B(0x2000000BU)) {
        NE_B(0x2000000BU) = 0;
        NE_W(0x2000511CU) = 0;
    }
    if (type >= 1U && type <= 3U)
        NE_F(V_CMP_VALUE) = NE_F(nm_at(V_R) + 4U * (type - 1U));
    NE_W(OWN_FUNC + MF_PSEQ) = NE_W(OWN_FUNC + MF_PSEQ) + 1U;
    own_cmp_judge();
    own_ah_tail();
    NE_W(V_NO_READING) = 0;
    NE_W(V_NO_READ_CNT) = 0;
    NE_W(0x20001200U) = 1;
    NE_W(0x20001200U) = 0;
    m->tpub = NE_TICK;
}

/* nm_none - overload, or no reading. */
static void nm_none(struct ne_meas *m)
{
    static const uint32_t at[7] = { V_R, V_C, V_L, V_Z, V_X, V_Q, V_D };

    for (uint32_t j = 0; j < 7U; j++)
        NE_F(at[j]) = NM_BIG;
    NE_F(V_THETA) = -400.0f;
    nm_out(m);
}

/* nm_raw - the raw record (engine-spec.md 6): the corrections take the amplitudes and codes from it. */
static void nm_raw(const struct ne_eng *e, cf z, float av, float ai, float in, uint32_t n)
{
    const uint32_t r = OWN_GC + GC_RAW, w = NE_W(OWN_MEAS + NM_MO_SEQ) + 1U;

    NE_W(OWN_MEAS + NM_MO_SEQ) = w;
    NE_W(r + RW_WIN) = w;
    NE_W(r + RW_C5) = e->w_codes | (NE_W(OWN_GC + GC_LOCK) & LOCK_ON);
    NE_W(r + RW_FREQ) = e->m.freq;
    NE_W(r + RW_LEVEL) = e->m.level;
    NE_W(r + RW_BIAS) = e->m.bias;
    NE_H(r + RW_N) = (uint16_t)(n < 0xFFFFU ? n : 0xFFFFU);
    NE_B(r + RW_CLS) = 3;                               /* resolved; the reference is I */
    NE_B(r + RW_FL) = (uint8_t)((n ? 0U : 3U) | (e->m.clamped ? RFL_DCLAMP : 0U));     /* n 0: overloaded */
    NE_W(OWN_GC + GC_RFL) = 0;
    NE_F(r + RW_ZR) = z.r;
    NE_F(r + RW_ZI) = z.i;
    NE_F(r + RW_AV) = av;
    NE_F(r + RW_AI) = ai;
    /* the correction for a reference that carries noise itself: here only where slices are turned by their own current */
    NE_F(r + RW_SV) = 0.0f;
    NE_F(r + RW_SI) = in;
    for (uint32_t j = 0; j < 2U; j++) {
        NE_H(r + RW_MAX1 + 6U * j) = NE_H(NM_PEAKS + 8U * j);
        NE_H(r + RW_MIN1 + 6U * j) = NE_H(NM_PEAKS + 8U * j + 2U);
        NE_H(r + RW_MID1 + 6U * j) = NE_H(NM_PEAKS + 8U * j + 6U);
    }
    NE_W(r + RW_TAMP) = e->m.drive;
}

/* nm_polar - what the corrections start from: Re, Im, size, angle in degrees, cos, sin. */
static void nm_polar(cf z, float *x)
{
    const float a = __builtin_sqrtf(nm_p(z));

    x[0] = z.r;
    x[1] = z.i;
    x[2] = a;
    x[3] = a > 0.0f ? meas_deg(z.i, z.r) : 0.0f;
    x[4] = a > 0.0f ? z.r / a : 1.0f;
    x[5] = a > 0.0f ? z.i / a : 0.0f;
}

/* nm_correct - gain, then short and open; x = angle, cos, sin, size. 0 = the overload set. */
static int nm_correct(cf z, float *x)
{
    struct { uint32_t a, b, own; float w, f; } c;
    float y[6];
    cf f;
    uint32_t r = 0;
    const uint32_t gain = gc_gain(z, &f);

    if (gain) {
        const uint32_t r = OWN_GC + GC_RAW, held = NE_W(r + RW_TAMP);

        z = ne_path_z(ne_clip_path(), z, own_fact(NE_W(V_FREQ)), NE_W(r + RW_C5) & 7U, fit_ln((held ? NE_F(r + RW_TAMP) : NE_F(V_LEVEL)) / 0.35f), NE_F(r + RW_AV), NE_F(r + RW_AI));
        z = nm_mul(z, f);
    }
    if (!(nm_p(z) < 1e30f))                             /* (not a number either) */
        return 0;
    ne_a_fcal(NE_W(V_FREQ), &c.a);
    nm_polar(z, x);
    if (!c.own && gain && NE_W(V_SCREEN) != 3U) {       /* (the calibration screen: as it is stored, not compensated) */
        r = ne_a_lead(c.a, c.b, NE_W(V_LEVEL), x, c.w, c.f);
        if (r)
            return r == 1U;
        nm_polar(z, x);
    }
    if (ne_a_cal(c.a, x))
        return 0;
    if (c.w == 0.0f)
        return 1;
    nm_polar(z, y);                                     /* between two entries: the two results blended */
    if (ne_a_cal(c.b, y))
        return 0;
    f = (cf){ x[3] * x[1] + c.w * (y[3] * y[1] - x[3] * x[1]), x[3] * x[2] + c.w * (y[3] * y[2] - x[3] * x[2]) };
    nm_polar(f, y);
    x[0] = y[3];
    x[1] = y[4];
    x[2] = y[5];
    x[3] = y[2];
    return 1;
}

/* nm_serpar - 1 = parallel: above 10 kohm, below 1 kohm not, between as it was (at first by 3162 ohm). */
static uint32_t nm_serpar(float a)
{
    const uint32_t c = NE_W(V_CIRCUIT), was = NE_W(OWN_FUNC + MF_SP);
    uint32_t p = was ? was - 1U : a >= 3162.28f;

    if (a > 1e4f)
        p = 1;
    else if (a < 1e3f)
        p = 0;
    NE_W(OWN_FUNC + MF_SP) = p + 1U;
    return c == 1U ? 0U : c == 2U ? 1U : p;
}

/* nm_put - a raw reading z (ohm, with K) corrected, worked out and published. */
static void nm_put(struct ne_eng *e, cf z, float av, float ai, float in, uint32_t n)
{
    const float w = 6.2831855f * e->hz;
    const uint32_t res = nm_at(NM_RES);
    float x[6], a, xs, rs;
    uint32_t p;

    nm_raw(e, z, av, ai, in, n);
    if (!nm_correct(z, x)) {
        nm_none(&e->m);
        return;
    }
    a = x[3];
    rs = a * x[1];
    xs = a * x[2];
    p = nm_serpar(a);
    NE_F(res) = xs;
    NE_F(res + 4U) = nm_ratio(a, x[2]);
    NE_F(res + 8U) = rs;
    NE_F(res + 12U) = nm_ratio(a, x[1]);
    for (uint32_t j = 0; j < 2U; j++) {
        const float q = NE_F(res + 4U * j);

        NE_F(res + 16U + 4U * j) = nm_ratio(-1e9f, w * q);
        NE_F(res + 24U + 4U * j) = q * 1e6f / w;
    }
    NE_W(V_SERPAR) = p;
    NE_F(V_R) = NE_F(res + 8U + 4U * p);
    NE_F(V_C) = NE_F(res + 16U + 4U * p);
    NE_F(V_L) = NE_F(res + 24U + 4U * p);
    NE_F(V_Z) = a;
    NE_F(V_X) = xs;
    NE_F(V_THETA) = x[0];
    NE_F(V_Q) = xs == 0.0f ? 0.0f : nm_abs(nm_ratio(xs, rs));
    NE_F(V_D) = rs == 0.0f ? 0.0f : nm_abs(nm_ratio(rs, xs));
    NE_W(0x200011F4U) = n;
    nm_out(&e->m);
}

/* nm_error - the standard error of the mean of the last 3 frames: their scatter, mixed with what the noise outside the bin says. */
static cf nm_error(const struct ne_core *c, cf z)
{
    const struct ne_frame *l = &c->last[c->nl - 3U];
    const float s0 = nm_max(l[0].noise, nm_max(l[1].noise, l[2].noise));
    float r = 6.0f * s0 * s0, i = r;

    for (uint32_t j = 0; j < 3U; j++) {
        const cf d = nm_mul(l[j].i, z);                 /* V = z I / K */
        const cf q = nm_mul((cf){ l[j].v.r * c->k - d.r, l[j].v.i * c->k - d.i }, (cf){ d.r, -d.i });
        const float g = 1.0f / nm_p(d);

        r += q.r * q.r * g * g;
        i += q.i * q.i * g * g;
    }
    return (cf){ __builtin_sqrtf(r / 24.0f), __builtin_sqrtf(i / 24.0f) };
}

/* nm_amp - |V| and |I|, counts, that the corrections are looked up with. Above 50 kHz a slice in which USB made the generator
 * slip is too small by up to a tenth (its Z is right), so there the median of 0.3 s, not the mean. */
static void nm_amp(const struct ne_eng *e, float *av, float *ai)
{
    const struct ne_core *c = &e->core;
    const uint32_t head = e->head;
    struct ne_slice s;
    float v[NM_AMP_N], i[NM_AMP_N];
    uint32_t n = 0;

    for (uint32_t j = c->nl - 3U; j < c->nl; j++) {
        *av += __builtin_sqrtf(nm_p(c->last[j].v)) / 3.0f;
        *ai += __builtin_sqrtf(nm_p(c->last[j].i)) / 3.0f;
    }
    if (e->hz <= 50e3f || head < NM_AMP_N)
        return;
    for (uint32_t j = head - NM_AMP_N; j != head; j++) {
        if (ne_get(j, &s) <= 0 || s.state != c->state || s.flags & (NE_F_CLIP | NE_F_LOST))
            continue;
        v[n] = __builtin_sqrtf(s.vr * s.vr + s.vi * s.vi);
        i[n++] = __builtin_sqrtf(s.ir * s.ir + s.ii * s.ii);
    }
    if (n >= NM_AMP_N / 2U) {
        *av = ne_median(v, n);
        *ai = ne_median(i, n);
    }
}

/* nm_fast - FAST: the average of what came since the part was clipped in or its value moved, NM_FAST_N frames at most
 * -> how many frames, z; 3 = the last three alone (z not written). The window itself (eng_core.c) starts over only when
 * the value is 1 % off: here also when the last three are off by clearly more than their noise. */
static uint32_t nm_fast(struct ne_meas *m, struct ne_core *c, cf *z)
{
    uint32_t n = c->frames - m->cut;
    cf now, e, d;
    float a;

    n = n < c->wn ? n : c->wn;
    n = n < NM_FAST_N ? n : NM_FAST_N;
    if (n <= 3U || !ne_core_last(c, n, z))
        return 3;
    ne_core_fast(c, 3, &now);
    e = nm_error(c, now);
    d = (cf){ now.r - z->r, now.i - z->i };
    a = NM_FAST_OFF * nm_max(nm_max(e.r, e.i), NM_WANDER);
    if (nm_p(d) <= a * a * nm_p(*z))
        return n;
    m->cut = c->frames - 3U;
    return 3;
}

/* nm_window - speed 0 (cal.s: Short, Open, FNIRSI's references): every reading is a second of its own, none shares a frame
 * with the one before: cal.s judges a point by how far they scatter. */
static void nm_window(struct ne_eng *e)
{
    struct ne_meas *m = &e->m;
    struct ne_core *c = &e->core;
    float av = 0.0f, ai = 0.0f;
    cf z;

    if (c->state != (uint16_t)e->state || m->fresh || !c->ready || c->frames - m->cal < NM_CAL_N || !ne_core_last(c, NM_CAL_N, &z)) {
        if (NE_TICK - m->tpub >= NM_NONE_MS)
            nm_none(m);
        return;
    }
    m->cal = c->frames;
    nm_amp(e, &av, &ai);
    ne_amps(z, c->k, &av, &ai);
    e->from = NE_BY_EST;
    m->pub = 1;
    nm_put(e, z, av, ai, 0.0f, NM_CAL_N * e->fm);
}

/* nm_publish - a reading, when one is due. */
static void nm_publish(struct ne_eng *e)
{
    struct ne_meas *m = &e->m;
    struct ne_core *c = &e->core;
    const uint32_t t = NE_TICK, prec = m->speed == SPEED_PREC;
    const int same = c->state == (uint16_t)e->state;
    const uint32_t held = NE_W(OWN_GC + GC_LOCK), locked = m->sweep && held;     /* held: over USB, or by the sweep */
    cf z, se = { 0.0f, 0.0f };
    float av = 0.0f, ai = 0.0f, in = 0.0f;
    uint32_t n;

    if (c->parts != m->parts) {                         /* clipped in after an open: view.s shows MEASURING again */
        m->parts = c->parts;
        nm_anew(m);
        m->held = 0;
        NE_W(OWN_FUNC + MF_PCHG) = NE_W(OWN_FUNC + MF_PCHG) + 1U;
    }
    if (same && c->ready)
        NE_W(OWN_FUNC + MF_BIASP) = 0;
    if (NE_W(V_HOLD)) {
        m->tpub = t;
        return;
    }
    if (m->over >= 3U && held) {                        /* amp.s and the tools want to hear it again and again */
        if (t - m->tpub >= NM_PUB_MS) {
            m->tpub = t;
            nm_raw(e, (cf){ __builtin_nanf(""), __builtin_nanf("") }, __builtin_nanf(""), __builtin_nanf(""), 0.0f, 0);
            if (!locked && !m->said) {
                m->said = 1;
                nm_none(m);
            }
        }
        NE_W(OWN_GC + GC_RFL) |= 2U;
        return;
    }
    if (m->over >= 3U) {
        if (!m->said) {
            m->said = 1;
            NE_W(OWN_MEAS + NM_MO_OVL) = 3;
            nm_anew(m);
            nm_none(m);
        }
        m->tpub = t;                                    /* once; nothing more while it lasts */
        return;
    }
    if (!m->speed && !m->sweep) {
        nm_window(e);
        return;
    }
    if (m->pub && t - m->tpub < (locked ? NM_SWEEP_MS : NM_PUB_MS))
        return;
    if (!same || m->fresh || c->nl < 3U || (c->ready && c->since < 2U) || t - c->last[c->nl - 1U].tick >= NM_OLD_MS ||
        (NE_W(OWN_FUNC + MF_BIASP) && m->screen != 1U)) {
        if (t - m->tpub >= NM_NONE_MS && !locked)
            nm_none(m);
        return;
    }
    n = prec ? ne_core_est(c, &z, &se) : 0U;
    if (m->sweep && !n)                                 /* only settled readings */
        return;
    if (locked && m->pub && n == m->frames)             /* no frame since */
        return;
    m->frames = (uint16_t)n;
    if (n) {
        e->from = NE_BY_EST;
        se.r = __builtin_sqrtf(se.r * se.r + NM_WANDER * NM_WANDER);
        se.i = __builtin_sqrtf(se.i * se.i + NM_WANDER * NM_WANDER);
    } else {
        n = prec ? 3U : nm_fast(m, c, &z);
        if (n == 3U)
            ne_core_fast(c, 3, &z);
        e->from = NE_BY_FAST;
        if (prec) {
            se = nm_error(c, z);
            se.r = __builtin_sqrtf(se.r * se.r + NM_WANDER * NM_WANDER);
            se.i = __builtin_sqrtf(se.i * se.i + NM_WANDER * NM_WANDER);
        }
    }
    e->se = se;
    NE_F(OWN_PREC + PR_SER) = se.r;                     /* 0 at FAST: no limit to the digits */
    NE_F(OWN_ENG + EN_SEP) = se.i;
    nm_amp(e, &av, &ai);
    ne_amps(z, c->k, &av, &ai);
    if (e->hz > 50e3f && e->fm)                         /* the noise power a slice's current usually carries, all its batches */
        in = (float)(uint32_t)(e->iu >> 10) * 1024.0f / (float)(e->nb * e->nb) * (float)e->fs / (float)e->fm;     /* together: not that of one */
                                                                                                /* slice, USB scrambles some */
    m->pub = 1;
    nm_put(e, z, av, ai, in, n * (!m->sweep ? e->fm : e->hz < NE_TURN_HZ ? NM_SWEEP_LOW : NM_SWEEP_N));
    if (NE_W(OWN_AMP + AM_ST) == AS_SETTLE && ne_core_fast(c, 3, &z)) {    /* has the resistor settled? The window lags behind; what */
        NE_F(OWN_GC + GC_RAW + RW_ZR) = z.r;                         /*   is shown (the factory's reading) is the window's */
        NE_F(OWN_GC + GC_RAW + RW_ZI) = z.i;
    }
}

/* ---- once per main-loop pass ---- */

/* ne_mine - may it measure now? Not on other screens, nor while the fit of the resistors runs. */
int ne_mine(void)
{
    const uint32_t s = NE_W(V_SCREEN), a = NE_W(OWN_AMP + AM_ST);

    return s >= 1U && s <= 3U && a < AS_FIT;
}

/* ne_point - see eng.h. Even in the same cell at the same level nothing of before counts. With the offset on a gain step moves
 * the DC: the point waits until that has settled. */
void ne_point(void)
{
    struct ne_eng *e = NE;
    struct ne_meas *m = &e->m;

    if (!m->own || !ne_mine())
        return;
    ne_core_run();
    ne_change(0);
    m->pub = m->over = m->said = 0;
    m->hot = 0;
    m->tpub = NE_TICK;
    if (NE_W(V_BIAS))
        e->core.dc = 1;
}

/* nm_hold - a hold ends when frequency, level, offset, range, speed or circuit changes. */
static void nm_hold(void)
{
    static const uint32_t at[6] = { V_FREQ, V_LEVEL, V_BIAS, V_RANGE, V_SPEED, V_CIRCUIT };
    int moved = 0;

    if (!NE_W(V_HOLD)) {
        NE_W(OWN_FUNC + MF_HOLDP) = 0;
        return;
    }
    for (uint32_t j = 0; j < 6U; j++) {
        const uint32_t w = NE_W(at[j]);

        moved |= w != NE_W(OWN_FUNC + MF_HL + 4U * j);
        NE_W(OWN_FUNC + MF_HL + 4U * j) = w;
    }
    if (moved && NE_W(OWN_FUNC + MF_HOLDP)) {
        ds_hold(0);
        NE_W(OWN_FUNC + MF_HOLDP) = 0;
    } else
        NE_W(OWN_FUNC + MF_HOLDP) = 1;
}

/* nm_begin - the generator has started with other settings, or again: nothing of before counts. */
static void nm_begin(struct ne_meas *m)
{
    if (m->bias != NE_W(OWN_MEAS + NM_MO_BIAS)) {
        NE_W(OWN_MEAS + NM_MO_BIAS) = m->bias;
        NE_W(OWN_FUNC + MF_BIASP) = 1;
        NE_W(OWN_FUNC + MF_BT0) = NE_TICK;
    }
    NE_W(OWN_FUNC + MF_SP) = 0;
    NE_W(OWN_FUNC + MF_AUTO) = 0;
    m->pub = m->over = m->said = 0;
    m->cap = 3;
    m->trips = 0;
    m->rest = 0;
    m->tcap = m->tset = 0;
    m->tpub = NE_TICK;
    nm_new(m);
}

void ne_measure(void)
{
    struct ne_eng *e = NE;
    struct ne_meas *m = &e->m;
    struct ne_slice s;
    const uint32_t screen = NE_W(V_SCREEN);
    uint32_t lock;
    int r;

    if (!ne_mine()) {
        e->core.still = m->sweep = 0;
        if (screen >= 1U && screen <= 3U)               /* the fit: a new start after it */
            m->own = 0;
        return;
    }
    if (!m->own || NE_B(NM_REQ) || NE_MAINS50() != m->mains) {
        m->own = 1;                                     /* taken over, somebody else has touched the capture, or other mains */
        m->mains = (uint16_t)NE_MAINS50();
        NE_B(NM_REQ) = 0;
        meas_restart_dac();
    }
    nm_hold();
    if (!NE_W(NM_MARK)) {
        NE_W(NM_MARK) = 1;
        nm_begin(m);
    }
    if (NE_W(V_SPEED) != m->speed || screen != m->screen) {
        m->speed = NE_W(V_SPEED);
        m->screen = screen;
        ne_change(NE_MS_CODES);
        m->pub = 0;
        nm_new(m);
    }
    if (NE_W(V_RANGE) != m->range) {
        m->range = NE_W(V_RANGE);
        nm_new(m);
    }
    /* a word written alone: its writer starts the generator again; should it not, this does */
    if (NE_W(V_FREQ) != m->freq || NE_W(V_LEVEL) != m->level || NE_W(V_BIAS) != m->bias) {
        if (!m->tset)
            m->tset = NE_TICK | 1U;
        else if ((int32_t)(NE_TICK - m->tset) >= 500)
            meas_restart_dac();
        return;
    }
    m->tset = 0;
    m->sweep = NE_W(OWN_AMP + AM_ST) != 0U;
    e->core.still = m->sweep || NE_W(V_CAL_RUN);
    lock = NE_W(OWN_GC + GC_LOCK);
#ifndef NE_HOST
    if (!e->tab0 && NE_TICK > 3000U && screen == 1U && !m->sweep && !lock && !NE_W(OWN_AUI)) {   /* (USB has got going: the flash holds it up); AU_MODE: no calibration screen is open */
        e->tab0 = 1;                                    /* once a start: no correction stored -> FNIRSI's table as one curve */
        if (!ne_tab_own() && ne_tab_begin(3))
            return;
    }
#endif
    if (m->lock && !lock)                               /* released: ranging as for a new part */
        nm_new(m);
    m->lock = lock != 0U;
    if (lock && (lock & 0xFFFFFFU) != e->w_codes)
        nm_set(e, e->w_codes, lock & 0xFFFFFFU);
    while ((r = ne_get(m->seq, &s)) != 0) {
        if (r < 0) {
            m->seq = e->head - NE_SLICES + 8U;
            continue;
        }
        m->seq++;
        NE_W(OWN_MEAS + MO_TARM) = s.tick;
        if (s.state == (uint16_t)e->state && !(s.flags & NE_F_LOST)) {
            if (lock)
                nm_locked(m, &s);
            else
                nm_range(e, &s);
        }
    }
    ne_core_run();
    nm_publish(e);
}

#ifdef NE_HOST
/* ne_tab_own - eng_tab.c's, as if the seven resistors were stored. */
uint32_t ne_tab_own(void)
{
    return 2;
}

/* nh_restart - meas_restart_dac as the tests need it. */
void nh_restart(void)
{
    struct ne_eng *e = NE;

    nh_again++;
    if (!e->m.own)
        return;
    ne_change(NE_MS_SET);
    e->m.freq = NE_W(V_FREQ);
    e->m.level = NE_W(V_LEVEL);
    e->m.bias = NE_W(V_BIAS);
    e->w_codes = nh_codes;
    NE_W(NM_MARK) = 0;
}
#endif
