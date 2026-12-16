@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ redraw.s - texts and code of the "Reactance" look (our build): see ~/projects/lc1020e/notes/redraw.md.
@ Part of the FNIRSI LC1020E firmware rewrite, our build.
	.syntax	unified
	.thumb
	.section .rodata.own.redraw,"a",%progbits
	.global	own_s_settings, own_s_level, own_s_offset, own_s_reset, own_s_cancel, own_s_keys, own_s_type
	.global	own_s_sbeep, own_s_on, own_s_off, own_s_probes, own_s_kelvin, own_s_pointy, own_s_calk, own_s_calp, own_s_calamp, own_s_saver, own_s_mains, own_s_60hz, own_s_50hz, own_s_5min, own_s_10min, own_s_20min
own_s_settings:	.asciz	"SETTINGS"
own_s_level:	.asciz	"LEVEL"
own_s_offset:	.asciz	"OFFSET"
own_s_reset:	.asciz	"Reset to factory defaults and calibration?"
own_s_cancel:	.asciz	"CANCEL"
own_s_keys:	.asciz	"Keys"
own_s_type:	.asciz	"TYPE"
own_s_sbeep:	.asciz	"Settle beep"
own_s_on:	.asciz	"ON"
own_s_off:	.asciz	"OFF"
own_s_probes:	.asciz	"Probes"
own_s_kelvin:	.asciz	"Kelvin"
own_s_pointy:	.asciz	"Pointy"
own_s_calk:	.asciz	"Cal. Kelvin clips"
own_s_calp:	.asciz	"Cal. probes"
own_s_calamp:	.asciz	"Cal. amplitude"
own_s_saver:	.asciz	"Screen saver"
own_s_mains:	.asciz	"Mains"
own_s_60hz:	.asciz	"60 Hz"
own_s_50hz:	.asciz	"50 Hz"
own_s_20min:	.asciz	"20min"
own_s_5min:	.asciz	"5min"
own_s_10min:	.asciz	"10min"
