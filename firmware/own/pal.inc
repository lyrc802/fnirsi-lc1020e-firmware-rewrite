@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ pal.inc - recolored palettes of the letter images (our build). Included by src/rodata_02.s
@ (.ifdef OWN) and own/colors.s.
@ pal16 file, r, g, b: the 16 palette entries (B, G, R, A; LVGL indexed 4-bit, cf 9) of the image
@ data that starts at offset 12 of the vendor block file, each with the colour r, g, b and the
@ vendor's own alpha (the letter's shape and its soft edge). The pixel indices follow unchanged
@ (.incbin file, 76).
	.macro	pal16 file, r, g, b
	.irp	i, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
	.byte	\b, \g, \r
	.incbin	"\file", 12 + 4 * \i + 3, 1
	.endr
	.endm
@ first display row (the main quantity: R, C, L, Z): green; second row (R, X, D, Q, theta):
@ the vendor's blue (the AUTO picture 0x0803dba4)
	.equ	ROW1_R, 0x33
	.equ	ROW1_G, 0xDD
	.equ	ROW1_B, 0x55
	.equ	ROW2_R, 0x2D
	.equ	ROW2_G, 0xAA
	.equ	ROW2_B, 0xFD
@ the picked row's letter (own/pick.s): the vendor's highlight yellow (ui_43.s 1146-1149)
	.equ	PICK_R, 0x5C		@ redraw: the accent sky blue #5CB8FF (was yellow 0xFD, 0xD0, 0x1B)
	.equ	PICK_G, 0xB8
	.equ	PICK_B, 0xFF
