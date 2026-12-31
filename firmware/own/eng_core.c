/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_core.c - the measurement engine, the estimate (engine-plan.md C to F; tried first in Python on
 * recordings of nine parts, tools/ppm/e4/e4_core.py: this is the same, step by step, in single precision).
 *
 * Slices in, readings out, one frame (0.1 s of slices with EQUAL weights, so mains hum cancels) at a time:
 *   fast   the last 3 frames
 *   est    the mean of all frames since the start of the window (at most 60 s), with its standard error
 *   ready  the DC still to come moves the reading by less than its own noise
 * Same part or not, in units of the noise of the frames themselves: one frame off = left out; two off that
 * agree = a new start; the last frames off from the ones before = the older ones are dropped (drift).
 *
 * The window keeps, for each frame, e = Z of the frame / z0 - 1 (complex, 8 bytes); e is made with the mean
 * current of the last frames, not with that of the frame itself: noise in a small current would otherwise
 * make every reading low by its square.
 */
#include "eng.h"

#define NC_T            6.0f            /* so many standard errors apart = not the same */
#define NC_FLOOR        50e-6f          /* and at least this far */
#define NC_READY        50.0f           /* counts of DC still to come: about 1 ppm a count */
#define NC_REST         0.28402542f     /* exp(0.3 s / 1.2 s) - 1: the slowest DC coupling seen */
#define NC_WAIT         300U            /* frames after which it is ready in any case */
#define NC_WILD         0.3f            /* a slice this far from the mean of its frame: the part is being touched */
#define NC_WILD_MIN     30.0f           /* and at least so many counts (open or closed clips: V or I is only noise) */
#define NC_SLIP_HZ      50e3f           /* above, USB makes the generator slip, V and I together: only the angle between them counts */
#define NC_JUMP         300e-6f         /* there every slip also moves the reading (1 k: 30 ppm, at most 170): the floor for 2 s, */
#define NC_JUMP_N       20.0f           /* in frames; over a longer time many slips average out */
#define NC_VALUE        0.01f           /* another value without an open: so far off, */
#define NC_VALUE_N      3U              /* so many frames in a row that agree; not another part */
#define NC_CLIP_MS      250U            /* after a part is clipped in: the probes still wobble (meas.s meas_avghold) */
#define NC_SET_MS       100U            /* after a setting or a range has settled (meas.s meas_change) */
#define NC_CALM_MS      10000U          /* so long after a change what still settles is dropped again (nc_drift) */
#define NC_OPEN         11e6f           /* ohm up to 1 kHz, above that by 1 / f (meas.s own_open_lim / 10) */
#define NC_OPEN_OUT     1.36f           /* once a part is in, open only from so many times that on (15 Mohm): a part near the one limit would cross it all the time and never be read */
#define NC_GONE         0.05f           /* less than this of the current the part drew, and within the noise: it is gone */
#define NC_SURE         3U              /* slices in a row: an open flickers below that for one */
#define NC_OUT_MS       300U            /* and out only after so long without a break: nobody takes a part out and puts it back faster */
#define NC_ROUND_FM     40U             /* from so many batches a frame the moments of sampling even out in it (nc_round) */
#define NC_FRAME_MS     100U            /* ms in a frame */
#define NC_MIN_S        5e-6f           /* the least scatter of a frame ever believed */

typedef struct ne_cf cf;

static inline float nc_abs(float x) { return __builtin_fabsf(x); }
static inline float nc_max(float a, float b) { return a > b ? a : b; }
static inline cf nc_add(cf a, cf b) { return (cf){ a.r + b.r, a.i + b.i }; }
static inline cf nc_sub(cf a, cf b) { return (cf){ a.r - b.r, a.i - b.i }; }
static inline cf nc_x(cf a, float k) { return (cf){ a.r * k, a.i * k }; }
static inline cf nc_mul(cf a, cf b) { return (cf){ a.r * b.r - a.i * b.i, a.r * b.i + a.i * b.r }; }
static inline float nc_p(cf a) { return a.r * a.r + a.i * a.i; }
static inline cf nc_div(cf a, cf b) { return nc_x(nc_mul(a, (cf){ b.r, -b.i }), 1.0f / nc_p(b)); }

/* ne_amps - v and i = |V| and |I| of the last frames, counts; the smaller one worked out again from z, the mean of the whole window, and
 * the larger one: of a Short V is a tenth of a count and swings by its own size from one 0.3 s to the next, and what is taken off z in
 * counts (eng_path.c) would swing with it (the display 8 times more than the measurement; owner, 29 Dec 2026). */
void ne_amps(struct ne_cf z, float k, float *v, float *i)
{
    const float a = __builtin_sqrtf(z.r * z.r + z.i * z.i);

    if (!(a > 0.0f && a < 1e30f && k > 0.0f))
        return;
    if (*v < *i)
        *v = a * *i / k;
    else
        *i = k * *v / a;
}

/* ne_factor - K of the codes c5 | c6 << 3 | c8 << 6: Z = K V / I. */
float ne_factor(uint32_t codes)
{
    static const float r[4] = { 100.0f, 1e3f, 1e4f, 1e5f };

    return r[codes >> 6 & 3U] * (float)(1U << (codes >> 3 & 7U)) / (float)(1U << (codes & 7U));
}

static void nc_empty(struct ne_core *c)
{
    c->n = c->ns = 0;
}

/* nc_reset - nothing of before counts any more. */
static void nc_reset(struct ne_core *c)
{
    nc_empty(c);
    c->nl = c->ready = c->has_odd = 0;
    c->wn = c->w0 = c->hn = c->h0 = c->wait = 0;
    c->since = 0;
    c->resets++;
}

/* nc_change - a reset at tick t; the window may begin ms later. */
static void nc_change(struct ne_core *c, uint32_t t, uint32_t ms)
{
    if ((int32_t)(t + ms - c->gate) > 0 || c->gate - t > NC_CLIP_MS)
        c->gate = t + ms;
    c->begun = t;
    nc_reset(c);
}

/* nc_contact - is a part clipped in? A part is only ever swapped through an open: no current, a huge resistance. */
static void nc_contact(struct ne_core *c, const struct ne_slice *s, float av, float ai)
{
    const float err = 0.05f + 3.0f * __builtin_sqrtf(s->in / (NE_HALF_N() * (float)s->n));
    const float lim = (c->open ? 1.0f : NC_OPEN_OUT) * (s->hz > 1000.0f ? NC_OPEN * 1000.0f / s->hz : NC_OPEN);
    /* the second for a range too low to tell so many ohms (by hand) */
    const int none = av * c->k > lim * ai || (ai < err && ai < NC_GONE * c->ion);

    if (none == c->open) {
        c->none = 0;
        return;
    }
    if (!none && ai <= 5.0f * err)
        return;
    if (!c->none++)
        c->tnone = s->tick;
    if (c->none < NC_SURE || (none && s->tick - c->tnone < NC_OUT_MS))
        return;
    c->none = 0;
    c->open = (uint8_t)none;
    c->dc = 0;
    if (!none)
        c->parts++;
    nc_change(c, s->tick, none ? NC_SET_MS : NC_CLIP_MS);
}

static cf *nc_w(struct ne_core *c, uint32_t j)
{
    j += c->w0;
    return &c->w[j >= NE_KEEP ? j - NE_KEEP : j];
}

/* sum of e over the frames a .. b - 1 of the window */
static cf nc_sum(struct ne_core *c, uint32_t a, uint32_t b)
{
    cf s = { 0.0f, 0.0f };

    for (; a < b; a++)
        s = nc_add(s, *nc_w(c, a));
    return s;
}

/* median of n values, n <= 60; v is sorted */
float ne_median(float *v, uint32_t n)
{
    for (uint32_t i = 1; i < n; i++) {
        float x = v[i];
        uint32_t j = i;

        for (; j && v[j - 1] > x; j--)
            v[j] = v[j - 1];
        v[j] = x;
    }
    return v[n / 2];
}

/* nc_sigma - the scatter of one frame (size, angle), from neighbors among ALL frames since the start (stray ones too,
 * or it could only shrink): robust from 20 on, before that mixed with what the noise outside the bin says. */
static cf nc_sigma(struct ne_core *c)
{
    float q[NE_HIST], s[2];

    for (uint32_t g = 0; g < 2; g++) {
        float sum = 0.0f, x;

        for (uint32_t j = 0; j < c->hn; j++) {
            x = g ? c->h[j].i : c->h[j].r;
            q[j] = x * x * 0.5f;
            sum += q[j];
        }
        x = c->hn >= 20 ? ne_median(q, c->hn) / 0.455f : (6.0f * c->s0 * c->s0 + sum) / (6.0f + (float)c->hn);
        s[g] = nc_max(NC_MIN_S, __builtin_sqrtf(x));
    }
    return (cf){ s[0], s[1] };
}

/* nc_floor - so far apart the mean of n frames may be from the others whatever their scatter says. */
static float nc_floor(const struct ne_core *c, float n)
{
    return c->hz > NC_SLIP_HZ ? nc_max(NC_FLOOR, NC_JUMP * __builtin_sqrtf(NC_JUMP_N / nc_max(n, NC_JUMP_N))) : NC_FLOOR;
}

/* nc_far - how far the means a of na and b of nb frames are apart (as e); more than 1 = not the same reading; o = so far
 * apart they may always be. */
static float nc_far(cf a, cf b, float na, float nb, cf s, float o)
{
    cf d = nc_div(nc_sub(a, b), (cf){ 1.0f + b.r, b.i });
    const float r = NC_T * __builtin_sqrtf(1.0f / na + 1.0f / nb);

    return nc_max(nc_abs(d.r) / nc_max(o, s.r * r), nc_abs(d.i) / nc_max(o, s.i * r));
}

/* nc_rest - what an exponential has still to go after its values a, b, c, 0.3 s apart. */
static float nc_rest(float a, float b, float c)
{
    float p = b - a, q = c - b, r = nc_abs(q) / NC_REST;

    if (p * q > 0.0f && nc_abs(p) > nc_abs(q))
        r = nc_max(r, q * q / nc_abs(p - q));
    return r;
}

/* nc_e - e of a frame; the current is the mean over the frames since the start of this part, at most the last 9. */
static cf nc_e(struct ne_core *c, const struct ne_frame *f)
{
    cf i = { 0.0f, 0.0f }, u = nc_div(nc_x(f->v, c->k), c->z0);
    uint32_t n = c->since < c->nl ? c->since : c->nl;

    for (uint32_t j = c->nl - n; j < c->nl; j++)
        i = nc_add(i, c->last[j].i);
    return nc_div(nc_sub(u, f->i), nc_x(i, 1.0f / (float)n));
}

/* nc_hist - the step from the frame before to e. */
static void nc_hist(struct ne_core *c, cf e, float noise)
{
    if (c->hs) {
        c->h[c->h0] = nc_sub(e, c->he);
        c->h0 = (uint16_t)(c->h0 + 1U == NE_HIST ? 0U : c->h0 + 1U);
        if (c->hn < NE_HIST)
            c->hn++;
    }
    c->he = e;
    if (c->hs < 6) {
        c->s0 = c->hs ? nc_max(c->s0, noise) : noise;
        c->hs++;
    }
}

static void nc_push(struct ne_core *c, cf e)
{
    if (c->wn == NE_KEEP) {
        c->w0 = (uint16_t)(c->w0 + 1U == NE_KEEP ? 0U : c->w0 + 1U);
        c->wn--;
        c->t0 += NC_FRAME_MS;
    }
    *nc_w(c, c->wn++) = e;
}

/* nc_start - the window begins with the last n frames. */
static void nc_start(struct ne_core *c, uint32_t n)
{
    cf v = { 0.0f, 0.0f }, i = v;

    for (uint32_t j = c->nl - n; j < c->nl; j++) {
        v = nc_add(v, c->last[j].v);
        i = nc_add(i, c->last[j].i);
    }
    c->z0 = nc_div(nc_x(v, c->k), i);
    c->ion = __builtin_sqrtf(nc_p(i)) / (float)n;
    c->wn = c->w0 = c->hn = c->h0 = c->hs = c->has_odd = 0;
    c->since = (uint16_t)n;
    c->t0 = c->last[c->nl - n].tick - NC_FRAME_MS;
    for (uint32_t j = c->nl - n; j < c->nl; j++) {
        cf e = nc_e(c, &c->last[j]);

        nc_hist(c, e, c->last[j].noise);
        nc_push(c, e);
    }
    c->starts++;
}

/* nc_settled - has the DC of V and I arrived? From the means of 3 x 3 frames. */
static int nc_settled(struct ne_core *c)
{
    const struct ne_frame *l = c->last;
    float d[2][3], lim = nc_max(NC_READY, 1e6f * l[8].noise);

    for (uint32_t j = 0; j < 3; j++) {
        const struct ne_frame *f = &l[3U * j];

        d[0][j] = (f[0].vdc + f[1].vdc + f[2].vdc) / 3.0f;
        d[1][j] = (f[0].idc + f[1].idc + f[2].idc) / 3.0f;
    }
    return nc_rest(d[0][0], d[0][1], d[0][2]) <= lim && nc_rest(d[1][0], d[1][1], d[1][2]) <= lim;
}

/* nc_drift - the last m frames against all before them: the worst m decides, the older frames go. */
static void nc_drift(struct ne_core *c, cf s)
{
    static const uint16_t ms[8] = { 3, 5, 10, 20, 40, 80, 160, 320 };
    cf all = nc_sum(c, 0, c->wn), part = { 0.0f, 0.0f };
    float best = 1.0f;
    uint32_t m = 0, at = 0;

    for (uint32_t j = 0; j < 8U && c->wn >= ms[j] + 3U; j++) {
        float a = (float)ms[j], b = (float)(c->wn - ms[j]), x;

        part = nc_add(part, nc_sum(c, c->wn - ms[j], c->wn - at));
        at = ms[j];
        x = nc_far(nc_x(part, 1.0f / a), nc_x(nc_sub(all, part), 1.0f / b), a, b, s, nc_floor(c, a < b ? a : b));
        if (x > best) {
            best = x;
            m = at;
        }
    }
    if (m) {
        uint32_t w0 = c->w0 + c->wn - m;

        c->w0 = (uint16_t)(w0 >= NE_KEEP ? w0 - NE_KEEP : w0);
        c->wn = (uint16_t)m;
        c->t0 = c->last[c->nl - 1U].tick - m * NC_FRAME_MS;
        c->drifts++;
    }
}

static void nc_frame(struct ne_core *c, const struct ne_frame *f)
{
    cf e, s;
    float d;

    if (c->nl == NE_LAST) {
        for (uint32_t j = 1; j < NE_LAST; j++)
            c->last[j - 1] = c->last[j];
        c->nl--;
    }
    c->last[c->nl++] = *f;
    c->frames++;
    if (!c->ready) {
        c->wait++;
        if (c->nl < 3U || (int32_t)(c->last[c->nl - 3U].tick - NC_FRAME_MS - c->gate) < 0)
            return;
        if (c->dc && (c->nl < NE_LAST || (c->wait < NC_WAIT && !nc_settled(c))))
            return;
        c->ready = 1;
        c->dc = 0;
        nc_start(c, 3);
        return;
    }
    if (c->since < NE_LAST)
        c->since++;
    e = nc_e(c, f);
    nc_hist(c, e, f->noise);
    s = nc_sigma(c);
    d = nc_far(e, nc_x(nc_sum(c, 0, c->wn), 1.0f / (float)c->wn), 1.0f, (float)c->wn, s, NC_VALUE);
    if (d > 1.0f) {
        if (c->has_odd && nc_far(e, c->odd, 1.0f, 1.0f, s, NC_VALUE) <= 1.0f)
            c->has_odd++;
        else {
            c->has_odd = 1;
            c->odd = e;
        }
        if (c->has_odd >= NC_VALUE_N) {
            nc_start(c, NC_VALUE_N);                    /* the value has changed, by hand or by heat */
            c->begun = f->tick;
        } else
            c->strays++;
        return;
    }
    c->has_odd = 0;
    nc_push(c, e);
    if (f->tick - c->begun < NC_CALM_MS)
        nc_drift(c, s);
}

/* ne_core_add - one slice; per = slices in a frame. */
void ne_core_add(struct ne_core *c, const struct ne_slice *s, uint32_t per)
{
    cf v = { s->vr, s->vi }, i = { s->ir, s->ii };
    const float av = __builtin_sqrtf(nc_p(v)), ai = __builtin_sqrtf(nc_p(i)), n = (float)s->n;
    struct ne_frame f;
    float k;

    if (s->state != c->state || s->codes != c->codes || !c->k) {
        nc_change(c, s->tick, NC_SET_MS);
        c->state = s->state;
        c->codes = s->codes;
        c->k = ne_factor(s->codes);
        c->hz = s->hz;
        c->ion = 0.0f;
    }
    if (((s->flags & NE_F_BIAS) != 0) != c->bias) {
        c->bias ^= 1U;
        c->dc = 1;
    }
    if (s->flags & (NE_F_CLIP | NE_F_LOST) || !s->n) {  /* (says nothing about a part either) */
        nc_empty(c);
        return;
    }
    if (!c->still)
        nc_contact(c, s, av, ai);
    if (s->hz > NC_SLIP_HZ && ai > 0.0f) {              /* turned until I points along the real axis */
        v = nc_x(nc_mul(v, (cf){ i.r, -i.i }), 1.0f / ai);
        i = (cf){ ai, 0.0f };
    }
    if (!c->ns) {
        c->sv = c->si = (cf){ 0.0f, 0.0f };
        c->sdv = c->sdi = c->svn = c->sin = c->sw = 0.0f;
        c->vlo = c->vhi = av;
        c->ilo = c->ihi = ai;
    }
    k = n * (float)s->level;
    c->sv = nc_add(c->sv, nc_x(v, k));
    c->si = nc_add(c->si, nc_x(i, k));
    c->sw += k;
    c->sdv += s->vdc;
    c->sdi += s->idc;
    c->svn += s->vn;
    c->sin += s->in;
    c->vlo = av < c->vlo ? av : c->vlo;
    c->vhi = nc_max(c->vhi, av);
    c->ilo = ai < c->ilo ? ai : c->ilo;
    c->ihi = nc_max(c->ihi, ai);
    c->n += s->n;
    if (++c->ns < per)
        return;
    k = 1.0f / (float)c->ns;
    f.v = nc_x(c->sv, 1.0f / c->sw);
    f.i = nc_x(c->si, 1.0f / c->sw);
    f.vdc = c->sdv * k;
    f.idc = c->sdi * k;
    f.tick = s->tick;
    f.noise = __builtin_sqrtf((c->svn * k / nc_p(f.v) + c->sin * k / nc_p(f.i)) / (NE_HALF_N() * (float)c->n));
    nc_empty(c);
    {
        const float mv = __builtin_sqrtf(nc_p(f.v)), mi = __builtin_sqrtf(nc_p(f.i));
        const float lv = nc_max(NC_WILD * mv, NC_WILD_MIN), li = nc_max(NC_WILD * mi, NC_WILD_MIN);

        /* (a calibration at low frequencies: mains hum swings the slices, whole frames are free of it, nc_frame looks at those) */
        if (!(c->still && s->hz < NE_TURN_HZ) && (c->vhi - mv > lv || mv - c->vlo > lv || c->ihi - mi > li || mi - c->ilo > li)) {
            c->nl = 0;                                  /* contact made or lost inside the frame */
            c->since = 0;
            c->wilds++;
            return;
        }
    }
    nc_frame(c, &f);
}

/* ne_core_fast - Z of the last n (<= NE_LAST) frames, ohm, nothing corrected; 0 = there are not so many yet. */
int ne_core_fast(const struct ne_core *c, uint32_t n, struct ne_cf *z)
{
    cf v = { 0.0f, 0.0f }, i = v;

    if (c->nl < n)
        return 0;
    for (uint32_t j = c->nl - n; j < c->nl; j++) {
        v = nc_add(v, c->last[j].v);
        i = nc_add(i, c->last[j].i);
    }
    *z = nc_div(nc_x(v, c->k), i);
    return 1;
}

/* ne_core_last - Z of the last n frames of the window; 0 = it does not hold so many yet. */
int ne_core_last(struct ne_core *c, uint32_t n, struct ne_cf *z)
{
    cf m;

    if (c->wn < n)
        return 0;
    m = nc_x(nc_sum(c, c->wn - n, c->wn), 1.0f / (float)n);
    *z = nc_mul(c->z0, (cf){ 1.0f + m.r, m.i });
    return 1;
}

/* nc_round - frames until the moment of sampling (NE_SHIFTS of them, one a batch) stands where it stood: at low frequencies the batches
 * differ by it, by some % with a small capacitor, and only whole rounds are free of that. 1 = a frame holds enough of them. */
static uint32_t nc_round(void)
{
    const struct ne_eng *e = NE;
    uint32_t p = 1;

    if (e->k != 1U || e->half || !e->fm || e->fm >= NC_ROUND_FM)
        return 1;
    while (p * e->fm % NE_SHIFTS)
        p++;
    return p;
}

/* ne_core_est - Z of the window and its relative standard error (size, angle): the largest that single frames, blocks of 5
 * and blocks of 10 give (a wander is not noise). Where a round of the moments of sampling takes several frames: Z of whole rounds,
 * the scatter between frames a round apart, blocks of whole rounds. Returns the frames in it, 0 = none yet (not ready). */
uint32_t ne_core_est(struct ne_core *c, struct ne_cf *z, struct ne_cf *se)
{
    const uint32_t n = c->wn;
    uint32_t p = nc_round(), from = 0, b0 = 5;
    cf m, s;

    if (!n)
        return 0;
    if (n < 3U * p)
        p = 1;
    if (p > 1U) {
        from = n % p;
        b0 = (4U + p) / p * p;
    }
    m = nc_x(nc_sum(c, from, n), 1.0f / (float)(n - from));
    *z = nc_mul(c->z0, (cf){ 1.0f + m.r, m.i });
    s = nc_sigma(c);
    if (p > 1U) {
        float r = 0.0f, i = 0.0f;

        for (uint32_t j = p; j < n; j++) {
            const cf x = nc_sub(*nc_w(c, j), *nc_w(c, j - p));

            r += x.r * x.r;
            i += x.i * x.i;
        }
        s.r = nc_max(NC_MIN_S, __builtin_sqrtf(r / (float)(2U * (n - p))));
        s.i = nc_max(NC_MIN_S, __builtin_sqrtf(i / (float)(2U * (n - p))));
    }
    s = nc_x(s, 1.0f / __builtin_sqrtf((float)(n - from)));
    for (uint32_t b = b0; b <= 2U * b0; b += b0) {
        const uint32_t nb = n / b, a = n - nb * b;
        const cf mb = nc_x(nc_sum(c, a, n), 1.0f / (float)(nb * b));
        float r = 0.0f, i = 0.0f, d = (float)nb * ((float)nb - 1.0f);

        if (nb < 4U)
            break;
        for (uint32_t j = 0; j < nb; j++) {
            cf x = nc_sub(nc_x(nc_sum(c, a + j * b, a + (j + 1U) * b), 1.0f / (float)b), mb);

            r += x.r * x.r;
            i += x.i * x.i;
        }
        s.r = nc_max(s.r, __builtin_sqrtf(r / d));
        s.i = nc_max(s.i, __builtin_sqrtf(i / d));
    }
    *se = s;
    return n;
}

/* nc_calm - the frame just made, if any, into the second being filled. Apart from the window, which drops what has drifted
 * away. Starts over with every change of the settings, the cell or the contact, and after a jump. */
static void nc_calm(struct ne_calm *q, const struct ne_core *c)
{
    const struct ne_frame *f = &c->last[c->nl - 1U];
    float z;

    if (q->mark != c->resets + c->wilds) {
        q->mark = c->resets + c->wilds;
        q->n = q->have = 0;
    }
    if (q->seen == c->frames)
        return;
    q->seen = c->frames;
    if (!c->ready || !c->nl)
        return;
    z = c->k * __builtin_sqrtf(nc_p(f->v) / nc_p(f->i));
    q->sum = q->n ? q->sum + z : z;
    if (++q->n < 1000U / NC_FRAME_MS)
        return;
    z = q->sum / (float)q->n;
    q->n = 0;
    if (q->have && !(nc_abs(z - q->z) <= NE_CALM_JUMP * q->z))
        q->have = 0;
    q->z = z;
    if (q->have < NE_CALM)
        q->have++;
}

/* ne_calm - the seconds in a row without a jump of 0.2 %, at most NE_CALM. */
uint32_t ne_calm(void)
{
    return NE->calm.have;
}

/* ne_core_run - every slice made since the last call (main loop). Returns the frames it completed. */
uint32_t ne_core_run(void)
{
    struct ne_eng *e = NE;
    struct ne_core *c = &e->core;
    const uint32_t f0 = c->frames;
    struct ne_slice s;
    int r;

    if (e->magic != NE_MAGIC)
        return 0;
    while ((r = ne_get(c->seq, &s)) != 0) {
        if (r < 0) {                                    /* too late for some: go on with what is there */
            c->seq = e->head - NE_SLICES + 8U;
            nc_empty(c);
            continue;
        }
        c->seq++;
        ne_core_add(c, &s, e->fs);
        nc_calm(&e->calm, c);
    }
    return c->frames - f0;
}
