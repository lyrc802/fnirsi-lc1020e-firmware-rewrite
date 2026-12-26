/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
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
 *   8, open u16            nothing: measure the clips' Short (0) or Open (1), + 2 = and keep it; status 3 = not now
 *   9, first u16           36 bytes of ne_clips, then its points from number first on, as many as fit
 *   10, 0 u16              u32: gain steps done of the clips' run; then the 21 of them, 12 bytes each (eng.h ne_gstep)
 *   11, x u16, x2 u8       hold the gains c5 | c6 << 8 | c8 << 16 (0xFFFFFF: let go; eng_cal.c gc_usb)
 *   12, 0 u16, level f32   hold this test level while gains are held (0: the one set on the screen)
 *   13, 0 u16              just look; all three answer with the raw record of the last reading, 64 bytes (own.inc RW_..)
 * tools: tests/eng_host.py has the records, lc1020e/tools/ppm/e3_rec.py reads them.
 */
#include "eng.h"

#define NE_OUT          511U            /* answer data after the status byte (cmd.s DATA_MAX) */

typedef uint32_t ne_any __attribute__((aligned(1), may_alias));      /* a word at any address */

uint32_t gc_usb(uint32_t what, uint32_t x);     /* eng_cal.c */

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

/* ne_step - once per main-loop pass: the estimate, and the restart asked for by request 4 or 5. */
void ne_step(void)
{
    struct ne_eng *e = NE;

    ne_core_run();
    ne_log();
    if (e->magic != NE_MAGIC || NE_WORD(V_CAL_RUN))
        return;
    if (e->want != e->opt) {
        e->opt = e->want;
        NE_NO_PLAN();
    } else if (!e->again || (int32_t)(NE_TICK - e->again) < 0)
        return;
    e->again = 0;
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
    case 8:
        return ne_ans(ne_clip_begin(a) ? S_OK : S_NOT_NOW, 0);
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
    default:
        break;
    }
    return ne_ans(S_BAD_ARG, 0);
}
