/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng.h - the new measurement engine: its state, shared by own/eng_*.c.
 * Written from notes engine-plan.md / engine-spec.md, not from meas.s. Built only by `make eng`.
 *
 * No .data, no .bss (the link refuses them): all state is the one struct at NE_RAM (own.inc), 12 KiB
 * taken from the end of the GUI heap, zero after every start. No double, no libc. Functions: ne_*.
 */
#ifndef ENG_H
#define ENG_H

#include <stdint.h>
#include "own_inc.h"

#define NE_BATCH        128U            /* samples of one half buffer = one batch, k whole periods */
#define NE_SLICES       128U            /* slices kept, about 10 ms each (a power of two) */
#define NE_BURST        256U            /* single batches a burst holds */

/* ne_slice.flags */
#define NE_F_CLIP       0x01U           /* a sample of V or I at a rail */
#define NE_F_LOST       0x02U           /* a batch was missed inside the slice */
#define NE_F_BIAS       0x04U           /* the DC offset is on */

/* batches of one state added up, about 10 ms */
struct ne_slice {
    float    vr, vi, ir, ii;            /* the bin of V and I, mean over the batches, counts */
    float    vdc, idc;                  /* DC, counts */
    float    vn, in;                    /* power outside the bin and DC, counts^2 */
    uint16_t vmin, vmax, imin, imax, amin, amax;    /* extremes; a = ADC3 */
    uint32_t tick;                      /* ms, at its end */
    uint16_t state;                     /* ne_eng.state it belongs to (its low 16 bits) */
    uint8_t  n;                         /* batches in it */
    uint8_t  flags;
    float    hz;                        /* what it was taken with: the frequency made, */
    uint16_t level;                     /*   the level word in 0.1 mV, */
    uint8_t  codes;                     /*   c5 | c6 << 3 | c8 << 6, */
    uint8_t  k;                         /*   periods in a batch */
};

/* what one channel adds up over a slice (exact: whole numbers) */
struct ne_acc {
    int64_t  c, s;                      /* sum of x cos, x sin (table: 32767 = 1) */
    int64_t  p;                         /* 128^2 x the power outside the bin and DC, summed over the batches */
    uint32_t sum;                       /* sum of x */
    uint16_t min, max;
};

struct ne_eng {
    uint32_t magic;                     /* NE_MAGIC once ne_init has run */
    uint32_t state;                     /* raised by every setting or gain change */
    uint32_t k;                         /* periods in a batch; 0 = the timers do not fit the plan, idle */
    float    hz;                        /* the frequency made */
    uint32_t head;                      /* slices written since the start; the next goes to head % NE_SLICES */
    uint32_t batches;                   /* batches used since the start */
    uint32_t lost;                      /* times a batch was missed or overwritten while read */
    uint16_t fm, fs;                    /* a frame of 0.1 s = fm batches = fs slices, any fs slices in a row */
    uint16_t ph;                        /* where the slice being filled stands (0..fm - 1) */
    uint16_t skip;                      /* batches still to drop after a change */
    uint16_t n;                         /* batches in the slice being filled */
    uint16_t late;                      /* most samples that came in from the end of a half to the end of its processing;
                                         * since the last slices went over USB */
    uint32_t flags;                     /* of the slice being filled */
    uint32_t w_codes, w_level, w_bias;  /* the settings the last batch was taken with */
    uint16_t amin, amax;                /* ADC3 */
    struct ne_acc v, i;                 /* the slice being filled */
    int16_t  tab[NE_BATCH + 32U] __attribute__((aligned(4)));   /* sine of k periods; cosine from 32 / k on */
    struct ne_slice ring[NE_SLICES];
    uint32_t again;                     /* tick at which the generator starts again, 0 = not asked (ne_step) */
    /* a burst: batches one by one, without a gap and of one state (it starts over until it has that) */
    uint32_t bn, bw;                    /* batches in it, batches wanted (bn = bw: done) */
    float    bhz;                       /* its frequency; */
    uint32_t bk;                        /* its k */
    int32_t  burst[NE_BURST][4];        /* the sums V cos, V sin, I cos, I sin / 4 */
};

#define NE_MAGIC        0x31454E45U     /* "ENE1" */

_Static_assert(sizeof(struct ne_slice) == 60, "ne_slice: a hole in the layout");
_Static_assert(sizeof(struct ne_eng) <= NE_RAM_SIZE, "the engine's state does not fit NE_RAM");

/* settle times after a change, ms (the defaults of ocal_settle: engine-spec.md 4) */
#define NE_MS_SET       26U             /* restart, frequency, level, offset */
#define NE_MS_CODES     5U              /* a gain or range code */

#ifdef NE_HOST                          /* on the Mac: the tests own the memory */
#define NE              (&ne_host)
#include "eng_host.h"                   /* the registers and the four DSP instructions */
#else
#define NE              ((struct ne_eng *)NE_RAM)
#define REG(a)          (*(volatile uint32_t *)(a))
#define NE_WORD(a)      REG(a)
#define NE_TICK         REG(0x20000480U)                /* ms, steps of 10 */
void meas_restart_dac(void);            /* meas.s: generator and capture start again */
#endif

void ne_init(void);
float ne_plan(float hz, uint32_t k);    /* the length of a batch, s */
void ne_arm(uint32_t k, uint32_t p);    /* meas.s cap_setup: the capture starts again */
void ne_change(uint32_t ms);            /* a setting or a gain is about to change */
void ne_irq(void);                      /* DMA2 channel 5, half and full (src/vectors.s) */
int ne_get(uint32_t seq, struct ne_slice *out);     /* 1 = copied, 0 = not there yet, -1 = already gone */
void ne_run(uint32_t on);               /* 0: the interrupt stays off, 1: on again */
void ne_step(void);                     /* ctl.s, once per main-loop pass */
void ne_burst(uint32_t n);              /* record the next n batches one by one */
uint64_t ne_cmd(const uint8_t *req, uint32_t len, uint8_t *out);    /* the USB command C_ENG: status | bytes << 32 */

#endif
