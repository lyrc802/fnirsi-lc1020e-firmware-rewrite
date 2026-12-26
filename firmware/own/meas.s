@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ meas.s - what surrounds the measurement engine (own/eng_*.c). Part of the FNIRSI LC1020E firmware rewrite.
@
@ - own_measure: the call of the main loop (system_40.s 0x080281D4, in place of fn_0800a068): the engine's pass;
@ - own_fact (the frequency made; the plan: eng_freq.c),
@   own_fcal (the calibrated frequencies around it), own_metro_setup (TIM5);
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
	bl	gc_on		@ the gain applied: no decade interpolation (2.1)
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
@   interpolation unless the calibration's gain was applied), s19 =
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
@ ----------------------------------------------------------------------------
@ own_fact - r0 = frequency word -> s0 = the frequency made of it, 144 MHz k / (n a + d) (eng_freq.c ne_wave;
@   exactly the word for the six of the FREQ key). Changes r0..r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.global	own_fact
	.thumb_func
	.type	own_fact, %function
own_fact:
	push	{r4, lr}
	ldr	r4, =OWN_FUNC + MF_FPF
	cbz	r0, 1f			@ (0 marks an empty plan)
	ldr	r1, [r4]
	cmp	r1, r0
	beq	2f
1:	vpush	{s2-s15}
	bl	ne_wave
	vpop	{s2-s15}
2:	ldrb	r0, [r4, #MF_FPN - MF_FPF]
	ldr	r1, [r4, #MF_FPA - MF_FPF]
	ubfx	r2, r1, #0, #17		@ a
	mul	r2, r2, r0
	add	r1, r2, r1, asr #23	@ n a + d, below 2^24
	ldrb	r0, [r4, #MF_FPN - MF_FPF + 1]
	ldr	r2, =144000000
	vmov	s0, r2
	vmov	s1, r0
	vcvt.f32.u32	s0, s0
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1	@ exact
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1
	pop	{r4, pc}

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
	ldr	r2, [r3, #4]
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
fplan_tab:				@ the FREQ key's six: Hz, which of fplan_cal
	.word	60, 0, 100, 0, 120, 1, 1000, 2, 10000, 3, 100000, 4, 0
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
@ meas_restart_dac - for eng_cal.c: fn_08009f10, the DAC table
@   rebuilt (ne_start_table), the ADCs re-initialised, the measurement restarted (the marker
@   0x200011FC cleared: meas_watch applies a settle of kind 0). Main loop only,
@   as the key paths and LCR_SET call it. AAPCS.
@ ============================================================================
	.global	meas_restart_dac
	.thumb_func
	.type	meas_restart_dac, %function
meas_restart_dac:
	b.w	fn_08009f10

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
@     strictly increasing: r0 = 0 (the stage-1 chain for this reading); skipped where the calibration's
@     gain was applied (gc_on): |Z|c = |Zdut| then;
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
	str	r0, [sp]		@   + j 0, at sp + 44
	mov	r0, #0
	str	r0, [sp, #44]
	bl	gc_on
	cbz	r0, 1f
	bl	clip_act		@ the leads as eng_clips.c measured them
	cbz	r0, 1f
	vstr	s28, [sp]		@ their cable
	vstr	s29, [sp, #44]
	b	.Lco_zdut
1:
	bl	co_act			@ the set in use: s23..s27, r8
	cmp	r0, #0
	beq	.Lco_none		@ its short unusable
.Lco_refs:
	bl	gc_on		@ the gain applied: no S4.2 (K) references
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
	vldr	s3, [sp, #44]
	vmul.f32	s0, s16, s2
	vmls.f32	s0, s17, s3
	vmul.f32	s1, s17, s2
	vmla.f32	s1, s16, s3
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
	bl	gc_on		@ changes r0, r1 only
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
	mov	r12, #0			@ (the flags stay)
	str	r12, [sp, #44]
	ittt	ne
	vstrne	s28, [sp]		@ their cable
	vstrne	s29, [sp, #44]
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

