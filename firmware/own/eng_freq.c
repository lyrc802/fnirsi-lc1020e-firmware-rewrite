/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_freq.c - how a frequency is made and sampled. Notes: measuring/03-making-and-sampling.md.
 *
 * The generator plays a table of m entries with per whole periods, the converters take n samples over k whole periods,
 * both counted by the same 144 MHz clock: f = 144 MHz k / (n a), a = ticks from sample to sample; where that comes no nearer
 * than NF_NEAR, the k periods last d ticks longer than the samples, 144 MHz k / (n a + d) (nf_free). Every step of the table
 * leaves echoes of the signal at (j m / per +- 1) f, about 1 / (j m / per) of it; a small capacitor passes as much more
 * current there, so none may land on the reading (seen: 220 pF at 9.5 kHz 5 % off, its echo at 0.9 MHz).
 * tests/eng_plan.py is the same rule in Python, tests/eng_wave.py compares the two at every whole Hz. */
#include "eng.h"

#define NF_N_MIN        64U             /* samples in a batch, .. NE_BATCH; in steps of 4: see ne_plan */
#define NF_PHASES       32U             /* so many different phases of the signal at least: its overtones up to the 30th do not land */
#define NF_K_MAX        40U
#define NF_SLOW         640U            /* ticks a sample at most: 225 kS/s */
#define NF_ALONE        560U            /*   up to so many it is not averaged: from 2 kHz on */
#define NF_SHORT        28800U          /* ticks from interrupt to interrupt at least: 5000 a second; */
#define NF_SPIKES       36000U          /*   a batch up to NE_SPIKE_HZ, where every one is searched for spikes: 4000 (at 5088 the watchdog ended it) */
#define NF_STEP         40U             /* ticks an entry of the table at least, */
#define NF_PER          12U             /*   entries a period at least, */
#define NF_M_MIN        100U            /*   and in all */
#define NF_FAR          20000000U       /* Hz: no echo below lands on the reading; */
#define NF_FAR_K        100000U         /*   periods a batch, more is not asked */
#define NF_NEAR         0.5f            /* Hz: near enough, */
#define NF_AROUND       32U             /*   looked for among so many lengths on both sides */
#define NF_GAP          64U             /* ticks between two conversions at least (one takes 52) */
#define NF_THIN         900000U         /* samples averaged into one (ne_many): Hz, periods for the echoes the average only */
#define NF_THIN_K       5000U           /*   weakens */
#define NF_WAIT         1152U           /* ticks between two conversions at least where nf_wait finds a plan: 8 us, */
#define NF_WAIT_MAX     1700U           /*   and at most */
#define NF_WAIT_K       15U             /* periods in a batch at most, */
#define NF_WAIT_T       288000U         /*   2 ms where they are more than one */
#define NF_WAIT_NEAR    4.0f            /* Hz: so far from the frequency asked for at most, by steps of NF_NEAR (over 2 only 8656 and 8819) */
#define NF_DENSE_HZ     360U            /* up to here nf_dense */
#define NF_DENSE        360U            /* ticks between two conversions there: 2.5 us, */
#define NF_DENSE_SHORT  240U            /*   1.67 us below NF_DENSE_LOW Hz, */
#define NF_DENSE_LOW    51U
#define NF_DENSE_OFF    15U             /*   more or less by so much at most (225 = the fastest used) */
#define NF_DENSE_FEW    550U            /* entries a period at least */
#define NF_WAIT_FEW     64U             /* entries a period at least, else as without nf_wait */

/* The frequencies of the FREQ key and of the calibration: what was calibrated stays as it is. */
static const struct ne_wave nf_fixed[] = {
    { 20, 56250, 1, 0, 128, 1, 625, 0 }, { 50, 22500, 1, 0, 128, 1, 625, 0 }, { 60, 18750, 1, 0, 128, 1, 625, 0 }, { 100, 11250, 1, 0, 128, 1, 625, 0 },
    { 120, 9375, 1, 0, 128, 1, 625, 0 }, { 1000, 1125, 1, 0, 128, 1, 180, 0 }, { 10000, 450, 1, 0, 128, 4, 180, 0 }, { 20000, 450, 2, 0, 128, 8, 150, 0 },
    { 30000, 300, 2, 0, 128, 8, 150, 0 }, { 50000, 450, 2, 0, 128, 20, 120, 0 }, { 69231, 325, 2, 0, 128, 20, 104, 0 }, { 100000, 225, 4, 0, 128, 20, 144, 0 },
};

/* ne_many - how many samples are averaged into one of the n of a batch, t = ticks of 144 MHz for that one. Only at k 1:
 * with n samples a period the steps of the generator, whole codes and stairs, fold onto the reading (a capacitor's current
 * shows them large); at 320 to 640 kS/s they do not, and the average keeps them out. At most 5000 interrupts a second. Not where
 * t is a good rate by itself: two in one at 2.4 kHz took 74 % of the processor's time. */
uint32_t ne_many(uint32_t n, uint32_t k, uint32_t t)
{
    if (k != 1U || t <= NF_ALONE)
        return 1;
    for (uint32_t a = NE_BATCH * NE_SAMPLE_MIN / n; a <= 2U * NE_SAMPLE_MIN && a < t; a++)
        if (t % a == 0U)
            return t / a;
    return 1;
}

/* ne_apart - how many conversions are averaged into one of t ticks so that they are NF_WAIT .. NF_WAIT_MAX apart; 0 = not possible. */
uint32_t ne_apart(uint32_t t)
{
    for (uint32_t q = (t + NF_WAIT_MAX - 1U) / NF_WAIT_MAX; q && t / q >= NF_WAIT; q++)
        if (t % q == 0U)
            return q;
    return 0;
}

/* ne_dense - how many conversions are averaged into one of t ticks at f Hz so that they are as near NF_DENSE apart as they can be; 0 =
 * not within NF_DENSE_OFF. */
uint32_t ne_dense(uint32_t f, uint32_t t)
{
    const uint32_t aim = f < NF_DENSE_LOW ? NF_DENSE_SHORT : NF_DENSE;

    for (uint32_t d = 0; d <= NF_DENSE_OFF; d++) {
        if (t % (aim - d) == 0U)
            return t / (aim - d);
        if (t % (aim + d) == 0U)
            return t / (aim + d);
    }
    return 0;
}

/* nf_first - the first echo, in periods a batch, that lands on the reading of k periods in mod samples; lim = none below it.
 * The echoes j m +- k land when j m is 0 or +-2 k away from a multiple of mod. */
static uint32_t nf_first(uint32_t mod, uint32_t k, uint32_t m, uint32_t lim)
{
    const uint32_t step = m % mod, up = 2U * k, down = mod - up;
    uint32_t x = 0;

    for (uint32_t j = m;; j += m) {
        x += step;
        if (x >= mod)
            x -= mod;
        if (j >= lim)
            return lim;
        if (!x || x == up || x == down)
            return j;
    }
}

/* nf_table - the most entries for a batch of t ticks that leave no such echo, 0 = there are none. */
static uint32_t nf_table(uint32_t f, uint32_t n, uint32_t k, uint32_t t, uint32_t many)
{
    const uint32_t far = NF_FAR / f * k, lim = far < NF_FAR_K ? far : NF_FAR_K;
    const uint32_t near = NF_THIN / f, thin = near < NF_THIN_K ? near : NF_THIN_K;
    const uint32_t lo = NF_PER * k > NF_M_MIN ? NF_PER * k : NF_M_MIN;

    for (uint32_t m = t / NF_STEP < FP_NMAX ? t / NF_STEP : FP_NMAX; m >= lo; m--)
        if (t % m == 0U && nf_first(n * many, k, m, lim) == lim && (many == 1U || nf_first(n, k, m, thin) == thin))
            return m;
    return 0;
}

/* nf_fits - n samples over k periods show enough different phases of the signal. */
static uint32_t nf_fits(uint32_t n, uint32_t k)
{
    uint32_t g = n, r = k;

    while (r) {                         /* g = what n and k have in common */
        const uint32_t x = g % r;

        g = r;
        r = x;
    }
    return n / g >= NF_PHASES && n / g % 4U == 0U;
}

/* nf_free - any length of the k periods, the samples as near to it as they come (d): of the plans within NF_NEAR the one
 * with the least of a period missing, else the nearest. best: how near the plan in w is. */
static void nf_free(uint32_t f, struct ne_wave *w, float best)
{
    const uint32_t k0 = f / 5100U, k1 = f / 2200U + 1U, whole = f <= (uint32_t)NE_SPIKE_HZ ? NF_SPIKES : NF_SHORT;
    uint32_t least = 0xFFFFFFFFU;

    for (uint32_t k = k0 ? k0 : 1U; k <= k1 && k <= NF_K_MAX; k++) {
        const float c = NE_CLOCK * (float)k;
        const uint32_t mid = (uint32_t)(c / (float)f + 0.5f);

        for (uint32_t t = mid - NF_AROUND; t <= mid + NF_AROUND; t++) {
            const float d = c / (float)t - (float)f, e = d < 0.0f ? -d : d;
            uint32_t m = t / NF_STEP < FP_NMAX ? t / NF_STEP : FP_NMAX;

            if (t < whole || (best <= NF_NEAR ? e > NF_NEAR : e >= best))
                continue;
            while (m >= NF_M_MIN && t % m)
                m--;
            if (m < NF_M_MIN)
                continue;               /* no table lasts so long */
            for (uint32_t n = NE_BATCH; n >= NF_N_MIN; n -= 4U) {
                const uint32_t a = (t + n / 2U) / n, many = ne_many(n, k, a), s = a / many;
                const int32_t over = (int32_t)t - (int32_t)(n * a);
                const uint32_t miss = (uint32_t)(over < 0 ? -over : over) * k;

                if (s < NE_SAMPLE_MIN || s > NF_SLOW || n * s < NF_SHORT || n * a < whole || (int32_t)(NE_SHIFT_STEP * s / NE_SHIFTS) + over < (int32_t)NF_GAP
                    || (e <= NF_NEAR && miss >= least) || !nf_fits(n, k))
                    continue;
                m = nf_table(f, n, k, t, many);
                if (m) {
                    best = e;
                    if (e <= NF_NEAR)
                        least = miss;
                    *w = (struct ne_wave){ f, a, k, over, (uint8_t)n, (uint8_t)k, (uint16_t)m & 0x3FFFU, 0 };
                    if (e > NF_NEAR)
                        break;
                }
            }
        }
    }
}

/* nf_search - any other frequency: of all plans without an echo the nearest. */
static void nf_search(uint32_t f, struct ne_wave *w)
{
    const uint32_t k0 = f / 5100U, k1 = f / 2200U + 1U, whole = f <= (uint32_t)NE_SPIKE_HZ ? NF_SPIKES : NF_SHORT;
    float best = 1e9f;

    for (uint32_t n = NE_BATCH; n >= NF_N_MIN; n -= 4U)
        for (uint32_t k = k0 ? k0 : 1U; k <= k1 && k <= NF_K_MAX; k++) {
            const float c = NE_CLOCK * (float)k;
            uint32_t a = (uint32_t)(c / ((float)n * (float)f)) - 1U;

            if (!nf_fits(n, k))
                continue;
            for (uint32_t end = a + 4U; a < end; a++) {
                const uint32_t many = ne_many(n, k, a), s = a / many;
                const float d = c / (float)(n * a) - (float)f, e = d < 0.0f ? -d : d;
                uint32_t m;

                if (s < NE_SAMPLE_MIN || s > NF_SLOW || n * s < NF_SHORT || n * a < whole || e >= best)
                    continue;
                m = nf_table(f, n, k, n * a, many);
                if (m) {
                    best = e;
                    *w = (struct ne_wave){ f, a, k, 0, (uint8_t)n, (uint8_t)k, (uint16_t)m & 0x3FFFU, 0 };
                }
            }
        }
    if (best > NF_NEAR)
        nf_free(f, w, best);
}

/* nf_wait - up to NE_SPIKE_HZ. A small capacitor's reading depends on the time between two conversions, whatever the frequency
 * (220 pF: -0.12 % at 2.0 and 4.2 us, +0.1 % at 3.0, nothing from 8 us on), and on the stairs when they are few (1000 Hz with 180:
 * +0.09 %): seen 2026-12-27, a resistor shows neither. So the conversions far apart, and of the plans within near Hz the one with
 * the most entries a period, or up to a tenth fewer when that is nearer. Echoes: those that all NE_SHIFTS moments of sampling
 * together leave. 0 = there is none. */
static uint32_t nf_wait(uint32_t f, float near, struct ne_wave *w)
{
    const uint32_t far = NF_FAR / f;
    uint32_t most = 0;

    for (uint32_t pass = 0; pass < 2U; pass++) {
        float best = 1e9f;

        for (uint32_t k = 1; k <= NF_WAIT_K; k++)
            for (uint32_t n = NE_BATCH; n >= NF_N_MIN; n -= 4U) {
                const float c = NE_CLOCK * (float)k;
                const uint32_t lim = far * k < NF_FAR_K ? far * k : NF_FAR_K;
                uint32_t a = (uint32_t)(c / ((float)n * (float)f)) - 1U;

                if (a + 3U < NF_WAIT || !nf_fits(n, k))
                    continue;
                for (uint32_t end = a + 4U; a < end; a++) {
                    const uint32_t t = n * a, many = a < NF_WAIT ? 0U : ne_apart(a);
                    const float d = c / (float)t - (float)f, e = d < 0.0f ? -d : d;
                    uint32_t m = t / NF_STEP < FP_NMAX ? t / NF_STEP : FP_NMAX;
                    const uint32_t least = pass ? most - most / 10U : most + 1U, lo = least > NF_WAIT_FEW ? least : NF_WAIT_FEW;

                    if (!many || (k > 1U && (many > 1U || t > NF_WAIT_T)) || e > near || (pass && e >= best))
                        continue;
                    while (m >= lo * k && (t % m || nf_first(NE_SHIFTS * n * many, k, m, lim) != lim))
                        m--;
                    if (m < lo * k)
                        continue;
                    if (!pass)
                        most = m / k;
                    else {
                        best = e;
                        *w = (struct ne_wave){ f, a, k, 0, (uint8_t)n, (uint8_t)k, (uint16_t)m & 0x3FFFU, 1 };
                    }
                }
            }
        if (!most)
            return 0;
    }
    return 1;
}

/* nf_dense - up to NF_DENSE_HZ. There the signal of a small capacitor is weak and its spikes, one a stair, have to be caught by many
 * conversions: the noise of one is 17 counts when they are 1.6 us apart, 39 at 2.5, 80 from 8 us on (220 pF, whatever the frequency). The
 * error that depends on that time is smaller at 2.5 us from 70 Hz up; up to 50 Hz it is the same at 1.67, where a reading is steady in
 * an eighth of the time. From about 360 Hz on nf_wait is as good.
 * Few stairs make spikes the converter cannot hold (220 pF: 520 and fewer clip, 543 do not). So of the plans near enough the one with
 * the time nearest to that and the most entries; exact ones first. 0 = there is none. */
static uint32_t nf_dense(uint32_t f, struct ne_wave *w)
{
    const uint32_t far = NF_FAR / f, lim = far < NF_FAR_K ? far : NF_FAR_K, aim = f < NF_DENSE_LOW ? NF_DENSE_SHORT : NF_DENSE;

    for (float near = 0.001f; near < NF_WAIT_NEAR; near = near < 0.1f ? 0.1f : 2.0f * near) {
        uint32_t best = 0xFFFFU;

        for (uint32_t n = NE_BATCH; n >= NF_N_MIN; n -= 4U) {
            const uint32_t a0 = (uint32_t)(NE_CLOCK / ((float)n * (float)f));

            for (uint32_t q = a0 / (aim + NF_DENSE_OFF); q <= a0 / (aim - NF_DENSE_OFF) + 1U; q++)
                for (uint32_t a = q ? a0 / q * q : 1U, end = a + q; q && a <= end; a += q) {
                    const uint32_t t = n * a, many = ne_dense(f, a), s = many ? a / many : 0U;
                    const float d = NE_CLOCK / (float)t - (float)f;
                    const uint32_t off = s < aim ? aim - s : s - aim;

                    if (!many || (d < 0.0f ? -d : d) > near)
                        continue;
                    for (uint32_t m = FP_NMAX; m >= NF_DENSE_FEW && off + (FP_NMAX - m) / 8U < best; m--)
                        if (t % m == 0U && nf_first(NE_SHIFTS * n * many, 1, m, lim) == lim) {
                            best = off + (FP_NMAX - m) / 8U;
                            *w = (struct ne_wave){ f, a, 1, 0, (uint8_t)n, 1, (uint16_t)m & 0x3FFFU, 2 };
                        }
                }
        }
        if (best != 0xFFFFU)
            return 1;
    }
    return 0;
}

/* ne_wave - the plan of a frequency word, worked out once per frequency. */
const struct ne_wave *ne_wave(uint32_t word)
{
    struct ne_wave *const w = NE_WAVE;
    const uint32_t f = word < 20U ? 20U : word > F_MAX_HZ ? F_MAX_HZ : word;

    if (word && w->f == word)
        return w;
    if (f <= NF_DENSE_HZ && !(NE->opt & NE_O_CLOSE) && nf_dense(f, w)) {
        w->f = word;
        return w;
    }
    if (f <= (uint32_t)NE_SPIKE_HZ && !(NE->opt & NE_O_CLOSE))
        for (float near = NF_NEAR; near <= NF_WAIT_NEAR; near += NF_NEAR)
            if (nf_wait(f, near, w)) {
                w->f = word;
                return w;
            }
    *w = nf_fixed[5];                   /* (never left so: every whole Hz has a plan, tests/eng_wave.py) */
    for (uint32_t j = 0;; j++) {
        if (j == sizeof nf_fixed / sizeof nf_fixed[0]) {
            nf_search(f, w);
            break;
        }
        if (nf_fixed[j].f == f) {
            *w = nf_fixed[j];
            break;
        }
    }
    w->f = word;
    return w;
}
