/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md. */
/* eng_host.h - eng_*.c on the Mac (tests/test_eng_host.py), included by eng.h: the registers they read as
 * plain variables (they live in eng_isr.c, which defines NH as nothing), the DSP instructions in plain C.
 * Not part of the firmware. */
#ifndef ENG_HOST_H
#define ENG_HOST_H

#ifndef NH
#define NH extern
#endif

NH struct ne_eng ne_host;
NH struct ne_wave nh_wave;
#define NE_WAVE         (&nh_wave)
NH struct ne_shift nh_shift;
#define NE_SHIFT        (&nh_shift)
NH struct ne_tones nh_tones;
#define NE_TONES        (&nh_tones)
NH uint32_t nh_sums[2 * NE_TONES_N];
#define NE_TONES_SUM    nh_sums
NH uint32_t nh_cc3;                         /* TIM1 CCDAT3 */
#define NE_CC3          nh_cc3
NH uint32_t nh_taken;                       /* TIM1 STS: here an update is always over before the interrupt */
#define NE_TAKEN        (*(nh_taken = 1, &nh_taken))
NH uint32_t nh_sts, nh_sts_late;           /* INTSTS; what it reads once the flags were cleared (a torn batch) */
NH uint32_t nh_dacnum, nh_ch, nh_txnum, nh_ar, nh_tick, nh_codes, nh_level, nh_bias, nh_dc, nh_cal;
NH uint32_t nh_freq, nh_speed, nh_sbeep, nh_screen, nh_lock, nh_parts;
NH float nh_ser, nh_sep;                   /* PR_SER, EN_SEP */
NH uint32_t nh_irq, nh_again;             /* the interrupt is on; restarts of the generator */
NH uint16_t nh_buf[3][256] __attribute__((aligned(4)));    /* V, I, ADC3 */

#define NE_STS          nh_sts
#define NE_CLEAR(f)     ((void)(f), nh_sts = nh_sts_late)
#define NE_CH           nh_ch
#define NE_RAISE()      ne_irq2()
#define NE_TXNUM        nh_txnum
#define NE_DACNUM       nh_dacnum
#define NE_AR           nh_ar
#define NE_HALF(b, o)   ((const ne_word *)&nh_buf[((b) - CAP_V) / 0x200U][o])
#define NE_TICK         nh_tick
#define NE_CODES        nh_codes
#define NE_WORD(a)      nh_word(a)
#define NE_FLOAT(a)     (*((a) == OWN_PREC + PR_SER ? &nh_ser : &nh_sep))
#define NE_IRQ_OFF(b)   ((void)(b), nh_irq = 0)
#define NE_IRQ_ON(b)    ((void)(b), nh_irq = 1)
#define meas_restart_dac()      nh_restart()
void nh_restart(void);                  /* eng_meas.c */

/* the meter's RAM, for eng_meas.c (NE_WORD above has its own few variables: a test sets both) */
NH uint8_t nh_ram[0x24000] __attribute__((aligned(8)));
NH uint32_t nh_shows;                   /* publishes shown */
#define NE_W(a)         (*(volatile uint32_t *)(void *)&nh_ram[(a) - 0x20000000U])
#define NE_F(a)         (*(volatile float *)(void *)&nh_ram[(a) - 0x20000000U])
#define NE_H(a)         (*(volatile uint16_t *)(void *)&nh_ram[(a) - 0x20000000U])
#define NE_B(a)         (*(volatile uint8_t *)&nh_ram[(a) - 0x20000000U])

static inline uint32_t gc_usb(uint32_t what, uint32_t x) { (void)what; (void)x; return 0; }
static inline uint32_t gc_gain(struct ne_cf z, struct ne_cf *f) { (void)z; (void)f; return 0; }
static inline void ne_a_fcal(uint32_t freq, uint32_t *w) { w[0] = w[1] = freq; w[2] = 1; w[3] = 0; }
static inline uint32_t ne_a_cal(uint32_t freq, float *x)
{
    float a = x[2];

    (void)freq;
    x[0] = x[3];
    x[1] = x[4];
    x[2] = x[5];
    x[3] = a;
    return 0;
}
static inline uint32_t ne_a_lead(uint32_t a, uint32_t b, uint32_t level, float *x, float w, float f)
{
    (void)a; (void)b; (void)level; (void)x; (void)w; (void)f;
    return 0;
}
static inline float meas_deg(float y, float x) { return __builtin_atan2f(y, x) * 57.29578f; }
static inline uint32_t fn_0800a030(void) { return 110000000U; }
static inline void own_cmp_judge(void) { }
static inline void own_ah_tail(void) { nh_shows++; }
static inline void ds_hold(uint32_t on) { NE_W(V_HOLD) = on; NE_B(0x200011C4U) = 1; }
static inline void nh_setters(void)
{
    nh_codes = NE_B(0x200011C5U) | (uint32_t)NE_B(0x200011C6U) << 8 | (uint32_t)NE_B(0x200011C8U) << 16;
}
#define fn_0800b164()           nh_setters()
#define fn_0800af58()           nh_setters()
#define fn_080093b8(c8)         ((void)(c8), nh_setters())

static inline uint32_t nh_word(uint32_t a)
{
    return a == V_LEVEL ? nh_level : a == V_BIAS ? nh_bias : a == V_FREQ ? nh_freq : a == V_SPEED ? nh_speed : a == V_SBEEP ? nh_sbeep :
           a == V_SCREEN ? nh_screen : a == OWN_GC + GC_LOCK ? nh_lock : a == OWN_FUNC + MF_PCHG ? nh_parts :
           a == OWN_FUNC + MF_BIASP ? nh_dc : nh_cal;
}

static inline float own_fact(uint32_t word) { return (float)word; }

static inline int32_t nh_b(int32_t x) { return (int16_t)x; }
static inline int32_t nh_t(int32_t x) { return x >> 16; }

static inline int64_t __smlald(int32_t a, int32_t b, int64_t s)
{
    return s + (int64_t)nh_b(a) * nh_b(b) + (int64_t)nh_t(a) * nh_t(b);
}

static inline int32_t __smlad(int32_t a, int32_t b, int32_t s)
{
    return s + nh_b(a) * nh_b(b) + nh_t(a) * nh_t(b);
}

static uint32_t nh_ge;                  /* the GE flags, a halfword each */

static inline uint32_t __usub16(uint32_t a, uint32_t b)
{
    nh_ge = ((a & 0xFFFFU) >= (b & 0xFFFFU) ? 0xFFFFU : 0U) | (a >> 16 >= b >> 16 ? 0xFFFF0000U : 0U);
    return 0;
}

static inline uint32_t __sel(uint32_t a, uint32_t b)
{
    return (a & nh_ge) | (b & ~nh_ge);
}

#endif
