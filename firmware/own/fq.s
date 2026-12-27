@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
@ fq.s - the frequency-terms fit on the meter (on-meter calibration B5): from the resistor points
@ in the record pool (recs.s), per node frequency the terms T = V[c5] - I[8 c8 + c6] of
@ tools/ppm/cal_terms.py / leak_fit.py (the reading at f vs the same cell at 1 kHz), written as the
@ FCT1 record of fcal.s (fc_store). Runs after the amplitude fit's record is committed (fit.s
@ FG_FQ after FG_SAVE, shown as "Saving..."; keys do nothing, a power-off ends it with the old terms kept).
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Nodes (f ascending): 20, 50, 100 Hz, 1 kHz (zero, every mask bit), 10, 20, 30, 50, 70, 100 kHz.
@ Per node, one scan of the pool: each point at the node's fi against the part's 1 kHz value, both with the 1 kHz
@ gain F of their cell (the record just saved: what the readings use): y = ln (z_f F) - mean ln (z_1k F) (|Z| and phase,
@ the mean over the part's 1 kHz points, weights fit_wt; 1.02.80: up to then the point of the same cell and drive
@ at 1 kHz, so cells used only at high f, as 2.2M's, had no term; a cell without a 1 kHz gain: left out;
@ |im| > 4 re left out), averaged per (part, cell) with the weight w = 1 / (1 + noise^2 /
@   sigma^2) of fit.s fit_nz (1.02.76): the model has no drive in it.
@ Model per row (part p, R = |Z| of its first 1 kHz point):
@   y - dq_p = V[c5] - I[cell] + K_p
@   dq_p = ln q(f, R) - ln q(1 kHz, R), q = Zs / R + 1 / (1 + R Yo): the clips as the readings
@   take them out (meas.s co_lead at f, the middle entries, 0.3 V). K_p (complex, one per node, above 1 kHz) only for the parts of 3 kOhm
@   and more: what the part itself does against 1 kHz (its own C and losses; up to 1.02.79 a common leak g and
@   a C per part: 1..2 % wrong terms on c8 3 at 20..100 kHz, the losses are not common). The parts below 3 kOhm
@   (K = 0) are the scale. V of the c5 with most rows = 0.
@ Solved per system, the magnitude (re) and the phase (im), same columns: V, I, K; Q_ROUNDS rounds, each one solve
@ of the residual per main-loop pass (fit.s fit_givens /
@ fit_solve); Huber (k = 3, sigma^2 = ((30e-6)^2 + (1.2e-8 f)^2) / sum w) from round 2. Mask bit
@ (c5, cell): both columns identified and se(V - I) <= 1 % in both systems of the last round
@ (u = R^-T (e_V - e_I) over the identified columns, se^2 = sigma^2 |u|^2). A value of 4 or
@ more: the node keeps no terms (fcal.s refuses such a record).
@ RAM: FQ = fit.s FT_SETS (free once fit_save has built its body); the parity SRAM: R / z from
@ PSRAM_BASE (n <= Q_NMAX), the record body, the rows, the 1 kHz table. Flash: only fcal.s writes.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ fit.s FIT_RAM offsets used here (as fit.s)
	.equ	FT_RP,		0x08
	.equ	FT_N,		0x0C
	.equ	FT_U,		0x14
	.equ	FT_ZP,		0x40
	.equ	FT_X,		0x340
	.equ	FT_B,		0x4A0
	.equ	FT_OK,		0x600
	.equ	FT_SETS,	0x660
	.equ	FT_RNGS,	0xFA0
	.equ	AW_FITOK,	10
	.equ	FQ,		FIT_RAM + FT_SETS
@ FQ offsets
	.equ	QS_SUB,		0x00		@ 0 not running, 1 scan, 2 solve, 3 write
	.equ	QS_NODE,	0x04		@ node 0..9 (fq_hz)
	.equ	QS_IT,		0x08		@ 2 round + system (0 magnitude, 1 phase)
	.equ	QS_PART,	0x0C		@ part of the 1 kHz value
	.equ	QS_NT,		0x10		@ offset pairs of the part
	.equ	QS_NR,		0x14		@ rows
	.equ	QS_REF,		0x18		@ c5 with V = 0
	.equ	QS_FI,		0x1C		@ the node's fi
	.equ	QS_PR,		0x20		@ the part's 1 kHz value: sum w re
	.equ	QS_SIG2,	0x24		@ sigma^2
	.equ	QS_CM,		0x28		@ bit part: K column
	.equ	QS_ZM,		0x2C		@ bit cell: rows
	.equ	QS_VM,		0x30		@ bit c5: rows
	.equ	QS_PI,		0x34		@   sum w im
	.equ	QS_ST,		0x38		@ 0x80000000 | fc_store's answer (0 written), 0 not run
	.equ	QS_CNT5,	0x3C		@ rows per c5 (8 halfwords)
	.equ	QS_NIM,		0x4C		@ columns
	.equ	QS_R,		0x50		@ R per part (16 f32)
	.equ	QS_DQ,		0x90		@ dq per part (16 x re, im)
	.equ	QS_VR,		0x110		@ V re [8], V im [8], I re [32], I im [32], K re [16], K im [16]
	.equ	QS_VI,		0x130
	.equ	QS_IR,		0x150
	.equ	QS_II,		0x1D0
	.equ	QS_KR,		0x250
	.equ	QS_KI,		0x290
	.equ	QS_COLV,	0x2D0		@ column maps (0xFF none): V [8], I [32], K [16]
	.equ	QS_COLI,	0x2D8
	.equ	QS_COLC,	0x2F8
	.equ	QS_PW,		0x308		@   sum w
	.equ	QS_PH,		0x30C		@ phase at 1 kHz per part (16 f32)
	.equ	QS_END,		0x34C
	.if	QS_END > FT_RNGS - FT_SETS
	.error	"fq.s: the state does not fit fit.s FT_SETS"
	.endif
@ parity SRAM
	.equ	Q_NMAX,		48
	.equ	Q_BODY,		PSRAM_BASE + 0x1320	@ the nodes, then the offset trailer
	.equ	Q_ROWS,		PSRAM_BASE + 0x2200	@ 12 B: key part << 8 | cell, sum w x 1024, sum w re, sum w im
	.equ	Q_TAB,		PSRAM_BASE + 0x2E00
	.equ	Q_NROW,		256
	.equ	Q_NTAB,		384
	.equ	Q_ROUNDS,	4
	.equ	Q_NODES,	10
	.equ	Q_BODYLEN,	Q_NODES * FN_SIZE
	.equ	Q_RECLEN,	Q_BODYLEN + OF_SIZE
	.equ	Q_OMAX,		150		@ offset pairs per part (20 B each, at Q_ROWS)
	.equ	Q_OAGG,		Q_TAB		@ 128 offset rows (c5, c8, frequency): sum w, sum w re, sum w im (w 1..255)
	.equ	Q_OT3,		Q_OAGG + 128 * 12	@ c8 3: 72 rows (c5 2 / 3 / 1, 3 frequencies, c6) of the same kind
	.equ	F_OGATE,	0x3D4CCCCD	@ 0.05: |ln on / off| beyond it is a failed point
	.equ	F_OSRE,		0x40400000	@ 3: weight of "slope 0", ln |Z| (a pair at f has up to 16 f / 100 kHz)
	.equ	F_OSIM,		0x3CF5C28F	@ 0.03: the same, phase
	.equ	F_OTIE,		0x3E99999A	@ 0.3: weight of "c8 0 as c8 1 as c8 2"
	.equ	F_OREP,		0x3A83126F	@ 0.001: the two on points differ by more: hum, no pair
	.equ	F_OLIM,		0x3F000000	@ 0.5: an offset term at or beyond it: no trailer bits
	.if	(Q_NMAX * (Q_NMAX + 3) / 2) * 4 > Q_BODY - PSRAM_BASE
	.error	"fq.s: R and z run into the body"
	.endif
@ (the trailer may run into Q_ROWS: it is written after the last scan)
	.if	Q_BODY + Q_BODYLEN > Q_ROWS || Q_BODY + Q_RECLEN > Q_TAB || Q_OMAX * 20 > 12 * Q_NROW || (128 + 72) * 12 > 12 * Q_NTAB || Q_ROWS + 12 * Q_NROW > Q_TAB || Q_TAB + 12 * Q_NTAB > PSRAM_BASE + PSRAM_SIZE
	.error	"fq.s: the parity SRAM areas overlap"
	.endif
@ floats
	.equ	F_SLOPE,	0x324E288F	@ 1.2e-8
	.equ	F_FLOOR2,	0x307763DF	@ (30e-6)^2
	.equ	F_3K,		0x453B8000	@ 3000
	.equ	F_200K,		0x48435000	@ 200000
	.equ	F_1K,		0x447A0000	@ 1000
	.equ	F_PI2,		0x3FC90FDB
	.equ	F_SE2,		0x38D1B717	@ (1 %)^2
	.equ	F_FREE,		0x3C23D70A	@ 0.01
	.equ	F_LVL02,	0x3E4CCCCD	@ 0.2 V: a level of the middle entries

	.section .rodata.own.fq,"a",%progbits
	.p2align 2
fq_hz:
	.word	20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000
fq_fis:
	.byte	5, 6, 0, 2, 3, 7, 8, 9, 10, 4
	.p2align 2

	.section .text.own.fq,"ax",%progbits

@ ----------------------------------------------------------------------------
@ fq_start - after fit_save's commit: the body cleared, node 0. fq_step - one main-loop pass
@   (fit.s fit_step, stage FG_FQ); ends with fit_end(AW_FITOK). Keep r4..r11, s16..s31.
@ ----------------------------------------------------------------------------
	.global	fq_start
	.thumb_func
	.type	fq_start, %function
fq_start:
	push	{r4, lr}
	ldr	r4, =FQ
	movs	r0, #0
	str	r0, [r4, #QS_NODE]
	str	r0, [r4, #QS_ST]
	bl	ne_own_new
	movs	r0, #0
	ldr	r1, =Q_BODY
	movw	r2, #Q_RECLEN
1:	subs	r2, r2, #4
	str	r0, [r1, r2]
	bne	1b
	bl	fq_node
	pop	{r4, pc}

	.global	fq_step
	.thumb_func
	.type	fq_step, %function
fq_step:
	push	{r4, lr}
	ldr	r4, =FQ
	ldr	r0, [r4, #QS_SUB]
	cmp	r0, #1
	bne	1f
	ldr	r0, =fq_rec
	bl	fit_chunk
	cbz	r0, 3f
	bl	fq_cols
	b	3f
1:	cmp	r0, #2
	bne	4f
	bl	fq_solve
	b	3f
4:	cmp	r0, #4
	bne	5f
	ldr	r0, =fq_orec
	bl	fit_chunk
	cbz	r0, 3f
	bl	fq_oflush		@ the last part's pairs
	bl	fq_ocols
	b	3f
5:	cmp	r0, #5
	bne	2f
	bl	fq_osolve
	b	3f
2:	ldr	r0, =Q_BODY
	movw	r1, #Q_RECLEN
	bl	fc_store		@ r0 = 0 written, else why
	orr	r0, r0, #0x80000000
	str	r0, [r4, #QS_ST]
	bl	fq_end
3:	pop	{r4, pc}

	.section .text.own.fqA,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
@ fq_end - the fit is over (written, or left with the old terms: fit.s on a power-off): QS_SUB 0,
@   fit_end(AW_FITOK) (the amplitude record is in use either way). Changes r0, r1.
	.global	fq_end
	.thumb_func
	.type	fq_end, %function
fq_end:
	ldr	r1, =FQ
	movs	r0, #0
	str	r0, [r1, #QS_SUB]
	movs	r0, #AW_FITOK
	b	fit_end

	.section .text.own.fq,"ax",%progbits

@ fq_node - node QS_NODE begins (1 kHz: its zero node, every bit, and on); after the last: the
@   offset scan (QS_SUB 4). Keeps r4..r11.
	.thumb_func
	.type	fq_node, %function
fq_node:
	push	{r4, r5, r6, lr}
	ldr	r4, =FQ
.Lqn_next:
	ldr	r5, [r4, #QS_NODE]
	cmp	r5, #Q_NODES
	bhs	.Lqn_write
	ldr	r1, =fq_hz
	ldr	r0, [r1, r5, lsl #2]	@ Hz
	ldr	r6, =Q_BODY
	movw	r2, #FN_SIZE
	mla	r6, r5, r2, r6		@ r6 = the node
	str	r0, [r6, #FN_F]
	ldr	r1, =fq_fis
	ldrb	r1, [r1, r5]
	str	r1, [r4, #QS_FI]
	cmp	r1, #2
	bne	.Lqn_fit
	add	r2, r6, #FN_MASK	@ 1 kHz: zero terms, every bit
	mvn	r3, #0
	movs	r12, #8
1:	str	r3, [r2], #4
	subs	r12, r12, #1
	bne	1b
	adds	r5, r5, #1
	str	r5, [r4, #QS_NODE]
	b	.Lqn_next
.Lqn_fit:
	vmov	s0, r0
	vcvt.f32.u32	s0, s0		@ f
	ldr	r1, =F_SLOPE
	vmov	s1, r1
	vmul.f32	s2, s0, s1
	vmul.f32	s2, s2, s2
	ldr	r1, =F_FLOOR2
	vmov	s1, r1
	vadd.f32	s2, s2, s1
	vstr	s2, [r4, #QS_SIG2]
	movs	r0, #0
	str	r0, [r4, #QS_NT]
	str	r0, [r4, #QS_NR]
	movs	r1, #0xFF
	str	r1, [r4, #QS_PART]
	add	r1, r4, #QS_VR		@ the unknowns 0
	movw	r2, #QS_COLV - QS_VR
2:	subs	r2, r2, #4
	str	r0, [r1, r2]
	bne	2b
	add	r1, r4, #QS_R		@ R per part: set by its first 1 kHz point
	movs	r2, #64
3:	subs	r2, r2, #4
	str	r0, [r1, r2]
	bne	3b
	bl	pool_first
	ldr	r1, =FIT_RAM
	str	r0, [r1, #FT_RP]
	movs	r0, #1
	b	4f
.Lqn_write:
	ldr	r1, =Q_OAGG		@ the offset rows cleared, no part yet
	movs	r0, #0
	mov	r2, #(128 + 72) * 12
5:	subs	r2, r2, #4
	str	r0, [r1, r2]
	bne	5b
	str	r0, [r4, #QS_NT]
	movs	r0, #0xFF
	str	r0, [r4, #QS_PART]
	bl	pool_first
	ldr	r1, =FIT_RAM
	str	r0, [r1, #FT_RP]
	movs	r0, #4
4:	str	r0, [r4, #QS_SUB]
	pop	{r4, r5, r6, pc}

	.ltorg

	.section .text.own.fqP,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
@ fq_find - r0 = key, r1 = entries (key halfword first), r2 = count, r3 = entry size -> r0 = the
@   entry or 0; not found: r1 = the slot after the last. Changes r1, r2, r12.
	.thumb_func
	.type	fq_find, %function
fq_find:
	cbz	r2, 2f
1:	ldrh	r12, [r1]
	cmp	r12, r0
	beq	3f
	add	r1, r1, r3
	subs	r2, r2, #1
	bne	1b
2:	movs	r0, #0
	bx	lr
3:	mov	r0, r1
	bx	lr

	.section .text.own.fq,"ax",%progbits

@ ----------------------------------------------------------------------------
@ fq_head - r0 = record -> r4 = FQ, r5 = record, r6 = its w0 (cell, part, fi, ladder | phase << 4), r7 = part; eq when
@   it is an end / factory record or its part is not in FT_U. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.p2align 2
	.thumb_func
	.type	fq_head, %function
fq_head:
	mov	r5, r0
	ldr	r4, =FQ
	ldr	r6, [r5]
	ubfx	r7, r6, #8, #8
	movs	r1, #0
	lsrs	r0, r6, #24
	cmp	r0, #0xF0
	bhs	1f
	cmp	r7, #16
	bhs	1f
	ldr	r1, =FIT_RAM
	ldr	r1, [r1, #FT_U]
	lsrs	r1, r1, r7
	movw	r0, #A_FULL16		@ too near full scale: left out (fit.s fit_keep)
	push	{r2}
	ldrh	r2, [r5, #4]
	cmp	r2, r0
	it	ls
	ldrhls	r2, [r5, #6]
	cmp	r2, r0
	it	hi
	movhi	r1, #0
	pop	{r2}
1:	ands	r1, r1, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ fq_rec - r0 = record (fit_chunk): a point of a part in FT_U at 1 kHz goes into the part's value
@   (and gives R), one at the node's fi adds y to its (part, cell) row. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.p2align 2
	.thumb_func
	.type	fq_rec, %function
fq_rec:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17}
	bl	fq_head
	beq	.Lqr_out
	ldr	r0, [r4, #QS_PART]
	cmp	r0, r7
	beq	1f
	str	r7, [r4, #QS_PART]	@ a new part: its 1 kHz value starts empty
	movs	r0, #0
	str	r0, [r4, #QS_PR]
	str	r0, [r4, #QS_PI]
	str	r0, [r4, #QS_PW]
1:	ubfx	r8, r6, #16, #8		@ r8 = fi
	cmp	r8, #2
	beq	2f
	ldr	r0, [r4, #QS_FI]
	cmp	r8, r0
	bne	.Lqr_out
2:	mov	r0, r5
	bl	fit_z			@ re, im (fit.s)
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lqr_out		@ re <= 0 or not ordered
	vabs.f32	s2, s1
	vmov.f32	s3, #4.0
	vmul.f32	s3, s3, s0
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	bgt	.Lqr_out		@ |im| > 4 re (2.2M with 3 pF at 70 kHz: 2.9)
	mov	r0, r5
	bl	fit_ymag
	vmov.f32	s16, s0		@ ln |Z|
	mov	r0, r5
	bl	fit_yph
	vmov.f32	s17, s0		@ arg Z
	mov	r0, #1000		@ + ln L: the level term out (part C)
	cmp	r8, #2
	beq	1f
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =fq_hz
	ldr	r0, [r1, r0, lsl #2]
1:	mov	r1, r5
	bl	fq_lnl
	vadd.f32	s16, s16, s0
	vadd.f32	s17, s17, s1
	and	r0, r6, #7		@ + ln F: the cell's 1 kHz gain
	ubfx	r1, r6, #3, #5
	sub	sp, sp, #8
	mov	r2, sp
	bl	gc_1k			@ eng_cal.c
	vpop	{s0, s1}
	cmp	r0, #0
	beq	.Lqr_out		@ not known: no reading takes the term
	vadd.f32	s16, s16, s0
	vadd.f32	s17, s17, s1
	cmp	r8, #2
	bne	.Lqr_node
	mov	r0, r5
	bl	fit_wt
	vldr	s1, [r4, #QS_PW]
	vadd.f32	s1, s1, s0
	vstr	s1, [r4, #QS_PW]
	vldr	s1, [r4, #QS_PR]
	vmla.f32	s1, s16, s0
	vstr	s1, [r4, #QS_PR]
	vldr	s1, [r4, #QS_PI]
	vmla.f32	s1, s17, s0
	vstr	s1, [r4, #QS_PI]
	add	r1, r4, #QS_R		@ R = |Z| of the part's first 1 kHz point
	add	r1, r1, r7, lsl #2
	vldr	s0, [r1]
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lqr_out
	vldr	s0, [r5, #8]
	vldr	s1, [r5, #12]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s0, s0
	vstr	s0, [r1]
	b	.Lqr_out
.Lqr_node:
	vldr	s2, [r4, #QS_PW]
	vcmp.f32	s2, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lqr_out		@ no 1 kHz value
	vldr	s0, [r4, #QS_PR]
	vdiv.f32	s0, s0, s2	@ s0 = ln |Z| at 1 kHz
	vldr	s1, [r4, #QS_PI]
	vdiv.f32	s1, s1, s2	@ s1 = its phase
	add	r1, r4, r7, lsl #2
	vstr	s1, [r1, #QS_PH]	@ fq_cols
	vsub.f32	s16, s16, s0
	vsub.f32	s17, s17, s1	@ y
	uxtb	r0, r6
	orr	r6, r0, r7, lsl #8	@ r6 = part << 8 | cell
	mov	r0, r6
	ldr	r1, =Q_ROWS
	ldr	r2, [r4, #QS_NR]
	movs	r3, #12
	bl	fq_find
	cbnz	r0, 5f
	ldr	r2, [r4, #QS_NR]
	cmp	r2, #Q_NROW
	bhs	.Lqr_out
	adds	r2, r2, #1
	str	r2, [r4, #QS_NR]
	mov	r0, r1
	movs	r2, #0
	strh	r6, [r0]
	strh	r2, [r0, #2]
	str	r2, [r0, #4]
	str	r2, [r0, #8]
5:	mov	r3, r0
	mov	r0, r5			@ w = 1 / (1 + noise^2 / sigma^2)
	bl	fit_nz
	vldr	s1, [r4, #QS_SIG2]
	vdiv.f32	s0, s0, s1
	vmov.f32	s1, #1.0
	vadd.f32	s0, s0, s1
	vdiv.f32	s0, s1, s0
	vcvt.u32.f32	s0, s0, #10	@ in 1/1024, at least 1
	vmov	r1, s0
	cmp	r1, #1
	it	lo
	movlo	r1, #1
	ldrh	r2, [r3, #2]
	add	r2, r2, r1
	cmp	r2, #0x10000
	bhs	.Lqr_out		@ 64 full points: enough
	strh	r2, [r3, #2]
	vmov	s2, r1
	vcvt.f32.u32	s2, s2, #10	@ s2 = w as counted
	vldr	s0, [r3, #4]
	vmla.f32	s0, s16, s2
	vstr	s0, [r3, #4]
	vldr	s0, [r3, #8]
	vmla.f32	s0, s17, s2
	vstr	s0, [r3, #8]
.Lqr_out:
	vpop	{s16, s17}
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fq_cols - after the scan: c5 / cell / K sets, the reference c5, the column maps, dq per
@   part; no row: the node keeps no terms (next node). Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fq_cols, %function
fq_cols:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17, s18, s19}
	ldr	r4, =FQ
	movs	r0, #0
	str	r0, [r4, #QS_ZM]
	str	r0, [r4, #QS_VM]
	str	r0, [r4, #QS_CM]
	add	r1, r4, #QS_CNT5
	str	r0, [r1]
	str	r0, [r1, #4]
	str	r0, [r1, #8]
	str	r0, [r1, #12]
	ldr	r5, [r4, #QS_NR]
	cmp	r5, #0
	beq	.Lqc_skip
	ldr	r6, =Q_ROWS
1:	ldrh	r0, [r6]		@ key part << 8 | cell
	and	r1, r0, #7		@ c5
	movs	r2, #1
	lsls	r2, r2, r1
	ldr	r3, [r4, #QS_VM]
	orrs	r3, r3, r2
	str	r3, [r4, #QS_VM]
	add	r3, r4, r1, lsl #1
	ldrh	r2, [r3, #QS_CNT5]
	adds	r2, r2, #1
	strh	r2, [r3, #QS_CNT5]
	ubfx	r1, r0, #3, #5		@ 8 c8 + c6
	movs	r2, #1
	lsls	r2, r2, r1
	ldr	r3, [r4, #QS_ZM]
	orrs	r3, r3, r2
	str	r3, [r4, #QS_ZM]
	lsrs	r1, r0, #8		@ part
	add	r3, r4, r1, lsl #2
	vldr	s0, [r3, #QS_R]
	ldr	r2, =OWN_GC + O_SIDE - O_GC
	ldr	r2, [r2, #SD_HOLD]
	cmp	r2, #0
	ite	eq
	ldreq	r2, =F_3K
	ldrne	r2, =F_200K
	vmov	s1, r2
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	2f			@ below 3 kOhm (last round: 200, their own C is known then): K = 0
	movs	r2, #1
	lsls	r2, r2, r1
	ldr	r3, [r4, #QS_CM]
	orrs	r3, r3, r2
	str	r3, [r4, #QS_CM]
2:	adds	r6, r6, #12
	subs	r5, r5, #1
	bne	1b
	movs	r0, #0			@ the reference: the c5 with most rows
	movs	r1, #0
	movs	r2, #0
3:	add	r3, r4, r2, lsl #1
	ldrh	r3, [r3, #QS_CNT5]
	cmp	r3, r1
	itt	hi
	movhi	r1, r3
	movhi	r0, r2
	adds	r2, r2, #1
	cmp	r2, #8
	blo	3b
	str	r0, [r4, #QS_REF]
	add	r1, r4, #QS_COLV	@ every map 0xFF (56 bytes)
	mvn	r2, #0
	movs	r3, #QS_PW - QS_COLV
4:	subs	r3, r3, #4
	str	r2, [r1, r3]
	bne	4b
	movs	r5, #0			@ n
	ldr	r6, [r4, #QS_VM]
	movs	r3, #0
5:	lsr	r2, r6, r3
	tst	r2, #1
	beq	6f
	cmp	r3, r0
	beq	6f
	add	r2, r4, r3
	strb	r5, [r2, #QS_COLV]
	adds	r5, r5, #1
6:	adds	r3, r3, #1
	cmp	r3, #8
	blo	5b
	ldr	r6, [r4, #QS_ZM]
	movs	r3, #0
7:	lsr	r2, r6, r3
	tst	r2, #1
	beq	8f
	add	r2, r4, r3
	strb	r5, [r2, #QS_COLI]
	adds	r5, r5, #1
8:	adds	r3, r3, #1
	cmp	r3, #32
	blo	7b
	ldr	r6, [r4, #QS_CM]
	ldr	r0, [r4, #QS_NODE]
	cmp	r0, #3			@ below 1 kHz a resistor has nothing of its own: K = 0
	it	lo
	movlo	r6, #0
	movs	r3, #0
9:	lsr	r2, r6, r3
	tst	r2, #1
	beq	11f
	cmp	r5, #Q_NMAX
	bhs	10f
	add	r2, r4, r3
	strb	r5, [r2, #QS_COLC]
	adds	r5, r5, #1
	b	11f
10:	movs	r2, #1			@ no room: no K
	lsls	r2, r2, r3
	bic	r6, r6, r2
11:	adds	r3, r3, #1
	cmp	r3, #16
	blo	9b
	str	r6, [r4, #QS_CM]
	str	r5, [r4, #QS_NIM]
	movs	r6, #0			@ dq per part with an R
12:	add	r7, r4, r6, lsl #2
	vldr	s16, [r7, #QS_R]
	vcmp.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	ble	13f
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =fq_hz
	ldr	r0, [r1, r0, lsl #2]
	vmov.f32	s0, s16
	bl	fq_lnq
	vmov.f32	s17, s0
	vmov.f32	s18, s1
	mov	r0, #1000
	vmov.f32	s0, s16
	bl	fq_lnq
	vsub.f32	s17, s17, s0
	vsub.f32	s18, s18, s1
	ldr	r0, [r4, #QS_NODE]
	cmp	r0, #3
	bhs	15f
	ldr	r1, =F_3K		@ below 1 kHz a part has no K; from 3 kOhm up its own phase at 1 kHz, the clips'
	vmov	s0, r1			@   taken out, is its C: it goes as f, so dq has it x (f / 1 kHz - 1)
	vcmp.f32	s16, s0
	vmrs	APSR_nzcv, fpscr
	blt	14f
	vldr	s0, [r7, #QS_PH]
	vsub.f32	s0, s0, s1
	ldr	r1, =fq_hz
	ldr	r0, [r1, r0, lsl #2]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	ldr	r1, =F_1K
	vmov	s2, r1
	vsub.f32	s1, s1, s2
	vdiv.f32	s1, s1, s2
	vmla.f32	s18, s0, s1
	b	14f
15:	ldr	r1, =F_3K		@ above: from 3 to 200 kOhm the turn by its C of the round before
	vmov	s0, r1
	vcmp.f32	s16, s0
	vmrs	APSR_nzcv, fpscr
	blt	14f
	ldr	r1, =F_200K
	vmov	s0, r1
	vcmp.f32	s16, s0
	vmrs	APSR_nzcv, fpscr
	bge	14f
	ldr	r1, =fq_hz
	ldr	r1, [r1, r0, lsl #2]
	mov	r0, r6
	bl	ne_own_turn		@ s0 = its turn t = -w R C
	vmov.f32	s1, #0.5	@ the size: |1 / (1 + j (b + x))| against |1 / (1 + j b)|, b = the sockets' (-s18), x = -t:
	vmul.f32	s1, s0, s1	@   -(b x + x^2 / 2), -0.11 % on 120 kOhm at 100 kHz
	vadd.f32	s1, s1, s18
	vmls.f32	s17, s0, s1
	vadd.f32	s18, s18, s0
14:	add	r7, r4, r6, lsl #3
	vstr	s17, [r7, #QS_DQ]
	vstr	s18, [r7, #QS_DQ + 4]
13:	adds	r6, r6, #1
	cmp	r6, #16
	blo	12b
	movs	r0, #0
	str	r0, [r4, #QS_IT]
	movs	r0, #2
	str	r0, [r4, #QS_SUB]
	b	.Lqc_out
.Lqc_skip:
	ldr	r0, [r4, #QS_NODE]
	adds	r0, r0, #1
	str	r0, [r4, #QS_NODE]
	bl	fq_node
.Lqc_out:
	vpop	{s16, s17, s18, s19}
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fq_lnq - r0 = frequency (Hz), s0 = R -> s0 / s1 = ln q, q = Zs / R + 1 / (1 + R Yo) from the
@   lead model at that frequency (own_fcal + co_lead, the middle entries, 0.3 V); no usable short, or Re q
@   <= 0: 0. Keeps r4..r11, s16..s31; changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fq_lnq, %function
fq_lnq:
	push	{r4, r5, r8, lr}
	vpush	{s22-s29}
	vmov.f32	s29, s0		@ R
	mov	r4, r0
	bl	clip_fq			@ the clips as eng_clips.c measured them, gain 0 (a row's own: clip_dz)
	cbnz	r0, .Lql_q
	mov	r0, r4
	bl	own_fcal		@ r0 / r1 = A / B, s0 = w, r2 = 1: an entry of its own, s3 = f made
	vmov.f32	s1, s3
	cbz	r2, 1f
	vmov	s1, r4
	vcvt.f32.u32	s1, s1		@ an entry of its own: its frequency
1:	ldr	r2, =F_LVL02
	bl	co_lead			@ s24 / s25 = Zs, r8 = 1: s26 / s27 = Yo
	cbz	r0, .Lql_zero
.Lql_q:
	vmov.f32	s2, #1.0	@ den = 1 + R Yo
	movs	r1, #0
	vmov	s3, r1
	cmp	r8, #0
	beq	2f
	vmla.f32	s2, s29, s26
	vmul.f32	s3, s29, s27
2:	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3
	vdiv.f32	s5, s2, s4	@ Re 1 / den
	vdiv.f32	s6, s3, s4	@ -Im 1 / den
	vdiv.f32	s0, s24, s29
	vadd.f32	s0, s0, s5	@ Re q
	vdiv.f32	s1, s25, s29
	vsub.f32	s1, s1, s6	@ Im q
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lql_zero
	bl	fq_cln
	b	.Lql_out
.Lql_zero:
	movs	r1, #0
	vmov	s0, r1
	vmov	s1, r1
.Lql_out:
	vpop	{s22-s29}
	pop	{r4, r5, r8, pc}

@ fq_cln - s0 = x > 0, s1 = y -> s0 = ln |x + j y|, s1 = arg (any y). Changes r0..r3, s0..s7.
	.thumb_func
	.type	fq_cln, %function
fq_cln:
	push	{r4, lr}
	vpush	{s16, s17}
	vmov.f32	s16, s0
	vmov.f32	s17, s1
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	bl	fit_ln
	vmov.f32	s1, #0.5
	vmul.f32	s0, s0, s1
	vdiv.f32	s1, s17, s16	@ t = y / x
	vmov.f32	s16, s0		@ the ln
	vabs.f32	s2, s1
	vmov.f32	s3, #1.0
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	bgt	1f
	vmov.f32	s0, s1
	bl	fit_atan
	b	2f
1:	vmov.f32	s17, s1
	vdiv.f32	s0, s3, s1	@ |t| > 1: sign pi / 2 - atan(1 / t)
	bl	fit_atan
	ldr	r0, =F_PI2
	vmov	s1, r0
	vcmp.f32	s17, #0
	vmrs	APSR_nzcv, fpscr
	it	lt
	vneglt.f32	s1, s1
	vsub.f32	s0, s1, s0
2:	vmov.f32	s1, s0
	vmov.f32	s0, s16
	vpop	{s16, s17}
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fq_solve - one solve (QS_IT: system bit 0) over the rows with the unknowns of now:
@   residual, Huber weight, row into R / z, solve, unknowns += the step; after the last round's
@   magnitude solve the masks, after its phase solve the masks again (common bits) and the node.
@   Keeps r4..r11, s16..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fq_solve, %function
fq_solve:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16-s27}
	ldr	r4, =FQ
	ldr	r5, =FIT_RAM
	ldr	r0, [r4, #QS_IT]
	and	r11, r0, #1		@ r11 = 0 magnitude, 1 phase
	ldr	r6, [r4, #QS_NIM]
	str	r6, [r5, #FT_N]
	adds	r1, r6, #1		@ R and z cleared
	mul	r1, r1, r6
	lsrs	r1, r1, #1
	ldr	r2, =PSRAM_BASE
	add	r3, r2, r1, lsl #2
	str	r3, [r5, #FT_ZP]
	add	r1, r1, r6
	movs	r3, #0
2:	str	r3, [r2], #4
	subs	r1, r1, #1
	bne	2b
	ldr	r7, =Q_ROWS
	ldr	r8, [r4, #QS_NR]
.Lqv_row:
	ldrh	r9, [r7]		@ key part << 8 | cell
	ldrh	r0, [r7, #2]
	vmov	s16, r0
	vcvt.f32.u32	s16, s16, #10	@ s16 = sum of the weights (stored in 1/1024)
	vldr	s0, [r7, #4]
	vldr	s1, [r7, #8]
	vdiv.f32	s17, s0, s16
	vdiv.f32	s18, s1, s16	@ mean y
	lsrs	r10, r9, #8		@ r10 = part
	add	r0, r4, r10, lsl #3
	vldr	s0, [r0, #QS_DQ]
	vldr	s1, [r0, #QS_DQ + 4]
	vsub.f32	s17, s17, s0
	vsub.f32	s18, s18, s1	@ y - dq
	add	r0, r4, r10, lsl #2
	vldr	s0, [r0, #QS_R]
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =fq_hz
	ldr	r0, [r1, r0, lsl #2]
	uxtb	r1, r9
	bl	ne_clip_dq		@ what the row's own Short and V gain differ from gain 0's (0 without)
	vsub.f32	s17, s17, s0
	vsub.f32	s18, s18, s1
	and	r0, r9, #7
	add	r0, r4, r0, lsl #2
	vldr	s0, [r0, #QS_VR]
	vldr	s1, [r0, #QS_VI]
	ubfx	r1, r9, #3, #5
	add	r1, r4, r1, lsl #2
	vldr	s2, [r1, #QS_IR]
	vldr	s3, [r1, #QS_II]
	vsub.f32	s0, s0, s2
	vsub.f32	s1, s1, s3
	vsub.f32	s17, s17, s0
	vsub.f32	s18, s18, s1	@ - (V - I)
	ldr	r2, [r4, #QS_CM]
	lsrs	r2, r2, r10
	tst	r2, #1
	beq	3f
	add	r0, r4, r10, lsl #2
	vldr	s0, [r0, #QS_KR]
	vsub.f32	s17, s17, s0
	vldr	s0, [r0, #QS_KI]
	vsub.f32	s18, s18, s0	@ - K: residual r = s17 + j s18
3:	vmov.f32	s26, s16	@ w = count
	ldr	r0, [r4, #QS_IT]
	cmp	r0, #2
	blo	4f			@ round 0: no Huber
	vmul.f32	s0, s17, s17
	vmla.f32	s0, s18, s18
	vmul.f32	s0, s0, s16
	vldr	s1, [r4, #QS_SIG2]
	vdiv.f32	s0, s0, s1	@ s^2 = |r|^2 count / sigma^2
	vmov.f32	s1, #9.0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	4f
	vsqrt.f32	s0, s0
	vmov.f32	s1, #3.0
	vdiv.f32	s1, s1, s0
	vmul.f32	s26, s26, s1	@ w k / s
4:	vsqrt.f32	s26, s26	@ s26 = sqrt w
	ldr	r0, [r5, #FT_N]
	add	r1, r5, #FT_X
	movs	r2, #0
5:	subs	r0, r0, #1
	str	r2, [r1, r0, lsl #2]
	bne	5b
	and	r0, r9, #7
	add	r0, r4, r0
	ldrb	r0, [r0, #QS_COLV]
	cmp	r0, #0xFF
	itt	ne
	addne	r0, r1, r0, lsl #2
	vstrne	s26, [r0]		@ V: +1
	ubfx	r0, r9, #3, #5
	add	r0, r4, r0
	ldrb	r0, [r0, #QS_COLI]
	add	r0, r1, r0, lsl #2
	vneg.f32	s0, s26
	vstr	s0, [r0]		@ I: -1
	add	r0, r4, r10
	ldrb	r0, [r0, #QS_COLC]
	cmp	r0, #0xFF
	beq	6f
	add	r0, r1, r0, lsl #2
	cmp	r11, #0
	bne	7f
	add	r1, r4, r10, lsl #2	@ (the size only from 200 kOhm on: below, a part keeps that of 1 kHz)
	vldr	s0, [r1, #QS_R]
	ldr	r1, =F_200K
	vmov	s1, r1
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	6f
7:	vstr	s26, [r0]		@ K: +1
6:
	cmp	r11, #0
	ite	eq
	vmuleq.f32	s0, s17, s26
	vmulne.f32	s0, s18, s26
	bl	fit_givens
	adds	r7, r7, #12
	subs	r8, r8, #1
	bne	.Lqv_row
	bl	fit_solve
	add	r0, r4, #QS_COLV	@ the step
	movs	r1, #8
	add	r2, r4, #QS_VR
	cmp	r11, #0
	beq	9f
	add	r2, r4, #QS_VI
9:	bl	fq_add
	add	r0, r4, #QS_COLI
	movs	r1, #32
	add	r2, r4, #QS_IR
	cmp	r11, #0
	beq	10f
	add	r2, r4, #QS_II
10:	bl	fq_add
	add	r0, r4, #QS_COLC
	movs	r1, #16
	cmp	r11, #0
	ite	eq
	addeq	r2, r4, #QS_KR
	addne	r2, r4, #QS_KI
	bl	fq_add
	ldr	r0, [r4, #QS_IT]
	cmp	r0, #2 * Q_ROUNDS - 2
	blo	13f
	mov	r0, r11
	bl	fq_mask
	cmp	r11, #0
	beq	13f
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =fq_hz
	ldr	r2, [r1, r0, lsl #2]
	ldr	r1, [r4, #QS_CM]
	add	r0, r4, #QS_KI
	bl	ne_own_c		@ the angles found (eng_path.c)
	bl	fq_store		@ the node is done
	b	14f
13:	ldr	r0, [r4, #QS_IT]
	adds	r0, r0, #1
	str	r0, [r4, #QS_IT]
14:	vpop	{s16-s27}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg

	.section .text.own.fqA,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
@ fq_add - r0 = column map (bytes, 0xFF none), r1 = entries, r2 = values (f32): each value with a
@   column += FT_B[column] (fit_solve: 0 when unidentified). Changes r0..r3, r12, s0, s1.
	.thumb_func
	.type	fq_add, %function
fq_add:
	ldr	r12, =FIT_RAM + FT_B
1:	ldrb	r3, [r0], #1
	cmp	r3, #0xFF
	beq	2f
	add	r3, r12, r3, lsl #2
	vldr	s0, [r3]
	vldr	s1, [r2]
	vadd.f32	s1, s1, s0
	vstr	s1, [r2]
2:	adds	r2, r2, #4
	subs	r1, r1, #1
	bne	1b
	bx	lr

	.ltorg
	.section .text.own.fq,"ax",%progbits

@ ----------------------------------------------------------------------------
@ fq_mask - r0 = system (0: the node's masks set, 1: and-ed): bit (c5, cell) when both columns are
@   identified (the reference c5: V = 0) and sigma^2 |R^-T (e_V - e_I)|^2 <= (1 %)^2. Keeps
@   r4..r11, s16..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fq_mask, %function
fq_mask:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16, s17}
	ldr	r4, =FQ
	ldr	r5, =FIT_RAM
	mov	r11, r0
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =Q_BODY
	movw	r2, #FN_SIZE
	mla	r10, r0, r2, r1
	add	r10, r10, #FN_MASK	@ r10 = mask[0]
	ldr	r1, =F_SE2
	vmov	s0, r1
	vldr	s1, [r4, #QS_SIG2]
	vdiv.f32	s16, s0, s1	@ s16 = the limit of |u|^2
	ldr	r6, [r5, #FT_N]
	movs	r7, #0			@ r7 = c5
.Lqm_c5:
	movs	r9, #0			@ r9 = bits
	ldr	r0, [r4, #QS_VM]
	lsrs	r0, r0, r7
	tst	r0, #1
	beq	.Lqm_put
	movs	r8, #0			@ r8 = cell
.Lqm_cell:
	ldr	r0, [r4, #QS_ZM]
	lsrs	r0, r0, r8
	tst	r0, #1
	beq	.Lqm_nc
	add	r1, r5, #FT_X		@ e = e_V - e_I
	movs	r2, #0
	mov	r0, r6
1:	subs	r0, r0, #1
	str	r2, [r1, r0, lsl #2]
	bne	1b
	add	r0, r4, r8
	ldrb	r0, [r0, #QS_COLI]
	add	r2, r5, #FT_OK
	ldrb	r3, [r2, r0]
	cmp	r3, #0
	beq	.Lqm_nc			@ I unidentified
	add	r3, r1, r0, lsl #2
	vmov.f32	s0, #-1.0
	vstr	s0, [r3]
	add	r0, r4, r7
	ldrb	r0, [r0, #QS_COLV]
	cmp	r0, #0xFF
	beq	2f			@ the reference: V = 0 exactly
	ldrb	r3, [r2, r0]
	cmp	r3, #0
	beq	.Lqm_nc
	add	r3, r1, r0, lsl #2
	vmov.f32	s0, #1.0
	vstr	s0, [r3]
2:	bl	fq_fwd			@ s0 = |u|^2
	vcmp.f32	s0, s16
	vmrs	APSR_nzcv, fpscr
	bhi	.Lqm_nc			@ se above 1 % (or not ordered)
	movs	r0, #1
	lsls	r0, r0, r8
	orrs	r9, r9, r0
.Lqm_nc:
	adds	r8, r8, #1
	cmp	r8, #32
	blo	.Lqm_cell
.Lqm_put:
	cmp	r11, #0
	beq	3f
	ldr	r0, [r10, r7, lsl #2]
	ands	r9, r9, r0
3:	str	r9, [r10, r7, lsl #2]
	adds	r7, r7, #1
	cmp	r7, #8
	blo	.Lqm_c5
	vpop	{s16, s17}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ fq_fwd - FT_X = e -> s0 = |u|^2, R^T u = e over the identified columns (FT_OK, R_ii != 0; the
@   others u = 0; e not in the row space, so not known from the rows: infinity), row by row of the packed R (e is used up). Changes r0..r3, r12, s0..s4.
	.thumb_func
	.type	fq_fwd, %function
fq_fwd:
	push	{r4, r5, r6, r7, lr}
	ldr	r4, =FIT_RAM
	ldr	r5, [r4, #FT_N]
	add	r6, r4, #FT_X
	add	r7, r4, #FT_OK
	ldr	r2, =PSRAM_BASE		@ row i from (i, i)
	movs	r1, #0
	vmov	s0, r1			@ |u|^2
.Lfw_i:
	cmp	r1, r5
	bhs	.Lfw_out
	add	r3, r6, r1, lsl #2
	vldr	s2, [r3]
	ldrb	r0, [r7, r1]
	cbz	r0, 3f
	vldr	s1, [r2]
	vcmp.f32	s1, #0
	vmrs	APSR_nzcv, fpscr
	beq	3f
	vdiv.f32	s2, s2, s1	@ u_i
	vmla.f32	s0, s2, s2
	sub	r0, r5, r1
	subs	r0, r0, #1
	beq	2f
	add	r12, r2, #4
1:	adds	r3, r3, #4		@ e_j -= R(i, j) u_i
	vldr	s3, [r12]
	vldr	s4, [r3]
	vmls.f32	s4, s3, s2
	vstr	s4, [r3]
	adds	r12, r12, #4
	subs	r0, r0, #1
	bne	1b
2:	sub	r0, r5, r1
	add	r2, r2, r0, lsl #2
	adds	r1, r1, #1
	b	.Lfw_i
3:	vabs.f32	s2, s2		@ a free column: e must not depend on it
	ldr	r0, =F_FREE
	vmov	s3, r0
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	blt	2b
	ldr	r0, =0x7F800000		@ it does: known only together with others (2.2M alone at 100 kHz)
	vmov	s0, r0
.Lfw_out:
	pop	{r4, r5, r6, r7, pc}

	.ltorg

	.section .text.own.fqS,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
@ fq_store - the node's V / I from the unknowns (a value of 4 or more, or not finite: 0 and the
@   node's masks 0), then the next node. Keeps r4..r11.
	.thumb_func
	.type	fq_store, %function
fq_store:
	push	{r4, r5, r6, lr}
	ldr	r4, =FQ
	ldr	r0, [r4, #QS_NODE]
	ldr	r1, =Q_BODY
	movw	r2, #FN_SIZE
	mla	r5, r0, r2, r1
	add	r0, r5, #FN_V
	add	r1, r4, #QS_VR
	movs	r2, #8
	bl	fq_pair
	mov	r6, r0
	add	r0, r5, #FN_I
	add	r1, r4, #QS_IR
	movs	r2, #32
	bl	fq_pair
	orrs	r6, r6, r0
	beq	2f
	add	r0, r5, #FN_MASK
	movs	r1, #0
	movs	r2, #8
1:	str	r1, [r0], #4
	subs	r2, r2, #1
	bne	1b
2:	ldr	r0, [r4, #QS_NODE]
	adds	r0, r0, #1
	str	r0, [r4, #QS_NODE]
	bl	fq_node
	pop	{r4, r5, r6, pc}

	.ltorg

	.section .text.own.fqP,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
@ fq_pair - r0 = (re, im) pairs out, r1 = re values (the im values follow, r2 x 4 bytes on), r2 =
@   count -> r0 = 1 when a value was 4 or more (or not finite: written as 0). Changes r1..r3, r12.
	.thumb_func
	.type	fq_pair, %function
fq_pair:
	push	{r4, r5, r6, lr}
	movs	r12, #0
	add	r3, r1, r2, lsl #2
	ldr	r5, =0x40800000		@ 4.0 (fcal.s FC_ABSMAX)
1:	ldr	r4, [r1], #4
	bic	r6, r4, #0x80000000
	cmp	r6, r5
	itt	hs
	movhs	r4, #0
	movhs	r12, #1
	str	r4, [r0], #4
	ldr	r4, [r3], #4
	bic	r6, r4, #0x80000000
	cmp	r6, r5
	itt	hs
	movhs	r4, #0
	movhs	r12, #1
	str	r4, [r0], #4
	subs	r2, r2, #1
	bne	1b
	mov	r0, r12
	pop	{r4, r5, r6, pc}

	.ltorg

	.section .text.own.fq,"ax",%progbits

@ ----------------------------------------------------------------------------
@ The offset fit (B5 part B): the B4 offset pass gives per part, at 100 Hz / 1k / 10k / 100k, the
@ auto cells at 0.2, 0.1 and 0.35 V with the offset on (fi 11..14), off, on again. An on point opens a
@ pair (frequency, cell, drive); an off point of that key after it is its partner (the sweep's
@ earlier off points find no pair). Per pair y = mean ln z_on - ln z_off (failed: |y| > 0.05),
@ summed into the row (c5, c8, frequency): the model O = Vo[c5] + Io[c8], each a + b f / 100 kHz,
@ is linear: one solve per part (re, im), fixed columns Vo a [8], Vo b [8], Io a [4], Io b [4], the
@ c5 with most pairs pinned 0. c8 3 is not in the sum but a table over c6 for c5 2, 3 and 1 (fq_ofill,
@ own.inc "OFS3"; 1.02.80). A pair whose two on points differ by > 0.1 % is left out.
@ Weak rows (1.02.78), because the parts below 100k clip at 100 kHz with the offset (b would be the noise
@ of the low frequencies x 10..100): slopes 0, firmly for ln |Z| (measured over USB 2026-12-20: flat to
@ 100 kHz; the phase grows with f), and Io of c8 0 = c8 1 = c8 2 (c8 0 shares no c5 with the others:
@ only its sums with its own c5 are measured). Trailer bits: identified a columns in both parts
@ (the reference c5: it has pairs); a term of 0.5 or more: no bits.
@ ----------------------------------------------------------------------------

@ fq_orec - r0 = record (fit_chunk): offset-on points open / add to their pair, off points close
@   it; a new part first flushes the pairs of the last. Keeps r4..r11.
	.p2align 2
	.thumb_func
	.type	fq_orec, %function
fq_orec:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{s16, s17}
	bl	fq_head
	beq	.Lqo_out
	ldr	r0, [r4, #QS_PART]
	cmp	r0, r7
	beq	1f
	bl	fq_oflush
	str	r7, [r4, #QS_PART]
1:	ubfx	r1, r6, #16, #8		@ fi
	movs	r8, #1			@ r8 = 1 on
	sub	r0, r1, #11
	cmp	r0, #4
	blo	2f			@ fi 11..14: on, k = fi - 11
	movs	r8, #0
	movs	r0, #0
	cmp	r1, #0
	beq	2f			@ fi 0: off, k 0
	sub	r0, r1, #1
	sub	r2, r1, #2
	cmp	r2, #3
	bhs	.Lqo_out		@ fi 2..4: off, k 1..3; others no pair
2:	uxtb	r1, r6
	ubfx	r2, r6, #24, #4		@ ladder
	orr	r1, r1, r2, lsl #8
	orr	r6, r1, r0, lsl #12	@ r6 = k << 12 | ladder << 8 | cell
	vldr	s0, [r5, #8]
	vldr	s1, [r5, #12]
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lqo_out
	vabs.f32	s2, s1
	vadd.f32	s0, s0, s0
	vcmp.f32	s2, s0
	vmrs	APSR_nzcv, fpscr
	bgt	.Lqo_out		@ |im| > 2 re (2.2M at 100 kHz: 1.1)
	mov	r0, r5
	bl	fit_ymag
	vmov.f32	s16, s0
	mov	r0, r5
	bl	fit_yph
	vmov.f32	s17, s0
	mov	r0, r6
	ldr	r1, =Q_ROWS
	ldr	r2, [r4, #QS_NT]
	movs	r3, #20
	bl	fq_find
	cmp	r8, #0
	beq	.Lqo_off
	cbnz	r0, 3f
	ldr	r2, [r4, #QS_NT]
	cmp	r2, #Q_OMAX
	bhs	.Lqo_out
	adds	r2, r2, #1
	str	r2, [r4, #QS_NT]
	mov	r0, r1
	movs	r2, #0
	strh	r6, [r0]
	strh	r2, [r0, #2]		@ no on point, no off point
	str	r2, [r0, #4]
	str	r2, [r0, #8]
3:	ldrb	r2, [r0, #2]
	cmp	r2, #255
	beq	.Lqo_out
	cbz	r2, 4f
	vmov	s1, r2			@ against the on points before it
	vcvt.f32.u32	s1, s1
	vldr	s0, [r0, #4]
	vdiv.f32	s0, s0, s1
	vsub.f32	s0, s16, s0
	vabs.f32	s0, s0
	ldr	r3, =F_OREP
	vmov	s1, r3
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	4f
	movs	r3, #0
	strb	r3, [r0, #3]		@ no pair
4:	adds	r2, r2, #1
	strb	r2, [r0, #2]
	vldr	s0, [r0, #4]
	vadd.f32	s0, s0, s16
	vstr	s0, [r0, #4]
	vldr	s0, [r0, #8]
	vadd.f32	s0, s0, s17
	vstr	s0, [r0, #8]
	b	.Lqo_out
.Lqo_off:
	cbz	r0, .Lqo_out		@ no on point before it
	vstr	s16, [r0, #12]
	vstr	s17, [r0, #16]
	mov	r3, r0
	mov	r0, r5
	bl	fit_wt			@ the pair's weight, 1..255 (0: no off point)
	movs	r1, #255
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1
	vcvtr.u32.f32	s0, s0
	vmov	r2, s0
	cmp	r2, #1
	it	lo
	movlo	r2, #1
	strb	r2, [r3, #3]
.Lqo_out:
	vpop	{s16, s17}
	pop	{r4, r5, r6, r7, r8, pc}

@ fq_oflush - the part's pairs with both sides into the offset rows; no pair left. Keeps r4..r11.
	.thumb_func
	.type	fq_oflush, %function
fq_oflush:
	push	{r4, r5, r6, lr}
	ldr	r4, =FQ
	ldr	r5, [r4, #QS_NT]
	ldr	r6, =Q_ROWS
	ldr	r0, =F_OGATE
	vmov	s3, r0
.Lof_next:
	cmp	r5, #0
	beq	.Lof_out
	ldrb	r0, [r6, #2]
	ldrb	r1, [r6, #3]
	cmp	r0, #0
	it	ne
	cmpne	r1, #0
	beq	.Lof_skip		@ no on point or no off point
	vmov	s2, r0
	vcvt.f32.u32	s2, s2
	vldr	s0, [r6, #4]
	vdiv.f32	s0, s0, s2
	vldr	s1, [r6, #12]
	vsub.f32	s0, s0, s1	@ y re
	vldr	s1, [r6, #8]
	vdiv.f32	s1, s1, s2
	vldr	s2, [r6, #16]
	vsub.f32	s1, s1, s2	@ y im
	vabs.f32	s2, s0
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	bhi	.Lof_skip		@ beyond the gate or not ordered
	vabs.f32	s2, s1
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	bhi	.Lof_skip
	ldrh	r0, [r6]
	and	r1, r0, #7		@ c5
	ubfx	r2, r0, #6, #2		@ c8
	orr	r1, r1, r2, lsl #3
	lsrs	r3, r0, #12		@ k
	orr	r1, r1, r3, lsl #5	@ the row k << 5 | c8 << 3 | c5
	cmp	r2, #3
	bne	1f
	and	r1, r0, #7		@ c8 3: the table's row, 100 Hz with 1 kHz
	sub	r12, r1, #1
	cmp	r12, #2
	bhi	.Lof_skip		@ c5 1..3 only
	cmp	r1, #1
	it	eq
	moveq	r1, #4			@ c5 1: the third row
	subs	r1, r1, #2
	add	r1, r1, r1, lsl #1	@ 3 x row
	cmp	r3, #0
	it	ne
	subne	r3, r3, #1
	add	r1, r1, r3
	ubfx	r0, r0, #3, #3
	orr	r1, r0, r1, lsl #3
	adds	r1, r1, #128		@ Q_OT3
1:	add	r1, r1, r1, lsl #1
	ldr	r0, =Q_OAGG
	add	r1, r0, r1, lsl #2
	ldrb	r2, [r6, #3]		@ its weight
	ldr	r0, [r1]
	adds	r0, r0, r2
	str	r0, [r1]
	vmov	s4, r2
	vcvt.f32.u32	s4, s4
	vldr	s2, [r1, #4]
	vmla.f32	s2, s0, s4
	vstr	s2, [r1, #4]
	vldr	s2, [r1, #8]
	vmla.f32	s2, s1, s4
	vstr	s2, [r1, #8]
.Lof_skip:
	adds	r6, r6, #20
	subs	r5, r5, #1
	b	.Lof_next
.Lof_out:
	movs	r0, #0
	str	r0, [r4, #QS_NT]
	pop	{r4, r5, r6, pc}

@ fq_ocols - after the scan: the reference c5 (most pairs); none at all: no trailer, the write.
@   Keeps r4..r11.
	.thumb_func
	.type	fq_ocols, %function
fq_ocols:
	push	{r4, lr}
	ldr	r4, =FQ
	add	r1, r4, #QS_CNT5
	movs	r0, #0
	str	r0, [r1]
	str	r0, [r1, #4]
	str	r0, [r1, #8]
	str	r0, [r1, #12]
	ldr	r2, =Q_OAGG
	movs	r3, #0			@ row
1:	ldr	r0, [r2], #12
	and	r12, r3, #7
	add	r12, r1, r12, lsl #1
	ldrh	r1, [r12]
	adds	r0, r0, #15		@ in 1/16 full pairs (16 bits hold them), at least 1 with a pair
	add	r1, r1, r0, lsr #4
	strh	r1, [r12]
	add	r1, r4, #QS_CNT5
	adds	r3, r3, #1
	cmp	r3, #128
	blo	1b
	movs	r0, #0			@ the reference
	movs	r2, #0			@ its count
	movs	r3, #0
2:	ldrh	r12, [r1, r3, lsl #1]
	cmp	r12, r2
	itt	hi
	movhi	r2, r12
	movhi	r0, r3
	adds	r3, r3, #1
	cmp	r3, #8
	blo	2b
	str	r0, [r4, #QS_REF]
	movs	r0, #0
	str	r0, [r4, #QS_IT]
	cmp	r2, #0
	ite	eq
	moveq	r0, #3			@ no pair: the record without the offset trailer
	movne	r0, #5
	str	r0, [r4, #QS_SUB]
	pop	{r4, pc}

@ fq_osolve - one part (QS_IT 0 re, 1 im) of the offset fit: rows, solve, the trailer's values
@   and bits; after the im part the check, "OFS3", then the write. Keeps r4..r11, s16..s31.
	.thumb_func
	.type	fq_osolve, %function
fq_osolve:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16, s17}
	ldr	r4, =FQ
	ldr	r5, =FIT_RAM
	ldr	r11, [r4, #QS_IT]
	movs	r6, #24
	str	r6, [r5, #FT_N]
	ldr	r2, =PSRAM_BASE		@ R (300 words) and z (24) cleared
	add	r3, r2, #300 * 4
	str	r3, [r5, #FT_ZP]
	movw	r1, #324
	movs	r3, #0
1:	str	r3, [r2], #4
	subs	r1, r1, #1
	bne	1b
	ldr	r7, =Q_OAGG
	ldr	r9, [r4, #QS_REF]
	movs	r8, #0			@ row
.Los_row:
	ldr	r0, [r7]
	cmp	r0, #0
	beq	.Los_next
	vmov	s16, r0
	vcvt.f32.u32	s16, s16
	add	r1, r7, r11, lsl #2
	vldr	s17, [r1, #4]
	vdiv.f32	s17, s17, s16	@ mean y (re or im)
	vsqrt.f32	s16, s16	@ sqrt w
	bl	fq_ox
	lsrs	r0, r8, #5
	ldr	r2, =fq_ofk
	add	r2, r2, r0, lsl #2
	vldr	s0, [r2]
	vmul.f32	s0, s0, s16	@ sqrt w f / 100 kHz
	and	r0, r8, #7		@ c5
	cmp	r0, r9
	beq	3f			@ the reference: Vo 0
	add	r2, r1, r0, lsl #2
	vstr	s16, [r2]
	vstr	s0, [r2, #32]
3:	ubfx	r0, r8, #3, #2		@ c8
	add	r2, r1, r0, lsl #2
	vstr	s16, [r2, #64]
	vstr	s0, [r2, #80]
	vmul.f32	s0, s17, s16
	bl	fit_givens
.Los_next:
	adds	r7, r7, #12
	adds	r8, r8, #1
	cmp	r8, #128
	blo	.Los_row
	movs	r8, #8			@ the weak rows: the slopes (Vo b 8..15, Io b 20..23) 0
2:	bl	fq_ox
	ldr	r0, =F_OSRE
	cmp	r11, #0
	it	ne
	ldrne	r0, =F_OSIM
	str	r0, [r1, r8, lsl #2]
	bl	fq_ogv
	adds	r8, r8, #1
	cmp	r8, #16
	it	eq
	moveq	r8, #20
	cmp	r8, #24
	blo	2b
	movs	r8, #16			@ and c8 0 = 1 = 2: Io a 16..18, b 20..22
8:	bl	fq_ox
	ldr	r0, =F_OTIE
	add	r2, r1, r8, lsl #2
	str	r0, [r2]
	eor	r0, r0, #0x80000000
	str	r0, [r2, #4]
	bl	fq_ogv
	adds	r8, r8, #1
	cmp	r8, #18
	it	eq
	moveq	r8, #20
	cmp	r8, #22
	blo	8b
	bl	fit_solve
	ldr	r6, =Q_BODY + Q_BODYLEN	@ r6 = the trailer
	add	r7, r5, #FT_B
	add	r8, r5, #FT_OK
	movs	r10, #0			@ bits
	movs	r3, #0			@ c5
4:	add	r1, r6, r3, lsl #4
	add	r1, r1, r11, lsl #2
	ldr	r0, [r7, r3, lsl #2]
	str	r0, [r1, #OF_VO]	@ a
	add	r2, r3, #8
	ldr	r0, [r7, r2, lsl #2]
	str	r0, [r1, #OF_VO + 8]	@ b
	ldrb	r0, [r8, r3]
	cmp	r3, r9
	it	eq
	moveq	r0, #1			@ the reference has pairs
	lsls	r0, r0, r3
	orr	r10, r10, r0
	adds	r3, r3, #1
	cmp	r3, #8
	blo	4b
	movs	r3, #0			@ c8
5:	add	r1, r6, r3, lsl #4
	add	r1, r1, r11, lsl #2
	add	r2, r3, #16
	ldr	r0, [r7, r2, lsl #2]
	str	r0, [r1, #OF_IO]
	add	r2, r3, #20
	ldr	r0, [r7, r2, lsl #2]
	str	r0, [r1, #OF_IO + 8]
	add	r2, r3, #16
	ldrb	r0, [r8, r2]
	add	r2, r3, #8
	lsls	r0, r0, r2
	orr	r10, r10, r0
	adds	r3, r3, #1
	cmp	r3, #4
	blo	5b
	cmp	r11, #0
	bne	6f
	str	r10, [r6, #OF_MASK]
	movs	r0, #1
	str	r0, [r4, #QS_IT]
	b	.Los_out
6:	ldr	r0, [r6, #OF_MASK]
	and	r10, r10, r0
	add	r1, r6, #OF_VO		@ every term below 0.5, else no bits
	movs	r2, #48
	ldr	r3, =F_OLIM
7:	ldr	r0, [r1], #4
	bic	r0, r0, #0x80000000
	cmp	r0, r3
	it	hs
	movhs	r10, #0
	subs	r2, r2, #1
	bne	7b
	add	r0, r6, #OF_T3
	bl	fq_ofill
	orr	r10, r10, r0
	str	r10, [r6, #OF_MASK]
	ldr	r0, =OF_MAGIC + 2 * OF_MAGICD
	str	r0, [r6]
	movs	r0, #3
	str	r0, [r4, #QS_SUB]
.Los_out:
	vpop	{s16, s17}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ fq_ox - r5 = FIT_RAM -> r1 = FT_X, its 24 columns 0. Changes r2, r3.
	.thumb_func
	.type	fq_ox, %function
fq_ox:
	add	r1, r5, #FT_X
	movs	r2, #0
	movs	r3, #24
1:	subs	r3, r3, #1
	str	r2, [r1, r3, lsl #2]
	bne	1b
	bx	lr

@ fq_ogv - the row in FT_X with y = 0 into the solve (fit_givens).
	.thumb_func
	.type	fq_ogv, %function
fq_ogv:
	movs	r0, #0
	vmov	s0, r0
	b	fit_givens

	.ltorg

	.section .rodata.own.fq,"a",%progbits
	.p2align 2
fq_ofk:						@ f / 100 kHz of the offset frequencies
	.float	0.001, 0.01, 0.1, 1.0

	.section .text.own.fq,"ax",%progbits

@ fq_ofill - r0 = the c8 3 table of the trailer: from Q_OT3, per c5 and frequency over c6 the measured
@   values, linear between them, the nearest one outside -> r0 = its mask bits (12..14; a row needs a
@   value at each frequency). Changes r1..r3, r12, s0..s5.
	.p2align 2
	.thumb_func
	.type	fq_ofill, %function
fq_ofill:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	mov	r4, r0			@ r4 = out
	ldr	r5, =Q_OT3		@ r5 = 8 rows
	movs	r6, #0			@ r6 = 3 x row + frequency
	mov	r7, #7 << 12		@ r7 = bits
.Lfl_set:
	mvn	r8, #0			@ r8 = the last measured c6
	movs	r9, #0			@ r9 = c6
.Lfl_c6:
	mov	r0, r9
	bl	fq_oval
	beq	1f
	mov	r8, r9
	b	.Lfl_put
1:	add	r10, r9, #1		@ r10 = the next measured one
2:	cmp	r10, #8
	bhs	3f
	mov	r0, r10
	bl	fq_oval
	bne	4f
	add	r10, r10, #1
	b	2b
3:	mov	r0, r8
	cmp	r8, #0
	blt	.Lfl_none
	bl	fq_oval			@ none above: the last
	b	.Lfl_put
4:	cmp	r8, #0
	blt	.Lfl_put		@ none below: the next
	vmov.f32	s4, s0
	vmov.f32	s5, s1
	mov	r0, r8
	bl	fq_oval
	sub	r0, r9, r8
	vmov	s2, r0
	sub	r0, r10, r8
	vmov	s3, r0
	vcvt.f32.s32	s2, s2
	vcvt.f32.s32	s3, s3
	vdiv.f32	s2, s2, s3
	vsub.f32	s4, s4, s0
	vsub.f32	s5, s5, s1
	vmla.f32	s0, s4, s2
	vmla.f32	s1, s5, s2
.Lfl_put:
	ldr	r0, =0x48F42400		@ 5e5: units of 2e-6 (fcal.s)
	vmov	s2, r0
	vmul.f32	s0, s0, s2
	vmul.f32	s1, s1, s2
	vcvtr.s32.f32	s0, s0
	vcvtr.s32.f32	s1, s1
	vmov	r0, s0
	strh	r0, [r4], #2
	vmov	r0, s1
	strh	r0, [r4], #2
	add	r9, r9, #1
	cmp	r9, #8
	blo	.Lfl_c6
	b	.Lfl_next
.Lfl_none:
	adds	r4, r4, #32
	movs	r0, #3
	udiv	r0, r6, r0		@ the row
	mov	r1, #1 << 12
	lsls	r1, r1, r0
	bics	r7, r7, r1
.Lfl_next:
	adds	r5, r5, #96
	adds	r6, r6, #1
	cmp	r6, #9
	blo	.Lfl_set
	mov	r0, r7
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

@ fq_oval - r0 = c6 of the 8 rows at r5 -> s0 / s1 = its mean, Z clear; Z set: not measured.
@   Changes r0, r1, s2.
	.thumb_func
	.type	fq_oval, %function
fq_oval:
	add	r1, r0, r0, lsl #1
	add	r1, r5, r1, lsl #2
	ldr	r0, [r1]
	cmp	r0, #0
	beq	1f
	vmov	s2, r0
	vcvt.f32.u32	s2, s2
	vldr	s0, [r1, #4]
	vdiv.f32	s0, s0, s2
	vldr	s1, [r1, #8]
	vdiv.f32	s1, s1, s2
1:	bx	lr

	.ltorg

@ fq_lnl - r0 = frequency (Hz), r1 = record -> s0 / s1 = ln L of the point (eng_cal.c gc_lnl at its
@   cell and amplitudes A_V / A_I = the record's halfwords / 16): ln z + ln L is the reading with
@   the id-6 level curve applied, as gc_gain applies it. Changes r0..r3, r12, s0..s3, s12..s15.
	.thumb_func
	.type	fq_lnl, %function
fq_lnl:
	push	{r4, lr}
	ldrb	r2, [r1]		@ c5 | (8 c8 + c6) << 3
	and	r3, r2, #7
	ubfx	r12, r2, #3, #3
	orr	r3, r3, r12, lsl #8
	lsrs	r2, r2, #6
	orr	r4, r3, r2, lsl #16	@ c5 | c6 << 8 | c8 << 16
	ldrh	r2, [r1, #4]
	vmov	s0, r2
	vcvt.f32.u16	s0, s0, #4	@ A_V
	ldrh	r2, [r1, #6]
	vmov	s1, r2
	vcvt.f32.u16	s1, s1, #4	@ A_I
	mov	r1, r4
	bl	gc_lnl
	pop	{r4, pc}
