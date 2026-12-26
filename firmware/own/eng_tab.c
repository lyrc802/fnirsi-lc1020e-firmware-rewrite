/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_tab.c - the meter's own correction without a resistor (notes: calibration-flow.md, master file 23): from FNIRSI's
 * factory table and the Short and Open of eng_clips.c. A stage of fit.s (FG_TAB), started when a Short and an Open are both
 * there, and at the first start with nothing there, from the table alone; what it writes is what the fit of the seven resistors writes (fit_save, the frequency terms of fcal.s), so a reading
 * knows no difference. A saved fit of the seven resistors goes first: then nothing here runs (ne_tab_begin).
 *   Ohms, 1 kHz: FNIRSI's references 10 ohm .. 1 Mohm at their three levels, each in the cell FNIRSI used, their own Short
 *     and Open taken out; and the gain steps. Unknown: nu[c5], one term a range, one a current gain, a curve over the
 *     amplitude for each gain. The reference that fits worst is dropped, one after the other; exact at 10 kohm, 0.3 V.
 *   Degrees (FNIRSI's do not fit a reading): the meter's error is a delay, one a gain and range: the gain steps' angles at
 *     10 kHz; ranges 100 ohm and 1 kohm from the Short (a pure inductance beside its 1 kHz ohms), 10 kohm from the Open (its
 *     angle at 1 kHz is its own); range 100 kohm the same at every frequency by itself, it is no plain delay.
 *   Ohms at other frequencies: those of 1 kHz; from the socket's own Open also what the input's capacitance takes (nk_cable).
 * The same ohms at 1 kHz also say how large the seven resistors are, before their own fit (ne_val_step). */
#include "eng.h"

#ifndef NE_HOST
/* fit.s: the solver (R and z in PSRAM_BASE), the coefficient sets, the record */
#define FT_N            NE_W(FIT_RAM + 0x0CU)
#define FT_GK           NE_W(FIT_RAM + 0x38U)
#define FT_ZP           NE_W(FIT_RAM + 0x40U)
#define FT_FAC          ((float *)(FIT_RAM + 0x240U))
#define FT_X            ((float *)(FIT_RAM + 0x340U))
#define FT_B            ((const float *)(FIT_RAM + 0x4A0U))
#define FT_KIND_TAB     5U              /* FT_GK: made from FNIRSI's table, not by the fit of resistors */
#define AW_FITNONE      11U
#define AW_TABFQ        18U             /* the frequency terms did not get into the flash */
void fit_givens(float y);
void fit_solve(void);
float fit_ln(float x);
float fit_atan(float x);
void fit_tab_go(void);
float fit_ymag(const void *point);                              /* ln |Z| of a stored point */
float fit_fix(const void *point, uint32_t phase, float y);      /* the same without the leads */
uint32_t fc_store(const void *body, uint32_t bytes);
struct ne_cf ne_exp(struct ne_cf x);    /* eng_cal.c */
uint32_t gc_save(uint32_t kind);
uint32_t gc_kind(void);
uint32_t gc_none(void);

#define NT_REFS         18U             /* 10 ohm .. 1 Mohm at 0.1, 0.3, 0.6 V */
#define NT_ANCHOR       10U             /* 10 kohm at 0.3 V */
#define NT_ALIKE        1e-3f           /* a gain without its step measured: so near 2^n */
#define NT_DROP         8U              /* at most so many are dropped */
#define NT_RANGE        8U              /* unknowns: nu[8], range[4], c6[8], cv[8][2], ci[8][2] */
#define NT_Z6           12U
#define NT_CV           20U
#define NT_CI           36U
#define NT_N            52U
#define ND_I            7U              /* of the delays, rad at 10 kHz: V gain 1..7, I gain 1..7, ranges 100 ohm, 1, 10 kohm */
#define ND_R            14U
#define ND_N            17U
#define NT_NODES        7U

static const uint32_t nt_hz[NT_NODES] = { 1000, 10000, 20000, 30000, 50000, 70000, 100000 };
static const float nt_u[3] = { 0.1f, 0.3f, 0.6f };
static const float nt_ohm[4] = { 100.0f, 1e3f, 1e4f, 1e5f };
/* the cells FNIRSI's autorange took for its references, c5 | c6 << 3 | c8 << 6 (follows from its code, master file 23.2) */
#define C(a, b, c)      ((a) | (b) << 3 | (c) << 6)
static const uint8_t nt_cell[NT_REFS] = {
    C(6, 3, 0), C(5, 2, 0), C(4, 1, 0),  C(4, 3, 0), C(3, 2, 0), C(2, 1, 0),  C(3, 3, 1), C(1, 1, 1), C(0, 0, 1),
    C(3, 3, 2), C(1, 1, 2), C(0, 0, 2),  C(3, 3, 3), C(1, 1, 3), C(0, 0, 3),  C(3, 6, 3), C(1, 4, 3), C(0, 3, 3) };
#undef C


struct nt_pt {                          /* a stored point (amp.s) */
    uint32_t w0;                        /* cell, part << 8, frequency << 16, ladder step << 24 */
    uint16_t av, ai;                    /* counts x 16 */
    float    re, im;
};
#define NT_PARTS        8U
#define NT_LAD          8U              /* the ladder's 0.3 V */
#define NT_PMAX         (1600U * 16U)   /* counts: more is near the end of FNIRSI's own ranges */

struct ne_tab {
    const struct ne_cliprec *r;
    uint32_t set, stage, drop;          /* drop: bit reference */
    float    x[NT_N], d[ND_N], r3[NT_NODES], k;    /* the solutions; range 100 kohm's angles; the socket's capacitance */
    float    y[NT_REFS], u[NT_REFS];    /* the references, ln (read / true), and how sure */
    struct nt_pt p[NT_PARTS];           /* the resistors' points at 0.3 V, w0 = 0: none */
};
#define NT              ((struct ne_tab *)(PSRAM_FIT + 0x1000U))
struct ne_fcnode {                      /* fcal.s FN_* */
    uint32_t f;
    struct ne_cf v[8], i[32];
    uint32_t mask[8];
};
_Static_assert(sizeof(struct ne_fcnode) == FN_SIZE && sizeof(struct ne_sol) == 296, "layout");
_Static_assert(sizeof(struct ne_cliprec) <= 0x800 && sizeof(struct ne_tab) <= 0x1000, "ne_tab");

/* ---- the solver ---- */

static void nt_open(uint32_t n)
{
    const uint32_t r = n * (n + 1U) / 2U;

    for (uint32_t j = 0; j < r + n; j++)
        ((float *)PSRAM_BASE)[j] = 0.0f;
    FT_N = n;
    FT_ZP = PSRAM_BASE + 4U * r;
    for (uint32_t j = 0; j < n; j++)
        FT_X[j] = 0.0f;
}

/* nt_add - the row built in FT_X = y, sure within u; the next one begins empty. */
static void nt_add(float y, float u)
{
    const uint32_t n = FT_N;
    const float w = 1.0f / u;

    for (uint32_t j = 0; j < n; j++)
        FT_X[j] *= w;
    fit_givens(y * w);
    for (uint32_t j = 0; j < n; j++)
        FT_X[j] = 0.0f;
}

/* nt_row - what a reading of the cell c with the amplitudes av, ai depends on, s times, added to x. */
static void nt_row(float *x, float s, uint32_t c, float av, float ai)
{
    const uint32_t c5 = c & 7U, c6 = c >> 3 & 7U;
    const float a = av * 1e-3f - 1.141f, b = ai * 1e-3f - 1.141f;

    x[c5] += s;
    x[NT_RANGE + (c >> 6)] += s;
    x[NT_Z6 + c6] += s;
    x[NT_CV + 2U * c5] += s * a;
    x[NT_CV + 2U * c5 + 1U] += s * a * a;
    x[NT_CI + 2U * c6] -= s * b;
    x[NT_CI + 2U * c6 + 1U] -= s * b * b;
}

/* ne_fit_steps - fit.s fit_ties, the resistors' own fit, ohms at 1 kHz: the voltage gain steps of the socket's Open, a row
 * each, as sure as the rows of the points are weighed (110 ppm = 1): so the high end of the curve of a gain no resistor fills
 * is not left open. Only gains the resistors were read with. */
void ne_fit_steps(void)
{
    const struct ne_cliprec *r = ne_clip_rec(2);
    const uint16_t *cnt = (const uint16_t *)(FIT_RAM + 0x50U);  /* FT_CNT5, FT_COLN, FT_COLV: 0xFF = no column */
    const uint8_t *nu = (const uint8_t *)(FIT_RAM + 0x80U), *cv = (const uint8_t *)(FIT_RAM + 0xA8U);
    const float s = 1.1f;                                       /* 110 ppm / 1e-4 */

    for (uint32_t j = 0; r && j < NE_CLIP_STEPS1; j++) {
        const struct ne_gstep *v = &r->st[1][j];
        const uint32_t g = j / 3U;

        if (!(v->lo > 0.0f) || !(v->hi > 0.0f) || !cnt[g] || !cnt[g + 1U])
            continue;
        for (uint32_t i = 0; i < FT_N; i++)
            FT_X[i] = 0.0f;
        for (uint32_t i = 0; i < 2U; i++) {
            const uint32_t c = g + i;
            const float n = i ? v->hi : v->lo, a = n * 1e-3f - 1.141f, q = i ? s : -s;
            uint16_t *lo = &FT_RNGS[1][0][c], *hi = &FT_RNGS[1][1][c];

            if (n * 16.0f < (float)*lo)         /* the curve holds as far as it has rows */
                *lo = (uint16_t)(n * 16.0f);
            if (n * 16.0f > (float)*hi)
                *hi = (uint16_t)(n * 16.0f);

            if (nu[c] != 0xFFU)
                FT_X[nu[c]] = q;
            if (cv[c] != 0xFFU) {
                FT_X[cv[c]] = q * a;
                FT_X[cv[c] + 1U] = q * a * a;
            }
        }
        fit_givens(s * fit_ln(0.5f * v->hi / v->lo));
    }
}

/* ---- the references ---- */

static struct ne_cf nt_sub(struct ne_cf a, struct ne_cf b)
{
    return (struct ne_cf){ a.r - b.r, a.i - b.i };
}

static struct ne_cf nt_inv(struct ne_cf a)
{
    const float q = 1.0f / (a.r * a.r + a.i * a.i);

    return (struct ne_cf){ a.r * q, -a.i * q };
}

/* nt_tab - FNIRSI's entry: frequency q (2 = 1 kHz, 3 = 10 kHz), level l, column t (0 = the Short, 11 = the Open), as their
 * meter read it: they stored the size without the Short's, the angle as it was. */
static struct ne_cf nt_tab(uint32_t q, uint32_t l, uint32_t t)
{
    const volatile float *p = (const volatile float *)(V_BLOCK + 4U + q * 0x90U + l * 0x30U);
    const float m = p[t] + (t ? p[0] : 0.0f);
    const struct ne_cf e = ne_exp((struct ne_cf){ 0.0f, p[t + 0x2D0U / 4U] * 0.017453293f });

    return (struct ne_cf){ m * e.r, m * e.i };
}

/* nt_refs - ln (read / true) of the references: the Short's size back on, the Short out, the Open out, in this order. The Open
 * is a capacitor, taken at 10 kHz, 0.3 V: at 1 kHz its angle is noise. A size 5 % off is no reference. */
static int nt_refs(struct ne_tab *t)
{
    const struct ne_cf o = nt_inv(nt_sub(nt_tab(3, 1, 11), nt_tab(3, 1, 0)));
    const float b = o.i > 0.0f && o.i < 1e-6f ? o.i * 0.1f : 0.0f;      /* 1 / ohm at 1 kHz */
    float ohm = 10.0f;

    for (uint32_t j = 0; j < NT_REFS; j++) {
        struct ne_cf y = nt_inv(nt_sub(nt_tab(2, j % 3U, 3U + j / 3U + 1U), nt_tab(2, j % 3U, 0)));
        float m;

        y.i -= b;
        m = 1.0f / (ohm * ohm * (y.r * y.r + y.i * y.i));
        if (m > 0.9f && m < 1.1f)
            t->y[j] = 0.5f * fit_ln(m);
        else {
            t->y[j] = 0.0f;
            t->drop |= 1U << j;
        }
        t->u[j] = j % 3U == 1U ? 1.5e-4f : 3e-4f;
        if (j % 3U == 2U)
            ohm *= 10.0f;
    }
    return !(t->drop >> NT_ANCHOR & 1U);
}

/* nt_ref - the row of reference j: the amplitudes follow from the level and the 136 ohm the meter has itself. */
static void nt_ref(float *x, uint32_t j)
{
    const uint32_t c = nt_cell[j];
    float ohm = 10.0f, a;

    for (uint32_t k = j / 3U; k; k--)
        ohm *= 10.0f;
    a = nt_u[j % 3U] / (ohm + 136.0f);
    nt_row(x, 1.0f, c, a * ohm * 1753.0f * (float)(1U << (c & 7U)), a * 1720.0f * nt_ohm[c >> 6] * (float)(1U << (c >> 3 & 7U)));
}

/* ---- ohms ---- */

/* nt_solve - all rows but the dropped references; then the reference that fits worst, if it is too far off, is dropped.
 * Returns 0 = one was: again. */
static int nt_solve(struct ne_tab *t)
{
    float *const x = FT_X, bad = 4.0f;
    uint32_t n = 0, w = NT_REFS;

    nt_open(NT_N);
    for (uint32_t j = 0; j < NT_REFS; j++)
        if (!(t->drop >> j & 1U)) {
            nt_ref(x, j);
            nt_add(t->y[j], t->u[j]);
        }
    for (uint32_t j = 0; t->r && j < NE_CLIP_STEPS1; j++) {
        const struct ne_gstep *i = &t->r->st[0][j], *v = &t->r->st[1][j];
        const uint32_t g = j / 3U;

        if (i->lo > 0.0f && i->hi > 0.0f) {
            nt_row(x, 1.0f, (g + 1U) << 3, 1141.0f, i->hi);
            nt_row(x, -1.0f, g << 3, 1141.0f, i->lo);
            nt_add(-fit_ln(0.5f * i->hi / i->lo), 1e-4f);
        }
        if (v->lo > 0.0f && v->hi > 0.0f) {
            nt_row(x, 1.0f, (g + 1U) | 3U << 6, v->hi, 1141.0f);
            nt_row(x, -1.0f, g | 3U << 6, v->lo, 1141.0f);
            nt_add(fit_ln(0.5f * v->hi / v->lo), 1e-4f);
        }
    }
    for (uint32_t j = 0; j < NT_N; j++) {       /* what nothing else tells is small; */
        x[j] = 1.0f;
        nt_add(0.0f, j >= NT_CV ? 5e-3f : t->r || j - NT_RANGE < 4U ? 1e-2f : NT_ALIKE);   /* (no steps measured: the gains are what they should be) */
        if (j >= NT_CV && (j - NT_CV) % 16U > 1U) {     /*   the gains of a channel bend nearly alike */
            x[j] = 1.0f;
            x[j - 2U] = -1.0f;
            nt_add(0.0f, 1e-3f);
        }
    }
    fit_solve();
    for (uint32_t j = 0; j < NT_REFS; j++) {
        float e = -t->y[j];

        if (t->drop >> j & 1U) {
            n++;
            continue;
        }
        nt_ref(x, j);
        for (uint32_t i = 0; i < NT_N; i++) {
            e += x[i] * FT_B[i];
            x[i] = 0.0f;
        }
        e = (e < 0.0f ? -e : e) / t->u[j];
        if (e >= bad) {
            bad = e;
            w = j;
        }
    }
    if (w == NT_REFS || n >= NT_DROP)
        return 1;
    t->drop |= 1U << w;
    return 0;
}

/* nt_off - ln (read / true) of a reading with the solution. */
static float nt_off(const struct ne_tab *t, uint32_t c, float av, float ai)
{
    float x[NT_N], s = 0.0f;

    for (uint32_t j = 0; j < NT_N; j++)
        x[j] = 0.0f;
    nt_row(x, 1.0f, c, av, ai);
    for (uint32_t j = 0; j < NT_N; j++)
        s += x[j] * t->x[j];
    return s;
}

/* nt_exact - the solution, moved so that it is exact at the anchor. */
static void nt_exact(struct ne_tab *t)
{
    float s = -t->y[NT_ANCHOR];

    for (uint32_t j = 0; j < NT_N; j++)
        t->x[j] = FT_B[j];
    for (uint32_t j = 0; j < NT_N; j++)
        FT_X[j] = 0.0f;
    nt_ref(FT_X, NT_ANCHOR);
    for (uint32_t j = 0; j < NT_N; j++) {
        s += FT_X[j] * t->x[j];
        FT_X[j] = 0.0f;
    }
    if (!(t->drop >> NT_ANCHOR & 1U))
        for (uint32_t j = 0; j < 4U; j++)
            t->x[NT_RANGE + j] -= s;
}

/* nt_sets - the solution for gc_save; the same at every frequency (the rest: the frequency terms). */
static void nt_sets(struct ne_tab *t)
{
    nt_exact(t);
    for (uint32_t q = 0; q < 4U; q++) {
        for (uint32_t k = 0; k < 2U; k++) {
            struct ne_sol *o = &FT_SETS[q][k];

            for (uint32_t j = 0; j < 32U; j++)
                o->z[j] = k ? 0.0f : t->x[NT_RANGE + (j >> 3)] + t->x[NT_Z6 + (j & 7U)];
            for (uint32_t j = 0; j < 8U; j++) {
                o->nu[j] = k ? 0.0f : t->x[j];
                for (uint32_t i = 0; i < 2U; i++) {
                    o->cv[j][i] = k ? 0.0f : t->x[NT_CV + 2U * j + i];
                    o->ci[j][i] = k ? 0.0f : t->x[NT_CI + 2U * j + i];
                }
            }
            o->nuok = o->cvok = o->ciok = 0xFFU;
            o->zok = 0xFFFFFFFFU;
        }
        for (uint32_t j = 0; j < 8U; j++) {
            FT_RNGS[q][0][j] = FT_RNGS[q][2][j] = 50U * 16U;
            FT_RNGS[q][1][j] = FT_RNGS[q][3][j] = 2047U * 16U;
        }
    }
    FT_GK = FT_KIND_TAB;
}

/* ---- the seven resistors ---- */

/* ne_val_open - fit.s, the fit of the resistors begins. */
void ne_val_open(void)
{
    struct ne_tab *t = NT;

    t->r = ne_clip_rec(2);
    t->stage = t->drop = 0;
    for (uint32_t j = 0; j < NT_PARTS; j++)
        t->p[j].w0 = 0;
}

/* ne_val_pt - a point at 1 kHz: of those at 0.3 V the one with the largest signals stays, the cell FNIRSI's autorange takes. */
void ne_val_pt(const struct nt_pt *q)
{
    const uint32_t part = q->w0 >> 8 & 0xFFU;
    struct nt_pt *p = &NT->p[part];

    if (part >= NT_PARTS || q->w0 >> 28 == 15U || (q->w0 >> 24 & 15U) != NT_LAD || q->av > NT_PMAX || q->ai > NT_PMAX)
        return;
    if (!p->w0 || (uint32_t)q->av * q->ai > (uint32_t)p->av * p->ai)
        *p = *q;
}

/* ne_val_step - fit.s, once per main-loop pass, after the first scan: FT_FAC, what each resistor is by FNIRSI's curve: its point
 * at 0.3 V, the leads out, corrected as a meter without resistors would. None: 0. Returns 1 = done. */
uint32_t ne_val_step(void)
{
    struct ne_tab *t = NT;

    if (!t->stage) {
        t->stage = 1;
        if (nt_refs(t))
            return 0;
        for (uint32_t j = 0; j < NT_PARTS; j++)
            t->p[j].w0 = 0;
    } else {
        if (!nt_solve(t))
            return 0;
        nt_exact(t);
    }
    for (uint32_t j = 0; j < NT_PARTS; j++) {
        const struct nt_pt *p = &t->p[j];
        float v = 0.0f;

        if (p->w0) {
            const float y = fit_ymag(p), d = fit_fix(p, 0, y) - y
                        - nt_off(t, p->w0 & 0xFFU, (float)p->av * 0.0625f, (float)p->ai * 0.0625f);

            v = __builtin_sqrtf(p->re * p->re + p->im * p->im) * ne_exp((struct ne_cf){ d, 0.0f }).r;    /* (d is small, as ne_exp wants it) */
        }
        FT_FAC[j] = v;
    }
    return 1;
}

/* ---- degrees ---- */

/* nt_drow - the delays a reading of the cell c depends on, s times (s = f / 10 kHz). */
static void nt_drow(float *x, uint32_t c, float s)
{
    const uint32_t c5 = c & 7U, c6 = c >> 3 & 7U, c8 = c >> 6;

    if (c5)
        x[c5 - 1U] += s;
    if (c6)
        x[ND_I + c6 - 1U] += s;
    if (c8 < 3U)
        x[ND_R + c8] += s;
}

static float nt_delay(const float *d, uint32_t c, float s)
{
    const uint32_t c5 = c & 7U, c6 = c >> 3 & 7U, c8 = c >> 6;

    return s * ((c5 ? d[c5 - 1U] : 0.0f) + (c6 ? d[ND_I + c6 - 1U] : 0.0f) + (c8 < 3U ? d[ND_R + c8] : 0.0f));
}

static void nt_angles(struct ne_tab *t)
{
    float *const x = FT_X;
    const struct ne_cliprec *r = t->r;
    const struct ne_clippt *o1 = &r->o[3];
    const float own = fit_atan(-o1->z.r / o1->z.i), ohm = r->s[1].z.r;

    nt_open(ND_N);
    for (uint32_t j = 0; j < 7U; j++) {
        const struct ne_gstep *i = &r->st[0][NE_CLIP_STEPS1 + j], *v = &r->st[1][NE_CLIP_STEPS1 + j];

        if (i->lo > 0.0f) {                     /* more current angle = less of the reading's */
            nt_drow(x, (j + 1U) << 3 | 3U << 6, 1.0f);
            nt_drow(x, j << 3 | 3U << 6, -1.0f);
            nt_add(-i->ang, 1e-4f);
        }
        if (v->lo > 0.0f) {
            nt_drow(x, (j + 1U) | 3U << 6, 1.0f);
            nt_drow(x, j | 3U << 6, -1.0f);
            nt_add(v->ang, 1e-4f);
        }
    }
    for (uint32_t j = 4; j < NT_NODES; j++) {
        const struct ne_clippt *p = &r->s[NE_CLIP_SPT(j + 1U)];       /* 50, 70, 100 kHz at gain 0 */

        nt_drow(x, p->cell, (float)nt_hz[j] * 1e-4f);
        nt_add(fit_atan((ohm - p->z.r) / p->z.i), 1e-3f);
        if (j > 4U) {
            p = &r->s[NE_CLIP_NSX + j - 5U];
            nt_drow(x, p->cell, (float)nt_hz[j] * 1e-4f);
            nt_add(fit_atan((ohm - p->z.r) / p->z.i), 1e-3f);
        }
        p = &r->o[NE_CLIP_NOX + j - 4U];
        nt_drow(x, p->cell, (float)nt_hz[j] * 1e-4f);
        nt_add(fit_atan(-p->z.r / p->z.i) - own, 1e-3f);
    }
    for (uint32_t j = 0; j < ND_N; j++) {
        x[j] = 1.0f;
        nt_add(0.0f, 1.0f);
    }
    fit_solve();
    for (uint32_t j = 0; j < ND_N; j++)
        t->d[j] = FT_B[j];
    t->r3[0] = 0.0f;
    for (uint32_t j = 1; j < NT_NODES; j++) {
        const struct ne_clippt *p = &r->o[3U + j];

        t->r3[j] = fit_atan(-p->z.r / p->z.i) - own - nt_delay(t->d, p->cell, (float)nt_hz[j] * 1e-4f);
    }
}

/* nt_true - a point of the Open with the correction found: ohms at 1 kHz, degrees at its frequency (node j). */
static struct ne_cf nt_true(const struct ne_tab *t, const struct ne_clippt *p, uint32_t j)
{
    const float a = nt_delay(t->d, p->cell, (float)nt_hz[j] * 1e-4f) + (p->cell >> 6 == 3U ? t->r3[j] : 0.0f);
    const struct ne_cf g = ne_exp((struct ne_cf){ -nt_off(t, p->cell, p->av, p->ai), -a }), z = p->z;

    return (struct ne_cf){ z.r * g.r - z.i * g.i, z.r * g.i + z.i * g.r };
}

/* ---- the frequency terms ---- */

static uint32_t nt_terms(const struct ne_tab *t)
{
    struct ne_fcnode *n = (struct ne_fcnode *)PSRAM_BASE;

    for (uint32_t j = 0; j < NT_NODES; j++, n++) {
        const float s = j ? (float)nt_hz[j] * 1e-4f : 0.0f, f = s * 1e4f;

        n->f = nt_hz[j];
        for (uint32_t c = 0; c < 8U; c++) {
            n->v[c] = (struct ne_cf){ 0.0f, c ? s * t->d[c - 1U] : 0.0f };
            n->mask[c] = 0xFFFFFFFFU;
        }
        for (uint32_t c = 0; c < 32U; c++)      /* the reading's term is V - I */
            n->i[c] = (struct ne_cf){ -fit_ln(1.0f - t->k * nt_ohm[c >> 3] * f * f),
                                      -nt_delay(t->d, c << 3, s) - (c >> 3 == 3U ? t->r3[j] : 0.0f) };
    }
    return fc_store((const void *)PSRAM_BASE, NT_NODES * sizeof *n);
}

/* ne_tab_own - the correction in use: 0 = none, 1 = made here, 2 = the fit of the resistors. */
uint32_t ne_tab_own(void)
{
    const uint32_t k = gc_kind();

    return !k ? 0U : k == FT_KIND_TAB ? 1U : 2U;
}

/* ne_tab_begin - a Short or Open of the leads `set` has just been kept: if both are there, and no fit of resistors is saved, the
 * correction is made anew (AM_ST = AS_FIT, ne_tab_step). From the socket's points when it has them: they hold nothing but the
 * meter itself; then other leads change nothing any more. 3 = nothing measured, no correction there (a start): from the table
 * alone, the gain steps and the delays then count as none. Returns 0 = nothing to do. */
int ne_tab_begin(uint32_t set)
{
    const uint32_t own = ne_tab_own();
    const struct ne_cliprec *r = ne_clip_rec(2);
    struct ne_tab *t = NT;

    if (own == 2U || (set == 3U && !gc_none()))
        return 0;                                               /* 3: nor where a record is stored but refused */
    if (r) {
        if (own && set != 2U)
            return 0;
        set = 2;
    } else if (set < 3U) {
        r = ne_clip_rec(set);
        if (!r)
            return 0;
    }
    for (uint32_t j = 0; j < ND_N; j++)
        t->d[j] = 0.0f;
    for (uint32_t j = 0; j < NT_NODES; j++)
        t->r3[j] = 0.0f;
    t->k = 0.0f;
    t->r = r;
    t->set = set;
    t->stage = t->drop = 0;
    fit_tab_go();
    return 1;
}

/* ne_tab_step - fit.s, once per main-loop pass: 0 = more to do, else AW_*. */
uint32_t ne_tab_step(void)
{
    struct ne_tab *t = NT;

    switch (t->stage) {
    case 0:
        if (!nt_refs(t))
            return AW_FITNONE;
        break;
    case 1:
        if (!nt_solve(t))
            return 0;
        nt_sets(t);
        break;
    case 2: {
        struct ne_cf z[6];

        if (!t->r)
            break;
        nt_angles(t);
        for (uint32_t j = 0; j < 3U; j++) {
            z[j] = nt_true(t, &t->r->o[NE_CLIP_NOX - 3U + j], 4U + j);
            z[3U + j] = nt_true(t, &t->r->o[NE_CLIP_NOX + j], 4U + j);
        }
        t->k = t->set == 2U ? ne_clip_k(z, z + 3) : 0.0f;
        break;
    }
    case 3: {
        const uint32_t w = gc_save(FT_KIND_TAB);

        if (w != AW_FITOK)
            return w;
        break;
    }
    default:
        return nt_terms(t) ? AW_TABFQ : AW_FITOK;
    }
    t->stage++;
    return 0;
}
#endif
