@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ ampui.s - the "Cal. amplitude" screens (idea 2, step 7; wizard since 1.02.34): the settings entry
@ that runs the amplitude sweep of amp.s one resistor at a time and then the fit of fit.s. Part of
@ the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly). Notes:
@ ~/projects/lc1020e/notes/amplitude-sweep-ui.md.
@
@ Flow (B6 of the on-meter calibration, lyrc802 2026-12-21; notes on-meter-calibration-wizard.md):
@ Settings item 13 "Cal. amplitude" (keys.s: OK / RIGHT -> au_open). au_step switches to the
@ measuring screen (dset.s ds_screen 1: the sweep runs only there) and shows one screen at a time
@ on the display's top layer, each with a row of buttons (LEFT / RIGHT choose, OK presses; long OK
@ leaves, not while a sweep or the fit runs):
@   INTRO: Kelvin short + open first, the 7 resistors (10 Ohm, 47 Ohm, 1k, 10k, 120k, 470k, 2.2M,
@     within 10 %; 120k / 470k / 2.2M are link parts: their own 1 kHz phase in fit.s, amp.s
@     KO_LINK), on battery: Start / Cancel;
@   RESUME (some stored, not all 7): n of 7 done, next: Continue / Redo / Cancel;
@   REDO: UP / DOWN choose a resistor, "Add a precision part" or "All seven (start over)": Redo /
@     Back. A resistor -> its CLIP (the same part number: recs.s keeps the old copy until the new
@     one is complete). A precision part -> the two questions (PASK / PVAL). All seven -> a new run
@     at the next start;
@   CLIP: "Clip in 47 Ohm" while the meter measures at the sweep's settings (amp_record): nothing,
@     a wrong value (the line blinks orange, "Reads x: not 47 Ohm"), or 2 s inside the window
@     (+-10 %; a precision part +-2 % of the typed value) -> amp_start by itself;
@   RUN: points kept and the stage, any key stops; then DONE (Next / Cancel) or FAIL (why; Try
@     again / Cancel);
@   with all 7 stored the fit runs by itself (FIT, any key stops; fit.s ends with nothing written)
@     -> END: Save / Redo / Cancel (a cell left without its 1 kHz term names the resistor as a
@     warning); ENDP: a resistor drifted at its recheck -> Redo / Cancel, no Save; ENDF: the fit
@     failed or was stopped -> Try again / Redo / Cancel;
@   Save (amp_save_start; "Saving...", keys do nothing) -> SAVED: redo Cal. Kelvin clips (button
@     Kelvin: back to that Settings row) and Cal. probes / Done; or NOSAVE why (Try again / Cancel).
@   "Cancel" leaves without saving (the resistors stay stored).
@ Which required resistors are stored is read from the flash (au_count): an end record without
@ a known value whose settle reading lies in a window; one with a known value is a precision part;
@ an end record without flags bit 7 (written before 1.02.68) makes the run an old one: nothing
@ counts (INTRO; Start erases it).
@ Keys: au_key (view.s own_vw_key) takes every key but power while open; ctl.s key_step has
@ already called ocal_unlock, so any key during RUN / FIT stops (AM_KEY, amp.s).
@ pwr_step (power.s) holds the idle time while AM_ST != 0.
@ RAM: OWN_AUI (own.inc). Writes elsewhere: amp.s AM_KNOWN / AM_KOPT (before amp_start); the
@ measuring settings through amp_record / amp_restore; the vendor's menu item word (0x200011A8)
@ when going back. Never touches the flash. Calling convention: AAPCS (r0..r3, r12, s0..s15).

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ ---- OWN_AUI offsets ----
	.equ	AU_MODE,	0x00		@ M_* below
	.equ	AU_OBJ,		0x04		@ the panel on the top layer (0: none)
	.equ	AU_L1,		0x08		@ live labels (CLIP, RUN, FIT, PVAL)
	.equ	AU_L2,		0x0C
	.equ	AU_SEL,		0x10		@ chosen button; PVAL: field 0..nf-1, then the buttons
	.equ	AU_SCALE,	0x14		@ PVAL value scale 0..3
	.equ	AU_NEW,		0x18		@ 1: the next start is a new calibration (area erased)
	.equ	AU_T,		0x1C		@ tick of the last live text
	.equ	AU_GO,		0x20		@ deferred: GO_OPEN / GO_LEAVE (au_step)
	.equ	AU_DONE,	0x24		@ bit i: required resistor i stored
	.equ	AU_RES,		0x28		@ CLIP: amp_start's refusal; PVAL: 1 value out of range;
						@   ENDF / NOSAVE: 100 + the start's refusal (0: AM_WHY)
	.equ	AU_DIG,		0x2C		@ 5 digit bytes, most significant first (8 bytes)
	.equ	AU_BUF,		0x34		@ text buffer, 44 bytes
	.equ	AU_NPREC,	0x60		@ precision parts stored
	.equ	AU_PK,		0x64		@ 0 a required part; 1 a 0.1 % part; 2 a measured part
	.equ	AU_TOL,		0x68		@ PVAL tolerance 0..3 (0.1 / 0.05 / 0.02 / 0.01 %)
	.equ	AU_IDX,		0x6C		@ the part's number - 1 (required: 0..6)
	.equ	AU_LO,		0x70		@ the window (f32 Ohm)
	.equ	AU_HI,		0x74
	.equ	AU_KV,		0x78		@ a precision part's value (f32 Ohm)
	.equ	AU_IN,		0x7C		@ 1: the reading in the window since AU_TIN
	.equ	AU_TIN,		0x80
	.equ	AU_BLK,		0x84		@ blink phase
	.equ	AU_NB,		0x88		@ buttons on the panel
	.equ	AU_SPEC,	0x8C		@ a button's box spec (16 bytes)
	.equ	AU_NAME,	0x9C		@ the part's value as text (20 bytes)
	.equ	AU_DRIFT,	0xB0		@ bit i: required resistor i drifted at its recheck (au_count)
	.equ	AU_PSEL,	0xB4		@ END / ENDP: the Redo choice the screen names (0 none)
	.equ	AU_RSEL,	0xB8		@ REDO: 0..6 a resistor, 7 a precision part, 8 all seven
	.equ	AU_END,		0xBC
	.if	AU_END > AUI_SIZE
	.error	"ampui.s: the state does not fit AUI_SIZE"
	.endif
	.equ	M_OFF,		0
	.equ	M_INTRO,	1
	.equ	M_RESUME,	2
	.equ	M_CLIP,		3
	.equ	M_RUN,		4
	.equ	M_DONE,		5
	.equ	M_FAIL,		6
	.equ	M_PASK,		7
	.equ	M_PVAL,		8
	.equ	M_END,		9		@ the fit is ready: Save / Redo / Cancel
	.equ	M_FIT,		10
	.equ	M_SAVED,	11
	.equ	M_ENDF,		12		@ the fit failed or was stopped
	.equ	M_NOSAVE,	13
	.equ	M_REDO,		14
	.equ	M_ENDP,		15		@ a resistor drifted: Redo, no Save
	.equ	MT_SIZE,	20		@ mode table entry
	.equ	A_LEAVE,	0		@ button actions (au_press)
	.equ	A_NEW,		1
	.equ	A_NEXT,		2
	.equ	A_AGAIN,	3
	.equ	A_YES,		4
	.equ	A_SKIP,		5
	.equ	A_VAL,		6
	.equ	A_BACK,		7
	.equ	A_SAVE,		8
	.equ	A_KELV,		9		@ leave to the Cal. Kelvin clips row
	.equ	A_FIT,		10		@ run the fit
	.equ	A_REDO,		11
	.equ	A_RMENU,	12
	.equ	A_RESUME,	13
	.equ	GO_OPEN,	1
	.equ	GO_LEAVE,	2
	.equ	GO_KELV,	3		@ leave to the Cal. Kelvin clips row
	.equ	T_TEXT,		400		@ ms between RUN / FIT texts
	.equ	T_CLIP,		250		@ ms between CLIP checks
	.equ	T_STEADY,	2000		@ ms in the window before the start
	.equ	NPREC_MAX,	2
	.equ	NREQ,		7		@ required resistors (req_win)
	.equ	REQ_ALL,	(1 << NREQ) - 1
	.equ	NREQ_LINK,	4		@ from this one: link parts (KO_LINK: own 1 kHz phase)
	.equ	RS_PREC,	NREQ		@ REDO choices after the resistors
	.equ	RS_ALL,		NREQ + 1
	.equ	NRSEL,		NREQ + 2
	.equ	ITEM_AMP,	13		@ the menu item (lang.s)
	.equ	ITEM_KEL,	5		@ Cal. Kelvin clips
	.equ	KEY_RIGHT,	0x04
	.equ	KEY_LEFT,	0x10
	.equ	KEY_DOWN,	0x20

@ ---- amp.s / fit.s words read here (their headers) ----
	.equ	AM_NPART,	0x10		@ the part of the next sweep (set before amp_start)
	.equ	AM_KEPT,	0x78
	.equ	AM_FL,		0x7C
	.equ	AM_FSTEP,	0x1C
	.equ	AM_NC,		0x20
	.equ	AM_CI,		0x24
	.equ	AM_DRV,		0x40
	.equ	AM_TS,		0x9C
	.equ	AM_KNOWN,	0x1CC
	.equ	AM_KOPT,	0x1E4
	.equ	KO_1K,		8
	.equ	KO_LINK,	16
	.equ	AS_SETTLE,	1
	.equ	AS_AUTO,	2
	.equ	AS_DC,		4		@ amp.s: the DC wait after an offset change
	.equ	AW_DONE,	1
	.equ	AW_FULL,	9
	.equ	AW_FITOK,	10
	.equ	AW_FITBAD,	13
	.equ	AW_FITWR,	14
	.equ	AW_FITRDY,	15
	.equ	AW_FITCOV,	16
	.equ	FT_STG,		0x00
	.equ	FT_PASS,	0x04
	.equ	FT_GK,		0x38
	.equ	FT_RES,		0x3C		@ AW_FITCOV: the part
	.equ	FG_SAVE,	5
	.equ	FG_FQ,		7
	.equ	NPASS,		8
	.equ	REC_END_TAG,	0xF0
	.equ	FL_DRIFT,	8		@ end record flags (amp.s)
	.equ	FL_W7,		0x80
	.equ	B_MENU_W,	0x200011A8	@ the vendor's menu item word

	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	FONT_L,		d_0802f0d8	@ 22 px
	.equ	MUTED,		0x8000		@ line table: y | MUTED | BIG
	.equ	BIG,		0x4000
	.equ	F_1,		0x3F800000	@ 1.0
	.equ	F_1E3,		0x447A0000	@ 1000.0
	.equ	F_5E6,		0x4A989680	@ 5e6
	.equ	F_100,		0x42C80000
	.equ	F_33K,		0x4700E800	@ 33000
	.equ	F_098,		0x3F7AE148	@ 0.98
	.equ	F_102,		0x3F828F5C	@ 1.02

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
	push	{r4, r5, r6, r7, lr}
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
	cmp	r0, #M_RUN		@ RUN / FIT: ocal_unlock has set AM_KEY (Stop)
	beq	.Lky_yes
	cmp	r0, #M_FIT
	beq	.Lky_yes
	cmp	r5, #KEY_CODE_HELD
	bne	1f
	cmp	r6, #KEY_OK		@ long OK: leave
	bne	.Lky_yes
	movs	r0, #GO_LEAVE
	str	r0, [r4, #AU_GO]
	b	.Lky_yes
1:	cmp	r5, #KEY_CODE_SHORT
	bne	.Lky_yes
	cmp	r6, #KEY_OK
	bne	2f
	bl	au_press
	b	.Lky_yes
2:	bl	au_nsel			@ r0 = places LEFT / RIGHT move over, r1 = fields
	mov	r7, r1
	ldr	r1, [r4, #AU_SEL]
	cmp	r6, #KEY_RIGHT
	bne	3f
	adds	r1, r1, #1
	cmp	r1, r0
	it	hs
	movhs	r1, #0
	b	4f
3:	cmp	r6, #KEY_LEFT
	bne	5f
	subs	r1, r1, #1
	it	mi
	submi	r1, r0, #1
4:	cmp	r0, #0
	beq	.Lky_yes		@ no buttons
	str	r1, [r4, #AU_SEL]
	b	.Lky_show
5:	ldr	r0, [r4, #AU_MODE]	@ REDO: UP / DOWN choose, around 0..5
	cmp	r0, #M_REDO
	bne	9f
	ldr	r0, [r4, #AU_RSEL]
	cmp	r6, #KEY_UP
	beq	10f
	cmp	r6, #KEY_DOWN
	bne	.Lky_yes
	adds	r0, r0, #NRSEL - 2	@ DOWN: -1 (+ NRSEL - 1)
10:	adds	r0, r0, #1
	cmp	r0, #NRSEL
	it	hs
	subhs	r0, r0, #NRSEL
	str	r0, [r4, #AU_RSEL]
	b	.Lky_show
9:	cmp	r1, r7			@ UP / DOWN: a PVAL field (r7 = 0 elsewhere)
	bhs	.Lky_yes
	cmp	r6, #KEY_UP
	beq	6f
	cmp	r6, #KEY_DOWN
	bne	.Lky_yes
	mvn	r2, #0			@ DOWN: -1
	b	7f
6:	movs	r2, #1
7:	cmp	r1, #5
	bhs	8f
	add	r3, r4, #AU_DIG		@ a digit: 0..9, around
	ldrb	r0, [r3, r1]
	adds	r0, r0, r2
	it	mi
	movmi	r0, #9
	cmp	r0, #10
	it	hs
	movhs	r0, #0
	strb	r0, [r3, r1]
	b	.Lky_show
8:	ite	eq
	moveq	r3, #AU_SCALE		@ 5 the scale, 6 the tolerance: 0..3, around
	movne	r3, #AU_TOL
	ldr	r0, [r4, r3]
	adds	r0, r0, r2
	and	r0, r0, #3
	str	r0, [r4, r3]
.Lky_show:
	bl	au_show
.Lky_yes:
	movs	r0, #1
	pop	{r4, r5, r6, r7, pc}
.Lky_no:
	movs	r0, #0
	pop	{r4, r5, r6, r7, pc}

@ au_nsel - r0 = the places LEFT / RIGHT move over (buttons; PVAL: fields + buttons), r1 = the
@   PVAL fields (0 elsewhere). Changes r0..r3.
	.thumb_func
	.type	au_nsel, %function
au_nsel:
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_NB]
	movs	r1, #0
	ldr	r2, [r3, #AU_MODE]
	cmp	r2, #M_PVAL
	it	ne
	bxne	lr
	ldr	r2, [r3, #AU_PK]
	movs	r1, #6			@ 5 digits and the scale; a 0.1 % part also the tolerance
	cmp	r2, #1
	it	eq
	moveq	r1, #7
	add	r0, r0, r1
	bx	lr

@ au_press - OK: the chosen button's action (PVAL: on a field it is Next).
	.thumb_func
	.type	au_press, %function
au_press:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_nsel
	ldr	r0, [r4, #AU_SEL]
	subs	r0, r0, r1		@ the button
	it	mi
	movmi	r0, #0
	ldr	r1, [r4, #AU_NB]
	cmp	r0, r1
	bhs	.Lpr_out		@ no button
	ldr	r1, [r4, #AU_MODE]
	subs	r1, r1, #1
	movs	r2, #MT_SIZE
	ldr	r3, =au_modes + 16	@ the actions
	mla	r3, r1, r2, r3
	ldrb	r0, [r3, r0]
	cmp	r0, #A_RESUME
	bhi	.Lpr_out
	tbb	[pc, r0]
.Lpr_tab:
	.byte	(.Lpr_leave - .Lpr_tab) / 2, (.Lpr_new - .Lpr_tab) / 2, (.Lpr_next - .Lpr_tab) / 2
	.byte	(.Lpr_again - .Lpr_tab) / 2, (.Lpr_yes - .Lpr_tab) / 2, (.Lpr_skip - .Lpr_tab) / 2
	.byte	(.Lpr_val - .Lpr_tab) / 2, (.Lpr_back - .Lpr_tab) / 2, (.Lpr_save - .Lpr_tab) / 2
	.byte	(.Lpr_kelv - .Lpr_tab) / 2, (.Lpr_fit - .Lpr_tab) / 2, (.Lpr_redo - .Lpr_tab) / 2
	.byte	(.Lpr_rmenu - .Lpr_tab) / 2, (.Lpr_resume - .Lpr_tab) / 2
	.p2align 1
.Lpr_leave:
	movs	r0, #GO_LEAVE
	b	1f
.Lpr_kelv:
	movs	r0, #GO_KELV
1:	str	r0, [r4, #AU_GO]
	b	.Lpr_out
.Lpr_new:				@ Start / Start over: erased at the next start
	movs	r0, #1
	str	r0, [r4, #AU_NEW]
	movs	r0, #0
	str	r0, [r4, #AU_DONE]
	str	r0, [r4, #AU_NPREC]
	str	r0, [r4, #AU_PK]
.Lpr_next:
	pop	{r4, lr}
	b	au_next
.Lpr_again:
	pop	{r4, lr}
	b	au_clip
.Lpr_redo:				@ REDO: all seven = Start over; a precision part = the
	ldr	r0, [r4, #AU_RSEL]	@   questions; else that resistor's CLIP (its stored part
	cmp	r0, #RS_ALL		@   is replaced when the new one is finished)
	beq	.Lpr_new
	cmp	r0, #RS_PREC
	beq	.Lpr_next
	str	r0, [r4, #AU_IDX]
	movs	r0, #0
	str	r0, [r4, #AU_PK]
	b	.Lpr_again
.Lpr_rmenu:				@ the choice the end screen named, else the first
	ldr	r0, [r4, #AU_PSEL]
	str	r0, [r4, #AU_RSEL]
	movs	r0, #M_REDO
	b	.Lpr_mode
.Lpr_resume:
	pop	{r4, lr}
	b	au_resume
.Lpr_yes:				@ the value editor: 1.0000 kOhm, 0.1 %
	movs	r0, #1
	str	r0, [r4, #AU_DIG]	@ digits 1 0 0 0 0
	movs	r0, #0
	str	r0, [r4, #AU_DIG + 4]
	str	r0, [r4, #AU_TOL]
	str	r0, [r4, #AU_RES]
	movs	r0, #2
	str	r0, [r4, #AU_SCALE]
	movs	r0, #M_PVAL
	b	.Lpr_mode
.Lpr_skip:				@ 0.1 % -> known value -> the fit
	ldr	r0, [r4, #AU_PK]
	cmp	r0, #1
	bne	.Lpr_fit
	movs	r0, #2
	str	r0, [r4, #AU_PK]
.Lpr_back:
	movs	r0, #M_PASK
	b	.Lpr_mode
.Lpr_val:				@ 100 Ohm..33 kOhm -> the window +-2 %, CLIP
	bl	au_known
	ldr	r0, =F_100
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	1f
	ldr	r0, =F_33K
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	2f
1:	movs	r0, #1			@ out of range: said in orange
	str	r0, [r4, #AU_RES]
	bl	au_show
	b	.Lpr_out
2:	vstr	s0, [r4, #AU_KV]
	ldr	r0, =F_098
	vmov	s1, r0
	vmul.f32	s1, s0, s1
	vstr	s1, [r4, #AU_LO]
	ldr	r0, =F_102
	vmov	s1, r0
	vmul.f32	s1, s0, s1
	vstr	s1, [r4, #AU_HI]
	add	r0, r4, #AU_NAME
	movs	r1, #99			@ no field marked
	bl	au_vtxt
	ldr	r0, [r4, #AU_NPREC]
	str	r0, [r4, #AU_IDX]
	pop	{r4, lr}
	b	au_clip
.Lpr_save:
	pop	{r4, lr}
	b	au_save
.Lpr_fit:
	pop	{r4, lr}
	b	au_fit
.Lpr_mode:
	pop	{r4, lr}
	b	au_mode
.Lpr_out:
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ au_step - once per main-loop pass (ctl.s ctl_loop, after own_vw_step): the deferred screen
@   switches, the CLIP check, the end of a sweep / the fit, the live texts.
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
1:	pop	{r4, lr}
	b	au_begin
.Lst_leave:
	cmp	r0, #GO_KELV		@ r0 = the Settings row to show
	ite	eq
	moveq	r0, #ITEM_KEL
	movne	r0, #ITEM_AMP
	push	{r0, r1}		@ (r1: the stack stays 8-byte aligned)
	bl	au_close
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]
	cbnz	r0, 1f
	bl	amp_restore		@ the settings CLIP set, back
1:	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #3
	beq	1f
	movs	r0, #3
	bl	ds_screen		@ the settings screen (it starts on item 9)
1:	pop	{r0, r1}
	ldr	r1, =B_MENU_W		@ the row of Cal. amplitude again (or Cal. Kelvin clips)
	str	r0, [r1]
	movs	r0, #0
	movs	r1, #0
	pop	{r4, lr}
	b.w	fn_0800f294		@ the rows (own_menu)
.Lst_mode:
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_CLIP
	beq	.Lst_clip
	cmp	r0, #M_RUN
	beq	1f
	cmp	r0, #M_FIT
	bne	.Lst_out
1:	ldr	r1, =OWN_AMP
	ldr	r2, [r1, #AM_WHY]
	ldr	r1, [r1, #AM_ST]
	cbnz	r1, 4f
	cmp	r0, #M_RUN		@ ended: the resistor's result / the fit's
	beq	2f
	movs	r0, #M_SAVED
	cmp	r2, #AW_FITOK
	beq	3f
	movs	r0, #M_NOSAVE		@ the save's write failed
	cmp	r2, #AW_FITBAD
	beq	3f
	cmp	r2, #AW_FITWR
	beq	3f
	pop	{r4, lr}		@ the fit ended (ready, failed or stopped)
	b	au_end
2:	bl	au_count		@ what is stored now
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_WHY]
	cmp	r0, #AW_DONE
	bne	5f
	ldr	r1, [r4, #AU_PK]	@ a required one counts even if its settle reading
	cbnz	r1, 6f			@   left the window
	ldr	r1, [r4, #AU_IDX]
	movs	r2, #1
	lsls	r2, r2, r1
	ldr	r1, [r4, #AU_DONE]
	orrs	r1, r1, r2
	str	r1, [r4, #AU_DONE]
6:	movs	r0, #M_DONE
	ldr	r1, [r4, #AU_DONE]
	cmp	r1, #REQ_ALL
	bne	3f
	pop	{r4, lr}		@ all 7 stored: the fit runs by itself
	b	au_fit
5:	movs	r0, #M_FAIL
3:	pop	{r4, lr}
	b	au_mode
4:	ldr	r0, [r4, #AU_T]
	bl	since
	cmp	r0, #T_TEXT
	blo	.Lst_out
	bl	au_live
.Lst_out:
	pop	{r4, pc}
.Lst_clip:
	ldr	r0, [r4, #AU_T]
	bl	since
	cmp	r0, #T_CLIP
	blo	.Lst_out
	pop	{r4, lr}
	b	au_clip_tick

	.ltorg

@ au_begin - on the measuring screen: a sweep / fit already running is shown, else RESUME when
@   resistors are stored, else INTRO.
	.thumb_func
	.type	au_begin, %function
au_begin:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #0
	str	r0, [r4, #AU_RES]
	str	r0, [r4, #AU_NEW]
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_ST]
	cbz	r1, 1f
	cmp	r1, #AS_FIT
	ite	eq
	moveq	r0, #M_FIT
	movne	r0, #M_RUN
	b	3f
1:	str	r0, [r4, #AU_PK]	@ the precision questions start at 0.1 % again
	bl	au_count		@ (both 0 without a header)
	ldr	r1, [r4, #AU_DONE]
	ldr	r2, [r4, #AU_NPREC]
	orrs	r1, r1, r2
	movs	r0, #M_INTRO
	cbz	r1, 3f
	pop	{r4, lr}
	b	au_resume
3:	pop	{r4, lr}
	b	au_mode

@ au_resume - RESUME while some required resistor is missing; with all 7: END for a fit still in
@   RAM (AW_FITRDY / AW_FITCOV), else the fit runs.
	.thumb_func
	.type	au_resume, %function
au_resume:
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_DONE]
	cmp	r0, #REQ_ALL
	beq	1f
	movs	r0, #M_RESUME
	b	au_mode
1:	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_FITRDY
	beq	au_end
	cmp	r1, #AW_FITCOV
	beq	au_end
	b	au_fit

@ au_count - the stored resistors from the flash (amp_scan; the end records of the complete copies):
@   AU_DONE (the settle reading of an end record without a known value inside a required window),
@   AU_DRIFT (such a record with flags bit 3), AU_NPREC (end records with a known value). An end
@   record without flags bit 7 (an old run): all 0. r0 = 1 when the pool holds a run of ours.
@   Keeps r4..r11.
	.thumb_func
	.type	au_count, %function
au_count:
	push	{r4, r5, r6, r7, lr}
	ldr	r4, =OWN_AUI
	bl	au_cnt0
	bl	amp_scan
	cbnz	r0, .Lcn_none		@ AR_NONEW: no run
	bl	pool_first
	mov	r6, r0			@ r6 = cursor
.Lcn_rec:
	cmp	r6, #0
	beq	.Lcn_out
	mov	r0, r6
	bl	pool_read
	mov	r6, r1
	add	r5, r0, #16		@ r5 = just after the record (RC_BUF)
	ldr	r0, [r0]
	lsrs	r1, r0, #24
	cmp	r1, #REC_END_TAG
	bne	.Lcn_rec
	tst	r0, #FL_W7 << 16
	beq	.Lcn_old
	ldr	r1, [r5, #-4]		@ the known value
	cbz	r1, 1f
	ldr	r1, [r4, #AU_NPREC]
	adds	r1, r1, #1
	str	r1, [r4, #AU_NPREC]
	b	.Lcn_rec
1:	vldr	s0, [r5, #-8]		@ the settle reading
	ldr	r1, =req_win
	movs	r7, #0
2:	vldmia	r1!, {s1, s2}
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	3f
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bgt	3f
	movs	r2, #1
	lsls	r2, r2, r7
	ldr	r3, [r4, #AU_DONE]
	orrs	r3, r3, r2
	str	r3, [r4, #AU_DONE]
	ldr	r3, [r4, #AU_DRIFT]	@ the drift of the last one in the window
	tst	r0, #FL_DRIFT << 16
	ite	ne
	orrne	r3, r3, r2
	biceq	r3, r3, r2
	str	r3, [r4, #AU_DRIFT]
3:	adds	r7, r7, #1
	cmp	r7, #NREQ
	blo	2b
	b	.Lcn_rec
.Lcn_out:
	movs	r0, #1
	pop	{r4, r5, r6, r7, pc}
.Lcn_old:
	bl	au_cnt0
.Lcn_none:
	movs	r0, #0
	pop	{r4, r5, r6, r7, pc}

@ au_cnt0 - AU_DONE, AU_DRIFT, AU_NPREC = 0. Changes r0, r1.
	.thumb_func
	.type	au_cnt0, %function
au_cnt0:
	ldr	r1, =OWN_AUI
	movs	r0, #0
	str	r0, [r1, #AU_DONE]
	str	r0, [r1, #AU_DRIFT]
	str	r0, [r1, #AU_NPREC]
	bx	lr

@ au_next - the next step: the first required resistor not stored (CLIP), else a precision part
@   (PASK; the kind asked last, 0.1 % first) while fewer than 2, else the fit.
	.thumb_func
	.type	au_next, %function
au_next:
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_DONE]
	mvn	r0, r0
	ands	r0, r0, #REQ_ALL
	beq	1f
	rbit	r0, r0
	clz	r0, r0			@ the first one missing
	str	r0, [r3, #AU_IDX]
	movs	r0, #0
	str	r0, [r3, #AU_PK]
	b	au_clip
1:	ldr	r0, [r3, #AU_NPREC]
	cmp	r0, #NPREC_MAX
	bhs	au_fit
	ldr	r0, [r3, #AU_PK]
	cmp	r0, #0
	it	eq
	moveq	r0, #1
	str	r0, [r3, #AU_PK]
	movs	r0, #M_PASK
	b	au_mode

@ au_next_name -> r1 = the next required resistor as text ("10 kΩ"; all stored: "the fit").
@   Keeps r4..r11.
	.thumb_func
	.type	au_next_name, %function
au_next_name:
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_DONE]
	mvn	r0, r0
	ands	r0, r0, #REQ_ALL
	beq	1f
	rbit	r0, r0
	clz	r0, r0
	ldr	r1, =req_names
	ldr	r1, [r1, r0, lsl #2]
	bx	lr
1:	ldr	r1, =s_nx_fit
	bx	lr

@ au_clip - CLIP of the part in AU_PK / AU_IDX (a required one: its window and name from the
@   table; a precision part: AU_LO / AU_HI / AU_NAME set by PVAL): the sweep's settings while
@   waiting (amp_record), the screen.
	.thumb_func
	.type	au_clip, %function
au_clip:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_PK]
	cbnz	r0, 1f
	ldr	r0, [r4, #AU_IDX]
	ldr	r1, =req_win
	add	r1, r1, r0, lsl #3
	ldm	r1, {r1, r2}
	str	r1, [r4, #AU_LO]
	str	r2, [r4, #AU_HI]
	ldr	r1, =req_names
	ldr	r1, [r1, r0, lsl #2]
	add	r0, r4, #AU_NAME
	bl	au_cpy
1:	movs	r0, #0
	str	r0, [r4, #AU_IN]
	str	r0, [r4, #AU_RES]
	str	r0, [r4, #AU_BLK]
	str	r0, [r4, #AU_T]
	bl	amp_record		@ 1 kHz, 0.2 V, PREC, range AUTO (recorded once; amp_restore)
	movs	r0, #M_CLIP
	pop	{r4, lr}
	b	au_mode

@ au_clip_tick - every T_CLIP in CLIP: the reading (V_Z) against the window. Inside for T_STEADY
@   -> au_start; outside: blink + "Reads x: not <value>"; nothing (not finite, < 1 Ohm, >= 5 MOhm):
@   "Waiting for the resistor". A refused start stays said until the screen is left.
	.thumb_func
	.type	au_clip_tick, %function
au_clip_tick:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	bl	now
	str	r0, [r4, #AU_T]
	ldr	r1, [r4, #AU_RES]
	cbz	r1, 1f
	cmp	r1, #4
	it	hi
	movhi	r1, #0
	ldr	r2, =start_why
	ldr	r1, [r2, r1, lsl #2]
	ldr	r5, =cs_orange
	b	.Lck_say
1:	ldr	r0, =V_Z
	vldr	s0, [r0]
	vldr	s1, [r4, #AU_LO]
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lck_out1
	vldr	s1, [r4, #AU_HI]
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bgt	.Lck_out1
	ldr	r0, [r4, #AU_IN]	@ inside
	cbnz	r0, 2f
	movs	r0, #1
	str	r0, [r4, #AU_IN]
	bl	now
	str	r0, [r4, #AU_TIN]
	b	3f
2:	ldr	r0, [r4, #AU_TIN]
	bl	since
	cmp	r0, #T_STEADY
	blo	3f
	pop	{r4, r5, r6, lr}
	b	au_start
3:	ldr	r0, =V_Z
	vldr	s0, [r0]
	add	r0, r4, #AU_BUF
	bl	au_ohm
	movs	r0, #0
	str	r0, [r4, #AU_BLK]
	ldr	r1, =f_reads
	ldr	r5, =au_white
	b	.Lck_fmt
.Lck_out1:
	movs	r0, #0
	str	r0, [r4, #AU_IN]
	ldr	r0, =F_1		@ nothing clipped: not finite, < 1 Ohm, >= 5 MOhm
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	4f
	bvs	4f
	ldr	r0, =F_5E6		@ (the 2.2M window goes to 2.42 MOhm)
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bge	4f
	add	r0, r4, #AU_BUF		@ a wrong value: blink
	bl	au_ohm
	ldr	r0, [r4, #AU_BLK]
	eor	r0, r0, #1
	str	r0, [r4, #AU_BLK]
	ldr	r1, =f_notit
	ldr	r5, =cs_orange
	b	.Lck_fmt
4:	movs	r0, #0
	str	r0, [r4, #AU_BLK]
	ldr	r1, =s_waiting
	ldr	r5, =cs_muted
.Lck_say:
	ldr	r0, [r4, #AU_L2]
	bl	fn_0802285c
	b	.Lck_col
.Lck_fmt:
	ldr	r0, [r4, #AU_L2]
	add	r2, r4, #AU_BUF
	add	r3, r4, #AU_NAME
	bl	fn_080228d0
.Lck_col:
	ldr	r0, [r4, #AU_L2]
	mov	r1, r5
	bl	cs_color
	ldr	r0, [r4, #AU_L1]	@ "Clip in x": orange on the blink, else white
	ldr	r1, [r4, #AU_BLK]
	cmp	r1, #0
	ite	ne
	ldrne	r1, =cs_orange
	ldreq	r1, =au_white
	pop	{r4, r5, r6, lr}
	b	cs_color

@ au_start - the known value and the options to amp.s, amp_start (new / next); running -> RUN,
@   refused -> AU_RES (said on CLIP).
	.thumb_func
	.type	au_start, %function
au_start:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldr	r3, =OWN_AMP
	ldr	r0, [r4, #AU_PK]
	movs	r1, #0			@ r1 = known value, r2 = options
	movs	r2, #0
	cbnz	r0, 3f
	ldr	r0, [r4, #AU_IDX]	@ a required one: 120k / 470k / 2.2M are link parts (own
	cmp	r0, #NREQ_LINK		@   1 kHz phase in fit.s), swept like the others
	it	hs
	movhs	r2, #KO_LINK
	b	1f
3:	ldr	r1, [r4, #AU_KV]
	movs	r2, #KO_1K		@ a measured part: code 0
	cmp	r0, #1
	bne	1f
	ldr	r0, [r4, #AU_TOL]	@ a 0.1 % part: code 1..4
	adds	r0, r0, #1
	orrs	r2, r2, r0
1:	str	r1, [r3, #AM_KNOWN]
	str	r2, [r3, #AM_KOPT]
	ldr	r0, [r4, #AU_IDX]	@ the part: a required one's index, a precision part NREQ + its
	ldr	r1, [r4, #AU_PK]	@   number (a redo writes the same part again: the new copy
	cmp	r1, #0			@   replaces the old one once complete)
	it	ne
	addne	r0, r0, #NREQ
	str	r0, [r3, #AM_NPART]
	ldr	r0, [r4, #AU_NEW]
	bl	amp_start
	cbz	r0, 2f
	str	r0, [r4, #AU_RES]
	ldr	r1, =OWN_AMP		@ refused: nothing left behind
	movs	r2, #0
	str	r2, [r1, #AM_KNOWN]
	str	r2, [r1, #AM_KOPT]
	pop	{r4, pc}
2:	str	r0, [r4, #AU_NEW]	@ the new run is in force now
	movs	r0, #M_RUN
	pop	{r4, lr}
	b	au_mode

@ au_fit - the fit (amp_fit_start): running -> FIT, refused -> ENDF with the reason. au_save - Save
@   (amp_save_start): running -> FIT ("Saving..."), refused -> NOSAVE with the reason.
	.thumb_func
	.type	au_save, %function
au_save:
	ldr	r0, =amp_save_start
	movs	r1, #M_NOSAVE
	b	au_run
	.thumb_func
	.type	au_fit, %function
au_fit:
	ldr	r0, =amp_fit_start
	movs	r1, #M_ENDF
au_run:					@ r0 = the start, r1 = the mode for a refusal
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r1
	orr	r0, r0, #1
	blx	r0
	movs	r1, #M_FIT
	cbz	r0, 1f
	adds	r0, r0, #100
	mov	r1, r5
1:	str	r0, [r4, #AU_RES]
	mov	r0, r1
	pop	{r4, r5, r6, lr}
	b	au_mode

@ au_end - the end screen for the fit's result (AM_WHY): failed or stopped -> ENDF; ready with a
@   drifted resistor -> ENDP (no Save); else END (AW_FITCOV: the part named as a warning).
@   AU_PSEL = the Redo choice it names (0 none).
	.thumb_func
	.type	au_end, %function
au_end:
	ldr	r3, =OWN_AUI
	movs	r0, #0
	str	r0, [r3, #AU_PSEL]
	str	r0, [r3, #AU_RES]	@ ENDF: the reason is AM_WHY's
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_FITRDY
	beq	1f
	cmp	r1, #AW_FITCOV
	beq	1f
	movs	r0, #M_ENDF
	b	au_mode
1:	ldr	r2, [r3, #AU_DRIFT]
	cbz	r2, 2f
	rbit	r2, r2
	clz	r2, r2			@ the first one that drifted
	str	r2, [r3, #AU_PSEL]
	movs	r0, #M_ENDP
	b	au_mode
2:	cmp	r1, #AW_FITCOV
	bne	3f
	ldr	r2, =FIT_RAM
	ldr	r2, [r2, #FT_RES]	@ the part: a required one's index, else a precision part
	cmp	r2, #NREQ
	it	hs
	movhs	r2, #RS_PREC
	str	r2, [r3, #AU_PSEL]
3:	movs	r0, #M_END
	b	au_mode

	.ltorg

@ ----------------------------------------------------------------------------
@ Drawing.
@ au_mode - r0 = mode: set, the first button chosen, shown. au_show - the panel of the mode:
@   title, lines and buttons from au_modes, then the mode's own part.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_mode, %function
au_mode:
	ldr	r1, =OWN_AUI
	str	r0, [r1, #AU_MODE]
	movs	r0, #0
	str	r0, [r1, #AU_SEL]
	.thumb_func
	.type	au_show, %function
au_show:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_OFF
	beq	.Lsh_out
	subs	r0, r0, #1
	movs	r1, #MT_SIZE
	ldr	r6, =au_modes
	mla	r6, r0, r1, r6		@ r6 = the entry
	ldr	r0, =au_full
	bl	au_obj
	mov	r5, r0			@ r5 = panel
	movs	r0, #0
	str	r0, [r4, #AU_L1]
	str	r0, [r4, #AU_L2]
	mov	r0, r5
	bl	au_title
	mov	r7, r0			@ r7 = title
	ldr	r1, [r6, #0]
	cbz	r1, 1f
	bl	fn_0802285c
1:	ldr	r1, [r6, #4]
	cbz	r1, 2f
	mov	r0, r5
	bl	au_lines
2:	ldr	r8, [r6, #12]		@ the buttons: count, names
	movs	r9, #0
	cmp	r8, #0
	beq	3f
	ldr	r9, [r8], #4
3:	str	r9, [r4, #AU_NB]
	bl	au_nsel			@ r10 = the chosen button (PVAL: after the fields)
	ldr	r0, [r4, #AU_SEL]
	sub	r10, r0, r1
	ldr	r0, =au_btn		@ the spec, x set per button
	ldm	r0, {r0, r1, r2, r3}
	add	r12, r4, #AU_SPEC
	stm	r12, {r0, r1, r2, r3}
	movs	r0, #104		@ x of the first: centred, 96 wide, 8 apart
	mul	r0, r0, r9
	rsb	r0, r0, #328
	lsrs	r0, r0, #1
	strh	r0, [r4, #AU_SPEC + 4]
	movs	r6, #0			@ r6 = button (the entry is read again below)
4:	cmp	r6, r9
	bhs	5f
	mov	r0, r5
	add	r1, r4, #AU_SPEC
	bl	cs_box
	ldr	r1, [r8, r6, lsl #2]
	cmp	r6, r10
	ite	eq
	ldreq	r3, =cs_dark		@ the chosen one: dark on blue
	ldrne	r3, =cs_muted
	ldr	r2, =FONT_S
	bl	pc_btext_f
	ldrh	r0, [r4, #AU_SPEC + 4]
	adds	r0, r0, #104
	strh	r0, [r4, #AU_SPEC + 4]
	adds	r6, r6, #1
	b	4b
5:	ldr	r0, [r4, #AU_MODE]	@ the mode's own part
	subs	r0, r0, #1
	movs	r1, #MT_SIZE
	ldr	r6, =au_modes
	mla	r6, r0, r1, r6
	ldr	r3, [r6, #8]
	cbz	r3, .Lsh_out
	orr	r3, r3, #1
	mov	r0, r5
	mov	r1, r7
	blx	r3
.Lsh_out:
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

	.ltorg

@ au_close - the panel deleted, the screen closed.
	.thumb_func
	.type	au_close, %function
au_close:
	ldr	r1, =OWN_AUI
	movs	r0, #M_OFF
	str	r0, [r1, #AU_MODE]
@ au_del - the panel deleted (fn_08023690 with its children).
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

@ au_lines - r0 = parent, r1 = line table (text word, x halfword, y halfword | MUTED | BIG; text 0
@   ends it): a label per line (18 px; BIG 22 px). Keeps r4..r11.
	.thumb_func
	.type	au_lines, %function
au_lines:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r4, r0
	mov	r5, r1
1:	ldr	r1, [r5], #8
	cbz	r1, 2f
	ldrh	r2, [r5, #-4]
	ldrh	r6, [r5, #-2]
	mov	r0, r4
	ubfx	r3, r6, #0, #14
	bl	ky_label
	mov	r7, r0
	tst	r6, #BIG
	beq	3f
	ldr	r2, =FONT_L
	bl	ky_font
3:	tst	r6, #MUTED
	beq	1b
	mov	r0, r7
	bl	ky_muted
	b	1b
2:	pop	{r4, r5, r6, r7, r8, pc}

@ au_label - r0 = parent, r2 = x, r3 = y: an empty label of the 18 px font -> r0.
	.thumb_func
	.type	au_label, %function
au_label:
	ldr	r1, =cs_empty
	b.w	ky_label

@ au_at - r0 = parent, r3 = y: an empty label at x 12 -> r0. au_big - the same in 22 px.
	.thumb_func
	.type	au_at, %function
au_at:
	movs	r2, #12
	b	au_label
	.thumb_func
	.type	au_big, %function
au_big:
	push	{r4, lr}
	bl	au_at
	mov	r4, r0
	ldr	r2, =FONT_L
	bl	ky_font
	mov	r0, r4
	pop	{r4, pc}

@ au_title - r0 = parent: the title label (22 px, orange) at the top left -> r0.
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

@ au_rtitle - r0 = title label: "Resistor n of 6" / "Precision resistor n" (AU_PK, AU_IDX).
	.thumb_func
	.type	au_rtitle, %function
au_rtitle:
	ldr	r3, =OWN_AUI
	ldr	r2, [r3, #AU_IDX]
	adds	r2, r2, #1
	ldr	r3, [r3, #AU_PK]
	ldr	r1, =f_rtitle
	cmp	r3, #0
	it	ne
	ldrne	r1, =f_ptitle
	b.w	fn_080228d0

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

@ au_unit - r0 = out, r1 = 0 Ohm / 1 kOhm / 2 MOhm: "kΩ" with its 0 -> r0 = the 0's address.
	.thumb_func
	.type	au_unit, %function
au_unit:
	ldr	r2, =unit_ch
	ldrb	r2, [r2, r1]
	cbz	r2, 1f
	strb	r2, [r0], #1
1:	movs	r2, #0xCE		@ Omega (UTF-8)
	strb	r2, [r0], #1
	movs	r2, #0xA9
	strb	r2, [r0], #1
	movs	r2, #0
	strb	r2, [r0]
	bx	lr

@ au_udec - r0 = out, r1 = value: its decimal digits -> r0 after them. au_digits - r2 = the
@   place of the first digit (1, 10, ..): exactly that many digits. Change r1..r3, r12.
	.thumb_func
	.type	au_udec, %function
au_udec:
	movs	r2, #1
	movs	r12, #10
1:	mul	r3, r2, r12
	cmp	r3, r1
	bhi	au_digits
	mov	r2, r3
	b	1b
	.thumb_func
	.type	au_digits, %function
au_digits:
	movs	r12, #10
1:	udiv	r3, r1, r2
	mls	r1, r3, r2, r1
	adds	r3, r3, #'0'
	strb	r3, [r0], #1
	udiv	r2, r2, r12
	cmp	r2, #0
	bne	1b
	bx	lr

@ au_ohm - s0 = Ohm (1 .. 1e6), r0 = out: three digits and the unit ("46.5 Ω", "983 Ω",
@   "9.99 kΩ") -> r0 = the 0's address. Keeps r4..r11.
	.thumb_func
	.type	au_ohm, %function
au_ohm:
	push	{r4, r5, lr}
	movs	r4, #0			@ r4 = unit
	ldr	r1, =F_1E3
	vmov	s1, r1
1:	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	2f
	cmp	r4, #2
	bhs	2f
	vdiv.f32	s0, s0, s1
	adds	r4, r4, #1
	b	1b
2:	movs	r5, #2			@ r5 = decimals: 2 below 10, 1 below 100, else 0
	vmov.f32	s1, #10.0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	3f
	movs	r5, #1
	vmul.f32	s1, s1, s1
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	ge
	movge	r5, #0
3:	vmov.f32	s1, #10.0
	mov	r1, r5
4:	cbz	r1, 5f
	vmul.f32	s0, s0, s1
	subs	r1, r1, #1
	b	4b
5:	vcvtr.u32.f32	s0, s0
	vmov	r1, s0			@ the value x 10^decimals
	movs	r2, #1
	movs	r3, #10
	cbz	r5, 6f
	cmp	r5, #2
	ite	eq
	moveq	r2, #100
	movne	r2, #10
6:	udiv	r3, r1, r2		@ r3 = whole part
	mls	r12, r3, r2, r1		@ r12 = fraction
	push	{r2, r12}
	mov	r1, r3
	bl	au_udec
	pop	{r2, r12}
	cbz	r5, 7f
	movs	r1, #'.'
	strb	r1, [r0], #1
	mov	r1, r12
	movs	r3, #10
	udiv	r2, r2, r3
	bl	au_digits
7:	movs	r1, #' '
	strb	r1, [r0], #1
	mov	r1, r4
	bl	au_unit
	pop	{r4, r5, pc}

@ au_vtxt - r0 = out, r1 = the field in [ ] (0..4 a digit, 5 the scale, else none): the PVAL
@   value ("4.9900 kΩ") -> r0 = the 0's address. Keeps r4..r11.
	.thumb_func
	.type	au_vtxt, %function
au_vtxt:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r6, r1			@ r6 = field
	ldr	r5, [r4, #AU_SCALE]
	ldr	r1, =sc_point
	ldrb	r5, [r1, r5]		@ r5 = digits before the point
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
	ldr	r1, [r4, #AU_SCALE]	@ the unit: Ohm for scales 0, 1; kOhm for 2, 3
	lsrs	r1, r1, #1
	bl	au_unit
	cmp	r6, #5
	bne	3f
	movs	r2, #']'
	strb	r2, [r0], #1
	movs	r2, #0
	strb	r2, [r0]
3:	pop	{r4, r5, r6, pc}

@ au_known -> s0 = the PVAL value in Ohm: the digits as one number x the scale's factor.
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

@ au_popc - r0 = bits -> r0 = how many are set. Changes r1.
	.thumb_func
	.type	au_popc, %function
au_popc:
	mov	r1, r0
	movs	r0, #0
1:	cbz	r1, 2f
	subs	r2, r1, #1
	ands	r1, r1, r2
	adds	r0, r0, #1
	b	1b
2:	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ The modes' own parts: r0 = panel, r1 = title label (AAPCS).
@ ----------------------------------------------------------------------------
@ RESUME: n of 6 done, next, precision parts.
	.thumb_func
	.type	x_resume, %function
x_resume:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	movs	r3, #40
	bl	au_at
	mov	r6, r0
	ldr	r0, [r4, #AU_DONE]
	bl	au_popc
	mov	r2, r0
	mov	r0, r6
	ldr	r1, =f_ndone
	bl	fn_080228d0
	mov	r0, r5
	bl	x_next
	ldr	r2, [r4, #AU_NPREC]
	cbz	r2, 1f
	mov	r0, r5
	movs	r3, #88
	push	{r2}
	bl	au_at
	pop	{r2}
	ldr	r1, =f_nprec
	bl	fn_080228d0
1:	pop	{r4, r5, r6, pc}

@ REDO: the choice (AU_RSEL 0..NRSEL - 1) in 22 px at y 92.
	.thumb_func
	.type	x_redo, %function
x_redo:
	push	{r4, lr}
	movs	r3, #92
	bl	au_big
	ldr	r1, =OWN_AUI
	ldr	r1, [r1, #AU_RSEL]
	ldr	r2, =redo_names
	ldr	r1, [r2, r1, lsl #2]
	pop	{r4, lr}
	b	fn_0802285c

@ x_next - r0 = panel: "Next: <au_next_name>" at y 64.
	.thumb_func
	.type	x_next, %function
x_next:
	push	{r4, lr}
	movs	r3, #64
	bl	au_at
	mov	r4, r0
	bl	au_next_name
	mov	r2, r1
	mov	r0, r4
	ldr	r1, =f_next
	pop	{r4, lr}
	b.w	fn_080228d0

@ CLIP: the title, "Clip in x" (L1, 22 px), the status (L2); the first check at the next pass.
	.thumb_func
	.type	x_clip, %function
x_clip:
	push	{r4, r5, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movs	r3, #48
	bl	au_big
	str	r0, [r4, #AU_L1]
	ldr	r1, =f_clipin
	add	r2, r4, #AU_NAME
	bl	fn_080228d0
	mov	r0, r5
	movs	r3, #86
	bl	au_at
	str	r0, [r4, #AU_L2]
	ldr	r1, =s_waiting
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L2]
	bl	ky_muted
	pop	{r4, r5, pc}

@ RUN: the title, "Measuring x", the live lines (au_live).
	.thumb_func
	.type	x_run, %function
x_run:
	push	{r4, r5, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movs	r3, #44
	bl	au_big
	ldr	r1, =f_meas
	add	r2, r4, #AU_NAME
	bl	fn_080228d0
	movs	r3, #82
	b	x_live2
@ FIT: the live lines at y 50.
	.thumb_func
	.type	x_fit, %function
x_fit:
	push	{r4, r5, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	movs	r3, #50
x_live2:				@ r3 = y: L1, L2 below it (muted), the first text
	push	{r3}
	mov	r0, r5
	bl	au_at
	str	r0, [r4, #AU_L1]
	pop	{r3}
	adds	r3, r3, #22
	mov	r0, r5
	bl	au_at
	str	r0, [r4, #AU_L2]
	bl	ky_muted
	pop	{r4, r5, lr}
	b	au_live

@ DONE: "x done", points kept, unclip, next.
	.thumb_func
	.type	x_done, %function
x_done:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movs	r3, #36
	bl	au_big
	ldr	r1, =f_xdone
	add	r2, r4, #AU_NAME
	bl	fn_080228d0
	mov	r0, r5
	movs	r3, #104
	bl	au_at
	ldr	r1, =s_unclip
	bl	fn_0802285c
	mov	r0, r5
	movs	r3, #128
	bl	au_at
	mov	r6, r0
	bl	au_next_name
	mov	r2, r1
	mov	r0, r6
	ldr	r1, =f_next
	bl	fn_080228d0
	mov	r0, r5
	movs	r3, #70
	bl	au_at
	ldr	r1, =f_kept
	ldr	r3, =OWN_AMP
	ldr	r2, [r3, #AM_KEPT]
	ldr	r3, [r3, #AM_FL]
	tst	r3, #1
	ite	ne
	ldrne	r3, =s_nsettled
	ldreq	r3, =cs_empty
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ FAIL: "x not kept", why.
	.thumb_func
	.type	x_fail, %function
x_fail:
	push	{r4, r5, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movs	r3, #36
	bl	au_big
	ldr	r1, =f_xfail
	add	r2, r4, #AU_NAME
	bl	fn_080228d0
	mov	r0, r5
	movs	r3, #70
	bl	au_at
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_FULL
	it	hi
	movhi	r1, #0
	ldr	r2, =sweep_why
	ldr	r1, [r2, r1, lsl #2]
	pop	{r4, r5, lr}
	b	au_orange

@ au_orange - r0 = label, r1 = text: set, orange.
	.thumb_func
	.type	au_orange, %function
au_orange:
	push	{r4, lr}
	mov	r4, r0
	bl	fn_0802285c
	mov	r0, r4
	ldr	r1, =cs_orange
	pop	{r4, lr}
	b.w	cs_color

@ PASK: the title and the question of AU_PK, precision parts so far.
	.thumb_func
	.type	x_pask, %function
x_pask:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	ldr	r6, [r4, #AU_PK]
	mov	r0, r1
	cmp	r6, #1
	ite	eq
	ldreq	r1, =s_tpa
	ldrne	r1, =s_tpb
	bl	fn_0802285c
	mov	r0, r5
	cmp	r6, #1
	ite	eq
	ldreq	r1, =ln_pa
	ldrne	r1, =ln_pb
	bl	au_lines
	ldr	r2, [r4, #AU_NPREC]
	cbz	r2, 1f
	mov	r0, r5
	movs	r3, #156
	push	{r2}
	bl	au_at
	pop	{r2}
	ldr	r1, =f_pcount
	bl	fn_080228d0
1:	pop	{r4, r5, r6, pc}

@ PVAL: the value (L1) and for a 0.1 % part the tolerance (L2), the fields marked; a refusal.
	.thumb_func
	.type	x_pval, %function
x_pval:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	ldr	r6, [r4, #AU_PK]
	mov	r0, r1
	cmp	r6, #1
	ite	eq
	ldreq	r1, =s_tpa
	ldrne	r1, =s_tpb
	bl	fn_0802285c
	mov	r0, r5
	cmp	r6, #1
	ite	eq
	ldreq	r1, =ln_va
	ldrne	r1, =ln_vb
	bl	au_lines
	add	r0, r4, #AU_BUF
	ldr	r1, [r4, #AU_SEL]
	bl	au_vtxt
	mov	r0, r5
	add	r1, r4, #AU_BUF
	movs	r2, #24
	movs	r3, #66
	bl	ky_label
	cmp	r6, #1
	bne	1f
	mov	r0, r5
	movs	r2, #24
	movs	r3, #118
	bl	au_label
	ldr	r1, [r4, #AU_SEL]
	cmp	r1, #6
	ite	eq
	ldreq	r1, =f_fsel
	ldrne	r1, =f_s
	ldr	r2, [r4, #AU_TOL]
	ldr	r3, =tol_names
	ldr	r2, [r3, r2, lsl #2]
	bl	fn_080228d0
1:	ldr	r0, [r4, #AU_RES]
	cbz	r0, 2f
	mov	r0, r5
	movs	r3, #146
	bl	au_at
	ldr	r1, =s_range
	bl	au_orange
2:	pop	{r4, r5, r6, pc}

@ END / ENDP / ENDF: the resistors, then END the scale and a coverage warning, ENDP the resistor
@   that drifted, ENDF why.
	.thumb_func
	.type	x_end, %function
x_end:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	movs	r3, #40			@ "Resistors: n (+ m precision)"
	bl	au_at
	mov	r6, r0
	ldr	r0, [r4, #AU_DONE]
	bl	au_popc
	mov	r2, r0
	ldr	r3, [r4, #AU_NPREC]
	ldr	r1, =f_nres
	cmp	r3, #0
	it	ne
	ldrne	r1, =f_nresp
	mov	r0, r6
	bl	fn_080228d0
	mov	r0, r5
	movs	r3, #64
	bl	au_at			@ r0 = the line at y 64
	ldr	r1, [r4, #AU_MODE]
	cmp	r1, #M_ENDF
	bne	1f
	pop	{r4, r5, r6, lr}	@ ENDF: why
	b	au_why
1:	cmp	r1, #M_ENDP
	bne	2f
	ldr	r1, =f_drift		@ ENDP: "x drifted while measured"
	bl	au_pname
	pop	{r4, r5, r6, pc}
2:	ldr	r1, =FIT_RAM		@ END: the scale
	ldr	r2, [r1, #FT_GK]
	cmp	r2, #3
	it	hi
	movhi	r2, #0
	ldr	r1, =gauge_names
	ldr	r2, [r1, r2, lsl #2]
	ldr	r1, =f_scale
	bl	fn_080228d0
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_WHY]
	cmp	r0, #AW_FITCOV
	bne	3f
	mov	r0, r5			@ a cell without its 1 kHz term: the part, as a warning
	movs	r3, #96
	bl	au_at
	ldr	r1, =f_cov
	bl	au_pname
	mov	r0, r5
	movs	r3, #116
	bl	au_at
	ldr	r1, =s_cov2
	bl	fn_0802285c
3:	pop	{r4, r5, r6, pc}

@ au_pname - r0 = label, r1 = format with one %s: the resistor AU_PSEL names (a precision part:
@   "A precision part"), orange.
	.thumb_func
	.type	au_pname, %function
au_pname:
	push	{r4, lr}
	mov	r4, r0
	ldr	r2, =OWN_AUI
	ldr	r2, [r2, #AU_PSEL]
	cmp	r2, #NREQ
	ite	lo
	ldrlo	r3, =req_names
	ldrhs	r3, =s_aprec
	it	lo
	ldrlo	r2, [r3, r2, lsl #2]
	it	hs
	movhs	r2, r3
	bl	fn_080228d0
	mov	r0, r4
	ldr	r1, =cs_orange
	pop	{r4, lr}
	b.w	cs_color

@ NOSAVE: why at y 40.
	.thumb_func
	.type	x_nosave, %function
x_nosave:
	movs	r3, #40
	push	{lr}
	bl	au_at
	pop	{lr}
@ au_why - r0 = label: why the fit / save did not happen (AU_RES = 100 + the start's refusal, else
@   AM_WHY), orange.
	.thumb_func
	.type	au_why, %function
au_why:
	ldr	r1, =OWN_AUI
	ldr	r3, [r1, #AU_RES]	@ r3 = why
	cbnz	r3, 1f
	ldr	r3, =OWN_AMP
	ldr	r3, [r3, #AM_WHY]
1:	ldr	r1, =fit_why		@ 2 Stop, 3 left, 10..14 the fit's, 101..104 refused
	subs	r2, r3, #100
	cmp	r2, #4
	bls	2f
	subs	r2, r3, #AW_FITOK - 5
	cmp	r3, #AW_FITOK
	blo	3f
	cmp	r3, #AW_FITWR
	bls	2f
3:	movs	r2, #0
	cmp	r3, #2
	it	eq
	moveq	r2, #10
	cmp	r3, #3
	it	eq
	moveq	r2, #11
2:	ldr	r1, [r1, r2, lsl #2]
	b	au_orange

	.ltorg

@ ----------------------------------------------------------------------------
@ au_live - RUN / FIT: the two live lines for the state now.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_live, %function
au_live:
	push	{r4, r5, r6, r7, lr}
	sub	sp, #12
	ldr	r4, =OWN_AUI
	ldr	r5, =OWN_AMP
	bl	now
	str	r0, [r4, #AU_T]
	ldr	r0, [r4, #AU_L1]
	cmp	r0, #0
	beq	.Ltx_out
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_FIT
	bne	.Ltx_run
	ldr	r6, =FIT_RAM
	ldr	r0, [r6, #FT_STG]
	cmp	r0, #FG_SAVE
	beq	4f
	cmp	r0, #FG_FQ
	bne	1f
4:	ldr	r0, [r4, #AU_L1]	@ the save (amplitude record, then fq.s): keys do nothing
	ldr	r1, =s_saving
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_wait
	bl	fn_0802285c
	b	.Ltx_out
1:	ldr	r0, [r4, #AU_L1]
	ldr	r1, =f_fitting
	ldr	r2, [r6, #FT_PASS]
	cmp	r2, #NPASS		@ the coverage scan after the last pass
	it	hs
	movhs	r2, #NPASS - 1
	adds	r2, r2, #1
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_anykey
	bl	fn_0802285c
	b	.Ltx_out
.Ltx_run:
	ldr	r0, [r4, #AU_L1]	@ "n points so far"
	ldr	r1, =f_sofar
	ldr	r2, [r5, #AM_KEPT]
	bl	fn_080228d0
	ldr	r0, [r5, #AM_FSTEP]	@ r6 = the frequency's name (steps 0..14)
	cmp	r0, #14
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
1:	cmp	r0, #AS_DC
	bne	3f
	ldr	r0, [r4, #AU_L2]	@ the offset's DC settling
	ldr	r1, =f_dc
	mov	r2, r6
	bl	fn_080228d0
	b	.Ltx_out
3:	cmp	r0, #AS_AUTO
	bne	2f
	ldr	r0, [r4, #AU_L2]	@ finding the auto cell
	ldr	r1, =f_auto
	mov	r2, r6
	bl	fn_080228d0
	b	.Ltx_out
2:	vldr	s0, [r5, #AM_DRV]	@ a point: frequency, cell i of n, the drive in V
	ldr	r0, =F_1E3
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

	.section .rodata.own.ampui,"a",%progbits
	.p2align 2
@ the modes, from M_INTRO: title (0: the mode's part sets it), line table, the mode's part,
@ buttons (count, names), the buttons' actions (4 bytes)
au_modes:
	.word	s_title, ln_intro, 0, b_intro			@ INTRO
	.byte	A_NEW, A_LEAVE, 0, 0
	.word	s_title, ln_resume, x_resume, b_resume		@ RESUME
	.byte	A_NEXT, A_RMENU, A_LEAVE, 0
	.word	0, ln_clip, x_clip, b_exit			@ CLIP
	.byte	A_LEAVE, 0, 0, 0
	.word	0, ln_run, x_run, 0				@ RUN
	.byte	0, 0, 0, 0
	.word	0, 0, x_done, b_next				@ DONE
	.byte	A_NEXT, A_LEAVE, 0, 0
	.word	0, ln_fail, x_fail, b_again			@ FAIL
	.byte	A_AGAIN, A_LEAVE, 0, 0
	.word	0, 0, x_pask, b_yes				@ PASK
	.byte	A_YES, A_SKIP, A_LEAVE, 0
	.word	0, 0, x_pval, b_val				@ PVAL
	.byte	A_VAL, A_BACK, 0, 0
	.word	s_ready, ln_end, x_end, b_end			@ END
	.byte	A_SAVE, A_RMENU, A_LEAVE, 0
	.word	s_title, 0, x_fit, 0				@ FIT
	.byte	0, 0, 0, 0
	.word	s_saved, ln_saved, 0, b_saved			@ SAVED
	.byte	A_KELV, A_LEAVE, 0, 0
	.word	s_notfit, ln_endf, x_end, b_endf		@ ENDF
	.byte	A_FIT, A_RMENU, A_LEAVE, 0
	.word	s_notsaved, ln_unch, x_nosave, b_again		@ NOSAVE
	.byte	A_FIT, A_LEAVE, 0, 0
	.word	s_redot, ln_redo, x_redo, b_redo		@ REDO
	.byte	A_REDO, A_RESUME, 0, 0
	.word	s_tagain, ln_endp, x_end, b_redoc		@ ENDP
	.byte	A_RMENU, A_LEAVE, 0, 0
b_intro:	.word	2, s_bstart, s_bexit
b_resume:	.word	3, s_bcont, s_bredo, s_bexit
b_redo:		.word	2, s_bredo, s_bback
b_end:		.word	3, s_bsave, s_bredo, s_bexit
b_endf:		.word	3, s_bagain, s_bredo, s_bexit
b_redoc:	.word	2, s_bredo, s_bexit
b_saved:	.word	2, s_bkelv, s_bdone
b_exit:		.word	1, s_bexit
b_next:		.word	2, s_bnext, s_bexit
b_again:	.word	2, s_bagain, s_bexit
b_yes:		.word	3, s_byes, s_bskip, s_bexit
b_val:		.word	2, s_bnext, s_bback
@ box specs (keys.s cs_box): w, h, x, y; fill r g b, edge r g b, radius, border
au_full:	.hword	320, 240, 0, 0
		.byte	0x0A, 0x14, 0x24, 0x0A, 0x14, 0x24, 0, 0
au_btn:		.hword	96, 32, 0, 196
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
@ the required resistors (on-meter calibration design 2, 2026-12-21): accepted within +-10 % (f32
@ low, high)
req_win:	.float	9.0, 11.0, 42.3, 51.7, 900.0, 1100.0, 9000.0, 11000.0
		.float	108000.0, 132000.0, 423000.0, 517000.0, 1980000.0, 2420000.0
redo_names:				@ REDO's choices (req_names = the first NREQ)
req_names:	.word	s_r10, s_r47, s_r1k, s_r10k, s_r120k, s_r470k, s_r2m2, s_rprec, s_rall
sc_mult:	.float	0.001, 0.01, 0.1, 1.0	@ PVAL value: the digits as a number x this = Ohm
@ line tables: text, x, y | MUTED | BIG
ln_intro:	.word	s_kel1			@ 1.02.37: the fit takes the clips out with their
		.hword	12, 30			@   short + open (fit.s fit_fix), so they come first
		.word	s_kel2
		.hword	12, 50
		.word	s_need
		.hword	12, 76
		.word	s_set
		.hword	12, 96
		.word	s_set2
		.hword	12, 116
		.word	s_metal
		.hword	12, 140 | MUTED
		.word	s_usb
		.hword	12, 158 | MUTED
		.word	s_hours
		.hword	12, 176 | MUTED
		.word	0
ln_resume:	.word	s_rcont
		.hword	12, 120 | MUTED
		.word	s_rover
		.hword	12, 140 | MUTED
		.word	0
ln_clip:	.word	s_auto1
		.hword	12, 124 | MUTED
		.word	s_auto2
		.hword	12, 144 | MUTED
		.word	0
ln_run:		.word	s_hands
		.hword	12, 140 | MUTED
		.word	s_anykey
		.hword	12, 160 | MUTED
		.word	0
ln_fail:	.word	s_again
		.hword	12, 104 | MUTED
		.word	0
ln_pa:		.word	s_better
		.hword	12, 40 | MUTED
		.word	s_pa1
		.hword	12, 66
		.word	s_pa2
		.hword	12, 86
		.word	s_prange
		.hword	12, 116 | MUTED
		.word	0
ln_pb:		.word	s_better
		.hword	12, 40 | MUTED
		.word	s_pb1
		.hword	12, 66
		.word	s_pb2
		.hword	12, 86
		.word	s_pb3
		.hword	12, 106
		.word	s_prange
		.hword	12, 132 | MUTED
		.word	0
ln_va:		.word	s_vprint
		.hword	12, 44
		.word	s_vtol
		.hword	12, 96
		.word	s_hval
		.hword	12, 170 | MUTED
		.word	0
ln_vb:		.word	s_vmeas
		.hword	12, 44
		.word	s_hval
		.hword	12, 170 | MUTED
		.word	0
ln_end:		.word	s_esave
		.hword	12, 140 | MUTED
		.word	s_ecanc
		.hword	12, 160 | MUTED
		.word	0
ln_endp:	.word	s_pd2
		.hword	12, 88
		.word	s_pd3
		.hword	12, 108 | MUTED
		.word	0
ln_endf:	.word	s_fagain
		.hword	12, 88 | MUTED
		.word	0
ln_saved:	.word	s_sv1
		.hword	12, 40
		.word	s_sv2
		.hword	12, 60
		.word	s_redo
		.hword	12, 92 | MUTED
		.word	s_redo2
		.hword	12, 112 | MUTED
		.word	0
ln_unch:	.word	s_unch
		.hword	12, 64 | MUTED
		.word	0
ln_redo:	.word	s_rd1
		.hword	12, 40
		.word	s_rd2
		.hword	12, 132 | MUTED
		.word	s_rd3
		.hword	12, 152 | MUTED
		.word	s_rd4
		.hword	12, 172 | MUTED
		.word	0
fstep_names:	.word	s_f1k, s_f10k, s_f100k, s_f100, s_f20, s_f50, s_f20k, s_f30k, s_f50k, s_f70k
		.word	s_o100, s_o1k, s_o10k, s_o100k, s_fchk
gauge_names:	.word	cs_empty, s_gk1, s_gk2, s_gk3
tol_names:	.word	s_t1, s_t2, s_t3, s_t4
start_why:	.word	cs_empty, s_busy, s_busy, s_nonew, s_full	@ amp_start's answers
sweep_why:	.word	s_w_unknown, cs_empty, s_w2_, s_w3_, s_w4_, s_w5_, s_w6_, s_w7_, s_w8_, s_w9_
fit_why:	.word	s_w_unknown, s_busy, s_busy, s_r_nonew, s_busy	@ 100 + amp_fit_start's
		.word	s_fw10, s_fw11, s_fw12, s_fw13, s_fw14		@ the fit's 10..14
		.word	s_w2_, s_w3_					@ Stop, left
sc_point:	.byte	2, 3, 1, 2		@ PVAL value: digits before the point per scale
unit_ch:	.byte	0, 'k', 'M'
au_white:	.byte	0xFF, 0xFF, 0xFF

s_title:	.asciz	"Cal. amplitude"
s_bstart:	.asciz	"Start"
s_bexit:	.asciz	"Cancel"		@ was "Exit" (owner 2026-12-17: says it is not saved)
s_bcont:	.asciz	"Continue"
s_bredo:	.asciz	"Redo"
s_redot:	.asciz	"Redo a resistor"
s_rd1:		.asciz	"Measure again or add:"
s_rd2:		.asciz	"\xe2\x96\xb2\xe2\x96\xbc choose"
s_rd3:		.asciz	"The old one is kept until the"
s_rd4:		.asciz	"new one is done."
s_rall:		.asciz	"All seven (start over)"
s_rprec:	.asciz	"Add a precision part"
s_bnext:	.asciz	"Next"
s_bagain:	.asciz	"Try again"
s_byes:		.asciz	"Yes"
s_bskip:	.asciz	"Skip"
s_bback:	.asciz	"Back"
s_bsave:	.asciz	"Save"
s_bdone:	.asciz	"Done"
s_bkelv:	.asciz	"Kelvin"
s_kel1:		.asciz	"First calibrate the Kelvin clips:"
s_kel2:		.asciz	"short + open."
s_need:		.asciz	"You need 7 resistors, one of each:"
s_set:		.asciz	"10 \xce\xa9, 47 \xce\xa9, 1k, 10k, 120k,"
s_set2:		.asciz	"470k, 2.2M; each within 10 %."
s_metal:	.asciz	"Metal film best, carbon works too."
s_usb:		.asciz	"Unplug USB: run it on battery."
s_hours:	.asciz	"Takes hours; stop and go on later."
s_r10:		.asciz	"10 \xce\xa9"
s_r47:		.asciz	"47 \xce\xa9"
s_r1k:		.asciz	"1 k\xce\xa9"
s_r10k:		.asciz	"10 k\xce\xa9"
s_r120k:	.asciz	"120 k\xce\xa9"
s_r470k:	.asciz	"470 k\xce\xa9"
s_r2m2:		.asciz	"2.2 M\xce\xa9"
s_aprec:	.asciz	"A precision part"
f_ndone:	.asciz	"Resistors done: %d of 7"
f_nprec:	.asciz	"Precision resistors: %d"
f_next:		.asciz	"Next: %s"
s_nx_fit:	.asciz	"the fit"
s_rcont:	.asciz	"Continue: measure the next one."
s_rover:	.asciz	"Start over: erase them first."
f_rtitle:	.asciz	"Resistor %d of 7"
f_ptitle:	.asciz	"Precision resistor %d"
f_clipin:	.asciz	"Clip in %s"
s_waiting:	.asciz	"Waiting for the resistor"
f_reads:	.asciz	"Reads %s"
f_notit:	.asciz	"Reads %s: not %s"
s_auto1:	.asciz	"It starts by itself once the"
s_auto2:	.asciz	"reading is right. Then hands off."
f_meas:		.asciz	"Measuring %s"
s_hands:	.asciz	"Hands off until it is done."
f_sofar:	.asciz	"%d points so far"
f_warm:		.asciz	"Warming up %d:%02d, at most 5:00"
f_auto:		.asciz	"%s: finding the range"
f_point:	.asciz	"%s  cell %d of %d  %d.%03d V"
s_f1k:		.asciz	"1 kHz"
s_f10k:		.asciz	"10 kHz"
s_f100k:	.asciz	"100 kHz"
s_f100:		.asciz	"100 Hz"
s_f20:		.asciz	"20 Hz"
s_f50:		.asciz	"50 Hz"
s_f20k:		.asciz	"20 kHz"
s_f30k:		.asciz	"30 kHz"
s_f50k:		.asciz	"50 kHz"
s_f70k:		.asciz	"70 kHz"
s_fchk:		.asciz	"1 kHz check"
s_o100:		.asciz	"100 Hz offset"
s_o1k:		.asciz	"1 kHz offset"
s_o10k:		.asciz	"10 kHz offset"
s_o100k:	.asciz	"100 kHz offset"
f_dc:		.asciz	"%s: DC settling"
f_fitting:	.asciz	"Fitting, pass %d of 8"
s_anykey:	.asciz	"Any key = Stop"
s_saving:	.asciz	"Saving..."
s_wait:		.asciz	"please wait"
f_xdone:	.asciz	"%s done"
f_kept:		.asciz	"%d points kept%s"
s_nsettled:	.asciz	", not settled"
s_unclip:	.asciz	"Unclip it."
f_xfail:	.asciz	"%s not kept"
s_again:	.asciz	"Try again measures it once more."
s_better:	.asciz	"Optional: better absolute accuracy"
s_tpa:		.asciz	"Precision resistor"
s_tpb:		.asciz	"Known value"
s_pa1:		.asciz	"Do you have a precision resistor,"
s_pa2:		.asciz	"0.1 % or better?"
s_pb1:		.asciz	"Do you have a resistor whose exact"
s_pb2:		.asciz	"value you know (measured on a"
s_pb3:		.asciz	"better meter)? Any tolerance."
s_prange:	.asciz	"100 \xce\xa9 to 33 k\xce\xa9 (best 1k to 10k)"
f_pcount:	.asciz	"Precision resistors: %d of 2"
s_vprint:	.asciz	"Value printed on it:"
s_vtol:		.asciz	"Tolerance:"
s_vmeas:	.asciz	"Measured value:"
s_hval:		.asciz	"\xe2\x97\x80\xe2\x96\xb6 move  \xe2\x96\xb2\xe2\x96\xbc change  OK next"
f_fsel:		.asciz	"[%s]"
f_s:		.asciz	"%s"
s_t1:		.asciz	"0.1 %"
s_t2:		.asciz	"0.05 %"
s_t3:		.asciz	"0.02 %"
s_t4:		.asciz	"0.01 %"
s_range:	.asciz	"From 100 \xce\xa9 to 33 k\xce\xa9, please"
s_ready:	.asciz	"Ready to save"
f_nres:		.asciz	"Resistors: %d"
f_nresp:	.asciz	"Resistors: %d + %d precision"
s_esave:	.asciz	"Save stores it and puts it in use."
s_ecanc:	.asciz	"Cancel keeps the one in use."
f_cov:		.asciz	"%s: a range has no correction."
s_cov2:		.asciz	"Redo it if you can; Save works too."
s_tagain:	.asciz	"Measure again"
f_drift:	.asciz	"%s drifted while measured."
s_pd2:		.asciz	"Measure it again: press Redo."
s_pd3:		.asciz	"Repeats? Use another resistor."
s_notfit:	.asciz	"Not fitted"
s_fagain:	.asciz	"Try again fits once more."
s_busy:		.asciz	"Not started: the meter is busy"
s_nonew:	.asciz	"Nothing stored yet: start new"
s_full:		.asciz	"Storage full: save, or start over"
s_w_unknown:	.asciz	"Stopped"
s_w2_:		.asciz	"Stopped by a key"
s_w3_:		.asciz	"Screen left or power off"
s_w4_:		.asciz	"No readings came in"
s_w5_:		.asciz	"Lost the reading of a cell"
s_w6_:		.asciz	"No steady range found"
s_w7_:		.asciz	"No part found: clip one in"
s_w8_:		.asciz	"Flash write failed"
s_w9_:		.asciz	"Storage full: save, or start over"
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
s_gk2:		.asciz	"factory calibration"
s_gk3:		.asciz	"your precision resistors"
s_redo:		.asciz	"Using the pointy probes?"
s_redo2:	.asciz	"Redo Cal. probes too."
s_sv1:		.asciz	"Now redo Cal. Kelvin clips:"
s_sv2:		.asciz	"short + open (button Kelvin)."
