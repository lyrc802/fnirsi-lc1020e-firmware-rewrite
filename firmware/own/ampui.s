@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ ampui.s - the "Cal. amplitude" screen (idea 2, step 7): the settings entry that runs the amplitude
@ sweep of amp.s one resistor at a time and then the fit of fit.s. Part of the FNIRSI LC1020E
@ firmware rewrite (Thumb-2 assembly). Notes: ~/projects/lc1020e/notes/amplitude-sweep-firmware.md.
@
@ Flow (owner's choices 2026-12-16):
@ - Settings item 13 "Cal. amplitude" (page 1, after Cal. probes): OK / RIGHT -> au_open (keys.s).
@   au_step then switches to the measuring screen (dset.s ds_screen 1: the sweep runs only there)
@   and shows, on the display's top layer (over every screen, like the screen saver):
@   ASK (resistors already stored): Continue / Finish / New;
@   SETUP: the resistor windows and tips, the optional known value (5 digits and a scale: dd.ddd Ohm,
@     ddd.dd Ohm, d.dddd kOhm, dd.ddd kOhm; 0 = none), OK starts (amp_start; the value goes to
@     amp.s AM_KNOWN just before, the fit's gauge G3);
@   RUN: a strip at the bottom (the reading stays visible): resistor, points kept, stage;
@   DONE: the resistor's result or why it stopped, the 1 kHz codes still missing per range, the next
@     window; OK next resistor, RIGHT finish (amp_fit_start), LEFT leave (the points stay);
@   FIT: the strip with the pass, then "Saving..." (amp.s / fit.s ignore keys there);
@   RESULT: saved + the scale kind + the factory-point list (fit.s FT_FCK) + redo short / open, or
@     why not saved. OK back to the settings (item 13 selected).
@ - Keys (au_key, from view.s own_vw_key in place of the vendor's handler): while the screen is
@   open every key but power is ours. ctl.s key_step has already called ocal_unlock, so any key
@   during RUN / FIT stops the sweep or the fit (AM_KEY), as built in amp.s.
@ - pwr_step (power.s) holds the idle time while AM_ST != 0: no Off Time, no screen saver mid-sweep.
@ RAM: OWN_AUI (own.inc). Writes elsewhere: amp.s AM_KNOWN (set before amp_start, as amp.s asks);
@ the vendor's menu item word (0x200011A8) when going back. Never touches the flash.
@ Calling convention: AAPCS (r0..r3, r12, s0..s15 clobbered).

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ ---- OWN_AUI offsets ----
	.equ	AU_MODE,	0x00		@ AM_* below
	.equ	AU_OBJ,		0x04		@ the panel / strip on the top layer (0: none)
	.equ	AU_L1,		0x08		@ live labels: strip lines; SETUP value / status
	.equ	AU_L2,		0x0C
	.equ	AU_SEL,		0x10		@ ASK button 0..2; SETUP field 0..5 (5 the scale)
	.equ	AU_SCALE,	0x14		@ known value scale 0..3
	.equ	AU_NEW,		0x18		@ 1: the next start is a new calibration (area erased)
	.equ	AU_T,		0x1C		@ tick of the last strip text
	.equ	AU_GO,		0x20		@ deferred: GO_OPEN / GO_LEAVE (au_step)
	.equ	AU_NST,		0x24		@ finished resistors stored
	.equ	AU_RES,		0x28		@ SETUP: amp_start's refusal; RESULT: 100 + amp_fit_start's
	.equ	AU_DIG,		0x2C		@ 5 digit bytes, most significant first (8 bytes)
	.equ	AU_BUF,		0x34		@ text buffer, 44 bytes
	.equ	AU_BUFLEN,	44
	.if	AU_BUF + AU_BUFLEN > AUI_SIZE
	.error	"ampui.s: the state does not fit AUI_SIZE"
	.endif
	.equ	M_OFF,		0
	.equ	M_ASK,		1
	.equ	M_SETUP,	2
	.equ	M_RUN,		3
	.equ	M_DONE,		4
	.equ	M_FIT,		5
	.equ	M_RESULT,	6
	.equ	GO_OPEN,	1
	.equ	GO_LEAVE,	2
	.equ	T_TEXT,		400		@ ms between strip texts
	.equ	ITEM_AMP,	13		@ the menu item (lang.s)

@ ---- amp.s / fit.s words read here (their headers) ----
	.equ	AM_KEPT,	0x78
	.equ	AM_FL,		0x7C
	.equ	AM_FSTEP,	0x1C
	.equ	AM_NC,		0x20
	.equ	AM_CI,		0x24
	.equ	AM_DRV,		0x40
	.equ	AM_TS,		0x9C
	.equ	AM_COV6,	0xD8
	.equ	AM_FIN,		0xE4
	.equ	AM_KNOWN,	0x1CC
	.equ	AS_SETTLE,	1
	.equ	AS_AUTO,	2
	.equ	AW_DONE,	1
	.equ	AW_FULL,	9
	.equ	AW_FITOK,	10
	.equ	AW_FITWR,	14
	.equ	AR_OK,		0
	.equ	AR_NONEW,	3
	.equ	AR_FULL,	4
	.equ	FT_STG,		0x00
	.equ	FT_PASS,	0x04
	.equ	FT_GK,		0x38
	.equ	FT_FCK,		0x10A0
	.equ	FG_SAVE,	5
	.equ	B_MENU_W,	0x200011A8	@ the vendor's menu item word

	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	FONT_L,		d_0802f0d8	@ 22 px
	.equ	MUTED,		0x8000		@ line table: y | MUTED

	.section .text.own.ampui,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ au_open - OK / RIGHT on the menu item (keys.s): open the screen at the next au_step.
@ ----------------------------------------------------------------------------
	.global	au_open
	.thumb_func
	.type	au_open, %function
au_open:
	ldr	r1, =OWN_AUI
	movs	r0, #GO_OPEN
	str	r0, [r1, #AU_GO]
	bx	lr

@ ----------------------------------------------------------------------------
@ au_key - the key event in the slot (view.s own_vw_key) -> r0 = 1 ours (consumed there), 0 not.
@ ----------------------------------------------------------------------------
	.global	au_key
	.thumb_func
	.type	au_key, %function
au_key:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_MODE]
	ldr	r1, [r4, #AU_GO]
	orrs	r0, r0, r1
	beq	.Lky_no			@ the screen is closed
	ldr	r0, =V_KEY_CODE
	ldrh	r5, [r0]		@ r5 = code
	ldrh	r6, [r0, #2]		@ r6 = mask
	tst	r6, #KEY_POWER
	bne	.Lky_no			@ power: the meter's own path
	cmp	r1, #0
	bne	.Lky_yes		@ a switch pending: eaten
	ldr	r0, [r4, #AU_MODE]
	cmp	r5, #KEY_CODE_HELD
	beq	.Lky_long
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lky_yes
	cmp	r0, #M_ASK
	beq	.Lky_ask
	cmp	r0, #M_SETUP
	beq	.Lky_setup
	cmp	r0, #M_DONE
	beq	.Lky_done
	cmp	r0, #M_RESULT
	bne	.Lky_yes		@ RUN / FIT: ocal_unlock has set AM_KEY (Stop)
	cmp	r6, #KEY_OK		@ RESULT: OK or LEFT back to the settings
	beq	.Lky_leave
	cmp	r6, #0x10
	beq	.Lky_leave
	b	.Lky_yes
.Lky_long:
	cmp	r6, #KEY_OK		@ long OK: leave (not while a sweep or the fit runs)
	bne	.Lky_yes
	cmp	r0, #M_RUN
	beq	.Lky_yes
	cmp	r0, #M_FIT
	beq	.Lky_yes
.Lky_leave:
	movs	r0, #GO_LEAVE
	str	r0, [r4, #AU_GO]
	b	.Lky_yes
.Lky_ask:				@ LEFT / RIGHT the button, OK does it
	ldr	r1, [r4, #AU_SEL]
	cmp	r6, #KEY_OK
	beq	.Lky_ask_ok
	cmp	r6, #4
	bne	1f
	adds	r1, r1, #1
	cmp	r1, #3
	it	hs
	movhs	r1, #0
	b	2f
1:	cmp	r6, #0x10
	bne	.Lky_yes
	subs	r1, r1, #1
	it	mi
	movmi	r1, #2
2:	str	r1, [r4, #AU_SEL]
	bl	au_ask_show
	b	.Lky_yes
.Lky_ask_ok:
	cmp	r1, #1
	beq	.Lky_fit		@ Finish
	movs	r0, #0			@ Continue: the next resistor
	cmp	r1, #2
	it	eq
	moveq	r0, #1			@ New: erase at the start
	str	r0, [r4, #AU_NEW]
	bl	au_setup
	b	.Lky_yes
.Lky_done:				@ OK next resistor, RIGHT finish, LEFT leave
	cmp	r6, #KEY_OK
	bne	1f
	bl	au_setup
	b	.Lky_yes
1:	cmp	r6, #0x10
	beq	.Lky_leave
	cmp	r6, #4
	bne	.Lky_yes
.Lky_fit:
	bl	au_fit
	b	.Lky_yes
.Lky_setup:
	cmp	r6, #KEY_OK
	bne	1f
	bl	au_start
	b	.Lky_yes
1:	ldr	r1, [r4, #AU_SEL]	@ LEFT / RIGHT the field, UP / DOWN its value
	cmp	r6, #4
	bne	2f
	adds	r1, r1, #1
	cmp	r1, #6
	it	hs
	movhs	r1, #0
	b	3f
2:	cmp	r6, #0x10
	bne	4f
	subs	r1, r1, #1
	it	mi
	movmi	r1, #5
3:	str	r1, [r4, #AU_SEL]
	b	.Lky_val
4:	cmp	r6, #KEY_UP
	beq	5f
	cmp	r6, #0x20
	bne	.Lky_yes
	mvn	r2, #0			@ DOWN: -1
	b	6f
5:	movs	r2, #1
6:	cmp	r1, #5
	beq	7f
	add	r3, r4, #AU_DIG		@ a digit: 0..9, around
	ldrb	r0, [r3, r1]
	adds	r0, r0, r2
	it	mi
	movmi	r0, #9
	cmp	r0, #10
	it	hs
	movhs	r0, #0
	strb	r0, [r3, r1]
	b	.Lky_val
7:	ldr	r0, [r4, #AU_SCALE]	@ the scale: 0..3, around
	adds	r0, r0, r2
	and	r0, r0, #3
	str	r0, [r4, #AU_SCALE]
.Lky_val:
	bl	au_val
.Lky_yes:
	movs	r0, #1
	pop	{r4, r5, r6, pc}
.Lky_no:
	movs	r0, #0
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ au_step - once per main-loop pass (ctl.s ctl_loop, after own_vw_step): the deferred screen
@   switches, the end of a sweep / the fit, the strip texts.
@ ----------------------------------------------------------------------------
	.global	au_step
	.thumb_func
	.type	au_step, %function
au_step:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_GO]
	cbz	r0, .Lst_mode
	movs	r1, #0
	str	r1, [r4, #AU_GO]
	cmp	r0, #GO_OPEN
	bne	.Lst_leave
	ldr	r0, =V_SCREEN		@ the sweep runs only on the measuring screen
	ldr	r0, [r0]
	cmp	r0, #1
	beq	1f
	movs	r0, #1
	bl	ds_screen
1:	movs	r0, #2			@ the scale d.dddd kOhm to begin with
	str	r0, [r4, #AU_SCALE]
	bl	au_begin
	pop	{r4, pc}
.Lst_leave:
	bl	au_close
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #3
	beq	1f
	movs	r0, #3
	bl	ds_screen		@ the settings screen (it starts on item 9)
1:	ldr	r1, =B_MENU_W		@ the row of Cal. amplitude again
	movs	r0, #ITEM_AMP
	str	r0, [r1]
	movs	r0, #0
	movs	r1, #0
	pop	{r4, lr}
	b.w	fn_0800f294		@ the rows (own_menu)
.Lst_mode:
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_RUN
	beq	1f
	cmp	r0, #M_FIT
	bne	.Lst_out
1:	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_ST]
	cbnz	r1, 2f
	cmp	r0, #M_RUN		@ ended: the resistor's result / the fit's
	beq	3f
	movs	r0, #M_RESULT
	str	r0, [r4, #AU_MODE]
	bl	au_result_show
	pop	{r4, pc}
3:	bl	au_done
	pop	{r4, pc}
2:	ldr	r0, [r4, #AU_T]
	bl	since
	cmp	r0, #T_TEXT
	blo	.Lst_out
	bl	au_strip_text
.Lst_out:
	pop	{r4, pc}

	.ltorg

@ au_begin - on the measuring screen: a sweep / fit already running is shown, else ASK when
@   finished resistors are stored, else SETUP of a new calibration.
	.thumb_func
	.type	au_begin, %function
au_begin:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #0
	str	r0, [r4, #AU_RES]
	str	r0, [r4, #AU_SEL]
	str	r0, [r4, #AU_NST]
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_ST]
	cbz	r1, 1f
	cmp	r1, #AS_FIT
	ite	eq
	moveq	r0, #M_FIT
	movne	r0, #M_RUN
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_strip
1:	bl	au_count
	cbz	r0, 2f
	movs	r0, #M_ASK
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_ask_show
2:	movs	r0, #1
	str	r0, [r4, #AU_NEW]
	pop	{r4, lr}
	b	au_setup

@ au_count - the stored resistors: amp_scan + amp_cover (coverage masks, AM_FIN) -> AU_NST and r0
@   (0 when the area holds no calibration). Keeps r4..r11.
	.thumb_func
	.type	au_count, %function
au_count:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #0
	str	r0, [r4, #AU_NST]
	bl	amp_scan
	cbnz	r0, 2f			@ AR_NONEW: no header
	bl	amp_cover
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_FIN]
	movs	r0, #0
1:	cbz	r1, 3f			@ count the bits
	subs	r2, r1, #1
	ands	r1, r1, r2
	adds	r0, r0, #1
	b	1b
3:	str	r0, [r4, #AU_NST]
	pop	{r4, pc}
2:	movs	r0, #0
	pop	{r4, pc}

@ au_close - the panel / strip deleted, the screen closed.
	.thumb_func
	.type	au_close, %function
au_close:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #M_OFF
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
@ au_del - the panel / strip deleted (fn_08023690 with its children). Keeps r4.
	.thumb_func
	.type	au_del, %function
au_del:
	ldr	r1, =OWN_AUI
	ldr	r0, [r1, #AU_OBJ]
	movs	r2, #0
	str	r2, [r1, #AU_OBJ]
	str	r2, [r1, #AU_L1]
	str	r2, [r1, #AU_L2]
	cmp	r0, #0
	it	eq
	bxeq	lr
	b.w	fn_08023690

@ au_obj - r0 = box spec (keys.s cs_box): the old panel deleted, a new box on the display's top
@   layer -> r0 (also AU_OBJ).
	.thumb_func
	.type	au_obj, %function
au_obj:
	push	{r4, lr}
	mov	r4, r0
	bl	au_del
	bl	fn_0801dccc		@ the top layer: over every screen
	bl	fn_0801dd38
	mov	r1, r4
	bl	cs_box
	ldr	r1, =OWN_AUI
	str	r0, [r1, #AU_OBJ]
	pop	{r4, pc}

@ au_lines - r0 = parent, r1 = line table (text word, x halfword, y halfword | MUTED; text 0 ends
@   it): a label of the 18 px font per line. Keeps r4..r11.
	.thumb_func
	.type	au_lines, %function
au_lines:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
1:	ldr	r1, [r5], #8
	cbz	r1, 2f
	ldrh	r2, [r5, #-4]
	ldrh	r6, [r5, #-2]
	mov	r0, r4
	ubfx	r3, r6, #0, #15
	bl	ky_label
	tst	r6, #MUTED
	beq	1b
	bl	ky_muted
	b	1b
2:	pop	{r4, r5, r6, pc}

@ au_label - r0 = parent, r2 = x, r3 = y: an empty label of the 18 px font -> r0.
	.thumb_func
	.type	au_label, %function
au_label:
	ldr	r1, =cs_empty
	b.w	ky_label

@ au_title - r0 = parent: the title label (22 px, orange) at the top left -> r0; its text is set
@   by the caller (fn_080228d0 / fn_0802285c).
	.thumb_func
	.type	au_title, %function
au_title:
	push	{r4, lr}
	movs	r2, #12
	movs	r3, #4
	bl	au_label
	mov	r4, r0
	ldr	r2, =FONT_L
	bl	ky_font
	mov	r0, r4
	ldr	r1, =cs_orange
	bl	cs_color
	mov	r0, r4
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ ASK: Continue / Finish / New.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_ask_show, %function
au_ask_show:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, =au_full
	bl	au_obj
	mov	r5, r0
	bl	au_title
	ldr	r1, =s_title
	bl	fn_0802285c
	mov	r0, r5
	movs	r2, #12
	movs	r3, #40
	bl	au_label
	ldr	r1, =f_stored
	ldr	r2, [r4, #AU_NST]
	bl	fn_080228d0
	mov	r0, r5
	ldr	r1, =ln_ask
	bl	au_lines
	movs	r6, #0			@ r6 = button
	ldr	r7, =au_btn		@ r7 = its spec
1:	mov	r0, r5
	mov	r1, r7
	bl	cs_box
	ldr	r1, =ask_names
	ldr	r1, [r1, r6, lsl #2]
	ldr	r2, [r4, #AU_SEL]
	cmp	r2, r6
	ite	eq
	ldreq	r3, =cs_dark		@ the chosen one: dark on blue
	ldrne	r3, =cs_muted
	bl	pc_btext
	adds	r7, r7, #16
	adds	r6, r6, #1
	cmp	r6, #3
	blo	1b
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ SETUP: one resistor's setup and its known value.
@ au_setup - the digits cleared, field 0, SETUP shown.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_setup, %function
au_setup:
	ldr	r1, =OWN_AUI
	movs	r0, #0
	str	r0, [r1, #AU_DIG]
	str	r0, [r1, #AU_DIG + 4]
	str	r0, [r1, #AU_SEL]
	movs	r0, #M_SETUP
	str	r0, [r1, #AU_MODE]
@ au_setup_show - the SETUP panel (AU_RES: the refusal of the last start, 0 none).
	.thumb_func
	.type	au_setup_show, %function
au_setup_show:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, =au_full
	bl	au_obj
	mov	r5, r0
	bl	au_title
	ldr	r1, =f_resistor
	bl	au_rno			@ r2 = the resistor's number
	bl	fn_080228d0
	mov	r0, r5
	ldr	r1, =ln_setup
	bl	au_lines
	mov	r0, r5			@ the value (white), the status (orange)
	movs	r2, #196
	movs	r3, #166
	bl	au_label
	str	r0, [r4, #AU_L1]
	mov	r0, r5
	movs	r2, #12
	movs	r3, #184
	bl	au_label
	str	r0, [r4, #AU_L2]
	ldr	r1, =cs_orange
	bl	cs_color
	ldr	r0, [r4, #AU_L2]
	ldr	r1, [r4, #AU_RES]
	cmp	r1, #4
	it	hi
	movhi	r1, #0
	ldr	r2, =start_why
	ldr	r1, [r2, r1, lsl #2]
	bl	fn_0802285c
	pop	{r4, r5, r6, lr}
@ au_val - the known value's text with the field in [ ] into AU_BUF, to the value label.
	.thumb_func
	.type	au_val, %function
au_val:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	add	r0, r4, #AU_BUF		@ r0 = out
	ldr	r5, [r4, #AU_SCALE]
	ldr	r1, =sc_point
	ldrb	r5, [r1, r5]		@ r5 = digits before the point
	ldr	r6, [r4, #AU_SEL]	@ r6 = field
	movs	r1, #0			@ r1 = digit
1:	cmp	r1, r5
	itt	eq
	moveq	r2, #'.'
	strbeq	r2, [r0], #1
	cmp	r1, r6
	itt	eq
	moveq	r2, #'['
	strbeq	r2, [r0], #1
	add	r2, r4, #AU_DIG
	ldrb	r2, [r2, r1]
	adds	r2, r2, #'0'
	strb	r2, [r0], #1
	cmp	r1, r6
	itt	eq
	moveq	r2, #']'
	strbeq	r2, [r0], #1
	adds	r1, r1, #1
	cmp	r1, #5
	blo	1b
	movs	r2, #' '
	strb	r2, [r0], #1
	cmp	r6, #5
	itt	eq
	moveq	r2, #'['
	strbeq	r2, [r0], #1
	ldr	r1, [r4, #AU_SCALE]
	cmp	r1, #2
	itt	hs
	movhs	r2, #'k'
	strbhs	r2, [r0], #1
	movs	r2, #0xCE		@ Omega (UTF-8)
	strb	r2, [r0], #1
	movs	r2, #0xA9
	strb	r2, [r0], #1
	cmp	r6, #5
	itt	eq
	moveq	r2, #']'
	strbeq	r2, [r0], #1
	movs	r2, #0
	strb	r2, [r0]
	ldr	r0, [r4, #AU_L1]
	add	r1, r4, #AU_BUF
	pop	{r4, r5, r6, lr}
	b.w	fn_0802285c

@ au_known -> s0 = the known value in Ohm (0 none): the digits as one number x the scale's factor.
	.thumb_func
	.type	au_known, %function
au_known:
	ldr	r3, =OWN_AUI
	movs	r0, #0
	movs	r1, #0
	mov	r12, #10
1:	add	r2, r3, #AU_DIG
	ldrb	r2, [r2, r1]
	mla	r0, r0, r12, r2
	adds	r1, r1, #1
	cmp	r1, #5
	blo	1b
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	ldr	r1, [r3, #AU_SCALE]
	ldr	r2, =sc_mult
	add	r2, r2, r1, lsl #2
	vldr	s1, [r2]
	vmul.f32	s0, s0, s1
	bx	lr

@ au_rno - r2 = the number of the resistor being set up / measured (stored + 1; 1 for a new
@   calibration). Keeps r0, r1, r3.
	.thumb_func
	.type	au_rno, %function
au_rno:
	ldr	r12, =OWN_AUI
	ldr	r2, [r12, #AU_NEW]
	cbz	r2, 1f
	movs	r2, #1
	bx	lr
1:	ldr	r2, [r12, #AU_NST]
	adds	r2, r2, #1
	bx	lr

@ au_start - SETUP's OK: the known value to amp.s, amp_start (new / next); running -> RUN, else
@   SETUP again with the reason.
	.thumb_func
	.type	au_start, %function
au_start:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_known
	ldr	r1, =OWN_AMP
	vstr	s0, [r1, #AM_KNOWN]
	ldr	r0, [r4, #AU_NEW]
	bl	amp_start
	str	r0, [r4, #AU_RES]
	cbz	r0, 1f
	ldr	r1, =OWN_AMP		@ refused: no known value left behind
	movs	r2, #0
	str	r2, [r1, #AM_KNOWN]
	pop	{r4, lr}
	b	au_setup_show
1:	ldr	r0, [r4, #AU_NEW]	@ a new calibration: nothing stored now
	cbz	r0, 2f
	movs	r0, #0
	str	r0, [r4, #AU_NEW]
	str	r0, [r4, #AU_NST]
2:	movs	r0, #M_RUN
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_strip

	.ltorg

@ ----------------------------------------------------------------------------
@ RUN / FIT: the strip at the bottom with two live lines.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_strip, %function
au_strip:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, =au_bar
	bl	au_obj
	mov	r5, r0
	movs	r2, #8
	movs	r3, #3
	bl	au_label
	str	r0, [r4, #AU_L1]
	mov	r0, r5
	movs	r2, #8
	movs	r3, #26
	bl	au_label
	str	r0, [r4, #AU_L2]
	bl	ky_muted
	pop	{r4, r5, r6, lr}
@ au_strip_text - the strip's two lines for the state now.
	.thumb_func
	.type	au_strip_text, %function
au_strip_text:
	push	{r4, r5, r6, r7, lr}
	sub	sp, #12
	ldr	r4, =OWN_AUI
	ldr	r5, =OWN_AMP
	bl	now
	str	r0, [r4, #AU_T]
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_FIT
	bne	.Ltx_run
	ldr	r6, =FIT_RAM
	ldr	r0, [r6, #FT_STG]
	cmp	r0, #FG_SAVE
	bne	1f
	ldr	r0, [r4, #AU_L1]	@ the save: one pass, keys do nothing then
	ldr	r1, =s_saving
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_wait
	bl	fn_0802285c
	b	.Ltx_out
1:	ldr	r0, [r4, #AU_L1]
	ldr	r1, =f_fitting
	ldr	r2, [r6, #FT_PASS]
	adds	r2, r2, #1
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_anykey
	bl	fn_0802285c
	b	.Ltx_out
.Ltx_run:
	ldr	r0, [r4, #AU_L1]	@ "Resistor n: k points   any key = Stop"
	ldr	r1, =f_runhead
	bl	au_rno
	ldr	r3, [r5, #AM_KEPT]
	bl	fn_080228d0
	ldr	r0, [r5, #AM_FSTEP]	@ r6 = the frequency's name
	cmp	r0, #3
	it	hi
	movhi	r0, #0
	ldr	r1, =fstep_names
	ldr	r6, [r1, r0, lsl #2]
	ldr	r0, [r5, #AM_ST]
	cmp	r0, #AS_SETTLE
	bne	1f
	ldr	r0, [r5, #AM_TS]	@ warming up m:ss
	bl	since
	movw	r1, #1000
	udiv	r0, r0, r1
	movs	r1, #60
	udiv	r2, r0, r1
	mls	r3, r2, r1, r0
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =f_warm
	bl	fn_080228d0
	b	.Ltx_out
1:	cmp	r0, #AS_AUTO
	bne	2f
	ldr	r0, [r4, #AU_L2]	@ finding the auto cell
	ldr	r1, =f_auto
	mov	r2, r6
	bl	fn_080228d0
	b	.Ltx_out
2:	vldr	s0, [r5, #AM_DRV]	@ a point: frequency, cell i of n, the drive in V
	ldr	r0, =0x447A0000		@ 1000.0
	vmov	s1, r0
	vmul.f32	s0, s0, s1
	vcvtr.u32.f32	s0, s0
	vmov	r0, s0			@ r0 = mV
	movw	r1, #1000
	udiv	r2, r0, r1
	mls	r3, r2, r1, r0
	str	r2, [sp, #4]
	str	r3, [sp, #8]
	ldr	r0, [r5, #AM_NC]
	str	r0, [sp]
	ldr	r3, [r5, #AM_CI]
	adds	r3, r3, #1
	mov	r2, r6
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =f_point
	bl	fn_080228d0
.Ltx_out:
	add	sp, #12
	pop	{r4, r5, r6, r7, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ DONE: the resistor's result, the missing 1 kHz codes per range, the next window.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_done, %function
au_done:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #M_DONE
	str	r0, [r4, #AU_MODE]
	bl	au_count		@ AU_NST and the coverage masks from the flash again
	ldr	r0, =au_full
	bl	au_obj
	mov	r5, r0
	ldr	r6, =OWN_AMP
	ldr	r7, [r6, #AM_WHY]	@ r7 = why the sweep ended
	bl	au_title
	cmp	r7, #AW_DONE
	bne	1f
	ldr	r1, =f_done		@ "Resistor n done" (n = stored, this one included)
	ldr	r2, [r4, #AU_NST]
	bl	fn_080228d0
	mov	r0, r5
	movs	r2, #12
	movs	r3, #34
	bl	au_label
	ldr	r1, =f_kept
	ldr	r2, [r6, #AM_KEPT]
	ldr	r3, [r6, #AM_FL]
	tst	r3, #1
	ite	ne
	ldrne	r3, =s_nsettled
	ldreq	r3, =cs_empty
	bl	fn_080228d0
	b	2f
1:	ldr	r1, =f_notkept		@ "Resistor n not kept" and why
	bl	au_rno
	bl	fn_080228d0
	mov	r0, r5
	movs	r2, #12
	movs	r3, #34
	bl	au_label
	cmp	r7, #AW_FULL
	it	hi
	movhi	r7, #0
	ldr	r1, =sweep_why
	ldr	r1, [r1, r7, lsl #2]
	bl	fn_0802285c
2:	mov	r0, r5
	ldr	r1, =ln_done
	bl	au_lines
	movs	r7, #0			@ r7 = range c8; r8 = the first one short of 3 codes
	movs	r8, #4
.Ldn_range:
	ldr	r0, [r6, #AM_COV6]
	lsls	r1, r7, #3
	lsrs	r0, r0, r1
	uxtb	r0, r0			@ r0 = the range's covered c6 codes
	bl	au_codes		@ its line into AU_BUF, r0 = codes covered
	cmp	r0, #3
	bhs	1f
	cmp	r8, #4			@ the first range short of 3 codes
	it	eq
	moveq	r8, r7
1:	mov	r0, r5
	add	r1, r4, #AU_BUF
	movs	r2, #12
	movs	r3, #18
	mul	r3, r7, r3
	adds	r3, r3, #80
	bl	ky_label
	adds	r7, r7, #1
	cmp	r7, #4
	blo	.Ldn_range
	mov	r0, r5			@ the next window
	movs	r2, #12
	movs	r3, #156
	bl	au_label
	cmp	r8, #4
	bhs	3f
	ldr	r1, =f_next
	ldr	r2, =win_full
	ldr	r2, [r2, r8, lsl #2]
	bl	fn_080228d0
	pop	{r4, r5, r6, r7, r8, pc}
3:	ldr	r1, =s_allcov
	bl	fn_0802285c
	pop	{r4, r5, r6, r7, r8, pc}

@ au_codes - r0 = covered c6 codes of range r7 (bits), the line "<window>: missing 0 1 .." / ": all
@   codes" / ": none yet" into AU_BUF -> r0 = codes covered. Keeps r4..r11.
	.thumb_func
	.type	au_codes, %function
au_codes:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0			@ r5 = mask
	add	r0, r4, #AU_BUF
	ldr	r1, =win_short
	ldr	r1, [r1, r7, lsl #2]
	bl	au_cpy
	mov	r1, r5			@ r6 = codes covered
	movs	r6, #0
1:	cbz	r1, 2f
	subs	r2, r1, #1
	ands	r1, r1, r2
	adds	r6, r6, #1
	b	1b
2:	cbnz	r6, 3f
	ldr	r1, =s_none
	b	6f
3:	cmp	r6, #8
	bne	4f
	ldr	r1, =s_all
	b	6f
4:	ldr	r1, =s_missing
	bl	au_cpy
	movs	r1, #0
5:	lsr	r2, r5, r1
	tst	r2, #1
	bne	7f
	movs	r2, #' '
	strb	r2, [r0], #1
	adds	r2, r1, #'0'
	strb	r2, [r0], #1
7:	adds	r1, r1, #1
	cmp	r1, #8
	blo	5b
	movs	r2, #0
	strb	r2, [r0]
	b	8f
6:	bl	au_cpy
8:	mov	r0, r6
	pop	{r4, r5, r6, pc}

@ au_cpy - r0 = out, r1 = text: copied with its 0 -> r0 = the 0's address. Changes r1, r2.
	.thumb_func
	.type	au_cpy, %function
au_cpy:
1:	ldrb	r2, [r1], #1
	strb	r2, [r0], #1
	cmp	r2, #0
	bne	1b
	subs	r0, r0, #1
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ Finish: amp_fit_start; running -> FIT, refused -> RESULT with the reason.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_fit, %function
au_fit:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	amp_fit_start
	cbz	r0, 1f
	adds	r0, r0, #100
	str	r0, [r4, #AU_RES]
	movs	r0, #M_RESULT
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_result_show
1:	str	r0, [r4, #AU_RES]
	movs	r0, #M_FIT
	str	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_strip

@ ----------------------------------------------------------------------------
@ RESULT: saved (scale, factory points, redo short / open) or why not.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_result_show, %function
au_result_show:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	sub	sp, #16
	ldr	r4, =OWN_AUI
	ldr	r0, =au_full
	bl	au_obj
	mov	r5, r0
	bl	au_title
	mov	r6, r0
	ldr	r0, [r4, #AU_RES]	@ r7 = why: 100 + a refusal of amp_fit_start, else AM_WHY
	cbnz	r0, 1f
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_WHY]
1:	mov	r7, r0
	cmp	r7, #AW_FITOK
	beq	.Lrs_ok
	mov	r0, r6
	ldr	r1, =s_notsaved
	bl	fn_0802285c
	mov	r0, r5
	movs	r2, #12
	movs	r3, #34
	bl	au_label
	ldr	r1, =fit_why		@ 2 Stop, 3 left, 10..14 the fit's, 101..104 refused
	subs	r2, r7, #100
	cmp	r2, #4
	bls	2f
	subs	r2, r7, #AW_FITOK - 5
	cmp	r7, #AW_FITOK
	blo	3f
	cmp	r7, #AW_FITWR
	bls	2f
3:	movs	r2, #0
	cmp	r7, #2
	it	eq
	moveq	r2, #10
	cmp	r7, #3
	it	eq
	moveq	r2, #11
2:	ldr	r1, [r1, r2, lsl #2]
	bl	fn_0802285c
	mov	r0, r5
	ldr	r1, =ln_unchanged
	bl	au_lines
	b	.Lrs_out
.Lrs_ok:
	mov	r0, r6
	ldr	r1, =s_saved
	bl	fn_0802285c
	mov	r0, r5
	movs	r2, #12
	movs	r3, #34
	bl	au_label
	ldr	r1, =FIT_RAM
	ldr	r2, [r1, #FT_GK]
	cmp	r2, #3
	it	hi
	movhi	r2, #0
	ldr	r1, =gauge_names
	ldr	r2, [r1, r2, lsl #2]
	ldr	r1, =f_scale
	bl	fn_080228d0
	mov	r0, r5
	ldr	r1, =ln_saved
	bl	au_lines
	ldr	r8, =FIT_RAM + FT_FCK	@ r8 = the factory-point list
	ldrb	r9, [r8]		@ r9 = entries
	cmp	r9, #0
	bne	4f
	mov	r0, r5
	ldr	r1, =ln_fall
	bl	au_lines
	b	.Lrs_out
4:	movs	r10, #0			@ r10 = entry shown
.Lrs_entry:
	cmp	r10, r9
	bhs	.Lrs_out
	cmp	r10, #4
	bhs	.Lrs_more
	add	r6, r8, #4
	add	r6, r6, r10, lsl #3	@ r6 = the entry
	ldr	r0, [r6, #4]		@ ppm -> hundredths of a percent, rounded
	ldr	r1, =s_plus
	cmp	r0, #0
	itt	lt
	rsblt	r0, r0, #0
	ldrlt	r1, =s_minus
	str	r1, [sp]
	adds	r0, r0, #50
	movs	r1, #100
	udiv	r0, r0, r1
	udiv	r2, r0, r1
	mls	r3, r2, r1, r0
	str	r2, [sp, #4]
	str	r3, [sp, #8]
	ldrb	r0, [r6, #1]		@ the point b_k
	cmp	r0, #10
	it	hi
	movhi	r0, #0
	ldr	r1, =point_names
	ldr	r3, [r1, r0, lsl #2]
	ldrb	r0, [r6]		@ the frequency
	cmp	r0, #4
	it	hi
	movhi	r0, #1
	ldr	r1, =fi_names
	ldr	r2, [r1, r0, lsl #2]
	mov	r0, r5
	push	{r2, r3}
	movs	r2, #12
	movs	r3, #18
	mul	r3, r10, r3
	adds	r3, r3, #76
	bl	au_label
	pop	{r2, r3}
	ldr	r1, =f_fck
	bl	fn_080228d0
	add	r10, r10, #1
	b	.Lrs_entry
.Lrs_more:
	mov	r0, r5
	movs	r2, #12
	movs	r3, #148
	bl	au_label
	ldr	r1, =f_more
	sub	r2, r9, #4
	bl	fn_080228d0
.Lrs_out:
	mov	r0, r5
	ldr	r1, =ln_back
	bl	au_lines
	add	sp, #16
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

	.ltorg

	.section .rodata.own.ampui,"a",%progbits
	.p2align 2
@ box specs (keys.s cs_box): w, h, x, y; fill r g b, edge r g b, radius, border
au_full:	.hword	320, 240, 0, 0
		.byte	0x0A, 0x14, 0x24, 0x0A, 0x14, 0x24, 0, 0
au_bar:		.hword	320, 52, 0, 188
		.byte	0x0A, 0x14, 0x24, 0x21, 0x38, 0x5A, 0, 1
au_btn:		.hword	96, 32, 8, 150
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
		.hword	96, 32, 112, 150
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
		.hword	96, 32, 216, 150
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
sc_mult:	.float	0.001, 0.01, 0.1, 1.0	@ known value: the digits as a number x this = Ohm
@ line tables: text, x, y | MUTED
ln_ask:		.word	s_cont
		.hword	12, 66 | MUTED
		.word	s_fin
		.hword	12, 86 | MUTED
		.word	s_new
		.hword	12, 106 | MUTED
		.word	s_hask
		.hword	12, 204 | MUTED
		.word	0
ln_setup:	.word	s_clip
		.hword	12, 34
		.word	s_w0
		.hword	12, 56
		.word	s_w1
		.hword	164, 56
		.word	s_w2
		.hword	12, 76
		.word	s_w3
		.hword	164, 76
		.word	s_metal
		.hword	12, 100 | MUTED
		.word	s_better
		.hword	12, 120 | MUTED
		.word	s_touch
		.hword	12, 140 | MUTED
		.word	s_known
		.hword	12, 166 | MUTED
		.word	s_hsetup
		.hword	12, 204 | MUTED
		.word	0
ln_done:	.word	s_miss
		.hword	12, 58 | MUTED
		.word	s_hdone
		.hword	12, 204 | MUTED
		.word	0
ln_unchanged:	.word	s_unch
		.hword	12, 56 | MUTED
		.word	0
ln_saved:	.word	s_fhead
		.hword	12, 56 | MUTED
		.word	s_redo
		.hword	12, 168
		.word	s_redo2
		.hword	12, 186
		.word	0
ln_fall:	.word	s_fall
		.hword	12, 76
		.word	0
ln_back:	.word	s_hback
		.hword	12, 214 | MUTED
		.word	0
ask_names:	.word	s_bcont, s_bfin, s_bnew
win_short:	.word	s_w0, s_ws1, s_ws2, s_ws3
win_full:	.word	s_w0, s_w1, s_w2, s_w3
fstep_names:	.word	s_f1k, s_f10k, s_f100k, s_f100
fi_names:	.word	s_f100, cs_empty, s_f1k, s_f10k, s_f100k
point_names:	.word	cs_empty, s_p1, s_p2, s_p3, s_p4, s_p5, s_p6, s_p7, s_p8, s_p9, s_p10
gauge_names:	.word	cs_empty, s_gk1, s_gk2, s_gk3
start_why:	.word	cs_empty, s_busy, s_busy, s_nonew, s_full	@ amp_start's answers
sweep_why:	.word	s_w_unknown, cs_empty, s_w2_, s_w3_, s_w4_, s_w5_, s_w6_, s_w7_, s_w8_, s_w9_
fit_why:	.word	s_w_unknown, s_busy, s_busy, s_r_nonew, s_busy	@ 100 + amp_fit_start's
		.word	s_fw10, s_fw11, s_fw12, s_fw13, s_fw14		@ the fit's 10..14
		.word	s_w2_, s_w3_					@ Stop, left
sc_point:	.byte	2, 3, 1, 2		@ known value: digits before the point per scale

s_title:	.asciz	"Cal. amplitude"
f_stored:	.asciz	"Resistors stored: %d"
s_cont:		.asciz	"Continue: measure the next resistor"
s_fin:		.asciz	"Finish: fit and save now"
s_new:		.asciz	"New: erase them and start again"
s_hask:		.asciz	"\xe2\x97\x80\xe2\x96\xb6 choose  OK go  long OK leave"
s_bcont:	.asciz	"Continue"
s_bfin:		.asciz	"Finish"
s_bnew:		.asciz	"New"
f_resistor:	.asciz	"Cal. amplitude: resistor %d"
s_clip:		.asciz	"Clip in one resistor, any tolerance:"
s_w0:		.asciz	"10-47 \xce\xa9"
s_w1:		.asciz	"1k (820-1.2k)"
s_w2:		.asciz	"10k (8.2k-12k)"
s_w3:		.asciz	"33k (27k-39k)"
s_ws1:		.asciz	"1k"
s_ws2:		.asciz	"10k"
s_ws3:		.asciz	"33k"
s_metal:	.asciz	"metal film recommended"
s_better:	.asciz	"(better / quicker), carbon works too"
s_touch:	.asciz	"touch the part as briefly as possible"
s_known:	.asciz	"Known value, 0 = none:"
s_hsetup:	.asciz	"OK start  \xe2\x97\x80\xe2\x96\xb6 \xe2\x96\xb2\xe2\x96\xbc edit  long OK leave"
s_busy:		.asciz	"Not started: the meter is busy"
s_nonew:	.asciz	"Nothing stored yet: start new"
s_full:		.asciz	"Storage full: finish, or start new"
f_runhead:	.asciz	"Resistor %d: %d points   any key = Stop"
f_warm:		.asciz	"Warming up %d:%02d, at most 5:00"
f_auto:		.asciz	"%s: finding the range"
f_point:	.asciz	"%s  cell %d of %d  %d.%03d V"
s_f1k:		.asciz	"1 kHz"
s_f10k:		.asciz	"10 kHz"
s_f100k:	.asciz	"100 kHz"
s_f100:		.asciz	"100 Hz"
f_fitting:	.asciz	"Fitting, pass %d of 8"
s_anykey:	.asciz	"any key = Stop"
s_saving:	.asciz	"Saving..."
s_wait:		.asciz	"please wait"
f_done:		.asciz	"Resistor %d done"
f_kept:		.asciz	"%d points kept%s"
s_nsettled:	.asciz	", not settled"
f_notkept:	.asciz	"Resistor %d not kept"
s_w_unknown:	.asciz	"Stopped"
s_w2_:		.asciz	"Stopped by a key"
s_w3_:		.asciz	"Screen left or power off"
s_w4_:		.asciz	"No readings came in"
s_w5_:		.asciz	"Lost the reading of a cell"
s_w6_:		.asciz	"No steady range found"
s_w7_:		.asciz	"No part found: clip one in"
s_w8_:		.asciz	"Flash write failed"
s_w9_:		.asciz	"Storage full: finish, or start new"
s_miss:		.asciz	"Missing codes at 1 kHz, per range:"
s_missing:	.asciz	": missing"
s_none:		.asciz	": none yet"
s_all:		.asciz	": all codes"
f_next:		.asciz	"Next: %s"
s_allcov:	.asciz	"All ranges covered: finish, or add one"
s_hdone:	.asciz	"OK next  \xe2\x96\xb6 finish and save  \xe2\x97\x80 leave"
s_notsaved:	.asciz	"Not saved"
s_unch:		.asciz	"The calibration in use is unchanged."
s_r_nonew:	.asciz	"No resistor stored"
s_fw10:		.asciz	"Saved"
s_fw11:		.asciz	"No finished resistor"
s_fw12:		.asciz	"Too many unknowns"
s_fw13:		.asciz	"The record was refused"
s_fw14:		.asciz	"Flash write failed"
s_saved:	.asciz	"Saved"
f_scale:	.asciz	"Scale: %s"
s_gk1:		.asciz	"nominal ranges"
s_gk2:		.asciz	"factory readings"
s_gk3:		.asciz	"known values"
s_fhead:	.asciz	"Factory points, report only:"
s_fall:		.asciz	"All within 0.3 % (1 % at 100 kHz)"
f_fck:		.asciz	"%s, %s point: %s%d.%02d %%"
f_more:		.asciz	"and %d more"
s_plus:		.asciz	"+"
s_minus:	.asciz	"-"
s_redo:		.asciz	"Now redo short + open:"
s_redo2:	.asciz	"Cal. Kelvin clips and Cal. probes"
s_hback:	.asciz	"OK back to Settings"
s_p1:		.asciz	"0.01 \xce\xa9"
s_p2:		.asciz	"0.1 \xce\xa9"
s_p3:		.asciz	"1 \xce\xa9"
s_p4:		.asciz	"10 \xce\xa9"
s_p5:		.asciz	"100 \xce\xa9"
s_p6:		.asciz	"1 k\xce\xa9"
s_p7:		.asciz	"10 k\xce\xa9"
s_p8:		.asciz	"100 k\xce\xa9"
s_p9:		.asciz	"1 M\xce\xa9"
s_p10:		.asciz	"10 M\xce\xa9"
