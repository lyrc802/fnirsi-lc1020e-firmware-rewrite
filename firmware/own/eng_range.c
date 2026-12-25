/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_range.c - RANGE as on a multimeter: a step means "up to this value" (owner 2026-12-23), not the meter's own
 * resistor. The meter ranges by itself inside every step (V_RANGE 0): a step by hand only decides what is too large (OL).
 *
 *   R, Z              RANGE picks a step (ne_range_key); in AUTO the field shows the step the reading falls in
 *   L                 the items of view.s vl_l are the steps, each with its frequency
 *   C                 RANGE picks the part type, no steps (owner 2026-12-25)
 *   Func AUTO         RANGE does nothing before a part is found; the field as before while it looks at a capacitor
 *
 * A part up to NR_OVER above a step still belongs to it (a 1 k resistor of 1.05 k is a 1 k). */
#include "eng.h"

#define V_RES_R         0x200050B8U     /* the published R, ohm (view.s) */
#define NR_OVER         1.1f
#define NR_BACK         0.97f           /* AUTO: down a step only so far below its lower end, so the field does not flicker */
#define NR_STEP         NE_W(OWN_ENG + EN_STEP)         /* the step by hand, 1 = the smallest; 0 none */
#define NR_KIND         NE_W(OWN_ENG + EN_STEPK)        /* what it was picked for */
#define NR_LAST         NE_W(OWN_ENG + EN_STEPA)        /* AUTO: the step shown last */

enum { NR_R, NR_L };

static const struct {
    float       first;                  /* the smallest step (ohm, uH as published), each next one is 10 x that */
    uint32_t    n;                      /* steps, the last one open-ended */
    const char *name[9];
} nr_tab[2] = {
    { 1.0f, 9, { "1\xCE\xA9", "10\xCE\xA9", "100\xCE\xA9", "1K\xCE\xA9", "10K\xCE\xA9", "100K\xCE\xA9", "1M\xCE\xA9", "10M\xCE\xA9", "10M\xCE\xA9+" } },
    { 10.0f, 8, { "10uH", "100uH", "1mH", "10mH", "100mH", "1H", "10H", "10H+" } },
};

static uint32_t nr_class(void)
{
    const uint32_t f = NE_W(V_FUNC);

    return f ? f : NE_W(OWN_FUNC + MF_AUTO);
}

static uint32_t nr_kind(void)
{
    return nr_class() == 3U ? NR_L : NR_R;
}

static float nr_value(uint32_t kind)
{
    const float v = NE_F(kind == NR_L ? V_L : NE_W(V_FUNC) == 4U ? V_Z : V_RES_R);

    if (nr_class() == 2U)
        return -1.0f;                   /* a capacitor: no number */
    return kind == NR_R && v < 0.0f ? -v : v;
}

/* nr_top - the largest value of step i (0 = the smallest). */
static float nr_top(uint32_t kind, uint32_t i)
{
    float t = nr_tab[kind].first * NR_OVER;

    while (i--)
        t *= 10.0f;
    return t;
}

static uint32_t nr_step(uint32_t kind, float v)
{
    uint32_t i = 0;

    while (i < nr_tab[kind].n - 1U && v > nr_top(kind, i))
        i++;
    return i;
}

/* nr_hand - a step picked by hand is in force. */
static int nr_hand(uint32_t kind)
{
    return NE_W(OWN_MAN) && NR_STEP && NR_STEP <= nr_tab[kind].n && NR_KIND == kind && !NE_W(V_RANGE);
}

/* ne_range_text - rlbl.s: the text of the RANGE field when no list item gives it. */
const char *ne_range_text(void)
{
    const uint32_t kind = nr_kind();
    const float v = nr_value(kind);
    uint32_t i, last = NR_LAST;

    if (!NE_W(OWN_MAN))
        NR_STEP = 0;
    if (nr_hand(kind))
        return nr_tab[kind].name[NR_STEP - 1U];
    if (last >= nr_tab[kind].n)
        last = 0;
    i = v >= 0.0f ? nr_step(kind, v) : last;            /* (no number: as before) */
    if (i + 1U == last && v > nr_top(kind, i) * NR_BACK)
        i = last;
    NR_LAST = i;
    return nr_tab[kind].name[i];
}

/* ne_range_key - view.s vw_rnext: RANGE by hand, d = +1 / -1: first the step of the reading, then the next / previous one
 * (around). Returns 1 when a range resistor was forced: the measurement has to start again. */
uint32_t ne_range_key(int32_t d)
{
    const uint32_t kind = nr_kind(), n = nr_tab[kind].n, forced = NE_W(V_RANGE);

    if (nr_hand(kind))
        NR_STEP = (NR_STEP - 1U + n + (uint32_t)d) % n + 1U;
    else
        NR_STEP = nr_step(kind, nr_value(kind)) + 1U;
    NR_KIND = kind;
    NE_W(V_RANGE) = 0;
    return forced != 0U;
}

/* ne_range_item - view.s vw_step: an L item picked by hand (0: AUTO or another list). */
void ne_range_item(uint32_t item)
{
    NR_STEP = item;
    NR_KIND = NR_L;
}

/* ne_range_over - fmt.s row_ol_word: the main reading is above the step picked by hand. */
uint32_t ne_range_over(void)
{
    const uint32_t kind = nr_kind();

    return nr_hand(kind) && NR_STEP < nr_tab[kind].n && nr_value(kind) > nr_top(kind, NR_STEP - 1U);
}
