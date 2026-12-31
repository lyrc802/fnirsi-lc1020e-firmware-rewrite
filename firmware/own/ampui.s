@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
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
@   LIST the 5 resistors (eng_self.c: their ohms need not be known; the kinds PASK and the values PVAL are not asked
@   any more) -> the Kelvin checklist (AU_FLOW 1; Skip) -> per resistor CLIP: 5 s inside the window, steady (+-10 %; a known
@   value +-5 %) starts amp_start by itself -> RUN (ASKP Pause?) -> DONE, or FAIL why, PAUSED;
@   a paused resistor (au_held) goes on: CLIP at once -> amp_resume -> RUN, or DIFF (it reads different: Try again /
@   Start over);
@   some stored: RESUME (Start over asks: ASKN);
@   all 5 stored: the fit of eng_self.c runs by itself (FIT) -> END (Save / Redo / Exit; a cell left
@   without its 1 kHz term names the resistor) or ENDF why -> SAVING -> SAVED -> Continue: the
@   Kelvin checklist again (AU_FLOW 2), or NOSAVE why.
@   the stray capacitance stepped during a run (amp.s amp_refchk): MOVED (Redo / Keep) in place of DONE.
@   REDO: UP / DOWN choose a resistor (recs.s keeps the old copy until the new one is complete) or
@   "All five" (= Start over: the socket, with Skip, then the resistors).
@ Which resistors are stored is read from the flash (au_count): the end records' part numbers 0..4; an end record
@ without SELF_MARK (the seven resistors of up to 1.02.89) makes the run an old one: nothing counts.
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
	.equ	AU_SEL,		0x10		@ chosen place: the fields (PASK, PVAL, the checklist's steps), then the buttons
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
	.equ	AU_IDX,		0x6C		@ the resistor 0..4 (= its part number)
	.equ	AU_LO,		0x70		@ the window (f32 Ohm)
	.equ	AU_HI,		0x74
	.equ	AU_KV,		0x78		@ a known value (f32 Ohm)
	.equ	AU_L5,		0x7C		@ a ring screen: its other live labels (no CLIP then)
	.equ	AU_L4,		0x80
	.equ	AU_L3,		0x84
	.equ	AU_TCL,		0x84		@ CLIP: the tick it was opened
	.equ	AU_NB,		0x88		@ buttons on the panel
	.equ	AU_SPEC,	0x8C		@ a box spec being filled in (16 bytes)
	.equ	AU_NAME,	0x9C		@ the part's value as text (20 bytes)
	.equ	AU_PG,		0xB0		@ RUN: progress in 1/1000 (never goes back)
	.equ	AU_PSEL,	0xB4		@ byte: END: the Redo choice the screen names (0 none); 0xB5: AUI_SET
	.equ	AU_KIND,	0xB6		@ byte: the leads of the Short / Open: 0 Kelvin clips, 1 probes, 2 socket
	.equ	AU_AGN,		0xB7		@ byte: 1 the resistor starts over by itself (au_over): CLIP waits T_OVER at most
	.equ	AU_RSEL,	0xB8		@ REDO: 0..4 a resistor, RS_KEL, RS_SOCK, RS_ALL
	.equ	AU_PCT,		0xBC		@ the percent the ring shows (-1: not drawn yet)
	.equ	AU_TAB,		0xC0		@ byte: MENU's choice 0 Kelvin clips, 1 Probes, 2 Socket, 3 Whole meter
	.equ	AU_FLOW,	0xC1		@ byte: the Short / Open 0 alone, 1 in the whole-meter run, 2 its Redo
	.equ	AU_KSTEP,	0xC2		@ byte: its step 0 short, 1 open
	.equ	AU_KDONE,	0xC3		@ byte: bit i: step i done on this visit; bit 2: both from before
	.equ	AU_END,		AUI_SIG + 4
	.if	AU_END > AUI_SIZE
	.error	"ampui.s: the state does not fit AUI_SIZE"
	.endif

@ ---- modes (the order of au_modes) ----
	.equ	M_OFF,		0
	.equ	M_MENU,		1
	.equ	M_LIST,		2
	.equ	M_KCHK,		3		@ the checklist: Short, Open, Done / Exit
	.equ	M_KCHKN,	4		@   in the run: Next for Done
	.equ	M_KRUN,		5
	.equ	M_KASK,		6
	.equ	M_KFAIL,	7
	.equ	M_RESUME,	8
	.equ	M_ASKN,		9
	.equ	M_PASK,		10
	.equ	M_PVAL,		11
	.equ	M_CLIP,		12
	.equ	M_RUN,		13
	.equ	M_ASKP,		14
	.equ	M_PAUSED,	15
	.equ	M_DONE,		16
	.equ	M_FAIL,		17
	.equ	M_FIT,		18
	.equ	M_SAVING,	19
	.equ	M_END,		20
	.equ	M_ENDF,		21
	.equ	M_SAVED,	22
	.equ	M_NOSAVE,	23
	.equ	M_REDO,		24
	.equ	M_MOVED,	25		@ DONE, but the leads moved: Redo / Keep
	.equ	M_LEADS,	26		@ before the Kelvin checklist: twist the leads (Next / Exit)
	.equ	M_SPIC,		27		@ the socket's step: its picture (Start / Exit)
	.equ	M_SPICS,	28		@   Short and Open stored: Start / Skip / Exit
	.equ	M_RESUMN,	29		@ RESUME with no resistor stored: Resume / Exit
	.equ	M_DIFF,		30		@ after a pause the resistor reads different: Try again / Start over / Exit
	.equ	MT_SIZE,	20		@ mode table entry
	.equ	A_EXIT,		0		@ button actions (.Lpr_tab)
	.equ	A_MENU,		1
	.equ	A_START,	2
	.equ	A_KSTART,	3
	.equ	A_KASK,		4
	.equ	A_KKEEP,	5
	.equ	A_KSTOP,	6
	.equ	A_KDONE,	7
	.equ	A_KBACK,	8
	.equ	A_NEWQ,		9
	.equ	A_NEW,		10
	.equ	A_NEXT,		11
	.equ	A_AGAIN,	12
	.equ	A_VAL,		13
	.equ	A_PBACK,	14
	.equ	A_SAVE,		15
	.equ	A_FIT,		16
	.equ	A_REDO,		17
	.equ	A_RMENU,	18
	.equ	A_RESUME,	19
	.equ	A_HALT,		20		@ the sweep / the fit stops
	.equ	A_ASKP,		21
	.equ	A_KEEP,		22
	.equ	A_PAUSED,	23
	.equ	A_BACK,		24		@ long OK in the Short / Open screens: one screen back
	.equ	A_RESV,		25		@ RESUME, or MENU when nothing is stored
	.equ	A_PVB,		26		@ CLIP: back to the value or the kind
	.equ	A_FRESH,	27		@ DIFF: the paused run is given up
	.equ	GO_OPEN,	1		@ MENU over the settings screen
	.equ	GO_EXIT,	2		@ the settings screen again
	.equ	GO_MENU,	3
	.equ	GO_KEL,		4		@ the checklist
	.equ	GO_WHOLE,	5		@ Whole meter: its first step, or what is stored
	.equ	GO_AMP,		6		@ the resistors, on the measuring screen
	.equ	GO_HOME,	7		@ the power key: the measuring screen, whatever is open
	.equ	GO_USB,		8		@ the leads' Short / Open asked for over USB (au_usb): Start on their screen
	.equ	T_TEXT,		400		@ ms between live texts
	.equ	T_CLIP,		250		@ ms between CLIP checks
	.equ	T_OVER,		60000		@ ms CLIP waits for the start after au_over
	.equ	N_STEADY,	5		@ s in the window before the start (pushing the leads in makes
						@   and breaks contact; a jump of 0.2 % starts over: ne_calm)
	.equ	SELF_MARK,	0x51		@ amp.s: byte 0 of an end record
	.equ	NREQ,		5		@ required resistors (req_win)
	.equ	REQ_ALL,	(1 << NREQ) - 1
	.equ	NREQ_LINK,	NREQ		@ from this one: link parts (KO_LINK: own 1 kHz phase)
	.equ	RS_KEL,		NREQ		@ REDO: the choices after the resistors
	.equ	RS_SOCK,	NREQ + 1
	.equ	RS_ALL,		NREQ + 2
	.equ	NRSEL,		NREQ + 3
	.equ	NTABS,		4		@ MENU's choices, the last one the whole meter
	.equ	NDIG,		6		@ PVAL digits
	.equ	NTOL,		4		@ PVAL tolerances (tol_names)
	.equ	NKIND,		3		@ PASK rows
	.equ	RING_W,		116		@ the ring's picture: pixels a side (even)
	.equ	RING_O,		116		@ ring_draw: no pixel beyond, in half pixels from the center
	.equ	RING_I,		88
	.equ	RING_SIZE,	64 + RING_W * RING_W / 2
	.if	RING_SIZE > RING_ROOM
	.error	"ampui.s: the ring does not fit RING_RAM"
	.endif
	.equ	ITEM_CAL,	5		@ the menu item (lang.s), the vendor's calibration dialog
	.equ	ST_LEADS,	3		@ ne_clip_has: Short and Open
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
	.equ	AM_RES,		0x1F8		@ not 0: going on after a pause, not yet found the same
	.equ	AM_PZR,		0x200		@ not 0: the first reference is read: a pause keeps the place
	.equ	AM_KNOWN,	0x1CC
	.equ	AM_KOPT,	0x1E4
	.equ	KO_LINK,	16
	.equ	AS_SETTLE,	1
	.equ	AS_AUTO,	2
	.equ	AS_DC,		4		@ amp.s: the DC wait after an offset change
	.equ	AW_DONE,	1
	.equ	AW_KEY,		2
	.equ	AW_LEFT,	3
	.equ	AW_CLIPS,	33		@ eng_clips.c: 33 done, 34 no reading, 35 too large (no Short / no Open)
	.equ	AW_FULL,	9
	.equ	AW_MOVED,	17
	.equ	AW_DIFF,	18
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
	.equ	FL_OVER,	0x10000		@ AM_FL (above what the end record takes): this run was started over by itself

	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	FONT_L,		d_0802f0d8	@ 22 px
@ au_put: x | CEN | a color, y | BIG
	.equ	CEN,		0x8000
	.equ	MUTED,		0x1000
	.equ	ORANGE,		0x2000
	.equ	GREEN,		0x3000
	.equ	BLUE,		0x4000
	.equ	RED,		0x6000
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
@   1 = not ours, the vendor's dialog: factory mode (its reference sweeps).
@ au_holds - r0 = 1 while a sweep or fit runs behind the screen: a key does not end it (ctl.s).
@ ----------------------------------------------------------------------------
	.global	au_open
	.thumb_func
	.type	au_open, %function
au_open:
	movs	r2, #GO_OPEN
	ldr	r0, =V_FACTORY
	ldr	r0, [r0]
	cmp	r0, #2
	beq	1f
	ldr	r1, =OWN_AUI
	str	r2, [r1, #AU_GO]
	movs	r0, #0
	bx	lr
1:	movs	r0, #1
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
@ The calibration of a set of leads over USB (eng_usb.c, C_ENG 14; the meter's own one, started from the computer).
@ au_usb - r0 = the leads (0 Kelvin clips, 1 probes, 2 socket), r1 = 0 their Short, 1 their Open: Start on their screen, at the
@   next au_step; r1 = 2: what runs stops and the screens close, as with the power key. -> r0 = S_OK, or why not now: S_BUSY,
@   S_SAFETY (gc_busy); S_NOT_NOW also while saves are held, in factory mode, with a dialog of the settings open and within the whole-meter run.
@ au_look -> r0 = byte 0: 0 no such screen open, 1 it measures or is about to, 2 its screen waits, 3 it failed; byte 1 the leads,
@   byte 2 the step 0 Short, 1 Open; byte 3 with 3 why: AM_WHY, 0xFF = it could not start. Changes r1..r3.
@ ----------------------------------------------------------------------------
	.equ	MODES_LEADS,	1 << M_KCHK | 1 << M_KFAIL | 1 << M_LEADS | 1 << M_SPIC
	.global	au_usb
	.thumb_func
	.type	au_usb, %function
au_usb:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r6, r1
	cmp	r1, #2
	beq	.Lus_leave
	movs	r0, #0
	bl	gc_busy
	cbnz	r0, .Lus_ret
	ldr	r1, =own_save_flags
	ldrb	r1, [r1]
	tst	r1, #SF_HELD | SF_RESTART
	bne	.Lus_not
	ldr	r1, [r4, #AU_GO]
	cbnz	r1, .Lus_busy		@ a screen is about to change
	ldr	r1, =V_FACTORY
	ldr	r1, [r1]
	cmp	r1, #2
	beq	.Lus_not
	ldr	r2, [r4, #AU_MODE]
	movs	r3, #0			@ r3 = what is done on this visit
	cbz	r2, .Lus_closed
	cmp	r2, #M_MENU
	beq	.Lus_go
	ldr	r1, =MODES_LEADS
	lsrs	r1, r1, r2
	lsls	r1, r1, #31
	beq	.Lus_not
	ldrb	r1, [r4, #AU_FLOW]
	cbnz	r1, .Lus_not		@ the whole-meter run
	ldrb	r1, [r4, #AU_KIND]
	cmp	r1, r5
	it	eq
	ldrbeq	r3, [r4, #AU_KDONE]
	b	.Lus_go
.Lus_closed:
	ldr	r1, =V_SCREEN
	ldr	r1, [r1]
	cmp	r1, #3
	bne	.Lus_go
	ldr	r1, =V_DIALOG
	ldr	r1, [r1]
	cbnz	r1, .Lus_not
.Lus_go:
	strb	r5, [r4, #AU_KIND]
	strb	r6, [r4, #AU_KSTEP]
	strb	r3, [r4, #AU_KDONE]
	movs	r0, #0
	strb	r0, [r4, #AU_FLOW]
	movs	r0, #GO_USB
.Lus_set:
	str	r0, [r4, #AU_GO]
	bl	gc_key			@ as with any key: what is held is let go, what runs stops
	movs	r0, #S_OK
.Lus_ret:
	pop	{r4, r5, r6, pc}
.Lus_leave:
	ldr	r2, [r4, #AU_MODE]
	ldr	r1, [r4, #AU_GO]
	movs	r0, #S_OK
	orrs	r1, r1, r2
	beq	.Lus_ret		@ nothing is open
	cmp	r2, #M_SAVING
	beq	.Lus_busy
	movs	r0, #GO_HOME
	b	.Lus_set
.Lus_busy:
	movs	r0, #S_BUSY
	pop	{r4, r5, r6, pc}
.Lus_not:
	movs	r0, #S_NOT_NOW
	pop	{r4, r5, r6, pc}

	.global	au_look
	.thumb_func
	.type	au_look, %function
au_look:
	ldr	r3, =OWN_AUI
	ldr	r1, [r3, #AU_GO]
	ldr	r2, [r3, #AU_MODE]
	movs	r0, #1
	cmp	r1, #GO_USB
	it	ne
	cmpne	r2, #M_KRUN
	it	ne
	cmpne	r2, #M_KASK
	beq	2f
	cmp	r2, #M_KFAIL
	beq	1f
	ldr	r1, =MODES_LEADS
	lsrs	r1, r1, r2
	and	r0, r1, #1
	lsls	r0, r0, #1
	b	2f
1:	ldr	r0, [r3, #AU_RES]
	cmp	r0, #0
	ite	ne
	movne	r0, #0xFF
	ldreq	r0, =OWN_AMP
	it	eq
	ldreq	r0, [r0, #AM_WHY]
	lsls	r0, r0, #24
	orr	r0, r0, #3
2:	ldrb	r1, [r3, #AU_KIND]
	orr	r0, r0, r1, lsl #8
	ldrb	r1, [r3, #AU_KSTEP]
	orr	r0, r0, r1, lsl #16
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ au_key - the key event in the slot (view.s own_vw_key) -> r0 = 1 ours (consumed there), 0 not. The power key, short,
@   is Home everywhere: from any of our screens, the settings and the checker to the measuring screen;
@   ctl.s key_step has stopped a sweep then, its place kept as after Pause. Not while the fit is saved.
@ ----------------------------------------------------------------------------
	.global	au_key
	.thumb_func
	.type	au_key, %function
au_key:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	ldr	r7, [r4, #AU_MODE]	@ r7 = mode
	ldr	r0, =V_KEY_CODE
	ldrh	r5, [r0]		@ r5 = code
	ldrh	r6, [r0, #2]		@ r6 = mask
	tst	r6, #KEY_POWER
	bne	.Lky_power
	ldr	r1, [r4, #AU_GO]
	orrs	r0, r7, r1
	beq	.Lky_no			@ the screen is closed
	cmp	r5, #KEY_CODE_REL
	bne	1f
	ldr	r0, =V_KEY_BUSY		@ released: the next long press counts again
	movs	r2, #0
	strh	r2, [r0]
	b	.Lky_yes
1:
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
	ldr	r2, =V_KEY_BUSY		@ long OK, once per press: one screen back (au_modes' last
	ldrh	r3, [r2]		@   action)
	cmp	r3, #0
	bne	.Lky_yes
	movs	r3, #1
	strh	r3, [r2]
	movs	r0, #3
	bl	au_act
	b	.Lky_yes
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
	cbz	r6, 2f			@ MENU: 0 the calibrations (OK opens the marked one), 1 Exit
	adds	r0, r5, #1		@ UP / DOWN
	lsrs	r0, r0, #1
	str	r0, [r4, #AU_SEL]
	b	.Lky_show
2:	ldr	r0, [r4, #AU_SEL]
	cmp	r0, #0
	bne	.Lky_yes
	ldrb	r0, [r4, #AU_TAB]
	movs	r2, #NTABS
	bl	au_wrap
	strb	r0, [r4, #AU_TAB]
	b	.Lky_show
4:	cbz	r6, .Lky_sel
	cmp	r7, #M_REDO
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
.Lky_power:
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lky_no			@ held: off, the meter's own path
	cmp	r7, #M_SAVING
	beq	.Lky_no
	cbnz	r7, 1f
	bl	cal_busy		@ (the sweep of the factory mode)
	cbnz	r0, .Lky_no
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #2
	blo	.Lky_no			@ home already: an open window closes (view.s)
1:	movs	r0, #GO_HOME
	str	r0, [r4, #AU_GO]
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

@ au_nsel - r0 = the places the arrows move over (fields + buttons), r1 = the fields (PASK's rows; the checklist's steps;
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
	subs	r0, r2, #M_KCHK
	cmp	r0, #M_KCHKN - M_KCHK
	it	ls
	movls	r1, #2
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
@ au_act - r0 = 0..3: that action of the mode (au_modes).
	.thumb_func
	.type	au_press, %function
au_press:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_nsel
	ldr	r0, [r4, #AU_SEL]
	subs	r0, r0, r1		@ the button
	bpl	1f
	ldr	r1, [r4, #AU_MODE]
	cmp	r1, #M_PASK
	beq	.Lpr_kind
	movs	r0, #0			@ PVAL: Next
	cmp	r1, #M_PVAL
	beq	1f
	movs	r0, #1			@ MENU: its second action opens the marked calibration
	cmp	r1, #M_MENU
	bne	.Lpr_kstep
1:	pop	{r4, lr}
	.thumb_func
	.type	au_act, %function
au_act:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldr	r1, [r4, #AU_MODE]
	subs	r1, r1, #1
	movs	r2, #MT_SIZE
	ldr	r3, =au_modes
	mla	r3, r1, r2, r3
	add	r3, r3, r0
	ldrb	r0, [r3, #16]
	tbh	[pc, r0, lsl #1]
.Lpr_tab:
	.hword	(.Lpr_exit - .Lpr_tab) / 2, (.Lpr_menu - .Lpr_tab) / 2, (.Lpr_start - .Lpr_tab) / 2
	.hword	(.Lpr_kstart - .Lpr_tab) / 2, (.Lpr_kask - .Lpr_tab) / 2
	.hword	(.Lpr_kkeep - .Lpr_tab) / 2, (.Lpr_kstop - .Lpr_tab) / 2, (.Lpr_kdone - .Lpr_tab) / 2
	.hword	(.Lpr_kback - .Lpr_tab) / 2, (.Lpr_newq - .Lpr_tab) / 2, (.Lpr_new - .Lpr_tab) / 2
	.hword	(.Lpr_next - .Lpr_tab) / 2, (.Lpr_again - .Lpr_tab) / 2
	.hword	(.Lpr_val - .Lpr_tab) / 2, (.Lpr_pback - .Lpr_tab) / 2, (.Lpr_save - .Lpr_tab) / 2
	.hword	(.Lpr_fit - .Lpr_tab) / 2, (.Lpr_redo - .Lpr_tab) / 2, (.Lpr_rmenu - .Lpr_tab) / 2
	.hword	(.Lpr_resume - .Lpr_tab) / 2, (.Lpr_halt - .Lpr_tab) / 2, (.Lpr_askp - .Lpr_tab) / 2
	.hword	(.Lpr_keep - .Lpr_tab) / 2, (.Lpr_paused - .Lpr_tab) / 2, (.Lpr_back - .Lpr_tab) / 2
	.hword	(.Lpr_resv - .Lpr_tab) / 2, (.Lpr_pvb - .Lpr_tab) / 2, (.Lpr_fresh - .Lpr_tab) / 2
.Lpr_start:				@ MENU: the calibration chosen
	ldrb	r0, [r4, #AU_TAB]
	cmp	r0, #NTABS - 1
	bne	2f
.Lpr_whole:
	movs	r0, #GO_WHOLE
	b	.Lpr_go
2:	movs	r1, #0
	b	.Lpr_leads
.Lpr_leads:				@ r0 = the leads, r1 = AU_FLOW
	strb	r0, [r4, #AU_KIND]
	strb	r1, [r4, #AU_FLOW]
.Lpr_kel:
	movs	r0, #GO_KEL
	b	.Lpr_go
.Lpr_kdone:				@ Done / Next / Skip: the menu; in the run after the clips the
	ldrb	r0, [r4, #AU_KIND]	@   socket, then the resistors. One missing: that one is chosen
	bl	ne_clip_has
	cmp	r0, #ST_LEADS
	beq	1f
	and	r1, r0, #1
	ldr	r0, [r4, #AU_MODE]
	pop	{r4, lr}
	b	au_modes_at
1:	ldrb	r1, [r4, #AU_FLOW]
	movs	r0, #GO_MENU
	cbz	r1, .Lpr_go
	movs	r0, #GO_AMP
	cmp	r1, #1
	bne	.Lpr_go
	bl	au_begun
	ldrb	r2, [r4, #AU_KIND]
	movs	r0, #GO_AMP
	cmp	r2, #2
	beq	.Lpr_go
	movs	r0, #2
	movs	r1, #1
	b	.Lpr_leads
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
.Lpr_kstop:				@ ends at the engine's next step; au_step then shows the
	pop	{r4, lr}		@   checklist
	b	gc_key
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
.Lpr_kstep:				@ the checklist's step chosen; the socket: its picture first
	ldr	r0, [r4, #AU_SEL]
	strb	r0, [r4, #AU_KSTEP]
	ldrb	r0, [r4, #AU_KIND]
	cmp	r0, #2
	bne	.Lpr_kstart
	movs	r0, #M_SPIC
	b	.Lpr_mode
.Lpr_resv:
	bl	au_has
	cmp	r0, #0
	beq	.Lpr_menu
	pop	{r4, lr}
	b	au_welcome
.Lpr_pvb:
	bl	au_held
	cmp	r0, #0
	bne	.Lpr_paused
	ldr	r0, [r4, #AU_PK]
	cmp	r0, #0
	ite	eq
	moveq	r0, #M_PASK
	movne	r0, #M_PVAL
	b	.Lpr_mode
.Lpr_back:				@ one screen back from LEADS, the checklist, the socket's pictures
	ldr	r2, [r4, #AU_MODE]
	ldrb	r1, [r4, #AU_KIND]
	ldrb	r3, [r4, #AU_FLOW]
	cmp	r1, #1
	beq	.Lpr_menu
	bhi	2f
	movs	r0, #M_LEADS
	cmp	r2, #M_LEADS
	bne	.Lpr_mode
1:	cmp	r3, #1			@ the first screen of the clips / the socket alone
	blo	.Lpr_menu
	beq	.Lpr_resv
	movs	r0, #M_REDO
	b	.Lpr_mode
2:	cbnz	r3, 5f
	cmp	r2, #M_SPIC		@ the socket alone: a picture -> the checklist -> the menu
	beq	.Lpr_kback
	b	.Lpr_menu
5:	cmp	r2, #M_SPIC		@ the socket in the run: both done -> Open -> Short -> what was before
	it	lo
	movlo	r0, #1
	blo	3f
	ldrb	r0, [r4, #AU_KSTEP]
	cbz	r0, 4f
	movs	r0, #0
3:	strb	r0, [r4, #AU_KSTEP]
	movs	r0, #M_SPIC
	b	.Lpr_mode
4:	cmp	r3, #1
	bne	1b
	ldr	r1, [r4, #AU_NEW]	@ Start over: it is off again, nothing was erased
	cmp	r1, #0
	bne	.Lpr_whole
	strb	r0, [r4, #AU_KIND]	@ in the run: the clips' checklist, both done
	movs	r1, #ST_LEADS
	strb	r1, [r4, #AU_KDONE]
	movs	r1, #1
	strb	r1, [r4, #AUI_SET]
	b	.Lpr_kback
.Lpr_askp:
	movs	r0, #M_ASKP
	b	.Lpr_mode
.Lpr_keep:
	movs	r0, #M_RUN
	b	.Lpr_mode
.Lpr_paused:
	movs	r0, #M_PAUSED
	b	.Lpr_mode
.Lpr_new:				@ Start over: erased when the first resistor starts; the socket
	movs	r1, #1			@   first (Skip: what is stored of it stays), then the resistors
	str	r1, [r4, #AU_NEW]
	bl	au_cnt0
	movs	r0, #2
	movs	r1, #1
	b	.Lpr_leads
.Lpr_next:
	pop	{r4, lr}
	b	au_next
.Lpr_again:
	pop	{r4, lr}
	b	au_clip
.Lpr_redo:				@ REDO: all five = Start over, the clips' or the socket's Short /
	ldr	r0, [r4, #AU_RSEL]	@   Open, else that resistor (its stored part is replaced when the
	cmp	r0, #RS_ALL		@   new one is finished)
	beq	.Lpr_newq
	subs	r1, r0, #RS_KEL
	itt	pl
	lslpl	r0, r1, #1		@ 0 clips, 2 socket
	movpl	r1, #2
	bpl	.Lpr_leads
	str	r0, [r4, #AU_IDX]
.Lpr_pback:
	pop	{r4, lr}
	b	au_ask
.Lpr_fresh:
	bl	au_held
	cmp	r0, #0
	beq	.Lpr_pback
	bl	pool_unhold
	b	.Lpr_pback
.Lpr_rmenu:				@ the choice the end screen named, else the first
	ldrb	r0, [r4, #AU_PSEL]
	str	r0, [r4, #AU_RSEL]
	movs	r0, #M_REDO
	b	.Lpr_mode
.Lpr_resume:
	pop	{r4, lr}
	b	au_resume
.Lpr_halt:				@ the sweep (then PAUSED) or the fit (ENDF) ends at its next
	pop	{r4, lr}		@   step
	b	gc_key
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
	cmp	r0, #0
	beq	.Lst_mode
	cmp	r0, #GO_HOME
	beq	.Lst_home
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
	cmp	r0, #GO_USB
	beq	.Lst_usb
	movs	r0, #0
	strb	r0, [r4, #AUI_SET]	@ the leads of the setting again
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
.Lst_home:
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]
	cmp	r0, #0
	bne	.Lst_out		@ a sweep or the fit ends at its next step
	str	r0, [r4, #AU_GO]
	bl	au_close
	bl	amp_restore		@ what CLIP set (nothing without a recording)
	movs	r0, #1
	pop	{r4, lr}
	b.w	ds_screen
.Lst_kel:
	pop	{r4, lr}
	b	ck_open
.Lst_usb:
	bl	au_scr1
	ldrb	r0, [r4, #AU_KIND]
	adds	r0, r0, #1
	strb	r0, [r4, #AUI_SET]
	pop	{r4, lr}
	b	ck_start
.Lst_whole:
	movs	r0, #0
	str	r0, [r4, #AU_NEW]
	bl	au_count
	pop	{r4, lr}
	b	au_welcome
.Lst_amp:				@ the resistors, in the socket
	bl	au_scr1
	ldr	r0, [r4, #AU_NEW]
	cbnz	r0, 1f
	bl	au_count
1:	pop	{r4, lr}
	b	au_next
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
	cmp	r1, #0
	bne	.Lst_live
	cmp	r0, #M_FIT		@ ended: the resistor's result / the fit's / the save's
	blo	2f
	bne	3f
	pop	{r4, lr}
	b	au_end
3:	movs	r0, #M_NOSAVE
	cmp	r2, #AW_FITOK
	bne	.Lst_to
	movs	r0, #0			@ the run is over
	bl	au_begun
	movs	r0, #M_SAVED
	b	.Lst_to
2:	bl	au_count		@ what is stored now
	ldr	r0, =OWN_AMP
	ldr	r1, [r0, #AM_WHY]
	movs	r0, #M_PAUSED
	cmp	r1, #AW_LEFT
	it	ne
	cmpne	r1, #AW_KEY
	bne	4f
	ldr	r1, [r4, #AU_DONE]	@ (a redo with all 5 stored: back to its choice)
	cmp	r1, #REQ_ALL
	it	eq
	moveq	r0, #M_REDO
	b	.Lst_to
4:	movs	r0, #M_DIFF
	cmp	r1, #AW_DIFF
	beq	.Lst_to
	cmp	r1, #AW_DONE
	beq	5f
	pop	{r4, lr}
	cmp	r1, #AW_MOVED		@ the reading wandered: the whole resistor again, once
	bne	au_lost
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_FL]
	tst	r0, #FL_OVER
	beq	au_over
	b	au_lost
5:	bl	au_signal
	movs	r0, #0			@ (PAUSED after it: nothing of it starts over)
	str	r0, [r4, #AU_PG]
	ldr	r0, =OWN_AMP
	ldr	r1, [r0, #AM_FL]
	movs	r0, #M_MOVED
	tst	r1, #FL_LEADS
	bne	.Lst_to
	movs	r0, #M_DONE
	ldr	r1, [r4, #AU_DONE]
	cmp	r1, #REQ_ALL
	bne	.Lst_to
	pop	{r4, lr}		@ all 5 stored: the fit runs by itself
	b	au_fit
.Lst_krun:
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_ST]
	cbnz	r1, .Lst_live		@ the Short / Open, then the meter's own correction from it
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

@ au_scr1 - the measuring screen behind the panel: the engine measures the Short / Open and the
@   resistors only there.
	.thumb_func
	.type	au_scr1, %function
au_scr1:
	ldr	r0, =V_SCREEN
	ldr	r1, [r0]
	movs	r0, #1
	cmp	r1, #1
	it	eq
	bxeq	lr
	b.w	ds_screen

@ ----------------------------------------------------------------------------
@ The Short and Open of eng_clips.c behind our screens (AU_KIND the leads, AU_FLOW).
@ ck_open - its first screen: LEADS for the Kelvin clips, else ck_list; in the run with what is
@   stored of them marked: only the Short -> the Open is next.
@ ck_list - the checklist, on the step to do, with both done on Done / Next (the socket in the run, until then: the step's picture).
@ ck_start - the measuring of step AU_KSTEP -> KRUN, refused -> KFAIL. The leads calibrated alone are
@   the ones in use from then on. ck_ended - it is over: stored -> the next step; stopped; KFAIL.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	ck_open, %function
ck_open:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	bl	au_scr1
	ldrb	r5, [r4, #AU_KIND]
	adds	r0, r5, #1
	strb	r0, [r4, #AUI_SET]
	movs	r6, #0
	ldrb	r0, [r4, #AU_FLOW]
	cmp	r0, #1
	bne	1f
	mov	r0, r5
	bl	ne_clip_has
	mov	r6, r0
	cmp	r6, #ST_LEADS
	it	eq
	moveq	r6, #ST_LEADS | 4
1:	strb	r6, [r4, #AU_KDONE]
	cmp	r6, #1
	ite	eq
	moveq	r0, #1
	movne	r0, #0
	strb	r0, [r4, #AU_KSTEP]
	mov	r1, r5
	pop	{r4, r5, r6, lr}
	cbnz	r1, ck_list
	movs	r0, #M_LEADS
	b	au_mode
	.thumb_func
	.type	ck_list, %function
ck_list:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	ldrb	r2, [r4, #AU_KDONE]
	ldrb	r5, [r4, #AU_FLOW]
	ldrb	r0, [r4, #AU_KIND]
	cmp	r2, #ST_LEADS
	beq	1f
	cmp	r0, #2
	bne	1f
	cmp	r5, #0			@ the socket alone: the choice between Short and Open first, as for the clips
	bne	2f
1:	ldrb	r1, [r4, #AU_KSTEP]	@ the step to do, with both done the button
	cmp	r2, #ST_LEADS
	it	eq
	moveq	r1, #2
	cmp	r5, #0
	ite	eq
	moveq	r0, #M_KCHK
	movne	r0, #M_KCHKN
	pop	{r4, r5, r6, lr}
	b	au_modes_at
2:	movs	r6, #M_SPIC
	cmp	r5, #1
	bne	3f
	bl	ne_clip_has
	cmp	r0, #ST_LEADS
	it	eq
	addeq	r6, r6, #1		@ M_SPICS: Skip
3:	mov	r0, r6
	pop	{r4, r5, r6, lr}
	b	au_mode

	.thumb_func
	.type	ck_start, %function
ck_start:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	ldrb	r0, [r4, #AU_FLOW]
	cbnz	r0, 1f
	ldrb	r0, [r4, #AU_KIND]
	bl	own_probes_set
1:	ldrb	r0, [r4, #AU_FLOW]
	cmp	r0, #1
	it	eq
	bleq	au_begun		@ the run has begun
	ldrb	r0, [r4, #AU_KDONE]
	cmp	r0, #ST_LEADS
	itt	hi
	movhi	r0, #0			@ both from before: now anew
	strbhi	r0, [r4, #AU_KDONE]
	movs	r0, #0
	str	r0, [r4, #AU_RES]
	ldrb	r0, [r4, #AU_KSTEP]
	adds	r0, r0, #2		@ + 2: kept
	bl	ne_clip_begin
	cmp	r0, #0
	ittt	eq
	moveq	r1, #1
	streq	r1, [r4, #AU_RES]
	moveq	r0, #M_KFAIL
	it	ne
	movne	r0, #M_KRUN
	pop	{r4, lr}
	b	au_mode

	.thumb_func
	.type	ck_ended, %function
ck_ended:
	push	{r4, lr}
	sub	sp, #24
	ldr	r4, =OWN_AUI
	mov	r0, sp
	bl	ne_clip_now
	add	sp, #24
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_KEY
	beq	2f			@ stopped
	cbnz	r0, 1f
	movs	r0, #M_KFAIL
	pop	{r4, lr}
	b	au_mode
1:	ldrb	r1, [r4, #AU_KSTEP]
	movs	r0, #1
	lsls	r0, r0, r1
	ldrb	r2, [r4, #AU_KDONE]
	orrs	r2, r2, r0
	strb	r2, [r4, #AU_KDONE]
	cmp	r2, #ST_LEADS
	itt	ne
	eorne	r1, r1, #1		@ the other step is next
	strbne	r1, [r4, #AU_KSTEP]
	bl	au_signal
2:	pop	{r4, lr}
	b	ck_list

@ au_signal - a resistor, short or open is done: three beeps with the light green, red,
@   green, then green until the next one measures or the screen is left (cmp.s own_cmp_step).
	.thumb_func
	.type	au_signal, %function
au_signal:
	ldr	r1, =OWN_AUI
	movs	r0, #1
	str	r0, [r1, #AUI_SIG]
	movs	r0, #3
	b.w	own_beep

@ au_lost - a resistor is not kept: FAIL; one long beep, the light red as long as au_signal's is green.
	.thumb_func
	.type	au_lost, %function
au_lost:
	push	{r3, lr}
	ldr	r1, =OWN_AUI
	movs	r0, #2
	str	r0, [r1, #AUI_SIG]
	movs	r0, #1
	movw	r1, #1000
	bl	own_beep_ms
	movs	r0, #M_FAIL
	pop	{r3, lr}
	b	au_mode

@ au_have -> r0 = what of the run is stored: bit 0 the Kelvin clips' Short and Open, bit 1 the socket's.
	.thumb_func
	.type	au_have, %function
au_have:
	push	{r4, lr}
	movs	r0, #0
	bl	ne_clip_has
	cmp	r0, #ST_LEADS
	ite	eq
	moveq	r4, #1
	movne	r4, #0
	movs	r0, #2
	bl	ne_clip_has
	cmp	r0, #ST_LEADS
	it	eq
	orreq	r4, r4, #2
	mov	r0, r4
	pop	{r4, pc}

@ au_begun - r0 = 1 the whole-meter run has begun, 0 it is over (V_SBEEP SB_WHOLE, saved): what is stored of the
@   leads belongs to it or not.
	.thumb_func
	.type	au_begun, %function
au_begun:
	ldr	r2, =V_SBEEP
	ldr	r1, [r2]
	bic	r3, r1, #SB_WHOLE
	cmp	r0, #0
	it	ne
	orrne	r3, r3, #SB_WHOLE
	cmp	r3, r1
	it	eq
	bxeq	lr
	str	r3, [r2]
	b.w	own_save

@ au_welcome - the run: with nothing stored of it (au_has) the clips, else RESUME, or with everything there the end.
@ au_resume - (REDO's Back) RESUME while something is missing, else END for a fit still in RAM
@   (AW_FITRDY / AW_FITCOV), or the fit runs. au_next - the next step: the first thing missing (the Kelvin
@   clips, the socket, the resistors in their order: PASK, right after the socket LIST), else as au_resume.
@ au_leads - r0 = 0: the clips, 2: the socket, as a step of the run.
	.thumb_func
	.type	au_welcome, %function
au_welcome:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_scr1
	movs	r0, #3
	strb	r0, [r4, #AUI_SET]
	bl	au_has
	cmp	r0, #0
	pop	{r4, lr}
	bne	au_resume
	.thumb_func
	.type	au_leads, %function
au_leads:
	ldr	r1, =OWN_AUI
	strb	r0, [r1, #AU_KIND]
	movs	r0, #1
	strb	r0, [r1, #AU_FLOW]
	b	ck_open

@ au_has -> r0 = not 0: something of the run is stored (the clips or the socket count from its start on, SB_WHOLE).
	.thumb_func
	.type	au_has, %function
au_has:
	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_DONE]
	cmp	r0, #0
	it	ne
	bxne	lr
	ldr	r1, =V_SBEEP
	ldr	r1, [r1]
	tst	r1, #SB_WHOLE
	bne	au_have
	bx	lr

	.thumb_func
	.type	au_resume, %function
au_resume:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_have
	ldr	r1, [r4, #AU_DONE]
	pop	{r4, lr}
	cmp	r0, #3
	it	eq
	cmpeq	r1, #REQ_ALL
	beq	1f
	movs	r0, #M_RESUME
	cmp	r1, #0
	it	eq
	moveq	r0, #M_RESUMN
	b	au_mode
1:	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_WHY]
	cmp	r1, #AW_FITRDY
	beq	au_end
	cmp	r1, #AW_FITCOV
	beq	au_end
	b	au_fit

	.thumb_func
	.type	au_next, %function
au_next:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	movs	r0, #3
	strb	r0, [r4, #AUI_SET]	@ the resistors are read in the socket
	bl	au_have
	mvns	r1, r0
	lsls	r1, r1, #30
	beq	2f
	lsls	r0, r0, #31		@ the clips are there: the socket
	ite	mi
	movmi	r0, #2
	movpl	r0, #0
	pop	{r4, lr}
	b	au_leads
2:	ldr	r0, [r4, #AU_DONE]
	mvns	r0, r0
	ands	r0, r0, #REQ_ALL
	beq	3f
	rbit	r0, r0
	clz	r0, r0			@ the first one missing
	str	r0, [r4, #AU_IDX]
	ldr	r1, [r4, #AU_DONE]
	ldr	r0, [r4, #AU_MODE]	@ straight from the socket: the list of them, not when coming back
	pop	{r4, lr}
	cbnz	r1, au_ask
	cmp	r0, #M_KCHKN
	it	ne
	cmpne	r0, #M_SPICS
	itt	eq
	moveq	r0, #M_LIST
	beq	au_mode
@ au_ask - resistor AU_IDX: CLIP (a paused one goes on).
	.thumb_func
	.type	au_ask, %function
au_ask:
	push	{r3, lr}
	bl	au_held
	cmp	r0, #0
	pop	{r3, lr}
	bne	au_clip
	ldr	r1, =OWN_AUI
	movs	r0, #0
	str	r0, [r1, #AU_PK]	@ an ordinary one
	str	r0, [r1, #AU_PG]	@ nothing measured of it yet
	b	au_clip
3:	pop	{r4, lr}
	b	au_resume

@ au_held -> r0 = the held page of resistor AU_IDX's paused run (recs.s pool_held), 0 none (Start over: none). Changes r1..r3, r12.
	.thumb_func
	.type	au_held, %function
au_held:
	ldr	r1, =OWN_AUI
	ldr	r0, [r1, #AU_NEW]
	cbnz	r0, 1f
	ldr	r0, [r1, #AU_IDX]
	b.w	pool_held
1:	movs	r0, #0
	bx	lr

@ au_count - the stored resistors from the flash (amp_scan; the end records of the complete copies):
@   AU_DONE (their part numbers 0..4), AU_NPREC (with a known value). An end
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
	uxtb	r1, r0
	cmp	r1, #SELF_MARK
	bne	.Lcn_old
	ubfx	r7, r0, #8, #8		@ the part
	cmp	r7, #NREQ
	bhs	.Lcn_rec		@ an extra precision part of 1.02.68..70: not one of the 5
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

@ au_next_name -> r1 = what au_next does next, as text ("10 kΩ"). Keeps r4..r11.
	.thumb_func
	.type	au_next_name, %function
au_next_name:
	push	{r3, lr}
	bl	au_have
	ldr	r1, =s_tkelv
	lsls	r2, r0, #31
	bpl	1f
	ldr	r1, =s_tsock
	lsls	r2, r0, #30
	bpl	1f
	ldr	r3, =OWN_AUI
	ldr	r0, [r3, #AU_DONE]
	mvn	r0, r0
	ldr	r1, =s_nx_fit
	ands	r0, r0, #REQ_ALL
	beq	1f
	rbit	r0, r0
	clz	r0, r0
	ldr	r1, =req_names
	ldr	r1, [r1, r0, lsl #2]
1:	pop	{r3, pc}

@ au_over - the resistor starts over by itself: CLIP, whose checks (the right part, steady) start it.
	.thumb_func
	.type	au_over, %function
au_over:
	push	{r3, lr}
	bl	au_clip
	ldr	r1, =OWN_AUI
	movs	r0, #1
	strb	r0, [r1, #AU_AGN]
	pop	{r3, pc}

@ au_clip - CLIP of resistor AU_IDX (its window and name from the table; with a known value
@   AU_LO / AU_HI / AU_NAME set by PVAL): the sweep's settings while waiting (amp_record), the screen. A paused one: its
@   kind, value, window, name and progress as they were.
	.thumb_func
	.type	au_clip, %function
au_clip:
	push	{r4, lr}
	ldr	r4, =OWN_AUI
	bl	au_held
	cbz	r0, 3f
	add	r0, r0, #HD_RAM + AMP_SIZE
	movs	r1, #AU_PK
2:	ldr	r2, [r0, r1]
	str	r2, [r4, r1]
	adds	r1, r1, #4
	cmp	r1, #AU_KV + 4		@ (from there to AU_NAME: the screen's own)
	it	eq
	moveq	r1, #AU_NAME
	cmp	r1, #AU_PG
	bls	2b
	b	1f
3:	ldr	r0, [r4, #AU_PK]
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
1:	movs	r0, #3
	strb	r0, [r4, #AUI_SET]	@ read in the socket
	movs	r0, #0
	strb	r0, [r4, #AU_AGN]
	str	r0, [r4, #AU_RES]
	str	r0, [r4, #AU_T]
	bl	now
	str	r0, [r4, #AU_TCL]
	bl	amp_record		@ 1 kHz, 0.2 V, PREC, range AUTO (recorded once; amp_restore)
	movs	r0, #M_CLIP
	pop	{r4, lr}
	b	au_mode

@ au_clip_tick - every T_CLIP in CLIP: the reading (V_Z) against the window. Inside and
@   N_STEADY seconds on this screen without a jump of 0.2 % (ne_calm counts them) -> au_start; the two lines under the
@   picture say what to do (L1, L2): the seconds left; waiting for it (nothing there: not finite,
@   < 1 Ohm, >= 5 MOhm), the right one, a wrong one. A refused start stays said until the screen is left.
	.thumb_func
	.type	au_clip_tick, %function
au_clip_tick:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AUI
	bl	now
	str	r0, [r4, #AU_T]
	ldrb	r1, [r4, #AU_AGN]
	cbz	r1, 1f
	ldr	r0, [r4, #AU_TCL]
	bl	since
	movw	r1, #T_OVER
	cmp	r0, r1
	itt	hs			@ it cannot start: not kept
	pophs	{r4, r5, r6, r7, r8, lr}
	bhs	au_lost
1:	bl	au_reqn
	mov	r8, r1			@ r8 = its name
	ldr	r1, [r4, #AU_RES]
	cbz	r1, 1f
	cmp	r1, #4
	it	hi
	movhi	r1, #0
	ldr	r2, =start_why
	ldr	r5, [r2, r1, lsl #2]
	ldr	r6, =cs_orange
	ldr	r7, =cs_empty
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
	bl	ne_calm			@ inside: r8 = seconds without a jump, at most those on this screen
	mov	r8, r0
	ldr	r0, [r4, #AU_TCL]
	bl	since
	movw	r1, #1000
	udiv	r0, r0, r1
	cmp	r8, r0
	it	hi
	movhi	r8, r0
	rsbs	r8, r8, #N_STEADY	@ the seconds left
	bgt	2f
	pop	{r4, r5, r6, r7, r8, lr}
	b	au_start
2:	ldr	r5, =f_count
	ldr	r6, =au_green
	ldrb	r0, [r4, #AU_AGN]
	ldr	r7, =s_letgo
	cmp	r0, #0
	it	ne
	ldrne	r7, =s_over
	b	.Lck_read
.Lck_out1:
	ldr	r0, =F_1
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	4f
	bvs	4f
	ldr	r0, =F_5E6		@ (the 1M window goes to 1.1 MOhm)
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bge	4f
	ldr	r5, =f_not
	ldr	r6, =cs_orange
	ldr	r7, =f_push1
.Lck_read:
	add	r0, r4, #AU_BUF
	ldr	r1, =V_Z
	vldr	s0, [r1]
	bl	au_ohm
	b	.Lck_say
4:	ldr	r5, =s_push
	ldr	r6, =au_white
	ldr	r7, =s_itself
.Lck_say:				@ L1: r5 = format (name, reading), r6 = color; L2: r7 = format (r8)
	ldr	r0, [r4, #AU_L1]
	mov	r1, r5
	mov	r2, r8
	add	r3, r4, #AU_BUF
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L1]
	mov	r1, r6
	bl	cs_color
	ldr	r0, [r4, #AU_L2]
	mov	r1, r7
	mov	r2, r8
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =cs_muted
	ldr	r2, =s_itself
	cmp	r7, r2
	it	ne
	ldrne	r1, =au_white
	pop	{r4, r5, r6, r7, r8, lr}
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

@ au_start - a paused one: amp_resume; else the known value and the options to amp.s, amp_start (new / next); running -> RUN,
@   refused -> AU_RES (said on CLIP).
	.thumb_func
	.type	au_start, %function
au_start:
	push	{r4, lr}
	bl	au_held
	ldr	r4, =OWN_AUI
	ldr	r3, =OWN_AMP
	ldr	r1, [r4, #AU_IDX]
	str	r1, [r3, #AM_NPART]
	cbz	r0, 3f
	bl	amp_resume
	b	4f
3:	mov	r0, r1			@ 120k / 470k / 2.2M are link parts (own 1 kHz phase in
	movs	r1, #0			@   fit.s), swept like the others; a redo writes the same part
	movs	r2, #0			@   again: the new copy replaces the old one once complete
	cmp	r0, #NREQ_LINK		@   (r1 = known value, r2 = options)
	it	hs
	movhs	r2, #KO_LINK
	ldr	r0, [r4, #AU_PK]
	cbz	r0, 1f
	ldr	r1, [r4, #AU_KV]	@ a precision part: tolerance code 1..4, measured 0
	cmp	r0, #1
	bne	1f
	ldr	r0, [r4, #AU_TOL]
	adds	r0, r0, #1
	orrs	r2, r2, r0
1:	str	r1, [r3, #AM_KNOWN]
	str	r2, [r3, #AM_KOPT]
	mov	r0, #0x80000000
	str	r0, [r3, #AM_SELF]	@ by eng_self.c's list
	ldr	r0, [r4, #AU_NEW]
	ldr	r1, [r4, #AU_DONE]	@ nothing stored: a new run, also when it was paused before
	cmp	r1, #0			@   the first resistor was done
	it	eq
	moveq	r0, #1
	bl	amp_start
4:	cbz	r0, 2f
	str	r0, [r4, #AU_RES]
	ldr	r1, =OWN_AMP		@ refused: nothing left behind
	movs	r2, #0
	str	r2, [r1, #AM_KNOWN]
	str	r2, [r1, #AM_KOPT]
	pop	{r4, pc}
2:	str	r0, [r4, #AU_NEW]	@ the new run is in force now
	ldrb	r0, [r4, #AU_AGN]
	cbz	r0, 1f
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_FL]
	orr	r0, r0, #FL_OVER
	str	r0, [r1, #AM_FL]
1:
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
	strb	r0, [r3, #AU_PSEL]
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
	strb	r2, [r3, #AU_PSEL]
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
	strb	r0, [r1, #AUI_SET]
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
@   blue), TB_S 18 px, TB_W white text, TB_G dark on green: a box with the text centered.
	.equ	ST_CHOSEN,	8		@ a chosen one's style follows the plain one's (st_btn ..)
	.equ	TB_ON,		1
	.equ	TB_S,		2
	.equ	TB_W,		4
	.equ	TB_G,		8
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
	tst	r5, #TB_G
	it	ne
	ldrne	r1, =st_green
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
	tst	r5, #TB_ON | TB_G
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

@ au_ptitle - r0 = title label: "Resistor n of 7" and behind it, dark on green, its value (AU_IDX).
	.thumb_func
	.type	au_ptitle, %function
au_ptitle:
	push	{r2, r3, r4, lr}
	bl	au_rtitle
	bl	au_reqn
	movs	r0, #TB_G
	str	r0, [sp]
	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_OBJ]
	ldr	r2, =188 | 4 << 16
	ldr	r3, =92 | 28 << 16
	bl	au_tbox
	pop	{r2, r3, r4, pc}

@ au_reqn -> r1 = the nominal name of resistor AU_IDX ("10 kΩ"). Changes r2 only.
	.thumb_func
	.type	au_reqn, %function
au_reqn:
	ldr	r1, =OWN_AUI
	ldr	r1, [r1, #AU_IDX]
	ldr	r2, =req_names
	ldr	r1, [r2, r1, lsl #2]
	bx	lr

@ au_nsaved - r0 = panel, r3 = y: "n of 5 resistors are saved."
	.thumb_func
	.type	au_nsaved, %function
au_nsaved:
	push	{r4, r5, r6, lr}
	movs	r2, #0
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
@ MENU: the four tabs, the chosen one's lines.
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
	cmp	r6, #NTABS
	blo	1b
	ldr	r7, =au_tabs + 12
	lsls	r1, r8, #4
	ldr	r1, [r7, r1]
	mov	r0, r5
	add	sp, #8
	pop	{r4, r5, r6, r7, r8, lr}
	b	au_lines

@ LIST: the five values.
	.thumb_func
	.type	x_list, %function
x_list:
	push	{r4, r5, r6, lr}
	sub	sp, #8
	mov	r5, r0
	movs	r6, #0
	movs	r0, #TB_W
	str	r0, [sp]
1:	movs	r0, #78			@ four, then one below them
	mul	r2, r6, r0
	ldr	r3, =7 + (43 << 16)
	cmp	r6, #4
	it	hs
	ldrhs	r3, =124 - 4 * 78 + (81 << 16)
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

@ LEADS: the title, the picture of the twisted leads. au_pic - r0 = panel, r1 = a picture 300 x 104 below the header.
	.thumb_func
	.type	x_leads, %function
x_leads:
	push	{r4, lr}
	mov	r4, r0
	bl	au_ktitle
	mov	r0, r4
	ldr	r1, =leads_img
	pop	{r4, lr}
	.thumb_func
	.type	au_pic, %function
au_pic:
	push	{r4, r5, r6, lr}
	mov	r5, r1
	bl	fn_0802122c
	mov	r4, r0
	movs	r1, #1
	movs	r2, #10
	movs	r3, #43
	bl	fn_08023170
	mov	r0, r4
	mov	r1, r5
	pop	{r4, r5, r6, lr}
	b.w	fn_08021c14

@ au_sock - as au_pic, one of the socket's pictures, with the names of the slots.
	.thumb_func
	.type	au_sock, %function
au_sock:
	push	{r4, lr}
	mov	r4, r0
	bl	au_pic
	mov	r0, r4
	ldr	r1, =ln_sock
	pop	{r4, lr}
	b.w	au_lines

@ au_ktitle - r1 = title label: the leads being calibrated; in the run which step of it that is.
	.thumb_func
	.type	au_ktitle, %function
au_ktitle:
	ldr	r2, =OWN_AUI
	ldrb	r3, [r2, #AU_KIND]
	ldrb	r2, [r2, #AU_FLOW]
	cmp	r2, #0
	it	ne
	addne	r3, r3, #3
	ldr	r2, =ktitle_txt
	mov	r0, r1
	ldr	r1, [r2, r3, lsl #2]
	b.w	fn_0802285c

@ The socket's step: the U plate going in (Short) or the empty slots (Open).
	.thumb_func
	.type	x_spic, %function
x_spic:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	bl	au_ktitle
	ldrb	r6, [r4, #AU_KSTEP]
	ldr	r1, =plate_img
	cmp	r6, #0
	it	ne
	ldrne	r1, =none_img
	mov	r0, r5
	bl	au_sock
	ldr	r1, =ln_snone
	cbnz	r6, 1f
	ldr	r1, =ln_splate
	ldrb	r0, [r4, #AU_FLOW]
	cmp	r0, #1
	it	eq
	ldreq	r1, =ln_splatec		@ the clips are still plugged in
1:	mov	r0, r5
	pop	{r4, r5, r6, lr}
	b	au_lines

@ The checklist: a card per step (chosen: blue edge).
	.thumb_func
	.type	x_kchk, %function
x_kchk:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	bl	au_ktitle
	ldrb	r0, [r4, #AU_KIND]
	ldr	r1, =kchk_txt
	add	r7, r1, r0, lsl #3	@ r7 = short, open
	ldr	r8, [r4, #AU_SEL]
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
	ldr	r1, =ln_kusb
	ldrb	r0, [r4, #AU_KDONE]
	mvns	r0, r0
	lsls	r0, r0, #30
	it	eq
	ldreq	r1, =ln_kall
	mov	r0, r5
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
	ldr	r1, =keep_txt
	ldr	r2, =OWN_AUI
	ldrb	r0, [r2, #AU_KIND]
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

@ KFAIL: why: refused (AU_RES), or the engine's word (AM_WHY).
	.thumb_func
	.type	x_kfail, %function
x_kfail:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	x_ktitle
	ldr	r4, =OWN_AUI
	ldr	r6, =s_busy
	ldr	r0, [r4, #AU_RES]
	cbnz	r0, 1f
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_WHY]
	ldr	r1, =kfail_txt
	subs	r2, r0, #AW_CLIPS
	cmp	r2, #2
	itee	hi
	ldrhi	r1, =sweep_why		@ 3 the screen was left, 4 no readings, else stopped
	addls	r1, r1, r2, lsl #2	@ done but not stored, no reading, no Short / Open
	ldrls	r6, [r1]
	bls	2f
	cmp	r0, #4
	it	hi
	movhi	r0, #0
	ldr	r6, [r1, r0, lsl #2]
	b	1f
2:	cmp	r2, #2
	bne	1f
	ldrb	r0, [r4, #AU_KSTEP]
	cbz	r0, 1f
	ldr	r6, =s_nopen
1:	b	x_why

@ DONE, MOVED: the resistor is stored; what is next.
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
1:	ldr	r0, =OWN_AUI
	ldr	r0, [r0, #AU_MODE]
	cmp	r0, #M_MOVED		@ (its own lines)
	it	eq
	popeq	{r4, r5, r6, pc}
	movs	r2, #0
	movs	r3, #86
	b	au_nextl

@ PAUSED: how many resistors are stored; the one stopped goes on later (held), or starts over.
	.thumb_func
	.type	x_paused, %function
x_paused:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	movs	r3, #86
	bl	au_nsaved
	bl	au_held
	mov	r6, r0
	ldr	r4, =OWN_AUI
	ldr	r0, [r4, #AU_PG]
	cbnz	r0, 1f
	movw	r2, #MUTED
	movs	r3, #142
	b	au_nextl
1:	cbz	r6, 2f
	mov	r0, r5
	ldr	r1, =ln_stay
	bl	au_lines
2:	mov	r0, r5
	movw	r2, #MUTED
	movs	r3, #142
	bl	au_mid
	ldr	r1, =f_again
	cmp	r6, #0
	it	ne
	ldrne	r1, =f_goeson
	add	r2, r4, #AU_NAME
	ldr	r3, [r4, #AU_PG]
	movs	r4, #10
	udiv	r3, r3, r4
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0
au_nextl:				@ r5 = panel, r2 / r3 = as au_mid: "Next: ..."; ends the function
	mov	r0, r5
	bl	au_mid
	mov	r4, r0
	bl	au_next_name
	mov	r2, r1
	mov	r0, r4
	ldr	r1, =f_next
	pop	{r4, r5, r6, lr}
	b.w	fn_080228d0

@ RESUME: which steps of the run are stored, what is next.
	.thumb_func
	.type	x_resume, %function
x_resume:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	au_have
	mov	r6, r0			@ r6 = the leads
	bl	au_nstored
	mov	r4, r0			@ r4 = the resistors
	cbz	r6, 1f
	mov	r0, r5
	movs	r2, #0
	movs	r3, #86
	bl	au_mid
	ldr	r1, =have_txt - 4
	ldr	r1, [r1, r6, lsl #2]
	cmp	r4, #0
	ite	eq
	ldreq	r2, =s_point
	ldrne	r2, =s_comma
	bl	fn_080228d0
1:	cbz	r4, 2f
	mov	r0, r5
	cmp	r6, #0
	ite	eq
	moveq	r3, #86
	movne	r3, #105
	bl	au_nsaved
2:	movw	r2, #MUTED
	cmp	r4, #0
	ite	eq
	moveq	r3, #130
	movne	r3, #142
	b	au_nextl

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
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_PZR]
	ldr	r1, =ln_qover
	cmp	r0, #0
	it	ne
	addne	r1, r1, #ln_qgoes - ln_qover
	mov	r0, r5
	bl	au_lines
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
	bl	au_ptitle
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

@ CLIP: the title, the resistor going into the slots, two lines (L1, L2: au_clip_tick, the first at the next pass).
	.thumb_func
	.type	x_clip, %function
x_clip:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AUI
	mov	r5, r0
	mov	r0, r1
	bl	au_ptitle
	mov	r0, r5
	ldr	r1, =res_img
	bl	au_sock
	mov	r0, r5
	movs	r2, #0
	movs	r3, #154
	bl	au_mid
	str	r0, [r4, #AU_L1]
	mov	r0, r5
	movs	r2, #0
	movs	r3, #174
	bl	au_mid
	str	r0, [r4, #AU_L2]
	pop	{r4, r5, r6, pc}

@ FAIL: "x not kept", why. DIFF: "x reads different".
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
	ldr	r6, =OWN_AMP
	ldr	r6, [r6, #AM_WHY]
	ldr	r1, =f_xfail
	cmp	r6, #AW_DIFF
	it	eq
	ldreq	r1, =f_xdiff
	ldr	r2, =OWN_AUI + AU_NAME
	bl	fn_080228d0
	mov	r1, r6
	cmp	r1, #AW_MOVED		@ 17, 18: after AW_FULL's
	it	hs
	subhs	r1, r1, #AW_MOVED - AW_FULL - 1
	cmp	r1, #AW_FULL + 2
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
	ldrb	r2, [r4, #AU_PSEL]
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
	ldr	r0, [r4, #AU_PG]
	ldr	r1, [r5, #AM_RES]
	cbz	r1, 5f
	pop	{r4, r5, r6, pc}	@ after a pause: as far as it was
5:	ldr	r0, [r5, #AM_ST]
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
1:	ldr	r1, [r5, #AM_SELF]
	cbz	r1, 6f
	bl	ne_self_done
	mov	r12, r0
	b	4f
6:	ldr	r1, [r5, #AM_FSTEP]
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
	sub	sp, #24			@ KRUN: the engine's turns, the point, its frequency and level
	mov	r0, sp
	bl	ne_clip_now
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]
	cmp	r0, #AS_FIT
	beq	3f
	ldrd	r0, r1, [sp]
	movs	r2, #99
	mul	r0, r0, r2
	udiv	r0, r0, r1
	bl	au_pct
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =f_kpt
	ldrd	r2, r3, [sp, #8]
	bl	fn_080228d0
	ldrd	r2, r3, [sp, #16]
	ldr	r1, =f_khz
	movw	r0, #1000
	cmp	r2, r0
	ite	hs
	udivhs	r2, r2, r0
	ldrlo	r1, =f_hz
	ldr	r0, [r4, #AU_L3]
	bl	fn_080228d0
	ldr	r0, [r4, #AU_L5]
	ldr	r1, =s_reads
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L4]
	add	sp, #28
	pop	{r4, r5, r6, r7, lr}
	b	au_zlab
3:	add	sp, #24			@ the meter's own correction is being worked out
	movs	r0, #99
	bl	au_pct
	ldr	r0, [r4, #AU_L3]
	ldr	r1, =cs_empty
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L5]
	ldr	r1, =cs_empty
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L4]
	ldr	r1, =cs_empty
	bl	fn_0802285c
	ldr	r0, [r4, #AU_L2]
	ldr	r1, =s_work
	b	.Lli_put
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
	ldr	r1, =s_warm		@ warming up m:ss
	ldr	r0, [r5, #AM_RES]
	cmp	r0, #0
	it	ne
	ldrne	r1, =s_check
	ldr	r0, [r4, #AU_L5]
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
@ buttons (count, names), the buttons' actions (3 bytes; PASK: button 0 also stands for the rows), long OK's action
	.macro	MODE	title, lines, part, buttons, long, a0=0, a1=0, a2=0
	.word	\title, \lines, \part, \buttons
	.byte	\a0, \a1, \a2, \long
	.endm
au_modes:
	MODE	s_menu, ln_menu, x_menu, b_exit, A_EXIT, A_EXIT, A_START		@ MENU
	MODE	s_step3, ln_list, x_list, b_next, A_RESV, A_PBACK, A_MENU		@ LIST
	MODE	0, 0, x_kchk, b_kall, A_BACK, A_KDONE, A_MENU			@ KCHK
	MODE	0, 0, x_kchk, b_next, A_BACK, A_KDONE, A_MENU			@ KCHKN
	MODE	0, 0, x_krun, b_stop, A_KASK, A_KASK					@ KRUN
	MODE	0, ln_kask, x_ktitle, b_kask, A_KKEEP, A_KKEEP, A_KSTOP		@ KASK
	MODE	0, ln_kfail, x_kfail, b_kfail, A_KBACK, A_KSTART, A_KBACK		@ KFAIL
	MODE	s_whole, ln_resume, x_resume, b_resume, A_MENU, A_NEXT, A_NEWQ, A_MENU	@ RESUME
	MODE	s_whole, ln_askn, x_askn, b_askn, A_RESUME, A_RESUME, A_NEW		@ ASKN
	MODE	0, ln_pask, x_pask, b_pause, A_RESV, A_PAUSED				@ PASK
	MODE	0, 0, x_pval, b_val, A_PBACK, A_VAL, A_PBACK				@ PVAL
	MODE	0, 0, x_clip, b_pause, A_RESV, A_PAUSED					@ CLIP
	MODE	s_whole, ln_run, au_ring, b_pause, A_ASKP, A_ASKP			@ RUN
	MODE	s_whole, ln_askp, x_askp, b_askp, A_KEEP, A_KEEP, A_HALT		@ ASKP
	MODE	s_whole, ln_paused, x_paused, b_paused, A_PBACK, A_NEXT, A_MENU		@ PAUSED
	MODE	0, ln_done, x_done, b_done, A_PBACK, A_NEXT, A_PAUSED			@ DONE
	MODE	0, ln_fail, x_fail, b_again, A_PBACK, A_AGAIN, A_MENU			@ FAIL
	MODE	s_whole, ln_fit, au_ring, b_stop, A_HALT, A_HALT			@ FIT
	MODE	s_whole, ln_saving, 0, 0, A_EXIT					@ SAVING
	MODE	s_whole, ln_end, x_end, b_end, A_MENU, A_SAVE, A_RMENU, A_MENU		@ END
	MODE	s_whole, ln_endf, x_endf, b_endf, A_MENU, A_FIT, A_RMENU, A_MENU	@ ENDF
	MODE	s_whole, ln_saved, 0, b_saved, A_MENU, A_MENU				@ SAVED
	MODE	s_whole, ln_nosave, x_endf, b_again, A_MENU, A_FIT, A_MENU		@ NOSAVE
	MODE	s_redot, ln_redo, x_redo, b_redo, A_RESUME, A_REDO, A_RESUME		@ REDO
	MODE	0, ln_moved, x_done, b_moved, A_PBACK, A_AGAIN, A_NEXT			@ MOVED
	MODE	0, ln_leads, x_leads, b_next, A_BACK, A_KBACK, A_MENU			@ LEADS
	MODE	0, 0, x_spic, b_start, A_BACK, A_KSTART, A_MENU				@ SPIC
	MODE	0, 0, x_spic, b_skip, A_BACK, A_KSTART, A_KDONE, A_MENU			@ SPICS
	MODE	s_whole, ln_resume, x_resume, b_paused, A_MENU, A_NEXT, A_MENU		@ RESUMN
	MODE	0, ln_diff, x_fail, b_diff, A_PAUSED, A_AGAIN, A_FRESH, A_MENU		@ DIFF
b_start:	.word	2, s_bstart, s_bexit
b_next:		.word	2, s_bnext, s_bexit
b_skip:		.word	3, s_bstart, s_bskip, s_bexit
b_kall:		.word	2, s_bdone, s_bexit
b_exit:		.word	1, s_bexit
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
b_diff:		.word	3, s_bagain, s_bover, s_bexit
b_val:		.word	2, s_bnext, s_bback
b_end:		.word	3, s_bsave, s_bredo, s_bexit
b_endf:		.word	3, s_bagain, s_bredo, s_bexit
b_saved:	.word	1, s_bdone
b_redo:		.word	2, s_bredo, s_bback
b_moved:	.word	2, s_bredo, s_bkeepit
@ button rows of 1, 2, 3: width, first x, step
au_bgeo:	.hword	150, 85, 0
		.hword	151, 6, 157
		.hword	98, 6, 105
	.p2align 2
@ box specs (keys.s cs_box): w, h, x, y; fill r g b, edge r g b, radius, border; styles: the last 8
au_full:	.hword	320, 240, 0, 0
		.byte	0x0A, 0x14, 0x24, 0x0A, 0x14, 0x24, 0, 0
st_btn:		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 8, 1
st_on:		.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 8, 0
st_green:	.byte	0x4A, 0xDE, 0x80, 0x4A, 0xDE, 0x80, 8, 0
st_card:	.byte	0x12, 0x22, 0x3A, 0x21, 0x38, 0x5A, 8, 1
st_csel:	.byte	0x12, 0x22, 0x3A, 0x5C, 0xB8, 0xFF, 8, 2
st_dot:		.byte	0x21, 0x38, 0x5A, 0x21, 0x38, 0x5A, 13, 0
st_dots:	.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 13, 0
@ LEADS (lc1020e/tools/readme/cal_pics.py; packed cf 10: own/pics.s)
leads_img:	.word	10 | 0x100 | 300 << 10 | 104 << 21, pk_cal_leads_n, pk_cal_leads
@ The socket with the plate, without it, with a resistor: shapes (eng_draw.c), the lowest first. Descriptor: list, colors.
	.macro	SHAPE	x, w, y, h, r, flags, fill, edge, border, slant
	.hword	\x, \w
	.byte	\y, \h, \r, \flags, \fill, \edge, \border, (\slant) & 0xFF
	.endm
	.equ	NO,		0xFF
	.equ	DASH,		1
	.equ	OPEN,		2
	.p2align 2
plate_img:	.word	9 | 0x300 | 300 << 10 | 104 << 21, plate_l, sock_pal
none_img:	.word	9 | 0x300 | 300 << 10 | 104 << 21, none_l, sock_pal
res_img:	.word	9 | 0x300 | 300 << 10 | 104 << 21, res_l, sock_pal
	.global	own_shapes
own_shapes:
	SHAPE	0, 300, 53, 50, 0, 0, 1, 2, 1, 30		@ 0 the socket's face
	SHAPE	54, 53, 67, 9, 2, 0, 3, 4, 1, 0			@ 1 .. 3 the slots
	SHAPE	124, 53, 67, 9, 2, 0, 3, 4, 1, 0
	SHAPE	194, 53, 67, 9, 2, 0, 3, 4, 1, 0
	SHAPE	58, 114, 5, 67, 4, 0, 5, 6, 1, 0		@ 4 the U plate
	SHAPE	101, 28, 32, 40, 14, OPEN, 0, 6, 1, 0		@ 5   its arch
	SHAPE	102, 26, 53, 19, 0, 0, 1, NO, 0, 0		@ 6   the face seen through it, 7 its upper edge
	SHAPE	102, 26, 53, 1, 0, 0, 2, NO, 0, 0
	SHAPE	102, 4, 68, 4, 0, 0, 3, NO, 0, 0		@ 8, 9 the ends of the slots there
	SHAPE	125, 3, 68, 4, 0, 0, 3, NO, 0, 0
	SHAPE	58, 114, 5, 67, 4, DASH | OPEN, NO, 7, 2, 0	@ 10, 11 where the plate was
	SHAPE	100, 30, 31, 41, 15, DASH | OPEN, NO, 7, 2, 0
	SHAPE	79, 73, 21, 51, 7, OPEN, NO, 9, 3, 0		@ 12 the resistor's wires
	SHAPE	91, 48, 12, 20, 6, 0, 10, 11, 1, 0		@ 13   its body, 14 .. 18 its rings
	SHAPE	98, 4, 13, 18, 0, 0, 12, NO, 0, 0
	SHAPE	105, 4, 13, 18, 0, 0, 13, NO, 0, 0
	SHAPE	112, 4, 13, 18, 0, 0, 13, NO, 0, 0
	SHAPE	120, 4, 13, 18, 0, 0, 14, NO, 0, 0
	SHAPE	129, 4, 13, 18, 0, 0, 15, NO, 0, 0
	SHAPE	199, 3, 15, 17, 0, 0, 8, NO, 0, 0		@ 19, 20 the arrow down
	SHAPE	192, 17, 30, 9, 0, 0, 8, NO, 0, -8
	SHAPE	199, 3, 22, 18, 0, 0, 8, NO, 0, 0		@ 21, 22 the arrow up
	SHAPE	192, 17, 15, 9, 0, 0, 8, NO, 0, 8
sock_pal:	.byte	0x24, 0x14, 0x0A, 255, 0x44, 0x2C, 0x1C, 255, 0x4F, 0x3E, 0x32, 255, 0x0E, 0x08, 0x04, 255	@ b g r a: ground, face, edge, slot
		.byte	0x4F, 0x3E, 0x32, 255, 0x5A, 0xB5, 0xD8, 255, 0x9E, 0xDE, 0xF4, 255, 0x4C, 0x9A, 0xB8, 255	@ its edge, gold, light gold, dashes
		.byte	0x1C, 0x9F, 0xFF, 255, 0xF5, 0xE6, 0xDC, 255, 0xFF, 0xB8, 0x5C, 255, 0xFF, 0xE2, 0xBF, 255	@ orange, wire, body, its edge
		.byte	0x21, 0x4A, 0x7A, 255, 0x10, 0x10, 0x10, 255, 0x30, 0x30, 0xE0, 255, 0xC8, 0x46, 0x8A, 255	@ brown, black, red, violet
plate_l:	.byte	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 19, 20, NO
none_l:		.byte	0, 1, 2, 3, 10, 11, 21, 22, NO
res_l:		.byte	0, 1, 2, 3, 12, 13, 14, 15, 16, 17, 18, 19, 20, NO
	.p2align 2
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
au_tabs:	.word	s_tclips, 15 | 40 << 16, 48 | 30 << 16, ln_tkelv
		.word	own_s_probes, 66 | 40 << 16, 64 | 30 << 16, ln_tprob
		.word	s_tsock, 133 | 40 << 16, 62 | 30 << 16, ln_tsock
		.word	s_whole, 198 | 40 << 16, 105 | 30 << 16, ln_twhole
@ by AU_KIND: the titles (alone; in the run), the two steps, what to keep still per step
ktitle_txt:	.word	s_ckelv, s_cprob, s_csock, s_step1, s_step1, s_step2
kchk_txt:	.word	s_kwire, s_kapart, s_pwire, s_papart, s_splate, s_sapart
kstep_txt:	.word	s_short, s_open
keep_txt:	.word	s_hands, s_hands, s_keep3, s_hands, s_hands, s_hands
kfail_txt:	.word	s_w8_, s_w5_, s_nshort	@ AM_WHY AW_CLIPS + 0..2
have_txt:	.word	s_hkelv, s_hsock, s_hboth	@ au_have 1..3
kind_txt:	.word	s_kord, s_kord2, s_ktight, s_ktight2, s_kmeas, s_kmeas2
tol_names:	.word	s_t1, s_t2, s_t3, s_t4
rng_txt:	.word	s_g10, s_g1k, s_g10k, s_g100k, s_g1m
start_why:	.word	cs_empty, s_busy, s_busy, s_nonew, s_full	@ amp_start's answers
sweep_why:	.word	why_abort, cs_empty, why_abort, s_w3_, why_stall, s_w5_, s_w6_, s_w7_, s_w8_, s_full, s_w17_, s_w18_
fit_why:	.word	why_abort, s_busy, s_busy, s_nonew, s_busy	@ 100 + amp_fit_start's
		.word	cs_empty, s_fw11, s_fw12, why_check, s_w8_		@ the fit's 10..14
@ where each step starts (1/1000): 1 kHz, 10 kHz, 100 kHz, 100 Hz, 20 Hz, 50 Hz, 20 / 30 / 50 /
@ 70 kHz, the offset pass x 4, the 1 kHz check (from the reference readings of the 10k / 120k / 470k
@ runs of 2026-12-21 / 22, one per ~100 s; the offset pass has none: estimated)
prog_tab:	.hword	33, 222, 356, 490, 540, 635, 752, 780, 805, 838, 860, 892, 924, 956, 988
	.p2align 2
@ the required resistors: accepted within +-10 % (f32 low, high)
req_win:	.float	9.0, 11.0, 900.0, 1100.0, 9000.0, 11000.0, 90000.0, 110000.0, 900000.0, 1100000.0
redo_names:				@ REDO's choices (req_names = the first NREQ)
req_names:	.word	s_r10, s_r1k, s_r10k, s_r100k, s_r1m, s_tkelv, s_tsock, s_rall
sc_mult:	.float	1e-4, 0.01, 0.1, 1.0, 10.0	@ PVAL per resistor: the digits x this = Ohm
req_nom:	.hword	10000, 10000, 10000, 10000, 10000	@ PVAL: the nominal's first 5 digits
sc_point:	.byte	2, 1, 2, 3, 1	@ digits before the point
sc_unit:	.byte	0, 1, 1, 1, 2	@ au_unit
unit_ch:	.byte	0, 'k', 'M', 'm'
au_cols:	.byte	0x9D, 0xB3, 0xCC	@ MUTED, ORANGE, GREEN, BLUE
		.byte	0xFF, 0x9F, 0x1C
au_green:	.byte	0x4A, 0xDE, 0x80
		.byte	0x5C, 0xB8, 0xFF
au_white:	.byte	0xEE, 0xF6, 0xFF
		.byte	0xFF, 0x5A, 0x5A	@ RED (6)
	.p2align 2
@ line tables: text, x | CEN | color, y | BIG
	.macro	LINE	text, px, py
	.word	\text
	.hword	\px, \py
	.endm
ln_sock:	LINE	s_hcur, 60 | RED, 121
		LINE	s_lcur, 140 | GREEN, 121
		LINE	s_guard, 212 | MUTED, 121
		.word	0
ln_menu:	LINE	s_left, 2 | MUTED, 46
		LINE	s_right, 306 | MUTED, 46
		LINE	s_up, 246 | MUTED, 199
		LINE	s_down, 246 | MUTED, 217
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
ln_tsock:	LINE	s_ds1, 12, 78
		LINE	s_ds2, 12, 96
		LINE	s_ds3, 12, 114
		LINE	s_uplate, 64, 136
		LINE	s_time1, 64, 155
		LINE	s_needm, 12 | MUTED, 136
		LINE	s_timem, 12 | MUTED, 155
		.word	0
ln_tprob:	LINE	s_dp1, 12, 78
		LINE	s_dp2, 12, 96
		LINE	s_dp3, 12, 114
		LINE	s_wire, 64, 136
		LINE	s_time1, 64, 155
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
ln_list:	LINE	s_li1, CEN, 124
		LINE	s_li2, CEN, 143
		LINE	s_li3, CEN | BLUE, 170
		.word	0
ln_kusb:	LINE	s_usb, CEN | GREEN, 174
		.word	0
ln_kall:	LINE	s_kall, CEN | GREEN, 174
		.word	0
ln_splate:	LINE	s_sp1, CEN, 154
		LINE	s_sp2, CEN | MUTED, 174
		.word	0
ln_splatec:	LINE	s_sp3, CEN, 154
		LINE	s_sp4, CEN, 174
		.word	0
ln_snone:	LINE	s_sn1, CEN, 154
		LINE	s_sn2, CEN | MUTED, 174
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
ln_moved:	LINE	s_moved1, CEN | ORANGE, 92
		LINE	s_moved2, CEN, 120
		.word	0
ln_run:		LINE	s_hands, CEN, 173
		.word	0
ln_askp:	LINE	s_qpause, CEN, 48 | BIG
		.word	0
ln_qover:	LINE	s_qp2, CEN | ORANGE, 108
		.word	0
ln_qgoes:	LINE	s_qp3, CEN | GREEN, 108
		.word	0
ln_stay:	LINE	s_stay, CEN | MUTED, 161
		.word	0
ln_diff:	LINE	s_diff1, CEN | MUTED, 118
		LINE	s_diff2, CEN | MUTED, 137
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
		LINE	s_sv2, CEN, 105
		LINE	s_kprb, CEN | MUTED, 142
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

s_hcur:		.asciz	"HCUR"
s_lcur:		.asciz	"LCUR"
s_guard:	.asciz	"GUARD"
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
s_dw1:		.asciz	"Clips, socket and 5 resistors in one"
s_dw2:		.asciz	"run, for the best accuracy."
s_dw3:		.asciz	"Need 5 ordinary resistors, 1 % is fine:"
s_dw4:		.asciz	"10 \xce\xa9, 1k, 10k, 100k, 1M"
s_needm:	.asciz	"Need:"
s_timem:	.asciz	"Time:"
s_wire:		.asciz	"a piece of bare wire"
s_time1:	.asciz	"about 5 min"
s_time3:	.asciz	"about an hour, can pause"
s_li1:		.asciz	"Ordinary ones, up to 10 % off, are"
s_li2:		.asciz	"fine. The exact value doesn't matter."
s_li3:		.asciz	"They go into the socket, one at a time"
s_ckelv:	.asciz	"Calibrate Kelvin clips"
s_cprob:	.asciz	"Calibrate probes"
s_leads1:	.asciz	"Twist the leads. Use a rubber band"
s_leads2:	.asciz	"to keep them in a fixed orientation"
s_one:		.asciz	"1"			@ (x_kchk: the "2" follows)
		.asciz	"2"
s_short:	.asciz	"Short"
s_open:		.asciz	"Open"
s_kapart:	.asciz	"Clips apart, touching nothing"
s_pwire:	.asciz	"Both tips on one bare wire"
s_papart:	.asciz	"Tips apart, touching nothing"
s_kprb:		.asciz	"You use probes? Calibrate them too."
s_kopen:	.asciz	"Open calibration"
f_kpt:		.asciz	"Point %d of %d"
s_reads:	.asciz	"Reading now"
s_none:		.asciz	"---"
s_qstop:	.asciz	"Stop the calibration?"
s_qs2:		.asciz	"will be lost."
s_oldst:	.asciz	"Your old calibration stays."
s_notfin:	.asciz	"Not finished"
s_welcome:	.asciz	"Welcome back"
f_nsaved:	.asciz	"%d of 5 resistors %s saved."
s_is:		.ascii	"i"
s_s:		.asciz	"s"
s_are:		.asciz	"are"
f_next:		.asciz	"Next: %s"
s_qover:	.asciz	"Start over?"
f_gone:		.asciz	"The %d stored measurement%s"
s_qall:		.asciz	"Measure all 5 again?"
s_qo3:		.asciz	"The meter keeps using your last"
s_qo4:		.asciz	"saved calibration until you press"
s_qo5:		.asciz	"Save at the end."
f_pct:		.asciz	"%s is %d %% done and"
s_qp2:		.asciz	"will have to start over."
s_qp3:		.asciz	"will go on from there."
f_keepn:	.asciz	"%d finished resistor%s stay saved."
s_paused:	.asciz	"Paused"
s_turnoff:	.asciz	"You can turn the meter off."
f_again:	.asciz	"%s will start over."
f_goeson:	.asciz	"%s will go on from %d %%."
s_stay:		.asciz	"Best leave it in the socket."
f_rtitle:	.ascii	"Resistor "
f_of7:		.asciz	"%d of 5"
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
s_g1k:		.ascii	"0.9 and 1."
s_r1k:		.asciz	"1 k\xce\xa9"
s_g10k:		.asciz	"9 and 11 k\xce\xa9"
s_g100k:	.asciz	"90 and 110 k\xce\xa9"
s_g1m:		.asciz	"0.9 and 1.1 M\xce\xa9"
f_not:		.asciz	"Not %s: it reads %s"
s_hands:	.asciz	"Please keep your hands away"
s_done:		.asciz	"done"
s_finished:	.asciz	"Finished"
s_warm:		.asciz	"Warming up"
s_check:	.asciz	"Still the same?"
f_warm:		.asciz	"%d:%02d, max 5:00"
f_pc:		.asciz	"%d%%"
f_xdone:	.asciz	"%s done"
s_unclip:	.asciz	"Take it out of the socket."
s_drift:	.asciz	"It was still drifting a little."
f_xfail:	.asciz	"%s not kept"
f_xdiff:	.asciz	"%s reads different"
s_diff1:	.asciz	"Push it in again and try again,"
s_diff2:	.asciz	"or start this resistor over."
s_again:	.asciz	"Try again measures it once more."
s_work:		.asciz	"Calculating"
f_pass:		.asciz	"Pass %d of 8"
s_wait:		.asciz	"Nothing to do, just wait"
s_saving:	.asciz	"Saving..."
s_wait2:	.asciz	"Please wait"
s_ready:	.asciz	"Ready to save"
s_all7:		.asciz	"All 5 resistors are measured."
f_all7p:	.asciz	"All 5 are measured, %d precise."
s_esave:	.asciz	"Save puts it in use."
s_eexit:	.asciz	"Exit keeps the old one. The 5 stay"
s_eexit2:	.asciz	"stored, so you can save later."
f_cov:		.asciz	"%s: one range has no correction."
f_poor:		.asciz	"%s does not fit well."
s_cov2:		.asciz	"Redo it if you can. Save works too."
s_7stay:	.asciz	"The 5 resistors stay saved."
s_saved:	.asciz	"Saved"
s_sv1:		.asciz	"Clips, socket and all 5 resistors"
s_sv2:		.asciz	"are done."
s_notsaved:	.asciz	"Not saved"
s_redot:	.asciz	"Redo a step"
s_rd1:		.asciz	"Measure again:"
s_rd3:		.asciz	"The old one is kept until the"
s_rd4:		.asciz	"new one is done."
s_rd5:		.asciz	"The socket first, then all five."
s_rall:		.asciz	"All five (start over)"
s_busy:		.asciz	"The meter is busy"
s_nonew:	.asciz	"No resistor is stored"
s_full:		.asciz	"Storage is full: start over"
s_w3_:		.asciz	"The screen was left"
s_w5_:		.asciz	"The reading was lost"
s_w6_:		.asciz	"No steady range found"
s_w7_:		.asciz	"No resistor found"
s_w8_:		.asciz	"The meter could not store it"
s_w17_:		.asciz	"The reading did not stay steady"
s_w18_:		.asciz	"Not the same as before the pause"
s_fw11:		.asciz	"No finished resistor"
s_fw12:		.asciz	"Too many unknowns"
s_r10:		.asciz	"10 \xce\xa9"
s_r10k:		.asciz	"10 k\xce\xa9"
s_r100k:	.asciz	"100 k\xce\xa9"
s_r1m:		.asciz	"1 M\xce\xa9"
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
s_bkeepit:	.asciz	"Keep"
s_moved1:	.asciz	"The resistor moved during this run."
s_moved2:	.asciz	"Redo this one for best accuracy."
s_tclips:	.asciz	"Clips"
s_tsock:	.asciz	"Socket"
s_csock:	.asciz	"Calibrate socket"
s_step1:	.asciz	"Step 1 of 3: Kelvin clips"
s_keep3:	.asciz	"Please hold the tips still"
s_step3:	.asciz	"Step 3 of 3: 5 resistors"
s_ds1:		.asciz	"Removes the error of the meter's"
s_ds2:		.asciz	"own socket. For parts you push"
s_ds3:		.asciz	"straight into the slots."
s_uplate:	.asciz	"the meter's U plate"
s_splate:	.asciz	"U plate in HCUR and LCUR"
s_sapart:	.asciz	"Slots empty"
s_sp1:		.asciz	"Push the U plate into HCUR and LCUR"
s_sp2:		.asciz	"all the way in, nothing in GUARD"
s_sp3:		.asciz	"Unplug the clips, then push"
s_sp4:		.asciz	"the U plate into HCUR and LCUR"
s_sn1:		.asciz	"Take the U plate out"
s_sn2:		.asciz	"leave all the slots empty"
s_push:		.asciz	"Push its leads into HCUR and LCUR"
s_itself:	.asciz	"Take your time, it waits"
f_count:	.asciz	"Starting in %d s, reads %s"
s_letgo:	.asciz	"Please let go and keep it still"
s_over:		.asciz	"It was not steady: starts over"
f_push1:	.asciz	"Push in the %s one"
s_nshort:	.asciz	"That is not a Short"
s_nopen:	.asciz	"Something is still connected"
f_khz:		.asciz	"%d kHz at %d mV"
f_hz:		.asciz	"%d Hz at %d mV"
s_hkelv:	.asciz	"Kelvin clips are done%s"
s_hsock:	.asciz	"Socket is done%s"
s_hboth:	.asciz	"Clips and socket are done%s"
s_comma:	.asciz	","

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
s_step2:	.asciz	"Step 2 of 3: Socket"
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
