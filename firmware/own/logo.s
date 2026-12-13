@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ logo.s - start-up without a splash (v1.02.12, owner 2026-12-13: the meter starts on the measuring
@ screen; the version is only in Settings -> System, rodata_03.s "Version:").
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly). See ~/projects/lc1020e/notes/redraw.md.
@
@ The vendor's start-up animation fn_0800ce54 (ui_41.s) draws straight to the panel (no GUI) and
@ ramps the backlight; own_logo, entered from its first instruction, does instead: the whole panel
@ black (one full-panel window, so no leftover panel RAM shows), the backlight straight to the
@ brightness setting (fn_08009e60), the GUI set-up fn_08021e98, then fn_080269f0 as the vendor's
@ function ends. No picture, no wait.
@
@ RAM: none (stack only). Flash: nothing here addresses the flash controller.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	LCD_DATA,	0x60020000	@ panel data port
	.equ	BRIGHT_OFF,	0xBDC		@ brightness word: V_BLOCK + 0xBDC (0x0800CE80)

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
	push	{r4, lr}
	movs	r0, #0			@ the whole panel black
	movs	r1, #0
	movw	r2, #319
	movs	r3, #239
	bl	fn_08009e30
	ldr	r0, =LCD_DATA
	movs	r1, #0
	movw	r2, #(320 * 240) & 0xFFFF
	movt	r2, #(320 * 240) >> 16
.Lol_fill:
	strh	r1, [r0]
	subs	r2, r2, #1
	bne	.Lol_fill
	ldr	r0, =V_BLOCK		@ backlight to the brightness setting
	ldr	r0, [r0, #BRIGHT_OFF]
	bl	fn_08009e60
	bl	fn_08021e98		@ the GUI set-up
	pop.w	{r4, lr}
	b.w	fn_080269f0

	.ltorg
