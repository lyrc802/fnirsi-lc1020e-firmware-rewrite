/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_hw.c - the measurement engine starts the generator and the capture: fn_08009f10 (every restart, whoever asks)
 * calls ne_start_table and ne_start_run. Registers: N32G45x user manual.
 *
 * TIM8 steps the DAC table, TIM1 CC3 triggers the three ADCs, TIM5 (1 us, never stopped) starts both on one clock:
 * the DAC and the ADCs stand in the same phase after every start. The DMA channels are on before the timers run, so V
 * and I begin with the same sample. */
#include "eng.h"
#ifndef NE_HOST

#define HW_TIM1         0x40012C00U
#define HW_TIM8         0x40013400U
#define HW_ADC1         0x40020800U
#define HW_ADC2         0x40020C00U
#define HW_ADC3         0x40021800U
#define HW_DAC1         0x40007408U             /* DAC_DR12CH1 */
#define HW_APB2PRST     0x4002100CU
#define HW_AHBPRST      0x40021028U
#define HW_TABLE        NE_DAC                  /* FP_NMAX halfwords */
#define HW_REQ          0x200011C4U             /* not 0 = somebody wants the capture started again (eng_meas.c) */
#define HW_16BIT        0x2580U                 /* DMA CHCFG: halfwords, memory counts up, priority high */
#define HW_CTRL2        0x00040100U             /* ADC: DMA, triggered by TIM1 CC3 */

void fn_080079ac(uint32_t mode, uint32_t value);       /* periph_34.s, periph_35.s: the clock of all ADCs; their 1 MHz one */
void fn_0800b290(uint32_t source, uint32_t divider);
float lvl_apply(void);                          /* view.s: the level, within the limit of the part */
float sine_radians(float x);
uint32_t gc_drive(void);                        /* eng_cal.c: the test level held, 0 = none */

static void hw_reset(uint32_t reg, uint32_t bit)
{
    REG(reg) |= bit;
    REG(reg) &= ~bit;
}

/* hw_timer - reset: stopped at 0, not a slave; then its period, loaded by an update. */
static void hw_timer(uint32_t t, uint32_t bit, uint32_t psc, uint32_t ar)
{
    hw_reset(HW_APB2PRST, bit);
    REG(t + 0x2CU) = ar;
    REG(t + 0x28U) = psc;
    REG(t + 0x14U) = 1;
}

static void hw_channel(uint32_t ch, uint32_t cfg, uint32_t from, uint32_t to, uint32_t n)
{
    REG(ch) &= ~DMA_CHEN;
    REG(ch) = cfg | DMA_CIRC;
    REG(ch + 4U) = n;
    REG(ch + 8U) = from;
    REG(ch + 12U) = to;
}

/* hw_wait - until (register & bit) is want; a chip that never gets there must not hang the meter. */
static void hw_wait(uint32_t reg, uint32_t bit, uint32_t want)
{
    for (uint32_t j = 0; j < 100000U && (REG(reg) & bit) != want; j++)
        ;
}

/* hw_adc - one input, 13.5 clocks (sample = 2: 1.5 clocks read codes near 2048 wrong), calibrated. */
static void hw_adc(uint32_t adc, uint32_t bit, uint32_t input)
{
    hw_reset(HW_AHBPRST, bit);
    REG(adc + 0x60U) = 0x28;
    REG(adc + 0x04U) = 0;
    REG(adc + 0x08U) = HW_CTRL2;
    REG(adc + 0x2CU) = 0;                       /* one conversion a trigger */
    REG(adc + 0x10U) = input == 1U ? 0 : 2U << 3U * input;      /* ADC3: 1.5 clocks as ever, only its size counts */
    REG(adc + 0x34U) = input;
    REG(adc + 0x08U) = HW_CTRL2 | 1U;
    hw_wait(adc + 0x58U, 0x20, 0x20);
    REG(adc + 0x08U) = HW_CTRL2 | 5U;
    hw_wait(adc + 0x08U, 4, 0);
    REG(adc + 0x08U) = HW_CTRL2 | 0x00500001U;  /* the trigger on */
}

/* hw_play - TIM8 ready to play the m entries of the table, one every step ticks; the DAC at rest on entry 0. */
static void hw_play(uint32_t m, uint32_t step)
{
    const uint32_t two = !(step & 1U);

    REG(HW_DAC1) = *(const uint16_t *)HW_TABLE;
    REG(0x40020404U) = 0xF00;                   /* the channel's flags */
    hw_channel(DMA2_CH3, HW_16BIT | 0x10U, HW_DAC1, HW_TABLE, m);    /* to the DAC, without an interrupt */
    REG(DMA2_CH3) |= DMA_CHEN;
    hw_timer(HW_TIM8, 1U << 13, two, (step >> two) - 1U);       /* (at 20 Hz a step is more than 65536 ticks / 2) */
    REG(HW_TIM8 + 0x04U) = 0x20;                /* an update steps the DAC */
}

/* ne_start_table - the DAC at rest on entry 0, the table of the plan (eng_freq.c), TIM8 ready. */
void ne_start_table(uint32_t freq)
{
    uint16_t *const tab = (uint16_t *)HW_TABLE;
    const struct ne_wave *const w = ne_wave(freq);
    const uint32_t m = w->m, step = NE_TURN(w) * w->per / (w->k * m);
    uint32_t clamped = 0;
    union { uint32_t u; float f; } test;
    float a, mid;

    NE->tn = NE->neg = 0;
    hw_reset(HW_APB2PRST, 1U << 13);
    REG(DMA2_CH3) &= ~DMA_CHEN;
    a = lvl_apply();
    test.u = gc_drive();
    a = 2047.5f * (test.u ? test.f : a) / (freq < 100000U ? 2.34f : 2.1f);
    mid = NE_F(V_BIAS) * 620.0f + 2047.5f;
    for (uint32_t j = 0; j < m; j++) {
        const int32_t x = (int32_t)(sine_radians(6.2831855f * (float)(j * w->per % m) / (float)m) * a + mid);
        const int32_t y = x < 0 ? 0 : x > 4095 ? 4095 : x;

        clamped += x != y;
        tab[j] = (uint16_t)y;
    }
    NE->m.drive = test.u;
    NE->m.clamped = clamped != 0U;
    NE->td = (uint16_t)(2.0f * mid + 0.5f);
    NE->tn = NE->dn = (uint16_t)m;
    for (uint32_t j = 0; j < m; j++)
        if (tab[j] > NE->td || (uint32_t)NE->td - tab[j] > 4095U)
            NE->tn = 0;                         /* no room the other way round */
    hw_play(m, step);
}

/* hw_run - everything else, then both timers at the next microsecond: a conversion every a ticks, n in a half of the buffers;
 * w: the plan, 0 = many sines (eng.h struct ne_tones). */
static void hw_run(uint32_t a, uint32_t n, const struct ne_wave *w)
{
    const uint32_t all = 2U * n;                /* a batch and the next */

    hw_timer(HW_TIM1, 1U << 11, 0, a - 1U);
    REG(HW_TIM1 + 0x1CU) = 0x78;                /* channel 3 marks the sample; where, it takes over with an update: */
    REG(HW_TIM1 + 0x3CU) = 1;
    REG(HW_TIM1 + 0x30U) = n - 1U;           /*   every n conversions, so between two halves (struct ne_shift) */
    REG(HW_TIM1 + 0x14U) = 1;
    REG(HW_TIM1 + 0x20U) = 0x100;
    /* the ADCs from the 144 MHz bus / 2, as the vendor's start (fn_08007bdc) had it: after a reset it is / 1, twice what they
     * are made for, and every sample is noisy (2026-12-24, 25). Nothing else sets it. */
    fn_080079ac(0, 1);
    fn_0800b290(0x400, 0x3800);
    hw_adc(HW_ADC1, 1U << 12, 3);
    hw_adc(HW_ADC2, 1U << 13, 4);
    hw_adc(HW_ADC3, 1U << 14, 1);
    /* no trigger comes yet; a conversion left over would move one channel by an item: then once more */
    for (uint32_t j = 0; j < 4U; j++) {
        hw_channel(DMA1_CH1, HW_16BIT, HW_ADC1 + 0x4CU, CAP_V, all);
        hw_channel(DMA1_CH8, HW_16BIT, HW_ADC2 + 0x4CU, CAP_I, all);
        hw_channel(DMA2_CH5, 0x580, HW_ADC3 + 0x4CU, CAP_3, all);
        REG(0x40020004U) = 0xF000000FU;         /* their flags */
        if (w)
            ne_arm(w);
        else
            ne_arm_tones();
        REG(DMA1_CH1) |= DMA_CHEN;
        REG(DMA1_CH8) |= DMA_CHEN;
        REG(DMA2_CH5) |= DMA_CHEN;
        for (volatile uint32_t x = 0; x < 50U; x++)
            ;
        if (REG(DMA1_CH1 + 4U) == all && REG(DMA1_CH8 + 4U) == all && REG(DMA2_CH5 + 4U) == all)
            break;
    }
    REG(HW_TIM1 + 0x04U) = 0x10;                /* its start is a trigger */
    REG(HW_TIM8 + 0x08U) = TIM8_SM_TIM1;        /* ... that TIM8 waits for */
    REG(HW_TIM1 + 0x44U) = 0x8000;
    REG(HW_TIM1 + 0x08U) = TIM1_SM_GEN;         /* and TIM1 starts at the next update of TIM5 */
}

/* ne_start_run - the capture of the plan. */
void ne_start_run(void)
{
    struct ne_meas *const m = &NE->m;
    const struct ne_wave *const w = NE_WAVE;

    hw_run(w->a / ne_avg(w), w->n, w);
    NE_B(HW_REQ) = 0;
    m->freq = NE_W(V_FREQ);
    m->level = NE_W(V_LEVEL);
    m->bias = NE_W(V_BIAS);
}

/* ne_start_tones - the table the host has sent goes to the generator, the capture beside it. */
void ne_start_tones(void)
{
    const struct ne_tones *const t = NE_TONES;
    const uint16_t *const from = (const uint16_t *)(const void *)NE_TONES_SUM;

    NE->tn = NE->neg = 0;
    hw_reset(HW_APB2PRST, 1U << 13);
    REG(DMA2_CH3) &= ~DMA_CHEN;
    for (uint32_t j = 0; j < t->m; j++)
        ((uint16_t *)HW_TABLE)[j] = from[j];
    ne_tones_go(t->skip, t->rounds);
    hw_play(t->m, t->step);
    hw_run(t->a, NE_BATCH, 0);
}
#endif
