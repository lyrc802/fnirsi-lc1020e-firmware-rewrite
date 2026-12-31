/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_cal.c - the calibration of the whole meter: kept in the flash, taken out of every reading; and holding one gain and one
 * test level, which the calibration and the tools on the Mac need.
 *
 * What is kept is what the fit found (fit.s, eng_tab.c), as it found it. A reading Z is wrong by a factor e^(V + I + v - i):
 *   V, I   one number for each of the 8 gains of the voltage side and for each of the 32 (4 resistors x 8) of the current side,
 *   v, i   (c1 + c2 a) a, a = ln (signal in counts / 1141): what a gain changes with the size of its signal (from FNIRSI's
 *          table, and in the fits of before 2026-12-27: a = counts / 1000 - 1.141),
 * each for 100 Hz, 1, 10 and 100 kHz, each as size (ln) and angle (rad). So everything is added up as it stands, and one e^x at
 * the end gives the correction; nothing is a table with steps.
 *   Other frequencies: 1 kHz's numbers and the frequency term of the gain (fcal.s), known at ten; between them an equation and
 *   smooth curves, never straight lines, all of it over the frequency really made (gc_over).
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

#define GC_SIDED        0x100U          /* in the kind */
#define GC_LOG          0x200U          /* the curves go by ln (counts / 1141) */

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

/* What fcal.s keeps in the flash and fq.s finds: the frequency terms, and behind the nodes what the offset does (own.inc FN_, OF_). */
#define FC_NODES        11U
struct fc_rec {
    uint32_t magic, len, crc, n;
    struct fc_node {
        uint32_t f;                     /* Hz as set */
        cf v[8], i[32];                 /* T = v[c5] - i[8 c8 + c6], where mask[c5] has the bit */
        uint32_t mask[8];
    } node[];
};
struct of_rec {
    uint32_t magic;
    float k[12][4];                     /* V[c5], I[c8]: a re, im, b re, im: a + b f / 100 kHz */
    uint32_t mask;                      /* of the 12, then of the 3 rows */
    int16_t c[3][3][8][2];              /* row, frequency, c6: re, im, 2e-6 each */
};
_Static_assert(sizeof(struct fc_node) == FN_SIZE && sizeof(struct of_rec) == OF_SIZE, "fcal.s");
const struct fc_rec *fcal_rec(void);
int gc_term(uint32_t c5, uint32_t cell, uint32_t hz, cf *t);
int gc_ofs(uint32_t c5, uint32_t c8, uint32_t c6, uint32_t hz, cf *o);

#define GC              ((const struct gc_rec *)NE_W(OWN_GC + GC_REC))          /* the copy in use, 0 = none */
#define GC_STAGE        ((struct gc_rec *)PSRAM_BASE)
#define GC_RAWF(o)      NE_F(OWN_GC + GC_RAW + (o))

void ne_self_load(void);                                                /* eng_self.c */
int ne_self_gain(uint32_t c5, uint32_t ci, uint32_t hz, float v, float i, int curves, cf *y);
float ne_self_strength(float s, float p);
int ne_self_dc(uint32_t c8, uint32_t c6, uint32_t hz, float i, cf z, cf *y);
const void *clip_page(uint32_t page);                                   /* clips.s */
uint32_t clip_write(uint32_t page, const void *x, uint32_t bytes);
uint32_t clip_crc(const void *x, uint32_t bytes);
uint32_t ne_a_ctl(void);                                                /* eng_shim.s */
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
    ne_self_load();
}

/* gc_start - at every start, before the first reading (ctl.s). */
void gc_start(void)
{
    gc_load();
    ne_side_new(0);
}

/* gc_none - 1: no calibration was ever kept here (one that is there but damaged is not "none"). */
uint32_t gc_none(void)
{
    return gc_copy(0)->magic != GC_MAGIC && gc_copy(1)->magic != GC_MAGIC;
}

/* gc_kind - where the one in use comes from (FT_GK; the self-calibration: 1), 0 = there is none. */
uint32_t gc_kind(void)
{
    return NE_W(OWN_AMP + AM_SELFR) ? 1U : GC ? GC->kind & 0xFFU : 0U;
}

/* gc_sided - 1: it was made with the leak and the path of eng_path.c taken out, so a reading must be without them too. */
int gc_sided(void)
{
    return NE_W(OWN_AMP + AM_SELFR) || (GC && GC->kind & GC_SIDED);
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
    n->kind = kind | (NE_SIDE->on ? GC_SIDED : 0U) | (kind != FT_KIND_TAB ? GC_LOG : 0U);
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

/* ---- between the frequencies measured ---- */

static const float gc_f[4] = { 1e2f, 1e3f, 1e4f, 1e5f };        /* the four places */

/* nc_slope - of the curve at point i: between the slopes of its two sides, 0 at a peak; at an end what three points tell. */
static float nc_slope(const float *x, const float *y, uint32_t n, uint32_t i)
{
    const uint32_t end = i == 0U || i == n - 1U, a = i ? i - 1U : 0U, b = !end ? i : i ? i - 2U : 1U;
    const float h = x[a + 1U] - x[a], d = (y[a + 1U] - y[a]) / h;
    float g, e, v;

    if (n < 3U)
        return d;
    g = x[b + 1U] - x[b];
    e = (y[b + 1U] - y[b]) / g;
    if (!end)
        return (d > 0.0f) != (e > 0.0f) ? 0.0f : 3.0f * (h + g) / ((2.0f * g + h) / d + (g + 2.0f * h) / e);
    v = d + (d - e) * h / (h + g);
    if ((v > 0.0f) != (d > 0.0f))
        return 0.0f;
    return (d > 0.0f) != (e > 0.0f) && __builtin_fabsf(v) > 3.0f * __builtin_fabsf(d) ? 3.0f * d : v;
}

/* ne_curve - through n points (x rising), at `at`: cubics that meet with one slope and never swing past a point (Fritsch and
 * Butland's); beyond an end the end. */
float ne_curve(const float *x, const float *y, uint32_t n, float at)
{
    uint32_t i = 0;
    float h, u, d, a, b;

    if (!(at > x[0]))
        return y[0];
    if (at >= x[n - 1U])
        return y[n - 1U];
    while (at >= x[i + 1U])
        i++;
    h = x[i + 1U] - x[i];
    d = (y[i + 1U] - y[i]) / h;
    u = at - x[i];
    a = nc_slope(x, y, n, i);
    b = nc_slope(x, y, n, i + 1U);
    return y[i] + u * (a + u / h * (3.0f * d - 2.0f * a - b + u / h * (a + b - 2.0f * d)));
}

static float gc_dot(const float *a, const float *b, uint32_t from, uint32_t n)
{
    float s = 0.0f;

    for (; from < n; from++)
        s += a[from] * b[from];
    return s;
}

/* gc_over - y, known at the n frequencies f, at the frequency `at`: the equation of m powers of f, from f^lo on, that fits it
 * best from 1 kHz up (least squares, a power at a time, each freed of the ones before), and what it misses at the known ones on a
 * smooth curve. (y is used up.) */
float __attribute__((noinline)) gc_over(const float *f, float *y, uint32_t n, float at, uint32_t lo, uint32_t m)
{
    float q[3][FC_NODES + 1U], c, sum = 0.0f;
    uint32_t low = 0;

    while (low < n && f[low] < 1e3f)
        low++;
    if (n - low <= m)
        m = 0;                                          /* too few for an equation */
    for (uint32_t k = 0; k < m; k++) {
        for (uint32_t j = 0; j <= n; j++) {
            const float u = 1e-5f * (j < n ? f[j] : at);

            q[k][j] = k ? u * q[k - 1U][j] : lo ? u * u : 1.0f;
        }
        for (uint32_t l = 0; l < k; l++) {
            c = gc_dot(q[k], q[l], low, n) / gc_dot(q[l], q[l], low, n);
            for (uint32_t j = 0; j <= n; j++)
                q[k][j] -= c * q[l][j];
        }
        c = gc_dot(y, q[k], low, n) / gc_dot(q[k], q[k], low, n);
        for (uint32_t j = 0; j < n; j++)
            y[j] -= c * q[k][j];
        sum += c * q[k][n];
    }
    return sum + ne_curve(f, y, n, at);
}

/* gc_word - the frequency of a point; the fits of before 2026-12-26 called 69231 Hz 70000 (FNIRSI's table is worked out at 70000). */
static uint32_t gc_word(const struct fc_node *p)
{
    return p->f == 70000U && !(GC && (GC->kind & 0xFFU) == FT_KIND_TAB) ? 69231U : p->f;
}

/* gc_term - T: what a gain pair's correction at a frequency is other than at 1 kHz (ln; size, angle); 0 = not known: the ones
 * measured next to it on both sides must know it. */
int gc_term(uint32_t c5, uint32_t cell, uint32_t hz, cf *t)
{
    const struct fc_rec *r = fcal_rec();
    float f[FC_NODES], y[2][FC_NODES], at;
    uint32_t n = 0, below = 1, above = 2;

    if (!r)
        return 0;
    for (uint32_t j = 0; j < r->n; j++) {
        const struct fc_node *p = &r->node[j];

        if (gc_word(p) != hz)
            continue;
        *t = (cf){ p->v[c5].r - p->i[cell].r, p->v[c5].i - p->i[cell].i };      /* one of them: as it was measured */
        return p->mask[c5] >> cell & 1U;
    }
    at = own_fact(hz);
    for (uint32_t j = 0; j < r->n; j++) {
        const struct fc_node *p = &r->node[j];
        const uint32_t has = p->mask[c5] >> cell & 1U;
        const float x = ne_node(gc_word(p));

        if (x <= at)
            below = has;
        if (x >= at && above == 2U)
            above = has;
        if (!has)
            continue;
        f[n] = x;
        y[0][n] = p->v[c5].r - p->i[cell].r;
        y[1][n++] = p->v[c5].i - p->i[cell].i;
    }
    if (!below || !above || !n)
        return 0;
    *t = (cf){ gc_over(f, y[0], n, at, 2, 3), gc_over(f, y[1], n, at, 0, 2) };  /* f^2, f^3, f^4: a roll-off; a + b f: a delay */
    return 1;
}

/* gc_ofs - O: what the DC offset adds to that (fq.s); 0 = not known. V[c5] + I[c8], each a + b f; in range 100 kohm by current gain at
 * 1, 10 and 100 kHz, measured with three voltage gains: the nearest one known. */
int gc_ofs(uint32_t c5, uint32_t c8, uint32_t c6, uint32_t hz, cf *o)
{
    static const uint8_t near[3][3] = { { 2, 0, 1 }, { 0, 1, 2 }, { 1, 0, 2 } };        /* rows: gain 2, 3, 1 */
    static const float at[3] = { 0.01f, 0.1f, 1.0f };
    const struct fc_rec *r = fcal_rec();
    const float f = 1e-5f * own_fact(hz);
    const struct of_rec *t;
    uint32_t len, kind, need = 1U << c5, row = 3;
    float y[2][3];
    cf s = { 0.0f, 0.0f };

    if (!r)
        return 0;
    len = r->len - r->n * sizeof r->node[0];
    if (len != OF_SIZE && len != OF_SIZE2 && len != OF_SIZE1)
        return 0;
    t = (const struct of_rec *)&r->node[r->n];
    kind = t->magic - OF_MAGIC;                         /* 0: without the part by current gain */
    if (kind & ~(3U * OF_MAGICD))
        return 0;
    if (kind && c8 == 3U) {
        for (uint32_t j = 3; j-- > 0U; )
            if (t->mask >> (12U + near[c5 < 2U ? 0 : c5 == 2U ? 1 : 2][j]) & 1U)
                row = near[c5 < 2U ? 0 : c5 == 2U ? 1 : 2][j];
        if (row == 3U)
            return 0;
        for (uint32_t j = 0; j < 3U; j++)
            for (uint32_t i = 0; i < 2U; i++)
                y[i][j] = 2e-6f * (float)t->c[row][j][c6][i];
        s = (cf){ ne_curve(at, y[0], 3, f), ne_curve(at, y[1], 3, f) };
        row = row == 2U ? 1U : row + 2U;                /* its voltage gain */
        need = row == c5 ? 0U : need | 1U << row;
    } else {
        row = 8U + c8;
        need |= 1U << row;
    }
    if ((t->mask & need) != need)
        return 0;
    if (need) {
        const float *a = t->k[c5], *b = t->k[row], g = row < 8U ? -1.0f : 1.0f;

        s.r += a[0] + a[2] * f + g * (b[0] + b[2] * f);
        s.i += a[1] + a[3] * f + g * (b[1] + b[3] * f);
    }
    *o = s;
    return 1;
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

/* ne_size - what the curves of the resistors' fit go by, n = counts; 0 at zombu4's gauge node. */
float ne_size(float n)
{
    return fit_ln(n * (1.0f / 1141.0f));
}

/* gc_bend - ln of the curves' part at place q for signals of v and i counts; a signal smaller than any that was measured: the curve's
   value at its end; 0 (and 0 0) above what was measured. */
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
    if (!(16.0f * v <= r->vhi[c5] && 16.0f * i <= r->ihi[c6]))
        return 0;                                       /* (not a number: neither) */
    if (16.0f * v < r->vlo[c5])
        v = 0.0625f * r->vlo[c5];
    if (16.0f * i < r->ilo[c6])
        i = 0.0625f * r->ilo[c6];
    if (g->kind & GC_LOG) {
        v = ne_size(v);
        i = ne_size(i);
    } else {
        v = v * 0.001f - 1.141f;
        i = i * 0.001f - 1.141f;
    }
    for (uint32_t k = 0; k < 2U; k++)
        d[k] = (s[k].ci[c6][0] + s[k].ci[c6][1] * i) * i - (s[k].cv[c5][0] + s[k].cv[c5][1] * v) * v;
    *y = (cf){ d[0], d[1] };
    return 1;
}

/* gc_hump - 1 at 10 kHz, as much as at 1 and 100 kHz taken off. */
static float gc_hump(float f)
{
    const float x = 1e-4f * f - 1e4f / f;

    return (1.0f / (1.0f + x * x) - 0.0101010f) * 1.0102041f;
}

/* gc_lnl - the curves' part at any frequency (below 1 kHz: as there): a + b f + c h(f) through 1, 10 and 100 kHz, h a hump around
 * 10 kHz; in the older fits (no GC_LOG) a smooth curve through the three. */
cf gc_lnl(uint32_t hz, uint32_t codes, float v, float i)
{
    const float at = own_fact(hz);
    float y[2][3];
    cf d;

    for (uint32_t q = 0; q < 3U; q++) {
        gc_bend(q + 1U, codes, v, i, &d);
        y[0][q] = d.r;
        y[1][q] = d.i;
    }
    if (GC && GC->kind & GC_LOG) {
        const float f = at < 1e3f ? 1e3f : at, h = gc_hump(f), u = (f - 1e3f) * (1.0f / 99e3f) - h * (1.0f / 11.0f);

        for (uint32_t k = 0; k < 2U; k++)
            y[k][0] += u * (y[k][2] - y[k][0]) + h * (y[k][1] - y[k][0]);
        return (cf){ y[0][0], y[1][0] };
    }
    return (cf){ ne_curve(gc_f + 1, y[0], 3, at), ne_curve(gc_f + 1, y[1], 3, at) };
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

/* gc_rough - the same at a frequency without a term: a smooth curve through the places that know the gain, its neighbors do. */
static uint32_t gc_rough(uint32_t c5, uint32_t cell, uint32_t codes, uint32_t hz, cf *y)
{
    const float at = own_fact(hz);
    uint32_t n = 0, below = GF_ON | GF_BEND, above = 0;
    float f[4], v[2][4];
    cf d;

    for (uint32_t q = 0; q < 4U; q++) {
        const uint32_t fl = gc_part(q, c5, cell, codes, &d);

        if (gc_f[q] <= at)
            below = fl;
        if (gc_f[q] >= at && !(above & 0x100U))
            above = fl | 0x100U;
        if (fl == GF_NONE)
            continue;
        f[n] = gc_f[q];
        v[0][n] = d.r;
        v[1][n++] = d.i;
    }
    if (!(below & above & GF_ON))
        return GF_NONE;
    *y = (cf){ ne_curve(f, v[0], n, at), ne_curve(f, v[1], n, at) };
    return below & above;
}

/* gc_gain - z = a reading as it was measured (the raw record holds its gains and signals) -> 1, f = its correction; 0 = none. */
uint32_t gc_gain(cf z, cf *f)
{
    const uint32_t codes = NE_W(OWN_GC + GC_RAW + RW_C5), hz = NE_W(V_FREQ), func = NE_W(V_FUNC);
    const uint32_t c5 = codes & 7U, c6 = codes >> 8 & 7U, c8 = codes >> 16 & 3U, cell = 8U * c8 + c6;
    uint32_t fl = 0;
    float n;
    cf y, t;

    if (!NE_W(OWN_AMP + AM_ST) && NE_W(OWN_AMP + AM_SELFR)) {
        const float s = GC_RAWF(RW_AI), p = 0.5f * ((float)NE_H(OWN_GC + GC_RAW + RW_MAX2) - (float)NE_H(OWN_GC + GC_RAW + RW_MIN2));

        if (ne_self_gain(c5, cell, hz, GC_RAWF(RW_AV), ne_self_strength(s, p), 1, &y))
            fl = GF_ON | GF_TERM | GF_BEND;             /* (a capacitor's current comes in spikes) */
    }
    if (!fl && GC && !NE_W(OWN_AMP + AM_ST)) {          /* (a calibration wants its readings as they are) */
        if (hz != 1000U && gc_term(c5, cell, hz, &t) && gc_cell(1, c5, cell, &y)) {
            fl = GF_ON | GF_TERM;
            y = (cf){ y.r - t.r, y.i - t.i };
            if (gc_bend(1, codes, GC_RAWF(RW_AV), GC_RAWF(RW_AI), &t)) {
                t = gc_lnl(hz, codes, GC_RAWF(RW_AV), GC_RAWF(RW_AI));
                y = (cf){ y.r + t.r, y.i + t.i };
                fl |= GF_BEND;
            }
        } else
            fl = gc_rough(c5, cell, codes, hz, &y);
    }
    NE_W(OWN_GC + GC_FL) = fl;
    if (!(fl & GF_ON))
        return 0;
    if (NE_F(V_BIAS) != 0.0f && func != 2U && (func & 1U || __builtin_fabsf(z.r) + z.i >= 0.0f) && (ne_self_dc(c8, c6, hz, GC_RAWF(RW_AI), z, &t) || gc_ofs(c5, c8, c6, hz, &t)))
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

    if (ne_self_gain(c5, cell, hz, 0.0f, 0.0f, 0, &y))
        return ne_exp(y);
    if ((hz != 1000U && !gc_term(c5, cell, hz, &t)) || !gc_1k(c5, cell, &y))
        return (cf){ 0.0f, 0.0f };
    return ne_exp((cf){ y.r - t.r, y.i - t.i });
}

/* clip_gain_at - the same with the curves, for signals of v and i counts. */
cf clip_gain_at(uint32_t c5, uint32_t cell, uint32_t hz, float v, float i)
{
    const uint32_t codes = c5 | (cell & 7U) << 8 | cell >> 3 << 16;
    const cf g = clip_gain(c5, cell, hz);
    cf y;

    if (ne_self_gain(c5, cell, hz, v, i, 1, &y))
        return ne_exp(y);
    return gc_bend(1, codes, v, i, &y) ? ne_mul(g, ne_exp(gc_lnl(hz, codes, v, i))) : g;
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
    return NE_W(V_SCREEN) != 1U || NE_W(V_CAL_RUN) || ne_a_ctl() & NC_OFF;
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
    if (NE->m.drive && !NE_W(V_CAL_RUN))
        meas_restart_dac();                             /* the level on the screen again */
}

/* gc_usb - over USB (eng_usb.c): what 1 = hold the gains x (c5 | c6 << 8 | c8 << 16; all ones: let go), 2 = hold the test level
 * x (a float's bits, 0.05 .. 2.34 V, while gains are held; 0: the one on the screen), 3 = nothing, just look. -> S_... */
uint32_t gc_usb(uint32_t what, uint32_t x)
{
    const union { uint32_t u; float f; } v = { x };
    const int off = (what == 1U && x == 0xFFFFFFU) || (what == 2U && !x);

    if (what < 3U && !off) {
        if (what == 1U ? (x & ~0x030707U) != 0U : !(v.f >= 0.05f && v.f <= 2.34f))
            return S_BAD_ARG;
        if (NE_W(OWN_AMP + AM_ST))
            return S_BUSY;
        if (NE_W(V_CAL_RUN))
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
    if (NE_W(V_CAL_RUN))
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
