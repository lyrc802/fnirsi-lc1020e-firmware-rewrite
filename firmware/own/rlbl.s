@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ rlbl.s - the RANGE field as a capacitance or inductance band.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ The four forced ranges are named for their reference resistor (100 ohm .. 100 kohm, table
@ 0x20000244). For a capacitor or an inductor the field shows instead the band of C or L whose
@ impedance at the test frequency lies near that resistor: |Z| from R / sqrt(10) to R * sqrt(10)
@ (about 316 ohm, 3.16 kohm and 31.6 kohm between the ranges; the lowest and the highest range
@ open-ended), rounded to one digit. C = 1 / (2 pi f |Z|), L = |Z| / (2 pi f). A band is where the
@ range works best, not a limit: auto ranging steps by the ADC levels and the gains, not by |Z|.
@ The font 0x0802ce5c has no '<', '>' or micro sign: "+" marks an open upper end, "0-" an open
@ lower end, "u" stands for micro. The unit (F or H) is left out: the Func or AUTO class shows it,
@ and the widest text (50-500m) is 66 pixels (the vendor 100K-ohm name 50; columns 80 apart).
@
@ Kind: Func C or L; with Func AUTO the AUTO class MF_AUTO (2 C, 3 L). R, Z, AUTO undecided or R,
@ range AUTO and a frequency outside the six keep the vendor's name.
@
@ Hooks (.ifdef OWN): fn_0800da6c (src/ui_42.s, 0x0800DAE0) takes the text from own_range_ptr
@ instead of the table; fn_0800f854 (src/ui_44.s, 0x0800F878 and 0x0800F8D6; screens 1 and 2
@ only) calls own_range_lbl after the AUTO class, so a Func or class change redraws the field.
@ MF_RLBL holds the text drawn last, so the field is written only when its text changes.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	RL_NAMES,	0x20000244	@ vendor range names, one pointer per range
	.equ	RL_OBJ,		0x20005A04	@ the RANGE value object (fn_0800ca2c: 0x200059F8[3])

	.section .text.own.rlbl,"ax",%progbits

@ own_range_ptr - r1 = the text of the RANGE field; it is also stored in MF_RLBL.
@   AAPCS: changes r0..r3, r12 and the flags.
	.global	own_range_ptr
	.thumb_func
	.type	own_range_ptr, %function
own_range_ptr:
	push	{r3, lr}
	bl	own_vw_range		@ the part type picked with RANGE (view.s), or 0
	mov	r1, r0
	pop	{r3, lr}
	cbnz	r1, .Lrp_store
@ steps up to a value (eng_range.c)
	push	{r3, lr}
	bl	ne_range_text
	mov	r1, r0
	pop	{r3, lr}
	b	.Lrp_store
.Lrp_store:
	ldr	r0, =OWN_FUNC
	str	r1, [r0, #MF_RLBL]
	bx	lr
	.ltorg

	.p2align 2

@ own_range_lbl - fn_0800f854 (screens 1 and 2): writes the RANGE field when its text changed
@   since it was drawn last (fn_080228d0 with the text as its format: no '%' in any text).
@   AAPCS.
	.global	own_range_lbl
	.thumb_func
	.type	own_range_lbl, %function
own_range_lbl:
	push	{r4, lr}
	ldr	r4, =OWN_FUNC
	ldr	r4, [r4, #MF_RLBL]	@ r4 = the text drawn last
	bl	own_range_ptr		@ r1 = the text now (stored)
	cmp	r1, r4
	beq	.Lrl_ret
	ldr	r0, =RL_OBJ
	ldr	r0, [r0]
	bl	fn_080228d0
.Lrl_ret:
	pop	{r4, pc}
	.ltorg

