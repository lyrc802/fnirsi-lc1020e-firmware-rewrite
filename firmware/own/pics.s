@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
@ pics.s - the pictures of our build, packed without loss (tools/redraw/pack_pics.py has the format), and the
@ row reader for them: see ~/projects/lc1020e/notes/pictures.md
@ Part of the FNIRSI LC1020E firmware rewrite, our build.
	.syntax	unified
	.arch	armv7e-m
	.thumb

	.equ	IO_DSC,		0x04		@ opened image: its descriptor (header, size, data); header bit 8
						@   (PK_FLAG) = packed (the opened image's own header word
						@   +0x14 has only format, width, height: gui_19.s)
	.equ	IO_PAL,		0x24		@   its tables: +0xC colors (u16), +0x10 alpha (u8) by index

	.section .text.own.pics,"ax",%progbits
@ ----------------------------------------------------------------------------
@ own_img_row - fn_080214b4 for a packed picture; any other goes there (gfx_14.s 0x0802182C, the
@   only call). r0 = opened image, r1 = x, r2 = row, r3 = pixels, [sp] = output (color low, high,
@   alpha per pixel) -> r0 = 1.
@ ----------------------------------------------------------------------------
	.global	own_img_row
	.thumb_func
	.type	own_img_row, %function
own_img_row:
	ldr	r12, [r0, #IO_DSC]
	ldr	r12, [r12]
	lsls	r12, r12, #22			@ bit 9 -> N: made of shapes
	bmi.w	own_draw_row			@   (eng_draw.c, the same parameters)
	lsls	r12, r12, #1			@ PK_FLAG -> N
	bpl.w	fn_080214b4
	push	{r4, r5, r6, r7, r8, r9, lr}
	ldr	r7, [sp, #28]			@ the output
	cmp	r3, #0
	ble	.Lpk_out
	ldr	r9, [r0, #IO_PAL]
	ldr	r8, [r9, #0x0C]
	ldr	r9, [r9, #0x10]
	ldr	r0, [r0, #IO_DSC]
	ldr	r5, [r0, #4]			@ size
	ldr	r4, [r0, #8]			@ data
	add	r5, r5, r4
	sub	r5, r5, r2, lsl #1
	ldrh	r5, [r5, #-2]
	add	r4, r4, r5			@ r4 = the row's runs
.Lpk_run:
	ldrb	r5, [r4], #1
	ands	r6, r5, #7			@ length, 0 = in the next byte
	it	eq
	ldrbeq	r6, [r4], #1
	subs	r1, r1, r6
	bpl	.Lpk_run			@ left of x
	negs	r6, r1				@ pixels of this run from x on
	movs	r1, #0
	cmp	r6, r3
	it	gt
	movgt	r6, r3
	subs	r3, r3, r6
	lsrs	r5, r5, #3
	ldrh	r0, [r8, r5, lsl #1]
	ldrb	r5, [r9, r5]
	lsr	r12, r0, #8
.Lpk_px:
	strb	r0, [r7], #1
	strb	r12, [r7], #1
	strb	r5, [r7], #1
	subs	r6, r6, #1
	bne	.Lpk_px
	cmp	r3, #0
	bne	.Lpk_run
.Lpk_out:
	movs	r0, #1
	pop	{r4, r5, r6, r7, r8, r9, pc}

	.section .rodata.own.pics,"a",%progbits
	.include "own/pics_data.inc"
