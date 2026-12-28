/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_usb.c - what the measurement engine sees, over USB (engine-plan.md E3): the command C_ENG.
 *
 *   request                 answer
 *   0, seq u32              ne_head, then the slices from number seq on, as many as fit and are there (a
 *                           number already gone: from the oldest one still safe; ne_head.first tells)
 *   1, 0 u16                ne_now: the estimate as it stands (eng_core.c)
 *   3, on u16              nothing: the engine rests (0: its interrupt off) or goes on (1)
 *   4, ms u16              nothing: the generator starts again after ms (the answer is gone by then: at 100 kHz
 *                           USB makes it slip); status 3 while a calibration runs
 *   5, opt u16             nothing: NE_O_.. from now on, the generator starts again; status 3 as above
 *   6, on u16              nothing: the log of the readings (eng.h NE_LOG) starts empty (1) or stops (0); status 3 as above
 *   7, first u16           u32: readings in the log; then those from number first on, 16 bytes each, as many as fit
 *   9, first u16           36 bytes of ne_clips, then its points from number first on, as many as fit
 *   10, 0 u16              u32: gain steps done of the clips' run; then the 21 of them, 12 bytes each (eng.h ne_gstep)
 *   11, x u16, x2 u8       hold the gains c5 | c6 << 8 | c8 << 16 (0xFFFFFF: let go; eng_cal.c gc_usb)
 *   12, 0 u16, level f32   hold this test level while gains are held (0: the one set on the screen)
 *   13, 0 u16              just look; all three answer with the raw record of the last reading, 64 bytes (own.inc RW_..)
 *   14, leads u8, step u8  the calibration of a set of leads (0 Kelvin clips, 1 probes, 2 socket) on its own screen: step 0 = Start of
 *                          the Short, 1 = of the Open, 2 = stop and close the screens, 3 = just look; status 0 or why not now
 *                          (ampui.s au_usb), with either: struct ne_leads
 *   15, leads u8, 0, f32   what readings with these leads are freed of at so many Hz (20 .. 100000): 4 floats, the Short's R and X
 *                          (ohm), the Open's G and B (siemens); status 3 = their Short or Open is not stored
 *   16, from u16, codes u16 ..       many sines at once (eng.h struct ne_tones): a part of the generator's table, from entry from on; not
 *                          while they run
 *   17, m u16, step u32, a u32, n u16, avg u16, skip u16, rounds u32   start: the m entries sent, one every step ticks; a conversion
 *                          every a ticks, avg of them a place, n places a round; skip halves of 128 conversions, then add up rounds
 *   18, skip u16, rounds u32         the same signal goes on: the sums from 0 again
 *   19, from u16           struct ne_tones, then the sums (V, then I) from word from on, as many as fit; without the sums while they
 *                          are being made, before the start the table sent. Request 4 ends it, as every start of the generator does
 * tools: tests/eng_host.py has the records, lc1020e/tools/ppm/e3_rec.py reads them.
 */
#include "eng.h"

#define NE_OUT          511U            /* answer data after the status byte (cmd.s DATA_MAX) */

typedef uint32_t ne_any __attribute__((aligned(1), may_alias));      /* a word at any address */

uint32_t gc_usb(uint32_t what, uint32_t x);     /* eng_cal.c */
uint32_t au_usb(uint32_t leads, uint32_t step); /* ampui.s */
uint32_t au_look(void);

struct ne_head {
    uint32_t head;                      /* slices made since the start */
    uint32_t first;                     /* the number of the first slice that follows */
    uint32_t state, batches, lost, tick;
    uint32_t dc;                        /* the old engine: not 0 = the DC has not settled */
    float    hz;
    uint16_t late, fm;
    uint8_t  fs, k, n, size;            /* n slices of size bytes follow */
    uint32_t spikes, opt;
};

#define NE_FIT          ((NE_OUT - sizeof(struct ne_head)) / sizeof(struct ne_slice))

/* ne_put - whole words to any address; returns the end. */
static uint8_t *ne_put(uint8_t *o, const void *x, uint32_t bytes)
{
    const ne_any *w = x;

    for (; bytes; bytes -= 4U, o += 4)
        *(ne_any *)o = *w++;
    return o;
}

static uint64_t ne_ans(uint32_t status, uint32_t bytes)
{
    return (uint64_t)bytes << 32 | status;
}

static uint32_t ne_send(uint32_t seq, uint8_t *out)
{
    struct ne_eng *e = NE;
    struct ne_head h;
    struct ne_slice s;
    uint8_t *o = out + sizeof h;
    int r = ne_get(seq, &s);

    if (r < 0) {                        /* gone: go on 8 slices (80 ms) inside the ring */
        seq = e->head - NE_SLICES + 8U;
        r = ne_get(seq, &s);
    }
    h.first = seq;
    h.n = 0;
    while (r > 0) {
        o = ne_put(o, &s, sizeof s);
        if (++h.n == NE_FIT)
            break;
        r = ne_get(++seq, &s);
    }
    h.head = e->head;
    h.state = e->state;
    h.batches = e->batches;
    h.lost = e->lost;
    h.tick = NE_TICK;
    h.dc = NE_WORD(OWN_FUNC + MF_BIASP);
    h.hz = e->hz;
    h.late = e->late;
    e->late = 0;
    h.fm = e->fm;
    h.fs = (uint8_t)e->fs;
    h.k = (uint8_t)e->k;
    h.size = sizeof s;
    h.spikes = e->spikes;
    h.opt = e->opt;
    ne_put(out, &h, sizeof h);
    return (uint32_t)(o - out);
}

/* the estimate as it stands */
struct ne_now {
    uint32_t frames, resets, starts, strays, drifts, wilds;     /* counted since the start */
    uint32_t state, tick;               /* of the last slice; now */
    uint32_t n;                         /* frames in the window, 0 = not ready */
    struct ne_cf z, se;                 /* its Z in ohm, nothing corrected; the standard error, relative (size, angle) */
    struct ne_cf fast;                  /* Z of the last 0.3 s, 0 0 = none */
    float    hz;
    uint8_t  codes, ready, dc, from;    /* dc: the old engine waits for the DC; from: NE_BY_.., the last reading */
};

static uint32_t ne_send_now(uint8_t *out)
{
    struct ne_core *c = &NE->core;
    struct ne_now o = { c->frames, c->resets, c->starts, c->strays, c->drifts, c->wilds, c->state, NE_TICK, 0,
                        { 0.0f, 0.0f }, { 0.0f, 0.0f }, { 0.0f, 0.0f }, c->hz, c->codes, c->ready,
                        NE_WORD(OWN_FUNC + MF_BIASP) != 0U, (uint8_t)NE->from };

    o.n = ne_core_est(c, &o.z, &o.se);
    ne_core_fast(c, 3, &o.fast);
    ne_put(out, &o, sizeof o);
    return sizeof o;
}

/* the calibration of the leads */
struct ne_leads {
    uint32_t look;                      /* ampui.s au_look: what the screen does, leads, step, why it failed */
    uint8_t  has[NE_SETS], pad;         /* stored of each: bit 0 the Short, bit 1 the Open */
    uint32_t seq[NE_SETS];              /* one more with every Short or Open kept: how a host knows that its own is */
    uint16_t turn, of;                  /* while it measures: turns done, of how many, */
    uint32_t hz;                        /*   at this frequency */
};

static uint32_t ne_send_leads(uint8_t *out)
{
    struct ne_leads o = { au_look(), { 0 }, 0, { 0 }, 0, 0, 0 };
    uint32_t w[6];

    for (uint32_t j = 0; j < NE_SETS; j++) {
        o.has[j] = (uint8_t)ne_clip_has(j);
        o.seq[j] = ne_clip_seq(j);
    }
    if ((o.look & 0xFFU) == 1U && NE_W(OWN_AMP + AM_ST) == AS_CLIP) {
        ne_clip_now(w);
        o.turn = (uint16_t)w[0];
        o.of = (uint16_t)w[1];
        o.hz = w[4];
    }
    ne_put(out, &o, sizeof o);
    return sizeof o;
}

/* ne_tones_cmd - requests 16 .. 19: many sines at once. */
static uint64_t ne_tones_cmd(const uint8_t *req, uint32_t len, uint8_t *out)
{
    struct ne_tones *t = NE_TONES;
    const uint32_t a = req[1] | (uint32_t)req[2] << 8;
    const ne_any *w = (const ne_any *)(req + 3);

    if (NE_WORD(V_CAL_RUN) || !ne_mine() || (req[0] == 18U && t->on != 2U) || (req[0] < 18U && t->on))
        return ne_ans(S_NOT_NOW, 0);
    t->seen = NE_TICK;
    if (req[0] == 16U) {
        const uint32_t n = (len - 3U) / 2U;
        volatile uint16_t *tab = (volatile uint16_t *)(void *)NE_TONES_SUM;

        if (!(len & 1U) || a + n > FP_NMAX)
            return ne_ans(S_BAD_ARG, 0);
        NE->log = 0;                    /* (the same memory) */
        for (uint32_t j = 0; j < n; j++) {
            const int32_t y = req[3U + 2U * j] | (int32_t)req[4U + 2U * j] << 8;

            if (y < 2048 - NE_TONES_TOP || y > 2048 + NE_TONES_TOP)
                return ne_ans(S_BAD_ARG, 0);
            tab[a + j] = (uint16_t)y;
        }
        return ne_ans(S_OK, 0);
    }
    if (req[0] == 17U) {
        const uint32_t step = len == 21U ? w[0] : 0U, conv = len == 21U ? w[1] : 0U;
        const uint32_t n = len == 21U ? w[2] & 0xFFFFU : 0U, avg = len == 21U ? w[2] >> 16 : 0U;
        const uint32_t skip = len == 21U ? *(const ne_any *)(req + 15) & 0xFFFFU : 0U, rounds = len == 21U ? *(const ne_any *)(req + 17) : 0U;

        /* a round must hold the table a whole number of times; 40 ticks: the generator's DMA; 64 bits: no sum of ticks runs over */
        if (a < 2U || a > FP_NMAX || step < 40U || step > 131072U || (step > 65536U && step & 1U) || conv < NE_SAMPLE_MIN || conv > 65536U || n < 2U || n > NE_TONES_N || !avg || !rounds || avg * rounds > 0xFFFFFFFFU / 4095U || rounds > 0xFFFFFFFFU / 4095U)
            return ne_ans(S_BAD_ARG, 0);
        t->m = (uint16_t)a;
        t->step = step;
        t->a = conv;
        t->n = (uint16_t)n;
        t->avg = (uint16_t)avg;
        t->skip = (uint16_t)skip;
        t->rounds = rounds;
        t->on = 1;
        NE->again = (NE_TICK + 20U) | 1U;
        return ne_ans(S_OK, 0);
    }
    if (req[0] == 18U) {
        if (len != 7U || !w[0] || w[0] > 0xFFFFFFFFU / 4095U / t->avg)
            return ne_ans(S_BAD_ARG, 0);
        ne_tones_go(a, w[0]);
        return ne_ans(S_OK, 0);
    }
    {
        const struct ne_tones now = *t;
        uint8_t *o = ne_put(out, &now, sizeof now);
        uint32_t j = a;

        if (now.on != 1U && !now.rounds)
            for (; j < 2U * NE_TONES_N && (uint32_t)(o - out) + 4U <= NE_OUT; j++)
                o = ne_put(o, &NE_TONES_SUM[j], 4);
        return ne_ans(S_OK, (uint32_t)(o - out));
    }
}

/* ne_step - once per main-loop pass: the estimate, and the restart asked for by request 4 or 5. */
void ne_step(void)
{
    struct ne_eng *e = NE;

    ne_core_run();
    ne_log();
    if (e->magic != NE_MAGIC || NE_WORD(V_CAL_RUN))
        return;
    if (NE_TONES->on == 2U && !e->again && NE_TICK - NE_TONES->seen > NE_TONES_MS)
        e->again = NE_TICK | 1U;        /* the host has gone */
    if (e->want != e->opt) {
        e->opt = e->want;
        NE_WAVE->f = 0;                 /* NE_O_CLOSE: another plan */
    }
    else if (!e->again || (int32_t)(NE_TICK - e->again) < 0)
        return;
    e->again = 0;
    if (NE_TONES->on == 1U)
        ne_start_tones();
    else
        meas_restart_dac();
}

/* ne_cmd - a handler of cmd.s cmd_table: r0 = request, r1 = its length, r2 = room for the answer;
 * r0 = status and r1 = bytes come back as one 64-bit number. */
uint64_t ne_cmd(const uint8_t *req, uint32_t len, uint8_t *out)
{
    uint32_t a;

    if (len < 3U)
        return ne_ans(S_BAD_ARG, 0);
    if (NE->magic != NE_MAGIC)          /* no capture yet */
        return ne_ans(S_NOT_NOW, 0);
    a = req[1] | (uint32_t)req[2] << 8;
    switch (req[0]) {
    case 0:
        if (len < 5U)
            break;
        return ne_ans(S_OK, ne_send(a | (uint32_t)req[3] << 16 | (uint32_t)req[4] << 24, out));
    case 1:
        return ne_ans(S_OK, ne_send_now(out));
    case 3:
        ne_run(a);
        return ne_ans(S_OK, 0);
    case 4:
        if (NE_WORD(V_CAL_RUN))
            return ne_ans(S_NOT_NOW, 0);
        NE->again = (NE_TICK + a) | 1U;         /* (0 = not asked) */
        return ne_ans(S_OK, 0);
    case 5:
        if (NE_WORD(V_CAL_RUN))
            return ne_ans(S_NOT_NOW, 0);
        NE->want = a;
        return ne_ans(S_OK, 0);
    case 6:
        if (NE_WORD(V_CAL_RUN))
            return ne_ans(S_NOT_NOW, 0);
        if (a) {
            NE_W(NE_LOG) = 0;
            NE->lseq = NE_W(OWN_FUNC + MF_PSEQ);
        }
        NE->log = a != 0U;
        return ne_ans(S_OK, 0);
    case 7: {
        uint32_t n = NE_W(NE_LOG), k = 0;       /* (what a calibration left there may be any number) */

        n = n > NE_LOGS ? 0U : n;
        for (ne_put(out, &n, 4); a + k < n && k < (NE_OUT - 4U) / 16U; k++) {
            uint32_t x[4];

            for (uint32_t j = 0; j < 4U; j++)
                x[j] = NE_W(NE_LOG + 16U * (a + k + 1U) + 4U * j);
            ne_put(out + 4U + 16U * k, x, sizeof x);
        }
        return ne_ans(S_OK, 4U + 16U * k);
    }
    case 9: {
        const struct ne_clips *c = NE_CLIPS;
        uint8_t *o = ne_put(out, c, 36);

        if (c->magic != NE_CLIPS_MAGIC)
            return ne_ans(S_NOT_NOW, 0);
        for (; a < c->n && a < NE_CLIP_NS && (uint32_t)(o - out) + sizeof c->p[0] <= NE_OUT; a++)
            o = ne_put(o, &c->p[a], sizeof c->p[0]);
        return ne_ans(S_OK, (uint32_t)(o - out));
    }
    case 10: {
        const struct ne_clips *c = NE_CLIPS;

        if (c->magic != NE_CLIPS_MAGIC)
            return ne_ans(S_NOT_NOW, 0);
        ne_put(ne_put(out, &c->sn, 4), c->st, sizeof c->st);
        return ne_ans(S_OK, 4U + sizeof c->st);
    }
    case 11:
    case 12:
    case 13: {
        const uint32_t what = req[0] - 10U;
        uint32_t st;

        if (len != (what == 1U ? 4U : what == 2U ? 7U : 3U))
            break;
        st = gc_usb(what, what == 1U ? a | (uint32_t)req[3] << 16 : what == 2U ? *(const ne_any *)(req + 3) : 0U);
        if (st)
            return ne_ans(st, 0);
        ne_put(out, (const void *)(uintptr_t)(OWN_GC + GC_RAW), RAW_SIZE);
        return ne_ans(S_OK, RAW_SIZE);
    }
    case 14: {
        const uint32_t leads = req[1], step = req[2];

        if (len != 3U || leads >= NE_SETS || step > 3U)
            break;
        a = step == 3U ? S_OK : au_usb(leads, step);
        return ne_ans(a, ne_send_leads(out));
    }
    case 15: {
        const union { uint32_t u; float f; } f = { len == 7U ? *(const ne_any *)(req + 3) : 0U };
        float o[6];

        if (req[1] >= NE_SETS || !(f.f >= 20.0f && f.f <= 1e5f))
            break;
        if (!ne_clip_zy(f.f, 0, req[1], o))
            return ne_ans(S_NOT_NOW, 0);
        ne_put(out, o, 16);
        return ne_ans(S_OK, 16);
    }
    case 16:
    case 17:
    case 18:
    case 19:
        return ne_tones_cmd(req, len, out);
    default:
        break;
    }
    return ne_ans(S_BAD_ARG, 0);
}
