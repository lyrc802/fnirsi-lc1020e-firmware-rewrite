/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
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

#define NE_BATCH        128U            /* samples of one half buffer = one batch, k whole periods */
#define NE_SLICES       96U             /* slices kept, about 10 ms each */
#define NE_KEEP         600U            /* frames in the estimate at most: 60 s */
#define NE_LAST         9U              /* the last frames, whole */
#define NE_HIST         60U             /* steps from frame to frame that tell the scatter */
#define NE_SPIKE        4               /* a batch with this many times the usual noise power is not used, */
#define NE_QUIET        1365            /*   the usual at least the noise of the converter's steps, 1/12 count^2 x 128^2; */
#define NE_SPIKE_K      4U              /*   from this k on (9 kHz): below, mains hum is in every batch */
#define NE_SIGMA        6.0f            /* a sample this far off the sine is left out (mains spikes, 120 a second), at every frequency; */
#define NE_SIGMA_MIN    8.0f            /*   but not under so many counts: there steps of the generator show */
#define NE_OUT_MAX      16U             /*   and not more in a batch: then it is no spike */
#define NE_ROOM         100             /* a sine that comes this near to a rail is clipped, that is no spike either */

/* ne_eng.opt: what the USB command 5 switches, to compare on one clip-on */
#define NE_O_K16        0x01U           /* 16 periods in a batch above 36 kHz as before, not 20 (meas.s fp_calc) */
#define NE_O_SPIKES     0x02U           /* batches with a spike are used */
#define NE_O_RAW        0x10U           /* no sample is left out */
#define NE_O_OLDCLIPS   0x80U           /* readings and fits with the old Short / Open (ne_clip_zy) */
#define NE_O_PLAIN      0x20U           /* 128 samples a period at low frequencies, none averaged (ne_many) */
#define NE_ONE          1024.0f         /* the weight of the first batch after a change */

/* At a multiple of the mains frequency hum cannot be told from the signal, so the signal is turned round (its table) in the
 * middle of every slice and counted the other way: it stays, hum goes (+ - | - + | + -: hum drifting along goes too). */
#define NE_MAINS50()    (NE_WORD(V_SBEEP) & SB_MAINS50)         /* the Mains setting: 50 Hz, else 60 */
#define NE_TURN_HZ      500.0f          /* up to here; from here on each batch counts by 1 / its noise power (ne_weigh): below, the hum cancels only if all count the same */
#define NE_TURN_S       0.05f           /* s between two turns that count, and what is dropped after one */
#define NE_TURN_SET     0.025f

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
    int64_t  p;                         /* 128^2 x the power outside the bin and DC, summed over the batches */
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

struct ne_eng {
    uint32_t magic;                     /* NE_MAGIC once ne_init has run */
    uint32_t opt;                       /* NE_O_..: at NE_OPT, read by meas.s; 0 after a start */
    uint32_t want;                      /* what opt is to become (ne_step) */
    uint32_t state;                     /* raised by every setting or gain change */
    uint32_t k;                         /* periods in a batch; 0 = the timers do not fit the plan, idle */
    float    hz;                        /* the frequency made */
    uint32_t head;                      /* slices written since the start; the next goes to head % NE_SLICES */
    uint32_t batches;                   /* batches used since the start */
    uint32_t lost;                      /* times a batch was missed or overwritten while read */
    uint32_t spikes;                    /* batches not used for their noise */
    int64_t  vu, iu;                    /* the usual ne_rest of a batch, V and I; 0 = none yet */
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
    uint32_t kind, kindn;               /* Func AUTO: another kind of part than before, seen first in this reading (ne_auto); 0 = none */
    uint16_t dec[2][3][NE_BATCH] __attribute__((aligned(4)));   /* V, I, ADC3 */
    uint8_t  clip[4];                   /* the page in use, + 1, of each set of leads; 0 = look, 0xFF = none */
    struct ne_calm calm;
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
_Static_assert(__builtin_offsetof(struct ne_eng, opt) == NE_OPT, "meas.s looks for opt elsewhere");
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
#define NE_NO_PLAN()    (REG(OWN_FUNC + MF_FPF) = 0)    /* meas.s own_fplan works the plan out again */
float own_fact(uint32_t word);          /* meas.s: the frequency made */
float own_fact(uint32_t word);          /* meas.s: the frequency the generator makes of it */
#define NE_F70          (72e6f / 1040.0f)       /* what it makes of the one calibrated frequency it cannot make exactly, 70 kHz */
static inline float ne_node(uint32_t hz) { return hz == 70000U ? NE_F70 : (float)hz; }
float ne_curve(const float *x, const float *y, uint32_t n, float at);   /* eng_cal.c: a smooth curve through n points */
uint32_t own_fplan(uint32_t word);      /* meas.s: the plan of a frequency, into MF_FPP / MF_FPNK */
void meas_restart_dac(void);            /* meas.s: generator and capture start again */
#define NE_W(a)         REG(a)
#define NE_F(a)         (*(volatile float *)(a))
#define NE_H(a)         (*(volatile uint16_t *)(a))
#define NE_B(a)         (*(volatile uint8_t *)(a))
#endif

void ne_init(void);
float ne_plan(float hz, uint32_t k);    /* the length of a batch, s */
void ne_arm(uint32_t k, uint32_t p);    /* meas.s cap_setup: the capture starts again */
void ne_change(uint32_t ms);            /* a setting or a gain is about to change */
void ne_irq(void);                      /* DMA2 channel 5, half and full (src/vectors.s) */
void ne_irq2(void);                     /* interrupt 52, raised by ne_irq (src/vectors.s) */
uint32_t ne_many(uint32_t k, uint32_t t);
int ne_get(uint32_t seq, struct ne_slice *out);     /* 1 = copied, 0 = not there yet, -1 = already gone */
void ne_run(uint32_t on);               /* 0: the interrupt stays off, 1: on again */
void ne_step(void);                     /* ctl.s, once per main-loop pass */
float ne_factor(uint32_t codes);        /* K: Z = K V / I */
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
int ne_clip_zy(float f, uint32_t c, uint32_t set, float *o);    /* the leads at f for 8 c8 + c6: Zs, Yo, the cable's factor; 0 = not measured */
const struct ne_cliprec *ne_clip_rec(uint32_t set);     /* the points of a set of leads, Short and Open; 0 = not both there */
float ne_clip_k(const struct ne_cf *hi, const struct ne_cf *lo);        /* the cable, from the Open in two ranges */
uint32_t ne_tab_own(void);              /* eng_tab.c: the correction in use: 0 none, 1 that of ne_tab_begin, 2 the fit of the resistors */
int ne_tab_begin(uint32_t set);         /* eng_tab.c: the meter's own correction from the factory table, a Short and an Open */
uint32_t ne_tab_step(void);
void ne_start_table(uint32_t freq);      /* measure_32.s fn_08009f10: the generator, */
void ne_start_run(void);                /* then the capture and the timers (eng_hw.c) */
uint64_t ne_cmd(const uint8_t *req, uint32_t len, uint8_t *out);    /* the USB command C_ENG: status | bytes << 32 */

#endif
