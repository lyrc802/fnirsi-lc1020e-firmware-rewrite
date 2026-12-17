@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ keys.s - the Keys help pages of the settings menu (our build, "Reactance" redraw).
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly). See ~/projects/lc1020e/notes/redraw.md.
@
@ Settings page 2 has the item "Keys" after System (vendor item 7, own/lang.s). OK on it opens a
@ panel over the menu rows: per page six rows key | short press | long press (two pages, UP / DOWN
@ flip them), the title "Keys 1/2" / "Keys 2/2". OK or long OK closes it (the menu again).
@
@ own_keys_key - the settings screen's key handler (screen state 3): app_01.s calls it in place of
@   fn_08009974 (.ifdef OWN). With the panel open it takes every key event; closed, OK (event 1,
@   mask 8) on item 7 with no dialog opens it; OK / LEFT / RIGHT on item 8 (Settle beep) switch
@   V_SBEEP bit 0 (item 11, Screen saver: its timer, sv_step; item 12, Mains: LEFT / OK / RIGHT switch
@   60 Hz <-> 50 Hz, V_SBEEP SB_MAINS50, v1.02.18), on item 9 (Probes, v1.02.1) Kelvin <-> Pointy (save.s own_probes_swap: the
@   calibration sets change places, then a save), and draw the rows again (own_menu); RIGHT on items 0, 5, 6, 7 is turned into
@   OK (K_MASK := 8) first; OK / RIGHT on item 13 (Cal. amplitude) opens its screen (ampui.s au_open);
@   anything else goes on to fn_08009974.
@ own_saver - pwr_step (power.s) every pass, r0 = idle ms (no key, no USB answer): with Screen
@   saver timer in force (own_saver_lvl) and that long idle, a black cover over everything (top layer) with
@   "Reactance" moved to a new place every SV_MOVE_MS. Activity (or OFF) deletes it; the key that
@   woke it is eaten: V_KEY_CODE cleared every pass until no key is held (the next pass's key_step
@   would act on it).
@ own_keys_reset - forget the panel (own_menu calls it when it creates the rows: the screen was
@   built again, an old panel object is gone with the old screen).
@ RAM: OWN_KEYS +0 the panel object (0: closed), +4 the page 0 / 1.
@
@ The Sorting dialog (menu item 0; owner 2026-12-02: Norm / Tol gone, a stack of three rows): Warn
@   BAD / OK / BOTH, Beep OFF|ON, LED OFF|ON. own_sort_show draws it (ui_43.s mode 0 calls it in
@   place of the vendor's five tiles); own_keys_key takes its short keys: UP / DOWN the row (word
@   0x200011B4, 0..2), LEFT / RIGHT the value (own_warn_down / own_warn_up; the words 0x20001170 /
@   0x20001174 := 0 / 1), OK back to the menu. Long OK goes on to the vendor (closes it; view.s then
@   opens the compare screen). The vendor's edit flag byte 0x2000000C stays 0.

	.syntax	unified
	.cpu	cortex-m4
	.thumb

	.include "own/own.inc"

	.equ	KY_OBJ,		0
	.equ	KY_PAGE,	4
	.equ	KY_YES,		8		@ the reset dialog's YES label (own_rb_style)
	.equ	K_EVENT,	0xC16		@ from V_BLOCK: halfword event code (1 short, 0xFE long)
	.equ	K_MASK,		0xC18		@ halfword key mask
	.equ	K_MENU,		0xC2C		@ menu item (vendor numbering)
	.equ	K_DIALOG,	0xC30		@ 1: a dialog is open
	.equ	T_TITLE,	0x2000001C	@ word: the title label of the settings screen
	.equ	T_SCREEN,	0x20000014	@ word: the settings screen object
	.equ	FONT_S,		d_0802ce5c	@ 18 px
	.equ	ROW_Y0,		24		@ first row, in the panel
	.equ	ROW_DY,		30
	.equ	X_SHORT,	132
	.equ	X_LONG,		230
	.equ	K_SEL,		0xC38		@ the dialog's row (0x200011B4)
	.equ	K_FACT,		0xC44		@ 2: factory mode (0x200011C0)
	.equ	P_DIALOG,	0x20000018	@ word: the dialog parent object
	.equ	SO_H,		50		@ Sorting dialog rows
	.equ	SO_DY,		58
	.equ	SO_Y0,		8
	.equ	FONT_L,		d_0802f0d8	@ 22 px
	.equ	T_TYPES,	0x2000009C	@ calibration type names, 12 per language
	.equ	CS_MODE,	0x20005954	@ the calibration dialog's text objects (fn_0800e6c8 mode 5)
	.equ	CS_TYPE,	0x20005958
	.equ	CS_LIVE,	0x2000595C
	.equ	CS_STAT,	0x20005960

	.section .text.own.keys,"ax",%progbits

	.global	own_keys_key
	.thumb_func
	.type	own_keys_key, %function
own_keys_key:
	push	{r4, lr}
	ldr	r3, =V_BLOCK
	ldrh	r1, [r3, #K_EVENT]
	ldrh	r0, [r3, #K_MASK]
	ldr	r4, =OWN_PCF
	ldr	r2, [r4, #PC_OBJ]
	cmp	r2, #0
	bne	.Lk_pc			@ the Probes question is open: every key is ours
	ldr	r4, =OWN_KEYS
	ldr	r2, [r4, #KY_OBJ]
	cmp	r2, #0
	bne	.Lk_open
	cmp	r1, #1				@ closed: OK on "Keys" opens the panel
	bne	.Lk_vendor
	ldr	r2, [r3, #K_DIALOG]
	cbz	r2, .Lk_menu
	ldr	r2, [r3, #K_MENU]		@ the Sorting dialog: our keys
	cmp	r2, #0
	bne	.Lk_vendor
	pop	{r4, lr}
	b	so_key
.Lk_menu:
	cmp	r0, #4			@ RIGHT on Sorting, Calibration, System, Keys: as OK (owner
	bne	.Lk_left		@ 2026-12-02: their row shows a right triangle)
	ldr	r2, [r3, #K_MENU]
	cmp	r2, #10
	beq	.Lk_rok			@ Cal. probes: as OK
	cmp	r2, #13
	beq	.Lk_rok			@ Cal. amplitude: as OK
	cmp	r2, #8
	bhs	.Lk_sbeep		@ Settle beep, Probes: RIGHT switches them
	cmp	r2, #7
	beq	.Lk_rok
	cmp	r2, #0
	beq	.Lk_rok
	cmp	r2, #5
	blo	.Lk_vendor		@ Brightness, Volume, Off Time: the vendor's RIGHT
	cmp	r2, #6
	bhi	.Lk_vendor
.Lk_rok:
	movs	r0, #8
	strh	r0, [r3, #K_MASK]	@ the event becomes a short OK
.Lk_left:
	cmp	r0, #0x10
	beq	.Lk_sbeep
	cmp	r0, #8
	bne	.Lk_vendor
	ldr	r2, [r3, #K_MENU]
	cmp	r2, #5
	beq	.Lk_calk
	cmp	r2, #10
	beq	.Lk_calp
	cmp	r2, #13
	beq	.Lk_amp
	cmp	r2, #8
	bhs	.Lk_sbeep
	ldr	r2, [r3, #K_MENU]
	cmp	r2, #7
	bne	.Lk_vendor
	movs	r0, #0
	bl	ky_show
	pop	{r4, pc}
.Lk_sbeep:
	ldr	r2, [r3, #K_MENU]	@ Settle beep (item 8, bit 0): OK / LEFT / RIGHT switch OFF <-> ON;
	cmp	r2, #9			@ Screen saver (item 11): its timer
	beq	.Lk_probes
	cmp	r2, #12
	beq	.Lk_mains
	cmp	r2, #11
	bne	.Lk_sb8
	cmp	r0, #0x10		@ Screen saver: LEFT the timer down, OK / RIGHT up (sv_step)
	ite	eq
	moveq	r1, #-1
	movne	r1, #1
	bl	sv_step
	b	.Lk_rows
.Lk_mains:				@ Mains (item 12, v1.02.18): 60 Hz <-> 50 Hz (LEFT, RIGHT and OK all switch)
	ldr	r1, =V_SBEEP
	ldr	r2, [r1]
	eor	r2, r2, #SB_MAINS50
	str	r2, [r1]
	b	.Lk_rows
.Lk_sb8:
	movs	r0, #1
	cmp	r2, #8
	bne	.Lk_vendor
	ldr	r1, =V_SBEEP
	ldr	r2, [r1]
	eors	r2, r2, r0
	str	r2, [r1]
	b	.Lk_rows
.Lk_amp:
	bl	au_open			@ Cal. amplitude (item 13): its screen (ampui.s)
	pop	{r4, pc}
.Lk_probes:
	movs	r0, #1			@ Probes (item 9): ask first (YES selected)
	bl	pc_show
	pop	{r4, pc}
.Lk_calk:				@ Cal. Kelvin clips: the Kelvin set in use, Full; then the
	ldr	r0, =V_PROBES		@ vendor's OK opens item 5's dialog
	ldr	r0, [r0]
	cmp	r0, #1
	it	eq
	bleq	own_probes_swap
	movs	r0, #0
	movs	r1, #0
	b	.Lk_cal
.Lk_calp:				@ Cal. probes: the Pointy set in use, Quick, item 5's dialog
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	it	ne
	blne	own_probes_swap
	movs	r0, #1
	movs	r1, #10
	ldr	r3, =V_BLOCK
	movs	r2, #5
	str	r2, [r3, #K_MENU]
.Lk_cal:
	ldr	r2, =OWN_CAL
	str	r0, [r2, #CAO_QUICK]
	ldr	r2, =OWN_PCF
	str	r1, [r2, #PC_RET]
	b	.Lk_vendor
.Lk_pc:					@ the Probes question: r0 mask, r1 event
	cmp	r1, #0xFE
	beq	.Lpc_long
	cmp	r1, #1
	bne	.Lpc_eat
	cmp	r0, #4
	beq	.Lpc_flip
	cmp	r0, #0x10
	beq	.Lpc_flip
	cmp	r0, #8
	bne	.Lpc_eat
	ldr	r0, [r4, #PC_SEL]
	cmp	r0, #0
	beq	.Lpc_close		@ CANCEL
	bl	pc_close		@ YES: the other set in use (and saved)
	bl	own_probes_swap
	b	.Lk_rows
.Lpc_long:
	cmp	r0, #8			@ long OK: as CANCEL
	bne	.Lpc_eat
.Lpc_close:
	bl	pc_close
	b	.Lk_rows
.Lpc_flip:
	ldr	r0, [r4, #PC_SEL]
	eor	r0, r0, #1
	bl	pc_show
.Lpc_eat:
	pop	{r4, pc}
.Lk_rows:
	movs	r0, #0
	movs	r1, #0
	bl	own_menu		@ the rows again, its value with them
	pop	{r4, pc}
.Lk_open:
	cmp	r1, #1
	beq	.Lk_short
	cmp	r1, #0xFE
	bne	.Lk_eat
	cmp	r0, #8				@ long OK: back to the menu
	bne	.Lk_eat
	bl	ky_close
	pop	{r4, pc}
.Lk_short:
	cmp	r0, #8				@ OK: back to the menu
	bne	.Lk_flip
	bl	ky_close
	pop	{r4, pc}
.Lk_flip:
	cmp	r0, #2				@ UP / DOWN: the other page
	beq	.Lk_page
	cmp	r0, #0x20
	bne	.Lk_eat
.Lk_page:
	ldr	r0, [r4, #KY_PAGE]
	eor	r0, r0, #1
	bl	ky_show
.Lk_eat:
	pop	{r4, pc}
.Lk_vendor:
	pop	{r4, lr}
	b.w	fn_08009974

	.global	own_keys_reset
	.thumb_func
	.type	own_keys_reset, %function
own_keys_reset:
	ldr	r0, =OWN_KEYS
	movs	r1, #0
	str	r1, [r0, #KY_OBJ]
	ldr	r0, =OWN_PCF		@ and the Probes question (the screen was built again)
	str	r1, [r0, #PC_OBJ]
	bx	lr

@ ky_close - delete the panel, the title "SETTINGS" again.
	.thumb_func
	.type	ky_close, %function
ky_close:
	push	{r4, lr}
	ldr	r4, =OWN_KEYS
	ldr	r0, [r4, #KY_OBJ]
	movs	r1, #0
	str	r1, [r4, #KY_OBJ]
	cbz	r0, .Lc_title
	bl	fn_08023690			@ delete the object and its children
.Lc_title:
	pop	{r4, lr}
@ ky_title - the title "SETTINGS", "(FACT)" after it in factory mode (word 0x200011C0 = 2), as the
@   vendor's close (0x08009AA2).
	.thumb_func
	.type	ky_title, %function
ky_title:
	ldr	r0, =T_TITLE
	ldr	r0, [r0]
	ldr	r2, =own_s_settings
	ldr	r3, =V_BLOCK
	ldr	r3, [r3, #K_FACT]
	cmp	r3, #2
	ite	eq
	ldreq	r3, =so_fact
	ldrne	r3, =so_fact + 6		@ the empty string
	ldr	r1, =so_fmt
	b.w	fn_080228d0

@ so_key - r0 = key mask, a short press in the Sorting dialog (own_keys_key).
	.thumb_func
	.type	so_key, %function
so_key:
	push	{r4, lr}
	ldr	r4, =V_BLOCK
	ldr	r1, [r4, #K_SEL]
	cmp	r1, #2
	it	hi
	movhi	r1, #0
	cmp	r0, #8
	beq	.Lsk_close
	cmp	r0, #2
	bne	.Lsk_dn
	cbz	r1, .Lsk_draw
	subs	r1, r1, #1
	b	.Lsk_sel
.Lsk_dn:
	cmp	r0, #0x20
	bne	.Lsk_val
	cmp	r1, #2
	bhs	.Lsk_draw
	adds	r1, r1, #1
.Lsk_sel:
	str	r1, [r4, #K_SEL]
	b	.Lsk_draw
.Lsk_val:
	cmp	r0, #4
	beq	.Lsk_lr
	cmp	r0, #0x10
	bne	.Lsk_out
.Lsk_lr:
	cbnz	r1, .Lsk_onoff
	cmp	r0, #4
	bne	.Lsk_wdn
	bl	own_warn_up
	b	.Lsk_draw
.Lsk_wdn:
	bl	own_warn_down
	b	.Lsk_draw
.Lsk_onoff:
	ldr	r2, =V_WARN_SOUND - 4		@ row 1: 0x20001170, row 2: 0x20001174
	cmp	r0, #4
	ite	eq
	moveq	r3, #1
	movne	r3, #0
	str	r3, [r2, r1, lsl #2]
.Lsk_draw:
	pop	{r4, lr}
	b.w	fn_0800e6c8			@ the dialog again
.Lsk_close:
	movs	r0, #0				@ as the vendor's close: no dialog, the menu
	str	r0, [r4, #K_DIALOG]
	str	r0, [r4, #K_DIALOG + 4]
	ldr	r0, =P_DIALOG
	ldr	r0, [r0]
	bl	fn_08023520
	movs	r0, #0
	movs	r1, #0
	bl	fn_0800f294
	pop	{r4, lr}
	b	ky_title
.Lsk_out:
	pop	{r4, pc}

@ own_sort_show - the Sorting dialog: three rows 300 x SO_H in the dialog parent [0x20000018],
@   the selected one with a blue edge; icon, name, value (Warn text / the OFF|ON switch); a hint
@   line under them. Called by fn_0800e6c8 (mode 0) after it cleared the parent. AAPCS.
	.global	own_sort_show
	.thumb_func
	.type	own_sort_show, %function
own_sort_show:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r0, =P_DIALOG
	ldr	r8, [r0]
	ldr	r0, =V_BLOCK
	ldr	r7, [r0, #K_SEL]
	movs	r6, #0
.Lso_row:
	mov	r0, r8
	bl	fn_08023678
	mov	r4, r0
	movw	r1, #300
	movs	r2, #SO_H
	movs	r3, #0
	bl	fn_080263a8
	movs	r0, #SO_DY
	mul	r3, r6, r0
	adds	r3, r3, #SO_Y0
	mov	r0, r4
	movs	r1, #2				@ top middle
	movs	r2, #0
	bl	fn_08023170
	mov	r0, r4
	movs	r1, #0x12			@ the card colour
	movs	r2, #0x22
	movs	r3, #0x3A
	bl	ky_flat
	movs	r1, #8
	movs	r2, #0
	bl	fn_08026680			@ radius 8
	cmp	r6, r7
	ite	eq
	moveq	r1, #2
	movne	r1, #1
	mov	r0, r4
	movs	r2, #0
	bl	fn_080265be			@ border: 2 px selected, else 1 px
	ldr	r3, =so_edge			@ the edge colour, the accent blue when selected
	cmp	r6, r7
	it	eq
	addeq	r3, r3, #3
	ldrb	r0, [r3]
	ldrb	r1, [r3, #1]
	ldrb	r2, [r3, #2]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_0802659c
	mov	r0, r4				@ the icon
	bl	fn_0802122c
	mov	r5, r0
	ldr	r1, =so_icons
	ldr	r1, [r1, r6, lsl #2]
	bl	fn_08021c14
	mov	r0, r5
	movs	r1, #7				@ left middle
	movs	r2, #16
	movs	r3, #0
	bl	fn_08023170
	mov	r0, r4				@ the name
	ldr	r1, =so_names
	ldr	r1, [r1, r6, lsl #2]
	movs	r2, #0
	movs	r3, #0
	bl	ky_label
	movs	r1, #7
	movs	r2, #44
	movs	r3, #0
	bl	fn_08023170
	cbnz	r6, .Lso_switch
	mov	r0, r4				@ Warn: its text
	bl	fn_08021f5c
	mov	r5, r0
	movs	r1, #0
	ldr	r2, =FONT_S
	bl	ky_font
	bl	own_warn_text			@ r2 = the text (r0 kept)
	mov	r1, r2
	mov	r0, r5
	bl	fn_0802285c
	b	.Lso_value
.Lso_switch:
	mov	r0, r4				@ Beep / LED: the switch picture
	bl	fn_0802122c
	mov	r5, r0
	ldr	r0, =V_WARN_SOUND - 4
	ldr	r0, [r0, r6, lsl #2]
	cmp	r0, #0
	ite	eq
	ldreq	r1, =d_0804fa98			@ OFF
	ldrne	r1, =d_0804fce0			@ ON
	mov	r0, r5
	bl	fn_08021c14
.Lso_value:
	mov	r0, r5
	movs	r1, #8				@ right middle
	mvn	r2, #13				@ -14
	movs	r3, #0
	bl	fn_08023170
	adds	r6, r6, #1
	cmp	r6, #3
	blo	.Lso_row
	mov	r0, r8				@ the hint, muted, at the bottom
	ldr	r1, =so_hint
	movs	r2, #0
	movs	r3, #0
	bl	ky_label
	mov	r4, r0
	movs	r1, #5				@ bottom middle
	movs	r2, #0
	mvn	r3, #3				@ -4
	bl	fn_08023170
	mov	r0, r4
	pop	{r4, r5, r6, r7, r8, lr}
	b	ky_muted

@ own_sort_open - the Sorting dialog opened as by OK on its row (view.s own_vw_step, after HOLD on
@   the checker brought the settings screen): item 0, a short OK event through own_keys_key (the
@   vendor opens it), then the event cleared. AAPCS.
	.global	own_sort_open
	.thumb_func
	.type	own_sort_open, %function
own_sort_open:
	push	{r4, lr}
	ldr	r4, =V_BLOCK
	movs	r0, #0
	str	r0, [r4, #K_MENU]
	movs	r0, #1
	strh	r0, [r4, #K_EVENT]
	movs	r0, #8
	strh	r0, [r4, #K_MASK]
	bl	own_keys_key
	movs	r0, #0
	strh	r0, [r4, #K_EVENT]
	pop	{r4, pc}

@ ky_show - r0 = page 0 / 1: the panel built again with that page.
	.thumb_func
	.type	ky_show, %function
ky_show:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r5, r0
	ldr	r4, =OWN_KEYS
	str	r5, [r4, #KY_PAGE]
	ldr	r0, [r4, #KY_OBJ]
	movs	r1, #0
	str	r1, [r4, #KY_OBJ]
	cbz	r0, .Ls_new
	bl	fn_08023690
.Ls_new:
	ldr	r0, =T_TITLE			@ the title
	ldr	r0, [r0]
	ldr	r1, =ky_titles
	ldr	r1, [r1, r5, lsl #2]
	bl	fn_0802285c
	ldr	r0, =T_SCREEN			@ the panel: 320 x 205 below the title bar, navy
	ldr	r0, [r0]
	bl	fn_08023678
	mov	r6, r0
	str	r6, [r4, #KY_OBJ]
	movw	r1, #320
	movs	r2, #205
	movs	r3, #0
	bl	fn_080263a8
	mov	r0, r6
	movs	r1, #2				@ top middle
	movs	r2, #0
	movs	r3, #35
	bl	fn_08023170
	mov	r0, r6
	movs	r1, #0x0A
	movs	r2, #0x14
	movs	r3, #0x24
	bl	ky_flat
	ldr	r1, =ky_head			@ the column heads, muted
	movs	r2, #X_SHORT
	movs	r3, #2
	bl	ky_label
	bl	ky_muted
	mov	r0, r6
	ldr	r1, =ky_head + 6
	movs	r2, #X_LONG
	movs	r3, #2
	bl	ky_label
	bl	ky_muted
	ldr	r7, =ky_rows			@ r7 = the page's rows: 6 x (key, short, long)
	movs	r0, #72
	mla	r7, r5, r0, r7
	movs	r8, #0				@ r8 = row
.Ls_row:
	movs	r0, #ROW_DY
	mul	r5, r8, r0
	adds	r5, r5, #ROW_Y0			@ r5 = y of the row
	mov	r0, r6				@ the key tile: 126 x 26, edge colour, rounded
	bl	fn_08023678
	mov	r4, r0
	movs	r1, #126
	movs	r2, #26
	movs	r3, #0
	bl	fn_080263a8
	mov	r0, r4
	movs	r1, #1				@ top left
	movs	r2, #2
	mov	r3, r5
	bl	fn_08023170
	mov	r0, r4
	movs	r1, #0x21
	movs	r2, #0x38
	movs	r3, #0x5A
	bl	ky_flat
	mov	r0, r4
	movs	r1, #5
	movs	r2, #0
	bl	fn_08026680			@ radius 5
	mov	r0, r4
	bl	fn_08021f5c			@ its name, centred
	mov	r4, r0
	movs	r1, #0
	ldr	r2, =FONT_S
	bl	ky_font
	mov	r0, r4
	ldr	r1, [r7], #4
	bl	fn_0802285c
	mov	r0, r4
	movs	r1, #9
	movs	r2, #0
	movs	r3, #0
	bl	fn_08023170
	mov	r0, r6				@ short press
	ldr	r1, [r7], #4
	movs	r2, #X_SHORT
	adds	r3, r5, #4
	bl	ky_label
	mov	r0, r6				@ long press
	ldr	r1, [r7], #4
	movs	r2, #X_LONG
	adds	r3, r5, #4
	bl	ky_label
	add	r8, r8, #1
	cmp	r8, #6
	blo	.Ls_row
	pop	{r4, r5, r6, r7, r8, pc}

@ own_rb_yes - the reset dialog's YES label (r0, text r1): kept in OWN_KEYS + 8, then its text.
	.global	own_rb_yes
	.thumb_func
	.type	own_rb_yes, %function
own_rb_yes:
	ldr	r2, =OWN_KEYS
	str	r0, [r2, #KY_YES]
	b.w	fn_0802285c

@ own_rb_style - the reset dialog's last call: r0 = the CANCEL label, r1 = its text. Then both
@   buttons (each label's parent): the selected one (YES when word 0x200011B4 = 1, else CANCEL, as
@   the vendor's border choice) solid accent blue with dark text, the other the card colour with a
@   muted outline and white text (owner 2026-12-02: which one is selected was hard to tell).
	.global	own_rb_style
	.thumb_func
	.type	own_rb_style, %function
own_rb_style:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	bl	fn_0802285c
	ldr	r0, =OWN_KEYS
	ldr	r5, [r0, #KY_YES]		@ r5 = YES, r4 = CANCEL
	ldr	r0, =V_BLOCK
	ldr	r0, [r0, #K_SEL]
	cmp	r0, #1
	itt	eq
	moveq	r6, r5
	moveq	r5, r4
	it	ne
	movne	r6, r4				@ r6 = the selected label, r5 the other
	ldr	r4, =rb_sel
	mov	r0, r6
	bl	rb_paint
	ldr	r4, =rb_off
	mov	r0, r5
	pop	{r4, r5, r6, lr}
	ldr	r1, =rb_off
	b	rb_paint0

@ rb_paint - r0 = label, r4 = colours (fill, edge, text: 3 bytes each). rb_paint0: the same with r1.
	.thumb_func
	.type	rb_paint, %function
rb_paint:
	mov	r1, r4
rb_paint0:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r1
	ldr	r6, [r4, #4]			@ the button (the label's parent)
	ldrb	r0, [r5]
	ldrb	r1, [r5, #1]
	ldrb	r2, [r5, #2]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r6
	movs	r2, #0
	bl	fn_0802657a			@ fill
	ldrb	r0, [r5, #3]
	ldrb	r1, [r5, #4]
	ldrb	r2, [r5, #5]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r6
	movs	r2, #0
	bl	fn_0802659c			@ edge
	ldrb	r0, [r5, #6]
	ldrb	r1, [r5, #7]
	ldrb	r2, [r5, #8]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	pop	{r4, r5, r6, lr}
	b.w	fn_08026694			@ text

@ ky_flat - r0 = object, r1..r3 = r, g, b: background that colour, no border, radius 0, padding 0,
@   no scroll bar. Keeps r0.
	.global	ky_flat			@ also ampui.s
	.thumb_func
	.type	ky_flat, %function
ky_flat:
	push	{r4, lr}
	mov	r4, r0
	mov	r0, r1
	mov	r1, r2
	mov	r2, r3
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_0802657a
	mov	r0, r4
	movs	r1, #0
	movs	r2, #0
	bl	fn_080265be			@ border width 0
	mov	r0, r4
	movs	r1, #0
	movs	r2, #0
	bl	fn_08026680			@ radius 0
	mov	r0, r4
	movs	r1, #0
	movs	r2, #0
	bl	fn_0802662a			@ padding 0
	mov	r0, r4
	movs	r1, #0
	bl	fn_08026380
	mov	r0, r4
	pop	{r4, pc}

@ ky_font - r0 = label, r2 = font: set (fn_080266ac). r1 ignored.
	.global	ky_font			@ also ampui.s
	.thumb_func
	.type	ky_font, %function
ky_font:
	mov	r1, r2
	movs	r2, #0
	b.w	fn_080266ac

@ ky_label - r0 = parent, r1 = text, r2 = x, r3 = y: a label of the 18 px font at the top left
@   corner (x, y) -> r0 = the label.
	.global	ky_label			@ also ampui.s
	.thumb_func
	.type	ky_label, %function
ky_label:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r5, r1
	mov	r6, r2
	mov	r7, r3
	bl	fn_08021f5c
	mov	r4, r0
	ldr	r2, =FONT_S
	bl	ky_font
	mov	r0, r4
	mov	r1, r5
	bl	fn_0802285c
	mov	r0, r4
	movs	r1, #1
	mov	r2, r6
	mov	r3, r7
	bl	fn_08023170
	mov	r0, r4
	pop	{r4, r5, r6, r7, r8, pc}

@ ky_muted - r0 = label: its text colour the muted #9DB3CC.
	.global	ky_muted			@ also ampui.s
	.thumb_func
	.type	ky_muted, %function
ky_muted:
	push	{r4, lr}
	mov	r4, r0
	movs	r0, #0x9D
	movs	r1, #0xB3
	movs	r2, #0xCC
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	pop	{r4, lr}
	b.w	fn_08026694

	.ltorg


@ ----------------------------------------------------------------------------
@ The Probes question and the calibration screen (v1.02.1, owner 2026-12-03).
@ pc_show - r0 = button (0 CANCEL, 1 YES): the question "Use Kelvin clips?" / "Use pointy
@   probes?" (the other probes than V_PROBES) built again over the menu: panel 288 x 156 on the
@   settings screen, blue edge; "Make sure ... are attached."; CANCEL / YES, the chosen one blue.
@   own_keys_key gives it every key: LEFT / RIGHT the button, OK does it (YES: own_probes_swap),
@   long OK cancels. pc_close deletes it. AAPCS.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pc_show, %function
pc_show:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r5, r0
	ldr	r4, =OWN_PCF
	str	r5, [r4, #PC_SEL]
	bl	pc_close
	ldr	r0, =T_SCREEN
	ldr	r0, [r0]
	ldr	r1, =pc_panel
	bl	cs_box
	mov	r6, r0
	str	r6, [r4, #PC_OBJ]
	ldr	r7, =pc_kelvin			@ r7 = the texts of the probes asked about
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	it	ne
	ldrne	r7, =pc_pointy
	mov	r0, r6				@ the question
	ldr	r1, [r7]
	ldr	r2, =FONT_L
	movs	r3, #12
	bl	pc_line
	mov	r0, r6
	ldr	r1, [r7, #4]
	ldr	r2, =FONT_S
	movs	r3, #44
	bl	pc_line
	bl	ky_muted
	mov	r0, r6
	ldr	r1, =pc_att
	ldr	r2, =FONT_S
	movs	r3, #64
	bl	pc_line
	bl	ky_muted
	mov	r0, r6				@ CANCEL, YES
	ldr	r1, =pc_bno
	bl	cs_box
	ldr	r1, =own_s_cancel
	cmp	r5, #0
	ite	eq
	ldreq	r3, =cs_dark
	ldrne	r3, =cs_muted
	bl	pc_btext
	mov	r0, r6
	ldr	r1, =pc_byes
	bl	cs_box
	ldr	r1, =pc_yes
	cmp	r5, #0
	ite	ne
	ldrne	r3, =cs_dark
	ldreq	r3, =cs_muted
	bl	pc_btext
	ldr	r0, [r4, #PC_OBJ]		@ the chosen button blue: the box of the label
	pop	{r4, r5, r6, r7, r8, pc}

@ pc_btext - r0 = button box, r1 = text, r3 = text colour; the box blue when r3 is cs_dark
@   (chosen). pc_btext_f - the same with r2 = the font (ampui.s: the 18 px one). AAPCS.
	.thumb_func
	.type	pc_btext, %function
pc_btext:
	ldr	r2, =FONT_L
	.global	pc_btext_f			@ also ampui.s
	.thumb_func
	.type	pc_btext_f, %function
pc_btext_f:
	push	{r4, r5, r6, lr}
	mov	r4, r0
	mov	r5, r3
	bl	cs_text
	ldr	r0, =cs_dark
	cmp	r5, r0
	bne	.Lpb_ret
	mov	r0, r4
	movs	r1, #0x5C
	movs	r2, #0xB8
	movs	r3, #0xFF
	bl	ky_flat
	movs	r1, #6
	movs	r2, #0
	bl	fn_08026680			@ radius 6
.Lpb_ret:
	pop	{r4, r5, r6, pc}

@ pc_line - r0 = panel, r1 = text, r2 = font, r3 = y: a label centred at the top (x 0, y) -> r0.
	.global	pc_line			@ also ampui.s
	.thumb_func
	.type	pc_line, %function
pc_line:
	push	{r4, r5, r6, lr}
	mov	r6, r3
	mov	r5, r1
	mov	r4, r2
	bl	fn_08021f5c
	mov	r1, r4
	mov	r4, r0
	movs	r2, #0
	bl	fn_080266ac
	mov	r0, r4
	mov	r1, r5
	bl	fn_0802285c
	mov	r0, r4
	movs	r1, #2				@ top middle
	movs	r2, #0
	mov	r3, r6
	bl	fn_08023170
	mov	r0, r4
	pop	{r4, r5, r6, pc}

	.thumb_func
	.type	pc_close, %function
pc_close:
	ldr	r1, =OWN_PCF
	ldr	r0, [r1, #PC_OBJ]
	movs	r2, #0
	str	r2, [r1, #PC_OBJ]
	cmp	r0, #0
	it	eq
	bxeq	lr
	b.w	fn_08023690			@ delete it and its children

@ ----------------------------------------------------------------------------
@ own_cal_show - the calibration dialog (fn_0800e6c8 mode 5, ui_43.s 0x0800EF68, in place of the
@   vendor's red box) in the dialog parent [0x20000018], for the probes in use (V_PROBES):
@   a card with an orange edge, "Attach the Kelvin clips" / "Attach the pointy probes" + a tip; the step pill
@   (Short / Open: the vendor's type name, label in word 0x20005958); the mode chip (Full / Quick,
@   own_cal_mtitle, word 0x20005954); the hints for both steps; the live value (word
@   0x2000595C, F2); the status (word 0x20005960: cal.s own_cal_stxt); the progress bar (fill
@   object in PC_BAR, cal.s cal_bar); the key hint. The vendor and cal.s write those words'
@   texts as before; the vendor builds the dialog again after each of its keys. AAPCS.
@ ----------------------------------------------------------------------------
	.global	own_cal_show
	.thumb_func
	.type	own_cal_show, %function
own_cal_show:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r0, =P_DIALOG
	ldr	r8, [r0]
	ldr	r6, =cs_kelvin			@ r6 = attach, tip, short hint, open hint
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	it	eq
	ldreq	r6, =cs_probes
	mov	r0, r8				@ the card
	ldr	r1, =cs_card
	bl	cs_box
	mov	r4, r0
	ldr	r1, [r6]			@ "Attach ...", orange
	movs	r2, #10
	movs	r3, #2
	bl	ky_label
	mov	r5, r0
	ldr	r2, =FONT_L
	bl	ky_font
	mov	r0, r5
	ldr	r1, =cs_orange
	bl	cs_color
	mov	r0, r4
	ldr	r1, [r6, #4]
	movs	r2, #10
	movs	r3, #26
	bl	ky_label
	bl	ky_muted
	mov	r0, r8				@ the step: the vendor's type name, dark on blue
	ldr	r1, =cs_pill
	bl	cs_box
	ldr	r1, =V_LANGUAGE
	ldr	r1, [r1]
	ldr	r2, =V_CAL_TYPE
	ldr	r2, [r2]
	movs	r3, #12
	mla	r1, r1, r3, r2
	ldr	r2, =T_TYPES
	ldr	r1, [r2, r1, lsl #2]
	ldr	r2, =FONT_L
	ldr	r3, =cs_dark
	bl	cs_text
	ldr	r1, =CS_TYPE
	str	r0, [r1]
	mov	r0, r8				@ the mode chip
	ldr	r1, =cs_chip
	bl	cs_box
	mov	r4, r0
	bl	own_cal_mtitle			@ r1 = "Full" / "Quick"
	mov	r0, r4
	ldr	r2, =FONT_L
	movs	r3, #0
	bl	cs_text
	ldr	r1, =CS_MODE
	str	r0, [r1]
	mov	r0, r8				@ the hints
	ldr	r1, [r6, #8]
	movs	r2, #12
	movs	r3, #90
	bl	ky_label
	bl	ky_muted
	mov	r0, r8
	ldr	r1, [r6, #12]
	movs	r2, #12
	movs	r3, #108
	bl	ky_label
	bl	ky_muted
	mov	r0, r8				@ the live value
	ldr	r1, =cs_empty
	movs	r2, #12
	movs	r3, #134
	bl	ky_label
	mov	r4, r0
	ldr	r2, =FONT_L
	bl	ky_font
	ldr	r1, =CS_LIVE
	str	r4, [r1]
	mov	r0, r8				@ the status
	ldr	r1, =cs_empty
	movs	r2, #176
	movs	r3, #130
	bl	ky_label
	ldr	r1, =CS_STAT
	str	r0, [r1]
	mov	r0, r8				@ the progress bar
	ldr	r1, =cs_track
	bl	cs_box
	ldr	r1, =cs_fill
	bl	cs_box
	ldr	r1, =OWN_PCF
	str	r0, [r1, #PC_BAR]
	mov	r0, r8				@ the keys
	ldr	r1, =cs_keys
	movs	r2, #12
	movs	r3, #180
	bl	ky_label
	bl	ky_muted
	pop	{r4, r5, r6, r7, r8, lr}
	b.w	own_cal_stxt			@ the status text and the bar for the state now

	.equ	SV_OBJ,		0x0		@ OWN_SVR: the cover (0: none)
	.equ	SV_TXT,		0x4		@ its label
	.equ	SV_T,		0x8		@ tick of the last move
	.equ	SV_EAT,		0xC		@ 1: key events eaten until no key is held
	.equ	SV_MOVE_MS,	4000
@ Screen saver timer (owner 2026-12-03): V_SBEEP bits 1..2 = level 0 OFF, 1 5min, 2 10min, 3 20min.
@ A level is allowed only when it is shorter than Off Time (NO: every level).
@ sv_ok - r0 = level -> r0 = its ms when allowed, else 0 (level 0: 0). Uses r0..r2.
	.thumb_func
	.type	sv_ok, %function
sv_ok:
	ldr	r1, =sv_ms
	ldr	r0, [r1, r0, lsl #2]
	ldr	r1, =V_OFFTIME
	ldr	r1, [r1]
	subs	r1, r1, #1		@ 1..3 -> 0..2; 0 (NO) wraps above 2
	cmp	r1, #2
	it	hi
	bxhi	lr
	ldr	r2, =pwr_off_ms
	ldr	r1, [r2, r1, lsl #2]
	cmp	r0, r1
	it	hs
	movhs	r0, #0
	bx	lr

@ own_saver_lvl - r0 = the level in force: the stored one, 0 when Off Time does not allow it.
	.global	own_saver_lvl
	.thumb_func
	.type	own_saver_lvl, %function
own_saver_lvl:
	push	{r4, lr}
	ldr	r0, =V_SBEEP
	ldr	r0, [r0]
	ubfx	r4, r0, #1, #2
	mov	r0, r4
	bl	sv_ok
	cmp	r0, #0
	ite	ne
	movne	r0, r4
	moveq	r0, #0
	pop	{r4, pc}

@ sv_step - r1 = +1 / -1: the next allowed level that way (OFF always allowed), stored.
	.thumb_func
	.type	sv_step, %function
sv_step:
	push	{r4, r5, r6, lr}
	mov	r5, r1
	bl	own_saver_lvl
	mov	r4, r0
.Lst_next:
	add	r4, r4, r5
	and	r4, r4, #3
	cbz	r4, .Lst_set
	mov	r0, r4
	bl	sv_ok
	cmp	r0, #0
	beq	.Lst_next
.Lst_set:
	ldr	r1, =V_SBEEP
	ldr	r0, [r1]
	bfi	r0, r4, #1, #2
	str	r0, [r1]
	pop	{r4, r5, r6, pc}

	.global	own_saver
	.thumb_func
	.type	own_saver, %function
own_saver:
	push	{r4, r5, r6, lr}
	ldr	r5, =OWN_SVR
	ldr	r4, [r5, #SV_OBJ]
	mov	r6, r0
	bl	own_saver_lvl
	bl	sv_ok			@ r0 = the timer in ms, 0 off
	cmp	r0, #0
	beq	.Lsv_off
	cmp	r6, r0
	blo	.Lsv_off
	cbnz	r4, .Lsv_due
	bl	fn_0801dccc		@ the top layer of the display: over every screen and popup
	bl	fn_0801dd38
	ldr	r1, =sv_box
	bl	cs_box
	str	r0, [r5, #SV_OBJ]
	ldr	r1, =sv_name
	ldr	r2, =FONT_L
	ldr	r3, =cs_muted
	bl	cs_text
	str	r0, [r5, #SV_TXT]
	b	.Lsv_move
.Lsv_due:
	ldr	r0, [r5, #SV_T]
	bl	since
	cmp	r0, #SV_MOVE_MS
	blo	.Lsv_eat
.Lsv_move:
	bl	now
	str	r0, [r5, #SV_T]
	movw	r1, #0x8C35		@ scramble the tick: x from the low bits, y from the high
	mul	r4, r0, r1
	movs	r6, #181		@ x -90..90 (label about 110 px wide)
	ubfx	r0, r4, #4, #12
	udiv	r1, r0, r6
	mls	r2, r1, r6, r0
	subs	r2, #90
	movs	r6, #201		@ y -100..100
	ubfx	r0, r4, #16, #12
	udiv	r1, r0, r6
	mls	r3, r1, r6, r0
	subs	r3, #100
	ldr	r0, [r5, #SV_TXT]
	movs	r1, #9			@ from the centre
	bl	fn_08023170
	b	.Lsv_eat
.Lsv_off:
	cbz	r4, .Lsv_eat
	movs	r0, #0
	str	r0, [r5, #SV_OBJ]
	movs	r0, #1
	str	r0, [r5, #SV_EAT]
	mov	r0, r4
	bl	fn_08023690		@ the cover and its label
.Lsv_eat:
	ldr	r0, [r5, #SV_EAT]
	cbz	r0, .Lsv_ret
	movs	r0, #0
	ldr	r1, =V_KEY_CODE
	strh	r0, [r1]
	ldr	r1, =V_KEYS_DOWN
	ldrh	r1, [r1]
	cbnz	r1, .Lsv_ret
	str	r0, [r5, #SV_EAT]
.Lsv_ret:
	pop	{r4, r5, r6, pc}

	.ltorg

@ cs_box - r0 = parent, r1 = spec (w, h, x, y: halfwords; fill r g b, edge r g b, radius,
@   border: bytes): a box at the top left corner (x, y) of the parent -> r0. AAPCS.
	.global	cs_box			@ also ampui.s
	.thumb_func
	.type	cs_box, %function
cs_box:
	push	{r4, r5, r6, lr}
	mov	r5, r1
	bl	fn_08023678
	mov	r4, r0
	ldrh	r1, [r5, #0]
	ldrh	r2, [r5, #2]
	movs	r3, #0
	bl	fn_080263a8
	mov	r0, r4
	movs	r1, #1				@ top left
	ldrsh	r2, [r5, #4]
	ldrsh	r3, [r5, #6]
	bl	fn_08023170
	mov	r0, r4
	ldrb	r1, [r5, #8]
	ldrb	r2, [r5, #9]
	ldrb	r3, [r5, #10]
	bl	ky_flat
	ldrb	r0, [r5, #11]
	ldrb	r1, [r5, #12]
	ldrb	r2, [r5, #13]
	bl	rgb_to_565_0801d792
	uxth	r1, r0
	mov	r0, r4
	movs	r2, #0
	bl	fn_0802659c			@ edge colour
	mov	r0, r4
	ldrb	r1, [r5, #14]
	movs	r2, #0
	bl	fn_08026680			@ radius
	mov	r0, r4
	ldrb	r1, [r5, #15]
	movs	r2, #0
	bl	fn_080265be			@ border width
	mov	r0, r4
	pop	{r4, r5, r6, pc}

@ cs_text - r0 = box, r1 = text, r2 = font, r3 = text colour (r g b bytes) or 0: a label centred
@   in the box -> r0. AAPCS.
	.global	cs_text			@ also ampui.s
	.thumb_func
	.type	cs_text, %function
cs_text:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r5, r1
	mov	r6, r2
	mov	r7, r3
	bl	fn_08021f5c
	mov	r4, r0
	mov	r1, r6
	movs	r2, #0
	bl	fn_080266ac
	mov	r0, r4
	mov	r1, r5
	bl	fn_0802285c
	mov	r0, r4
	movs	r1, #9
	movs	r2, #0
	movs	r3, #0
	bl	fn_08023170
	mov	r0, r4
	cbz	r7, .Lct_ret
	mov	r1, r7
	bl	cs_color
.Lct_ret:
	mov	r0, r4
	pop	{r4, r5, r6, r7, r8, pc}

@ cs_color - r0 = label, r1 = r g b bytes: its text colour. AAPCS.
	.global	cs_color			@ also ampui.s
	.thumb_func
	.type	cs_color, %function
cs_color:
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

	.ltorg

	.section .rodata.own.keys,"a",%progbits
	.p2align 2
ky_titles:	.word	ky_t1, ky_t2
so_icons:	.word	d_0804cc40, d_0804cb74, d_0804da5c	@ bell, speaker, LED
so_names:	.word	so_warn, so_beep, so_led
so_warn:	.asciz	"Warn"
so_beep:	.asciz	"Beep"
so_led:		.asciz	"LED"
so_hint:	.asciz	"\xe2\x97\x80 \xe2\x96\xb6 set   OK back   long OK compare"
so_fmt:		.asciz	"%s%s"
so_edge:	.byte	0x21, 0x38, 0x5A, 0x5C, 0xB8, 0xFF
rb_sel:		.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 0x0A, 0x14, 0x24	@ fill, edge, text
rb_off:		.byte	0x12, 0x22, 0x3A, 0x9D, 0xB3, 0xCC, 0xEE, 0xF6, 0xFF
so_fact:	.asciz	"(FACT)"
		.p2align 2
@ 2 pages x 6 rows x (key, short press, long press); owner's boards Keys1 / Keys2, shortened to fit
ky_rows:
	.word	k_auto, s_part, s_none
	.word	k_sec, s_mode, s_none
	.word	k_freq, s_freq, l_freq
	.word	k_level, s_level, s_none		@ (long LEVEL: nothing since v1.02.17)
	.word	k_offset, s_bias, l_bias
	.word	k_range, s_range, l_range
	.word	k_speed, s_speed, l_speed
	.word	k_hold, s_hold, l_hold
	.word	k_ok, s_ok, l_ok
	.word	k_updn, s_updn, s_none
	.word	k_lr, s_lr, s_none
	.word	k_power, s_none, l_power
ky_t1:		.asciz	"Keys 1/2"
ky_t2:		.asciz	"Keys 2/2"
ky_head:	.asciz	"SHORT"
		.asciz	"LONG"
k_auto:		.asciz	"AUTO/R/C/L/Z"
k_sec:		.asciz	"X/D/Q/\xce\xb8/ESR"
k_freq:		.asciz	"FREQ"
k_level:	.asciz	"LEVEL"
k_offset:	.asciz	"OFFSET"
k_range:	.asciz	"RANGE"
k_speed:	.asciz	"SPEED"
k_hold:		.asciz	"HOLD"
k_ok:		.asciz	"OK"
k_updn:		.asciz	"\xe2\x96\xb2 \xe2\x96\xbc"
k_lr:		.asciz	"\xe2\x97\x80 \xe2\x96\xb6"
k_power:	.asciz	"\xe2\x8f\xbb"
s_none:		.asciz	"-"
s_part:		.asciz	"next part"
s_mode:		.asciz	"next mode"
s_freq:		.asciz	"next freq"
l_freq:		.asciz	"custom f."
s_level:	.asciz	"next level"
s_bias:		.asciz	"next bias"
l_bias:		.asciz	"clear CNT"
s_range:	.asciz	"part type"
l_range:	.asciz	"health set"
s_speed:	.asciz	"next speed"
l_speed:	.asciz	"ser / par"
s_hold:		.asciz	"hold/sort"
l_hold:		.asciz	"Checker"
s_ok:		.asciz	"open / set"
l_ok:		.asciz	"settings"
s_updn:		.asciz	"value/menu"
s_lr:		.asciz	"field/page"
l_power:	.asciz	"power off"

@ the Probes question and the calibration screen (v1.02.1)
	.p2align 2
pc_kelvin:	.word	pc_qk, pc_mk
pc_pointy:	.word	pc_qp, pc_mp
cs_kelvin:	.word	cs_ak, cs_tk, cs_sk, cs_ok
cs_probes:	.word	cs_ap, cs_tp, cs_sp, cs_op
@ boxes: w, h, x, y; fill; edge; radius, border
sv_ms:		.word	0, 300000, 600000, 1200000	@ the timer levels, ms
sv_box:		.hword	320, 240, 0, 0
		.byte	0, 0, 0, 0, 0, 0, 0, 0
pc_panel:	.hword	288, 156, 16, 42
		.byte	0x10, 0x20, 0x39, 0x5C, 0xB8, 0xFF, 10, 2
pc_bno:		.hword	114, 32, 22, 112
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
pc_byes:	.hword	114, 32, 152, 112
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 6, 1
cs_card:	.hword	308, 48, 6, 2
		.byte	0x12, 0x22, 0x3A, 0xFF, 0x9F, 0x1C, 8, 2
cs_pill:	.hword	150, 30, 10, 56
		.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 15, 0
cs_chip:	.hword	140, 30, 170, 56
		.byte	0x12, 0x22, 0x3A, 0x5A, 0x69, 0x7B, 15, 1
cs_track:	.hword	296, 6, 12, 170
		.byte	0x21, 0x38, 0x5A, 0x21, 0x38, 0x5A, 3, 0
cs_fill:	.hword	1, 6, 0, 0
		.byte	0x5C, 0xB8, 0xFF, 0x5C, 0xB8, 0xFF, 3, 0
	.global	cs_dark		@ also ampui.s
cs_dark:	.byte	0x0A, 0x14, 0x24
	.global	cs_orange		@ also ampui.s
cs_orange:	.byte	0xFF, 0x9F, 0x1C
	.global	cs_muted		@ also ampui.s
cs_muted:	.byte	0x9D, 0xB3, 0xCC
sv_name:	.asciz	"Reactance"
pc_qk:		.asciz	"Use Kelvin clips?"
pc_qp:		.asciz	"Use pointy probes?"
pc_mk:		.asciz	"Make sure the Kelvin clips"
pc_mp:		.asciz	"Make sure the pointy probes"
pc_att:		.asciz	"are attached."
pc_yes:		.asciz	"YES"
	.global	cs_empty		@ also ampui.s
cs_empty:	.asciz	""
cs_ak:		.asciz	"Attach the Kelvin clips"
cs_ap:		.asciz	"Attach the pointy probes"
cs_tk:		.asciz	"Lay them out as you measure."
cs_tp:		.asciz	"Hold them as you measure."
cs_sk:		.asciz	"Short: both clips on a thick bare wire"
cs_sp:		.asciz	"Short: both tips pressed on bare wire"
cs_ok:		.asciz	"Open: clips apart, touching nothing"
cs_op:		.asciz	"Open: tips apart, touching nothing"
cs_keys:	.asciz	"OK start  \xe2\x97\x80\xe2\x96\xb6 short/open  \xe2\x96\xb2\xe2\x96\xbc mode"
