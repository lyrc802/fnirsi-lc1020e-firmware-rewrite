/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng.h - the new measurement engine: its state, shared by own/eng_*.c.
 * Written from notes engine-plan.md / engine-spec.md, not from meas.s. Built only by `make eng`.
 *
 * No .data, no .bss (the link refuses them): all state is the one struct at NE_RAM (own.inc), 8 KiB
 * taken from the end of the GUI heap, zero after every start. No double, no libc. Functions: ne_*.
 */
#ifndef ENG_H
#define ENG_H

#include <stdint.h>
#include "own_inc.h"

#define NE_BATCH        128U            /* samples of one half buffer = one batch, k whole periods */
#define NE_SLICES       128U            /* slices kept, about 10 ms each (a power of two) */

/* ne_slice.flags */
#define NE_F_CLIP       0x01U           /* a sample of V or I at a rail */
#define NE_F_LOST       0x02U           /* a batch was missed inside the slice */

/* batches of one state added up, about 10 ms */
struct ne_slice {
    float    vr, vi, ir, ii;            /* the bin of V and I, mean over the batches, counts */
    float    vdc, idc;                  /* DC, counts */
    float    vn, in;                    /* power outside the bin and DC, counts^2 */
    uint16_t vmin, vmax, imin, imax, amin, amax;    /* extremes; a = ADC3 */
    uint32_t tick;                      /* ms, at its end */
    uint16_t state;                     /* ne_eng.state it belongs to */
    uint8_t  n;                         /* batches in it */
    uint8_t  flags;
};

struct ne_eng {
    uint32_t magic;                     /* NE_MAGIC once ne_init has run */
    uint32_t state;                     /* raised by every setting or gain change */
    uint32_t k;                         /* periods in a batch */
    float    hz;                        /* the frequency made */
    uint32_t head;                      /* slices written since the start; the next goes to head % NE_SLICES */
    struct ne_slice ring[NE_SLICES];
};

#define NE_MAGIC        0x31454E45U     /* "ENE1" */

_Static_assert(sizeof(struct ne_slice) == 52, "ne_slice: a hole in the layout");
_Static_assert(sizeof(struct ne_eng) <= NE_RAM_SIZE, "the engine's state does not fit NE_RAM");

#ifdef NE_HOST                          /* on the Mac: the tests own the memory */
extern struct ne_eng ne_host;
#define NE              (&ne_host)
#else
#define NE              ((struct ne_eng *)NE_RAM)
#endif

void ne_init(void);
float ne_plan(float hz, uint32_t k);

#endif
