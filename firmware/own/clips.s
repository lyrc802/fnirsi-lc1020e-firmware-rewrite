@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ clips.s - the clips' Short and Open of eng_clips.c for the assembly (registers C cannot name), and their
@ pages in the flash, 0x08056000..0x08058FFF (own.inc CLIP_BASE; the gate: save.s).
	.syntax	unified
	.cpu	cortex-m4
	.fpu	fpv4-sp-d16
	.thumb
	.include "own/own.inc"
	.include "own/ctl.inc"
	.section .text.own.clips,"ax",%progbits
	.p2align 2

@ clip_act - the leads of the reading on screen -> r0 = 1: s24 / s25 = Zs, s26 / s27 = Yo, r8 = 1 (meas_cz's inputs),
@   s28 = what the reading is to be multiplied by first (the cable, eng_clips.c nk_cable);
@   the leads in use not measured yet: nothing in line, nothing across; r0 = 0: the clips or probes have an old Short / Open in the
@   user table (its open is not FNIRSI's own of the factory table any more), or switched off (that one then). clip_fix - r0 = fi, r1 =
@   cell of a point of the resistors: the same for the socket, where the resistors are read. clip_fq - r0 = Hz: the same at gain 0. All change
@   r0..r3, r12, s0..s15.
	.global	clip_act
	.thumb_func
	.type	clip_act, %function
clip_act:
	push	{r4, lr}
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	bl	own_fact		@ s0 = the frequency made
	ldr	r1, =OWN_OCAL
	ldr	r1, [r1, #OCS_RAW + RW_C5]	@ c5, c6, c8 as ocal_gain takes them
	ubfx	r0, r1, #8, #8
	ubfx	r1, r1, #16, #8
	add	r4, r0, r1, lsl #3	@ 8 c8 + c6
	bl	clip_set
	mov	r1, r0
	mov	r0, r4
	mov	r4, r1			@ r4 = the set
	bl	clip_get
	cbnz	r0, 1f
	cmp	r4, #2			@ (the socket: the Kelvin clips' old Short / Open are not its own)
	beq	2f
	ldr	r1, =V_FACTORY_TAB + 0x120 + 0x30 + 0x2C	@ 1 kHz, 0.3 V, the open
	ldr	r2, [r1]
	ldr	r1, [r1, #V_CAL_COPY - V_FACTORY_TAB]
	cmp	r1, r2
	bne	1f
2:	vmov	s24, r0			@ not measured: as it reads
	vmov	s25, r0
	vmov.f32	s28, #1.0
	mov	r8, r0
	movs	r0, #1
1:	pop	{r4, pc}

@ clip_set -> r0 = the leads in use: 0 = Kelvin clips, 1 = probes, 2 = socket; a calibration screen's (AUI_SET) before
@   the setting. Changes r1.
	.global	clip_set
	.thumb_func
	.type	clip_set, %function
clip_set:
	ldr	r1, =OWN_AUI
	ldrb	r0, [r1, #AUI_SET]
	cbz	r0, 1f
	subs	r0, r0, #1
	bx	lr
1:	ldr	r1, =V_PROBES
	ldr	r0, [r1]
	cmp	r0, #2
	it	hi
	movhi	r0, #0
	bx	lr

	.global	clip_fq
	.thumb_func
	.type	clip_fq, %function
clip_fq:
	movs	r1, #0			@ gain 0 of 100 ohm
	b	1f

	.global	clip_fix
	.thumb_func
	.type	clip_fix, %function
clip_fix:
	ldr	r2, =clip_fihz
	ldr	r0, [r2, r0, lsl #2]
	lsrs	r1, r1, #3
1:	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	mov	r0, r1
	movs	r1, #2			@ the socket (falls into clip_get)
	.thumb_func
	.type	clip_get, %function
clip_get:				@ s0 = Hz, r0 = 8 c8 + c6, r1 = set
	push	{r4, lr}
	sub	sp, #24
	mov	r2, sp
	bl	ne_clip_zy
	vldmia	sp, {s0-s4}
	add	sp, #24
	cbz	r0, 1f
	vmov.f32	s24, s0
	vmov.f32	s25, s1
	vmov.f32	s26, s2
	vmov.f32	s27, s3
	vmov.f32	s28, s4
	mov	r8, #1
1:	pop	{r4, pc}

@ clip_dz - r0 = Hz, r1 = cell c5 | c6 << 3 | c8 << 6, s0 = R -> s0 / s1 = (Zs of the cell - Zs of gain 0) / R; 0 / 0 when
@   not measured or R is not > 0. Changes r0..r3, r12, s0..s15.
	.global	clip_dz
	.thumb_func
	.type	clip_dz, %function
clip_dz:
	push	{r4, r5, lr}
	vpush	{s16-s18}
	vmov.f32	s16, s0
	mov	r4, r0
	sub	sp, #20
	lsrs	r5, r1, #3		@ 8 c8 + c6
	beq	9f			@ gain 0 of 100 ohm
	cmp	r5, #8
	bhs	9f			@ another range takes gain 0's
	vcmp.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	ble	9f
	vmov	s0, r4
	vcvt.f32.u32	s0, s0
	movs	r0, #0
	movs	r1, #2
	mov	r2, sp
	bl	ne_clip_zy
	cbz	r0, 9f
	vldr	s17, [sp]
	vldr	s18, [sp, #4]
	vmov	s0, r4
	vcvt.f32.u32	s0, s0
	mov	r0, r5
	movs	r1, #2
	mov	r2, sp
	bl	ne_clip_zy
	cbz	r0, 9f
	vldr	s0, [sp]
	vldr	s1, [sp, #4]
	vsub.f32	s0, s0, s17
	vsub.f32	s1, s1, s18
	vdiv.f32	s0, s0, s16
	vdiv.f32	s1, s1, s16
	b	8f
9:	movs	r0, #0
	vmov	s0, r0
	vmov	s1, r0
8:	add	sp, #20
	vpop	{s16-s18}
	pop	{r4, r5, pc}

@ clip_gain - r0 = c5, r1 = 8 c8 + c6, r2 = Hz -> s0 / s1 = the correction F of that cell as a reading has it (1 kHz's own
@   times the frequency term), without its level part; 0 / 0 when the cell has none.
	.global	clip_gain
	.thumb_func
	.type	clip_gain, %function
clip_gain:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	cmp	r2, #1000
	beq	1f
	bl	fcal_term_f
	cbz	r0, 9f
	b	2f
1:	movs	r0, #0
	vmov	s0, r0
	vmov	s1, r0
2:	vneg.f32	s0, s0
	vneg.f32	s1, s1
	bl	ocal_cexp		@ s2 / s3 = exp(-T)
	vpush	{s2, s3}
	mov	r0, r4
	mov	r1, r5
	bl	ocal_g1k		@ s10 / s11 = zeta nu
	vpop	{s2, s3}
	beq	9f
	vmul.f32	s0, s10, s2
	vmls.f32	s0, s11, s3
	vmul.f32	s1, s10, s3
	vmla.f32	s1, s11, s2
	pop	{r4, r5, r6, pc}
9:	movs	r0, #0
	vmov	s0, r0
	vmov	s1, r0
	pop	{r4, r5, r6, pc}

@ clip_exp - s0 / s1 -> s0 / s1 = e^(s0 + j s1) (ocal.s ocal_cexp for C).
	.global	clip_exp
	.thumb_func
	.type	clip_exp, %function
clip_exp:
	push	{r4, lr}
	bl	ocal_cexp
	vmov.f32	s0, s2
	vmov.f32	s1, s3
	pop	{r4, pc}

@ clip_page - r0 = page 0..5 (any other: 0) -> r0 = where it is. clip_write - r0 = page 0..5, r1 = source (words), r2 = bytes (a multiple of
@   4, at most a page) -> r0 = 0, else FL_*: the page erased, its words from the second on written, then the first (the
@   record's mark): a power loss before leaves no record in it.
	.global	clip_page
	.thumb_func
	.type	clip_page, %function
clip_page:
	cmp	r0, #5
	it	hi
	movhi	r0, #0
	ldr	r1, =CLIP_BASE
	add	r0, r1, r0, lsl #11
	bx	lr

	.global	clip_crc		@ save.s own_crc32 (the C objects name nothing of save.s: check_never_brick A9)
	.thumb_func
	.type	clip_crc, %function
clip_crc:
	b	own_crc32

	.global	clip_write
	.thumb_func
	.type	clip_write, %function
clip_write:
	push	{r4, r5, r6, r7, lr}
	sub	sp, #4
	mov	r5, r1
	mov	r6, r2
	bl	clip_page
	mov	r4, r0
	cmp	r6, #FLASH_PAGE
	bhi	9f
	ldr	r0, =CLIP_BASE
	bl	flash_clip_gate
	mov	r0, r4
	bl	flash_erase_page
	cbnz	r0, 8f
	movs	r7, #4
1:	cmp	r7, r6
	bhs	2f
	add	r0, r4, r7
	ldr	r1, [r5, r7]
	bl	flash_word
	cbnz	r0, 8f
	adds	r7, r7, #4
	b	1b
2:	mov	r0, r4
	ldr	r1, [r5]
	bl	flash_word
8:	mov	r7, r0
	movs	r0, #0
	bl	flash_clip_gate
	mov	r0, r7
	b	3f
9:	movs	r0, #FL_GATE
3:	add	sp, #4
	pop	{r4, r5, r6, r7, pc}

	.ltorg
	.p2align 2
clip_fihz:				@ Hz of fi 0..14 (amp.s amp_freqs / amp_fis; fi 1 = 120 Hz)
	.word	100, 120, 1000, 10000, 100000, 20, 50, 20000, 30000, 50000, 70000, 100, 1000, 10000, 100000
