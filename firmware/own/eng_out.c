/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_out.c - the log of the readings in RAM (C_ENG 6 / 7). */
#include "eng.h"

/* ne_log - see eng.h. */
void ne_log(void)
{
    struct ne_eng *e = NE;
    const uint32_t w = NE_W(OWN_FUNC + MF_PSEQ), screen = NE_WORD(V_SCREEN), n = NE_W(NE_LOG);
    uint32_t at;

    if (!e->log)
        return;
    if (NE_WORD(V_CAL_RUN) || NE_W(OWN_AMP + AM_ST) || (screen != 1U && screen != 2U)) {
        e->log = 0;
        return;
    }
    if (w == e->lseq || n >= NE_LOGS)
        return;
    e->lseq = w;
    at = NE_LOG + 16U * (n + 1U);
    NE_W(at) = NE_TICK;
    NE_W(at + 4U) = NE_W(V_Z);
    NE_W(at + 8U) = NE_W(V_THETA);
    NE_W(at + 12U) = e->core.wn | (e->core.parts & 0xFFU) << 16 | (uint32_t)e->core.codes << 24;
    NE_W(NE_LOG) = n + 1U;
}
