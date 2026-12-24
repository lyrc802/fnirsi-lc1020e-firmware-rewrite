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
.ifdef NEWENG				@ make eng: steps up to a value (eng_range.c)
	push	{r3, lr}
	bl	ne_range_text
	mov	r1, r0
	pop	{r3, lr}
	b	.Lrp_store
.else
	ldr	r3, =V_RANGE
	ldr	r2, [r3]		@ r2 = range 0..4
	cbnz	r2, .Lrp_rng
	ldr	r2, =0x200011C8		@ range AUTO: the range in use (byte 0..3; owner 2026-12-10, the
	ldrb	r2, [r2]		@   AUTO tag above the field says AUTO)
	adds	r2, r2, #1
.Lrp_rng:
	ldr	r1, =RL_NAMES
	cmp	r2, #4
	bhi	.Lrp_store		@ not a range: name 0 (as below, never expected)
	ldr	r1, [r1, r2, lsl #2]	@ r1 = the vendor's name
	ldr	r0, =V_FUNC
	ldr	r0, [r0]		@ Func 0 AUTO, 1 R, 2 C, 3 L, 4 Z
	cbnz	r0, .Lrp_kind
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_AUTO]	@ AUTO: the class 0 undecided, 1 R, 2 C, 3 L
.Lrp_kind:
	subs	r0, r0, #2		@ C 0, L 1
	cmp	r0, #1
	bhi	.Lrp_store		@ R, Z, undecided: the vendor's name
	ldr	r3, =V_FREQ
	ldr	r3, [r3]		@ r3 = frequency, Hz
	adr	r12, rl_freqs
	push	{r4}
	movs	r4, #0			@ r4 = frequency index
.Lrp_find:
	ldr	r1, [r12, r4, lsl #2]
	cmp	r1, r3
	beq	.Lrp_found
	adds	r4, r4, #1
	cmp	r4, #6
	blo	.Lrp_find
	pop	{r4}
	ldr	r1, =RL_NAMES		@ not one of the six: the vendor's name
	ldr	r1, [r1, r2, lsl #2]
	b	.Lrp_store
.Lrp_found:
	add	r0, r0, r0, lsl #1	@ kind * 3
	add	r4, r4, r0, lsl #1	@ + kind * 6: row = kind * 6 + frequency index
	subs	r2, r2, #1		@ range 1..4 -> 0..3
	add	r2, r2, r4, lsl #2	@ entry = row * 4 + range - 1
	ldr	r1, =rl_tab
	ldr	r1, [r1, r2, lsl #2]
	pop	{r4}
.endif
.Lrp_store:
	ldr	r0, =OWN_FUNC
	str	r1, [r0, #MF_RLBL]
	bx	lr
	.ltorg

	.p2align 2
.ifndef NEWENG
rl_freqs:
	.word	60, 100, 120, 1000, 10000, 100000
.endif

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

.ifndef NEWENG
	.section .rodata.own.rlbl,"a",%progbits
	.p2align 2
@ rl_tab: kind C then L; per kind the frequencies 60, 100, 120, 1000, 10000, 100000 Hz; per
@ frequency the ranges 100 ohm, 1 kohm, 10 kohm, 100 kohm.
rl_tab:
	.word	c60_1, c60_2, c60_3, c60_4
	.word	c100_1, c100_2, c100_3, c100_4
	.word	c120_1, c120_2, c120_3, c120_4
	.word	c1k_1, c1k_2, c1k_3, c1k_4
	.word	c10k_1, c10k_2, c10k_3, c10k_4
	.word	c100k_1, c100k_2, c100k_3, c100k_4
	.word	l60_1, l60_2, l60_3, l60_4
	.word	l100_1, l100_2, l100_3, l100_4
	.word	l120_1, l120_2, l120_3, l120_4
	.word	l1k_1, l1k_2, l1k_3, l1k_4
	.word	l10k_1, l10k_2, l10k_3, l10k_4
	.word	l100k_1, l100k_2, l100k_3, l100k_4

c60_1:	.asciz	"8u+"
c60_2:	.asciz	"0.8-8u"
c60_3:	.asciz	"80-800n"
c60_4:	.asciz	"0-80n"
c100_1:	.asciz	"5u+"
c100_2:	.asciz	"0.5-5u"
c100_3:	.asciz	"50-500n"
c100_4:	.asciz	"0-50n"
c120_1:	.asciz	"4u+"
c120_2:	.asciz	"0.4-4u"
c120_3:	.asciz	"40-400n"
c120_4:	.asciz	"0-40n"
c1k_1:	.asciz	"500n+"
c1k_2:	.asciz	"50-500n"
c1k_3:	.asciz	"5-50n"
c1k_4:	.asciz	"0-5n"
c10k_1:	.asciz	"50n+"
c10k_2:	.asciz	"5-50n"
c10k_3:	.asciz	"0.5-5n"
c10k_4:	.asciz	"0-500p"
c100k_1: .asciz	"5n+"
c100k_2: .asciz	"0.5-5n"
c100k_3: .asciz	"50-500p"
c100k_4: .asciz	"0-50p"
l60_1:	.asciz	"0-0.8"
l60_2:	.asciz	"0.8-8"
l60_3:	.asciz	"8-80"
l60_4:	.asciz	"80+"
l100_1:	.asciz	"0-0.5"
l100_2:	.asciz	"0.5-5"
l100_3:	.asciz	"5-50"
l100_4:	.asciz	"50+"
l120_1:	.asciz	"0-0.4"
l120_2:	.asciz	"0.4-4"
l120_3:	.asciz	"4-40"
l120_4:	.asciz	"40+"
l1k_1:	.asciz	"0-50m"
l1k_2:	.asciz	"50-500m"
l1k_3:	.asciz	"0.5-5"
l1k_4:	.asciz	"5+"
l10k_1:	.asciz	"0-5m"
l10k_2:	.asciz	"5-50m"
l10k_3:	.asciz	"50-500m"
l10k_4:	.asciz	"500m+"
l100k_1: .asciz	"0-500u"
l100k_2: .asciz	"0.5-5m"
l100k_3: .asciz	"5-50m"
l100k_4: .asciz	"50m+"
.endif
