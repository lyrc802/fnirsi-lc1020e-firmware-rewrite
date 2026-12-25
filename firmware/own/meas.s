@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ meas.s - what surrounds the measurement engine (own/eng_*.c). Part of the FNIRSI LC1020E firmware rewrite.
@
@ - own_measure: the call of the main loop (system_40.s 0x080281D4, in place of fn_0800a068): the engine's pass;
@ - the frequency plan: own_fplan / fp_calc (DAC table, sampling, periods in a batch), own_fact (the frequency made),
@   own_fcal (the calibrated frequencies around it), own_dac_null (overtones that would fold), own_metro_setup (TIM5);
@ - the compensation of a reading (eng_shim.s calls it): meas_cal / meas_compl, the complex open / short with FNIRSI's
@   references as magnitude breakpoints (S4.1, S4.2 option (K)): FNIRSI's factory table; never on screen 3, whose
@   values cal.s stores in V1.1's format;
@ - PREC helpers cal.s uses (prec_push, prec_hampel), the steps of the FREQ / LEVEL keys, small functions.
@
@ OWN_MEAS (0x100 bytes; own_start clears it): only MO_TARM (own.inc), MO_BIAS, MO_SEQ and MO_OVL are in use, all
@ written by eng_meas.c.
@ Helpers called by eng_shim.s get r4 = OWN_MEAS and r5 = V_BLOCK and may use s16..s31 (eng_shim.s saves them);
@ each states the other registers it changes.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

@ ---- vendor words, as offsets from V_BLOCK = 0x2000057C ----
	.equ	VB_LEVEL,	0xBBC		@ 0x20001138 level (float volts)
	.equ	F_LVL02,	0x3E4CCCCD	@ 0.2 V
	.equ	F_LVL035,	0x3EB33333	@ 0.35 V: the highest with the offset
	.equ	VB_BIAS,	0xBC0		@ 0x2000113C bias (float volts)
	.equ	VB_FREQ,	0xBC8		@ 0x20001144 frequency, Hz
	.equ	VB_SPEED,	0xBD4		@ 0x20001150 speed 0 / 1 / 2
	.equ	VB_RANGE,	0xBD0		@ 0x2000114C range 0 auto, 1..4 forced
	.equ	VB_CIRCUIT,	0xBD8		@ 0x20001154 circuit 0 auto, 1 series, 2 parallel
	.equ	VB_SCREEN,	0xBEC		@ 0x20001168 screen
@ ---- result words, as offsets from V_RES = 0x20004D7C (the base fn_0800a068 uses) ----
	.equ	V_RES,		0x20004D7C
	.equ	VR_CALT,	0x364		@ 0x200050E0 calibration type (0 short)
@ ---- other addresses ----
	.equ	EXP_MASK,	0x7F800000	@ exponent field of a float: all ones = Inf or NaN
	.equ	F_1E10,		0x501502F9	@ 1e10, the vendor's "0L" value (measure_33.s .L0800a7e4)
	.equ	F_OPENDEF,	0x5368D4A5	@ 1e12: the default open entry (app_02.s .L0800b630)
	.equ	PH_OFF,		0x2D0		@ phase entries: + 0x2D0 from the |Z| entries (0x20000DF0)
@ ---- offsets in the float table meas_ck (stage 4) ----
	.equ	CK_180,		0		@ 180.0
	.equ	CK_D2R,		4		@ pi / 180
	.equ	CK_ZOMIN,	8		@ 1e3: the smallest usable open, ohm (cal.s keeps only a lead
					@ stray of at most 200 pF: 8 kohm at 100 kHz)
	.equ	CK_1EM12,	12		@ 1e-12 = (1e-6)^2: the guard of S4.1
	.equ	CK_TAN10,	16		@ tan 10 deg: the phase limit of a (K) reference
@ ---- offsets in the float table meas_k ----
	.equ	K_1EM4,		0		@ 1e-4
	.equ	K_HAMP,		4		@ 3.5 * 1.4826: the Hampel limit in MADs (v1.02.13)

@ own_measure - once per main-loop pass; keeps every register AAPCS requires.
	.section .text.own.meas,"ax",%progbits
	.p2align 2
	.global	own_measure
	.thumb_func
	.type	own_measure, %function
own_measure:
	b.w	ne_measure		@ the measurement engine (eng_meas.c)

	.ltorg
@ ----------------------------------------------------------------------------
@ meas_cal - for eng_shim.s ne_a_cal (r5 = V_BLOCK; s16..s18 = Re, Im, |Zbar|; s19..s21 = theta, cos,
@   sin of Zbar): the compensation by the calibration entry of frequency r0 and the level
@   (fn_080090a4) -> s19..s22 = theta, cos, sin, |Z|c and r0 = 0, or r0 = 2 for the overload set.
@   Screens 1 and 2: meas_comp (S4.1 / S4.2); where it cannot be used and on screen 3 the
@   magnitude chain of V1.1: |Z| minus the short entry (type 0 on screen 3: raw), on screens 1 / 2 the decade interpolation. Changes r0..r3, r6, r12, s0..s15, s22..s31.
@ ----------------------------------------------------------------------------
	.global	meas_cal
	.global	meas_compl
	.global	own_dac_null
	.thumb_func
	.type	meas_cal, %function
meas_cal:
	push	{r7, lr}
	ldr	r1, [r5, #VB_LEVEL]
	vmov	s0, r1
	bl	fn_080090a4		@ r0 = table entry of this frequency and level
	mov	r7, r0
	ldr	r0, [r5, #VB_SCREEN]
	cmp	r0, #3
	beq	.Lmc_s1			@ screen 3: never compensated (S4.1): the store format of V1.1
	bl	meas_comp		@ S4.1 / S4.2 (K): r0 = 1 done, 2 overload, 0 stage 1
	cmp	r0, #1
	beq	.Lmc_ok			@ s19..s22 from the compensated Zdut
	cmp	r0, #2
	beq	.Lmc_ret		@ the guard of S4.1 or a non-finite Zdut: the overload set
.Lmc_s1:
	vmov.f32	s22, s18	@ s22 = |Z|c
	ldr	r0, [r5, #VB_SCREEN]
	cmp	r0, #3
	bne	.Lmc_short
	ldr	r6, =V_RES
	ldr	r1, [r6, #VR_CALT]
	cbz	r1, .Lmc_ok		@ screen 3, type 0: the raw value for the store
.Lmc_short:
	vldr	s0, [r7]
	vsub.f32	s22, s22, s0	@ minus the short entry
	cmp	r0, #3
	beq	.Lmc_ok			@ screen 3: no interpolation
	bl	ocal_gain_on		@ the gain applied: no decade interpolation (2.1)
	cbnz	r0, .Lmc_polar
	vmov.f32	s0, s22
	mov	r0, r7
	bl	meas_interp
	vmov.f32	s22, s0
.Lmc_polar:
	bl	meas_polar		@ screens 1 and 2: |Z|c >= 0 (revision 10 item 5)
.Lmc_ok:
	movs	r0, #0
.Lmc_ret:
	pop	{r7, pc}

	.ltorg
@ ----------------------------------------------------------------------------
@ PREC helpers (v1.02.13). A ring: 9 complex values (re, im) at +0, RG_CNT values held, RG_HEAD
@   the next slot (own.inc O_PREC: PR_Z of meas.s, PR_C of cal.s).
@ prec_push - r0 = ring, r1 = pointer to (re, im): stored at RG_HEAD, the oldest replaced once 9
@   are held. Changes r1..r3, r12.
@ ----------------------------------------------------------------------------
	.global	prec_push
	.thumb_func
	.type	prec_push, %function
prec_push:
	ldr	r2, [r0, #RG_HEAD]
	cmp	r2, #9
	it	hs
	movhs	r2, #0
	add	r3, r0, r2, lsl #3
	ldr	r12, [r1]
	str	r12, [r3]
	ldr	r12, [r1, #4]
	str	r12, [r3, #4]
	adds	r2, r2, #1
	cmp	r2, #9
	it	hs
	movhs	r2, #0
	str	r2, [r0, #RG_HEAD]
	ldr	r2, [r0, #RG_CNT]
	cmp	r2, #9
	ite	lo
	addlo	r2, r2, #1
	movhs	r2, #9
	str	r2, [r0, #RG_CNT]
	bx	lr

@ ----------------------------------------------------------------------------
@ prec_medn - s0 = the median of r1 (1..9) floats from r0, r2 bytes apart (for an even count the
@   upper middle one), by insertion into a sorted copy on the stack. Changes r0, r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	prec_medn, %function
prec_medn:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #40
	movs	r3, #0			@ r3 = values sorted
.Lmn_next:
	vldr	s0, [r0]
	add	r0, r0, r2
	mov	r4, r3			@ r4 = its place, from the end
.Lmn_shift:
	cbz	r4, .Lmn_put
	subs	r5, r4, #1
	add	r6, sp, r5, lsl #2
	vldr	s1, [r6]
	vcmpe.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	ble	.Lmn_put		@ (NaN: kept where it is)
	vstr	s1, [r6, #4]		@ the larger one up by one
	mov	r4, r5
	b	.Lmn_shift
.Lmn_put:
	add	r12, sp, r4, lsl #2
	vstr	s0, [r12]
	adds	r3, r3, #1
	cmp	r3, r1
	blo	.Lmn_next
	lsrs	r3, r1, #1
	add	r12, sp, r3, lsl #2
	vldr	s0, [r12]
	add	sp, sp, #40
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ prec_hampel - the Hampel test: r0 = ring, r1 = its count (1..9), r2 = pointer to the candidate
@   (re, im). med = the component-wise median of the ring, MAD = the median of |z_k - med| ->
@   s0 = |candidate - med|^2, s1 = L^2 = max((3.5 * 1.4826 MAD)^2, 1e-4 |med|^2) (the 1 % floor
@   of meas_lim2), s4 / s5 = med. Changes r0..r3, r12, s0..s7.
@ ----------------------------------------------------------------------------
	.global	prec_hampel
	.thumb_func
	.type	prec_hampel, %function
prec_hampel:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #40		@ the distances
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	movs	r2, #8
	bl	prec_medn
	vmov.f32	s4, s0		@ s4 = med re
	adds	r0, r4, #4
	mov	r1, r5
	movs	r2, #8
	bl	prec_medn
	vmov.f32	s5, s0		@ s5 = med im
	mov	r0, r4
	mov	r1, sp
	mov	r2, r5
.Lhm_d:
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	adds	r0, r0, #8
	vsub.f32	s0, s0, s4
	vsub.f32	s1, s1, s5
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s0, s0
	vstmia	r1!, {s0}
	subs	r2, r2, #1
	bne	.Lhm_d
	mov	r0, sp
	mov	r1, r5
	movs	r2, #4
	bl	prec_medn		@ s0 = MAD
	ldr	r0, =meas_k
	vldr	s1, [r0, #K_HAMP]
	vmul.f32	s0, s0, s1
	vmul.f32	s6, s0, s0	@ (3.5 * 1.4826 MAD)^2
	vmul.f32	s7, s4, s4
	vmla.f32	s7, s5, s5
	vldr	s1, [r0, #K_1EM4]
	vmul.f32	s7, s7, s1	@ (0.01 |med|)^2
	vcmpe.f32	s6, s7
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s6, s7
	vldr	s0, [r6]
	vldr	s1, [r6, #4]
	vsub.f32	s0, s0, s4
	vsub.f32	s1, s1, s5
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vmov.f32	s1, s6
	add	sp, sp, #40
	pop	{r4, r5, r6, pc}

	.ltorg
@ ----------------------------------------------------------------------------
@ meas_deg - s0 = atan2(s0, s1) in degrees, as fn_0800a068 forms a phase: the two floats as
@   doubles, fn_08010700(d0 = y, d1 = x), times 180.0, divided by the double of the float pi
@   (0x400921FB60000000), back to float. Changes r0..r3, r12, s0..s15. Also called by cal.s
@   cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_deg
	.thumb_func
	.type	meas_deg, %function
meas_deg:
	push	{r6, r7, r8, lr}
	vmov	r6, s1			@ x
	vmov	r0, s0
	bl	float_to_double
	mov	r7, r0
	mov	r8, r1			@ r7:r8 = y
	mov	r0, r6
	bl	float_to_double
	vmov	d1, r0, r1		@ x
	vmov	d0, r7, r8		@ y
	bl	fn_08010700		@ d0 = atan2(y, x), radians
	vmov	r0, r1, d0
	movs	r2, #0
	ldr	r3, =0x40668000		@ 180.0
	bl	double_multiply
	ldr	r2, =0x60000000
	ldr	r3, =0x400921FB		@ the float pi as a double
	bl	double_divide
	bl	double_to_float
	vmov	s0, r0
	pop	{r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ meas_interp - the decade interpolation of fn_0800a068 (measure_33.s 0x0800a376..0x0800a55c),
@   written again from its formulas: s0 = |Z| minus the short entry, r0 = table entry (b1..b10
@   at +4..+0x28). Below b1: s0 / b1 * 0.01; in [b_k, b_k+1) for k = 1..8 and from b9 on (k = 9,
@   up to b10): (s0 - b_k) * S_k / (b_k+1 - b_k) + B_k with B_k = 0.01 * 10^(k-1) and S_k =
@   9 B_k (table meas_ib), the same operations in the same order as the vendor. Returns s0.
@   Changes r0..r3, s0..s5.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_interp, %function
meas_interp:
	vldr	s1, [r0, #4]		@ b1
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bcs	.Lin_up
	vdiv.f32	s0, s0, s1
	ldr	r1, =meas_ib
	vldr	s2, [r1]		@ 0.01
	vmul.f32	s0, s0, s2
	bx	lr
.Lin_up:
	adds	r1, r0, #4		@ r1 = &b_k
	ldr	r2, =meas_ib		@ r2 = &(B_k, S_k)
	movs	r3, #1			@ r3 = k
.Lin_next:
	vldr	s1, [r1]		@ b_k
	vldr	s2, [r1, #4]		@ b_k+1
	cmp	r3, #9
	beq	.Lin_use		@ the last interval: from b9 up
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bcc	.Lin_use		@ below b_k+1
	adds	r1, r1, #4
	adds	r2, r2, #8
	adds	r3, r3, #1
	b	.Lin_next
.Lin_use:
	vsub.f32	s3, s0, s1
	vldr	s4, [r2, #4]		@ S_k
	vmul.f32	s3, s3, s4
	vsub.f32	s5, s2, s1
	vdiv.f32	s3, s3, s5
	vldr	s4, [r2]		@ B_k
	vadd.f32	s0, s3, s4
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_polar - the stage-1 chain of meas_publish on screens 1 and 2
@   (revision 10): s22 = |Z|c (|Zbar| minus the short entry, then the decade
@   interpolation unless the OCAL gain was applied), s19 =
@   theta, s20 / s21 = cos / sin of Zbar. The chain's value is the complex number s22 (s20 + j
@   s21); with |Zbar| below the short entry s22 is negative, and the same number is written with
@   a magnitude >= 0: s22 = -s22, s20 = -s20, s21 = -s21 (Rs, Xs, Rp, Xp and all that follows
@   unchanged bit for bit: IEEE negation is exact) and theta - 180 for theta > 0, else theta +
@   180 (theta stays in -180..180). s22 >= 0, -0.0 or unordered: nothing changed (bpl after
@   vcmpe: N clear). Changes r0, s0, s19..s22.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_polar, %function
meas_polar:
	vcmpe.f32	s22, #0
	vmrs	APSR_nzcv, fpscr
	bpl	.Lpo_ret		@ not below 0: as it is
	vneg.f32	s22, s22
	vneg.f32	s20, s20
	vneg.f32	s21, s21
	ldr	r0, =meas_ck
	vldr	s0, [r0, #CK_180]	@ 180.0
	vcmpe.f32	s19, #0
	vmrs	APSR_nzcv, fpscr
	ite	gt
	vsubgt.f32	s19, s19, s0	@ theta > 0: theta - 180
	vaddle.f32	s19, s19, s0	@ else theta + 180
.Lpo_ret:
	bx	lr

	.ltorg
@ ============================================================================
@ own_fplan - r0 = frequency word (Hz) -> r0 = n, the DAC table entries of one period, r1 = k,
@   the signal periods in the 128 samples and their DFT bin, r3 = P = n d, d the TIM8 count (72 MHz) of one
@   DAC entry: the DAC makes 72 MHz / P exactly, and TIM1 counts k P / 64 (whole) a sample, so the
@   128 samples hold exactly k periods (S1.1). lyrc802 1.02.48: one rule for every frequency, the six
@   of the FREQ key included (fp_calc; it gives them the same n, k, P as before: 60 / 120 Hz n 150,
@   100 Hz / 1 kHz / 10 kHz n 180, 100 kHz n 36), kept in MF_FPF / MF_FPP / MF_FPNK so it is worked
@   out once per frequency. Changes r0..r3, r12.
@ ============================================================================
	.global	own_fplan
	.thumb_func
	.type	own_fplan, %function
own_fplan:
	ldr	r2, =OWN_FUNC
	cbz	r0, .Lfp_new		@ (0 marks an empty cache)
	ldr	r12, [r2, #MF_FPF]
	cmp	r12, r0
	bne	.Lfp_new
	ldrh	r0, [r2, #MF_FPNK]
	ldrh	r1, [r2, #MF_FPNK + 2]
	ldr	r3, [r2, #MF_FPP]
	bx	lr
.Lfp_new:
	push	{r4, lr}
	mov	r4, r0
	bl	fp_calc
	ldr	r2, =OWN_FUNC
	str	r4, [r2, #MF_FPF]
	str	r3, [r2, #MF_FPP]
	strh	r0, [r2, #MF_FPNK]
	strh	r1, [r2, #MF_FPNK + 2]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ fp_calc - the plan of any frequency: r0 = f (clamped to 20 .. F_MAX_HZ) -> r0 = n, r1 = k, r3 = P.
@   k = the power of two at or above f / 4500, at most 16: 1 below 4.5 kHz, 4 at 10 kHz, 16 at 50 /
@   100 kHz (sampling 128 f / k at most 800 kS/s, the vendor's 100 kHz rate).
@   P must be a multiple of q = 64 / k (TIM1 count k P / 64 whole); of those the nearest to
@   72 MHz / f (either side, the nearer first) that has an n of fp_n. k 20 instead of 16
@   (f above 36 kHz): 32 different phases of the signal are sampled instead of 8, so its overtones
@   7, 9, 15, 17, 23, 25 no longer land on the measured bin, the first one that does is the 31st;
@   P a multiple of 16, for fp_n s = 32 (its test in j n mod s is the same). 20 Hz: P 3600000, n 180,
@   k 1; 10100 Hz: P 7120, n 178 (made 10112.4 Hz); 100 kHz: P 720, n 36, k 16. No plan within 200
@   tries (never: at most 11 for any whole Hz): the 1 kHz plan. Changes r2, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fp_calc, %function
fp_calc:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	cmp	r0, #20
	it	lo
	movlo	r0, #20
	ldr	r1, =F_MAX_HZ
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	mov	r11, r0
	ldr	r4, =72000000
	add	r4, r4, r0, lsr #1
	udiv	r4, r4, r0		@ r4 = P0 = 72 MHz / f, rounded
	movw	r1, #4499
	add	r2, r0, r1
	movw	r1, #4500
	udiv	r2, r2, r1		@ f / 4500 rounded up
	cmp	r2, #16
	it	hi
	movhi	r2, #16
	movs	r5, #1			@ r5 = k
.Lfc_k:
	cmp	r5, r2
	bhs	.Lfc_q
	lsls	r5, r5, #1
	b	.Lfc_k
.Lfc_q:
	movs	r6, #64
	udiv	r6, r6, r5		@ r6 = q
	lsl	r10, r6, #1		@ r10 = s = 128 / k, the samples of one period (fp_n)
	cmp	r5, #16
	bne	.Lfc_k20
	ldr	r0, =NE_RAM + NE_OPT
	ldr	r0, [r0]
	tst	r0, #1			@ eng.h NE_O_K16: as before
	bne	.Lfc_k20
	movs	r5, #20
	movs	r6, #16
	mov	r10, #32
.Lfc_k20:
	movs	r1, #0			@ r1 = what j n of the first image that lands must be at least:
	cmp	r5, #16			@   FP_IMG / f, FP_JN at most; 0 (s 16 and less, k 20): only the
	bhs	.Lfc_need		@   orders 1 .. 4 count
	cmp	r10, #32
	blo	.Lfc_need
	ldr	r1, =FP_IMG
	udiv	r1, r1, r11
	movw	r0, #FP_JN
	cmp	r1, r0
	it	hi
	movhi	r1, r0
.Lfc_need:
	mov	r11, r1
	udiv	r7, r4, r6
	mul	r7, r7, r6		@ r7 = Pa, the multiple of q at or below P0
	add	r8, r7, r6		@ r8 = Pb, the one above
	movs	r9, #200
.Lfc_try:
	sub	r0, r4, r7
	sub	r1, r8, r4
	cmp	r0, r1
	bhi	.Lfc_b			@ Pb nearer
	mov	r3, r7
	bl	fp_n
	cbnz	r0, .Lfc_ok
	sub	r7, r7, r6
	b	.Lfc_cnt
.Lfc_b:
	mov	r3, r8
	bl	fp_n
	cbnz	r0, .Lfc_ok
	add	r8, r8, r6
.Lfc_cnt:
	subs	r9, r9, #1
	bne	.Lfc_try
	movs	r0, #180		@ (never seen) the 1 kHz plan
	movs	r5, #1
	ldr	r3, =72000
.Lfc_ok:
	mov	r1, r5
	add	sp, sp, #4
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ fp_n - r3 = P, r10 = s (samples of one period) -> r0 = the largest n in 12 .. 180 dividing P with
@   d = P / n in 20 .. 65536 whose DAC step images do not alias onto the measured bin, 0 when there
@   is none. lyrc802 1.02.48 (custom-frequency notes, "Finding"): the zero-order hold repeats the
@   sine at (j n -+ 1) f, about 1 / (j n) of it; sampled s times a period such an image lands on the
@   bin when j n mod s is 0, 2 or s - 2 (measured 2026-12-20: n 32 at 10.1 kHz, s 32, read +330 ppm /
@   -0.18 deg). Orders j 1 .. 4 are checked (higher ones lie far up and are filtered: 10050 Hz,
@   n 128, read clean); at s 8 or 4 every even order lands for any n, so only the odd ones count
@   there. Changes r1, r2, r12.
	.thumb_func
	.type	fp_n, %function
fp_n:
	cmp	r3, #240
	blo	.Lfn_none		@ (also a Pa gone below 0)
	cmp	r11, #0
	bne	.Lfm_new
	movs	r1, #20
	udiv	r0, r3, r1
	cmp	r0, #180
	it	hi
	movhi	r0, #180
.Lfn_loop:
	cmp	r0, #12
	blo	.Lfn_none
	udiv	r1, r3, r0		@ d
	mls	r2, r1, r0, r3
	cbnz	r2, .Lfn_down
	cmp	r1, #65536
	bhi	.Lfn_none		@ d only grows for smaller n
	movs	r1, #0			@ r1 = j, the image order
	movs	r12, #0			@ r12 = j n
.Lfn_j:
	adds	r1, r1, #1
	add	r12, r12, r0
	cmp	r1, #4
	bhi	.Lfn_out		@ no image of order 1 .. 4 lands on the bin: this n
	tst	r1, #1
	bne	.Lfn_chk
	cmp	r10, #8
	bls	.Lfn_j			@ an even order at s <= 8: lands for every n, not counted
.Lfn_chk:
	sub	r2, r10, #1
	and	r2, r12, r2		@ j n mod s
	cbz	r2, .Lfn_down
	cmp	r2, #2
	beq	.Lfn_down
	adds	r2, r2, #2
	cmp	r2, r10			@ j n mod s = s - 2
	beq	.Lfn_down
	b	.Lfn_j
.Lfn_down:
	subs	r0, r0, #1
	b	.Lfn_loop
.Lfn_none:
	movs	r0, #0
.Lfn_out:
	bx	lr
@ The rule of k 1, 2 and 4 (2026-12-23): a capacitor's current does not shrink with the order of an image, only
@   the analog filter takes it (1 uF: the first at 15 kHz -23 %, 99 kHz -2.5 %, 260..650 kHz up to 0.3 %, over
@   700 kHz within 0.03 %). So the FIRST order that lands counts: at least 5 and j n >= r11. n from 180
@   down (the plans that were good stay), at k 1 then from FP_NMAX down to 181.
.Lfm_new:
	push	{r4, r5, lr}
	cmp	r5, #1			@ k 1: P / 64 (ticks of 144 MHz for one of 128 samples a period) must have a
	bne	.Lfm_begin		@   divisor in 225 .. 450, the ticks of a sample at 640 .. 320 kS/s, of which
	lsrs	r2, r3, #6		@   eng_isr.c ne_many averages so many into one; under 450 it is one itself
	cmp	r2, #450
	blo	.Lfm_begin
	movs	r0, #225
.Lfm_many:
	udiv	r1, r2, r0
	mls	r1, r1, r0, r2
	cbz	r1, .Lfm_begin
	adds	r0, r0, #1
	cmp	r0, #450
	bls	.Lfm_many
	b	.Lfm_none
.Lfm_begin:
	movs	r4, #12			@ r4 = the smallest n of this pass
	movs	r1, #20
	udiv	r0, r3, r1
	cmp	r0, #180
	it	hi
	movhi	r0, #180
.Lfm_loop:
	cmp	r0, r4
	blo	.Lfm_pass
	udiv	r1, r3, r0
	mls	r2, r1, r0, r3
	cbnz	r2, .Lfm_down
	cmp	r1, #65536
	bhi	.Lfm_pass
	movs	r1, #0			@ r1 = j, r12 = j n
	movs	r12, #0
	sub	lr, r10, #1
.Lfm_j:
	adds	r1, r1, #1
	add	r12, r12, r0
	add	r2, r12, #2
	and	r2, r2, lr		@ 0, 2 or 4: it lands
	cmp	r2, #4
	bhi	.Lfm_j
	tst	r2, #1
	bne	.Lfm_j			@ (ends at j = s at the latest)
	cmp	r1, #5
	blo	.Lfm_down
	cmp	r12, r11
	bhs	.Lfm_out
.Lfm_down:
	subs	r0, r0, #1
	b	.Lfm_loop
.Lfm_pass:
	cmp	r5, #1
	bne	.Lfm_none
	cmp	r4, #12
	bne	.Lfm_none		@ the second pass is through
	movs	r4, #181
	movs	r1, #20
	udiv	r0, r3, r1
	movw	r1, #FP_NMAX
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	b	.Lfm_loop
.Lfm_none:
	movs	r0, #0
.Lfm_out:
	pop	{r4, r5, pc}

@ ----------------------------------------------------------------------------
@ own_fact - r0 = frequency word -> s0 = the frequency the DAC makes, 72 MHz / P (own_fplan;
@   exactly the word for the six of the FREQ key). Changes r0..r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.global	own_fact
	.thumb_func
	.type	own_fact, %function
own_fact:
	push	{r4, lr}
	bl	own_fplan
	vmov	s0, r3
	vcvt.f32.u32	s0, s0
	vldr	s1, .Lfa_72m
	vdiv.f32	s0, s1, s0
	pop	{r4, pc}
	.p2align 2
.Lfa_72m:
	.float	72000000.0

@ ----------------------------------------------------------------------------
@ own_fcal - r0 = frequency word -> r0 / r1 = the calibrated frequencies A <= B (of fn_080090a4)
@   whose entries are blended, s0 = w, the weight of B (0: A alone). The six of the FREQ key: their
@   own entry (60 Hz the 100 Hz one, S2.12), w = 0. Any other: the frequency made (own_fact)
@   between two of fplan_cal, w = log2 (f / A) / log2 (B / A) (owner 2026-12-01: blend the two
@   nearest by log frequency); below 100 Hz the 100 Hz entry, 100 kHz made: that entry.
@   r2 = 1 for the five with an entry of their own; else (60 Hz too: the 100 Hz entry's open is
@   not its own) r2 = 0 and s3 = the frequency made (meas_publish's lead model, B2).
@   Changes r0..r3, r12, s0..s3.
@ ----------------------------------------------------------------------------
	.global	own_fcal
	.thumb_func
	.type	own_fcal, %function
own_fcal:
	push	{r4, r5, r6, lr}
	ldr	r3, =fplan_tab
.Lfk_next:
	ldr	r12, [r3]
	cmp	r12, #0
	beq	.Lfk_calc
	cmp	r12, r0
	beq	.Lfk_hit
	adds	r3, r3, #8
	b	.Lfk_next
.Lfk_hit:
	cmp	r0, #60
	bne	.Lfk_own
	vmov	s3, r0			@ 60 Hz: the leads of the 100 Hz entry scaled to 60 Hz
	vcvt.f32.u32	s3, s3
	ldr	r0, =fplan_cal
	ldr	r0, [r0]
	b	.Lfk_one
.Lfk_own:
	ldrb	r2, [r3, #7]
	ldr	r3, =fplan_cal
	ldr	r0, [r3, r2, lsl #2]
	movs	r2, #1			@ its own entry
	b	.Lfk_w0
.Lfk_calc:
	bl	own_fact
	vmov.f32	s3, s0		@ s3 = f made
	ldr	r4, =fplan_cal
	movs	r5, #0			@ r5 = index of A
	ldr	r0, [r4]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	bls	.Lfk_one		@ at or below 100 Hz: the 100 Hz entry
.Lfk_up:
	adds	r6, r5, #1
	cmp	r6, #5
	bhs	.Lfk_top
	ldr	r1, [r4, r6, lsl #2]	@ B
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	blo	.Lfk_pair
	mov	r5, r6
	b	.Lfk_up
.Lfk_top:
	ldr	r0, [r4, r5, lsl #2]	@ 100 kHz made (99999 Hz): its entry
	b	.Lfk_one
.Lfk_pair:
	ldr	r0, [r4, r5, lsl #2]	@ A
	push	{r0, r1}
	bl	meas_logw		@ w
	movs	r2, #0
	pop	{r0, r1}
	pop	{r4, r5, r6, pc}
.Lfk_one:
	movs	r2, #0
.Lfk_w0:
	mov	r1, r0
	movs	r3, #0
	vmov	s0, r3			@ w = 0
	pop	{r4, r5, r6, pc}

@ meas_logw - s3 = f, r0 = f_A, r1 = f_B (Hz, whole) -> s0 = w = log2 (f / f_A) / log2 (f_B / f_A), kept in 0..1 (log2 is
@   approximate near A). Also fcal_term. Changes r0, r1, s0..s2.
	.global	meas_logw
	.thumb_func
	.type	meas_logw, %function
meas_logw:
	push	{r4, lr}
	vpush	{s4, s5}
	vmov	s4, r0
	vmov	s0, r1
	vcvt.f32.u32	s4, s4
	vcvt.f32.u32	s0, s0
	vdiv.f32	s0, s0, s4
	bl	meas_log2
	vmov.f32	s5, s0
	vdiv.f32	s0, s3, s4
	bl	meas_log2
	vdiv.f32	s0, s0, s5
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s1
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	it	lt
	vsublt.f32	s0, s0, s0
	vpop	{s4, s5}
	pop	{r4, pc}

@ meas_log2 - s0 = x > 0: s0 = log2 x (exponent + m (1.3466 - 0.3466 m), m the mantissa - 1;
@   within 0.005). Changes r0, r1, s0, s1, s2.
	.global	meas_log2
	.thumb_func
	.type	meas_log2, %function
meas_log2:
	vmov	r0, s0
	ubfx	r1, r0, #23, #8
	subs	r1, r1, #127
	bfc	r0, #23, #9
	orr	r0, r0, #0x3F800000
	vmov	s0, r0
	vmov.f32	s1, #1.0
	vsub.f32	s0, s0, s1	@ m
	vldr	s1, .Llg_a		@ 0.3466
	vldr	s2, .Llg_b		@ 1.3466
	vmls.f32	s2, s0, s1
	vmul.f32	s0, s0, s2
	vmov	s1, r1
	vcvt.f32.s32	s1, s1
	vadd.f32	s0, s0, s1
	bx	lr
	.p2align 2
.Llg_a:	.float	0.3466
.Llg_b:	.float	1.3466

@ ----------------------------------------------------------------------------
@ own_open_lim - fn_0800a030 (measure_33.s) from 0x0800A036 on (.ifdef OWN), r1 = the frequency
@   word: r0 = the open limit, 110000000 up to 1 kHz, else 110000000 / f * 1000: the vendor's
@   11000000 at 10 kHz and 1100000 at 100 kHz exactly, in between ~1 / f for a custom
@   frequency. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.global	own_open_lim
	.thumb_func
	.type	own_open_lim, %function
own_open_lim:
	ldr	r0, =110000000
	cmp	r1, #1000
	bls	.Lol_out
	cmp	r1, #0
	beq	.Lol_out
	udiv	r0, r0, r1
	mov	r1, #1000
	mul	r0, r0, r1
.Lol_out:
	bx	lr
	.ltorg

	.section .rodata.own.fplan,"a",%progbits
	.p2align 2
fplan_cal:
	.word	100, 120, 1000, 10000, 100000
	.macro	fp f, n, k, c
	.word	\f
	.short	\n
	.byte	\k, \c
	.endm
fplan_tab:
	fp	60, 150, 1, 0
	fp	100, 180, 1, 0
	fp	120, 150, 1, 1
	fp	1000, 180, 1, 2
	fp	10000, 180, 4, 3
	fp	100000, 36, 16, 4
	.word	0
	.section .text.own.meas,"ax",%progbits

	.ltorg
@ ============================================================================
@ own_metro_setup - revision 18f (B8): TIM5 as the metronome, set up once per program start,
@   called by own_stg_87d4 (boot.s, start-up stage 10) before fn_080087d4; the clock of TIM5 is on
@   since fn_08008504 (RCC_APB1PCLKEN 0x8000003F, bit 3 TIM5EN, manual 6.3.9).
@   fn_0800c33c(TIM5): its RCC reset (APB1PRST bit 3, manual 6.3.6): reset values (SMCTRL 0,
@   CTRL2 0), also after a soft restart from an image that used TIM5 (18e: the DAC table timer).
@   A record (init_eleven_field_record: PSC 0, up-counting, CKD 0, bytes 8..14 0) with AR 71 to
@   fn_0800c590: PSC and AR written, EVTGEN UDGN loads them (its TRGO pulse, MMSEL 000 after the
@   reset, reaches no consumer: the DAC channel is off (own_stg_87d4 clears CH1EN first), TIM1
@   ITR0 acts only in a slave mode, and no other slave or ADC trigger selects TIM5, see
@   MEASUREMENT_FIX_DESIGN.md revision 18f). fn_0800c6dc(TIM5, 0x20): MMSEL 010, TRGO = update.
@   CTRL1 CNTEN set: TIM5 counts, one update every 72 ticks of the 72 MHz APB1 timer clock (1 us),
@   for as long as the program runs; nothing writes TIM5 again (own_gen_start only selects it as
@   TIM1's trigger). No argument, no result. AAPCS: r0..r3, r12 changed, r4 saved.
@ ============================================================================
	.global	own_metro_setup
	.thumb_func
	.type	own_metro_setup, %function
own_metro_setup:
	push	{r4, lr}		@ r4 the TIM5 base across the calls
	sub	sp, sp, #0x10		@ the timer record of fn_0800c590 (bytes 0..14)
	ldr	r4, =TIM5_BASE		@ r4 = TIM5 0x40000C00
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c33c		@ TIM5RST pulse: stopped, every register at its reset value
	mov	r0, sp			@ r0 = the record
	bl	init_eleven_field_record	@ PSC 0, mode 0, AR 0xFFFF, CKD 0, bytes 8..14 0
	movs	r0, #TIM5_METRO_AR	@ r0 = 71
	strh	r0, [sp, #4]		@ record AR = 71: 72 ticks per period
	mov	r1, sp			@ r1 = the record
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c590		@ PSC 0, AR 71, UDGN: both loaded, CNT 0
	movs	r1, #TIM_MMS_UPD	@ r1 = MMSEL 010 (bits 6:4 = 0x20)
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c6dc		@ TIM5 CTRL2 MMSEL 010: TRGO = update
	ldr	r0, [r4, #TIM_CTRL1]	@ r0 = TIM5 CTRL1
	orr	r0, r0, #TIM_CNTEN	@ CNTEN
	str	r0, [r4, #TIM_CTRL1]	@ TIM5 counts from here on, never stopped
	add	sp, sp, #0x10		@ the record released
	pop	{r4, pc}		@ back to own_stg_87d4

	.ltorg

@ ============================================================================
@ own_dac_setup - S1.1: fn_08008814 (measure_32.s) written again with one change, called by
@   fn_08009f10 (0x08009F20) and fn_080087d4 (0x08008808) instead of it (.ifdef OWN).
@   r0 = frequency, s0 = amplitude (the level float); no result.
@   n and P of own_fplan; divisor 2.34 below 100 kHz, 2.1 from 100 kHz, as the vendor. The six of
@   the FREQ key keep the vendor's n (180, 36 at 100 kHz) except n = 150 at 120 Hz: TIM6 then
@   counts 72e6 / 120 / 150 = 4000 exactly (AR 3999), where the vendor's 72e6 / 120 / 180 = 3333
@   (truncated) gave 120.012 Hz; and n = 150 at 60 Hz (S2.12): AR 7999, exactly 60.0000 Hz. A
@   custom frequency makes 72 MHz / P exactly (TIM6 AR = P / n - 1). The table 0x20005120
@   (room for 180 halfwords) holds one period (lyrc802 idea 2: M = 1, 2 or 4 periods where
@   own_dac_null needs them, so the DMA2 ch3 interrupt comes once per M periods; DMA count N = M n,
@   TIM8 AR still P / n - 1). Table entry i = (short)(sin(2 pi i / n) * 2047.5 * amplitude / divisor + bias float
@   0x2000113C * 620.0 + 2047.5); DMA2 ch3 0x40020430 (0x40007408 DAC_DR12CH1, the table, 0x10,
@   n, 0, 0x80, 0x100, 0x400, 0x20, 0x2000, 0), set_or_clear_bits(block, 2, 1), enabled;
@   fn_0800ad68(0x3A, 0, 0, 1); TIM6 0x40001000 with period P / n - 1, fn_0800c6dc(
@   TIM6, 0x20), set_or_clear_bit_0_0800c404(TIM6, 1): the vendor's sequence.
@   Port of zombu4's revision 18e / 18f (798d778, lyrc802 2026): the table's timer is TIM8
@   (0x40013400) instead of TIM6, so that TIM1 and the table start on the same clock at a TIM5
@   update (own_gen_start, own_metro_setup). Changes against the sequence above: (1) at entry
@   fn_0800c33c(TIM8) (APB2PRST bit 13, manual 6.3.5): TIM8 stops, so no DAC trigger and no DMA
@   request comes while the table is rebuilt and DMA2 channel 3 is set up again; (2) after the
@   table, entry 0 is written to DAC_DR12CH1, so the TRGO pulse of fn_0800c590's EVTGEN UDGN (MMSEL
@   000 after the reset, manual 11.4.3) puts entry 0 out and its DMA request loads entry 0 again:
@   the DAC holds the table's midpoint until the start; (3) TIM8 MMSEL 010, left stopped with
@   SMCTRL 0 (no CNTEN): own_gen_start starts it with TIM1. DAC_CTRL T1SEL 001 (TIM8 TRGO,
@   periph_34.s 0x080087DA). TIM8 counts the 144 MHz TIM1/8 clock; with PSC 1 it counts 72 MHz as
@   TIM6 did, so AR = d - 1 = P / n - 1 is unchanged for every plan (own_fplan, d up to 65536;
@   zombu4's PSC 0 with AR 2 d - 1 would overflow 16 bits for d > 32768). From the start on, TIM8
@   update j (j >= 1) puts entry j - 1 out.
@   OCAL_LEVEL (zombu4's revision 7, ported): the amplitude is ocal_damp_now's test amplitude
@   when it gives one (only under OCAL_LOCK on screen 1, no calibration, not powered off), else
@   the level float; every entry is clamped to 0..4095 (usat; the normal levels never reach it),
@   and ocal_dac_note gets the amplitude used and the clamp count.
@   Idea 2 (lyrc802 2026): after the table, own_dac_null repeats the period M times where it fits
@   and moves single entries by one code so that the harmonics and DAC images that fold onto the
@   measured bin cancel (every plan; one period where k is 1: 1 kHz / 100 / 120 / 60 Hz).
@ ============================================================================
@ meas_restart_dac - for ocal.s (which calls no vendor routine): fn_08009f10, the DAC table
@   rebuilt (ne_start_table), the ADCs re-initialised, the measurement restarted (the marker
@   0x200011FC cleared: meas_watch applies a settle of kind 0). Main loop only (ocal_step,
@   h_ocal_level), as the key paths and LCR_SET call it. AAPCS.
@ ============================================================================
	.global	meas_restart_dac
	.thumb_func
	.type	meas_restart_dac, %function
meas_restart_dac:
	b.w	fn_08009f10

	.equ	DN_CS,		0x100
	.equ	DN_H,		0x200
	.equ	DN_MV,		0x240
	.equ	DN_FRAME,	0x258
	.equ	DN_TMAX,	32
	.thumb_func
	.type	own_dac_null, %function
own_dac_null:
	cmp	r1, #180		@ a longer table: steps this fine need no cancelling (and the frame holds 192)
	itt	hi
	movhi	r0, r1
	bxhi	lr
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16-s23}
	sub	sp, sp, #DN_FRAME
	mov	r4, r0			@ r4 = the table
	mov	r5, r1			@ r5 = n (N after the targets)
	movs	r0, #128
	udiv	r12, r0, r2		@ r12 = q, ADC samples a period
	cmp	r2, #20			@ k 20: bin b folds when 20 b = +-20 mod 128, b = +-1 mod 32
	it	eq
	moveq	r12, #32
	lsrs	r3, r5, #1		@ r3 = n / 2
	movs	r0, #0
	mov	r1, sp
	movs	r6, #DN_FRAME / 4
.Ldn_clr:
	str	r0, [r1], #4		@ the frame to 0 (S_h, moved bits)
	subs	r6, r6, #1
	bne	.Ldn_clr
	movs	r9, #0			@ r9 = T
	sub	r11, r12, #1		@ r11 = q - 1 (mask)
	movs	r8, #2			@ r8 = b
	add	r10, sp, #DN_H
.Ldn_b:
	cmp	r8, r3
	bhi	.Ldn_bend
	mov	r0, r8
	bl	.Ldn_pm
	beq	.Ldn_take		@ a harmonic that folds
	sub	r0, r5, r8
	bl	.Ldn_pm
	beq	.Ldn_take		@ its image n - b folds
	add	r0, r5, r8
	bl	.Ldn_pm
	bne	.Ldn_bnext		@ nor n + b
.Ldn_take:
	strh	r8, [r10, r9, lsl #1]	@ b (x M below)
	adds	r9, r9, #1
	cmp	r9, #DN_TMAX
	bhs	.Ldn_bend
.Ldn_bnext:
	adds	r8, r8, #1
	b	.Ldn_b
.Ldn_bend:
	cmp	r9, #0
	beq	.Ldn_out		@ nothing folds: the table as it is, N = n
	movs	r6, #4			@ r6 = M
.Ldn_m:
	subs	r0, r6, #1
	tst	r2, r0
	bne	.Ldn_mlo		@ M does not divide k (a power of two)
	mul	r0, r5, r6
	cmp	r0, #180
	bls	.Ldn_mok
.Ldn_mlo:
	lsrs	r6, r6, #1
	cmp	r6, #1
	bhi	.Ldn_m
.Ldn_mok:
	mul	r7, r5, r6		@ r7 = N = M n
	mov	r0, r5
.Ldn_cp:
	cmp	r0, r7
	bhs	.Ldn_cpe
	sub	r1, r0, r5
	ldrh	r1, [r4, r1, lsl #1]
	strh	r1, [r4, r0, lsl #1]	@ the period again
	adds	r0, r0, #1
	b	.Ldn_cp
.Ldn_cpe:
	movs	r0, #0
.Ldn_hm:
	ldrh	r1, [r10, r0, lsl #1]
	muls	r1, r6, r1
	strh	r1, [r10, r0, lsl #1]	@ h = M b, the bin in the N-entry table
	adds	r0, r0, #1
	cmp	r0, r9
	blo	.Ldn_hm
	mov	r5, r7			@ r5 = N from here on
	mov	r6, r9			@ r6 = T
.Ldn_hend:
	vldr	s0, .Ldn_2pi
	vmov	s1, r5
	vcvt.f32.u32	s1, s1
	vdiv.f32	s16, s0, s1	@ s16 = 2 pi / n
	vmov	s0, r6
	vcvt.f32.u32	s0, s0
	vmov.f32	s1, #0.5
	vmul.f32	s17, s0, s1	@ s17 = T / 2
	movs	r7, #0			@ S_h of the table
.Ldn_si:
	ldrh	r0, [r4, r7, lsl #1]
	sub	r0, r0, #2048
	vmov	s19, r0
	vcvt.f32.s32	s19, s19	@ s19 = t_i - 2048
	movs	r8, #0
.Ldn_sh:
	add	r0, sp, #DN_H
	ldrh	r0, [r0, r8, lsl #1]
	bl	.Ldn_cs
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s0, s19, s20	@ re += t c
	vmls.f32	s1, s19, s21	@ im -= t s
	vstr	s0, [r0]
	vstr	s1, [r0, #4]
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_sh
	adds	r7, r7, #1
	cmp	r7, r5
	blo	.Ldn_si
	mov	r10, #6			@ r10 = passes left
.Ldn_pass:
	movs	r9, #0			@ r9 = entries moved in this pass
	movs	r7, #0			@ r7 = i
.Ldn_i:
	add	r0, sp, #DN_MV
	lsrs	r1, r7, #5
	ldr	r2, [r0, r1, lsl #2]
	and	r3, r7, #31
	lsrs	r2, r2, r3
	tst	r2, #1
	bne	.Ldn_next		@ moved before
	movs	r0, #0
	vmov	s18, r0			@ s18 = G
	movs	r8, #0
.Ldn_g:
	add	r0, sp, #DN_H
	ldrh	r0, [r0, r8, lsl #1]
	bl	.Ldn_cs
	add	r0, sp, #DN_CS
	add	r0, r0, r8, lsl #3
	vstr	s20, [r0]		@ c, s kept for the update
	vstr	s21, [r0, #4]
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s18, s0, s20	@ + re S c
	vmls.f32	s18, s1, s21	@ - im S s
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_g
	vabs.f32	s0, s18
	vcmpe.f32	s0, s17
	vmrs	APSR_nzcv, fpscr
	bls	.Ldn_next		@ |G| <= T / 2: no gain
	mov	r11, #1			@ r11 = d
	vcmpe.f32	s18, #0
	vmrs	APSR_nzcv, fpscr
	it	gt
	rsbgt	r11, r11, #0
	ldrh	r0, [r4, r7, lsl #1]
	add	r0, r0, r11
	usat	r1, #12, r0
	cmp	r1, r0
	bne	.Ldn_next		@ it would leave 0..4095
	strh	r0, [r4, r7, lsl #1]
	add	r0, sp, #DN_MV
	lsrs	r1, r7, #5
	ldr	r2, [r0, r1, lsl #2]
	and	r3, r7, #31
	movs	r12, #1
	lsl	r12, r12, r3
	orr	r2, r2, r12
	str	r2, [r0, r1, lsl #2]	@ moved
	adds	r9, r9, #1
	vmov	s19, r11
	vcvt.f32.s32	s19, s19
	movs	r8, #0
.Ldn_u:
	add	r0, sp, #DN_CS
	add	r0, r0, r8, lsl #3
	vldr	s2, [r0]
	vldr	s3, [r0, #4]
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s0, s19, s2	@ re += d c
	vmls.f32	s1, s19, s3	@ im -= d s
	vstr	s0, [r0]
	vstr	s1, [r0, #4]
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_u
.Ldn_next:
	adds	r7, r7, #1
	cmp	r7, r5
	blo	.Ldn_i
	cmp	r9, #0
	beq	.Ldn_out		@ a pass that moved nothing
	subs	r10, r10, #1
	bne	.Ldn_pass
.Ldn_out:
	mov	r0, r5			@ N
	add	sp, sp, #DN_FRAME
	vpop	{s16-s23}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ .Ldn_pm - r0 = x, r11 = q - 1: Z set when x mod q is 1 or q - 1 (x = +-1 mod q). Changes r0.
.Ldn_pm:
	and	r0, r0, r11
	cmp	r0, #1
	it	ne
	cmpne	r0, r11
	bx	lr

@ .Ldn_cs - r0 = h, r5 = N, r7 = i, s16 = 2 pi / N -> s20 = cos, s21 = sin of 2 pi ((h i) mod N) / N.
@   Changes r0, r1, s0..s3, s22.
.Ldn_cs:
	push	{lr}
	mul	r0, r0, r7
	udiv	r1, r0, r5
	mls	r0, r1, r5, r0		@ (h i) mod n
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	vmul.f32	s22, s0, s16	@ x
	vmov.f32	s0, s22
	bl	sine_radians
	vmov.f32	s21, s0		@ sin x
	vldr	s0, .Ldn_hpi
	vadd.f32	s0, s0, s22
	bl	sine_radians
	vmov.f32	s20, s0		@ cos x = sin (x + pi / 2)
	pop	{pc}
	.p2align 2
.Ldn_2pi:
	.word	0x40C90FDB		@ 2 pi
.Ldn_hpi:
	.word	0x3FC90FDB		@ pi / 2

@ ============================================================================
@ own_freq_step - S2.12: the frequency step of fn_0800d940 mode 0, entered by b.w at 0x0800D97A
@   (src/ui_42.s, .ifdef OWN) with r0 = step, r2 = 0x2000057C and {r4, r5, r6, r7} pushed by
@   fn_0800d940 (ui_42.s 542-545). The word 0x20001144 steps through freq_cycle, both directions
@   wrapping as the vendor's (up 60 -> 100 -> 120 -> 1000 -> 10000 -> 100000 -> 60; down the
@   reverse, 100000 -> 10000 -> 1000 -> 120 -> 100 -> 60 -> 100000), with the custom frequency
@   set last (MF_CUST, view.s vw_fed*; one, until power-off; owner 2026-12-01) sorted in: the
@   next above (up) / below (down) the frequency now, around; step 0: no change. Then the vendor's exit .L0800da38: pop {r4, r5, r6, r7}, b.w fn_08009f10
@   (the measurement restarts at the new frequency).
@ ============================================================================
@ own_level_step - the same for the level (mode 1, b.w at 0x0800D9DC): level_cycle with the custom
@   level (MF_CUSTL); with the offset on level_cycleo and at most 0.35 V; a capacitor: at most lvl_ulim. Positive floats order as their bits.
@ ============================================================================
	.global	own_level_step
	.thumb_func
	.type	own_level_step, %function
own_level_step:
	push	{r0, lr}
	addw	r4, r2, #VB_LEVEL
	bl	lvl_shown
	ldr	r5, [sp]
	cmp	r5, #0
	ble	1f			@ down
	mov	r5, r0
	bl	lvl_rel			@ up on a CERAMIC / FILM held at 0.2 V: known to stand it, back to the
	cmp	r0, #0			@   level set, no step
	mov	r0, r5
	beq	1f
	movs	r0, #0
	str	r0, [sp]
	ldr	r0, =OWN_LVL
	ldr	r0, [r0, #LV_SET]
1:
	str	r0, [r4]		@ from the level shown
	ldr	r5, =OWN_LVL
	movs	r0, #0
	str	r0, [r5, #LV_EFF]	@ a level set (lvl_apply)
	bl	lvl_ulim		@ r0 = the limit
	ldr	r1, =F_LVL035
	ldr	r3, =level_cycle
	cmp	r0, r1
	it	eq
	addeq	r3, r3, #level_cycleo - level_cycle
	it	lo
	addlo	r3, r3, #level_cyclec - level_cycle
	ldr	r6, =OWN_FUNC
	ldr	r6, [r6, #MF_CUSTL]	@ r6 = the custom level (0 none)
	cmp	r6, r0
	it	hi
	movhi	r6, #0
	mov	r2, r4
	pop	{r0, lr}
	b	.Lfs_step

	.global	own_freq_step
	.thumb_func
	.type	own_freq_step, %function
own_freq_step:
	ldr	r3, =OWN_FUNC
	ldr	r6, [r3, #MF_CUST]	@ r6 = the custom frequency (0 none)
	ldr	r3, =freq_cycle
	addw	r2, r2, #VB_FREQ
.Lfs_step:				@ r2 = the word, r3 = its cycle (6 words, 0: none), r6 = the custom one
	ldr	r1, [r2]		@ r1 = the value now
	cmp	r0, #0
	beq	.Lfs_out		@ step 0
	movs	r4, #0			@ down: r4 = the largest below, r5 = the largest
	movs	r5, #0
	cmp	r0, #0
	bgt	.Lfs_upi
	b	.Lfs_go
.Lfs_upi:
	mov	r4, #-1			@ up: r4 = the smallest above, r5 = the smallest
	mov	r5, #-1
.Lfs_go:
	movs	r7, #0
.Lfs_c:
	cmp	r7, #6
	ite	lo
	ldrlo	r12, [r3, r7, lsl #2]
	movhs	r12, r6
	cmp	r12, #0
	beq	.Lfs_n
	cmp	r0, #0
	blt	.Lfs_d
	cmp	r12, r5
	it	lo
	movlo	r5, r12
	cmp	r12, r1
	bls	.Lfs_n
	cmp	r12, r4
	it	lo
	movlo	r4, r12
	b	.Lfs_n
.Lfs_d:
	cmp	r12, r5
	it	hi
	movhi	r5, r12
	cmp	r12, r1
	bhs	.Lfs_n
	cmp	r12, r4
	it	hi
	movhi	r4, r12
.Lfs_n:
	adds	r7, r7, #1
	cmp	r7, #7
	blo	.Lfs_c
	cmp	r0, #0
	ite	gt
	addgt	r12, r4, #1		@ up: none above (r4 still all ones) -> 0
	movle	r12, r4			@ down: none below -> 0
	cmp	r12, #0
	it	eq
	moveq	r4, r5			@ none past it: around
	str	r4, [r2]
.Lfs_out:
	pop	{r4, r5, r6, r7}
	b.w	fn_08009f10

@ ----------------------------------------------------------------------------
@ meas_comp - stage 4 on screens 1 and 2: S4.1, the complex open / short compensation, with
@   S4.2 option (K) (D11 = (K), computed per reading, 0 RAM). r7 = the user-table
@   entry of the frequency and level (fn_080090a4: type t at +4 t, its phase at +0x2D0 + 4 t),
@   s16 / s17 = Re / Im Zbar.
@   - Zs = |t0| e^(j theta0) (type 0 is stored raw). |t0| or theta0 not finite, or |theta0| > 180:
@     r0 = 0 (the stage-1 chain);
@   - Zo = (t11 + |t0|) e^(j theta11) (type 11 is stored as |Zm| - |Zs| of its time). The open is
@     unusable, and the compensation short-only (Zdut = Zm - Zs), when t11 is exactly 1e12 with
@     theta 0 (the default), 1e10 (no reading), theta11 not finite or beyond +-180 (-400 the
@     no-reading set, +400 an open "not resolved" by cal.s), t11 not finite, or |Zo| below 1e3 or
@     Zo = Zs; else Yo = 1 / (Zo - Zs) and Zdut = (Zm - Zs) / (1 - (Zm - Zs) Yo) (meas_cz);
@   - (K): b'_k = |comp((b_k + |t0|) e^(j theta_k))| for the references k = 1..10 (assumption A1:
@     b_k was stored as |Zm_k| - |t0|). A reference k >= 2 whose compensated phase is beyond
@     +-10 deg (Re <= 0 or |Im| > tan 10 deg Re) was not read as a resistor (FNIRSI's 10 Mohm at
@     10 kHz: -19 deg, its 10 kohm at 100 kHz: +27 deg): b'_k = 10 b'_(k-1) instead, the last
@     trusted point's gain (1.02.35, a general rule, no meter value). The references belong to the meter, not to the leads:
@     with the pointy probes in use (V_PROBES 1) comp and |t0| here are the Kelvin set's (co_kel;
@     with the probes' 29 pF open the 1 and 10 Mohm references came out not increasing, so every
@     reading at 10 kHz 0.6 V and 100 kHz fell back to the magnitude chain, v1.02.2). One not finite, a guard at one, or b'_k not
@     strictly increasing: r0 = 0 (the stage-1 chain for this reading); skipped where the OCAL
@     gain was applied (ocal_gain_on): |Z|c = |Zdut| then;
@   - Zdut = comp(Zbar): the guard |1 - (Zm - Zs) Yo| < 1e-6, or Zdut not finite: r0 = 2 (the
@     overload set). Else |Z|c = the decade interpolation (meas_interp) of |Zdut| against b'_k
@     (every reference reads its nominal by construction), theta = atan2(Im, Re) of Zdut in
@     degrees, cos / sin = Re / Im over |Zdut| (|Zdut| = 0: theta 0, cos 1, sin 0) into s19..s22,
@     r0 = 1.
@   Changes r0..r3, r12, s0..s15, s23..s31 (s16..s18 kept; s19..s22 only with r0 = 1).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_comp, %function
meas_comp:
	push	{r6, r8, r9, r10, r11, lr}
	sub	sp, #48			@ b'_k at sp + 4 k, k = 1..10 (the layout meas_interp reads); at sp what
	mov	r0, #0x3F800000		@   the window's Z is multiplied by first: 1.0
	str	r0, [sp]
	bl	ocal_gain_on
	cbz	r0, 1f
	bl	clip_act		@ the leads as eng_clips.c measured them
	cbz	r0, 1f
	vstr	s28, [sp]		@ their cable
	b	.Lco_zdut
1:
	bl	co_act			@ the set in use: s23..s27, r8
	cmp	r0, #0
	beq	.Lco_none		@ its short unusable
.Lco_refs:
	bl	ocal_gain_on		@ the gain applied: no S4.2 (K) references
	cmp	r0, #0
	bne	.Lco_gain
	bl	co_kel			@ pointy probes: the references by the Kelvin set (owner
	mov	r11, r0			@   2026-12-03, v1.02.2); r11 = 1: the set in use again after
	movs	r9, #1			@ r9 = k
.Lco_ref:
	add	r10, r7, r9, lsl #2	@ r10 = &b_k
	vldr	s0, [r10]
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_none
	vldr	s0, [r10, #PH_OFF]
	bl	meas_angok
	cmp	r0, #0
	beq	.Lco_none
	vldr	s0, [r10]
	vadd.f32	s30, s0, s23	@ s30 = |Zm_k| = b_k + |t0|
	vldr	s0, [r10, #PH_OFF]
	bl	meas_cis
	vmul.f32	s2, s30, s1
	vmul.f32	s0, s30, s0	@ Re Zm_k
	vmov.f32	s1, s2		@ Im Zm_k
	bl	meas_cz
	cmp	r0, #0
	bne	.Lco_none		@ the guard at a reference
	cmp	r9, #1
	beq	.Lco_mag		@ k = 1 keeps its own
	vabs.f32	s3, s1		@ |Im|
	ldr	r0, =meas_ck
	vldr	s4, [r0, #CK_TAN10]
	vmul.f32	s4, s4, s0	@ tan 10 deg * Re
	vcmpe.f32	s4, s3
	vmrs	APSR_nzcv, fpscr
	bmi	.Lco_rep		@ |phase| > 10 deg (ordered): not a resistor reading
.Lco_mag:
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s0, s2		@ b'_k
	b	.Lco_fin
.Lco_rep:
	vmov.f32	s0, #10.0
	vmul.f32	s0, s0, s29	@ b'_k = 10 b'_(k-1)
.Lco_fin:
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_none
	cmp	r9, #1
	beq	.Lco_put
	vcmpe.f32	s0, s29
	vmrs	APSR_nzcv, fpscr
	ble	.Lco_none		@ not strictly increasing (or not ordered)
.Lco_put:
	vmov.f32	s29, s0		@ s29 = b'_k for the next test
	add	r0, sp, r9, lsl #2
	vstr	s0, [r0]
	adds	r9, r9, #1
	cmp	r9, #10
	bls	.Lco_ref
	cmp	r11, #0
	beq	.Lco_zdut
	bl	co_act			@ the pointy set again for the reading (its short was usable)
	b	.Lco_zdut
.Lco_gain:
	movs	r0, #0			@ the neighbour by co_act, as this set
	bl	co_cap			@ a corrected reading: the open's loss angle (1.02.38, 1.02.55)
.Lco_zdut:
	vldr	s2, [sp]
	vmul.f32	s0, s16, s2
	vmul.f32	s1, s17, s2
	bl	meas_cz			@ Zdut of the window
	cmp	r0, #0
	bne	.Lco_ovl
	vmov.f32	s30, s0		@ s30 = Re Zdut
	vmov.f32	s31, s1		@ s31 = Im Zdut
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s28, s2		@ s28 = |Zdut|
	vmov.f32	s0, s28
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_ovl
	vmov.f32	s0, s28
	bl	ocal_gain_on		@ changes r0, r1 only
	cmp	r0, #0
	bne	.Lco_noint		@ the gain applied: |Z|c = |Zdut|
	vmov.f32	s0, s28
	mov	r0, sp
	bl	meas_interp		@ against b'_k (S4.2 (K))
.Lco_noint:
	vmov.f32	s22, s0		@ s22 = |Z|c
	vcmp.f32	s28, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lco_ang
	movs	r0, #0
	vmov	s19, r0			@ theta = 0
	vmov.f32	s20, #1.0	@ cos
	vmov	s21, r0			@ sin
	b	.Lco_done
.Lco_ang:
	vdiv.f32	s20, s30, s28	@ s20 = cos theta
	vdiv.f32	s21, s31, s28	@ s21 = sin theta
	vmov.f32	s0, s31
	vmov.f32	s1, s30
	bl	meas_deg
	vmov.f32	s19, s0		@ s19 = theta, degrees
.Lco_done:
	movs	r0, #1
	b	.Lco_ret
.Lco_ovl:
	movs	r0, #2
	b	.Lco_ret
.Lco_none:
	movs	r0, #0
.Lco_ret:
	add	sp, #48
	pop	{r6, r8, r9, r10, r11, pc}

@ ----------------------------------------------------------------------------
@ meas_compl - meas_comp for a frequency outside the six with the gain applied (B2, lyrc802
@   2026-12-21): the short / open of the lead model at the frequency made (co_lead: r0 / r1 =
@   the entries A / B, s0 = w, s1 = f, r2 = the level word), compensated once (no blend of two
@   results); then meas_comp's tail (meas_cz, |Z|c = |Zdut|, theta / cos / sin into s19..s22,
@   r0 = 1; the guard r0 = 2). A's short unusable: r0 = 0 (meas_publish takes the old path).
@   meas_comp's frame: it ends in meas_comp's tail. Same changes as meas_comp.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_compl, %function
meas_compl:
	push	{r6, r8, r9, r10, r11, lr}
	sub	sp, #48
	vpush	{s0, s1}
	push	{r0, r1, r2, r3}
	bl	clip_act		@ the leads as eng_clips.c measured them
	mov	r12, #0x3F800000
	cmp	r0, #0
	pop	{r0, r1, r2, r3}
	vpop	{s0, s1}
	str	r12, [sp]
	itt	ne
	vstrne	s28, [sp]		@ their cable
	bne	.Lco_zdut
	bl	co_lead
	cmp	r0, #0
	beq	.Lco_none
	b	.Lco_zdut

@ ----------------------------------------------------------------------------
@ co_lead - the lead model (B2, lyrc802 2026-12-21): the clip / probe short and open at any
@   frequency from the calibration entries. Each entry's short Zs = R + j f L', its open (after
@   co_cap's loss-angle rule) Yo = f (G' + j C') (L', G', C' per Hz at the entry's frequency:
@   series L, shunt C, dielectric loss G = w C tan d with a constant loss angle). R, L', G', C'
@   of A and B are blended by the weight w (log frequency, own_fcal) and Zs / Yo rebuilt at f, so
@   the reactance scales with f (the old blend of two compensated results did not). w = 0, or B's
@   short unusable: A's alone at f. Only one open usable: that one's G', C'; none: r8 = 0. In:
@   r0 / r1 = the calibrated frequencies A / B, s0 = w, s1 = f, r2 = the level word (as
@   fn_080090a4). Out: r0 = 1 with s24 / s25 = Zs, s26 / s27 = Yo, r8 = 1 when the open is usable
@   (meas_cz's inputs); r0 = 0 when A's short is unusable. At f = A (w = 0): A's Zs / Yo as
@   co_act + co_cap give them. Changes r0..r3, r8, r12, s0..s15, s23..s28.
@ ----------------------------------------------------------------------------
	.global	co_lead
	.thumb_func
	.type	co_lead, %function
co_lead:
	push	{r4, r6, r7, r9, r10, lr}
	sub	sp, #24			@ w, f, then A's R, L', G', C'
	vstr	s0, [sp]
	vstr	s1, [sp, #4]
	mov	r6, r1			@ r6 = B
	mov	r9, r2			@ r9 = the level word
	mov	r1, r2
	bl	co_one			@ A
	cmp	r0, #0
	beq	.Lld_out
	mov	r10, r8			@ r10 = A's open usable
	vldr	s0, [sp]
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lld_f			@ w = 0: A alone
	vstr	s24, [sp, #8]
	vstr	s25, [sp, #12]
	vstr	s26, [sp, #16]
	vstr	s27, [sp, #20]
	mov	r0, r6
	mov	r1, r9
	bl	co_one			@ B
	cmp	r0, #0
	beq	.Lld_a			@ B's short unusable: A alone
	vldr	s0, [sp]		@ w
	vldr	s1, [sp, #8]
	vsub.f32	s24, s24, s1
	vmla.f32	s1, s0, s24
	vmov.f32	s24, s1		@ R = R_A + w (R_B - R_A)
	vldr	s1, [sp, #12]
	vsub.f32	s25, s25, s1
	vmla.f32	s1, s0, s25
	vmov.f32	s25, s1		@ L'
	cmp	r10, #0
	beq	.Lld_f			@ A's open unusable: B's (or none, r8 = 0)
	cmp	r8, #0
	beq	.Lld_ao			@ B's open unusable: A's
	vldr	s1, [sp, #16]
	vsub.f32	s26, s26, s1
	vmla.f32	s1, s0, s26
	vmov.f32	s26, s1		@ G'
	vldr	s1, [sp, #20]
	vsub.f32	s27, s27, s1
	vmla.f32	s1, s0, s27
	vmov.f32	s27, s1		@ C'
	b	.Lld_f
.Lld_a:
	vldr	s24, [sp, #8]
	vldr	s25, [sp, #12]
.Lld_ao:
	vldr	s26, [sp, #16]
	vldr	s27, [sp, #20]
	mov	r8, r10
.Lld_f:
	vldr	s0, [sp, #4]		@ f
	vmul.f32	s25, s25, s0	@ Im Zs = f L'
	vmul.f32	s26, s26, s0	@ Yo = f (G' + j C')
	vmul.f32	s27, s27, s0
	movs	r0, #1
.Lld_out:
	add	sp, #24
	pop	{r4, r6, r7, r9, r10, pc}

@ co_one - co_lead's entry: r0 = a calibrated frequency, r1 = the level word -> r7 = its user-table
@   entry (fn_080090a4), co_act + co_cap (r0 = 0); short unusable: r0 = 0; else r0 = 1, s24 = R,
@   s25 = L' = Im Zs / f_e, s26 / s27 = G' / C' = Yo / f_e, r8 = 1 when the open is usable.
@   Changes r0..r3, r7, r8, r12, s0..s15, s23..s28.
	.thumb_func
	.type	co_one, %function
co_one:
	push	{r4, lr}
	mov	r4, r0
	vmov	s0, r1
	bl	fn_080090a4		@ r0 = the entry of this frequency and level
	mov	r7, r0
	bl	co_act
	cbz	r0, 1f
	movs	r0, #0
	bl	co_cap			@ the open's loss angle, as meas_comp's gain path
	vmov	s0, r4
	vcvt.f32.u32	s0, s0
	vmov.f32	s1, #1.0
	vdiv.f32	s0, s1, s0	@ 1 / f_e
	vmul.f32	s25, s25, s0
	vmul.f32	s26, s26, s0
	vmul.f32	s27, s27, s0
	movs	r0, #1
1:	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ co_load - for meas_comp: one set's short and open, r0 = &t0, r1 = &theta0, r2 = &t11, r3 =
@   &theta11 (the user table: theta at + PH_OFF, t11 at + 0x2C; the stored other set: EXT_SET
@   order t0, t11, theta0, theta11). The short unusable (|t0| or theta0 not finite, or |theta0| >
@   180): r0 = 0. Else r0 = 1, s23 = |t0|, s24 / s25 = Re / Im Zs, r8 = 1 with s26 / s27 = Yo
@   when the open is usable (the rules in meas_comp's header), else r8 = 0. Changes r0..r3, r8,
@   r12, s0..s15, s23..s28.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	co_load, %function
co_load:
	push	{r3, r4, r5, r6, r11, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	mov	r11, r3
	vldr	s0, [r4]		@ t0
	bl	meas_fin
	cmp	r0, #0
	beq	.Lcl_no
	vldr	s0, [r4]
	vabs.f32	s23, s0		@ s23 = |t0|
	vldr	s0, [r5]	@ theta0
	bl	meas_angok
	cmp	r0, #0
	beq	.Lcl_no
	vldr	s0, [r5]
	bl	meas_cis		@ s0 = cos theta0, s1 = sin theta0
	vmul.f32	s24, s23, s0	@ s24 = Re Zs
	vmul.f32	s25, s23, s1	@ s25 = Im Zs
	movs	r8, #0			@ r8 = 1: the open is usable
	ldr	r0, [r6]		@ t11 bits
	ldr	r1, [r11]	@ theta11 bits
	ldr	r2, =F_OPENDEF
	cmp	r0, r2
	bne	.Lcl_o1
	cmp	r1, #0
	beq	.Lcl_yes		@ the default open, 1e12 at 0 degrees
.Lcl_o1:
	ldr	r2, =F_1E10
	cmp	r0, r2
	beq	.Lcl_yes		@ the no-reading value
	vmov	s0, r0
	bl	meas_fin
	cmp	r0, #0
	beq	.Lcl_yes
	vldr	s0, [r11]
	bl	meas_angok
	cmp	r0, #0
	beq	.Lcl_yes		@ -400, +400 ("not resolved") or not finite
	vldr	s0, [r6]
	vadd.f32	s28, s0, s23	@ s28 = |Zo| = t11 + |t0|
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_ZOMIN]
	vcmpe.f32	s28, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lcl_yes		@ below 1 kohm (or not ordered)
	vldr	s0, [r11]
	bl	meas_cis
	vmul.f32	s2, s28, s0
	vsub.f32	s2, s2, s24	@ Re (Zo - Zs)
	vmul.f32	s3, s28, s1
	vsub.f32	s3, s3, s25	@ Im (Zo - Zs)
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3	@ |Zo - Zs|^2
	vmov	r0, s4
	ldr	r1, =EXP_MASK
	and	r0, r0, r1
	cmp	r0, r1
	beq	.Lcl_yes		@ not finite
	vcmp.f32	s4, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lcl_yes		@ Zo = Zs
	vdiv.f32	s26, s2, s4	@ s26 = Re Yo
	vdiv.f32	s27, s3, s4
	vneg.f32	s27, s27	@ s27 = Im Yo
	movs	r8, #1
.Lcl_yes:
	movs	r0, #1
	pop	{r3, r4, r5, r6, r11, pc}
.Lcl_no:
	movs	r0, #0
	pop	{r3, r4, r5, r6, r11, pc}

@ co_cap - the open as a GAIN-corrected reading needs it (1.02.38): after co_load / co_act /
@   co_kel, r8 = 1 and the open further than 10 deg from a pure capacitance (Im Yo <= 0 or
@   |Re Yo| > tan 10 deg Im Yo): the open's phase is set anew (below), |Yo| kept. Such an open was read on a cell whose phase
@   no GAIN corrects (empty Kelvin clips at 100 kHz: c8 3 c6 4, ~30 deg); in raw coordinates it
@   cancels (factory path, K references: co_cap not called), but against a corrected reading its
@   false leak grows with |Z| (10k vs 31.5k 0.5-1 % apart at 100 kHz). The real leak of the leads
@   (dielectric loss, G = w C tan d, tan d ~0.03-0.06) is kept (1.02.55, ladder analysis
@   notes/open-leak.md): |Yo| with the loss angle of the neighbour entry (same level, fi - 1; fi 0:
@   fi 1), loaded like this one (r0 = 1 co_kel, 0 co_act), when that open passes the 10 deg rule
@   with Re Yo > 0: Yo = |Yo| (t + j) / sqrt(1 + t^2), t = Re / Im of the neighbour; else Yo =
@   j |Yo| (1.02.38). Callers: meas_comp with the gain applied (r0 = 0), fit.s fit_fix. r7 kept.
@   Changes r0..r3, r12, s0..s15, s28.
	.global	co_cap
	.thumb_func
	.type	co_cap, %function
co_cap:
	cmp	r8, #1
	bne	1f
	ldr	r1, =meas_ck
	vldr	s5, [r1, #CK_TAN10]
	vmul.f32	s5, s5, s27	@ tan 10 deg * Im Yo
	vabs.f32	s6, s26
	vcmpe.f32	s6, s5
	vmrs	APSR_nzcv, fpscr
	bls	1f			@ |Re Yo| <= tan 10 deg Im Yo: a capacitance
	vmul.f32	s6, s26, s26
	vmla.f32	s6, s27, s27
	vsqrt.f32	s27, s6		@ s27 = |Yo|
	vsub.f32	s26, s26, s26	@ s26 = 0 (finite here): the result without a neighbour
	push	{r4, r5, r7, lr}
	vpush	{s23-s27}
	mov	r4, r0
	ldr	r1, =V_CAL_COPY
	subs	r1, r7, r1
	cmp	r1, #0x90
	ite	hs
	subhs	r7, r7, #0x90		@ fi - 1
	addlo	r7, r7, #0x90		@ fi 0: fi 1
	cbz	r4, 2f
	bl	co_kel
	cbz	r0, .Lcc_none		@ the Kelvin set's neighbour unusable
	b	3f
2:	bl	co_act
	cbz	r0, .Lcc_none
3:	cmp	r8, #1
	bne	.Lcc_none		@ its open unusable
	vcmp.f32	s26, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lcc_none		@ Re Yo <= 0 (or not ordered): no loss angle
	ldr	r1, =meas_ck
	vldr	s5, [r1, #CK_TAN10]
	vmul.f32	s5, s5, s27
	vcmpe.f32	s26, s5
	vmrs	APSR_nzcv, fpscr
	bhi	.Lcc_none		@ the neighbour is off by > 10 deg too (or Im <= 0)
	vdiv.f32	s0, s26, s27	@ t = tan d of the neighbour
	vpop	{s23-s27}
	vmov.f32	s1, #1.0
	vmla.f32	s1, s0, s0
	vsqrt.f32	s1, s1
	vdiv.f32	s27, s27, s1	@ Im Yo = |Yo| / sqrt(1 + t^2)
	vmul.f32	s26, s27, s0	@ Re Yo = t Im Yo
	b	4f
.Lcc_none:
	vpop	{s23-s27}		@ Yo = j |Yo|
4:	movs	r8, #1
	pop	{r4, r5, r7, pc}
1:	bx	lr

@ co_act - co_load of the set in use: r7's entry of the user table. (co_act / co_kel are also
@   fit.s fit_fix's, 1.02.36.)
	.global	co_act
	.thumb_func
	.type	co_act, %function
co_act:
	mov	r0, r7
	add	r1, r7, #PH_OFF
	add	r2, r7, #0x2C
	add	r3, r7, #PH_OFF + 0x2C
	b	co_load

@ co_kel - Pointy probes in use (V_PROBES 1): co_load of the Kelvin set of r7's point, kept in
@   OWN_PRB (EXT_SET + 16 p; p = (r7 - V_CAL_COPY) / 0x30). r0 = 1 loaded; else r0 = 0 and the
@   set in use loaded again (Kelvin in use, r7 outside the table, or its short unusable).
	.global	co_kel
	.thumb_func
	.type	co_kel, %function
co_kel:
	push	{r4, lr}
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lck_no
	ldr	r0, =V_CAL_COPY
	subs	r0, r7, r0
	cmp	r0, #14 * 0x30
	bhi	.Lck_no			@ (also below the table: unsigned)
	movs	r1, #3
	udiv	r0, r0, r1		@ 16 p
	ldr	r4, =OWN_PRB + EXT_SET
	add	r0, r0, r4		@ &t0; t11, theta0, theta11 follow
	add	r1, r0, #8
	add	r2, r0, #4
	add	r3, r0, #12
	bl	co_load
	cbz	r0, .Lck_act
	pop	{r4, pc}
.Lck_act:
	bl	co_act
.Lck_no:
	movs	r0, #0
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ meas_cz - comp(Zm) of S4.1 for s0 / s1 = Re / Im Zm, with s24 / s25 = Zs, s26 / s27 = Yo and
@   r8 = 1 when the open is usable (meas_comp): D = Zm - Zs; r8 = 0: Zdut = D; else W = 1 - D Yo,
@   |W|^2 < 1e-12 (|W| < 1e-6, or not ordered) is the guard (r0 = 1), else Zdut = D / W =
@   D conj(W) / |W|^2. Returns s0 / s1 = Zdut, r0 = 0. A leaf; changes r0, s0..s7.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_cz, %function
meas_cz:
	vsub.f32	s0, s0, s24	@ Re D
	vsub.f32	s1, s1, s25	@ Im D
	cmp	r8, #0
	beq	.Lcz_ok			@ short only
	vmul.f32	s2, s0, s26
	vmls.f32	s2, s1, s27	@ Re (D Yo)
	vmul.f32	s3, s0, s27
	vmla.f32	s3, s1, s26	@ Im (D Yo)
	vmov.f32	s4, #1.0
	vsub.f32	s4, s4, s2	@ Re W
	vneg.f32	s5, s3		@ Im W
	vmul.f32	s6, s4, s4
	vmla.f32	s6, s5, s5	@ |W|^2
	ldr	r0, =meas_ck
	vldr	s7, [r0, #CK_1EM12]
	vcmpe.f32	s6, s7
	vmrs	APSR_nzcv, fpscr
	blt	.Lcz_guard
	vmul.f32	s2, s0, s4
	vmla.f32	s2, s1, s5	@ Re D Re W + Im D Im W
	vmul.f32	s3, s1, s4
	vmls.f32	s3, s0, s5	@ Im D Re W - Re D Im W
	vdiv.f32	s0, s2, s6
	vdiv.f32	s1, s3, s6
.Lcz_ok:
	movs	r0, #0
	bx	lr
.Lcz_guard:
	movs	r0, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_cis - s0 = an angle in degrees: s0 = cos, s1 = sin of it (radians = degrees * pi / 180,
@   then the vendor's single-precision cosine fn_08010900 and sine fn_08011780, runtime_37.s /
@   runtime_38.s; the angle is finite, meas_angok). Keeps s16..s31 (s16 / s17 saved around the
@   calls). Changes r0..r3, r12, s0..s15. Also called by cal.s cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_cis
	.thumb_func
	.type	meas_cis, %function
meas_cis:
	push	{r3, lr}
	vpush	{d8}
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_D2R]
	vmul.f32	s0, s0, s1	@ s0 = radians
	vmov.f32	s16, s0		@ kept for the sine
	bl	fn_08010900		@ cos
	vmov.f32	s17, s0
	vmov.f32	s0, s16
	bl	fn_08011780		@ sin
	vmov.f32	s1, s0
	vmov.f32	s0, s17
	vpop	{d8}
	pop	{r3, pc}

@ ----------------------------------------------------------------------------
@ meas_angok - r0 = 1 when s0 is a finite angle with |s0| <= 180 degrees (an ordered compare:
@   NaN and the infinities give 0), else 0. A leaf; changes r0, s1, s2. Also called by cal.s
@   cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_angok
	.thumb_func
	.type	meas_angok, %function
meas_angok:
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_180]
	vabs.f32	s2, s0
	vcmpe.f32	s2, s1
	vmrs	APSR_nzcv, fpscr
	ite	ls
	movls	r0, #1
	movhi	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_fin - r0 = 1 when s0 is finite (exponent field not all ones), else 0. A leaf; changes r0.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_fin, %function
meas_fin:
	vmov	r0, s0
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	ite	ne
	movne	r0, #1
	moveq	r0, #0
	bx	lr

	.ltorg

@ ============================================================================
@ Constant data
@ ============================================================================
	.section .rodata.own.meas,"a",%progbits
	.p2align 2

@ meas_k - floats (offsets K_*, defined at the top)
meas_k:
	.word	0x38D1B717		@ 1e-4
	.word	0x40A60D1B		@ 5.1891 = 3.5 * 1.4826 (prec_hampel)

@ meas_ck - floats of stage 4 (offsets CK_*, defined at the top)
meas_ck:
	.word	0x43340000		@ 180.0
	.word	0x3C8EFA35		@ 0.017453292 = pi / 180
	.word	0x447A0000		@ 1000.0 (CK_ZOMIN)
	.word	0x2B8CBCCC		@ 1e-12
	.word	0x3E348F0F		@ 0.17632698 = tan 10 deg (CK_TAN10)

@ freq_cycle - the frequency key cycle of own_freq_step (S2.12), Hz
freq_cycle:
	.word	60, 100, 120, 1000, 10000, 100000
@ the LEVEL key's, overlapping, 6 words each (0: no entry): 0.1, 0.2, 0.6, 1.0 V; level_cyclec with a
@   capacitor on the probes and no offset 0.1, 0.2; level_cycleo with the offset on 0.1, 0.2, 0.35
level_cycle:
	.word	0x3F19999A, 0x3F800000
level_cyclec:
	.word	0, 0
level_cycleo:
	.word	0x3DCCCCCD, F_LVL02, 0, 0, F_LVL035, 0

@ meas_ib - (B_k, S_k) of the decade interpolation, k = 1..9 (measure_33.s literals)
meas_ib:
	.word	0x3C23D70A, 0x3DB851EC	@ 0.01, 0.09
	.word	0x3DCCCCCD, 0x3F666666	@ 0.1, 0.9
	.word	0x3F800000, 0x41100000	@ 1, 9
	.word	0x41200000, 0x42B40000	@ 10, 90
	.word	0x42C80000, 0x44610000	@ 100, 900
	.word	0x447A0000, 0x460CA000	@ 1000, 9000
	.word	0x461C4000, 0x47AFC800	@ 10000, 90000
	.word	0x47C35000, 0x495BBA00	@ 100000, 900000
	.word	0x49742400, 0x4B095440	@ 1000000, 9000000

@ meas_cos - c[m] = cos(2 pi m / 128), m = 0..127, float32 rounded to nearest; c[32] = c[96] =
@   0 and c[64 - m] = -c[m], c[128 - m] = c[m] exactly (the 33 values of m = 0..32 with signs).
@   sin(2 pi m / 128) = c[(m - 32) & 127].
meas_cos:
	.word	0x3F800000		@  0  1.000000000
	.word	0x3F7FB10F		@  1  0.998795456
	.word	0x3F7EC46D		@  2  0.995184727
	.word	0x3F7D3AAC		@  3  0.989176510
	.word	0x3F7B14BE		@  4  0.980785280
	.word	0x3F7853F8		@  5  0.970031253
	.word	0x3F74FA0B		@  6  0.956940336
	.word	0x3F710908		@  7  0.941544065
	.word	0x3F6C835E		@  8  0.923879533
	.word	0x3F676BD8		@  9  0.903989293
	.word	0x3F61C598		@ 10  0.881921264
	.word	0x3F5B941A		@ 11  0.857728610
	.word	0x3F54DB31		@ 12  0.831469612
	.word	0x3F4D9F02		@ 13  0.803207531
	.word	0x3F45E403		@ 14  0.773010453
	.word	0x3F3DAEF9		@ 15  0.740951125
	.word	0x3F3504F3		@ 16  0.707106781
	.word	0x3F2BEB4A		@ 17  0.671558955
	.word	0x3F226799		@ 18  0.634393284
	.word	0x3F187FC0		@ 19  0.595699304
	.word	0x3F0E39DA		@ 20  0.555570233
	.word	0x3F039C3D		@ 21  0.514102744
	.word	0x3EF15AEA		@ 22  0.471396737
	.word	0x3EDAE880		@ 23  0.427555093
	.word	0x3EC3EF15		@ 24  0.382683432
	.word	0x3EAC7CD4		@ 25  0.336889853
	.word	0x3E94A031		@ 26  0.290284677
	.word	0x3E78CFCC		@ 27  0.242980180
	.word	0x3E47C5C2		@ 28  0.195090322
	.word	0x3E164083		@ 29  0.146730474
	.word	0x3DC8BD36		@ 30  0.098017140
	.word	0x3D48FB30		@ 31  0.049067674
	.word	0x00000000		@ 32  0
	.word	0xBD48FB30		@ 33 -0.049067674
	.word	0xBDC8BD36		@ 34 -0.098017140
	.word	0xBE164083		@ 35 -0.146730474
	.word	0xBE47C5C2		@ 36 -0.195090322
	.word	0xBE78CFCC		@ 37 -0.242980180
	.word	0xBE94A031		@ 38 -0.290284677
	.word	0xBEAC7CD4		@ 39 -0.336889853
	.word	0xBEC3EF15		@ 40 -0.382683432
	.word	0xBEDAE880		@ 41 -0.427555093
	.word	0xBEF15AEA		@ 42 -0.471396737
	.word	0xBF039C3D		@ 43 -0.514102744
	.word	0xBF0E39DA		@ 44 -0.555570233
	.word	0xBF187FC0		@ 45 -0.595699304
	.word	0xBF226799		@ 46 -0.634393284
	.word	0xBF2BEB4A		@ 47 -0.671558955
	.word	0xBF3504F3		@ 48 -0.707106781
	.word	0xBF3DAEF9		@ 49 -0.740951125
	.word	0xBF45E403		@ 50 -0.773010453
	.word	0xBF4D9F02		@ 51 -0.803207531
	.word	0xBF54DB31		@ 52 -0.831469612
	.word	0xBF5B941A		@ 53 -0.857728610
	.word	0xBF61C598		@ 54 -0.881921264
	.word	0xBF676BD8		@ 55 -0.903989293
	.word	0xBF6C835E		@ 56 -0.923879533
	.word	0xBF710908		@ 57 -0.941544065
	.word	0xBF74FA0B		@ 58 -0.956940336
	.word	0xBF7853F8		@ 59 -0.970031253
	.word	0xBF7B14BE		@ 60 -0.980785280
	.word	0xBF7D3AAC		@ 61 -0.989176510
	.word	0xBF7EC46D		@ 62 -0.995184727
	.word	0xBF7FB10F		@ 63 -0.998795456
	.word	0xBF800000		@ 64 -1.000000000
	.word	0xBF7FB10F		@ 65 -0.998795456
	.word	0xBF7EC46D		@ 66 -0.995184727
	.word	0xBF7D3AAC		@ 67 -0.989176510
	.word	0xBF7B14BE		@ 68 -0.980785280
	.word	0xBF7853F8		@ 69 -0.970031253
	.word	0xBF74FA0B		@ 70 -0.956940336
	.word	0xBF710908		@ 71 -0.941544065
	.word	0xBF6C835E		@ 72 -0.923879533
	.word	0xBF676BD8		@ 73 -0.903989293
	.word	0xBF61C598		@ 74 -0.881921264
	.word	0xBF5B941A		@ 75 -0.857728610
	.word	0xBF54DB31		@ 76 -0.831469612
	.word	0xBF4D9F02		@ 77 -0.803207531
	.word	0xBF45E403		@ 78 -0.773010453
	.word	0xBF3DAEF9		@ 79 -0.740951125
	.word	0xBF3504F3		@ 80 -0.707106781
	.word	0xBF2BEB4A		@ 81 -0.671558955
	.word	0xBF226799		@ 82 -0.634393284
	.word	0xBF187FC0		@ 83 -0.595699304
	.word	0xBF0E39DA		@ 84 -0.555570233
	.word	0xBF039C3D		@ 85 -0.514102744
	.word	0xBEF15AEA		@ 86 -0.471396737
	.word	0xBEDAE880		@ 87 -0.427555093
	.word	0xBEC3EF15		@ 88 -0.382683432
	.word	0xBEAC7CD4		@ 89 -0.336889853
	.word	0xBE94A031		@ 90 -0.290284677
	.word	0xBE78CFCC		@ 91 -0.242980180
	.word	0xBE47C5C2		@ 92 -0.195090322
	.word	0xBE164083		@ 93 -0.146730474
	.word	0xBDC8BD36		@ 94 -0.098017140
	.word	0xBD48FB30		@ 95 -0.049067674
	.word	0x00000000		@ 96  0
	.word	0x3D48FB30		@ 97  0.049067674
	.word	0x3DC8BD36		@ 98  0.098017140
	.word	0x3E164083		@ 99  0.146730474
	.word	0x3E47C5C2		@ 100 0.195090322
	.word	0x3E78CFCC		@ 101 0.242980180
	.word	0x3E94A031		@ 102 0.290284677
	.word	0x3EAC7CD4		@ 103 0.336889853
	.word	0x3EC3EF15		@ 104 0.382683432
	.word	0x3EDAE880		@ 105 0.427555093
	.word	0x3EF15AEA		@ 106 0.471396737
	.word	0x3F039C3D		@ 107 0.514102744
	.word	0x3F0E39DA		@ 108 0.555570233
	.word	0x3F187FC0		@ 109 0.595699304
	.word	0x3F226799		@ 110 0.634393284
	.word	0x3F2BEB4A		@ 111 0.671558955
	.word	0x3F3504F3		@ 112 0.707106781
	.word	0x3F3DAEF9		@ 113 0.740951125
	.word	0x3F45E403		@ 114 0.773010453
	.word	0x3F4D9F02		@ 115 0.803207531
	.word	0x3F54DB31		@ 116 0.831469612
	.word	0x3F5B941A		@ 117 0.857728610
	.word	0x3F61C598		@ 118 0.881921264
	.word	0x3F676BD8		@ 119 0.903989293
	.word	0x3F6C835E		@ 120 0.923879533
	.word	0x3F710908		@ 121 0.941544065
	.word	0x3F74FA0B		@ 122 0.956940336
	.word	0x3F7853F8		@ 123 0.970031253
	.word	0x3F7B14BE		@ 124 0.980785280
	.word	0x3F7D3AAC		@ 125 0.989176510
	.word	0x3F7EC46D		@ 126 0.995184727
	.word	0x3F7FB10F		@ 127 0.998795456
