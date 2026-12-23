/* Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md. */
/* eng_host.h - eng_*.c on the Mac (tests/test_eng_host.py), included by eng.h: the registers they read as
 * plain variables (they live in eng_isr.c, which defines NH as nothing), the DSP instructions in plain C.
 * Not part of the firmware. */
#ifndef ENG_HOST_H
#define ENG_HOST_H

#ifndef NH
#define NH extern
#endif

NH struct ne_eng ne_host;
NH uint32_t nh_sts, nh_sts_late;           /* INTSTS; what it reads once the flags were cleared (a torn batch) */
NH uint32_t nh_ch, nh_txnum, nh_ar, nh_tick, nh_codes, nh_level, nh_bias, nh_dc, nh_cal;
NH uint32_t nh_freq, nh_speed, nh_screen, nh_lock, nh_parts;
NH float nh_ser, nh_sep;                   /* PR_SER, EN_SEP */
NH uint32_t nh_irq, nh_again;             /* the interrupt is on; restarts of the generator */
NH uint16_t nh_buf[3][256] __attribute__((aligned(4)));    /* V, I, ADC3 */

#define NE_STS          nh_sts
#define NE_CLEAR(f)     ((void)(f), nh_sts = nh_sts_late)
#define NE_CH           nh_ch
#define NE_TXNUM        nh_txnum
#define NE_AR           nh_ar
#define NE_HALF(b, o)   ((const ne_word *)&nh_buf[((b) - CAP_V) / 0x200U][o])
#define NE_TICK         nh_tick
#define NE_CODES        nh_codes
#define NE_WORD(a)      nh_word(a)
#define NE_FLOAT(a)     (*((a) == OWN_PREC + PR_SER ? &nh_ser : &nh_sep))
#define NE_IRQ_OFF(b)   ((void)(b), nh_irq = 0)
#define NE_IRQ_ON(b)    ((void)(b), nh_irq = 1)
#define NE_NO_PLAN()    ((void)0)
#define meas_restart_dac()      ((void)nh_again++)

static inline uint32_t nh_word(uint32_t a)
{
    return a == V_LEVEL ? nh_level : a == V_BIAS ? nh_bias : a == V_FREQ ? nh_freq : a == V_SPEED ? nh_speed :
           a == V_SCREEN ? nh_screen : a == OWN_OCAL + OCS_LOCK ? nh_lock : a == OWN_FUNC + MF_PCHG ? nh_parts :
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
