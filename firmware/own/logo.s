@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ logo.s - the start-up splash of our build: "Reactance" (owner, 2026-12-02; was "FU**NIRSI").
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly). See ~/projects/lc1020e/notes/redraw.md.
@
@ The vendor's start-up animation fn_0800ce54 (ui_41.s) draws straight to the panel (no GUI) and
@ ramps the backlight; own_logo, entered from its first instruction, does instead: the whole panel
@ the background colour (one full-panel window), the picture assets/own/splash.bin (lc1020e/tools/redraw/
@ gen_splash.py: the word, the sine wave, "FOR THE LC1020E", the footer) in its window, the
@ backlight ramp up to the brightness setting as the vendor's (0x0800CE6C..0x0800CE86), a wait of
@ SPLASH_MS, the GUI set-up fn_08021e98, then fn_080269f0 as the vendor's function ends.
@
@ splash.bin: +0 x0, y0, x1, y1 (halfwords, the window, inclusive), +8 the pixel count (word),
@   +12 16 colours RGB565 (colour 0 the background), +44 run-length data: per byte the high
@   nibble is the colour, the low nibble n gives a run of n + 1 pixels, or for n = 15 a run of
@   16 + the next byte; row by row, each row left to right (the panel's order in a window).
@
@ RAM: none (stack only). Flash: nothing here addresses the flash controller.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	LCD_DATA,	0x60020000	@ panel data port
	.equ	BRIGHT_OFF,	0xBDC		@ brightness word: V_BLOCK + 0xBDC (0x0800CE80)
	.equ	SPLASH_MS,	1500		@ fn_08011c68 count after the ramp

	.section .text.own.logo,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ own_logo - entered from the first instruction of fn_0800ce54 (ui_41.s, .ifdef OWN); the only
@   caller is the start-up (system_40.s), which needs r4..r11 kept (AAPCS). Ends as the vendor's
@   function: tail call of fn_080269f0.
@ ----------------------------------------------------------------------------
	.global	own_logo
	.thumb_func
	.type	own_logo, %function
own_logo:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =own_splash
	movs	r0, #0			@ the whole panel the background (colour 0)
	movs	r1, #0
	movw	r2, #319
	movs	r3, #239
	bl	fn_08009e30
	ldrh	r1, [r4, #12]
	ldr	r0, =LCD_DATA
	movw	r2, #(320 * 240) & 0xFFFF
	movt	r2, #(320 * 240) >> 16
.Lol_fill:
	strh	r1, [r0]
	subs	r2, r2, #1
	bne	.Lol_fill
	ldrh	r0, [r4, #0]		@ the picture's window, then RAMWR
	ldrh	r1, [r4, #2]
	ldrh	r2, [r4, #4]
	ldrh	r3, [r4, #6]
	bl	fn_08009e30
	ldr	r7, [r4, #8]		@ r7 = pixels left
	add	r5, r4, #12		@ r5 = colours
	add	r6, r4, #44		@ r6 = runs
	ldr	r0, =LCD_DATA
.Lol_run:
	cmp	r7, #0
	ble	.Lol_drawn
	ldrb	r1, [r6], #1
	and	r2, r1, #15		@ r2 = run length
	cmp	r2, #15
	ite	lo
	addlo	r2, r2, #1
	ldrbhs	r2, [r6], #1
	it	hs
	addhs	r2, r2, #16
	lsrs	r1, r1, #4
	ldrh	r1, [r5, r1, lsl #1]	@ its colour
	subs	r7, r7, r2
.Lol_px:
	strh	r1, [r0]
	subs	r2, r2, #1
	bne	.Lol_px
	b	.Lol_run
.Lol_drawn:
	movs	r5, #0			@ backlight ramp, as 0x0800CE6C..0x0800CE86
	ldr	r6, =V_BLOCK
	b	.Lol_ramp_test
.Lol_ramp:
	movs	r0, #2
	bl	fn_08011c68
	mov	r0, r5
	bl	fn_08009e60
	adds	r5, r5, #1
.Lol_ramp_test:
	ldr	r0, [r6, #BRIGHT_OFF]
	cmp	r0, r5
	bgt	.Lol_ramp
	movw	r0, #SPLASH_MS
	bl	fn_08011c68
	bl	fn_08021e98		@ the GUI set-up
	pop.w	{r4, r5, r6, r7, r8, lr}
	b.w	fn_080269f0

	.ltorg

	.section .rodata.own.logo,"a",%progbits
	.p2align 2
	.global	own_splash
own_splash:
	.incbin	"assets/own/splash.bin"
