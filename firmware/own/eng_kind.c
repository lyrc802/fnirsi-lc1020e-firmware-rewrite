/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_kind.c - Func AUTO: resistor, capacitor or coil? From the reading Z = R + jX alone:
 *
 *   X is the part of Z that stores energy instead of using it up: below 0 a capacitor, above 0 a coil, next to nothing a
 *   resistor. The clips and the empty socket store a little too, whatever Short and Open have left of it: a small coil in
 *   line with the part and a small capacitor across it. That much of X says nothing about the part and is taken off first.
 *   Is more than a NA_SHARE-th of |Z| left, then the part is what its sign says.
 *
 * One reading decides after a change of the settings; from then on another kind counts once two readings in a row say so. */
#include "eng.h"
#ifndef NE_HOST
#pragma GCC optimize ("Os")             /* a few times a second: small counts, not fast */
#endif

#define NA_SHARE        6.0f            /* about 10 degrees away from a pure resistor */
#define NA_OHM          1e-3f           /* what may be left after Short: ohm, */
#define NA_HENRY        3e-7f           /*   coil of the clips */
#define NA_FARAD        3e-13f          /* and after Open: capacitor across the part */
#define NA_NONE         1e9f            /* |Z| from here on: nothing in, or an overload (published as 1e10) */

#ifdef NE_HOST
#define NA_HOLE
#else
#define NA_HOLE         __attribute__((noinline, section(".text.own.kind")))     /* stands in a code hole (link_units.ld) */
#endif

enum { NA_R = 1, NA_C, NA_L };          /* MF_AUTO; 0 = not decided since the last change of a setting (nm_begin) */

NA_HOLE uint32_t ne_kind(float z, float x, float hz)
{
    const float clips = NA_OHM + 6.2831853f * hz * (NA_HENRY + z * z * NA_FARAD);
    const float a = x < 0.0f ? -x : x;

    return NA_SHARE * (a - clips) <= z ? NA_R : x < 0.0f ? NA_C : NA_L;
}

#ifndef NE_HOST
extern const uint32_t d_0803d2fc[], d_0803d3d4[], d_0803d584[];         /* the pictures R, C, L (src/rodata_02.s) */
void fn_08021c14(uint32_t obj, const void *pic);                        /* the picture of an object */

/* ne_auto - src/ui_44.s 0x0800F874, at every update of the readings while Func is AUTO: the kind into MF_AUTO, and when it is
 * another one its picture, its main row and its second value (R angle, C D, L Q; not one the user is just picking). */
NA_HOLE void ne_auto(void)
{
    static const uint32_t *const pic[3] = { d_0803d2fc, d_0803d3d4, d_0803d584 };
    static const uint8_t second[3] = { 4, 2, 3 };
    struct ne_eng *e = NE;
    const uint32_t was = NE_W(OWN_FUNC + MF_AUTO), n = NE_W(OWN_MEAS + 0x2CU);  /* n: the readings counted (NM_MO_SEQ) */
    const float z = NE_F(V_Z);
    uint32_t k = z < NA_NONE ? ne_kind(z, NE_F(V_X), e->hz) : was ? was : NA_R;

    if (!was || k == was)
        e->kind = 0;
    else {
        if (e->kind != k) {
            e->kind = k;
            e->kindn = n;
        }
        if (e->kindn == n)
            k = was;                    /* the first reading that says so */
    }
    NE_W(OWN_FUNC + MF_AUTO) = k;
    if (k == was && NE_B(V_MAIN_ROW) == k)
        return;
    fn_08021c14(NE_W(0x200001E8U), pic[k - 1U]);
    NE_B(V_MAIN_ROW) = (uint8_t)k;
    if (!NE_W(OWN_FUNC + MF_SECPICK))
        NE_W(V_SECONDARY) = second[k - 1U];
}
#endif
