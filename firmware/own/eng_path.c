/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_path.c - what the meter adds to the voltage by itself (notes: measuring/12s, 12v): a few tenths of a count, most at 9 kHz and
 * below 100 Hz, the same whatever is connected, so it counts only beside a tiny voltage: small resistances, V gains 4 .. 7.
 *   h(f, V) = [ a / (1 + j f / fa)  +  (b + c (f / 9 kHz)^2) / (1 - y^2 + j y / Q) / (1 + j f / 14.1 kHz) ] (1 + s ln(V / 0.35 V)),
 *   y = f / f0, times a factor for each V gain; V the generator's level. The form is general, all numbers but the 14.1 kHz are found by
 * each meter itself in the Short of its sockets (eng_clips.c): the short's own R and L grow with the drive, h hardly does. */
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

/* np_hum - counts at k kHz, V gain c5 (4 .. 7), l = ln(V / 0.35 V). */
static cf np_hum(const float *x, float k, uint32_t c5, float l)
{
    const float y = k / x[PF0], u = k / 9.0f, d = 1.0f + x[PS] * l;
    cf h = ne_div((cf){ x[PA], 0.0f }, (cf){ 1.0f, k / x[PFA] });
    const cf p = ne_div((cf){ x[PB] + x[PC] * u * u, 0.0f }, ne_mul((cf){ 1.0f - y * y, y / x[PQ] }, (cf){ 1.0f, k / 14.1f }));

    h = (cf){ h.r + p.r, h.i + p.i };
    if (c5 != 5U)
        h = ne_mul(h, *(const cf *)(x + PG + (c5 == 4U ? 0U : 2U * c5 - 10U)));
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

/* ne_path_z - z = K V / I as measured at f Hz with V gain c5, l = ln(level / 0.35 V), V of av counts: without what the meter added. */
cf ne_path_z(const struct ne_path *p, cf z, float f, uint32_t c5, float l, float av)
{
    const float a = z.r * z.r + z.i * z.i;
    float q;
    cf h;

    if (!p || c5 < 4U || !(a > 0.0f && av > 0.0f))
        return z;
    q = __builtin_sqrtf(a) / av;                        /* ohm a count */
    h = np_hum(p->x, f * 1e-3f, c5, l);
    return (cf){ z.r - q * h.r, z.i - q * h.i };
}

#ifndef NE_HOST
extern const uint32_t clip_fihz[];      /* clips.s: Hz of a point's frequency number */

/* ne_path_pt - the same of a stored point of the resistors (amp.s), for the fit (fit.s fit_z): its level is 0.05 V x 2^(step / 3). */
cf ne_path_pt(const uint32_t *p)
{
    const uint32_t w = p[0];
    const float *z = (const float *)(p + 2);

    return ne_path_z(ne_clip_path(), (cf){ z[0], z[1] }, ne_node(clip_fihz[w >> 16 & 0xFU]), w & 7U,
                     (float)(w >> 24 & 0xFU) * 0.2310491f - 1.9459101f, (float)(p[1] & 0xFFFFU) * 0.0625f);
}
#endif
