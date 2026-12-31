/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_cont.c - the continuity tester: hold FUNC (or LEFT) and press RIGHT on the measuring screen, the same or any other key ends it.
 * Func R, 1 kHz, no offset, 0.1 V, the gains held in range 100 ohm: a contact has some 1000 counts of current, open leads none.
 * Judged from every slice (some 10 ms) as measured, not from the reading on the screen, which comes later: below CT_ON it beeps
 * for as long as the contact lasts, the light is green. The name at the top left is CONT (view.s vw_mode_text). What was set before comes back at its end. */
#include "eng.h"
#ifndef NE_HOST
#pragma GCC optimize ("Os")

#define CT_ON           10.0f           /* ohm: closed below, */
#define CT_OFF          15.0f           /*   open again above */
#define CT_WIRE         0.5f            /* ohm: from here up it must be a resistance, not a large capacitor */
#define CT_I_MIN        60.0f           /* counts: less current is no contact (10 ohm: some 960) */
#define CT_OPEN_N       3U              /* so many slices in a row before it counts as open: a scratching probe */
#define CT_GAINS        (3U | 3U << 8 | LOCK_ON)        /* V gain 3, I gain 3, range 100 ohm */
#define CT_KEYS         0x210U          /* FUNC, LEFT: one of them held */
#define CT_RIGHT        4U
#define CT_POWER        1U
#define CT_HOLD_MS      60U             /* the tone goes on so long after the last word from here */

struct ct {
    uint32_t on, eat;                   /* 1 = it runs; 1 = the keys are not let through until all are up */
    uint32_t closed, open, seq;         /* open: slices in a row; seq: the next slice */
    uint32_t was[9];                    /* ct_word */
};
#define CT              ((struct ct *)OWN_CONT)
_Static_assert(sizeof(struct ct) <= CONT_SIZE, "own.inc CONT_SIZE");

void ds_func(uint32_t func);                    /* dset.s */
void fn_0800da6c(void);                         /* the fields of the bottom bar drawn again */
uint32_t vw_msnap(uint32_t take);               /* view.s */
void own_beep_ms(uint32_t n, uint32_t ms);      /* cmp.s */
void own_ct_light(uint32_t ms);
void meas_restart_dac(void);

static const uint32_t ct_word[9] = { V_FUNC, V_FREQ, V_LEVEL, V_BIAS, V_RANGE, CT_VSEC, CT_VFIND, CT_MNON, OWN_LVL + LV_SET };

/* ct_set - the settings w; those of view.s last: a new Func clears them, and none of it counts as changed by hand. */
static void ct_set(const uint32_t *w)
{
    for (uint32_t j = 1; j < 5U; j++)
        NE_W(ct_word[j]) = w[j];
    NE_W(OWN_LVL + LV_SET) = w[8];              /* the level set, V_LEVEL is the one in force (view.s lvl_apply) */
    NE_W(OWN_LVL + LV_EFF) = w[2];
    NE_W(CT_VSEC) = w[5];
    ds_func(w[0]);
    fn_0800da6c();
    vw_msnap(1);
    NE_W(CT_VFIND) = w[6];
    NE_W(CT_MNON) = w[7];
}

/* ct_off - it ends, all as before (also before a power-off saves the settings: ctl.s own_off_save). */
void ct_off(void)
{
    struct ct *c = CT;

    if (!c->on)
        return;
    c->on = 0;
    NE_W(OWN_GC + GC_LOCK) = 0;
    NE_W(OWN_GC + GC_DAMP) = 0;
    ct_set(c->was);
    meas_restart_dac();
}

/* ct_free - 1 = nothing else goes on. */
static int ct_free(void)
{
    return NE_W(V_SCREEN) == 1U && !NE_W(V_CAL_RUN) && !NE_W(OWN_AMP + AM_ST) && !NE_W(OWN_AUI);
}

static void ct_begin(void)
{
    static const uint32_t set[9] = { 1, 1000, 0x3DCCCCCDU, 0, 0, 0, 0, 0, 0x3DCCCCCDU };     /* R, 1 kHz, 0.1 V */
    struct ct *c = CT;

    for (uint32_t j = 0; j < 9U; j++)
        c->was[j] = NE_W(ct_word[j]);
    c->on = 1;
    c->closed = 0;
    c->open = 0;
    NE_W(OWN_GC + GC_LOCK) = CT_GAINS;
    NE_W(OWN_GC + GC_DAMP) = set[2];
    ct_set(set);
    meas_restart_dac();
    c->seq = NE->head;
}

/* ct_keys - before key_step (ctl.s): the two keys together, and any key while it runs. */
void ct_keys(void)
{
    struct ct *c = CT;
    const uint32_t down = NE_H(V_KEYS_DOWN), code = NE_H(V_KEY_CODE), mask = NE_H(V_KEY_CODE + 2U);

    if (!c->eat) {
        const int both = down & CT_KEYS && (down & CT_RIGHT || (code && mask == CT_RIGHT));

        if (!c->on && !(both && ct_free() && !NE_W(CT_VWIN)))
            return;
        if (c->on && !both && !code)
            return;
        if (c->on)
            ct_off();
        else
            ct_begin();
        if (mask == CT_POWER && code)
            return;                     /* the power key does its own */
        own_beep_ms(1, 50);
        c->eat = 1;
    }
    NE_H(V_KEY_CODE) = 0;               /* the holding, the letting go */
    if (!down)
        c->eat = 0;
}

/* ct_step - once per main-loop pass, before own_cmp_step (which ends the tone and the light when nothing comes any more). */
void ct_step(void)
{
    struct ct *c = CT;
    struct ne_slice s;
    int r;

    if (!c->on)
        return;
    if (!ct_free()) {
        ct_off();
        return;
    }
    NE_W(OWN_GC + GC_LOCK) = CT_GAINS;
    while ((r = ne_get(c->seq, &s)) != 0) {
        float i, z, re, im;

        if (r < 0) {
            c->seq = NE->head - 4U;
            continue;
        }
        c->seq++;
        if (s.codes != (3U | 3U << 3) || s.flags & NE_F_LOST || !s.n)
            continue;
        i = __builtin_sqrtf(s.ir * s.ir + s.ii * s.ii);
        z = ne_factor(s.codes) * __builtin_sqrtf(s.vr * s.vr + s.vi * s.vi);
        re = s.vr * s.ir + s.vi * s.ii;                 /* V x I turned back: the angle of Z */
        im = s.vi * s.ir - s.vr * s.ii;
        if (i > CT_I_MIN && z < (c->closed ? CT_OFF : CT_ON) * i && (z < CT_WIRE * i || __builtin_fabsf(im) < __builtin_fabsf(re))) {
            c->closed = 1;
            c->open = 0;
        } else if (++c->open >= CT_OPEN_N)
            c->closed = 0;
    }
    if (c->closed)
        own_ct_light(CT_HOLD_MS);
}
#endif
