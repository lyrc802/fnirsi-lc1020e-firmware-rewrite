@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ colors.s - the R of the second display row in the second row's colour.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ The vendor draws R in both rows with one image (0x0803d2fc). Our build colours the rows apart
@ (own/pal.inc: row 1 green, row 2 blue; src/rodata_02.s .ifdef OWN), so the R image keeps the
@ row-1 colour and the second row (fn_0800d294 case 0, literal 0x0800D3B0 in src/ui_41.s,
@ .ifdef OWN) draws this copy: the same header and pixel indices, the row-2 palette.

	.syntax unified
	.arch armv7e-m
	.thumb

	.include "own/pal.inc"

	.section .rodata.own.colors,"a",%progbits
	.p2align 2
own_r2_data:
	.incbin	"assets/own/pic/0803d2fc.bin"	@ redraw: our R (one colour for both rows)
	.p2align 2
	.global	own_r2_img
own_r2_img:
	.word	0x02803809		@ cf 9, 14 x 20 (as 0x0803d2fc)
	.word	204			@ size
	.word	own_r2_data

@ The selected setting field of the bottom bar (owner 2026-12-01: flat, not the gradient): the
@ vendor picture d_0803a114 (80 x 46, cf 10, 256-entry palette) with its blue gradient band
@ (rows 1..21 inside the border) one flat blue #1E6CD8, palette entry 34 (unused there);
@ assets/own/sel_field.bin is palette + pixels. Used by fn_0800da6c (ui_42.s 0x0800DB00).
	.p2align 2
own_sel_data:
	.incbin	"assets/own/pic/0803a114.bin"	@ redraw: our flat selected field
	.p2align 2
	.global	own_sel_img
own_sel_img:
	.word	0x05C14009		@ cf 9, 80 x 46 (d_0803a114's size; 16 colors, gen_pics.py TO4)
	.word	1904			@ size
	.word	own_sel_data
