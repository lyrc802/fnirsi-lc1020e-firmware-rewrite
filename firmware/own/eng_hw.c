/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_hw.c - `make eng` only: the new engine starts the generator and the capture itself (option 8, eng_meas.c).
 *
 * fn_08009f10 (every restart, whoever asks) calls ne_start_table and ne_start_run in place of own_dac_setup and
 * fn_08007bdc; both pass the call on to those two while the old engine measures. Registers: N32G45x user manual; the
 * end state is the same as after the old start, so either engine can follow the other (tests/test_own_eng.py e12).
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
#define HW_TABLE        NE_DAC                  /* 180 halfwords */
#define HW_REQ          0x200011C4U             /* 1: the old engine still has to start its capture */
#define HW_16BIT        0x2580U                 /* DMA CHCFG: halfwords, memory counts up, priority high */
#define HW_CTRL2        0x00040100U             /* ADC: DMA, triggered by TIM1 CC3 */

float lvl_apply(void);                          /* view.s: the level, within the limit of the part */
float sine_radians(float x);
uint32_t own_dac_null(uint16_t *table, uint32_t n, uint32_t k);        /* meas.s: folding overtones out -> entries */
uint32_t ocal_damp_now(void);                   /* ocal.s: the sweep's test level in a locked cell, 0 = none */
void ocal_dac_note(uint32_t level, uint32_t clamped);
void own_dac_setup(uint32_t freq, float level);
void fn_08007bdc(void);

/* hw_mine - may this start be ours? A lock or a calibration that began since the last pass is the old engine's. */
static int hw_mine(void)
{
    return NE->m.own && ne_mine(NE);
}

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

/* ne_start_table - the DAC at rest on entry 0, one period (or more, own_dac_null) in the table, TIM8 ready. */
void ne_start_table(uint32_t freq, float level)
{
    uint16_t *const tab = (uint16_t *)HW_TABLE;
    uint32_t n, all, clamped = 0;
    union { uint32_t u; float f; } test;
    float a, mid;

    NE->tn = NE->neg = 0;
    if (!hw_mine()) {
        own_dac_setup(freq, level);
        return;
    }
    hw_reset(HW_APB2PRST, 1U << 13);
    REG(DMA2_CH3) &= ~DMA_CHEN;
    n = own_fplan(freq);
    a = lvl_apply();
    test.u = ocal_damp_now();
    a = 2047.5f * (test.u ? test.f : a) / (freq < 100000U ? 2.34f : 2.1f);
    mid = NE_F(V_BIAS) * 620.0f + 2047.5f;
    for (uint32_t j = 0; j < n; j++) {
        const int32_t x = (int32_t)(sine_radians(6.2831855f * (float)j / (float)n) * a + mid);
        const int32_t y = x < 0 ? 0 : x > 4095 ? 4095 : x;

        clamped += x != y;
        tab[j] = (uint16_t)y;
    }
    ocal_dac_note(test.u, clamped);
    NE->m.drive = test.u;
    NE->m.clamped = clamped != 0U;
    all = own_dac_null(tab, n, NE_H(OWN_FUNC + MF_FPNK + 2U));
    NE->td = (uint16_t)(2.0f * mid + 0.5f);
    NE->tn = NE->dn = (uint16_t)all;
    for (uint32_t j = 0; j < all; j++)
        if (tab[j] > NE->td || (uint32_t)NE->td - tab[j] > 4095U)
            NE->tn = 0;                         /* no room the other way round */
    REG(HW_DAC1) = tab[0];
    REG(0x40020404U) = 0xF00;                   /* the channel's flags */
    hw_channel(DMA2_CH3, HW_16BIT | 0x12U, HW_DAC1, HW_TABLE, all);    /* to the DAC; its interrupt serves the old engine */
    REG(DMA2_CH3) |= DMA_CHEN;
    hw_timer(HW_TIM8, 1U << 13, 1, NE_W(OWN_FUNC + MF_FPP) / n - 1U);
    REG(HW_TIM8 + 0x04U) = 0x20;                /* an update steps the DAC */
}

/* ne_start_run - everything else, then both timers at the next microsecond. */
void ne_start_run(void)
{
    struct ne_meas *const m = &NE->m;
    const uint32_t k = NE_H(OWN_FUNC + MF_FPNK + 2U), p = NE_W(OWN_FUNC + MF_FPP);

    if (!hw_mine()) {
        fn_08007bdc();
        return;
    }
    hw_timer(HW_TIM1, 1U << 11, 0, k * p / 64U / ne_many(k, k * p / 64U) - 1U);
    REG(HW_TIM1 + 0x1CU) = 0x70;                /* channel 3 marks the sample */
    REG(HW_TIM1 + 0x3CU) = 1;
    REG(HW_TIM1 + 0x20U) = 0x100;
    hw_adc(HW_ADC1, 1U << 12, 3);
    hw_adc(HW_ADC2, 1U << 13, 4);
    hw_adc(HW_ADC3, 1U << 14, 1);
    /* no trigger comes yet; a conversion left over would move one channel by an item: then once more */
    for (uint32_t j = 0; j < 4U; j++) {
        hw_channel(DMA1_CH1, HW_16BIT, HW_ADC1 + 0x4CU, CAP_V, 256);
        hw_channel(DMA1_CH8, HW_16BIT, HW_ADC2 + 0x4CU, CAP_I, 256);
        hw_channel(DMA2_CH5, 0x580, HW_ADC3 + 0x4CU, CAP_3, 256);
        REG(0x40020004U) = 0xF000000FU;         /* their flags */
        ne_arm(k, p);
        REG(DMA1_CH1) |= DMA_CHEN;
        REG(DMA1_CH8) |= DMA_CHEN;
        REG(DMA2_CH5) |= DMA_CHEN;
        for (volatile uint32_t w = 0; w < 50U; w++)
            ;
        if (REG(DMA1_CH1 + 4U) == 256U && REG(DMA1_CH8 + 4U) == 256U && REG(DMA2_CH5 + 4U) == 256U)
            break;
    }
    REG(HW_TIM1 + 0x04U) = 0x10;                /* its start is a trigger */
    REG(HW_TIM8 + 0x08U) = TIM8_SM_TIM1;        /* ... that TIM8 waits for */
    REG(HW_TIM1 + 0x44U) = 0x8000;
    REG(HW_TIM1 + 0x08U) = TIM1_SM_GEN;         /* and TIM1 starts at the next update of TIM5 */
    NE_B(HW_REQ) = 0;
    m->freq = NE_W(V_FREQ);
    m->level = NE_W(V_LEVEL);
    m->bias = NE_W(V_BIAS);
}
#endif
