@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ eng_shim.s - the corrections of fcal.s / meas.s take and give their values in registers C
@ cannot name; these carry them (eng_meas.c, eng_cal.c). Each keeps every register AAPCS requires.
	.syntax	unified
	.cpu	cortex-m4
	.fpu	fpv4-sp-d16
	.thumb
	.include "own/own.inc"
	.include "own/ctl.inc"
	.section .text.own.engshim,"ax",%progbits
	.p2align 2

@ ne_a_term - r0 = c5, r1 = 8 c8 + c6, r2 = Hz, r3 = 2 floats -> r0 = 1, the frequency term there (fcal.s); 0 = none.
	.global	ne_a_term
	.thumb_func
	.type	ne_a_term, %function
ne_a_term:
	push	{r4, lr}
	mov	r4, r3
	bl	fcal_term_f
	vstmia	r4, {s0-s1}
	pop	{r4, pc}

@ ne_a_ofs - r0 = c5, r1 = c8, r2 = c6, r3 = 2 floats -> the same for the offset's term at the frequency set.
	.global	ne_a_ofs
	.thumb_func
	.type	ne_a_ofs, %function
ne_a_ofs:
	push	{r4, lr}
	mov	r4, r3
	bl	fcal_ofs
	vstmia	r4, {s0-s1}
	pop	{r4, pc}

@ ne_a_ctl -> r0 = NC_.. (own.inc): what the control core is doing (ctl.inc). Changes r1, r2.
	.global	ne_a_ctl
	.thumb_func
	.type	ne_a_ctl, %function
ne_a_ctl:
	ldr	r1, =OWN_CTL
	movs	r0, #0
	ldr	r2, [r1, #CT_FLAGS]
	tst	r2, #CF_OFF | CF_OFF_WAIT
	it	ne
	movne	r0, #NC_OFF
	ldr	r2, [r1, #CT_J_ACTIVE]
	cbz	r2, 1f
	orr	r0, r0, #NC_JOB
	ldr	r2, [r1, #CT_J_CMD]
	cmp	r2, #C_KEY
	it	eq
	orreq	r0, r0, #NC_KEY
	cmp	r2, #C_CALIBRATE
	it	eq
	orreq	r0, r0, #NC_CAL
1:	bx	lr

@ gc_on -> r0 = 1: the reading shown is corrected (meas.s). Changes nothing else.
	.global	gc_on
	.thumb_func
	.type	gc_on, %function
gc_on:
	ldr	r0, =OWN_GC + GC_FL
	ldr	r0, [r0]
	and	r0, r0, #GF_ON
	bx	lr

@ ne_a_fcal - r0 = the frequency word, r1 = 5 words: A, B, 1 = an entry of its own, w, the frequency made (not
@   written by own_fcal when it has its own entry).
	.global	ne_a_fcal
	.thumb_func
	.type	ne_a_fcal, %function
ne_a_fcal:
	push	{r4, lr}
	mov	r4, r1
	bl	own_fcal
	stmia	r4!, {r0, r1, r2}
	vstr	s0, [r4]
	vstr	s3, [r4, #4]
	pop	{r4, pc}

@ ne_a_cal - r0 = a calibrated frequency, r1 = 6 floats Re, Im, |Z|, angle in degrees, cos, sin -> the first 4 become
@   angle, cos, sin, |Z| corrected; r0 = 0, or 2 for the overload set.
	.global	ne_a_cal
	.thumb_func
	.type	ne_a_cal, %function
ne_a_cal:
	push	{r1, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{d8-d15}
	ldr	r4, =OWN_MEAS
	ldr	r5, =V_BLOCK
	vldmia	r1, {s16-s21}
	bl	meas_cal
.Les_out:
	ldr	r1, [sp, #64]
	vstmia	r1, {s19-s22}
	vpop	{d8-d15}
	pop	{r1, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ ne_a_lead - r0 / r1 = the entries A / B, r2 = the level word, s0 = w, s1 = the frequency, r3 = the floats as above
@   -> r0 = 1 corrected, 2 the overload set, 0 not possible (nothing written that counts).
	.global	ne_a_lead
	.thumb_func
	.type	ne_a_lead, %function
ne_a_lead:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{d8-d15}
	ldr	r4, =OWN_MEAS
	ldr	r5, =V_BLOCK
	vldmia	r3, {s16-s21}
	bl	meas_compl
	cmp	r0, #0
	bne	.Les_out
	vpop	{d8-d15}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg
