/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_out.c - the new measurement engine, output (engine-plan.md E5b): the old engine still ranges, holds,
 * corrects and publishes; with the option NE_O_READ the V / I it publishes is the new engine's.
 *
 *   PREC    the window (ne_core_est) with its standard error; before it is ready the last 0.3 s
 *   FAST    the last 0.3 s (ne_core_fast)
 * The old engine's own value stays whenever the new one has none for exactly these settings and this part,
 * and always for the calibration (speed 0, a locked cell, a calibration running, any screen but 1 and 2).
 * The raw record of the calibration is taken before this and stays the old engine's.
 */
#include "eng.h"

#define NO_WANDER       20e-6f          /* what every reading may wander besides its scatter (E4: 20 ppm in quadrature) */
#define NO_OLD_MS       300U            /* the last frame must be younger: the engine rests, or every slice is clipped */
#define NO_FRAME_MS     100U
#define NO_TRUST_MS     1000U           /* so long after a part change that only the old engine has seen, the window is
                                         * believed all the same: ten frames have agreed with it */

/* ne_part - notes when the old engine counts a part change. */
void ne_part(void)
{
    struct ne_eng *e = NE;
    const uint32_t n = NE_WORD(OWN_FUNC + MF_PCHG);

    if (e->magic != NE_MAGIC || n == e->parts)
        return;
    e->parts = n;
    e->tpart = NE_TICK;
}

/* ne_log - see eng.h. */
void ne_log(void)
{
    struct ne_eng *e = NE;
    const uint32_t w = NE_W(OWN_FUNC + MF_PSEQ), screen = NE_WORD(V_SCREEN), n = NE_W(NE_LOG);
    uint32_t at;

    if (e->magic != NE_MAGIC || !e->log)
        return;
    if (NE_WORD(V_CAL_RUN) || NE_W(OWN_AMP + AM_ST) || (screen != 1U && screen != 2U)) {
        e->log = 0;
        return;
    }
    if (w == e->lseq || n >= NE_LOGS)
        return;
    e->lseq = w;
    at = NE_LOG + 16U * (n + 1U);
    NE_W(at) = NE_TICK;
    NE_W(at + 4U) = NE_W(V_Z);
    NE_W(at + 8U) = NE_W(V_THETA);
    NE_W(at + 12U) = e->core.wn | (e->core.parts & 0xFFU) << 16 | (uint32_t)e->core.codes << 24;
    NE_W(NE_LOG) = n + 1U;
}

/* no_fits - the frames are of these very settings, and fresh. */
static int no_fits(const struct ne_eng *e, float k)
{
    const struct ne_core *c = &e->core;
    const uint32_t codes = NE_CODES, screen = NE_WORD(V_SCREEN);

    return e->magic == NE_MAGIC && (e->opt & NE_O_READ) && e->k &&
           !NE_WORD(V_CAL_RUN) && NE_WORD(V_SPEED) && !NE_WORD(OWN_OCAL + OCS_LOCK) && (screen == 1U || screen == 2U) &&
           c->nl && c->state == (uint16_t)e->state && NE_TICK - c->last[c->nl - 1U].tick < NO_OLD_MS &&
           codes == e->w_codes && NE_WORD(V_LEVEL) == e->w_level && NE_WORD(V_BIAS) == e->w_bias &&
           c->hz == own_fact(NE_WORD(V_FREQ)) && __builtin_fabsf(k - c->k) < 1e-3f * c->k;
}

/* no_after - what began at tick t holds nothing of the part before the last change. */
static int no_after(const struct ne_eng *e, uint32_t t)
{
    return NE_TICK - e->tpart >= NO_TRUST_MS || (int32_t)(t - e->tpart) >= 0;
}

/* ne_reading - q = V / I of the old engine's window, k = its K; returns the V / I to publish. */
struct ne_cf ne_reading(struct ne_cf q, float k)
{
    struct ne_eng *e = NE;
    struct ne_core *c = &e->core;
    struct ne_cf z, se;

    e->from = NE_BY_OLD;
    ne_part();
    ne_core_run();
    if (!no_fits(e, k))
        return q;
    if (NE_WORD(V_SPEED) == SPEED_PREC && no_after(e, c->t0) && ne_core_est(c, &z, &se)) {
        e->from = NE_BY_EST;
        e->se.r = __builtin_sqrtf(se.r * se.r + NO_WANDER * NO_WANDER);
        e->se.i = __builtin_sqrtf(se.i * se.i + NO_WANDER * NO_WANDER);
    } else if (c->nl >= 3U && (!c->ready || c->since >= 3U) && no_after(e, c->last[c->nl - 3U].tick - NO_FRAME_MS) &&
               ne_core_fast(c, 3, &z))
        e->from = NE_BY_FAST;
    else
        return q;
    return (struct ne_cf){ z.r / k, z.i / k };
}

/* ne_error - the display's digits follow the window's own error; else what prec_se has put there stays. */
void ne_error(void)
{
    const struct ne_eng *e = NE;

    if (e->from != NE_BY_EST)
        return;
    NE_FLOAT(OWN_PREC + PR_SER) = e->se.r;
    NE_FLOAT(OWN_ENG + EN_SEP) = e->se.i;
}
