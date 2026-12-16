@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ lang.s - English only in our build: the settings menu without the language item.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Revision 2. The language word 0x2000115C (block 0xBE0) selects
@ row 0 (Chinese) or row 1 (English) of 17 pointer tables in RAM; save.s keeps it and the
@ first-start flag 0x20001140 (block 0xBC4) at 1 in RAM and in every copy it writes. In our
@ build row 0 of every table already equals row 1 in the initial RAM image (src/rodata_04.s
@ ram_image), so every reader gets an English text whatever the
@ language word holds. The Chinese strings, the Chinese glyphs of the fonts 0x0802ce5c /
@ 0x0802f0d8 and the Chinese speed icons are freed in our build (src/rodata_01..04.s,
@ .ifdef OWN; link_own.ld). Addresses of data below are V1.1 addresses, reached through their
@ labels (d_<address>).
@
@ own_menu - replaces fn_0800f294 (ui_44.s: a b.w at its entry, .ifdef OWN): the rows of the
@   settings screen (screen 3). r0 = create flag (non-zero: the five row objects are created),
@   r1 = step of the menu position (fn_08009974: +1 for key 0x20, -1 for key 2; 0 elsewhere).
@   The visible items are the vendor items 0, 2, 3, 4, 5, 6 (Sorting, Brightness, Volume, Off
@   Time, Calibration, System); position p = 0..5 names vendor item 0 for p = 0 and p + 1 else.
@   The menu item word 0x200011A8 keeps the vendor item number, so the dialog title
@   (fn_08009974), the key handler fn_0800f5e8, the dialog builder fn_0800e6c8 and the
@   sub-screens {0, 5, 6} read it unchanged.
@   As fn_0800f294: returns at once while the word 0x200011AC is 1; stores 0 to 0x200011B4 and
@   0x200011B8; the position moves by r1 and stops at 0 and 5 (the vendor stops the item at 0
@   and 6, no wrap). Item 1 (and any value below 0) reads as position 0.
@   Create (r0 != 0), i = 0..4: X = fn_0802122c(word 0x20000014) -> word 0x200058F0[i],
@   fn_08023170(X, 2, 0, 39 + 40 i); T = fn_08021f5c(X) -> 0x20005904[i], fn_08023170(T, 7,
@   15, 0), fn_080266ac(T, 0x0802f0d8, 0); P = fn_08023678(X) -> 0x20005918[i],
@   fn_08023170(P, 9, 60, 0), fn_080263a8(P, 180, 40), fn_08026592 / fn_08026680 /
@   fn_080265be / fn_0802662a (P, 0, 0), fn_08026380(P, 0).
@   Then for i = 0..4: fn_08023050(row i, 1) and fn_08023520(value object i) (all five rows
@   stay objects: fn_0800e6c8 calls fn_08023050 on each).
@   Rows (v1.02.1, owner 2026-12-03; item 12 Mains since v1.02.18, Circuit before; item 13 Cal. amplitude
@   since idea 2 step 7, owner 2026-12-16): page 1 (positions 0..4) = items 9 (Probes), 12 (Mains: 60 Hz /
@   50 Hz, ours), 5 (Cal. Kelvin clips), 10 (Cal. probes, ours), 13 (Cal. amplitude, ours: ampui.s);
@   page 2 (positions 5..9) = items 2 (Brightness), 3 (Volume), 4 (Off Time), 0 (Sorting), 8 (Settle
@   beep); page 3 (positions 10..12) = items 11 (Screen saver), 7 (Keys) and 6 (System, last)
@   (om_item / om_pos). A new menu with item 0
@   (the vendor's entry value) starts on Probes. After the calibration
@   dialog of item 10 (PC_RET) the menu shows item 10 again. Per row r with item n:
@   fn_080228d0(label r, word 0x20000054[9 language + n]; items 5, 9, 10: own_s_calk /
@   own_s_probes / own_s_calp),
@   fn_08023558(row r, 1), fn_08021c14(row r, picture 0x0804bbf8 when n is the menu item, else
@   0x0804a5bc), then the value of item n into value object r, as fn_0800f294 draws it:
@     0, 5, 6: Q = fn_0802122c(value r), fn_08023170(Q, 9, 0, 0), fn_08021c14(Q, 0x0804bd24);
@     2, 3: word 0x20001158 (brightness) / 0x20001160 (volume) divided by 10 (signed) pictures
@       0x0804bda4: Q = fn_0802122c(value r), fn_08023170(Q, 9, 9 j - 35, 0) for j = 0, 1, ..;
@     4: Q = fn_08021f5c(value r), fn_08023170(Q, 9, 0, 0), fn_080266ac(Q, 0x0802f0d8, 0),
@       fn_080228d0(Q, word 0x20000174[4 language + word 0x20001164 (off time)]).
@   No result; r0..r3, r12 and the flags changed. Stack: 40 bytes.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	MENU_ROWS,	0x200058F0	@ 5 row objects; +0x14 their labels, +0x28 their
	.equ	MENU_LABELS,	0x14		@ value objects (fn_0800f294: r6, r9, r8)
	.equ	MENU_VALUES,	0x28
	.equ	MENU_LAST,	12		@ last position (item 7 Keys, own/keys.s; items 8 Settle beep, 9 Probes, 10 Cal. probes, 11 Screen saver, 12 Mains, 13 Cal. amplitude, ours)
	.equ	MENU_PAGE2,	5		@ first position of page 2 (Brightness, Volume, Off Time, Sorting, Settle beep)
	.equ	MENU_PAGE3,	10		@ page 3: Screen saver, Keys, System
	.equ	MENU_ITEMS,	13		@ highest item number (Cal. amplitude)
	.equ	V_UI_WORDS,	0x2000000C	@ +8: word 0x20000014, parent of the rows
	.equ	T_MENU_TXT,	0x20000054	@ menu labels, 9 pointers per language
	.equ	T_OFF_TXT,	0x20000174	@ off time texts, 4 pointers per language
	@ offsets from V_BLOCK (0x2000057C), as fn_0800f294 reads them through r5
	.equ	B_BRIGHT,	0xBDC		@ 0x20001158
	.equ	B_LANGUAGE,	0xBE0		@ 0x2000115C
	.equ	B_VOLUME,	0xBE4		@ 0x20001160
	.equ	B_OFFTIME,	0xBE8		@ 0x20001164
	.equ	B_MENU,		0xC2C		@ 0x200011A8
	.equ	B_DIALOG,	0xC30		@ 0x200011AC
	.equ	B_SEL,		0xC38		@ 0x200011B4
	.equ	B_DIGIT,	0xC3C		@ 0x200011B8

	.section .text.own.lang,"ax",%progbits
	.p2align 2

	.global	own_menu
	.thumb_func
	.type	own_menu, %function
own_menu:
	push.w	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	sub	sp, #4			@ [sp]: picture object of a bar; 8-byte aligned calls
	ldr	r5, =V_BLOCK
	ldr.w	r2, [r5, #B_DIALOG]
	cmp	r2, #1
	beq	.Lom_out		@ a dialog is open
	movs	r2, #0
	str.w	r2, [r5, #B_SEL]
	str.w	r2, [r5, #B_DIGIT]
	ldr	r2, =OWN_PCF		@ back from the calibration of "Cal. probes": that row again
	ldr	r3, [r2, #PC_RET]
	cbz	r3, .Lom_new
	str.w	r3, [r5, #B_MENU]
	movs	r3, #0
	str	r3, [r2, #PC_RET]
.Lom_new:
	cbz	r0, .Lom_item		@ a new menu (fn_0800d6e4 sets item 0): Probes, the first row
	ldr.w	r3, [r5, #B_MENU]
	cbnz	r3, .Lom_item
	movs	r3, #9
	str.w	r3, [r5, #B_MENU]
.Lom_item:
	ldr.w	r7, [r5, #B_MENU]	@ r7 = position of the menu item (om_pos; any other -> 0)
	cmp	r7, #MENU_ITEMS
	it	hi
	movhi	r7, #0
	ldr	r2, =om_pos
	ldrb	r7, [r2, r7]
	adds	r7, r7, r1		@ + step
	cmp	r7, #MENU_LAST
	it	gt
	movgt	r7, #MENU_LAST
	cmp	r7, #0
	it	lt
	movlt	r7, #0
	ldr	r1, =om_item
	ldrb	r1, [r1, r7]		@ menu item of the position
	str.w	r1, [r5, #B_MENU]
	ldr	r6, =MENU_ROWS
	add	r9, r6, #MENU_LABELS
	add	r10, r6, #MENU_VALUES
	cmp	r0, #0
	beq	.Lom_hide
	bl	own_keys_reset		@ a new screen: no Keys panel (own/keys.s)
	ldr	r11, =V_UI_WORDS
	movs	r4, #0
.Lom_create:
	ldr.w	r0, [r11, #8]		@ word 0x20000014
	bl	fn_0802122c
	str.w	r0, [r6, r4, lsl #2]
	add.w	r2, r4, r4, lsl #2
	movs	r3, #0x27
	add.w	r3, r3, r2, lsl #3	@ y = 39 + 40 i
	sxth	r3, r3
	movs	r2, #0
	movs	r1, #2
	bl	fn_08023170
	ldr.w	r0, [r6, r4, lsl #2]
	bl	fn_08021f5c
	str.w	r0, [r9, r4, lsl #2]
	movs	r3, #0
	movs	r2, #0xf
	movs	r1, #7
	bl	fn_08023170
	ldr.w	r0, [r9, r4, lsl #2]
	movs	r2, #0
	ldr	r1, =d_0802f0d8
	bl	fn_080266ac
	ldr.w	r0, [r6, r4, lsl #2]
	bl	fn_08023678
	str.w	r0, [r10, r4, lsl #2]
	movs	r3, #0
	movs	r2, #0x3c
	movs	r1, #9
	bl	fn_08023170
	ldr.w	r0, [r10, r4, lsl #2]
	movs	r2, #0x28
	movs	r1, #0xb4
	bl	fn_080263a8
	movs	r2, #0
	mov	r1, r2
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_08026592
	movs	r2, #0
	mov	r1, r2
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_08026680
	movs	r2, #0
	mov	r1, r2
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_080265be
	movs	r2, #0
	mov	r1, r2
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_0802662a
	movs	r1, #0
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_08026380
	adds	r4, r4, #1
	cmp	r4, #5
	blt	.Lom_create
.Lom_hide:
	movs	r4, #0
.Lom_hide_row:
	ldr.w	r0, [r6, r4, lsl #2]
	movs	r1, #1
	bl	fn_08023050
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_08023520
	adds	r4, r4, #1
	cmp	r4, #5
	blt	.Lom_hide_row
	movs	r4, #0			@ r4 = row
.Lom_row:
	ldr	r8, =om_item		@ r8 = item of the row: page 1 rows 0..4 = positions 0..4,
	cmp	r7, #MENU_PAGE2		@ page 2 rows 0..4 = positions 5..9, page 3 rows 0..2 = positions 10..12
	it	ge
	addge	r8, r8, #MENU_PAGE2
	cmp	r7, #MENU_PAGE3
	it	ge
	addge	r8, r8, #MENU_PAGE2
	ldrb	r8, [r8, r4]
	ldr.w	r0, [r5, #B_LANGUAGE]
	add.w	r0, r0, r0, lsl #3	@ 9 language
	add	r0, r0, r8
	ldr	r1, =T_MENU_TXT
	ldr.w	r1, [r1, r0, lsl #2]
	cmp	r8, #9
	it	eq
	ldreq	r1, =own_s_probes	@ items 9, 10: not in the vendor's 9 per language
	cmp	r8, #10
	it	eq
	ldreq	r1, =own_s_calp
	cmp	r8, #5
	it	eq
	ldreq	r1, =own_s_calk		@ item 5: "Cal. Kelvin clips" (v1.02.1)
	cmp	r8, #11
	it	eq
	ldreq	r1, =own_s_saver	@ item 11: "Screen saver" (v1.02.3)
	cmp	r8, #12
	it	eq
	ldreq	r1, =own_s_mains	@ item 12: "Mains" (v1.02.18)
	cmp	r8, #13
	it	eq
	ldreq	r1, =own_s_calamp	@ item 13: "Cal. amplitude" (idea 2 step 7)
	ldr.w	r0, [r9, r4, lsl #2]
	bl	fn_080228d0
	ldr.w	r0, [r6, r4, lsl #2]
	movs	r1, #1
	bl	fn_08023558
	ldr.w	r0, [r5, #B_MENU]
	cmp	r0, r8
	ite	eq
	ldreq	r1, =d_0804bbf8		@ selected row
	ldrne	r1, =d_0804a5bc
	ldr.w	r0, [r6, r4, lsl #2]
	bl	fn_08021c14
	cmp	r8, #2
	beq	.Lom_bright
	cmp	r8, #3
	beq	.Lom_volume
	cmp	r8, #4
	beq	.Lom_offtime
	cmp	r8, #8
	beq	.Lom_sbeep
	cmp	r8, #11
	beq	.Lom_sbeep
	cmp	r8, #12
	beq	.Lom_mains
	cmp	r8, #9
	beq	.Lom_probes
	ldr.w	r0, [r10, r4, lsl #2]	@ items 0, 5, 6: the arrow picture
	bl	fn_0802122c
	mov	r8, r0
	movs	r3, #0
	mov	r2, r3
	movs	r1, #9
	bl	fn_08023170
	ldr	r1, =d_0804bd24
	mov	r0, r8
	bl	fn_08021c14
	b	.Lom_next
.Lom_bright:
	ldr.w	r1, [r5, #B_BRIGHT]
	b	.Lom_bars
.Lom_volume:
	ldr.w	r1, [r5, #B_VOLUME]
.Lom_bars:
	movs	r0, #10
	sdiv	r11, r1, r0		@ r11 = bars left
	mvn	r8, #0x22		@ r8 = x of the bar: -35, then +9
.Lom_bar:
	cmp	r11, #0
	ble	.Lom_next
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_0802122c
	str	r0, [sp]
	sxth	r2, r8
	movs	r3, #0
	movs	r1, #9
	bl	fn_08023170
	ldr	r1, =d_0804bda4
	ldr	r0, [sp]
	bl	fn_08021c14
	adds	r8, r8, #9
	subs	r11, r11, #1
	b	.Lom_bar
.Lom_sbeep:
	cmp	r8, #11
	beq	.Lom_saver
	ldr	r11, =own_s_on		@ Settle beep (bit 0): OFF / ON
	ldr	r1, =V_SBEEP
	ldr	r1, [r1]
	tst	r1, #1
	it	eq
	ldreq	r11, =own_s_off
	b	.Lom_text
.Lom_saver:
	bl	own_saver_lvl		@ Screen saver: OFF / 5min / 10min / 20min (keys.s)
	ldr	r1, =om_saver
	ldr	r11, [r1, r0, lsl #2]
	b	.Lom_text
.Lom_mains:
	ldr	r11, =own_s_60hz	@ Mains: 60 Hz / 50 Hz (V_SBEEP SB_MAINS50)
	ldr	r1, =V_SBEEP
	ldr	r1, [r1]
	tst	r1, #SB_MAINS50
	it	ne
	ldrne	r11, =own_s_50hz
	b	.Lom_text
.Lom_probes:
	ldr	r1, =V_PROBES		@ Probes: Pointy / Kelvin
	ldr	r1, [r1]
	cmp	r1, #1
	ite	eq
	ldreq	r11, =own_s_pointy
	ldrne	r11, =own_s_kelvin
	b	.Lom_text
.Lom_offtime:
	ldr.w	r1, [r5, #B_LANGUAGE]
	ldr.w	r0, [r5, #B_OFFTIME]
	ldr	r2, =T_OFF_TXT
	add.w	r1, r2, r1, lsl #4	@ 4 pointers per language
	ldr.w	r11, [r1, r0, lsl #2]
.Lom_text:
	ldr.w	r0, [r10, r4, lsl #2]
	bl	fn_08021f5c
	mov	r8, r0
	movs	r3, #0
	mov	r2, r3
	movs	r1, #9
	bl	fn_08023170
	movs	r2, #0
	ldr	r1, =d_0802f0d8
	mov	r0, r8
	bl	fn_080266ac
	mov	r1, r11
	mov	r0, r8
	bl	fn_080228d0
.Lom_next:
	adds	r4, r4, #1
	cmp	r7, #MENU_PAGE3
	ite	ge
	movge	r0, #MENU_LAST + 1 - MENU_PAGE3	@ page 3: three rows
	movlt	r0, #5			@ five rows on pages 1 and 2
	cmp	r4, r0
	blt	.Lom_row
.Lom_out:
	add	sp, #4
	pop.w	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

	.ltorg
@ the menu order (owner 2026-12-02: System stays last): position -> vendor item, item -> position
om_item:
	.byte	9, 12, 5, 10, 13, 2, 3, 4, 0, 8, 11, 7, 6	@ Probes, Mains, Cal. Kelvin clips, Cal. probes,
					@ Cal. amplitude | Brightness, Volume, Off Time, Sorting, Settle beep
					@ | Screen saver, Keys, System
om_pos:
	.byte	8, 0, 5, 6, 7, 2, 12, 11, 9, 0, 3, 10, 1, 4	@ items 0..13 (item 1, Language: position 0)
	.p2align 1

@ menu_pos - r0 = menu item (word 0x200011A8) -> r0 = its position in the settings menu (om_pos; an item
@   above 13 reads as 0, as own_menu). For the job's menu walk (ctl.s OP_PRESS on 0x200011A8, v1.02.20): the
@   item numbers are not in screen order (page 1 = items 9, 12, 5, ...). Changes r1.
	.global	menu_pos
	.thumb_func
	.type	menu_pos, %function
menu_pos:
	cmp	r0, #MENU_ITEMS
	it	hi
	movhi	r0, #0
	ldr	r1, =om_pos
	ldrb	r0, [r1, r0]
	bx	lr
	.ltorg
	.p2align 2
om_saver:
	.word	own_s_off, own_s_5min, own_s_10min, own_s_20min
