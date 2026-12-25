@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ fit.s - the amplitude fit on the meter (idea 2, step 5): from the points the sweep engine amp.s
@ stored in the record pool (recs.s), per frequency the gains nu[c5], zeta[c8][c6] and per gain code
@ a quadratic amplitude curve, magnitude and phase, fitted by a streaming Givens QR in float32;
@ written as zombu4's record (id 1 GAIN + id 6 OFFS) through ocal.s ocal_validate / ocal_commit.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Model per point (Python original: lyrc802's tools/ppm/amp_qr32.py; the test model
@ tests/fit_model.py computes every step below in the same float32 order):
@   y = ln |Z_nom| (magnitude) or arg Z_nom (phase) = P[part] + nu[c5] + zeta[8 c8 + c6]
@       + c_V[c5](a_V) - c_I[c6](a_I),  c(a) = (c1 + c2 a) a,  a = counts / 1000 - 1.141
@   (1.141 = zombu4's gauge node A[2] = 1141 counts, so nu / zeta are the gains id 1 holds).
@ Passes (each re-reads the points): 1 kHz magnitude with P free (P[lowest part] = 0, nu[most
@ used c5] = 0), then the gauge; 1 kHz phase (true phase 0: no P, but a free phase constant for
@ each link part, end record flags bit 2: the 120k / 180k parts, owner's 4a 1.02.57, pinned by the
@ cells they share with the other parts; immune to the clip-in's own 0.4-2 pF); 10 kHz, 100 kHz magnitude
@ (P fixed) and phase; 100 Hz magnitude and phase with the 1 kHz curves on the right-hand side.
@ At 10 and 100 kHz each part above 11 kOhm (its first 1 kHz point) has its own constant too, in
@ magnitude and phase (1.02.76; before: P fixed, 100 kHz phase D2): its stray C takes 3 % (120 k) to
@ 30 % (470 k) off |Z| at 100 kHz, which went into the level curves of every cell. Phase rows need Re Z > 0 and |Im Z| <= Re Z / 2.
@ Gauge (owner's D1 = G3, 2026-12-15), after the 1 kHz magnitude pass, one shift g of every P
@ (and -g of every 1 kHz zeta): known values (end record word 3, 9 Ohm..2.42 MOhm) -> the mean
@ of ln known - P weighted by 1 / u^2 (1.02.34, owner 2026-12-17: u = tolerance / sqrt 3 for a
@ 0.1 / 0.05 / 0.02 / 0.01 % part, 0.02 % for a measured one; end record flags bits 4..6; 1.02.71:
@ u^2 + e^2, e = 2 mOhm / R + R x 0.1 nS: what the short / open leave at the ends); else the factory readings (word 2) of parts with |Z| 100 Ohm..100 kOhm -> the
@ median of ln reading - P; else the mean of ln |Z| (first 1 kHz point) - P.
@ (owner, 2026-12-24): without a known value the scale is FNIRSI's own at 10 kOhm, 1 kHz, 0.3 V (fit_anchor, gauge kind 4);
@ the median only when that point is missing.
@ Fixture (1.02.36, owner 2026-12-17): each row's y has the Kelvin clips taken out first, the term
@   meas_comp will add back (fit_fix): q = Zm / R for a true R through the stored short / open of
@   the point's frequency at 0.2 V; magnitude y - ln |q|, phase y - arg q. A fit saved before
@   1.02.36 is refitted by Save (the points stay valid).
@ Weights (1.02.76): each row x sqrt w, w from the predicted noise of its point (fit_wt); the points
@   come with the drift correction smoothed (recs.s pool_rdc).
@ Wrong points (2026-12-24: six points of a run in which the leads had moved turned a level curve upside down): every pass
@   is solved HB_RND times more; before each the median of |y - model| over its points (fit_r_row in FG_RES, bins of a quarter octave
@   in HB_HIST), then the rows again, those further off than HB_K medians (3 sigma) weighed down by limit / distance (Huber, as fq.s).
@ A column whose |R_ii| is below 1e-6 x the largest is unidentified: 0, its mask bits clear.
@ Record: META (note "amplitude fit"), GAIN (120 Hz and 60 Hz = the 100 Hz entries; factor =
@ exp(-(mag + i phase)) by ocal_cexp; a factor that ocal_factor_ok refuses: bits clear, 1 + 0i),
@ CLIP / SETTLE / MONITOR / BIAS copied from the active record when present there, OFFS (own
@ node set, dense over 200..2047 counts; node = the curve x 1e6 (stored 0..3) or 1e5, rounded;
@ A_lo / A_hi = the code's point range; 100 / 120 / 60 Hz use the 1 kHz curves; mask bits only
@ with the id-1 bits ocal_xmask asks for). The commit writes the other slot (the old record
@ stays there: rollback) and loads it.
@
@ Runs as a state of amp.s (AM_ST = AS_FIT: amp_start, OCAL_WRITE / OCAL_LOCK answer busy):
@ amp_step calls fit_step once per main-loop pass; FIT_CHUNK records per pass (watchdog). Stop
@ = AM_KEY (any key, ocal_unlock) or the power-off path, at every pass. B6 (lyrc802 2026-12-21):
@ the passes and a coverage scan (FG_COVER) end idle with AW_FITRDY / AW_FITCOV and nothing
@ written; Save (amp_save_start) then runs FG_SAVE (build + commit in one pass) and FG_FQ (fq.s),
@ both not stoppable, shown as "Saving..."; then all of it once more, FT_AGAIN (owner 2026-12-25): the
@ socket's Short / Open, taken out of the points, are corrected with the record in use (eng_clips.c
@ nk_true), in the first round the one from before; a third would change under 15 ppm. RAM: FIT_RAM (own.inc, no-init, set up by
@ amp_fit_start), R + z in the parity SRAM PSRAM_BASE (16 KB: up to NMAX = 88 unknowns; it
@ overwrites OCAL_STG, which is free while ocal_busy refuses OCAL_WRITE), the body in OCAL_STG.
@ Flash: only read here (the sweep area); the write is ocal_commit's.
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
	.equ	FT_AGAIN,	0x2C		@ 1: Save's second round (fit_step .Lfp_fq)
	.equ	FT_REF,		0x30		@ pass: nu gauge code
	.equ	FT_G,		0x34		@ gauge shift (f32)
	.equ	FT_GK,		0x38		@ gauge kind: 1 nominal, 2 factory readings, 3 known values, 4 FNIRSI's 10 kOhm, 5 eng_tab.c
	.equ	FT_RES,		0x3C		@ detail of the end: validate r1 | r2 << 16, commit status | result << 8, n
	.equ	FT_ZP,		0x40		@ address of z (after R)
	.equ	FT_LEN,		0x44		@ body length
	.equ	FT_ANS,		0x48		@ ocal_commit's answer (8 bytes)
	.equ	FT_CNT5,	0x50		@ pass: rows per c5 (8 halfwords)
	.equ	FT_COLP,	0x60		@ column of P[part] (32 bytes, 0xFF none)
	.equ	FT_COLN,	0x80		@ column of nu[c5] (8)
	.equ	FT_COLZ,	0x88		@ column of zeta[cell] (32)
	.equ	FT_COLV,	0xA8		@ first column of c_V[c5] (8)
	.equ	FT_COLI,	0xB0		@ first column of c_I[c6] (8)
	.equ	FT_BOTH,	0xB8		@ per GAIN fi: zeta and nu bits with both masks (6 x 8)
	.equ	FT_CR,		0xF0		@ pass: lo5[8], hi5[8], lo6[8], hi6[8] (u16, A x 16)
	.equ	FT_P,		0x140		@ P[32] (f32)
	.equ	FT_LNZ,		0x1C0		@ ln |Z| of each part's first 1 kHz point
	.equ	FT_FAC,		0x240		@ end record word 2: factory reading (f32 bits)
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
	.equ	FT_END,		FT_LK + 28
	.if	FT_END > FIT_SIZE
	.error	"fit.s: the state does not fit FIT_SIZE"
	.endif
@ the anchor's point (fit_anchor)
	.equ	AR_CELL,	1 | 1 << 3 | 2 << 6	@ byte 0 of its record: c5 1, c6 1, c8 2
	.equ	AR_LAD,		8		@ 0.3174802 V
	.equ	AR_PT,		AR_CELL | AR_LAD << 24
	.equ	AR_TAB,		V_BLOCK + 4 + 2 * 0x90 + 0x30 + 6 * 4	@ 1 kHz, 0.3 V: the 1 k, 10 k, 100 k references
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
	.equ	FG_SETB,	2
	.equ	FG_ROWS,	3
	.equ	FG_SOLVE,	4
	.equ	FG_SAVE,	5		@ the fit is ready: Save (amp_save_start) writes from here
	.equ	FG_COVER,	6		@ the coverage scan after the passes (fit_r_cover)
	.equ	FG_FQ,		7		@ after fit_save: the frequency fit of fq.s (not stoppable)
	.equ	FG_TAB,		9		@ no resistors: eng_tab.c, a step a pass (not stoppable, under a second)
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
	.equ	AW_FITBAD,	13		@ ocal_validate refused the body (FT_RES = section | index << 16)
	.equ	AW_FITWR,	14		@ ocal_commit failed (FT_RES = status | result << 8)
	.equ	AW_FITRDY,	15		@ the fit is done, not saved (Save: amp_save_start)
	.equ	AW_FITCOV,	16		@ as AW_FITRDY, but a cell lacks its 1 kHz term (FT_RES = part), or
						@   the part fits badly (FT_RES = part | FR_POOR)
	.equ	FR_POOR,	0x100
	.equ	F_POOR,		0x3A83126F	@ 0.001
	.equ	OCS_XON,	0x5C		@ ocal.s: 1 while an OCAL_WRITE transfer is open
	.equ	OCS_XTOT,	0x54		@ ocal.s: body length of the staged record
	.equ	OCS_PRES,	0x1C		@ ocal.s: sections present / rejected, section pointers
	.equ	OCS_REJ,	0x20
	.equ	OCS_PTR,	0x24
@ floats
	.equ	F_C16K,		0x3883126F	@ 1 / 16000
	.equ	F_A0,		0x3F920C4A	@ 1.141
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
fit_gsrc:					@ GAIN fi -> slot
	.byte	0, 0, 1, 2, 3, 0, 0, 0
fit_osrc:					@ OFFS fi -> slot of its curves and ranges
	.byte	1, 1, 1, 2, 3, 1, 0, 0
fit_seclen:					@ copied ids 2..5
	.short	64, 84, 28, 4
fit_note:
	.ascii	"amplitude fit"
	.space	28 - 13
	.p2align 2
fit_nc:						@ 16 x 1.1e-7 x R[c8] (fit_nz)
	.float	1.76e-4, 1.76e-3, 1.76e-2, 1.76e-1
fit_nodes:					@ OFFS node amplitudes A[0..14] (counts)
	.word	0x44FFF000, 0x44C80000, 0x448EA000, 0x445C0000, 0x442A0000, 0x44020000, 0x43C80000
	.word	0x439B0000, 0x43700000, 0x43390000, 0x430C0000, 0x42480000, 0x41200000, 0x40000000
	.word	0x3F000000
fit_nav:					@ A[k] / 1000 - 1.141 (rounded once)
	.word	0x3F681062, 0x3EEB020C, 0x00000000, 0xBE85A1CB, 0xBEEC0831, 0xBF1EF9DB, 0xBF3DB22D
	.word	0xBF54BC6A, 0xBF66A7F0, 0xBF74BC6A, 0xBF8020C5, 0xBF8BA5E3, 0xBF90C49C, 0xBF91CAC1
	.word	0xBF91FBE7
fit_lnc:					@ 1/9, 1/7, 1/5, 1/3
	.word	0x3DE38E39, 0x3E124925, 0x3E4CCCCD, 0x3EAAAAAB
fit_atc:					@ -1/11, 1/9, -1/7, 1/5, -1/3
	.word	0xBDBA2E8C, 0x3DE38E39, 0xBE124925, 0x3E4CCCCD, 0xBEAAAAAB

	.section .text.own.fit,"ax",%progbits

@ ----------------------------------------------------------------------------
@ amp_fit_start - the fit starts (step 7's screen; the tests). r0 = AR_OK (running), AR_BUSY (a
@   sweep or a fit runs), AR_NOTNOW (ocal_busy refuses, an OCAL_WRITE transfer is open or a USB
@   lock holds), AR_NONEW (no run in the record pool). The passes end with AW_FITRDY / AW_FITCOV:
@   nothing is written until amp_save_start. Changes r0..r3, r12.
@ amp_save_start - Save of a finished fit (AM_WHY AW_FITRDY / AW_FITCOV; any sweep start clears
@   AM_WHY, a restart zeroes it): FG_SAVE runs (fit_save, then fq.s). r0 = AR_OK, AR_BUSY,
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
	bl	pool_rdrst
	bl	pool_first		@ the table is amp_scan's
	ldr	r1, =FIT_RAM
	str	r0, [r1, #FT_RP]
	b	.Lfs_go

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
	bl	ocal_busy_key		@ the KEY job of a press over USB may still be active
	cbnz	r0, 1f
	ldr	r1, =OWN_OCAL
	ldr	r0, [r1, #OCS_XON]
	cbnz	r0, 1f
	ldr	r0, [r1, #OCS_LOCK]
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
	cmp	r6, #FG_FQ
	beq	.Lfp_fq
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
	cmp	r6, #FG_SCAN0
	bne	1f
	ldr	r0, =fit_r_scan0
	bl	fit_chunk
	cmp	r0, #0
	beq	.Lfp_out
	bl	fit_scan0_done
	b	.Lfp_out
1:	cmp	r6, #FG_SETB
	bne	3f
	ldr	r0, =fit_r_setb
	bl	fit_chunk
	cmp	r0, #0
	beq	.Lfp_out
	bl	fit_setb_done
	b	.Lfp_out
3:	cmp	r6, #FG_ROWS
	bne	6f
	ldr	r0, =fit_r_row
	bl	fit_chunk
	cmp	r0, #0
	beq	.Lfp_out
	movs	r0, #FG_SOLVE
	str	r0, [r4, #FT_STG]
	b	.Lfp_out
6:	cmp	r6, #FG_COVER
	bne	4f
	ldr	r0, =fit_r_cover
	bl	fit_chunk
	cmp	r0, #0
	beq	.Lfp_out
	bl	fit_cover_done
	b	.Lfp_out
4:
	cmp	r6, #FG_RES
	bne	8f
	ldr	r0, =fit_r_row
	bl	fit_chunk
	cmp	r0, #0
	beq	.Lfp_out
	bl	fit_limit
	b	.Lfp_out
8:	bl	fit_ties
	bl	fit_solve
	ldr	r1, =FIT_RAM + FT_RND
	ldr	r0, [r1]
	cmp	r0, #HB_RND
	bhs	8f
	adds	r0, r0, #1
	str	r0, [r1]
	bl	fit_res0
	b	.Lfp_out
8:
	bl	fit_store
	ldr	r0, [r4, #FT_MODE]
	tst	r0, #PM_FREE
	beq	5f
	bl	fit_gauge
5:	bl	fit_next_pass
	b	.Lfp_out
.Lfp_save:
	bl	fit_save		@ r0 = AW_FITOK / AW_FITBAD / AW_FITWR
	cmp	r0, #AW_FITOK
	bne	.Lfp_end
	movs	r0, #FG_FQ		@ then the frequency terms (fq.s), still "Saving..."
	str	r0, [r4, #FT_STG]
	bl	fq_start
	b	.Lfp_out
.Lfp_fq:				@ one fq.s step per pass; a power-off ends it (the old
	ldr	r0, =OWN_CTL		@   terms stay; the amplitude record is in use)
	ldr	r0, [r0, #CT_FLAGS]
	tst	r0, #CF_OFF | CF_OFF_WAIT
	beq	7f
	bl	fq_end
	b	.Lfp_out
7:	bl	fq_step
	ldr	r0, [r5, #AM_ST]
	cmp	r0, #0
	bne	.Lfp_out
	ldr	r0, [r4, #FT_AGAIN]	@ written: the second round, once (refused: the first one stays)
	cmp	r0, #0
	bne	.Lfp_out
	bl	amp_fit_start
	cmp	r0, #AR_OK
	bne	.Lfp_out
	movs	r0, #1
	str	r0, [r4, #FT_AGAIN]
	b	.Lfp_out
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

@ fit_r_cover - r0 = record: a 1 kHz point (re > 0, |im| <= re / 2) whose cell lacks its zeta or
@   nu bit in the 1 kHz magnitude or phase set -> FT_RES = the lowest such part (0xFF none); else its
@   leftover y - P - nu - zeta - curves (as fit_r_row builds it) into FT_CK. Keeps r4..r11.
	.p2align 2
	.thumb_func
	.type	fit_r_cover, %function
fit_r_cover:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17, s18, s19}
	mov	r5, r0
	ldr	r6, [r5]		@ r6 = w0
	lsrs	r2, r6, #24
	cmp	r2, #REC_END_TAG
	bhs	.Lcv_out		@ an end / factory record
	ubfx	r2, r6, #16, #8
	cmp	r2, #2
	bne	.Lcv_out		@ not 1 kHz
	vldr	s0, [r5, #8]		@ re
	vldr	s1, [r5, #12]		@ im
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lcv_out		@ re <= 0 or NaN
	vabs.f32	s1, s1
	vmov.f32	s2, #0.5
	vmul.f32	s2, s0, s2
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lcv_out
	ldr	r4, =FIT_RAM
	add	r7, r4, #FT_SETS + 2 * CS_SIZE	@ r7 = 1 kHz magnitude set (slot 1, comp 0)
	ubfx	r8, r6, #8, #8		@ r8 = the part
	ldr	r2, [r7, #CS_ZOK]
	ldr	r12, [r7, #CS_SIZE + CS_ZOK]		@ and its phase set
	ands	r2, r2, r12
	ubfx	r1, r6, #3, #5		@ 8 c8 + c6
	lsrs	r2, r2, r1
	tst	r2, #1
	beq	.Lcv_miss
	ldrb	r2, [r7, #CS_NUOK]
	ldrb	r12, [r7, #CS_SIZE + CS_NUOK]
	ands	r2, r2, r12
	and	r3, r6, #7		@ c5
	lsrs	r2, r2, r3
	tst	r2, #1
	beq	.Lcv_miss
	cmp	r8, #NCK
	bhs	.Lcv_out
	add	r1, r7, r1, lsl #2
	vldr	s18, [r1, #CS_Z]
	add	r1, r7, r3, lsl #2
	vldr	s0, [r1, #CS_NU]
	vadd.f32	s18, s18, s0
	add	r1, r4, r8, lsl #2
	vldr	s0, [r1, #FT_P]
	vadd.f32	s18, s18, s0	@ s18 = the model: P + nu + zeta + c_V - c_I
	bl	fit_amps
	and	r1, r6, #7
	add	r1, r7, r1, lsl #3
	vldr	s0, [r1, #CS_CV]
	vldr	s1, [r1, #CS_CV + 4]
	vmov.f32	s2, s16
	bl	fit_curve
	vadd.f32	s18, s18, s0
	ubfx	r1, r6, #3, #3
	add	r1, r7, r1, lsl #3
	vldr	s0, [r1, #CS_CI]
	vldr	s1, [r1, #CS_CI + 4]
	vmov.f32	s2, s17
	bl	fit_curve
	vsub.f32	s18, s18, s0
	mov	r0, r5
	bl	fit_ymag
	mov	r0, r5
	movs	r1, #0
	bl	fit_fix			@ the clips out of y
	vsub.f32	s18, s0, s18
	vabs.f32	s18, s18
	mov	r0, r5
	bl	fit_wt
	add	r1, r4, #FT_CK
	add	r1, r1, r8, lsl #3
	vldr	s1, [r1]
	vmla.f32	s1, s18, s0
	vstr	s1, [r1]
	vldr	s1, [r1, #4]
	vadd.f32	s1, s1, s0
	vstr	s1, [r1, #4]
	b	.Lcv_out
.Lcv_miss:
	ldr	r2, [r4, #FT_RES]
	cmp	r8, r2
	it	lo
	strlo	r8, [r4, #FT_RES]
.Lcv_out:
	vpop	{s16, s17, s18, s19}
	pop	{r4, r5, r6, r7, r8, pc}

@ fit_cover_done - the fit is ready: FG_SAVE waits for amp_save_start; AW_FITRDY, or AW_FITCOV
@   with FT_RES = the part (| FR_POOR). Changes r0..r3, s0..s2.
	.thumb_func
	.type	fit_cover_done, %function
fit_cover_done:
	ldr	r1, =FIT_RAM
	movs	r0, #FG_SAVE
	str	r0, [r1, #FT_STG]
	ldr	r0, [r1, #FT_AGAIN]
	cbz	r0, 4f
	bx	lr			@ the second round: saved at once
4:	ldr	r0, [r1, #FT_RES]
	cmp	r0, #0xFF
	bne	3f
	ldr	r2, =F_POOR
	vmov	s2, r2			@ the worst so far, above the limit
	add	r2, r1, #FT_CK
	movs	r3, #0
1:	vldr	s0, [r2]
	vldr	s1, [r2, #4]
	adds	r2, r2, #8
	vdiv.f32	s0, s0, s1	@ no points: NaN
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	ble	2f			@ (NaN too)
	vmov.f32	s2, s0
	orr	r0, r3, #FR_POOR
	str	r0, [r1, #FT_RES]
2:	adds	r3, r3, #1
	cmp	r3, #NCK
	blo	1b
	cmp	r0, #0xFF
3:	ite	eq
	moveq	r0, #AW_FITRDY
	movne	r0, #AW_FITCOV
	b	fit_end

@ fit_end - r0 = why: idle, AM_WHY; in the second round always AW_FITOK, the first one's record is in use. Changes r1.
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
	bx	lr

@ ----------------------------------------------------------------------------
@ fit_chunk - r0 = per-record function (r0 = the record in the 16-byte form, recs.s RC_BUF; keeps
@   r4..r11): up to FIT_CHUNK records from the cursor FT_RP (recs.s pool_rdc). r0 = 1 when the
@   records ended, else 0.
@ ----------------------------------------------------------------------------
	.global	fit_chunk
	.thumb_func
	.type	fit_chunk, %function
fit_chunk:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =FIT_RAM
	orr	r5, r0, #1		@ the function (Thumb)
	movs	r6, #FIT_CHUNK
	ldr	r7, [r4, #FT_RP]
.Lck_next:
	cbz	r7, .Lck_end		@ the end
	mov	r0, r7
	bl	pool_rdc		@ the drift correction smoothed (recs.s)
	mov	r7, r1			@ the next cursor
	blx	r5
	subs	r6, r6, #1
	bne	.Lck_next
	str	r7, [r4, #FT_RP]
	movs	r0, #0
	pop	{r4, r5, r6, r7, r8, pc}
.Lck_end:
	str	r7, [r4, #FT_RP]
	movs	r0, #1
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_r_scan0 - r0 = record: an end record gives FT_FIN, FT_FAC, FT_KNOWN of its part (one per
@   part: only complete copies are read); a part's first 1 kHz point gives FT_LNZ and FT_HAVE.
@ ----------------------------------------------------------------------------
	.p2align 2
	.thumb_func
	.type	fit_r_scan0, %function
fit_r_scan0:
	push	{r4, r5, r6, lr}
	ldr	r4, =FIT_RAM
	mov	r5, r0
	ldr	r1, [r5]
	ubfx	r6, r1, #8, #8		@ part
	cmp	r6, #32
	bhs	.Lr0_out
	movs	r2, #1
	lsls	r2, r2, r6		@ bit
	lsrs	r3, r1, #24
	cmp	r3, #REC_END_TAG
	bne	.Lr0_pt
	ldr	r3, [r4, #FT_FIN]
	orrs	r3, r3, r2
	str	r3, [r4, #FT_FIN]
	add	r3, r4, r6, lsl #2
	ldr	r0, [r5, #8]
	str	r0, [r3, #FT_FAC]
	ldr	r0, [r5, #12]
	str	r0, [r3, #FT_KNOWN]
	ubfx	r0, r1, #20, #3		@ the tolerance code
	ldr	r3, =FIT_RAM + FT_KC
	strb	r0, [r3, r6]
	tst	r1, #4 << 16		@ a link part
	beq	.Lr0_out
	ldr	r12, =FIT_RAM + FT_LK	@ past the 12-bit offset
	ldr	r3, [r12]
	orrs	r3, r3, r2
	str	r3, [r12]
	b	.Lr0_out
.Lr0_pt:
	ubfx	r3, r1, #16, #8
	cmp	r3, #2
	bne	.Lr0_out
	ldr	r3, =0xF0000FF		@ cell and ladder index (bits 28.. = the phase)
	ands	r3, r3, r1
	ldr	r0, =AR_PT
	cmp	r3, r0
	bne	1f
	ldr	r12, =FIT_RAM + FT_AR
	ldr	r3, [r12]
	cbnz	r3, 1f			@ the first one
	ldmia	r5, {r0, r1, r2, r3}
	stmia	r12, {r0, r1, r2, r3}
	movs	r2, #1
	lsls	r2, r2, r6
1:
	ldr	r3, [r4, #FT_HAVE]
	tst	r3, r2
	bne	.Lr0_out
	orrs	r3, r3, r2
	str	r3, [r4, #FT_HAVE]
	mov	r0, r5
	bl	fit_ymag
	add	r3, r4, r6, lsl #2
	vstr	s0, [r3, #FT_LNZ]
.Lr0_out:
	pop	{r4, r5, r6, pc}

@ fit_scan0_done - FT_U; none: AW_FITNONE; else pass 0 begins. Keeps r4..r11.
	.thumb_func
	.type	fit_scan0_done, %function
fit_scan0_done:
	push	{r4, lr}
	ldr	r4, =FIT_RAM
	ldr	r0, [r4, #FT_FIN]
	ldr	r1, [r4, #FT_HAVE]
	ands	r0, r0, r1
	str	r0, [r4, #FT_U]
	bne	1f
	movs	r0, #AW_FITNONE
	bl	fit_end
	pop	{r4, pc}
1:	movs	r0, #0
	str	r0, [r4, #FT_PASS]
	bl	fit_pass_begin
	pop	{r4, pc}

@ fit_next_pass - the next pass, or the coverage scan (FG_COVER) after the last. Keeps r4..r11.
	.thumb_func
	.type	fit_next_pass, %function
fit_next_pass:
	push	{r4, lr}
	ldr	r4, =FIT_RAM
	ldr	r0, [r4, #FT_PASS]
	adds	r0, r0, #1
	str	r0, [r4, #FT_PASS]
	cmp	r0, #NPASS
	blo	1f
	bl	pool_first		@ the coverage scan
	str	r0, [r4, #FT_RP]
	movs	r0, #0xFF
	str	r0, [r4, #FT_RES]
	movs	r0, #FG_COVER
	str	r0, [r4, #FT_STG]
	pop	{r4, pc}
1:	bl	fit_pass_begin
	pop	{r4, pc}

@ fit_pass_begin - FT_PASS: its mode, the pass masks cleared, the first scan. Keeps r4..r11.
	.thumb_func
	.type	fit_pass_begin, %function
fit_pass_begin:
	push	{r4, lr}
	ldr	r4, =FIT_RAM
	ldr	r0, [r4, #FT_PASS]
	ldr	r1, =fit_passes
	ldrb	r0, [r1, r0]
	str	r0, [r4, #FT_MODE]
	movs	r1, #0
	ldr	r0, =FIT_RAM + FT_RND
	str	r1, [r0]
	str	r1, [r4, #FT_PM]
	str	r1, [r4, #FT_ZM]
	str	r1, [r4, #FT_C6M]
	str	r1, [r4, #FT_CNT5]
	str	r1, [r4, #FT_CNT5 + 4]
	str	r1, [r4, #FT_CNT5 + 8]
	str	r1, [r4, #FT_CNT5 + 12]
	add	r2, r4, #FT_CR
	mvn	r3, #0			@ lo5, lo6 = 0xFFFF, hi5, hi6 = 0
	movs	r12, #4
1:	str	r3, [r2, #0]
	str	r3, [r2, #8]
	str	r1, [r2, #16]
	str	r1, [r2, #24]
	str	r3, [r2, #32]
	str	r3, [r2, #40]
	str	r1, [r2, #48]
	str	r1, [r2, #56]
	adds	r2, r2, #4
	subs	r12, r12, #2
	bne	1b
	bl	pool_first
	str	r0, [r4, #FT_RP]
	movs	r0, #FG_SETB
	str	r0, [r4, #FT_STG]
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_keep - r0 = point record. r0 = 1 when the pass uses it: a point (not an end record) of a
@   part in FT_U at the pass's frequency; phase passes: Re Z > 0 and |Im Z| <= Re Z / 2. Changes
@   r0..r3, r12, s0..s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fit_keep, %function
fit_keep:
	ldr	r2, [r0]
	lsrs	r3, r2, #24
	cmp	r3, #REC_END_TAG
	beq	.Lkp_no
	ubfx	r3, r2, #8, #8		@ part
	cmp	r3, #32
	bhs	.Lkp_no
	ldr	r12, =FIT_RAM
	push	{r4}
	ldr	r4, [r12, #FT_U]
	lsrs	r4, r4, r3
	tst	r4, #1
	beq	.Lkp_no4
	movw	r3, #A_FULL16		@ too near full scale: bent at 100 kHz (amp.s amp_full)
	ldrh	r4, [r0, #4]
	cmp	r4, r3
	bhi	.Lkp_no4
	ldrh	r4, [r0, #6]
	cmp	r4, r3
	bhi	.Lkp_no4
	ldr	r4, [r12, #FT_MODE]
	ubfx	r2, r2, #16, #8		@ fi
	and	r12, r4, #7
	cmp	r2, r12
	bne	.Lkp_no4
	tst	r4, #PM_COMP
	beq	.Lkp_yes4
	vldr	s0, [r0, #8]		@ re
	vldr	s1, [r0, #12]		@ im
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lkp_no4		@ re <= 0 (or unordered)
	vmov.f32	s2, #0.5
	vmul.f32	s2, s0, s2
	vabs.f32	s1, s1
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lkp_no4
.Lkp_yes4:
	pop	{r4}
	movs	r0, #1
	bx	lr
.Lkp_no4:
	pop	{r4}
.Lkp_no:
	movs	r0, #0
	bx	lr

	.ltorg

@ fit_r_setb - r0 = record: a kept point counts its c5, c6, cell, part and amplitude ranges.
	.p2align 2
	.thumb_func
	.type	fit_r_setb, %function
fit_r_setb:
	push	{r4, r5, r6, r7, lr}
	mov	r5, r0
	ldr	r4, =FIT_RAM
	bl	fit_keep
	cmp	r0, #0
	beq	.Lsb_out
	ldr	r6, [r5]		@ w0
	and	r7, r6, #7		@ c5
	add	r1, r4, r7, lsl #1
	ldrh	r2, [r1, #FT_CNT5]
	adds	r2, r2, #1
	strh	r2, [r1, #FT_CNT5]
	ubfx	r1, r6, #3, #3		@ c6
	movs	r2, #1
	lsls	r2, r2, r1
	ldr	r3, [r4, #FT_C6M]
	orrs	r3, r3, r2
	str	r3, [r4, #FT_C6M]
	ubfx	r2, r6, #3, #5		@ cell
	movs	r3, #1
	lsls	r3, r3, r2
	ldr	r2, [r4, #FT_ZM]
	orrs	r2, r2, r3
	str	r2, [r4, #FT_ZM]
	ubfx	r2, r6, #8, #8		@ part
	movs	r3, #1
	lsls	r3, r3, r2
	ldr	r2, [r4, #FT_PM]
	orrs	r2, r2, r3
	str	r2, [r4, #FT_PM]
	ldrh	r2, [r5, #4]		@ A_V x 16
	add	r3, r4, #FT_CR
	add	r3, r3, r7, lsl #1	@ lo5[c5]
	ldrh	r12, [r3]
	cmp	r2, r12
	it	lo
	strhlo	r2, [r3]
	ldrh	r12, [r3, #16]
	cmp	r2, r12
	it	hi
	strhhi	r2, [r3, #16]
	ldrh	r2, [r5, #6]		@ A_I x 16
	add	r3, r4, #FT_CR + 32
	add	r3, r3, r1, lsl #1	@ lo6[c6]
	ldrh	r12, [r3]
	cmp	r2, r12
	it	lo
	strhlo	r2, [r3]
	ldrh	r12, [r3, #16]
	cmp	r2, r12
	it	hi
	strhhi	r2, [r3, #16]
.Lsb_out:
	pop	{r4, r5, r6, r7, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_setb_done - after the counting scan: the ranges kept (magnitude passes with curves), the
@   columns; more than NMAX: AW_FITBIG; no point: pass 0 AW_FITNONE, else an empty set and the
@   next pass; else R and z cleared and the row scan. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fit_setb_done, %function
fit_setb_done:
	push	{r4, r5, r6, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, [r4, #FT_MODE]
	and	r0, r5, #PM_COMP | PM_CURV
	cmp	r0, #PM_CURV
	bne	1f
	and	r0, r5, #7
	ldr	r1, =fit_slot
	ldrb	r0, [r1, r0]
	add	r0, r4, r0, lsl #6
	add	r0, r0, #FT_RNGS	@ the slot's ranges
	add	r1, r4, #FT_CR
	movs	r2, #64
2:	subs	r2, r2, #4
	ldr	r3, [r1, r2]
	str	r3, [r0, r2]
	bne	2b
1:	ldr	r0, [r4, #FT_ZM]
	cbnz	r0, 3f
	ldr	r0, [r4, #FT_PASS]
	cbnz	r0, 4f
	movs	r0, #AW_FITNONE
	bl	fit_end
	pop	{r4, r5, r6, pc}
4:	bl	fit_set_ptr		@ an empty set: zeros, no mask bits
	bl	fit_set_clear
	bl	fit_next_pass
	pop	{r4, r5, r6, pc}
3:	bl	fit_cols		@ r0 = n
	cmp	r0, #NMAX
	bls	5f
	str	r0, [r4, #FT_RES]
	movs	r0, #AW_FITBIG
	bl	fit_end
	pop	{r4, r5, r6, pc}
5:
.Lsb_rows:
	adds	r1, r0, #1
	mul	r1, r1, r0
	lsrs	r1, r1, #1		@ n (n + 1) / 2
	ldr	r2, =PSRAM_BASE
	add	r3, r2, r1, lsl #2
	str	r3, [r4, #FT_ZP]
	add	r1, r1, r0		@ words of R and z
	movs	r3, #0
6:	str	r3, [r2], #4
	subs	r1, r1, #1
	bne	6b
	bl	pool_first
	str	r0, [r4, #FT_RP]
	movs	r0, #FG_ROWS
	str	r0, [r4, #FT_STG]
	pop	{r4, r5, r6, pc}

@ fit_res0 - FG_RES begins: the bins to 0, the first record. Keeps r4..r11.
	.thumb_func
	.type	fit_res0, %function
fit_res0:
	push	{r4, lr}
	ldr	r0, =HB_HIST
	movs	r1, #0
	movs	r2, #HB_N * 4
1:	subs	r2, r2, #4
	str	r1, [r0, r2]
	bne	1b
	bl	pool_first
	ldr	r4, =FIT_RAM
	str	r0, [r4, #FT_RP]
	movs	r0, #FG_RES
	str	r0, [r4, #FT_STG]
	pop	{r4, pc}

@ fit_limit - FG_RES is over: FT_LIM = HB_K x the median (the upper edge of its bin); R and z cleared, the rows again (fit_setb_done).
@   Keeps r4..r11.
	.thumb_func
	.type	fit_limit, %function
fit_limit:
	push	{r4, r5, r6, lr}
	ldr	r4, =FIT_RAM
	ldr	r0, =HB_HIST
	movs	r1, #0			@ all
	movs	r2, #0
1:	ldr	r3, [r0, r2, lsl #2]
	add	r1, r1, r3
	adds	r2, r2, #1
	cmp	r2, #HB_N
	blo	1b
	movs	r2, #0
	movs	r5, #0
2:	ldr	r3, [r0, r2, lsl #2]
	add	r5, r5, r3
	adds	r2, r2, #1
	cmp	r1, r5, lsl #1
	bls	3f			@ half of them
	cmp	r2, #HB_N
	blo	2b
3:	add	r2, r2, #HB_LOW
	lsls	r2, r2, #21
	vmov	s0, r2
	ldr	r0, =HB_K
	vmov	s1, r0
	vmul.f32	s0, s0, s1
	ldr	r0, =FIT_RAM + FT_LIM
	vstr	s0, [r0]
	ldr	r0, [r4, #FT_N]
	b	.Lsb_rows

@ fit_huber - fit_r_row: the row in FT_X, s0 = y -> s0 = the weight's factor min(1, FT_LIM / |y - x B|), r0 = 0; in FG_RES the
@   distance counted in its bin, r0 = 1. Round 0: 1, 0. Changes r0..r3, r12, s0..s3.
	.thumb_func
	.type	fit_huber, %function
fit_huber:
	ldr	r3, =FIT_RAM
	ldr	r0, =FIT_RAM + FT_RND
	ldr	r0, [r0]
	cbz	r0, 3f
	add	r1, r3, #FT_X
	add	r2, r3, #FT_B
	ldr	r12, [r3, #FT_N]
1:	vldr	s1, [r1]
	vldr	s2, [r2]
	vmul.f32	s1, s1, s2
	vsub.f32	s0, s0, s1
	adds	r1, r1, #4
	adds	r2, r2, #4
	subs	r12, r12, #1
	bne	1b
	vabs.f32	s0, s0
	ldr	r0, [r3, #FT_STG]
	cmp	r0, #FG_RES
	bne	2f
	vmov	r0, s0
	lsrs	r0, r0, #21
	subs	r0, r0, #HB_LOW
	it	mi
	movmi	r0, #0
	cmp	r0, #HB_N - 1
	it	gt
	movgt	r0, #HB_N - 1
	ldr	r1, =HB_HIST
	ldr	r2, [r1, r0, lsl #2]
	adds	r2, r2, #1
	str	r2, [r1, r0, lsl #2]
	movs	r0, #1
	bx	lr
2:	ldr	r0, =FIT_RAM + FT_LIM
	vldr	s1, [r0]
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	3f
	vdiv.f32	s0, s1, s0
	movs	r0, #0
	bx	lr
3:	vmov.f32	s0, #1.0
	movs	r0, #0
	bx	lr

	.ltorg

@ fit_cols - the columns of the pass (P without the lowest part when free, else own constants of
@   the link parts at 1 kHz phase, of the parts above 11 kOhm at 10 / 100 kHz; nu without FT_REF;
@   zeta of every cell in FT_ZM; with curves c_V of every counted c5, c_I of every c6 in FT_C6M,
@   two each). r0 = n. Keeps r4..r11.
	.thumb_func
	.type	fit_cols, %function
fit_cols:
	push	{r4, r5, r6, r7, lr}
	ldr	r4, =FIT_RAM
	movs	r0, #0			@ n
	movs	r1, #0			@ ref
	movs	r2, #0			@ best count
	movs	r3, #0			@ c
1:	add	r12, r4, r3, lsl #1
	ldrh	r12, [r12, #FT_CNT5]
	cmp	r12, r2
	itt	hi
	movhi	r2, r12
	movhi	r1, r3
	adds	r3, r3, #1
	cmp	r3, #8
	blo	1b
	str	r1, [r4, #FT_REF]
	add	r2, r4, #FT_COLP	@ all column maps 0xFF (COLP .. COLI: 0x58 bytes)
	mvn	r3, #0
	movs	r12, #0x58
2:	subs	r12, r12, #4
	str	r3, [r2, r12]
	bne	2b
	ldr	r5, [r4, #FT_MODE]
	ldr	r6, [r4, #FT_PM]
	tst	r5, #PM_FREE
	beq	9f
	movs	r7, #31			@ a factory reading to hold on to (fit_ties): every part a column
16:	lsr	r12, r6, r7
	tst	r12, #1
	beq	17f
	mov	r2, r0
	mov	r0, r7
	bl	fit_tie
	ldr	r1, [r4, #FT_REF]
	cmp	r0, #0
	mov	r0, r2
	it	ne
	movne	r7, #32
	bne	10f
17:	subs	r7, r7, #1
	bpl	16b
	rbit	r7, r6
	clz	r7, r7			@ the lowest part
	b	10f
9:	and	r7, r5, #7 | PM_COMP
	cmp	r7, #2 | PM_COMP
	bne	11f
	ldr	r7, =FIT_RAM + FT_LK	@ 1 kHz phase: each link part's own phase constant
	ldr	r7, [r7]
	b	15f
11:	and	r7, r5, #7		@ 10 / 100 kHz: each part above 11 kOhm its own constant
	cmp	r7, #3
	blo	.Lco_nu
	ldr	r2, =F_LN11K		@ (positive, as ln |Z|: compared as integers)
	movs	r7, #0
	movs	r3, #32
12:	subs	r3, r3, #1
	add	r12, r4, r3, lsl #2
	ldr	r12, [r12, #FT_LNZ]
	cmp	r12, r2
	it	gt
	orrgt	r7, r7, #1
	cbz	r3, 13f
	lsls	r7, r7, #1
	b	12b
13:	bics	r12, r6, r7
	beq	.Lco_nu			@ no smaller part to pin them
15:	ands	r6, r6, r7
	beq	.Lco_nu
	movs	r7, #32			@ none left out
10:	movs	r3, #0
3:	lsr	r12, r6, r3
	tst	r12, #1
	beq	4f
	cmp	r3, r7
	beq	4f
	add	r12, r4, r3
	strb	r0, [r12, #FT_COLP]
	adds	r0, r0, #1
4:	adds	r3, r3, #1
	cmp	r3, #32
	blo	3b
.Lco_nu:
	movs	r3, #0
5:	add	r12, r4, r3, lsl #1
	ldrh	r12, [r12, #FT_CNT5]
	cmp	r12, #0
	beq	6f
	cmp	r3, r1
	beq	6f
	add	r12, r4, r3
	strb	r0, [r12, #FT_COLN]
	adds	r0, r0, #1
6:	adds	r3, r3, #1
	cmp	r3, #8
	blo	5b
	ldr	r6, [r4, #FT_ZM]
	movs	r3, #0
7:	lsr	r12, r6, r3
	tst	r12, #1
	beq	8f
	add	r12, r4, r3
	strb	r0, [r12, #FT_COLZ]
	adds	r0, r0, #1
8:	adds	r3, r3, #1
	cmp	r3, #32
	blo	7b
	tst	r5, #PM_CURV
	beq	.Lco_out
	movs	r3, #0
9:	add	r12, r4, r3, lsl #1
	ldrh	r12, [r12, #FT_CNT5]
	cmp	r12, #0
	beq	10f
	add	r12, r4, r3
	strb	r0, [r12, #FT_COLV]
	adds	r0, r0, #2
10:	adds	r3, r3, #1
	cmp	r3, #8
	blo	9b
	ldr	r6, [r4, #FT_C6M]
	movs	r3, #0
11:	lsr	r12, r6, r3
	tst	r12, #1
	beq	12f
	add	r12, r4, r3
	strb	r0, [r12, #FT_COLI]
	adds	r0, r0, #2
12:	adds	r3, r3, #1
	cmp	r3, #8
	blo	11b
.Lco_out:
	str	r0, [r4, #FT_N]
	pop	{r4, r5, r6, r7, pc}

@ ----------------------------------------------------------------------------
@ fit_r_row - r0 = record: a kept point's row (x in FT_X, y) rotated into R / z (fit_givens).
@ ----------------------------------------------------------------------------
	.p2align 2
	.thumb_func
	.type	fit_r_row, %function
fit_r_row:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17, s18, s19}
	mov	r5, r0
	ldr	r4, =FIT_RAM
	bl	fit_keep
	cmp	r0, #0
	beq	.Lrw_out
	ldr	r6, [r4, #FT_MODE]
	ldr	r7, [r5]		@ w0
	add	r8, r4, #FT_X
	ldr	r0, [r4, #FT_N]
	movs	r1, #0
1:	subs	r0, r0, #1
	str	r1, [r8, r0, lsl #2]
	bne	1b
	mov	r3, #F_ONE
	ubfx	r0, r7, #8, #8		@ P: every part (PM_FREE), own constants (fit_cols)
	add	r0, r0, r4
	ldrb	r0, [r0, #FT_COLP]
	cmp	r0, #0xFF
	it	ne
	strne	r3, [r8, r0, lsl #2]
2:	and	r0, r7, #7
	add	r0, r0, r4
	ldrb	r0, [r0, #FT_COLN]
	cmp	r0, #0xFF
	it	ne
	strne	r3, [r8, r0, lsl #2]
	ubfx	r0, r7, #3, #5
	add	r0, r0, r4
	ldrb	r0, [r0, #FT_COLZ]
	str	r3, [r8, r0, lsl #2]
	bl	fit_amps		@ s16 = a_V, s17 = a_I
	tst	r6, #PM_CURV
	beq	3f
	and	r0, r7, #7
	add	r0, r0, r4
	ldrb	r0, [r0, #FT_COLV]
	add	r0, r8, r0, lsl #2
	vstr	s16, [r0]
	vmul.f32	s0, s16, s16
	vstr	s0, [r0, #4]
	ubfx	r0, r7, #3, #3
	add	r0, r0, r4
	ldrb	r0, [r0, #FT_COLI]
	add	r0, r8, r0, lsl #2
	vneg.f32	s0, s17
	vstr	s0, [r0]
	vmul.f32	s0, s17, s17
	vneg.f32	s0, s0
	vstr	s0, [r0, #4]
3:	mov	r0, r5
	tst	r6, #PM_COMP
	bne	4f
	bl	fit_ymag		@ s0 = y
	tst	r6, #PM_FREE
	bne	5f
	ubfx	r0, r7, #8, #8
	add	r0, r4, r0, lsl #2
	vldr	s1, [r0, #FT_P]
	vsub.f32	s0, s0, s1
	b	5f
4:	bl	fit_yph
5:	mov	r0, r5
	ubfx	r1, r6, #3, #1		@ comp
	bl	fit_fix			@ the clips out of y
	tst	r6, #PM_CURV
	bne	6f
	vmov.f32	s18, s0		@ y
	bl	fit_set1k		@ r0 = the 1 kHz set of this comp
	mov	r6, r0
	and	r1, r7, #7		@ c5
	ldrb	r2, [r6, #CS_CVOK]
	lsrs	r2, r2, r1
	movs	r0, #0
	vmov	s19, r0			@ dv = 0
	tst	r2, #1
	beq	7f
	add	r0, r6, r1, lsl #3
	vldr	s0, [r0, #CS_CV]
	vldr	s1, [r0, #CS_CV + 4]
	vmov.f32	s2, s16
	bl	fit_curve
	vmov.f32	s19, s0
7:	ubfx	r1, r7, #3, #3		@ c6
	ldrb	r2, [r6, #CS_CIOK]
	lsrs	r2, r2, r1
	movs	r0, #0
	vmov	s0, r0			@ di = 0
	tst	r2, #1
	beq	8f
	add	r0, r6, r1, lsl #3
	vldr	s0, [r0, #CS_CI]
	vldr	s1, [r0, #CS_CI + 4]
	vmov.f32	s2, s17
	bl	fit_curve
8:	vsub.f32	s1, s19, s0	@ dv - di
	vsub.f32	s0, s18, s1
6:	vmov.f32	s16, s0		@ y
	bl	fit_huber
	cbnz	r0, .Lrw_out
	vmov.f32	s18, s0
	mov	r0, r5
	bl	fit_wt			@ s0 = its weight
	vmul.f32	s0, s0, s18
	vsqrt.f32	s0, s0
	ldr	r0, [r4, #FT_N]
	add	r1, r8, r0, lsl #2
9:	vldr	s1, [r8]		@ the row and y x sqrt w
	vmul.f32	s1, s1, s0
	vstr	s1, [r8]
	adds	r8, r8, #4
	cmp	r8, r1
	bne	9b
	vmul.f32	s0, s16, s0
	bl	fit_givens
.Lrw_out:
	vpop	{s16, s17, s18, s19}
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_fix - r0 = point record, r1 = 1 phase / 0 magnitude, s0 = y -> s0 = y without the fixture:
@   the short / open of the point's frequency (byte 2 fi) at 0.2 V, the Kelvin set (meas.s co_kel,
@   else co_act: meas_comp's own parse and rules), R = |Z_nom|, q = Zm / R = Zs / R + 1 / (1 + R Yo)
@   (Yo = 0 when the open is unusable; co_cap's rule as meas_comp's gain path); magnitude y - ln |q|, phase y - arg q. No usable short,
@   R <= 0, Re q <= 0, Re q >= 2, |Im q| > Re q / 2 or not ordered: y unchanged. Keeps r4..r11,
@   s16..s31; changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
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

@ ----------------------------------------------------------------------------
@ fit_nz - r0 = point record -> s0 = the square of its relative noise at 1 kHz and below: a fixed
@   current noise, in ADC counts 1.1e-7 x R[c8] G[c6] (measured 2026-12-22 on 470 k / 2.2 M: 0.7
@   counts at c8 3 c6 6), over the current amplitude A_I (word 1 bits 16..31 = 16 A_I).
@ fit_wt - r0 = point record -> s0 = its weight 1 / (1 + noise^2 / (150 ppm)^2), 150 ppm = the
@   scatter about the model without that noise; from 10 kHz (fi 3, 4, 7..10, 13, 14) the noise is
@   1 / 5 (noise^2 x 0.04). Both change r1, r2, s0, s1.
@ ----------------------------------------------------------------------------
	.global	fit_nz
	.thumb_func
	.type	fit_nz, %function
fit_nz:
	ldrb	r1, [r0]		@ cell c5 | c6 << 3 | c8 << 6
	lsrs	r2, r1, #6
	ldr	r1, =fit_nc
	add	r1, r1, r2, lsl #2
	vldr	s0, [r1]		@ 16 x 1.1e-7 R[c8]
	ldrb	r1, [r0]
	ubfx	r1, r1, #3, #3
	movs	r2, #1
	lsls	r2, r2, r1		@ G[c6]
	vmov	s1, r2
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1
	ldrh	r1, [r0, #6]
	cmp	r1, #1
	it	lo
	movlo	r1, #1
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1
	vmul.f32	s0, s0, s0
	bx	lr

	.global	fit_wt
	.thumb_func
	.type	fit_wt, %function
fit_wt:
	push	{r0, lr}
	bl	fit_nz
	pop	{r0, lr}
	ldr	r2, =F_W150
	vmov	s1, r2
	vmul.f32	s0, s0, s1	@ noise^2 / (150 ppm)^2
	ldrb	r1, [r0, #2]
	ldr	r2, =FI_HIGH
	lsrs	r2, r2, r1
	tst	r2, #1
	beq	1f
	ldr	r2, =F_004
	vmov	s1, r2
	vmul.f32	s0, s0, s1
1:	vmov.f32	s1, #1.0
	vadd.f32	s0, s0, s1
	vdiv.f32	s0, s1, s0
	bx	lr

	.ltorg

@ fit_amps - r5 = record -> s16 = a_V, s17 = a_I (a = A / 1000 - 1.141). Changes r0, s2, s3.
	.thumb_func
	.type	fit_amps, %function
fit_amps:
	ldr	r0, =F_C16K
	vmov	s2, r0
	ldr	r0, =F_A0
	vmov	s3, r0
	ldrh	r0, [r5, #4]
	vmov	s16, r0
	vcvt.f32.u32	s16, s16
	vmul.f32	s16, s16, s2
	vsub.f32	s16, s16, s3
	ldrh	r0, [r5, #6]
	vmov	s17, r0
	vcvt.f32.u32	s17, s17
	vmul.f32	s17, s17, s2
	vsub.f32	s17, s17, s3
	bx	lr

@ fit_curve - s0 = c1, s1 = c2, s2 = a -> s0 = (c1 + c2 a) a. Changes s1.
	.thumb_func
	.type	fit_curve, %function
fit_curve:
	vmul.f32	s1, s1, s2
	vadd.f32	s0, s0, s1
	vmul.f32	s0, s0, s2
	bx	lr

@ fit_set_ptr - r0 = the set of the pass (slot of FT_MODE's fi, comp). fit_set1k - r0 = the
@   1 kHz set (slot 1) of the pass's comp. Change r1, r2.
	.thumb_func
	.type	fit_set_ptr, %function
fit_set_ptr:
	ldr	r0, =FIT_RAM
	ldr	r1, [r0, #FT_MODE]
	and	r2, r1, #7
	push	{r3}
	ldr	r3, =fit_slot
	ldrb	r2, [r3, r2]
	pop	{r3}
	b	1f
	.thumb_func
	.type	fit_set1k, %function
fit_set1k:
	ldr	r0, =FIT_RAM
	ldr	r1, [r0, #FT_MODE]
	movs	r2, #1
1:	ubfx	r1, r1, #3, #1		@ comp
	add	r2, r1, r2, lsl #1	@ 2 slot + comp
	movw	r1, #CS_SIZE
	mul	r2, r2, r1
	add	r0, r0, r2
	add	r0, r0, #FT_SETS
	bx	lr

@ fit_set_clear - r0 = a set: all zero (no mask bits). Keeps r0; changes r1, r2.
	.thumb_func
	.type	fit_set_clear, %function
fit_set_clear:
	movs	r1, #0
	movw	r2, #CS_SIZE
1:	subs	r2, r2, #4
	str	r1, [r0, r2]
	bne	1b
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_ymag - r0 = point record -> s0 = ln |Z| = ln(re^2 + im^2) / 2. fit_yph - s0 = arg Z =
@   atan(im / re) (fit_keep checked re > 0, |im| <= re / 2). Both change r0..r3, s0..s7.
@ ----------------------------------------------------------------------------
	.global	fit_ymag
	.thumb_func
	.type	fit_ymag, %function
fit_ymag:
	push	{lr}
	vldr	s0, [r0, #8]
	vldr	s1, [r0, #12]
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
	vldr	s0, [r0, #8]
	vldr	s1, [r0, #12]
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

@ ----------------------------------------------------------------------------
@ fit_tie - r0 = part -> r0 = 1 when the free pass holds it at its factory 1 kHz reading (FT_FAC,
@   9 Ohm .. 1 MOhm: FNIRSI's 0.2 / 0.3 % range), s0 = the reading. Changes r1, s1.
@ fit_ties - PM_FREE: after the last point one row per such part, P = ln reading, weight
@   (110 ppm)^2 / (u^2 + e^2), u = 0.02 %, e = 2 mOhm / R + R x 0.1 nS (the leads). Without them the
@   points say almost nothing about the ratio of the parts: a gain step doubles the signal, so the level
@   curves can take any power of |Z| (2.2M / 10 Ohm moved by several % with the shape of the curves;
@   0.05 % with the rows, owner 2026-12-23). Then the gain steps of the socket's Open (eng_tab.c). Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.equ	F_TW,		0x324FE05D	@ (110e-6)^2
	.equ	F_TU2,		0x332BCC77	@ (2e-4)^2
	.thumb_func
	.type	fit_tie, %function
fit_tie:
	ldr	r1, =FIT_RAM
	add	r1, r1, r0, lsl #2
	ldr	r0, [r1, #FT_FAC]
	ldr	r1, =F_1E6
	cmp	r0, r1
	blt.w	fit_inrange
	movs	r0, #0
	bx	lr

	.thumb_func
	.type	fit_ties, %function
fit_ties:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17}
	ldr	r4, =FIT_RAM
	ldr	r0, [r4, #FT_MODE]
	tst	r0, #PM_FREE
	beq	3f
	ldr	r5, [r4, #FT_PM]
	add	r8, r4, #FT_X
	movs	r6, #31
1:	lsr	r0, r5, r6
	tst	r0, #1
	beq	2f
	mov	r0, r6
	bl	fit_tie
	cbz	r0, 2f
	ldr	r0, =F_2M
	vmov	s1, r0
	vdiv.f32	s1, s1, s0
	ldr	r0, =F_1EM10
	vmov	s2, r0
	vmul.f32	s2, s2, s0
	vadd.f32	s1, s1, s2	@ e
	vmul.f32	s1, s1, s1
	ldr	r0, =F_TU2
	vmov	s2, r0
	vadd.f32	s1, s1, s2
	ldr	r0, =F_TW
	vmov	s2, r0
	vdiv.f32	s1, s2, s1
	vsqrt.f32	s16, s1		@ s
	vmov	r0, s0
	bl	fit_ln
	ldr	r0, [r4, #FT_N]
	movs	r1, #0
4:	subs	r0, r0, #1
	str	r1, [r8, r0, lsl #2]
	bne	4b
	add	r0, r4, r6
	ldrb	r0, [r0, #FT_COLP]
	add	r0, r8, r0, lsl #2
	vstr	s16, [r0]
	vmul.f32	s0, s0, s16
	bl	fit_givens
2:	subs	r6, r6, #1
	bpl	1b
	bl	ne_fit_steps		@ eng_tab.c: the voltage gain steps
3:	vpop	{s16, s17}
	pop	{r4, r5, r6, r7, r8, pc}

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

@ ----------------------------------------------------------------------------
@ fit_store - the solution into the pass's set (masks: nu[FT_REF] = 0 identified; a curve needs
@   both columns); free pass: P[part] (lowest 0). Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fit_store, %function
fit_store:
	push	{r4, r5, r6, r7, r8, r9, lr}
	bl	fit_set_ptr
	bl	fit_set_clear
	mov	r5, r0			@ set
	ldr	r4, =FIT_RAM
	add	r6, r4, #FT_B
	add	r7, r4, #FT_OK
	ldr	r8, [r4, #FT_REF]
	movs	r9, #0			@ masks
	movs	r3, #0			@ nu
1:	cmp	r3, r8
	beq	2f
	add	r0, r4, r3
	ldrb	r0, [r0, #FT_COLN]
	cmp	r0, #0xFF
	beq	3f
	ldrb	r1, [r7, r0]
	cbz	r1, 3f
	ldr	r1, [r6, r0, lsl #2]
	str	r1, [r5, r3, lsl #2]
2:	movs	r1, #1
	lsls	r1, r1, r3
	orr	r9, r9, r1
3:	adds	r3, r3, #1
	cmp	r3, #8
	blo	1b
	strb	r9, [r5, #CS_NUOK]
	movs	r9, #0
	movs	r3, #0			@ zeta
4:	add	r0, r4, r3
	ldrb	r0, [r0, #FT_COLZ]
	cmp	r0, #0xFF
	beq	5f
	ldrb	r1, [r7, r0]
	cbz	r1, 5f
	ldr	r1, [r6, r0, lsl #2]
	add	r2, r5, r3, lsl #2
	str	r1, [r2, #CS_Z]
	movs	r1, #1
	lsls	r1, r1, r3
	orr	r9, r9, r1
5:	adds	r3, r3, #1
	cmp	r3, #32
	blo	4b
	str	r9, [r5, #CS_ZOK]
	ldr	r0, [r4, #FT_MODE]
	tst	r0, #PM_CURV
	beq	.Lst_p
	movs	r0, #FT_COLV
	movs	r1, #CS_CV
	movw	r2, #CS_CVOK
	bl	fit_store_curves
	movs	r0, #FT_COLI
	movs	r1, #CS_CI
	movw	r2, #CS_CIOK
	bl	fit_store_curves
.Lst_p:
	ldr	r0, [r4, #FT_MODE]
	tst	r0, #PM_FREE
	beq	.Lst_out
	ldr	r8, [r4, #FT_PM]
	movs	r3, #0
6:	lsr	r0, r8, r3
	tst	r0, #1
	beq	7f
	add	r0, r4, r3
	ldrb	r0, [r0, #FT_COLP]
	movs	r1, #0			@ the lowest part: 0.0
	cmp	r0, #0xFF
	it	ne
	ldrne	r1, [r6, r0, lsl #2]
	add	r2, r4, r3, lsl #2
	str	r1, [r2, #FT_P]
7:	adds	r3, r3, #1
	cmp	r3, #32
	blo	6b
.Lst_out:
	pop	{r4, r5, r6, r7, r8, r9, pc}

@ fit_store_curves - r0 = FT_COLV / FT_COLI, r1 = CS_CV / CS_CI, r2 = its mask offset; r4 =
@   FIT_RAM, r5 = set, r6 = FT_B, r7 = FT_OK. Changes r0..r3, r12.
	.thumb_func
	.type	fit_store_curves, %function
fit_store_curves:
	push	{r8, r9, r10, lr}
	add	r8, r4, r0
	add	r9, r5, r1
	mov	r10, r2
	movs	r12, #0			@ mask
	movs	r3, #0
1:	ldrb	r0, [r8, r3]
	cmp	r0, #0xFF
	beq	2f
	ldrb	r1, [r7, r0]
	cbz	r1, 2f
	adds	r1, r0, #1
	ldrb	r1, [r7, r1]
	cbz	r1, 2f
	ldr	r1, [r6, r0, lsl #2]
	str	r1, [r9, r3, lsl #3]
	add	r0, r6, r0, lsl #2
	ldr	r1, [r0, #4]
	add	r0, r9, r3, lsl #3
	str	r1, [r0, #4]
	movs	r1, #1
	lsls	r1, r1, r3
	orr	r12, r12, r1
2:	adds	r3, r3, #1
	cmp	r3, #8
	blo	1b
	strb	r12, [r5, r10]
	pop	{r8, r9, r10, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_anchor - the scale (owner, 2026-12-24): our curve meets FNIRSI's exactly at 10 kOhm, 1 kHz. The sweep's point of the 10 k part in
@   the cell FNIRSI measured it in (1 1 2), ladder 0.3175 V, brought to FNIRSI's 0.3 V with the fit's own level curves; its value there by
@   FNIRSI's untouched table (0.3 V column, the line between the two references around it) against the fit's value of the same point.
@   r0 = 1 and s0 = g, or r0 = 0: no such point, its gains unknown, or a table or a value that cannot be. Keeps r4..r11, s16..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fit_anchor, %function
fit_anchor:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17, s18, s19, s20, s21}
	ldr	r5, =FIT_RAM + FT_AR
	ldr	r6, [r5]
	cmp	r6, #0
	beq	.Lar_no
	ldr	r4, =FIT_RAM
	bl	fit_set_ptr
	mov	r7, r0			@ the 1 kHz magnitude set
	ldr	r0, [r7, #CS_ZOK]
	tst	r0, #1 << 17
	beq	.Lar_no
	ldrb	r0, [r7, #CS_NUOK]
	tst	r0, #1 << 1
	beq	.Lar_no
	bl	fit_amps
	bl	.Lar_lvl
	vmov.f32	s20, s0		@ the curves at the point
	ldr	r0, =F_AK
	vmov	s4, r0
	ldr	r0, =F_A0
	vmov	s5, r0
	vadd.f32	s16, s16, s5
	vmul.f32	s16, s16, s4
	vsub.f32	s16, s16, s5
	vadd.f32	s17, s17, s5
	vmul.f32	s17, s17, s4
	vsub.f32	s17, s17, s5
	bl	.Lar_lvl
	vsub.f32	s21, s0, s20	@ from the point to 0.3 V, ln
	vldr	s0, [r5, #8]
	vldr	s1, [r5, #12]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s0, s0
	vmla.f32	s0, s0, s21	@ what the meter reads at 0.3 V
	ldr	r0, =AR_TAB
	vldr	s1, [r0]		@ how the 1 k, 10 k, 100 k references read
	vldr	s2, [r0, #4]
	vldr	s3, [r0, #8]
	ldr	r1, =0x461C4000		@ 1e4
	vmov	s4, r1
	ldr	r1, =0x3D4CCCCD		@ 0.05
	vmov	s7, r1
	vmov.f32	s8, #10.0
	vdiv.f32	s5, s4, s8	@ 1e3
	vmul.f32	s6, s4, s8	@ 1e5
	vmov.f32	s9, s1
	vmov.f32	s10, s5
	bl	.Lar_near
	beq	.Lar_no
	vmov.f32	s9, s2
	vmov.f32	s10, s4
	bl	.Lar_near
	beq	.Lar_no
	vmov.f32	s9, s3
	vmov.f32	s10, s6
	bl	.Lar_near
	beq	.Lar_no
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	itt	lt
	vmovlt.f32	s3, s1		@ below the 10 k reference: the line to the 1 k one
	vmovlt.f32	s6, s5
	vsub.f32	s0, s0, s2
	vsub.f32	s3, s3, s2
	vsub.f32	s6, s6, s4
	vdiv.f32	s0, s0, s3
	vmul.f32	s0, s0, s6
	vadd.f32	s18, s0, s4	@ FNIRSI's value
	vadd.f32	s7, s7, s7	@ within 10 %: the 10 k part
	vmov.f32	s9, s18
	vmov.f32	s10, s4
	bl	.Lar_near
	beq	.Lar_no
	mov	r0, r5
	bl	fit_ymag
	mov	r0, r5
	movs	r1, #0
	bl	fit_fix			@ the clips out, as in every row
	vldr	s1, [r7, #CS_NU + 4 * 1]
	vsub.f32	s0, s0, s1
	vldr	s1, [r7, #CS_Z + 4 * 17]
	vsub.f32	s0, s0, s1
	vsub.f32	s19, s0, s20	@ the fit's value of the point, ln
	vmov.f32	s0, s18
	bl	fit_ln
	vsub.f32	s0, s0, s19
	movs	r0, #1
	b	.Lar_out
.Lar_no:
	movs	r0, #0
.Lar_out:
	vpop	{s16, s17, s18, s19, s20, s21}
	pop	{r4, r5, r6, r7, r8, pc}
@ s0 = c_V(s16) - c_I(s17) of the anchor's gains. Changes s1..s3.
.Lar_lvl:
	push	{lr}
	vldr	s0, [r7, #CS_CI + 8 * 1]
	vldr	s1, [r7, #CS_CI + 8 * 1 + 4]
	vmov.f32	s2, s17
	bl	fit_curve
	vmov.f32	s3, s0
	vldr	s0, [r7, #CS_CV + 8 * 1]
	vldr	s1, [r7, #CS_CV + 8 * 1 + 4]
	vmov.f32	s2, s16
	bl	fit_curve
	vsub.f32	s0, s0, s3
	pop	{pc}
@ Z clear when |s9 - s10| <= s7 s10, Z set otherwise (NaN too). Changes r0, s11, s12.
.Lar_near:
	vsub.f32	s11, s9, s10
	vabs.f32	s11, s11
	vmul.f32	s12, s7, s10
	vcmp.f32	s11, s12
	vmrs	APSR_nzcv, fpscr
	ite	ls
	movls	r0, #1
	movhi	r0, #0
	cmp	r0, #0
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_gauge - after the free pass (1 kHz magnitude): g by the known values, else the median of
@   the factory readings, else the nominal mean (see the header); P[part] + g, every identified
@   1 kHz magnitude zeta - g; FT_G, FT_GK. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fit_gauge, %function
fit_gauge:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17}
	ldr	r4, =FIT_RAM
	ldr	r5, [r4, #FT_PM]
	@ G3: known values, weighted by the tolerance code and the leads' share e
	movs	r6, #0			@ count
	movs	r0, #0
	vmov	s16, r0			@ acc
	vmov	s17, r0			@ sum of the weights
	movs	r7, #0			@ part
1:	lsr	r0, r5, r7
	tst	r0, #1
	beq	2f
	add	r8, r4, r7, lsl #2
	ldr	r0, [r8, #FT_KNOWN]
	bl	fit_inrange		@ r0 = 1: finite, 9 <= v <= 2.42M (s0 = v)
	cbz	r0, 2f
	bl	fit_ln
	vldr	s1, [r8, #FT_P]
	vsub.f32	s0, s0, s1
	ldr	r0, =FIT_RAM + FT_KC
	ldrb	r0, [r0, r7]
	cmp	r0, #4
	it	hi
	movhi	r0, #0
	ldr	r1, =fit_kw
	add	r1, r1, r0, lsl #2
	vldr	s1, [r1]		@ w
	vldr	s2, [r8, #FT_KNOWN]
	ldr	r1, =F_2M
	vmov	s3, r1
	vdiv.f32	s3, s3, s2
	ldr	r1, =F_1EM10
	vmov	s4, r1
	vmla.f32	s3, s2, s4	@ e = 0.002 / R + 1e-10 R
	vmul.f32	s3, s3, s3
	ldr	r1, =F_3E6		@ 1 / u^2 of a 0.1 % part (w = 1)
	vmov	s4, r1
	vmul.f32	s3, s3, s4
	vmov.f32	s4, #1.0
	vmla.f32	s4, s3, s1
	vdiv.f32	s1, s1, s4	@ w / (1 + w e^2 3e6)
	vmla.f32	s16, s1, s0
	vadd.f32	s17, s17, s1
	adds	r6, r6, #1
2:	adds	r7, r7, #1
	cmp	r7, #32
	blo	1b
	cbz	r6, .Lga_fac0
	vdiv.f32	s16, s16, s17
	movs	r0, #3
	b	.Lga_set
.Lga_fac0:
	bl	fit_anchor
	cbz	r0, .Lga_fac
	vmov.f32	s16, s0
	movs	r0, #4
	b	.Lga_set
.Lga_fac:
	@ G2: factory readings of parts with ln |Z| in [ln 100, ln 1e5] -> sorted into FT_X
	add	r6, r4, #FT_X		@ end of the sorted list
	movs	r7, #0
3:	lsr	r0, r5, r7
	tst	r0, #1
	beq	6f
	add	r8, r4, r7, lsl #2
	ldr	r0, [r8, #FT_FAC]
	and	r1, r0, #0x7F800000
	cmp	r1, #0x7F800000
	beq	6f			@ not finite
	vmov	s0, r0
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	6f
	vldr	s1, [r8, #FT_LNZ]
	ldr	r0, =F_LN100
	vmov	s2, r0
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	blt	6f
	ldr	r0, =F_LN1E5
	vmov	s2, r0
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bgt	6f
	bl	fit_ln
	vldr	s1, [r8, #FT_P]
	vsub.f32	s0, s0, s1	@ d
	mov	r0, r6			@ insertion: move larger ones up
4:	add	r1, r4, #FT_X
	cmp	r0, r1
	beq	5f
	vldr	s1, [r0, #-4]
	vcmp.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	ble	5f
	vstr	s1, [r0]
	subs	r0, r0, #4
	b	4b
5:	vstr	s0, [r0]
	adds	r6, r6, #4
6:	adds	r7, r7, #1
	cmp	r7, #32
	blo	3b
	add	r0, r4, #FT_X
	subs	r6, r6, r0
	lsrs	r6, r6, #2		@ m
	cbz	r6, .Lga_nom
	lsrs	r1, r6, #1
	add	r0, r0, r1, lsl #2
	vldr	s16, [r0]		@ d[m / 2]
	tst	r6, #1
	bne	7f
	vldr	s1, [r0, #-4]
	vadd.f32	s16, s1, s16
	vmov.f32	s1, #0.5
	vmul.f32	s16, s16, s1
7:	movs	r0, #2
	b	.Lga_set
.Lga_nom:
	@ G1: mean of ln |Z| (first 1 kHz point) - P
	movs	r6, #0
	movs	r0, #0
	vmov	s16, r0
	movs	r7, #0
8:	lsr	r0, r5, r7
	tst	r0, #1
	beq	9f
	add	r8, r4, r7, lsl #2
	vldr	s0, [r8, #FT_LNZ]
	vldr	s1, [r8, #FT_P]
	vsub.f32	s0, s0, s1
	vadd.f32	s16, s16, s0
	adds	r6, r6, #1
9:	adds	r7, r7, #1
	cmp	r7, #32
	blo	8b
	movs	r0, #1
.Lga_mean:
	vmov	s1, r6
	vcvt.f32.u32	s1, s1
	vdiv.f32	s16, s16, s1
.Lga_set:
	str	r0, [r4, #FT_GK]
	vstr	s16, [r4, #FT_G]
	movs	r7, #0			@ P + g
10:	lsr	r0, r5, r7
	tst	r0, #1
	beq	11f
	add	r8, r4, r7, lsl #2
	vldr	s0, [r8, #FT_P]
	vadd.f32	s0, s0, s16
	vstr	s0, [r8, #FT_P]
11:	adds	r7, r7, #1
	cmp	r7, #32
	blo	10b
	bl	fit_set_ptr		@ the 1 kHz magnitude set: zeta - g
	ldr	r5, [r0, #CS_ZOK]
	movs	r7, #0
12:	lsr	r1, r5, r7
	tst	r1, #1
	beq	13f
	add	r1, r0, r7, lsl #2
	vldr	s0, [r1, #CS_Z]
	vsub.f32	s0, s0, s16
	vstr	s0, [r1, #CS_Z]
13:	adds	r7, r7, #1
	cmp	r7, #32
	blo	12b
	vpop	{s16, s17}
	pop	{r4, r5, r6, r7, r8, pc}

@ fit_inrange - r0 = f32 bits -> r0 = 1 when finite and 9 <= v <= 2.42M, s0 = v. Changes r1.
	.thumb_func
	.type	fit_inrange, %function
fit_inrange:
	and	r1, r0, #0x7F800000
	cmp	r1, #0x7F800000
	beq	1f
	vmov	s0, r0
	ldr	r1, =F_KLO
	vmov	s1, r1
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	1f
	ldr	r1, =F_KHI
	vmov	s1, r1
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bgt	1f
	movs	r0, #1
	bx	lr
1:	movs	r0, #0
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ fit_save - the body built in OCAL_STG + 0x40 (META, GAIN, the copied sections, OFFS),
@   ocal_validate, ocal_commit. r0 = AW_FITOK, AW_FITBAD or AW_FITWR (FT_RES the detail).
@ ----------------------------------------------------------------------------
	.global	fit_save
	.thumb_func
	.type	fit_save, %function
fit_save:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, =OCAL_STG + 0x40	@ write pointer
	@ META
	movs	r0, #32
	lsls	r0, r0, #16
	str	r0, [r5], #4
	movs	r0, #0
	str	r0, [r5], #4
	ldr	r1, =fit_note
	ldr	r2, [r4, #FT_GK]
	cmp	r2, #5
	bne	7f
	ldr	r1, =ne_tab_note	@ eng_tab.c
7:
	movs	r2, #0
1:	ldr	r0, [r1, r2]
	str	r0, [r5, r2]
	adds	r2, r2, #4
	cmp	r2, #28
	blo	1b
	adds	r5, r5, #28
	@ GAIN
	ldr	r0, =1 | (6 * 332) << 16
	str	r0, [r5], #4
	movs	r6, #0			@ fi
2:	mov	r0, r6
	mov	r1, r5
	bl	fit_gain_fi
	add	r5, r5, #332
	adds	r6, r6, #1
	cmp	r6, #6
	blo	2b
	@ ids 2..5 of the active record
	ldr	r7, =OWN_OCAL
	ldr	r8, [r7, #OCS_PRES]
	ldr	r0, [r7, #OCS_REJ]
	bic	r8, r8, r0
	movs	r6, #2
3:	lsr	r0, r8, r6
	tst	r0, #1
	beq	5f
	ldr	r1, =fit_seclen - 4
	ldrh	r2, [r1, r6, lsl #1]	@ length
	orr	r0, r6, r2, lsl #16
	str	r0, [r5], #4
	add	r1, r7, r6, lsl #2
	ldr	r1, [r1, #OCS_PTR]	@ its body
	movs	r3, #0
4:	ldr	r0, [r1, r3]
	str	r0, [r5, r3]
	adds	r3, r3, #4
	cmp	r3, r2
	blo	4b
	add	r5, r5, r2
5:	adds	r6, r6, #1
	cmp	r6, #6
	blo	3b
	@ OFFS
	movw	r0, #6
	movt	r0, #5848
	str	r0, [r5], #4
	movw	r0, #0x020F
	str	r0, [r5], #4
	ldr	r1, =fit_nodes
	movs	r2, #0
6:	ldr	r0, [r1, r2]
	str	r0, [r5, r2]
	adds	r2, r2, #4
	cmp	r2, #60
	blo	6b
	adds	r5, r5, #60
	movs	r6, #0
7:	mov	r0, r6
	mov	r1, r5
	bl	fit_offs_fi
	movw	r0, #964
	add	r5, r5, r0
	adds	r6, r6, #1
	cmp	r6, #6
	blo	7b
	ldr	r0, =OCAL_STG + 0x40
	sub	r1, r5, r0
	str	r1, [r4, #FT_LEN]
	bl	ocal_validate
	cbz	r0, 8f
	orr	r1, r1, r2, lsl #16
	str	r1, [r4, #FT_RES]
	movs	r0, #AW_FITBAD
	b	.Lsv_out
8:	ldr	r1, [r4, #FT_LEN]
	ldr	r0, =OWN_OCAL
	str	r1, [r0, #OCS_XTOT]
	add	r0, r4, #FT_ANS
	bl	ocal_commit
	ldrb	r1, [r4, #FT_ANS]
	orr	r1, r0, r1, lsl #8
	str	r1, [r4, #FT_RES]
	cmp	r0, #0
	ite	eq
	moveq	r0, #AW_FITOK
	movne	r0, #AW_FITWR
.Lsv_out:
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg

@ fit_gain_fi - r0 = fi, r1 = its 332-byte GAIN entry: masks and factors from the sets of
@   fit_gsrc[fi]; FT_BOTH[fi] = zeta, nu bits with both masks. Keeps r4..r11.
	.thumb_func
	.type	fit_gain_fi, %function
fit_gain_fi:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	ldr	r4, =FIT_RAM
	mov	r11, r0
	mov	r5, r1			@ entry
	ldr	r2, =fit_gsrc
	ldrb	r2, [r2, r0]
	movw	r3, #2 * CS_SIZE
	mul	r2, r2, r3
	add	r6, r4, r2
	add	r6, r6, #FT_SETS	@ magnitude set
	add	r7, r6, #CS_SIZE	@ phase set
	ldr	r8, [r6, #CS_ZOK]	@ zm
	ldr	r9, [r7, #CS_ZOK]	@ zp
	ldrb	r0, [r6, #CS_NUOK]
	ldrb	r1, [r7, #CS_NUOK]
	orr	r10, r0, r1, lsl #8	@ nm | np << 8
	movs	r3, #0			@ i 0..39
.Lgf_i:
	cmp	r3, #32
	bhs	1f
	mov	r0, r3			@ bit
	mov	r1, r8
	mov	r2, r9
	b	2f
1:	sub	r0, r3, #32
	uxtb	r1, r10
	lsr	r2, r10, #8
2:	lsr	r1, r1, r0
	lsr	r2, r2, r0
	and	r1, r1, #1		@ magnitude bit
	and	r2, r2, #1		@ phase bit
	orrs	r12, r1, r2
	beq	.Lgf_one
	push	{r0, r3}
	movs	r12, #0
	vmov	s0, r12
	vmov	s1, r12
	cmp	r3, #32
	ite	lo
	addlo	r12, r3, #CS_Z / 4
	subhs	r12, r3, #32		@ CS_NU / 4 = 0
	cbz	r1, 3f
	ldr	r0, [r6, r12, lsl #2]
	vmov	s0, r0
3:	cbz	r2, 4f
	ldr	r0, [r7, r12, lsl #2]
	vmov	s1, r0
4:	vneg.f32	s0, s0
	vneg.f32	s1, s1
	bl	ocal_cexp		@ s2 / s3
	add	r0, r5, #12
	ldr	r3, [sp, #4]
	add	r0, r0, r3, lsl #3
	vstr	s2, [r0]
	vstr	s3, [r0, #4]
	bl	ocal_factor_ok
	pop	{r1, r3}		@ r1 = bit
	cbnz	r0, .Lgf_nx
	movs	r0, #1
	lsls	r0, r0, r1
	cmp	r3, #32
	bhs	5f
	bic	r8, r8, r0
	bic	r9, r9, r0
	b	.Lgf_one
5:	orr	r0, r0, r0, lsl #8
	bic	r10, r10, r0
.Lgf_one:
	add	r0, r5, #12
	add	r0, r0, r3, lsl #3
	mov	r1, #F_ONE
	str	r1, [r0]
	movs	r1, #0
	str	r1, [r0, #4]
.Lgf_nx:
	adds	r3, r3, #1
	cmp	r3, #40
	blo	.Lgf_i
	str	r8, [r5, #0]
	str	r9, [r5, #4]
	uxth	r0, r10
	str	r0, [r5, #8]		@ nm, np, pad 0
	add	r1, r4, #FT_BOTH
	add	r1, r1, r11, lsl #3
	and	r0, r8, r9
	str	r0, [r1]
	lsr	r0, r10, #8
	and	r0, r0, r10
	uxtb	r0, r0
	str	r0, [r1, #4]
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg

@ fit_offs_fi - r0 = fi, r1 = its 964-byte OFFS block: from the sets and ranges of
@   fit_osrc[fi]; mV = c_V bits with both nu bits of GAIN fi, mI = c_I bits with a zeta cell of
@   both bits; an entry also needs A_lo < A_hi. Keeps r4..r11.
	.thumb_func
	.type	fit_offs_fi, %function
fit_offs_fi:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16, s17, s18}
	ldr	r4, =FIT_RAM
	mov	r5, r1			@ block
	ldr	r2, =fit_osrc
	ldrb	r2, [r2, r0]
	add	r9, r4, r2, lsl #6
	add	r9, r9, #FT_RNGS	@ ranges lo5, hi5, lo6, hi6
	movw	r3, #2 * CS_SIZE
	mul	r2, r2, r3
	add	r6, r4, r2
	add	r6, r6, #FT_SETS	@ magnitude set
	add	r7, r6, #CS_SIZE	@ phase set
	add	r1, r4, #FT_BOTH
	add	r1, r1, r0, lsl #3
	ldr	r2, [r1]		@ zeta both
	orr	r2, r2, r2, lsr #16
	orr	r2, r2, r2, lsr #8
	uxtb	r2, r2			@ c6 with a cell
	ldr	r3, [r1, #4]		@ nu both
	ldrb	r10, [r6, #CS_CVOK]
	and	r10, r10, r3		@ mV
	ldrb	r11, [r6, #CS_CIOK]
	and	r11, r11, r2		@ mI
	movs	r8, #0			@ e
.Lof_e:
	add	r0, r5, #4
	movs	r1, #60
	mla	r0, r8, r1, r0		@ entry
	and	r3, r8, #7		@ c
	cmp	r8, #8
	ite	lo
	movlo	r1, r10
	movhs	r1, r11
	lsrs	r1, r1, r3
	tst	r1, #1
	beq	.Lof_off
	add	r1, r9, r3, lsl #1
	cmp	r8, #8
	it	hs
	addhs	r1, r1, #32
	ldrh	r2, [r1]		@ lo
	ldrh	r12, [r1, #16]		@ hi
	cmp	r2, r12
	bhs	.Lof_off
	strh	r2, [r0, #0]
	strh	r12, [r0, #2]
	@ curve coefficients: magnitude s16 / s17, phase s18 / s(phase c2 in r12 bits)
	cmp	r8, #8
	ite	lo
	addlo	r1, r6, #CS_CV
	addhs	r1, r6, #CS_CI
	add	r1, r1, r3, lsl #3
	vldr	s16, [r1]
	vldr	s17, [r1, #4]
	cmp	r8, #8
	ite	lo
	ldrblo	r2, [r7, #CS_CVOK]
	ldrbhs	r2, [r7, #CS_CIOK]
	lsrs	r2, r2, r3
	movs	r1, #0
	vmov	s18, r1
	movs	r12, #0
	tst	r2, #1
	beq	1f
	cmp	r8, #8
	ite	lo
	addlo	r1, r7, #CS_CV
	addhs	r1, r7, #CS_CI
	add	r1, r1, r3, lsl #3
	vldr	s18, [r1]
	ldr	r12, [r1, #4]
1:	push	{r0, r12}		@ entry, phase c2 bits
	adds	r0, r0, #4		@ node halfwords
	movs	r3, #0			@ k
	ldr	r1, =fit_nav
.Lof_k:
	cmp	r3, #2
	beq	.Lof_kn
	add	r2, r1, r3, lsl #2
	vldr	s2, [r2]		@ a
	cmp	r3, #4			@ stored index <= 3 <=> k <= 4
	ite	ls
	ldrls	r2, =F_1E6
	ldrhi	r2, =F_1E5
	vmov	s5, r2
	vmov.f32	s0, s16
	vmov.f32	s1, s17
	vmul.f32	s1, s1, s2
	vadd.f32	s0, s0, s1
	vmul.f32	s0, s0, s2
	vmul.f32	s0, s0, s5
	vcvtr.s32.f32	s0, s0
	vmov	r2, s0
	bl	fit_clamp
	strh	r2, [r0], #2
	vmov.f32	s0, s18
	ldr	r2, [sp, #4]
	vmov	s1, r2
	vmul.f32	s1, s1, s2
	vadd.f32	s0, s0, s1
	vmul.f32	s0, s0, s2
	vmul.f32	s0, s0, s5
	vcvtr.s32.f32	s0, s0
	vmov	r2, s0
	bl	fit_clamp
	strh	r2, [r0], #2
.Lof_kn:
	adds	r3, r3, #1
	cmp	r3, #15
	blo	.Lof_k
	pop	{r0, r12}
	b	.Lof_nx
.Lof_off:
	movs	r1, #1			@ bit off, 60 bytes 0
	lsls	r1, r1, r3
	cmp	r8, #8
	ite	lo
	biclo	r10, r10, r1
	bichs	r11, r11, r1
	movs	r1, #0
	movs	r2, #60
2:	subs	r2, r2, #4
	str	r1, [r0, r2]
	bne	2b
.Lof_nx:
	adds	r8, r8, #1
	cmp	r8, #16
	blo	.Lof_e
	orrs	r0, r10, r11
	it	ne
	movne	r0, #3			@ valid bit 0; bit 1: with the 0.5 V offset too
	orr	r0, r0, r10, lsl #8
	orr	r0, r0, r11, lsl #16
	str	r0, [r5]
	vpop	{s16, s17, s18}
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ fit_clamp - r2 = int -> r2 within -30000..30000. Changes r2 only (flags).
	.thumb_func
	.type	fit_clamp, %function
fit_clamp:
	push	{r3}
	movw	r3, #30000
	cmp	r2, r3
	it	gt
	movgt	r2, r3
	neg	r3, r3
	cmp	r2, r3
	it	lt
	movlt	r2, r3
	pop	{r3}
	bx	lr

	.ltorg

