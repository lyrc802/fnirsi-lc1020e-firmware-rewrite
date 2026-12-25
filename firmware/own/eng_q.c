/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_q.c - a high Q on the display (owner 2026-12-25): Q = 1 / D of a good capacitor hangs on an angle so near 90 degrees that the meter
 * knows it only to within NQ. Up to 10 % of doubt: the number. More: ">" and the least Q can be, 1 / (D + doubt), two digits, rounded down.
 *
 * The doubt (radians = D): how far the angle of one resistor differs between the meter's cells and drives, 95 % of the points of a full
 * calibration (notes measuring/14, q_floor.py); twice the scatter of this reading; 1 mohm of contact; 0.01 pF of the leads' own loss. */
#include "eng.h"

#define NQ_CONTACT      1e-3f           /* ohm */
#define NQ_LEADS        6.3e-14f        /* 2 pi x 0.01 pF */

static const struct { float f, u; } nq_tab[] = {
    { 20, 330e-6f }, { 100, 190e-6f }, { 1e3f, 90e-6f }, { 1e4f, 1100e-6f }, { 3e4f, 3000e-6f }, { 7e4f, 4600e-6f }, { 1e5f, 1400e-6f },
};

static float nq_doubt(void)
{
    const float f = (float)NE_W(V_FREQ), z = NE_F(V_Z);
    uint32_t i = 1;
    float u;

    while (i < sizeof nq_tab / sizeof *nq_tab - 1U && f > nq_tab[i].f)
        i++;
    u = nq_tab[i - 1].u + (nq_tab[i].u - nq_tab[i - 1].u) * (f - nq_tab[i - 1].f) / (nq_tab[i].f - nq_tab[i - 1].f);
    if (ne_tab_own() != 2U) {                           /* no fit of the seven resistors: delays from the factory table and the clips */
        const float t = 1.6e-7f * f;

        u *= 3.0f;
        u = u > t ? u : t;
    }
    return u + 2.0f * NE_F(OWN_ENG + EN_SEP) + NQ_CONTACT / z + NQ_LEADS * f * z;
}

/* ne_q_text - fmt.s fmt_core: 1 = text (8 bytes) is the floor, 0 = Q as a number (or OL, as the caller has it). */
uint32_t ne_q_text(char *text, float q)
{
    const float d = 1.0f / q, u = nq_doubt();
    uint32_t n, m = 1, k = 1;

    if (!(u > 0.0f && d < 10.0f * u && d > -2.0f * u))  /* (a bit past 90 degrees is a perfect one) */
        return 0;
    n = (uint32_t)(1.0f / ((d > 0.0f ? d : 0.0f) + u));
    while (n / m >= 100U)
        m *= 10U;
    n = n / m * m;
    for (m = 1; n / m >= 10U; m *= 10U)
        ;
    text[0] = '>';
    for (; m; m /= 10U)
        text[k++] = (char)('0' + n / m % 10U);
    while (k < 8U)
        text[k++] = 0;
    return 1;
}
