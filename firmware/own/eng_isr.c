/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_isr.c - the measurement engine, capture side (engine-plan.md A and B).
 *
 * The DMA fills 2 nb samples of V, I and ADC3 in a circle; at every half (nb samples = one batch = k
 * whole periods; nb 64 .. 128, eng_freq.c) DMA2 channel 5 interrupts and ne_irq works that half off, whatever the main loop is
 * doing. Batches of one state add up to a slice of about 10 ms; ne_get hands the slices out.
 * Signs: bin = 2 / N sum x (cos - j sin), so a voltage ahead of the current has the larger angle.
 */
#define NH                              /* eng_host.h: its variables live here */
#include "eng.h"

#ifndef NE_HOST
#include <arm_acle.h>
#define NE_STS          REG(0x40020400U)                /* DMA2 INTSTS */
#define NE_CLEAR(f)     (REG(0x40020404U) = (f))        /* DMA2 INTCLR */
#define NE_CH           REG(DMA2_CH5)
#define NE_IRQ_OFF(b)   do { REG(NVIC_ICER1) = (b); __asm__ volatile ("dsb\n\tisb" : : : "memory"); } while (0)
#define NE_IRQ_ON(b)    do { REG(NVIC_ICPR1) = (b); REG(NVIC_ISER1) = (b); } while (0)
#define NE_RAISE()      (REG(NVIC_ISER1 + 0x100U) = 1U << (NE_IRQ2 - 32U))      /* ISPR1 */
#define NE_TXNUM        REG(DMA2_CH5 + 4U)
#define NE_DACNUM       REG(DMA2_CH3 + 4U)              /* entries of the generator's table still to come */
#define NE_AR           REG(TIM1_BASE + TIM_AR)         /* one sample every AR + 1 ticks of 144 MHz */
#define NE_CC3          REG(TIM1_BASE + 0x3CU)          /* the tick of them at which it is taken (TIM1 has it from its next update on) */
#define NE_TAKEN        REG(TIM1_BASE + 0x10U)          /* bit 0: an update since it was cleared */
#define NE_HALF(b, o)   ((const ne_word *)((b) + 2U * (o)))
#endif

#define NE_TXC          0x00020000U     /* INTSTS: channel 5 complete */
#define NE_HTX          0x00040000U     /* channel 5 half */
#define NE_CH_IE        0x00000006U     /* CHCFG: TXCIE, HTXIE */
#define NE_IRQ          60U             /* DMA2 channel 5 */
#define NE_PRIO         0x40U           /* above USB (0x80) */
#define NE_FRAME_S      10U             /* slices in a frame of 0.1 s, at most */
#define NE_IRQ2         52U             /* a spare interrupt (UART4), raised by ne_irq: ne_irq2 */
#define NE_PRIO2        0x80U           /* that of USB. Not 0x60: only the top bits decide who may interrupt whom, so it held up ne_irq */
#define NE_CUT          64U             /* counts: so near a rail a spike is cut off (seen: 4070 .. 4090, 3 .. 40) */

#ifdef NE_HOST
#define NE_LOOP
#else
#define NE_LOOP         __attribute__((noipa))          /* compiled on its own: inlined, gcc runs out of registers */
#endif

typedef uint32_t ne_word __attribute__((may_alias));    /* two samples */

/* the sums of one channel over one batch */
struct ne_sum {
    int64_t  c, s;
    uint32_t sum, sq;                   /* sq at most 128 x 4095^2 < 2^31 */
    uint32_t min, max;
};

static inline uint32_t ne_lo(uint32_t w)
{
    uint32_t a = w & 0xFFFFU, b = w >> 16;
    return a < b ? a : b;
}

static inline uint32_t ne_hi(uint32_t w)
{
    uint32_t a = w & 0xFFFFU, b = w >> 16;
    return a > b ? a : b;
}

/* ne_bin - the bin sums of the samples x .. end with the sine and cosine tables. Two short loops (this and
 * ne_stat) instead of one: one would need more registers than there are. Two words a turn (four samples), by offset. */
static NE_LOOP void ne_bin(const ne_word *x, const ne_word *end, const ne_word *sn, const ne_word *cs, struct ne_sum *r)
{
    int64_t c = 0, s = 0;

    do {
#pragma GCC unroll 2
        for (uint32_t j = 0; j < 2U; j++) {
            int32_t w = (int32_t)x[j];

            c = __smlald(w, (int32_t)cs[j], c);
            s = __smlald(w, (int32_t)sn[j], s);
        }
        x += 2;
        sn += 2;
        cs += 2;
    } while (x != end);
    r->c = c;
    r->s = s;
}

/* ne_stat - sum, sum of squares and extremes of the samples x .. end. */
static NE_LOOP void ne_stat(const ne_word *x, const ne_word *end, struct ne_sum *r)
{
    int32_t sum = 0, sq = 0;
    uint32_t min = 0xFFFFFFFFU, max = 0;

    do {
#pragma GCC unroll 2
        for (uint32_t j = 0; j < 2U; j++) {
            uint32_t w = x[j];

            sum = __smlad((int32_t)w, 0x00010001, sum);
            sq = __smlad((int32_t)w, (int32_t)w, sq);
            __usub16(w, min);
            min = __sel(min, w);
            __usub16(w, max);
            max = __sel(w, max);
        }
        x += 2;
    } while (x != end);
    r->sum = (uint32_t)sum;
    r->sq = (uint32_t)sq;
    r->min = ne_lo(min);
    r->max = ne_hi(max);
}

static inline int32_t ne_q(int64_t x)
{
    return (int32_t)((x + 2) >> 2);     /* a bin sum / 4: at most 1.4e9 */
}

/* ne_even - the bin sum of the cosine without what the mean of the samples adds to it. */
static int64_t ne_even(const struct ne_sum *r)
{
    return r->c - (int32_t)((float)r->sum * NE_SHIFT->even);
}

static int64_t ne_power(int64_t x, uint32_t m)
{
    const int32_t q = ne_q(x);

    return (int64_t)(((uint64_t)(uint32_t)(((uint64_t)((int64_t)q * q) + (1U << 28)) >> 29) * m) >> 27);
}

/* ne_rest - n^2 x the mean square of a batch of n outside DC and the bin (S = the sum of the squares of a table):
 *   n sum(x^2) - sum(x)^2 - n (bin sum)^2 / S, sine and cosine.
 * The last terms must be right to 1e-8, more than a float has: the bin sums / 4 (at most 1.4e9),
 * squared, / 2^29 fit 32 bits, and n x 2^4 x 2^29 / S = m / 2^27. */
static int64_t ne_rest(const struct ne_sum *r, uint32_t n, uint32_t m)
{
    return (int64_t)((uint64_t)r->sq * n) - (int64_t)((uint64_t)r->sum * r->sum) - ne_power(ne_even(r), NE_SHIFT->rc) - ne_power(r->s, m);
}

/* ne_f - a 64-bit sum as a float (libgcc's own is refused by the link). */
static float ne_f(int64_t x)
{
    uint64_t a = x < 0 ? 0U - (uint64_t)x : (uint64_t)x;
    float f = (float)(uint32_t)(a >> 32) * 4294967296.0f + (float)(uint32_t)a;

    return x < 0 ? -f : f;
}

static inline uint32_t ne_mask(void)
{
    uint32_t m = 0;
#ifndef NE_HOST
    __asm__ volatile ("mrs %0, PRIMASK\n\tcpsid i" : "=r" (m) : : "memory");
#endif
    return m;
}

static inline void ne_unmask(uint32_t m)
{
#ifndef NE_HOST
    __asm__ volatile ("msr PRIMASK, %0" : : "r" (m) : "memory");
#else
    (void)m;
#endif
}

static void ne_clear(struct ne_acc *a)
{
    a->c = a->s = a->p = 0;
    a->sum = 0;
    a->min = 0xFFFFU;
    a->max = 0;
}

/* ne_empty - the slice being filled starts over. */
static void ne_empty(struct ne_eng *e)
{
    e->n = 0;
    e->ws = 0;
    e->flags = 0;
    e->amin = 0xFFFFU;
    e->amax = 0;
    ne_clear(&e->v);
    ne_clear(&e->i);
}

/* ne_init - the engine's state as after a start, and its interrupt on. */
void ne_init(void)
{
    struct ne_eng *e = NE;

    e->state = 0;
    e->k = 0;
    e->hz = 0.0f;
    e->head = 0;
    e->batches = e->lost = e->spikes = e->outs = 0;
    e->fm = e->fs = 1;
    e->ph = e->skip = e->late = 0;
    e->again = 0;
    ne_empty(e);
    e->magic = NE_MAGIC;
#ifndef NE_HOST
    *(volatile uint8_t *)(NVIC_IPR + NE_IRQ) = NE_PRIO;
    *(volatile uint8_t *)(NVIC_IPR + NE_IRQ2) = NE_PRIO2;
#endif
    ne_run(1);
}

/* ne_change - a setting or a gain is about to change (call it before the hardware is touched): nothing
 * taken before now counts any more, nor anything of the next ms milliseconds. The batch being filled is
 * always dropped. */
void ne_change(uint32_t ms)
{
    struct ne_eng *e = NE;
    float b = (float)ms * 0.001f * e->hz / (float)(e->k ? e->k : 1U);
    uint32_t skip = (uint32_t)b + 2U, m = ne_mask();

    e->state++;
    if (skip > e->skip)
        e->skip = (uint16_t)skip;
    e->vu = e->iu = 0;
    e->wq = 0.0f;
    e->ph = 0;
    ne_empty(e);
    ne_unmask(m);
}

/* ne_run - 0: the engine rests, its interrupt off, as if it were not there; 1: it goes on, as after a change. */
void ne_run(uint32_t on)
{
    const uint32_t bit = 1U << (NE_IRQ - 32U) | 1U << (NE_IRQ2 - 32U);

    NE_IRQ_OFF(bit);
    if (!on)
        return;
    ne_change(0);
    NE_SHIFT->now = NE_SHIFT->next;
    NE_CLEAR(NE_TXC | NE_HTX);
    NE_IRQ_ON(bit);
}

/* ne_sine - 32767 sin(2 pi j / n), rounded, n a multiple of 4: worked out for a quarter turn only, so half a turn on is the
 * exact negative and the cosine the same numbers a quarter turn on. */
static int32_t ne_sine(uint32_t j, uint32_t n)
{
    const uint32_t q = n / 4U, h = j % (2U * q), up = h > q ? 2U * q - h : h;
    const float x = 6.2831855f * (float)up / (float)n, y = x * x;
    const float s = x * (1.0f - y / 6.0f * (1.0f - y / 20.0f * (1.0f - y / 42.0f * (1.0f - y / 72.0f * (1.0f - y / 110.0f)))));
    const int32_t v = (int32_t)(32767.0f * s + 0.5f);

    return j % n < 2U * q ? v : -v;
}

/* ne_square - from S, the sum of the squares of a table, less n / 2 x 32767^2: the m of ne_rest, 2^61 / 32767^2 / S. */
static uint32_t ne_square(float s, uint32_t n, int32_t *g)
{
    const float x = s / (0.5f * (float)n * 1073676289.0f), y = x / (1.0f + x);

    *g = (int32_t)(-16777216.0f * y);
    return 2147614726U - (uint32_t)(int32_t)(2147614726.0f * y);
}

/* ne_plan - the tables and constants of a plan. The capture is off. n / (what n and k have in common) must be a multiple of
 * 4 (eng_freq.c): then the squares of both tables add up to the same S, sine times cosine to 0 and each table to 0, all
 * exactly. Without that the DC and the start phase get into the bin and into ne_rest, and the limit of the spikes is wrong.
 * With d they do not, but counted from the middle of the batch the sine is odd and the cosine even: the sine still adds up to
 * 0, alone and times the cosine, exactly, and what is left is known (struct ne_shift). */
static void ne_plan(const struct ne_wave *w)
{
    struct ne_eng *e = NE;
    struct ne_shift *const h = NE_SHIFT;
    const uint32_t n = w->n, k = w->k, turn = NE_TURN(w), half = 2U * k * w->a;
    const float hz = NE_CLOCK * (float)k / (float)turn;
    const uint32_t fm = (uint32_t)(0.1f * hz / (float)k + 0.5f), from = 4U * k * turn - (w->d ? half * (n - 1U) : 0U);
    uint32_t ss = 0, sc = 0;            /* S of the sine, the cosine, the low 32 bits: n / 2 x 32767^2 but for the rounding and d */
    int32_t all = 0;                    /* the sum of the cosine */

    e->hz = hz;
    e->k = (uint16_t)k;
    e->nb = (uint16_t)n;
    e->fm = (uint16_t)(fm ? fm : 1U);
    e->fs = e->fm < NE_FRAME_S ? e->fm : NE_FRAME_S;
    for (uint32_t j = 0; j < n; j++) {
        const uint32_t at = from + 2U * half * j;
        const int32_t s = ne_sine(at, 4U * turn), c = ne_sine(at + turn, 4U * turn);

        e->tab[0][j] = (int16_t)s;
        e->tab[1][j] = (int16_t)c;
        ss += (uint32_t)(s * s);
        sc += (uint32_t)(c * c);
        all += c;
    }
    h->even = (float)all / (float)n;
    e->rm = ne_square((float)(int32_t)(ss - n / 2U * 1073676289U), n, &h->gs);
    h->rc = ne_square((float)(int32_t)(sc - n / 2U * 1073676289U) - (float)all * h->even, n, &h->gc);
    e->skip = 0;                        /* counted in batches of the old length */
    ne_change(NE_MS_SET);
}

/* ne_taken - the last sample of a half is there up to a conversion before TIM1 begins the next half: wait until it has (4.4 us
 * at most, nearly always long done), or what is written now would replace the shift it is about to take over. */
static void ne_taken(void)
{
    for (uint32_t j = 0; j < 500U && !(NE_TAKEN & 1U); j++)
        ;
    NE_TAKEN = ~1U;
}

/* ne_later - the batch after the one being filled: its shift. */
static void ne_later(struct ne_shift *h)
{
    const uint32_t i = (h->next + NE_SHIFT_STEP) % NE_SHIFTS;
    uint32_t tick;

    h->slip = (uint32_t)((int32_t)(h->slip + h->t * NE_BATCH) + h->d) % h->t;
    h->begin = (uint32_t)((int32_t)(h->begin + h->turn) - h->d) % h->turn;
    tick = (h->tick[i] + h->slip) % h->t;
    if (tick && tick + NE_SHIFT_LAST > h->t)    /* the nearest one that is allowed: as often earlier as later */
        tick = tick + NE_SHIFT_LAST / 2U > h->t ? 0U : h->t - NE_SHIFT_LAST;
    h->next = (h->begin + tick) % h->turn * NE_SHIFTS + i;
    NE_CC3 = 1U + tick;
}

/* ne_shifts - the shifts of plan w, a conversion every t ticks. */
static void ne_shifts(const struct ne_eng *e, const struct ne_wave *w, uint32_t t)
{
    struct ne_shift *const h = NE_SHIFT;

    if (e->opt & NE_O_STILL)
        t = 1;
    for (uint32_t i = 0; i < NE_SHIFTS; i++)
        h->tick[i] = (uint16_t)((i * t + NE_SHIFTS / 2U) / NE_SHIFTS % t);
    h->t = t;
    h->d = w->d;
    h->k = w->k;
    h->turn = NE_TURN(w);
    h->now = h->next = h->begin = h->slip = 0;
    NE_TAKEN = ~1U;
    if (e->many < 2U)
        ne_later(h);                    /* (averages: ne_thin) */
}

/* ne_flat - no extremes yet. */
static void ne_flat(uint16_t (*x)[2])
{
    x[0][0] = x[1][0] = 0xFFFFU;
    x[0][1] = x[1][1] = 0;
}

/* ne_arm - the capture is about to start again (channel 5 set up and off) with the plan w. Should the timer not fit it, the
 * samples are no k periods and nothing is taken until the next start. */
void ne_arm(const struct ne_wave *w)
{
    struct ne_eng *e = NE;

    if (e->magic != NE_MAGIC)
        ne_init();
    NE_TONES->on = 0;                   /* (not before the capture stood still: ne_irq would work its samples off as those of a plan) */
    ne_plan(w);
    e->many = (uint16_t)ne_avg(w);
    if (NE_AR + 1U == w->a)
        e->many = 1;
    else if ((NE_AR + 1U) * e->many != w->a)
        e->k = 0;
    ne_shifts(e, w, NE_AR + 1U);
    e->need = e->many;
    e->fill = 0;
    e->dw = e->dr = 0;
    e->torn = e->hurt[0] = e->hurt[1] = 0;
    ne_flat(e->ext[0]);
    ne_flat(e->ext[1]);
    for (uint32_t c = 0; c < 3U; c++)
        e->da[c] = e->rem[c] = 0;
    e->half = 0;
    if (e->tn && w->k == 1U && e->hz <= NE_TURN_HZ) {
        const float mains = NE_MAINS50() ? 50.0f : 60.0f, x = e->hz / mains, d = e->hz - mains * (float)(uint32_t)(x + 0.5f);

        if (x > 0.5f && d > -NE_TURN_NEAR && d < NE_TURN_NEAR) {
            e->half = (uint16_t)(NE_TURN_S * e->hz + 0.5f);
            e->fm = (uint16_t)(2U * e->half);
            e->fs = 1;
        }
    }
    e->w_codes = NE_CODES;
    e->w_level = NE_WORD(V_LEVEL);
    e->w_bias = NE_WORD(V_BIAS);
    NE_CLEAR(NE_TXC | NE_HTX);
    NE_CH |= NE_CH_IE;
}

/* ne_watch - settings the old engine changes without telling us (until step E5 calls ne_change there). */
static void ne_watch(struct ne_eng *e)
{
    uint32_t codes = NE_CODES, level = NE_WORD(V_LEVEL), bias = NE_WORD(V_BIAS);

    if (level != e->w_level || bias != e->w_bias)
        ne_change(NE_MS_SET);
    else if (codes != e->w_codes)
        ne_change(NE_MS_CODES);
    e->w_codes = codes;
    e->w_level = level;
    e->w_bias = bias;
}

/* ne_spike - this batch has far more noise p than the usual *u: a spike from the mains (at 10 kHz one batch every
 * 8.3 ms, 10 times off: E4). u follows what is not a spike, and slowly also what is, should the noise really rise. */
static int ne_spike(int64_t p, int64_t *u, int32_t quiet)
{
    int r = *u && p > *u * NE_SPIKE;

    if (!*u)
        *u = p;
    else
        *u += ((r ? *u * NE_SPIKE : p) - *u) >> 6;
    if (*u < quiet)
        *u = quiet;
    return r;
}

/* a sine of k periods and what is too far from it, in 1/8 count: y = m + (c cos + s sin) / 2^16, tables 32767 = 1 */
struct ne_fit {
    int32_t m, c, s, lim;
    uint32_t n;                         /* the samples */
    uint32_t top;                       /* the furthest of them (ne_median8) */
};

static void ne_fit(const struct ne_sum *r, struct ne_fit *f)
{
    const struct ne_shift *const h = NE_SHIFT;
    const float g = 2.0f * 8.0f * 65536.0f / 32767.0f / 32767.0f / (float)NE->nb, one = 1.0f / 16777216.0f;

    f->n = NE->nb;
    f->c = (int32_t)(ne_f(ne_even(r)) * (g + g * one * (float)h->gc));
    f->s = (int32_t)(ne_f(r->s) * (g + g * one * (float)h->gs));
    f->m = (int32_t)((8U * r->sum + f->n / 2U) / f->n) - (int32_t)((float)f->c * h->even * (1.0f / 65536.0f));
}

/* ne_far - the places of the samples further than f->lim from f, at most NE_OUT_MAX; one more = there are more. */
static NE_LOOP uint32_t ne_far(const uint16_t *x, const int16_t *sn, const int16_t *cs, const struct ne_fit *f, uint8_t *at)
{
    const int32_t c = f->c, s = f->s, a = f->m - f->lim;
    const uint32_t w = 2U * (uint32_t)f->lim;
    uint32_t n = 0;

    for (uint32_t j = 0; j < f->n; j++) {
        const int32_t y = (c * cs[j] + s * sn[j]) >> 16;

        if ((uint32_t)(8 * (int32_t)x[j] - y - a) > w) {
            if (n == NE_OUT_MAX)
                return n + 1U;
            at[n++] = (uint8_t)j;
        }
    }
    return n;
}

/* ne_median8 - the median distance of the samples from f, 1/8 count; 0 = too large to tell. The furthest one into f->top. */
static NE_LOOP uint32_t ne_median8(const uint16_t *x, const int16_t *sn, const int16_t *cs, struct ne_fit *f, uint8_t *hist)
{
    const int32_t m = f->m, c = f->c, s = f->s;         /* (hist might be anything: read once, not at every sample) */
    const uint32_t n = f->n;

    for (uint32_t wide = 3; wide <= 5U; wide += 2U) {   /* steps of 1 count, in much noise of 4 */
        uint32_t j, h, top = 0;

        for (j = 0; j < NE_BATCH; j++)
            hist[j] = 0;
        for (j = 0; j < n; j++) {
            const int32_t d = 8 * (int32_t)x[j] - m - ((c * cs[j] + s * sn[j]) >> 16);
            const uint32_t far = (uint32_t)(d < 0 ? -d : d), b = far >> wide;

            top = far > top ? far : top;
            hist[b < NE_BATCH ? b : NE_BATCH - 1U]++;
        }
        f->top = top;
        for (j = h = 0; j < NE_BATCH - 1U && h + hist[j] < n / 2U; j++)
            h += hist[j];
        if (j < NE_BATCH - 1U)
            return (j << wide) + ((n / 2U - h) << wide) / hist[j];
    }
    return 0;
}

/* ne_clean - the samples at x that lie more than NE_SIGMA sigma off the sine of their batch are left out: they are put on
 * it, and the sums with them (three rounds: as if fitted without them). sigma: usual = 0: 1.4826 x the median distance in
 * this batch, so the spike itself does not widen it; else from the usual noise, no time for more at high frequencies. x
 * stays as it is: the old engine reads it too. Returns how many. */
static uint32_t ne_clean(struct ne_eng *e, const uint16_t *x, const int16_t *sn, const int16_t *cs, struct ne_sum *r, int64_t usual)
{
    uint8_t at[NE_OUT_MAX];
    int32_t now[NE_OUT_MAX];
    struct ne_fit f;
    uint32_t n, j, min = 0xFFFFU, max = 0;
    float lim;

    ne_fit(r, &f);
    if (usual)
        lim = 8.0f * NE_SIGMA / (float)f.n * __builtin_sqrtf(ne_f(usual));
    else {
        const uint32_t d = ne_median8(x, sn, cs, &f, e->hist);

        if (!d)
            return 0;
        lim = NE_SIGMA * 1.4826f * (float)d;
    }
    f.lim = (int32_t)(lim < 8.0f * NE_SIGMA_MIN ? 8.0f * NE_SIGMA_MIN : lim > 32000.0f ? 32000.0f : lim);
    if (!usual && f.top <= (uint32_t)f.lim)
        return 0;                       /* as nearly always */
    n = ne_far(x, sn, cs, &f, at);
    if (!n || n > NE_OUT_MAX)
        return 0;
    for (j = 0; j < n; j++) {
        const int32_t y = (f.m + ((f.c * cs[at[j]] + f.s * sn[at[j]]) >> 16)) >> 3;

        if (y < NE_ROOM || y > 4095 - NE_ROOM)
            return 0;
        now[j] = x[at[j]];
    }
    for (uint32_t h = 0; h < 3U; h++) {
        for (j = 0; j < n; j++) {
            const int32_t y = (f.m + ((f.c * cs[at[j]] + f.s * sn[at[j]]) >> 16) + 4) >> 3, d = y - now[j];

            r->c += (int64_t)d * cs[at[j]];
            r->s += (int64_t)d * sn[at[j]];
            r->sum += (uint32_t)d;
            r->sq += (uint32_t)(d * (y + now[j]));
            now[j] = y;
        }
        ne_fit(r, &f);
    }
    for (uint32_t a = j = 0; j < f.n; j++) {       /* the extremes without them (at is in order) */
        if (a < n && at[a] == j) {
            a++;
            continue;
        }
        min = x[j] < min ? x[j] : min;
        max = x[j] > max ? x[j] : max;
    }
    r->min = min;
    r->max = max;
    return n;
}

/* ne_turn - the test signal the other way round from here on; the batch being filled and what settles are dropped. */
static void ne_turn(struct ne_eng *e)
{
#ifndef NE_HOST
    volatile uint16_t *tab = (volatile uint16_t *)NE_DAC;

    for (uint32_t j = 0; j < e->tn; j++)
        tab[j] = (uint16_t)(e->td - tab[j]);
#endif
    e->neg ^= 1U;
    e->skip = (uint16_t)(2.0f + NE_TURN_SET * e->hz);
}

/* ne_weigh - what this batch counts: 1 / (the noise power in V and I, relative to the signal the state began with, so not to
 * its own noisy size), NE_ONE = as the first one. The noise is the mean of the last batch of every shift: by its own each shift
 * would count differently, always the same way, and the echoes would not cancel (2 % left 0.14 %). Only a batch far noisier
 * than that counts by its own; it moves the mean by a quarter at most. */
static int32_t ne_weigh(struct ne_eng *e, const struct ne_sum *v, const struct ne_sum *i, int64_t pv, int64_t pi, uint32_t shift)
{
    const int32_t low = NE_QUIET(e->nb);
    const float nv = ne_f(pv < low ? low : pv), ni = ne_f(pi < low ? low : pi);
    float *const last = NE_SHIFT->noise, q, mean = 0.0f, most;

    if (e->wq == 0.0f) {
        const float vc = ne_f(v->c), vs = ne_f(v->s), ic = ne_f(i->c), is = ne_f(i->s);

        e->wv = vc * vc + vs * vs + 1.0f;
        e->wi = ic * ic + is * is + 1.0f;
        e->wq = nv / e->wv + ni / e->wi;
        for (uint32_t j = 0; j < NE_SHIFTS; j++)
            last[j] = e->wq;
    }
    for (uint32_t j = 0; j < NE_SHIFTS; j++)
        mean += last[j];
    most = mean * (4.0f / (float)NE_SHIFTS);
    q = nv / e->wv + ni / e->wi;
    mean -= last[shift];
    last[shift] = q < most ? q : most;
    mean = (mean + last[shift]) * (1.0f / (float)NE_SHIFTS);
    q = NE_ONE * e->wq / (q < most ? mean : q);
    return q < 1.0f ? 1 : q > 65535.0f ? 65535 : (int32_t)q;
}

/* ne_back - the bin from its sums, turned back by the angle of cosine co, sine si by which the signal has moved (32767 / 32768
 * of its size: ne_close). */
static void ne_back(struct ne_sum *r, int32_t co, int32_t si)
{
    const struct ne_shift *const h = NE_SHIFT;
    const int64_t c0 = ne_even(r), c = c0 + ((c0 * h->gc) >> 24), s = r->s + ((r->s * h->gs) >> 24);

    r->c = (c * co - s * si) >> 15;
    r->s = (s * co + c * si) >> 15;
}

static void ne_add(struct ne_acc *a, const struct ne_sum *r, int64_t p, int32_t w)
{
    a->c += w * r->c;
    a->s += w * r->s;
    a->p += p;
    a->sum += r->sum;
    if (r->min < a->min)
        a->min = (uint16_t)r->min;
    if (r->max > a->max)
        a->max = (uint16_t)r->max;
}

/* ne_close - the slice is full: into the ring. */
static void ne_close(struct ne_eng *e)
{
    struct ne_slice *o = &e->ring[e->head % NE_SLICES];
    float n = 1.0f / (float)e->n, g = 2.0f * 32768.0f / 32767.0f / 32767.0f / ((float)e->nb * (float)e->ws), d = n / (float)e->nb, w = d / (float)e->nb;

    o->vr = ne_f(e->v.c) * g;
    o->vi = ne_f(-e->v.s) * g;
    o->ir = ne_f(e->i.c) * g;
    o->ii = ne_f(-e->i.s) * g;
    o->vdc = (float)e->v.sum * d;
    o->idc = (float)e->i.sum * d;
    o->vn = e->v.p > 0 ? ne_f(e->v.p) * w : 0.0f;
    o->in = e->i.p > 0 ? ne_f(e->i.p) * w : 0.0f;
    o->vmin = e->v.min;
    o->vmax = e->v.max;
    o->imin = e->i.min;
    o->imax = e->i.max;
    o->amin = e->amin;
    o->amax = e->amax;
    if (o->vmin == 0U || o->vmax >= 4095U || o->imin == 0U || o->imax >= 4095U)
        e->flags |= NE_F_CLIP;
    o->tick = NE_TICK;
    o->state = (uint16_t)e->state;
    o->n = (uint8_t)e->n;
    o->flags = (uint8_t)(e->flags | (e->w_bias ? NE_F_BIAS : 0U));
    o->hz = e->hz;
    o->level = (uint16_t)((float)e->ws * n + 0.5f);
    o->codes = (uint8_t)((e->w_codes & 7U) | (e->w_codes >> 8 & 7U) << 3 | (e->w_codes >> 16 & 3U) << 6);
    o->k = (uint8_t)e->k;
    __asm__ volatile ("" : : : "memory");       /* the slice before its number */
    e->head++;
    ne_empty(e);
}

/* ne_gone - 1 = the samples being worked on are being written again. b: the batch, when they are averages. */
static inline uint32_t ne_gone(const struct ne_eng *e, uint32_t b)
{
    return e->many > 1U ? *(const volatile uint32_t *)&e->dw - b >= 2U : NE_STS & (NE_TXC | NE_HTX);
}

/* ne_wide - the extremes of a batch of averages by its samples x; the amplifiers cut off before the converter does. */
static void ne_wide(const uint16_t *x, struct ne_sum *r)
{
    const uint32_t lo = x[0] < NE_CUT ? 0U : x[0], hi = x[1] > 4095U - NE_CUT ? 4095U : x[1];

    r->min = lo < r->min ? lo : r->min;
    r->max = hi > r->max ? hi : r->max;
}

/* ne_cap - 1 = this batch is a capacitor's: the current ahead of the voltage by more than 45 degrees. Its spikes come from the
 * generator's steps and belong to the reading (220 pF at 3500 Hz: 0.12 % too low without the ones over the limit). */
static int ne_cap(const struct ne_sum *v, const struct ne_sum *i)
{
    const float vc = ne_f(v->c), vs = ne_f(v->s), ic = ne_f(i->c), is = ne_f(i->s), r = vc * ic + vs * is;

    return vs * ic - vc * is > (r < 0.0f ? -r : r);
}

/* ne_batch - the samples of V, I and ADC3 of one batch, shift: of it (ne_shift.now); lost: some before them went by unseen. */
static void ne_batch(struct ne_eng *e, const ne_word *xv, const ne_word *xi, const ne_word *xa, uint32_t shift, uint32_t lost, uint32_t b, const uint16_t (*ext)[2])
{
    const ne_word *const sn = (const ne_word *)(const void *)e->tab[0], *const cs = (const ne_word *)(const void *)e->tab[1];
    const uint32_t len = e->nb, w = len / 2U;
    struct ne_sum v, i, a;
    uint32_t at, m;
    int64_t pv, pi;
    int spike = 0;

    ne_watch(e);
    if (e->skip) {
        e->skip--;
        return;
    }
    if (lost) {
        e->lost++;
        e->flags |= NE_F_LOST;
    }
    ne_bin(xv, xv + w, sn, cs, &v);
    ne_stat(xv, xv + w, &v);
    ne_bin(xi, xi + w, sn, cs, &i);
    ne_stat(xi, xi + w, &i);
    ne_stat(xa, xa + w, &a);

    at = e->many > 1U ? e->fill : (2U * len - NE_TXNUM) % len;
    if (ne_gone(e, b)) {                /* the DMA came round into this half meanwhile */
        e->lost++;
        e->flags |= NE_F_LOST;
    } else {
        if (at > e->late)
            e->late = (uint16_t)at;
        m = e->rm;
        pv = ne_rest(&v, len, m);
        pi = ne_rest(&i, len, m);
        if (!(e->opt & NE_O_RAW) && (e->opt & NE_O_CLOSE || e->hz > NE_SPIKE_HZ || !ne_cap(&v, &i))) {     /* one sample at 6 sigma adds 29 % to the noise: at high frequencies only such batches */
            const uint32_t slow = e->hz <= NE_SPIKE_HZ;
            uint32_t nv = 0, ni = 0;

            if (slow || (e->vu && pv > e->vu + (e->vu >> 2)))
                nv = ne_clean(e, (const uint16_t *)(const void *)xv, (const int16_t *)(const void *)sn, (const int16_t *)(const void *)cs, &v, slow ? 0 : e->vu);
            if (slow || (e->iu && pi > e->iu + (e->iu >> 2)))
                ni = ne_clean(e, (const uint16_t *)(const void *)xi, (const int16_t *)(const void *)sn, (const int16_t *)(const void *)cs, &i, slow ? 0 : e->iu);
            if (nv)
                pv = ne_rest(&v, len, m);
            if (ni)
                pi = ne_rest(&i, len, m);
            e->outs += nv + ni;
        }
        if (e->hz > NE_SPIKE_HZ)
            spike = ne_spike(pv, &e->vu, NE_QUIET(len)) | ne_spike(pi, &e->iu, NE_QUIET(len));
        if (spike)
            e->spikes++;
        if (ext) {                      /* averages: how far the samples themselves went */
            ne_wide(ext[0], &v);
            ne_wide(ext[1], &i);
        }
        if (!spike || (e->opt & NE_O_SPIKES)) {
            const int32_t much = e->hz > NE_TURN_HZ ? ne_weigh(e, &v, &i, pv, pi, shift % NE_SHIFTS) : 1;
            const uint32_t turn = 4U * NE_SHIFT->turn, x = 4U * NE_SHIFT->k * (shift / NE_SHIFTS);
            const int32_t co = ne_sine(x + turn / 4U, turn), si = ne_sine(x, turn);

            ne_back(&v, co, si);
            ne_back(&i, co, si);
            ne_add(&e->v, &v, pv, e->neg ? -much : much);
            ne_add(&e->i, &i, pi, e->neg ? -much : much);
            e->ws += (uint32_t)much;
            e->n++;
            e->batches++;
        }
        if (a.min < e->amin)
            e->amin = (uint16_t)a.min;
        if (a.max > e->amax)
            e->amax = (uint16_t)a.max;
    }
    /* fs slices share fm batches as evenly as they can, so any fs in a row hold exactly fm */
    e->ph += e->fs;
    if (e->half && e->ph == e->half && e->tn && e->m.own)
        ne_turn(e);
    if (e->ph >= e->fm) {
        e->ph -= e->fm;
        if (e->n)
            ne_close(e);
    }
}

/* ne_average - the left samples x of a channel: every m of them made one, into o; the first still wants need. *sum: of the one
 * begun, *rem: what the last division left. */
static NE_LOOP void ne_average(const uint16_t *x, uint32_t left, uint16_t *o, uint32_t m, uint32_t need, uint32_t *sum, uint16_t *rem)
{
    uint32_t s = *sum, r = *rem;

    for (;;) {
        uint32_t n = need < left ? need : left;

        left -= n;
        need -= n;
        for (; n >= 4U; n -= 4U, x += 4)
            s += (uint32_t)x[0] + x[1] + x[2] + x[3];
        for (; n; n--)
            s += *x++;
        if (need)
            break;
        s += r;
        r = s / m;
        *o++ = (uint16_t)r;
        r = s - r * m;
        s = 0;
        need = m;
        if (!left)
            break;
    }
    *sum = s;
    *rem = (uint16_t)r;
}

/* ne_peaks - the extremes of 2 w samples, widening o. Every stair of the generator's wave sends a spike through a small
 * capacitor, many times its signal: cut off by the amplifier it is missing in the average (220 pF at 100 Hz read 122), so
 * the ranging has to see it. A spike of the mains comes alone: of the extremes of the four quarters the second counts. */
static NE_LOOP void ne_peaks(const ne_word *x, uint32_t w, uint16_t *o)
{
    const ne_word *const from = x;
    uint32_t lo = 0xFFFFU, lo2 = 0xFFFFU, hi = 0, hi2 = 0;

    for (uint32_t q = 1; q <= 4U; q++) {
        const ne_word *const end = from + w * q / 8U * 2U;      /* two words a turn */
        uint32_t min = 0xFFFFFFFFU, max = 0;

        do {
#pragma GCC unroll 2
            for (uint32_t j = 0; j < 2U; j++) {
                const uint32_t y = x[j];

                __usub16(y, min);
                min = __sel(min, y);
                __usub16(y, max);
                max = __sel(y, max);
            }
            x += 2;
        } while (x != end);
        min = ne_lo(min);
        max = ne_hi(max);
        if (min < lo) {
            lo2 = lo;
            lo = min;
        } else if (min < lo2)
            lo2 = min;
        if (max > hi) {
            hi2 = hi;
            hi = max;
        } else if (max > hi2)
            hi2 = max;
    }
    if (lo2 < o[0])
        o[0] = (uint16_t)lo2;
    if (hi2 > o[1])
        o[1] = (uint16_t)hi2;
}

/* ne_thin - a half of each channel: every e->many of them averaged into one. What the division leaves goes on to the
 * next, so the whole counts it is rounded to do not show in the bin. */
static void ne_thin(struct ne_eng *e, uint32_t half)
{
    static const uint32_t from[3] = { CAP_V, CAP_I, CAP_3 };
    const uint32_t len = e->nb, b = e->dw & 1U, m = e->many, all = e->fill * m + (m - e->need) + len;     /* samples of this batch, with these */
    struct ne_shift *const h = NE_SHIFT;
    ne_peaks(NE_HALF(CAP_V, half), len / 2U, e->ext[b][0]);
    ne_peaks(NE_HALF(CAP_I, half), len / 2U, e->ext[b][1]);
    for (uint32_t c = 0; c < 3U; c++)
        ne_average((const uint16_t *)(const void *)NE_HALF(from[c], half), len, &e->dec[b][c][e->fill], m, e->need, &e->da[c], &e->rem[c]);
    e->fill = all / m;                  /* a batch is m halves: it ends with one */
    e->need = (uint16_t)(m - (all - e->fill * m));
    if (e->fill >= len) {
        e->fill = 0;
        e->hurt[b] = e->torn;
        h->of[b] = h->now;
        h->now = h->next;
        e->torn = 0;
        __asm__ volatile ("" : : : "memory");
        e->dw++;
        ne_flat(e->ext[e->dw & 1U]);
        NE_RAISE();
    }
    ne_taken();
    if (all + len == len * m)
        ne_later(h);                    /* the last half of the batch has begun */
}

/* ne_place - halves went by unseen (or changed while they were read): where in the period the next one begins, from the
 * place of the generator in its table, which began together with the capture. The batch being filled is no good. */
static void ne_place(struct ne_eng *e)
{
    const uint32_t len = e->nb, f = NE_STS & (NE_TXC | NE_HTX), at = (2U * len - NE_TXNUM) % len, d = e->dn - NE_DACNUM;
    const float gone = (float)d / (float)e->dn - (float)NE_SHIFT->begin / (float)NE_SHIFT->turn;   /* of the k periods since it began */
    const float h = (gone < 0.0f ? gone + 1.0f : gone) * (float)e->many - (float)at / (float)len;  /* halves done in it */
    uint32_t n = ((h < 0.0f ? 0U : (uint32_t)(h + 0.5f)) % e->many) * len;

    NE_CLEAR(f);
    NE_SHIFT->now = NE_SHIFT->next;
    e->fill = n / e->many;
    n -= e->fill * e->many;             /* of the one it begins in, so many are missing */
    e->need = (uint16_t)(e->many - n);
    for (uint32_t c = 0; c < 3U; c++)
        e->da[c] = n * 2048U;
    e->torn = 1;
}

/* ne_irq2 - a batch of averages is full (at 640 kS/s ne_irq has 200 us from half to half: too little for a whole batch). */
void ne_irq2(void)
{
    struct ne_eng *e = NE;
    const uint32_t b = *(volatile uint32_t *)&e->dw - 1U, lost = b != e->dr || e->hurt[b & 1U];
    const uint16_t (*x)[NE_BATCH] = (const uint16_t (*)[NE_BATCH])e->dec[b & 1U];

    if (e->magic != NE_MAGIC || !e->k || e->many < 2U || b + 1U == e->dr)
        return;
    e->dr = b + 1U;
    ne_batch(e, (const ne_word *)(const void *)x[0], (const ne_word *)(const void *)x[1], (const ne_word *)(const void *)x[2], NE_SHIFT->of[b & 1U], lost, b, (const uint16_t (*)[2])e->ext[b & 1U]);
}

/* ne_tones_go - see eng.h. */
void ne_tones_go(uint32_t skip, uint32_t rounds)
{
    struct ne_tones *t = NE_TONES;
    const uint32_t m = ne_mask();

    t->rounds = 0;
    ne_unmask(m);                       /* (from here on the interrupt leaves the sums alone) */
    for (uint32_t j = 0; j < 2U * t->n; j++)
        NE_TONES_SUM[j] = 0;
    t->skip = (uint16_t)skip;
    t->at = t->lost = 0;
    t->left = t->avg;
    for (uint32_t c = 0; c < 3U; c++) {
        t->ext[c][0] = 0xFFFFU;
        t->ext[c][1] = 0;
    }
    __asm__ volatile ("" : : : "memory");
    t->rounds = rounds;
}

/* ne_arm_tones - as ne_arm, with nothing of a plan. */
void ne_arm_tones(void)
{
    NE_TONES->on = 2;
    NE_CLEAR(NE_TXC | NE_HTX);
    NE_CH |= NE_CH_IE;
}

/* ne_tones_add - a half of V and I into the sums. It may end one round and begin the next. */
static NE_LOOP void ne_tones_add(struct ne_tones *t, const uint16_t *v, const uint16_t *i)
{
    uint32_t *sv = NE_TONES_SUM + t->at, *si = sv + t->n, at = t->at, left = t->left;

    for (uint32_t j = 0; j < NE_BATCH; j++) {
        *sv += v[j];
        *si += i[j];
        if (--left)
            continue;
        left = t->avg;
        sv++;
        si++;
        if (++at < t->n)
            continue;
        at = 0;
        sv = NE_TONES_SUM;
        si = sv + t->n;
        if (!--t->rounds)
            break;
    }
    t->at = at;
    t->left = left;
}

/* ne_tones_half - a half of the three buffers, while many sines run. */
static void ne_tones_half(struct ne_tones *t, uint32_t f)
{
    static const uint32_t from[3] = { CAP_V, CAP_I, CAP_3 };
    const uint32_t half = NE_BATCH - NE_TXNUM < NE_BATCH ? 0U : NE_BATCH;

    if (!t->rounds)
        return;
    if (t->skip) {
        t->skip--;
        return;
    }
    for (uint32_t c = 0; c < 3U; c++) {
        const ne_word *const x = NE_HALF(from[c], half);
        struct ne_sum s;

        ne_stat(x, x + NE_BATCH / 2U, &s);
        t->ext[c][0] = s.min < t->ext[c][0] ? (uint16_t)s.min : t->ext[c][0];
        t->ext[c][1] = s.max > t->ext[c][1] ? (uint16_t)s.max : t->ext[c][1];
    }
    ne_tones_add(t, (const uint16_t *)(const void *)NE_HALF(CAP_V, half), (const uint16_t *)(const void *)NE_HALF(CAP_I, half));
    if (f == (NE_TXC | NE_HTX) || (NE_STS & (NE_TXC | NE_HTX)))
        t->lost++;
}

/* ne_irq - a half of the three buffers is full. */
void ne_irq(void)
{
    struct ne_eng *e = NE;
    uint32_t f = NE_STS & (NE_TXC | NE_HTX), len = e->nb, half;

    if (!f)
        return;
    NE_CLEAR(f);                        /* not the global flag: it would clear a half completing now */
    if (e->magic != NE_MAGIC)
        return;
    if (NE_TONES->on == 2U) {
        ne_tones_half(NE_TONES, f);
        return;
    }
    if (!e->k)
        return;
    half = len - NE_TXNUM < len ? 0U : len;     /* the one not being written (2 len still to come: just begun again) */
    if (e->many < 2U) {
        struct ne_shift *const h = NE_SHIFT;
        const uint32_t lost = f == (NE_TXC | NE_HTX), shift = lost ? h->next : h->now;      /* both: at least one half went by unseen */

        h->now = h->next;
        ne_batch(e, NE_HALF(CAP_V, half), NE_HALF(CAP_I, half), NE_HALF(CAP_3, half), shift, lost, 0, 0);
        ne_taken();
        ne_later(h);
        return;
    }
    if (f != (NE_TXC | NE_HTX))
        ne_thin(e, half);
    if (f == (NE_TXC | NE_HTX) || (NE_STS & (NE_TXC | NE_HTX)))
        ne_place(e);
}

/* ne_get - slice number seq (0 = the first since the start) for the main loop. */
int ne_get(uint32_t seq, struct ne_slice *out)
{
    const struct ne_eng *e = NE;
    const volatile uint32_t *head = &e->head;

    if ((int32_t)(*head - seq) <= 0)
        return 0;
    *out = e->ring[seq % NE_SLICES];
    __asm__ volatile ("" : : : "memory");
    return *head - seq < NE_SLICES ? 1 : -1;    /* at NE_SLICES the interrupt may be writing it */
}
