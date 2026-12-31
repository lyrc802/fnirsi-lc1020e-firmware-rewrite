/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_self.c - the meter calibrates itself with five ordinary resistors: 10 ohm, 1, 10, 100 kohm, 1 Mohm, their ohms not known.
 *
 * Measured (amp.s does each point): each resistor held in the gains and levels of sf_list, one level after the other, each through
 * ten frequencies. One fit makes of it, as ln of size and as angle:
 *   - at each frequency a number for each V gain and each (I gain, range),
 *   - ONE bend for all of them over the volts at the range amplifier (I counts / 1746 / I gain), a little less at high frequencies,
 *   - one curve over the counts of V, one over those of I (the converter),
 *   - the ohms of the five; the height only from FNIRSI's own three points in the meter (1, 10, 100 kohm, 0.3 V, 1 kHz).
 * A capacitor's current comes in spikes: the curves then go by what those amount to (sf_strength), not by the sine.
 * Between frequencies and knots only equations and smooth curves. No number of any one meter is in here.
 * With the 0.5 V offset the DC through a resistor stands at the range amplifier too: a second small fit (below, "the offset"), after the
 * first and beside it: the settings marked D in the list are read again with an offset, what that changes is one curve over the volts.
 * The laptop model it follows: tools/ppm/small_cal.py, offset_cal.py of the notes (2b1b2h11). Too many unknowns for the RAM at once: the numbers of a
 * frequency are eliminated before the next is read, only what all have in common stays; then each frequency alone, that known. */
#include "eng.h"

typedef struct ne_cf cf;

#define SF_NF           10U
#define SF_GAINS        40U             /* V gains 8, then 8 x range + I gain */
#define SF_NU           6U              /* knots of the bend, the first is 0 */
#define SF_NC           7U              /* knots of the counts, the first is 0 */
#define SF_NP           5U
#define SF_NV           8U              /* knots of the offset's curve, on each side of 0 V */
#define SF_NO           (2U * SF_NV)
#define SF_BC           (SF_NU - 1U + 2U * (SF_NC - 1U))        /* 17 */
#define SF_S0           (SF_BC + 1U + SF_NP)    /* size: bend, V, I counts; the bend's frequency number; ohms */
#define SF_S1           (2U * SF_BC + 1U)       /* angle: each x (1, f); the resistors' own C */
#define SF_NMAX         (SF_GAINS + SF_S1)
#define SF_Q1K          3U              /* 1 kHz in sf_hz */
#define SF_ROUNDS       4U
#define SF_OWN_C        0.31e-12f       /* F, a wired resistor beside the empty socket; what differs is found */
#define SF_MAGIC        0x33464C53U     /* "SLF3"; "SLF1", "SLF2" (30 Dec 2026, eight frequencies) are not read any more */
#define SF_PAGE         28U             /* clips.s clip_page: 2 x 2 pages */
#define AW_FITNONE      11U
#define AW_FITCOV       16U
#define AW_FITRDY       15U
#define FR_POOR         0x100U
#define SF_MARK         0x51U           /* byte 0 of an end record (amp.s): a run of this list */

struct sf_rec {
    uint32_t magic, crc, seq;
    uint32_t hasv, hasi;                /* bit gain */
    float    k, left;                   /* the bend x (1 + k (f / 100 kHz)^1.5); ln, rms */
    float    ohm[SF_NP];
    float    g[2][SF_GAINS][SF_NF];
    float    s[2][2U * SF_BC];          /* size: the first SF_BC */
    struct sf_ofs {                     /* what the offset adds */
        uint32_t has;                   /* 1: found */
        float    left;                  /* ln, rms */
        float    c[2][SF_NO];           /* size; angle at 100 kHz: volts below 0, above */
        float    k[2][2];               /* at 100 kHz x this: ranges 100 ohm .. 10 kohm, 100 kohm */
    } o;
};

static const float sf_hz[SF_NF] = { 20.0f, 50.0f, 100.0f, 1e3f, 1e4f, 2e4f, 3e4f, 5e4f, 69231.0f, 1e5f };
#ifndef NE_HOST
static const
#endif
float sf_nom[SF_NP] = { 10.0f, 1e3f, 1e4f, 1e5f, 1e6f };
static const float sf_lnu[SF_NU] = { -3.5065579f, -2.8134107f, -2.1202635f, -1.3862944f, -0.6931472f, 0.0f };   /* .03 .06 .12 .25 .5 1 V */
static const float sf_cnt[SF_NC] = { 100.0f, 200.0f, 400.0f, 700.0f, 1100.0f, 1500.0f, 1800.0f };

static const float sf_lnv[SF_NV] = { -4.6051702f, -3.5065579f, -2.5257286f, -1.6094379f, -0.9162907f, -0.3566749f, 0.0953102f, 0.4700036f };        /* .01 .03 .08 .2 .4 .7 1.1 1.6 V */
static const float sf_dcv[4] = { 0.0f, 0.5f, 0.2f, 0.1f };      /* the offsets of the list; no more: a record's phase 3 marks the special ones (recs.s) */

struct ne_cf ne_exp(struct ne_cf x);                                                             /* eng_cal.c */
float gc_over(const float *f, float *y, uint32_t n, float at, uint32_t lo, uint32_t m);
float fit_ln(float x);                                                                          /* fit.s */

/* ---- what a reading depends on ---- */

/* sf_knots - w: how much each of n knots x counts at `at`: cubics that meet with one slope, that of the neighbors; beyond an end the end. */
static void sf_knots(const float *x, uint32_t n, float at, float *w)
{
    uint32_t i = 0;
    float h, u, a, b;

    for (uint32_t j = 0; j < n; j++)
        w[j] = 0.0f;
    if (!(at > x[0]))
        at = x[0];
    if (at > x[n - 1U])
        at = x[n - 1U];
    while (i < n - 2U && at >= x[i + 1U])
        i++;
    h = x[i + 1U] - x[i];
    u = (at - x[i]) / h;
    a = u * (1.0f - u) * (1.0f - u) * h;                /* of the slope at i, at i + 1 */
    b = -u * u * (1.0f - u) * h;
    w[i] += 1.0f - u * u * (3.0f - 2.0f * u);
    w[i + 1U] += u * u * (3.0f - 2.0f * u);
    for (uint32_t k = 0; k < 2U; k++) {
        const uint32_t p = i + k, lo = p ? p - 1U : 0U, hi = p < n - 1U ? p + 1U : p;
        const float s = (k ? b : a) / (x[hi] - x[lo]);

        w[hi] += s;
        w[lo] -= s;
    }
}

/* sf_curves - o[SF_BC]: the weights of the bend's and the counts' knots, v and i counts, I gain c6. */
static void sf_curves(float *o, uint32_t c6, float v, float i)
{
    float w[SF_NC];

    sf_knots(sf_lnu, SF_NU, fit_ln((i > 1.0f ? i : 1.0f) / (1746.0f * (float)(1U << c6))), w);
    for (uint32_t j = 1; j < SF_NU; j++)
        o[j - 1U] = w[j];
    for (uint32_t k = 0; k < 2U; k++) {
        sf_knots(sf_cnt, SF_NC, k ? i : v, w);
        for (uint32_t j = 1; j < SF_NC; j++)
            o[SF_NU - 2U + k * (SF_NC - 1U) + j] = w[j];
    }
}

static float sf_f15(float f)
{
    const float g = 1e-5f * f;

    return g * __builtin_sqrtf(g);
}

/* sf_strength - what a sine of s counts that comes as spikes dying away, their tops at p, amounts to in a curve over the logarithm of
 * the signal, averaged over the charge. r = a step's length over the spike's time follows from p / s = r / (1 - e^-r). */
static float sf_ex(float x)                             /* e^-x, x 0 .. 40 */
{
    uint32_t n = 0;
    cf e;

    while (x > 0.5f) {
        x *= 0.5f;
        n++;
    }
    e = ne_exp((cf){ -x, 0.0f });
    while (n--)
        e.r *= e.r;
    return e.r;
}

float ne_self_strength(float s, float p)
{
    const float q = p / s;
    float r, e;

    if (!(s > 0.0f) || !(q > 1.001f))
        return s;
    r = q < 2.0f ? 2.0f * (q - 1.0f) : q;
    for (uint32_t j = 0; j < 12U; j++) {                /* Newton: r - q (1 - e^-r) = 0, the root above 0 */
        e = sf_ex(r > 40.0f ? 40.0f : r);
        r -= (r - q * (1.0f - e)) / (1.0f - q * e);
        if (!(r > 1e-3f))
            r = 1e-3f;
    }
    if (r > 40.0f)
        return p * 0.36787944f;
    e = sf_ex(r);
    r = 1.0f - r * e / (1.0f - e);                      /* p e^-(1 - r e^-r / (1 - e^-r)) */
    return p * sf_ex(r > 0.0f ? r : 0.0f);
}

/* ---- the fit ---- */

struct sf_fit {
    uint32_t mark;                      /* SF_MARK: this fit runs or has run */
    uint32_t cur, comp, round, gains, q, open;
    uint32_t onv[SF_NF], oni[SF_NF];
    float    ref[3];                    /* FNIRSI's points, ln (read / true) */
    float    ss[2];                     /* the last round: squares, weights */
    float    e[SF_NP][2];
    float    b[SF_NMAX];                /* a solution */
    float    c[2U * SF_BC + 1U + SF_NP];                /* the common part of the last round */
    float    x[SF_NMAX + 1U];
};
#ifdef NE_HOST
static struct sf_fit sf_room;
static struct sf_rec sf_out;
static float sf_r[SF_NMAX * (SF_NMAX + 3U) / 2U];
#define SF              (&sf_room)
#define SR              (&sf_out)
#define SF_R            sf_r
#else
#define SF              ((struct sf_fit *)FT_SETS)
#define SR              ((struct sf_rec *)(PSRAM_BASE + 0x2E00U))
#define SF_R            ((float *)PSRAM_BASE)
_Static_assert(4U * (SF_NMAX * (SF_NMAX + 3U) / 2U) <= 0x2E00U && 0x2E00U + sizeof(struct sf_rec) <= PSRAM_SIZE, "eng_self: the parity SRAM");
_Static_assert(0x660U + sizeof(struct sf_fit) <= FIT_SIZE, "eng_self: FIT_RAM");
#endif
_Static_assert(sizeof(struct sf_rec) <= 2U * FLASH_PAGE, "sf_rec");

static uint32_t sf_n(uint32_t comp)
{
    return SF_GAINS + (comp ? SF_S1 : SF_S0);
}

/* sf_add - a row x (n numbers, then what it is to be) with weight w into the triangle; x is used up. */
static void sf_add(float *x, uint32_t n, float w)
{
    float *r = SF_R;

    for (uint32_t j = 0; j <= n; j++)
        x[j] *= w;
    for (uint32_t i = 0; i < n; r += n + 1U - i, i++) {
        const float b = x[i], a = r[0];
        float h, c, s;

        if (b == 0.0f)
            continue;
        h = __builtin_sqrtf(a * a + b * b);
        if (!(h > 0.0f))
            continue;
        c = a / h;
        s = b / h;
        for (uint32_t j = i; j <= n; j++) {
            const float p = r[j - i], q = x[j];

            r[j - i] = c * p + s * q;
            x[j] = c * q - s * p;
        }
    }
    for (uint32_t j = 0; j <= n; j++)
        x[j] = 0.0f;
}

/* sf_back - the unknowns from .. n - 1 of the triangle -> b (the ones above are there already). */
static void sf_back(float *b, uint32_t n, uint32_t from, uint32_t to)
{
    for (uint32_t i = to; i-- > from; ) {
        const float *r = SF_R + i * (n + 1U) - i * (i - 1U) / 2U;       /* row i begins at sum (n + 1 - j), j < i */
        float s = r[n - i];

        for (uint32_t j = i + 1U; j < n; j++)
            s -= r[j - i] * b[j];
        b[i] = r[0] != 0.0f ? s / r[0] : 0.0f;
    }
}

/* sf_prior - unknown j is y, sure within u. */
static void sf_prior(uint32_t n, uint32_t j, float y, float u)
{
    SF->x[j] = 1.0f;
    SF->x[n] = y;
    sf_add(SF->x, n, 1.0f / u);
}

/* sf_fresh - the rows of the gains empty, for the next frequency. */
static void sf_fresh(uint32_t n)
{
    float *r = SF_R;

    for (uint32_t i = 0; i < SF_GAINS; i++)
        for (uint32_t j = i; j <= n; j++)
            *r++ = 0.0f;
    for (uint32_t i = 0; i < SF_GAINS; i++)
        sf_prior(n, i, 0.0f, SF->comp ? 1.0f : 0.05f);
}

/* sf_begin - a pass: 0 what is common, 1 the gains with it. */
static void sf_begin(void)
{
    const uint32_t n = sf_n(SF->comp), comp = SF->comp;

    for (uint32_t j = 0; j < n * (n + 3U) / 2U; j++)
        SF_R[j] = 0.0f;
    for (uint32_t j = 0; j <= n; j++)
        SF->x[j] = 0.0f;
    if (!SF->gains) {
        for (uint32_t j = 0; j < SF_BC * (comp + 1U); j++)
            sf_prior(n, SF_GAINS + j, 0.0f, j % SF_BC < SF_NU - 1U ? 0.02f : 1e-3f);
        if (comp)
            sf_prior(n, n - 1U, 0.0f, 1.0f);            /* 0.1 pF */
        else {
            sf_prior(n, SF_GAINS + SF_BC, 0.0f, 0.3f);  /* what k still changes */
            for (uint32_t j = 0; j < SF_NP; j++)
                sf_prior(n, SF_GAINS + SF_BC + 1U + j, 0.0f, 0.1f);
        }
    }
    SF->q = 0;
    SF->cur = 0;
    SF->open = 0;
}

/* sf_row - SF->x for a reading: cell c5 | c6 << 3 | c8 << 6 at place q, part (SF_NP: none). Returns what the common part of the last
 * round makes of it. */
static float sf_row(uint32_t cell, uint32_t q, float v, float i, uint32_t part)
{
    const uint32_t comp = SF->comp;
    const float g = 1e-5f * sf_hz[q], t = sf_f15(sf_hz[q]);
    float *const x = SF->x, *const s = x + SF_GAINS, o[SF_BC], sum = 0.0f, b = 0.0f;

    sf_curves(o, cell >> 3 & 7U, v, i);
    x[cell & 7U] = 1.0f;
    x[8U + (cell >> 3)] = 1.0f;
    for (uint32_t j = 0; j < SF_BC; j++) {
        if (comp) {
            s[j] = o[j];
            s[SF_BC + j] = o[j] * g;
        } else if (j < SF_NU - 1U) {
            b += o[j] * SF->c[j];
            s[j] = o[j] * (1.0f + SR->k * t);
        } else
            s[j] = o[j];
    }
    if (comp)
        s[SF_S1 - 1U] = part < SF_NP ? -6.2831853f * sf_hz[q] * sf_nom[part] * 1e-13f : 0.0f;
    else {
        s[SF_BC] = b * t;
        if (part < SF_NP)
            s[SF_BC + 1U + part] = 1.0f;
    }
    for (uint32_t j = 0; j < sf_n(comp) - SF_GAINS; j++)
        if (comp || j != SF_BC)
            sum += s[j] * SF->c[j];
    return sum;
}

/* ne_self_pt - a reading of part `part` at place q into the pass; y = ln (ohms read / nominal), or the angle in rad, leads out. */
void ne_self_pt(uint32_t cell, uint32_t q, float v, float i, uint32_t part, float y)
{
    const uint32_t comp = SF->comp, n = sf_n(comp), ci = cell >> 3;
    const float least = v < i ? v : i, turn = 6.2831853f * sf_hz[q] * sf_nom[part] * SF_OWN_C;
    float s = 80e-6f + 0.06f / least, known, e;

    if (!(least > 100.0f))
        return;
    y += comp ? turn : 0.5f * turn * turn;
    known = sf_row(cell, q, v, i, part);
    SF->onv[q] |= 1U << (cell & 7U);
    SF->oni[q] |= 1U << ci;
    if (SF->round) {                                    /* far off the last round: little weight (a disturbance) */
        e = y - known - SR->g[comp][cell & 7U][q] - SR->g[comp][8U + ci][q];
        e = e < 0.0f ? -e : e;
        if (SF->round == SF_ROUNDS - 1U && !SF->gains && !comp) {
            const float w = 1.0f / (s * s);

            SF->ss[0] += w * e * e;
            SF->ss[1] += w;
            SF->e[part][0] += e;
            SF->e[part][1] += 1.0f;
        }
        if (e > 5.0f * s + 1e-3f)
            s *= e / (5.0f * s + 1e-3f);
    }
    if (SF->gains) {
        for (uint32_t j = SF_GAINS; j < n; j++)
            SF->x[j] = 0.0f;
        y -= known;
    }
    SF->x[n] = y;
    sf_add(SF->x, n, 1.0f / s);
}

/* sf_refs - FNIRSI's three points: 0.3 V behind 136 ohm, gains 1-1. */
static void sf_refs(void)
{
    static const float ohm[3] = { 1e3f, 1e4f, 1e5f };
    const uint32_t n = sf_n(0);

    for (uint32_t j = 0; j < 3U; j++) {
        const float a = 0.3f / (ohm[j] + 136.0f), v = 3500.0f * a * ohm[j];
        const uint32_t c8 = j + 1U;
        float i = 349200.0f * a, known;

        if (!(__builtin_fabsf(SF->ref[j]) < 0.05f))
            continue;                                   /* not there */
        for (uint32_t k = 0; k < c8; k++)
            i *= 10.0f;
        known = sf_row(1U | 1U << 3 | c8 << 6, SF_Q1K, v, i, SF_NP);
        if (SF->gains) {
            for (uint32_t k = SF_GAINS; k < n; k++)
                SF->x[k] = 0.0f;
        } else
            known = 0.0f;
        SF->x[n] = SF->ref[j] - known;
        sf_add(SF->x, n, 1.0f / 5e-5f);
    }
}

/* ne_self_open - the next frequency of the pass is to be read: its place, or SF_NF: the pass is over. */
uint32_t ne_self_open(void)
{
    if (SF->q < SF_NF) {
        sf_fresh(sf_n(SF->comp));
        if (!SF->comp && SF->q == SF_Q1K)
            sf_refs();
    }
    return SF->q;
}

/* ne_self_close - the readings of the frequency are in. */
void ne_self_close(void)
{
    const uint32_t n = sf_n(SF->comp);

    if (SF->gains) {
        for (uint32_t j = SF_GAINS; j < n; j++)
            SF->b[j] = 0.0f;
        sf_back(SF->b, n, 0, SF_GAINS);
        for (uint32_t j = 0; j < SF_GAINS; j++)
            SR->g[SF->comp][j][SF->q] = SF->b[j];
    }
    SF->q++;
}

/* sf_gap - the cells a frequency or the whole run did not reach, from their neighbors: what a gain does differently from its neighbor
 * in the same range changes with the frequency as that one's does, and is the same in the other ranges. */
static void sf_gap(void)
{
    uint32_t has = SF->oni[SF_Q1K];

    for (uint32_t c = 0; c < 32U; c++) {
        if (!(has >> c & 1U))
            continue;
        for (uint32_t q = 0; q < SF_NF; q++) {
            uint32_t best = 32, off = 9;

            if (SF->oni[q] >> c & 1U)
                continue;
            for (uint32_t d = c & ~7U; d < (c | 7U) + 1U; d++) {
                const uint32_t o = d > c ? d - c : c - d;

                if ((has & SF->oni[q]) >> d & 1U && o < off) {
                    best = d;
                    off = o;
                }
            }
            if (best < 32U) {
                uint32_t l = q > SF_Q1K ? q - 1U : SF_Q1K, e = 32;

                while (l > SF_Q1K && !(SF->oni[l] >> c & SF->oni[l] >> best & 1U))
                    l--;
                for (uint32_t r = 0; r < 32U; r += 8U) {        /* a range where both gains were measured there */
                    const uint32_t m = 1U << (r | (c & 7U)) | 1U << (r | (best & 7U));

                    if ((SF->oni[q] & SF->oni[l] & m) == m)
                        e = r;
                }
                for (uint32_t k = 0; k < 2U; k++) {
                    float (*g)[SF_NF] = SR->g[k] + 8U, d = g[c][l] - g[best][l];

                    if (e < 32U)
                        d += g[e | (c & 7U)][q] - g[e | (best & 7U)][q] - g[e | (c & 7U)][l] + g[e | (best & 7U)][l];
                    else if (k && l > SF_Q1K)           /* nowhere: a delay */
                        d *= sf_hz[q] / sf_hz[l];
                    g[c][q] = g[best][q] + d;
                }
            } else
                for (uint32_t k = 0; k < 2U; k++)
                    SR->g[k][8U + c][q] = SR->g[k][8U + c][SF_Q1K];
            if (best == 32U)
                has &= ~(1U << c);
        }
    }
    for (uint32_t c = 0; c < 32U; c++) {
        const uint32_t r = c & ~7U;

        if (SF->oni[SF_Q1K] >> c & 1U)
            continue;
        for (uint32_t t = 0; t < 32U * 8U; t++) {       /* a in the same range, b the same gain and d = a's gain in another one */
            const uint32_t a = r | (t & 7U), b = (t >> 3 & 0x18U) | (c & 7U), d = (b & ~7U) | (a & 7U);

            if (!(SF->oni[SF_Q1K] >> a & SF->oni[SF_Q1K] >> b & SF->oni[SF_Q1K] >> d & has >> a & has >> b & has >> d & 1U))
                continue;
            for (uint32_t k = 0; k < 2U; k++)
                for (uint32_t q = 0; q < SF_NF; q++) {
                    float (*g)[SF_NF] = SR->g[k] + 8U;

                    g[c][q] = g[a][q] + g[b][q] - g[d][q];
                }
            has |= 1U << c;
            break;
        }
    }
    SR->hasi = has;
    SR->hasv = SF->onv[SF_Q1K];
    for (uint32_t q = 0; q < SF_NF; q++)
        SR->hasv &= SF->onv[q];
}

/* ne_self_turn - the pass is over: the next one is begun; 1 = there is none, SR is ready. */
uint32_t ne_self_turn(void)
{
    const uint32_t n = sf_n(SF->comp), m = n - SF_GAINS;

    if (!SF->gains) {
        sf_back(SF->b, n, SF_GAINS, n);
        for (uint32_t j = 0; j < m; j++)
            SF->c[j] = SF->b[SF_GAINS + j];
        if (!SF->comp) {
            float k = SR->k + SF->c[SF_BC];

            SR->k = k < -0.9f ? -0.9f : k > 0.9f ? 0.9f : k;
            SF->c[SF_BC] = 0.0f;
        }
        SF->gains = 1;
    } else {
        SF->gains = 0;
        if (++SF->round == SF_ROUNDS - 1U && SF->comp)
            SF->round++;                                /* the angle: a round less */
        if (SF->round >= SF_ROUNDS) {
            for (uint32_t j = 0; j < SF_BC * (SF->comp + 1U); j++)
                SR->s[SF->comp][j] = SF->c[j];
            if (!SF->comp)
                for (uint32_t j = 0; j < SF_NP; j++)
                    SR->ohm[j] = sf_nom[j] * ne_exp((cf){ SF->c[SF_BC + 1U + j], 0.0f }).r;
            if (SF->comp) {
                sf_gap();
                return 1;
            }
            SF->comp = 1;
            SF->round = 0;
            for (uint32_t j = 0; j < sizeof SF->c / 4U; j++)
                SF->c[j] = 0.0f;
        }
    }
    sf_begin();
    return 0;
}

/* ne_self_new - a fit begins; ref: FNIRSI's three points (>= 0.05: none). */
void ne_self_new(const float *ref)
{
    for (uint32_t j = 0; j < sizeof *SF / 4U; j++)
        ((uint32_t *)SF)[j] = 0;
    for (uint32_t j = 0; j < sizeof *SR / 4U; j++)
        ((uint32_t *)SR)[j] = 0;
    for (uint32_t j = 0; j < 3U; j++)
        SF->ref[j] = ref[j];
    SF->mark = SF_MARK;
    sf_begin();
}

/* ---- the offset ----
 * The gain of the range amplifier depends a little on the volts it stands at, at each moment. Without an offset the two half waves
 * see the same; with one the wave rides on the DC. So: one curve over the volts, each side of 0 for itself, averaged over the wave
 * as the sine at its output feels it, with the DC less without. Size: the same at all frequencies up to some 60 kHz, then x k;
 * angle: a delay. What is fitted is a reading with the offset less the same without: the gains and the ohms drop out. The gap between
 * what the five resistors give at 0.5 V is filled by smaller offsets. */

/* sf_dc - w[SF_NO]: how much each knot counts for a sine of a volts (peak) on b volts at the range amplifier. */
static void sf_dc(float *w, float a, float b)
{
    static const float sn[8] = { 0.0980171f, 0.2902847f, 0.4713967f, 0.6343933f, 0.7730105f, 0.8819213f, 0.9569403f, 0.9951847f };
    float o[SF_NV];

    for (uint32_t j = 0; j < SF_NO; j++)
        w[j] = 0.0f;
    if (!(a > 1e-6f))
        return;
    for (uint32_t j = 0; j < 32U; j++) {
        const float s = j & 8U ? -sn[j & 7U] : sn[j & 7U], v = (j & 16U ? 0.0f : b) + a * s, m = v < 0.0f ? -v : v;
        const float q = (j & 16U ? -0.125f : 0.125f) * v * s / a;

        sf_knots(sf_lnv, SF_NV, fit_ln(m > 1e-6f ? m : 1e-6f), o);
        for (uint32_t k = 0; k < SF_NV; k++)
            w[(v > 0.0f ? SF_NV : 0U) + k] += q * o[k];
    }
}

static float sf_peak(uint32_t c6, float i)              /* I counts -> volts, peak */
{
    return i * 1.4142136f / (1746.0f * (float)(1U << c6));
}

struct sf_on {                          /* a reading with an offset, and the same without */
    uint32_t w, has;                    /* its record's first word, as if without; 1: with is there, 2: without */
    float    a, b, s;                   /* volts at the range amplifier: sine, DC; how sure */
    float    y[2];                      /* with less without: ln of size, angle */
};
#define SF_ONS          120U
#ifdef NE_HOST
static struct sf_on sf_ont[SF_ONS];
#define SF_ON           sf_ont
#else
#define SF_ON           ((struct sf_on *)(PSRAM_BASE + 0x280U))         /* the triangle needs no more by now */
_Static_assert(0x280U + sizeof(struct sf_on) * SF_ONS <= 0x2E00U && SF_NO * (SF_NO + 3U) * 2U <= 0x280U, "eng_self: the offset's table");
#endif
#define SF_FI(w)        ((w) >> 16 & 15U)       /* 2, 3, 4: 1, 10, 100 kHz */

static float sf_dot(const float *w, const float *c)
{
    float s = 0.0f;

    for (uint32_t j = 0; j < SF_NO; j++)
        s += w[j] * c[j];
    return s;
}

/* ne_self_ofit - the curve from the n pairs of SF_ON. */
void ne_self_ofit(uint32_t n)
{
    struct sf_ofs *const o = &SR->o;
    float *const x = SF->x, ss = 0.0f;
    uint32_t used = 0;

    for (uint32_t comp = 0; comp < 2U; comp++) {
        float *const c = o->c[comp];

        for (uint32_t turn = 0; turn < 2U; turn++) {
            for (uint32_t j = 0; j < SF_NO * (SF_NO + 3U) / 2U; j++)
                SF_R[j] = 0.0f;
            for (uint32_t j = 0; j <= SF_NO; j++)
                x[j] = 0.0f;
            for (uint32_t j = 0; j < SF_NO; j++)
                sf_prior(SF_NO, j, 0.0f, comp ? 0.3f : 0.03f);
            for (uint32_t j = 0; j < SF_NO; j++) {      /* its slope changes little from knot to knot */
                const uint32_t k = j % SF_NV;

                if (!k || k == SF_NV - 1U)
                    continue;
                x[j - 1U] = 1.0f / (sf_lnv[k] - sf_lnv[k - 1U]);
                x[j + 1U] = 1.0f / (sf_lnv[k + 1U] - sf_lnv[k]);
                x[j] = -x[j - 1U] - x[j + 1U];
                sf_add(x, SF_NO, comp ? 33.0f : 330.0f);
            }
            for (uint32_t j = 0; j < n; j++) {
                const struct sf_on *p = SF_ON + j;
                const uint32_t top = SF_FI(p->w) == 4U, r3 = (p->w >> 6 & 3U) == 3U;
                float s = p->s, e;

                if (p->has != 3U || (comp ? !top || r3 : top))
                    continue;
                sf_dc(x, p->a, p->b);
                if (turn) {                             /* far off: little weight */
                    e = p->y[comp] - sf_dot(x, c);
                    e = e < 0.0f ? -e : e;
                    if (!comp) {
                        ss += e * e;
                        used++;
                    }
                    if (e > 5.0f * s + 1e-3f)
                        s *= e / (5.0f * s + 1e-3f);
                }
                x[SF_NO] = p->y[comp];
                sf_add(x, SF_NO, 1.0f / s);
            }
            sf_back(c, SF_NO, 0, SF_NO);
        }
        for (uint32_t g = 0; g < 2U; g++) {             /* 100 kHz: how much of it */
            float a = 100.0f, b = 100.0f;

            for (uint32_t j = 0; j < n; j++) {
                const struct sf_on *p = SF_ON + j;
                float m;

                if (p->has != 3U || SF_FI(p->w) != 4U || ((p->w >> 6 & 3U) == 3U) != g)
                    continue;
                sf_dc(x, p->a, p->b);
                m = sf_dot(x, c) / p->s;
                a += m * p->y[comp] / p->s;
                b += m * m;
            }
            o->k[comp][g] = a / b;
        }
    }
    for (uint32_t j = 0; j < SF_NMAX; j++)
        x[j] = 0.0f;
    o->left = used ? __builtin_sqrtf(ss / (float)used) : 0.0f;
    o->has = used >= 20U;                               /* most of the list */
}

/* ne_self_oln - what an offset adds, ln: range c8, I gain c6, i counts, b volts of DC at the range amplifier. 0 = not known. */
int ne_self_oln(const void *rec, uint32_t c8, uint32_t c6, float f, float i, float b, cf *y)
{
    const struct sf_rec *r = rec;
    const float g = 1e-5f * f;
    float w[SF_NO];

    if (r->o.has != 1U)
        return 0;
    sf_dc(w, sf_peak(c6, i), b);
    y->r = sf_dot(w, r->o.c[0]) * (1.0f + (r->o.k[0][c8 == 3U] - 1.0f) * g * g * g);
    y->i = sf_dot(w, r->o.c[1]) * r->o.k[1][c8 == 3U] * g;
    return 1;
}

/* ---- taken out of a reading ---- */

/* sf_at - what gains and frequency alone add, ln: at 1 kHz as found; else what it is other than at 1 kHz: a roll-off, f^2 (size),
 * or a delay, a + b f (angle); what is left on a smooth curve. */
static cf sf_at(const struct sf_rec *r, uint32_t c5, uint32_t ci, float f)
{
    float o[2];

    for (uint32_t k = 0; k < 2U; k++) {
        const float *a = r->g[k][c5], *b = r->g[k][8U + ci], one = a[SF_Q1K] + b[SF_Q1K];
        float y[SF_NF];

        for (uint32_t q = 0; q < SF_NF; q++)
            y[q] = a[q] + b[q] - one;
        o[k] = one + gc_over(sf_hz, y, SF_NF, f, k ? 0U : 2U, k ? 2U : 1U);
    }
    return (cf){ o[0], o[1] };
}

/* ne_self_ln - ln (read / true) by the record r, at f Hz; curves 0: without them; -> 0 = gains it does not know. */
int ne_self_ln(const void *rec, uint32_t c5, uint32_t ci, float f, float v, float i, int curves, cf *y)
{
    const struct sf_rec *r = rec;
    const float g = 1e-5f * f;
    float o[SF_BC];

    if (!(r->hasv >> c5 & r->hasi >> ci & 1U))
        return 0;
    *y = sf_at(r, c5, ci, f);
    if (!curves)
        return 1;
    sf_curves(o, ci & 7U, v, i);
    for (uint32_t j = 0; j < SF_BC; j++) {
        y->r += o[j] * r->s[0][j] * (j < SF_NU - 1U ? 1.0f + r->k * sf_f15(f) : 1.0f);
        y->i += o[j] * (r->s[1][j] + g * r->s[1][SF_BC + j]);
    }
    return 1;
}

#ifdef NE_HOST
const void *ne_self_out(void) { return SR; }
void ne_self_opt(uint32_t n, uint32_t w, float a, float b, float s, float r, float i) { SF_ON[n] = (struct sf_on){ w, 3, a, b, s, { r, i } }; }
#else
#pragma GCC optimize ("Os")

const void *clip_page(uint32_t page);                                   /* clips.s */
uint32_t clip_write(uint32_t page, const void *x, uint32_t bytes);
uint32_t clip_crc(const void *x, uint32_t bytes);
float fit_ymag(const void *point);                                      /* fit.s */
float fit_yph(const void *point);
float fit_fix(const void *point, uint32_t phase, float y);
void pool_rdrst(void);                                                  /* recs.s */
uint32_t pool_first(void);
uint64_t pool_rdc(uint32_t cursor);                                     /* the record, the next cursor */
const uint32_t *pool_read(uint32_t cursor);
void ne_tab_refs3(float *y);                                            /* eng_tab.c */
void amp_self_go(uint32_t hz, uint32_t cell, uint32_t step, uint32_t fstep);    /* amp.s */
void amp_self_ref(void);
void amp_self_dc(uint32_t bias);

/* amp.s has the same (it checks) */
#define AM_PART         0x0CU
#define AM_FSTEP        0x1CU
#define AM_RFC          0x14U
#define AM_RFK          0x18U
#define AM_REF          0x108U
#define AM_PH           0x2CU
#define AM_DRV          0x40U
#define AM_TOF          0x118U
#define SF_AGAIN        0x40000000U     /* SF_RUN: this point is read a second time */
#define SF_USE          NE_W(OWN_AMP + AM_SELFR)        /* the record in use, 0 = none */
#define SF_RUN          NE_W(OWN_AMP + AM_SELF)         /* 0 = the old run; else 1 << 31 | setting << 8 | step */
#define SF_COPY(n)      ((const struct sf_rec *)clip_page(SF_PAGE + 2U * (n)))

/* ---- the run ---- */

/* part, level (amp.s amp_ladder), gains; each resistor one level after the other; then D: some of them again, with offset sf_dcv[o] */
#define S(p, k, a, b, c)        { (p) | (k) << 4, (a) | (b) << 3 | (c) << 6, 0 }
#define D(p, k, a, b, c, o)     { (p) | (k) << 4, (a) | (b) << 3 | (c) << 6, (o) }
static const uint8_t sf_list[][3] = {
#include "self_list.h"
};
#undef S
#undef D
#define SF_NSET         (sizeof sf_list / 3U)
_Static_assert(SF_NSET < 256U, "sf_list");
/* the first is not kept: a change of gains is still settling; the lowest last. amp.s amp_freqs */
#define SF_NSTEP        11U
static const uint16_t sf_step[SF_NSTEP] =        /* halfwords: as bytes they look like a flash address (check_never_brick) */ { 0, 1, 6, 7, 8, 9, 2, 0, 3, 5, 4 };
static const uint32_t sf_stephz[SF_NSTEP] = { 1000, 10000, 20000, 30000, 50000, 69231, 100000, 1000, 100, 50, 20 };
/* with an offset: amp.s's steps of its offset pass, stored as such (fi 12 .. 14), so everything else leaves them alone */
#define SF_NOSTEP       4U
static const uint16_t sf_ostep[SF_NOSTEP] = { 11, 13, 12, 11 };
static const uint32_t sf_ostephz[SF_NOSTEP] = { 1000, 100000, 10000, 1000 };
#define SF_TRY          30000U          /* ms: a gain changed on the DC clips until that has gone (amp.s T_OFS) */

static uint32_t sf_part(uint32_t s)
{
    return s < SF_NSET ? sf_list[s][0] & 15U : 99U;
}

static uint32_t sf_dcof(uint32_t s)                     /* setting s: its offset, a place in sf_dcv */
{
    return sf_part(s) == NE_W(OWN_AMP + AM_PART) ? sf_list[s][2] : 0U;
}

/* sf_go - the point SF_RUN says, first its offset (the DC wait ends in ne_self_again); past the resistor's last one: the first
 * reading again, against drift, then its end. */
static void sf_go(void)
{
    const uint32_t part = NE_W(OWN_AMP + AM_PART), s = SF_RUN >> 8 & 0xFFU, j = SF_RUN & 0xFFU, c = s < SF_NSET ? sf_list[s][1] : 0U;
    const uint32_t o = sf_dcof(s);
    const union { float f; uint32_t u; } dc = { sf_dcv[o] };

    if (NE_W(V_BIAS) != dc.u) {
        amp_self_dc(dc.u);
        return;
    }
    if (o) {
        if (!j && !(SF_RUN & SF_AGAIN))
            NE_W(OWN_AMP + AM_TOF) = NE_TICK;
        amp_self_go(sf_ostephz[j], (c & 7U) | (c >> 3 & 7U) << 8 | c >> 6 << 16, sf_list[s][0] >> 4, sf_ostep[j]);
        NE_W(OWN_AMP + AM_PH) = o - 1U;                 /* kept in the record: which offset */
        return;
    }
    if (sf_part(s) != part) {
        NE_W(OWN_AMP + AM_FSTEP) = 14;
        amp_self_ref();
        return;
    }
    amp_self_go(sf_stephz[j], (c & 7U) | (c >> 3 & 7U) << 8 | c >> 6 << 16, sf_list[s][0] >> 4, sf_step[j]);
}

/* ne_self_first - the resistor is settled (amp.s): its first setting, first as the reference reading. */
void ne_self_first(void)
{
    uint32_t s = 0, c;

    while (s < SF_NSET && sf_part(s) != NE_W(OWN_AMP + AM_PART))
        s++;
    c = sf_list[s < SF_NSET ? s : 0U][1];
    SF_RUN = 1U << 31 | s << 8;
    NE_W(OWN_AMP + AM_FSTEP) = 0;
    NE_W(OWN_AMP + AM_RFC) = (c & 7U) | (c >> 3 & 7U) << 8 | c >> 6 << 16;
    NE_W(OWN_AMP + AM_RFK) = sf_list[s < SF_NSET ? s : 0U][0] >> 4;
    amp_self_ref();
}

/* ne_self_again - after a reference reading or a DC wait: on with the setting, from its first step. */
void ne_self_again(void)
{
    SF_RUN &= ~(0xFFU | SF_AGAIN);
    sf_go();
}

/* ne_self_drop - 1 = this good reading is not to be kept. */
uint32_t ne_self_drop(void)
{
    return SF_RUN && !NE_W(OWN_AMP + AM_REF) && (!(SF_RUN & 0xFFU) || NE_W(OWN_GC + GC_RAW + RW_FREQ) != NE_W(V_FREQ));
}

/* ne_self_next - a point is over (res 0 = good): the next one. */
void ne_self_next(uint32_t res)
{
    uint32_t s = SF_RUN >> 8 & 0xFFU, j = SF_RUN & 0xFFU;
    const uint32_t o = sf_dcof(s), steps = o ? SF_NOSTEP : SF_NSTEP;

    if (res && !j && o && NE_TICK - NE_W(OWN_AMP + AM_TOF) < SF_TRY) {
        SF_RUN |= SF_AGAIN;
        NE_W(OWN_AMP + AM_DRV) = 0;                     /* the same gains and drive: amp_go begins the window anew by this */
        sf_go();
        return;
    }
    if (!res && j && !(SF_RUN & SF_AGAIN) && ne_self_drop()) {
        SF_RUN |= SF_AGAIN;                             /* a reading of the frequency before */
        sf_go();
        return;
    }
    if (res && !j)
        j = steps;                                      /* these gains do not go with this resistor */
    else
        j++;
    if (sf_part(s) == SF_NP - 1U && (o ? j == 1U : j >= 2U && j <= 6U))
        j = o ? 2U : 7U;                                /* 1 Mohm: its own C is too much above 10 kHz */
    if (j >= steps) {
        j = 0;
        s++;
    }
    SF_RUN = 1U << 31 | s << 8 | j;
    sf_go();
}

/* ne_self_done - how much of the resistor is measured, 1/1000. */
uint32_t ne_self_done(void)
{
    const uint32_t part = NE_W(OWN_AMP + AM_PART), s = SF_RUN >> 8 & 0xFFU;
    uint32_t n = 0, d = 0;

    for (uint32_t k = 0; k < SF_NSET; k++)
        if (sf_part(k) == part) {
            const uint32_t m = sf_list[k][2] ? SF_NOSTEP : SF_NSTEP;

            n += m;
            d += k < s ? m : k == s ? SF_RUN & 0xFFU : 0U;
        }
    d = n ? d * 980U / n : 0U;
    return d > 980U ? 980U : d;
}

/* ---- the fit on the meter ---- */

int ne_self_mine(void)
{
    return NE_W(OWN_AMP + AM_ST) == AS_FIT && SF->mark == SF_MARK;
}

/* ne_self_on - 1 = readings are corrected, or a fit is made, by this file: then without the leak, the path, and the bump at 9 kHz at
 * every V gain (eng_path.c). */
int ne_self_on(void)
{
    return SF_USE || ne_self_mine();
}

/* ne_self_start - fit.s, FIT_RAM cleared, the pool's table read: 1 = the run in the pool is one of ours, the fit begins. */
uint32_t ne_self_start(void)
{
    uint32_t c, n = 0;
    float ref[3];

    pool_rdrst();
    for (c = pool_first(); c; ) {
        const uint64_t a = pool_rdc(c);
        const uint32_t w = *(const uint32_t *)(uintptr_t)(uint32_t)a;

        n += w >> 24 == 0xF0U && (w & 0xFFU) == SF_MARK;
        c = (uint32_t)(a >> 32);
    }
    if (n < SF_NP)
        return 0;
    ne_tab_refs3(ref);
    ne_self_new(ref);
    return 1;
}

/* sf_offset - the readings with an offset and the same without from the pool, and the fit. */
static void sf_offset(void)
{
    uint32_t n = 0;

    for (uint32_t turn = 0; turn < 2U; turn++) {
        pool_rdrst();
        for (uint32_t c = pool_first(); c; ) {
            const uint64_t at = pool_rdc(c);
            const uint32_t *p = (const uint32_t *)(uintptr_t)(uint32_t)at, w = p[0], fi = SF_FI(w), ci = w >> 3 & 31U, part = w >> 8 & 0xFFU;
            const float r = fit_ymag(p), ph = fit_yph(p);

            c = (uint32_t)(at >> 32);
            if (w >> 28 == 15U || part >= SF_NP)
                continue;
            if (!turn && fi >= 12U && fi <= 14U && n < SF_ONS) {
                const float v = (float)(p[1] & 0xFFFFU) * 0.0625f, i = (float)(p[1] >> 16) * 0.0625f;
                float b = 100.0f * sf_dcv[(w >> 28) % 3U + 1U] / (SR->ohm[part] + 136.0f);

                for (uint32_t k = ci >> 3; k; k--)
                    b *= 10.0f;
                SF_ON[n++] = (struct sf_on){ (w & 0x0F00FFFFU) | (fi - 10U) << 16, 1, sf_peak(ci & 7U, i), b, 1e-4f + 0.06f / (v < i ? v : i), { r, ph } };
            }
            for (uint32_t j = 0; turn && j < n; j++)    /* gains, resistor, frequency, level */
                if (SF_ON[j].w == (w & 0x0F0FFFFFU) && SF_ON[j].has == 1U) {
                    SF_ON[j].has = 3;
                    SF_ON[j].y[0] -= r;
                    SF_ON[j].y[1] -= ph;
                }
        }
    }
    ne_self_ofit(n);
}

/* sf_beside - fit_fix takes the Open out as if the resistor were one alone; with its own C beside it the size lacks the product of
 * the two, w R C x w R C(own): 0.12 % for 100 kohm at 100 kHz. */
static float sf_beside(uint32_t w, uint32_t q, uint32_t part)
{
    const float t = 6.2831853f * sf_hz[q] * sf_nom[part] * SF_OWN_C;
    float o[6];

    if (t < 1e-3f || !ne_clip_zy(sf_hz[q], (w >> 3 & 31U) | (w & 7U) << 8, 2, o))
        return 0.0f;
    return t * o[3] * sf_nom[part];
}

/* ne_self_step - once per main-loop pass: 0 = more to do, else AW_*. */
uint32_t ne_self_step(void)
{
    static const uint8_t place[11] = { 2, 99, 3, 4, 9, 0, 1, 5, 6, 7, 8 };       /* of a record's frequency number */

    if (!SF->open) {
        if (ne_self_open() >= SF_NF) {
            uint32_t why = AW_FITRDY;
            float worst = 1e-3f;

            if (!ne_self_turn())
                return 0;
            SR->left = SF->ss[1] > 0.0f ? __builtin_sqrtf(SF->ss[0] / SF->ss[1]) : 0.0f;
            if (!SR->hasv || !SR->hasi)
                return AW_FITNONE;
            sf_offset();
            SR->magic = SF_MAGIC;
            SR->crc = clip_crc(&SR->hasv, sizeof *SR - 12U);    /* until Save: still what was found? */
            for (uint32_t p = 0; p < SF_NP; p++)
                if (SF->e[p][0] > worst * SF->e[p][1]) {
                    worst = SF->e[p][0] / SF->e[p][1];
                    NE_W(FIT_RAM + 0x3CU) = p | FR_POOR;        /* FT_RES */
                    why = AW_FITCOV;
                }
            return why;
        }
        pool_rdrst();
        SF->cur = pool_first();
        SF->open = 1;
    }
    for (uint32_t k = 0; k < 64U && SF->cur; k++) {
        const uint64_t a = pool_rdc(SF->cur);
        const uint32_t *p = (const uint32_t *)(uintptr_t)(uint32_t)a, w = p[0], fi = w >> 16 & 15U, part = w >> 8 & 0xFFU;

        SF->cur = (uint32_t)(a >> 32);
        if (w >> 28 == 15U || fi > 10U || place[fi] != SF->q || part >= SF_NP)
            continue;
        ne_self_pt(w & 0xFFU, SF->q, (float)(p[1] & 0xFFFFU) * 0.0625f, (float)(p[1] >> 16) * 0.0625f, part,
                   SF->comp ? fit_fix(p, 1, fit_yph(p)) : fit_fix(p, 0, fit_ymag(p)) - fit_ln(sf_nom[part]) + sf_beside(w, SF->q, part));
    }
    if (!SF->cur) {
        ne_self_close();
        SF->open = 0;
    }
    return 0;
}

/* ---- kept ---- */

/* ne_self_load - the newest good copy is in use from now on. */
void ne_self_load(void)
{
    const struct sf_rec *use = 0;

    for (uint32_t n = 0; n < 2U; n++) {
        const struct sf_rec *r = SF_COPY(n);

        if (r->magic == SF_MAGIC && r->crc == clip_crc(&r->seq, sizeof *r - 8U) && (!use || (int32_t)(r->seq - use->seq) > 0))
            use = r;
    }
    SF_USE = (uint32_t)(uintptr_t)use;
}

uint32_t ne_self_save(void)
{
    struct sf_rec *const r = SR;
    const struct sf_rec *use = (const struct sf_rec *)SF_USE;
    const uint32_t to = use == SF_COPY(0), at = SF_PAGE + 2U * to;

    if (r->magic != SF_MAGIC || r->crc != clip_crc(&r->hasv, sizeof *r - 12U))
        return AW_FITBAD;
    r->seq = use ? use->seq + 1U : 1U;
    r->crc = clip_crc(&r->seq, sizeof *r - 8U);
    for (uint32_t j = 0; j < 2U; j++) {                 /* the second page first: the mark is the last word of all */
        if (clip_write(at + 1U, (const uint8_t *)r + FLASH_PAGE, sizeof *r - FLASH_PAGE) || clip_write(at, r, FLASH_PAGE))
            continue;
        ne_self_load();
        if (SF_USE == (uint32_t)(uintptr_t)SF_COPY(to))
            return AW_FITOK;
    }
    ne_self_load();
    return AW_FITWR;
}

/* ne_self_gain - eng_cal.c: ln of the correction of a reading, 0 = none from here. curves: 0 without, 1 with v and i counts. */
int ne_self_gain(uint32_t c5, uint32_t ci, uint32_t hz, float v, float i, int curves, cf *y)
{
    cf e;

    if (!SF_USE || !ne_self_ln((const void *)SF_USE, c5, ci, own_fact(hz), v, i, curves, &e))
        return 0;
    *y = (cf){ -e.r, -e.i };
    return 1;
}

/* ne_self_dc - eng_cal.c: what the offset adds to a reading z (ohms), 0 = this calibration does not know it. */
int ne_self_dc(uint32_t c8, uint32_t c6, uint32_t hz, float i, cf z, cf *y)
{
    const cf t = { z.r + 136.0f, z.i };
    const float over = t.r * t.r + t.i * t.i - 136.0f * t.r;
    float b = 100.0f * NE_F(V_BIAS);

    for (uint32_t k = c8; k; k--)
        b *= 10.0f;
    if (!SF_USE)
        return 0;
    /* the DC takes the resistance: of a coil in line, of a part with some capacitance beside it (eng_meas.c nm_volts) */
    b *= z.i < 0.0f ? (z.r > 0.0f ? z.r / (over > 1.0f ? over : 1.0f) : 0.0f) : 1.0f / (t.r > 136.0f ? t.r : 136.0f);
    return ne_self_oln((const void *)SF_USE, c8, c6, own_fact(hz), i, b, y);
}
#endif
