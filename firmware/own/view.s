@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
@ view.s - the measure screen as one reading: one big value in the
@ middle, its name top left ("[C]", "C:D", "C:ESR" ...), RANGE picks the kind of part, the ESR
@ health check of an electrolytic, and the compare screen reached from the settings.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Screen (own_vw_paint, after every row draw of fmt.s own_row_draw, screen 1 only): VW_SEC 0
@   shows display row 0 (the main value), 1 row 1 (the secondary); the other row's 8 glyphs and
@   unit picture are hidden, the shown row moves to y Y_G (unit Y_U), the 1ST / 2ND boxes and
@   their letters are hidden. The Func text label [0x200001F0] becomes the mode name in yellow:
@   "[C]" alone, "C:" + D / Q / PHASE / X / ESR (Rp when parallel values are in use); AUTO is
@   "AUTO" / "A:..". The vendor writes the label at a Func change; the next row draw rewrites it.
@ Keys on screen 1 (own_vw_key, in place of fn_08009400 in ctl.s key_step; an event that is ours
@   is cleared, as the vendor handler does):
@   secondary 0x40: the next mode of vw_cycles (C: [C] D Q PHASE X ESR, Func C also HEALTH; L: [L] Q ESR PHASE X;
@     R: [R] X; Z: [Z] PHASE; AUTO by its class, R's when undecided); Func 0x200: VW_SEC 0, on.
@   RANGE 0x80 (and UP / DOWN with the cursor on RANGE) in a mode with a part list (vw_list:
@     Func C or L): the next / previous item; it sets frequency, level, bias, circuit mode and
@     range AUTO (vw_apply); the RANGE field shows its name (own_vw_range, rlbl.s), MANUAL when
@     FREQ / AMP / BIAS / circuit no longer match it. Other modes: the vendor ranges.
@   OK or long RANGE on the HEALTH item: the input window again (the rest of the long press goes
@     to the window, which eats it). HOLD (short and long) as the vendor's: long HOLD opens
@     the compare screen (auto-hold removed). Every other key as before.
@ Part lists: item 0 AUTO sets only range AUTO. F_AUTOF items take the frequency from the value
@   (vw_autofreq, IEC 60384 style: 100 kHz below 1 nF, 1 kHz below 10 uF,
@   120 Hz above; 25 % hysteresis, two publishes agreeing).
@ ESR health (item HEALTH of C:ESR): a window asks C (4 digits, uF) and the rated voltage (cursor
@   keys 0x04 / 0x10 move, UP / DOWN change, OK starts, long OK cancels); then two lines under
@   the value: "NN% GOOD" (<= 100 %, green) / CHECK (<= 200 %, amber) / BAD (red) and "max
@   0.054 ohm 1000uF 16V". Limit: impedance max at 100 kHz, 20 C of Panasonic FC-A, fitted on
@   310 parts: ln Z = 4.26101 - 0.99208 ln C - 0.42256 ln V + 0.0177476 (ln C)^2 (C uF, V volts;
@   residuals 0.75 .. 1.34 x); above 100 V (no FC data) Z(100 V) sqrt(V / 100), marked "est.".
@   esr_tab holds 1 / Z on a C grid; 1 / Z is interpolated linearly in C.
@ Compare screen: long OK in the Sorting dialog of the settings (screen 3, menu item 0) opens it
@   once the dialog has closed (own_vw_step), as does the vendor's long HOLD.
@ Objects: none of ours is trusted after a screen rebuild: each is used only while the root
@   [0x200001D8] lists it as a child (vw_obj). RAM: OWN_PICK (own.inc), cleared at start; the
@   health values stay until power-off, not saved. Never-brick: no flash.
@ AAPCS: r0..r3, r12, flags, s0..s15 clobbered.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"
	.include "own/pal.inc"

	.equ	V_ROOT,		0x200001D8	@ root object of the measure screen
	.equ	OB_ROW1,	0x14		@ V_OBJS + 0x14: row 1 letter picture 0x200001E8
	.equ	OB_ROW2,	0x18		@ + 0x18: row 2 letter picture 0x200001EC
	.equ	OB_BOX1,	0x20		@ + 0x20: the 1ST box 0x200001F4
	.equ	OB_BOX2,	0x24		@ + 0x24: the 2ND box 0x200001F8
	.equ	V_UNITS,	0x2000021C	@ unit pictures of row 0, row 1
	.equ	V_GLY,		0x200059A8	@ 2 rows x 8 glyph objects
	.equ	V_SERPAR,	0x200011EC	@ 0 series, 1 parallel values in use
	.equ	V_LANG,		0x2000115C	@ language index
	.equ	V_FUNC_NAMES,	0x20000258	@ Func names: 24 bytes per language, a word per Func
	.equ	V_RES_R,	0x200050B8
	.equ	V_RES_C,	0x200050BC	@ nF
	.equ	V_RES_Z,	0x200050C4
	.equ	V_C8,		0x200011C8	@ byte: the range in use, 0..3 (100 ohm .. 100 kohm)
	.equ	O_ATTR,		0x08		@ object: attribute block (children +0, count +4)
	.equ	O_FLAGS,	0x1C		@ object flags, bit 0 hidden
	.equ	O_TEXT,		0x24		@ label: its text
	.equ	Y_G,		-8		@ y of the shown row's glyphs (row 0 -40, row 1 +30)
	.equ	Y_U,		6		@ y of its unit picture (row 0 -26, row 1 +42)
	.equ	Y_DEG,		-23		@ the degree picture (16 px): level with the top of the digits
	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	FONT_L,		d_0802f0d8	@ 22 px (no '.', ',', '-', '/')
	.equ	WIN_W,		300
	.equ	ST_MS,		3000		@ vw_stable: settled after this long at the latest
	.equ	ST_N,		3		@ vw_stable: publishes within the tolerance
	@ state (OWN_PICK)
	.equ	VW_SEC,		0x00		@ 1: the secondary shown
	.equ	VW_CH,		0x04		@ item of VW_LIST
	.equ	VW_LIST,	0x08		@ the list VW_CH belongs to
	.equ	VW_INFO1,	0x0C		@ label: health verdict
	.equ	VW_INFO2,	0x10		@ label: health limit
	.equ	VW_HC,		0x34		@ health: C, uF (0: not set yet)
	.equ	VW_HV,		0x38		@ health: index in vw_volts
	.equ	VW_WIN,		0x3C		@ input window
	.equ	VW_WL1,		0x40		@ its C line
	.equ	VW_WL2,		0x44		@ its voltage line
	.equ	VW_HCUR,	0x48		@ its cursor: 0..3 the digits, 4 the unit, 5 the voltage, 6 the grade, 7 the DC offset
	.equ	VW_HON,		0x4C		@ health verdict shown
	.equ	VW_CMPGO,	0x50		@ long OK in the Sorting dialog: compare screen next (1); HOLD
					@ there: at once (VW_NOW); HOLD on the checker: settings + Sorting
	.equ	VW_NOW,		2
	.equ	VW_SORT,	3
	.equ	VW_AFF,		0x58		@ auto frequency: the frequency the readings ask for
	.equ	VW_SWAL,	0x5C		@ the long OK that closed the window: its events eaten
	.equ	VW_PSEQ,	0x60		@ auto frequency: the publish seen last
	.equ	VW_HCLS,	0x64		@ verdict colour class shown (0 none, 1..3)
	.equ	VW_HPG,		0x14		@ health result: the page shown (0 the summary)
	.equ	VW_HCASE,	0x18		@ health: tantalum case, index in vw_cases (? A B C D E POLYMER)
	.equ	VW_HSI,		0x1C		@ health: the step of VW_HPLAN being measured
	.equ	VW_HDL,		0x20		@ health result: D at the leak step (float)
	.equ	VW_HDH,		0x24		@ D at 10 kHz (float, films)
	.equ	VW_HPL,		0x28		@ leak: the D rise at 120 Hz, % of the D limit
	.equ	VW_HPF,		0x2C		@ D at 10 kHz, % of its limit
	.equ	VW_PG1,		0x30		@ label: result page title
	.equ	VW_PG2,		0x54		@ label: result page text
	.equ	VW_PGL,		0x68		@ label: page number, top left
	.equ	VW_PCLS,	0x6C		@ colour class of VW_PG1 shown
	.equ	VW_HPLAN,	0x70		@ 4 bytes: the steps (HS_*), 0 ends
	.equ	VW_HCC,		0x74		@ 5 bytes: class of each check (HC_* order), 0 not run
	.equ	VW_HORD,	0x79		@ 5 bytes: the checks in page order (worst first)
	.equ	VW_HNC,		0x7E		@ byte: how many checks
	.equ	VW_TXT1,	0x80		@ 64 bytes: line texts
	.equ	VW_TXT2,	0xC0		@ 64 bytes
	.equ	VW_HU,		0x104		@ health: unit of VW_HC: 0 uF, 1 nF, 2 pF
	.equ	VW_HPH,		0x108		@ health: phase (vw_hstep)
	.equ	VW_HPSEQ,	0x10C		@ health: the publish seen last
	.equ	VW_HSET,	0x110		@ label: the health values set ("82 uF 400 V")
	.equ	VW_OLDL,	0x114		@ VW_LIST before a mode change (vw_enter)
	.equ	VW_HN,		0x118		@ health catch: N, |Z|, first tick (vw_stable)
	.equ	VW_HZ,		0x11C
	.equ	VW_HT,		0x120
	.equ	VW_HESR,	0x124		@ health result: ESR at 100 kHz (float, ELCO)
	.equ	VW_HD,		0x128		@ D (float)
	.equ	VW_HCM,		0x12C		@ C, nF (float)
	.equ	VW_HVER,	0x130		@ verdict class 0 none, 1 GOOD, 2 CHECK, 3 BAD
	.equ	VW_HPE,		0x134		@ ESR, % of its limit
	.equ	VW_HPD,		0x138		@ D, % of its limit
	.equ	VW_HPC,		0x13C		@ C deviation, % (signed)
	.equ	VW_AFSN,	0x140		@ auto frequency catch: N, |Z|, first tick (vw_stable)
	.equ	VW_AFSZ,	0x144
	.equ	VW_AFST,	0x148
	.equ	VW_AFSET,	0x14C		@ the frequency we set last (vw_apply, vw_setfreq): V_FREQ
					@ different = changed by hand: auto frequency off, MANUAL
	.equ	VW_LFN,		0x150		@ L band find catch: N, |Z|, first tick (vw_stable)
	.equ	VW_LFZ,		0x154
	.equ	VW_LFT,		0x158
	.equ	VW_FOUND,	0x15C		@ L: a part seen since the item was set (lifting -> AUTO)
	.equ	VW_LPSEQ,	0x160		@ vw_lfind: the publish seen last
	.equ	VW_RPSEQ,	0x164		@ vw_rfind: the publish seen last
	.equ	VW_FED,		0x168		@ VW_WIN is an editor (vw_fed_open): FED_F, FED_L; 0 the health window
	.equ	FED_F,		1		@   the custom frequency
	.equ	FED_L,		2		@   the custom level
	.equ	LVL_MIN,	10		@ the custom level, hundredths of a volt: what the amplitude
	.equ	LVL_MAX,	110		@   calibration sweeps (amp.s amp_ladder, 0.05 .. 1.1 V)
	.equ	LVL_MAXC,	20		@   and with a capacitor on the probes, no offset
	.equ	F_LVL02,	0x3E4CCCCD
	.equ	F_LVL035,	0x3EB33333
	.equ	LVL_MAXO,	35		@   and with the offset (its pass; peak 0.495 V: no reverse voltage)
	.equ	VW_FVAL,	0x16C		@ the editor's value: Hz (6 digits) / hundredths of a volt
	.equ	VW_FCUR,	0x170		@ its cursor: digit 0..5 from the left / 0 tenths, 1 hundredths
	.equ	VW_FKEY,	0x174		@ the mask of a long key still held (FREQ / LEVEL: the editor it opened), 0 none
	.equ	VW_FDIG,	0x1A4		@ the custom frequency's digit changed last (0..5); valid with MF_CUST not 0
	.equ	VW_BUSY,	0x178		@ label: MEASURING... (vw_busy)
	.equ	VW_BPSEQ,	0x17C		@ vw_busy: the publish seen last
	.equ	VW_BN,		0x180		@ vw_busy catch: N, |Z|, first tick (vw_stable)
	.equ	VW_BZ,		0x184
	.equ	VW_BT,		0x188
	.equ	VW_BST,		0x18C		@ vw_busy: 0 no part, 1 measuring, 2 ready
	.equ	VW_BFREQ,	0x190		@ vw_busy: frequency / range / item the state is for
	.equ	VW_BRNG,	0x194
	.equ	VW_BITEM,	0x198
	.equ	VW_BT0,		0x19C		@ vw_busy: tick the dots count from
	.equ	VW_BCHG,	0x1A0		@ vw_busy: tick of the last setting change
	.equ	VW_FIND,	0x1A8		@ 1: Func set by the finder (lifting -> Func AUTO)
	.equ	VW_FN,		0x1B0		@ finder catch: N, |Z|, first tick (vw_stable)
	.equ	VW_FZ,		0x1B4
	.equ	VW_FT,		0x1B8
	.equ	VW_FPSEQ,	0x1BC		@ vw_finder: the publish seen last
	.equ	VW_FTICK,	0x1C0		@ vw_finder: tick of its switch
	.equ	VW_FOPN,	0x1C4		@ vw_finder: open publishes in a row
	.equ	VW_FCLS,	0x1C8		@ vw_finder: the class being caught
	.equ	VW_MTXT,	0x1CC		@ 32 bytes: mode name with its colour commands (vw_mode_text)
	.equ	VW_HGR,		0x100		@ health: ELCO grade 0 Standard, 1 Low ESR (window field 6; own word: 0x1EC is VW_CKB)
	.if	VW_WIN != CT_VWIN - OWN_PICK || VW_SEC != CT_VSEC - OWN_PICK || VW_FIND != CT_VFIND - OWN_PICK
	.error	"own.inc CT_*"
	.endif
	.equ	VW_END,		0x1EC		@ the checker's block (VW_CKB) from here
	.equ	IDX_CERAMIC,	2		@ vl_c: ELCO, TANTAL, CERAMIC, FILM, AUTO
	.if	VW_END > PICK_SIZE
	.error	"view.s: state larger than PICK_SIZE"
	.endif
	@ part list: .word count; items of 6 words: name, Hz, level, bias, circuit, flags
	.equ	L_N,		0
	.equ	L_ITEMS,	4
	.equ	IT_NAME,	0
	.equ	IT_FREQ,	4
	.equ	IT_CIRC,	8
	.equ	IT_FLAGS,	12
	.equ	IT_SIZE,	16
	.equ	F_AUTOF,	2		@ frequency from the value
	.equ	F_HEALTH,	4		@ the ESR health check
	.equ	VC_HEALTH,	5		@ cycle entry: C:HEALTH (VW_SEC 2)
	.equ	HT_ELCO,	0		@ health types: vl_health items, vw_htype, vw_dtab rows
	.equ	HT_TANT,	1
	.equ	HT_X7R,		2
	.equ	HTY_GOOD,	0		@ vw_htype: C within +-good % GOOD,
	.equ	HTY_BAD,	1		@   below -bad % BAD
	.equ	HTY_V,		2		@ field 5 of the window: 1 the rated voltage, 2 the case (TANTAL)
	.equ	HTY_X,		3		@ extra steps (HX_*)
	.equ	HX_ESR,		1		@ ESR at 100 kHz first
	.equ	HX_LEAK,	2		@ leak step (C 100 nF and up)
	.equ	HX_HF,		4		@ D at 10 kHz (C 1 nF .. 1 uF)
	.equ	HS_ESR,		1		@ steps (VW_HPLAN)
	.equ	HS_CD,		2
	.equ	HS_LEAK,	3
	.equ	HS_HF,		4
	.equ	HC_C,		0		@ checks: value, ESR, loss, leakage, loss at 10 kHz
	.equ	HC_ESR,		1
	.equ	HC_D,		2
	.equ	HC_LEAK,	3
	.equ	HC_HF,		4
	.equ	N_HC,		5
	.equ	N_CASES,	7
	.equ	HT_PET,		5
	.equ	N_TG,		7		@ tan_cg points
	.equ	LB_TOP,		0x1000		@ vw_label: y from the top, centred in x
	.equ	LV1,		0x3DCCCCCD	@ 0.1 V
	.equ	LV2,		0x3E4CCCCD	@ 0.2 V (v1.02.14, was 0.3 V)
	.equ	LV6,		0x3F19999A	@ 0.6 V
	.equ	B5,		0x3F000000	@ bias 0.5 V
	.equ	CA,		0		@ circuit auto
	.equ	CS,		1		@ series
	.equ	CP,		2		@ parallel
	.equ	N_VOLTS,	14
	.equ	N_CG,		13

	.section .text.own.view,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ own_vw_key - in place of fn_08009400 (ctl.s key_step, an event in the slot). While the Cal.
@   amplitude screen is open (ampui.s au_key answers 1) the event is consumed here.
@ ----------------------------------------------------------------------------
	.global	own_vw_key
	.thumb_func
	.type	own_vw_key, %function
own_vw_key:
	push	{r3, r4, r5, r6, r7, lr}
	bl	au_key			@ the Cal. amplitude screen takes every key but power (ampui.s)
	cmp	r0, #0
	bne	.Lk_eat
	ldr	r4, =OWN_PICK
	ldr	r0, =V_KEY_CODE
	ldrh	r5, [r0]		@ r5 = code
	ldrh	r6, [r0, #2]		@ r6 = mask
	ldr	r0, =V_SCREEN
	ldr	r7, [r0]
	cmp	r7, #2
	bne	.Lk_scr
	cmp	r6, #KEY_0400		@ HOLD on the checker: the Sorting dialog
	bne	.Lk_ck
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lk_ck
	movs	r0, #VW_SORT
	str	r0, [r4, #VW_CMPGO]
	b	.Lk_eat
.Lk_ck:
	mov	r0, r5			@ the checker (compare screen)
	mov	r1, r6
	bl	ck_key
	cmp	r0, #0
	bne	.Lk_eat
	b	.Lk_pass
.Lk_scr:
	cmp	r7, #3
	bne	.Lk_not3
	cmp	r6, #KEY_0400		@ settings: HOLD in the Sorting dialog: the checker at once
	bne	.Lk_s3
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lk_s3
	ldr	r0, =V_DIALOG
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lk_s3
	ldr	r0, =V_DISP_A8
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lk_s3
	movs	r0, #VW_NOW
	str	r0, [r4, #VW_CMPGO]
	b	.Lk_eat
.Lk_s3:
	cmp	r5, #KEY_CODE_HELD	@ settings: long OK in the Sorting dialog (menu item 0)
	bne	.Lk_pass
	cmp	r6, #KEY_OK
	bne	.Lk_pass
	ldr	r0, =V_DIALOG
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lk_pass
	ldr	r0, =V_DISP_A8
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lk_pass
	movs	r0, #1
	str	r0, [r4, #VW_CMPGO]	@ the compare screen once the dialog has closed
	b	.Lk_pass
.Lk_not3:
	cmp	r7, #1
	bne	.Lk_pass
	ldr	r0, [r4, #VW_FKEY]
	cbz	r0, .Lk_nosw
	cmp	r6, r0			@ the long FREQ / LEVEL that acted: its held events
	bne	.Lk_fkend		@ and its release eaten
	cmp	r5, #KEY_CODE_SHORT
	beq	.Lk_fkend
	cmp	r5, #KEY_CODE_REL
	bne	.Lk_eat
	movs	r0, #0
	str	r0, [r4, #VW_FKEY]
	b	.Lk_eat
.Lk_fkend:
	movs	r0, #0
	str	r0, [r4, #VW_FKEY]
.Lk_nosw:
	ldr	r0, [r4, #VW_WIN]
	cbz	r0, .Lk_swal
	movs	r0, #VW_WIN
	bl	vw_obj
	cbz	r0, .Lk_swal		@ the window was lost
	ldr	r0, [r4, #VW_FED]
	cbz	r0, .Lk_hwin
	bl	vw_fed_key		@ the frequency editor: r0 = 1 eaten, 0 passed on
	cmp	r0, #0
	beq	.Lk_pass
	b	.Lk_eat
.Lk_hwin:
	bl	vw_win_key		@ r0 = 1: eaten, 2: closed, the key as on the screen
	cmp	r0, #0
	beq	.Lk_pass
	cmp	r0, #2
	beq	.Lk_swal
	b	.Lk_eat
.Lk_swal:
	ldr	r1, [r4, #VW_SWAL]
	cbz	r1, .Lk_main
	cmp	r6, #KEY_OK
	bne	.Lk_swal_end
	cmp	r5, #KEY_CODE_SHORT
	beq	.Lk_swal_end
	cmp	r5, #KEY_CODE_REL
	bne	.Lk_eat			@ the long OK still held
	movs	r1, #0
	str	r1, [r4, #VW_SWAL]	@ its release: eaten, the mark ends
	b	.Lk_eat
.Lk_swal_end:
	movs	r1, #0
	str	r1, [r4, #VW_SWAL]
.Lk_main:
	cmp	r6, #KEY_2000
	bne	.Lk_m1
	cmp	r5, #KEY_CODE_HELD
	bne	.Lk_m2
	movs	r0, #FED_F		@ long FREQ: the custom frequency
.Lk_fed:
	bl	vw_fed_open
	str	r6, [r4, #VW_FKEY]	@ the held key repeats and its release: eaten
	b	.Lk_eat
.Lk_m1:
	cmp	r6, #KEY_0080
	bne	.Lk_m3
	cmp	r5, #KEY_CODE_HELD
	beq	.Lk_long		@ long RANGE: AUTO (on HEALTH the health window again)
	b	.Lk_m2
.Lk_m3:
	cmp	r6, #KEY_0800
	bne	.Lk_m2
	cmp	r5, #KEY_CODE_HELD
	bne	.Lk_m2
	movs	r0, #FED_L		@ long LEVEL: the custom level
	b	.Lk_fed
.Lk_m2:
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lk_pass
	cmp	r6, #KEY_0040
	beq	.Lk_sec
	cmp	r6, #KEY_0200
	beq	.Lk_func
	cmp	r6, #KEY_0080
	beq	.Lk_range
	cmp	r6, #KEY_OK
	beq	.Lk_ok
	cmp	r6, #KEY_UP
	beq	.Lk_up
	cmp	r6, #KEY_0020
	beq	.Lk_dn
	cmp	r6, #KEY_0004
	beq	.Lk_pg
	cmp	r6, #KEY_0010
	beq	.Lk_pg
	b	.Lk_pass
.Lk_pg:
	bl	vw_hview		@ LEFT / RIGHT on the result: the page before / after, around
	cmp	r0, #0			@ none: the vendor's cursor
	beq	.Lk_pass
	ldrb	r1, [r4, #VW_HNC]
	adds	r1, r1, #1		@ pages
	ldr	r0, [r4, #VW_HPG]
	add	r0, r0, r1
	cmp	r6, #KEY_0004
	ite	eq
	addeq	r0, r0, #1
	subne	r0, r0, #1
	udiv	r2, r0, r1
	mls	r0, r2, r1, r0
	str	r0, [r4, #VW_HPG]
	bl	own_vw_paint
	b	.Lk_eat
.Lk_sec:				@ (a mode AUTO found goes back to AUTO on a lift all the same:
	bl	vw_sec_next		@   only the Func key makes a mode the user's own)
	b	.Lk_eat
.Lk_func:
	movs	r0, #0
	str	r0, [r4, #VW_FIND]	@ the user's own pick: it stays
	str	r0, [r4, #VW_SEC]	@ a new Func starts with its value alone
	ldr	r0, [r4, #VW_LIST]
	str	r0, [r4, #VW_OLDL]
	bl	fn_08009400		@ the vendor's Func key
	bl	vw_enter		@ a C / L list: its first item (C: ELCO)
	pop	{r3, r4, r5, r6, r7, pc}
.Lk_range:
	bl	vw_list
	movs	r1, #1
	cmp	r0, #0
	beq	.Lk_rnext		@ no part list: our range cycle
	bl	vw_step
	b	.Lk_eat
.Lk_up:
	movs	r7, #1
	b	.Lk_updn
.Lk_dn:
	mov	r7, #-1
.Lk_updn:
	ldr	r0, =V_DISP_A8
	ldr	r0, [r0]
	cmp	r0, #3
	bne	.Lk_pass		@ the cursor not on RANGE
	bl	vw_list
	mov	r1, r7
	cmp	r0, #0
	beq	.Lk_rnext
	bl	vw_step
	b	.Lk_eat
.Lk_rnext:
	ldr	r0, =V_FUNC		@ Func AUTO: no RANGE before a part is found
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lk_eat
	mov	r0, r1
	bl	vw_rnext
	b	.Lk_eat
.Lk_long:
	bl	vw_item
	cbz	r0, .Lk_auto
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lk_auto
	bl	vw_win_open
	b	.Lk_eat
.Lk_auto:
	bl	vw_goauto
	b	.Lk_eat
.Lk_ok:
	bl	vw_item
	cmp	r0, #0
	beq	.Lk_pass
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lk_pass
	bl	vw_win_open		@ the health values again
.Lk_eat:
	ldr	r0, =V_KEY_CODE
	movs	r1, #0
	strh	r1, [r0]		@ the event is consumed
	pop	{r3, r4, r5, r6, r7, pc}
.Lk_pass:
	pop	{r3, r4, r5, r6, r7, lr}
	b.w	fn_08009400

@ ----------------------------------------------------------------------------
@ vw_win_key - the input window open; r5 = code, r6 = mask (own_vw_key's) -> r0 = 1 eaten,
@   0 passed on (the power key, after the window is closed).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_win_key, %function
vw_win_key:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lw_pw
	cmp	r6, #KEY_0040
	beq	.Lw_leave
	cmp	r6, #KEY_0080
	beq	.Lw_leave		@ RANGE: the next type (its window)
	cmp	r6, #KEY_0200
	bne	.Lw_pw
.Lw_leave:
	bl	vw_win_close		@ secondary / Func: the window closed, the mode changes
	movs	r0, #2
	pop	{r4, pc}
.Lw_pw:
	cmp	r6, #KEY_POWER
	bne	.Lw_ok
	bl	vw_win_close
	movs	r0, #0
	pop	{r4, pc}
.Lw_ok:
	cmp	r6, #KEY_OK
	bne	.Lw_short
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lw_long
	ldr	r0, [r4, #VW_HC]
	cmp	r0, #0
	beq	.Lw_eat			@ C 0: not started
	bl	vw_win_close
	bl	vw_hstart		@ the check runs
	bl	own_vw_paint
	b	.Lw_eat
.Lw_long:
	cmp	r5, #KEY_CODE_HELD
	bne	.Lw_eat
	bl	vw_win_close		@ cancelled
	movs	r0, #1
	str	r0, [r4, #VW_SWAL]	@ the rest of this long press is eaten
	b	.Lw_eat
.Lw_short:
	cmp	r5, #KEY_CODE_SHORT
	bne	.Lw_eat
	ldr	r0, [r4, #VW_HCUR]
	cmp	r6, #KEY_0004
	bne	.Lw_left
	bl	vw_needv
	cmp	r0, #0
	ite	ne
	movne	r1, #5			@ the last field: 5 the voltage / case, else 4 the unit,
	moveq	r1, #4
	ldr	r2, [r4, #VW_CH]
	cmp	r2, #HT_TANT
	it	ls
	movls	r1, #7			@ ELCO / TANTAL: 7 the Bias (v1.02.17; ELCO 6 the grade)
	ldr	r0, [r4, #VW_HCUR]
	cmp	r0, r1
	it	lo
	addlo	r0, r0, #1
	cmp	r0, #6
	bne	.Lw_cur
	cmp	r2, #HT_ELCO
	it	ne
	movne	r0, #7			@ TANTAL: no grade, 5 -> 7
	b	.Lw_cur
.Lw_left:
	cmp	r6, #KEY_0010
	bne	.Lw_ud
	cmp	r0, #0
	it	hi
	subhi	r0, r0, #1
	cmp	r0, #6
	bne	.Lw_cur
	ldr	r2, [r4, #VW_CH]
	cmp	r2, #HT_ELCO
	it	ne
	movne	r0, #5			@ TANTAL: 7 -> 5
.Lw_cur:
	str	r0, [r4, #VW_HCUR]
	b	.Lw_draw
.Lw_ud:
	cmp	r6, #KEY_UP
	ite	eq
	moveq	r1, #1
	movne	r1, #-1
	beq	.Lw_change
	cmp	r6, #KEY_0020
	bne	.Lw_eat
.Lw_change:
	cmp	r0, #4
	blo	.Lw_digit
	bhi	.Lw_volt
	ldr	r0, [r4, #VW_HU]	@ the unit: uF nF pF, around
	adds	r0, r0, r1
	cmp	r0, #0
	it	lt
	movlt	r0, #2
	cmp	r0, #3
	it	ge
	movge	r0, #0
	str	r0, [r4, #VW_HU]
	b	.Lw_draw
.Lw_volt:
	cmp	r0, #7
	bne	.Lw_v6
	ldr	r2, =OWN_MAN		@ the Bias: OFF <-> ON
	ldr	r0, [r2, #MN_HB]
	eor	r0, r0, #1
	str	r0, [r2, #MN_HB]
	b	.Lw_draw
.Lw_v6:
	cmp	r0, #6
	bne	.Lw_v5
	ldr	r0, [r4, #VW_HGR]	@ the grade: Standard / Low ESR
	eor	r0, r0, #1
	str	r0, [r4, #VW_HGR]
	b	.Lw_draw
.Lw_v5:
	mov	r2, r1
	bl	vw_needv		@ the voltage (1) or the case (2): the next / previous one, around
	cmp	r0, #2
	ite	eq
	moveq	r3, #VW_HCASE
	movne	r3, #VW_HV
	ite	eq
	moveq	r12, #N_CASES
	movne	r12, #N_VOLTS
	ldr	r0, [r4, r3]
	adds	r0, r0, r2
	it	lt
	addlt	r0, r0, r12
	cmp	r0, r12
	it	ge
	movge	r0, #0
	str	r0, [r4, r3]
	b	.Lw_draw
.Lw_digit:
	ldr	r2, =vw_pow10
	rsb	r0, r0, #3
	ldr	r2, [r2, r0, lsl #2]	@ r2 = the digit's weight
	ldr	r3, [r4, #VW_HC]
	udiv	r0, r3, r2
	movs	r12, #10
	udiv	r12, r0, r12
	add	r12, r12, r12, lsl #2
	sub	r0, r0, r12, lsl #1	@ r0 = the digit
	mls	r3, r0, r2, r3		@ C without it
	adds	r0, r0, r1
	cmp	r0, #0
	it	lt
	movlt	r0, #9
	cmp	r0, #10
	it	ge
	movge	r0, #0
	mla	r3, r0, r2, r3
	str	r3, [r4, #VW_HC]
.Lw_draw:
	bl	vw_win_draw
.Lw_eat:
	movs	r0, #1
	pop	{r4, pc}

@ vw_shown_row - r0 = the display row the one-reading screen shows: VW_SEC (0 the main value, 1 the
@   secondary); C:HEALTH (VW_SEC 2): ELCO row 1 (its ESR), the other types row 0 (C). Changes r0, r1.
	.thumb_func
	.type	vw_shown_row, %function
vw_shown_row:
	ldr	r1, =OWN_PICK
	ldr	r0, [r1, #VW_SEC]
	cmp	r0, #2
	bne	.Lsr_out
	push	{r4, lr}
	bl	vw_hx
	and	r0, r0, #HX_ESR		@ ELCO / TANTAL: row 1 (their ESR first)
	pop	{r4, pc}
.Lsr_out:
	bx	lr

@ vw_hx - r0 = the extra steps (HTY_X) of the type VW_CH. Changes r0, r1.
	.thumb_func
	.type	vw_hx, %function
vw_hx:
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	ldr	r1, =vw_htype
	add	r1, r1, r0, lsl #2
	ldrb	r0, [r1, #HTY_X]
	bx	lr

@ ----------------------------------------------------------------------------
@ vw_circ - screens 1 and 2: the series / parallel icon has a coil in place of the capacitor while the main
@   row is L (V_MAIN_ROW 3), whoever set its picture (long SPEED, dset.s ds_circuit, the screen's build).
@   The icon's object: word +0x24 = its picture. AAPCS.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_circ, %function
vw_circ:
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	subs	r0, r0, #1
	cmp	r0, #1
	bhi	.Lvc_out
	ldr	r0, =0x200001E4
	ldr	r0, [r0]
	cbz	r0, .Lvc_out
	ldr	r2, [r0, #0x24]
	ldr	r3, =V_MAIN_ROW
	ldrb	r3, [r3]
	cmp	r3, #3
	ite	eq
	ldreq	r3, =vc_tab			@ L: the capacitor's picture -> the coil's
	ldrne	r3, =vc_tab + 8			@ else back
	ldr	r1, [r3]
	cmp	r1, r2
	beq	1f
	ldr	r1, [r3, #4]
	cmp	r1, r2
	bne	.Lvc_out			@ AUTO, or right already
	adds	r3, r3, #4
1:	ldr	r1, [r3, #8]
	b.w	fn_08021c14
.Lvc_out:
	bx	lr
	.ltorg

	.section .rodata.own.circ,"a",%progbits
	.p2align 2
vc_tab:	.word	d_0803cff4, d_0803d224		@ series, parallel
	.word	vc_ser, vc_par			@   with a coil
	.word	d_0803cff4, d_0803d224
vc_ser:	.word	0x02c0ad09, pk_coils_n, pk_coils	@ cf 9, 43 x 22, packed (pics.s)
vc_par:	.word	0x02c0ad09, pk_coilp_n, pk_coilp
	.previous

@ ----------------------------------------------------------------------------
@ own_vw_step - every main-loop pass (ctl_loop, after key_step): the compare screen after a long
@   OK in the Sorting dialog; our objects forgotten off screen 1; the frequency from the value.
@ ----------------------------------------------------------------------------
	.global	own_vw_step
	.thumb_func
	.type	own_vw_step, %function
own_vw_step:
	push	{r4, lr}
	ldr	r0, =OWN_CONT		@ (the continuity tester holds its own)
	ldr	r0, [r0]
	cbnz	r0, 1f
	bl	lvl_step		@ the level by the part (every screen)
	bl	vw_circ
1:
	ldr	r4, =OWN_PICK
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	beq	.Ls_1
	movs	r1, #0
	str	r1, [r4, #VW_WIN]	@ off screen 1 every object of ours is gone
	str	r1, [r4, #VW_INFO1]
	str	r1, [r4, #VW_INFO2]
	str	r1, [r4, #VW_HSET]
	str	r1, [r4, #VW_PG1]
	str	r1, [r4, #VW_PG2]
	str	r1, [r4, #VW_PGL]
	str	r1, [r4, #VW_FED]
	str	r1, [r4, #VW_BUSY]
	ldr	r1, [r4, #VW_CMPGO]
	cmp	r1, #0
	beq	.Ls_out
	cmp	r1, #VW_SORT
	beq	.Ls_sort
	cmp	r0, #3
	bne	.Ls_cg_end
	cmp	r1, #VW_NOW
	beq	.Ls_cg_now		@ HOLD in the Sorting dialog: ds_screen closes it
	ldr	r1, =V_DIALOG
	ldr	r1, [r1]
	cmp	r1, #0
	bne	.Ls_out			@ the dialog still open
.Ls_cg_now:
	movs	r1, #0
	str	r1, [r4, #VW_CMPGO]
	movs	r0, #2
	bl	ds_screen		@ the compare screen (dset.s)
	b	.Ls_out
.Ls_cg_end:
	movs	r1, #0
	str	r1, [r4, #VW_CMPGO]
	b	.Ls_out
.Ls_sort:				@ HOLD on the checker: the settings screen, next pass the dialog
	cmp	r0, #2
	bne	.Ls_sort3
	movs	r0, #3
	bl	ds_screen
	b	.Ls_out
.Ls_sort3:
	cmp	r0, #3
	bne	.Ls_cg_end
	movs	r1, #0
	str	r1, [r4, #VW_CMPGO]
	bl	own_sort_open
	b	.Ls_out
.Ls_1:
	ldr	r0, =V_ROOT		@ the hidden row's unit picture kept hidden
	ldr	r0, [r0]		@ (AUTO, unclipping: the secondary theta's degree sign showed
	cbz	r0, .Ls_unit		@ for a moment under "----", shown by a vendor update after
	bl	vw_shown_row		@ the last paint)
	eor	r0, r0, #1
	ldr	r1, =V_UNITS
	ldr	r0, [r1, r0, lsl #2]
	bl	vw_hide
.Ls_unit:
	movs	r1, #0
	str	r1, [r4, #VW_CMPGO]
	bl	vw_manual		@ a setting changed by hand since our last pass: MANUAL
	bl	vw_enter		@ a list not entered yet (start-up: VW_OLDL 0, or a mode changed
					@ another way): its first item, C: ELCO
	bl	vw_bauto		@ the offset: off when the part comes off; the health check's (v1.02.17)
	bl	vw_bred			@ the OFFSET value white on red while an offset is on
	bl	vw_lred			@ the LEVEL value on amber while a capacitor holds it down
	bl	vw_rblue		@ the RANGE value on darker blue while a hand-picked type stays
	bl	vw_mains		@ the Mains setting changed: 100 <-> 120 Hz (v1.02.18)
	bl	vw_finder		@ Func AUTO: R / C / L by the part
	bl	vw_slow			@ FAST (v1.02.13): no level check, auto frequency, L band hunt
	cbz	r0, .Ls_fast1
	bl	vw_lcfind		@ C / L: the level check (before auto frequency)
	bl	vw_autofreq
.Ls_fast1:
	bl	vw_hstep		@ the health check
	bl	vw_slow
	cbz	r0, .Ls_fast2
	bl	vw_lfind		@ L: AUTO finds the band
.Ls_fast2:
	bl	vw_rfind		@ R: AUTO locks the range (FAST: without the level check)
	bl	vw_busy			@ MEASURING... until the reading is final
.Ls_out:
	movs	r0, #1			@ every screen: our own changes are no hand change
	bl	vw_msnap
	pop	{r4, pc}

@ vw_slow - r0 = 0 at speed FAST (2), else 1: FAST is zombu4's quick reading without our level
@   check, auto frequency and L band hunt (v1.02.13). Changes r0.
	.thumb_func
	.type	vw_slow, %function
vw_slow:
	ldr	r0, =V_SPEED
	ldr	r0, [r0]
	subs	r0, r0, #2
	it	ne
	movne	r0, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ Manual means manual: each Func starts AUTO; a hand change of RANGE, FREQ,
@   LEVEL or OFFSET (keys, the frequency editor, USB) turns MANUAL on (OWN_MAN MN_ON): no
@   automatic change at all (vw_rfind, vw_lfind, vw_autofreq stop; vw_busy waits for none of them),
@   but the finder goes on (vw_finder). The Func key (V_FUNC changed), RANGE back to
@   AUTO (R / Z: V_RANGE 0) or a lift in a mode the finder chose turn it off; a RANGE item in C (part
@   type, a preset) too, an L band by hand turns it on. Found by a snapshot of the settings taken at the end of every
@   own_vw_step (vw_msnap): what differs at the next pass was changed by hand.
@ vw_msnap - r0 = 1: the snapshot taken; 0: r0 = index in vw_mtab of the first setting that
@   differs from it (7: none). Changes r0..r3, r12.
	.equ	MN_ON,		0		@ 0 AUTO, 1 MANUAL, MN_BIAS MANUAL only by the hand offset
	.equ	MN_BIAS,	2		@   (1.02.53: back to AUTO when the offset goes off)
	.equ	MN_SNAP,	4		@ 7 words, as vw_mtab
	.equ	MN_PIC,		0x20		@ the tag's picture object
	.equ	MN_TAG,		0x24		@ the picture in it (vw_apic / vw_mpic)
	.equ	VW_MPIC,	OWN_MAN + MN_PIC - OWN_PICK	@ (as a vw_obj offset)
	.equ	MN_CPIC,	0x28		@ the OFFSET value label made red (vw_bred, v1.02.17)
	.equ	MN_RPIC,	0x2C		@ the RANGE value label made blue (vw_rblue, v1.02.45)
	.equ	MN_BPART,	0x30		@ a part seen with the offset on: 1 + the open readings since in the bias wait (vw_bauto)
	.equ	MN_BSEQ,	0x34		@ the publish vw_bauto saw last (MF_PSEQ)
	.equ	V_MAXV,		0x200011CA	@ ADC1 maximum, minimum; ADC2's at +8
	.equ	BA_N,		3		@ vw_bauto: open readings in a row, the last one ends the offset
	.equ	MN_HB,		0x38		@ health window: DC offset 0 OFF, 1 ON (ELCO / TANTAL; until power-off)
	.equ	MN_WL3,		0x3C		@ health window: its DC offset line (label)
	.equ	VW_CPIC,	OWN_MAN + MN_CPIC - OWN_PICK
	.equ	VW_RPIC,	OWN_MAN + MN_RPIC - OWN_PICK
	.global	vw_msnap		@ also amp.s (the settings put back after the amplitude sweep)
	.thumb_func
	.type	vw_msnap, %function
vw_msnap:
	push	{r4, lr}
	ldr	r1, =vw_mtab
	ldr	r2, =OWN_MAN + MN_SNAP
	movs	r3, #0
.Lms_next:
	ldr	r12, [r1, r3, lsl #2]
	ldr	r12, [r12]
	cbz	r0, .Lms_cmp
	str	r12, [r2, r3, lsl #2]
	b	.Lms_inc
.Lms_cmp:
	ldr	r4, [r2, r3, lsl #2]
	cmp	r4, r12
	bne	.Lms_out
.Lms_inc:
	adds	r3, r3, #1
	cmp	r3, #7
	blo	.Lms_next
.Lms_out:
	mov	r0, r3
	pop	{r4, pc}

@ vw_manual - MN_ON from the first setting changed since the snapshot (Func 0, list / item 1-2,
@   range 3, frequency / level / bias 4-6). Changes r0..r3, r12.
	.thumb_func
	.type	vw_manual, %function
vw_manual:
	push	{r4, lr}
	ldr	r4, =OWN_MAN
	ldr	r0, [r4, #MN_SNAP + 16]	@ (its frequency: 0 = no snapshot yet, the start)
	cbz	r0, .Lmn_out
	movs	r0, #0
	bl	vw_msnap
	ldr	r2, =OWN_PICK
	cmp	r0, #7
	beq	.Lmn_out		@ nothing changed
	cbnz	r0, 1f
	str	r0, [r2, #VW_FIND]	@ another Func by key or USB: the user's own
	b	.Lmn_off
1:	cmp	r0, #3
	itt	hs			@ the finder: the part has to be seen with the new setting first, then an
	movhs	r1, #0x80000000		@   open reading is a lift (1 Mohm at 100 kHz reads open)
	strhs	r1, [r2, #VW_FOPN]
	bhi	.Lmn_fl			@ FREQ / LEVEL / OFFSET by hand
	blo	.Lmn_item
	ldr	r1, =V_RANGE		@ R / Z: RANGE back to AUTO, or a range by hand
	ldr	r1, [r1]
	cbz	r1, .Lmn_off
	b	.Lmn_on
.Lmn_fl:
	ldr	r1, =V_FUNC		@ Func Z: AUTO is the range only: its frequency,
	ldr	r1, [r1]		@ level and offset are the user's test conditions, no MANUAL
	cmp	r1, #4
	beq	.Lmn_out
	cmp	r0, #6
	bne	.Lmn_free		@ FREQ / LEVEL: MANUAL (1)
	ldr	r1, [r4, #MN_ON]	@ OFFSET only (1.02.53): MN_BIAS, MANUAL until
	cmp	r1, #1			@   the offset goes off again (a lift, vw_bauto, or OFFSET by hand):
	beq	.Lmn_out		@   then AUTO; MANUAL from another change stays MANUAL
	ldr	r3, =V_BIAS
	ldr	r3, [r3]
	cbz	r3, .Lmn_off
	movs	r1, #MN_BIAS
	b	.Lmn_set
.Lmn_item:
	ldr	r1, [r2, #VW_LIST]	@ RANGE picked an item: a C part type is a preset (AUTO),
	ldr	r3, =vl_l		@ an L band is manual, L AUTO is AUTO
	cmp	r1, r3
	bne	.Lmn_off
	ldr	r1, [r2, #VW_CH]
	cbz	r1, .Lmn_off
	b	.Lmn_on
.Lmn_free:				@ R: a range vw_rfind locked fits the level it was found at and nobody chose
	ldr	r3, =V_RANGE		@   it: the meter ranges by itself again (else a higher LEVEL reads 0L)
	ldr	r0, [r3]
	cbz	r0, .Lmn_on
	ldr	r1, [r2, #VW_RLR]
	cmp	r0, r1
	bne	.Lmn_on
	movs	r0, #0
	str	r0, [r3]		@ (eng_meas.c ranges anew when it changes)
	str	r0, [r2, #VW_RLZ]	@ no lock
.Lmn_on:
	movs	r1, #1
	b	.Lmn_set
.Lmn_off:
	movs	r1, #0
.Lmn_set:
	str	r1, [r4, #MN_ON]
.Lmn_out:				@ the small AUTO / MANUAL tag above the RANGE title
	movw	r0, #VW_MPIC		@   (the RANGE field itself never says either)
	bl	vw_mkpic
	movs	r4, r0
	beq	.Lmn_ret
	mov	r0, r4
	bl	vw_show			@ (the compare screen hides it)
	ldr	r2, =OWN_MAN
	ldr	r1, =vw_apic
	ldr	r0, [r2, #MN_ON]
	cbz	r0, .Lmn_src
	ldr	r1, =vw_mpic
.Lmn_src:
	ldr	r0, [r2, #MN_TAG]
	cmp	r0, r1
	beq	.Lmn_ret		@ set already: no redraw
	str	r1, [r2, #MN_TAG]
	mov	r0, r4
	bl	fn_08021c14
.Lmn_ret:
	pop	{r4, pc}

@ vw_mkpic - r0 = vw_obj offset of a tag's picture object (VW_MPIC): r0 = the object; made
@   on the root when gone (bottom middle, x 120, y -49: over the RANGE column x 240-320, its bottom
@   3 px above the bottom bar), the word after its own (the picture shown) then 0; 0: no root.
@   The object centers itself again when its picture changes. Changes r0..r3, r12.
	.thumb_func
	.type	vw_mkpic, %function
vw_mkpic:
	push	{r4, r5, r6, lr}
	mov	r5, r0
	bl	vw_obj
	movs	r4, r0
	bne	.Lmk_out
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cbz	r0, .Lmk_out
	bl	fn_0802122c		@ a picture object on the root
	movs	r4, r0
	beq	.Lmk_out
	ldr	r1, =OWN_PICK
	add	r1, r1, r5
	movs	r2, #0
	strd	r4, r2, [r1]		@ no picture in it yet
	movs	r1, #5
	movs	r2, #120
	mvn	r3, #48
	bl	fn_08023170
.Lmk_out:
	mov	r0, r4
	pop	{r4, r5, r6, pc}

@ vw_bred - the OFFSET value in white on red while an offset is on (v1.02.17: DC on the
@   part, red clip +): the vendor's value label (V_OFFVAL, ui_41.s) gets an opaque red background (radius 3,
@   padding 2), a clear one again at 0. MN_CPIC = the label made red (0: none; cleared with the root,
@   own_vw_root vw_lbls). Changes r0..r3, r12.
	.equ	V_OFFVAL,	0x20005A00	@ the OFFSET field's value label (0x200059F8[2])
	.thumb_func
	.type	vw_bred, %function
vw_bred:
	ldr	r0, =V_OFFVAL
	ldr	r0, [r0]
	ldr	r1, =V_BIAS
	ldr	r1, [r1]
	movs	r2, #MN_CPIC
	ldr	r3, =0xD82020		@ red
	b	vw_lbg

@ vw_lred - the LEVEL value white on amber while the meter holds the level below the one set, because the
@   part is a capacitor (lvl_step); it blinks for the first 2 s.
	.equ	V_LVLVAL,	0x200059FC	@ the LEVEL field's value label (0x200059F8[1])
	.thumb_func
	.type	vw_lred, %function
vw_lred:
	push	{r4, lr}
	bl	lvl_shown
	ldr	r4, =OWN_LVL
	ldr	r1, [r4, #LV_SET]
	subs	r1, r1, r0		@ not 0: held
	ldr	r3, =V_TICK
	ldr	r3, [r3]
	ldr	r2, [r4, #LV_CLS]	@ only for a capacitor (1, 2): the offset's 0.35 V with open probes or
	adds	r2, r2, #1		@   another part is no warning
	lsls	r2, r2, #30
	it	pl
	movpl	r1, #0
	cmp	r1, #0
	it	eq
	moveq	r0, #0
	ldr	r4, =OWN_ENG
	ldr	r2, [r4, #EN_LSH]
	cmp	r2, r0
	itt	ne			@ held at another level (0.2 -> 0.35 V too): it blinks again
	strne	r0, [r4, #EN_LSH]
	strne	r3, [r4, #EN_LT]
	ldr	r2, [r4, #EN_LT]
	subs	r2, r3, r2
	lsrs	r3, r2, #11		@ the first 2 s: 1/4 s amber, 1/4 s plain
	bne	1f
	lsls	r2, r2, #23
	it	mi
	movmi	r1, #0
1:	ldr	r0, =V_LVLVAL
	ldr	r0, [r0]
	movw	r2, #O_FUNC + MF_LPIC - O_MAN
	ldr	r3, =0xB06000		@ amber
	bl	vw_lbg
	pop	{r4, pc}

@ vw_rblue - the RANGE value label (RL_OBJ) on a darker blue while a part type picked by hand stays
@   (EN_PNAME, Func C; v1.02.45; shade between the upper row's blue and the
@   navy). MN_RPIC as MN_CPIC. Changes r0..r3, r12.
	.thumb_func
	.type	vw_rblue, %function
vw_rblue:
	ldr	r0, =0x20005A04		@ RL_OBJ (rlbl.s)
	ldr	r0, [r0]
	ldr	r1, =OWN_ENG
	ldr	r1, [r1, #EN_PNAME]
	ldr	r2, =V_FUNC
	ldr	r2, [r2]
	cmp	r2, #2
	it	ne
	movne	r1, #0
	movs	r2, #MN_RPIC
	ldr	r3, =0x1C4A82		@ darker blue, white text
	b	vw_lbg

@ vw_lbg - r0 = a vendor label (0: none), r1 = wanted (non-zero), r2 = its OWN_MAN word (the label
@   coloured, 0 none), r3 = 0xRRGGBB: an opaque background of that colour (radius 3, padding 2)
@   while wanted, a clear one again after. Changes r0..r3, r12.
	.thumb_func
	.type	vw_lbg, %function
vw_lbg:
	push	{r3, r4, r5, r6, r7, lr}
	mov	r7, r3
	movs	r4, r0
	beq	.Lbr_out
	cmp	r1, #0
	ite	ne
	movne	r5, r4
	moveq	r5, #0
	ldr	r6, =OWN_MAN
	add	r6, r6, r2
	ldr	r1, [r6]
	cmp	r1, r5
	beq	.Lbr_out		@ as it is drawn
	str	r5, [r6]
	mov	r0, r4
	cmp	r5, #0
	ite	ne
	movne	r1, #0xFF
	moveq	r1, #0
	movs	r2, #0
	bl	fn_08026592		@ background opacity: opaque / none
	cbz	r5, .Lbr_out
	ubfx	r0, r7, #16, #8
	ubfx	r1, r7, #8, #8
	uxtb	r2, r7
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_0802657a
	mov	r0, r4
	movs	r1, #3
	movs	r2, #0
	bl	fn_08026680		@ radius 3
	mov	r0, r4
	movs	r1, #2
	movs	r2, #0
	bl	fn_0802662a		@ padding 2
.Lbr_out:
	pop	{r3, r4, r5, r6, r7, pc}
	.ltorg

@ vw_bauto - the offset (V_BIAS) by itself (v1.02.17; one measuring mode): an offset is
@   only ever set by hand (OFFSET key) or by the health check (vw_hbias). An offset set by hand goes back
@   to 0 when the part comes off: a publish of a part (MN_BPART), then a publish of open probes (vw_is_open; the overload /
@   no-reading set counts as open, 1.02.50); during the bias wait (MF_BIASP != 0) only clean ones count, an open BA_N in a row;
@   also in MANUAL (the one automatic change MANUAL allows); never while gains are held over USB (GC_LOCK) or the amplitude sweep runs (AM_ST, B4). The health check with its Bias ON sets its own
@   (B5 while the check runs). Each change: measurement restart, the values redrawn. Changes r0..r3, r12, s0..s2.
	.thumb_func
	.type	vw_bauto, %function
vw_bauto:
	push	{r4, lr}
	ldr	r4, =OWN_MAN
	ldr	r0, =OWN_AMP		@ lyrc802 B4 2026-12-21: the amplitude sweep sets the offset itself
	ldr	r0, [r0, #AM_ST]	@   (offset pass): nothing here touches it while it runs, the
					@   health check's Bias ON included (1.02.80)
	cmp	r0, #0
	bne.w	.Lba_out
	bl	vw_hbias
	cbz	r0, .Lba_hand
	ldr	r2, =V_BIAS
	ldr	r3, [r2]
	cmp	r3, r1
	beq	.Lba_out		@ as the check wants it
	str	r1, [r2]		@ (the level: lvl_apply)
	b	.Lba_restart
.Lba_hand:
	ldr	r0, =V_BIAS
	ldr	r0, [r0]
	cbnz	r0, .Lba_on
	str	r0, [r4, #MN_BPART]	@ no offset: no part seen with it
	b	.Lba_out
.Lba_on:
	ldr	r0, =OWN_GC		@ gains held over USB: the host sets the offset, a reading that looks open does not
	ldr	r0, [r0, #GC_LOCK]
	cmp	r0, #0
	bne	.Lba_out
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #MN_BSEQ]
	cmp	r0, r1
	beq	.Lba_out		@ no new publish
	str	r0, [r4, #MN_BSEQ]
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lba_out		@ HOLD: the reading is not the probes'
	ldr	r0, =OWN_FUNC		@ while the DC still settles after a bias change (S4.4 wait) a published
	ldr	r0, [r0, #MF_BIASP]	@   transient can look open (0.1 V, 1.02.49): only readings with no ADC at a
	cbz	r0, .Lba_set		@   rail and ADC3 quiet count, and a lift needs BA_N of them in a row
	ldr	r2, =V_MAXV		@   (1.02.80; before, a lift was ignored for up to 11 s)
	ldrh	r0, [r2]
	ldrh	r1, [r2, #8]
	cmp	r0, r1
	it	lo
	movlo	r0, r1
	cmp	r0, #4080
	bhs	.Lba_out
	ldrh	r0, [r2, #2]
	ldrh	r1, [r2, #10]
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	cmp	r0, #16
	bls	.Lba_out
	ldrh	r0, [r2, #V_PP3 - V_MAXV]
	cmp	r0, #A3_OV
	bhi	.Lba_out
	b	.Lba_judge
.Lba_set:
	ldr	r0, =V_THETA
	ldr	r0, [r0]
	ldr	r1, =0xC3C80000		@ theta -400, the overload / no-reading set: open (1.02.50:
	cmp	r0, r1			@   a lift with the offset took 3-4 s; 1.02.19 made it neutral for a large
	beq	.Lba_open		@   ELCO charging after the offset went on: that is inside the bias wait)
.Lba_judge:
	bl	vw_is_open
@ a capacitor is "open" to vw_is_open in R (theta) and L, so its lift
	ldr	r1, =OWN_LVL		@   left the offset on: lvl_step knows it is a part
	ldr	r1, [r1, #LV_CLS]
	adds	r1, r1, #1
	lsls	r1, r1, #30		@ 1, 2: mi
	it	mi
	movmi	r0, #0
	cbz	r0, .Lba_part
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_BIASP]
	cbz	r0, .Lba_open
	ldr	r0, [r4, #MN_BPART]
	cbz	r0, .Lba_out
	cmp	r0, #BA_N
	bhs	.Lba_open
.Lba_part:
	adds	r0, r0, #1
	str	r0, [r4, #MN_BPART]	@ a part on the probes
	b	.Lba_out
.Lba_open:
	ldr	r0, [r4, #MN_BPART]
	cbz	r0, .Lba_out		@ open, no part yet: the offset stays
	movs	r0, #0
	str	r0, [r4, #MN_BPART]
	ldr	r1, =V_BIAS
	str	r0, [r1]		@ the part came off: no offset
	ldr	r1, [r4, #MN_ON]
	cmp	r1, #MN_BIAS
	it	eq
	streq	r0, [r4, #MN_ON]	@ MANUAL only by the offset: AUTO again (1.02.53)
.Lba_restart:
	bl	fn_08009f10		@ the measurement restart
	bl	fn_0800da6c		@ the cursor labels and values redrawn
.Lba_out:
	pop	{r4, pc}

@ vw_hbias - r0 = 1 when the health check sets the offset: a C:HEALTH ELCO / TANTAL item in force with Bias ON
@   in its window (MN_HB: "DC offset OFF / ON"); r1 = the offset it wants: B5 while the check runs (VW_HON, not done: VW_HPH 0..2,
@   the window closed) at every step (C / D, leak, the 100 kHz ESR step), else 0 (the result shown, the window open). r0 = 0: the hand rules. Changes r0..r3, r12.
	.thumb_func
	.type	vw_hbias, %function
vw_hbias:
	push	{r4, lr}
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_HB]
	cbz	r0, .Lhb_no
	bl	vw_item
	cbz	r0, .Lhb_no
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lhb_no
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_CH]
	cmp	r0, #HT_TANT
	bhi	.Lhb_no			@ ELCO / TANTAL only
	movs	r0, #VW_WIN
	bl	vw_obj
	cbnz	r0, .Lhb_zero		@ the input window open
	ldr	r0, [r4, #VW_HON]
	cbz	r0, .Lhb_zero		@ not started
	ldr	r0, [r4, #VW_HPH]
	cmp	r0, #3
	beq	.Lhb_zero		@ done: its result shown
	ldr	r1, =B5			@ at every step, the 100 kHz ESR step too (1.02.18..1.02.21
					@   limited it to 1 kHz after two restarts with a big capacitor, cause not proven)
	movs	r0, #1
	pop	{r4, pc}
.Lhb_zero:
	movs	r1, #0
	movs	r0, #1
	pop	{r4, pc}
.Lhb_no:
	movs	r0, #0
	pop	{r4, pc}

@ vw_cval - r0 = level, r1 = offset every item starts with (v1.02.17, one measuring mode): 0.2 V and
@   none, for every item (0.28 V peak: below a silicon junction, inside a tantalum's reverse limit).
@   Changes r0, r1.
	.thumb_func
	.type	vw_cval, %function
vw_cval:
	ldr	r0, =LV2
	movs	r1, #0
	bx	lr

@ own_lowf - r0 = the low test frequency of the mains setting (v1.02.18): 100 Hz on
@   60 Hz mains (default: 120 Hz is its 2nd harmonic), 120 Hz on 50 Hz mains (V_SBEEP SB_MAINS50).
@   own_lowf_pop: the same, returning with pop {r4, pc}. Changes r0, r12.
	.global	own_lowf
	.thumb_func
	.type	own_lowf, %function
own_lowf:
	ldr	r12, =V_SBEEP
	ldr	r12, [r12]
	tst	r12, #SB_MAINS50
	ite	eq
	moveq	r0, #100
	movne	r0, #120
	bx	lr
own_lowf_pop:
	bl	own_lowf
	pop	{r4, pc}

@ vw_ifreq - r0 = item: r0 = its frequency, 120 Hz items at own_lowf. Changes r0, r12.
	.thumb_func
	.type	vw_ifreq, %function
vw_ifreq:
	ldr	r0, [r0, #IT_FREQ]
	cmp	r0, #120
	it	ne
	bxne	lr
	b	own_lowf

@ vw_mains - the mains setting changed (Settings): a 120 Hz item in force (not HEALTH, not MANUAL) at
@   the other low frequency moves to own_lowf. Changes r0..r3, r12.
	.thumb_func
	.type	vw_mains, %function
vw_mains:
	push	{r4, lr}
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_ON]
	cbnz	r0, .Lmi_out
	bl	vw_item
	cbz	r0, .Lmi_out
	ldr	r1, [r0, #IT_FLAGS]
	tst	r1, #F_HEALTH
	bne	.Lmi_out
	bl	vw_ifreq
	cmp	r0, #120
	it	ne
	cmpne	r0, #100
	bne	.Lmi_out		@ no low-frequency item
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	cmp	r1, r0
	beq	.Lmi_out
	cmp	r1, #100		@ only from the other low frequency (a part's own auto
	it	ne			@   frequency or the custom one stays)
	cmpne	r1, #120
	bne	.Lmi_out
	bl	vw_setfreq
.Lmi_out:
	pop	{r4, pc}

@ vw_cput - r0 = level, r1 = offset into the settings. Changes r2.
	.thumb_func
	.type	vw_cput, %function
vw_cput:
	ldr	r2, =V_LEVEL
	str	r0, [r2]
	push	{r1}
	ldr	r2, =OWN_LVL
	movs	r1, #0
	str	r1, [r2, #LV_EFF]	@ a level set (lvl_apply)
	pop	{r1}
	ldr	r2, =V_BIAS
	str	r1, [r2]
	bx	lr

@ vw_same - r0 = item: eq when the frequency, level and offset in force are its own (vw_cval).
@   Changes r0..r3.
	.thumb_func
	.type	vw_same, %function
vw_same:
	push	{r4, lr}
	mov	r4, r0
	bl	vw_ifreq
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	cmp	r1, r0
	bne	.Lsm_out
	bl	vw_cval
	ldr	r2, =OWN_LVL
	ldr	r3, [r2, #LV_SET]
	cmp	r3, r0
	bne	.Lsm_out
	ldr	r2, =V_BIAS
	ldr	r3, [r2]
	cmp	r3, r1
.Lsm_out:
	pop	{r4, pc}

	.ltorg

@ vw_rnext - r0 = +1 / -1: RANGE (or UP / DOWN on it) with no part list (R, Z): the step by hand (eng_range.c).
@   MANUAL on, the cursor on RANGE.
	.thumb_func
	.type	vw_rnext, %function
vw_rnext:
	push	{r4, lr}
@ steps up to a value (eng_range.c)
	bl	ne_range_key
	mov	r4, r0			@ r4 = 1: a forced range resistor given up
	ldr	r3, =OWN_MAN
	movs	r1, #1
	str	r1, [r3, #MN_ON]
	ldr	r2, =V_DISP_A8
	movs	r1, #3
	str	r1, [r2]
	cbz	r4, 1f
	bl	fn_08009f10
1:	bl	fn_0800da6c
	b	.Lga_snap

@ vw_goauto - long RANGE (not on HEALTH): MANUAL back to AUTO. A part list: its item again (L: item
@   0, AUTO); Func AUTO: the finder's settings; R / Z: vw_rauto. Nothing in AUTO already (the held
@   key repeats).
	.thumb_func
	.type	vw_goauto, %function
vw_goauto:
	push	{r4, lr}
	ldr	r4, =OWN_MAN
	ldr	r0, [r4, #MN_ON]
	cbz	r0, .Lga_out
	movs	r0, #0
	str	r0, [r4, #MN_ON]
	bl	vw_list
	cbz	r0, .Lga_nol
	ldr	r1, =vl_l
	cmp	r0, r1
	bne	.Lga_list
	ldr	r2, =OWN_PICK
	movs	r1, #0
	str	r1, [r2, #VW_CH]	@ L: item 0, AUTO
.Lga_list:
	bl	vw_cval			@ (vw_apply keeps the level set on CERAMIC / FILM)
	ldr	r2, =OWN_LVL
	str	r0, [r2, #LV_SET]
	movs	r1, #0
	bl	vw_step
	b	.Lga_snap
.Lga_nol:
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cbnz	r1, .Lga_rz
	ldr	r0, =vi_find
	bl	vw_apply
	b	.Lga_snap
.Lga_rz:
	bl	vw_rauto
.Lga_snap:
	movs	r0, #1			@ our own changes: no hand change
	bl	vw_msnap
.Lga_out:
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ vw_autofreq - with an F_AUTOF item in force, at each new publish (MF_PSEQ) of a part (not
@   open, C above 0, no hold): the frequency its C asks for (vw_band at C x 1.25 and C / 1.25 the
@   same, else the frequency now); when two publishes in a row ask the same other one, it is
@   set, the measurement restarted and the cursor row redrawn.
@   A lossy part (D x f, below) asks for a higher band than its C: a parallel R. One frequency does
@   not tell that from an ESR (an electrolytic: D above 0.08 at 1 kHz), the lower one does (D of a
@   parallel R rises there, D of an ESR falls): so a step down goes by C alone, and the loss may
@   send the part up again from there. After any step up (VW_AFUP) the loss counts for a step down
@   too, until vw_apply: no part goes back and forth.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_autofreq, %function
vw_autofreq:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_ON]
	cmp	r0, #0
	bne	.Laf_reset		@ MANUAL: nothing by itself
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_PSEQ]
	cmp	r0, r1
	beq	.Laf_out		@ no new publish
	str	r0, [r4, #VW_PSEQ]
	bl	vw_item
	cmp	r0, #0
	beq	.Laf_reset		@ no list, or (below) no auto frequency: nothing asked (a band
	ldr	r0, [r0, #IT_FLAGS]	@ asked under CERAMIC / FILM kept vw_busy waiting after RANGE to
	tst	r0, #F_AUTOF		@ ELCO or a Func change)
	beq	.Laf_reset
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	ldr	r1, [r4, #VW_AFSET]
	cmp	r0, r1
	bne	.Laf_reset		@ FREQ changed by hand: it stays
	ldr	r0, [r4, #VW_LCK]
	cmp	r0, #4
	bne	.Laf_reset		@ the level check first (vw_lcfind)
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Laf_out
	bl	vw_is_open
	cmp	r0, #0
	bne	.Laf_reset		@ open
	ldr	r0, =V_RES_C
	vldr	s16, [r0]
	vcmpe.f32	s16, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Laf_reset		@ not a capacitor (or NaN)
	vmov.f32	s0, #1.25
	vmul.f32	s0, s16, s0
	bl	vw_band
	mov	r5, r0
	vmov.f32	s0, #1.25
	vdiv.f32	s0, s16, s0
	bl	vw_band
	ldr	r6, =V_FREQ
	cmp	r0, r5
	it	ne
	ldrne	r0, [r6]		@ near a band edge: the frequency now
	ldr	r1, [r6]
	cmp	r0, r1
	bhs	.Laf_loss
	ldr	r1, [r4, #VW_AFUP]
	cmp	r1, #0
	beq	.Laf_have		@ a step down, not sent up before: by C alone
.Laf_loss:
	ldr	r1, =V_D		@ a parallel R: D ~ 1 / f, so x = D x f stays;
	vldr	s0, [r1]		@   the band must be >= 1.25 x, else the first of 1k / 10k /
	vabs.f32	s0, s0		@   100k that is (theta then below -45 degrees)
	ldr	r1, [r6]
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1
	vmov.f32	s1, #1.25
	vmul.f32	s0, s0, s1
	vcmp.f32	s0, s0
	vmrs	APSR_nzcv, fpscr
	bvs	.Laf_have		@ (NaN D)
	ldr	r1, =vw_fup
	movs	r2, #4
	b	.Laf_try
.Laf_up:
	ldr	r0, [r1], #4
.Laf_try:
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vcmpe.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	bge	.Laf_have
	subs	r2, r2, #1
	bne	.Laf_up
.Laf_have:
	ldr	r1, [r6]
	cmp	r0, r1
	beq	.Laf_reset		@ the right one already
	ldr	r1, [r4, #VW_AFF]
	cmp	r0, r1
	beq	.Laf_again
	str	r0, [r4, #VW_AFF]	@ another band asked: counted from this publish
	movs	r0, #0
	str	r0, [r4, #VW_AFSN]
	str	r0, [r4, #VW_AFST]
.Laf_again:
	add	r0, r4, #VW_AFSN
	bl	vw_stable		@ settled (vw_stable), every publish in that band
	cmp	r0, #0
	beq	.Laf_out
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	str	r0, [r4, #VW_LCT]	@ (vw_lcfind: a new baseline after it)
	ldr	r0, [r4, #VW_AFF]
	ldr	r1, [r6]
	cmp	r0, r1
	it	hi
	strhi	r0, [r4, #VW_AFUP]	@ a step up
	movs	r1, #0
	str	r1, [r4, #VW_AFF]
	bl	vw_setfreq		@ the frequency
	b	.Laf_out
.Laf_reset:
	movs	r0, #0
	str	r0, [r4, #VW_AFF]
	str	r0, [r4, #VW_AFSN]
	str	r0, [r4, #VW_AFST]
.Laf_out:
	pop	{r4, r5, r6, pc}

@ vw_lfind - an L list with AUTO (item 0) in force: at each publish of a part (no hold), once
@   the reading has settled (vw_stable), the band item of its L (vw_lbands: 0-100u, 0.1-10m,
@   10m-1, 1+) is applied. Lifting the probes after a part (VW_FOUND: a part seen since the
@   list item was set) always returns to AUTO, also from a band or FREQ set by hand.
@   The use: a rough reading in AUTO, then the band for the better one.
	.thumb_func
	.type	vw_lfind, %function
vw_lfind:
	push	{r4, r5, r6, lr}
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_ON]
	cmp	r0, #0
	bne	.Llf_out		@ MANUAL: nothing by itself
	ldr	r4, =OWN_PICK
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_LPSEQ]
	cmp	r0, r1
	beq	.Llf_out		@ no new publish
	str	r0, [r4, #VW_LPSEQ]
	bl	vw_list
	ldr	r1, =vl_l
	cmp	r0, r1
	bne	.Llf_out		@ not an L list
	bl	vw_item			@ (VW_LIST / VW_CH of it)
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Llf_out
	ldr	r5, [r4, #VW_CH]
	ldr	r6, =vl_l + L_ITEMS
	bl	vw_is_open
	cmp	r0, #0
	beq	.Llf_part
	bl	vw_lcwait
	bne	.Llf_out		@ right after our level change: no lift
	ldr	r0, [r4, #VW_FOUND]	@ open after a part: AUTO again (always, also after a
	cmp	r0, #0			@ band or FREQ set by hand)
	beq	.Llf_reset
	movs	r0, #0
	str	r0, [r4, #VW_FOUND]
	str	r0, [r4, #VW_CH]
	mov	r0, r6
	bl	vw_apply		@ AUTO: 10 kHz, range AUTO
	b	.Llf_reset
.Llf_part:
	movs	r0, #1
	str	r0, [r4, #VW_FOUND]	@ a part on the probes: lifting it returns to AUTO
	cmp	r5, #0
	bne	.Llf_out		@ a band in force (VW_LFN: vw_lchk's catch now)
	ldr	r0, =V_L
	vldr	s0, [r0]
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Llf_reset		@ not an inductor (or NaN)
	add	r0, r4, #VW_LFN
	bl	vw_stable
	cmp	r0, #0
	beq	.Llf_out
	ldr	r0, =V_L
	vldr	s0, [r0]
	ldr	r1, =vw_lbands
	movs	r5, #1
.Llf_band:
	vldr	s1, [r1]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Llf_have
	adds	r1, r1, #4
	adds	r5, r5, #1
	cmp	r5, #8
	blo	.Llf_band
.Llf_have:
	str	r5, [r4, #VW_CH]
	movs	r1, #IT_SIZE
	mla	r0, r5, r1, r6
	bl	vw_apply		@ the band's frequency, level, circuit; range AUTO
	bl	own_vw_paint
	b	.Llf_out
.Llf_reset:
	movs	r0, #0
	str	r0, [r4, #VW_LFN]
	str	r0, [r4, #VW_LFT]
.Llf_out:
	pop	{r4, r5, r6, pc}

@ vw_rfind - Func R with range AUTO: at each publish of a part (no hold), once the reading has
@   settled (vw_stable), the range the meter's auto-ranging uses (V_C8) is forced (RANGE shows its
@   name) and the frequency set by the value: 100 Hz from 100 kohm (the probes' stray capacitance
@   matters less), else 1 kHz. Lifting the probes after a part (VW_FOUND) returns to range AUTO at
@   1 kHz, also from a range or FREQ set by hand (as L). Func Z the same
@   way, but the frequency stays the one in force (lock and lift). A part change
@   without a lift also undoes our lock (a short, then a 1 kohm, stayed on the
@   100 ohm range the short had locked, 0.3 % high): max(|Z|, 1 ohm) of a publish more than 3 x
@   above or below that at the lock (VW_RLZ), with V_RANGE still the range we forced (VW_RLR; a
@   range set by hand stays), returns to range AUTO as a lift does (VW_FOUND kept).
@   Level check (R and Z, after our lock at 0.6 V): vw_lchk (VW_LCK steps, MEASURING meanwhile;
@   no 3 x part test between). A level set by hand is MANUAL; lifting (also a part change) returns
@   to 0.6 V. An open publish within LC_MS of our level change is no lift (vw_lcwait; a restart
@   may publish open once; at 100 Hz the first came 2.1 s after).
	.equ	LC_MS,		3000
	.equ	OV_MS,		500
@ vw_rauto - R / Z back to AUTO (vw_goauto): no offset, then as a lift (range AUTO, our lock and
@   the level check anew, R 0.6 V and 1 kHz, Z its frequency). Changes r0..r3, r12.
	.thumb_func
	.type	vw_rauto, %function
vw_rauto:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #4
	beq	.Lrf_auto		@ Z: the offset stays (a lift's vw_bauto takes it off)
	ldr	r0, =V_BIAS
	movs	r1, #0
	str	r1, [r0]
	b	.Lrf_auto

	.thumb_func
	.type	vw_rfind, %function
vw_rfind:
	push	{r4, lr}
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_ON]
	cmp	r0, #0
	bne	.Lrf_out		@ MANUAL: nothing by itself
	ldr	r4, =OWN_PICK
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #1
	beq	.Lrf_rz
	cmp	r0, #4
	bne	.Lrf_out		@ Func R and Z only
.Lrf_rz:
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_RPSEQ]
	cmp	r0, r1
	beq	.Lrf_ovl		@ no new publish
	str	r0, [r4, #VW_RPSEQ]
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lrf_out
	bl	vw_is_open
	cmp	r0, #0
	beq	.Lrf_part
	bl	vw_lcwait
	bne	.Lrf_out		@ right after our level change: no lift
	ldr	r0, [r4, #VW_FOUND]	@ lifted after a part: range AUTO, 1 kHz
	cmp	r0, #0
	beq	.Lrf_reset
	movs	r0, #0
	str	r0, [r4, #VW_FOUND]
.Lrf_auto:
	movs	r0, #0
	str	r0, [r4, #VW_RLZ]	@ our lock gone
	str	r0, [r4, #VW_LCK]	@ the level check anew
	ldr	r1, =V_RANGE
	str	r0, [r1]
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cmp	r1, #4
	beq	.Lrf_zk			@ Z: level and offset stay as set (v1.02.25)
	bl	vw_cval		@ R: 0.2 V, no offset again
	bl	vw_cput
.Lrf_zk:
	movw	r0, #1000
	bl	vw_rzfreq		@ (Z: its own frequency)
	bl	vw_rset
	b	.Lrf_reset
@ An overload publishes once, then nothing: OV_MS of it in the range we locked = the range is wrong for this part or level.
.Lrf_ovl:
	ldr	r0, [r4, #VW_RLZ]
	cbz	r0, .Lrf_ovn		@ not our lock
	ldr	r0, =V_RANGE
	ldr	r0, [r0]
	ldr	r1, [r4, #VW_RLR]
	cmp	r0, r1
	bne	.Lrf_ovn		@ a range set by hand: kept
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cbnz	r0, .Lrf_ovn
	ldr	r0, =OWN_MEAS + 0x34	@ MO_OVL: overload acquisitions in a row (at most 4)
	ldr	r0, [r0]
	cmp	r0, #3
	blo	.Lrf_ovn
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r1, [r4, #VW_LFT]	@ (vw_stable's tick, free while locked): since when, 0 not
	cbnz	r1, 1f
	orr	r0, r0, #1
	str	r0, [r4, #VW_LFT]
	b	.Lrf_out
1:	subs	r0, r0, r1
	cmp	r0, #OV_MS
	blt	.Lrf_out
	b	.Lrf_auto
.Lrf_ovn:
	ldr	r0, [r4, #VW_RLZ]
	cmp	r0, #0
	itt	ne			@ (not locked: vw_stable's own)
	movne	r0, #0
	strne	r0, [r4, #VW_LFT]
	b	.Lrf_out
.Lrf_part:
	movs	r0, #1
	str	r0, [r4, #VW_FOUND]	@ a part on the probes: lifting it returns to AUTO
	ldr	r0, =V_RANGE
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lrf_free
	ldr	r1, [r4, #VW_RLR]
	cmp	r0, r1
	bne	.Lrf_hand		@ a range set by hand: kept
	ldr	r0, [r4, #VW_RLZ]
	cmp	r0, #0
	beq	.Lrf_reset		@ not our lock
	ldr	r0, [r4, #VW_LCK]
	subs	r0, r0, #2
	cmp	r0, #1
	bls	.Lrf_lvl		@ at another level than the lock's: no part test
	bl	vw_rlz			@ s0 = max(|Z|, 1)
	vldr	s1, [r4, #VW_RLZ]	@ s1 = that at the lock
	vmov.f32	s2, #3.0
	vmul.f32	s3, s1, s2
	vcmpe.f32	s0, s3
	vmrs	APSR_nzcv, fpscr
	bgt	.Lrf_auto		@ more than 3 x above: another part
	vmul.f32	s3, s0, s2
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lrf_auto		@ more than 3 x below
.Lrf_lvl:				@ the same part: the range in force; the level check
	bl	vw_slow			@ (not in FAST, v1.02.13)
	cmp	r0, #0
	beq	.Lrf_out
	bl	vw_lchk
	b	.Lrf_out
.Lrf_hand:
	movs	r0, #4			@ set by hand: no level check
	str	r0, [r4, #VW_LCK]
	b	.Lrf_reset
.Lrf_free:
	add	r0, r4, #VW_LFN
	bl	vw_stable
	cmp	r0, #0
	beq	.Lrf_out
	ldr	r0, =V_C8
	ldrb	r0, [r0]
	cmp	r0, #3
	it	hi
	movhi	r0, #3
	adds	r0, r0, #1
	ldr	r1, =V_RANGE
	str	r0, [r1]		@ the range in use, forced
	str	r0, [r4, #VW_RLR]
	bl	vw_rlz
	vstr	s0, [r4, #VW_RLZ]	@ the part it was locked for
	ldr	r0, =V_RES_R
	vldr	s0, [r0]
	vabs.f32	s0, s0
	ldr	r0, =vw_krhigh
	vldr	s1, [r0]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ite	ge
	movge	r0, #100
	movwlt	r0, #1000
	bl	vw_rzfreq		@ (Z: its own frequency)
	bl	vw_rset			@ the frequency, the restart with the range
	ldr	r0, =OWN_LVL		@ R and Z (from 100 kohm vw_lchk skips it)
	ldr	r0, [r0, #LV_SET]
	ldr	r1, =LV6
	cmp	r0, r1
	ite	eq
	moveq	r0, #1			@ 0.6 V: the level check starts
	movne	r0, #4			@ another level (by hand): kept
	str	r0, [r4, #VW_LCK]
	b	.Lrf_out
.Lrf_reset:
	movs	r0, #0
	str	r0, [r4, #VW_LFN]
	str	r0, [r4, #VW_LFT]
.Lrf_out:
	pop	{r4, pc}

@ vw_rlz - s0 = max(|Z| of the publish, 1 ohm) (a short's mohm noise is no part change); NaN /
@   inf |Z| (the no-reading set is 1e10) compare as large. Changes r0, s0, s1.
	.thumb_func
	.type	vw_rlz, %function
vw_rlz:
	ldr	r0, =V_RES_Z
	vldr	s0, [r0]
	vabs.f32	s0, s0
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s1
	bx	lr

@ vw_lcwait - r0 = 1 (flags ne) within LC_MS of our last level change (an open publish then is no
@   lift: a restart may publish open once), else 0 (eq). Changes r0, r1.
	.thumb_func
	.type	vw_lcwait, %function
vw_lcwait:
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r1, =OWN_PICK
	ldr	r1, [r1, #VW_LCT]
	subs	r0, r0, r1
	movw	r1, #LC_MS
	cmp	r0, r1
	ite	lo
	movlo	r0, #1
	movhs	r0, #0
	cmp	r0, #0
	bx	lr

@ vw_lchk - what is left of the level check (its steps were removed with the Circuit IN / OUT
@   setting, v1.02.15, and deleted in v1.02.23): a part's publish (VW_LCK 1..3) ends it at once (VW_LCK 4, done),
@   which is what vw_lcfind's start and vw_autofreq (CERAMIC / FILM auto frequency waits for 4) look at.
@   Changes r0, r1.
	.thumb_func
	.type	vw_lchk, %function
vw_lchk:
	ldr	r1, =OWN_PICK
	ldr	r0, [r1, #VW_LCK]
	subs	r0, r0, #1
	cmp	r0, #2
	bhi	1f			@ none (0) or done (4) stays
	movs	r0, #4
	str	r0, [r1, #VW_LCK]
	vstr	s0, [r1, #VW_RLZ]	@ vw_lcfind's s0 = max(|Z|, 1 ohm): the part's baseline (v1.02.43;
1:	bx	lr			@   0 made every publish "another part": a restart every 2nd publish)

@ vw_lcfind - the level check in C (the [C] Q PHASE X and D lists, every part type; not ESR /
@   HEALTH) and L (a band item, once AUTO found it), not in MANUAL: a part's first publish starts
@   it (VW_LCK 1, catch fresh), vw_lchk steps it; CERAMIC / FILM auto frequency waits for it
@   (VW_LCK 4). Lifting the probes after a check in C applies the item again (its level, offset,
@   frequency; vw_apply clears VW_LCK, so each item starts it anew), not within LC_MS of our level
@   change; L: vw_lfind returns to AUTO. A short (|Z| <= 1 ohm, |theta| < 20) counts as lifted, and
@   once done a reading 3 x off VW_RLZ is another part (as R's lock): the item again. Uses vw_rfind's VW_RPSEQ (R / Z only). Changes r0..r3, r12.
	.thumb_func
	.type	vw_lcfind, %function
vw_lcfind:
	push	{r4, r5, r6, lr}
	ldr	r0, =OWN_MAN
	ldr	r0, [r0, #MN_ON]
	cmp	r0, #0
	bne	.Lcf_out		@ MANUAL: nothing by itself
	ldr	r4, =OWN_PICK
	bl	vw_list
	mov	r5, r0
	ldr	r1, =vl_c
	cmp	r0, r1
	beq	.Lcf_ok
	ldr	r1, =vl_d
	cmp	r0, r1
	beq	.Lcf_ok
	ldr	r1, =vl_l
	cmp	r0, r1
	bne	.Lcf_out
	bl	vw_item			@ (VW_CH of this list)
	ldr	r0, [r4, #VW_CH]
	cmp	r0, #0
	beq	.Lcf_out		@ L AUTO: its band first
.Lcf_ok:
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_RPSEQ]
	cmp	r0, r1
	beq	.Lcf_out		@ no new publish
	str	r0, [r4, #VW_RPSEQ]
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lcf_out
	bl	vw_is_open
	cbnz	r0, .Lcf_gone
	bl	vw_rlz			@ s0 = max(|Z|, 1), s1 = 1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bgt	.Lcf_real
	ldr	r0, =V_THETA		@ a short (|Z| <= 1 ohm, |theta| < 20: probes and a cap are often
	vldr	s2, [r0]		@   shorted before a part goes on) is no part either
	vabs.f32	s2, s2
	vmov.f32	s3, #20.0
	vcmpe.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	blt	.Lcf_gone
.Lcf_real:
	ldr	r0, [r4, #VW_LCK]
	cbz	r0, .Lcf_start
	cmp	r0, #4
	bne	.Lcf_step
	ldr	r0, =OWN_FUNC		@ done: another part (|Z| 3 x off the check's) starts it anew;
	ldr	r0, [r0, #MF_BIASP]	@   within LC_MS of our level or frequency change, or in a bias
	cbnz	r0, .Lcf_base		@   wait, the reading is the new baseline instead
	bl	vw_lcwait
	bne	.Lcf_base
	vldr	s1, [r4, #VW_RLZ]
	vmov.f32	s2, #3.0
	vmul.f32	s3, s1, s2
	vcmpe.f32	s0, s3
	vmrs	APSR_nzcv, fpscr
	bgt	.Lcf_new
	vmul.f32	s3, s0, s2
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lcf_new
	b	.Lcf_out
.Lcf_base:
	vstr	s0, [r4, #VW_RLZ]
	b	.Lcf_out
.Lcf_gone:				@ open or a short
	ldr	r0, [r4, #VW_LCK]
	cbz	r0, .Lcf_out		@ no part since the item was set
	ldr	r1, =vl_l
	cmp	r5, r1
	beq	.Lcf_out		@ L: vw_lfind returns to AUTO
	bl	vw_lcwait
	bne	.Lcf_out		@ right after our level change: no lift
.Lcf_new:
	bl	vw_item
	bl	vw_apply		@ the item's settings again, VW_LCK 0
	b	.Lcf_out
.Lcf_start:
	movs	r0, #1			@ a part: the check starts, its catch fresh
	str	r0, [r4, #VW_LCK]
	movs	r0, #0
	str	r0, [r4, #VW_LFN]
	str	r0, [r4, #VW_LFT]
.Lcf_step:
	bl	vw_lchk
.Lcf_out:
	pop	{r4, r5, r6, pc}

@ vw_rzfreq - r0 = R's frequency -> r0 = it in Func R, the frequency in force in Func Z. Changes r1.
	.thumb_func
	.type	vw_rzfreq, %function
vw_rzfreq:
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cmp	r1, #4
	itt	eq
	ldreq	r0, =V_FREQ
	ldreq	r0, [r0]
	bx	lr

@ vw_band - s0 = C, nF -> r0 = the frequency for it: 100 kHz below 1 nF (was
@   10 kHz for 0.1..1 nF), 1 kHz below 10 uF, from there own_lowf (100 Hz, 120 Hz on 50 Hz mains). Changes r0..r2, s1.
	.thumb_func
	.type	vw_band, %function
vw_band:
	adr	r1, vw_bands
.Lbd_loop:
	vldr	s1, [r1]
	ldr	r0, [r1, #4]
	adds	r1, r1, #8
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lbd_out
	ldr	r2, [r1]
	cmp	r2, #0
	bne	.Lbd_loop
	b	own_lowf		@ above the last limit: 100 / 120 Hz by the mains (v1.02.18)
.Lbd_out:
	bx	lr
	.p2align 2
vw_bands:
	.float	1.0
	.word	100000
	.float	10000.0
	.word	1000
	.word	0

@ ----------------------------------------------------------------------------
@ vw_list - r0 = the part list of the mode now (Func C: ESR beside C, D beside C, or C; Func L:
@   L), or 0. Changes r0, r1.
@ vw_item - r0 = the item in force, or 0 (no list). A list other than VW_LIST starts at item 0
@   (AUTO), the health verdict off. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_list, %function
vw_list:
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #2
	beq	.Ll_c
	cmp	r0, #3
	bne	.Ll_none
	ldr	r0, =vl_l
	bx	lr
.Ll_c:
	ldr	r0, =vl_c
	ldr	r1, =OWN_PICK
	ldr	r1, [r1, #VW_SEC]
	cbz	r1, .Ll_out
	cmp	r1, #2
	it	eq
	ldreq	r0, =vl_health		@ C:HEALTH
	beq	.Ll_out
	ldr	r1, =V_SECONDARY
	ldr	r1, [r1]
	cmp	r1, #0
	it	eq
	ldreq	r0, =vl_esr
	cmp	r1, #2
	it	eq
	ldreq	r0, =vl_d
.Ll_out:
	bx	lr
.Ll_none:
	movs	r0, #0
	bx	lr

	.thumb_func
	.type	vw_item, %function
vw_item:
	push	{r4, lr}
	bl	vw_list
	cbz	r0, .Li_out
	ldr	r4, =OWN_PICK
	ldr	r1, [r4, #VW_LIST]
	cmp	r1, r0
	beq	.Li_at
	str	r0, [r4, #VW_LIST]	@ another list: the part type picked by hand, else item 0
	bl	vw_pmatch
	str	r1, [r4, #VW_CH]
	ldr	r3, =OWN_ENG
	str	r2, [r3, #EN_PMAT]	@ (vw_enter applies a matched one)
	movs	r1, #0
	str	r1, [r4, #VW_HON]
	str	r1, [r4, #VW_FOUND]
.Li_at:
	ldr	r1, [r4, #VW_CH]
	movs	r2, #IT_SIZE
	mla	r0, r1, r2, r0
	adds	r0, r0, #L_ITEMS
.Li_out:
	pop	{r4, pc}

@ vw_step - r0 = list, r1 = +1 / -1: the next / previous item (around; L skips its AUTO), 0: the
@   same again; the cursor on RANGE, its settings (vw_apply); HEALTH opens the input window.
	.thumb_func
	.type	vw_step, %function
vw_step:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	mov	r6, r1
	bl	vw_item			@ VW_LIST / VW_CH of this list
	ldr	r0, [r4, #VW_LIST]
	ldr	r2, [r0, #L_N]
	ldr	r3, [r4, #VW_CH]
.Lsp_next:
	adds	r3, r3, r6
	cmp	r3, #0
	it	lt
	addlt	r3, r3, r2
	cmp	r3, r2
	it	ge
	subge	r3, r3, r2
	cbnz	r3, .Lsp_set		@ L: item 0 (AUTO) only by long RANGE
	cbz	r6, .Lsp_set		@   (r1 0: the item again)
	ldr	r1, =vl_l
	cmp	r0, r1
	beq	.Lsp_next
.Lsp_set:
	str	r3, [r4, #VW_CH]
	movs	r1, #0
	str	r1, [r4, #VW_HON]
	str	r1, [r4, #VW_HCLS]
	str	r1, [r4, #VW_AFF]
	str	r1, [r4, #VW_FOUND]	@ picked now: no part seen yet
	ldr	r2, =V_DISP_A8
	movs	r1, #3
	str	r1, [r2]		@ the cursor on RANGE, as the vendor RANGE key
	movs	r1, #IT_SIZE
	mla	r0, r3, r1, r0
	adds	r5, r0, #L_ITEMS
	ldr	r2, =OWN_ENG
	movs	r1, #0
	str	r1, [r2, #EN_PMAT]
	cbz	r6, .Lsp_apply		@ the item again (long RANGE): no hand pick
	ldr	r1, [r4, #VW_LIST]
	ldr	r3, =vl_l
	cmp	r1, r3
	bne	1f
	ldr	r0, [r4, #VW_CH]
	bl	ne_range_item		@ the L step by hand
	b	.Lsp_apply
1:	ldr	r2, =OWN_ENG
	ldr	r1, [r4, #VW_LIST]
	ldr	r3, =vl_l
	cmp	r1, r3
	beq	.Lsp_apply
	ldr	r1, [r5, #IT_NAME]	@ C: a part type picked by hand stays for every C reading
	str	r1, [r2, #EN_PNAME]	@   (v1.02.45)
.Lsp_apply:
	mov	r0, r5
	bl	vw_apply
	ldr	r0, [r5, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lst_out
	bl	vw_win_open
.Lst_out:
	bl	own_vw_paint
	pop	{r4, r5, r6, pc}

@ vw_apply - r0 = item: frequency (F_AUTOF: the start, VW_AFSET), level, bias (vw_cval), circuit mode,
@   range AUTO; one measurement restart; the cursor row redrawn.
	.thumb_func
	.type	vw_apply, %function
vw_apply:
	push	{r4, lr}
	mov	r4, r0
	bl	vw_ifreq		@ (120 Hz items: the mains setting's low frequency)
	mov	r1, r0
	ldr	r2, =V_FREQ
	str	r1, [r2]
	ldr	r2, =OWN_PICK
	str	r1, [r2, #VW_AFSET]	@ (F_AUTOF: the start; auto frequency from here)
	movs	r1, #0
	str	r1, [r2, #VW_LCK]	@ C / L: the level check anew (vw_lcfind)
	str	r1, [r2, #VW_AFUP]
	mov	r0, r4
	bl	vw_cval			@ level and offset under the Circuit setting
	bl	lvl_keep		@ CERAMIC / FILM: the level set stays
	bl	vw_cput
	ldr	r0, [r4, #IT_CIRC]	@ (series only where a part type needs it)
	bl	ds_circuit		@ the word and its icon
	movs	r1, #0
	ldr	r2, =V_RANGE
	str	r1, [r2]
	bl	fn_08009f10		@ the measurement restart
	pop	{r4, lr}
	b.w	fn_0800da6c		@ the cursor labels and values redrawn

@ ----------------------------------------------------------------------------
@ own_vw_range - rlbl.s own_range_ptr asks first: r0 = the RANGE field text of the item in force
@   (its name, also when settings were changed by hand), or 0: item 0 (AUTO) or no list, the
@   vendor / band name. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.global	own_vw_range
	.thumb_func
	.type	own_vw_range, %function
own_vw_range:
	push	{r4, lr}
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #2
	bne	.Lr_s1
	bl	ck_tname		@ the compare screen: the checker's TYPE
	b	.Lr_out
.Lr_s1:
	cmp	r0, #1
	bne	.Lr_none		@ the measure screen only
	bl	vw_item		@ the RANGE field never says MANUAL (the small
	cbz	r0, .Lr_out		@   MANUAL picture above it does, vw_manual)
	ldr	r0, [r0, #IT_NAME]
	ldr	r1, =vt_auto
	cmp	r0, r1
	beq	.Lr_none		@ L AUTO: the band of the range in use
	pop	{r4, pc}
.Lr_none:
	movs	r0, #0
.Lr_out:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ vw_sec_next - the secondary key: the next mode of the main quantity's cycle (vw_cycles: the
@   value alone, then secondaries); ds_secondary sets one (its picture, MF_SECPICK, display).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_sec_next, %function
vw_sec_next:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_LIST]
	str	r0, [r4, #VW_OLDL]	@ for vw_enter
	bl	vw_main			@ r0 = 1 R, 2 C, 3 L, 4 Z
	cmp	r0, #2
	bne	.Lsn_tab
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cmp	r1, #2
	it	eq
	moveq	r0, #5			@ Func C (not AUTO): the cycle with HEALTH
.Lsn_tab:
	ldr	r1, =vw_cycles
	ldr	r5, [r1, r0, lsl #2]	@ r5 = cycle: count, then secondaries
	ldrb	r6, [r5], #1		@ r6 = count (the value alone included)
	movs	r0, #0			@ r0 = position now: 0 the value alone
	ldr	r1, [r4, #VW_SEC]
	cbz	r1, .Lsn_next
	ldr	r2, =V_SECONDARY
	ldr	r2, [r2]
	cmp	r1, #2
	it	eq
	moveq	r2, #VC_HEALTH		@ C:HEALTH: its own entry
	movs	r1, #1
.Lsn_find:
	cmp	r1, r6
	bhs	.Lsn_next		@ not in the cycle: as the value alone
	ldrb	r3, [r5, r1]
	cmp	r3, r2
	beq	.Lsn_at
	adds	r1, r1, #1
	b	.Lsn_find
.Lsn_at:
	mov	r0, r1
.Lsn_next:
	adds	r0, r0, #1
	cmp	r0, r6
	it	hs
	movhs	r0, #0
	cbnz	r0, .Lsn_sec
	str	r0, [r4, #VW_SEC]	@ the value alone
	bl	fn_0800f854		@ the display (and own_vw_paint)
	b	.Lsn_out
.Lsn_sec:
	ldrb	r0, [r5, r0]
	cmp	r0, #VC_HEALTH
	beq	.Lsn_health
	movs	r1, #1
	str	r1, [r4, #VW_SEC]
	bl	ds_secondary		@ dset.s: the value, MF_SECPICK, the display
	b	.Lsn_out
.Lsn_health:
	movs	r1, #2
	str	r1, [r4, #VW_SEC]	@ C:HEALTH: ESR (secondary R) with the health check
	movs	r0, #0
	bl	ds_secondary
	bl	vw_item			@ its list (vl_health), item 0
	cbz	r0, .Lsn_out
	bl	vw_apply		@ 100 kHz, 0.2 V, bias 0.5 V, series
	bl	vw_win_open		@ C and voltage asked
.Lsn_out:
	bl	vw_enter		@ a new list: its first item (C: ELCO)
	movs	r0, #0
	str	r0, [r4, #VW_HCLS]
	bl	own_vw_paint
	pop	{r4, r5, r6, pc}

@ vw_enter - after a mode or Func change: when the list in force is not VW_OLDL (the one before;
@   the display calls in between may have set VW_LIST already), its item 0 is applied (C lists:
@   ELCO; AUTO items set range and circuit AUTO). Func AUTO: vi_find stands for its list in
@   VW_LIST, so entering AUTO any way (also Func key Z -> AUTO, which kept Z's frequency before,
@   2026-12-03) applies the finder's settings once. Leaving a list for R or Z: circuit AUTO, once
@   (ELCO's series stuck), and VW_LIST 0, so the list comes back at its item 0.
	.thumb_func
	.type	vw_enter, %function
vw_enter:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #2
	beq	.Len_c
	ldr	r1, =OWN_ENG		@ Func left C: the part type picked by hand is forgotten
	movs	r0, #0
	str	r0, [r1, #EN_PNAME]
.Len_c:
	bl	vw_list
	cbnz	r0, .Len_list
	ldr	r1, =V_FUNC
	ldr	r1, [r1]
	cbnz	r1, .Len_rz
	ldr	r0, =vi_find		@ Func AUTO, the finder
	ldr	r1, [r4, #VW_LIST]
	cmp	r1, r0
	beq	.Len_out		@ entered already
	str	r0, [r4, #VW_OLDL]
	str	r0, [r4, #VW_LIST]
	bl	vw_apply		@ its settings: 1 kHz, 0.6 V, no bias, range and circuit AUTO
	b	.Len_out
.Len_rz:
	ldr	r1, [r4, #VW_OLDL]
	ldr	r2, [r4, #VW_LIST]
	orrs	r1, r1, r2
	beq	.Len_out		@ no list before either
	movs	r0, #0
	str	r0, [r4, #VW_OLDL]
	str	r0, [r4, #VW_LIST]
	ldr	r0, =vi_find
	cmp	r2, r0
	beq	.Len_out		@ from AUTO: circuit AUTO already, no extra restart
	movs	r0, #CA
	bl	ds_circuit
	bl	fn_08009f10		@ the measurement restart
	b	.Len_out
.Len_list:
	bl	vw_item
	cbz	r0, .Len_out
	ldr	r1, [r4, #VW_LIST]
	ldr	r2, [r4, #VW_OLDL]
	cmp	r1, r2
	beq	.Len_out		@ the same list: as it is
	str	r1, [r4, #VW_OLDL]
	ldr	r3, =OWN_ENG
	ldr	r2, [r3, #EN_PMAT]
	movs	r1, #0
	str	r1, [r3, #EN_PMAT]
	ldr	r1, [r4, #VW_CH]
	cbnz	r2, .Len_pm		@ the part type picked by hand (vw_pmatch)
	cbnz	r1, .Len_out		@ (an item picked already)
.Len_pm:
	ldr	r1, [r0, #IT_FLAGS]
	tst	r1, #F_HEALTH
	bne	.Len_out		@ C:HEALTH applies and asks itself
	mov	r4, r0
	bl	vw_keep
	beq	.Len_kept		@ its settings in force already: no restart (v1.02.45: C, D, Q,
	mov	r0, r4			@   PHASE, X are views of one reading)
	bl	vw_apply
	b	.Len_out
.Len_kept:
	ldr	r0, [r4, #IT_CIRC]	@ (series / parallel / auto: the display model only)
	bl	ds_circuit
	bl	fn_0800da6c		@ the cursor labels and values redrawn
.Len_out:
	pop	{r4, pc}
	.ltorg

@ vw_keep - r0 = item: eq when the settings in force are its own, so applying it would only restart:
@   frequency (F_AUTOF items: the one we set last, VW_AFSET, so a found band stays), level and offset
@   (vw_cval), range AUTO (v1.02.45; the circuit is only the display model: vw_enter sets the item's
@   without a restart). Changes r0..r3, r12.
	.thumb_func
	.type	vw_keep, %function
vw_keep:
	push	{r4, lr}
	mov	r4, r0
	ldr	r1, [r4, #IT_FLAGS]
	tst	r1, #F_AUTOF
	beq	.Lkp_fix
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_AFSET]
	b	.Lkp_f
.Lkp_fix:
	bl	vw_ifreq
.Lkp_f:
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	cmp	r1, r0
	bne	.Lkp_out
	bl	vw_cval
	ldr	r2, =OWN_LVL
	ldr	r3, [r2, #LV_SET]
	cmp	r3, r0
	bne	.Lkp_out
	ldr	r2, =V_BIAS
	ldr	r3, [r2]
	cmp	r3, r1
	bne	.Lkp_out
	ldr	r2, =V_RANGE
	ldr	r3, [r2]
	cmp	r3, #0
.Lkp_out:
	pop	{r4, pc}

@ vw_pmatch - r0 = list (kept): r1 = the item of the part type picked by hand (EN_PNAME): the same
@   name, else the first of the same family (vw_fam: ELCO / TANTAL / ceramic / film), r2 = 1; none
@   (or nothing picked): r1 = 0, r2 = 0 (v1.02.45). Changes r1..r3, r12.
	.thumb_func
	.type	vw_pmatch, %function
vw_pmatch:
	push	{r4, r5, r6, lr}
	movs	r1, #0
	movs	r2, #0
	ldr	r12, =OWN_ENG
	ldr	r4, [r12, #EN_PNAME]
	cbz	r4, .Lpm_out
	ldr	r5, [r0, #L_N]
	add	r6, r0, #L_ITEMS
.Lpm_ex:
	ldr	r3, [r6, #IT_NAME]
	cmp	r3, r4
	beq	.Lpm_hit
	adds	r6, r6, #IT_SIZE
	adds	r1, r1, #1
	cmp	r1, r5
	blo	.Lpm_ex
	mov	r3, r4
	bl	vw_fam
	mov	r4, r3			@ r4 = its family
	movs	r1, #0
	cmp	r4, #0xFF
	beq	.Lpm_none
	add	r6, r0, #L_ITEMS
.Lpm_fm:
	ldr	r3, [r6, #IT_NAME]
	bl	vw_fam
	cmp	r3, r4
	beq	.Lpm_hit
	adds	r6, r6, #IT_SIZE
	adds	r1, r1, #1
	cmp	r1, r5
	blo	.Lpm_fm
.Lpm_none:
	movs	r1, #0
	movs	r2, #0
	b	.Lpm_out
.Lpm_hit:
	movs	r2, #1
.Lpm_out:
	pop	{r4, r5, r6, pc}

@ vw_fam - r3 = a part type name -> r3 = its family (vw_fams), 0xFF none. Changes r2, r3, r12.
	.thumb_func
	.type	vw_fam, %function
vw_fam:
	ldr	r12, =vw_fams
.Lfm_next:
	ldr	r2, [r12], #8
	cmp	r2, #0
	beq	.Lfm_none
	cmp	r2, r3
	bne	.Lfm_next
	ldr	r3, [r12, #-4]
	bx	lr
.Lfm_none:
	movs	r3, #0xFF
	bx	lr
	.ltorg

@ vw_main - r0 = the main quantity 1 R, 2 C, 3 L, 4 Z: Func, or with Func AUTO its class
@   (MF_AUTO, R while undecided). Changes r0, r1.
	.thumb_func
	.type	vw_main, %function
vw_main:
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #4
	it	hi
	movhi	r0, #0
	cbnz	r0, .Lm_out
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_AUTO]
	cmp	r0, #1
	blo	.Lm_r
	cmp	r0, #3
	bls	.Lm_out
.Lm_r:
	movs	r0, #1
.Lm_out:
	bx	lr

@ ----------------------------------------------------------------------------
@ own_vw_paint - the screen as the file header says (screen 1 only); from fmt.s own_row_draw
@   after each row draw, and after our own changes. Sets a flag, position or text only when it
@   differs.
@ ----------------------------------------------------------------------------
	.global	own_vw_paint
	.thumb_func
	.type	own_vw_paint, %function
own_vw_paint:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #2
	beq	.Lq_two
	cmp	r0, #1
	bne	.Lq_out
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lq_out
	ldr	r4, =OWN_PICK
	bl	vw_shown_row
	mov	r5, r0			@ r5 = the row shown
	bl	vw_hview
	cbz	r0, .Lq_rows
	movs	r5, #2			@ the result pages: no reading
.Lq_rows:
	ldr	r6, =V_GLY
	movs	r7, #0			@ r7 = row
.Lq_row:
	add	r8, r6, r7, lsl #5
	movs	r9, #0
.Lq_glyph:
	ldr	r0, [r8, r9, lsl #2]
	cmp	r7, r5
	bne	.Lq_ghide
	bl	vw_show
	ldr	r0, [r8, r9, lsl #2]
	mov	r1, #Y_G
	bl	vw_sety
	b	.Lq_gnext
.Lq_ghide:
	bl	vw_hide
.Lq_gnext:
	adds	r9, r9, #1
	cmp	r9, #8
	blo	.Lq_glyph
	ldr	r0, =V_UNITS
	ldr	r0, [r0, r7, lsl #2]
	cmp	r7, r5
	bne	.Lq_uhide
	cbz	r0, .Lq_unext
	movs	r1, #Y_U		@ moved only: fn_0800d294 / fn_0800d3d8 show or hide it after
					@ each row draw (hidden for unit index 0: D, Q, OL); shown here it
					@ was a stale ohm beside Q
	ldr	r2, [r0, #0x24]		@ its image (fn_08021c14)
	ldr	r3, =d_08040a28		@ the degree sign: at the top, not the bottom
	cmp	r2, r3
	it	eq
	mvneq	r1, #(-Y_DEG - 1)
	bl	vw_sety
	b	.Lq_unext
.Lq_uhide:
	bl	vw_hide
.Lq_unext:
	adds	r7, r7, #1
	cmp	r7, #2
	blo	.Lq_row
	ldr	r8, =V_OBJS
	ldr	r0, [r8, #OB_ROW1]
	bl	vw_hide
	ldr	r0, [r8, #OB_ROW2]
	bl	vw_hide
	ldr	r0, [r8, #OB_BOX1]
	bl	vw_hide
	ldr	r0, [r8, #OB_BOX2]
	bl	vw_hide
	@ the mode name
	bl	vw_mode_text		@ r0 = text (VW_MTXT)
	mov	r1, r0
	ldr	r0, [r8, #OB_FUNC_TXT]
	ldrb	r2, [r0, #0x48]		@ label recolor on (bit 4): "#EEF6FF item#" draws the item white
	orr	r2, r2, #0x10
	strb	r2, [r0, #0x48]
	bl	vw_set_text
	cbz	r0, .Lq_info
	ldr	r0, [r8, #OB_FUNC_TXT]
	bl	vw_yellow_text
	ldr	r0, [r8, #OB_FUNC_TXT]	@ left-aligned beside the Func picture (the vendor centres
	movs	r1, #7			@ it at x -96, ui_41.s 348-352: a long name grew over it)
	movs	r2, #34
	movs	r3, #2
	bl	fn_08023170
.Lq_info:
	bl	vw_paint_info
	mov	r0, r5
	bl	vw_bar
.Lq_out:
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}
@ screen 2: the compare builder fn_0800d50c builds the measure screen first (fn_0800ca2c, whose
@   display call runs this paint as screen 1), then hides row 1 and the 2ND box itself. The
@   vendor layout of row 0 back: its glyphs and unit shown at y -40 / -26, the 1ST box shown (it
@   holds the checker's CNT; its letter hidden), the row-2 letter shown, the Func label the vendor's text (fn_0800f294's table 0x20000258 by language
@   and Func) in white.
.Lq_two:
	movs	r0, #10			@ none of our screen-1 labels over the checker
	bl	vw_labels_hide
	ldr	r6, =V_GLY
	movs	r9, #0
.Lq_two_g:
	ldr	r0, [r6, r9, lsl #2]
	bl	vw_show
	ldr	r0, [r6, r9, lsl #2]
	mvn	r1, #39			@ -40
	bl	vw_sety
	adds	r9, r9, #1
	cmp	r9, #8
	blo	.Lq_two_g
	ldr	r0, =V_UNITS
	ldr	r0, [r0]
	bl	vw_show
	ldr	r0, =V_UNITS
	ldr	r0, [r0]
	mvn	r1, #25			@ -26
	bl	vw_sety
	ldr	r8, =V_OBJS
	ldr	r0, [r8, #OB_BOX1]
	bl	vw_show
	ldr	r0, [r8, #OB_ROW1]
	bl	vw_hide			@ the box shows the checker's counters, not the letter
	ldr	r0, [r8, #OB_ROW2]
	bl	vw_show
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #4
	bhi	.Lq_out
	ldr	r1, =V_LANG
	ldr	r1, [r1]
	cmp	r1, #16
	bhi	.Lq_out
	movs	r2, #24
	mul	r1, r1, r2
	add	r1, r1, r0, lsl #2
	ldr	r2, =V_FUNC_NAMES
	ldr	r1, [r2, r1]		@ the vendor's Func name
	ldr	r0, [r8, #OB_FUNC_TXT]
	bl	vw_set_text
	cmp	r0, #0
	beq	.Lq_out
	movs	r0, #0xFF
	movs	r1, #0xFF
	movs	r2, #0xFF
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	ldr	r0, [r8, #OB_FUNC_TXT]
	movs	r2, #0
	bl	fn_08026694		@ white again
	ldr	r0, [r8, #OB_FUNC_TXT]
	movs	r1, #9			@ the vendor's place again
	mvn	r2, #0x5F
	movs	r3, #2
	bl	fn_08023170
	b	.Lq_out

@ vw_bar - the settling bar at the left edge: how far the noise may still move the value shown (r0 = its row:
@   EN_BE0 / EN_BE1, the error that also limits its digits). Hidden at FAST (no error), without a part, under a
@   window and on the health items. One picture whose rows are painted from EN_BARN (eng_draw.c). Changes r0..r3, r12, s0..s15.
	.equ	BAR_X,		8
	.equ	BAR_Y,		45
	.thumb_func
	.type	vw_bar, %function
vw_bar:
	push	{r4, r5, r6, lr}
	ldr	r6, =OWN_ENG
	movs	r5, #0			@ r5 = segments lit
	cmp	r0, #2
	bhs	.Lvb_n			@ the result pages: no reading
	add	r1, r6, r0, lsl #2
	vldr	s0, [r1, #EN_BE0]
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_BST]
	cbz	r0, .Lvb_n		@ no part
	ldr	r0, [r4, #VW_WIN]
	cbnz	r0, .Lvb_n		@ a window over it
	ldr	r0, [r4, #VW_HON]
	cbz	r0, .Lvb_e
	bl	vw_item			@ a health item: its two lines are there
	cbz	r0, .Lvb_e
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	bne	.Lvb_n
.Lvb_e:
	bl	own_bar_lit
	mov	r5, r0
.Lvb_n:
	movw	r0, #O_ENG + EN_BAR - O_PICK
	bl	vw_obj
	movs	r4, r0
	bne	.Lvb_have
	cbz	r5, .Lvb_out		@ made when first needed
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cbz	r0, .Lvb_out
	bl	fn_0802122c		@ a picture object on the root
	movs	r4, r0
	beq	.Lvb_out
	str	r4, [r6, #EN_BAR]
	movs	r0, #0
	str	r0, [r6, #EN_BARN]
	mov	r0, r4
	movs	r1, #1			@ top left
	movs	r2, #BAR_X
	movs	r3, #BAR_Y
	bl	fn_08023170
.Lvb_have:
	mov	r0, r4
	cbnz	r5, .Lvb_show
	bl	vw_hide
	b	.Lvb_out
.Lvb_show:
	ldr	r1, [r6, #EN_BARN]
	cmp	r1, r5
	beq	.Lvb_same
	str	r5, [r6, #EN_BARN]
	ldr	r1, =vw_barpic
	bl	fn_08021c14		@ drawn again
	mov	r0, r4
.Lvb_same:
	bl	vw_show
.Lvb_out:
	pop	{r4, r5, r6, pc}
	.ltorg
	.p2align 2
vw_barpic:	.word	9 | 0x300 | 10 << 10 | 137 << 21, vw_barl, vw_barc
vw_barc:	.byte	0x21, 0x14, 0x08, 0xFF		@ b g r a: the screen's color,
	.byte	0x36, 0x3E, 0xE0, 0xFF, 0x28, 0xB4, 0xF0, 0xFF, 0x55, 0xDD, 0x33, 0xFF	@ lit: red, yellow, green
	.byte	0x24, 0x1B, 0x2A, 0xFF, 0x22, 0x2E, 0x2D, 0xFF, 0x29, 0x34, 0x0F, 0xFF	@ not lit
	.fill	9 * 4, 1, 0
vw_barl:	.byte	0xFE, 0xFF			@ eng_draw.c DR_BAR
	.p2align 2

@ vw_mode_text - r0 = VW_MTXT with the mode name written. Changes r0..r3, r12.
	.thumb_func
	.type	vw_mode_text, %function
vw_mode_text:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	add	r5, r4, #VW_MTXT	@ r5 = write pointer
	ldr	r0, =OWN_CONT		@ the continuity tester (eng_cont.c)
	ldr	r0, [r0]
	cbz	r0, .Lmt_func
	mov	r0, r5
	ldr	r1, =vt_cont
	bl	vw_cat
	b	.Lmt_out
.Lmt_func:
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #4
	it	hi
	movhi	r0, #0
	ldr	r1, =vt_func
	ldrb	r6, [r1, r0]		@ r6 = 'A', 'R', 'C', 'L', 'Z'
	ldr	r1, [r4, #VW_SEC]
	cbnz	r1, .Lmt_sec
	cmp	r6, #'A'
	bne	.Lmt_alone
	mov	r0, r5
	ldr	r1, =vt_auto
	bl	vw_cat
	b	.Lmt_out
.Lmt_alone:				@ [C]: brackets in the label colour, the letter white
	movs	r0, #'['
	strb	r0, [r5], #1
	mov	r0, r5
	ldr	r1, =vt_tw
	bl	vw_cat
	strb	r6, [r0], #1
	ldr	r1, =vt_tend
	bl	vw_cat
	b	.Lmt_out
.Lmt_sec:				@ C:[ESR]: "C:[" and "]" in the label colour, the item white
	strb	r6, [r5], #1
	movs	r0, #':'
	strb	r0, [r5], #1
	movs	r0, #'['
	strb	r0, [r5], #1
	mov	r3, r1
	mov	r0, r5
	ldr	r1, =vt_tw
	bl	vw_cat
	mov	r5, r0
	mov	r1, r3
	cmp	r1, #2
	bne	.Lmt_secv
	ldr	r1, =vt_health
	b	.Lmt_cat
.Lmt_secv:
	ldr	r1, =V_SECONDARY
	ldr	r1, [r1]
	cmp	r1, #4
	it	hi
	movhi	r1, #4
	ldr	r2, =vt_secs
	ldr	r1, [r2, r1, lsl #2]
	ldr	r2, =V_SERPAR
	ldr	r2, [r2]
	ldr	r3, =vt_esr
	cmp	r1, r3
	bne	.Lmt_cat
	cbz	r2, .Lmt_cat
	ldr	r1, =vt_rp		@ R in parallel: Rp
.Lmt_cat:
	mov	r0, r5
	bl	vw_cat
	ldr	r1, =vt_tend
	bl	vw_cat
.Lmt_out:
	add	r0, r4, #VW_MTXT
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ vw_paint_info - the two health lines and the values set (top right): shown with a HEALTH item
@   in force and VW_HON, else hidden. Line 1 (22 px): MEASURING (gray) while a part is measured,
@   else the verdict GOOD / CHECK / BAD coloured (NO PART before the first). Line 2 (18 px): the
@   result "ESR 62%  D 23%  C -4%" (ESR for ELCO only), or before one the limits "ESR<0.332<ohm>
@   max ESR 0.332<ohm>  D 0.150" (" est." above 100 V; "max D 0.025" for the others, " est." on the tantalum D). The 18 px font has
@   letters, digits, space and % + , - . / : = [ ] ohm only (no < or parentheses).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_paint_info, %function
vw_paint_info:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_PICK
	add	r7, r4, #VW_TXT2
	bl	vw_hview
	cbz	r0, .Lpi_norm
	movs	r0, #VW_INFO1		@ a result: its pages in place of the lines
	bl	vw_obj
	bl	vw_hide
	movs	r0, #VW_INFO2
	bl	vw_obj
	bl	vw_hide
	bl	vw_pages
	b	.Lpi_hset
.Lpi_norm:
	movs	r0, #3			@ no result: the page labels hidden
	bl	vw_labels_hide
	ldr	r0, [r4, #VW_HON]
	cmp	r0, #0
	beq	.Lpi_hide
	bl	vw_item
	cmp	r0, #0
	beq	.Lpi_hide
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lpi_hide
	movs	r0, #VW_INFO1
	bl	vw_obj
	cbnz	r0, .Lpi_have
	movs	r0, #0xFF
	str	r0, [r4, #VW_HCLS]	@ a new label: its colour to set
.Lpi_have:
	movs	r0, #VW_INFO1
	ldr	r1, =FONT_L
	movs	r2, #42
	bl	vw_label
	movs	r5, r0
	beq	.Lpi_out
	movs	r0, #VW_INFO2
	ldr	r1, =FONT_S
	movs	r2, #66
	bl	vw_label
	movs	r6, r0
	beq	.Lpi_out
	ldr	r1, =vt_dash		@ phase 0: NO PART
	ldr	r0, [r4, #VW_HPH]
	cmp	r0, #1
	it	eq
	ldreq	r1, =vt_meas		@ measuring
	mov	r0, r5
	bl	vw_set_text
	ldr	r0, [r4, #VW_HCLS]
	cbz	r0, .Lpi_l2
	movs	r1, #0
	str	r1, [r4, #VW_HCLS]	@ the muted colour
	mov	r0, r5
	bl	vw_ccol
.Lpi_l2:
	mov	r0, r7			@ line 2: the limits
	bl	vw_hx
	tst	r0, #HX_ESR
	mov	r0, r7
	beq	.Lpi_ld
	ldr	r1, =vt_esrlt
	bl	vw_cat
	mov	r8, r0
	bl	vw_limit		@ s0 = the ESR limit, ohm
	mov	r0, r8
	bl	vw_fcat
	ldr	r1, =vt_ohm1
	bl	vw_cat
	bl	vw_estcat
	ldr	r1, =vt_sp2
	bl	vw_cat
	ldr	r1, =vt_dlt
	b	.Lpi_ld2
.Lpi_ld:
	ldr	r1, =vt_dmax		@ no ESR: "max D 0.025"
.Lpi_ld2:
	bl	vw_cat
	mov	r8, r0
	bl	vw_dlimit		@ s0 = the D limit
	mov	r0, r8
	bl	vw_fcat
	mov	r0, r6
	mov	r1, r7
	bl	vw_set_text
	mov	r0, r5
	bl	vw_show
	mov	r0, r6
	bl	vw_show
.Lpi_hset:
	movs	r0, #VW_HSET		@ the values set, under the top bar on the right
	ldr	r1, =FONT_S
	mvn	r2, #1			@ y -2: top right (vw_label)
	bl	vw_label
	movs	r6, r0
	beq	.Lpi_out
	mov	r0, r7
	ldr	r1, [r4, #VW_HC]
	bl	vw_utoa
	movs	r1, #' '
	strb	r1, [r0], #1
	ldr	r1, [r4, #VW_HU]
	ldr	r2, =vw_units
	ldr	r1, [r2, r1, lsl #2]
	bl	vw_cat
	mov	r8, r0
	bl	vw_needv
	mov	r5, r0
	cmp	r5, #2
	bne	.Lpi_v
	ldr	r1, [r4, #VW_HCASE]
	cmp	r1, #0
	it	eq
	moveq	r5, #0			@ the case unknown: not shown
.Lpi_v:
	cmp	r5, #0
	mov	r0, r8
	beq	.Lpi_hs			@ no voltage / case
	movs	r1, #' '
	strb	r1, [r0], #1
	mov	r8, r0
	mov	r0, r5
	bl	vw_f5text
	mov	r1, r0
	mov	r0, r8
	bl	vw_cat
	cmp	r5, #1
	bne	.Lpi_hs
	ldr	r1, =vt_wv
	bl	vw_cat
	ldr	r1, [r4, #VW_CH]
	ldr	r2, [r4, #VW_HGR]
	cmp	r1, #HT_ELCO
	it	eq
	cmpeq	r2, #1
	bne	.Lpi_hs
	ldr	r1, =vt_glow		@ ELCO Low ESR: " Low ESR" (Standard not shown)
	bl	vw_cat
.Lpi_hs:
	mov	r0, r6
	mov	r1, r7
	bl	vw_set_text
	mov	r0, r6
	bl	vw_show
	b	.Lpi_out
.Lpi_hide:
	movs	r0, #6			@ the page and health lines and the values set
	bl	vw_labels_hide
.Lpi_out:
	pop	{r4, r5, r6, r7, r8, pc}

@ vw_ccol - r0 = label, r1 = class: the text colour of the class (vw_hcol). AAPCS.
	.thumb_func
	.type	vw_ccol, %function
vw_ccol:
	push	{r4, lr}
	mov	r4, r0
	ldr	r0, =vw_hcol
	add	r0, r0, r1, lsl #2
	ldrb	r1, [r0, #1]
	ldrb	r2, [r0, #2]
	ldrb	r0, [r0]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_08026694
	pop	{r4, pc}

@ vw_hest - r0 = 1 when the ESR limit is an estimate: ELCO Standard at 6.3 V or above 250 V (outside
@   the Peak table), ELCO Low ESR above 100 V, TANTAL with the case unknown or POLYMER.
@   Changes r0, r1.
	.thumb_func
	.type	vw_hest, %function
vw_hest:
	ldr	r1, =OWN_PICK
	ldr	r0, [r1, #VW_CH]
	cmp	r0, #HT_TANT
	beq	.Lhe_t
	ldr	r0, [r1, #VW_HGR]
	ldr	r1, [r1, #VW_HV]
	cbz	r0, .Lhe_std
	cmp	r1, #7			@ Low ESR: above 100 V (index 7)
	b	.Lhe_hi
.Lhe_std:
	subs	r1, r1, #1		@ Standard: index 0 (6.3 V) or above 10 (250 V)
	cmp	r1, #9
.Lhe_hi:
	ite	hi
	movhi	r0, #1
	movls	r0, #0
	bx	lr
.Lhe_t:
	ldr	r0, [r1, #VW_HCASE]
	cmp	r0, #0
	it	ne
	cmpne	r0, #N_CASES - 1	@ POLYMER
	ite	eq
	moveq	r0, #1
	movne	r0, #0
	bx	lr

@ vw_estcat - r0 = text end: " est." added when vw_hest -> r0 = the new end. Changes r1..r3.
	.thumb_func
	.type	vw_estcat, %function
vw_estcat:
	push	{r4, lr}
	mov	r4, r0
	bl	vw_hest
	mov	r1, r0
	mov	r0, r4
	cbz	r1, .Les_out
	ldr	r1, =vt_est
	bl	vw_cat
.Les_out:
	pop	{r4, pc}

@ vw_hview - r0 = 1 when the result pages show: C:HEALTH (VW_HON, an F_HEALTH item) with a
@   result (VW_HVER; cleared when a new part is put on). Changes r0..r3, r12.
	.thumb_func
	.type	vw_hview, %function
vw_hview:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_HON]
	cbz	r0, .Lhv_no
	ldr	r0, [r4, #VW_HVER]
	cbz	r0, .Lhv_no
	bl	vw_item
	cbz	r0, .Lhv_no
	ldr	r0, [r0, #IT_FLAGS]
	ubfx	r0, r0, #2, #1		@ F_HEALTH
	pop	{r4, pc}
.Lhv_no:
	movs	r0, #0
	pop	{r4, pc}

@ vw_hword - r0 = check (HC_*) -> r0 = its class, r1 = its word: OK, HIGH (LOW for a C below the
@   set value), BAD. Changes r2, r3, r12.
	.thumb_func
	.type	vw_hword, %function
vw_hword:
	ldr	r2, =OWN_PICK
	add	r1, r2, r0
	ldrb	r1, [r1, #VW_HCC]
	ldr	r3, =vt_words
	ldr	r3, [r3, r1, lsl #2]
	cmp	r0, #HC_C
	bne	.Lhw_out
	cmp	r1, #2
	bne	.Lhw_out
	ldr	r12, [r2, #VW_HPC]
	cmp	r12, #0
	it	lt
	ldrlt	r3, =vt_wlow
.Lhw_out:
	mov	r0, r1
	mov	r1, r3
	bx	lr

@ vw_hvl - r0 = check HC_ESR .. HC_HF -> s0 = its value, s1 = its limit: ESR / vw_limit, D /
@   vw_dlimit, the D rise at 120 Hz / vw_dlimit, D at 10 kHz / vw_hflim. Changes r0..r3, r12,
@   s0..s5.
	.thumb_func
	.type	vw_hvl, %function
vw_hvl:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	mov	r5, r0
	cmp	r5, #HC_ESR
	bne	.Lvl_hf
	bl	vw_limit
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HESR]
	pop	{r4, r5, r6, pc}
.Lvl_hf:
	cmp	r5, #HC_HF
	bne	.Lvl_d
	bl	vw_hflim
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HDH]
	pop	{r4, r5, r6, pc}
.Lvl_d:
	bl	vw_cfreq
	mov	r6, r0
	bl	vw_dlimit
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HD]
	cmp	r5, #HC_LEAK
	bne	.Lvl_out
	vldr	s2, [r4, #VW_HDL]
	vsub.f32	s0, s2, s0	@ C / D at 1 kHz, leak at the low f: D(low) - D(1k)
	cmp	r6, #1000
	beq	.Lvl_out
	vneg.f32	s0, s0		@ C / D at 120 Hz, leak at 1 kHz
.Lvl_out:
	pop	{r4, r5, r6, pc}

@ vw_pages - the result page VW_HPG: the page number top left ("< 2/4 >" with
@   triangles), the title (FONT_L, the class colour: the verdict, or the check and its word) and
@   the text (FONT_S, colour commands, OWN_HTXT): page 0 a line per check run (its %, its word),
@   page k the check VW_HORD[k - 1]: its value and limit, what it means, " est." note. AAPCS.
	.thumb_func
	.type	vw_pages, %function
vw_pages:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_PICK
	movs	r0, #VW_PGL
	ldr	r1, =FONT_S
	mvn	r2, #0			@ top left
	bl	vw_label
	movs	r6, r0
	beq	.Lpg_out
	add	r0, r4, #VW_TXT1
	ldr	r1, =vt_pgl
	bl	vw_cat
	ldr	r1, [r4, #VW_HPG]
	adds	r1, r1, #1
	bl	vw_utoa
	movs	r1, #'/'
	strb	r1, [r0], #1
	ldrb	r1, [r4, #VW_HNC]
	adds	r1, r1, #1
	bl	vw_utoa
	ldr	r1, =vt_pgr
	bl	vw_cat
	mov	r0, r6
	add	r1, r4, #VW_TXT1
	bl	vw_set_text
	mov	r0, r6
	bl	vw_show
	movs	r0, #VW_PG1		@ the title
	bl	vw_obj
	cbnz	r0, .Lpg_t0
	movs	r0, #0xFF
	str	r0, [r4, #VW_PCLS]	@ a new label: its colour to set
.Lpg_t0:
	movs	r0, #VW_PG1
	ldr	r1, =FONT_L
	movw	r2, #(LB_TOP | 50)
	bl	vw_label
	movs	r6, r0
	beq	.Lpg_out
	ldr	r0, [r4, #VW_HPG]
	cbnz	r0, .Lpg_tc
	ldr	r8, [r4, #VW_HVER]	@ page 0: the verdict
	ldr	r1, =vt_verdict
	ldr	r1, [r1, r8, lsl #2]
	b	.Lpg_tset
.Lpg_tc:
	add	r0, r4, r0
	ldrb	r5, [r0, #VW_HORD - 1]	@ r5 = the check of the page
	mov	r0, r5
	bl	vw_hword
	mov	r8, r0
	mov	r7, r1
	add	r0, r4, #VW_TXT1
	ldr	r1, =vt_hname
	ldr	r1, [r1, r5, lsl #2]
	bl	vw_cat
	ldr	r1, =vt_colsp
	bl	vw_cat
	mov	r1, r7
	bl	vw_cat
	add	r1, r4, #VW_TXT1
.Lpg_tset:
	mov	r0, r6
	bl	vw_set_text
	ldr	r0, [r4, #VW_PCLS]
	cmp	r0, r8
	beq	.Lpg_tshow
	str	r8, [r4, #VW_PCLS]
	mov	r0, r6
	mov	r1, r8
	bl	vw_ccol
.Lpg_tshow:
	mov	r0, r6
	bl	vw_show
	movs	r0, #VW_PG2		@ the text
	ldr	r1, =FONT_S
	movw	r2, #(LB_TOP | 78)
	bl	vw_label
	movs	r6, r0
	beq	.Lpg_out
	ldrb	r1, [r6, #0x48]		@ recolor on (bit 4): "#4ADE80 OK#"
	orr	r1, r1, #0x10
	strb	r1, [r6, #0x48]
	ldr	r0, =OWN_HTXT
	ldr	r1, [r4, #VW_HPG]
	cbnz	r1, .Lpg_det
	movs	r5, #0			@ page 0: a line per check run
.Lpg_row:
	add	r1, r4, r5
	ldrb	r1, [r1, #VW_HCC]
	cbz	r1, .Lpg_rnext
	ldr	r1, =vt_hname
	ldr	r1, [r1, r5, lsl #2]
	bl	vw_cat
	ldr	r1, =vt_sp2
	bl	vw_cat
	ldr	r2, =vw_hpoff
	ldrh	r2, [r2, r5, lsl #1]
	ldr	r1, [r4, r2]
	cmp	r5, #HC_C
	bne	.Lpg_rpct
	bl	vw_scat			@ the C deviation: signed
	ldr	r1, =vt_pct1
	b	.Lpg_rw
.Lpg_rpct:
	bl	vw_utoa
	ldr	r1, =vt_pmax
.Lpg_rw:
	bl	vw_cat
	ldr	r1, =vt_sp2
	bl	vw_cat
	bl	vw_wcat
	movs	r1, #'\n'
	strb	r1, [r0], #1
.Lpg_rnext:
	adds	r5, r5, #1
	cmp	r5, #N_HC
	blo	.Lpg_row
	movs	r1, #0
	strb	r1, [r0, #-1]		@ no newline after the last line
	b	.Lpg_set
.Lpg_det:
	add	r1, r4, r1
	ldrb	r5, [r1, #VW_HORD - 1]	@ r5 = the check of the page
	cmp	r5, #HC_C
	bne	.Lpg_dv
	ldr	r1, =vt_off		@ "Off by -4%, allowed +-20%"
	bl	vw_cat
	ldr	r1, [r4, #VW_HPC]
	bl	vw_scat
	ldr	r1, =vt_allow
	bl	vw_cat
	ldr	r1, [r4, #VW_CH]
	ldr	r2, =vw_htype
	ldrb	r1, [r2, r1, lsl #2]	@ HTY_GOOD
	bl	vw_utoa
	ldr	r1, =vt_pct1
	bl	vw_cat
	b	.Lpg_dx
.Lpg_dv:
	ldr	r1, =vt_vlab		@ "D 0.034, max 0.150"
	ldr	r1, [r1, r5, lsl #2]
	cmp	r5, #3			@ the leak: "100 Hz rise " on 60 Hz mains (v1.02.18)
	bne	.Lpg_vl
	ldr	r12, =V_SBEEP
	ldr	r12, [r12]
	tst	r12, #SB_MAINS50
	it	eq
	ldreq	r1, =vt_vl3b
.Lpg_vl:
	bl	vw_cat
	movs	r6, #0			@ r6: the value (0), the limit (1)
.Lpg_dvl:
	mov	r7, r0
	mov	r0, r5
	bl	vw_hvl
	cmp	r6, #0
	it	ne
	vmovne.f32	s0, s1
	mov	r0, r7
	bl	vw_fcat
	cmp	r5, #HC_ESR
	bne	.Lpg_dvo
	ldr	r1, =vt_ohm1
	bl	vw_cat
.Lpg_dvo:
	cbnz	r6, .Lpg_dx
	ldr	r1, =vt_cmax
	bl	vw_cat
	movs	r6, #1
	b	.Lpg_dvl
.Lpg_dx:
	movs	r1, #'\n'
	strb	r1, [r0], #1
	mov	r7, r0
	mov	r0, r5
	bl	vw_hword		@ r0 = class
	cmp	r0, #1
	ldr	r1, =vt_xok
	beq	.Lpg_dxc
	ldr	r1, =vt_xpl
	ldr	r1, [r1, r5, lsl #2]
	cmp	r5, #HC_C
	bne	.Lpg_dxc
	ldr	r2, [r4, #VW_HPC]
	cmp	r2, #0
	it	ge
	ldrge	r1, =vt_xchi
.Lpg_dxc:
	mov	r0, r7
	bl	vw_cat
	cmp	r5, #HC_ESR
	bne	.Lpg_set
	mov	r7, r0
	bl	vw_hest
	cmp	r0, #0
	mov	r0, r7
	beq	.Lpg_set
	ldr	r1, [r4, #VW_CH]	@ TANTAL, case unknown: "set the case"
	ldr	r2, [r4, #VW_HCASE]
	orrs	r1, r2, r1, lsl #8
	cmp	r1, #HT_TANT << 8
	ite	eq
	ldreq	r1, =vt_xcase
	ldrne	r1, =vt_xest
	bl	vw_cat
.Lpg_set:
	movs	r0, #VW_PG2
	bl	vw_obj
	mov	r6, r0
	ldr	r1, =OWN_HTXT
	bl	vw_set_text
	mov	r0, r6
	bl	vw_show
.Lpg_out:
	pop	{r4, r5, r6, r7, r8, pc}

@ vw_scat - r0 = text end, r1 = signed value: "+4" / "-4" -> r0 = the new end. Changes r1..r3,
@   r12.
	.thumb_func
	.type	vw_scat, %function
vw_scat:
	movs	r2, #'+'
	cmp	r1, #0
	itt	lt
	movlt	r2, #'-'
	rsblt	r1, r1, #0
	strb	r2, [r0], #1
	b	vw_utoa

@ vw_wcat - r0 = text end, r5 = check: its word in its colour ("#4ADE80 OK#") -> r0 = the new end.
@   Changes r1..r3, r12.
	.thumb_func
	.type	vw_wcat, %function
vw_wcat:
	push	{r4, r6, r7, lr}
	mov	r7, r0
	mov	r0, r5
	bl	vw_hword
	mov	r6, r1
	ldr	r1, =vw_ccmd
	ldr	r1, [r1, r0, lsl #2]
	mov	r0, r7
	bl	vw_cat
	mov	r1, r6
	bl	vw_cat
	movs	r1, #'#'
	strb	r1, [r0], #1
	movs	r1, #0
	strb	r1, [r0]
	pop	{r4, r6, r7, pc}

@ vw_labels_hide - r0 = how many of vw_lbls to hide (3: the result pages; 6: all the health ones; 10: also MEASURING,
@   the tags and the settling bar, our screen-1 labels, on the compare screen, where the health lines
@   stayed over the checker). AAPCS.
	.thumb_func
	.type	vw_labels_hide, %function
vw_labels_hide:
	push	{r4, lr}
	mov	r4, r0
.Llh_next:
	subs	r4, r4, #1
	bmi	.Llh_out
	adr	r0, vw_lbls
	ldrh	r0, [r0, r4, lsl #1]
	bl	vw_obj
	bl	vw_hide
	b	.Llh_next
.Llh_out:
	pop	{r4, pc}
	.p2align 2
vw_lbls:	.hword	VW_PG1, VW_PG2, VW_PGL, VW_INFO1, VW_INFO2, VW_HSET, VW_BUSY, VW_MPIC, VW_CPIC
	.hword	O_ENG + EN_BAR - O_PICK
	.hword	VW_RPIC, O_FUNC + MF_LPIC - O_PICK	@ (from the 11th: vw_labels_hide's counts stop before)
vw_lbls_end:

@ own_vw_root - in place of fn_0800ca2c's fn_08023678 (ui_41.s 0x0800CA66, the measure screen's new
@   root): our object words (vw_lbls, VW_WIN) cleared first, then fn_08023678 with r0 kept. The old
@   screen's objects are freed, and a freed label's address can come back as a vendor object on the
@   new root, which vw_obj would take for ours (v1.02.12: vw_labels_hide hid the checker's NOM / TOL
@   strip from its second opening on). AAPCS.
	.global	own_vw_root
	.thumb_func
	.type	own_vw_root, %function
own_vw_root:
	push	{r0, r4, r5, lr}
	ldr	r4, =OWN_PICK
	ldr	r5, =vw_lbls
	movs	r1, #0
	str	r1, [r4, #VW_WIN]
	movs	r2, #vw_lbls_end - vw_lbls
.Lvr_next:
	subs	r2, r2, #2
	bmi	.Lvr_out
	ldrh	r3, [r5, r2]
	str	r1, [r4, r3]
	b	.Lvr_next
.Lvr_out:
	pop	{r0, r4, r5, lr}
	b.w	fn_08023678

@ vw_fcat - r0 = text end, s0 = value: it written with 3 / 2 / 1 / 0 decimals (below 1 / 10 / 100
@   / from 100) -> r0 = the new end. Changes r0..r3, r12, s0..s1.
	.thumb_func
	.type	vw_fcat, %function
vw_fcat:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	ldr	r5, =vt_f3
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lfc_fmt
	ldr	r5, =vt_f2
	vmov.f32	s1, #10.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lfc_fmt
	ldr	r5, =vt_f1
	vmul.f32	s1, s1, s1
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lfc_fmt
	ldr	r5, =vt_f0
.Lfc_fmt:
	vmov	r0, s0
	bl	float_to_double
	mov	r2, r0
	mov	r3, r1
	mov	r1, r5
	mov	r0, r4
	bl	fn_08010370		@ sprintf
	mov	r0, r4
	bl	vw_end
	pop	{r4, r5, r6, pc}

@ vw_hsignal - r0 = verdict class (1 GOOD, 2 CHECK, 3 BAD): GOOD green LED and one beep, CHECK
@   both LEDs (orange, level 3) and one beep, BAD red LED and two beeps (cmp.s own_led /
@   own_beep; the LED idle after 1 s). Changes r0..r3, r12.
	.thumb_func
	.type	vw_hsignal, %function
vw_hsignal:
	push	{r4, lr}
	ldr	r1, =vw_hled
	ldrb	r1, [r1, r0]
	ldr	r2, =vw_hbeep
	ldrb	r4, [r2, r0]
	mov	r0, r1
	bl	own_led
	mov	r0, r4
	bl	own_beep
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ The health check of a part (C:HEALTH, item = type, VW_CH): started by OK in the input window
@   (vw_hstart); vw_hstep runs at each publish. Phases (VW_HPH): 0 waiting for a part (the last
@   result stays shown), 1 measuring at the first frequency, 2 (ELCO only) measuring at 120 Hz,
@   3 done (until the probes are lifted). A step is taken once settled (vw_stable).
@   ELCO: ESR at 100 kHz, then C and D at 120 Hz, then back to 100 kHz; the others: C and D at
@   their frequency (TANTAL 120 Hz; the ceramics and films vw_band of the C set).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_hstart, %function
vw_hstart:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	movs	r0, #1
	str	r0, [r4, #VW_HON]
	movs	r0, #0
	str	r0, [r4, #VW_HCLS]
	str	r0, [r4, #VW_HPH]
	str	r0, [r4, #VW_HVER]
	str	r0, [r4, #VW_HN]
	str	r0, [r4, #VW_HT]
	str	r0, [r4, #VW_HSI]
	str	r0, [r4, #VW_HPG]
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	str	r0, [r4, #VW_HPSEQ]	@ publishes from now on
	bl	vw_hplan
	bl	vw_hfreq0
	bl	vw_setfreq
	pop	{r4, pc}

@ vw_hfreq0 - r0 = the first frequency of the type: ELCO / TANTAL 100 kHz (the ESR step), the
@   others the C / D step's. Changes r0..r3, r12, s0..s1.
	.thumb_func
	.type	vw_hfreq0, %function
vw_hfreq0:
	push	{r4, lr}
	bl	vw_hx
	tst	r0, #HX_ESR
	ite	ne
	movne	r0, #HS_ESR
	moveq	r0, #HS_CD
	pop	{r4, lr}
@ vw_sfreq - r0 = step (HS_*) -> r0 = its frequency: ESR 100 kHz; 10 kHz; C / D: ELCO / TANTAL
@   own_lowf, the others vw_band of the C set; leak: own_lowf, or 1 kHz when C / D is at the low one.
@   Changes r0..r3, r12, s0..s1.
	.thumb_func
	.type	vw_sfreq, %function
vw_sfreq:
	push	{r4, lr}
	mov	r4, r0
	ldr	r0, =100000
	cmp	r4, #HS_ESR
	beq	.Lsf_out
	movw	r0, #10000
	cmp	r4, #HS_HF
	beq	.Lsf_out
	bl	vw_cfreq
	cmp	r4, #HS_LEAK
	bne	.Lsf_out
	cmp	r0, #1000
	beq	own_lowf_pop		@ C / D at 1 kHz: the leak at the low frequency
	mov	r0, #1000		@ C / D at the low frequency: the leak at 1 kHz
.Lsf_out:
	pop	{r4, pc}

@ vw_cfreq - r0 = the frequency of the C / D step (vw_sfreq). Changes r0..r3, r12, s0..s1.
	.thumb_func
	.type	vw_cfreq, %function
vw_cfreq:
	push	{r4, lr}
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	cmp	r0, #HT_TANT
	bls	.Lcf_120
	bl	vw_hcuf
	ldr	r0, =vw_k1000
	vldr	s1, [r0]
	vmul.f32	s0, s0, s1	@ nF
	bl	vw_band
	pop	{r4, pc}
.Lcf_120:
	pop	{r4, lr}
	b	own_lowf		@ ELCO / TANTAL: 100 Hz (120 Hz on 50 Hz mains, v1.02.18)

@ vw_hplan - VW_HPLAN: the steps of the type VW_CH (HTY_X) for the C set: ESR at 100 kHz; C and D;
@   leak (120 Hz against the C / D step, C 100 nF and up); D at 10 kHz (C / D at 1 kHz, C up to
@   1 uF: the datasheets give no 10 kHz limit above). Changes r0..r3, r12, s0..s1.
	.thumb_func
	.type	vw_hplan, %function
vw_hplan:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	add	r5, r4, #VW_HPLAN
	bl	vw_hx
	mov	r6, r0
	movs	r0, #HS_ESR
	tst	r6, #HX_ESR
	it	ne
	strbne	r0, [r5], #1
	movs	r0, #HS_CD
	strb	r0, [r5], #1
	bl	vw_hcuf			@ s0 = C, uF
	tst	r6, #HX_LEAK
	beq	.Lpl_hf
	ldr	r0, =vw_k01
	vldr	s1, [r0]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lpl_hf
	movs	r0, #HS_LEAK
	strb	r0, [r5], #1
.Lpl_hf:
	tst	r6, #HX_HF
	beq	.Lpl_end
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bgt	.Lpl_end
	bl	vw_cfreq
	cmp	r0, #1000
	bne	.Lpl_end
	movs	r0, #HS_HF
	strb	r0, [r5], #1
.Lpl_end:
	movs	r0, #0
	strb	r0, [r5]
	pop	{r4, r5, r6, pc}

@ vw_hhas - r0 = step (HS_*) -> r0 = 1 when VW_HPLAN has it. Changes r0..r2.
	.thumb_func
	.type	vw_hhas, %function
vw_hhas:
	ldr	r1, =OWN_PICK + VW_HPLAN
.Lhh_next:
	ldrb	r2, [r1], #1
	cbz	r2, .Lhh_no
	cmp	r2, r0
	bne	.Lhh_next
	movs	r0, #1
	bx	lr
.Lhh_no:
	movs	r0, #0
	bx	lr

	.thumb_func
	.type	vw_hstep, %function
vw_hstep:
	push	{r4, r5, r6, lr}
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_ST]	@ lyrc802 1.02.80: the amplitude sweep runs: no step, its frequency stays
	cmp	r0, #0
	bne.w	.Lhp_out
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_HON]
	cmp	r0, #0
	beq	.Lhp_out
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_HPSEQ]
	cmp	r0, r1
	beq	.Lhp_out		@ no new publish
	str	r0, [r4, #VW_HPSEQ]
	bl	vw_item
	cmp	r0, #0
	beq	.Lhp_out
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lhp_out
	movs	r0, #VW_WIN
	bl	vw_obj
	cmp	r0, #0
	bne	.Lhp_out		@ the input window open
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lhp_out
	ldr	r5, [r4, #VW_HPH]
	bl	vw_is_open
	cmp	r0, #0
	bne	.Lhp_open
	bl	vw_hstray
	cmp	r0, #0
	beq	.Lhp_part
.Lhp_open:
	cmp	r5, #0
	beq	.Lhp_out		@ open, waiting
	cmp	r5, #3
	beq	.Lhp_arm		@ done: its result stays shown
	movs	r0, #0
	str	r0, [r4, #VW_HVER]	@ lifted while measuring: no result,
	bl	vw_hfreq0		@ the first frequency again
	bl	vw_setfreq
.Lhp_arm:
	movs	r0, #0
	str	r0, [r4, #VW_HPH]
	b	.Lhp_paint
.Lhp_part:
	cmp	r5, #3
	beq	.Lhp_out		@ done, the part still on
	cmp	r5, #0
	bne	.Lhp_meas
	movs	r0, #0			@ a new part: the last result gone
	str	r0, [r4, #VW_HVER]
	str	r0, [r4, #VW_HN]
	str	r0, [r4, #VW_HT]
	str	r0, [r4, #VW_HSI]
	str	r0, [r4, #VW_HPG]
	movs	r5, #1
	str	r5, [r4, #VW_HPH]
.Lhp_meas:
	add	r0, r4, #VW_HN
	bl	vw_stable
	cmp	r0, #0
	beq	.Lhp_paint
	ldr	r1, [r4, #VW_HSI]
	add	r2, r4, #VW_HPLAN
	ldrb	r0, [r2, r1]		@ the step just caught
	cmp	r0, #HS_ESR
	bne	.Lhp_d
	ldr	r3, =V_RES_R
	ldr	r3, [r3]
	str	r3, [r4, #VW_HESR]
	b	.Lhp_next
.Lhp_d:
	ldr	r3, =V_D
	ldr	r3, [r3]
	cmp	r0, #HS_CD
	bne	.Lhp_d2
	str	r3, [r4, #VW_HD]
	ldr	r3, =V_RES_C
	ldr	r3, [r3]
	str	r3, [r4, #VW_HCM]
	b	.Lhp_next
.Lhp_d2:
	cmp	r0, #HS_LEAK
	ite	eq
	addeq	r12, r4, #VW_HDL
	addne	r12, r4, #VW_HDH
	str	r3, [r12]
.Lhp_next:
	adds	r1, r1, #1
	str	r1, [r4, #VW_HSI]
	ldrb	r0, [r2, r1]
	cbz	r0, .Lhp_done
	bl	vw_sfreq		@ the next step
	bl	vw_setfreq
	b	.Lhp_paint
.Lhp_done:
	movs	r0, #3
	str	r0, [r4, #VW_HPH]
	movs	r0, #0
	str	r0, [r4, #VW_HPG]
	bl	vw_hjudge
	ldr	r0, [r4, #VW_HVER]
	bl	vw_hsignal
	bl	vw_hfreq0		@ the first frequency again, for the next part
	bl	vw_setfreq
.Lhp_paint:
	bl	own_vw_paint
.Lhp_out:
	pop	{r4, r5, r6, pc}

@ vw_hjudge - the result against the type's limits. Each check run gets its % and class in
@   VW_HCC (1 GOOD, 2 CHECK, 3 BAD; 0 not run): VW_HPC the C deviation % (|dev| <= the type's
@   good % 1, below -bad % 3, else 2; -100 when not a number); VW_HPE ESR % of vw_limit (ELCO,
@   TANTAL); VW_HPD D % of vw_dlimit; VW_HPL the D rise at 120 Hz (leak step) % of vw_dlimit;
@   VW_HPF D at 10 kHz % of vw_hflim (these: <= 100 1, <= 200 2, else 3). VW_HVER the worst class,
@   VW_HORD the checks worst first, VW_HNC their count. Changes r0..r3, r12, s0..s5.
	.thumb_func
	.type	vw_hjudge, %function
vw_hjudge:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	movs	r5, #1			@ r5 = the worst class
	movs	r0, #0
	str	r0, [r4, #VW_HCC]
	strb	r0, [r4, #VW_HCC + 4]
	bl	vw_hcuf
	ldr	r0, =vw_k1000
	vldr	s1, [r0]
	vmul.f32	s1, s0, s1	@ the C set, nF
	vldr	s0, [r4, #VW_HCM]
	vdiv.f32	s0, s0, s1
	vmov.f32	s1, #1.0
	vsub.f32	s0, s0, s1
	vmov.f32	s1, #10.0
	vmul.f32	s0, s0, s1
	vmul.f32	s0, s0, s1	@ deviation, %
	ldr	r0, =vw_kcmax
	vldr	s2, [r0]		@ 999
	vldr	s3, [r0, #4]		@ -100
	vcmp.f32	s0, s0
	vmrs	APSR_nzcv, fpscr
	it	vs
	vmovvs.f32	s0, s3		@ not a number: -100
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s2
	vcmpe.f32	s0, s3
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s3
	vcvtr.s32.f32	s0, s0
	vmov	r0, s0
	str	r0, [r4, #VW_HPC]
	ldr	r1, [r4, #VW_CH]
	ldr	r2, =vw_htype
	add	r2, r2, r1, lsl #2
	ldrb	r3, [r2, #HTY_GOOD]
	ldrb	r2, [r2, #HTY_BAD]
	movs	r1, #1
	cmp	r0, #0
	ite	ge
	movge	r12, r0
	rsblt	r12, r0, #0		@ |dev|
	cmp	r12, r3
	it	hi
	movhi	r1, #2
	cmn	r0, r2			@ dev < -bad
	it	lt
	movlt	r1, #3
	strb	r1, [r4, #VW_HCC + HC_C]
	cmp	r1, r5
	it	hi
	movhi	r5, r1
	bl	vw_hx
	tst	r0, #HX_ESR
	beq	.Lj_d
	bl	vw_limit
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HESR]
	movs	r6, #HC_ESR
	bl	vw_hrec
.Lj_d:
	bl	vw_dlimit
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HD]
	movs	r6, #HC_D
	bl	vw_hrec
	movs	r0, #HS_LEAK
	bl	vw_hhas
	cbz	r0, .Lj_hf
	bl	vw_cfreq
	mov	r6, r0
	bl	vw_dlimit
	vmov.f32	s1, s0
	vldr	s2, [r4, #VW_HD]
	vldr	s3, [r4, #VW_HDL]
	vsub.f32	s0, s3, s2	@ C / D at 1 kHz, the leak step at the low f: D(low) - D(1k)
	cmp	r6, #1000
	beq	.Lj_leak
	vneg.f32	s0, s0		@ C / D at 120 Hz, the leak step at 1 kHz
.Lj_leak:
	movs	r6, #HC_LEAK
	bl	vw_hrec
.Lj_hf:
	movs	r0, #HS_HF
	bl	vw_hhas
	cbz	r0, .Lj_ord
	bl	vw_hflim
	vmov.f32	s1, s0
	vldr	s0, [r4, #VW_HDH]
	movs	r6, #HC_HF
	bl	vw_hrec
.Lj_ord:
	add	r0, r4, #VW_HORD	@ the pages: worst class first
	movs	r1, #3
.Lj_cls:
	movs	r2, #0
.Lj_id:
	add	r3, r4, r2
	ldrb	r3, [r3, #VW_HCC]
	cmp	r3, r1
	it	eq
	strbeq	r2, [r0], #1
	adds	r2, r2, #1
	cmp	r2, #N_HC
	blo	.Lj_id
	subs	r1, r1, #1
	bne	.Lj_cls
	add	r1, r4, #VW_HORD
	subs	r0, r0, r1
	strb	r0, [r4, #VW_HNC]
	str	r5, [r4, #VW_HVER]
	pop	{r4, r5, r6, pc}

@ vw_hrec - (vw_hjudge) s0 = value, s1 = its limit, r6 = check (HC_*), r4 = OWN_PICK: its % stored
@   (vw_hpoff), its class in VW_HCC, r5 = the worse of r5 and it. Changes r0..r3, s0..s2.
	.thumb_func
	.type	vw_hrec, %function
vw_hrec:
	push	{r3, lr}
	bl	vw_hpct
	ldr	r1, =vw_hpoff
	ldrh	r1, [r1, r6, lsl #1]
	str	r0, [r4, r1]
	bl	vw_pclass
	add	r1, r4, r6
	strb	r0, [r1, #VW_HCC]
	cmp	r0, r5
	it	hi
	movhi	r5, r0
	pop	{r3, pc}

@ vw_hflim - s0 = the D limit at 10 kHz (WIMA): PET 0.015 (MKS, up to 1 uF); PP 0.0008 is under
@   what the meter resolves: 0.005 (as its D). Changes r0, s0, s1.
	.thumb_func
	.type	vw_hflim, %function
vw_hflim:
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	cmp	r0, #HT_PET
	ite	eq
	moveq	r0, #15
	movne	r0, #5
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	ldr	r0, =vw_kmil
	vldr	s1, [r0]
	vmul.f32	s0, s0, s1
	bx	lr

@ vw_hstray - r0 = 1 when the reading is the probes' own capacitance, not the part (lifted Kelvin
@   probes read ~23-60 pF, more than the open calibration's ~3.7 pF, so vw_is_open misses them):
@   ELCO / tantalum only, nearly pure capacitance (theta below -80 degrees) under 1 nF. Ceramic
@   and film types: vw_is_open alone (small parts are valid there). Before, it was
@   "under 1/8 of the C set", which hid a real 10 uF part with a stale 82 uF set. Changes r0,
@   r1, s0, s1.
	.thumb_func
	.type	vw_hstray, %function
vw_hstray:
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	cmp	r0, #HT_TANT
	bhi	.Lhs_no			@ ceramic / film
	ldr	r0, =V_THETA
	vldr	s0, [r0]
	ldr	r0, =vw_kstray
	vldr	s1, [r0]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bge	.Lhs_no			@ not a pure capacitance
	ldr	r0, =V_RES_C
	vldr	s0, [r0]
	vmov.f32	s1, #1.0	@ 1 nF
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lhs_yes
.Lhs_no:
	movs	r0, #0
	bx	lr
.Lhs_yes:
	movs	r0, #1
	bx	lr

@ vw_hpct - s0 = value, s1 = limit -> r0 = value / limit in % (rounded, 0 .. 9999). Changes
@   r0, s0..s2.
	.thumb_func
	.type	vw_hpct, %function
vw_hpct:
	vdiv.f32	s0, s0, s1
	vmov.f32	s1, #10.0
	vmul.f32	s0, s0, s1
	vmul.f32	s0, s0, s1
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	bge	.Lpc_pos
	vsub.f32	s0, s0, s0	@ below 0: 0 %
.Lpc_pos:
	vmov.f32	s2, #0.5
	vadd.f32	s0, s0, s2
	movw	r0, #9999
	vmov	s2, r0
	vcvt.f32.u32	s2, s2
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s2
	vcvt.u32.f32	s0, s0
	vmov	r0, s0
	bx	lr

@ vw_pclass - r0 = percent of a limit -> r0 = class: <= 100 1 GOOD, <= 200 2 CHECK, else 3 BAD.
	.thumb_func
	.type	vw_pclass, %function
vw_pclass:
	mov	r1, r0
	movs	r0, #3
	cmp	r1, #200
	it	ls
	movls	r0, #2
	cmp	r1, #100
	it	ls
	movls	r0, #1
	bx	lr

@ vw_f5text - r0 = field 5 kind (1 voltage, 2 case) -> r0 = its value text ("400", "A 3.2mm").
@   Changes r0, r1.
	.thumb_func
	.type	vw_f5text, %function
vw_f5text:
	ldr	r1, =OWN_PICK
	cmp	r0, #2
	ittte	eq
	ldreq	r0, [r1, #VW_HCASE]
	ldreq	r1, =vw_cases
	ldreq	r0, [r1, r0, lsl #2]
	ldrne	r0, [r1, #VW_HV]
	it	ne
	ldrne	r1, =vw_volts
	it	ne
	ldrne	r0, [r1, r0, lsl #2]
	bx	lr

@ vw_needv - r0 = field 5 of the type VW_CH (HTY_V): 0 none, 1 the rated voltage (its limits use
@   it), 2 the case (TANTAL: its ESR limit). Changes r0, r1.
	.thumb_func
	.type	vw_needv, %function
vw_needv:
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	ldr	r1, =vw_htype
	add	r1, r1, r0, lsl #2
	ldrb	r0, [r1, #HTY_V]
	bx	lr

@ vw_hcuf - s0 = the C set, uF (VW_HC in the unit VW_HU). Changes r0, r1, s0, s1.
	.thumb_func
	.type	vw_hcuf, %function
vw_hcuf:
	ldr	r0, =OWN_PICK
	ldr	r1, [r0, #VW_HC]
	vmov	s0, r1
	vcvt.f32.u32	s0, s0
	ldr	r1, [r0, #VW_HU]
	ldr	r0, =vw_uscale
	add	r0, r0, r1, lsl #2
	vldr	s1, [r0]
	vmul.f32	s0, s0, s1
	bx	lr

@ vw_dlimit - s0 = the D (tan delta) limit of the type VW_CH at vw_volts[VW_HV] and the C set:
@   vw_dtab (thousandths); ELCO + 0.02 per 1000 uF above 1000 uF; X7R 0.10 at 10 V or below
@   with 1 uF or more; TANTAL by C (vw_ttab). The limits are at 120 Hz: with the C / D step at 100 Hz
@   (vw_cfreq) the limit / 1.2. Changes r0..r3, r12, s0..s3.
	.thumb_func
	.type	vw_dlimit, %function
vw_dlimit:
	push	{r4, r5, r6, lr}
	bl	vw_cfreq
	mov	r5, r0			@ r5 = the C / D frequency
	ldr	r4, =OWN_PICK
	bl	vw_hcuf			@ s0 = C, uF
	ldr	r0, [r4, #VW_CH]
	ldr	r1, [r4, #VW_HV]
	cmp	r0, #HT_TANT
	beq	.Ldl_tant
	movs	r2, #N_VOLTS * 2
	ldr	r3, =vw_dtab
	mla	r3, r0, r2, r3
	ldrh	r2, [r3, r1, lsl #1]
	vmov	s2, r2
	vcvt.f32.u32	s2, s2		@ thousandths
	cmp	r0, #HT_X7R
	beq	.Ldl_x7r
	cmp	r0, #HT_ELCO
	bne	.Ldl_out
	ldr	r3, =vw_k1000
	vldr	s1, [r3]
	vsub.f32	s3, s0, s1	@ uF above 1000
	vcmpe.f32	s3, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Ldl_out
	vldr	s1, [r3, #4]		@ 0.02: 20 thousandths per 1000 uF
	vmla.f32	s2, s3, s1
	b	.Ldl_out
.Ldl_x7r:
	cmp	r1, #1			@ 10 V or below
	bhi	.Ldl_out
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Ldl_out
	movs	r2, #100
	vmov	s2, r2
	vcvt.f32.u32	s2, s2
	b	.Ldl_out
.Ldl_tant:
	ldr	r3, =vw_ttab
.Ldl_tl:
	vldr	s1, [r3]		@ up to this C, uF
	vldr	s2, [r3, #4]		@ the limit, thousandths
	adds	r3, r3, #8
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bgt	.Ldl_tl
.Ldl_out:
	ldr	r3, =vw_kmil
	vldr	s1, [r3]
	vmul.f32	s0, s2, s1
	cmp	r5, #100
	bne	.Ldl_ret
	ldr	r3, =0x3F555555		@ C / D at 100 Hz (60 Hz mains, v1.02.18): the limit / 1.2, as D x 1.2
	vmov	s1, r3			@   against the 120 Hz datasheet limit (D = 2 pi f ESR C)
	vmul.f32	s0, s0, s1
.Ldl_ret:
	pop	{r4, r5, r6, pc}

@ vw_finder - Func AUTO is a finder: once its class (MF_AUTO 1 R, 2 C, 3 L) has
@   held over a settled reading (vw_stable, catch VW_FN), Func is set to it (ds_func) as the Func
@   key would: R -> R AUTO (vw_rfind), L -> L AUTO (list item 0, vw_lfind), C -> CERAMIC as picked
@   with RANGE (EN_PNAME; auto frequency, no bias: the polarity is unknown). VW_FIND marks
@   the mode as the finder's: lifting the part (two open publishes in a row, 1 s or more after the
@   switch) returns to Func AUTO with the finder's settings (vi_find: 1 kHz, 0.6 V, no bias, range
@   AUTO), whatever was set by hand meanwhile (AUTO is the gate); only another Func (key,
@   USB) clears VW_FIND: the user's own pick stays. HEALTH stays too, for its result and the next part.
@   FREQ, LEVEL, OFFSET set by hand in Func AUTO (MANUAL) do not stop it: they are taken along.
	.thumb_func
	.type	vw_finder, %function
vw_finder:
	push	{r4, r5, r6, lr}
	ldr	r0, =OWN_AMP
	ldr	r0, [r0, #AM_REC]
	cmp	r0, #0
	bne	.Lfd_out		@ a calibration has set its own settings
	ldr	r4, =OWN_PICK
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_FPSEQ]
	cmp	r0, r1
	beq	.Lfd_out		@ no new publish
	str	r0, [r4, #VW_FPSEQ]
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lfd_out
	ldr	r5, =V_FUNC
	ldr	r5, [r5]
	cbz	r5, .Lfd_auto
	ldr	r0, [r4, #VW_FIND]
	cmp	r0, #0
	beq	.Lfd_out		@ the user's own Func
	ldr	r0, [r4, #VW_SEC]
	cmp	r0, #2
	beq	.Lfd_out		@ HEALTH
	bl	vw_is_open
	cbz	r0, .Lfd_part
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r1, [r4, #VW_FTICK]
	subs	r0, r0, r1
	cmp	r0, #1000
	blo	.Lfd_out		@ the restarts after the switch may publish open
	ldr	r0, [r4, #VW_FOPN]
	adds	r0, r0, #1
	str	r0, [r4, #VW_FOPN]
	cmp	r0, #2
	blt	.Lfd_out		@ (below 0: no part seen since a setting was changed by hand)
	movs	r0, #0			@ lifted: the finder again
	ldr	r1, =OWN_MAN
	str	r0, [r1, #MN_ON]
	str	r0, [r4, #VW_FIND]
	str	r0, [r4, #VW_SEC]
	ldr	r1, =OWN_ENG
	str	r0, [r1, #EN_PNAME]	@ C left: its part type forgotten (vw_enter)
	bl	ds_func			@ Func AUTO
	ldr	r0, =vi_find
	str	r0, [r4, #VW_LIST]	@ AUTO entered (vw_enter does not apply it again)
	str	r0, [r4, #VW_OLDL]
	bl	vw_apply
	b	.Lfd_reset
.Lfd_part:
	str	r0, [r4, #VW_FOPN]	@ (r0 = 0)
	b	.Lfd_out
.Lfd_auto:
	bl	vw_is_open
	cmp	r0, #0
	bne	.Lfd_reset
	ldr	r0, =OWN_FUNC
	ldr	r6, [r0, #MF_AUTO]
	subs	r0, r6, #1
	cmp	r0, #2
	bhi	.Lfd_reset		@ undecided
	ldr	r0, [r4, #VW_FCLS]
	cmp	r0, r6
	beq	.Lfd_same
	str	r6, [r4, #VW_FCLS]	@ another class: counted from this publish
	movs	r0, #0
	str	r0, [r4, #VW_FN]
	str	r0, [r4, #VW_FT]
.Lfd_same:
	add	r0, r4, #VW_FN
	bl	vw_stable
	cmp	r0, #0
	beq	.Lfd_out
	movs	r0, #0
	str	r0, [r4, #VW_SEC]	@ as the Func key: the value alone
	ldr	r0, [r4, #VW_LIST]
	str	r0, [r4, #VW_OLDL]
	ldr	r5, =OWN_LVL
	ldr	r5, [r5, #LV_SET]
	mov	r0, r6
	bl	ds_func			@ Func = the class
	bl	vw_item			@ C / L: the list in force (VW_CH 0); R: none
	cbz	r0, .Lfd_enter
	cmp	r6, #2
	bne	1f
	movs	r0, #IDX_CERAMIC
	str	r0, [r4, #VW_CH]	@ so vw_enter keeps it (no ELCO)
	ldr	r0, =vn_ceramic		@ as picked with RANGE: the same capacitor mode, the type stays for
	ldr	r1, =OWN_ENG		@   X / D / Q (vw_pmatch)
	str	r0, [r1, #EN_PNAME]
	ldr	r0, =OWN_LVL
	str	r5, [r0, #LV_SET]	@ the level set by hand (ds_func went through ELCO, which cuts it: lvl_apply)
1:	ldr	r1, =OWN_MAN
	ldr	r1, [r1, #MN_ON]
	cbz	r1, .Lfd_enter
	ldr	r0, [r4, #VW_LIST]	@ MANUAL: the list entered as it is, no settings of its own
	str	r0, [r4, #VW_OLDL]
	movs	r0, #CA
	bl	ds_circuit
	b	.Lfd_set
.Lfd_enter:
	bl	vw_enter		@ L: its AUTO; R: no list
	cmp	r6, #2
	bne	.Lfd_set
	bl	vw_item
	bl	vw_apply		@ CERAMIC
.Lfd_set:
	movs	r0, #1
	str	r0, [r4, #VW_FIND]
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	str	r0, [r4, #VW_FTICK]
	movs	r0, #0
	str	r0, [r4, #VW_FOPN]
	bl	own_vw_paint
.Lfd_reset:
	movs	r0, #0
	str	r0, [r4, #VW_FN]
	str	r0, [r4, #VW_FT]
	str	r0, [r4, #VW_FCLS]
.Lfd_out:
	pop	{r4, r5, r6, pc}

	.ltorg

@ vw_busy - MEASURING. / .. / ... (18 px, gray, under the reading) from the first
@   publish of a part until the reading is final: settled (vw_stable) with no automatic switch
@   still to come (CERAMIC / FILM auto frequency asking another band: VW_AFF; L AUTO item 0 with
@   an inductor: vw_lfind applies a band; Func R range AUTO: vw_rfind locks it; Func AUTO with a
@   class: vw_finder switches Func; FAST waits only for the last two, v1.02.13). A frequency, range, level, offset
@   or list item change starts it again, so does a part change of meas.s (MF_PCHG, VW_BPCH);
@   open probes clear it (not within 1.5 s of such a change:
@   the restart may publish open once). Not shown under hold, on a health
@   item (it has its own MEASURING) or with a window open. Dots step every 400 ms. At the switch
@   to final, with Settle beep ON (V_SBEEP 1, Settings page 2): one SB_MS beep at the Volume
@   setting (own_beep_ms), not on a health item.
	.equ	SB_MS,		40
	.thumb_func
	.type	vw_busy, %function
vw_busy:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	bl	vw_item
	mov	r5, r0			@ r5 = the item in force (0: no list)
	ldr	r0, =V_FREQ		@ a setting changed: measuring again
	ldr	r0, [r0]
	ldr	r2, =V_LEVEL
	ldr	r1, [r2, #V_RANGE - V_LEVEL]
	ldr	r3, [r2]
	eors	r1, r3
	ldr	r3, [r2, #V_BIAS - V_LEVEL]
	eors	r1, r3			@ range, level and offset in one word
	ldr	r2, [r4, #VW_BFREQ]
	ldr	r3, [r4, #VW_BRNG]
	cmp	r0, r2
	it	eq
	cmpeq	r1, r3
	bne	.Lby_new
	ldr	r2, [r4, #VW_BITEM]
	cmp	r5, r2
	bne	.Lby_new
	ldr	r0, =OWN_FUNC		@ a part change of meas.s (a quick swap or
	ldr	r0, [r0, #MF_PCHG]	@ re-clip with no open publish between): measuring again
	ldr	r1, [r4, #VW_BPCH]
	cmp	r0, r1
	beq	.Lby_seq
	str	r0, [r4, #VW_BPCH]
	ldr	r0, [r4, #VW_BST]
	cbz	r0, .Lby_seq		@ no part: its first publish starts measuring
	movs	r0, #1
	str	r0, [r4, #VW_BST]
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	str	r0, [r4, #VW_BT0]	@ the dots from now
	movs	r0, #0
	str	r0, [r4, #VW_BN]
	str	r0, [r4, #VW_BT]
	b	.Lby_seq
.Lby_new:
	push	{r0, r1}
	ldr	r0, [r4, #VW_BFREQ]	@ the latest publish (at the frequency before the change) open:
	bl	vw_is_open_f		@ lifting returned L / R to AUTO, no part
	cbz	r0, .Lby_onp
	movs	r0, #0
	str	r0, [r4, #VW_BST]
	b	.Lby_clr
.Lby_onp:
	ldr	r0, [r4, #VW_BST]
	cmp	r0, #2
	it	eq
	moveq	r0, #1			@ ready -> measuring (a part on); no part stays so
	str	r0, [r4, #VW_BST]
.Lby_clr:
	pop	{r0, r1}
	str	r0, [r4, #VW_BFREQ]
	str	r1, [r4, #VW_BRNG]
	str	r5, [r4, #VW_BITEM]
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	str	r0, [r4, #VW_BCHG]
	movs	r0, #0
	str	r0, [r4, #VW_BN]
	str	r0, [r4, #VW_BT]
.Lby_seq:
	ldr	r0, =OWN_FUNC
	ldr	r0, [r0, #MF_PSEQ]
	ldr	r1, [r4, #VW_BPSEQ]
	cmp	r0, r1
	beq	.Lby_show		@ no new publish
	str	r0, [r4, #VW_BPSEQ]
	bl	vw_is_open
	cbnz	r0, .Lby_nopart
	ldr	r0, =OWN_FUNC		@ the main row shows ---- / SHORT: no part either
	ldr	r0, [r0, #MF_DASH]	@ (one lead on a cap gave MEASURING under ----)
	cbz	r0, .Lby_part
.Lby_nopart:
	ldr	r0, [r4, #VW_BST]
	cmp	r0, #1
	bne	.Lby_open
	bl	vw_chg_ms		@ measuring: the restart after a setting change may publish
	movw	r1, #CHG_QUIET_MS	@ open once (no blink)
	cmp	r0, r1
	blo	.Lby_show
.Lby_open:
	movs	r0, #0			@ open: no part
	str	r0, [r4, #VW_BST]
	str	r0, [r4, #VW_BN]
	str	r0, [r4, #VW_BT]
	b	.Lby_show
.Lby_part:
	ldr	r0, [r4, #VW_BST]
	cmp	r0, #2
	beq	.Lby_show		@ final already
	cmp	r0, #0
	bne	.Lby_meas
	movs	r0, #1			@ a part put on: measuring, the dots from now
	str	r0, [r4, #VW_BST]
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	str	r0, [r4, #VW_BT0]
.Lby_meas:
	add	r0, r4, #VW_BN
	bl	vw_stable
	cmp	r0, #0
	beq	.Lby_show
	ldr	r0, =OWN_MAN		@ MANUAL: no automatic switch to wait for but the finder's
	ldr	r1, =V_FUNC
	ldr	r0, [r0, #MN_ON]
	ldr	r1, [r1]
	cbz	r0, 1f
	cmp	r1, #0
	bne	.Lby_ready
	b	.Lby_r
1:
	bl	vw_slow			@ FAST (v1.02.13): no auto frequency or L band to wait for
	cmp	r0, #0
	beq	.Lby_r
	ldr	r0, [r4, #VW_AFF]	@ auto frequency: another band asked
	cmp	r0, #0
	bne	.Lby_show
	cbz	r5, .Lby_r
	bl	vw_list
	ldr	r1, =vl_l
	cmp	r0, r1
	bne	.Lby_r
	ldr	r0, [r4, #VW_CH]
	cmp	r0, #0
	bne	.Lby_r
	ldr	r0, =V_L		@ L AUTO with an inductor: its band comes
	vldr	s0, [r0]
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	bgt	.Lby_show
.Lby_r:
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cbnz	r0, .Lby_rr
	ldr	r1, =OWN_FUNC		@ Func AUTO with a class: the finder switches next
	ldr	r1, [r1, #MF_AUTO]
	subs	r1, r1, #1
	cmp	r1, #2
	bls	.Lby_show
	b	.Lby_ready
.Lby_rr:
	cmp	r0, #1
	bne	.Lby_lck		@ C / L / Z: the level check
	ldr	r0, =V_RANGE		@ Func R, range AUTO: vw_rfind locks it
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lby_show
.Lby_lck:
	bl	vw_slow			@ FAST: no level check to wait for
	cmp	r0, #0
	beq	.Lby_ready
	ldr	r0, [r4, #VW_LCK]	@ the level check still measures
	subs	r0, r0, #1
	cmp	r0, #2
	bls	.Lby_show
.Lby_ready:
	movs	r0, #2
	str	r0, [r4, #VW_BST]
	ldr	r0, =V_SBEEP		@ Settle beep ON: one short beep now (not
	ldr	r0, [r0]		@ on a health item: its verdict beeps)
	tst	r0, #1
	beq	.Lby_show
	cbz	r5, .Lby_sb
	ldr	r0, [r5, #IT_FLAGS]
	tst	r0, #F_HEALTH
	bne	.Lby_show
.Lby_sb:
	movs	r0, #1
	movs	r1, #SB_MS
	bl	own_beep_ms
.Lby_show:
	ldr	r0, [r4, #VW_BST]
	cmp	r0, #1
	bne	.Lby_hide
	ldr	r0, =V_HOLD
	ldr	r0, [r0]
	cbnz	r0, .Lby_hide
	cbz	r5, .Lby_win
	ldr	r0, [r5, #IT_FLAGS]
	tst	r0, #F_HEALTH
	bne	.Lby_hide
.Lby_win:
	movs	r0, #VW_WIN
	bl	vw_obj
	cbnz	r0, .Lby_hide
	movs	r0, #VW_BUSY
	bl	vw_obj
	mov	r6, r0
	movs	r0, #VW_BUSY
	ldr	r1, =FONT_S
	movs	r2, #42
	bl	vw_label
	cmp	r0, #0
	beq	.Lby_out
	cbnz	r6, .Lby_text
	mov	r6, r0			@ a new label: gray (vw_hcol class 0)
	ldr	r0, =vw_hcol
	ldrb	r1, [r0, #1]
	ldrb	r2, [r0, #2]
	ldrb	r0, [r0]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r6
	movs	r2, #0
	bl	fn_08026694
	mov	r0, r6
.Lby_text:
	mov	r6, r0
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r1, [r4, #VW_BT0]
	subs	r0, r0, r1
	movw	r1, #400
	udiv	r0, r0, r1
	movs	r1, #3
	udiv	r2, r0, r1
	mls	r0, r2, r1, r0		@ 0..2: one to three dots
	ldr	r1, =vt_busy
	ldr	r1, [r1, r0, lsl #2]
	mov	r0, r6
	bl	vw_set_text
	mov	r0, r6
	bl	vw_show
	b	.Lby_out
.Lby_hide:
	movs	r0, #VW_BUSY
	bl	vw_obj
	bl	vw_hide
.Lby_out:
	pop	{r4, r5, r6, pc}

	.ltorg

@ vw_stable - r0 = a catch state {N, |Z| (float), first tick | 1}: at a publish, 1 when |Z| has
@   stayed within vw_tol over ST_N publishes or ST_MS have passed since the first (N and the
@   tick then cleared), else 0; always 0 (the catch cleared) during meas.s's S4.4 bias wait. Changes r0..r3, s0..s4.
	.thumb_func
	.type	vw_stable, %function
vw_stable:
	ldr	r1, =OWN_FUNC		@ the S4.4 wait of a bias change (meas.s): readings shown, but
	ldr	r1, [r1, #MF_BIASP]	@ not settled; the catch starts over after it
	cbz	r1, .Lsb_go
	movs	r1, #0
	str	r1, [r0]
	str	r1, [r0, #8]
	movs	r0, #0
	bx	lr
.Lsb_go:
	ldr	r1, =V_TICK
	ldr	r1, [r1]
	orr	r1, r1, #1
	ldr	r2, [r0, #8]
	cbnz	r2, .Lsb_have
	str	r1, [r0, #8]		@ its first publish
	mov	r2, r1
.Lsb_have:
	ldr	r3, =V_RES_Z
	vldr	s0, [r3]
	vldr	s1, [r0, #4]
	vstr	s0, [r0, #4]
	vsub.f32	s2, s0, s1
	vabs.f32	s2, s2
	vabs.f32	s3, s0
	ldr	r3, =vw_tol
	vldr	s4, [r3]
	vmul.f32	s3, s3, s4
	ldr	r3, [r0]
	vcmpe.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	ite	le
	addle	r3, r3, #1
	movgt	r3, #0			@ moved: again
	str	r3, [r0]
	cmp	r3, #ST_N
	bhs	.Lsb_yes
	subs	r1, r1, r2
	movw	r3, #ST_MS
	cmp	r1, r3
	bge	.Lsb_yes
	movs	r0, #0
	bx	lr
.Lsb_yes:
	movs	r1, #0
	str	r1, [r0]
	str	r1, [r0, #8]
	movs	r0, #1
	bx	lr

@ vw_hfrozen - r0 = 1 while the health check measures a step after its first: the reading
@   shown stays the first step's (own_ah_tail; the 120 Hz ESR shown during the
@   ELCO check confused). Changes r0..r3, r12.
	.thumb_func
	.type	vw_hfrozen, %function
vw_hfrozen:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	ldr	r0, [r4, #VW_HON]
	cbz	r0, .Lfz_no
	bl	vw_item
	cbz	r0, .Lfz_no
	ldr	r0, [r0, #IT_FLAGS]
	tst	r0, #F_HEALTH
	beq	.Lfz_no
	ldr	r0, [r4, #VW_HPH]
	cmp	r0, #1
	bne	.Lfz_no
	ldr	r0, [r4, #VW_HSI]
	cmp	r0, #0
	beq	.Lfz_no
	movs	r0, #1
	pop	{r4, pc}
.Lfz_no:
	movs	r0, #0
	pop	{r4, pc}

@ vw_setfreq - r0 = frequency: when not the one in force, it is set, the measurement restarted
@   and the cursor row redrawn. Changes r0..r3, r12.
	.thumb_func
	.type	vw_setfreq, %function
vw_setfreq:
	ldr	r1, =OWN_PICK
	str	r0, [r1, #VW_AFSET]
	ldr	r1, =V_FREQ
	ldr	r2, [r1]
	cmp	r2, r0
	bne	vw_rset
	bx	lr

@ vw_rset - r0 = frequency: set (VW_AFSET too), the measurement restarted (also for a new range)
@   and the cursor row redrawn. Changes r0..r3, r12.
	.thumb_func
	.type	vw_rset, %function
vw_rset:
	ldr	r1, =OWN_PICK
	str	r0, [r1, #VW_AFSET]
@ vw_fset - r0 = frequency set by hand (VW_AFSET left: auto frequency off), the same restart.
	.thumb_func
	.type	vw_fset, %function
vw_fset:
	ldr	r1, =V_FREQ
vw_vset:				@ r1 = the setting's word, r0 = its value
	str	r0, [r1]
	push	{r4, lr}
	bl	fn_08009f10		@ the measurement restart
	bl	fn_0800da6c		@ the cursor labels and values redrawn
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ own_ah_tail - in place of bl fn_0800f854 in meas.s meas_tail: fn_0800f854, except while the
@   ELCO health check measures at 120 Hz (vw_hfrozen: the display stays), then own_vw_paint.
@ ----------------------------------------------------------------------------
	.global	own_ah_tail
	.thumb_func
	.type	own_ah_tail, %function
own_ah_tail:
	push	{r4, lr}
	bl	vw_hfrozen
	cbnz	r0, .Lt_paint
	bl	fn_0800f854
.Lt_paint:
	bl	own_vw_paint		@ again after the whole update: in AUTO the vendor shows the
	pop	{r4, pc}		@ row-1 unit picture after the row draws (meter, 2026-12-01)

@ ----------------------------------------------------------------------------
@ The input window of the health check.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_win_open, %function
vw_win_open:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	movs	r0, #VW_WIN
	bl	vw_obj
	cmp	r0, #0
	bne	.Lwo_draw		@ open already
	ldr	r0, [r4, #VW_HC]
	cbnz	r0, .Lwo_make
	movs	r0, #100		@ first use: 100 uF, 16 V
	str	r0, [r4, #VW_HC]
	movs	r0, #2
	str	r0, [r4, #VW_HV]
.Lwo_make:
	movs	r0, #0
	str	r0, [r4, #VW_HCUR]
	bl	vw_hbline		@ r0 = 26: ELCO / TANTAL have the DC offset line (v1.02.17)
	adds	r0, r0, #126
	bl	vw_panel		@ the window
	movs	r5, r0
	beq	.Lwo_out
	str	r5, [r4, #VW_WIN]
	movs	r0, #0
	str	r0, [r4, #VW_FED]	@ the health window
	ldr	r1, [r4, #VW_CH]
	ldr	r2, =vw_wtitles
	ldr	r1, [r2, r1, lsl #2]
	bl	vw_wbase		@ the title of the type (white), two empty lines
	ldr	r1, =OWN_MAN
	movs	r0, #0
	str	r0, [r1, #MN_WL3]	@ (a window gone with a screen rebuild left its word)
	bl	vw_hbline
	cbz	r0, .Lwo_hint
	mov	r0, r5
	ldr	r1, =vt_empty
	movs	r2, #86
	bl	vw_wlabel
	ldr	r1, =OWN_MAN
	str	r0, [r1, #MN_WL3]
.Lwo_hint:
	bl	vw_hbline
	add	r2, r0, #92
	ldr	r1, =vt_whint
	bl	vw_whint
.Lwo_draw:
	bl	vw_win_draw
.Lwo_out:
	pop	{r4, r5, r6, pc}

@ vw_wbase - r5 = window, r4 = OWN_PICK, r1 = title: it and the two empty lines VW_WL1, VW_WL2. Keeps r4..r11.
	.thumb_func
	.type	vw_wbase, %function
vw_wbase:
	push	{r3, lr}
	mov	r0, r5
	movs	r2, #6
	bl	vw_wlabel
	mov	r0, r5
	ldr	r1, =vt_empty
	movs	r2, #34
	bl	vw_wlabel
	str	r0, [r4, #VW_WL1]
	mov	r0, r5
	ldr	r1, =vt_empty
	movs	r2, #60
	bl	vw_wlabel
	str	r0, [r4, #VW_WL2]
	pop	{r3, pc}

@ vw_whint - r5 = window, r1 = text, r2 = y: the hint line in the row-2 blue. Uses r6.
	.thumb_func
	.type	vw_whint, %function
vw_whint:
	push	{r3, lr}
	mov	r0, r5
	bl	vw_wlabel
	movs	r6, r0
	beq	1f
	movs	r0, #ROW2_R
	movs	r1, #ROW2_G
	movs	r2, #ROW2_B
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r6
	movs	r2, #0
	bl	fn_08026694
1:	pop	{r3, pc}

@ vw_hbline - r0 = 26 when the type VW_CH has the DC offset line (ELCO, TANTAL; v1.02.17), else 0. Changes r0.
	.thumb_func
	.type	vw_hbline, %function
vw_hbline:
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_CH]
	cmp	r0, #HT_TANT
	ite	ls
	movls	r0, #26
	movhi	r0, #0
	bx	lr

@ vw_panel - r0 = height: a black window WIN_W wide with a yellow border, in the centre of the
@   screen (a base object on the root) -> r0 (or 0). Changes r0..r3, r12.
	.thumb_func
	.type	vw_panel, %function
vw_panel:
	push	{r4, r5, r6, lr}
	mov	r6, r0
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lpn_out
	bl	fn_08023678
	movs	r5, r0
	beq	.Lpn_out
	movw	r1, #WIN_W
	mov	r2, r6
	movs	r3, #0
	bl	fn_080263a8
	mov	r0, r5
	movs	r1, #9			@ centre of the screen
	movs	r2, #0
	movs	r3, #0
	bl	fn_08023170
	movs	r0, #0x12		@ the card colour #12223A (redraw; was black)
	movs	r1, #0x22
	movs	r2, #0x3A
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r5
	movs	r2, #0
	bl	fn_0802657a		@ black
	mov	r0, r5
	movs	r1, #0xFF
	movs	r2, #0
	bl	fn_08026592		@ opaque
	mov	r0, r5
	movs	r1, #6
	movs	r2, #0
	bl	fn_08026680		@ radius 6
	mov	r0, r5
	movs	r1, #2
	movs	r2, #0
	bl	fn_080265be		@ border 2
	movs	r0, #PICK_R
	movs	r1, #PICK_G
	movs	r2, #PICK_B
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r5
	movs	r2, #0
	bl	fn_0802659c		@ border yellow
	mov	r0, r5
	movs	r1, #0
	bl	fn_08026380		@ no scroll bar
	mov	r0, r5
	movs	r1, #0
	movs	r2, #0
	bl	fn_0802662a
	mov	r0, r5
.Lpn_out:
	pop	{r4, r5, r6, pc}

@ vw_wlabel - r0 = window, r1 = text, r2 = y: a white 18 px label at (10, y) -> r0 (or 0).
@ vw_wlabelxy - the same with r2 = x, r3 = y.
	.thumb_func
	.type	vw_wlabel, %function
vw_wlabel:
	mov	r3, r2
	movs	r2, #10
	.thumb_func
	.type	vw_wlabelxy, %function
vw_wlabelxy:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r5, r1
	mov	r7, r2
	mov	r6, r3
	bl	fn_08021f5c
	movs	r4, r0
	beq	.Lwl_out
	ldr	r1, =FONT_S
	movs	r2, #0
	bl	fn_080266ac
	movs	r0, #0xFF
	movs	r1, #0xFF
	movs	r2, #0xFF
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_08026694
	mov	r0, r4
	mov	r1, r5
	bl	fn_0802285c
	mov	r0, r4
	movs	r1, #1			@ top left of the window
	mov	r2, r7
	mov	r3, r6
	bl	fn_08023170
	mov	r0, r4
.Lwl_out:
	pop	{r4, r5, r6, r7, r8, pc}

@ vw_win_draw - the two value lines; the field under the cursor in [ ].
	.thumb_func
	.type	vw_win_draw, %function
vw_win_draw:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_PICK
	ldr	r5, [r4, #VW_HCUR]
	ldr	r0, =OWN_MAN		@ the DC offset line (ELCO / TANTAL, v1.02.17): "DC offset OFF", the
	ldr	r1, [r0, #MN_HB]	@   value in [ ] under the cursor (field 7)
	cmp	r5, #7
	it	eq
	addeq	r1, r1, #2
	ldr	r2, =vw_hbtxt
	ldr	r1, [r2, r1, lsl #2]
	ldr	r0, [r0, #MN_WL3]
	bl	vw_set_text
	add	r6, r4, #VW_TXT1
	mov	r0, r6
	ldr	r1, =vt_wcap
	bl	vw_cat
	mov	r7, r0			@ r7 = write pointer
	ldr	r8, [r4, #VW_HC]
	movs	r3, #0			@ digit i = 0..3
.Lwd_dig:
	ldr	r2, =vw_pow10
	rsb	r1, r3, #3
	ldr	r2, [r2, r1, lsl #2]
	udiv	r0, r8, r2
	movs	r1, #10
	udiv	r12, r0, r1
	mls	r0, r12, r1, r0		@ the digit
	adds	r0, r0, #'0'
	cmp	r3, r5
	bne	.Lwd_plain
	movs	r1, #'['
	strb	r1, [r7], #1
	strb	r0, [r7], #1
	movs	r1, #']'
	strb	r1, [r7], #1
	b	.Lwd_next
.Lwd_plain:
	strb	r0, [r7], #1
.Lwd_next:
	adds	r3, r3, #1
	cmp	r3, #4
	blo	.Lwd_dig
	movs	r0, #' '
	strb	r0, [r7], #1
	cmp	r5, #4
	bne	.Lwd_u
	movs	r0, #'['
	strb	r0, [r7], #1
.Lwd_u:
	ldr	r1, [r4, #VW_HU]
	ldr	r2, =vw_units
	ldr	r1, [r2, r1, lsl #2]
	mov	r0, r7
	bl	vw_cat
	cmp	r5, #4
	bne	.Lwd_ue
	ldr	r1, =vt_rb
	bl	vw_cat
.Lwd_ue:
	ldr	r0, [r4, #VW_WL1]
	mov	r1, r6
	bl	vw_set_text
	bl	vw_needv
	cbnz	r0, .Lwd_vl
	ldr	r0, [r4, #VW_WL2]	@ the voltage not used: no line
	ldr	r1, =vt_empty
	bl	vw_set_text
	pop	{r4, r5, r6, r7, r8, pc}
.Lwd_vl:
	mov	r8, r0			@ 1 the voltage, 2 the case
	add	r6, r4, #VW_TXT2
	mov	r0, r6
	cmp	r8, #2
	ite	eq
	ldreq	r1, =vt_wcase
	ldrne	r1, =vt_wvolt
	bl	vw_cat
	cmp	r5, #5
	bne	.Lwd_v
	ldr	r1, =vt_lb
	bl	vw_cat
.Lwd_v:
	mov	r7, r0
	mov	r0, r8
	bl	vw_f5text
	mov	r1, r0
	mov	r0, r7
	bl	vw_cat
	cmp	r5, #5
	bne	.Lwd_vu
	ldr	r1, =vt_rb
	bl	vw_cat
.Lwd_vu:
	cmp	r8, #1
	bne	.Lwd_vs
	ldr	r1, =vt_wv
	bl	vw_cat
	ldr	r1, [r4, #VW_CH]
	cmp	r1, #HT_ELCO
	bne	.Lwd_vs
	ldr	r1, =vt_sp2		@ ELCO: "  [Standard]"
	bl	vw_cat
	cmp	r5, #6
	bne	.Lwd_g
	ldr	r1, =vt_lb
	bl	vw_cat
.Lwd_g:
	ldr	r1, [r4, #VW_HGR]
	ldr	r2, =vw_grades
	ldr	r1, [r2, r1, lsl #2]
	bl	vw_cat
	cmp	r5, #6
	bne	.Lwd_vs
	ldr	r1, =vt_rb
	bl	vw_cat
.Lwd_vs:
	ldr	r0, [r4, #VW_WL2]
	mov	r1, r6
	bl	vw_set_text
	pop	{r4, r5, r6, r7, r8, pc}

	.thumb_func
	.type	vw_win_close, %function
vw_win_close:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	movs	r0, #VW_WIN
	bl	vw_obj
	cbz	r0, .Lwc_clear
	bl	fn_08023690		@ the window and its labels deleted
.Lwc_clear:
	movs	r0, #0
	str	r0, [r4, #VW_WIN]
	str	r0, [r4, #VW_WL1]
	str	r0, [r4, #VW_WL2]
	str	r0, [r4, #VW_FED]
	ldr	r1, =OWN_MAN
	str	r0, [r1, #MN_WL3]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ The custom frequency (replaces the sweep): long FREQ on screen 1 opens a window
@   with the frequency as 6 digits ("00[1]325 Hz") and the frequency the meter makes from it
@   (own_fact, "= 1325.10 Hz"). LEFT / RIGHT move between the digits, UP / DOWN
@   change the one under the cursor (held: repeated; it opens on the digit changed last once a custom
@   frequency is set, before that on the first digit that is not 0), OK sets it (clamped to 20 Hz .. 100 kHz)
@   by hand (auto frequency off, RANGE shows MANUAL), POWER closes it and acts, any other key
@   closes it. It joins the FREQ cycle (MF_CUST, one, replaced by the next; until power-off;
@   meas.s own_freq_step), and save.s
@   stage_freq_fix never saves it (1 kHz instead). The window shares VW_WIN with the health
@   window (VW_FED marks it).
@ The custom level: long LEVEL opens the same window with "0.[3]5 V" and the
@   limits (LVL_MIN .. LVL_MAX, with the offset on LVL_MAXO). LEFT / RIGHT: tenths / hundredths; UP / DOWN
@   add or take one of them, carried, within the limits; the other keys as above. It joins the
@   LEVEL cycle (MF_CUSTL, meas.s own_level_step) until power-off (save.s load_fix: another
@   level than the three is not loaded).
@ vw_fed_open - r0 = FED_F / FED_L.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_fed_open, %function
vw_fed_open:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r8, r0
	ldr	r4, =OWN_PICK
	cmp	r8, #FED_L
	bne	.Lfo_f
	bl	vw_lvl100
	bl	vw_lclamp
	movs	r1, #0			@ the cursor on the tenths
	ldr	r7, =vt_ltitle
	b	.Lfo_val
.Lfo_f:
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	bl	vw_fclamp
	ldr	r7, =OWN_FUNC		@ the cursor: a custom frequency set: the digit changed last;
	ldr	r7, [r7, #MF_CUST]
	ldr	r1, [r4, #VW_FDIG]
	cbnz	r7, 2f
	ldr	r2, =vw_pow10 + 20	@   none: the first digit that is not 0
	movs	r1, #0
1:	ldr	r3, [r2], #-4
	cmp	r0, r3
	bhs	3f
	adds	r1, r1, #1
	cmp	r1, #5
	blo	1b
3:	str	r1, [r4, #VW_FDIG]
2:	ldr	r7, =vt_ftitle
.Lfo_val:
	str	r0, [r4, #VW_FVAL]
	str	r1, [r4, #VW_FCUR]
	movs	r0, #126
	bl	vw_panel
	movs	r5, r0
	beq	.Lfo_out
	str	r5, [r4, #VW_WIN]
	str	r8, [r4, #VW_FED]
	mov	r1, r7
	bl	vw_wbase
	ldr	r1, =vt_fhint
	movs	r2, #92
	bl	vw_whint
	bl	vw_fed_draw
.Lfo_out:
	pop	{r4, r5, r6, r7, r8, pc}

@ vw_lvl100 - r0 = the level shown (lvl_shown), hundredths of a volt, rounded. Changes r1, s0, s1.
	.thumb_func
	.type	vw_lvl100, %function
vw_lvl100:
	push	{r2, lr}
	bl	lvl_shown
	vmov	s0, r0
	vldr	s1, =0x42C80000		@ 100.0
	vmul.f32	s0, s0, s1
	vcvtr.u32.f32	s0, s0
	vmov	r0, s0
	pop	{r2, pc}
	.ltorg

@ vw_lclamp - r0 = hundredths of a volt (signed) -> r0 within the limits, r1 = the upper one (lower
@   while a capacitor holds the level down). Changes r2, r3.
	.thumb_func
	.type	vw_lclamp, %function
vw_lclamp:
	push	{r0, lr}
	bl	lvl_ulim
	ldr	r2, =F_LVL035
	movs	r1, #LVL_MAX
	cmp	r0, r2
	it	eq
	moveq	r1, #LVL_MAXO
	it	lo
	movlo	r1, #LVL_MAXC
	pop	{r0, lr}
	cmp	r0, r1
	it	gt
	movgt	r0, r1
	cmp	r0, #LVL_MIN
	it	lt
	movlt	r0, #LVL_MIN
	bx	lr

@ vw_fclamp - r0 = Hz -> r0 within 20 .. F_MAX_HZ. Changes r1.
	.thumb_func
	.type	vw_fclamp, %function
vw_fclamp:
	cmp	r0, #20
	it	lo
	movlo	r0, #20
	ldr	r1, =F_MAX_HZ
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	bx	lr

@ vw_fed_key - the editor open; r5 = code, r6 = mask (own_vw_key's) -> r0 = 1 eaten, 0 passed
@   on (POWER, after the window is closed).
	.thumb_func
	.type	vw_fed_key, %function
vw_fed_key:
	push	{r4, lr}
	ldr	r4, =OWN_PICK
	cmp	r6, #KEY_POWER
	bne	.Lfk_rel
	bl	vw_win_close
	movs	r0, #0
	pop	{r4, pc}
.Lfk_rel:
	cmp	r5, #KEY_CODE_REL
	beq	.Lfk_eat
	ldr	r0, [r4, #VW_FCUR]
	cmp	r6, #KEY_0004		@ right
	bne	.Lfk_left
	ldr	r1, [r4, #VW_FED]
	cmp	r1, #FED_L
	ite	eq
	moveq	r1, #1			@ the last digit
	movne	r1, #5
	cmp	r0, r1
	it	lo
	addlo	r0, r0, #1
	b	.Lfk_cur
.Lfk_left:
	cmp	r6, #KEY_0010
	bne	.Lfk_ud
	cmp	r0, #0
	it	hi
	subhi	r0, r0, #1
.Lfk_cur:
	str	r0, [r4, #VW_FCUR]
	b	.Lfk_draw
.Lfk_ud:
	movs	r1, #1
	cmp	r6, #KEY_UP
	beq	.Lfk_digit
	mov	r1, #-1
	cmp	r6, #KEY_0020
	beq	.Lfk_digit
	cmp	r6, #KEY_OK
	bne	.Lfk_close		@ any other key: cancelled
	cmp	r5, #KEY_CODE_SHORT
	beq	.Lfk_set
	cmp	r5, #KEY_CODE_HELD
	bne	.Lfk_eat
	bl	vw_win_close		@ long OK: cancelled (as the health window)
	movs	r0, #1
	str	r0, [r4, #VW_SWAL]	@ the rest of this long press is eaten
	b	.Lfk_eat
.Lfk_set:
	ldr	r0, [r4, #VW_FED]
	cmp	r0, #FED_L
	beq	.Lfk_lset
	ldr	r0, [r4, #VW_FVAL]
	bl	vw_fclamp
	push	{r0, r1}
	bl	vw_win_close
	pop	{r0, r1}
	ldr	r1, =OWN_FUNC
	str	r0, [r1, #MF_CUST]	@ the one custom frequency of the FREQ cycle (replaced)
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	cmp	r1, r0
	beq	.Lfk_eat
	bl	vw_fset			@ set by hand, the measurement restarted
	b	.Lfk_eat
.Lfk_lset:
	bl	vw_win_close
	ldr	r0, [r4, #VW_FVAL]
	bl	vw_lclamp		@ (the offset may have come on over USB)
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	vldr	s1, =0x42C80000		@ 100.0: 0.1, 0.2, 0.6 give the key's own floats
	vdiv.f32	s0, s0, s1
	vmov	r0, s0
	ldr	r1, =OWN_FUNC
	str	r0, [r1, #MF_CUSTL]	@ the one custom level of the LEVEL cycle (replaced)
	mov	r5, r0
	bl	lvl_shown
	cmp	r5, r0
	bls	1f			@ not above the one in force
	bl	lvl_rel
	cmp	r0, #0
	mov	r0, r5
	ldr	r2, =OWN_LVL
	bne	2f			@ was held: set even when it is the same
1:	mov	r0, r5
	ldr	r2, =OWN_LVL
	ldr	r1, [r2, #LV_SET]
	cmp	r1, r0
	beq	.Lfk_eat
2:
	movs	r1, #0
	str	r1, [r2, #LV_EFF]	@ a level set (lvl_apply)
	ldr	r1, =V_LEVEL
	bl	vw_vset			@ set by hand, the measurement restarted
	b	.Lfk_eat
.Lfk_close:
	bl	vw_win_close
	b	.Lfk_eat
.Lfk_digit:
	ldr	r2, [r4, #VW_FED]
	cmp	r2, #FED_L
	bne	.Lfk_fdig
	cmp	r0, #0
	it	eq
	addeq	r1, r1, r1, lsl #2	@ the tenths: 10 (5 x 2) hundredths
	it	eq
	lsleq	r1, r1, #1
	ldr	r0, [r4, #VW_FVAL]
	add	r0, r0, r1
	bl	vw_lclamp
	str	r0, [r4, #VW_FVAL]
	b	.Lfk_draw
.Lfk_fdig:
	str	r0, [r4, #VW_FDIG]
	ldr	r2, =vw_pow10
	rsb	r0, r0, #5
	ldr	r2, [r2, r0, lsl #2]	@ r2 = the digit's weight
	ldr	r3, [r4, #VW_FVAL]
	udiv	r0, r3, r2
	movs	r12, #10
	udiv	r12, r0, r12
	add	r12, r12, r12, lsl #2
	sub	r0, r0, r12, lsl #1	@ r0 = the digit
	mls	r3, r0, r2, r3		@ the value without it
	adds	r0, r0, r1
	cmp	r0, #0
	it	lt
	movlt	r0, #9
	cmp	r0, #10
	it	ge
	movge	r0, #0
	mla	r3, r0, r2, r3
	str	r3, [r4, #VW_FVAL]
.Lfk_draw:
	bl	vw_fed_draw
.Lfk_eat:
	movs	r0, #1
	pop	{r4, pc}

	.ltorg
@ vw_fed_draw - the digit line (the digit under the cursor in [ ]) and the frequency made / the
@   level's limits.
	.thumb_func
	.type	vw_fed_draw, %function
vw_fed_draw:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_PICK
	ldr	r5, [r4, #VW_FCUR]
	add	r7, r4, #VW_TXT1	@ r7 = write pointer
	ldr	r8, [r4, #VW_FVAL]
	ldr	r0, [r4, #VW_FED]
	cmp	r0, #FED_L
	beq	.Lfd_lvl
	movs	r6, #0			@ digit i = 0..5
.Lfd_dig:
	ldr	r2, =vw_pow10
	rsb	r1, r6, #5
	ldr	r2, [r2, r1, lsl #2]
	udiv	r0, r8, r2
	movs	r1, #10
	udiv	r12, r0, r1
	mls	r0, r12, r1, r0		@ the digit
	adds	r0, r0, #'0'
	cmp	r6, r5
	bne	.Lfd_plain
	movs	r1, #'['
	strb	r1, [r7], #1
	strb	r0, [r7], #1
	movs	r1, #']'
	strb	r1, [r7], #1
	b	.Lfd_next
.Lfd_plain:
	strb	r0, [r7], #1
.Lfd_next:
	adds	r6, r6, #1
	cmp	r6, #6
	blo	.Lfd_dig
	mov	r0, r7
	ldr	r1, =vt_shz
	bl	vw_cat
	ldr	r0, [r4, #VW_WL1]
	add	r1, r4, #VW_TXT1
	bl	vw_set_text
	add	r0, r4, #VW_TXT2
	ldr	r1, =vt_feq
	bl	vw_cat
	mov	r1, r8
	push	{r0, r1}
	mov	r0, r1
	bl	vw_fclamp
	mov	r1, r0
	pop	{r0, r2}
	movs	r2, #1
	bl	vw_ftext		@ the frequency made, in full
.Lfd_w2:
	ldr	r0, [r4, #VW_WL2]
	add	r1, r4, #VW_TXT2
	bl	vw_set_text
	pop	{r4, r5, r6, r7, r8, pc}
.Lfd_lvl:
	movs	r2, #100
	udiv	r0, r8, r2
	mls	r3, r0, r2, r8		@ the hundredths part
	adds	r0, r0, #'0'
	strb	r0, [r7], #1
	movs	r0, #'.'
	strb	r0, [r7], #1
	movs	r2, #10
	udiv	r0, r3, r2		@ tenths
	mls	r3, r0, r2, r3		@ hundredths
	adds	r0, r0, #'0'
	adds	r3, r3, #'0'
	movs	r1, #'['
	movs	r2, #']'
	cbnz	r5, 1f
	strb	r1, [r7], #1		@ "0.[3]5"
	strb	r0, [r7], #1
	strb	r2, [r7], #1
	strb	r3, [r7], #1
	b	2f
1:	strb	r0, [r7], #1		@ "0.3[5]"
	strb	r1, [r7], #1
	strb	r3, [r7], #1
	strb	r2, [r7], #1
2:	mov	r0, r7
	ldr	r1, =vt_sv
	bl	vw_cat
	ldr	r0, [r4, #VW_WL1]
	add	r1, r4, #VW_TXT1
	bl	vw_set_text
	movs	r0, #0
	bl	vw_lclamp		@ r1 = the upper limit
	ldr	r0, =vt_llim
	cmp	r1, #LVL_MAXO
	it	eq
	ldreq	r0, =vt_llimo
	it	lo
	ldrlo	r0, =vt_llimc
	mov	r1, r0
	add	r0, r4, #VW_TXT2
	bl	vw_cat
	b	.Lfd_w2

@ ----------------------------------------------------------------------------
@ vw_ftext - r0 = destination, r1 = frequency word, r2 = 1 in full / 0 short: the frequency the
@   meter makes for it (own_fact), rounded -> r0 = the 0. In full: below 10 kHz
@   "1325.10 Hz", from 10 kHz "204.545 kHz". Short (the FREQ field, at most 8 characters):
@   below 1 kHz "512.3Hz", below 10 kHz "1325Hz", from 10 kHz "204.5KHz" (the vendor's "KHz").
@   Changes r1..r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_ftext, %function
vw_ftext:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r4, r0
	mov	r8, r2
	mov	r0, r1
	bl	own_fact		@ s0 = the frequency made
	vcvt.u32.f32	s1, s0
	vmov	r7, s1			@ the whole Hz
	movw	r0, #10000
	cmp	r7, r0
	bhs	.Lft_k
	ldr	r12, =vt_shz		@ unit: " Hz" in full, "Hz" short
	movs	r3, #100		@ in full: 2 decimals
	cmp	r8, #0
	bne	.Lft_dec
	movs	r3, #10			@ short, below 1 kHz: 1 decimal
	cmp	r7, #1000
	blo	.Lft_dec
	movs	r3, #1			@ short, below 10 kHz: whole Hz
.Lft_dec:
	vmov	s1, r3
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1
	b	.Lft_split
.Lft_k:
	ldr	r12, =vt_skhz		@ " kHz" in full, "KHz" short
	movw	r3, #1000		@ in full: 3 decimals of kHz
	cmp	r8, #0
	bne	.Lft_split
	movs	r3, #10			@ short: tenths of kHz
	movs	r0, #100
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1
.Lft_split:
	vmov.f32	s1, #0.5
	vadd.f32	s0, s0, s1
	vcvt.u32.f32	s0, s0
	vmov	r0, s0			@ rounded, in units of the last decimal
	udiv	r7, r0, r3		@ whole
	mls	r2, r7, r3, r0		@ decimals
.Lft_put:
	push	{r2, r3, r12, lr}	@ (lr: alignment)
	mov	r0, r4
	mov	r1, r7
	bl	vw_utoa
	pop	{r2, r3, r12, lr}
	cmp	r3, #1
	beq	.Lft_unit
	movs	r1, #'.'
	strb	r1, [r0], #1
.Lft_frac:
	movs	r1, #10
	udiv	r3, r3, r1		@ the weight of the next decimal
	udiv	r1, r2, r3
	mls	r2, r1, r3, r2
	adds	r1, r1, #'0'
	strb	r1, [r0], #1
	cmp	r3, #1
	bhi	.Lft_frac
.Lft_unit:
	cmp	r8, #0
	it	eq
	addeq	r12, r12, #5		@ short: the second text, 5 bytes on (vt_shz, vt_skhz)
	mov	r1, r12
	bl	vw_cat
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ own_freq_label - fn_0800da6c (ui_42.s, 0x0800DAAE, .ifdef OWN) in place of its bl fn_080228d0 for
@   the FREQ field: r0 = the label, r1 / r2 = the vendor's "%dHz" / "%dKHz" and value. One of the
@   six of the FREQ key: as the vendor; a custom frequency: vw_ftext short. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	own_freq_label
	.thumb_func
	.type	own_freq_label, %function
own_freq_label:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #32
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	ldr	r1, =V_FREQ
	ldr	r0, [r1]
	cmp	r0, #60
	beq	.Lfl_vendor
	bl	own_fcal		@ r2 = 1: one with an entry of its own
	cbnz	r2, .Lfl_vendor
	ldr	r1, =V_FREQ
	ldr	r1, [r1]
	mov	r0, sp
	movs	r2, #0
	bl	vw_ftext
	mov	r0, r4
	mov	r1, sp			@ (no '%' in it)
	bl	fn_080228d0
	b	.Lfl_out
.Lfl_vendor:
	mov	r0, r4
	mov	r1, r5
	mov	r2, r6
	bl	fn_080228d0
.Lfl_out:
	add	sp, sp, #32
	pop	{r4, r5, r6, pc}

@ own_level_label - fn_0800da6c (0x0800DAC8, .ifdef OWN) in place of its bl fn_080228d0 for the
@   LEVEL field: r0 = the label, r1 = the vendor's "%0.1fV"; the level is lvl_shown's. A level
@   that is no whole tenth: 2 decimals. Keeps r4..r11.
	.section .text.own.lvlD,"ax",%progbits
	.global	own_level_label
	.thumb_func
	.type	own_level_label, %function
own_level_label:
	push	{r0, r1, r4, lr}
	bl	vw_lvl100
	movs	r1, #10
	udiv	r2, r0, r1
	mls	r4, r2, r1, r0
	bl	lvl_shown
	bl	float_to_double
	mov	r2, r0
	mov	r3, r1
	cmp	r4, #0
	pop	{r0, r1, r4, lr}
	it	ne
	ldrne	r1, =vt_lfmt
	b.w	fn_080228d0
	.ltorg
	.section .text.own.view,"ax",%progbits

@ ----------------------------------------------------------------------------
@ vw_limit - s0 = the ESR limit (ohm) of the C set (vw_hcuf): ELCO Standard (VW_HGR 0) the larger
@   of esr_std[VW_HV] / C and the Low ESR limit; else vw_limit_t. Changes r0..r3, r12, s0..s5.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	vw_limit, %function
vw_limit:
	push	{r4, lr}
	bl	vw_limit_t		@ s0 = the table limit
	ldr	r0, =OWN_PICK
	ldr	r1, [r0, #VW_CH]
	ldr	r2, [r0, #VW_HGR]
	orrs	r1, r1, r2
	bne	.Llt_out		@ not ELCO Standard
	vmov	r4, s0
	bl	vw_hcuf			@ s0 = C, uF
	ldr	r0, =OWN_PICK
	ldr	r1, [r0, #VW_HV]
	ldr	r2, =esr_std
	add	r2, r2, r1, lsl #2
	vldr	s1, [r2]
	vdiv.f32	s0, s1, s0	@ k / C
	vmov	s1, r4
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s1		@ never below the Low ESR limit
.Llt_out:
	pop	{r4, pc}

@ vw_limit_t - s0 = the table ESR limit (ohm) of the C set (vw_hcuf): ELCO Low ESR at
@   vw_volts[VW_HV] (esr_tab), TANTAL of the case VW_HCASE (tan_tab); 1 / ESR linear in C between
@   the grid points, proportional to C outside the grid.
	.thumb_func
	.type	vw_limit_t, %function
vw_limit_t:
	push	{r4, lr}
	bl	vw_hcuf			@ s0 = C, uF
	ldr	r0, =OWN_PICK
	ldr	r1, [r0, #VW_CH]
	cmp	r1, #HT_TANT
	beq	.Llm_tant
	ldr	r1, [r0, #VW_HV]
	movs	r2, #N_CG * 4
	ldr	r3, =esr_tab
	mla	r3, r1, r2, r3		@ r3 = the row of 1 / Z
	ldr	r2, =esr_cg
	movs	r0, #N_CG - 1		@ r0 = the last grid point
	b	.Llm_go
.Llm_tant:
	ldr	r1, [r0, #VW_HCASE]
	movs	r2, #N_TG * 4
	ldr	r3, =tan_tab
	mla	r3, r1, r2, r3
	ldr	r2, =tan_cg
	movs	r0, #N_TG - 1
.Llm_go:
	vldr	s1, [r2]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Llm_prop		@ below the grid: from point 0
	movs	r1, #0
.Llm_find:
	cmp	r1, r0
	bhs	.Llm_last
	add	r12, r2, r1, lsl #2
	vldr	s2, [r12, #4]		@ C[i + 1]
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	blt	.Llm_in
	adds	r1, r1, #1
	b	.Llm_find
.Llm_in:
	vldr	s1, [r12]		@ C[i]
	add	r12, r3, r1, lsl #2
	vldr	s3, [r12]		@ y[i]
	vldr	s4, [r12, #4]		@ y[i + 1]
	vsub.f32	s4, s4, s3
	vsub.f32	s5, s0, s1
	vmul.f32	s4, s4, s5
	vsub.f32	s5, s2, s1
	vdiv.f32	s4, s4, s5
	vadd.f32	s3, s3, s4	@ y
	b	.Llm_inv
.Llm_last:
	add	r12, r2, r0, lsl #2
	vldr	s1, [r12]
	add	r3, r3, r0, lsl #2
.Llm_prop:
	vldr	s3, [r3]
	vdiv.f32	s4, s0, s1
	vmul.f32	s3, s3, s4	@ y = y[k] C / C[k]
.Llm_inv:
	vmov.f32	s0, #1.0
	vdiv.f32	s0, s0, s3
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ Small helpers.
@ ----------------------------------------------------------------------------
@ vw_chg_ms - r0 = ms since the last setting change vw_busy saw (VW_BCHG; fmt.s row_ol_word).
@   Changes r0, r12.
	.global	vw_chg_ms
	.thumb_func
	.type	vw_chg_ms, %function
vw_chg_ms:
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r12, =OWN_PICK
	ldr	r12, [r12, #VW_BCHG]
	subs	r0, r0, r12
	bx	lr

@ vw_is_open - r0 = 1 when the probes hold no part: |Z| not finite, or (Func L) a capacitive
@   reading (theta below 0: no inductor), (Func R) theta below -45 degrees, or above the impedance of
@   5 pF at the test frequency (1 / (2 pi f 5 pF) = 3.183e10 / f: 31.8 Mohm at 1 kHz, 318 kohm at
@   100 kHz; Func R: at least R_FAR). (The vendor byte 0x2000000B does not tell this: it stayed 1 with parts of 0.16 ohm
@   .. 16 ohm in the emulator.) Changes r0, r1, s0..s2.
	.global	vw_is_open
	.thumb_func
	.type	vw_is_open, %function
vw_is_open:
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
@ vw_is_open_f - the same with r0 = the frequency the reading was taken at.
	.thumb_func
	.type	vw_is_open_f, %function
vw_is_open_f:
	vmov	s1, r0
	ldr	r0, =V_RES_Z
	vldr	s0, [r0]
	vmov	r0, s0
	and	r0, r0, #0x7F800000
	cmp	r0, #0x7F800000
	beq	.Lio_yes		@ Inf or NaN
	vmov	r0, s1
	cbz	r0, .Lio_yes
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	ldr	r0, =vw_zopen
	vldr	s2, [r0]
	vdiv.f32	s2, s2, s1	@ the limit
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #1
	bne	1f
	ldr	r0, =R_FAR		@ Func R: not below this
	vmov	s1, r0
	vcmpe.f32	s2, s1
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s2, s1
1:
	vabs.f32	s0, s0
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lio_yes
	ldr	r0, =V_FUNC		@ Func L: a capacitive reading is no inductor (lifted probes at
	ldr	r0, [r0]		@ 100 kHz read their own ~23 pF, 70 kohm: meter 2026-12-01);
	ldr	r1, =V_THETA		@ Func R: |theta| above 45 degrees is no resistor (open probes at
	vldr	s0, [r1]		@ 100 Hz, range 4 read 65 Mohm at +90: meter 2026-12-10)
	cmp	r0, #3
	beq	.Lio_l
	ldr	r1, =vw_kropen		@ Func C: |theta| above 100 degrees is no part (lifted probes
	cmp	r0, #2			@   at 100 kHz read 8 pF at -135, 174 k at +149: meter
	it	eq			@   2026-12-10, CERAMIC stuck at 100 kHz)
	addeq	r1, r1, #4		@   vw_kcopen
	beq	.Lio_th
	cmp	r0, #1
	bne	.Lio_no
.Lio_th:
	vabs.f32	s0, s0
	vneg.f32	s0, s0
	vldr	s1, [r1]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lio_yes
	b	.Lio_no
.Lio_l:
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	blt	.Lio_yes
.Lio_no:
	movs	r0, #0
	bx	lr
.Lio_yes:
	movs	r0, #1
	bx	lr

@ vw_obj - r0 = state offset of an object word -> r0 = the object while it is a child of the
@   root, else 0 (and the word cleared). Changes r0..r3, r12.
	.thumb_func
	.type	vw_obj, %function
vw_obj:
	ldr	r12, =OWN_PICK
	add	r12, r12, r0
	ldr	r1, [r12]
	cbz	r1, .Lo_no
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cbz	r0, .Lo_clear
	ldr	r0, [r0, #O_ATTR]
	cbz	r0, .Lo_clear
	ldr	r2, [r0, #4]		@ count
	ldr	r0, [r0]		@ children
.Lo_loop:
	cbz	r2, .Lo_clear
	ldr	r3, [r0], #4
	cmp	r3, r1
	beq	.Lo_yes
	subs	r2, r2, #1
	b	.Lo_loop
.Lo_yes:
	mov	r0, r1
	bx	lr
.Lo_clear:
	movs	r0, #0
	str	r0, [r12]
	bx	lr
.Lo_no:
	movs	r0, #0
	bx	lr

@ vw_label - r0 = state offset, r1 = font, r2 = y: the label of that word (made when missing:
@   on the root, centred at y below the screen centre; LB_TOP | y: centred in x, its top at y;
@   y -1: top left at (8, 34); -2 top right) -> r0 or 0.
	.thumb_func
	.type	vw_label, %function
vw_label:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	bl	vw_obj
	cbnz	r0, .Lbl_out
	ldr	r0, =V_ROOT
	ldr	r0, [r0]
	cbz	r0, .Lbl_out
	bl	fn_08021f5c
	movs	r7, r0
	beq	.Lbl_out
	ldr	r1, =OWN_PICK
	str	r7, [r1, r4]
	mov	r1, r5
	movs	r2, #0
	bl	fn_080266ac		@ font
	mov	r0, r7
	ldr	r1, =vt_empty
	bl	fn_0802285c
	cmp	r6, #0
	blt	.Lbl_tl
	mov	r0, r7
	movs	r1, #9			@ centre
	tst	r6, #LB_TOP
	itt	ne
	movne	r1, #2			@ LB_TOP | y: top middle, y from the top
	bicne	r6, r6, #LB_TOP
	movs	r2, #0
	mov	r3, r6
	bl	fn_08023170
	b	.Lbl_done
.Lbl_tl:
	mov	r0, r7
	cmp	r6, #-2
	beq	.Lbl_tr
	movs	r1, #1			@ y -1: top left
	movs	r2, #8
	movs	r3, #34
	bl	fn_08023170
	b	.Lbl_done
.Lbl_tr:
	movs	r1, #3			@ y -2: top right
	mvn	r2, #7			@ x -8
	movs	r3, #34
	bl	fn_08023170
.Lbl_done:
	mov	r0, r7
.Lbl_out:
	pop	{r4, r5, r6, r7, r8, pc}

@ vw_set_text - r0 = label (or 0), r1 = text: set when it differs from the label's text -> r0 = 1
@   when set. Changes r0..r3, r12.
	.thumb_func
	.type	vw_set_text, %function
vw_set_text:
	cbz	r0, .Lsx_no
	ldr	r2, [r0, #O_TEXT]
	cbz	r2, .Lsx_set
	push	{r4}
	movs	r12, #0
.Lsx_cmp:
	ldrb	r3, [r2, r12]
	ldrb	r4, [r1, r12]
	cmp	r3, r4
	bne	.Lsx_diff
	adds	r12, r12, #1
	cmp	r3, #0
	bne	.Lsx_cmp
	pop	{r4}
.Lsx_no:
	movs	r0, #0
	bx	lr
.Lsx_diff:
	pop	{r4}
.Lsx_set:
	push	{r3, lr}
	bl	fn_0802285c
	movs	r0, #1
	pop	{r3, pc}

@ vw_show / vw_hide - r0 = object (or 0): shown / hidden when it is not so already.
@ vw_sety - r0 = object (or 0), r1 = y (fn_0802672c sets it only when it differs).
	.thumb_func
	.type	vw_show, %function
vw_show:
	cbz	r0, .Lsh_out
	ldr	r1, [r0, #O_FLAGS]
	tst	r1, #1
	beq	.Lsh_out
	movs	r1, #1
	b.w	fn_08023558
.Lsh_out:
	bx	lr

	.thumb_func
	.type	vw_hide, %function
vw_hide:
	cbz	r0, .Lhd_out
	ldr	r1, [r0, #O_FLAGS]
	tst	r1, #1
	bne	.Lhd_out
	movs	r1, #1
	b.w	fn_08023050
.Lhd_out:
	bx	lr

	.thumb_func
	.type	vw_sety, %function
vw_sety:
	cbz	r0, .Lsy_out
	b.w	fn_0802672c
.Lsy_out:
	bx	lr

@ vw_yellow_text - r0 = label: its text colour the highlight (PICK, the accent blue since the redraw).
	.thumb_func
	.type	vw_yellow_text, %function
vw_yellow_text:
	push	{r4, lr}
	mov	r4, r0
	movs	r0, #PICK_R
	movs	r1, #PICK_G
	movs	r2, #PICK_B
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	pop	{r4, lr}
	b.w	fn_08026694

@ vw_cat - r0 = destination, r1 = text: copied with its 0 -> r0 = the 0 written. Changes r1, r2.
	.thumb_func
	.type	vw_cat, %function
vw_cat:
	ldrb	r2, [r1], #1
	strb	r2, [r0], #1
	cmp	r2, #0
	bne	vw_cat
	subs	r0, r0, #1
	bx	lr

@ vw_end - r0 = text -> r0 = its 0. Changes r1.
	.thumb_func
	.type	vw_end, %function
vw_end:
	ldrb	r1, [r0]
	cbz	r1, .Le_out
	adds	r0, r0, #1
	b	vw_end
.Le_out:
	bx	lr

@ vw_utoa - r0 = destination, r1 = unsigned value: its decimal digits and a 0 -> r0 = the 0.
@   Changes r1..r3, r12.
	.thumb_func
	.type	vw_utoa, %function
vw_utoa:
	push	{r4, lr}
	movs	r4, #0			@ digits pushed
	movs	r12, #10
.Lu_div:
	udiv	r2, r1, r12
	mls	r3, r2, r12, r1
	adds	r3, r3, #'0'
	push	{r3}
	adds	r4, r4, #1
	movs	r1, r2
	bne	.Lu_div
.Lu_out:
	pop	{r3}
	strb	r3, [r0], #1
	subs	r4, r4, #1
	bne	.Lu_out
	strb	r4, [r0]
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ The level by the part: a capacitor from about 0.1 uF up counts as an ELCO / TANTAL in every Func:
@   at most 0.2 V, 0.35 V once the 0.5 V offset has settled, so it never gets more reverse voltage than that. Until
@   two readings say the part is something else (or nothing is clipped in), 0.2 V too. FILM / CERAMIC in force in Func C
@   (by hand or by AUTO): no limit once LEVEL is pressed with the part on; ELCO / TANTAL there: a higher level cannot be set at all. OWN_LVL: LV_SET the level set, LV_EFF the one put out last (0: a setter ran),
@   LV_CLS bits 0-1 the part: 0 not known, 1 capacitor, 2 capacitor and the offset settled, 3 other; bit 2 one
@   reading of another part; bits 3.. for 1, 2 since when (V_TICK), for 3 its frequency (a lower one: not known again, a large ELCO looks like a resistor high up).
@   V_LEVEL is always the level in force.
@ ----------------------------------------------------------------------------
	.section .text.own.lvlE,"ax",%progbits
@ lvl_off - r0 not 0 while a calibration runs or the codes are locked: the level is theirs. Changes r1.
	.thumb_func
	.type	lvl_off, %function
lvl_off:
	push	{r2, lr}
	bl	cal_busy
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_ST]
	orrs	r0, r0, r1
	ldr	r1, =OWN_GC
	ldr	r1, [r1, #GC_LOCK]
	orrs	r0, r0, r1
	pop	{r2, pc}

	.section .text.own.lvlA,"ax",%progbits
@ lvl_apply - ne_start_table (every restart, so no path goes round it): V_LEVEL within the limit, s0 = it.
@   Changes r0..r3, r12.
	.global	lvl_apply
	.thumb_func
	.type	lvl_apply, %function
lvl_apply:
	push	{r4, lr}
	bl	lvl_off
	ldr	r4, =OWN_LVL
	ldr	r3, =V_LEVEL
	ldr	r1, [r3]
	cbnz	r0, 3f
	ldr	r0, [r4, #LV_EFF]
	cmp	r0, r1
	beq	1f
	str	r1, [r4, #LV_SET]	@ set since
1:	ldr	r1, [r4, #LV_SET]
	ldr	r0, [r3, #V_BIAS - V_LEVEL]
	cbnz	r0, 4f
	ldr	r0, [r4, #LV_CLS]	@ the offset off: no longer settled
	and	r2, r0, #3
	cmp	r2, #2
	itt	eq
	eoreq	r0, r0, #3
	streq	r0, [r4, #LV_CLS]
	bl	lvl_pol
	bhs	4f
	ldr	r0, =F_LVL02
	cmp	r1, r0
	it	hi
	movhi	r1, r0
	str	r1, [r4, #LV_SET]
4:	bl	lvl_lim
	cmp	r1, r0
	it	hi
	movhi	r1, r0
	ldr	r3, =V_LEVEL
	str	r1, [r3]
	str	r1, [r4, #LV_EFF]
3:	vmov	s0, r1
	pop	{r4, pc}

	.section .text.own.lvlB,"ax",%progbits
@ lvl_ulim - r0 = the highest level that can be set (float bits, unsigned; 0xFFFFFFFF: any). lvl_lim - r0 = the highest to put out now.
@   lvl_lim keeps r1. Both change r2, r3.
	.global	lvl_ulim
	.thumb_func
	.type	lvl_ulim, %function
lvl_ulim:
	mov	r1, lr
	bl	lvl_pol			@ (r1 kept)
	mov	lr, r1
	ldr	r1, [r2, #V_BIAS - V_FUNC]
	cbnz	r1, .Lll_o		@ the offset on
	blo	.Lll_c			@ ELCO / TANTAL
	mov	r1, lr
	bl	lvl_cer			@ CERAMIC / FILM: any (held until lvl_rel)
	mov	lr, r1
	bne	.Lll_free
	ldr	r3, =OWN_LVL
	ldr	r3, [r3, #LV_CLS]
	adds	r3, r3, #1
	lsls	r3, r3, #30		@ 1, 2: mi
	bpl	.Lll_free
	.thumb_func
	.type	lvl_lim, %function
lvl_lim:
@ only with LEVEL pressed for this very part (lvl_rel; open
	str	lr, [sp, #-4]!		@   probes wait at 0.2 V and every part is looked at first, CERAMIC / FILM too)
	bl	lvl_open
	ldr	lr, [sp], #4
	bne	.Lll_free
1:	ldr	r3, =OWN_LVL
	ldr	r3, [r3, #LV_CLS]
	and	r0, r3, #3
	cmp	r0, #3
	bne	2f
	ldr	r0, [r2, #V_FREQ - V_FUNC]
	cmp	r0, r3, lsr #3
	bhs	.Lll_free
2:	cmp	r0, #2
	it	eq
	ldreq	r0, [r2, #V_BIAS - V_FUNC]
	lsrs	r0, r0, #8		@ not 0: the offset on
	bne	.Lll_o
.Lll_c:
	ldr	r0, =F_LVL02
	bx	lr
.Lll_free:
	ldr	r0, [r2, #V_BIAS - V_FUNC]
	cbnz	r0, .Lll_o
	mvns	r0, r0			@ (unsigned: above any level)
	bx	lr
.Lll_o:
	ldr	r0, =F_LVL035
	bx	lr

	.section .text.own.lvlF,"ax",%progbits
@ lvl_pol - lo: Func C with ELCO / TANTAL. r2 = V_FUNC. Changes r0, r3.
	.thumb_func
	.type	lvl_pol, %function
lvl_pol:
	ldr	r2, =V_FUNC
	ldr	r0, [r2]
	ldr	r3, =OWN_PICK
	cmp	r0, #2
	ite	eq
	ldreq	r0, [r3, #VW_CH]
	movne	r0, #IDX_CERAMIC
	cmp	r0, #IDX_CERAMIC
	bx	lr

	.section .text.own.view,"ax",%progbits
@ lvl_cer - r0 = 1 (ne): the type in force is CERAMIC / FILM (Func C), whoever set it, else 0 (eq). r2 = V_FUNC. Changes r3.
	.thumb_func
	.type	lvl_cer, %function
lvl_cer:
	ldr	r2, =V_FUNC
	ldr	r0, [r2]
	cmp	r0, #2
	bne	1f
	ldr	r3, =OWN_PICK
	ldr	r0, [r3, #VW_CH]
	cmp	r0, #IDX_CERAMIC
	blo	1f
	movs	r0, #1
	bx	lr
1:	movs	r0, #0
	bx	lr

@ lvl_open - r0 not 0 (ne): lvl_cer and released (lvl_rel). r2 = V_FUNC. Changes r3.
	.thumb_func
	.type	lvl_open, %function
lvl_open:
	push	{lr}
	bl	lvl_cer
	beq	1f
	ldr	r3, =OWN_ENG
	ldr	r0, [r3, #EN_LREL]
	cmp	r0, #0
1:	pop	{pc}

@ lvl_held - r0 = 1 (ne): CERAMIC / FILM, a capacitor (LV_CLS 1, 2) on, the offset off, not released. Changes r1..r3.
	.thumb_func
	.type	lvl_held, %function
lvl_held:
	push	{lr}
	bl	lvl_cer
	beq	1f
	ldr	r1, [r2, #V_BIAS - V_FUNC]
	cbnz	r1, 2f
	ldr	r1, =OWN_ENG
	ldr	r1, [r1, #EN_LREL]
	cbnz	r1, 2f
	ldr	r1, =OWN_LVL
	ldr	r1, [r1, #LV_CLS]
	adds	r1, r1, #1
	lsls	r1, r1, #30		@ 1, 2: mi
	bmi	3f
2:	movs	r0, #0
3:	cmp	r0, #0
1:	pop	{pc}

@ lvl_rel - LEVEL raised by hand: held as above -> this part is known to stand it, no limit until it is
@   unclipped (lvl_step). r0 = 1: a level above 0.2 V was set and held. Changes r1..r3.
	.global	lvl_rel
	.thumb_func
	.type	lvl_rel, %function
lvl_rel:
	push	{lr}
	bl	lvl_held
	beq	1f
	ldr	r1, =OWN_ENG
	str	r0, [r1, #EN_LREL]	@ 1
	ldr	r1, =V_TICK
	ldr	r1, [r1]
	ldr	r2, =OWN_PICK
	str	r1, [r2, #VW_LCT]	@ an open publish right after the restart is no lift
	str	r1, [r2, #VW_FTICK]	@   (nor for the finder)
	ldr	r1, =OWN_LVL
	ldr	r1, [r1, #LV_SET]
	ldr	r2, =F_LVL02
	cmp	r1, r2
	it	ls
	movls	r0, #0
1:	pop	{pc}

@ lvl_keep - vw_apply: r0 = the item's level -> the level set for CERAMIC / FILM on the measure screen (not HEALTH);
@   r4 = the item. Keeps r1. Changes r2, r3.
	.thumb_func
	.type	lvl_keep, %function
lvl_keep:
	push	{r0, lr}
	ldr	r2, [r4, #IT_FLAGS]
	tst	r2, #F_HEALTH
	bne	1f
	ldr	r2, =V_SCREEN
	ldr	r2, [r2]
	cmp	r2, #1
	bne	1f
	bl	lvl_cer
	beq	1f
	ldr	r2, =OWN_LVL
	ldr	r2, [r2, #LV_SET]
	cbz	r2, 1f
	str	r2, [sp]
1:	pop	{r0, pc}
	.ltorg
@ lvl_shown - r0 = the level for the screen (float bits): the one set, held down to lvl_ulim (the 0.2 V while waiting for
@   a part or for the offset to settle is not shown). Changes r1..r3.
	.global	lvl_shown
	.thumb_func
	.type	lvl_shown, %function
lvl_shown:
	push	{lr}
	bl	lvl_held
	beq	1f
	ldr	r0, =F_LVL02
	b	2f
1:
	bl	lvl_ulim
2:	ldr	r1, =OWN_LVL
	ldr	r1, [r1, #LV_SET]
	cmp	r1, r0
	it	lo
	movlo	r0, r1
	pop	{pc}

	.section .text.own.view,"ax",%progbits
@ lvl_step - every main-loop pass: the part of a new publish; another level due: the restart with it.
	.equ	F_B5,		0x3F000000
	.equ	LV_MS,		1000		@ after our own raise an open publish is no lift (a restart may give one)
	.thumb_func
	.type	lvl_step, %function
lvl_step:
	push	{r4, r5, r6, r7, r8, lr}
	bl	lvl_shown
	mov	r7, r0			@ r7 = the level shown
	ldr	r4, =OWN_LVL
	ldr	r6, =OWN_FUNC
	ldr	r0, [r6, #MF_PSEQ]
	ldr	r1, [r6, #MF_LSEQ]
	cmp	r0, r1
	beq	.Lls_out
	str	r0, [r6, #MF_LSEQ]
	bl	lvl_off
	cmp	r0, #0
	bne	.Lls_out
	ldr	r5, [r4, #LV_CLS]
	ldr	r3, =V_RES_C
	ldr	r0, [r3, #V_THETA - V_RES_C]
	ldr	r1, [r3]
	adds	r2, r5, #1
	lsls	r2, r2, #30
	ite	mi			@ a capacitor already: it stays one a little longer (hysteresis)
	ldrmi	r2, =0xC0A00000		@ -5 degrees
	ldrpl	r2, =0xC1200000		@ -10
	ite	mi
	ldrmi	r3, =0x428C0000		@ 70 nF
	ldrpl	r3, =0x42B40000		@ 90
	cmp	r0, r2			@ negative floats: more negative = higher bits
	bls	.Lls_noc
	cmp	r1, r3
	blt	.Lls_noc
	ldr	r2, =0xC3800000		@ -256: theta -400 is no reading
	cmp	r0, r2
	bhs	.Lls_noc
	adds	r2, r5, #1
	tst	r2, #2
	itt	eq			@ new: since now
	ldreq	r0, =V_TICK
	ldreq	r5, [r0]
	bic	r5, r5, #7
	adds	r5, r5, #1
	ldr	r0, =V_BIAS
	ldr	r0, [r0]
	cbz	r0, .Lls_put
	ldr	r1, =OWN_MEAS + 0x1C	@ MO_BIAS: meas.s has not seen the offset yet = a reading from before it
	ldr	r1, [r1]
	cmp	r0, r1
	bne	.Lls_put
	ldr	r0, [r6, #MF_BIASP]
	cbnz	r0, .Lls_put
	adds	r5, r5, #1
	b	.Lls_put
.Lls_noc:
	bl	vw_is_open
	ldr	r1, =V_TICK
	ldr	r1, [r1]
	cbz	r0, .Lls_part
	ldr	r0, =OWN_PICK
	ldr	r0, [r0, #VW_LCT]
	subs	r1, r1, r0
	cmp	r1, #LV_MS
	blo	.Lls_out
	movs	r5, #0
	ldr	r0, =OWN_ENG
	str	r5, [r0, #EN_LREL]	@ unclipped: the next part is looked at first
	b	.Lls_put
.Lls_part:
	ands	r5, r5, #7
	cmp	r5, #3
	bhs	1f			@ 3 still, or 4 the second reading
	movs	r5, #4
	b	.Lls_put
1:	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	movs	r5, #3
	orr	r5, r5, r0, lsl #3
.Lls_put:
	str	r5, [r4, #LV_CLS]
	bl	lvl_lim
	ldr	r1, [r4, #LV_SET]
	cmp	r1, r0
	it	hi
	movhi	r1, r0
	ldr	r0, =V_LEVEL
	ldr	r0, [r0]
	cmp	r0, r1
	beq	1f
	ldr	r0, =V_TICK
	ldr	r0, [r0]
	ldr	r1, =OWN_PICK
	str	r0, [r1, #VW_LCT]
	bl	fn_08009f10		@ the measurement restart (lvl_apply)
1:	bl	lvl_shown
	cmp	r0, r7
	beq	.Lls_out
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lls_out
	bl	fn_0800da6c		@ the values redrawn
.Lls_out:
	pop	{r4, r5, r6, r7, r8, pc}
	.ltorg

	.section .rodata.own.view,"a",%progbits
	.p2align 2
	.macro	item name, hz, ci, fl
	.word	\name, \hz, \ci, \fl
	.endm
@ the part lists (RANGE): count, items
@ C lists: ELCO first (applied when the mode is entered: electrolytics are the parts tested most),
@ no AUTO item (AUTO is long RANGE, not a RANGE choice)
vi_find:	item	vt_auto, 1000, CA, 0	@ Func AUTO (the finder): 1 kHz, 0.6 V, no bias
vl_c:	.word	4
	item	vn_elco, 120, CS, 0	@ no offset (in circuit, polarity unknown)
	item	vn_tant, 120, CS, 0		@ tantalum: as ELCO
	item	vn_ceramic, 1000, CA, F_AUTOF	@ start at 1 kHz
	item	vn_film, 1000, CA, F_AUTOF
vl_esr:	.word	4
	item	vn_elco, 100000, CS, 0	
	item	vn_tant, 100000, CS, 0
	item	vn_ceramic, 100000, CS, 0	@ MLCC ESR (v1.02.45)
	item	vn_film, 100000, CS, 0
vl_health:	.word	6			@ C:HEALTH: the type (HT_*); RANGE the next + its window
	item	vn_elco, 100000, CS, F_HEALTH	@ no offset: Bias ON in the window (vw_hbias)
	item	vn_tant, 120, CS, F_HEALTH
	item	vn_x7r, 1000, CA, F_HEALTH
	item	vn_c0g, 1000, CA, F_HEALTH
	item	vn_pp, 1000, CA, F_HEALTH
	item	vn_pet, 1000, CA, F_HEALTH
vl_d:	.word	4
	item	vn_elco, 120, CS, 0
	item	vn_tant, 120, CS, 0
	item	vn_ceramic, 1000, CA, F_AUTOF	@ as [C]: frequency from the value (v1.02.45; a
	item	vn_film, 1000, CA, F_AUTOF	@   220 pF C0G read D at 1 kHz, 723 kohm)
@ steps up to a value (eng_range.c, nr_tab the same)
vl_l:	.word	9
	item	vt_auto, 10000, CA, 0
	item	vn_s1, 100000, CA, 0
	item	vn_s2, 100000, CA, 0
	item	vn_s3, 10000, CA, 0
	item	vn_s4, 10000, CA, 0
	item	vn_s5, 1000, CA, 0
	item	vn_s6, 1000, CA, 0
	item	vn_s7, 100, CA, 0
	item	vn_s8, 100, CA, 0
@ vw_fams: part type name, its family (vw_fam; vw_pmatch: a type picked by hand stays, v1.02.45)
vw_fams:	.word	vn_elco, 0, vn_tant, 1, vn_ceramic, 2, vn_x7r, 2, vn_c0g, 2
	.word	vn_film, 3, vn_pp, 3, vn_pet, 3, 0
@ mode cycles by main quantity (0 unused, 1 R, 2 C, 3 L, 4 Z): count (the value alone included),
@ 0xFF for the value alone, then the secondaries (0 R, 1 X, 2 D, 3 Q, 4 theta)
vw_cycles:
	.word	vc_r, vc_r, vc_c, vc_l, vc_z, vc_ch
vc_r:	.byte	2, 0xFF, 1
vc_c:	.byte	6, 0xFF, 0, 4, 2, 3, 1		@ by use: ESR PHASE D Q X
vc_ch:	.byte	7, 0xFF, 0, VC_HEALTH, 4, 2, 3, 1	@ Func C: ESR HEALTH PHASE D Q X
vc_l:	.byte	5, 0xFF, 3, 0, 4, 1
vc_z:	.byte	2, 0xFF, 4
	.p2align 2
vt_secs:
	.word	vt_esr, vt_x, vt_d, vt_q, vt_phase
vt_busy:
	.word	vt_busy1, vt_busy2, vt_busy3
vt_verdict:
	.word	vt_dash, vt_good, vt_check, vt_bad
@ health types: C good %, C bad %, voltage used, - (HTY_*). The voltage is asked only where a
@   limit uses it (ELCO: ESR and D; X7R: D); the C always (C check, the frequency). Tolerances: ELCO / TANTAL / X7R +-20 % (M),
@   C0G +-5 % (J), films +-10 % (K); BAD further below (aging lowers C)
vw_htype:
	.byte	20, 30, 1, HX_ESR	@ ELCO
	.byte	20, 30, 2, HX_ESR	@ TANTAL (field 5: the case)
	.byte	20, 30, 1, HX_LEAK	@ X7R / X5R
	.byte	5, 10, 0, 0		@ C0G / NP0
	.byte	10, 20, 0, HX_LEAK | HX_HF	@ PP film
	.byte	10, 20, 0, HX_LEAK | HX_HF	@ PET film
@ D (tan delta) limits, thousandths, by type (rows) and rated voltage (vw_volts). ELCO: general
@   aluminum series at 120 Hz (Panasonic / Nichicon style); X7R: 1 kHz (Vishay, KEMET, Johanson:
@   2.5 % above 25 V, 3.5 % 16-25 V, 5 % at 10 V or below); C0G 0.1 % and PP about 0.05 % are
@   under what the meter resolves: 0.005 used (finds a bad one only); PET 1 %. TANTAL: vw_ttab.
vw_dtab:
	.hword	220, 190, 160, 140, 120, 100, 90, 80, 150, 150, 150, 200, 240, 240
	.hword	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	.hword	50, 50, 35, 35, 25, 25, 25, 25, 25, 25, 25, 25, 25, 25
	.hword	5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5
	.hword	5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5
	.hword	10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10
	.p2align 2
@ TANTAL D limits at 120 Hz by C, thousandths: about the 90th percentile of the KYOCERA AVX TAJ ratings
@   (599 parts; the TCJ polymers lie within), raised so no TAJ part's own maximum is above 2x the
@   limit (an in-spec part reads CHECK at worst, never BAD): up to C uF
vw_ttab:
	.float	4.7, 60.0
	.float	68.0, 100.0
	.float	220.0, 150.0
	.float	1.0e9, 300.0
vw_hpoff:	.hword	VW_HPC, VW_HPE, VW_HPD, VW_HPL, VW_HPF	@ % of each check (HC_*)
	.p2align 2
vw_cases:
	.word	vt_cs0, vt_cs1, vt_cs2, vt_cs3, vt_cs4, vt_cs5, vt_cs6
vt_hname:	.word	vt_hn0, vt_esr, vt_hn2, vt_hn3, vt_hn4	@ by check (HC_*)
vt_words:	.word	vt_empty, vt_wok, vt_whigh, vt_bad	@ by class
vw_ccmd:	.word	vt_empty, vt_cc1, vt_cc2, vt_cc3
vt_vlab:	.word	vt_empty, vt_esr_, vt_d_, vt_vl3, vt_vl4
vt_xpl:		.word	vt_xclo, vt_xesr, vt_xd, vt_xleak, vt_xhf
vw_lbands:	.float	11.0, 110.0, 1100.0, 11000.0, 1.1e5, 1.1e6, 1.1e7	@ uH: a step and 10 % (eng_range.c NR_OVER)
vw_kropen:	.float	-45.0		@ vw_is_open, Func R: -|theta| below this is no resistor
vw_kcopen:	.float	-100.0		@ (right after vw_kropen) Func C: no passive part
vw_fup:		.word	1000, 10000, 100000	@ vw_autofreq: the parallel-R steps up
vw_krhigh:	.float	100000.0	@ vw_rfind: from this R, 100 Hz
vw_mpic:	.word	0x0100B408, 112, vw_mpic_px	@ cf 8, 45 x 8 \ the tags (tools/redraw/
vw_apic:	.word	0x01007408, 80, vw_apic_px	@ cf 8, 29 x 8 /  gen_manual.py)
vw_mpic_px:	.incbin	"assets/own/pic/tag_manual.bin"
vw_apic_px:	.incbin	"assets/own/pic/tag_auto.bin"
vw_hbtxt:	.word	vt_hb0, vt_hb1, vt_hb0c, vt_hb1c	@ the health window's DC offset line (vw_win_draw)
vw_mtab:	.word	V_FUNC, OWN_PICK + VW_LIST, OWN_PICK + VW_CH, V_RANGE, V_FREQ, OWN_LVL + LV_SET, V_BIAS
vw_kstray:	.float	-80.0		@ vw_hstray: theta below this is a pure capacitance
vw_k01:		.float	0.1		@ vw_hplan: the leak step from 0.1 uF
vw_k1000:	.float	1000.0
vw_k002:	.float	0.02		@ (right after vw_k1000: vw_dlimit)
vw_kmil:	.float	0.001
vw_kcmax:	.float	999.0, -100.0	@ C deviation shown within
vw_uscale:	.float	1.0, 0.001, 0.000001	@ VW_HU: uF, nF, pF in uF
vw_units:
	.word	vt_uf, vt_nf, vt_pf
vw_wtitles:
	.word	vt_wt0, vt_wt1, vt_wt2, vt_wt3, vt_wt4, vt_wt5
vw_grades:
	.word	vt_g0, vt_g1
vw_volts:
	.word	vv_0, vv_1, vv_2, vv_3, vv_4, vv_5, vv_6, vv_7, vv_8, vv_9, vv_10, vv_11, vv_12, vv_13
vw_pow10:
	.word	1, 10, 100, 1000, 10000, 100000
vw_hled:	.byte	0, 1, 3, 2	@ health signal by class: LED level (cmp.s cmp_led)
vw_hbeep:	.byte	0, 1, 1, 2	@ and beeps
	.p2align 2
vw_tol:	.float	0.003
		.word	own_fmt_r, own_fmt_x, vt_nr, vt_nx	@ 1 R
		.word	own_fmt_c, own_fmt_r, vt_nc, vt_nesr	@ 2 C
		.word	own_fmt_l, own_fmt_r, vt_nl, vt_nesr	@ 3 L
vw_zopen:	.float	3.183e10	@ 1 / (2 pi 5 pF)
@ verdict colours (r, g, b, 0): none, GOOD green, CHECK amber, BAD red
vw_hcol:				@ redraw palette: muted, green, amber, red
	.byte	0x9D, 0xB3, 0xCC, 0
	.byte	0x4A, 0xDE, 0x80, 0
	.byte	0xF5, 0xB5, 0x44, 0
	.byte	0xFF, 0x6B, 0x6B, 0
@ tan_tab: 1 / ESRmax (siemens) at 100 kHz by TANTAL case (rows: vw_cases) and C (tan_cg uF).
@   A..E: ln ESR = a + b ln C fitted per case on the KYOCERA AVX TAJ ratings (2026-12-03) times the
@   largest ratio part / fit: no TAJ part's own maximum lies above. ? (case unknown): all 599 TAJ
@   parts, POLYMER: all 403 TCJ parts, each times its 95th percentile ratio (est.).
	.p2align 2
tan_cg:
	.float	0.1
	.float	0.47
	.float	2.2
	.float	10
	.float	47
	.float	220
	.float	1000
tan_tab:
	.float	0.014698, 0.0329823, 0.0738544, 0.16286, 0.365457, 0.818337, 1.80456	@ ?
	.float	0.0274881, 0.0503699, 0.0921519, 0.166667, 0.305405, 0.558739, 1.01054	@ A
	.float	0.0485862, 0.0812056, 0.135541, 0.224039, 0.374452, 0.625, 1.03308	@ B
	.float	0.041934, 0.0764927, 0.139311, 0.250841, 0.457566, 0.833333, 1.50049	@ C
	.float	0.0905543, 0.143285, 0.226445, 0.354771, 0.561356, 0.887161, 1.38991	@ D
	.float	0.14577, 0.208141, 0.29692, 0.420714, 0.600727, 0.856957, 1.21425	@ E
	.float	0.343233, 0.667137, 1.29443, 2.4801, 4.82053, 9.35317, 17.9204	@ POLY
@ esr_std: ELCO Standard: ESR = k / C (ohm uF) per rated voltage (vw_volts). The Peak Atlas ESR
@   table of typical ESR for standard grade electrolytics at 100 kHz (Velleman ESR70 manual, 10..250 V,
@   4.7..10000 uF) is k / C within 3 %: k = its largest row value x C (no good
@   part called BAD). 50 / 100 / 200 V log-interpolated; 6.3 V extrapolated (V^-0.344) and 350..450 V
@   the 250 V value: est. (vw_hest).
	.p2align 2
esr_std:
	.float	234, 200, 165, 140, 113, 101, 94, 87, 80, 73, 66, 66, 66, 66
@ esr_tab: ELCO Low ESR: 1 / Zmax (siemens) at 100 kHz, 20 C, per rated voltage (rows, vw_volts) and C
@   (columns, esr_cg uF). Fit of 310 Panasonic FC-A parts (view.s header); above 100 V Z(100 V) * sqrt(V / 100).
	.p2align 2
esr_cg:
	.float	1
	.float	2.2
	.float	4.7
	.float	10
	.float	22
	.float	47
	.float	100
	.float	220
	.float	470
	.float	1000
	.float	2200
	.float	4700
	.float	10000
esr_tab:
	.float	0.0307069, 0.066398, 0.136632, 0.274442, 0.556395, 1.07606, 2.03205, 3.86261, 7.02082, 12.4649, 22.2151, 37.9499, 63.3447	@ 6.3 V
	.float	0.0373273, 0.0807135, 0.16609, 0.333612, 0.676354, 1.30805, 2.47016, 4.69539, 8.53451, 15.1523, 27.0046, 46.1318, 77.0018	@ 10 V
	.float	0.0455281, 0.0984462, 0.202579, 0.406906, 0.824949, 1.59543, 3.01286, 5.72697, 10.4095, 18.4813, 32.9376, 56.267, 93.9191	@ 16 V
	.float	0.0549769, 0.118877, 0.244622, 0.491355, 0.996157, 1.92655, 3.63814, 6.91552, 12.5699, 22.3168, 39.7733, 67.9445, 113.411	@ 25 V
	.float	0.0633765, 0.13704, 0.281996, 0.566426, 1.14835, 2.22089, 4.19398, 7.97211, 14.4904, 25.7265, 45.85, 78.3253, 130.738	@ 35 V
	.float	0.0736858, 0.159332, 0.327868, 0.658564, 1.33515, 2.58216, 4.87621, 9.2689, 16.8475, 29.9113, 53.3083, 91.0663, 152.005	@ 50 V
	.float	0.0812449, 0.175677, 0.361503, 0.726124, 1.47212, 2.84705, 5.37644, 10.2198, 18.5758, 32.9798, 58.777, 100.408, 167.599	@ 63 V
	.float	0.0987613, 0.213553, 0.439443, 0.882676, 1.78951, 3.46087, 6.5356, 12.4231, 22.5808, 40.0902, 71.4494, 122.056, 203.733	@ 100 V
	.float	0.0780777, 0.168829, 0.34741, 0.697817, 1.41473, 2.73606, 5.16685, 9.82136, 17.8517, 31.6941, 56.4857, 96.4941, 161.065	@ 160 V
	.float	0.0698348, 0.151005, 0.310733, 0.624146, 1.26537, 2.44721, 4.62137, 8.78449, 15.967, 28.3481, 50.5223, 86.307, 144.061	@ 200 V
	.float	0.0624621, 0.135063, 0.277928, 0.558254, 1.13179, 2.18885, 4.13348, 7.85709, 14.2813, 25.3553, 45.1885, 77.1953, 128.852	@ 250 V
	.float	0.0527901, 0.114149, 0.234892, 0.47181, 0.956533, 1.84991, 3.49342, 6.64045, 12.0699, 21.4291, 38.1913, 65.2419, 108.9	@ 350 V
	.float	0.0493807, 0.106777, 0.219721, 0.441338, 0.894755, 1.73044, 3.2678, 6.21157, 11.2904, 20.0451, 35.7247, 61.0282, 101.866	@ 400 V
	.float	0.0465565, 0.10067, 0.207155, 0.416098, 0.843583, 1.63147, 3.08091, 5.85633, 10.6447, 18.8987, 33.6816, 57.538, 96.0406	@ 450 V

vt_func:	.ascii	"ARCLZ"
vt_cont:	.asciz	"CONT"
	.global	vt_auto
vt_auto:	.asciz	"AUTO"
vt_tw:		.asciz	"#EEF6FF "	@ LVGL colour command: text white ...
vt_tend:	.asciz	"#]"		@ ... until here, then the closing bracket
vt_esr:		.asciz	"ESR"
vt_rp:		.asciz	"Rp"
vt_x:		.asciz	"X"
vt_d:		.asciz	"D"
vt_q:		.asciz	"Q"
vt_phase:	.asciz	"PHASE"
vt_health:	.asciz	"HEALTH"
vt_manual:	.asciz	"MANUAL"
vn_elco:	.asciz	"ELCO"
vn_ceramic:	.asciz	"CERAMIC"
vn_film:	.asciz	"FILM"
vn_tant:	.asciz	"TANTAL"
vn_x7r:		.asciz	"X7R"
vn_c0g:		.asciz	"C0G"
vn_pp:		.asciz	"PP FILM"
vn_pet:		.asciz	"PET FILM"
vt_meas:	.asciz	"MEASURING"
vt_busy1:	.asciz	"MEASURING.  "
vt_busy2:	.asciz	"MEASURING.. "
vt_busy3:	.asciz	"MEASURING..."
vt_esr_:	.asciz	"ESR "
vt_d_:		.asciz	"D "
vt_pct1:	.asciz	"%"
vt_esrlt:	.asciz	"max ESR "
vt_dlt:		.asciz	"D "
vt_dmax:	.asciz	"max D "
vt_sp2:		.asciz	"  "
vt_ohm1:	.asciz	"\316\251"
vt_nf:		.asciz	"nF"
vt_pf:		.asciz	"pF"
vt_wt0:		.asciz	"Health check for electrolytics"
vt_wt2:		.asciz	"Health check for X7R/X5R ceramics"
vt_wt3:		.asciz	"Health check for C0G/NP0 ceramics"
vt_wt4:		.asciz	"Health check for PP film, MKP"
vt_wt5:		.asciz	"Health check for PET film, MKT"
vn_s1:		.asciz	"10uH"
vn_s2:		.asciz	"100uH"
vn_s3:		.asciz	"1mH"
vn_s4:		.asciz	"10mH"
vn_s5:		.asciz	"100mH"
vn_s6:		.asciz	"1H"
vn_s7:		.asciz	"10H"
vn_s8:		.asciz	"10H+"
vt_good:	.asciz	"GOOD"
vt_check:	.asciz	"CHECK"
vt_bad:		.asciz	"BAD"
vt_dash:	.asciz	"NO PART"
vt_f3:		.asciz	"%0.3f"
vt_f2:		.asciz	"%0.2f"
vt_f1:		.asciz	"%0.1f"
vt_f0:		.asciz	"%0.0f"
vt_uf:		.asciz	"uF"
vt_est:		.asciz	" est."
vt_whint:	.asciz	"OK start, long OK cancel"
vt_hb0:		.asciz	"DC offset OFF"		@ ("DC offset", ON or OFF)
vt_hb1:		.asciz	"DC offset ON"
vt_hb0c:	.asciz	"DC offset [OFF]"
vt_hb1c:	.asciz	"DC offset [ON]"
vt_wcap:	.asciz	"Capacitance  "
vt_wcase:	.asciz	"Case size  "
vt_cs0:		.asciz	"unknown"	@ vw_cases (VW_HCASE): the EIA case by its length
vt_cs1:		.asciz	"A 3.2mm"
vt_cs2:		.asciz	"B 3.5mm"
vt_cs3:		.asciz	"C 6.0mm"
vt_cs4:		.asciz	"D 7.3mm"
vt_cs5:		.asciz	"E 7.3mm tall"
vt_cs6:		.asciz	"POLYMER"
@ the result pages (vw_pages; font 0x0802ce5c: no apostrophe, no parentheses)
vt_pgl:		.asciz	"\xe2\x97\x80 "
vt_pgr:		.asciz	" \xe2\x96\xb6"
vt_colsp:	.asciz	": "
vt_pmax:	.asciz	"% of max"
vt_off:		.asciz	"Off by "
vt_allow:	.asciz	"%, allowed \xc2\xb1"
vt_cmax:	.asciz	", max "
vt_hn0:		.asciz	"Value"
vt_hn2:		.asciz	"Loss"
vt_hn3:		.asciz	"Leakage"
vt_hn4:		.asciz	"HF loss"
vt_wok:		.asciz	"OK"
vt_whigh:	.asciz	"HIGH"
vt_wlow:	.asciz	"LOW"
vt_vl3:		.asciz	"120 Hz rise "
vt_vl3b:	.asciz	"100 Hz rise "
vt_vl4:		.asciz	"10 kHz D "
vt_cc1:		.asciz	"#4ADE80 "	@ colour commands: the vw_hcol colours
vt_cc2:		.asciz	"#F5B544 "
vt_cc3:		.asciz	"#FF6B6B "
vt_xok:		.asciz	"Within the limit for this type."
vt_xclo:	.asciz	"Has lost capacity, common in\nold or dried out parts."
vt_xchi:	.asciz	"Above the value entered:\ncheck the value and unit."
vt_xesr:	.asciz	"Inner resistance too high:\ndrying out or worn. It runs\nhot and filters poorly."
vt_xd:		.asciz	"Wastes energy as heat:\naging, overheating or damp."
vt_xleak:	.asciz	"Lets current through: likely\ncracked or damp inside."
vt_xhf:		.asciz	"Weak joint inside, where the\nleads meet the film. Often\nfails under load."
vt_xest:	.asciz	"\nLimit is an estimate."
vt_xcase:	.asciz	"\nEstimate: set the Case size."
vt_wvolt:	.asciz	"Rated voltage  "
vt_g0:		.asciz	"Standard"	@ vw_grades (VW_HGR)
vt_glow:	.ascii	" "		@ " Low ESR" (the values set) runs on into vt_g1
vt_g1:		.asciz	"Low ESR"
vt_lb:		.asciz	"["
vt_rb:		.asciz	"]"
vt_wv:		.asciz	" V"
vt_nr:		.asciz	"R"
vt_nx:		.asciz	"X"
vt_nc:		.asciz	"C"
vt_nesr:	.asciz	"ESR"
vt_nl:		.asciz	"L"
vt_shz:		.asciz	" Hz"		@ vw_ftext: in full, then short 5 bytes on
		.byte	0
		.asciz	"Hz"
vt_skhz:	.asciz	" kHz"
		.asciz	"KHz"
vt_ftitle:	.asciz	"Frequency"
vt_fhint:	.asciz	"OK set, long OK cancel"
vt_feq:		.asciz	"= "
vt_ltitle:	.asciz	"Level"
vt_sv:		.asciz	" V"
vt_lfmt:	.asciz	"%0.2fV"
vt_empty:	.asciz	""
vv_0:	.asciz	"6.3"
vv_1:	.asciz	"10"
vv_2:	.asciz	"16"
vv_3:	.asciz	"25"
vv_4:	.asciz	"35"
vv_5:	.asciz	"50"
vv_6:	.asciz	"63"
vv_7:	.asciz	"100"
vv_8:	.asciz	"160"
vv_9:	.asciz	"200"
vv_10:	.asciz	"250"
vv_11:	.asciz	"350"
vv_12:	.asciz	"400"
vv_13:	.asciz	"450"

@ ============================================================================
@ The checker (compare screen, screen 2). RANGE is TYPE there: ELCO, TANTAL,
@   CERAMIC, FILM, RES, IND (ck_types); a type sets the Func (through the vendor's Func key path),
@   frequency, level, bias, circuit (vw_apply) and the tolerance. The row NOM / TOL / CNT is a second
@   cursor row: UP from the bottom bar (its highlight off, V_DISP_A8 4), DOWN back; LEFT / RIGHT the
@   field; OK on NOM / TOL edits (UP / DOWN the value, LEFT / RIGHT the NOM digit, the point or the unit;
@   OK done: the part is judged anew, own_cmp_again), OK on CNT clears the counters. NOM shows 4 digits; the field in focus is blue (NOM in
@   edit: only its digit / unit). The part-letter box shows CNT, the pass count (green) and the fail
@   count (red): own labels whose objects replace the vendor's counter words 0x2000020C / 0x20000210,
@   so every counter update lands in them. Hooks: ui_42.s fn_0800d50c (own_ck_pre for its
@   fn_0800ca2c, own_ck_build for its tail), own_vw_key (ck_key on screen 2), own_vw_range (the TYPE
@   name), cmp.s own_cmp_show (own_ck_paint for the nominal).
@ RAM (OWN_PICK): VW_CKB bytes +0 row (0 bar, 1 NOM row), +1 field (0 NOM, 1 TOL, 2 CNT), +2 edit,
@   +3 cursor (slot 0..4 digits and point, 5 the unit); VW_CKT byte +0 type (0 none, 1..6), +1 the bar cursor kept;
@   VW_CKTOL / VW_CKCNT our label objects (0: none; cleared at each build).
@ ============================================================================
	.equ	VW_CKB,		0x1EC
	.equ	VW_CKT,		0x1F0
	.equ	VW_CKN,		0x1AC		@ NOM in edit: halfword the 4 digits (0..9999), byte +2 the decade j (ck_nomj)
	.equ	VW_CKTOL,	0x1F4
	.equ	VW_CKCNT,	0x1F8
	.equ	CK_END,		0x1FC
	.equ	VW_RLZ,		0x1FC		@ vw_rfind: max(|Z|, 1 ohm) at our range lock (0: none)
	.equ	VW_AFUP,	0x200		@ auto frequency: not 0: this part was sent up (vw_apply clears)
	.equ	VW_BPCH,	0x204		@ vw_busy: MF_PCHG seen last
	.equ	VW_LCK,		0x208		@ level check (vw_lchk): 0 none, 1..3 measuring step n, 4 done
	.equ	VW_LCT,		0x20C		@ vw_lchk: tick of its last level change
	.equ	RL_END,		0x210
	.if	RL_END > PICK_SIZE
	.error	"OWN_PICK too small for the checker and the range lock"
	.endif
	.equ	CK_OBJS,	0x200001D4	@ screen objects (cmp.s OBJS)
	.equ	CK_TILE,	0x200001F4	@ the part-letter box (picture)
	.equ	CK_LETTER,	0x200001E8	@ its letter
	.equ	CK_STRIP,	0x20000204	@ the NOM row picture
	.equ	CK_NOMOBJ,	0x20000208	@ the nominal text
	.equ	CK_PASSOBJ,	0x2000020C
	.equ	CK_FAILOBJ,	0x20000210
	.equ	CK_TITLE3,	0x20000230	@ the RANGE title, language 0 (+0x10 language 1)
	.equ	CK_NTYPES,	6
	.equ	CK_TSIZE,	IT_SIZE + 8	@ item + Func + tolerance

	.section .text.own.check,"ax",%progbits

@ own_ck_pre - in place of fn_0800d50c's fn_0800ca2c: the bar built with the title TYPE.
	.global	own_ck_pre
	.thumb_func
	.type	own_ck_pre, %function
own_ck_pre:
	push	{r4, r5, r6, lr}
	ldr	r6, =OWN_PICK
	movs	r0, #0
	str	r0, [r6, #VW_CKTOL]
	str	r0, [r6, #VW_CKCNT]
	ldr	r6, =CK_TITLE3
	ldr	r4, [r6]
	ldr	r5, [r6, #0x10]
	ldr	r0, =own_s_type
	str	r0, [r6]
	str	r0, [r6, #0x10]
	bl	fn_0800ca2c
	str	r4, [r6]
	str	r5, [r6, #0x10]
	pop	{r4, r5, r6, pc}

@ own_ck_build - fn_0800d50c's tail: the CNT box and the TOL text, then fn_0800f854.
	.global	own_ck_build
	.thumb_func
	.type	own_ck_build, %function
own_ck_build:
	push	{r4, r5, r6, r7, r8, lr}
	bl	ck_from_item			@ TYPE from the part type in use
	ldr	r8, =OWN_PICK
	movs	r0, #0
	str	r0, [r8, #VW_CKB]		@ the bar row, no edit
	ldrb	r0, [r8, #VW_CKT + 1]
	ldr	r1, =V_DISP_A8
	ldr	r2, [r1]
	cmp	r2, #4
	it	hs
	strhs	r0, [r1]			@ a bar cursor left off: back
	ldr	r0, =CK_LETTER
	ldr	r0, [r0]
	movs	r1, #1
	bl	fn_08023050			@ the letter hidden
	ldr	r0, =CK_TILE
	ldr	r7, [r0]
	mov	r0, r7				@ CNT
	ldr	r1, =ck_cnt
	movs	r2, #2				@ top middle
	movs	r3, #1
	bl	ck_label
	str	r0, [r8, #VW_CKCNT]
	ldr	r5, =CK_PASSOBJ
	movs	r6, #0
.Lcb_cnt:
	ldr	r0, [r5, r6, lsl #2]
	movs	r1, #1
	bl	fn_08023050			@ the vendor's counter hidden
	mov	r0, r7
	ldr	r1, =ck_none
	cmp	r6, #0
	ite	eq
	moveq	r2, #9				@ pass: centre
	movne	r2, #5				@ fail: bottom middle
	ite	eq
	moveq	r3, #0
	mvnne	r3, #0				@ -1
	bl	ck_label
	str	r0, [r5, r6, lsl #2]		@ every counter update lands here
	mov	r4, r0
	ldr	r1, =ck_green
	add	r1, r1, r6, lsl #2
	bl	ck_color
	ldr	r0, =V_PASS_COUNT
	ldr	r2, [r0, r6, lsl #2]
	ldr	r1, =ck_d3
	mov	r0, r4
	bl	fn_080228d0
	adds	r6, r6, #1
	cmp	r6, #2
	blo	.Lcb_cnt
	ldr	r0, =CK_STRIP			@ TOL text, right of its pill
	ldr	r0, [r0]
	ldr	r1, =ck_none
	movs	r2, #9
	movs	r3, #15
	bl	ck_label
	str	r0, [r8, #VW_CKTOL]
	movs	r1, #9
	movs	r2, #106
	movs	r3, #15
	bl	fn_08023170
	ldr	r0, =CK_NOMOBJ
	ldr	r0, [r0]
	bl	ck_chip
	movs	r1, #7				@ left middle, right of the NOM pill: it grows to the right
	movs	r2, #57
	movs	r3, #15
	bl	fn_08023170
	pop	{r4, r5, r6, r7, r8, lr}
	b.w	fn_0800f854

@ ck_chip - r0 = label: 2 px padding, radius 3 (its focus background a chip). Keeps r0.
	.thumb_func
	.type	ck_chip, %function
ck_chip:
	push	{r4, lr}
	mov	r4, r0
	movs	r1, #2
	movs	r2, #0
	bl	fn_0802662a
	mov	r0, r4
	movs	r1, #3
	movs	r2, #0
	bl	fn_08026680
	mov	r0, r4
	pop	{r4, pc}

@ ck_label - r0 = parent, r1 = text, r2 = align, r3 = y: a label of the 18 px font, recolour on,
@   at (align, 0, y) -> r0 = the label.
	.thumb_func
	.type	ck_label, %function
ck_label:
	push	{r3, r4, r5, r6, r7, lr}
	mov	r5, r1
	mov	r6, r2
	mov	r7, r3
	bl	fn_08021f5c
	mov	r4, r0
	ldr	r1, =d_0802ce5c
	movs	r2, #0
	bl	fn_080266ac
	mov	r0, r4
	mov	r1, r5
	bl	fn_0802285c
	mov	r0, r4
	mov	r1, r6
	movs	r2, #0
	mov	r3, r7
	bl	fn_08023170
	mov	r0, r4
	bl	ck_chip
	pop	{r3, r4, r5, r6, r7, pc}

@ ck_color - r0 = object, r1 = r, g, b bytes: its text colour. AAPCS.
	.thumb_func
	.type	ck_color, %function
ck_color:
	push	{r4, lr}
	mov	r4, r0
	ldrb	r0, [r1]
	ldrb	r2, [r1, #2]
	ldrb	r1, [r1, #1]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	pop	{r4, lr}
	b.w	fn_08026694

@ ck_key - screen 2, own_vw_key: r0 = code, r1 = mask -> r0 = 1 eaten (the event consumed), 0
@   passed on. AAPCS.
	.global	ck_key
	.thumb_func
	.type	ck_key, %function
ck_key:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	cmp	r0, #KEY_CODE_SHORT
	bne	.Lkk_no
	mov	r5, r1
	cmp	r5, #KEY_0080			@ RANGE: the next type
	bne	.Lkk_cur
	bl	ck_type_next
	b	.Lkk_yes
.Lkk_cur:
	ldrb	r6, [r4, #VW_CKB + 2]
	cbz	r6, .Lkk_noedit
	cmp	r5, #KEY_OK			@ edit: OK done
	bne	.Lkk_eud
	movs	r0, #0
	strb	r0, [r4, #VW_CKB + 2]
	bl	own_cmp_again			@ the part in the socket is judged by the new value
	b	.Lkk_paint
.Lkk_eud:
	cmp	r5, #KEY_UP
	beq	.Lkk_val
	cmp	r5, #KEY_0020
	bne	.Lkk_elr
.Lkk_val:
	cmp	r5, #KEY_UP
	ite	eq
	moveq	r0, #1
	mvnne	r0, #0
	ldrb	r1, [r4, #VW_CKB + 1]
	cbnz	r1, .Lkk_tol
	bl	ck_nom_step
	b	.Lkk_paint
.Lkk_tol:
	bl	ck_tol_step
	b	.Lkk_paint
.Lkk_elr:
	ldrb	r1, [r4, #VW_CKB + 1]		@ LEFT / RIGHT: the NOM cursor (every other key eaten in edit)
	cmp	r1, #0
	bne	.Lkk_yes
	ldrb	r0, [r4, #VW_CKB + 3]
	bl	ck_lr
	cmp	r0, #5
	it	hi
	movhi	r0, #5
	strb	r0, [r4, #VW_CKB + 3]
	b	.Lkk_paint
.Lkk_noedit:
	ldrb	r6, [r4, #VW_CKB]
	cbnz	r6, .Lkk_row1
	cmp	r5, #KEY_0020			@ the bar: DOWN does nothing, UP the NOM row
	beq	.Lkk_yes
	cmp	r5, #KEY_UP
	bne	.Lkk_no
	movs	r0, #1
	strb	r0, [r4, #VW_CKB]
	movs	r0, #0
	strb	r0, [r4, #VW_CKB + 1]
	ldr	r1, =V_DISP_A8
	ldr	r0, [r1]
	strb	r0, [r4, #VW_CKT + 1]		@ the bar cursor kept, its highlight off
	movs	r0, #4
	str	r0, [r1]
	b	.Lkk_bar
.Lkk_row1:
	cmp	r5, #KEY_UP
	beq	.Lkk_yes
	cmp	r5, #KEY_0020			@ DOWN: the bar again
	bne	.Lkk_r1lr
	movs	r0, #0
	strb	r0, [r4, #VW_CKB]
	ldrb	r0, [r4, #VW_CKT + 1]
	ldr	r1, =V_DISP_A8
	str	r0, [r1]
.Lkk_bar:
	bl	fn_0800da6c			@ the bar's highlight
	b	.Lkk_paint
.Lkk_r1lr:
	cmp	r5, #KEY_OK
	beq	.Lkk_ok
	ldrb	r0, [r4, #VW_CKB + 1]
	bl	ck_lr
	cmp	r0, #2
	it	hi
	movhi	r0, #2
	strb	r0, [r4, #VW_CKB + 1]
	cmp	r5, #KEY_0004
	beq	.Lkk_paint
	cmp	r5, #KEY_0010
	beq	.Lkk_paint
	b	.Lkk_no
.Lkk_ok:
	ldrb	r0, [r4, #VW_CKB + 1]
	cmp	r0, #2
	beq	.Lkk_clr
	bl	ck_nomj				@ NOM / TOL: edit, the cursor on NOM's point
	strb	r1, [r4, #VW_CKB + 3]
	strh	r2, [r4, #VW_CKN]
	strb	r0, [r4, #VW_CKN + 2]
	movs	r0, #1
	strb	r0, [r4, #VW_CKB + 2]
	b	.Lkk_paint
.Lkk_clr:
	movs	r0, #0				@ CNT: the counters cleared
	ldr	r1, =V_PASS_COUNT
	str	r0, [r1]
	str	r0, [r1, #4]
	ldr	r4, =CK_PASSOBJ
	movs	r5, #0
.Lkk_c0:
	ldr	r0, [r4, r5, lsl #2]
	ldr	r1, =ck_d3
	movs	r2, #0
	bl	fn_080228d0
	adds	r5, r5, #1
	cmp	r5, #2
	blo	.Lkk_c0
.Lkk_paint:
	bl	fn_0800f854			@ the screen's values (own_cmp_show: own_ck_paint)
.Lkk_yes:
	movs	r0, #1
	pop	{r4, r5, r6, pc}
.Lkk_no:
	movs	r0, #0
	pop	{r4, r5, r6, pc}

@ own_cmp_again (cmp.s own_cmp_judge has the latch, 0x200001D5) - nominal or tolerance edited (ck_key): the part in the socket is judged, signaled
@   and counted anew at the next stable reading; its old count is taken back, the LED goes idle. AAPCS.
	.thumb_func
	.type	own_cmp_again, %function
own_cmp_again:
	push	{r4, lr}
	ldr	r0, =0x200001D4
	ldrb	r1, [r0, #1]
	cbz	r1, .Lca_ret		@ no part judged
	movs	r2, #0
	strb	r2, [r0, #1]
	ldr	r0, =V_PASS_COUNT
	cmp	r1, #1
	it	ne
	ldrne	r0, =V_FAIL_COUNT
	ldr	r1, [r0]
	cbz	r1, 1f			@ (cleared meanwhile)
	subs	r1, r1, #1
	str	r1, [r0]
1:	movs	r0, #0
	bl	cmp_led
	pop	{r4, lr}
	b	cmp_counters
.Lca_ret:
	pop	{r4, pc}

@ ck_lr - r0 = value, r5 = mask: LEFT one less (not below 0), RIGHT one more; other masks as is.
	.thumb_func
	.type	ck_lr, %function
ck_lr:
	cmp	r5, #KEY_0004
	it	eq
	addeq	r0, r0, #1
	cmp	r5, #KEY_0010
	bne	.Llr_out
	cbz	r0, .Llr_out
	subs	r0, r0, #1
.Llr_out:
	bx	lr

@ ck_type_next - RANGE on screen 2: the next type; its Func (the vendor's Func key with the word one
@   below), its settings (vw_apply), its tolerance.
	.thumb_func
	.type	ck_type_next, %function
ck_type_next:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_PICK
	ldrb	r0, [r4, #VW_CKT]
	cmp	r0, #CK_NTYPES
	it	hs
	movhs	r0, #0
	adds	r0, r0, #1
	strb	r0, [r4, #VW_CKT]
	ldr	r5, =ck_types - CK_TSIZE
	movs	r1, #CK_TSIZE
	mla	r5, r0, r1, r5			@ r5 = the type
	ldr	r0, [r5, #IT_SIZE]
	subs	r0, r0, #1
	ldr	r1, =V_FUNC
	str	r0, [r1]
	ldr	r1, =V_KEY_CODE
	movs	r0, #KEY_0200
	strh	r0, [r1, #2]			@ the event becomes the Func key
	bl	fn_08009400
	mov	r0, r5
	bl	vw_apply
	ldr	r0, [r5, #IT_SIZE + 4]
	ldr	r1, =V_TOLERANCE
	str	r0, [r1]
	bl	fn_0800f854
	pop	{r4, r5, r6, pc}

@ ck_from_item - at the checker's build: in Func C with a part type in force on
@   the measure screen (vw_item: the RANGE item, or the health check's type; ck_imap), TYPE becomes
@   it, and its frequency, level and bias are applied when they no longer match (the health check
@   and C:ESR leave 100 kHz: an ELCO read wild there). A new TYPE also takes its tolerance. AAPCS.
	.thumb_func
	.type	ck_from_item, %function
ck_from_item:
	push	{r4, r5, r6, lr}
	ldr	r0, =V_FUNC
	ldr	r0, [r0]
	cmp	r0, #2
	bne	.Lfi_out
	bl	vw_item
	cbz	r0, .Lfi_out
	ldr	r0, [r0, #IT_NAME]
	adr	r1, ck_imap
.Lfi_find:
	ldr	r2, [r1], #8
	cbz	r2, .Lfi_out			@ not a C type of the checker
	cmp	r2, r0
	bne	.Lfi_find
	ldr	r6, [r1, #-4]			@ r6 = the type 1..4
	ldr	r4, =OWN_PICK
	ldr	r5, =ck_types - CK_TSIZE
	movs	r1, #CK_TSIZE
	mla	r5, r6, r1, r5			@ r5 = the type's entry
	ldrb	r0, [r4, #VW_CKT]
	strb	r6, [r4, #VW_CKT]
	cmp	r0, r6
	beq	.Lfi_set
	ldr	r0, [r5, #IT_SIZE + 4]		@ a new TYPE: its tolerance
	ldr	r1, =V_TOLERANCE
	str	r0, [r1]
.Lfi_set:
	mov	r0, r5
	bl	vw_same
	beq	.Lfi_out
.Lfi_apply:
	mov	r0, r5
	bl	vw_apply
.Lfi_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
ck_imap:	.word	vn_elco, 1, vn_tant, 2, vn_ceramic, 3, vn_x7r, 3, vn_c0g, 3
		.word	vn_film, 4, vn_pp, 4, vn_pet, 4, 0

@ ck_tname - own_vw_range on screen 2 -> r0 = the TYPE text: the type when its Func is the one in
@   force (MANUAL when frequency, level or bias no longer match it), else RES / IND by the Func,
@   "-" for C without a type.
	.thumb_func
	.type	ck_tname, %function
ck_tname:
	push	{r4, r5, r6, lr}
	ldr	r1, =V_FUNC
	ldr	r5, [r1]			@ r5 = Func
	ldr	r2, =OWN_PICK
	ldrb	r0, [r2, #VW_CKT]
	subs	r0, r0, #1
	cmp	r0, #CK_NTYPES
	bhs	.Ltn_func
	ldr	r2, =ck_types
	movs	r3, #CK_TSIZE
	mla	r4, r0, r3, r2
	ldr	r3, [r4, #IT_SIZE]
	cmp	r3, r5
	bne	.Ltn_func
	mov	r0, r4				@ frequency, level, bias still the type's: its name
	bl	vw_same
	ite	eq
	ldreq	r0, [r4, #IT_NAME]
	ldrne	r0, =vt_manual
	pop	{r4, r5, r6, pc}
.Ltn_func:
	ldr	r0, =vn_res
	cmp	r5, #1
	beq	.Ltn_out
	ldr	r0, =vn_ind
	cmp	r5, #3
	beq	.Ltn_out
	ldr	r0, =s_dash
.Ltn_out:
	pop	{r4, r5, r6, pc}

@ ck_nomj - the nominal (V_NOMINAL, clamped) in the checker's format: r0 = j, its decade in ck_p10
@   (10^(j - 6) <= v; 3..14), r1 = the integer digits (1..3; the point after them), r2 = the 4 digits
@   N (1000..9999), s0 = v at those 4 digits (N * 10^(j - 9)), r3 = &ck_p10. Changes r12, s1, s2.
	.thumb_func
	.type	ck_nomj, %function
ck_nomj:
	push	{r4, lr}
	ldr	r12, =OWN_PICK
	ldrb	r0, [r12, #VW_CKB + 2]
	cbz	r0, .Lnj_val
	ldrb	r0, [r12, #VW_CKB + 1]
	cbnz	r0, .Lnj_val
	ldr	r3, =ck_p10			@ NOM in edit: its digits and decade as they stand (N 0..9999)
	ldrh	r2, [r12, #VW_CKN]
	ldrb	r0, [r12, #VW_CKN + 2]
	sub	r1, r0, #3
	add	r1, r3, r1, lsl #2
	vldr	s1, [r1]
	b	.Lnj_ok
.Lnj_val:
	ldr	r0, =V_NOMINAL
	vldr	s0, [r0]
	bl	ck_clamp
	ldr	r3, =ck_p10
	movs	r0, #14
.Lnj_l:
	add	r1, r3, r0, lsl #2
	vldr	s1, [r1]
	vcmpe.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	bls	.Lnj_n
	subs	r0, r0, #1
	cmp	r0, #3
	bhi	.Lnj_l
.Lnj_n:
	sub	r1, r0, #3
	add	r1, r3, r1, lsl #2
	vldr	s1, [r1]			@ the 4th digit's place
	vdiv.f32	s2, s0, s1
	vcvtr.s32.f32	s2, s2
	vmov	r2, s2
	movw	r4, #9999
	cmp	r2, r4
	bls	.Lnj_ok
	adds	r0, r0, #1			@ rounded up to the next decade: 1000 there
	movw	r2, #1000
	cmp	r0, #14
	itt	hi
	movhi	r0, #14
	movwhi	r2, #9999
	sub	r1, r0, #3
	add	r1, r3, r1, lsl #2
	vldr	s1, [r1]
.Lnj_ok:
	vmov	s2, r2
	vcvt.f32.s32	s2, s2
	vmul.f32	s0, s2, s1
	subs	r1, r0, #3			@ integer digits: (j - 3) mod 3 + 1
	movs	r4, #3
	udiv	r12, r1, r4
	mls	r1, r12, r4, r1
	adds	r1, r1, #1
	pop	{r4, pc}

@ ck_nom_step - r0 = +1 / -1 at the cursor (slot 0..4 of d.ddd / dd.dd / ddd.d, 5 the unit), NOM in edit:
@   on the point (slot = integer digits) it one place right / left (x10 / /10; the cursor stays on it), on
@   the unit the next / previous one (x1000 / /1000), on a digit that digit up / down (0..9, no carry; the
@   first may be 0: the digits stay in place until OK). Nothing above 1e8; all digits 0: V_NOMINAL is kept.
	.thumb_func
	.type	ck_nom_step, %function
ck_nom_step:
	push	{r4, r5, r6, r7, lr}
	mov	r5, r0
	bl	ck_nomj				@ r0 = j, r1 = integer digits, r2 = N
	ldr	r7, =OWN_PICK
	ldrb	r6, [r7, #VW_CKB + 3]		@ r6 = slot
	cmp	r6, #5
	beq	.Lns_unit
	cmp	r6, r1
	bne	.Lns_dig
	add	r0, r0, r5
	mvn	r4, #0				@ r4 = -1: the cursor goes with the point
	b	.Lns_dec
.Lns_unit:
	movs	r4, #0
	add	r0, r0, r5
	add	r0, r0, r5, lsl #1
.Lns_dec:
	cmp	r0, #3
	blt	.Lns_out
	cmp	r0, #14
	bgt	.Lns_out
	b	.Lns_store
.Lns_dig:
	it	hi
	subhi	r6, r6, #1			@ r6 = digit 0..3
	movw	r12, #1000			@ r12 = its weight
	movs	r3, #10
.Lns_p:
	cbz	r6, .Lns_d
	udiv	r12, r12, r3
	subs	r6, r6, #1
	b	.Lns_p
.Lns_d:
	udiv	r4, r2, r12
	udiv	r6, r4, r3
	mls	r4, r6, r3, r4			@ r4 = the digit
	add	r4, r4, r5
	cmp	r4, #9
	bhi	.Lns_out			@ below 0 or above 9
	mla	r2, r12, r5, r2
	movs	r4, #0
.Lns_store:
	cmp	r0, #14
	bne	1f
	cmp	r2, #1000
	bhi	.Lns_out			@ above 1e8
1:	strh	r2, [r7, #VW_CKN]
	strb	r0, [r7, #VW_CKN + 2]
	bl	ck_nomj				@ s0 = the value
	cmp	r4, #0
	it	ne
	strbne	r1, [r7, #VW_CKB + 3]
	cbz	r2, .Lns_out
	bl	ck_clamp
	ldr	r0, =V_NOMINAL
	vstr	s0, [r0]
.Lns_out:
	pop	{r4, r5, r6, r7, pc}

@ ck_clamp - s0 into 1e-3 .. 1e8 (not finite or not above 0: 1e-3). Changes r12, s1.
	.thumb_func
	.type	ck_clamp, %function
ck_clamp:
	ldr	r12, =ck_p10 + 12
	vldr	s1, [r12]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bge	.Lcl_hi
	vmov.f32	s0, s1			@ below, or NaN
.Lcl_hi:
	vldr	s1, [r12, #44]
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s1
	bx	lr

@ ck_tol_step - r0 = +1 / -1: the tolerance to the next / previous of ck_tols.
	.thumb_func
	.type	ck_tol_step, %function
ck_tol_step:
	ldr	r3, =V_TOLERANCE
	vldr	s0, [r3]
	ldr	r1, =ck_tols
	ldr	r2, =ck_tols + 28
	ldr	r12, =0x38D1B717		@ 1e-4
	vmov	s2, r12
	cmp	r0, #0
	blt	.Lts_dn
.Lts_up:
	vldr	s1, [r1]
	vsub.f32	s3, s1, s2
	vcmpe.f32	s3, s0
	vmrs	APSR_nzcv, fpscr
	bgt	.Lts_set			@ the first above
	adds	r1, r1, #4
	cmp	r1, r2
	bls	.Lts_up
	bx	lr
.Lts_dn:
	vldr	s1, [r2]
	vadd.f32	s3, s1, s2
	vcmpe.f32	s3, s0
	vmrs	APSR_nzcv, fpscr
	blt	.Lts_set			@ the last below
	subs	r2, r2, #4
	cmp	r2, r1
	bhs	.Lts_dn
	bx	lr
.Lts_set:
	vstr	s1, [r3]
	bx	lr

@ own_ck_paint - own_cmp_show: NOM (4 digits d.ddd / dd.dd / ddd.d and the unit by quantity), TOL
@   and CNT, each by its state: normal (white, CNT muted), in focus (accent-blue background, dark
@   text), in edit (amber text, the cursor slot in brackets, then "▲▼"). AAPCS.
	.global	own_ck_paint
	.thumb_func
	.type	own_ck_paint, %function
own_ck_paint:
	push	{r4, r5, r6, r7, r8, lr}
	sub	sp, sp, #0x30			@ the text
	ldr	r8, =OWN_PICK
	ldrb	r7, [r8, #VW_CKB]		@ r7 = focus: 1 NOM, 2 TOL, 3 CNT, 0 none
	cbz	r7, .Lcp_f
	ldrb	r7, [r8, #VW_CKB + 1]
	adds	r7, r7, #1
.Lcp_f:
	mov	r5, sp
	ldr	r0, =V_CMP_TYPE
	ldr	r6, [r0]
	subs	r6, r6, #1			@ r6 = quantity 0 R, 1 C, 2 L
	cmp	r6, #2
	bhi	.Lcp_nend			@ none: empty, as the vendor
	bl	ck_nomj				@ r1 = integer digits, r2 = N
	mov	r4, r1
	movw	r12, #1000			@ r12 = the divisor for the next digit
	movs	r3, #0				@ r3 = slot
.Lcp_slot:
	cmp	r3, r4
	bne	.Lcp_digit
	movs	r0, #'.'
	b	.Lcp_put
.Lcp_digit:
	udiv	r0, r2, r12
	mls	r2, r0, r12, r2
	adds	r0, r0, #'0'
	movs	r1, #10
	udiv	r12, r12, r1
.Lcp_put:
	bl	ck_slot
	adds	r3, r3, #1
	cmp	r3, #5
	blo	.Lcp_slot
	push	{r0, r1}
	bl	ck_nomj				@ r0 = j: the unit (j - 3) / 3
	subs	r0, r0, #3
	movs	r1, #3
	udiv	r0, r0, r1
	ldr	r1, =ck_units
	add	r0, r0, r6, lsl #2
	ldr	r4, [r1, r0, lsl #2]
	pop	{r0, r1}
	movs	r6, #0				@ r6 = 1: the cursor on the unit, in brackets
	cmp	r7, #1
	bne	1f
	ldrb	r0, [r8, #VW_CKB + 2]
	cbz	r0, 1f
	ldrb	r0, [r8, #VW_CKB + 3]
	cmp	r0, #5
	bne	1f
	movs	r6, #1
	movs	r0, #'['
	strb	r0, [r5], #1
1:	bl	ck_copy
	cbz	r6, 2f
	movs	r0, #']'
	strb	r0, [r5], #1
2:	cmp	r7, #1
	bne	.Lcp_nend
	ldrb	r0, [r8, #VW_CKB + 2]
	cbz	r0, .Lcp_nend
	ldr	r4, =ck_ud
	bl	ck_copy
.Lcp_nend:
	movs	r0, #0
	strb	r0, [r5]
	ldr	r0, =CK_NOMOBJ
	ldr	r0, [r0]
	mov	r1, sp
	bl	fn_0802285c
	ldr	r0, =CK_NOMOBJ
	ldr	r0, [r0]
	movs	r1, #1
	bl	ck_state
	@ TOL
	ldr	r0, [r8, #VW_CKTOL]
	cmp	r0, #0
	beq	.Lcp_cnt
	mov	r5, sp
	ldr	r4, =ck_pm
	bl	ck_copy
	ldr	r0, =V_TOLERANCE
	vldr	s0, [r0]
	ldr	r0, =0x42C80000			@ 100
	vmov	s1, r0
	vmul.f32	s0, s0, s1
	vcvtr.u32.f32	s0, s0
	vmov	r4, s0				@ r4 = hundredths
	movs	r1, #100
	udiv	r6, r4, r1
	mls	r4, r6, r1, r4
	mov	r0, r5
	mov	r1, r6
	bl	vw_utoa
	mov	r5, r0
	cbz	r4, .Lcp_pct
	movs	r0, #'.'
	strb	r0, [r5], #1
	movs	r1, #10
	udiv	r2, r4, r1
	mls	r3, r2, r1, r4
	adds	r2, r2, #'0'
	strb	r2, [r5], #1
	cbz	r3, .Lcp_pct
	adds	r3, r3, #'0'
	strb	r3, [r5], #1
.Lcp_pct:
	movs	r0, #'%'
	strb	r0, [r5], #1
	cmp	r7, #2
	bne	.Lcp_tend
	ldrb	r0, [r8, #VW_CKB + 2]
	cbz	r0, .Lcp_tend
	ldr	r4, =ck_ud			@ in edit: the arrows
	bl	ck_copy
.Lcp_tend:
	movs	r0, #0
	strb	r0, [r5]
	ldr	r0, [r8, #VW_CKTOL]
	mov	r1, sp
	bl	fn_0802285c
	ldr	r0, [r8, #VW_CKTOL]
	movs	r1, #2
	bl	ck_state
.Lcp_cnt:
	ldr	r0, [r8, #VW_CKCNT]
	cbz	r0, .Lcp_out
	movs	r1, #3
	bl	ck_state
.Lcp_out:
	add	sp, sp, #0x30
	pop	{r4, r5, r6, r7, r8, pc}

@ ck_slot - r0 = the character of slot r3 (r7 focus, r8 OWN_PICK): written at r5, in brackets when
@   NOM is in edit and the cursor is on it. Keeps r0..r4, r12.
	.thumb_func
	.type	ck_slot, %function
ck_slot:
	push	{r1, r2, r3, lr}
	cmp	r7, #1
	bne	.Lsl_put
	ldrb	r1, [r8, #VW_CKB + 2]
	cbz	r1, .Lsl_put
	ldrb	r1, [r8, #VW_CKB + 3]
	cmp	r1, r3
	bne	.Lsl_put
	movs	r1, #'['
	strb	r1, [r5], #1
	strb	r0, [r5], #1
	movs	r1, #']'
	strb	r1, [r5], #1
	pop	{r1, r2, r3, pc}
.Lsl_put:
	strb	r0, [r5], #1
	pop	{r1, r2, r3, pc}

@ ck_state - r0 = label, r1 = its field (1 NOM, 2 TOL, 3 CNT; r7 = the focus, r8 OWN_PICK): the
@   background and text colour of its state. AAPCS.
	.thumb_func
	.type	ck_state, %function
ck_state:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	ldr	r5, =ck_white
	cmp	r1, #3
	it	eq
	ldreq	r5, =ck_muted
	movs	r6, #0				@ r6 = background opacity
	cmp	r1, r7
	bne	.Lst_set
	ldrb	r0, [r8, #VW_CKB + 2]
	cbz	r0, .Lst_focus
	ldr	r5, =ck_amber			@ in edit: amber
	b	.Lst_set
.Lst_focus:
	ldr	r5, =ck_dark			@ in focus: dark on blue
	movs	r6, #255
	ldr	r1, =ck_blue_c
	ldrb	r0, [r1]
	ldrb	r2, [r1, #2]
	ldrb	r1, [r1, #1]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_0802657a
.Lst_set:
	mov	r0, r4
	mov	r1, r6
	movs	r2, #0
	bl	fn_08026592			@ background opacity
	mov	r0, r4
	mov	r1, r5
	pop	{r4, r5, r6, lr}
	b	ck_color

@ ck_copy - r4 = text (NUL ended) copied to r5 on; r5 after it. Changes r0, r4.
	.thumb_func
	.type	ck_copy, %function
ck_copy:
	ldrb	r0, [r4], #1
	cbz	r0, .Lcc_out
	strb	r0, [r5], #1
	b	ck_copy
.Lcc_out:
	bx	lr

	.ltorg

	.section .rodata.own.check,"a",%progbits
	.p2align 2
ck_types:					@ item (view.s), Func, tolerance
	item	vn_elco, 120, CS, 0
	.word	2, 0x41A00000			@ C, 20 %
	item	vn_tant, 120, CS, 0
	.word	2, 0x41200000			@ C, 10 %
	item	vn_ceramic, 1000, CA, 0
	.word	2, 0x41200000			@ C, 10 %
	item	vn_film, 1000, CA, 0
	.word	2, 0x40A00000			@ C, 5 %
	item	vn_res, 1000, CA, 0
	.word	1, 0x3F800000			@ R, 1 %
	item	vn_ind, 1000, CA, 0
	.word	3, 0x41A00000			@ L, 20 %
ck_p10:		.word	0x358637BD, 0x37A7C5AC, 0x3951B717		@ 1e-6 .. 1e-4
		.word	0x3A83126F, 0x3C23D70A, 0x3DCCCCCD, 0x3F800000	@ 1e-3 .. 1
		.word	0x41200000, 0x42C80000, 0x447A0000, 0x461C4000	@ 10 .. 1e4
		.word	0x47C35000, 0x49742400, 0x4B189680, 0x4CBEBC20	@ 1e5 .. 1e8
ck_tols:	.word	0x3DCCCCCD, 0x3E800000, 0x3F000000, 0x3F800000	@ 0.1 0.25 0.5 1
		.word	0x40000000, 0x40A00000, 0x41200000, 0x41A00000	@ 2 5 10 20 %
ck_green:	.byte	0x4A, 0xDE, 0x80, 0			@ pass (cmp.s res_colors)
ck_red:		.byte	0xFF, 0x6B, 0x6B, 0			@ fail
ck_muted:	.byte	0x9D, 0xB3, 0xCC, 0
ck_blue_c:	.byte	0x5C, 0xB8, 0xFF, 0
ck_white:	.byte	0xEE, 0xF6, 0xFF, 0
ck_dark:	.byte	0x0A, 0x14, 0x24, 0
ck_amber:	.byte	0xF5, 0xB5, 0x44, 0			@ editing (fmt.s's marker colour)
ck_units:	.word	cu_mo, cu_o, cu_ko, cu_mgo		@ R
		.word	cu_pf, cu_nf, cu_uf, cu_mf		@ C
		.word	cu_nh, cu_uh, cu_mh, cu_h		@ L
cu_mo:		.asciz	"m\xce\xa9"
cu_o:		.asciz	"\xce\xa9"
cu_ko:		.asciz	"k\xce\xa9"
cu_mgo:		.asciz	"M\xce\xa9"
cu_pf:		.asciz	"pF"
cu_nf:		.asciz	"nF"
cu_uf:		.asciz	"uF"
cu_mf:		.asciz	"mF"
cu_nh:		.asciz	"nH"
cu_uh:		.asciz	"uH"
cu_mh:		.asciz	"mH"
cu_h:		.asciz	"H"
ck_cnt:		.asciz	"CNT"
ck_none:	.asciz	""
ck_d3:		.asciz	"%03d"
ck_pm:		.asciz	"\xc2\xb1"
ck_ud:		.asciz	"\xe2\x96\xb2\xe2\x96\xbc"
vn_res:		.asciz	"RES"
vn_ind:		.asciz	"IND"
s_dash:		.asciz	"-"

@ strings in the gaps of the vendor's code (link_units.ld)
	.section .rodata.own.viewE,"a",%progbits
vt_llim:	.asciz	"0.10 to 1.10 V"
vt_llimo:	.asciz	"0.10 to 0.35 V (offset on)"
	.section .rodata.own.viewF,"a",%progbits
vt_llimc:	.asciz	"0.10 to 0.20 V (capacitor)"
	.section .rodata.own.viewG,"a",%progbits
	.section .rodata.own.viewH,"a",%progbits
vt_wt1:		.asciz	"Health check for tantalums"
