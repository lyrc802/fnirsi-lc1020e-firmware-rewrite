@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ ampui.s - every calibration screen: Settings -> "Calibration" (menu item 5) opens it. Part of the
@ FNIRSI LC1020E firmware rewrite (Thumb-2 assembly). Notes: ~/projects/lc1020e/notes/
@ calibration-screens.md (screens), on-meter-calibration-wizard.md (the whole-meter flow).
@
@ One panel over the whole display (its top layer), built again after each key from the table
@ au_modes: header (title, battery), lines, a button row, the mode's own part. OK presses the
@ chosen button, LEFT / RIGHT choose it; long OK is the last button (Exit, Back, Pause; in a question
@ the first, safe one). "Exit" never loses anything; what does (Stop, Pause, Start over) asks first,
@ the sweep going on behind the question.
@
@ MENU: one selection: the calibrations (Kelvin clips, Probes, Whole meter; LEFT / RIGHT, OK opens it), DOWN
@   Start, RIGHT Exit, UP back. Below, the calibration stays marked by white text only.
@ Kelvin clips / Probes (screen 3 with item 5's dialog open under the panel, as cal.s wants it): LEADS (Kelvin only,
@   not after Save): the picture of the twisted leads -> KCHK,
@   the checklist (UP / DOWN the step) -> KRUN, the sweep of cal.s (short: type 0, open: 11) ->
@   the checklist with the step done; KFAIL why; KASK Stop? Kelvin clips always run Full, the
@   probes Quick (CAO_QUICK).
@ Whole meter (screen 1: the sweep of amp.s runs only there):
@   LIST the 7 resistors -> the Kelvin checklist (AU_FLOW 1; Skip) -> per resistor PASK its kind
@   (ordinary; tight tolerance; measured on a good meter) -> PVAL its value (6 digits from the
@   nominal, within +-10 %; tight: the tolerance) -> CLIP: 2 s inside the window (+-10 %; a known
@   value +-5 %) starts amp_start by itself -> RUN (ASKP Pause?) -> DONE, or FAIL why, PAUSED;
@   some stored: RESUME (Start over asks: ASKN);
@   all 7 stored: the fit of fit.s runs by itself (FIT) -> END (Save / Redo / Exit; a cell left
@   without its 1 kHz term names the resistor) or ENDF why -> SAVING -> SAVED -> Continue: the
@   Kelvin checklist again (AU_FLOW 2), or NOSAVE why.
@   the stray capacitance stepped during a run (amp.s amp_refchk): MOVED (Redo / Keep) in place of DONE.
@   REDO: UP / DOWN choose a resistor (recs.s keeps the old copy until the new one is complete) or
@   "All seven" (= Start over).
@ 120k / 470k / 2.2M are link parts (their own 1 kHz phase in fit.s, amp.s KO_LINK). Which resistors
@ are stored is read from the flash (au_count): the end records' part numbers 0..6; an end record
@ without flags bit 7 (written before 1.02.68) makes the run an old one: nothing counts.
@ Screen changes are deferred to au_step (AU_GO). au_key (view.s own_vw_key) takes every key but
@ power while open; ctl.s key_step leaves a sweep or fit running behind it (au_holds).
@ pwr_step (power.s) holds the idle time while AM_ST != 0 or a calibration runs.
@ RAM: OWN_AUI, RING_RAM (own.inc). Writes elsewhere: amp.s AM_KNOWN / AM_KOPT (before amp_start); the
@ measuring settings through amp_record / amp_restore; CAO_QUICK; the vendor's menu item, dialog and
@ calibration type / running words. Never touches the flash. Calling convention: AAPCS (r0..r3,
@ r12, s0..s15).

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ ---- OWN_AUI offsets ----
	.equ	AU_MODE,	0x00		@ M_* below
	.equ	AU_OBJ,		0x04		@ the panel on the top layer (0: none)
	.equ	AU_L1,		0x08		@ live labels; a ring screen: the percent in the ring
	.equ	AU_L2,		0x0C
	.equ	AU_SEL,		0x10		@ chosen place: the fields (PASK, PVAL), then the buttons
	.equ	AU_RING,	0x14		@ the ring's picture object
	.equ	AU_NEW,		0x18		@ 1: the next start is a new calibration (area erased)
	.equ	AU_T,		0x1C		@ tick of the last live text
	.equ	AU_GO,		0x20		@ deferred: GO_* (au_step)
	.equ	AU_DONE,	0x24		@ bit i: resistor i stored
	.equ	AU_RES,		0x28		@ CLIP: amp_start's refusal; PVAL: 1 value out of range;
						@   ENDF / NOSAVE: 100 + the start's refusal (0: AM_WHY)
	.equ	AU_DIG,		0x2C		@ NDIG digit bytes, most significant first (8 bytes)
	.equ	AU_BUF,		0x34		@ text buffer, 44 bytes
	.equ	AU_NPREC,	0x60		@ how many of the stored ones have a known value
	.equ	AU_PK,		0x64		@ the resistor's kind: 0 ordinary, 1 tight tolerance, 2 measured
	.equ	AU_TOL,		0x68		@ PVAL tolerance 0..3 (0.1 / 0.05 / 0.02 / 0.01 %)
	.equ	AU_IDX,		0x6C		@ the resistor 0..6 (= its part number)
	.equ	AU_LO,		0x70		@ the window (f32 Ohm)
	.equ	AU_HI,		0x74
	.equ	AU_KV,		0x78		@ a known value (f32 Ohm)
	.equ	AU_IN,		0x7C		@ 1: the reading in the window since AU_TIN
	.equ	AU_TIN,		0x80
	.equ	AU_L4,		0x80		@ a ring screen: its fourth and fifth live labels (no CLIP then)
	.equ	AU_L5,		0x7C
	.equ	AU_L3,		0x84
	.equ	AU_NB,		0x88		@ buttons on the panel
	.equ	AU_SPEC,	0x8C		@ a box spec being filled in (16 bytes)
	.equ	AU_NAME,	0x9C		@ the part's value as text (20 bytes)
	.equ	AU_PG,		0xB0		@ RUN: progress in 1/1000 (never goes back)
	.equ	AU_PSEL,	0xB4		@ END: the Redo choice the screen names (0 none)
	.equ	AU_RSEL,	0xB8		@ REDO: 0..6 a resistor, 7 all seven
	.equ	AU_PCT,		0xBC		@ the percent the ring shows (-1: not drawn yet)
	.equ	AU_TAB,		0xC0		@ byte: MENU's choice 0 Kelvin clips, 1 Probes, 2 Whole meter
	.equ	AU_FLOW,	0xC1		@ byte: the checklist 0 alone, 1 before the resistors, 2 after Save
	.equ	AU_KSTEP,	0xC2		@ byte: its step 0 short, 1 open
	.equ	AU_KDONE,	0xC3		@ byte: bit i: step i done on this visit
	.equ	AU_END,		AUI_SIG + 4
	.if	AU_END > AUI_SIZE
	.error	"ampui.s: the state does not fit AUI_SIZE"
	.endif

@ ---- modes (the order of au_modes) ----
	.equ	M_OFF,		0
	.equ	M_MENU,		1
	.equ	M_LIST,		2
	.equ	M_KCHK,		3		@ the checklist: Start / Exit
	.equ	M_KCHKS,	4		@   before the resistors: Start / Skip / Exit
	.equ	M_KALL,		5		@   both steps done: Done / Redo
	.equ	M_KALLN,	6		@   the same before the resistors: Next / Redo
	.equ	M_KRUN,		7
	.equ	M_KASK,		8
	.equ	M_KFAIL,	9
	.equ	M_RESUME,	10
	.equ	M_ASKN,		11
	.equ	M_PASK,		12
	.equ	M_PVAL,		13
	.equ	M_CLIP,		14
	.equ	M_RUN,		15
	.equ	M_ASKP,		16
	.equ	M_PAUSED,	17
	.equ	M_DONE,		18
	.equ	M_FAIL,		19
	.equ	M_FIT,		20
	.equ	M_SAVING,	21
	.equ	M_END,		22
	.equ	M_ENDF,		23
	.equ	M_SAVED,	24
	.equ	M_NOSAVE,	25
	.equ	M_REDO,		26
	.equ	M_MOVED,	27		@ DONE, but the leads moved: Redo / Keep
	.equ	M_LEADS,	28		@ before the Kelvin checklist: twist the leads (Next / Exit)
	.equ	MT_SIZE,	20		@ mode table entry
	.equ	A_EXIT,		0		@ button actions (.Lpr_tab)
	.equ	A_MENU,		1
	.equ	A_START,	2
	.equ	A_LNEXT,	3
	.equ	A_KSTART,	4
	.equ	A_KASK,		5
	.equ	A_KKEEP,	6
	.equ	A_KSTOP,	7
	.equ	A_KDONE,	8
	.equ	A_KBACK,	9
	.equ	A_NEWQ,		10
	.equ	A_NEW,		11
	.equ	A_NEXT,		12
	.equ	A_AGAIN,	13
	.equ	A_VAL,		14
	.equ	A_PBACK,	15
	.equ	A_SAVE,		16
	.equ	A_FIT,		17
	.equ	A_REDO,		18
	.equ	A_RMENU,	19
	.equ	A_RESUME,	20
	.equ	A_HALT,		21		@ the sweep / the fit stops
	.equ	A_ASKP,		22
	.equ	A_KEEP,		23
	.equ	A_PAUSED,	24
	.equ	A_CONT,		25
	.equ	GO_OPEN,	1		@ MENU over the settings screen
	.equ	GO_EXIT,	2		@ the settings screen again
	.equ	GO_MENU,	3
	.equ	GO_KEL,		4		@ the checklist
	.equ	GO_WHOLE,	5		@ Whole meter: LIST, or what is stored
	.equ	GO_AMP,		6		@ the resistors, on the measuring screen
	.equ	T_TEXT,		400		@ ms between live texts
	.equ	T_CLIP,		250		@ ms between CLIP checks
	.equ	T_STEADY,	2000		@ ms in the window before the start
	.equ	NREQ,		7		@ required resistors (req_win)
	.equ	REQ_ALL,	(1 << NREQ) - 1
	.equ	NREQ_LINK,	4		@ from this one: link parts (KO_LINK: own 1 kHz phase)
	.equ	RS_ALL,		NREQ		@ REDO: the choice after the resistors
	.equ	NRSEL,		NREQ + 1
	.equ	NDIG,		6		@ PVAL digits
	.equ	NTOL,		4		@ PVAL tolerances (tol_names)
	.equ	NKIND,		3		@ PASK rows
	.equ	KPTS,		16		@ points of a short / open sweep (cal.s)
	.equ	RING_W,		116		@ the ring's picture: pixels a side (even)
	.equ	RING_O,		116		@ ring_draw: no pixel beyond, in half pixels from the center
	.equ	RING_I,		88
	.equ	RING_SIZE,	64 + RING_W * RING_W / 2
	.if	RING_SIZE > RING_ROOM
	.error	"ampui.s: the ring does not fit RING_RAM"
	.endif
	.equ	ITEM_CAL,	5		@ the menu item (lang.s), the vendor's calibration dialog
	.equ	KEY_RIGHT,	0x04
	.equ	KEY_LEFT,	0x10
	.equ	KEY_DOWN,	0x20
	.equ	V_KEY_BUSY,	0x20001190	@ halfword: 1 = this long press was taken (cleared at release)

@ ---- amp.s / fit.s words read here (their headers) ----
	.equ	AM_NPART,	0x10		@ the part of the next sweep (set before amp_start)
	.equ	AM_FSTEP,	0x1C
	.equ	AM_NC,		0x20
	.equ	AM_CI,		0x24
	.equ	AM_FL,		0x7C		@ bit 0: not settled
	.equ	AM_OP,		0x100		@ offset pass 0..2, AM_DCN after it (amp.s checks the offsets)
	.equ	AM_DCN,		0x104
	.equ	DCN_CELLS,	1
	.equ	FSTEP_OFS,	10		@ the offset pass 10..13
	.equ	FSTEP_CHK,	14
	.equ	AM_TS,		0x9C
	.equ	AM_KNOWN,	0x1CC
	.equ	AM_KOPT,	0x1E4
	.equ	KO_LINK,	16
	.equ	AS_SETTLE,	1
	.equ	AS_AUTO,	2
	.equ	AS_DC,		4		@ amp.s: the DC wait after an offset change
	.equ	AW_DONE,	1
	.equ	AW_KEY,		2
	.equ	AW_FULL,	9
	.equ	AW_MOVED,	17
	.equ	AW_FITOK,	10
	.equ	AW_FITBAD,	13
	.equ	AW_FITWR,	14
	.equ	AW_FITRDY,	15
	.equ	AW_FITCOV,	16
	.equ	FT_PASS,	0x04
	.equ	FT_GK,		0x38
	.equ	FT_RES,		0x3C		@ AW_FITCOV: the part (byte 0), bit 8: it fits badly (fit.s FR_POOR)
	.equ	NPASS,		8
	.equ	REC_END_TAG,	0xF0
	.equ	FL_W7,		0x80
	.equ	FL_LEADS,	8

	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	FONT_L,		d_0802f0d8	@ 22 px
@ au_put: x | CEN | a color, y | BIG
	.equ	CEN,		0x8000
	.equ	MUTED,		0x1000
	.equ	ORANGE,		0x2000
	.equ	GREEN,		0x3000
	.equ	BLUE,		0x4000
	.equ	BIG,		0x4000
	.equ	F_1,		0x3F800000	@ 1.0
	.equ	F_1E3,		0x447A0000	@ 1000.0
	.equ	F_1E9,		0x4E6E6B28	@ 1e9
	.equ	F_5E6,		0x4A989680	@ 5e6
	.equ	F_095,		0x3F733333	@ 0.95
	.equ	F_105,		0x3F866666	@ 1.05

	.section .text.own.ampui,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ au_open - OK / RIGHT on the menu item (keys.s) -> r0 = 0: the screen opens at the next au_step;
@   1 = not ours, the vendor's dialog: factory mode (its reference sweeps) or the CALIBRATE job of USB.
@ au_holds - r0 = 1 while a sweep or fit runs behind the screen: a key does not end it (ctl.s).
@ ----------------------------------------------------------------------------
	.global	au_open
	.thumb_func
	.type	au_open, %function
au_open:
	ldr	r0, =V_FACTORY
	ldr	r0, [r0]
	cmp	r0, #2
	beq	1f
	ldr	r1, =OWN_CTL
	ldr	r0, [r1, #CT_J_ACTIVE]
	cbz	r0, 2f
	ldr	r0, [r1, #CT_J_CMD]
	cmp	r0, #C_CALIBRATE
	bne	2f
1:	movs	r0, #1
	bx	lr
2:	ldr	r1, =OWN_AUI
	movs	r0, #GO_OPEN
	str	r0, [r1, #AU_GO]
	movs	r0, #0
	bx	lr

	.global	au_holds
	.thumb_func
	.type	au_holds, %function
au_holds:
	ldr	r1, =OWN_AUI
	ldr	r0, [r1, #AU_MODE]
	cbz	r0, 1f
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_ST]
	cmp	r0, #0
	it	ne
	movne	r0, #1
1:	bx	lr

@ ----------------------------------------------------------------------------
@ au_key - the key event in the slot (view.s own_vw_key) -> r0 = 1 ours (consumed there), 0 not.
@ ----------------------------------------------------------------------------
	.global	au_key
	.thumb_func
	.type	au_key, %function
au_key:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	ldr	r7, [r4, #AU_MODE]	@ r7 = mode
	ldr	r1, [r4, #AU_GO]
	orrs	r0, r7, r1
	beq	.Lky_no			@ the screen is closed
	ldr	r0, =V_KEY_CODE
	ldrh	r5, [r0]		@ r5 = code
	ldrh	r6, [r0, #2]		@ r6 = mask
	tst	r6, #KEY_POWER
	bne	.Lky_no			@ power: the meter's own path
	cmp	r1, #0
	bne	.Lky_yes		@ a switch pending: eaten
	bl	au_nsel
	mov	r8, r0			@ r8 = places, r1 = fields
	cmp	r0, #0
	beq	.Lky_yes		@ no button (SAVING)
	cmp	r5, #KEY_CODE_HELD
	bne	1f
	cmp	r6, #KEY_OK
	bne	.Lky_yes
	ldr	r2, =V_KEY_BUSY		@ long OK, once per press: the last button; the first in a
	ldrh	r3, [r2]		@   question and in a finished checklist
	cmp	r3, #0
	bne	.Lky_yes
	movs	r3, #1
	strh	r3, [r2]
	subs	r0, r0, #1
	ldr	r3, =1 << M_KASK | 1 << M_ASKN | 1 << M_ASKP | 1 << M_KALL | 1 << M_KALLN
	lsrs	r3, r3, r7
	lsls	r3, r3, #31
	it	mi
	movmi	r0, #0
	str	r0, [r4, #AU_SEL]
	b	.Lky_ok
1:	cmp	r5, #KEY_CODE_SHORT
	bne	.Lky_yes
	cmp	r6, #KEY_OK
	bne	2f
.Lky_ok:
	bl	au_press
	b	.Lky_yes
2:	movs	r5, #1			@ r5 = +1 RIGHT / DOWN, -1 LEFT / UP
	tst	r6, #KEY_LEFT | KEY_UP
	it	ne
	movne	r5, #-1
	tst	r6, #KEY_LEFT | KEY_UP | KEY_RIGHT | KEY_DOWN
	beq	.Lky_yes
	and	r6, r6, #KEY_UP | KEY_DOWN	@ r6 = 0: LEFT / RIGHT
	mov	r2, r8
	cmp	r7, #M_MENU
	bne	4f
	ldr	r0, [r4, #AU_SEL]	@ MENU: 0 the calibrations, 1 Start, 2 Exit
	cbz	r6, 2f
	cmp	r5, #0			@ UP / DOWN the row
	ite	mi
	movmi	r0, #0
	cmppl	r0, #1
	it	lo
	movlo	r0, #1
	b	3f
2:	cbz	r0, 2f
	adds	r0, r5, #3		@ LEFT Start, RIGHT Exit
	lsrs	r0, r0, #1
3:	str	r0, [r4, #AU_SEL]
	b	.Lky_show
2:	ldrb	r0, [r4, #AU_TAB]
	movs	r2, #3
	bl	au_wrap
	strb	r0, [r4, #AU_TAB]
	b	.Lky_show
4:	cbz	r6, .Lky_sel
	subs	r0, r7, #M_KCHK
	cmp	r0, #M_KALLN - M_KCHK
	bhi	5f
	ldrb	r0, [r4, #AU_KSTEP]	@ the checklist: UP / DOWN the step
	eor	r0, r0, #1
	strb	r0, [r4, #AU_KSTEP]
	b	.Lky_show
5:	cmp	r7, #M_REDO
	bne	6f
	ldr	r0, [r4, #AU_RSEL]	@ REDO: UP / DOWN the resistor
	movs	r2, #NRSEL
	bl	au_wrapn
	str	r0, [r4, #AU_RSEL]
	b	.Lky_show
6:	cmp	r7, #M_PVAL
	bne	.Lky_sel
	ldr	r3, [r4, #AU_SEL]	@ PVAL: UP / DOWN the field's digit or the tolerance
	cmp	r3, r1
	bhs	.Lky_yes		@ on a button
	cmp	r3, #NDIG
	bhs	7f
	add	r6, r4, #AU_DIG
	add	r6, r6, r3
	ldrb	r0, [r6]
	movs	r2, #10
	bl	au_wrapn
	strb	r0, [r6]
	b	.Lky_show
7:	ldr	r0, [r4, #AU_TOL]
	movs	r2, #NTOL
	bl	au_wrapn
	str	r0, [r4, #AU_TOL]
	b	.Lky_show
.Lky_sel:				@ the place, around (r2 = places)
	ldr	r0, [r4, #AU_SEL]
	bl	au_wrap
	str	r0, [r4, #AU_SEL]
.Lky_show:
	bl	au_show
.Lky_yes:
	movs	r0, #1
	pop	{r4, r5, r6, r7, r8, pc}
.Lky_no:
	movs	r0, #0
	pop	{r4, r5, r6, r7, r8, pc}

@ au_wrap - r0 = (r0 + r5) around 0 .. r2 - 1 (r5 = 1 or -1). au_wrapn - the same with -r5 (UP = +1).
@   Change r3.
	.thumb_func
	.type	au_wrapn, %function
au_wrapn:
	negs	r3, r5
	b	1f
	.thumb_func
	.type	au_wrap, %function
au_wrap:
	mov	r3, r5
1:	adds	r0, r0, r3
	it	mi
	submi	r0, r2, #1
	cmp	r0, r2
	it	hs
	movhs	r0, #0
	bx	lr

@ au_nsel - r0 = the places the arrows move over (fields + buttons), r1 = the fields (PASK's rows;
@   PVAL's digits and tolerance; MENU's calibrations count as one; 0 elsewhere). Changes r0..r3.
	.thumb_func
	.type	au_nsel, %function
au_nsel:
	ldr	r3, =OWN_AUI
	movs	r1, #0
	ldr	r2, [r3, #AU_MODE]
	cmp	r2, #M_MENU
	it	eq
	moveq	r1, #1
	cmp	r2, #M_PASK
	it	eq
	moveq	r1, #NKIND
	cmp	r2, #M_PVAL
	bne	1f
	ldr	r2, [r3, #AU_PK]
	cmp	r2, #1
	ite	eq
	moveq	r1, #NDIG + 1		@ (a tight tolerance: that field too)
	movne	r1, #NDIG
1:	ldr	r0, [r3, #AU_NB]
	add	r0, r0, r1
	bx	lr

@ au_press - OK: the chosen button's action (PASK: a row is its kind; PVAL: on a field it is Next).
	.thumb_func
	.type	au_press, %function
au_press:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_nsel
	ldr	r0, [r4, #AU_SEL]
	subs	r0, r0, r1		@ the button
	bpl	1f
	movs	r0, #0
	ldr	r1, [r4, #AU_MODE]
	cmp	r1, #M_PASK
	beq	.Lpr_kind
1:	ldr	r1, [r4, #AU_MODE]
	subs	r1, r1, #1
	movs	r2, #MT_SIZE
	ldr	r3, =au_modes
	mla	r3, r1, r2, r3
	add	r3, r3, r0
	ldrb	r0, [r3, #16]
	tbh	[pc, r0, lsl #1]
.Lpr_tab:
	.hword	(.Lpr_exit - .Lpr_tab) / 2, (.Lpr_menu - .Lpr_tab) / 2, (.Lpr_start - .Lpr_tab) / 2
	.hword	(.Lpr_lnext - .Lpr_tab) / 2, (.Lpr_kstart - .Lpr_tab) / 2, (.Lpr_kask - .Lpr_tab) / 2
	.hword	(.Lpr_kkeep - .Lpr_tab) / 2, (.Lpr_kstop - .Lpr_tab) / 2, (.Lpr_kdone - .Lpr_tab) / 2
	.hword	(.Lpr_kback - .Lpr_tab) / 2, (.Lpr_newq - .Lpr_tab) / 2, (.Lpr_new - .Lpr_tab) / 2
	.hword	(.Lpr_next - .Lpr_tab) / 2, (.Lpr_again - .Lpr_tab) / 2
	.hword	(.Lpr_val - .Lpr_tab) / 2, (.Lpr_pback - .Lpr_tab) / 2, (.Lpr_save - .Lpr_tab) / 2
	.hword	(.Lpr_fit - .Lpr_tab) / 2, (.Lpr_redo - .Lpr_tab) / 2, (.Lpr_rmenu - .Lpr_tab) / 2
	.hword	(.Lpr_resume - .Lpr_tab) / 2, (.Lpr_halt - .Lpr_tab) / 2, (.Lpr_askp - .Lpr_tab) / 2
	.hword	(.Lpr_keep - .Lpr_tab) / 2, (.Lpr_paused - .Lpr_tab) / 2, (.Lpr_cont - .Lpr_tab) / 2
.Lpr_start:				@ MENU: the calibration chosen
	ldrb	r0, [r4, #AU_TAB]
	cmp	r0, #2
	beq	2f
	movs	r1, #0
	b	3f
2:	movs	r0, #GO_WHOLE
	b	.Lpr_go
.Lpr_cont:				@ SAVED: the Kelvin clips once more
	movs	r1, #2
	b	3f
.Lpr_lnext:				@ LIST (nothing stored, or Start over): the Kelvin clips first
	movs	r1, #1
	str	r1, [r4, #AU_NEW]
3:	strb	r1, [r4, #AU_FLOW]
	movs	r0, #GO_KEL
	b	.Lpr_go
.Lpr_kdone:				@ the checklist: Done / Next / Skip
	ldrb	r0, [r4, #AU_FLOW]
	cmp	r0, #1
	ite	eq
	moveq	r0, #GO_AMP
	movne	r0, #GO_MENU
	b	.Lpr_go
.Lpr_menu:
	movs	r0, #GO_MENU
	b	.Lpr_go
.Lpr_exit:
	movs	r0, #GO_EXIT
.Lpr_go:
	str	r0, [r4, #AU_GO]
	pop	{r4, pc}
.Lpr_kstart:
	pop	{r4, lr}
	b	ck_start
.Lpr_kstop:				@ cal.s ends the sweep in its next pass, the settings back;
	ldr	r1, =V_CAL_RUN		@   au_step then shows the checklist
	movs	r0, #0
	str	r0, [r1]
	pop	{r4, pc}
.Lpr_kback:
	pop	{r4, lr}
	b	ck_list
.Lpr_kask:
	movs	r0, #M_KASK
	b	.Lpr_mode
.Lpr_kkeep:
	movs	r0, #M_KRUN
	b	.Lpr_mode
.Lpr_newq:
	movs	r0, #M_ASKN
	b	.Lpr_mode
.Lpr_askp:
	movs	r0, #M_ASKP
	b	.Lpr_mode
.Lpr_keep:
	movs	r0, #M_RUN
	b	.Lpr_mode
.Lpr_paused:
	movs	r0, #M_PAUSED
	b	.Lpr_mode
.Lpr_new:				@ Start over: erased at the next start
	movs	r0, #1
	str	r0, [r4, #AU_NEW]
	bl	au_cnt0
	movs	r0, #GO_AMP		@ straight to the first resistor
	b	.Lpr_go
.Lpr_next:
	pop	{r4, lr}
	b	au_next
.Lpr_again:
	pop	{r4, lr}
	b	au_clip
.Lpr_redo:				@ REDO: all seven = Start over, else that resistor (its
	ldr	r0, [r4, #AU_RSEL]	@   stored part is replaced when the new one is finished)
	cmp	r0, #RS_ALL
	beq	.Lpr_newq
	str	r0, [r4, #AU_IDX]
.Lpr_pback:
	movs	r0, #M_PASK
	b	.Lpr_mode
.Lpr_rmenu:				@ the choice the end screen named, else the first
	ldr	r0, [r4, #AU_PSEL]
	str	r0, [r4, #AU_RSEL]
	movs	r0, #M_REDO
	b	.Lpr_mode
.Lpr_resume:
	pop	{r4, lr}
	b	au_resume
.Lpr_halt:				@ the sweep (then PAUSED) or the fit (ENDF) ends at its next
	pop	{r4, lr}		@   step
	b	ocal_unlock
.Lpr_kind:				@ the kind: ordinary -> CLIP; else the value from the nominal,
	ldr	r1, [r4, #AU_SEL]	@   on the tolerance (marked) or the third digit (measured)
	str	r1, [r4, #AU_PK]
	cmp	r1, #0
	beq	.Lpr_again
	bl	au_nom
	movs	r0, #0
	str	r0, [r4, #AU_TOL]
	str	r0, [r4, #AU_RES]
	movs	r0, #M_PVAL
	ldr	r1, [r4, #AU_PK]
	cmp	r1, #1
	ite	eq
	moveq	r1, #NDIG
	movne	r1, #2
	pop	{r4, lr}
	b	au_modes_at
.Lpr_val:				@ within the resistor's window -> CLIP at +-5 % of it
	bl	au_known
	ldr	r0, [r4, #AU_IDX]
	ldr	r1, =req_win
	add	r1, r1, r0, lsl #3
	vldr	s1, [r1]
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	1f
	vldr	s1, [r1, #4]
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	2f
1:	movs	r0, #1			@ out of range: said in orange
	str	r0, [r4, #AU_RES]
	pop	{r4, lr}
	b	au_show
2:	vstr	s0, [r4, #AU_KV]
	ldr	r0, =F_095
	vmov	s1, r0
	vmul.f32	s1, s0, s1
	vstr	s1, [r4, #AU_LO]
	ldr	r0, =F_105
	vmov	s1, r0
	vmul.f32	s1, s0, s1
	vstr	s1, [r4, #AU_HI]
	add	r0, r4, #AU_NAME
	bl	au_vtxt
	b	.Lpr_again
.Lpr_save:
	pop	{r4, lr}
	b	au_save
.Lpr_fit:
	pop	{r4, lr}
	b	au_fit
.Lpr_mode:
	pop	{r4, lr}
	b	au_mode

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
	cmp	r0, #GO_EXIT
	beq	.Lst_exit
	cmp	r0, #GO_KEL
	beq	.Lst_kel
	cmp	r0, #GO_WHOLE
	beq	.Lst_whole
	cmp	r0, #GO_AMP
	beq	.Lst_amp
	movs	r0, #M_MENU
	str	r0, [r4, #AU_MODE]	@ (before it: own_menu draws no rows then)
	bl	au_scr3			@ OPEN, MENU
	movs	r0, #M_MENU
.Lst_to:
	pop	{r4, lr}
	b	au_mode
.Lst_exit:
	bl	au_close
	bl	au_scr3
	movs	r0, #0
	movs	r1, #0
	pop	{r4, lr}
	b.w	fn_0800f294		@ the rows (own_menu)
.Lst_kel:
	pop	{r4, lr}
	b	ck_open
.Lst_whole:				@ nothing stored: LIST
	movs	r0, #0
	str	r0, [r4, #AU_NEW]
	bl	au_count
	ldr	r1, [r4, #AU_DONE]
	movs	r0, #M_LIST
	cmp	r1, #0
	beq	.Lst_to
.Lst_amp:
	movs	r0, #0			@ the Kelvin set in use, the measuring screen
	bl	ck_set
	ldr	r0, =V_SCREEN
	ldr	r1, [r0]
	movs	r0, #1
	cmp	r1, #1
	it	ne
	blne	ds_screen
	ldr	r0, [r4, #AU_NEW]
	cbnz	r0, 1f
	bl	au_count
1:	pop	{r4, lr}
	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_DONE]
	cmp	r0, #0
	beq	au_next
	b	au_resume
.Lst_mode:
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_CLIP
	beq	.Lst_clip
	cmp	r0, #M_KRUN
	beq	.Lst_krun
	cmp	r0, #M_KASK
	beq	.Lst_krun
	cmp	r0, #M_RUN
	beq	1f
	cmp	r0, #M_ASKP
	beq	1f
	cmp	r0, #M_FIT
	beq	1f
	cmp	r0, #M_SAVING
	bne	.Lst_out
1:	ldr	r1, =OWN_AMP
	ldr	r2, [r1, #AM_WHY]
	ldr	r1, [r1, #AM_ST]
	cbnz	r1, .Lst_live
	cmp	r0, #M_FIT		@ ended: the resistor's result / the fit's / the save's
	blo	2f
	bne	3f
	pop	{r4, lr}
	b	au_end
3:	cmp	r2, #AW_FITOK
	ite	eq
	moveq	r0, #M_SAVED
	movne	r0, #M_NOSAVE
	b	.Lst_to
2:	bl	au_count		@ what is stored now
	ldr	r0, =OWN_AMP
	ldr	r1, [r0, #AM_WHY]
	movs	r0, #M_PAUSED
	cmp	r1, #AW_KEY
	bne	4f
	ldr	r1, [r4, #AU_DONE]	@ (a redo with all 7 stored: back to its choice)
	cmp	r1, #REQ_ALL
	it	eq
	moveq	r0, #M_REDO
	b	.Lst_to
4:	movs	r0, #M_FAIL
	cmp	r1, #AW_DONE
	bne	.Lst_to
	bl	au_signal
	ldr	r0, =OWN_AMP
	ldr	r1, [r0, #AM_FL]
	movs	r0, #M_MOVED
	tst	r1, #FL_LEADS
	bne	.Lst_to
	movs	r0, #M_DONE
	ldr	r1, [r4, #AU_DONE]
	cmp	r1, #REQ_ALL
	bne	.Lst_to
	pop	{r4, lr}		@ all 7 stored: the fit runs by itself
	b	au_fit
.Lst_krun:
	bl	cal_busy
	cbnz	r0, .Lst_live
	pop	{r4, lr}
	b	ck_ended
.Lst_live:				@ (no ring in a question or SAVING)
	ldr	r0, [r4, #AU_RING]
	cbz	r0, .Lst_out
	ldr	r0, [r4, #AU_T]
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

@ au_scr3 - no sweep: the measuring settings back; the settings screen built new (so its battery icon
@   is the live one and no dialog is open), on our item.
	.thumb_func
	.type	au_scr3, %function
au_scr3:
	push	{r4, lr}
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]
	cbnz	r0, 1f
	bl	amp_restore		@ what CLIP set (nothing without a recording)
1:	ldr	r0, =V_SCREEN
	ldr	r1, [r0]
	movs	r0, #3
	cmp	r1, r0
	beq	2f
	bl	ds_screen
	b	3f
2:	ldr	r0, =V_ROOT_SET
	ldr	r0, [r0]
	bl	fn_08023690
	bl	fn_0800d6e4
3:	ldr	r1, =V_DISP_A8
	movs	r0, #ITEM_CAL
	str	r0, [r1]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ The short / open sweep of cal.s behind our screens.
@ ck_set - r0 = 0 Kelvin clips, 1 probes: that set in use (save.s own_probes_swap).
@ ck_open - the checklist for AU_FLOW (alone: AU_TAB's probes): the settings screen with item 5's
@   dialog open under the panel (cal.s cal_guard; its idle passes record the settings), no step done.
@ ck_list - the checklist: Start, or with both steps done Done / Next.
@ ck_start - the sweep of AU_KSTEP: the type word, then the vendor's start (fn_0800f5e8 on the open
@   dialog) -> KRUN. ck_ended - it ended: done -> the next step; failed -> KFAIL; stopped.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	ck_set, %function
ck_set:
	ldr	r1, =V_PROBES
	ldr	r1, [r1]
	cmp	r1, #1
	it	ne
	movne	r1, #0
	cmp	r0, r1
	it	eq
	bxeq	lr
	b.w	own_probes_swap

	.thumb_func
	.type	ck_kind, %function
ck_kind:				@ -> r0 = 1 probes, 0 Kelvin clips. Changes r1.
	ldr	r1, =OWN_AUI
	ldrh	r0, [r1, #AU_TAB]	@ AU_TAB | AU_FLOW << 8
	cmp	r0, #1
	it	ne
	movne	r0, #0
	bx	lr

	.thumb_func
	.type	ck_open, %function
ck_open:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_scr3
	bl	ck_kind
	ldr	r1, =OWN_CAL
	str	r0, [r1, #CAO_QUICK]
	bl	ck_set
	ldr	r4, =V_DIALOG
	movs	r0, #1
	str	r0, [r4]
	movs	r0, #KEY_OK
	bl	fn_0800f5e8		@ builds the dialog (0x200011B0 = 0: no start)
	movs	r0, #1
	str	r0, [r4, #4]
	ldr	r4, =OWN_AUI
	movs	r0, #0
	strh	r0, [r4, #AU_KSTEP]	@ and AU_KDONE
	bl	ck_kind
	ldrb	r1, [r4, #AU_FLOW]
	pop	{r4, lr}
	cbnz	r0, ck_list		@ the probes; after Save the leads are as they were
	cmp	r1, #2
	beq	ck_list
	movs	r0, #M_LEADS
	b	au_mode
	.thumb_func
	.type	ck_list, %function
ck_list:
	ldr	r3, =OWN_AUI
	ldrb	r1, [r3, #AU_KDONE]
	ldrb	r2, [r3, #AU_FLOW]
	cmp	r1, #3
	ite	eq
	moveq	r0, #M_KALL
	movne	r0, #M_KCHK
	cmp	r2, #1
	it	eq
	addeq	r0, r0, #1		@ M_KALLN / M_KCHKS
	b	au_mode

	.thumb_func
	.type	ck_start, %function
ck_start:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	cal_guard
	cbnz	r0, 1f
	movs	r0, #GO_KEL		@ the dialog is gone (a screen change over USB): open it again
	str	r0, [r4, #AU_GO]
	pop	{r4, pc}
1:	ldrb	r0, [r4, #AU_KSTEP]
	cmp	r0, #0
	it	ne
	movne	r0, #11
	ldr	r1, =V_CAL_TYPE
	str	r0, [r1]
	ldr	r1, =OWN_CAL		@ cal.s's recording of it too: it was taken in an idle pass, before
	str	r0, [r1, #CAO_STYPE]	@   this one (an open was then checked and refused as a short, 1.02.79)
	ldr	r1, =V_DIALOG
	movs	r0, #1
	str	r0, [r1, #4]		@ 0x200011B0: the start is allowed
	movs	r0, #KEY_OK
	bl	fn_0800f5e8
	movs	r0, #M_KRUN
	pop	{r4, lr}
	b	au_mode

	.thumb_func
	.type	ck_ended, %function
ck_ended:
	ldr	r3, =OWN_AUI
	ldr	r0, =V_CAL_STATUS
	ldr	r1, [r0]
	movs	r0, #M_KFAIL
	cmp	r1, #3
	beq	au_mode
	cmp	r1, #2
	bne	ck_list			@ stopped
	ldrb	r1, [r3, #AU_KSTEP]
	movs	r0, #1
	lsls	r0, r0, r1
	ldrb	r2, [r3, #AU_KDONE]
	orrs	r2, r2, r0
	strb	r2, [r3, #AU_KDONE]
	ldr	r0, =OWN_CAL
	ldr	r0, [r0, #CAO_MISS]	@ (the 31.6 kHz check missed: this step again)
	push	{r4, lr}
	cbnz	r0, 1f
	cmp	r2, #3
	itt	ne
	eorne	r1, r1, #1		@ the other step is next
	strbne	r1, [r3, #AU_KSTEP]
	bl	au_signal
	b	2f
1:	movs	r0, #1
	bl	own_beep
2:	pop	{r4, lr}
	b	ck_list

@ au_signal - a resistor, short or open is done (owner 2026-12-22): three beeps with the light green, red,
@   green, then green until the next one measures or the screen is left (cmp.s own_cmp_step).
	.thumb_func
	.type	au_signal, %function
au_signal:
	ldr	r1, =OWN_AUI
	movs	r0, #1
	str	r0, [r1, #AUI_SIG]
	movs	r0, #3
	b.w	own_beep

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
@   AU_DONE (their part numbers 0..6), AU_NPREC (with a known value). An end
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
	ubfx	r7, r0, #8, #8		@ the part
	cmp	r7, #NREQ
	bhs	.Lcn_rec		@ an extra precision part of 1.02.68..70: not one of the 7
	movs	r2, #1
	lsls	r2, r2, r7
	ldr	r3, [r4, #AU_DONE]
	orrs	r3, r3, r2
	str	r3, [r4, #AU_DONE]
	ldr	r1, [r5, #-4]		@ the known value
	cmp	r1, #0
	beq	.Lcn_rec
	ldr	r1, [r4, #AU_NPREC]
	adds	r1, r1, #1
	str	r1, [r4, #AU_NPREC]
	b	.Lcn_rec
.Lcn_out:
	movs	r0, #1
	pop	{r4, r5, r6, r7, pc}
.Lcn_old:
	bl	au_cnt0
.Lcn_none:
	movs	r0, #0
	pop	{r4, r5, r6, r7, pc}

@ au_cnt0 - AU_DONE, AU_NPREC = 0. Changes r0, r1.
	.thumb_func
	.type	au_cnt0, %function
au_cnt0:
	ldr	r1, =OWN_AUI
	movs	r0, #0
	str	r0, [r1, #AU_DONE]
	str	r0, [r1, #AU_NPREC]
	bx	lr

@ au_next - the next step: the first resistor not stored (PASK), else the fit.
	.thumb_func
	.type	au_next, %function
au_next:
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_DONE]
	mvn	r0, r0
	ands	r0, r0, #REQ_ALL
	beq	au_fit
	rbit	r0, r0
	clz	r0, r0			@ the first one missing
	str	r0, [r3, #AU_IDX]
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


@ au_clip - CLIP of resistor AU_IDX (its window and name from the table; with a known value
@   AU_LO / AU_HI / AU_NAME set by PVAL): the sweep's settings while waiting (amp_record), the screen.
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
	bl	au_reqn
	add	r0, r4, #AU_NAME
	bl	au_cpy
1:	movs	r0, #0
	str	r0, [r4, #AU_IN]
	str	r0, [r4, #AU_RES]
	str	r0, [r4, #AU_T]
	bl	amp_record		@ 1 kHz, 0.2 V, PREC, range AUTO (recorded once; amp_restore)
	movs	r0, #M_CLIP
	pop	{r4, lr}
	b	au_mode

@ au_clip_tick - every T_CLIP in CLIP: the reading (V_Z, L2) against the window. Inside for T_STEADY
@   -> au_start; outside: "Not <value>"; nothing (not finite, < 1 Ohm, >= 5 MOhm): "Waiting for the
@   resistor" (L1). A refused start stays said until the screen is left.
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
	ldr	r5, [r2, r1, lsl #2]
	b	.Lck_warn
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
2:	ldr	r0, [r4, #AU_TIN]
	bl	since
	cmp	r0, #T_STEADY
	blo	3f
	pop	{r4, r5, r6, lr}
	b	au_start
3:	ldr	r5, =s_good
	ldr	r6, =au_green
	b	.Lck_read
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
	ldr	r5, =f_not
.Lck_warn:
	ldr	r6, =cs_orange
	b	.Lck_read
4:	ldr	r5, =s_waiting
	ldr	r6, =cs_muted
.Lck_read:
	ldr	r0, [r4, #AU_L2]
	bl	au_zlab
	ldr	r0, [r4, #AU_L1]
	mov	r1, r5
	add	r2, r4, #AU_NAME
	mov	r3, r6
	pop	{r4, r5, r6, lr}
@ au_say - r0 = label, r1 = format, r2 = its argument, r3 = color: set.
	.thumb_func
	.type	au_say, %function
au_say:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r3
	bl	fn_080228d0
	mov	r0, r4
	mov	r1, r5
	pop	{r4, r5, r6, lr}
	b.w	cs_color

@ au_zlab - r0 = label: the reading |Z| now ("---" when it is none).
	.thumb_func
	.type	au_zlab, %function
au_zlab:
	push	{r4, lr}
	mov	r4, r0
	ldr	r1, =s_none
	ldr	r0, =V_Z
	vldr	s0, [r0]
	ldr	r0, =F_1E9
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bpl	1f			@ not below 1e9, or not a number
	ldr	r0, =OWN_AUI + AU_BUF
	bl	au_ohm
	ldr	r1, =OWN_AUI + AU_BUF
1:	mov	r0, r4
	pop	{r4, lr}
	b.w	fn_0802285c

@ au_start - the known value and the options to amp.s, amp_start (new / next); running -> RUN,
@   refused -> AU_RES (said on CLIP).
	.thumb_func
	.type	au_start, %function
au_start:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldr	r3, =OWN_AMP
	movs	r1, #0			@ r1 = known value, r2 = options
	movs	r2, #0
	ldr	r0, [r4, #AU_IDX]	@ 120k / 470k / 2.2M are link parts (own 1 kHz phase in
	str	r0, [r3, #AM_NPART]	@   fit.s), swept like the others; a redo writes the same part
	cmp	r0, #NREQ_LINK		@   again: the new copy replaces the old one once complete
	it	hs
	movhs	r2, #KO_LINK
	ldr	r0, [r4, #AU_PK]
	cbz	r0, 1f
	ldr	r1, [r4, #AU_KV]	@ a precision part: tolerance code 1..4, measured 0
	ldr	r0, [r4, #AU_TOL]
	adds	r0, r0, #1
	cmp	r0, #NTOL
	it	lo
	orrlo	r2, r2, r0
1:	str	r1, [r3, #AM_KNOWN]
	str	r2, [r3, #AM_KOPT]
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
@   (amp_save_start): running -> SAVING, refused -> NOSAVE with the reason.
	.thumb_func
	.type	au_save, %function
au_save:
	ldr	r0, =amp_save_start
	movw	r1, #M_SAVING | M_NOSAVE << 8
	b	au_run
	.thumb_func
	.type	au_fit, %function
au_fit:
	ldr	r0, =amp_fit_start
	movw	r1, #M_FIT | M_ENDF << 8
au_run:					@ r0 = the start, r1 = the modes: running, refused
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r1
	orr	r0, r0, #1
	blx	r0
	cbz	r0, 1f
	adds	r0, r0, #100
	lsrs	r5, r5, #8
1:	str	r0, [r4, #AU_RES]
	uxtb	r0, r5
	pop	{r4, r5, r6, lr}
	b	au_mode

@ au_end - the end screen for the fit's result (AM_WHY): failed or stopped -> ENDF; else END
@   (AW_FITCOV: the part named as a warning, AU_PSEL = its Redo choice, 0 none).
	.thumb_func
	.type	au_end, %function
au_end:
	ldr	r3, =OWN_AUI
	movs	r0, #0
	str	r0, [r3, #AU_PSEL]
	str	r0, [r3, #AU_RES]	@ ENDF: the reason is AM_WHY's
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	movs	r0, #M_END
	cmp	r1, #AW_FITRDY
	beq	au_mode
	cmp	r1, #AW_FITCOV
	itt	ne
	movne	r0, #M_ENDF
	bne	au_mode
	ldr	r2, =FIT_RAM
	ldrb	r2, [r2, #FT_RES]	@ the part (7, 8: an extra one of 1.02.68..70)
	cmp	r2, #NREQ
	it	hs
	movhs	r2, #0
	str	r2, [r3, #AU_PSEL]
	b	au_mode

	.ltorg

@ ----------------------------------------------------------------------------
@ Drawing.
@ au_mode - r0 = mode: set, the first place chosen, shown. au_modes_at - the same, r1 = the place.
@ au_show - the panel of the mode: header, lines and buttons from au_modes, the mode's own part.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_mode, %function
au_mode:
	movs	r1, #0
	.thumb_func
	.type	au_modes_at, %function
au_modes_at:
	ldr	r2, =OWN_AUI
	str	r0, [r2, #AU_MODE]
	str	r1, [r2, #AU_SEL]
	cmp	r0, #M_MENU		@ measuring again, or left: the "done" light off
	it	ne
	cmpne	r0, #M_KRUN
	it	ne
	cmpne	r0, #M_RUN
	itt	eq
	moveq	r1, #0
	streq	r1, [r2, #AUI_SIG]
	.thumb_func
	.type	au_show, %function
au_show:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	sub	sp, #12
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_OFF
	beq	.Lsh_out
	subs	r0, r0, #1
	movs	r1, #MT_SIZE
	ldr	r6, =au_modes
	mla	r6, r0, r1, r6		@ r6 = the entry
	bl	au_del			@ a new panel on the display's top layer: over every screen
	bl	fn_0801dccc
	bl	fn_0801dd38
	ldr	r1, =au_full
	bl	cs_box
	str	r0, [r4, #AU_OBJ]
	mov	r5, r0			@ r5 = panel
	bl	fn_0802122c		@ the header as the settings screen has it (fn_0800d6e4): bar,
	mov	r7, r0			@   symbol, title
	movs	r1, #2
	movs	r2, #0
	movs	r3, #0
	bl	fn_08023170
	mov	r0, r7
	ldr	r1, =d_08044150
	bl	fn_08021c14
	mov	r0, r7
	bl	fn_0802122c
	mov	r8, r0
	movs	r1, #9
	mvn	r2, #0x8e
	movs	r3, #0
	bl	fn_08023170
	mov	r0, r8
	ldr	r1, =d_080442e4
	bl	fn_08021c14
	mov	r0, r7
	bl	fn_08021f5c
	mov	r7, r0			@ r7 = title
	str	r7, [sp, #8]
	movs	r1, #7
	movs	r2, #0x28
	movs	r3, #2
	bl	fn_08023170
	mov	r0, r7
	ldr	r2, =FONT_L
	bl	ky_font
	ldr	r1, [r6, #0]
	cbz	r1, 1f
	mov	r0, r7
	bl	fn_0802285c
1:	mov	r0, r5
	bl	fn_0800c848		@ the battery icon (power.s keeps it up to date)
	mov	r0, r5
	ldr	r1, [r6, #4]
	bl	au_lines
	movs	r0, #0
	str	r0, [r4, #AU_RING]
	str	r0, [r4, #AU_NB]
	ldr	r8, [r6, #12]		@ the buttons: count, names
	cmp	r8, #0
	beq	.Lsh_part
	ldr	r9, [r8], #4		@ r9 = how many
	str	r9, [r4, #AU_NB]
	bl	au_nsel
	ldr	r0, [r4, #AU_SEL]
	sub	r10, r0, r1		@ r10 = the chosen one (behind the fields)
	mov	r0, r9
	ldr	r1, [r4, #AU_MODE]
	cmp	r1, #M_MENU
	it	eq
	moveq	r0, #4
	ldr	r11, =au_bgeo - 6
	add	r0, r0, r0, lsl #1
	add	r11, r11, r0, lsl #1	@ r11 = width, x, step
	ldrh	r0, [r11, #2]
	str	r0, [sp, #4]
	movs	r7, #0			@ r7 = button
2:	mov	r0, r5
	ldr	r1, [r8, r7, lsl #2]
	ldr	r2, [sp, #4]
	orr	r2, r2, #200 << 16
	ldrh	r3, [r11]
	orr	r3, r3, #34 << 16
	cmp	r7, r10
	ite	eq
	moveq	r12, #TB_ON
	movne	r12, #0
	str	r12, [sp]
	bl	au_tbox
	ldr	r0, [sp, #4]
	ldrh	r1, [r11, #4]
	add	r0, r0, r1
	str	r0, [sp, #4]
	adds	r7, r7, #1
	cmp	r7, r9
	blo	2b
.Lsh_part:
	ldr	r3, [r6, #8]		@ the mode's own part
	cbz	r3, .Lsh_out
	orr	r3, r3, #1
	mov	r0, r5
	ldr	r1, [sp, #8]
	blx	r3
.Lsh_out:
	add	sp, #12
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg

@ au_close - the panel deleted, the screen closed. au_del - the panel deleted (with its children).
	.thumb_func
	.type	au_close, %function
au_close:
	ldr	r1, =OWN_AUI
	movs	r0, #M_OFF
	str	r0, [r1, #AU_MODE]
	str	r0, [r1, #AUI_SIG]
	.thumb_func
	.type	au_del, %function
au_del:
	ldr	r1, =OWN_AUI
	ldr	r0, [r1, #AU_OBJ]
	movs	r2, #0
	str	r2, [r1, #AU_OBJ]
	str	r2, [r1, #AU_RING]
	cmp	r0, #0
	it	eq
	bxeq	lr
	b.w	fn_08023690

@ au_boxat - r0 = parent, r1 = style (8 bytes: fill, edge, radius, border), r2 = x | y << 16, r3 =
@   w | h << 16: a box -> r0.
	.thumb_func
	.type	au_boxat, %function
au_boxat:
	ldr	r12, =OWN_AUI + AU_SPEC
	str	r3, [r12]
	str	r2, [r12, #4]
	ldrd	r2, r3, [r1]
	strd	r2, r3, [r12, #8]
	mov	r1, r12
	b.w	cs_box

@ au_tbox - r0 = parent, r1 = text, r2 = x | y << 16, r3 = w | h << 16, [sp] = TB_ON chosen (dark on
@   blue), TB_S 18 px, TB_W white text: a box with the text centered.
	.equ	ST_CHOSEN,	8		@ a chosen one's style follows the plain one's (st_btn ..)
	.equ	TB_ON,		1
	.equ	TB_S,		2
	.equ	TB_W,		4
	.thumb_func
	.type	au_tbox, %function
au_tbox:
	push	{r4, r5, r6, lr}
	mov	r4, r1
	ldr	r5, [sp, #16]
	ldr	r1, =st_btn
	tst	r5, #TB_ON
	it	ne
	addne	r1, r1, #ST_CHOSEN
	bl	au_boxat
	mov	r1, r4
	ldr	r2, =FONT_L
	tst	r5, #TB_S
	it	ne
	ldrne	r2, =FONT_S
	ldr	r3, =cs_muted
	tst	r5, #TB_W
	it	ne
	ldrne	r3, =au_white
	tst	r5, #TB_ON
	it	ne
	ldrne	r3, =cs_dark
	pop	{r4, r5, r6, lr}
	b.w	cs_text

@ au_put - r0 = parent, r1 = text, r2 = x | CEN | color, r3 = y | BIG: a label there (18 px; BIG 22 px;
@   CEN: centered on the panel, x the offset) -> r0. au_lines - r0 = parent, r1 = line table (0: none):
@   text word, the two halfwords; text 0 ends it.
	.thumb_func
	.type	au_put, %function
au_put:
	push	{r4, r5, r6, lr}
	mov	r5, r2
	mov	r6, r3
	ubfx	r2, r2, #0, #12
	ubfx	r3, r3, #0, #14
	bl	ky_label
	mov	r4, r0
	tst	r6, #BIG
	beq	1f
	ldr	r2, =FONT_L
	bl	ky_font
1:	ubfx	r1, r5, #12, #3
	cbz	r1, 2f
	add	r1, r1, r1, lsl #1
	ldr	r0, =au_cols - 3
	add	r1, r1, r0
	mov	r0, r4
	bl	cs_color
2:	tst	r5, #CEN
	beq	3f
	mov	r0, r4
	movs	r1, #2			@ top middle
	ubfx	r2, r5, #0, #12
	ubfx	r3, r6, #0, #14
	bl	fn_08023170
3:	mov	r0, r4
	pop	{r4, r5, r6, pc}

	.thumb_func
	.type	au_lines, %function
au_lines:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	movs	r5, r1
	beq	2f
1:	ldr	r1, [r5], #8
	cbz	r1, 2f
	ldrh	r2, [r5, #-4]
	ldrh	r3, [r5, #-2]
	mov	r0, r4
	bl	au_put
	b	1b
2:	pop	{r4, r5, r6, pc}

@ au_mid - r0 = parent, r2 = color, r3 = y | BIG: an empty centered label -> r0.
	.thumb_func
	.type	au_mid, %function
au_mid:
	ldr	r1, =cs_empty
	orr	r2, r2, #CEN
	b	au_put

@ au_rtitle - r0 = title label: "Resistor n of 7" (AU_IDX).
	.thumb_func
	.type	au_rtitle, %function
au_rtitle:
	ldr	r3, =OWN_AUI
	ldr	r2, [r3, #AU_IDX]
	adds	r2, r2, #1
	ldr	r1, =f_rtitle
	b.w	fn_080228d0

@ au_reqn -> r1 = the nominal name of resistor AU_IDX ("10 kΩ"). Changes r2 only.
	.thumb_func
	.type	au_reqn, %function
au_reqn:
	ldr	r1, =OWN_AUI
	ldr	r1, [r1, #AU_IDX]
	ldr	r2, =req_names
	ldr	r1, [r2, r1, lsl #2]
	bx	lr

@ au_nsaved - r0 = panel: "n of 7 resistors are saved." at y 86.
	.thumb_func
	.type	au_nsaved, %function
au_nsaved:
	push	{r4, r5, r6, lr}
	movs	r2, #0
	movs	r3, #86
	bl	au_mid
	mov	r4, r0
	bl	au_nstored
	mov	r2, r0
	cmp	r0, #1
	ite	eq
	ldreq	r3, =s_is
	ldrne	r3, =s_are
	mov	r0, r4
	ldr	r1, =f_nsaved
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ au_nstored -> r0 = how many resistors are stored.
	.thumb_func
	.type	au_nstored, %function
au_nstored:
	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_DONE]
	b	au_popc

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

@ au_ohm - s0 = Ohm (below 1e9), r0 = out: three digits and the unit ("1.10 mΩ", "46.5 Ω",
@   "9.99 kΩ") -> r0 = the 0's address. Keeps r4..r11.
	.thumb_func
	.type	au_ohm, %function
au_ohm:
	push	{r4, r5, lr}
	movs	r4, #0			@ r4 = unit
	ldr	r1, =F_1E3
	vmov	s1, r1
	vmov.f32	s2, #1.0
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bge	1f
	vmul.f32	s0, s0, s1	@ below 1 Ohm: in mOhm
	movs	r4, #3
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

@ au_vtxt - r0 = out: the PVAL value ("9.99000 kΩ", AU_IDX's place of the point and unit) -> r0 = the
@   0's address. Keeps r4..r11.
	.thumb_func
	.type	au_vtxt, %function
au_vtxt:
	push	{r4, r5, lr}
	ldr	r4, =OWN_AUI
	ldr	r3, [r4, #AU_IDX]
	ldr	r1, =sc_point
	ldrb	r5, [r1, r3]		@ r5 = digits before the point
	movs	r1, #0
1:	cmp	r1, r5
	itt	eq
	moveq	r2, #'.'
	strbeq	r2, [r0], #1
	add	r2, r4, #AU_DIG
	ldrb	r2, [r2, r1]
	adds	r2, r2, #'0'
	strb	r2, [r0], #1
	adds	r1, r1, #1
	cmp	r1, #NDIG
	blo	1b
	movs	r2, #' '
	strb	r2, [r0], #1
	ldr	r2, =sc_unit
	ldrb	r1, [r2, r3]
	pop	{r4, r5, lr}
	b	au_unit

@ au_nom - AU_DIG = the nominal value of resistor AU_IDX. Changes r0..r3, r12.
	.thumb_func
	.type	au_nom, %function
au_nom:
	push	{r4, lr}
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_IDX]
	ldr	r1, =req_nom
	ldrh	r0, [r1, r0, lsl #1]
	add	r3, r3, #AU_DIG
	movs	r1, #0
	strb	r1, [r3, #NDIG - 1]
	movs	r1, #NDIG - 2
	movs	r12, #10
1:	udiv	r2, r0, r12
	mls	r4, r2, r12, r0
	strb	r4, [r3, r1]
	mov	r0, r2
	subs	r1, r1, #1
	bpl	1b
	pop	{r4, pc}

@ au_known -> s0 = the PVAL value in Ohm: the digits as one number x the resistor's factor.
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
	cmp	r1, #NDIG
	blo	1b
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	ldr	r1, [r3, #AU_IDX]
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
@ MENU: the three tabs, the chosen one's lines.
	.thumb_func
	.type	x_menu, %function
x_menu:
	push	{r4, r5, r6, r7, r8, lr}
	sub	sp, #8
	mov	r5, r0
	ldr	r4, =OWN_AUI
	ldrb	r8, [r4, #AU_TAB]
	ldr	r7, =au_tabs		@ per tab: name, place, size, lines
	movs	r6, #0
1:	movs	r0, #TB_S
	cmp	r6, r8
	bne	2f
	ldr	r0, [r4, #AU_SEL]
	cmp	r0, #0
	ite	eq
	moveq	r0, #TB_S | TB_ON
	movne	r0, #TB_S | TB_W	@ a button is chosen
2:
	str	r0, [sp]
	mov	r0, r5
	ldm	r7, {r1, r2, r3}
	adds	r7, r7, #16
	bl	au_tbox
	adds	r6, r6, #1
	cmp	r6, #3
	blo	1b
	ldr	r7, =au_tabs + 12
	lsls	r1, r8, #4
	ldr	r1, [r7, r1]
	mov	r0, r5
	add	sp, #8
	pop	{r4, r5, r6, r7, r8, lr}
	b	au_lines

@ LIST: the seven values.
	.thumb_func
	.type	x_list, %function
x_list:
	push	{r4, r5, r6, lr}
	sub	sp, #8
	mov	r5, r0
	movs	r6, #0
	movs	r0, #TB_W
	str	r0, [sp]
1:	movs	r0, #78			@ four, then three between them
	mul	r2, r6, r0
	ldr	r3, =7 + (43 << 16)
	cmp	r6, #4
	it	hs
	ldrhs	r3, =46 - 4 * 78 + (81 << 16)
	add	r2, r2, r3
	ldr	r1, =req_names
	ldr	r1, [r1, r6, lsl #2]
	ldr	r3, =72 | 32 << 16
	mov	r0, r5
	bl	au_tbox
	adds	r6, r6, #1
	cmp	r6, #NREQ
	blo	1b
	add	sp, #8
	pop	{r4, r5, r6, pc}

@ LEADS: the picture of the twisted leads.
	.thumb_func
	.type	x_leads, %function
x_leads:
	push	{r4, lr}
	bl	fn_0802122c
	mov	r4, r0
	movs	r1, #1
	movs	r2, #10
	movs	r3, #44
	bl	fn_08023170
	mov	r0, r4
	ldr	r1, =leads_img
	pop	{r4, lr}
	b.w	fn_08021c14

@ The checklist: a card per step (chosen: blue edge), what it still lacks below.
	.thumb_func
	.type	x_kchk, %function
x_kchk:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r9, r1
	bl	ck_kind
	ldr	r1, =kchk_txt
	add	r7, r1, r0, lsl #4	@ r7 = title, short, open
	mov	r0, r9
	ldr	r1, [r7], #4
	bl	fn_0802285c
	ldrb	r8, [r4, #AU_KSTEP]
	movs	r6, #0			@ r6 = step
1:	mov	r0, r5
	ldr	r1, =st_card
	cmp	r6, r8
	it	eq
	addeq	r1, r1, #ST_CHOSEN
	ldr	r2, =6 | 42 << 16
	add	r2, r2, r6, lsl #22	@ 64 px apart
	ldr	r3, =308 | 58 << 16
	bl	au_boxat
	mov	r9, r0			@ r9 = card
	ldr	r1, =st_dot
	cmp	r6, r8
	it	eq
	addeq	r1, r1, #ST_CHOSEN
	ldr	r2, =12 | 15 << 16
	ldr	r3, =26 | 26 << 16
	bl	au_boxat
	ldr	r1, =s_one
	add	r1, r1, r6, lsl #1	@ "1", "2"
	ldr	r2, =FONT_L
	ldr	r3, =cs_muted
	cmp	r6, r8
	it	eq
	ldreq	r3, =cs_dark
	bl	cs_text
	ldr	r1, =kstep_txt
	ldr	r1, [r1, r6, lsl #2]
	mov	r0, r9
	movs	r2, #50
	movw	r3, #7 | BIG
	bl	au_put
	ldr	r1, [r7], #4
	mov	r0, r9
	movw	r2, #50 | MUTED
	movs	r3, #31
	bl	au_put
	ldrb	r0, [r4, #AU_KDONE]
	lsrs	r0, r0, r6
	lsls	r0, r0, #31
	bpl	3f			@ no word until it is done on this visit
	ldr	r1, =s_done
	movw	r2, #258 | GREEN
	mov	r0, r9
	movs	r3, #9
	bl	au_put
3:
	adds	r6, r6, #1
	cmp	r6, #2
	blo	1b
	ldrb	r6, [r4, #AU_KDONE]
	cbz	r6, 2f
	ldr	r2, =OWN_CAL
	ldr	r7, [r2, #CAO_MISS]
	cbz	r7, 2f
	mov	r0, r5			@ the last one's 31.6 kHz check missed
	movw	r2, #ORANGE
	movs	r3, #174
	bl	au_mid
	mov	r2, r7
	ldr	r1, =f_miss
	pop	{r4, r5, r6, r7, r8, r9, r10, lr}
	b.w	fn_080228d0
2:	ldr	r1, =ln_kusb
	cmp	r6, #3
	bne	3f
	ldr	r1, =ln_kall
	ldrb	r0, [r4, #AU_FLOW]
	cmp	r0, #2			@ after Save: the probes are next, for those who use them
	it	eq
	ldreq	r1, =ln_kprb
3:	mov	r0, r5
	pop	{r4, r5, r6, r7, r8, r9, r10, lr}
	b	au_lines

@ x_ktitle - r1 = title label: "Short calibration" / "Open calibration" (KASK).
	.thumb_func
	.type	x_ktitle, %function
x_ktitle:
	mov	r0, r1
	ldr	r2, =OWN_AUI
	ldrb	r2, [r2, #AU_KSTEP]
	cmp	r2, #0
	ite	eq
	ldreq	r1, =s_kshort
	ldrne	r1, =s_kopen
	b.w	fn_0802285c

@ KRUN: the title, what to keep still, the ring.
	.thumb_func
	.type	x_krun, %function
x_krun:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	x_ktitle
	bl	ck_kind
	ldr	r1, =keep_txt
	ldr	r2, =OWN_AUI
	ldrb	r2, [r2, #AU_KSTEP]
	add	r0, r2, r0, lsl #1
	ldr	r1, [r1, r0, lsl #2]
	mov	r0, r5
	mov	r2, #CEN
	movs	r3, #173
	bl	au_put
	mov	r0, r5
	pop	{r4, r5, r6, lr}
	b	au_ring

@ KFAIL: at which point, why.
	.thumb_func
	.type	x_kfail, %function
x_kfail:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	x_ktitle
	ldr	r4, =OWN_CAL
	mov	r0, r5
	movs	r2, #0
	movs	r3, #86
	bl	au_mid
	ldr	r2, [r4, #CAO_WHY]
	ldr	r1, =cal_why
	ldr	r1, [r1, r2, lsl #2]
	bl	fn_0802285c
	mov	r0, r5
	movw	r2, #MUTED
	movs	r3, #106
	bl	au_mid
	ldr	r2, [r4, #CAO_FAILP]
	adds	r2, r2, #1
	movs	r3, #KPTS
	ldr	r1, =f_kpt
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ RESUME, PAUSED, DONE: how many are stored, what is next (PAUSED during a resistor: it starts over).
	.thumb_func
	.type	x_done, %function
x_done:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movw	r2, #GREEN
	movw	r3, #50 | BIG
	bl	au_mid
	ldr	r1, =f_xdone
	ldr	r2, =OWN_AUI + AU_NAME
	bl	fn_080228d0
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_FL]
	lsls	r0, r0, #31
	bpl	1f
	mov	r0, r5
	ldr	r1, =ln_drift
	bl	au_lines
1:
	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_MODE]
	cmp	r0, #M_MOVED		@ (its own lines are where "Next: ..." would be)
	it	eq
	popeq	{r4, r5, r6, pc}
	mov	r0, r5
	pop	{r4, r5, r6, lr}
	.thumb_func
	.type	x_resume, %function
x_resume:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	au_nsaved
	bl	au_next_name
	mov	r6, r1
	ldr	r4, =f_next
	ldr	r0, =OWN_AUI
	ldr	r1, [r0, #AU_MODE]
	cmp	r1, #M_PAUSED
	bne	1f
	ldr	r1, [r0, #AU_PG]
	cbz	r1, 1f
	ldr	r4, =f_again
	add	r6, r0, #AU_NAME
1:	mov	r0, r5
	movw	r2, #MUTED
	movs	r3, #138
	bl	au_mid
	mov	r1, r4
	mov	r2, r6
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ ASKP: how far the resistor is, what stays. ASKN: how many go.
	.thumb_func
	.type	x_askp, %function
x_askp:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	movw	r2, #ORANGE
	movs	r3, #88
	bl	au_mid
	ldr	r4, =OWN_AUI
	ldr	r3, [r4, #AU_PG]
	movs	r1, #10
	udiv	r3, r3, r1
	add	r2, r4, #AU_NAME
	ldr	r1, =f_pct
	bl	fn_080228d0
	bl	au_nstored
	cbz	r0, 1f
	mov	r6, r0
	mov	r0, r5
	movw	r2, #GREEN
	movs	r3, #144
	bl	au_mid
	ldr	r1, =f_keepn
	b	2f
1:	pop	{r4, r5, r6, pc}
	.thumb_func
	.type	x_askn, %function
x_askn:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	au_nstored
	mov	r6, r0
	ldr	r1, =s_qall
	cmp	r6, #NREQ
	it	ne
	ldrne	r1, =s_qover
	mov	r0, r5
	mov	r2, #CEN
	movw	r3, #44 | BIG
	bl	au_put
	mov	r0, r5
	movw	r2, #ORANGE
	movs	r3, #78
	bl	au_mid
	ldr	r1, =f_gone
2:	mov	r2, r6			@ "The %d ..." with the plural s
	cmp	r6, #1
	ite	eq
	ldreq	r3, =cs_empty
	ldrne	r3, =s_s
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ PASK: the title with the resistor, the three kinds (the chosen one: blue edge).
	.thumb_func
	.type	x_pask, %function
x_pask:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	movs	r6, #0
	str	r6, [r4, #AU_PG]	@ nothing measured of it yet
	bl	au_reqn
	mov	r3, r1
	ldr	r2, [r4, #AU_IDX]
	adds	r2, r2, #1
	ldr	r1, =f_ptitle
	bl	fn_080228d0
	ldr	r7, =kind_txt
1:	mov	r0, r5
	ldr	r1, =st_card
	ldr	r2, [r4, #AU_SEL]
	cmp	r2, r6
	it	eq
	addeq	r1, r1, #ST_CHOSEN
	movs	r2, #46
	mul	r2, r2, r6
	adds	r2, r2, #61
	lsls	r2, r2, #16
	adds	r2, r2, #6
	ldr	r3, =308 | 43 << 16
	bl	au_boxat
	mov	r8, r0
	ldr	r1, [r7], #4
	movs	r2, #12
	movw	r3, #0 | BIG
	bl	au_put
	mov	r0, r8
	ldr	r1, [r7], #4
	movw	r2, #12 | MUTED
	movs	r3, #21
	bl	au_put
	adds	r6, r6, #1
	cmp	r6, #NKIND
	blo	1b
	pop	{r4, r5, r6, r7, r8, pc}

@ PVAL: the digits in boxes (the chosen one with arrows), the unit; tight: the tolerance; the range
@   (orange after a refusal).
	.thumb_func
	.type	x_pval, %function
x_pval:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	ldr	r9, [r4, #AU_PK]
	cmp	r9, #1
	mov	r0, r1
	ite	eq
	ldreq	r1, =s_ktight
	ldrne	r1, =s_mval
	bl	fn_0802285c
	mov	r0, r5
	cmp	r9, #1
	ite	eq
	ldreq	r1, =ln_ptight
	ldrne	r1, =ln_pmeas
	bl	au_lines
	ldr	r0, [r4, #AU_IDX]
	ldr	r1, =sc_point
	ldrb	r10, [r1, r0]		@ r10 = digits before the point
	movs	r6, #0			@ r6 = digit
	movs	r7, #14			@ r7 = its x
1:	ldr	r8, [r4, #AU_SEL]
	cmp	r6, r10
	bne	2f
	mov	r0, r5			@ the point
	ldr	r1, =s_point
	subs	r2, r7, #1
	movw	r3, #92 | BIG
	bl	au_put
	adds	r7, r7, #12
2:	mov	r0, r5
	ldr	r1, =st_card
	cmp	r6, r8
	it	eq
	addeq	r1, r1, #ST_CHOSEN
	orr	r2, r7, #80 << 16
	ldr	r3, =34 | 42 << 16
	bl	au_boxat
	add	r1, r4, #AU_DIG
	ldrb	r2, [r1, r6]
	adds	r2, r2, #'0'
	str	r2, [r4, #AU_BUF]	@ one character and its 0
	add	r1, r4, #AU_BUF
	ldr	r2, =d_0802f5e8
	movs	r3, #0
	bl	cs_text
	cmp	r6, r8
	bne	3f
	mov	r0, r5
	ldr	r1, =s_up
	add	r2, r7, #11
	movs	r3, #62
	bl	au_put
	mov	r0, r5
	ldr	r1, =s_down
	add	r2, r7, #11
	movs	r3, #122
	bl	au_put
3:	adds	r7, r7, #38
	adds	r6, r6, #1
	cmp	r6, #NDIG
	blo	1b
	ldr	r1, [r4, #AU_IDX]	@ the unit
	ldr	r2, =sc_unit
	ldrb	r1, [r2, r1]
	add	r0, r4, #AU_BUF
	bl	au_unit
	mov	r0, r5
	add	r1, r4, #AU_BUF
	adds	r2, r7, #4
	movw	r3, #92 | BIG
	bl	au_put
	cmp	r9, #1
	bne	4f
	mov	r0, r5			@ the tolerance
	ldr	r1, =st_card
	cmp	r8, #NDIG
	it	eq
	addeq	r1, r1, #ST_CHOSEN
	ldr	r2, =118 | 143 << 16
	ldr	r3, =196 | 32 << 16
	bl	au_boxat
	ldr	r1, =cs_empty
	ldr	r2, =FONT_S
	movs	r3, #0
	bl	cs_text
	ldr	r2, [r4, #AU_TOL]
	ldr	r1, =tol_names
	ldr	r2, [r1, r2, lsl #2]
	ldr	r1, =f_arrows
	bl	fn_080228d0
4:	ldr	r6, [r4, #AU_RES]	@ the range: always for a measured value, else on a refusal
	cmp	r6, #0
	it	eq
	cmpeq	r9, #1
	beq	5f
	mov	r0, r5
	movw	r2, #MUTED
	cmp	r6, #0
	it	ne
	movwne	r2, #ORANGE
	movs	r3, #178
	bl	au_mid
	ldr	r2, [r4, #AU_IDX]
	ldr	r1, =rng_txt
	ldr	r2, [r1, r2, lsl #2]
	ldr	r1, =f_range
	pop	{r4, r5, r6, r7, r8, r9, r10, lr}
	b.w	fn_080228d0
5:	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

@ CLIP: the title, "Clip in x", the reading's box (L2), the status (L1); the first check at the next
@   pass.
	.thumb_func
	.type	x_clip, %function
x_clip:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movw	r2, #BLUE
	movw	r3, #48 | BIG
	bl	au_mid
	ldr	r1, =f_clipin
	add	r2, r4, #AU_NAME
	bl	fn_080228d0
	mov	r0, r5
	ldr	r1, =st_card
	ldr	r2, =40 | 82 << 16
	ldr	r3, =240 | 56 << 16
	bl	au_boxat
	mov	r6, r0
	ldr	r1, =ln_reads
	bl	au_lines
	mov	r0, r6
	movs	r2, #0
	movw	r3, #28 | BIG
	bl	au_mid
	str	r0, [r4, #AU_L2]
	mov	r0, r5
	movs	r2, #0
	movw	r3, #146 | BIG
	bl	au_mid
	str	r0, [r4, #AU_L1]
	pop	{r4, r5, r6, pc}

@ FAIL: "x not kept", why.
	.thumb_func
	.type	x_fail, %function
x_fail:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r5
	movw	r2, #ORANGE
	movw	r3, #50 | BIG
	bl	au_mid
	ldr	r1, =f_xfail
	ldr	r2, =OWN_AUI + AU_NAME
	bl	fn_080228d0
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_MOVED
	it	eq
	moveq	r1, #AW_FULL + 1
	cmp	r1, #AW_FULL + 1
	it	hi
	movhi	r1, #0
	ldr	r2, =sweep_why
	ldr	r6, [r2, r1, lsl #2]
x_why:					@ r5 = panel, r6 = why
	mov	r0, r5
	movs	r2, #0
	movs	r3, #86
	bl	au_mid
	mov	r1, r6
	pop	{r4, r5, r6, lr}
	b.w	fn_0802285c

@ ENDF, NOSAVE: why the fit / the save did not happen (AU_RES = 100 + the start's refusal, else AM_WHY).
	.thumb_func
	.type	x_endf, %function
x_endf:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	ldr	r1, =OWN_AUI
	ldr	r3, [r1, #AU_RES]	@ r3 = why
	cbnz	r3, 1f
	ldr	r3, =OWN_AMP
	ldr	r3, [r3, #AM_WHY]
1:	ldr	r1, =fit_why		@ 10..14 the fit's, 101..104 refused, else stopped
	movs	r2, #0
	cmp	r3, #100
	it	hi
	subhi	r2, r3, #100
	sub	r12, r3, #AW_FITOK
	cmp	r12, #AW_FITWR - AW_FITOK
	it	ls
	addls	r2, r12, #5
	ldr	r6, [r1, r2, lsl #2]
	b	x_why

@ END: what is measured, how many precision ones; or the resistor whose range got no correction.
	.thumb_func
	.type	x_end, %function
x_end:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_WHY]
	cmp	r0, #AW_FITCOV
	bne	1f
	mov	r0, r5
	movw	r2, #ORANGE
	movs	r3, #78
	bl	au_mid
	ldr	r2, [r4, #AU_PSEL]
	ldr	r3, =req_names
	ldr	r2, [r3, r2, lsl #2]
	ldr	r1, =FIT_RAM
	ldr	r1, [r1, #FT_RES]
	lsrs	r1, r1, #8		@ FR_POOR
	ite	eq
	ldreq	r1, =f_cov
	ldrne	r1, =f_poor
	bl	fn_080228d0
	mov	r0, r5
	ldr	r1, =ln_cov
	pop	{r4, r5, r6, lr}
	b	au_lines
1:	mov	r0, r5
	movs	r2, #0
	movs	r3, #82
	bl	au_mid
	ldr	r2, [r4, #AU_NPREC]
	ldr	r1, =s_all7
	cmp	r2, #0
	it	ne
	ldrne	r1, =f_all7p
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ REDO: the choice (AU_RSEL 0..NRSEL - 1).
	.thumb_func
	.type	x_redo, %function
x_redo:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	ldr	r5, =OWN_AUI
	ldr	r5, [r5, #AU_RSEL]
	ldr	r1, =ln_rkept
	cmp	r5, #RS_ALL
	it	eq
	addeq	r1, r1, #ln_rall - ln_rkept
	bl	au_lines
	mov	r0, r4
	ldr	r1, =st_csel
	ldr	r2, =40 | 72 << 16
	ldr	r3, =240 | 38 << 16
	bl	au_boxat
	ldr	r1, =cs_empty
	ldr	r2, =FONT_S
	movs	r3, #0
	bl	cs_text
	ldr	r2, =redo_names
	ldr	r2, [r2, r5, lsl #2]
	ldr	r1, =f_arrows
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ ----------------------------------------------------------------------------
@ The ring screens (KRUN, RUN, FIT).
@ au_ring - r0 = panel: the ring's picture with the percent in it (L1), the live labels beside it
@   (L2 big, L3; L5, L4 big), the first texts.
@ au_pct - r0 = percent: the ring and L1, when it changed.
@ ring_draw - r0 = percent: the picture drawn into RING_RAM: 16 colors (ring_pal: 0 the background,
@   1..7 the track, 8..14 the done part, by how much of the pixel the ring covers), RING_W square,
@   clockwise from the top. Center between the middle pixels; everything in half pixels: outer edge
@   115, inner 89. About 5 ms, only when the percent changes.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	x_run, %function
x_run:					@ RUN (its title); FIT
	push	{r4, lr}
	mov	r4, r0
	mov	r0, r1
	bl	au_rtitle
	mov	r0, r4
	pop	{r4, lr}
	.thumb_func
	.type	au_ring, %function
au_ring:
	push	{r4, r5, r6, r7, lr}
	sub	sp, #4
	ldr	r4, =OWN_AUI
	mov	r5, r0
	bl	fn_0802122c
	mov	r6, r0
	movs	r1, #1
	movs	r2, #15
	movs	r3, #45
	bl	fn_08023170
	mov	r0, r6
	ldr	r1, =cs_empty
	ldr	r2, =FONT_L
	movs	r3, #0
	bl	cs_text
	str	r0, [r4, #AU_L1]
	str	r6, [r4, #AU_RING]
	mov	r0, #-1
	str	r0, [r4, #AU_PCT]
	ldr	r6, =ring_lab
1:	ldrh	r2, [r6], #2		@ x, y, the label's place in OWN_AUI
	ldrh	r3, [r6], #2
	ldrh	r7, [r6], #2
	mov	r0, r5
	ldr	r1, =cs_empty
	bl	au_put
	str	r0, [r4, r7]
	cmp	r7, #AU_L4
	bne	1b
	add	sp, #4
	pop	{r4, r5, r6, r7, lr}
	b	au_live

	.thumb_func
	.type	au_pct, %function
au_pct:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	ldr	r1, [r4, #AU_PCT]
	cmp	r0, r1
	beq	1f
	str	r0, [r4, #AU_PCT]
	bl	ring_draw
	ldr	r0, [r4, #AU_RING]
	ldr	r1, =ring_img
	bl	fn_08021c14
	ldr	r0, [r4, #AU_L1]
	ldr	r1, =f_pc
	mov	r2, r5
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0
1:	pop	{r4, r5, r6, pc}

	.ltorg

	.thumb_func
	.type	ring_draw, %function
ring_draw:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	sub	sp, #4
	mov	r9, r0			@ r9 = percent
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	ldr	r1, =0x3D80ADFD		@ 2 pi / 100
	vmov	s1, r1
	vmul.f32	s0, s0, s1
	vmov	r4, s0
	bl	ring_sin
	mov	r7, r0			@ r7 = sin, r8 = cos of the end's angle, x 1024
	vmov	s0, r4
	ldr	r1, =0x3FC90FDB		@ + pi / 2
	vmov	s1, r1
	vadd.f32	s0, s0, s1
	bl	ring_sin
	mov	r8, r0
	ldr	r4, =RING_RAM		@ r4 = out
	ldr	r1, =ring_pal
	movs	r2, #16
1:	ldr	r0, [r1], #4
	str	r0, [r4], #4
	subs	r2, r2, #1
	bne	1b
	vmov.f32	s4, #0.5
	vmov.f32	s5, #1.0
	vmov.f32	s6, #7.0
	mvn	r5, #RING_W - 2		@ r5 = y in half pixels, -115 .. 115
2:	mvn	r6, #RING_W - 2		@ r6 = x
	movs	r11, #0			@ r11 = the byte (two pixels, the left one high)
3:	mul	r0, r5, r5
	mla	r0, r6, r6, r0
	movs	r10, #0			@ r10 = the color
	movw	r1, #RING_I * RING_I
	subs	r1, r0, r1
	movw	r2, #RING_O * RING_O - RING_I * RING_I
	cmp	r1, r2
	bhs	6f			@ not in the ring
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	vsqrt.f32	s0, s0
	movs	r1, #RING_O
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vsub.f32	s1, s1, s0
	movs	r1, #RING_I
	vmov	s2, r1
	vcvt.f32.u32	s2, s2
	vsub.f32	s2, s0, s2
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s1, s2
	vmul.f32	s1, s1, s4		@ how much of it the ring covers, 0..1
	vcmp.f32	s1, s5
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s1, s5
	vmul.f32	s1, s1, s6
	vcvtr.u32.f32	s1, s1
	vmov	r10, s1
	cmp	r10, #0
	beq	6f
	mul	r0, r7, r5		@ before the end? sin(end - pixel) > 0
	mla	r0, r8, r6, r0
	cmp	r9, #50
	bgt	4f
	cmp	r6, #0			@ up to half: right side and before the end
	blt	6f
	cmp	r0, #0
	bge	6f
	b	5f
4:	cmp	r6, #0			@ over half: right side or before the end
	bge	5f
	cmp	r0, #0
	bge	6f
5:	add	r10, r10, #7
6:	orr	r11, r10, r11, lsl #4
	adds	r6, r6, #2		@ (bit 1 of the next x: this was the left one)
	tst	r6, #2
	it	eq
	strbeq	r11, [r4], #1
	cmp	r6, #RING_W
	blt	3b
	adds	r5, r5, #2
	cmp	r5, #RING_W
	blt	2b
	add	sp, #4
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

ring_sin:				@ s0 = angle -> r0 = sin x 1024
	push	{r3, lr}
	bl	sine_radians
	ldr	r0, =0x44800000		@ 1024
	vmov	s1, r0
	vmul.f32	s0, s0, s1
	vcvtr.s32.f32	s0, s0
	vmov	r0, s0
	pop	{r3, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ au_prog - the sweep's progress -> r0 = AU_PG (1/1000, at most 990: the rest is the store). Each
@   step has its share (prog_tab, by the time it takes), inside a step by the cells done; the
@   offset steps go over their cells three times. Never goes back; the settle check starts it
@   again. Changes r1..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_prog, %function
au_prog:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	ldr	r5, =OWN_AMP
	ldr	r6, =prog_tab
	ldr	r0, [r5, #AM_ST]
	cmp	r0, #AS_SETTLE
	bne	1f
	ldr	r0, [r5, #AM_TS]	@ settling: its share in a minute
	bl	since
	ldrh	r1, [r6]
	mul	r0, r0, r1
	movw	r2, #60000
	udiv	r0, r0, r2
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	str	r0, [r4, #AU_PG]
	pop	{r4, r5, r6, pc}
1:	ldr	r1, [r5, #AM_FSTEP]
	cmp	r1, #FSTEP_CHK
	it	hi
	movhi	r1, #FSTEP_CHK
	add	r6, r6, r1, lsl #1
	ldrh	r12, [r6]		@ r12 = the step's start
	cmp	r1, #FSTEP_CHK
	beq	4f			@ one reading
	cmp	r0, #AS_AUTO
	beq	4f			@ no cell yet
	ldr	r2, [r5, #AM_CI]	@ r2 of r3 cells done
	ldr	r3, [r5, #AM_NC]
	cmp	r0, #AS_DC
	bne	2f
	ldr	r0, [r5, #AM_DCN]
	cmp	r0, #DCN_CELLS
	bne	4f			@ the step's first DC wait
	movs	r2, #0			@ before a pass: AM_CI is the last pass's
2:	cmp	r1, #FSTEP_OFS
	blo	3f
	ldr	r0, [r5, #AM_OP]
	mla	r2, r0, r3, r2
	add	r3, r3, r3, lsl #1
3:	cbz	r3, 4f
	cmp	r2, r3
	it	hi
	movhi	r2, r3
	ldrh	r0, [r6, #2]
	sub	r0, r0, r12
	mul	r0, r0, r2
	udiv	r0, r0, r3
	add	r12, r12, r0
4:	ldr	r0, [r4, #AU_PG]
	cmp	r0, r12
	it	lo
	movlo	r0, r12
	str	r0, [r4, #AU_PG]
	pop	{r4, r5, r6, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ au_live - a ring screen: the ring and the live labels for the state now.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	au_live, %function
au_live:
	push	{r4, r5, r6, r7, lr}
	sub	sp, #4
	ldr	r4, =OWN_AUI
	bl	now
	str	r0, [r4, #AU_T]
	ldr	r0, [r4, #AU_MODE]
	cmp	r0, #M_FIT
	beq	.Lli_fit
	cmp	r0, #M_RUN
	beq	.Lli_run
	ldr	r5, =OWN_CAL		@ KRUN: the step word counts 3 per point
	ldr	r0, =V_CAL_STEP
	ldr	r0, [r0]
	movs	r1, #100
	mul	r0, r0, r1
	movs	r1, #3 * KPTS
	udiv	r0, r0, r1
	bl	au_pct
	ldr	r6, [r5, #CAO_PT]
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =f_kpt
	adds	r2, r6, #1
	movs	r3, #KPTS
	bl	fn_080228d0
	movs	r1, #3			@ frequency: point / 3, level: point mod 3
	udiv	r0, r6, r1
	mls	r3, r0, r1, r6
	ldr	r1, =kfreq_txt
	ldr	r2, [r1, r0, lsl #2]
	ldr	r1, =klev
	ldrb	r3, [r1, r3]
	ldr	r1, =f_kwhat
	cmp	r6, #KPTS - 1
	it	eq
	ldreq	r1, =s_kchk
	ldr	r0, [r4, #AU_L3]
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L5]
	ldr	r1, =s_reads
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L4]
	add	sp, #4
	pop	{r4, r5, r6, r7, lr}
	b	au_zlab
.Lli_fit:
	ldr	r6, =FIT_RAM
	ldr	r6, [r6, #FT_PASS]
	cmp	r6, #NPASS		@ the coverage scan after the last pass
	it	hs
	movhs	r6, #NPASS - 1
	movs	r0, #100 / NPASS
	mul	r0, r0, r6
	bl	au_pct
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_work
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L3]
	ldr	r1, =f_pass
	adds	r2, r6, #1
	b	.Lli_put
.Lli_run:
	bl	au_prog
	movs	r1, #10
	udiv	r0, r0, r1
	bl	au_pct
	ldr	r0, [r4, #AU_L2]
	bl	au_rtitle
	ldr	r0, [r4, #AU_L3]
	add	r1, r4, #AU_NAME
	bl	fn_0802285c
	ldr	r5, =OWN_AMP
	ldr	r0, [r5, #AM_ST]
	cmp	r0, #AS_SETTLE
	bne	1f
	ldr	r0, [r4, #AU_L5]	@ warming up m:ss
	ldr	r1, =s_warm
	bl	fn_0802285c
	ldr	r0, [r5, #AM_TS]
	bl	since
	movw	r1, #1000
	udiv	r0, r0, r1
	movs	r1, #60
	udiv	r2, r0, r1
	mls	r3, r2, r1, r0
	ldr	r0, [r4, #AU_L4]
	ldr	r1, =f_warm
	b	.Lli_put
1:	ldr	r0, [r4, #AU_L5]
	ldr	r1, =s_finished
	bl	fn_0802285c
	bl	au_nstored
	mov	r2, r0
	ldr	r0, [r4, #AU_L4]
	ldr	r1, =f_of7
.Lli_put:
	add	sp, #4
	pop	{r4, r5, r6, r7, lr}
	b.w	fn_080228d0

	.ltorg

	.section .rodata.own.ampui,"a",%progbits
	.p2align 2
@ the modes, from M_MENU: title (0: the mode's part sets it), line table, the mode's part,
@ buttons (count, names), the buttons' actions (4 bytes; PASK: button 0 also stands for the rows)
	.macro	MODE	title, lines, part, buttons, a0=0, a1=0, a2=0
	.word	\title, \lines, \part, \buttons
	.byte	\a0, \a1, \a2, 0
	.endm
au_modes:
	MODE	s_menu, ln_menu, x_menu, b_start, A_START, A_EXIT			@ MENU
	MODE	s_need7, ln_list, x_list, b_next, A_LNEXT, A_MENU			@ LIST
	MODE	0, 0, x_kchk, b_start, A_KSTART, A_MENU					@ KCHK
	MODE	0, 0, x_kchk, b_skip, A_KSTART, A_KDONE, A_MENU				@ KCHKS
	MODE	0, 0, x_kchk, b_kall, A_KDONE, A_KSTART					@ KALL
	MODE	0, 0, x_kchk, b_kalln, A_KDONE, A_KSTART				@ KALLN
	MODE	0, 0, x_krun, b_stop, A_KASK						@ KRUN
	MODE	0, ln_kask, x_ktitle, b_kask, A_KKEEP, A_KSTOP				@ KASK
	MODE	0, ln_kfail, x_kfail, b_kfail, A_KSTART, A_KBACK			@ KFAIL
	MODE	s_whole, ln_resume, x_resume, b_resume, A_NEXT, A_NEWQ, A_MENU		@ RESUME
	MODE	s_whole, ln_askn, x_askn, b_askn, A_RESUME, A_NEW			@ ASKN
	MODE	0, ln_pask, x_pask, b_pause, A_PAUSED					@ PASK
	MODE	0, 0, x_pval, b_val, A_VAL, A_PBACK					@ PVAL
	MODE	0, ln_clip, x_clip, b_pause, A_PAUSED					@ CLIP
	MODE	s_whole, ln_run, au_ring, b_pause, A_ASKP				@ RUN
	MODE	s_whole, ln_askp, x_askp, b_askp, A_KEEP, A_HALT			@ ASKP
	MODE	s_whole, ln_paused, x_resume, b_paused, A_NEXT, A_MENU			@ PAUSED
	MODE	0, ln_done, x_done, b_done, A_NEXT, A_PAUSED				@ DONE
	MODE	0, ln_fail, x_fail, b_again, A_AGAIN, A_MENU				@ FAIL
	MODE	s_whole, ln_fit, au_ring, b_stop, A_HALT				@ FIT
	MODE	s_whole, ln_saving, 0, 0						@ SAVING
	MODE	s_whole, ln_end, x_end, b_end, A_SAVE, A_RMENU, A_MENU			@ END
	MODE	s_whole, ln_endf, x_endf, b_endf, A_FIT, A_RMENU, A_MENU		@ ENDF
	MODE	s_whole, ln_saved, 0, b_saved, A_CONT, A_MENU				@ SAVED
	MODE	s_whole, ln_nosave, x_endf, b_again, A_FIT, A_MENU			@ NOSAVE
	MODE	s_redot, ln_redo, x_redo, b_redo, A_REDO, A_RESUME			@ REDO
	MODE	0, ln_moved, x_done, b_moved, A_AGAIN, A_NEXT				@ MOVED
	MODE	s_ckelv, ln_leads, x_leads, b_next, A_KBACK, A_MENU			@ LEADS
b_start:	.word	2, s_bstart, s_bexit
b_next:		.word	2, s_bnext, s_bexit
b_skip:		.word	3, s_bstart, s_bskip, s_bexit
b_kall:		.word	2, s_bdone, s_bredo
b_kalln:	.word	2, s_bnext, s_bredo
b_stop:		.word	1, s_bstop
b_kask:		.word	2, s_bkeep, s_bstop
b_kfail:	.word	2, s_bagain, s_bback
b_resume:	.word	3, s_bresume, s_bover, s_bexit
b_askn:		.word	2, s_bgoback, s_bover
b_pause:	.word	1, s_bpause
b_askp:		.word	2, s_bkeep, s_bpause
b_paused:	.word	2, s_bresume, s_bexit
b_done:		.word	2, s_bnext, s_bpause
b_again:	.word	2, s_bagain, s_bexit
b_val:		.word	2, s_bnext, s_bback
b_end:		.word	3, s_bsave, s_bredo, s_bexit
b_endf:		.word	3, s_bagain, s_bredo, s_bexit
b_saved:	.word	2, s_bcont, s_blater
b_redo:		.word	2, s_bredo, s_bback
b_moved:	.word	2, s_bredo, s_bkeepit
@ button rows of 1, 2, 3 and MENU's: width, first x, step
au_bgeo:	.hword	150, 85, 0
		.hword	151, 6, 157
		.hword	98, 6, 105
		.hword	142, 6, 166
	.p2align 2
@ box specs (keys.s cs_box): w, h, x, y; fill r g b, edge r g b, radius, border; styles: the last 8
au_full:	.hword	320, 240, 0, 0
		.byte	0x0A, 0x14, 0x24, 0x0A, 0x14, 0x24, 0, 0
st_btn:		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 8, 1
st_on:		.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 8, 0
st_card:	.byte	0x12, 0x22, 0x3A, 0x21, 0x38, 0x5A, 8, 1
st_csel:	.byte	0x12, 0x22, 0x3A, 0x5C, 0xB8, 0xFF, 8, 2
st_dot:		.byte	0x21, 0x38, 0x5A, 0x21, 0x38, 0x5A, 13, 0
st_dots:	.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 13, 0
@ LEADS: the twisted leads (lc1020e/tools/readme/cal_pics.py; packed cf 10: own/pics.s)
leads_img:	.word	10 | 0x100 | 300 << 10 | 104 << 21, pk_cal_leads_n, pk_cal_leads
@ the ring's picture (indexed, 16 colors) and its colors (b g r a)
ring_img:	.word	9 | RING_W << 10 | RING_W << 21
		.word	RING_SIZE
		.word	RING_RAM
ring_pal:
		.byte	0x24, 0x14, 0x0A, 0xFF, 0x2C, 0x19, 0x0D, 0xFF
		.byte	0x33, 0x1E, 0x11, 0xFF, 0x3B, 0x23, 0x14, 0xFF
		.byte	0x43, 0x29, 0x17, 0xFF, 0x4B, 0x2E, 0x1A, 0xFF
		.byte	0x52, 0x33, 0x1E, 0xFF, 0x5A, 0x38, 0x21, 0xFF
		.byte	0x43, 0x2B, 0x16, 0xFF, 0x63, 0x43, 0x21, 0xFF
		.byte	0x82, 0x5A, 0x2D, 0xFF, 0xA1, 0x72, 0x39, 0xFF
		.byte	0xC0, 0x89, 0x45, 0xFF, 0xE0, 0xA1, 0x50, 0xFF
		.byte	0xFF, 0xB8, 0x5C, 0xFF, 0xFF, 0xB8, 0x5C, 0xFF
ring_lab:	.hword	150, 48 | BIG, AU_L2
		.hword	150 | MUTED, 74, AU_L3
		.hword	150 | MUTED, 102, AU_L5
		.hword	150, 121 | BIG, AU_L4
	.p2align 2
au_tabs:	.word	s_tkelv, 17 | 40 << 16, 102 | 30 << 16, ln_tkelv
		.word	own_s_probes, 123 | 40 << 16, 68 | 30 << 16, ln_tprob
		.word	s_whole, 195 | 40 << 16, 108 | 30 << 16, ln_twhole
@ the checklist per kind: title, the two steps; what to keep still per kind and step
kchk_txt:	.word	s_ckelv, s_kwire, s_kapart, 0
		.word	s_cprob, s_pwire, s_papart, 0
kstep_txt:	.word	s_short, s_open
keep_txt:	.word	s_keep1, s_keep2, s_keep3, s_keep4
kfreq_txt:	.word	s_f100, s_f120, s_f1k, s_f10k, s_f100k
kind_txt:	.word	s_kord, s_kord2, s_ktight, s_ktight2, s_kmeas, s_kmeas2
tol_names:	.word	s_t1, s_t2, s_t3, s_t4
rng_txt:	.word	s_g10, s_g47, s_g1k, s_g10k, s_g120k, s_g470k, s_g2m2
start_why:	.word	cs_empty, s_busy, s_busy, s_nonew, s_full	@ amp_start's answers
sweep_why:	.word	why_abort, cs_empty, why_abort, s_w3_, why_stall, s_w5_, s_w6_, s_w7_, s_w8_, s_full, s_w17_
fit_why:	.word	why_abort, s_busy, s_busy, s_nonew, s_busy	@ 100 + amp_fit_start's
		.word	cs_empty, s_fw11, s_fw12, why_check, s_w8_		@ the fit's 10..14
@ where each step starts (1/1000): 1 kHz, 10 kHz, 100 kHz, 100 Hz, 20 Hz, 50 Hz, 20 / 30 / 50 /
@ 70 kHz, the offset pass x 4, the 1 kHz check (from the reference readings of the 10k / 120k / 470k
@ runs of 2026-12-21 / 22, one per ~100 s; the offset pass has none: estimated)
prog_tab:	.hword	33, 222, 356, 490, 540, 635, 752, 780, 805, 838, 860, 892, 924, 956, 988
	.p2align 2
@ the required resistors: accepted within +-10 % (f32 low, high)
req_win:	.float	9.0, 11.0, 42.3, 51.7, 900.0, 1100.0, 9000.0, 11000.0
		.float	108000.0, 132000.0, 423000.0, 517000.0, 1980000.0, 2420000.0
redo_names:				@ REDO's choices (req_names = the first NREQ)
req_names:	.word	s_r10, s_r47, s_r1k, s_r10k, s_r120k, s_r470k, s_r2m2, s_rall
sc_mult:	.float	1e-4, 1e-4, 0.01, 0.1, 1.0, 1.0, 10.0	@ PVAL per resistor: the digits x this = Ohm
req_nom:	.hword	10000, 47000, 10000, 10000, 12000, 47000, 22000	@ PVAL: the nominal's first 5 digits
sc_point:	.byte	2, 2, 1, 2, 3, 3, 1	@ digits before the point
sc_unit:	.byte	0, 0, 1, 1, 1, 1, 2	@ au_unit
unit_ch:	.byte	0, 'k', 'M', 'm'
klev:		.byte	1, 2, 6			@ cal.s's levels in 0.1 V
au_cols:	.byte	0x9D, 0xB3, 0xCC	@ MUTED, ORANGE, GREEN, BLUE
		.byte	0xFF, 0x9F, 0x1C
au_green:	.byte	0x4A, 0xDE, 0x80
		.byte	0x5C, 0xB8, 0xFF
au_white:	.byte	0xEE, 0xF6, 0xFF
	.p2align 2
@ line tables: text, x | CEN | color, y | BIG
	.macro	LINE	text, px, py
	.word	\text
	.hword	\px, \py
	.endm
ln_menu:	LINE	s_left, 2 | MUTED, 46
		LINE	s_right, 306 | MUTED, 46
		LINE	s_up, 153 | MUTED, 199
		LINE	s_down, 153 | MUTED, 217
		LINE	s_usb, CEN | GREEN, 177
		.word	0
ln_leads:	LINE	s_leads1, CEN, 154
		LINE	s_leads2, CEN | MUTED, 173
		.word	0
ln_tkelv:	LINE	s_dk1, 12, 78
		LINE	s_dk2, 12, 96
		LINE	s_dk3, 12, 114
		LINE	s_wire, 64, 136
		LINE	s_time1, 64, 155
		LINE	s_needm, 12 | MUTED, 136
		LINE	s_timem, 12 | MUTED, 155
		.word	0
ln_tprob:	LINE	s_dp1, 12, 78
		LINE	s_dp2, 12, 96
		LINE	s_dp3, 12, 114
		LINE	s_wire, 64, 136
		LINE	s_time2, 64, 155
		LINE	s_needm, 12 | MUTED, 136
		LINE	s_timem, 12 | MUTED, 155
		.word	0
ln_twhole:	LINE	s_dw1, 12, 76
		LINE	s_dw2, 12, 94
		LINE	s_dw3, 12 | MUTED, 117
		LINE	s_dw4, 12, 136
		LINE	s_time3, 64, 155
		LINE	s_timem, 12 | MUTED, 155
		.word	0
ln_list:	LINE	s_li1, CEN, 126
		LINE	s_li2, CEN, 145
		LINE	s_li3, CEN | MUTED, 170
		.word	0
ln_kusb:	LINE	s_usb, CEN | GREEN, 174
		.word	0
ln_kall:	LINE	s_kall, CEN | GREEN, 174
		.word	0
ln_kprb:	LINE	s_kprb, CEN | GREEN, 174
		.word	0
ln_kask:	LINE	s_qstop, CEN, 48 | BIG
		LINE	s_qs1, CEN | ORANGE, 88
		LINE	s_qs2, CEN | ORANGE, 108
		LINE	s_oldst, CEN | GREEN, 144
		.word	0
ln_kfail:	LINE	s_notfin, CEN | ORANGE, 50 | BIG
		LINE	s_oldst, CEN | GREEN, 144
		.word	0
ln_resume:	LINE	s_welcome, CEN | BLUE, 50 | BIG
		.word	0
ln_askn:	LINE	s_qo2, CEN | ORANGE, 97
		LINE	s_qo3, CEN | GREEN, 130
		LINE	s_qo4, CEN | GREEN, 149
		LINE	s_qo5, CEN | GREEN, 168
		.word	0
ln_pask:	LINE	s_what, CEN, 40
		.word	0
ln_ptight:	LINE	s_marked, CEN, 40
		LINE	s_vtol, 12 | MUTED, 150
		.word	0
ln_pmeas:	LINE	s_meas1, CEN, 40
		LINE	s_meas2, CEN | MUTED, 152
		.word	0
ln_moved:	LINE	s_moved1, CEN | ORANGE, 106
		LINE	s_moved2, CEN, 130
		.word	0
ln_clip:	LINE	s_still, CEN, 173
		.word	0
ln_reads:	LINE	s_reads, CEN | MUTED, 5
		.word	0
ln_run:		LINE	s_still, CEN, 173
		.word	0
ln_askp:	LINE	s_qpause, CEN, 48 | BIG
		LINE	s_qp2, CEN | ORANGE, 108
		.word	0
ln_paused:	LINE	s_paused, CEN | BLUE, 50 | BIG
		LINE	s_turnoff, CEN | MUTED, 118
		.word	0
ln_done:	LINE	s_unclip, CEN | MUTED, 118
		.word	0
ln_drift:	LINE	s_drift, CEN | ORANGE, 166
		.word	0
ln_fail:	LINE	s_again, CEN | MUTED, 118
		.word	0
ln_fit:		LINE	s_wait, CEN, 173
		.word	0
ln_saving:	LINE	s_saving, CEN | BLUE, 70 | BIG
		LINE	s_wait2, CEN | MUTED, 110
		.word	0
ln_end:		LINE	s_ready, CEN | BLUE, 48 | BIG
		LINE	s_esave, CEN | MUTED, 116
		LINE	s_eexit, CEN | MUTED, 142
		LINE	s_eexit2, CEN | MUTED, 161
		.word	0
ln_cov:		LINE	s_cov2, CEN | ORANGE, 96
		.word	0
ln_endf:	LINE	s_notfin, CEN | ORANGE, 50 | BIG
		LINE	s_7stay, CEN | MUTED, 118
		LINE	s_oldst, CEN | GREEN, 144
		.word	0
ln_saved:	LINE	s_saved, CEN | GREEN, 50 | BIG
		LINE	s_sv1, CEN, 86
		LINE	s_sv2, CEN | MUTED, 118
		LINE	s_sv3, CEN | MUTED, 138
		.word	0
ln_nosave:	LINE	s_notsaved, CEN | ORANGE, 50 | BIG
		LINE	s_oldst, CEN | GREEN, 144
		.word	0
ln_redo:	LINE	s_rd1, CEN, 46
		.word	0
ln_rall:	LINE	s_rd5, CEN | MUTED, 142
		.word	0
ln_rkept:	LINE	s_rd3, CEN | MUTED, 132
		LINE	s_rd4, CEN | MUTED, 151
		.word	0

s_left:		.asciz	"\xe2\x97\x80"
s_right:	.asciz	"\xe2\x96\xb6"
s_up:		.asciz	"\xe2\x96\xb2"
s_usb:		.asciz	"Unplug USB, run it on battery"
s_dk1:		.asciz	"Removes the error that the clips and"
s_dk2:		.asciz	"their cables add to every reading."
s_dk3:		.asciz	"Redo it when you change clips."
s_dp1:		.asciz	"Removes the error that the probes"
s_dp2:		.asciz	"and cables add to every reading."
s_dp3:		.asciz	"Skip it if you don't use them."
s_dw1:		.asciz	"Corrects the meter's own errors in"
s_dw2:		.asciz	"every range, for the best accuracy."
s_dw3:		.asciz	"Need 7 resistors, each within 10 %:"
s_dw4:		.asciz	"10 \xce\xa9, 47 \xce\xa9, 1k, 10k, 120k, 470k, 2.2M"
s_needm:	.asciz	"Need:"
s_timem:	.asciz	"Time:"
s_wire:		.asciz	"a piece of bare wire"
s_time1:	.asciz	"about 15 min"
s_time2:	.asciz	"about 5 min"
s_time3:	.asciz	"a few hours, can pause"
s_need7:	.asciz	"You need 7 resistors"
s_li1:		.asciz	"Ordinary ones are fine: each can be"
s_li2:		.asciz	"up to 10 % off its value."
s_li3:		.asciz	"Got a precision one? Use it."
s_ckelv:	.asciz	"Calibrate Kelvin clips"
s_cprob:	.asciz	"Calibrate probes"
s_leads1:	.asciz	"Twist the leads, tape them down"
s_leads2:	.asciz	"only the ends by the clips stay loose"
s_one:		.asciz	"1"			@ (x_kchk: the "2" follows)
		.asciz	"2"
s_short:	.asciz	"Short"
s_open:		.asciz	"Open"
s_kapart:	.asciz	"Clips apart, touching nothing"
s_pwire:	.asciz	"Both tips on one bare wire"
s_papart:	.asciz	"Tips apart, touching nothing"
f_miss:		.asciz	"31.6 kHz check off by %d %%: redo it"
s_kprb:		.asciz	"You use probes? Calibrate them too."
s_kopen:	.asciz	"Open calibration"
s_keep1:	.asciz	"Don't touch the clips"
s_keep2:	.asciz	"Hands away from the clips"
s_keep4:	.asciz	"Hands away from the tips"
f_kpt:		.asciz	"Point %d of %d"
f_kwhat:	.asciz	"%s at 0.%d V"
s_kchk:		.asciz	"31.6 kHz check"
s_f100:		.asciz	"100 Hz"
s_f120:		.asciz	"120 Hz"
s_f1k:		.asciz	"1 kHz"
s_f10k:		.asciz	"10 kHz"
s_f100k:	.asciz	"100 kHz"
s_reads:	.asciz	"Reading now"
s_none:		.asciz	"---"
s_qstop:	.asciz	"Stop the calibration?"
s_qs2:		.asciz	"will be lost."
s_oldst:	.asciz	"Your old calibration stays."
s_notfin:	.asciz	"Not finished"
s_welcome:	.asciz	"Welcome back"
f_nsaved:	.asciz	"%d of 7 resistors %s saved."
s_is:		.ascii	"i"
s_s:		.asciz	"s"
s_are:		.asciz	"are"
f_next:		.asciz	"Next: %s"
s_qover:	.asciz	"Start over?"
f_gone:		.asciz	"The %d stored measurement%s"
s_qall:		.asciz	"Measure all 7 again?"
s_qo3:		.asciz	"The meter keeps using your last"
s_qo4:		.asciz	"saved calibration until you press"
s_qo5:		.asciz	"Save at the end."
f_pct:		.asciz	"%s is %d %% done and"
s_qp2:		.asciz	"will have to start over."
f_keepn:	.asciz	"%d finished resistor%s stay saved."
s_paused:	.asciz	"Paused"
s_turnoff:	.asciz	"You can turn the meter off."
f_again:	.asciz	"%s will start over."
f_rtitle:	.ascii	"Resistor "
f_of7:		.asciz	"%d of 7"
f_ptitle:	.asciz	"Resistor %d of 7: %s"
s_what:		.asciz	"What kind is yours?"
s_kord:		.asciz	"Ordinary"
s_kord2:	.asciz	"Anything within 10 %"
s_kmeas:	.asciz	"Measured"
s_kmeas2:	.asciz	"On a good meter, exact value known"
s_mval:		.asciz	"Measured value"
s_marked:	.asciz	"Value marked on the resistor"
s_meas1:	.asciz	"What did the good meter read?"
s_meas2:	.asciz	"Type every digit you have."
s_vtol:		.asciz	"Tolerance"
s_point:	.asciz	"."
f_arrows:	.ascii	"\xe2\x96\xb2  %s  "
s_down:		.asciz	"\xe2\x96\xbc"
s_t1:		.asciz	"0.1 %"
s_t2:		.asciz	"0.05 %"
s_t3:		.asciz	"0.02 %"
s_t4:		.asciz	"0.01 %"
f_range:	.asciz	"Must be between %s"
s_g10:		.asciz	"9 and 11 \xce\xa9"
s_g47:		.asciz	"42.3 and 51.7 \xce\xa9"
s_g1k:		.ascii	"0.9 and 1."
s_r1k:		.asciz	"1 k\xce\xa9"
s_g10k:		.asciz	"9 and 11 k\xce\xa9"
s_g120k:	.asciz	"108 and 132 k\xce\xa9"
s_g470k:	.asciz	"423 and 517 k\xce\xa9"
s_g2m2:		.asciz	"1.98 and 2.42 M\xce\xa9"
f_clipin:	.asciz	"Clip in %s"
s_waiting:	.asciz	"Waiting for the resistor"
s_good:		.asciz	"Good, starting by itself"
f_not:		.asciz	"Not %s"
s_handsc:	.asciz	"Hands off the clips"
s_hands:	.ascii	"Hands off until it is "
s_done:		.asciz	"done"
s_finished:	.asciz	"Finished"
s_warm:		.asciz	"Warming up"
f_warm:		.asciz	"%d:%02d, max 5:00"
f_pc:		.asciz	"%d%%"
f_xdone:	.asciz	"%s done"
s_unclip:	.asciz	"Take it out of the clips."
s_drift:	.asciz	"It was still drifting a little."
f_xfail:	.asciz	"%s not kept"
s_again:	.asciz	"Try again measures it once more."
s_work:		.asciz	"Calculating"
f_pass:		.asciz	"Pass %d of 8"
s_wait:		.asciz	"Nothing to do, just wait"
s_saving:	.asciz	"Saving..."
s_wait2:	.asciz	"Please wait"
s_ready:	.asciz	"Ready to save"
s_all7:		.asciz	"All 7 resistors are measured."
f_all7p:	.asciz	"All 7 are measured, %d precise."
s_esave:	.asciz	"Save puts it in use."
s_eexit:	.asciz	"Exit keeps the old one. The 7 stay"
s_eexit2:	.asciz	"stored, so you can save later."
f_cov:		.asciz	"%s: one range has no correction."
f_poor:		.asciz	"%s does not fit well."
s_cov2:		.asciz	"Redo it if you can. Save works too."
s_7stay:	.asciz	"The 7 resistors stay saved."
s_saved:	.asciz	"Saved"
s_sv1:		.asciz	"All 7 resistors are done."
s_sv2:		.asciz	"Last step: calibrate the"
s_sv3:		.asciz	"Kelvin clips again."
s_notsaved:	.asciz	"Not saved"
s_redot:	.asciz	"Redo a resistor"
s_rd1:		.asciz	"Measure again:"
s_rd3:		.asciz	"The old one is kept until the"
s_rd4:		.asciz	"new one is done."
s_rd5:		.asciz	"Starts again from the first one."
s_rall:		.asciz	"All seven (start over)"
s_busy:		.asciz	"The meter is busy"
s_nonew:	.asciz	"No resistor is stored"
s_full:		.asciz	"Storage is full: start over"
s_w3_:		.asciz	"The screen was left"
s_w5_:		.asciz	"The reading was lost"
s_w6_:		.asciz	"No steady range found"
s_w7_:		.asciz	"No resistor found"
s_w8_:		.asciz	"The meter could not store it"
s_w17_:		.asciz	"The resistor or a clip moved"
s_fw11:		.asciz	"No finished resistor"
s_fw12:		.asciz	"Too many unknowns"
s_r10:		.asciz	"10 \xce\xa9"
s_r47:		.asciz	"47 \xce\xa9"
s_r10k:		.asciz	"10 k\xce\xa9"
s_r120k:	.asciz	"120 k\xce\xa9"
s_r470k:	.asciz	"470 k\xce\xa9"
s_r2m2:		.asciz	"2.2 M\xce\xa9"
s_bstart:	.asciz	"Start"
s_bexit:	.asciz	"Exit"
s_bnext:	.asciz	"Next"
s_bskip:	.asciz	"Skip"
s_bdone:	.asciz	"Done"
s_bredo:	.asciz	"Redo"
s_bstop:	.asciz	"Stop"
s_bkeep:	.asciz	"Keep going"
s_bagain:	.asciz	"Try again"
s_bback:	.asciz	"Back"
s_bresume:	.asciz	"Resume"
s_bover:	.asciz	"Start over"
s_bgoback:	.asciz	"Go back"
s_bpause:	.asciz	"Pause"
s_bsave:	.asciz	"Save"
s_bcont:	.asciz	"Continue"
s_blater:	.asciz	"Later"
s_bkeepit:	.asciz	"Keep"
s_still:	.asciz	"Please keep the leads still"
s_moved1:	.asciz	"The leads moved during this run."
s_moved2:	.asciz	"Redo this resistor for best accuracy."

@ texts in the gaps of the vendor's code (link_units.ld)
	.section .rodata.own.au1,"a",%progbits
s_kwire:	.asciz	"Both clips on one bare wire"
	.section .rodata.own.au2,"a",%progbits
s_qs1:		.asciz	"What it measured so far"
	.section .rodata.own.au3,"a",%progbits
s_menu:		.asciz	"Calibration"
s_whole:	.asciz	"Whole meter"
	.section .rodata.own.au4,"a",%progbits
s_tkelv:	.asciz	"Kelvin clips"
s_qpause:	.asciz	"Pause now?"
	.section .rodata.own.au5,"a",%progbits
s_kall:		.asciz	"Both done and saved"
	.section .rodata.own.au6,"a",%progbits
s_keep3:	.asciz	"Hold the tips still"
	.section .rodata.own.au7,"a",%progbits
s_kshort:	.asciz	"Short calibration"
	.section .rodata.own.au8,"a",%progbits
s_nx_fit:	.asciz	"the calculation"
	.section .rodata.own.au9,"a",%progbits
s_qo2:		.asciz	"will be erased."
	.section .rodata.own.auA,"a",%progbits
s_ktight:	.asciz	"Tight tolerance"
	.section .rodata.own.auB,"a",%progbits
s_ktight2:	.asciz	"0.1 % or better"
