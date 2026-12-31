@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
@ fit.s - the amplitude fit on the meter (idea 2, step 5): from the points the sweep engine amp.s
@ stored in the record pool (recs.s), per frequency the gains nu[c5], zeta[c8][c6] and per gain code
@ a quadratic amplitude curve, magnitude and phase, fitted by a streaming Givens QR in float32;
@ kept as it is by eng_cal.c gc_save.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Model per point (Python original: lyrc802's tools/ppm/amp_qr32.py; the test model
@ tests/fit_model.py computes every step below in the same float32 order):
@   y = ln |Z_nom| (magnitude) or arg Z_nom (phase) = P[part] + nu[c5] + zeta[8 c8 + c6]
@       + c_V[c5](a_V) - c_I[c6](a_I),  c(a) = (c1 + c2 a) a,  a = ln (counts / 1141)
@   (1141 = zombu4's gauge node A[2] = 1141 counts; the curves are 0 there, so nu / zeta are the gains at that signal).
@ Passes (each re-reads the points): 1 kHz magnitude with P free (P[lowest part] = 0, nu[most
@ used c5] = 0), then the gauge; 1 kHz phase (true phase 0: no P, but a free phase constant for
@ each link part, end record flags bit 2: the 120k / 180k parts, 1.02.57, pinned by the
@ cells they share with the other parts; immune to the clip-in's own 0.4-2 pF); 10 kHz, 100 kHz magnitude
@ (P fixed) and phase; 100 Hz magnitude and phase with the 1 kHz curves on the right-hand side.
@ At 10 and 100 kHz each part above 11 kOhm (its first 1 kHz point) has its own constant too, in
@ magnitude and phase (1.02.76; before: P fixed, 100 kHz phase D2): its stray C takes 3 % (120 k) to
@ 30 % (470 k) off |Z| at 100 kHz, which went into the level curves of every cell. Phase rows need Re Z > 0 and |Im Z| <= Re Z / 2.
@ Gauge (D1 = G3), after the 1 kHz magnitude pass, one shift g of every P
@ (and -g of every 1 kHz zeta): known values (end record word 3, 9 Ohm..2.42 MOhm) -> the mean
@ of ln known - P weighted by 1 / u^2 (1.02.34: u = tolerance / sqrt 3 for a
@ 0.1 / 0.05 / 0.02 / 0.01 % part, 0.02 % for a measured one; end record flags bits 4..6; 1.02.71:
@ u^2 + e^2, e = 2 mOhm / R + R x 0.1 nS: what the short / open leave at the ends); else the factory readings (word 2) of parts with |Z| 100 Ohm..100 kOhm -> the
@ median of ln reading - P; else the mean of ln |Z| (first 1 kHz point) - P.
@ Without a known value the scale is FNIRSI's own at 10 kOhm, 1 kHz, 0.3 V (fit_anchor, gauge kind 4);
@ the median only when that point is missing.
@ Fixture (1.02.36): each row's y has the Kelvin clips taken out first, the term
@   meas_comp will add back (fit_fix): q = Zm / R for a true R through the stored short / open of
@   the point's frequency at 0.2 V; magnitude y - ln |q|, phase y - arg q. A fit saved before
@   1.02.36 is refitted by Save (the points stay valid).
@ Weights (1.02.76): each row x sqrt w, w from the predicted noise of its point (fit_wt); the points
@   come with the drift correction smoothed (recs.s pool_rdc).
@ Wrong points (2026-12-24: six points of a run in which the leads had moved turned a level curve upside down): every pass
@   is solved HB_RND times more; before each the median of |y - model| over its points (fit_r_row in FG_RES, bins of a quarter octave
@   in HB_HIST), then the rows again, those further off than HB_K medians (3 sigma) weighed down by limit / distance (Huber, as fq.s).
@ A column whose |R_ii| is below 1e-6 x the largest is unidentified: 0, its mask bits clear.
@ What is kept: the eight sets FT_SETS and the ranges FT_RNGS of the curves (100 / 120 / 60 Hz read with the
@ 1 kHz curves), eng_cal.c.
@
@ Runs as a state of amp.s (AM_ST = AS_FIT: a sweep, a lock over USB answer busy):
@ amp_step calls fit_step once per main-loop pass; FIT_CHUNK records per pass (watchdog). Stop
@ = AM_KEY (any key, gc_key) or the power-off path, at every pass. B6 (lyrc802 2026-12-21):
@ the passes and a coverage scan (FG_COVER) end idle with AW_FITRDY / AW_FITCOV and nothing
@ written; Save (amp_save_start) then runs FG_SAVE (build + commit in one pass) and FG_FQ (fq.s),
@ both not stoppable, shown as "Saving..."; then all of it twice more, FT_AGAIN: the
@ socket's Short / Open, taken out of the points, are corrected with the record in use (eng_clips.c
@ nk_true), in the first round the one from before; a third would change under 15 ppm. RAM: FIT_RAM (own.inc, no-init, set up by
@ amp_fit_start), R + z in the parity SRAM PSRAM_BASE (16 KB: up to NMAX = 88 unknowns; it
@ is free again when gc_save puts the record together there). Flash: only read here (the sweep area).
@ Leftover check (1.02.78, FG_COVER): per resistor the weighted mean of |y - model| over its 1 kHz
@ magnitude points; the worst one above F_POOR (0.1 %; a good run has 0.01 %, 2.2M 0.03 %) is named
@ at the end like a missing term (AW_FITCOV).

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ ---- FIT_RAM offsets ----
	.equ	FT_STG,		0x00		@ stage FG_*
	.equ	FT_PASS,	0x04		@ pass 0..7 (fit_passes)
	.equ	FT_RP,		0x08		@ next record
	.equ	FT_N,		0x0C		@ unknowns of the pass
	.equ	FT_MODE,	0x10		@ pass byte: fi | comp << 3 | free << 4 | curves << 5 | d2 << 6
	.equ	FT_U,		0x14		@ bit part: finished (end record) and a 1 kHz point
	.equ	FT_FIN,		0x18		@ bit part: end record seen
	.equ	FT_HAVE,	0x1C		@ bit part: first 1 kHz point seen
	.equ	FT_PM,		0x20		@ pass: parts with rows
	.equ	FT_ZM,		0x24		@ pass: cells with rows, bit 8 c8 + c6
	.equ	FT_C6M,		0x28		@ pass: c6 codes with rows
	.equ	FT_AGAIN,	0x2C		@ Save's second and third round: 1, 2 (fit_step .Lfp_fq)
	.equ	FT_REF,		0x30		@ pass: nu gauge code
	.equ	FT_G,		0x34		@ gauge shift (f32)
	.equ	FT_GK,		0x38		@ gauge kind: 1 nominal, 2 factory readings, 3 known values, 4 FNIRSI's 10 kOhm, 5 eng_tab.c
	.equ	FT_RES,		0x3C		@ detail of the end: n, or a part
	.equ	FT_ZP,		0x40		@ address of z (after R)
	.equ	FT_CNT5,	0x50		@ pass: rows per c5 (8 halfwords)
	.equ	FT_COLP,	0x60		@ column of P[part] (32 bytes, 0xFF none)
	.equ	FT_COLN,	0x80		@ column of nu[c5] (8)
	.equ	FT_COLZ,	0x88		@ column of zeta[cell] (32)
	.equ	FT_COLV,	0xA8		@ first column of c_V[c5] (8)
	.equ	FT_COLI,	0xB0		@ first column of c_I[c6] (8)
	.equ	FT_CR,		0xF0		@ pass: lo5[8], hi5[8], lo6[8], hi6[8] (u16, A x 16)
	.equ	FT_P,		0x140		@ P[32] (f32)
	.equ	FT_LNZ,		0x1C0		@ ln |Z| of each part's first 1 kHz point
	.equ	FT_FAC,		0x240		@ its value by FNIRSI's curve, 0 none (f32 bits; eng_tab.c ne_val_step)
	.equ	FT_KNOWN,	0x2C0		@ end record word 3: known value (f32 bits, 0 none)
	.equ	FT_X,		0x340		@ the row (NMAX f32); scratch of the gauge
	.equ	FT_B,		0x4A0		@ the solution (NMAX f32)
	.equ	FT_OK,		0x600		@ identified (NMAX bytes)
	.equ	FT_SETS,	0x660		@ 8 coefficient sets, index 2 slot + comp
	.equ	FT_RNGS,	0xFA0		@ per slot (100 Hz, 1k, 10k, 100k) the 1 kHz.. ranges (64 B)
	.equ	FT_CK,		0x10A0		@ leftover check, parts 0..7: sum w |r|, sum w
	.equ	NCK,		8
	.equ	FT_KC,		FT_CK + 8 * NCK		@ end record flags bits 4..6 per part: tolerance code (32 bytes)
	.equ	FT_LK,		FT_KC + 32	@ bit part: a link part (end record flags bit 2, 1.02.57)
	.equ	FT_RND,		FT_LK + 4	@ the pass's round, 0 = every point as it is
	.equ	FT_LIM,		FT_LK + 8	@ further off than this is weighed down (f32)
	.equ	FT_AR,		FT_LK + 12	@ the anchor: the 10 k part's record (4 words; word 0 = 0: none)
	.equ	FT_03V,		FT_LK + 28	@ bit part: ladder step 8 was 0.3 V (end record flags bit 3)
	.equ	FT_END,		FT_LK + 32
	.if	FT_END > FIT_SIZE
	.error	"fit.s: the state does not fit FIT_SIZE"
	.endif
@ the anchor's point (fit_anchor)
	.equ	AR_CELL,	1 | 1 << 3 | 2 << 6	@ byte 0 of its record: c5 1, c6 1, c8 2
	.equ	AR_LAD,		8		@ 0.3 V, in older runs 0.3174802 V (FT_03V)
	.equ	AR_PT,		AR_CELL | AR_LAD << 24
	.equ	AR_TAB,		V_BLOCK + 4 + 2 * 0x90 + 0x30 + 7 * 4	@ 1 kHz, 0.3 V: the 10 k reference
	.equ	F_AK,		0x3F71E7A4	@ 0.3 V / 0.3174802 V
@ coefficient set
	.equ	CS_NU,		0
	.equ	CS_Z,		32
	.equ	CS_CV,		160		@ (c1, c2) per c5
	.equ	CS_CI,		224		@ (c1, c2) per c6
	.equ	CS_NUOK,	288
	.equ	CS_CVOK,	289
	.equ	CS_CIOK,	290
	.equ	CS_ZOK,		292
	.equ	CS_SIZE,	296

	.equ	NMAX,		88
	.equ	FIT_CHUNK,	32		@ records per main-loop pass
	.equ	NPASS,		8
	.equ	FG_SCAN0,	0		@ stages
	.equ	FG_VAL,		1		@ the parts' values by FNIRSI's curve (eng_tab.c ne_val_step)
	.equ	FG_SETB,	2
	.equ	FG_ROWS,	3
	.equ	FG_SOLVE,	4
	.equ	FG_SAVE,	5		@ the fit is ready: Save (amp_save_start) writes from here
	.equ	FG_COVER,	6		@ the coverage scan after the passes (fit_r_cover)
	.equ	FG_FQ,		7		@ after gc_save: the frequency fit of fq.s (not stoppable)
	.equ	FG_TAB,		9		@ no resistors: eng_tab.c, a step a pass (not stoppable, under a second)
	.equ	FG_SELF,	10		@ the self-calibration's run: eng_self.c, a step a pass
	.equ	FG_RES,		8		@ how far the points lie from the solution
	.equ	HB_RND,		2
	.equ	HB_N,		64		@ bins, words
	.equ	HB_HIST,	PSRAM_BASE + 0x3F00	@ behind R and z of NMAX unknowns
	.equ	HB_LOW,		(127 - 20) << 2	@ the first bin: 2^-20
	.equ	HB_K,		0x408E5461	@ 4.4478 = 3 x 1.4826
	.if	(NMAX * (NMAX + 1) / 2 + NMAX) * 4 > 0x3F00
	.error	"fit.s: R and z run into HB_HIST"
	.endif
	.equ	PM_COMP,	1 << 3		@ pass byte bits
	.equ	PM_FREE,	1 << 4
	.equ	PM_CURV,	1 << 5
	.equ	REC_END_TAG,	0xF0
	.equ	AR_OK,		0		@ answers of amp_fit_start (amp.s AR_*)
	.equ	AR_BUSY,	1
	.equ	AR_NOTNOW,	2
	.equ	AR_NONEW,	3
	.equ	AW_STOP,	2		@ end reasons in AM_WHY (amp.s AW_* 1..9)
	.equ	AW_LEFT,	3
	.equ	AW_FITOK,	10		@ the record is written and in use
	.equ	AW_FITNONE,	11		@ no finished resistor with 1 kHz points
	.equ	AW_FITBIG,	12		@ more than NMAX unknowns (FT_RES = n)
	.equ	AW_FITBAD,	13		@ gc_save: a curve makes no sense
	.equ	AW_FITWR,	14		@ gc_save: it did not get into the flash
	.equ	AW_FITRDY,	15		@ the fit is done, not saved (Save: amp_save_start)
	.equ	AW_FITCOV,	16		@ as AW_FITRDY, but a cell lacks its 1 kHz term (FT_RES = part), or
						@   the part fits badly (FT_RES = part | FR_POOR)
	.equ	FR_POOR,	0x100
	.equ	F_POOR,		0x3A83126F	@ 0.001
@ floats
	.equ	F_A0X,		0x468EA000	@ 16 x 1141
	.equ	F_LN2,		0x3F317218
	.equ	F_EPS,		0x358637BD	@ 1e-6
	.equ	F_LN100,	0x40935D8E
	.equ	F_LN1E5,	0x413834F1
	.equ	F_LN11K,	0x4114E3F2
	.equ	F_KLO,		0x41100000	@ 9: the 10 Ohm slot's low end
	.equ	F_2M,		0x3B03126F	@ 0.002
	.equ	F_1EM10,	0x2EDBE6FF	@ 1e-10
	.equ	F_3E6,		0x4A371B00	@ 3e6
	.equ	F_1E5,		0x47C35000
	.equ	F_KHI,		0x4A13B480	@ 2.42e6: the 2.2M slot's high end
	.equ	F_1E6,		0x49742400
	.equ	F_ONE,		0x3F800000
	.equ	F_W150,		0x4C298AC7	@ 1 / (150e-6)^2
	.equ	F_004,		0x3D23D70A	@ 0.04
	.equ	FI_HIGH,	(1 << 3) | (1 << 4) | (0xF << 7) | (1 << 13) | (1 << 14)	@ fi at 10 kHz and above
	.equ	SQRT2_BITS,	0x3FB504F3

	.section .rodata.own.fit,"a",%progbits
	.p2align 2
fit_passes:
	.byte	2 | PM_FREE | PM_CURV, 2 | PM_COMP | PM_CURV, 3 | PM_CURV, 3 | PM_COMP | PM_CURV
	.byte	4 | PM_CURV, 4 | PM_COMP | PM_CURV, 0, 0 | PM_COMP
fit_kw:						@ G3 weight 1 / u^2 per tolerance code, relative to 0.1 %:
	.float	8.3333333, 1.0, 4.0, 25.0, 100.0	@ measured (u 0.02 %), 0.1, 0.05, 0.02, 0.01 %
fit_slot:					@ fi -> slot (fi 0, 2, 3, 4)
	.byte	0, 0, 1, 2, 3, 0, 0, 0
fit_nc:						@ 16 x 1.1e-7 x R[c8] (fit_nz)
	.float	1.76e-4, 1.76e-3, 1.76e-2, 1.76e-1
fit_lnc:					@ 1/9, 1/7, 1/5, 1/3
	.word	0x3DE38E39, 0x3E124925, 0x3E4CCCCD, 0x3EAAAAAB
fit_atc:					@ -1/11, 1/9, -1/7, 1/5, -1/3
	.word	0xBDBA2E8C, 0x3DE38E39, 0xBE124925, 0x3E4CCCCD, 0xBEAAAAAB

	.section .text.own.fit,"ax",%progbits

@ ----------------------------------------------------------------------------
@ amp_fit_start - the fit starts (step 7's screen; the tests). r0 = AR_OK (running), AR_BUSY (a
@   sweep or a fit runs), AR_NOTNOW (gc_busy refuses, or a USB
@   lock holds), AR_NONEW (no run in the record pool). The passes end with AW_FITRDY / AW_FITCOV:
@   nothing is written until amp_save_start. Changes r0..r3, r12.
@ amp_save_start - Save of a finished fit (AM_WHY AW_FITRDY / AW_FITCOV; any sweep start clears
@   AM_WHY, a restart zeroes it): FG_SAVE runs (gc_save, then fq.s). r0 = AR_OK, AR_BUSY,
@   AR_NOTNOW, AR_NONEW (no finished fit). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.global	amp_fit_start
	.thumb_func
	.type	amp_fit_start, %function
amp_fit_start:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	bl	fit_free
	cbnz	r0, .Lfs_out
	bl	amp_scan
	cbnz	r0, .Lfs_out		@ AR_NONEW
	ldr	r0, =FIT_RAM
	movs	r1, #0
	ldr	r2, =FT_END
1:	subs	r2, r2, #4
	str	r1, [r0, r2]
	bne	1b
	movs	r0, #1
	bl	ne_side_new		@ the leak and the path, as far as known, are taken out of its readings
	bl	ne_self_start
	cbz	r0, 1f
	ldr	r1, =FIT_RAM
	movs	r0, #FG_SELF
	str	r0, [r1, #FT_STG]
	b	.Lfs_go
1:	bl	ne_side_new		@ (r0 = 0) not a run of the self-calibration
	movs	r0, #AR_NONEW
	b	.Lfs_out

	.global	amp_save_start
	.thumb_func
	.type	amp_save_start, %function
amp_save_start:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	bl	fit_free
	cbnz	r0, .Lfs_out
	ldr	r1, [r4, #AM_WHY]
	movs	r0, #AR_NONEW
	cmp	r1, #AW_FITRDY
	beq	.Lfs_go			@ FT_STG is FG_SAVE (fit_cover_done)
	cmp	r1, #AW_FITCOV
	bne	.Lfs_out
.Lfs_go:
	movs	r1, #0
	str	r1, [r4, #AM_KEY]
	str	r1, [r4, #AM_WHY]
	movs	r1, #AS_FIT
	str	r1, [r4, #AM_ST]
	movs	r0, #AR_OK
.Lfs_out:
	pop	{r4, pc}

@ fit_tab_go - eng_tab.c begins: the state cleared, AM_ST = AS_FIT, stage FG_TAB. Changes r0..r3.
	.global	fit_tab_go
	.thumb_func
	.type	fit_tab_go, %function
fit_tab_go:
	ldr	r0, =FIT_RAM
	movs	r1, #0
	ldr	r2, =FT_END
1:	subs	r2, r2, #4
	str	r1, [r0, r2]
	bne	1b
	movs	r2, #FG_TAB
	str	r2, [r0, #FT_STG]
	ldr	r0, =OWN_AMP
	str	r1, [r0, #AM_KEY]
	str	r1, [r0, #AM_WHY]
	movs	r1, #AS_FIT
	str	r1, [r0, #AM_ST]
	bx	lr

@ fit_free - r0 = AR_OK (no sweep or fit runs, nothing refuses), AR_BUSY or AR_NOTNOW. Changes
@   r0..r3, r12.
	.thumb_func
	.type	fit_free, %function
fit_free:
	push	{r4, lr}
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]
	cbnz	r0, 2f
	movs	r0, #1			@ the KEY job of a press over USB may still be active
	bl	gc_busy
	cbnz	r0, 1f
	ldr	r1, =OWN_GC
	ldr	r0, [r1, #GC_LOCK]
	cbnz	r0, 1f
	movs	r0, #AR_OK
	pop	{r4, pc}
1:	movs	r0, #AR_NOTNOW
	pop	{r4, pc}
2:	movs	r0, #AR_BUSY
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ fit_step - one main-loop pass of the fit (amp_step, AM_ST = AS_FIT). Changes r0..r3, r12,
@   s0..s15.
@ ----------------------------------------------------------------------------
	.global	fit_step
	.thumb_func
	.type	fit_step, %function
fit_step:
	push	{r4, r5, r6, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, =OWN_AMP
	ldr	r6, [r4, #FT_STG]
	cmp	r6, #FG_SAVE
	beq	.Lfp_save		@ not stoppable ("Saving...")
	cmp	r6, #FG_TAB
	beq	.Lfp_tab
	ldr	r0, [r4, #FT_AGAIN]
	cbnz	r0, 7f			@ ("Saving..." still: no key ends it)
	ldr	r0, [r5, #AM_KEY]
	cmp	r0, #0
	bne	.Lfp_stop
7:	ldr	r0, =OWN_CTL
	ldr	r0, [r0, #CT_FLAGS]
	tst	r0, #CF_OFF | CF_OFF_WAIT
	bne	.Lfp_left
	cmp	r6, #FG_SELF
	bne	1f
	bl	ne_self_step		@ r0 = 0: more to do, else AW_*
	cmp	r0, #0
	beq	.Lfp_out
	cmp	r0, #AW_FITRDY
	it	ne
	cmpne	r0, #AW_FITCOV
	bne	.Lfp_end
	movs	r1, #FG_SAVE
	str	r1, [r4, #FT_STG]
	ldr	r1, [r4, #FT_AGAIN]
	cmp	r1, #0
	bne	.Lfp_out		@ the second round: saved at once
	b	.Lfp_end
1:	b	.Lfp_out
.Lfp_save:
	bl	ne_self_mine
	cbz	r0, 1f
	bl	ne_self_save
	cmp	r0, #AW_FITOK
	bne	.Lfp_end
	ldr	r6, [r4, #FT_AGAIN]
	cmp	r6, #1
	bhs	.Lfp_end
	movs	r1, #0
	str	r1, [r5, #AM_ST]
	bl	amp_fit_start		@ once more, the Short, the Open, the leak and the path now by the gains just found
	cmp	r0, #AR_OK
	mov	r0, #AW_FITOK		@ (refused: the first round's stays, it is saved)
	bne	.Lfp_end
	movs	r0, #1
	str	r0, [r4, #FT_AGAIN]
	b	.Lfp_out
1:	movs	r0, #AW_FITNONE
	b	.Lfp_end
.Lfp_tab:
	ldr	r0, =OWN_CTL
	ldr	r0, [r0, #CT_FLAGS]
	tst	r0, #CF_OFF | CF_OFF_WAIT
	bne	.Lfp_left
	bl	ne_tab_step		@ r0 = 0: more to do, else AW_*
	cmp	r0, #0
	bne	.Lfp_end
	b	.Lfp_out
.Lfp_stop:
	movs	r0, #AW_STOP
	b	.Lfp_end
.Lfp_left:
	movs	r0, #AW_LEFT
.Lfp_end:
	bl	fit_end
.Lfp_out:
	pop	{r4, r5, r6, pc}

	.ltorg

	.ltorg

@ fit_end - r0 = why: idle, AM_WHY; after the first round always AW_FITOK, a record is in use. Then the
@   leak and the path as the calibration kept wants them (eng_clips.c). Changes r0..r3, r12, s0..s15.
	.global	fit_end
	.thumb_func
	.type	fit_end, %function
fit_end:
	ldr	r1, =FIT_RAM
	ldr	r1, [r1, #FT_AGAIN]
	cmp	r1, #0
	it	ne
	movne	r0, #AW_FITOK
	ldr	r1, =OWN_AMP
	str	r0, [r1, #AM_WHY]
	movs	r0, #0
	str	r0, [r1, #AM_ST]
	b	ne_side_new

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_fix - r0 = point record, r1 = 1 phase / 0 magnitude, s0 = y -> s0 = y without the fixture:
@   the short / open of the point's frequency (byte 2 fi) at 0.2 V, the Kelvin set (meas.s co_kel,
@   else co_act: meas_comp's own parse and rules), R = |Z_nom|, q = Zm / R = Zs / R + 1 / (1 + R Yo)
@   (Yo = 0 when the open is unusable; co_cap's rule as meas_comp's gain path); magnitude y - ln |q|, phase y - arg q. No usable short,
@   R <= 0, Re q <= 0, Re q >= 2, |Im q| > Re q / 2 or not ordered: y unchanged. Keeps r4..r11,
@   s16..s31; changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.global	fit_fix
	.thumb_func
	.type	fit_fix, %function
fit_fix:
	push	{r4, r5, r7, r8, r9, lr}
	vpush	{s16-s29}
	mov	r4, r0
	mov	r5, r1
	vmov.f32	s16, s0		@ y
	ldrb	r0, [r4, #2]		@ fi
	ldrb	r1, [r4]		@ its cell
	bl	clip_fix		@ the clips as eng_clips.c measured them
	cbnz	r0, .Lfx_q
	ldrb	r0, [r4, #2]
	movs	r1, #0x90
	ldr	r7, =V_CAL_COPY + 0x30	@ level index 1 = 0.2 V
	mla	r7, r0, r1, r7
	bl	co_kel
	mov	r9, r0			@ r9 = 1: the Kelvin set by co_kel (co_cap's neighbour too)
	cbnz	r0, 1f
	bl	co_act
	cmp	r0, #0
	beq	.Lfx_out		@ no usable short
1:	mov	r0, r9
	bl	co_cap			@ the open as the corrected readings see it (1.02.38, 1.02.55)
.Lfx_q:
	vldr	s0, [r4, #8]
	vldr	s1, [r4, #12]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s17, s0		@ s17 = R
	vcmp.f32	s17, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lfx_out
	vmov.f32	s2, #1.0	@ den = 1 + R Yo
	movs	r0, #0
	vmov	s3, r0
	cmp	r8, #0
	beq	2f
	vmla.f32	s2, s17, s26
	vmul.f32	s3, s17, s27
2:	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3
	vdiv.f32	s5, s2, s4	@ Re 1 / den
	vdiv.f32	s6, s3, s4
	vneg.f32	s6, s6		@ Im 1 / den
	vdiv.f32	s0, s24, s17
	vadd.f32	s0, s0, s5	@ Re q
	vdiv.f32	s1, s25, s17
	vadd.f32	s1, s1, s6	@ Im q
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lfx_out		@ Re q <= 0 or not ordered
	vmov.f32	s2, #2.0
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bge	.Lfx_out
	vmov.f32	s2, #0.5
	vmul.f32	s2, s0, s2
	vabs.f32	s3, s1
	vcmp.f32	s3, s2
	vmrs	APSR_nzcv, fpscr
	bhi	.Lfx_out		@ |Im q| > Re q / 2 or not ordered
	cbnz	r5, 3f
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	bl	fit_ln
	vmov.f32	s1, #0.5
	vmul.f32	s0, s0, s1	@ ln |q|
	b	4f
3:	vdiv.f32	s0, s1, s0
	bl	fit_atan		@ arg q
4:	vsub.f32	s16, s16, s0
.Lfx_out:
	vmov.f32	s0, s16
	vpop	{s16-s29}
	pop	{r4, r5, r7, r8, r9, pc}

	.ltorg

	.ltorg

@ fit_z - r0 = point record -> s0, s1 = re, im, without what the meter adds by itself (eng_path.c: the leak at every gain, the rest at V gains from 4 on). Changes r0..r3, s2..s7.
	.global	fit_z
	.thumb_func
	.type	fit_z, %function
fit_z:
	push	{r12, lr}
	vpush	{s8-s15}
	bl	ne_path_pt
	vpop	{s8-s15}
	pop	{r12, pc}

@ ----------------------------------------------------------------------------
@ fit_ymag - r0 = point record -> s0 = ln |Z| = ln(re^2 + im^2) / 2. fit_yph - s0 = arg Z =
@   atan(im / re) (fit_keep checked re > 0, |im| <= re / 2). Both change r0..r3, s0..s7.
@ ----------------------------------------------------------------------------
	.global	fit_ymag
	.global	fit_ymag
	.thumb_func
	.type	fit_ymag, %function
fit_ymag:
	push	{lr}
	bl	fit_z
	vmul.f32	s0, s0, s0
	vmul.f32	s1, s1, s1
	vadd.f32	s0, s0, s1
	bl	fit_ln
	vmov.f32	s1, #0.5
	vmul.f32	s0, s0, s1
	pop	{pc}

	.global	fit_yph
	.thumb_func
	.type	fit_yph, %function
fit_yph:
	push	{r4, lr}
	bl	fit_z
	pop.w	{r4, lr}
	vdiv.f32	s0, s1, s0
	@ fall into fit_atan
@ fit_atan - s0 = x (|x| <= 0.5) -> s0 = atan x: t = x / (sqrt(x^2 + 1) + 1), atan x = 2 atan t,
@   the series of atan t to t^11 by Horner (fit_atc). Changes r0, r1, s0..s5.
	.global	fit_atan
	.thumb_func
	.type	fit_atan, %function
fit_atan:
	vmov.f32	s1, #1.0
	vmul.f32	s2, s0, s0
	vadd.f32	s2, s2, s1
	vsqrt.f32	s2, s2		@ h
	vadd.f32	s2, s2, s1
	vdiv.f32	s0, s0, s2	@ t
	vmul.f32	s3, s0, s0	@ t2
	ldr	r0, =fit_atc
	vldr	s4, [r0]
	movs	r1, #4
1:	adds	r0, r0, #4
	vldr	s5, [r0]
	vmul.f32	s4, s4, s3
	vadd.f32	s4, s4, s5
	subs	r1, r1, #1
	bne	1b
	vmul.f32	s4, s4, s3
	vadd.f32	s4, s4, s1
	vmul.f32	s0, s0, s4
	vadd.f32	s0, s0, s0
	bx	lr

@ fit_ln - s0 = x > 0 finite -> s0 = ln x: x = m 2^e with m in [0.707, 1.414); u = (m - 1) /
@   (m + 1), ln m = 2 u (1 + u^2 / 3 + .. + u^8 / 9) (fit_lnc); e ln 2 + ln m. Changes r0..r3,
@   s0..s7.
	.global	fit_ln
	.thumb_func
	.type	fit_ln, %function
fit_ln:
	vmov	r0, s0
	ubfx	r1, r0, #23, #8
	subs	r1, r1, #127		@ e
	ubfx	r0, r0, #0, #23
	orr	r0, r0, #0x3F800000	@ m in [1, 2)
	ldr	r2, =SQRT2_BITS
	cmp	r0, r2
	bls	1f
	sub	r0, r0, #0x00800000	@ m / 2
	adds	r1, r1, #1
1:	vmov	s1, r0
	vmov.f32	s2, #1.0
	vsub.f32	s3, s1, s2
	vadd.f32	s4, s1, s2
	vdiv.f32	s3, s3, s4	@ u
	vmul.f32	s4, s3, s3	@ u2
	ldr	r0, =fit_lnc
	vldr	s5, [r0]
	movs	r2, #3
2:	adds	r0, r0, #4
	vldr	s6, [r0]
	vmul.f32	s5, s5, s4
	vadd.f32	s5, s5, s6
	subs	r2, r2, #1
	bne	2b
	vmul.f32	s5, s5, s4
	vadd.f32	s5, s5, s2
	vmul.f32	s5, s3, s5
	vadd.f32	s5, s5, s5	@ ln m
	vmov	s6, r1
	vcvt.f32.s32	s6, s6
	ldr	r0, =F_LN2
	vmov	s7, r0
	vmul.f32	s6, s6, s7
	vadd.f32	s0, s6, s5
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_givens - s0 = y; the row FT_X (FT_N entries) rotated into the packed upper triangle R
@   (PSRAM_BASE, row i from (i, i)) and z (FT_ZP), as tests/fit_model.py QR.add. Changes r0..r3,
@   r12, s0..s8.
@ ----------------------------------------------------------------------------
	.global	fit_givens
	.thumb_func
	.type	fit_givens, %function
fit_givens:
	push	{r4, r5, r6, r7, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, [r4, #FT_N]
	add	r6, r4, #FT_X
	ldr	r7, [r4, #FT_ZP]
	ldr	r2, =PSRAM_BASE		@ row i
	movs	r1, #0			@ i
.Lgv_i:
	cmp	r1, r5
	bhs	.Lgv_out
	ldr	r0, [r6, r1, lsl #2]
	lsls	r3, r0, #1
	beq	.Lgv_next		@ x_i = +-0
	vmov	s1, r0
	vldr	s2, [r2]		@ r = R(i, i)
	vmul.f32	s3, s2, s2
	vmul.f32	s4, s1, s1
	vadd.f32	s3, s3, s4
@ x_i so small that its
	vcmp.f32	s3, #0		@ square is 0 on an empty row: 0 / 0 made this and every later column
	vmrs	APSR_nzcv, fpscr	@ NaN, dropped as unidentified (the 1 kHz curves of c6 4..7, 2026-12-23)
	beq	.Lgv_next
	vsqrt.f32	s3, s3		@ h
	vdiv.f32	s5, s2, s3	@ c
	vdiv.f32	s6, s1, s3	@ s
	mov	r3, r2
	add	r12, r6, r1, lsl #2
	sub	r0, r5, r1
.Lgv_j:
	vldr	s2, [r3]		@ a = R(i, j)
	vldr	s1, [r12]		@ b = x_j
	vmul.f32	s7, s5, s2
	vmul.f32	s8, s6, s1
	vadd.f32	s7, s7, s8
	vstr	s7, [r3]
	vmul.f32	s7, s5, s1
	vmul.f32	s8, s6, s2
	vsub.f32	s7, s7, s8
	vstr	s7, [r12]
	adds	r3, r3, #4
	adds	r12, r12, #4
	subs	r0, r0, #1
	bne	.Lgv_j
	add	r3, r7, r1, lsl #2
	vldr	s2, [r3]		@ a = z_i
	vmul.f32	s7, s5, s2
	vmul.f32	s8, s6, s0
	vadd.f32	s7, s7, s8
	vstr	s7, [r3]
	vmul.f32	s7, s5, s0
	vmul.f32	s8, s6, s2
	vsub.f32	s0, s7, s8
.Lgv_next:
	sub	r0, r5, r1
	add	r2, r2, r0, lsl #2
	adds	r1, r1, #1
	b	.Lgv_i
.Lgv_out:
	pop	{r4, r5, r6, r7, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_solve - back substitution into FT_B / FT_OK (a column with |R_ii| < 1e-6 max |R_jj|, or
@   R_ii = 0, is unidentified: 0). Keeps r4..r11 (uses them saved).
@ ----------------------------------------------------------------------------
	.global	fit_solve
	.thumb_func
	.type	fit_solve, %function
fit_solve:
	push	{r4, r5, r6, r7, r8, r9, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, [r4, #FT_N]
	ldr	r6, =PSRAM_BASE
	movs	r0, #0
	vmov	s0, r0			@ big
	mov	r2, r6
	movs	r1, #0
1:	vldr	s1, [r2]
	vabs.f32	s1, s1
	vcmp.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s1
	sub	r0, r5, r1
	add	r2, r2, r0, lsl #2
	adds	r1, r1, #1
	cmp	r1, r5
	blo	1b
	ldr	r0, =F_EPS
	vmov	s1, r0
	vmul.f32	s4, s1, s0	@ thr
	ldr	r7, [r4, #FT_ZP]
	add	r8, r4, #FT_B
	add	r9, r4, #FT_OK
	subs	r1, r5, #1		@ i
.Lsv_i:
	lsls	r0, r5, #1		@ row start i (2n - i + 1) / 2
	subs	r0, r0, r1
	adds	r0, r0, #1
	mul	r0, r0, r1
	lsrs	r0, r0, #1
	add	r2, r6, r0, lsl #2	@ &R(i, i)
	vldr	s1, [r2]
	vabs.f32	s2, s1
	movs	r3, #0
	vcmp.f32	s2, s4
	vmrs	APSR_nzcv, fpscr
	blt	.Lsv_skip
	vcmp.f32	s2, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lsv_skip
	add	r0, r7, r1, lsl #2
	vldr	s0, [r0]		@ s = z_i
	adds	r3, r1, #1		@ j
	adds	r2, r2, #4
.Lsv_j:
	cmp	r3, r5
	bhs	.Lsv_div
	vldr	s2, [r2]
	add	r0, r8, r3, lsl #2
	vldr	s3, [r0]
	vmul.f32	s2, s2, s3
	vsub.f32	s0, s0, s2
	adds	r2, r2, #4
	adds	r3, r3, #1
	b	.Lsv_j
.Lsv_div:
	vdiv.f32	s0, s0, s1
	add	r0, r8, r1, lsl #2
	vstr	s0, [r0]
	movs	r3, #1
	strb	r3, [r9, r1]
	b	.Lsv_nx
.Lsv_skip:
	str	r3, [r8, r1, lsl #2]	@ 0.0
	strb	r3, [r9, r1]
.Lsv_nx:
	subs	r1, r1, #1
	bpl	.Lsv_i
	pop	{r4, r5, r6, r7, r8, r9, pc}

	.ltorg

	.ltorg

