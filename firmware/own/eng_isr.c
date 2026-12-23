/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_isr.c - the new measurement engine, capture side (engine-plan.md A and B). */
#include "eng.h"

/* ne_init - the engine's state as after a start. */
void ne_init(void)
{
    struct ne_eng *e = NE;

    e->state = 0;
    e->k = 0;
    e->hz = 0.0f;
    e->head = 0;
    e->magic = NE_MAGIC;
}

/* ne_plan - a frequency set: hz as made, k periods in a batch. Nothing taken before it counts any
 * more. Returns the length of a batch in seconds. */
float ne_plan(float hz, uint32_t k)
{
    struct ne_eng *e = NE;

    e->state++;
    e->hz = hz;
    e->k = k;
    return (float)k / hz;
}
