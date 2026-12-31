/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_path.c - what the meter adds to the voltage by itself (notes: measuring/12s, 12v): a few tenths of a count, most at 9 kHz and
 * below 100 Hz, the same whatever is connected, so it counts only beside a tiny voltage: small resistances, V gains 4 .. 7.
 *   h(f, V) = [ a / (1 + j f / fa)  +  (b + c (f / 9 kHz)^2) / (1 - y^2 + j y / Q) / (1 + j f / 14.1 kHz) ] (1 + s ln(V / 0.35 V)),
 *   y = f / f0, times a factor for each V gain; V the generator's level. The form is general, all numbers but the 14.1 kHz are found by
 * each meter itself in the Short of its sockets (eng_clips.c): the short's own R and L grow with the drive, h hardly does.
 * Then what goes with the gains (eng.h struct ne_side): the leak from the Short's current gains, the path from the Open's V gains. */
#include "eng.h"

typedef struct ne_cf cf;
enum { PA, PB, PC, PFA, PF0, PQ, PS, PG, PR = PG + 6, PX, PW, PN };     /* .. PG: V gains 4, 6, 7; the short: ohm, ohm / kHz; leak / kHz */

#ifdef NE_HOST
static float np_room[PN * (PN + 1U)];
#else
#define np_room         ((float *)PSRAM_BASE)
#endif

/* start, step for the slope, least, most; the leak in 1e-4, the short in mohm */
static const float np_lim[PN][4] = {
    { 0.2f, 0.01f, 0.0f, 2.0f }, { -0.1f, 0.01f, -1.0f, 1.0f }, { -0.1f, 0.01f, -1.0f, 1.0f }, { 0.03f, 0.002f, 0.003f, 0.3f },
    { 9.0f, 0.1f, 5.0f, 14.0f }, { 1.5f, 0.05f, 0.4f, 8.0f }, { 0.3f, 0.02f, 0.0f, 0.8f },
    { 1.1f, 0.03f, 0.0f, 2.0f }, { 0.0f, 0.03f, -1.0f, 1.0f }, { 0.8f, 0.03f, 0.0f, 2.0f }, { 0.0f, 0.03f, -1.0f, 1.0f },
    { 0.6f, 0.03f, 0.0f, 2.0f }, { 0.0f, 0.03f, -1.0f, 1.0f },
    { 0.3f, 0.02f, 0.0f, 20.0f }, { 0.15f, 0.01f, 0.0f, 5.0f }, { 0.08f, 0.01f, -1.0f, 1.0f } };

cf ne_mul(cf a, cf b)
{
    return (cf){ a.r * b.r - a.i * b.i, a.r * b.i + a.i * b.r };
}

/* a / b */
cf ne_div(cf a, cf b)
{
    const float q = 1.0f / (b.r * b.r + b.i * b.i);

    return (cf){ (a.r * b.r + a.i * b.i) * q, (a.i * b.r - a.r * b.i) * q };
}

/* np_hum - counts at k kHz, V gain c5 (below 4: as 4, only the bump at 9 kHz), l = ln(V / 0.35 V). */
static cf np_hum(const float *x, float k, uint32_t c5, float l)
{
    const float y = k / x[PF0], u = k / 9.0f, d = 1.0f + x[PS] * l;
    cf h = ne_div((cf){ x[PA], 0.0f }, (cf){ 1.0f, k / x[PFA] });
    const cf p = ne_div((cf){ x[PB] + x[PC] * u * u, 0.0f }, ne_mul((cf){ 1.0f - y * y, y / x[PQ] }, (cf){ 1.0f, k / 14.1f }));

    h = (cf){ h.r + p.r, h.i + p.i };
    if (c5 < 4U)
        h = p;                                          /* (what rises below 100 Hz was only seen at the high gains) */
    if (c5 != 5U)
        h = ne_mul(h, *(const cf *)(x + PG + (c5 <= 4U ? 0U : 2U * c5 - 10U)));
    return (cf){ h.r * (d > 0.3f ? d : 0.3f), h.i * (d > 0.3f ? d : 0.3f) };
}

/* np_off - point p against x, both parts over their error. */
static cf np_off(const float *x, const struct ne_pathpt *p)
{
    const cf h = np_hum(x, p->khz, p->c5, p->l);
    const float g = p->ai * 1e-5f * (float)(1U << p->c5), w = 1.0f / (0.015f + 0.003f * (__builtin_fabsf(p->v.r) + __builtin_fabsf(p->v.i)));

    return (cf){ (p->v.r - h.r - g * x[PR]) * w, (p->v.i - h.i - p->khz * (g * x[PX] + 1e-4f * p->ai * x[PW])) * w };
}

static float np_cost(const float *x, const struct ne_pathpt *p, uint32_t n)
{
    float s = 0.0f;

    while (n--) {
        const cf e = np_off(x, p++);

        s += e.r * e.r + e.i * e.i;
    }
    return s;
}

/* np_turn - one step of the fit from x (cost c), damped by m; m follows. Returns the new cost. */
static float np_turn(float *x, float c, float *m, const struct ne_pathpt *p, uint32_t n)
{
    float (*a)[PN + 1U] = (void *)np_room;
    cf d[PN + 1U];
    float y[PN], t;

    for (uint32_t i = 0; i < PN * (PN + 1U); i++)
        a[0][i] = 0.0f;
    for (uint32_t j = 0; j < n; j++) {
        const cf e = np_off(x, p + j);

        for (uint32_t i = 0; i < PN; i++) {
            const float was = x[i];

            x[i] = was + np_lim[i][1];
            d[i] = np_off(x, p + j);
            d[i] = (cf){ d[i].r - e.r, d[i].i - e.i };
            x[i] = was;
        }
        d[PN] = (cf){ -e.r, -e.i };
        for (uint32_t i = 0; i < PN; i++)
            for (uint32_t k = i; k <= PN; k++)
                a[i][k] += d[i].r * d[k].r + d[i].i * d[k].i;
    }
    for (uint32_t i = 0; i < PN; i++) {                  /* (a number nothing tells stays as it is) */
        a[i][i] += *m * a[i][i] + 1e-3f;
        for (uint32_t r = i + 1U; r < PN; r++) {
            const float q = a[i][r] / a[i][i];

            for (uint32_t k = r; k <= PN; k++)
                a[r][k] -= q * a[i][k];
        }
    }
    for (uint32_t i = PN; i-- > 0U; ) {
        t = a[i][PN];
        for (uint32_t k = i + 1U; k < PN; k++)
            t -= a[i][k] * d[k].r;
        d[i].r = t / a[i][i];
    }
    for (uint32_t i = 0; i < PN; i++) {
        t = x[i] + d[i].r * np_lim[i][1];
        y[i] = t < np_lim[i][2] ? np_lim[i][2] : t > np_lim[i][3] ? np_lim[i][3] : t;
    }
    t = np_cost(y, p, n);
    if (!(t < c)) {
        *m *= 8.0f;
        return c;
    }
    *m *= 0.2f;
    for (uint32_t i = 0; i < PN; i++)
        x[i] = y[i];
    return t;
}

/* ne_path_fit - the numbers from n points of a Short, the best of three starts. o->left = what is left against the error: near 1. */
void ne_path_fit(struct ne_path *o, const struct ne_pathpt *p, uint32_t n)
{
    float best = 1e30f, x[PN];

    for (uint32_t s = 0; s < 3U; s++) {
        float c, m = 1e-2f;

        for (uint32_t i = 0; i < PN; i++)
            x[i] = np_lim[i][0];
        x[PF0] += 1.5f * ((float)s - 1.0f);
        c = np_cost(x, p, n);
        for (uint32_t j = 0; j < 40U && m < 1e8f; j++)
            c = np_turn(x, c, &m, p, n);
        if (c < best) {
            best = c;
            for (uint32_t i = 0; i < NE_PATH_N; i++)
                o->x[i] = x[i];
        }
    }
    o->left = __builtin_sqrtf(best / (float)(2U * n - PN));
}

/* ---- what goes with the gains ---- */

/* ne_side_leak - from X at n frequencies, each as good as the other. */
void ne_side_leak(struct ne_side *s, const cf *x, const float *khz, uint32_t n)
{
    float a = 0.0f, b = 0.0f, aa = 0.0f, bb = 0.0f;

    while (n--) {
        const float u = 0.01f * khz[n], v = u * u;

        a += u * x[n].i;
        aa += v;
        b += v * x[n].r;
        bb += v * v;
    }
    s->leak[0] = a / aa;
    s->leak[1] = b / bb;
}

/* np_ring - x / (1 - x^2 + j x / Q). */
static cf np_ring(float x, float q)
{
    return ne_div((cf){ x, 0.0f }, (cf){ 1.0f - x * x, x / q });
}

/* np_side - f0 and Q as they stand: A and B of every V gain by least squares. Returns what is left (over the error, squared). */
static float np_side(struct ne_side *s, cf (*y)[NE_SIDE_NF], const float *khz)
{
    float sum = 0.0f;

    for (uint32_t k = 0; k < 4U; k++) {
        cf t[NE_SIDE_NF], m = { 0.0f, 0.0f }, g = { 0.0f, 0.0f }, h = { 0.0f, 0.0f };
        float w[NE_SIDE_NF], x[NE_SIDE_NF], aa = 0.0f, bb = 0.0f, d;

        for (uint32_t j = 0; j < NE_SIDE_NF; j++) {     /* B's column is t, A's x t */
            const float e = 0.1f + 2.5e-3f * khz[j];
            const cf c = { y[k][j].r, y[k][j].i };
            float p;

            x[j] = khz[j] / s->f0;
            t[j] = np_ring(x[j], s->q);
            w[j] = 1.0f / (e * e);
            p = w[j] * (t[j].r * t[j].r + t[j].i * t[j].i);
            aa += p * x[j] * x[j];
            m.r += p * x[j];
            bb += p;
            h.r += w[j] * (t[j].r * c.r + t[j].i * c.i);
            h.i += w[j] * (t[j].r * c.i - t[j].i * c.r);
            g.r += w[j] * x[j] * (t[j].r * c.r + t[j].i * c.i);
            g.i += w[j] * x[j] * (t[j].r * c.i - t[j].i * c.r);
        }
        d = 1.0f / (aa * bb - m.r * m.r);
        s->ab[k][0] = (cf){ (g.r * bb - h.r * m.r) * d, (g.i * bb - h.i * m.r) * d };
        s->ab[k][1] = (cf){ (h.r * aa - g.r * m.r) * d, (h.i * aa - g.i * m.r) * d };
        for (uint32_t j = 0; j < NE_SIDE_NF; j++) {
            const cf e = ne_mul(t[j], (cf){ s->ab[k][0].r * x[j] + s->ab[k][1].r, s->ab[k][0].i * x[j] + s->ab[k][1].i });
            const float er = y[k][j].r - e.r, ei = y[k][j].i - e.i;

            sum += w[j] * (er * er + ei * ei);
        }
    }
    return sum;
}

/* ne_side_fit - f0 (40 .. 150 kHz) and Q (0.6 .. 8): every pair of a coarse net, then around the best in halved steps. */
void ne_side_fit(struct ne_side *s, cf (*y)[NE_SIDE_NF], const float *khz)
{
    float best = 1e30f, f0 = 75.0f, q = 2.0f, step = 1.03f;

    for (float a = 40.0f; a < 150.0f; a *= 1.06f)
        for (float b = 0.6f; b < 8.0f; b *= 1.35f) {
            float e;

            s->f0 = a;
            s->q = b;
            e = np_side(s, y, khz);
            if (e < best) {
                best = e;
                f0 = a;
                q = b;
            }
        }
    while (step > 1.0001f) {
        int hit = 0;

        for (uint32_t j = 0; j < 4U; j++) {
            const float m = j & 1U ? step : 1.0f / step, m4 = m * m * m * m;
            float e;

            s->f0 = j < 2U ? f0 * m : f0;
            s->q = j < 2U ? q : q * m4;
            if (!(s->f0 > 35.0f && s->f0 < 170.0f && s->q > 0.4f && s->q < 12.0f))
                continue;
            e = np_side(s, y, khz);
            if (e < best) {
                best = e;
                f0 = s->f0;
                q = s->q;
                hit = 1;
            }
        }
        if (!hit)
            step = 0.5f * (1.0f + step);
    }
    s->f0 = f0;
    s->q = q;
    s->left = __builtin_sqrtf(np_side(s, y, khz) / (float)(8U * NE_SIDE_NF - 18U));
}

/* ne_side_y - what V gain c5 adds beside the part at f Hz, 1 / ohm. */
cf ne_side_y(const struct ne_side *s, float f, uint32_t c5)
{
    const float x = 1e-3f * f / s->f0;
    const cf *a;
    cf t;

    if (!(s->on & NE_SIDE_PATH) || c5 - 1U > 3U)
        return (cf){ 0.0f, 0.0f };
    a = s->ab[c5 - 1U];
    t = np_ring(x, s->q);
    return ne_mul((cf){ 1e-9f * t.r, 1e-9f * t.i }, (cf){ a[0].r * x + a[1].r, a[0].i * x + a[1].i });
}

/* ne_path_z - z = K V / I as measured at f Hz with V gain c5, l = ln(level / 0.35 V), V and I of av and ai counts: without what the
 * meter added to V, and without the leak: V = V' + X I', I = I' + X V'. */
cf ne_path_z(const struct ne_path *p, cf z, float f, uint32_t c5, float l, float av, float ai)
{
    const float a = __builtin_sqrtf(z.r * z.r + z.i * z.i);

    if (!(a > 0.0f && av > 0.0f && ai > 0.0f))
        return z;
#ifdef NE_HOST
    if (p && c5 >= 4U) {
#else
    if (p && (c5 >= 4U || ne_self_on())) {              /* the older calibrations were made without it at the low gains */
#endif
        const float q = a / av;                         /* ohm a count */
        const cf h = np_hum(p->x, f * 1e-3f, c5, l);

        z = (cf){ z.r - q * h.r, z.i - q * h.i };
    }
#ifndef NE_HOST
    if (NE_SIDE->on & NE_SIDE_LEAK) {
        const float u = f * 1e-5f, s = a * ai / av, q = 1.0f / s;       /* ohm for as many counts of V as of I */
        const cf x = { NE_SIDE->leak[1] * u * u, NE_SIDE->leak[0] * u }, y = ne_mul(x, z);

        z = ne_div((cf){ z.r - s * x.r, z.i - s * x.i }, (cf){ 1.0f - q * y.r, -q * y.i });
    }
#endif
    return z;
}

#ifndef NE_HOST
extern const uint32_t clip_fihz[];      /* clips.s: Hz of a point's frequency number */

/* ne_path_pt - the same of a stored point of the resistors (amp.s), for the fit (fit.s fit_z): its level is 0.05 V x 2^(step / 3). */
cf ne_path_pt(const uint32_t *p)
{
    const uint32_t w = p[0];
    const float *z = (const float *)(p + 2);

    return ne_path_z(ne_clip_path(), (cf){ z[0], z[1] }, ne_node(clip_fihz[w >> 16 & 0xFU]), w & 7U,
                     (float)(w >> 24 & 0xFU) * 0.2310491f - 1.9459101f, (float)(p[1] & 0xFFFFU) * 0.0625f, (float)(p[1] >> 16) * 0.0625f);
}

/* ---- the parts' own C, for the frequency fit (fq.s) ----
 * From 3 to 200 kohm a part keeps its ohms of 1 kHz at every frequency and turns by its own C (measuring/12d). The second
 * round of the fit, with the leak and the path out, finds its angle at each frequency alone, their slope is C; the third holds it. */

void ne_own_new(void)
{
    for (uint32_t p = 0; p < 16U; p++)
        NE_SIDE->n[p][0] = NE_SIDE->n[p][1] = 0.0f;
}

/* ne_own_c - a frequency is done: the angles k found for the parts `has`. */
void ne_own_c(const float *k, uint32_t has, uint32_t hz)
{
    struct ne_side *s = NE_SIDE;
    const float u = 1e-5f * (ne_node(hz) - 1e3f);

    if (s->hold || !(u > 0.0f))
        return;
    for (uint32_t p = 0; p < 16U; p++)
        if (has >> p & 1U) {
            s->n[p][0] += u * k[p];
            s->n[p][1] += u * u;
        }
}

/* ne_own_turn - by how much part p turns against 1 kHz; 0 = not in the last round. */
float ne_own_turn(uint32_t p, uint32_t hz)
{
    return NE_SIDE->hold ? 1e-5f * (ne_node(hz) - 1e3f) * NE_SIDE->c[p] : 0.0f;
}
#endif
