@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ fcal.s - the frequency terms (full coverage P2 "apply"): per cell, how much the reading at a
@ frequency f differs from the reading at 1 kHz, computed on the PC from logged resistor runs
@ (lyrc802's tools/ppm/cal_terms.py --bin) and written over USB (FCAL_WRITE) into the 2 free
@ pages 0x08067000..0x08067FFF. ocal_gain uses them at every frequency but 1 kHz:
@ F = F_1k exp(-T(f)), F_1k the cell's 1 kHz gain (GAIN + id 6 at the window's amplitudes), T
@ interpolated between the two nearest nodes in log f (below the first / above the last node:
@ that node's term). A cell without a term, or without the 1 kHz gain, keeps the path of before.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Record (own.inc FCAL_*, FH_*, FN_*): header magic "FCT1" (programmed last, so a write that
@ stops early leaves no record), body length, body CRC-32, N; then N nodes of FN_SIZE bytes,
@ f ascending: f (Hz), V[c5] (re, im) x 8, I[8 c8 + c6] (re, im) x 32, mask[c5] x 8 (bit
@ 8 c8 + c6). T = V[c5] - I[8 c8 + c6] (ln of the reading's factor, re = magnitude, im = phase
@ in rad). The 1 kHz node is in the record too (all zero, every bit set), so the interpolation
@ passes through 1 kHz.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

	.equ	FC_CHUNK,	500		@ chunk bytes at most (a multiple of 4)
	.equ	FC_ABSMAX,	0x40800000	@ 4.0f: every V / I value below it in magnitude
	.equ	FC_FMIN,	20

	.section .text.own.fcal,"ax",%progbits

@ ----------------------------------------------------------------------------
@ fcal_term - r0 = c5 (0..7), r1 = 8 c8 + c6 (0..31) -> r0 = 1 and s0 / s1 = T at the set
@   frequency (V_FREQ) for that cell, or r0 = 0 (no record, or a node needed has no term for
@   the cell). On a node, below the first or above the last: that node alone. Between nodes A
@   and B: T = T_A + w (T_B - T_A), w = log2 (f / f_A) / log2 (f_B / f_A) (meas_log2), clamped
@   to 0..1; both nodes must have the cell. New engine: the angle with w = (f - f_A) / (f_B - f_A):
@   the amplifiers' and the sampling's delays make it grow evenly with f. Changes r1..r3, r12, s0..s3, s8.
@ ----------------------------------------------------------------------------
	.global	fcal_term
	.thumb_func
	.type	fcal_term, %function
fcal_term:
	.ifdef NEWENG
	ldr	r2, =V_FREQ
	ldr	r2, [r2]
	.global	fcal_term_f
	.thumb_func
	.type	fcal_term_f, %function
fcal_term_f:				@ the same, r2 = the frequency
	.endif
	push	{r4, r5, r6, r7, r8, lr}
	mov	r6, r0			@ r6 = c5
	mov	r7, r1			@ r7 = 8 c8 + c6
	ldr	r4, =FCAL_BASE
	ldr	r0, [r4]
	ldr	r1, =FCAL_MAGIC
	cmp	r0, r1
	bne	.Lft_no
	ldr	r5, [r4, #FH_N]		@ r5 = N
	subs	r0, r5, #1
	cmp	r0, #FN_MAX
	bhs	.Lft_no			@ N 0 or above FN_MAX
	adds	r4, r4, #FH_SIZE	@ r4 = node 0
	.ifdef NEWENG
	mov	r8, r2
	.else
	ldr	r8, =V_FREQ
	ldr	r8, [r8]		@ r8 = f
	.endif
	mov	r0, r4
	ldr	r1, [r4, #FN_F]
	cmp	r8, r1
	bls	.Lft_one		@ at or below the first node: its term
	movs	r3, #1
.Lft_find:
	cmp	r3, r5
	bhs	.Lft_top
	movw	r12, #FN_SIZE
	mla	r0, r3, r12, r4		@ r0 = node r3
	ldr	r1, [r0, #FN_F]
	cmp	r8, r1
	beq	.Lft_one		@ on a node: its term
	blo	.Lft_pair		@ between node r3 - 1 and node r3
	adds	r3, r3, #1
	b	.Lft_find
.Lft_top:
	movw	r12, #FN_SIZE
	subs	r0, r5, #1
	mla	r0, r0, r12, r4		@ above the last node: its term
.Lft_one:
	bl	fc_node
	pop	{r4, r5, r6, r7, r8, pc}
.Lft_pair:
	mov	r4, r0			@ r4 = node B
	subw	r5, r0, #FN_SIZE	@ r5 = node A
	ldr	r0, [r5, #FN_F]
	ldr	r1, [r4, #FN_F]
	vmov	s3, r8
	vcvt.f32.u32	s3, s3
	bl	meas_logw
	vmov	r8, s0			@ r8 = w
	.ifdef NEWENG
	ldr	r0, [r5, #FN_F]
	ldr	r1, [r4, #FN_F]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vmov	s2, r1
	vcvt.f32.u32	s2, s2
	vsub.f32	s3, s3, s1
	vsub.f32	s2, s2, s1
	vdiv.f32	s3, s3, s2
	vmov	r2, s3			@ r2 = the angle's w (fc_node keeps it)
	.endif
	mov	r0, r4
	bl	fc_node			@ T_B (keeps r3, r12)
	cbz	r0, .Lft_out
	vmov	r3, s0
	vmov	r12, s1
	mov	r0, r5
	bl	fc_node			@ T_A
	cbz	r0, .Lft_out
	vmov	s2, r3
	vmov	s3, r12
	vmov	s8, r8
	vsub.f32	s2, s2, s0
	vsub.f32	s3, s3, s1
	vmla.f32	s0, s8, s2	@ T = T_A + w (T_B - T_A)
	.ifdef NEWENG
	vmov	s8, r2
	.endif
	vmla.f32	s1, s8, s3
.Lft_out:
	pop	{r4, r5, r6, r7, r8, pc}
.Lft_no:
	movs	r0, #0
	pop	{r4, r5, r6, r7, r8, pc}

@ fc_node - r0 = node, r6 = c5, r7 = 8 c8 + c6 -> r0 = 1 and s0 / s1 = V[c5] - I[8 c8 + c6]
@   when the node's mask has the cell, else r0 = 0. Changes r1, s0..s3.
	.thumb_func
	.type	fc_node, %function
fc_node:
	add	r1, r0, #FN_MASK
	ldr	r1, [r1, r6, lsl #2]
	lsrs	r1, r1, r7
	tst	r1, #1
	beq	.Lfn_no
	add	r1, r0, r6, lsl #3
	vldr	s0, [r1, #FN_V]
	vldr	s1, [r1, #FN_V + 4]
	add	r1, r0, r7, lsl #3
	vldr	s2, [r1, #FN_I]
	vldr	s3, [r1, #FN_I + 4]
	vsub.f32	s0, s0, s2
	vsub.f32	s1, s1, s3
	movs	r0, #1
	bx	lr
.Lfn_no:
	movs	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ h_fcal_write - FCAL_WRITE: confirmation u16 0x4F4B, offset u16, total u16, body CRC-32 u32
@   (the header of OCAL_WRITE), then a chunk of at most 500 bytes; offset and chunk length
@   multiples of 4. The refusals of ocal_busy (3 / 4 / 6) come first.
@   total 0 with no chunk: both pages erased (no terms: every reading as before). Answer N = 0.
@   Otherwise total = N x FN_SIZE, N 1..FN_MAX. Offset 0 starts a transfer: both pages erased
@   (the magic first: the old terms stop at once); each chunk is programmed at FCAL_BASE +
@   FH_SIZE + offset; answer the next offset u16. After the last chunk: the CRC-32 of the
@   programmed body (7 when it differs), the node check fc_check (status 2 with u8 1 + the bad
@   node), then length, CRC, N and last the magic programmed; answer N u8.
@   Status 2 with no data: bad length / argument or not the chunk expected (the transfer is
@   closed); 5 with u8 FL_*: an erase or program failed (no record then).
@ ----------------------------------------------------------------------------
	.global	h_fcal_write
	.thumb_func
	.type	h_fcal_write, %function
h_fcal_write:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r7, r2			@ r7 = answer
	mov	r8, r0			@ r8 = payload
	cmp	r1, #10
	blo	.Lfw_bad
	sub	r6, r1, #10		@ r6 = chunk length
	cmp	r6, #FC_CHUNK
	bhi	.Lfw_bad
	tst	r6, #3
	bne	.Lfw_bad
	ldrh	r0, [r8, #0]
	movw	r1, #CONFIRM_OK
	cmp	r0, r1
	bne	.Lfw_bad
	ldrh	r4, [r8, #2]		@ r4 = offset
	ldrh	r5, [r8, #4]		@ r5 = total
	tst	r4, #3
	bne	.Lfw_bad
	bl	ocal_busy
	cmp	r0, #0
	bne	.Lfw_busy
	cmp	r5, #0
	bne	.Lfw_body
	cmp	r6, #0
	bne	.Lfw_bad		@ total 0: erase only, no chunk
	bl	fc_erase
	cmp	r0, #FL_OK
	bne	.Lfw_flash
	movs	r0, #0
	strb	r0, [r7, #0]		@ N = 0
	movs	r0, #S_OK
	movs	r1, #1
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_body:
	movw	r0, #FN_SIZE
	udiv	r1, r5, r0
	mls	r2, r1, r0, r5
	cmp	r2, #0
	bne	.Lfw_bad		@ not a whole number of nodes
	subs	r1, r1, #1
	cmp	r1, #FN_MAX
	bhs	.Lfw_bad		@ N 1..FN_MAX
	add	r0, r4, r6
	cmp	r0, r5
	bhi	.Lfw_bad		@ beyond the total
	ldr	r2, [r8, #6]		@ r2 = body CRC
	ldr	r3, =OWN_SAVE
	cbz	r4, .Lfw_new
	ldr	r0, [r3, #SVO_FCNXT]
	cmp	r0, r4
	bne	.Lfw_bad
	ldr	r0, [r3, #SVO_FCTOT]
	cmp	r0, r5
	bne	.Lfw_bad
	ldr	r0, [r3, #SVO_FCCRC]
	cmp	r0, r2
	bne	.Lfw_bad
	b	.Lfw_prog
.Lfw_new:
	str	r5, [r3, #SVO_FCTOT]
	str	r2, [r3, #SVO_FCCRC]
	bl	fc_erase
	cmp	r0, #FL_OK
	bne	.Lfw_flash
.Lfw_prog:
	ldr	r0, =FCAL_BASE + FH_SIZE
	add	r0, r0, r4
	add	r1, r8, #10
	mov	r2, r6
	bl	fc_prog
	cmp	r0, #FL_OK
	bne	.Lfw_flash
	add	r0, r4, r6
	ldr	r3, =OWN_SAVE
	str	r0, [r3, #SVO_FCNXT]
	cmp	r0, r5
	beq	.Lfw_last
	strh	r0, [r7, #0]		@ the next expected offset
	movs	r0, #S_OK
	movs	r1, #2
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_last:
	mvn	r0, #0
	str	r0, [r3, #SVO_FCNXT]	@ the transfer is closed
	ldr	r0, =FCAL_BASE + FH_SIZE
	mov	r1, r5
	bl	own_crc32
	ldr	r3, =OWN_SAVE
	ldr	r1, [r3, #SVO_FCCRC]
	cmp	r0, r1
	bne	.Lfw_crc
	mov	r0, r5
	bl	fc_check
	cmp	r0, #0
	bne	.Lfw_inval
	mov	r0, r5
	ldr	r3, =OWN_SAVE
	ldr	r1, [r3, #SVO_FCCRC]
	bl	fc_seal
	cmp	r0, #FL_OK
	bne	.Lfw_flash
	movw	r0, #FN_SIZE
	udiv	r0, r5, r0
	strb	r0, [r7, #0]		@ N
	movs	r0, #S_OK
	movs	r1, #1
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_inval:
	strb	r0, [r7, #0]		@ 1 + the bad node
	movs	r0, #S_BAD_ARG
	movs	r1, #1
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_crc:
	movs	r0, #S_XFER_CRC
	movs	r1, #0
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_flash:
	strb	r0, [r7, #0]		@ FL_* result
	ldr	r3, =OWN_SAVE
	mvn	r0, #0
	str	r0, [r3, #SVO_FCNXT]
	movs	r0, #S_STORAGE
	movs	r1, #1
	pop	{r4, r5, r6, r7, r8, pc}
.Lfw_bad:
	ldr	r3, =OWN_SAVE
	mvn	r0, #0
	str	r0, [r3, #SVO_FCNXT]
	movs	r0, #S_BAD_ARG
.Lfw_busy:
	movs	r1, #0
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ fcal_ofs - r0 = c5, r1 = c8, r2 = c6 -> r0 = 1 and s0 / s1 = O of the cell at V_FREQ when the record
@   has the offset trailer (own.inc OF_*, written by fq.s) and it knows the cell; else r0 = 0.
@   ocal_gain applies exp(-O) while the offset is on, not to a capacitor. Changes r1..r3, r12, s0..s3, s8..s13.
@ ----------------------------------------------------------------------------
	.global	fcal_ofs
	.thumb_func
	.type	fcal_ofs, %function
fcal_ofs:
	push	{r4, r5, r6, r7, lr}
	cmp	r0, #8
	bhs	.Lfo_no
	cmp	r1, #4
	bhs	.Lfo_no
	cmp	r2, #8
	bhs	.Lfo_no
	mov	r5, r0			@ r5 = c5
	mov	r6, r1			@ r6 = c8
	mov	r7, r2			@ r7 = c6
	ldr	r4, =FCAL_BASE
	ldr	r2, [r4]
	ldr	r3, =FCAL_MAGIC
	cmp	r2, r3
	bne	.Lfo_no
	ldr	r2, [r4, #FH_N]
	cmp	r2, #FN_MAX
	bhi	.Lfo_no
	movw	r3, #FN_SIZE
	mul	r2, r2, r3
	ldr	r3, [r4, #FH_LEN]
	subs	r3, r3, r2
	cmp	r3, #OF_SIZE
	it	ne
	cmpne	r3, #OF_SIZE2
	it	ne
	cmpne	r3, #OF_SIZE1
	bne	.Lfo_no			@ no trailer
	add	r4, r4, #FH_SIZE
	add	r4, r4, r2		@ r4 = the trailer
	ldr	r2, [r4]
	ldr	r3, =OF_MAGIC
	subs	r2, r2, r3		@ r2 = 0 "OFS1", OF_MAGICD "OFS2", 2 OF_MAGICD "OFS3"
	bics	r3, r2, #3 * OF_MAGICD
	bne	.Lfo_no
	ldr	r1, =V_FREQ
	vldr	s2, [r1]
	vcvt.f32.u32	s2, s2
	ldr	r1, =0x3727C5AC		@ 1e-5
	vmov	s3, r1
	vmul.f32	s2, s2, s3	@ s2 = f / 100 kHz
	ldr	r3, [r4, #OF_MASK]
	cbz	r2, 1f
	cmp	r6, #3
	beq	.Lfo_t3
1:	mov	r0, r5
	bl	fo_term			@ Vo[c5]
	vmov.f32	s8, s0
	vmov.f32	s9, s1
	add	r0, r6, #8
	bl	fo_term			@ Io[c8]
.Lfo_add:
	vadd.f32	s0, s0, s8
	vadd.f32	s1, s1, s9
.Lfo_yes:
	movs	r0, #1
	pop	{r4, r5, r6, r7, pc}
.Lfo_t3:
	lsrs	r3, r3, #12		@ the known rows: bit 0 c5 2, 1 c5 3, 2 c5 1
	adr	r2, .Lfo_ord		@ the nearest known one
	cmp	r5, #2
	it	eq
	addeq	r2, r2, #4
	it	hi
	addhi	r2, r2, #8
2:	ldrsb	r0, [r2], #1
	cmp	r0, #0
	blt	.Lfo_no			@ none
	lsr	r1, r3, r0
	tst	r1, #1
	beq	2b
	add	r1, r4, #OF_T3
	add	r1, r1, r7, lsl #2
	movs	r6, #96
	mla	r1, r0, r6, r1		@ its values
	cmp	r0, #2
	ite	eq
	moveq	r6, #1			@ r6 = its c5
	addne	r6, r0, #2
	vldr	s3, .Lfo_01		@ between which two frequencies, t = 0..1 (linear in f)
	vldr	s0, .Lfo_001
	vldr	s1, .Lfo_009
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	ble	4f
	vmov.f32	s0, s3
	vldr	s1, .Lfo_09
	adds	r1, r1, #32
4:	vsub.f32	s0, s2, s0
	vdiv.f32	s10, s0, s1
	vmov.f32	s3, #1.0
	vcmp.f32	s10, s3
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s10, s3
	vcmp.f32	s10, #0
	vmrs	APSR_nzcv, fpscr
	bge	5f
	vsub.f32	s10, s10, s10
5:	ldrsh	r2, [r1]
	vmov	s8, r2
	ldrsh	r2, [r1, #2]
	vmov	s9, r2
	ldrsh	r2, [r1, #32]
	vmov	s0, r2
	ldrsh	r2, [r1, #34]
	vmov	s1, r2
	vcvt.f32.s32	s8, s8
	vcvt.f32.s32	s9, s9
	vcvt.f32.s32	s0, s0
	vcvt.f32.s32	s1, s1
	vsub.f32	s0, s0, s8
	vsub.f32	s1, s1, s9
	vmla.f32	s8, s0, s10
	vmla.f32	s9, s1, s10
	vldr	s3, .Lfo_u
	vmul.f32	s8, s8, s3
	vmul.f32	s9, s9, s3
	vmov.f32	s0, s8
	vmov.f32	s1, s9
	cmp	r5, r6
	beq	.Lfo_yes
	mov	r0, r6
	bl	fo_term
	vsub.f32	s8, s8, s0	@ - Vo[the row's c5]
	vsub.f32	s9, s9, s1
	mov	r0, r5
	bl	fo_term
	b	.Lfo_add
.Lfo_no:
	movs	r0, #0
	pop	{r4, r5, r6, r7, pc}

@ fo_term - r0 = 0..7 Vo[c5], 8..11 Io[c8]; r4 = the trailer, s2 = f / 100 kHz -> s0 / s1 = a + b f;
@   without its mask bit: fcal_ofs ends with r0 = 0. Changes r0, r1, s3.
	.thumb_func
	.type	fo_term, %function
fo_term:
	ldr	r1, [r4, #OF_MASK]
	lsrs	r1, r1, r0
	tst	r1, #1
	beq	.Lfo_no
	add	r1, r4, r0, lsl #4
	vldr	s0, [r1, #OF_VO]
	vldr	s3, [r1, #OF_VO + 8]
	vmla.f32	s0, s3, s2
	vldr	s1, [r1, #OF_VO + 4]
	vldr	s3, [r1, #OF_VO + 12]
	vmla.f32	s1, s3, s2
	bx	lr
	.p2align 2
.Lfo_ord:	.byte	2, 0, 1, -1		@ the rows by nearness: c5 0 / 1, c5 2, c5 3 and up
		.byte	0, 1, 2, -1
		.byte	1, 0, 2, -1
.Lfo_001:	.float	0.01
.Lfo_009:	.float	0.09
.Lfo_01:	.float	0.1
.Lfo_09:	.float	0.9
.Lfo_u:		.float	2e-6			@ the table's unit

	.ltorg

@ fc_seal - r0 = body length, r1 = its CRC-32 (body programmed and checked) -> r0 = FL_*: length,
@   CRC and N programmed, then the magic last. Changes r1..r3, r12.
	.thumb_func
	.type	fc_seal, %function
fc_seal:
	push	{r4, lr}
	sub	sp, sp, #16		@ length, CRC, N, magic
	str	r0, [sp, #0]
	str	r1, [sp, #4]
	bl	fc_nodes
	str	r0, [sp, #8]
	ldr	r0, =FCAL_MAGIC
	str	r0, [sp, #12]
	ldr	r0, =FCAL_BASE + FH_LEN
	mov	r1, sp
	movs	r2, #12
	bl	fc_prog
	cmp	r0, #FL_OK
	bne	1f
	ldr	r0, =FCAL_BASE
	add	r1, sp, #12
	movs	r2, #4
	bl	fc_prog			@ the magic last
1:	add	sp, sp, #16
	pop	{r4, pc}

@ fc_store - r0 = body in RAM (N nodes), r1 = its length -> r0 = 0 when the record is written,
@   else 0x100 | FL_* (erase / program failed), 0x200 | (1 + the bad node) (fc_check), 0x300
@   (the flash body's CRC differs from RAM's). Used by fq.s (the fit on the meter); the old
@   record is erased first, so a failure leaves no record (readings without terms).
@   Changes r1..r3, r12.
	.global	fc_store
	.thumb_func
	.type	fc_store, %function
fc_store:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
	bl	own_crc32		@ r0 / r1 = body / length
	mov	r6, r0			@ r6 = CRC
	bl	fc_erase
	cmp	r0, #FL_OK
	bne	.Lfs_fl
	ldr	r0, =FCAL_BASE + FH_SIZE
	mov	r1, r4
	mov	r2, r5
	bl	fc_prog
	cmp	r0, #FL_OK
	bne	.Lfs_fl
	ldr	r0, =FCAL_BASE + FH_SIZE
	mov	r1, r5
	bl	own_crc32
	cmp	r0, r6
	bne	.Lfs_crc
	mov	r0, r5
	bl	fc_check
	cbnz	r0, .Lfs_bad
	mov	r0, r5
	mov	r1, r6
	bl	fc_seal
	cmp	r0, #FL_OK
	bne	.Lfs_fl
	movs	r0, #0
	pop	{r4, r5, r6, pc}
.Lfs_fl:
	orr	r0, r0, #0x100
	pop	{r4, r5, r6, pc}
.Lfs_bad:
	orr	r0, r0, #0x200
	pop	{r4, r5, r6, pc}
.Lfs_crc:
	mov	r0, #0x300
	pop	{r4, r5, r6, pc}

@ fc_erase - both pages of the terms erased, the one with the header first -> r0 = FL_*.
@   The gate is opened and closed here. Changes r1..r3, r12.
	.thumb_func
	.type	fc_erase, %function
fc_erase:
	push	{r4, lr}
	ldr	r0, =FCAL_BASE
	bl	flash_fcal_gate
	ldr	r0, =FCAL_BASE
	bl	flash_erase_page
	cmp	r0, #FL_OK
	bne	1f
	ldr	r0, =FCAL_BASE + FLASH_PAGE
	bl	flash_erase_page
1:	mov	r4, r0
	movs	r0, #0
	bl	flash_fcal_gate
	mov	r0, r4
	pop	{r4, pc}

@ fc_prog - r0 = flash address (multiple of 4), r1 = source (any alignment), r2 = bytes (a
@   multiple of 4) -> r0 = FL_* (the first failure ends it). The gate is opened and closed
@   here. Changes r1..r3, r12.
	.thumb_func
	.type	fc_prog, %function
fc_prog:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
	add	r6, r0, r2		@ r6 = end
	ldr	r0, =FCAL_BASE
	bl	flash_fcal_gate
.Lfp_next:
	cmp	r4, r6
	bhs	.Lfp_ok
	ldrb	r1, [r5, #3]
	ldrb	r0, [r5, #2]
	orr	r1, r0, r1, lsl #8
	ldrb	r0, [r5, #1]
	orr	r1, r0, r1, lsl #8
	ldrb	r0, [r5], #4
	orr	r1, r0, r1, lsl #8
	mov	r0, r4
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lfp_out
	adds	r4, r4, #4
	b	.Lfp_next
.Lfp_ok:
	movs	r0, #FL_OK
.Lfp_out:
	mov	r4, r0
	movs	r0, #0
	bl	flash_fcal_gate
	mov	r0, r4
	pop	{r4, r5, r6, pc}

@ fc_nodes - r0 = body length -> r0 = N, the nodes in it without the trailer ("OFS2" / "OFS3" are longer
@   than a node: known by what is left over). Changes r1, r2.
	.if	OF_SIZE2 <= FN_SIZE || OF_SIZE >= 2 * FN_SIZE || OF_SIZE - FN_SIZE == OF_SIZE1 || OF_SIZE2 - FN_SIZE == OF_SIZE1
	.error	"fcal.s: fc_nodes cannot tell the trailers apart"
	.endif
	.thumb_func
	.type	fc_nodes, %function
fc_nodes:
	movw	r1, #FN_SIZE
	udiv	r2, r0, r1
	mls	r1, r2, r1, r0
	cmp	r1, #OF_SIZE - FN_SIZE
	it	ne
	cmpne	r1, #OF_SIZE2 - FN_SIZE
	it	eq
	subeq	r2, r2, #1
	mov	r0, r2
	bx	lr

@ fc_check - r0 = body length (N x FN_SIZE, + a trailer; programmed) -> r0 = 0 when every node passes, else
@   1 + the first bad node: f above the previous node's (the first at least 20 Hz), at most
@   F_MAX_HZ; every V / I word finite with magnitude below 4. Masks: any value.
@   Changes r1..r3, r12.
	.thumb_func
	.type	fc_check, %function
fc_check:
	push	{r4, r5, r6, lr}
	bl	fc_nodes
	mov	r5, r0			@ r5 = N
	ldr	r4, =FCAL_BASE + FH_SIZE
	movs	r6, #0			@ r6 = node index
	movs	r12, #FC_FMIN - 1	@ r12 = the previous f
.Lfc_node:
	cmp	r6, r5
	bhs	.Lfc_ok
	ldr	r0, [r4, #FN_F]
	cmp	r0, r12
	bls	.Lfc_bad		@ not above the previous (the first: below 20 Hz)
	ldr	r1, =F_MAX_HZ
	cmp	r0, r1
	bhi	.Lfc_bad
	mov	r12, r0
	add	r1, r4, #FN_V
	add	r2, r4, #FN_MASK	@ V and I end where the masks begin
	ldr	r3, =FC_ABSMAX
.Lfc_val:
	ldr	r0, [r1], #4
	bic	r0, r0, #0x80000000
	cmp	r0, r3
	bhs	.Lfc_bad		@ |x| >= 4, infinite or NaN
	cmp	r1, r2
	blo	.Lfc_val
	adds	r6, r6, #1
	addw	r4, r4, #FN_SIZE
	b	.Lfc_node
.Lfc_ok:
	movs	r0, #0
	pop	{r4, r5, r6, pc}
.Lfc_bad:
	adds	r0, r6, #1
	pop	{r4, r5, r6, pc}

	.ltorg
