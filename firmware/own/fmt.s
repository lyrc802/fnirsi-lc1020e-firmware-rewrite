@ Modified by lyrc802 (2026): changed from zombu4's original; see README.md.
@ fmt.s - the measured-value formatters of our build (stage 2: S2.1 OL
@ and the specified range, S2.2 signs, S2.4 digits).
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ The seven measured-value formatter calls of the two display rows (src/ui_41.s, .ifdef OWN:
@ 0x0800D2E4 secondary R, 0x0800D32A X, 0x0800D356 D / Q, 0x0800D378 theta, 0x0800D43C R or |Z|,
@ 0x0800D452 C, 0x0800D48C L) and the host's table fmt_fn (own/cmd.s) call the wrappers here; the
@ two row draws (0x0800D380 row 1, 0x0800D4B8 row 0) call own_row_draw. Each wrapper has the
@ vendor formatter's interface: s0 = value, r0 = text buffer (8 bytes), r1 = unit text buffer, r2 =
@ address of the unit index word; it writes the same three outputs. The two shared calls get the
@ address of their value word in r3 instead of s0, set by the case that chose it (own_fmt_rz: |Z|
@ 0x200050C4 or R 0x200050B8; own_fmt_dqs: D 0x200050D4 or Q 0x200050D0; the `addw` of ui_41.s),
@ so the quantity is told by the call site, not by a RAM word. The outputs:
@ - every wrapper: OL (the vendor's text "0L  ", unit text empty, index 0, MF_MARK 0) at the test
@   frequencies 60, 100 and 120 Hz when the published |Z| 0x200050C4 lies above 1e7 ohm, the
@   highest impedance the manual specifies in its 100 Hz column (revision 14, rule 2,
@   fmt_lowz);
@ - R, |Z|, X (ohm), C (nF) and L (uH):
@   - OL when the value is not finite or its magnitude lies above the manual's measurement range
@     (UM 1543: R 0..10 Mohm, C 0..100 mF, L 0..100 H; |Z| and X by the R row);
@   - a finite negative value by its quantity (revision 14 rule 1, owner 2026-11-24; it corrects
@     revision 13, which showed every negative as 0): the true value lies at one end of its range.
@     Quantities proportional to a near-zero component, series R (Rs = Re Z), parallel C (Cp = Im
@     Y / w), series L (Ls = Xs / w): 0, the vendor formatter's own text of 0 ("0.0000" ohm, index
@     5; "0.0" pF, index 1; "0.0" uH, index 3), marked (0 lies below every lower limit of the
@     accuracy table). Reciprocals of a near-zero component, parallel R (Rp = 1 / Re Y), series C
@     (Cs = -1 / (w Xs)), parallel L (Lp = -1 / (w Bp)): OL. Series or parallel is the word
@     0x200011EC (0 / 1), which meas_publish writes in the same block as R, C and L (its only
@     writer besides the start-up zero fill; revision 14). |Z| (own_fmt_z) takes 0 and is
@     never negative (revision 10). X (own_fmt_x) keeps its sign;
@   - else the vendor formatter (0x0800E028 ohm, 0x0800DB24 C, 0x0800DE2C L) on the magnitude, one
@     decimal less where its text would exceed 19,999 counts (S2.4, D5; C 2000.0 .. 7999.9 uF
@     goes to mF with 3 decimals instead, fmt_reduce), and a '-' in front for a negative X (S2.2;
@     X, which the vendor formats signed itself only with 0x20001198 = 2, is signed once, as the
@     vendor gets the magnitude); a text of more than 7 characters with its sign is OL (never
@     reached by the vendor formats: at most 6 characters);
@   - MF_MARK = 1 when the magnitude lies outside the accuracy table of the manual for the
@     frequency now (UM 1596-1646; 120 Hz in the 100 Hz column; 60 Hz has no
@     column: always marked), else 0 (the value is shown, with a marker);
@ - D, Q (0x0800DD44) and theta (0x0800DFC4): the vendor formatter on the value, the S2.4 decimal
@   rule, MF_MARK = 0 (no table entry, S2.1); a D below 0 is given to it as +0 ("0.0000",
@   "%0.4f" below 10), a Q below 0 is OL (revision 14 rule 1; meas_publish stores both as
@   magnitudes, so neither is negative there today); theta keeps its sign. Beside a main row C or L
@   whose text is 0 ("0.0" pF / uH, fmt_dq), D is OL and Q is "0.0000" (revision 15).
@ own_row_draw draws the row's text with the vendor's fn_0800d14c and then, when MF_MARK is 1, puts
@ a dark orange multiply cover over each of the row's seven glyph objects (0x200059A8 + 32 row + 4 i,
@ i = 0..6; ui_41.s 1111, 274), so the digits are drawn dark orange with their shapes; an unmarked row
@ hides the covers again (own_row_draw below: why the image recolour cannot do it).
@
@ RAM: only MF_MARK, MF_ROW0, MF_ROW1 (OWN_FUNC, own.inc) written; read: 0x20001144 (frequency),
@ 0x200050C4 (|Z|), 0x200011EC (series / parallel), 0x200050B8 (R, own_fmt_rs), 0x200011E4 (main
@ row) and 0x200050BC / 0x200050C0 (C, L; fmt_dq); the covers are GUI
@ objects on the GUI heap. Never-brick: no flash, no save.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	K_R,		0		@ kinds: ohm (R, |Z|, X)
	.equ	K_C,		1		@ capacitance, nF
	.equ	K_L,		2		@ inductance, uH
	.equ	K_DQ,		3		@ D, Q
	.equ	K_TH,		4		@ theta, degrees
	.equ	K_MASK,		7		@ the kind bits of fmt_core's r3
	.equ	F_ZERO,		8		@ r3 flag: a finite negative value is shown as 0
	.equ	F_OL,		16		@ r3 flag: a finite negative value is shown as OL
	.equ	F_NEG,		F_ZERO + F_OL	@ the two rules for a negative value
	.equ	F_Z,		64		@ r3 flag: |Z| (fmt_limits: its error is the |Z| one alone)
	.equ	F_SP,		32		@ r3 flag: F_ZERO / F_OL is the series rule; swapped when
						@ 0x200011EC is not 0 (parallel values in use)
	.equ	EXP_MASK,	0x7F800000	@ exponent field: all ones = Inf or NaN
	.equ	GLYPHS,		0x200059A8	@ 2 rows x 8 glyph objects (ui_41.s 274)
	.equ	MAX_COUNT,	19999		@ D5: 4 1/2 digits

	.section .text.own.fmt,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ The wrappers (file header; revision 14). All: r0 = text, r1 = unit text, r2 = index
@   word address (the vendor interface); s0 = the value, except own_fmt_rz / own_fmt_dqs (r3 =
@   the address of the value word) and own_fmt_rs (0x200050B8). AAPCS: r0..r3, r12, s0..s15
@   changed.
@   own_fmt_rz - 0x0800D43C, the call row 0's cases 4 and 1 share (fn_0800d3d8): r3 = 0x200050C4
@     (|Z|, `addw` at 0x0800D406) or 0x200050B8 (R, `addw` at 0x0800D432): s0 = the word, then
@     own_fmt_z for 0x200050C4, else own_fmt_r.
@   own_fmt_rs - 0x0800D2E4, the secondary R: s0 = 0x200050B8 (the caller made s0 absolute,
@     ui_41.s 1350-1352; S2.2 takes the signed word), then own_fmt_r.
@   own_fmt_r - R in ohm (main row by own_fmt_rz, secondary, fmt_fn FK_OHM): a finite negative
@     value 0 in series, OL in parallel (0x200011EC).
@   own_fmt_z - |Z| in ohm (own_fmt_rz, fmt_fn FK_Z): a finite negative value 0 (never negative
@     on screens 1 and 2, revision 10).
@   own_fmt_x - X in ohm, signed (called only at 0x0800D32A, case 1 of 0x200011E8 with s0 =
@     0x200050C8, and by fmt_fn's FK_OHM_X, own/cmd.s).
@   own_fmt_c - C in nF: a finite negative value OL in series (Cs), 0 in parallel (Cp).
@   own_fmt_l - L in uH: a finite negative value 0 in series (Ls), OL in parallel (Lp).
@   own_fmt_dqs - 0x0800D356, the call row 1's cases 2 and 3 share (fn_0800d294): r3 = 0x200050D4
@     (D, `addw` at 0x0800D340) or 0x200050D0 (Q, `addw` at 0x0800D34C): s0 = the word, then
@     own_fmt_d for 0x200050D4, else own_fmt_q.
@   own_fmt_d - D: a negative value 0. own_fmt_q - Q: a negative value OL. Both through fmt_dq:
@     beside a main row C or L shown as 0, D OL and Q 0. own_fmt_th - theta, signed.
@ ----------------------------------------------------------------------------
	.global	own_fmt_rz
	.thumb_func
	.type	own_fmt_rz, %function
own_fmt_rz:
	vldr	s0, [r3]		@ the word the case chose
	ldr	r12, =V_Z
	cmp	r3, r12
	beq	own_fmt_z		@ case 4: |Z|
	b	own_fmt_r		@ case 1: R

	.global	own_fmt_rs
	.thumb_func
	.type	own_fmt_rs, %function
own_fmt_rs:
	ldr	r3, =V_R
	vldr	s0, [r3]		@ the signed R (series or parallel by 0x200011EC)
	.global	own_fmt_r
	.thumb_func
	.type	own_fmt_r, %function
own_fmt_r:
	movs	r3, #K_R + F_ZERO + F_SP	@ Rs below 0: 0; Rp below 0: OL
	b	fmt_core

	.global	own_fmt_z
	.thumb_func
	.type	own_fmt_z, %function
own_fmt_z:
	movs	r3, #K_R + F_ZERO + F_Z	@ |Z|: a negative shown as 0
	b	fmt_core

	.global	own_fmt_x
	.thumb_func
	.type	own_fmt_x, %function
own_fmt_x:
	movs	r3, #K_R		@ X: ohm, the sign kept
	b	fmt_core

	.global	own_fmt_c
	.thumb_func
	.type	own_fmt_c, %function
own_fmt_c:
	movs	r3, #K_C + F_OL + F_SP	@ Cs below 0: OL; Cp below 0: 0
	b	fmt_core

	.global	own_fmt_l
	.thumb_func
	.type	own_fmt_l, %function
own_fmt_l:
	movs	r3, #K_L + F_ZERO + F_SP	@ Ls below 0: 0; Lp below 0: OL
	b	fmt_core

	.global	own_fmt_dqs
	.thumb_func
	.type	own_fmt_dqs, %function
own_fmt_dqs:
	vldr	s0, [r3]		@ the word the case chose
	ldr	r12, =V_D
	cmp	r3, r12
	bne	own_fmt_q		@ case 3: Q
	.global	own_fmt_d		@ case 2: D
	.thumb_func
	.type	own_fmt_d, %function
own_fmt_d:
	movs	r3, #K_DQ + F_ZERO	@ D below 0: 0
	b	fmt_dq

	.global	own_fmt_q
	.thumb_func
	.type	own_fmt_q, %function
own_fmt_q:
	movs	r3, #K_DQ + F_OL	@ Q below 0: OL
					@ fall through to fmt_dq

@ ----------------------------------------------------------------------------
@ fmt_dq - D and Q beside a C or L shown as 0 (revision 15, owner 2026-11-24): own_fmt_d /
@   own_fmt_q's registers (s0 = D or Q, r0..r2 the vendor interface, r3 = K_DQ and its rule).
@   When the main row (byte 0x200011E4, fn_0800d3d8's case: 2 C, 3 L) is C or L, that value
@   (0x200050BC / 0x200050C0) is formatted by own_fmt_c / own_fmt_l into buffers on the stack;
@   when its text is a '0' followed only by '0' and '.' (the value shown as 0: a negative one by
@   the revision 14 rule, or one below the last place), D is given as +Inf and Q as 0, the limits
@   of D = 1 / Q as C or L goes to 0: the vendor's D / Q formatter 0x0800DD44 makes OL of +Inf
@   (bits 0x7F800000 >= 0x47C35000, "0L  ") and "0.0000" of 0. Otherwise D or Q as published.
@   Then fmt_core. The inner own_fmt_c / own_fmt_l call writes MF_MARK, which fmt_core writes
@   again. Stack: 24 bytes pushed + 24 bytes of buffers (text 8 at sp, unit 8 at sp + 8, index
@   word at sp + 16, the D / Q value at sp + 20), 8-aligned for fn_08010370.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_dq, %function
fmt_dq:
	push	{r0, r1, r2, r3, r4, lr}
	sub	sp, sp, #24
	vstr	s0, [sp, #20]		@ D or Q as published
	ldr	r0, =V_MAIN_ROW
	ldrsb	r4, [r0]
	cmp	r4, #2
	beq	.Ldq_c
	cmp	r4, #3
	bne	.Ldq_own		@ main row R or |Z|: D, Q as published
	ldr	r0, =V_L
	vldr	s0, [r0]
	mov	r0, sp
	add	r1, sp, #8
	add	r2, sp, #16
	bl	own_fmt_l		@ L as the main row shows it
	b	.Ldq_test
.Ldq_c:
	ldr	r0, =V_C
	vldr	s0, [r0]
	mov	r0, sp
	add	r1, sp, #8
	add	r2, sp, #16
	bl	own_fmt_c		@ C as the main row shows it
.Ldq_test:
	mov	r0, sp
	ldrb	r1, [r0], #1
	cmp	r1, #'0'
	bne	.Ldq_own		@ a digit 1..9 first (or a '-'): not 0
.Ldq_ch:
	ldrb	r1, [r0], #1
	cbz	r1, .Ldq_zero		@ the end: only '0' and '.' met
	cmp	r1, #'0'
	beq	.Ldq_ch
	cmp	r1, #'.'
	beq	.Ldq_ch
	b	.Ldq_own		@ another digit, or 'L' (OL): not 0
.Ldq_zero:
	ldr	r3, [sp, #36]		@ the pushed r3: K_DQ and its rule
	movs	r0, #0
	vmov	s0, r0			@ Q of a C or L shown as 0: 0
	tst	r3, #F_OL
	bne	.Ldq_go			@ Q (own_fmt_q's F_OL)
	mov	r0, #EXP_MASK
	vmov	s0, r0			@ D: +Inf, the vendor's OL
	b	.Ldq_go
.Ldq_own:
	vldr	s0, [sp, #20]		@ D or Q as published
.Ldq_go:
	add	sp, sp, #24
	pop	{r0, r1, r2, r3, r4, lr}
	b	fmt_core

	.global	own_fmt_th
	.thumb_func
	.type	own_fmt_th, %function
own_fmt_th:
	movs	r3, #K_TH
	b	fmt_core

@ ----------------------------------------------------------------------------
@ own_dfmt_* - the seven formatter calls of the two display rows (src/ui_41.s, .ifdef OWN) come
@   here; the host (own/cmd.s fmt_fn) keeps calling own_fmt_* with the raw value. Each loads the
@   value as its own_fmt_* would, names the quantity and the row, and goes to dfmt_hys with the
@   wrapper to call: row 0 (main) own_dfmt_rz (R / |Z| by r3), own_dfmt_c, own_dfmt_l; row 1
@   (secondary) own_dfmt_rs, own_dfmt_x, own_dfmt_dqs (D / Q by r3), own_dfmt_th.
@ dfmt_hys - the PREC display hold (v1.02.15; the 1.5-count hold for every speed was removed in
@   1.02.12): s0 = value, r0..r2 the vendor interface, r3 = the own_fmt_* to call, r12 = quantity id
@   1..8 + 0x100 for row 1. The new value is formatted first. At PREC, when the row showed the same
@   quantity last, its text had digits (N > 0), the new text is as long as the shown one (the digits
@   did not grow or shrink, same decimals), the new value is finite with the same sign, and
@   |new - shown| < 0.75 counts of the last digit shown, the shown value is formatted again, so
@   the text stays; otherwise the new value. One count: R, |Z|, C, L, X |shown| / N (no hold on a
@   text of 0); D, Q, theta (a fixed unit) 10^-decimals of the text, so "0.000" holds too (v1.02.42;
@   OL, no digit and no point, never holds). A negative D (shown as 0) is taken as +0 here, so its
@   sign does not break the hold. The row's state = quantity, value, N | length << 16 | decimals
@   << 24 (fmt_count, strlen of the text). AAPCS.
@ ----------------------------------------------------------------------------
	.equ	Q_R, 1
	.equ	Q_Z, 2
	.equ	Q_C, 3
	.equ	Q_L, 4
	.equ	Q_X, 5
	.equ	Q_D, 6
	.equ	Q_Q, 7
	.equ	Q_TH, 8
	.equ	ROW1, 0x100

	.global	own_dfmt_rz
	.thumb_func
	.type	own_dfmt_rz, %function
own_dfmt_rz:
	vldr	s0, [r3]		@ the word the case chose
	ldr	r12, =V_Z
	cmp	r3, r12
	ldr	r3, =own_fmt_r
	mov	r12, #Q_R
	bne	dfmt_hys		@ case 1: R
	ldr	r3, =own_fmt_z
	mov	r12, #Q_Z
	b	dfmt_hys		@ case 4: |Z|

	.global	own_dfmt_c
	.thumb_func
	.type	own_dfmt_c, %function
own_dfmt_c:
	ldr	r3, =own_fmt_c
	mov	r12, #Q_C
	b	dfmt_hys

	.global	own_dfmt_l
	.thumb_func
	.type	own_dfmt_l, %function
own_dfmt_l:
	ldr	r3, =own_fmt_l
	mov	r12, #Q_L
	b	dfmt_hys

	.global	own_dfmt_rs
	.thumb_func
	.type	own_dfmt_rs, %function
own_dfmt_rs:
	ldr	r3, =V_R
	vldr	s0, [r3]		@ the signed R, as own_fmt_rs
	ldr	r3, =own_fmt_r
	movw	r12, #Q_R + ROW1
	b	dfmt_hys

	.global	own_dfmt_x
	.thumb_func
	.type	own_dfmt_x, %function
own_dfmt_x:
	ldr	r3, =own_fmt_x
	movw	r12, #Q_X + ROW1
	b	dfmt_hys

	.global	own_dfmt_dqs
	.thumb_func
	.type	own_dfmt_dqs, %function
own_dfmt_dqs:
	vldr	s0, [r3]		@ the word the case chose
	ldr	r12, =V_D
	cmp	r3, r12
	ldr	r3, =own_fmt_q
	movw	r12, #Q_Q + ROW1
	bne	dfmt_hys		@ case 3: Q
	ldr	r3, =own_fmt_d
	movw	r12, #Q_D + ROW1
	b	dfmt_hys		@ case 2: D

	.global	own_dfmt_th
	.thumb_func
	.type	own_dfmt_th, %function
own_dfmt_th:
	ldr	r3, =own_fmt_th
	movw	r12, #Q_TH + ROW1
					@ fall through to dfmt_hys

	.thumb_func
	.type	dfmt_hys, %function
dfmt_hys:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	vpush	{d8}			@ 40 bytes: the stack stays 8-aligned
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	mov	r7, r3
	ldr	r8, =OWN_FUNC + MF_HYS0
	tst	r12, #ROW1
	it	ne
	addne	r8, r8, #MF_HYS1 - MF_HYS0
	and	r9, r12, #0xFF		@ r9 = quantity id
	vmov.f32	s16, s0		@ s16 = the value to format
	cmp	r9, #Q_D
	bne	.Ldh_fmt
	vcmpe.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	bhi	.Ldh_fmt		@ D above 0 (or NaN): as it is
	movs	r0, #0
	vmov	s16, r0			@ D below 0 or -0: +0, the text own_fmt_d shows (v1.02.42)
.Ldh_fmt:
	bl	dh_fmt			@ the new value's text
	ldr	r0, =OWN_ENG
	ldr	r1, [r0, #EN_BERR]
	ldr	r2, =OWN_FUNC + MF_HYS0
	cmp	r8, r2
	ite	eq
	streq	r1, [r0, #EN_BE0]
	strne	r1, [r0, #EN_BE1]
	bl	dh_nl
	mov	r10, r0			@ r10 = N | length << 16 of it
	ldr	r0, =V_SPEED
	ldr	r0, [r0]
	cmp	r0, #SPEED_PREC
	bne	.Ldh_new		@ FAST: every value shows
	ldr	r0, [r8, #HYS_ID]
	cmp	r0, r9
	bne	.Ldh_new		@ another quantity (or none) shown last
	ldr	r1, [r8, #HYS_NL]
	lsr	r2, r1, #16
	cmp	r2, r10, lsr #16
	bne	.Ldh_new		@ another length or other decimals: the digits changed, no hold
	uxth	r0, r1			@ r0 = N of the text shown
	lsr	r1, r1, #24		@ r1 = its decimals
	cmp	r9, #Q_D
	bhs	.Ldh_fix
	cbz	r0, .Ldh_new		@ R .. X: OL or a text of 0 shown: no hold
	b	.Ldh_val
.Ldh_fix:
	orrs	r2, r0, r1
	beq	.Ldh_new		@ D, Q, theta: OL shown (no digit, no point): no hold
	cmp	r1, #4
	bhi	.Ldh_new		@ more decimals than the vendor's 4: not a display text
.Ldh_val:
	vmov	r3, s16
	and	r2, r3, #0x7F800000
	cmp	r2, #0x7F800000
	beq	.Ldh_new		@ Inf or NaN: as it is (OL)
	vldr	s1, [r8, #HYS_VAL]	@ s1 = the value shown
	vmov	r2, s1
	eors	r2, r2, r3
	bmi	.Ldh_new		@ the sign changed
	vsub.f32	s2, s16, s1
	vabs.f32	s2, s2		@ |new - shown|
	cmp	r9, #Q_D
	bhs	.Ldh_place
	vabs.f32	s3, s1
	vmov	s4, r0
	vcvt.f32.u32	s4, s4
	vdiv.f32	s3, s3, s4	@ one count: |shown| / N
	b	.Ldh_cnt
.Ldh_place:
	ldr	r2, =fmt_place
	add	r2, r2, r1, lsl #2
	vldr	s3, [r2]		@ one count: 10^-decimals (D, Q, theta)
.Ldh_cnt:
	vmov.f32	s5, #0.75
	vmul.f32	s3, s3, s5	@ 0.75 counts
	vcmpe.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	bge	.Ldh_new		@ moved by 0.75 counts or more: the new value
	vmov.f32	s16, s1		@ within: the value shown stays, its text again
	bl	dh_fmt
	b	.Ldh_out
.Ldh_new:
	str	r9, [r8, #HYS_ID]
	vstr	s16, [r8, #HYS_VAL]
	str	r10, [r8, #HYS_NL]
.Ldh_out:
	vpop	{d8}
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

@ dh_fmt - dfmt_hys: the value s16 formatted by r7 into r4 / r5 / r6, MF_DISP 1 around it. AAPCS
@   (8 bytes pushed: the stack stays 8-aligned for fmt_core).
	.thumb_func
	.type	dh_fmt, %function
dh_fmt:
	push	{r3, lr}
	ldr	r0, =OWN_FUNC
	movs	r1, #1
	str	r1, [r0, #MF_DISP]	@ the display digit rules for this call
	ldr	r0, =OWN_ENG
	movs	r1, #0
	str	r1, [r0, #EN_BERR]
	vmov.f32	s0, s16
	mov	r0, r4
	mov	r1, r5
	mov	r2, r6
	blx	r7			@ the wrapper: text, unit, index, MF_MARK
	ldr	r0, =OWN_FUNC
	movs	r1, #0
	str	r1, [r0, #MF_DISP]
	pop	{r3, pc}

@ dh_nl - dfmt_hys: r0 = N of the text r4 (fmt_count) | its length << 16 | its decimals << 24.
	.thumb_func
	.type	dh_nl, %function
dh_nl:
	push	{r3, lr}
	mov	r0, r4
	bl	fmt_count		@ r0 = N, r1 = decimals
	lsl	r3, r1, #24
	movs	r1, #0
.Ldn_len:
	ldrb	r2, [r4, r1]
	cbz	r2, .Ldn_end
	adds	r1, r1, #1
	b	.Ldn_len
.Ldn_end:
	orr	r0, r0, r1, lsl #16
	orr	r0, r0, r3
	pop	{r3, pc}
	.ltorg

@ ----------------------------------------------------------------------------
@ fmt_core - the wrappers' work (file header): s0 = value, r0 = text, r1 = unit text, r2 = index
@   word address, r3 = kind K_* plus the rule for a negative value, F_ZERO (0) or F_OL (OL) or
@   none (X, theta), plus F_SP for R, C, L (the rule is the series one; with 0x200011EC not 0 the
@   two are swapped). Register use: r4 text, r5 unit, r6 index address, r7 kind, r8 OWN_FUNC, r9
@   marker, r10 the rule F_ZERO / F_OL / 0 (until the vendor call; fmt_reduce changes r10); s16
@   the value, s17 its magnitude. First fmt_lowz (revision 14 rule 2): OL for every kind at 60 /
@   100 / 120 Hz with |Z| above 1e7. Then, for R, C, L: not finite is OL (no number to show); a
@   finite value below 0 is OL with F_OL; with F_ZERO it is replaced by +0 in s16 and s17 before
@   the range test, so all that follows sees 0: not OL (0 <= fmt_hard), marked (0 lies below every
@   fmt_spec lower limit, and 60 Hz is always marked), the vendor's text of 0 (0x0800E028: 0 <
@   0x40ffff97, "%0.4f", "0.0000", index 5; 0x0800DB24: 0 <= 0xbb03126f and 0 < 0x3f4ccccd, 0 *
@   1000 with "%0.1f", "0.0", "pF", index 1; 0x0800DE2C: 0 below 80, "%0.1f", "0.0", "uH", index
@   3), fmt_reduce keeps it (0 counts), and no '-' (s16 = 0 is not below 0). D, Q at .Lfc_plain
@   the same with the vendor's text of 0 "0.0000". -0.0 is not below 0 either way: it was already
@   shown without a sign.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_core, %function
fmt_core:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	vpush	{d8, d9}		@ 48 bytes: the stack stays 8-aligned for fn_08010370
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	and	r7, r3, #K_MASK		@ r7 = kind
	and	r10, r3, #F_NEG + F_Z	@ r10 = F_ZERO, F_OL or 0 (+ F_Z for |Z|)
	tst	r3, #F_SP
	beq	.Lfc_rule		@ no series / parallel pair (|Z|, X, D, Q, theta)
	ldr	r0, =V_SERPAR
	ldr	r0, [r0]
	cbz	r0, .Lfc_rule		@ series values in use: the rule as given
	eor	r10, r10, #F_NEG	@ parallel (Rp, Cp, Lp): 0 and OL swapped
.Lfc_rule:
	ldr	r8, =OWN_FUNC
	movs	r9, #0			@ r9 = marker
	str	r9, [r8, #MF_MARK]
	vmov.f32	s16, s0
	vabs.f32	s17, s0
	bl	fmt_lowz		@ r0 = 1: 60 / 100 / 120 Hz and |Z| above 1e7
	cmp	r0, #0
	bne	.Lfc_ol			@ beyond the specified impedance: OL (revision 14 rule 2)
	cmp	r7, #K_L
	bhi	.Lfc_plain		@ D, Q, theta: the vendor formatter as it is
	vmov	r0, s16
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lfc_ol			@ Inf or NaN: OL
	cmp	r10, #0
	beq	.Lfc_range		@ X: the sign is kept
	vcmpe.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	bge	.Lfc_range		@ R, C, L not below 0: as they are
	tst	r10, #F_OL
	bne	.Lfc_ol			@ Rp, Cs, Lp below 0: OL (revision 14 rule 1)
	movs	r0, #0
	vmov	s16, r0			@ Rs, Cp, Ls, |Z| below 0: shown as +0
	vmov	s17, r0
.Lfc_range:
	ldr	r1, =fmt_hard
	add	r1, r1, r7, lsl #2
	vldr	s1, [r1]
	vcmpe.f32	s17, s1
	vmrs	APSR_nzcv, fpscr
	bgt	.Lfc_ol			@ above the measurement range: OL
	bl	fmt_column		@ r0 = column 0..3 of the frequency now, or -1
	movs	r9, #1			@ no column (60 Hz): marked
	cmp	r0, #0
	blt	.Lfc_vendor
	ldr	r1, =fmt_spec
	add	r0, r0, r7, lsl #2	@ entry = 4 kind + column
	add	r1, r1, r0, lsl #3	@ 8 bytes per entry: lower, upper
	vldr	s1, [r1]
	vldr	s2, [r1, #4]
	vcmpe.f32	s17, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lfc_vendor		@ below the specified range: marked
	vcmpe.f32	s17, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lfc_vendor		@ above it: marked
	movs	r9, #0			@ inside the accuracy table
.Lfc_vendor:
	vmov.f32	s0, s17		@ the vendor formatter gets the magnitude
	b	.Lfc_call
.Lfc_plain:
	cmp	r10, #0
	beq	.Lfc_plainv		@ theta: the sign kept
	ldr	r0, [r8, #MF_DISP]
	tst	r10, #F_OL
	it	ne
	cmpne	r0, #0
	beq	.Lfc_dq			@ not Q, or for USB
	mov	r0, r4
	vmov.f32	s0, s16
	bl	ne_q_text		@ the display: ">2200", the least a high Q can be (eng_q.c); no unit, not marked
	cbz	r0, .Lfc_dq
	movs	r0, #0
	strb	r0, [r5]
	str	r0, [r6]
	b	.Lfc_mark
.Lfc_dq:
	vcmpe.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	bpl	.Lfc_plainv		@ D, Q not below 0 (or NaN: N clear): as they are
	tst	r10, #F_OL
	bne	.Lfc_ol			@ Q below 0: OL (revision 14 rule 1)
	movs	r0, #0
	vmov	s16, r0			@ D below 0: shown as +0 ("0.0000", fn_0800dd44 "%0.4f")
.Lfc_plainv:
	vmov.f32	s0, s16
.Lfc_call:
	ldr	r3, =fmt_vendor
	ldr	r3, [r3, r7, lsl #2]
	ldr	r0, [r8, #MF_DISP]
	cbz	r0, .Lfc_blx		@ USB texts: the vendor's
	cmp	r7, #K_C
	it	eq
	ldreq	r3, =own_c_disp		@ the display: units of 1 .. 999 (uF up to 9999)
	cmp	r7, #K_R
	it	eq
	ldreq	r3, =own_r_disp		@ the display: below 1 ohm in mohm
.Lfc_blx:
	mov	r0, r4
	mov	r1, r5
	mov	r2, r6
	blx	r3
	ldrb	r0, [r4, #0]
	cmp	r0, #'0'
	bne	.Lfc_digits
	ldrb	r0, [r4, #1]
	cmp	r0, #'L'
	beq	.Lfc_out_nomark		@ the vendor's own OL (D / Q at 1e5, theta at 360)
.Lfc_digits:
	bl	fmt_limits		@ MF_RMAXC / MF_RMAXD for this call
	movs	r0, #4
.Lfc_red:
	push	{r0, r1}
	bl	fmt_reduce		@ S2.4: r0 = 1 when the text was printed with a decimal less
	mov	r2, r0
	pop	{r0, r1}
	cbz	r2, .Lfc_red_end
	subs	r0, r0, #1
	bne	.Lfc_red
.Lfc_red_end:
	cmp	r7, #K_L
	bhi	.Lfc_mark		@ D, Q, theta: no sign of ours (theta keeps the vendor's)
	vcmpe.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	bge	.Lfc_mark		@ not negative (R, C, L, |Z| always: 0 or OL above): no sign
	mov	r0, r4
	bl	fmt_len			@ r0 = length
	cmp	r0, #7
	bhs	.Lfc_ol			@ no room for the sign in 7 characters: OL
	add	r1, r4, r0		@ r1 = the terminating 0
.Lfc_shift:
	ldrb	r2, [r1]
	strb	r2, [r1, #1]		@ one place right, the 0 first
	cmp	r1, r4
	beq	.Lfc_sign
	subs	r1, r1, #1
	b	.Lfc_shift
.Lfc_sign:
	movs	r0, #'-'
	strb	r0, [r4]
.Lfc_mark:
	bl	fmt_pad			@ the display: a blank after a text without '.'
	str	r9, [r8, #MF_MARK]
	b	.Lfc_ret
.Lfc_ol:
	ldr	r0, =0x20204C30		@ "0L  "
	str	r0, [r4]
	movs	r0, #0
	strb	r0, [r4, #4]
	strb	r0, [r5]		@ unit text empty
	str	r0, [r6]		@ index 0 (the callers hide the unit picture)
.Lfc_out_nomark:
	movs	r0, #0
	str	r0, [r8, #MF_MARK]
.Lfc_ret:
	vpop	{d8, d9}
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

@ ----------------------------------------------------------------------------
@ fmt_lowz - revision 14 rule 2: r0 = 1 when the published |Z| 0x200050C4 lies above the limit,
@   else 0 (an unordered compare, a NaN |Z|, gives 0). At 60, 100 and 120 Hz the limit is 1e7 ohm
@   (fmt_spec's R upper limit of the 100 Hz column, the highest impedance the manual specifies at
@   100 Hz; 120 Hz takes that column and 60 Hz has none); at any other frequency f (v1.02.44) the
@   impedance of 1 pF, 1 / (2 pi f 1 pF), the smallest C the manual specifies there: empty clips
@   read OL in every C part type, not 0.0 pF. In Func C: that of 0.5 pF at every frequency, the three
@   low ones too (a 220 pF at 60 Hz and a 1 pF read OL before). In Func R: above R_FAR, or above that limit and
@   45 degrees or more off. A leaf; changes r0, r1, s1, s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_lowz, %function
fmt_lowz:
	ldr	r1, =V_FUNC
	ldr	r0, [r1]
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	cmp	r0, #2			@ Func C: one limit in pF at every frequency
	mov	r0, #0
	beq	.Llz_c
	cmp	r1, #60
	beq	.Llz_z
	cmp	r1, #100
	beq	.Llz_z
	cmp	r1, #120
	beq	.Llz_z
.Llz_c:
	cbz	r1, .Llz_ret		@ no frequency: no limit
	vmov	s2, r1
	vcvt.f32.u32	s2, s2		@ f
	ldr	r1, =fmt_c1p
	vldr	s1, [r1]
	vdiv.f32	s2, s1, s2	@ the impedance of 1 pF at f
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cmp	r1, #2
	it	eq
	vaddeq.f32	s2, s2, s2	@ Func C: of 0.5 pF
	b	.Llz_cmp
.Llz_z:
	ldr	r1, =fmt_spec
	vldr	s2, [r1, #4]		@ 1e7: R upper limit, 100 Hz column
.Llz_cmp:
	ldr	r1, =V_Z
	vldr	s1, [r1]
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	it	gt
	movgt	r0, #1
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cmp	r1, #1
	bne	.Llz_ret
	ldr	r1, =R_FAR		@ Func R: OL above R_FAR; below it only what is no resistor (45 degrees and more: empty sockets)
	vmov	s2, r1
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Llz_far
	ldr	r1, =V_THETA
	vldr	s1, [r1]
	vabs.f32	s1, s1
	ldr	r1, =0x42340000		@ 45.0
	vmov	s2, r1
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	it	le
	movle	r0, #0
	bx	lr
.Llz_far:
	movs	r0, #1
.Llz_ret:
	bx	lr

@ ----------------------------------------------------------------------------
@ fmt_column - r0 = the accuracy-table column of the frequency word 0x20001144: 0 for 100 and
@   120 Hz, 1 for 1 kHz, 2 for 10 kHz, 3 for 100 kHz, -1 for any other (60 Hz). Changes r1..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_column, %function
fmt_column:
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	ldr	r2, =fmt_freqs
	movs	r0, #0
.Lcl_next:
	ldr	r3, [r2, r0, lsl #2]
	cmp	r3, r1
	beq	.Lcl_found
	adds	r0, r0, #1
	cmp	r0, #5
	blo	.Lcl_next
	mov	r0, #-1
	bx	lr
.Lcl_found:
	ldr	r2, =fmt_cols
	ldrb	r0, [r2, r0]
	bx	lr

@ ----------------------------------------------------------------------------
@ fmt_len - r0 = the length of the 0-terminated text at r0. Changes r1, r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_len, %function
fmt_len:
	mov	r1, r0
.Lln_next:
	ldrb	r2, [r1], #1
	cmp	r2, #0
	bne	.Lln_next
	subs	r0, r1, r0
	subs	r0, r0, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ fmt_count - r0 = text: r0 = N, the digits of the text read as one integer ('-', '.', letters
@   and spaces skipped; OL "0L  " and every text of 0 give 0), r1 = the digits after its point.
@   Changes r2, r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_count, %function
fmt_count:
	mov	r12, r0
	movs	r0, #0			@ r0 = N
	movs	r1, #0			@ r1 = decimals
	movs	r2, #0			@ r2 = 1 after the point
.Lct_ch:
	ldrb	r3, [r12], #1
	cbz	r3, .Lct_end
	cmp	r3, #'.'
	bne	.Lct_dig
	movs	r2, #1
	b	.Lct_ch
.Lct_dig:
	subs	r3, r3, #'0'
	cmp	r3, #9
	bhi	.Lct_ch			@ '-' or another character: not a digit
	add	r0, r0, r0, lsl #2	@ N = 10 N + digit
	add	r0, r3, r0, lsl #1
	adds	r1, r1, r2
	b	.Lct_ch
.Lct_end:
	bx	lr

@ ----------------------------------------------------------------------------
@ fmt_reduce - S2.4 on the text at r4 (fmt_core's registers: r6 index address, r7 kind, s16 / s17
@   value / magnitude): N = the digits of the text read as one integer, d = the digits after its
@   point. N > 19,999 and d > 0: the text is printed again with d - 1 decimals from the value in
@   the unit the vendor formatter chose (its index word: fmt_scale; the magnitude for R, C, L, the
@   value for D, Q, theta), by fn_08010370 as the vendor formatters print, into the text cleared
@   to 8 zero bytes first. One exception: C in uF with 1 decimal (the vendor's "%0.1f" range,
@   2000.0 .. 7999.9 uF above 19,999 counts) would be left without a '.', which fn_0800d14c
@   places 33 px further right, over the unit picture (meter, 2026-11-23); it is printed in mF
@   with 3 decimals, unit text "mF" at r5 and index 4 at r6, as the vendor's next range. An
@   index without an entry (0xFF) leaves the text. Changes r0..r3, r10, r12, s0..s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_reduce, %function
fmt_reduce:
	push	{r3, lr}		@ 8 bytes: the stack stays 8-aligned
	mov	r0, r4
	bl	fmt_count		@ r0 = N, r1 = decimals
	cmp	r1, #0
	beq	.Lrd_ret		@ no decimal left to drop
	ldr	r12, =OWN_FUNC
	ldr	r3, [r12, #MF_RMAXD]
	cmp	r1, r3
	bhi	.Lrd_go			@ more decimals than this quantity shows
	ldr	r3, [r12, #MF_RMAXC]
	cmp	r0, r3
	bls	.Lrd_ret		@ within the count limit: kept
.Lrd_go:
	cmp	r1, #4
	bhi	.Lrd_ret		@ more than the vendor's 4 decimals: not a vendor text
	ldr	r0, [r6]		@ the unit index the formatter stored
	cmp	r0, #7
	bhi	.Lrd_ret
	ldr	r2, =fmt_scale
	add	r2, r2, r7, lsl #3	@ 8 entries per kind
	ldrb	r0, [r2, r0]		@ r0 = scale code
	cmp	r0, #3
	bhi	.Lrd_ret		@ no entry
	cmp	r7, #K_C
	bne	.Lrd_val
	cmp	r0, #1
	bne	.Lrd_val
	cmp	r1, #1
	bne	.Lrd_val
	ldr	r12, =OWN_FUNC
	ldr	r12, [r12, #MF_DISP]
	cmp	r12, #0
	bne	.Lrd_val		@ the display keeps uF (fmt_pad places the text)
	movs	r0, #'m'		@ C in uF with one decimal (2000.0 .. 7999.9 uF, the vendor's
	strb	r0, [r5, #0]		@ "%0.1f" range): no decimal would be left and the row draw
	movs	r0, #'F'		@ fn_0800d14c places a text without '.' 33 px further right,
	strb	r0, [r5, #1]		@ over the unit picture; printed in mF with 3 decimals
	movs	r0, #0			@ instead (the vendor's next unit: text "mF", index 4)
	strb	r0, [r5, #2]
	movs	r0, #4
	str	r0, [r6]
	movs	r0, #2			@ scale code 2: / 1e6
	movs	r1, #4			@ 3 decimals after the decrement below
.Lrd_val:
	vmov.f32	s0, s17		@ R, C, L: the magnitude
	cmp	r7, #K_L
	bls	.Lrd_scale
	vmov.f32	s0, s16		@ D, Q, theta: the value
.Lrd_scale:
	ldr	r2, =fmt_kilo
	vldr	s1, [r2]		@ 1000
	vldr	s2, [r2, #4]		@ 1e6
	cmp	r0, #1
	bne	.Lrd_s2
	vdiv.f32	s0, s0, s1	@ / 1000 (kohm, uF, mH)
	b	.Lrd_print
.Lrd_s2:
	cmp	r0, #2
	bne	.Lrd_s3
	vdiv.f32	s0, s0, s2	@ / 1e6 (Mohm, mF, H)
	b	.Lrd_print
.Lrd_s3:
	cmp	r0, #3
	bne	.Lrd_print		@ code 0: the base unit
	vmul.f32	s0, s0, s1	@ * 1000 (pF)
.Lrd_print:
	movs	r0, #0			@ all 8 text bytes 0 first: the shorter text leaves no
	movs	r2, #7			@ bytes of the old one after its terminating 0 (the row
.Lrd_clr:				@ draw reads all 7 places, the host record sends 8)
	strb	r0, [r4, r2]
	subs	r2, r2, #1
	bpl	.Lrd_clr
	subs	r1, r1, #1		@ one decimal less
	ldr	r2, =fmt_formats
	add	r10, r2, r1, lsl #3	@ r10 = "%0.<d-1>f"
	vmov	r0, s0
	bl	float_to_double
	mov	r2, r0
	mov	r3, r1			@ r2:r3 = the double (as the vendor formatters pass it)
	mov	r1, r10
	mov	r0, r4
	bl	fn_08010370
	movs	r0, #1			@ printed again
	pop	{r3, pc}
.Lrd_ret:
	movs	r0, #0			@ kept
	pop	{r3, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ fmt_limits - fmt_core's registers (r7 kind, r10 the rule, s16 value): MF_RMAXC / MF_RMAXD for
@   fmt_reduce. USB and every caller but the display (MF_DISP 0): 19,999 counts, 4 decimals (S2.4
@   as before). The display (the accuracy of the meter): 9,999 counts (4 digits)
@   for R, C, L, |Z|, X (in PREC fewer when the standard error is larger: at most 1 / (2 e)
@   counts, at least 99, v1.02.13); D 3 decimals; Q 1 decimal below 100, none from 100; theta 1
@   decimal. In PREC D, Q and theta follow the standard error too (v1.02.42). Two errors (meas.s
@   prec_se, v1.02.46): r = PR_SER of |Z| (relative), p = EN_SEP of the phase (radians). D's error
@   is p: D 2 decimals when 2 p > 0.001; theta none when 2 x 57.3 p > 0.1 degree; Q (dQ = Q^2 dD)
@   the count rule with e = Q p. |Z|: e = r. R: e = sqrt(r^2 + (Q p)^2) (Rs = |Z| cos theta; the
@   ESR of a capacitor is set by the phase); C, L, X: e = sqrt(r^2 + (D p)^2).
@   Changes r0, r1, r12, s0..s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fmt_limits, %function
fmt_limits:
	movw	r0, #MAX_COUNT
	movs	r1, #4
	ldr	r12, [r8, #MF_DISP]
	cmp	r12, #0
	beq	.Lfl_set
	movw	r0, #9999
	ldr	r12, =OWN_ENG
	vldr	s1, [r12, #EN_SEP]	@ s1 = p
	ldr	r12, =OWN_PREC
	vldr	s0, [r12, #PR_SER]	@ s0 = r (both 0: not PREC, or no spread yet)
	ldr	r12, =fmt_sel
	cmp	r7, #K_DQ
	blo	.Lfl_rcl		@ R, C, L: 4 digits
	vmov.f32	s0, s1		@ D, Q, theta: the phase error (flags kept)
	bhi	.Lfl_th
	tst	r10, #F_OL
	bne	.Lfl_q
	movs	r1, #3			@ D: 3 decimals, 2 when 2 PR_SER > 0.001
	vldr	s1, [r12]
	b	.Lfl_dec
.Lfl_th:
	movs	r1, #1			@ theta: 0.1 degree, none when 2 x 57.3 PR_SER > 0.1
	vldr	s1, [r12, #4]
.Lfl_dec:
	ldr	r12, =OWN_ENG
	vstr	s0, [r12, #EN_BERR]	@ for the settling bar
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	gt
	subgt	r1, r1, #1		@ (NaN: unordered, not gt: kept)
	b	.Lfl_set
.Lfl_q:
	movs	r1, #1			@ Q: 1 decimal ...
	vmov.f32	s1, #10.0
	vmul.f32	s1, s1, s1	@ 100
	vabs.f32	s2, s16
	vcmpe.f32	s2, s1
	vmrs	APSR_nzcv, fpscr
	it	ge
	movge	r1, #0			@ ... none from 100
	vmul.f32	s0, s0, s2	@ Q's relative error: Q x p
	b	.Lfl_cnt
.Lfl_rcl:
	cmp	r7, #K_R
	bne	.Lfl_td			@ C, L: t = D
	tst	r10, #F_Z
	bne	.Lfl_cnt		@ |Z|: r
	ldr	r12, =V_Q
	cmp	r10, #0
	bne	.Lfl_t			@ R: t = Q
.Lfl_td:
	ldr	r12, =V_D		@ X, C, L: t = D
.Lfl_t:
	vldr	s2, [r12]
	vabs.f32	s2, s2
	vmul.f32	s2, s2, s1	@ t p
	vmul.f32	s2, s2, s2
	vmla.f32	s2, s0, s0
	vsqrt.f32	s0, s2		@ e = sqrt(r^2 + (t p)^2)
.Lfl_cnt:				@ PREC (v1.02.13): no digit finer than 2 standard errors,
					@ counts <= 1 / (2 e), at least 99
	ldr	r12, =OWN_ENG
	vstr	s0, [r12, #EN_BERR]	@ for the settling bar
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lfl_set		@ 0 (not PREC, no spread yet) or NaN: 4 digits
	vmov.f32	s1, #0.5
	vdiv.f32	s0, s1, s0
	vcvt.u32.f32	s0, s0
	vmov	r12, s0
	cmp	r12, r0
	it	lo
	movlo	r0, r12
	cmp	r0, #99
	it	lo
	movlo	r0, #99
.Lfl_set:
	str	r0, [r8, #MF_RMAXC]
	str	r1, [r8, #MF_RMAXD]
	bx	lr

@ fmt_pad - fmt_core's registers: on the display (MF_DISP), a text without '.' and without 'L'
@   (OL) and shorter than 7 gets a blank after it. fn_0800d14c draws a text with a '.' 33 px
@   further left (the point is narrower than a digit), so a whole number ("1000" uF, Q "230")
@   would sit over the unit picture; the blank (its index 13 image is empty) puts its last digit
@   where the last digit of a text with a point is. fmt_count skips the blank. Changes r0..r3.
	.thumb_func
	.type	fmt_pad, %function
fmt_pad:
	ldr	r0, [r8, #MF_DISP]
	cbz	r0, .Lpd_ret
	movs	r1, #0			@ r1 = length
.Lpd_ch:
	ldrb	r2, [r4, r1]
	cbz	r2, .Lpd_end
	cmp	r2, #'.'
	beq	.Lpd_ret
	cmp	r2, #'L'
	beq	.Lpd_ret
	adds	r1, r1, #1
	b	.Lpd_ch
.Lpd_end:
	cmp	r1, #7
	bhs	.Lpd_ret
	cbz	r1, .Lpd_ret
	movs	r2, #' '
	strb	r2, [r4, r1]
	adds	r1, r1, #1
	movs	r2, #0
	strb	r2, [r4, r1]
.Lpd_ret:
	bx	lr

@ own_c_disp - the display's C formatter (fmt_core with MF_DISP, in place of 0x0800DB24): s0 = C
@   in nF (fmt_core gives the magnitude), r0 = text, r1 = unit text, r2 = index word, as the
@   vendor's. Units so the value reads 1 .. 999: pF below 1 nF ("%0.2f" below 100 pF, then "%0.1f"), nF
@   below 1000 nF, uF below 10,000 uF (1000 uF, not 1 mF), mF up to the vendor's
@   end (120 mF); the vendor's decimals per decade (fmt_reduce then keeps 4 digits) and its unit
@   texts / indexes (1 pF, 2 nF, 3 uF, 4 mF: fmt_scale). The vendor's OL rule for a value whose
@   bits lie above 0xBB03126F, and above the table. AAPCS.
	.section .text.own.fmtC,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
	.global	own_c_disp
	.thumb_func
	.type	own_c_disp, %function
own_c_disp:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	vmov	r0, s0
	ldr	r1, =0xBB03126F
	cmp	r0, r1
	bhi	.Lcd_ol
	vabs.f32	s0, s0
	ldr	r7, =cdisp_tab
.Lcd_find:
	ldr	r0, [r7]
	cbz	r0, .Lcd_ol		@ above the last entry
	vldr	s1, [r7]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lcd_found
	adds	r7, r7, #20
	b	.Lcd_find
.Lcd_found:
	vldr	s1, [r7, #4]
	vmul.f32	s0, s0, s1
	vmov	r0, s0
	bl	float_to_double
	mov	r2, r0
	mov	r3, r1
	ldr	r1, [r7, #8]
	mov	r0, r4
	bl	fn_08010370
	mov	r0, r5
	ldr	r1, [r7, #12]
	bl	string_copy
	ldr	r0, [r7, #16]
	str	r0, [r6]
	pop	{r4, r5, r6, r7, r8, pc}
.Lcd_ol:
	ldr	r0, =0x20204C30		@ "0L  "
	str	r0, [r4]
	movs	r0, #0
	strb	r0, [r4, #4]
	strb	r0, [r5]
	str	r0, [r6]
	pop	{r4, r5, r6, r7, r8, pc}
	.ltorg

@ ----------------------------------------------------------------------------
@ own_r_disp - the display's ohm formatter: fn_0800e028's interface (s0, r0
@   text, r1 unit text, r2 index word). Below 1 ohm (magnitude): the value in mohm, "%0.3f" below
@   10, "%0.2f" below 100, else "%0.1f", unit "m" + ohm, index 4 (the vendor's unused mohm picture
@   0x08036b24); the sign word 0x20001198 as the vendor. Else (also NaN): fn_0800e028.
@ ----------------------------------------------------------------------------
	.section .text.own.fmtR,"ax",%progbits	@ hole-sized piece (link_units.ld)
	.p2align 2
	.thumb_func
	.type	own_r_disp, %function
own_r_disp:
	vabs.f32	s1, s0
	vmov.f32	s2, #1.0
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bhs	.Lrdp_vendor		@ 1 ohm and above, or NaN
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	ldr	r2, =0x2000057C
	movs	r3, #0
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	bcs	.Lrdp_sign
	ldr	r0, [r2, #0xC1C]
	cmp	r0, #2
	beq	.Lrdp_sign
	movs	r3, #1
	vneg.f32	s0, s0
.Lrdp_sign:
	str	r3, [r2, #0xC1C]	@ word 0x20001198, as fn_0800e028
	ldr	r0, =fmt_kilo
	vldr	s1, [r0]
	vmul.f32	s0, s0, s1	@ mohm
	vabs.f32	s1, s0
	ldr	r1, =fmt_formats + 24	@ "%0.3f"
	vmov.f32	s2, #10.0
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	blo	.Lrdp_print
	subs	r1, r1, #8		@ "%0.2f"
	vmul.f32	s2, s2, s2	@ 100
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	blo	.Lrdp_print
	subs	r1, r1, #8		@ "%0.1f"
.Lrdp_print:
	push	{r1}
	vmov	r0, s0
	bl	float_to_double
	mov	r2, r0
	mov	r3, r1
	pop	{r1}
	mov	r0, r4
	bl	fn_08010370
	mov	r0, r5
	ldr	r1, =rdp_unit
	bl	string_copy
	movs	r0, #4
	str	r0, [r6]
	pop	{r4, r5, r6, pc}
.Lrdp_vendor:
	b.w	fn_0800e028
	.ltorg
rdp_unit:
	.byte	'm', 0xCE, 0xA9, 0
	.p2align 1

@ ----------------------------------------------------------------------------
@ own_row_draw - replaces bl fn_0800d14c at 0x0800D380 (row 1) and 0x0800D4B8 (row 0):
@   r0 = row 0 / 1, r1 = text. fn_0800d14c(row, text), then by MF_MARK (the formatter of this
@   row ran just before, in fn_0800d3d8 / fn_0800d294):
@   1 - every non-zero glyph object of the row (0x200059A8 + 32 row + 4 i, i = 0..6) gets an
@     amber multiply cover shown, except a glyph showing the blank image d_08036040 (index 13 of
@     fn_0800d14c, the places after the text; every pixel alpha 0), whose cover is hidden: there
@     the cover would multiply what lies under the glyph (the unit picture 0x2000021C, f30,
@     2026-11-22); MF_ROW<row> = 1;
@   0 - when MF_ROW<row> is 1, the cover of every glyph that has one is hidden; MF_ROW<row> = 0.
@   MF_MARK is cleared after it is read (a row without a formatter call, the vendor's default
@   case, is then never marked by a stale value). AAPCS.
@ Why a cover and not the image recolour (keys 0x47 / 0x48, fn_08024f78): the digit images
@   0..9 and "L" of fn_0800d14c have palettes whose every used entry has alpha 0xFF and a
@   black background (the vendor's cf 10 pictures; the palette alpha becomes the mask byte in
@   fn_080214b4 / fn_080215f4), and the recolour of fn_0801f980 turns every
@   pixel into (colour w + pixel (255 - w)) 0x8081 >> 23 per channel without touching the mask:
@   at w = 0xFF the whole 28 x 47 rectangle is the colour (the meter's solid blocks, 2026-11-22),
@   and no w keeps the black black (pixel 0 gives colour w / 255).
@ The cover: a base object (fn_08023678, class 0x0804FCFC: bits 2-3 of its class byte +0x18 are
@   2, so fn_08025494 gives 0 and fn_080234ac puts it in no key group) as the only child of the
@   glyph (fn_0800ca2c creates the glyphs without children, fn_0800d14c gives them none):
@   background colour amber (key 0x20, rgb_to_565_0801d792(0xFD, 0xD0, 0x1B), the vendor's
@   highlight of ui_43.s 1146-1149), background opacity 0xFF (key 0x21), radius 0 (key 0x0B),
@   border width 0 (key 0x32) and blend mode 3 (key 0x67, fn_08026342). Key 0x67 carries the
@   layer flag 0x10 (d_08050c98), so fn_08025d34 sets layer type 1; fn_08028ed4 then draws the
@   cover into a layer and blends it with the key 0x67 value, which fn_0801f980 / fn_0801f75c
@   hand to fn_080283c8: mode 3 is fn_08014a9a, the multiply (src R dst R) >> 5, (src G dst G)
@   >> 6, (src B dst B) >> 5. fn_0802575e draws the children of the glyph after its image and
@   clipped to its rectangle, so every pixel of the drawn digit is multiplied by amber: black
@   stays black, white 0xFFFF becomes 0xF662, the grey edges scale with it. The cover takes the
@   glyph's image size (halfwords +0x2C / +0x2E, fn_08021c14) at every marked draw, and shows
@   or hides through flag 1 (fn_08023050 / fn_08023558; fn_08028ed4 skips an object with it).
@   A cover that cannot be allocated leaves that glyph white. The covers are deleted with their
@   glyphs when the screen is deleted; none is ever addressed by a stored pointer.
@ ----------------------------------------------------------------------------
	.equ	OBJ_ATTR,	0x08		@ object word: its attribute block (children list +0,
						@ count +4; fn_080233c4, fn_08023da4)
	.equ	IMG_SRC,	0x24		@ image object word: the image descriptor (fn_08021c14)
	.equ	IMG_W,		0x2C		@ image object halfwords: the image width, height
	.equ	IMG_H,		0x2E		@ (fn_08021c14)
	.equ	OBJ_HIDDEN,	0x01		@ object flag word +0x1C bit 0: not drawn (fn_08028ed4)
	.equ	K_BLEND,	0x67		@ style key: blend mode (fn_08028ed4)
	.equ	BLEND_MUL,	3		@ fn_080283c8 mode 3: fn_08014a9a multiply

	.section .text.own.fmt,"ax",%progbits

	.global	own_row_draw
	.thumb_func
	.type	own_row_draw, %function
own_row_draw:
	push	{r3, r4, r5, r6, r7, r8, r9, lr}	@ 32 bytes (8-aligned)
	mov	r4, r0			@ r4 = row
	bl	row_ol_word		@ r1 = "0L" as the display's word (USB keeps "0L")
	mov	r5, r1
	bl	fn_0800d14c
	mov	r0, r4
	mov	r1, r5
	bl	row_letters		@ the letters of that word
	ldr	r5, =OWN_FUNC
	ldr	r6, [r5, #MF_MARK]	@ r6 = marker of this row's value
	movs	r0, #0
	str	r0, [r5, #MF_MARK]
	ldr	r7, =GLYPHS
	add	r7, r7, r4, lsl #5	@ r7 = the row's 8 object words
	add	r5, r5, r4, lsl #2	@ r5 + MF_ROW0 = this row's word
	cmp	r6, #0
	bne	.Lrw_mark
	ldr	r0, [r5, #MF_ROW0]
	cmp	r0, #0
	beq	.Lrw_ret		@ no cover of this row shown
	movs	r4, #0
.Lrw_off:
	ldr	r0, [r7, r4, lsl #2]
	bl	row_cover_hide
	adds	r4, r4, #1
	cmp	r4, #7
	blo	.Lrw_off
	movs	r0, #0
	str	r0, [r5, #MF_ROW0]
	b	.Lrw_ret
.Lrw_mark:
	movs	r2, #0x10
	movs	r1, #0x70
	movs	r0, #0xF0
	bl	rgb_to_565_0801d792	@ dark orange (was the vendor's amber 0xFD, 0xD0, 0x1B)
	uxth	r6, r0			@ r6 = RGB565
	movs	r4, #0
.Lrw_on:
	ldr	r8, [r7, r4, lsl #2]	@ r8 = glyph object
	cmp	r8, #0
	beq	.Lrw_on_next
	ldr	r0, [r8, #IMG_SRC]
	ldr	r1, =d_08036040
	cmp	r0, r1
	bne	.Lrw_cover
	mov	r0, r8			@ the blank image (alpha 0): no cover, it would
	bl	row_cover_hide		@ multiply what lies under the glyph (the unit picture)
	b	.Lrw_on_next
.Lrw_cover:
	mov	r0, r8
	bl	row_cover_of
	mov	r9, r0			@ r9 = cover
	cmp	r0, #0
	bne	.Lrw_size
	mov	r0, r8
	bl	fn_08023678		@ a base object, child of the glyph
	mov	r9, r0
	cmp	r0, #0
	beq	.Lrw_on_next		@ no memory: this glyph stays white
	mov	r1, r6
	movs	r2, #0
	bl	fn_0802657a		@ key 0x20: background colour amber
	mov	r0, r9
	movs	r1, #0xFF
	movs	r2, #0
	bl	fn_08026592		@ key 0x21: background opacity 0xFF
	mov	r0, r9
	movs	r1, #0
	movs	r2, #0
	bl	fn_08026680		@ key 0x0B: radius 0
	mov	r0, r9
	movs	r1, #0
	movs	r2, #0
	bl	fn_080265be		@ key 0x32: border width 0
	mov	r0, r9
	movs	r1, #K_BLEND
	movs	r2, #BLEND_MUL
	movs	r3, #0
	bl	fn_08026342		@ key 0x67: blend mode multiply (layer type 1)
.Lrw_size:
	mov	r0, r9
	ldrh	r1, [r8, #IMG_W]
	ldrh	r2, [r8, #IMG_H]
	movs	r3, #0
	bl	fn_080263a8		@ width, height = the glyph image's (set only when changed)
	mov	r0, r9
	movs	r1, #OBJ_HIDDEN
	bl	all_flag_bits_set
	cbz	r0, .Lrw_on_next	@ shown already
	mov	r0, r9
	movs	r1, #OBJ_HIDDEN
	bl	fn_08023558		@ show it
.Lrw_on_next:
	adds	r4, r4, #1
	cmp	r4, #7
	blo	.Lrw_on
	movs	r0, #1
	str	r0, [r5, #MF_ROW0]
.Lrw_ret:
	bl	own_vw_paint		@ the one-reading screen (view.s)
	pop	{r3, r4, r5, r6, r7, r8, r9, pc}

@ ----------------------------------------------------------------------------
@ row_ol_word - r0 = row, r1 = text: a text "0L.." for the display (USB keeps "0L";
@   as on bench meters): "SHORT" in Func C or L for shorted probes (|Z| below 1 ohm,
@   finite; C: theta from -45 degrees up, as Cs = -1 / (w Xs) of Xs near 0; L: theta up to +45, so
@   a large L of low |Z| stays OL); else "----" within CHG_QUIET_MS of a setting change (no reading
@   yet: the restart may publish open once; view.s vw_chg_ms); else "0L" stays (open probes or
@   beyond the range: fn_0800d14c draws 0 and its L). Other texts unchanged. For row 0 also
@   MF_DASH = 1 for a "0L" text, else 0 (view.s vw_busy: no part). Keeps r0, r2, r4..r11.
@ row_letters - r0 = row, r1 = the text drawn: each letter of own_letters in it gets its picture
@   (fn_0800d14c drew the blank there). AAPCS but r4, r5 kept.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	row_ol_word, %function
row_ol_word:
	push	{r0, r2, r3, lr}
	ldrh	r12, [r1]
	movw	r3, #0x4C30		@ "0L"
	cmp	r12, r3
	ite	eq
	moveq	r12, #1
	movne	r12, #0
	cbnz	r0, .Low_row		@ row 0 (the main reading): MF_DASH = it shows a word
	ldr	r3, =OWN_FUNC
	str	r12, [r3, #MF_DASH]
.Low_row:
@ above the RANGE step picked by hand (eng_range.c)
	cbnz	r0, .Low_word
	cmp	r12, #0
	bne	.Low_word
	push	{r1, r3}
	bl	ne_range_over
	pop	{r1, r3}
	cbz	r0, .Low_out
	ldr	r1, =ow_over
	b	.Low_out
.Low_word:
	cmp	r12, #0
	beq	.Low_out		@ not "0L": the text stays
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	subs	r0, r0, #2		@ r0 = 0 Func C, 1 Func L
	cmp	r0, #1
	bhi	.Low_dash		@ not Func C / L: no SHORT
	ldr	r3, =0x200050C4		@ |Z|
	vldr	s0, [r3]
	vabs.f32	s0, s0
	vmov.f32	s3, #1.0
	vcmpe.f32	s0, s3
	vmrs	APSR_nzcv, fpscr
	bhs	.Low_dash		@ 1 ohm or more, or not a number (unordered: hs)
	ldr	r3, =V_THETA
	vldr	s1, [r3]
	cmp	r0, #0
	it	ne
	vnegne.f32	s1, s1		@ L: theta up to +45 is -theta from -45 up
	ldr	r3, =0xC2340000		@ -45
	vmov	s2, r3
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	blt	.Low_dash		@ C: below -45 (also the no-reading -400); L: above +45
	ldr	r1, =ow_short
	b	.Low_out
.Low_dash:
	bl	vw_chg_ms		@ r0 = ms since the last setting change (r12 changed)
	movw	r3, #CHG_QUIET_MS
	cmp	r0, r3
	bhs	.Low_out		@ "0L" stays: open or beyond the range
	ldr	r1, =ow_none		@ just after a change: no reading yet
.Low_out:
	pop	{r0, r2, r3, pc}

	.thumb_func
	.type	row_letters, %function
row_letters:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r7, =GLYPHS
	add	r7, r7, r0, lsl #5	@ the row's glyph objects
	mov	r6, r1
	movs	r4, #0			@ r4 = place
.Lrl_place:
	ldrb	r0, [r6, r4]
	cbz	r0, .Lrl_out
	ldr	r1, =own_letters
	movs	r5, #0
.Lrl_find:
	ldrb	r2, [r1, r5]
	cbz	r2, .Lrl_next
	cmp	r2, r0
	beq	.Lrl_set
	adds	r5, r5, #1
	b	.Lrl_find
.Lrl_set:
	ldr	r0, [r7, r4, lsl #2]
	cbz	r0, .Lrl_next
	ldr	r1, =own_let_imgs
	add	r1, r1, r5, lsl #2
	add	r1, r1, r5, lsl #3	@ 12 bytes a descriptor
	bl	fn_08021c14
.Lrl_next:
	adds	r4, r4, #1
	cmp	r4, #7
	blo	.Lrl_place
.Lrl_out:
	pop	{r4, r5, r6, r7, r8, pc}
	.ltorg

	.section .rodata.own.letters,"a",%progbits
	.p2align 2
ow_none:	.ascii	"----\0\0\0\0"		@ fn_0800d14c reads 7 bytes
ow_short:	.ascii	"SHORT\0\0\0"
ow_over:	.ascii	"0L  \0\0\0\0"
own_letters:	.asciz	"ORSHT>"
	.p2align 2
own_let_imgs:				@ packed cf 9 (own/pics.s), 28 x 47, as own_letters (tools/redraw/gen_letters.py)
	.irp	c, O, R, S, H, T, gt
	.word	0x05E07109, pk_let_\c\()_n, pk_let_\c
	.endr
	.section .text.own.fmt,"ax",%progbits

@ ----------------------------------------------------------------------------
@ row_cover_of - r0 = glyph object or 0; returns r0 = its first child (the cover of
@   own_row_draw) or 0 when it has none. Changes r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	row_cover_of, %function
row_cover_of:
	cbz	r0, .Lco_ret
	ldr	r0, [r0, #OBJ_ATTR]	@ attribute block (0: never had a child)
	cbz	r0, .Lco_ret
	ldr	r1, [r0, #4]		@ child count
	cbz	r1, .Lco_none
	ldr	r0, [r0]		@ children list
	ldr	r0, [r0]		@ child 0
	bx	lr
.Lco_none:
	movs	r0, #0
.Lco_ret:
	bx	lr

@ ----------------------------------------------------------------------------
@ row_cover_hide - r0 = glyph object or 0: sets flag 1 (fn_08023050) on its cover when it has one
@   that is shown. AAPCS.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	row_cover_hide, %function
row_cover_hide:
	push	{r4, lr}
	bl	row_cover_of
	cbz	r0, .Lch_ret
	mov	r4, r0
	movs	r1, #OBJ_HIDDEN
	bl	all_flag_bits_set
	cbnz	r0, .Lch_ret		@ hidden already
	mov	r0, r4
	movs	r1, #OBJ_HIDDEN
	bl	fn_08023050
.Lch_ret:
	pop	{r4, pc}

	.ltorg

@ ============================================================================
@ Tables
@ ============================================================================
	.section .rodata.own.fmt,"a",%progbits
	.p2align 2

@ the vendor formatters by kind
fmt_vendor:
	.word	fn_0800e028, fn_0800db24, fn_0800de2c, fn_0800dd44, fn_0800dfc4

@ upper end of the measurement range by kind R, C, L: R_FAR (UM 1543: 1e7 ohm), 1e8 nF, 1e8 uH; also
@ read by cmp.s own_cmp_judge (compare quantity 1 R, 2 C, 3 L)
	.global	fmt_hard
fmt_hard:
	.word	R_FAR, 0x4CBEBC20, 0x4CBEBC20

@ the accuracy table (S2.1, from UM 1596-1646): {lower, upper} per kind and column
@ (columns 100 / 1k / 10k / 100k Hz; units ohm, nF, uH); the R upper limit of the 100 Hz column
@ (fmt_spec + 4) is also fmt_lowz's limit of |Z|
fmt_spec:
	.word	0x3C23D70A, 0x4B189680		@ R  100 Hz: 10 mohm .. 10 Mohm
	.word	0x3C23D70A, 0x4B189680		@ R  1 kHz:  10 mohm .. 10 Mohm
	.word	0x3C23D70A, 0x49742400		@ R  10 kHz: 10 mohm .. 1 Mohm
	.word	0x3C23D70A, 0x49742400		@ R  100 kHz: 10 mohm .. 1 Mohm
	.word	0x447A0000, 0x4CBEBC20		@ C  100 Hz: 1 uF .. 100 mF
	.word	0x3A83126F, 0x4CBEBC20		@ C  1 kHz:  1 pF .. 100 mF
	.word	0x3A83126F, 0x49742400		@ C  10 kHz: 1 pF .. 1 mF
	.word	0x3A83126F, 0x49742400		@ C  100 kHz: 1 pF .. 1 mF
	.word	0x41200000, 0x4CBEBC20		@ L  100 Hz: 10 uH .. 100 H
	.word	0x3F800000, 0x4CBEBC20		@ L  1 kHz:  1 uH .. 100 H
	.word	0x3F800000, 0x49742400		@ L  10 kHz: 1 uH .. 1 H
	.word	0x3F800000, 0x49742400		@ L  100 kHz: 1 uH .. 1 H

@ the five vendor frequencies and their accuracy-table columns (120 Hz: the 100 Hz column)
fmt_freqs:
	.word	100, 120, 1000, 10000, 100000
fmt_cols:
	.byte	0, 0, 1, 2, 3
	.p2align 2

@ scale code of the value in the unit of each vendor unit index (fmt_reduce), 8 per kind:
@ 0 base unit, 1 / 1000, 2 / 1e6, 3 * 1000, 0xFF no such index (the indices of the ui_42.s
@ headers: ohm 5 / 6 / 7; C 1 pF, 2 nF, 3 uF, 4 mF; L 3 uH, 4 mH, 5 H; D / Q and theta store 0
@ and 1)
fmt_scale:
	.byte	0xFF, 0xFF, 0xFF, 0xFF, 3, 0, 1, 2		@ ohm (4: mohm, own_r_disp)
	.byte	0xFF, 3, 0, 1, 2, 0xFF, 0xFF, 0xFF		@ C
	.byte	0xFF, 0xFF, 0xFF, 0, 1, 2, 0xFF, 0xFF		@ L
	.byte	0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF	@ D / Q
	.byte	0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF	@ theta

@ fmt_lowz (v1.02.44): 1 / (2 pi 1 pF)
fmt_c1p:
	.float	1.5915494e11

@ fmt_limits (v1.02.42; p = EN_SEP since 1.02.46): the p above which D drops its 3rd decimal (0.001 / 2) and theta its
@   decimal (0.1 degree / (2 x 57.2958))
fmt_sel:
	.float	5.0e-4, 8.7266e-4

@ dfmt_hys (v1.02.42): one count of a D, Q or theta text with 0 .. 4 decimals
fmt_place:
	.float	1.0, 0.1, 0.01, 0.001, 0.0001

@ 1000 and 1e6 (the vendor formatters' divisors, ui_42.s headers)
fmt_kilo:
	.word	0x447A0000, 0x49742400

@ the formats of 0 .. 3 decimals, 8 bytes each
fmt_formats:
	.asciz	"%0.0f"
	.byte	0, 0
	.asciz	"%0.1f"
	.byte	0, 0
	.asciz	"%0.2f"
	.byte	0, 0
	.asciz	"%0.3f"
	.byte	0, 0

@ own_c_disp: upper limit (nF), factor, format, unit text, index
	.p2align 2
cdisp_tab:				@ the format gives 4 digits at the decade's start
	.float	0.1
	.float	1000.0
	.word	fmt_formats + 16, cd_pf, 1		@ 0.50 .. 99.99 pF
	.float	1.0
	.float	1000.0
	.word	fmt_formats + 8, cd_pf, 1		@ 100.0 .. 999.9 pF
	.float	10.0
	.float	1.0
	.word	fmt_formats + 24, cd_nf, 2		@ 1.000 nF
	.float	100.0
	.float	1.0
	.word	fmt_formats + 16, cd_nf, 2		@ 10.00 nF
	.float	1000.0
	.float	1.0
	.word	fmt_formats + 8, cd_nf, 2		@ 100.0 nF
	.float	10000.0
	.float	0.001
	.word	fmt_formats + 24, cd_uf, 3		@ 1.000 uF
	.float	100000.0
	.float	0.001
	.word	fmt_formats + 16, cd_uf, 3		@ 10.00 uF
	.float	1000000.0
	.float	0.001
	.word	fmt_formats + 8, cd_uf, 3		@ 100.0 uF
	.float	10000000.0
	.float	0.001
	.word	fmt_formats + 0, cd_uf, 3		@ 1000 uF (not 1 mF)
	.float	80000000.0
	.float	0.000001
	.word	fmt_formats + 16, cd_mf, 4		@ 10.00 mF
	.float	120000000.0
	.float	0.000001
	.word	fmt_formats + 8, cd_mf, 4		@ 80.0 mF up to the vendor's end
	.word	0
cd_pf:	.asciz	"pF"
cd_nf:	.asciz	"nF"
cd_uf:	.asciz	"uF"
cd_mf:	.asciz	"mF"
