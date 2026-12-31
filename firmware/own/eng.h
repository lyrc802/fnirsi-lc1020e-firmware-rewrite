/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng.h - the measurement engine: its state, shared by own/eng_*.c.
 * Written from notes engine-plan.md / engine-spec.md, not from meas.s.
 *
 * No .data, no .bss (the link refuses them): all state is the one struct at NE_RAM (own.inc), 12 KiB
 * taken from the end of the GUI heap, zero after every start. No double, no libc. Functions: ne_*.
 */
#ifndef ENG_H
#define ENG_H

#include <stdint.h>
#include "own_inc.h"

#define NE_BATCH        128U            /* samples of one half buffer = one batch = k whole periods, at most (ne_eng.nb) */
#define NE_CLOCK        144e6f          /* Hz: what generator and capture count (TIM8, TIM1) */
#define NE_SAMPLE_MIN   225U            /* ticks of it a sample at least, as at 100 kHz: 640 kS/s */
#define NE_SLICES       90U             /* slices kept, about 10 ms each */
#define NE_KEEP         600U            /* frames in the estimate at most: 60 s */
#define NE_LAST         9U              /* the last frames, whole */
#define NE_HIST         60U             /* steps from frame to frame that tell the scatter */
#define NE_SPIKE        4               /* a batch with this many times the usual noise power is not used, */
#define NE_HALF_N()     (0.5f * (float)NE->nb)          /* the bin of one batch has 1 / so many of the noise power of a sample */
#define NE_QUIET(n)     ((int32_t)((n) * (n) / 12U))    /*   the usual at least the noise of the converter's steps, 1/12 count^2 x n^2; */
#define NE_SPIKE_HZ     9000.0f         /*   above so many Hz: below, mains hum is in every batch */
#define NE_SIGMA        6.0f            /* a sample this far off the sine is left out (mains spikes, 120 a second), at every frequency; */
#define NE_SIGMA_MIN    8.0f            /*   but not under so many counts: there steps of the generator show */
#define NE_OUT_MAX      16U             /*   and not more in a batch: then it is no spike */
#define NE_ROOM         100             /* a sine that comes this near to a rail is clipped, that is no spike either */

/* ne_eng.opt: what the USB command 5 switches, to compare on one clip-on */
#define NE_O_TWO        0x01U           /* every other round of the shifts half a shift later: two rounds together = 32 moments (trial, 29 Dec 2026) */
#define NE_O_SPIKES     0x02U           /* batches with a spike are used */
#define NE_O_UNITS      0x08U           /* the generator's table rounded differently from round to round of the shifts (ne_units, up to NE_UNITS_HZ); on once the meter runs */
#define NE_O_CLOSE      0x04U           /* conversions close together up to 9 kHz, and odd samples left out with a capacitor too: as up to 1.02.89 (nf_wait) */
#define NE_O_RAW        0x10U           /* no sample is left out */
#define NE_O_OLDCLIPS   0x80U           /* readings and fits with the old Short / Open (ne_clip_zy) */
#define NE_O_EVEN       0x8000U         /* conversions 2.083 us apart at every frequency (nf_even; owner, 29 Dec 2026) */
#define NF_STAIRS       590U            /*   its entries a period at least, up to 2.3 kHz; a capacitor's bumps are reckoned with them (nm_peak); */
#define NF_STAIRS_HZ    1350000U        /*   from there on so many / the frequency */
#define NE_O_FINE       0x7F00U         /* not 0: nf_dense up to so many hundred Hz, 4 conversions a stair down to 1.04 us apart (trial, 28 Dec 2026) */
#define NE_O_FINE_1     0x0100U
#define NE_O_START      (NE_O_UNITS | NE_O_EVEN)        /* once the meter runs */
#define NE_O_STILL      0x40U           /* the moment of sampling stays (struct ne_shift) */
#define NE_O_PLAIN      0x20U           /* 128 samples a period at low frequencies, none averaged (ne_many) */
#define NE_ONE          1024.0f         /* the weight of the first batch after a change */

/* At a multiple of the mains frequency hum cannot be told from the signal, and 1 Hz beside it averaging needs seconds for that. So
 * the signal is turned round there (its table) in the middle of every slice and counted the other way: it stays, hum goes
 * (+ - | - + | + -: hum drifting along goes too). */
#define NE_MAINS50()    (NE_WORD(V_SBEEP) & SB_MAINS50)         /* the Mains setting: 50 Hz, else 60 */
#define NE_TURN_HZ      500.0f          /* up to here; from here on each batch counts by 1 / its noise power (ne_weigh): below, the hum cancels only if all count the same */
#define NE_TURN_NEAR    1.5f            /* Hz from the multiple: 2 off both ways are alike, 3 .. 4 off the turns themselves beat with the hum */
#define NE_TURN_S       0.05f           /* s between two turns that count, and what is dropped after one */
#define NE_TURN_SET     0.025f

/* how a frequency is made and sampled (eng_freq.c); kept at OWN_FUNC + MF_FPF, meas.s own_fact reads it there */
struct ne_wave {
    uint32_t f;                         /* the frequency word it is for, 0 = none */
    uint32_t a : 17, per : 6;           /* ticks from sample to sample; periods in the generator's table */
    int32_t  d : 9;                     /* the k periods are so many ticks longer than the n samples */
    uint8_t  n, k;                      /* samples, periods in a batch */
    uint16_t m : 14;                    /* entries of the table */
    uint16_t wait : 2;                  /* 1 = by nf_wait: the conversions far apart (ne_apart); 2 = by nf_dense (ne_dense); 3 = given over USB */
};
#define NE_TURN(w)      ((uint32_t)((int32_t)((w)->n * (w)->a) + (w)->d))       /* ticks of the k periods */

/* What the generator adds to its sine (whole codes, codes that are off, every stair) and lands on the bin, a small capacitor
 * passes many times better than the signal: 220 pF read up to 5 % off. So the moment of sampling moves from batch to batch,
 * by i / NE_SHIFTS of the time between two conversions, and every batch is turned back by the angle the signal moved. What
 * lands, period k + n j of a batch, turns by j / NE_SHIFTS of a turn more: over NE_SHIFTS batches it adds up to nothing.
 * Where the k periods are d ticks longer than the samples (ne_wave), each batch begins d ticks earlier in them than the one
 * before: slip moves the samples back to the same NE_SHIFTS places, and the angle to turn back counts from where it began. */
#define NE_SHIFTS       16U
#define NE_SHIFT_LAST   14U             /* ticks before the end of a conversion's time at least: later it might not be taken */
#define NE_SHIFT_STEP   7U              /* from i to i + 7: a few batches already lie evenly; two conversions never closer than 7/16 of their time */
#define NE_SHIFT_NEAR   147U            /* ticks between two conversions: closer, the shifts go in small steps (ne_after) */
struct ne_shift {
    uint16_t tick[NE_SHIFTS];           /* later by so many ticks */
    /* i + NE_SHIFTS x the tick of the k periods at which the first sample is taken: */
    uint32_t now, next;                 /* of the batch being filled; of the one TIM1 takes over at its end */
    uint32_t of[2];                     /* of the batches of averages made (ne_eng.dec) */
    uint32_t turn, k;                   /* ticks of the k periods */
    uint32_t t;                         /* from conversion to conversion; 1 = NE_O_STILL */
    uint32_t begin, slip;               /* of the batch of next: where TIM1 begins it in the k periods; mod t */
    int32_t  d;
    /* the fit of a batch (ne_plan): with d the cosine does not add up to 0 and its squares not to those of the sine */
    float    even;                      /* sum of the cosine table / n */
    uint32_t rc;                        /* as ne_eng.rm, for the cosine */
    int32_t  gc, gs;                    /* 2^24 (n / 2 / the sum of the squares - 1) */
    float    noise[NE_SHIFTS];          /* of the last batch of each, relative (ne_weigh) */
    uint32_t small;                     /* 1 = the shifts go in small steps (ne_after) */
    uint32_t late;                      /* 1 = this round is the one half a shift later (NE_O_TWO) */
    /* the plan given over USB (request 16), one period a batch: */
    uint32_t given;                     /* NE_GIVEN = there is one, */
    uint32_t gf, ga;                    /*   for this frequency word; ticks from sample to sample, */
    uint16_t gm, gmany;                 /*   entries of the table; conversions averaged into a sample, */
    uint8_t  gn, gsmall;                /*   samples; as small; */
    uint32_t gk;                        /*   periods in the n samples (one in the table); */
    uint16_t gfrom, gby;                /*   gby not 0: the NE_SHIFTS moments lie gfrom, gfrom + gby .. ticks after the usual first one, not evenly
                                         *   over the time between two conversions: a group on the current's spike after a stair (owner, 28 Dec 2026) */
    uint32_t own;                       /*   gm = the generator's table was sent over USB (request 17) and stays; 0 = the sine */
};
#define NE_GIVEN        0x47504C4EU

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
    uint16_t level;                     /*   the mean weight of its batches, */
    uint8_t  codes;                     /*   c5 | c6 << 3 | c8 << 6, */
    uint8_t  k;                         /*   periods in a batch */
};

/* what one channel adds up over a slice (exact: whole numbers) */
struct ne_acc {
    int64_t  c, s;                      /* sum of x cos, x sin (table: 32767 = 1) */
    int64_t  p;                         /* nb^2 x the power outside the bin and DC, summed over the batches */
    uint32_t sum;                       /* sum of x */
    uint16_t min, max;
};

struct ne_cf {
    float r, i;
};

/* 0.1 s of slices, equal weights */
struct ne_frame {
    struct ne_cf v, i;                  /* counts */
    float    vdc, idc;
    float    noise;                     /* the scatter of its Z, relative, that the noise outside the bin lets expect */
    uint32_t tick;
};

/* the estimate (eng_core.c) */
struct ne_core {
    uint32_t seq;                       /* the slice wanted next */
    uint32_t frames, resets, starts, strays, drifts, wilds;     /* counted since the start */
    /* the frame being filled */
    struct ne_cf sv, si;                /* sums of V n and I n */
    float    sdv, sdi, svn, sin;
    float    vlo, vhi, ilo, ihi;        /* extremes of |V|, |I| */
    uint16_t n, ns;                     /* batches, slices in it */
    /* what it is taken with */
    uint16_t state;
    uint8_t  codes, ready;              /* ready: the DC has arrived, the window runs */
    float    k, hz;                     /* K of the codes; the frequency */
    uint16_t nl, wait;                  /* frames in last[]; frames since the change while not ready */
    struct ne_frame last[NE_LAST];
    /* the window: e = Z / z0 - 1 of each frame, a ring */
    struct ne_cf z0;
    uint16_t w0, wn;                    /* the oldest; how many */
    uint16_t since;                     /* frames of this part in last[] */
    uint16_t h0, hn, hs;                /* h: the next one, how many; frames that made s0 */
    uint16_t has_odd;                   /* frames in a row that are off and agree */
    uint8_t  open, none;                /* 1 = nothing is clipped in; slices in a row that say otherwise */
    uint8_t  bias, dc;                  /* the DC offset is on; 1 = it was switched and may still be settling */
    uint8_t  still, pad;                /* 1 = the calibration sweep runs: the part stays, do not look for another */
    uint32_t parts;                     /* parts clipped in since the start: only ever after an open */
    uint32_t gate, begun;               /* ticks: the window may begin; the last change of part or settings */
    float    ion;                       /* |I| of the part when the window began, counts; 0 = not known */
    uint32_t t0;                        /* tick at which the window begins (never too early after a drift) */
    struct ne_cf odd;                   /* e of the first of them */
    struct ne_cf he;                    /* e of the last frame */
    float    s0;                        /* the largest noise of the first frames */
    struct ne_cf h[NE_HIST];
    struct ne_cf w[NE_KEEP];
    float    sw;                        /* of the frame being filled: the sum of the weights */
    uint32_t tnone;                     /* tick of the first of the slices in none */
};

/* measuring by itself (eng_meas.c) */
struct ne_meas {
    uint32_t own;                       /* 1 = the engine has the hardware */
    uint32_t seq;                       /* the slice wanted next for the ranging */
    uint32_t freq, level, bias;         /* what the generator was started with */
    uint32_t speed, screen, range;      /* as seen last */
    uint32_t tset;                      /* tick since when the words differ from it, 0 = they do not */
    uint32_t tpub;                      /* tick of the last publish */
    uint32_t parts;                     /* of the estimate, as seen last */
    uint32_t tb, tdown;                 /* start of the p-p bucket; the last step down */
    uint32_t tcap;                      /* when the cap below goes, 0 = never */
    uint32_t moves;                     /* gain or range changes since the start */
    uint16_t pv[2], pi[2];              /* the largest p-p of the bucket being filled and of the one before; 0 = none */
    uint8_t  fresh;                     /* 1 = the part is new: jump on what one slice says */
    uint8_t  over, out, up;             /* slices in a row: at a rail in the lowest cell; too large; far too small */
    uint8_t  pub;                       /* published since the last change */
    uint8_t  cap, trips;                /* highest range allowed after the amplifier was overdriven; how often */
    uint8_t  said;                      /* the overload set is out */
    uint8_t  tries;                     /* jumps since the part is new */
    uint8_t  held;                      /* times this part has got too large for its cell (hum): how willing to step up again */
    uint8_t  sweep;                     /* 1 = for the calibration sweep (amp.s) */
    uint8_t  clamped;                   /* entries of the generator's table at the end of the DAC's scale */
    uint32_t drive;                     /* the sweep's test level it was made with, 0 = the level */
    uint16_t hot;                       /* p-p of ADC3 in the slice before (locked cell) */
    uint16_t mains;                     /* the Mains setting the capture was started with (NE_MAINS50) */
    uint16_t rest;                      /* the middle of ADC3 in a good range at these settings, 0 = not seen yet */
    uint16_t frames;                    /* in the reading published last */
    uint32_t lock;                      /* 1 = the cell was locked in the pass before */
    uint32_t cal;                       /* frames when the last reading of a calibration ended */
    uint32_t cut;                       /* frames when the average of FAST began */
};

/* how steady the reading is (ne_calm): |Z| of each second against the one before, before any correction */
#define NE_CALM         20U             /* seconds counted at most */
#define NE_CALM_JUMP    2e-3f           /* a second this far off the one before: contact, starts over */
struct ne_calm {
    uint32_t mark, seen;                /* the estimate's restarts; its frames, as seen last */
    float    sum, z;                    /* of the second being filled, the last full one, ohm */
    uint16_t n, have;                   /* frames in sum; seconds in a row */
};

#define NE_ENTRIES      625U            /* FP_NMAX (own.inc) */
#define NE_UNITS_HZ     2000U           /* ne_units up to here: a table takes about 0.05 ms */
struct ne_eng {
    uint32_t magic;                     /* NE_MAGIC once ne_init has run */
    uint32_t opt;                       /* NE_O_..; 0 after a start */
    uint32_t want;                      /* what opt is to become (ne_step) */
    uint32_t state;                     /* raised by every setting or gain change */
    uint16_t k;                         /* periods in a batch; 0 = the timers do not fit the plan, idle */
    uint16_t nb;                        /* samples in a batch: 64 .. NE_BATCH, a multiple of 4 */
    float    hz;                        /* the frequency made */
    uint32_t head;                      /* slices written since the start; the next goes to head % NE_SLICES */
    uint32_t batches;                   /* batches used since the start */
    uint32_t lost;                      /* times a batch was missed or overwritten while read */
    uint32_t spikes;                    /* batches not used for their noise */
    uint32_t kind, kindn;               /* Func AUTO: another kind of part than before, seen first in this reading (ne_auto); 0 = none */
    int64_t  vu, iu;                    /* the usual ne_rest of a batch, V and I; 0 = none yet */
    uint16_t fm, fs;                    /* a frame of 0.1 s = fm batches = fs slices, any fs slices in a row */
    uint16_t ph;                        /* where the slice being filled stands (0..fm - 1) */
    uint16_t skip;                      /* batches still to drop after a change */
    uint16_t n;                         /* batches in the slice being filled */
    uint16_t late;                      /* most samples that came in from the end of a half to the end of its processing;
                                         * since the last slices went over USB */
    uint32_t flags;                     /* of the slice being filled */
    uint32_t w_codes, w_level, w_bias;  /* the settings the last batch was taken with */
    uint32_t rm;                        /* ne_rest: nb 2^60 / S, the sum of the squares of a table */
    uint16_t amin, amax;                /* ADC3 */
    struct ne_acc v, i;                 /* the slice being filled */
    struct ne_slice ring[NE_SLICES];
    uint32_t again;                     /* tick at which the generator starts again, 0 = not asked (ne_step) */
    uint32_t from;                      /* who made the last reading: NE_BY_.. */
    struct ne_cf se;                    /* its standard error, relative (size, angle), when by the window */
    struct ne_core core;
    struct ne_meas m;
    uint32_t log, lseq;                 /* 1 = every reading goes into NE_LOG; MF_PSEQ of the last one */
    uint32_t outs;                      /* samples left out since the start */
    uint16_t tn, td;                    /* the generator's table: entries, 0 = not ours to turn; an entry and its opposite add up to td */
    uint16_t half, neg;                 /* batches from turn to turn, 0 = none; 1 = it stands turned round */
    uint32_t ws;                        /* sum of the weights in the slice being filled */
    float    wv, wi, wq;                /* |V|^2, |I|^2 and the relative noise of the first batch after a change; wq 0 = none yet */
    uint8_t  hist[NE_BATCH];            /* ne_clean: samples by their distance from the sine */
    /* many samples averaged into one (ne_many, ne_thin) */
    uint16_t many, need;                /* how many, 1 = none; still wanted for the one being made */
    uint32_t fill;                      /* made of the batch being filled */
    uint32_t dw, dr;                    /* batches made; the one ne_irq2 expects */
    uint32_t da[3];                     /* the sums so far */
    uint16_t rem[3];                    /* what the last divisions left */
    uint16_t dn;                        /* entries of the generator's table */
    uint16_t ext[2][2][2];              /* of the samples of a batch: V, I; min, max (ne_peaks) */
    uint8_t  hurt[2], torn;             /* 1 = halves are missing in the batch: made, being filled */
    uint8_t  tab0;                      /* 1 = the factory curve was asked for since the start (ne_measure) */
    uint16_t dec[2][3][NE_BATCH] __attribute__((aligned(4)));   /* V, I, ADC3 */
    uint8_t  clip[4];                   /* the page in use, + 1, of each set of leads; 0 = look, 0xFF = none */
    struct ne_calm calm;
    /* ne_units: */
    uint16_t un;                        /* entries of the table it moves, 0 = it is off */
    uint16_t round;                     /* rounds of the shifts since the generator's start */
    uint8_t  part[(NE_ENTRIES + 1U) / 2U];      /* what the rounding cut off each entry, 1/16 unit, two in a byte */
    int16_t  tab[2][NE_BATCH] __attribute__((aligned(4)));      /* sine, cosine of k periods in nb samples */
};

/* What the meter publishes, by whichever engine, for tests: no USB while it measures. In the work area of the calibration's
 * fits, so off as soon as a calibration or another screen begins. At NE_LOG: how many, then the readings, oldest first. */
struct ne_logged {
    uint32_t tick;
    float    z, theta;                  /* as published */
    uint16_t wn;                        /* frames in the window of the engine */
    uint8_t  parts, codes;              /* parts clipped in (low 8 bits); c5 | c6 << 3 | c8 << 6 */
};
#define NE_LOG          PSRAM_FIT
#define NE_LOGS         511U

/* what the meter adds to the voltage by itself (eng_path.c), found in the socket's Short */
#define NE_PATH_N       13U
struct ne_path {
    float    x[NE_PATH_N];              /* a, b, c; fa, f0 kHz; Q; s; the factors of the V gains 4, 6, 7 against 5 */
    float    left;                      /* of the fit, against the readings' error; 0 = not measured */
};
struct ne_pathpt {                      /* a reading of the Short for it: */
    float    khz, l, ai;                /* ln(level / 0.35 V); the current, counts, */
    uint32_t c5;
    struct ne_cf v;                     /*   the voltage against it, counts */
};

/* What goes with the gains beside that (measuring/12e, 12f, 12u), worked out from the socket's Short and Open with the gains in use:
 * a leak between the two channels, both ways, X = (j a f + b f^2) of the other one's counts, f in 100 kHz; and a path beside the part
 * by V gain, a resonance: (A x^2 + B x) / (1 - x^2 + j x / Q) nS, x = f / f0, against V gain 0. */
#define NE_SIDE_LEAK    1U
#define NE_SIDE_PATH    2U
struct ne_side {
    uint32_t on;                        /* which of the two are known and in use */
    float    leak[2], f0, q, left;      /* kHz; left: of the path's fit, against the readings' error */
    struct ne_cf ab[4][2];              /* V gains 1 .. 4: A, B */
    uint32_t hold;                      /* 1 = the fit's last round: the parts' own C is that of the one before, */
    float    c[16], n[16][2];           /*   rad per 100 kHz; and its sums */
};
struct ne_openpt {                      /* the Open at one drive and current gain, V gains 0 .. 4 */
    struct ne_cf z;                     /* as measured, ohm */
    uint16_t av, ai;                    /* counts x 16; ai 0 or 0xFFFF = none */
};
#define NE_SIDE_NF      4U              /* its frequencies: 30, 50, 70, 100 kHz */
#define NE_CLIP_NY      (5U * NE_SIDE_NF)

/* The clips' Short or Open being measured, or measured last (eng_clips.c); same place, so gone with the next fit or log. */
struct ne_clip {
    uint32_t f;                         /* Hz */
    uint8_t  c5, c6, c8, pad;
    float    level;                     /* V */
    struct ne_cf z, se;                 /* K V / I as measured, ohm; its standard error, relative (size, angle) */
    float    av, ai;                    /* amplitudes, counts */
    uint16_t n, ms10;                   /* frames; how long the point took, 10 ms */
};
/* a gain step, the same drive at both: Short = current gains c6, Open = voltage gains c5. Entry 3 g + j: from g to g + 1 at
 * 1 kHz, the higher one filled to 1700, 1100, 700 counts (j): the sizes. Entry 21 + g: at 10 kHz, 1100 counts: the angles (a
 * delay: at 1 kHz ten times smaller, too close to the noise) */
struct ne_gstep {
    float    lo, hi;                    /* amplitudes, counts; 0 = not measured */
    float    ang;                       /* the higher one against the lower, rad */
};
#define NE_CLIP_STEPS1  21U             /* those at 1 kHz */
#define NE_CLIP_STEPS   28U
#define NE_CLIP_NX      24U
struct ne_clips {
    uint32_t magic, open;               /* 1 = the Open */
    uint32_t n;                         /* points done */
    uint32_t why;                       /* 0 = runs (or stopped by amp.s), 1 = done, 2 = no reading, 3 = overload whatever the gain and level */
    uint32_t t, t0, took;               /* ticks: this point, the run; ms up to the last point done */
    float    full;                      /* Short: V at which gain 0 is filled */
    uint32_t save;                      /* 1 = goes into the flash when done; then 2 = there, 0x100 + FL_.. = failed */
    struct ne_clip p[35];
    uint32_t sn, sub;                   /* the gain steps: how many are done; of the next one: 0 low, 1 high, 2 low again */
    struct ne_cf sa, sh;                /* of the next one: the signal at the low gain, at the high one, counts */
    struct ne_gstep st[28];
    uint32_t xn;                        /* socket: the points beyond that done, 0xFF = there are none; */
    union {
        struct {
            struct ne_cf x[NE_CLIP_NX]; /*   Short, for ne_path: as measured, ohm */
            struct ne_path path;
        };
        struct ne_openpt y[NE_CLIP_NY]; /*   Open, for ne_side */
    };
};
/* and what the flash keeps of a set of leads (clips.s: 2 pages a set, written in turn), all points as measured */
#define NE_CLIP_NS      34U             /* Short: 100 Hz, 1 kHz at gain 0; 10, 20, 30, 50, 70, 100 kHz at gains 0..4 each; */
#define NE_CLIP_SPT(j)  (2U + 5U * ((j) - 2U))  /*   where gain 0 of the frequency j >= 2 (10 kHz) stands */
#define NE_CLIP_NSX     32U             /*   from here on range 1 kohm: 70, 100 kHz */
#define NE_CLIP_NO      13U             /* Open: 20, 50, 100 Hz, 1, 10, 20, 30, 50, 70, 100 kHz; */
#define NE_CLIP_NOX     10U             /*   from here on range 10 kohm: 50, 70, 100 kHz */
struct ne_clippt {                      /* a point; its frequency follows from its place (eng_clips.c nk_short, nk_open) */
    uint8_t  cell, pad;                 /* c5 | c6 << 3 | c8 << 6 */
    uint16_t level;                     /* 0.1 mV */
    struct ne_cf z;                     /* K V / I as measured, ohm */
    float    av, ai;                    /* amplitudes, counts */
};
struct ne_cliprec {
    uint32_t magic, crc, seq;           /* crc: of what follows it */
    uint16_t ns, no;                    /* points there: all or 0 */
    struct ne_clippt s[NE_CLIP_NS], o[NE_CLIP_NO];
    struct ne_gstep st[2][NE_CLIP_STEPS];       /* measured with the Short: I; with the Open: V */
    struct ne_path path;                /* socket (a record without these: from before 2026-12-27) */
    struct ne_openpt y[NE_CLIP_NY];
};
#define NE_CLIPREC_MAGIC 0x34504C43U    /* "CLP4" */
#define NE_SETS         3U              /* Kelvin clips, probes, socket */
#define NE_CLIPREC      ((struct ne_cliprec *)(PSRAM_FIT + 0x800U))
#define NE_CLIPS        ((struct ne_clips *)PSRAM_FIT)
#define NE_CLIPS_MAGIC  0x31504C43U     /* "CLP1" */

#define NE_BY_FAST      1U              /* the last 0.3 s */
#define NE_BY_EST       2U              /* the window */

#define NE_MAGIC        0x31454E45U     /* "ENE1" */

_Static_assert(sizeof(struct ne_slice) == 60, "ne_slice: a hole in the layout");
_Static_assert(sizeof(struct ne_wave) == MF_FPE - MF_FPF && __builtin_offsetof(struct ne_wave, n) == MF_FPN - MF_FPF, "meas.s looks for the plan elsewhere");
_Static_assert(sizeof(struct ne_shift) <= NE_DAC - NE_SHF, "ne_shift does not fit below the generator's table");
_Static_assert(sizeof(struct ne_eng) <= NE_RAM_SIZE, "the engine's state does not fit NE_RAM");

/* settle times after a change, ms (engine-spec.md 4) */
#define NE_MS_SET       26U             /* restart, frequency, level, offset */
#define NE_MS_CODES     5U              /* a gain or range code */

/* what the fit found (fit.s; eng_tab.c), and eng_cal.c keeps */
#define FT_RNGS         ((uint16_t (*)[4][8])(FIT_RAM + 0xFA0U))        /* a frequency: lo, hi of c5, lo, hi of c6, counts x 16 */
struct ne_sol {                         /* CS_*: ln Z is too large by nu + z + cv(a_V) - ci(a_I) */
    float    nu[8], z[32], cv[8][2], ci[8][2];
    uint8_t  nuok, cvok, ciok, pad;
    uint32_t zok;
};
#define FT_SETS         ((struct ne_sol (*)[2])(FIT_RAM + 0x660U))      /* a frequency (100 Hz, 1, 10, 100 kHz): size, angle */
#define FT_KIND_TAB     5U              /* FT_GK: made from FNIRSI's table, not by the fit of resistors */
#define AW_FITOK        10U
#define AW_FITBAD       13U             /* what it found makes no sense */
#define AW_FITWR        14U             /* it did not get into the flash */

#ifdef NE_HOST                          /* on the Mac: the tests own the memory */
#define NE              (&ne_host)
#include "eng_host.h"                   /* the registers and the four DSP instructions */
#else
#define NE              ((struct ne_eng *)NE_RAM)
#define REG(a)          (*(volatile uint32_t *)(a))
#define NE_WORD(a)      REG(a)
#define NE_TICK         REG(0x20000480U)                /* ms, steps of 10 */
#define NE_FLOAT(a)     (*(volatile float *)(a))
#define NE_CODES        (*(volatile uint16_t *)0x200011C5U | (uint32_t)*(volatile uint8_t *)0x200011C8U << 16)
#define NE_WAVE         ((struct ne_wave *)(OWN_FUNC + MF_FPF))
#define NE_SHIFT        ((struct ne_shift *)NE_SHF)
float own_fact(uint32_t word);          /* meas.s: the frequency the generator makes of it */
#define NE_F69          (72e6f / 1040.0f)       /* 69231 Hz: the one point of the calibration that is no whole number of Hz */
static inline float ne_node(uint32_t hz) { return hz == 69231U ? NE_F69 : (float)hz; }
float ne_curve(const float *x, const float *y, uint32_t n, float at);   /* eng_cal.c: a smooth curve through n points */
void meas_restart_dac(void);            /* meas.s: generator and capture start again */
#define NE_W(a)         REG(a)
#define NE_SIDE         ((struct ne_side *)(OWN_RAM + O_SIDE))
#define NE_F(a)         (*(volatile float *)(a))
#define NE_H(a)         (*(volatile uint16_t *)(a))
#define NE_B(a)         (*(volatile uint8_t *)(a))
#endif

void ne_init(void);
const struct ne_wave *ne_wave(uint32_t word);           /* eng_freq.c: the plan of a frequency */
uint32_t ne_many(uint32_t n, uint32_t k, uint32_t t);
uint32_t ne_apart(uint32_t t);
uint32_t ne_dense(uint32_t t, uint32_t f);
uint32_t ne_give(uint32_t f, uint32_t a, uint32_t n, uint32_t many, uint32_t m, uint32_t small, uint32_t from, uint32_t by, uint32_t k);
static inline uint32_t ne_avg(const struct ne_wave *w) { return NE->opt & NE_O_PLAIN ? 1U : w->wait == 3U ? NE_SHIFT->gmany : w->wait == 1U ? ne_apart(w->a) : w->wait ? ne_dense(w->a, w->f) : ne_many(w->n, w->k, w->a); }
void ne_arm(const struct ne_wave *w);   /* the capture starts again */
void ne_change(uint32_t ms);            /* a setting or a gain is about to change */
void ne_irq(void);                      /* DMA2 channel 5, half and full (src/vectors.s) */
void ne_irq2(void);                     /* interrupt 52, raised by ne_irq (src/vectors.s) */
int ne_get(uint32_t seq, struct ne_slice *out);     /* 1 = copied, 0 = not there yet, -1 = already gone */
void ne_run(uint32_t on);               /* 0: the interrupt stays off, 1: on again */
void ne_step(void);                     /* ctl.s, once per main-loop pass */
float ne_factor(uint32_t codes);        /* K: Z = K V / I */
void ne_amps(struct ne_cf z, float k, float *v, float *i);
float ne_median(float *v, uint32_t n);  /* sorts v */
void ne_core_add(struct ne_core *c, const struct ne_slice *s, uint32_t per);    /* one slice; per = slices in a frame */
uint32_t ne_core_run(void);             /* all slices made since; returns the frames completed */
uint32_t ne_calm(void);                 /* seconds in a row without a jump, at most NE_CALM */
int ne_core_fast(const struct ne_core *c, uint32_t n, struct ne_cf *z);         /* Z of the last n frames (0.1 s each), 0 = none */
int ne_core_last(struct ne_core *c, uint32_t n, struct ne_cf *z);       /* Z of the last n frames of the window, 0 = not so many yet */
uint32_t ne_core_est(struct ne_core *c, struct ne_cf *z, struct ne_cf *se);     /* Z of the window; frames in it, 0 = none */
uint32_t ne_kind(float z, float x, float hz);            /* 1 resistor, 2 capacitor, 3 coil */
void ne_log(void);                      /* a reading published since the last call: into the log */
void ne_measure(void);                  /* own_measure: once per main-loop pass */
int ne_mine(void);                      /* may it measure now? */
void ne_point(void);                    /* amp.s: a point of the calibration sweep begins, its lock and test level set */
int ne_clip_begin(uint32_t what);        /* the clips' Short (0) or Open (1), + 2 = keep it; 0 = not now */
uint32_t ne_clip_has(uint32_t set);     /* bit 0 their Short is stored, bit 1 their Open */
uint32_t ne_clip_seq(uint32_t set);     /* one more with every Short or Open kept */
uint32_t ne_clip_now(uint32_t *o);      /* of the run: turns done, of how many, point, of how many, Hz, mV; 1 = done and stored */
int ne_clip_zy(float f, uint32_t c, uint32_t set, float *o);    /* the leads at f for 8 c8 + c6: Zs, Yo, the cable's factor (six); 0 = not measured */
const struct ne_path *ne_clip_path(void);               /* the socket's, 0 = not measured */
struct ne_cf ne_clip_pt(const struct ne_clippt *p, float f);    /* a point at f Hz without it */
const struct ne_cliprec *ne_clip_rec(uint32_t set);     /* the points of a set of leads, Short and Open; 0 = not both there */
struct ne_cf ne_mul(struct ne_cf a, struct ne_cf b);     /* eng_path.c */
struct ne_cf ne_div(struct ne_cf a, struct ne_cf b);
void ne_path_fit(struct ne_path *o, const struct ne_pathpt *p, uint32_t n);
struct ne_cf ne_path_z(const struct ne_path *p, struct ne_cf z, float f, uint32_t c5, float l, float av, float ai);    /* a reading without it, l = ln(level / 0.35 V), and without the leak */
void ne_side_leak(struct ne_side *s, const struct ne_cf *x, const float *khz, uint32_t n);
void ne_side_fit(struct ne_side *s, struct ne_cf (*y)[NE_SIDE_NF], const float *khz);  /* the path from what the V gains 1 .. 4 add, nS */
int ne_self_on(void);                   /* eng_self.c: its calibration is in use, or being made */
struct ne_cf ne_side_y(const struct ne_side *s, float f, uint32_t c5);  /* 1 / ohm */
void ne_side_new(uint32_t now);         /* eng_clips.c: worked out again; now = 0: only if the calibration kept was made with it */
int gc_sided(void);                     /* eng_cal.c: it was */
float fit_ln(float x);                  /* fit.s */
float ne_size(float n);                 /* eng_cal.c: what the curves of the resistors' fit go by, n = counts */
struct ne_cf ne_clip_k(const struct ne_cf *hi, const struct ne_cf *lo); /* the cable, from the Open in two ranges */
uint32_t ne_tab_own(void);              /* eng_tab.c: the correction in use: 0 none, 1 that of ne_tab_begin, 2 the fit of the resistors */
int ne_tab_begin(uint32_t set);         /* eng_tab.c: the meter's own correction from the factory table, a Short and an Open */
uint32_t ne_tab_step(void);
void ne_start_table(uint32_t freq);      /* measure_32.s fn_08009f10: the generator, */
void ne_start_run(void);                /* then the capture and the timers (eng_hw.c) */
uint64_t ne_cmd(const uint8_t *req, uint32_t len, uint8_t *out);    /* the USB command C_ENG: status | bytes << 32 */

#endif
