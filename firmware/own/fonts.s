@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ fonts.s - our fonts for the vendor font records F1 / F2 / F3 (2 bpp): glyph bitmaps, glyph
@ entries, code list, one sparse range record. Part of the FNIRSI LC1020E firmware rewrite, our
@ build. Drawn from Chakra Petch and Share Tech Mono (SIL Open Font License 1.1) by
@ lc1020e/tools/redraw/gen_fonts.py; see notes/redraw.md.
	.section .rodata.own.fonts,"a",%progbits
	.p2align	2
	.global	own_f1_range
	.global	own_f1_glyphs
	.global	own_f1_codes
own_f1_range:			@ first code, span, first glyph id, code list, -, count, type 3
	.word	10
	.hword	9655, 1
	.word	own_f1_codes, 0
	.hword	83
	.byte	3, 0
own_f1_glyphs:
	.incbin	"assets/own/font/F1_glyphs.bin"
own_f1_codes:
	.incbin	"assets/own/font/F1_codes.bin"
	.global	own_f1_bitmaps
own_f1_bitmaps:
	.incbin	"assets/own/font/F1_bitmaps.bin"
	.p2align	2
	.global	own_f2_range
	.global	own_f2_glyphs
	.global	own_f2_codes
own_f2_range:			@ first code, span, first glyph id, code list, -, count, type 3
	.word	10
	.hword	928, 1
	.word	own_f2_codes, 0
	.hword	74
	.byte	3, 0
own_f2_glyphs:
	.incbin	"assets/own/font/F2_glyphs.bin"
own_f2_codes:
	.incbin	"assets/own/font/F2_codes.bin"
	.global	own_f2_bitmaps
own_f2_bitmaps:
	.incbin	"assets/own/font/F2_bitmaps.bin"
	.p2align	2
	.global	own_f3_range
	.global	own_f3_glyphs
	.global	own_f3_codes
own_f3_range:			@ first code, span, first glyph id, code list, -, count, type 3
	.word	32
	.hword	81, 1
	.word	own_f3_codes, 0
	.hword	17
	.byte	3, 0
own_f3_glyphs:
	.incbin	"assets/own/font/F3_glyphs.bin"
own_f3_codes:
	.incbin	"assets/own/font/F3_codes.bin"
	.global	own_f3_bitmaps
own_f3_bitmaps:
	.incbin	"assets/own/font/F3_bitmaps.bin"
