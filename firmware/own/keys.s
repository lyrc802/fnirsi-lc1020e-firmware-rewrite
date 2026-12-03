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
@   V_SBEEP 0 <-> 1 and draw the rows again (own_menu); RIGHT on items 0, 5, 6, 7 is turned into
@   OK (K_MASK := 8) first; anything else goes on to fn_08009974.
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

	.section .text.own.keys,"ax",%progbits

	.global	own_keys_key
	.thumb_func
	.type	own_keys_key, %function
own_keys_key:
	push	{r4, lr}
	ldr	r3, =V_BLOCK
	ldrh	r1, [r3, #K_EVENT]
	ldrh	r0, [r3, #K_MASK]
	ldr	r4, =OWN_KEYS
	ldr	r2, [r4, #KY_OBJ]
	cbnz	r2, .Lk_open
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
	cmp	r2, #8
	beq	.Lk_sbeep		@ Settle beep: RIGHT switches it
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
	cmp	r2, #8
	beq	.Lk_sbeep
	ldr	r2, [r3, #K_MENU]
	cmp	r2, #7
	bne	.Lk_vendor
	movs	r0, #0
	bl	ky_show
	pop	{r4, pc}
.Lk_sbeep:
	ldr	r2, [r3, #K_MENU]	@ Settle beep (item 8): OK / LEFT / RIGHT switch OFF <-> ON
	cmp	r2, #8
	bne	.Lk_vendor
	ldr	r1, =V_SBEEP
	ldr	r0, [r1]
	cmp	r0, #1
	ite	eq
	moveq	r0, #0
	movne	r0, #1
	str	r0, [r1]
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
	.thumb_func
	.type	ky_font, %function
ky_font:
	mov	r1, r2
	movs	r2, #0
	b.w	fn_080266ac

@ ky_label - r0 = parent, r1 = text, r2 = x, r3 = y: a label of the 18 px font at the top left
@   corner (x, y) -> r0 = the label.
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
	.word	k_level, s_level, s_none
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
s_hold:		.asciz	"hold on/off"
l_hold:		.asciz	"compare"
s_ok:		.asciz	"open / set"
l_ok:		.asciz	"settings"
s_updn:		.asciz	"value/menu"
s_lr:		.asciz	"field/page"
l_power:	.asciz	"power off"
