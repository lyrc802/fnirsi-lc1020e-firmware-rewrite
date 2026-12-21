@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ amp.s - the amplitude sweep engine (idea 2, step 4): with one resistor clipped in, the meter
@ sweeps the drive level inside locked gain cells at 1 kHz, 10 kHz, 100 kHz and 100 Hz and stores
@ every usable point in the record pool of recs.s (12-byte records), for the fit on the meter (step 5).
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ Flow (the Python original: lyrc802's tools/ppm/amp_sweep.py; zombu4's ocal_run ladder):
@ - amp_start (step 7's screen) records frequency, level, bias, speed, range and MANUAL
@   (OWN_MAN MN_ON), sets 1 kHz, 0.2 V, bias 0, PREC, range AUTO, MANUAL on (no automatic change of
@   view.s during the sweep), fn_08009f10, and takes vw_msnap's snapshot after every change of its
@   own (so view.s never takes one for a change by hand). The resistor's records go to a new copy
@   in the record pool (recs.s pool_begin: its first page erased; a new calibration = a new run).
@ - settle: the window's |Z_nom| (OCAL_RAW, unlocked, 1 kHz) averaged over 5 s blocks; a block
@   with no usable window, or a change of the cell, starts again. Settled when the newest block
@   differs from the one 20 s before by < 30 ppm; after 5 min it starts anyway with flag bit 0
@   ("not settled", owner 2026-12-15), or ends with AW_NOPART when no block was ever filled.
@ - per frequency (1 kHz, 10 kHz, 100 kHz, 100 Hz): lock released, the frequency set, the first
@   3 usable windows on the same cell after the change give the auto cell (20 s at most). Cells
@   as amp_sweep.py cells_around: auto, c5 -1 / +1, c6 -1 / +1, c8 -1 with c6 +0..+3, c8 +1
@   with c6 -0..-3, and for an auto c5 of 2 also c5 0 with c6 -1 (fix A 2026-12-20: the V gain
@   autorange takes at 0.6 V, never locked before) (codes in range only; at most 14).
@ - per cell (100 Hz: only the first point): 0.2 V first (the probe). Usable: the lowest ladder
@   drive k (not the probe's) whose predicted smaller amplitude min(A_V, A_I) x L[k] / 0.2 >=
@   204 counts, then up (the probe's drive skipped) to the first overload / clip or the ladder's
@   end; then down on every third drive from the top - 3 while k >= that lowest drive (the
@   script's down pass, owner's choice B 2026-12-15). Probe overloaded / clipped: from the
@   ladder's first drive up, down to it, like the script. The ladder: 0.05 x 2^(m / 3), m 0..13,
@   then 1.1 V (zombu4's ocal_run LADDER, rounded to 6 decimals as the script).
@ - one point: OCS_LOCK = the cell, OCS_DAMP = the drive (meas_restart_dac when the drive
@   changes; both before the next acquisition, so no other state is ever driven). A window is the
@   point's when its number is above the one at the change, RW_TAMP = the drive and its codes are
@   the cell. Started when its N is not above the N before (a window only grows until it restarts;
@   the script's "below" misses a restart that lands on the same N, 256 / 512) or the N at the
@   change was below 300. A started window with N > 0 and a finite Z is taken (the last one counts). Ends:
@   N >= 3000 (ok), 12 s after the change (ok with a window taken, else lost: the sweep ends
@   AW_LOST), overload flags 0 + 1 with N 0 for 1.5 s (overload), clip: ADC max >= 4094 or min
@   <= 1, flags bit 0 / 2 (not on the first window taken: they cover the time before it), or
@   A_V / A_I > 2047.5 counts. Kept (written) when ok and both A_V and A_I within 200..2047.5.
@ - after 100 Hz the factory-readings record (step 6), the end record, settings back, the coverage masks (amp_cover).
@ - Stop: any key and a USB lock release (ocal_unlock sets AM_KEY), screen not 1, a
@   calibration, the power-off path, no acquisition for 1.5 s (stall): the lock and the test
@   amplitude released, the settings back, AM_WHY says why. Every test runs at every pass and no
@   step waits inside a pass, so a Stop takes effect at the next main-loop pass.
@
@ Records (the 16-byte form; recs.s stores them as 12 bytes and gives them back in this form, part by
@   part; a part counts only with its complete copy, the last one of a redo; AM_NPART = the part the
@   caller (ampui.s) sets before amp_start):
@   point: byte 0 cell c5 | c6 << 3 | c8 << 6, byte 1 part, byte 2 fi (0 100 Hz, 2 1 kHz, 3
@   10 kHz, 4 100 kHz), byte 3 ladder index | phase << 4 (0 probe, 1 up, 2 down); word 1 A_V2 << 3
@   | A_I2 << 19 (A_V2, A_I2 = OCAL_RAW's window means in counts x 2, rounded: word 1 / 16 = the
@   counts, the axis of ocal_offs); words 2, 3 Z_nom re, im (f32, OCAL_RAW). end of a resistor:
@   byte 1 part, byte 2 flags (bit 0 not settled, bit 1 a GAIN was applied at the settle end, bit 2
@   a link part, bits 4..6 the tolerance code of a known value: 0 measured, 1..4 = 0.1 / 0.05 /
@   0.02 / 0.01 %), byte 3 0xF0; word 1 the points kept; word 2 the |Z| shown at the settle end
@   (V_Z, f32); word 3 the known value AM_KNOWN (f32, 0 none).
@   A precision part (AM_KOPT bit 3, 1.02.34) is swept at 1 kHz only and has no factory record.
@   A link part (AM_KOPT bit 4, 1.02.57) too; its end record has flags bit 2 (fit.s: its own 1 kHz
@   phase constant).
@   factory readings (step 6, written just before the end record): byte 0 bit 0 / 1 / 2 a GAIN was
@   applied at 10 kHz / 100 kHz / 100 Hz, byte 1 part, byte 2 0xFF, byte 3 0xF1; words 1..3 the |Z|
@   shown (V_Z, f32) when the auto cell was found at 10 kHz, 100 kHz, 100 Hz (0.2 V); 0xFFFFFFFF
@   none. A point is written only with room left for the factory and end records (pool_room).

@ Never-brick: this file erases and programs nothing itself; recs.s does it through the save.s
@ gate (check_never_brick A7 covers both files).
@ RAM written: OWN_AMP (own.inc; inside OWN_OCAL's unused end), OCS_LOCK / OCS_DAMP of OWN_OCAL,
@ the vendor words of the frequency, level, bias, speed and range, OWN_MAN MN_ON, OWN_STAGE
@ (amp_stage_fix, inside a save). Calling convention: AAPCS; r0..r3, r12, s0..s15 clobbered.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

@ ---- OWN_AMP offsets (AM_KEY 0x00, AM_ST 0x04 in own.inc) ----
						@ 0x08 AM_WHY (own.inc): why the last run ended (AW_*)
	.equ	AM_PART,	0x0C		@ part number of the resistor in progress
	.equ	AM_NPART,	0x10		@ part number of the next resistor
						@ 0x14, 0x18 unused (were the area's write pointer and erase page)
	.equ	AM_FSTEP,	0x1C		@ frequency step 0..3 (amp_freqs)
	.equ	AM_NC,		0x20		@ cells in AM_CELLS
	.equ	AM_CI,		0x24		@ cell in progress
	.equ	AM_K,		0x28		@ ladder index in progress
	.equ	AM_PH,		0x2C		@ phase: 0 probe, 1 up, 2 down
	.equ	AM_LOW,		0x30		@ lowest usable ladder index of the cell
	.equ	AM_TOP,		0x34		@ last ok index going up (signed)
	.equ	AM_PRB,		0x38		@ 1: the probe was ok (its index skipped going up)
	.equ	AM_CELL,	0x3C		@ locked cell c5 | c6 << 8 | c8 << 16
	.equ	AM_DRV,		0x40		@ the test amplitude in force (f32 bits, 0 none)
	.equ	AM_REFW,	0x44		@ window number at the change
	.equ	AM_REFN,	0x48		@ N at the change
	.equ	AM_PREVN,	0x4C		@ N of the point's last window
	.equ	AM_STD,		0x50		@ 1: the point's window restarted
	.equ	AM_T0,		0x54		@ tick of the change
	.equ	AM_OVT,		0x58		@ tick the overload began
	.equ	AM_OVON,	0x5C		@ 1: overload since AM_OVT
	.equ	AM_LASTW,	0x60		@ window number last looked at
	.equ	AM_NREC,	0x64		@ windows taken in the point
	.equ	AM_RZR,		0x68		@ the last taken: Z re, Z im, A_V, A_I (f32)
	.equ	AM_RZI,		0x6C
	.equ	AM_RAV,		0x70
	.equ	AM_RAI,		0x74
	.equ	AM_KEPT,	0x78		@ points written for this resistor
	.equ	AM_FL,		0x7C		@ bit 0: not settled
	.equ	AM_SFREQ,	0x80		@ the recorded settings
	.equ	AM_SLEVEL,	0x84
	.equ	AM_SBIAS,	0x88
	.equ	AM_SSPEED,	0x8C
	.equ	AM_SRANGE,	0x90
	.equ	AM_SMAN,	0x94
	.equ	AM_REC,		0x98		@ 1: recorded (amp_stage_fix, amp_restore)
	.equ	AM_TS,		0x9C		@ settle: start tick
	.equ	AM_TB,		0xA0		@ settle: block start tick
	.equ	AM_BSUM,	0xA4		@ settle: sum |Z| of the block (f32)
	.equ	AM_BN,		0xA8		@ settle: windows in it
	.equ	AM_BCELL,	0xAC		@ settle: cell of the ring
	.equ	AM_RN,		0xB0		@ settle: block means in the ring (0..5)
	.equ	AM_RING,	0xB4		@ settle: 5 block means, oldest first
	.equ	AM_ACNT,	0xC8		@ auto: windows in a row on AM_ACELL
	.equ	AM_ACELL,	0xCC
	.equ	AM_TG,		0xD0		@ MO_TARM last seen (stall)
	.equ	AM_TGT,		0xD4		@ tick it changed
	.equ	AM_COV6,	0xD8		@ coverage at 1 kHz: bit c8 x 8 + c6, cells with >= 3 points
	.equ	AM_COV5,	0xDC		@ bit c5: V codes with >= 3 points
	.equ	AM_LINK,	0xE0		@ bit i: ranges i and i + 1 linked by one resistor (>= 3 each)
	.equ	AM_FIN,		0xE4		@ bit p: part p has its end record (amp_cover)
	.equ	AM_CELLS,	0xE8		@ NCELL_MAX cells (words)
	.equ	AM_CNTP,	0x120		@ amp_cover counts: per part (32) and c8 (4), bytes
	.equ	AM_CNT6,	0x1A0		@   per c8 x 8 + c6 (32 bytes)
	.equ	AM_CNT5,	0x1C0		@   per c5 (8 bytes)
	.equ	AM_FAC,		0x1C8		@ |Z| shown when the settle check ended (f32; end record word 2)
	.equ	AM_KNOWN,	0x1CC		@ known value of the resistor (f32, 0 none; set before amp_start,
						@   end record word 3, then 0)
	.equ	AM_FV,		0x1D0		@ |Z| shown when the auto cell was found, per frequency step
						@   (f32 x 4; step 6 factory-point check: F1 record)
	.equ	AM_FG,		0x1E0		@ bit step: a GAIN was applied to that reading
	.equ	AM_KOPT,	0x1E4		@ precision part (set with AM_KNOWN before amp_start, then 0):
						@   bits 0..2 tolerance code (end record flags bits 4..6),
						@   bit 3 1 kHz only (no 10 kHz / 100 kHz / 100 Hz, no F1 record),
						@   bit 4 a link part (end record flags bit 2)
	.equ	AM_END,		0x1E8
	.if	AM_END > AMP_SIZE
	.error	"amp.s: the state does not fit AMP_SIZE"
	.endif

@ states, reasons, answers, point results
	.equ	AS_SETTLE,	1
	.equ	AS_AUTO,	2
	.equ	AS_POINT,	3
	.equ	AW_DONE,	1		@ the resistor is finished
	.equ	AW_STOP,	2		@ a key or a USB lock release
	.equ	AW_LEFT,	3		@ screen not 1, a calibration, the power-off path
	.equ	AW_STALL,	4		@ no acquisition for 1.5 s
	.equ	AW_LOST,	5		@ no window of the locked cell within 12 s
	.equ	AW_NOAUTO,	6		@ no steady cell within 20 s after a frequency change
	.equ	AW_NOPART,	7		@ no usable reading in 5 min of settling
	.equ	AW_FLASH,	8		@ an erase or a program failed
	.equ	AW_FULL,	9		@ no room for another point
	.equ	AR_OK,		0
	.equ	AR_BUSY,	1
	.equ	AR_NOTNOW,	2
	.equ	AR_NONEW,	3
	.equ	AR_FULL,	4
	.equ	P_OK,		0
	.equ	P_OVL,		1
	.equ	P_CLIP,		2
	.equ	P_LOST,		3

@ numbers
	.equ	REC_END_TAG,	0xF0		@ byte 3 of an end record
	.equ	REC_FAC_TAG,	0xF1		@ byte 3 of a factory-readings record
	.equ	KO_1K,		8		@ AM_KOPT: 1 kHz only
	.equ	KO_LINK,	16		@ AM_KOPT: a link part (end record flags bit 2)
	.equ	FL_LINK,	4		@ end record flags: a link part
	.equ	NCELL_MAX,	14		@ the auto cell + the amp_d5 / d6 / d8 entries
	.equ	E_C50,		NCELL_MAX - 2	@ the last entry: kept only when it lands on c5 0
	.if	AM_CELLS + 4 * NCELL_MAX > AM_CNTP
	.error	"amp.s: AM_CELLS runs into AM_CNTP"
	.endif
	.equ	NLAD,		15		@ ladder drives
	.equ	K_PROBE,	6		@ 0.2 V
	.equ	NFSTEP,		4
	.equ	FSTEP_100,	3		@ 100 Hz: the probe only
	.equ	N_NEED,		3000
	.equ	N_FRESH,	300
	.equ	ADC_HI,		4094
	.equ	T_STALL,	1500
	.equ	T_OVL,		1500
	.equ	T_POINT,	12000
	.equ	T_AUTO,		20000
	.equ	T_BLOCK,	5000
	.equ	T_SETTLE,	300000
	.equ	N_RING,		5
	.equ	F_0P2,		0x3E4CCCCD	@ 0.2 V
	.equ	F_FS,		0x44FFF000	@ 2047.5 counts
	.equ	F_200,		0x43480000	@ 200.0 counts
	.equ	F_PRED,		0x42233333	@ 40.8 = 204 counts x 0.2 V
	.equ	F_2,		0x40000000	@ 2.0
	.equ	F_30PPM,	0x37FBA882	@ 30e-6

	.section .text.own.amp,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ amp_start - r0 = 1: a new calibration (a new run in the pool); 0: the next resistor of the run
@   in force. AM_NPART = its part (0..14, set by the caller; a part already stored is replaced
@   once the new copy is complete). Returns AR_OK (running), AR_BUSY (already running),
@   AR_NOTNOW (off screen 1, ocal_busy refuses: a calibration, powered off, a job other than KEY,
@   a pending rewrite; a USB OCAL_LOCK holds; the first page could not be written), AR_NONEW
@   (the next resistor without a run in the pool), AR_FULL (no page left, a bad part).
@ ----------------------------------------------------------------------------
	.global	amp_start
	.thumb_func
	.type	amp_start, %function
amp_start:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0
	ldr	r0, [r4, #AM_ST]
	cmp	r0, #0
	bne	.Lst_busy
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lst_notnow
	bl	ocal_busy_key		@ the KEY job of a press over USB may still be active
	cmp	r0, #0
	bne	.Lst_notnow
	ldr	r0, =OWN_OCAL
	ldr	r0, [r0, #OCS_LOCK]
	cmp	r0, #0
	bne	.Lst_notnow		@ a USB lock holds
	cbnz	r6, 1f
	bl	amp_scan		@ the next resistor: a run must be in the pool
	cmp	r0, #0
	bne	.Lst_out		@ AR_NONEW
1:	ldr	r0, [r4, #AM_NPART]
	str	r0, [r4, #AM_PART]
	mov	r1, r6
	bl	pool_begin		@ the copy's first page (one erase)
	cmp	r0, #FL_OK
	beq	.Lst_go
	mov	r5, r0
	bl	pool_end			@ nothing open, the table from the flash
	cmp	r5, #FL_GATE
	beq	.Lst_full
	b	.Lst_notnow
.Lst_go:
	movs	r0, #0
	str	r0, [r4, #AM_KEY]
	str	r0, [r4, #AM_WHY]
	str	r0, [r4, #AM_FSTEP]
	str	r0, [r4, #AM_KEPT]
	str	r0, [r4, #AM_FL]
	str	r0, [r4, #AM_DRV]
	str	r0, [r4, #AM_RN]
	str	r0, [r4, #AM_BN]
	str	r0, [r4, #AM_BSUM]	@ +0.0
	mvn	r0, #0
	str	r0, [r4, #AM_BCELL]
	bl	amp_record
	bl	now
	str	r0, [r4, #AM_TS]
	str	r0, [r4, #AM_TB]
	str	r0, [r4, #AM_TGT]
	ldr	r1, =OWN_MEAS
	ldr	r0, [r1, #MO_TARM]
	str	r0, [r4, #AM_TG]
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldr	r0, [r1, #RW_WIN]
	str	r0, [r4, #AM_LASTW]
	movs	r0, #AS_SETTLE
	str	r0, [r4, #AM_ST]
	movs	r0, #AR_OK
	b	.Lst_out
.Lst_busy:
	movs	r0, #AR_BUSY
	b	.Lst_out
.Lst_notnow:
	movs	r0, #AR_NOTNOW
	b	.Lst_out
.Lst_full:
	movs	r0, #AR_FULL
.Lst_out:
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ amp_scan - the record pool's table from the flash (recs.s pool_scan). r0 = 0 when a run is there,
@   else AR_NONEW. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	amp_scan
	.thumb_func
	.type	amp_scan, %function
amp_scan:
	push	{r4, lr}
	bl	pool_scan		@ r0 = the run sequence, 0 none
	cmp	r0, #0
	ite	ne
	movne	r0, #0
	moveq	r0, #AR_NONEW
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_record - the settings recorded (not again while recorded: ampui.s sets them already while it
@   waits for the resistor), the sweep's set (1 kHz, 0.2 V, bias 0, PREC, range AUTO, MANUAL on),
@   fn_08009f10, vw_msnap's snapshot. amp_restore - the recorded ones back (when recorded): the
@   words and MN_ON; outside the power-off path fn_08009f10, on screen 1 fn_0800da6c (labels);
@   the snapshot. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.global	amp_record		@ also ampui.s
	.thumb_func
	.type	amp_record, %function
amp_record:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_REC]
	cbnz	r0, 1f
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	str	r0, [r4, #AM_SFREQ]
	ldr	r0, =V_LEVEL
	ldr	r0, [r0]
	str	r0, [r4, #AM_SLEVEL]
	ldr	r0, =V_BIAS
	ldr	r0, [r0]
	str	r0, [r4, #AM_SBIAS]
	ldr	r0, =V_SPEED
	ldr	r0, [r0]
	str	r0, [r4, #AM_SSPEED]
	ldr	r0, =V_RANGE
	ldr	r0, [r0]
	str	r0, [r4, #AM_SRANGE]
	ldr	r0, =OWN_MAN
	ldr	r0, [r0]		@ MN_ON (view.s, offset 0)
	str	r0, [r4, #AM_SMAN]
	movs	r0, #1
	str	r0, [r4, #AM_REC]
1:	ldr	r1, =V_FREQ
	mov	r0, #1000
	str	r0, [r1]
	ldr	r1, =V_LEVEL
	ldr	r0, =F_0P2
	str	r0, [r1]
	ldr	r1, =V_BIAS
	movs	r0, #0
	str	r0, [r1]
	ldr	r1, =V_RANGE
	str	r0, [r1]
	ldr	r1, =V_SPEED
	movs	r0, #SPEED_PREC
	str	r0, [r1]
	ldr	r1, =OWN_MAN
	movs	r0, #1
	str	r0, [r1]
	bl	fn_08009f10		@ the measurement restart
	movs	r0, #1
	bl	vw_msnap		@ our change is no change by hand
	pop	{r4, pc}

	.global	amp_restore		@ also ampui.s
	.thumb_func
	.type	amp_restore, %function
amp_restore:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_REC]
	cmp	r0, #0
	beq	.Lrs_out
	movs	r0, #0
	str	r0, [r4, #AM_REC]
	ldr	r0, [r4, #AM_SFREQ]
	ldr	r1, =V_FREQ
	str	r0, [r1]
	ldr	r0, [r4, #AM_SLEVEL]
	ldr	r1, =V_LEVEL
	str	r0, [r1]
	ldr	r0, [r4, #AM_SBIAS]
	ldr	r1, =V_BIAS
	str	r0, [r1]
	ldr	r0, [r4, #AM_SSPEED]
	ldr	r1, =V_SPEED
	str	r0, [r1]
	ldr	r0, [r4, #AM_SRANGE]
	ldr	r1, =V_RANGE
	str	r0, [r1]
	ldr	r0, [r4, #AM_SMAN]
	ldr	r1, =OWN_MAN
	str	r0, [r1]
	ldr	r0, =OWN_CTL
	ldr	r0, [r0, #CT_FLAGS]
	tst	r0, #CF_OFF | CF_OFF_WAIT
	bne	.Lrs_snap		@ powered off: the words only
	bl	fn_08009f10
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lrs_snap
	bl	fn_0800da6c		@ the labels and values redrawn
.Lrs_snap:
	movs	r0, #1
	bl	vw_msnap
.Lrs_out:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_stage_fix - inside own_save after stage_cal_fix: while a sweep has its settings recorded
@   (AM_REC), the staged block gets the recorded frequency, level, bias, speed and range, so no
@   saved copy holds the sweep's. Uses r0..r2.
@ ----------------------------------------------------------------------------
	.global	amp_stage_fix
	.thumb_func
	.type	amp_stage_fix, %function
amp_stage_fix:
	ldr	r2, =OWN_AMP
	ldr	r0, [r2, #AM_REC]
	cmp	r0, #0
	beq	.Lsf_out
	ldr	r1, =OWN_STAGE
	ldr	r0, [r2, #AM_SFREQ]
	str	r0, [r1, #V_FREQ - V_BLOCK]
	ldr	r0, [r2, #AM_SLEVEL]
	str	r0, [r1, #V_LEVEL - V_BLOCK]
	ldr	r0, [r2, #AM_SBIAS]
	str	r0, [r1, #V_BIAS - V_BLOCK]
	ldr	r0, [r2, #AM_SSPEED]
	str	r0, [r1, #V_SPEED - V_BLOCK]
	ldr	r0, [r2, #AM_SRANGE]
	str	r0, [r1, #V_RANGE - V_BLOCK]
.Lsf_out:
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ amp_step - once per ctl_loop pass (after cal_step): the stop tests, then the state's step. No
@   arguments, no result.
@ ----------------------------------------------------------------------------
	.global	amp_step
	.thumb_func
	.type	amp_step, %function
amp_step:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_ST]
	cmp	r0, #0
	beq	.Lsp_ret
	cmp	r0, #AS_FIT
	bne	1f
	bl	fit_step		@ the fit (fit.s, step 5)
	b	.Lsp_ret
1:	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lsp_left
	ldr	r0, =V_CAL_RUN
	ldr	r0, [r0]
	cmp	r0, #0
	bne	.Lsp_left
	ldr	r0, =OWN_CTL
	ldr	r0, [r0, #CT_FLAGS]
	tst	r0, #CF_OFF | CF_OFF_WAIT
	bne	.Lsp_left
	ldr	r0, [r4, #AM_KEY]
	cmp	r0, #0
	bne	.Lsp_stop
	ldr	r1, =OWN_MEAS
	ldr	r0, [r1, #MO_TARM]
	ldr	r1, [r4, #AM_TG]
	cmp	r0, r1
	beq	.Lsp_still
	str	r0, [r4, #AM_TG]	@ an acquisition since the last pass
	bl	now
	str	r0, [r4, #AM_TGT]
	b	.Lsp_run
.Lsp_still:
	ldr	r0, [r4, #AM_TGT]
	bl	since
	movw	r1, #T_STALL
	cmp	r0, r1
	bhi	.Lsp_stall
.Lsp_run:
	ldr	r0, [r4, #AM_ST]
	cmp	r0, #AS_SETTLE
	bne	1f
	bl	amp_settle
	b	.Lsp_ret
1:	cmp	r0, #AS_AUTO
	bne	2f
	bl	amp_auto
	b	.Lsp_ret
2:	bl	amp_point
	b	.Lsp_ret
.Lsp_left:
	movs	r0, #AW_LEFT
	b	.Lsp_end
.Lsp_stop:
	movs	r0, #AW_STOP
	b	.Lsp_end
.Lsp_stall:
	movs	r0, #AW_STALL
.Lsp_end:
	bl	amp_end
.Lsp_ret:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_newwin - r0 = 1 when OCAL_RAW holds a window not looked at yet (AM_LASTW updated), else 0.
@ amp_valid - r0 = 1 when OCAL_RAW's window is a reading: N > 0, no overload since the previous
@   close (flags bit 1), Z re and im finite. Both change r0..r2 only.
@ amp_wcell - r0 = OCAL_RAW's codes c5 | c6 << 8 | c8 << 16. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_newwin, %function
amp_newwin:
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldr	r0, [r1, #RW_WIN]
	ldr	r1, =OWN_AMP
	ldr	r2, [r1, #AM_LASTW]
	cmp	r0, r2
	beq	.Lnw_no
	str	r0, [r1, #AM_LASTW]
	movs	r0, #1
	bx	lr
.Lnw_no:
	movs	r0, #0
	bx	lr

	.thumb_func
	.type	amp_valid, %function
amp_valid:
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldrh	r0, [r1, #RW_N]
	cbz	r0, .Lva_no
	ldrb	r0, [r1, #RW_FL]
	tst	r0, #2
	bne	.Lva_no
	ldr	r0, [r1, #RW_ZR]
	ubfx	r0, r0, #23, #8
	cmp	r0, #0xFF
	beq	.Lva_no			@ Inf or NaN
	ldr	r0, [r1, #RW_ZI]
	ubfx	r0, r0, #23, #8
	cmp	r0, #0xFF
	beq	.Lva_no
	movs	r0, #1
	bx	lr
.Lva_no:
	movs	r0, #0
	bx	lr

	.thumb_func
	.type	amp_wcell, %function
amp_wcell:
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldr	r0, [r1, #RW_C5]	@ c5, c6, c8, lock
	bic	r0, r0, #0xFF000000
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_settle - the settle check (file header). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_settle, %function
amp_settle:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	bl	amp_newwin
	cbz	r0, .Lse_block
	bl	amp_valid
	cbz	r0, .Lse_block
	bl	amp_wcell
	ldr	r1, [r4, #AM_BCELL]
	cmp	r0, r1
	beq	.Lse_add
	str	r0, [r4, #AM_BCELL]	@ another cell: the ring starts again
	movs	r0, #0
	str	r0, [r4, #AM_RN]
	str	r0, [r4, #AM_BN]
	str	r0, [r4, #AM_BSUM]
	bl	now
	str	r0, [r4, #AM_TB]
.Lse_add:
	ldr	r1, =OWN_OCAL + OCS_RAW
	vldr	s0, [r1, #RW_ZR]
	vldr	s1, [r1, #RW_ZI]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s0, s0		@ |Z|
	vldr	s1, [r4, #AM_BSUM]
	vadd.f32	s1, s1, s0
	vstr	s1, [r4, #AM_BSUM]
	ldr	r0, [r4, #AM_BN]
	adds	r0, r0, #1
	str	r0, [r4, #AM_BN]
.Lse_block:
	ldr	r0, [r4, #AM_TB]
	bl	since
	movw	r1, #T_BLOCK
	cmp	r0, r1
	blo	.Lse_limit
	bl	now
	str	r0, [r4, #AM_TB]	@ the next block
	ldr	r0, [r4, #AM_BN]
	cbz	r0, .Lse_empty
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vldr	s0, [r4, #AM_BSUM]
	vdiv.f32	s0, s0, s1	@ the block's mean
	add	r1, r4, #AM_RING
	ldr	r0, [r1, #4]		@ the ring moves up one
	str	r0, [r1, #0]
	ldr	r0, [r1, #8]
	str	r0, [r1, #4]
	ldr	r0, [r1, #12]
	str	r0, [r1, #8]
	ldr	r0, [r1, #16]
	str	r0, [r1, #12]
	vstr	s0, [r1, #16]
	movs	r0, #0
	str	r0, [r4, #AM_BN]
	str	r0, [r4, #AM_BSUM]
	ldr	r0, [r4, #AM_RN]
	cmp	r0, #N_RING
	it	lo
	addlo	r0, r0, #1
	str	r0, [r4, #AM_RN]
	cmp	r0, #N_RING
	blo	.Lse_limit
	vldr	s1, [r1, #0]		@ the block 20 s before
	vsub.f32	s2, s0, s1
	vabs.f32	s2, s2
	vldr	s3, .Lse_30ppm
	vmul.f32	s3, s3, s1
	vcmp.f32	s2, s3
	vmrs	APSR_nzcv, fpscr
	blt	.Lse_go			@ settled
	b	.Lse_limit
.Lse_empty:
	str	r0, [r4, #AM_RN]	@ no reading in 5 s: the ring starts again (r0 = 0)
.Lse_limit:
	ldr	r0, [r4, #AM_TS]
	bl	since
	ldr	r1, =T_SETTLE
	cmp	r0, r1
	blo	.Lse_out
	ldr	r0, [r4, #AM_RN]
	cbz	r0, .Lse_nopart
	ldr	r0, [r4, #AM_FL]
	orr	r0, r0, #1		@ not settled after 5 min: on anyway (owner 2026-12-15)
	str	r0, [r4, #AM_FL]
.Lse_go:
	ldr	r0, =V_Z
	ldr	r0, [r0]
	str	r0, [r4, #AM_FAC]	@ the reading shown now (factory path: ocal_gain applies no GAIN while a sweep runs, 1.02.39)
	ldr	r0, =OWN_OCAL
	ldr	r0, [r0, #OCS_GFL]
	and	r0, r0, #1
	ldr	r1, [r4, #AM_FL]
	orr	r1, r1, r0, lsl #1	@ flag bit 1: a GAIN was applied
	str	r1, [r4, #AM_FL]
	bl	amp_freq_go		@ AM_FSTEP 0: 1 kHz
	b	.Lse_out
.Lse_nopart:
	movs	r0, #AW_NOPART
	bl	amp_end
.Lse_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Lse_30ppm:
	.word	F_30PPM

@ ----------------------------------------------------------------------------
@ amp_freq_go - the lock and the test amplitude released, the frequency of AM_FSTEP set,
@   fn_08009f10, the snapshot; the auto-cell search starts (AS_AUTO). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_freq_go, %function
amp_freq_go:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	bl	amp_unlock
	ldr	r0, [r4, #AM_FSTEP]
	ldr	r1, =amp_freqs
	ldr	r0, [r1, r0, lsl #2]
	ldr	r1, =V_FREQ
	str	r0, [r1]
	bl	fn_08009f10		@ the measurement restart (the normal table: no lock)
	movs	r0, #1
	bl	vw_msnap
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldr	r0, [r1, #RW_WIN]
	str	r0, [r4, #AM_REFW]
	str	r0, [r4, #AM_LASTW]
	movs	r0, #0
	str	r0, [r4, #AM_ACNT]
	mvn	r0, #0
	str	r0, [r4, #AM_ACELL]
	bl	now
	str	r0, [r4, #AM_T0]
	movs	r0, #AS_AUTO
	str	r0, [r4, #AM_ST]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_unlock - OCS_LOCK = 0, OCS_DAMP = 0, AM_DRV = 0 (ocal_step rebuilds a test table; not
@   ocal_unlock, which would set AM_KEY). Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_unlock, %function
amp_unlock:
	ldr	r1, =OWN_OCAL
	movs	r0, #0
	str	r0, [r1, #OCS_LOCK]
	str	r0, [r1, #OCS_DAMP]
	ldr	r1, =OWN_AMP
	str	r0, [r1, #AM_DRV]
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_auto - the auto cell after a frequency change: 3 usable windows in a row on one cell, all
@   after the change; then the cell list and its first cell. 20 s at most (AW_NOAUTO).
@   Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_auto, %function
amp_auto:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_T0]
	bl	since
	movw	r1, #T_AUTO
	cmp	r0, r1
	bhs	.Lau_fail
	bl	amp_newwin
	cbz	r0, .Lau_out
	ldr	r1, =OWN_OCAL + OCS_RAW
	ldr	r0, [r1, #RW_WIN]
	ldr	r1, [r4, #AM_REFW]
	subs	r0, r0, r1
	ble	.Lau_out		@ a window from before the change
	bl	amp_valid
	cbnz	r0, .Lau_cell
	str	r0, [r4, #AM_ACNT]	@ no reading: the count starts again
	b	.Lau_out
.Lau_cell:
	bl	amp_wcell
	ldr	r1, [r4, #AM_ACELL]
	cmp	r0, r1
	beq	.Lau_same
	str	r0, [r4, #AM_ACELL]
	movs	r0, #1
	str	r0, [r4, #AM_ACNT]
	b	.Lau_out
.Lau_same:
	ldr	r0, [r4, #AM_ACNT]
	adds	r0, r0, #1
	str	r0, [r4, #AM_ACNT]
	cmp	r0, #3
	blo	.Lau_out
	ldr	r1, [r4, #AM_FSTEP]	@ the reading shown now at 0.2 V, auto cell (step 6)
	ldr	r0, =V_Z
	ldr	r0, [r0]
	add	r2, r4, r1, lsl #2
	str	r0, [r2, #AM_FV]
	ldr	r0, =OWN_OCAL
	ldr	r0, [r0, #OCS_GFL]
	and	r0, r0, #1
	lsls	r0, r0, r1
	ldr	r2, [r4, #AM_FG]
	orrs	r2, r2, r0
	str	r2, [r4, #AM_FG]
	bl	amp_cells
	movs	r0, #0
	str	r0, [r4, #AM_CI]
	bl	amp_cell_start
	b	.Lau_out
.Lau_fail:
	movs	r0, #AW_NOAUTO
	bl	amp_end
.Lau_out:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_cells - AM_CELLS / AM_NC from AM_ACELL (cells_around of amp_sweep.py: amp_d5 / d6 / d8).
@   Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_cells, %function
amp_cells:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_ACELL]
	uxtb	r5, r0			@ r5 = c5
	ubfx	r6, r0, #8, #8		@ r6 = c6
	ubfx	r7, r0, #16, #8		@ r7 = c8
	str	r0, [r4, #AM_CELLS]	@ the auto cell first
	movs	r8, #1			@ r8 = count
	movs	r3, #0			@ r3 = entry
.Lce_next:
	ldr	r12, =amp_d5
	ldrsb	r0, [r12, r3]
	ldr	r12, =amp_d6
	ldrsb	r1, [r12, r3]
	ldr	r12, =amp_d8
	ldrsb	r2, [r12, r3]
	adds	r0, r0, r5
	adds	r1, r1, r6
	adds	r2, r2, r7
	cmp	r0, #7
	bhi	.Lce_skip		@ unsigned: below 0 too
	cmp	r1, #7
	bhi	.Lce_skip
	cmp	r2, #3
	bhi	.Lce_skip
	cmp	r3, #E_C50
	bne	1f
	cbnz	r0, .Lce_skip		@ c5 0 only (an auto c5 of 2)
1:	orr	r0, r0, r1, lsl #8
	orr	r0, r0, r2, lsl #16
	add	r1, r4, #AM_CELLS
	str	r0, [r1, r8, lsl #2]
	adds	r8, r8, #1
.Lce_skip:
	adds	r3, r3, #1
	cmp	r3, #NCELL_MAX - 1
	blo	.Lce_next
	str	r8, [r4, #AM_NC]
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ amp_cell_start - cell AM_CI from its probe (0.2 V). amp_go_k - the point of AM_K on cell
@   AM_CI. amp_go - r0 = cell, r1 = drive (f32 bits): the lock and the test amplitude, the
@   point's state from OCAL_RAW's window (AS_POINT). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_cell_start, %function
amp_cell_start:
	ldr	r1, =OWN_AMP
	movs	r0, #0
	str	r0, [r1, #AM_PH]
	str	r0, [r1, #AM_PRB]
	str	r0, [r1, #AM_LOW]
	mvn	r0, #0
	str	r0, [r1, #AM_TOP]
	movs	r0, #K_PROBE
	str	r0, [r1, #AM_K]
	@ fall through to amp_go_k

	.thumb_func
	.type	amp_go_k, %function
amp_go_k:
	ldr	r2, =OWN_AMP
	ldr	r0, [r2, #AM_CI]
	add	r1, r2, #AM_CELLS
	ldr	r0, [r1, r0, lsl #2]
	ldr	r1, [r2, #AM_K]
	ldr	r3, =amp_ladder
	ldr	r1, [r3, r1, lsl #2]
	@ fall through to amp_go

	.thumb_func
	.type	amp_go, %function
amp_go:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	ldr	r5, =OWN_OCAL
	str	r0, [r4, #AM_CELL]
	orr	r0, r0, #LOCK_ON
	str	r0, [r5, #OCS_LOCK]	@ meas.s applies the codes at the next acquisition
	ldr	r2, [r4, #AM_DRV]
	cmp	r1, r2
	beq	.Lgo_same
	str	r1, [r4, #AM_DRV]
	str	r1, [r5, #OCS_DAMP]
	bl	meas_restart_dac	@ the test table now
.Lgo_same:
	add	r5, r5, #OCS_RAW
	ldr	r0, [r5, #RW_WIN]
	str	r0, [r4, #AM_REFW]
	str	r0, [r4, #AM_LASTW]
	ldrh	r0, [r5, #RW_N]
	str	r0, [r4, #AM_REFN]
	str	r0, [r4, #AM_PREVN]
	movs	r0, #0
	str	r0, [r4, #AM_STD]
	str	r0, [r4, #AM_OVON]
	str	r0, [r4, #AM_NREC]
	bl	now
	str	r0, [r4, #AM_T0]
	movs	r0, #AS_POINT
	str	r0, [r4, #AM_ST]
	pop	{r4, r5, r6, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ amp_point - one pass of a point (file header). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_point, %function
amp_point:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	ldr	r5, =OWN_OCAL + OCS_RAW
	ldr	r0, [r4, #AM_T0]
	bl	since
	movw	r1, #T_POINT
	cmp	r0, r1
	blo	.Lpt_win
	ldr	r0, [r4, #AM_NREC]
	cmp	r0, #0
	ite	ne
	movne	r0, #P_OK		@ 12 s: the last window taken
	moveq	r0, #P_LOST
	b	.Lpt_done
.Lpt_win:
	bl	amp_newwin
	cmp	r0, #0
	beq	.Lpt_out
	ldr	r0, [r5, #RW_WIN]
	ldr	r1, [r4, #AM_REFW]
	subs	r0, r0, r1
	ble	.Lpt_out		@ from before the change
	ldr	r0, [r5, #RW_TAMP]
	ldr	r1, [r4, #AM_DRV]
	cmp	r0, r1
	bne	.Lpt_out		@ not yet the point's table
	bl	amp_wcell
	ldr	r1, [r4, #AM_CELL]
	cmp	r0, r1
	bne	.Lpt_out		@ not yet the point's codes
	ldrb	r0, [r5, #RW_FL]
	and	r0, r0, #3
	cmp	r0, #3
	bne	.Lpt_noovl
	ldrh	r0, [r5, #RW_N]
	cmp	r0, #0
	bne	.Lpt_noovl
	ldr	r0, [r4, #AM_OVON]
	cbnz	r0, .Lpt_ovlt
	movs	r0, #1
	str	r0, [r4, #AM_OVON]
	bl	now
	str	r0, [r4, #AM_OVT]
	b	.Lpt_fresh
.Lpt_ovlt:
	ldr	r0, [r4, #AM_OVT]
	bl	since
	movw	r1, #T_OVL
	cmp	r0, r1
	blo	.Lpt_fresh
	movs	r0, #P_OVL
	b	.Lpt_done
.Lpt_noovl:
	movs	r0, #0
	str	r0, [r4, #AM_OVON]
.Lpt_fresh:
	ldrh	r6, [r5, #RW_N]		@ r6 = N
	ldr	r0, [r4, #AM_STD]
	cbnz	r0, .Lpt_prev
	ldr	r1, [r4, #AM_PREVN]
	cmp	r6, r1
	bls	.Lpt_std		@ not above the N before: the window restarted (it only grows otherwise)
	ldr	r1, [r4, #AM_REFN]
	cmp	r1, #N_FRESH
	bhs	.Lpt_prev
.Lpt_std:
	movs	r0, #1
	str	r0, [r4, #AM_STD]
.Lpt_prev:
	str	r6, [r4, #AM_PREVN]
	ldr	r0, [r4, #AM_STD]
	cmp	r0, #0
	beq	.Lpt_out
	cmp	r6, #0
	beq	.Lpt_out
	ldr	r0, [r5, #RW_ZR]
	ubfx	r1, r0, #23, #8
	cmp	r1, #0xFF
	beq	.Lpt_out		@ Z re not finite
	str	r0, [r4, #AM_RZR]
	ldr	r0, [r5, #RW_ZI]
	str	r0, [r4, #AM_RZI]
	ldr	r0, [r5, #RW_AV]
	str	r0, [r4, #AM_RAV]
	ldr	r0, [r5, #RW_AI]
	str	r0, [r4, #AM_RAI]
	ldr	r0, [r4, #AM_NREC]
	adds	r0, r0, #1
	str	r0, [r4, #AM_NREC]
	cmp	r0, #1
	beq	.Lpt_adc		@ the first window: its flags cover the time before it
	ldrb	r0, [r5, #RW_FL]
	tst	r0, #1 | RFL_DCLAMP
	bne	.Lpt_clip
.Lpt_adc:
	movw	r1, #ADC_HI
	ldrh	r0, [r5, #RW_MAX1]
	cmp	r0, r1
	bhs	.Lpt_clip
	ldrh	r0, [r5, #RW_MAX2]
	cmp	r0, r1
	bhs	.Lpt_clip
	ldrh	r0, [r5, #RW_MIN1]
	cmp	r0, #1
	bls	.Lpt_clip
	ldrh	r0, [r5, #RW_MIN2]
	cmp	r0, #1
	bls	.Lpt_clip
	vldr	s0, [r4, #AM_RAV]
	vldr	s1, [r4, #AM_RAI]
	vldr	s2, .Lpt_fs
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lpt_clip		@ past full scale with the ADC not at its rails (100 kHz)
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bgt	.Lpt_clip
	movw	r0, #N_NEED
	cmp	r6, r0
	blo	.Lpt_out
	movs	r0, #P_OK
	b	.Lpt_done
.Lpt_clip:
	movs	r0, #P_CLIP
.Lpt_done:
	bl	amp_done
.Lpt_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Lpt_fs:
	.word	F_FS

@ ----------------------------------------------------------------------------
@ amp_done - r0 = the point's result (P_*): lost ends the sweep; an ok point with both amplitudes
@   200..2047.5 written (room for the factory and end records kept: else AW_FULL); then amp_next.
@   Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_done, %function
amp_done:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0
	cmp	r6, #P_LOST
	beq	.Ldn_lost
	cmp	r6, #P_OK
	bne	.Ldn_next
	vldr	s0, [r4, #AM_RAV]
	vldr	s1, [r4, #AM_RAI]
	vldr	s2, .Ldn_200
	vldr	s3, .Ldn_fs
	vcmp.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	blt	.Ldn_next
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	blt	.Ldn_next
	vcmp.f32	s0, s3
	vmrs	APSR_nzcv, fpscr
	bgt	.Ldn_next
	vcmp.f32	s1, s3
	vmrs	APSR_nzcv, fpscr
	bgt	.Ldn_next
	bl	pool_room		@ the point, the factory and end records
	cmp	r0, #0
	beq	.Ldn_full
	vldr	s0, [r4, #AM_RAV]
	vldr	s1, [r4, #AM_RAI]
	vldr	s2, .Ldn_2
	vmul.f32	s0, s0, s2
	vmul.f32	s1, s1, s2
	vcvtr.u32.f32	s0, s0	@ rounded, <= 4095
	vcvtr.u32.f32	s1, s1
	vmov	r1, s0
	vmov	r0, s1
	lsls	r1, r1, #3
	lsls	r0, r0, #19
	orrs	r1, r1, r0		@ word 1
	ldr	r0, [r4, #AM_CELL]	@ word 0: cell byte, part, fi, index | phase << 4
	uxtb	r2, r0			@ c5
	ubfx	r3, r0, #8, #8
	orr	r2, r2, r3, lsl #3	@ c6
	ubfx	r3, r0, #16, #8
	orr	r2, r2, r3, lsl #6	@ c8
	ldr	r0, [r4, #AM_PART]
	orr	r2, r2, r0, lsl #8
	ldr	r0, [r4, #AM_FSTEP]
	ldr	r3, =amp_fis
	ldrb	r0, [r3, r0]
	orr	r2, r2, r0, lsl #16
	ldr	r0, [r4, #AM_K]
	ldr	r3, [r4, #AM_PH]
	orr	r0, r0, r3, lsl #4
	orr	r0, r2, r0, lsl #24
	ldr	r2, [r4, #AM_RZR]
	ldr	r3, [r4, #AM_RZI]
	bl	pool_put
	cmp	r0, #FL_OK
	bne	.Ldn_flash
	cbz	r1, .Ldn_next		@ outside the record format: left out
	ldr	r0, [r4, #AM_KEPT]
	adds	r0, r0, #1
	str	r0, [r4, #AM_KEPT]
.Ldn_next:
	mov	r0, r6
	bl	amp_next
	b	.Ldn_out
.Ldn_lost:
	movs	r0, #AW_LOST
	b	.Ldn_end
.Ldn_full:
	movs	r0, #AW_FULL
	b	.Ldn_end
.Ldn_flash:
	movs	r0, #AW_FLASH
.Ldn_end:
	bl	amp_end
.Ldn_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Ldn_200:
	.word	F_200
.Ldn_fs:
	.word	F_FS
.Ldn_2:
	.word	F_2

@ ----------------------------------------------------------------------------
@ amp_next - r0 = the point's result (P_OK, P_OVL, P_CLIP): the next point of the cell, the next
@   cell, the next frequency, or the resistor's end (file header). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_next, %function
amp_next:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0			@ r6 = result
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_100
	beq	.Lnx_cell		@ 100 Hz: the probe only
	ldr	r0, [r4, #AM_PH]
	cmp	r0, #1
	beq	.Lnx_up
	bhi	.Lnx_down
	@ the probe
	cmp	r6, #P_OK
	bne	.Lnx_pfail
	vldr	s0, [r4, #AM_RAV]
	vldr	s1, [r4, #AM_RAI]
	vcmp.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s1		@ s0 = the smaller amplitude at 0.2 V
	vldr	s2, .Lnx_pred
	ldr	r3, =amp_ladder
	movs	r5, #0			@ r5 = k
.Lnx_scan:
	cmp	r5, #K_PROBE
	beq	.Lnx_skip
	add	r0, r3, r5, lsl #2
	vldr	s1, [r0]
	vmul.f32	s1, s1, s0
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bge	.Lnx_low		@ predicted >= 204 counts
.Lnx_skip:
	adds	r5, r5, #1
	cmp	r5, #NLAD
	blo	.Lnx_scan
	b	.Lnx_cell		@ no drive reaches 200 counts
.Lnx_low:
	str	r5, [r4, #AM_LOW]
	str	r5, [r4, #AM_K]
	movs	r0, #1
	str	r0, [r4, #AM_PRB]
	str	r0, [r4, #AM_PH]
	movs	r0, #K_PROBE
	str	r0, [r4, #AM_TOP]
	b	.Lnx_go
.Lnx_pfail:
	movs	r0, #0			@ probe overloaded / clipped: from the first drive, as the script
	str	r0, [r4, #AM_PRB]
	str	r0, [r4, #AM_LOW]
	str	r0, [r4, #AM_K]
	movs	r0, #1
	str	r0, [r4, #AM_PH]
	b	.Lnx_go
.Lnx_up:
	cmp	r6, #P_OK
	bne	.Lnx_turn		@ overload / clip: the top is reached
	ldr	r0, [r4, #AM_K]
	str	r0, [r4, #AM_TOP]
	adds	r0, r0, #1
	cmp	r0, #K_PROBE
	bne	1f
	ldr	r1, [r4, #AM_PRB]
	cbz	r1, 1f
	str	r0, [r4, #AM_TOP]	@ the probe's drive is measured already (ok): the top so far
	adds	r0, r0, #1
1:	cmp	r0, #NLAD
	bhs	.Lnx_turn
	str	r0, [r4, #AM_K]
	b	.Lnx_go
.Lnx_turn:
	ldr	r0, [r4, #AM_TOP]
	subs	r0, r0, #3
	movs	r1, #2
	str	r1, [r4, #AM_PH]
	b	.Lnx_dk
.Lnx_down:
	ldr	r0, [r4, #AM_K]
	subs	r0, r0, #3
.Lnx_dk:
	ldr	r1, [r4, #AM_LOW]
	cmp	r0, r1
	blt	.Lnx_cell		@ below the lowest usable drive (or the top was never ok)
	str	r0, [r4, #AM_K]
.Lnx_go:
	bl	amp_go_k
	b	.Lnx_out
.Lnx_cell:
	ldr	r0, [r4, #AM_CI]
	adds	r0, r0, #1
	str	r0, [r4, #AM_CI]
	ldr	r1, [r4, #AM_NC]
	cmp	r0, r1
	bhs	.Lnx_freq
	bl	amp_cell_start
	b	.Lnx_out
.Lnx_freq:
	ldr	r0, [r4, #AM_KOPT]
	tst	r0, #KO_1K
	bne	.Lnx_end		@ a precision part: 1 kHz only, no factory record
	ldr	r0, [r4, #AM_FSTEP]
	adds	r0, r0, #1
	str	r0, [r4, #AM_FSTEP]
	cmp	r0, #NFSTEP
	bhs	.Lnx_fin
	bl	amp_freq_go
	b	.Lnx_out
.Lnx_fin:
	ldr	r0, [r4, #AM_FG]	@ the factory-readings record (room kept by every point)
	ubfx	r0, r0, #1, #3		@ byte 0: GAIN applied at 10 kHz / 100 kHz / 100 Hz
	ldr	r1, [r4, #AM_PART]
	orr	r0, r0, r1, lsl #8
	orr	r0, r0, #0xFF << 16	@ byte 2 0xFF: no frequency index (not a point)
	orr	r0, r0, #REC_FAC_TAG << 24
	ldr	r1, [r4, #AM_FV + 4]
	ldr	r2, [r4, #AM_FV + 8]
	ldr	r3, [r4, #AM_FV + 12]
	bl	pool_put
	cmp	r0, #FL_OK
	bne	.Lnx_flash
.Lnx_end:
	ldr	r0, [r4, #AM_PART]	@ the end record (the copy is complete with it)
	lsls	r0, r0, #8
	ldr	r1, [r4, #AM_KOPT]	@ flags: bits 0, 1 and the tolerance code in 4..6
	and	r1, r1, #7
	ldr	r2, [r4, #AM_FL]
	orr	r1, r2, r1, lsl #4
	ldr	r2, [r4, #AM_KOPT]
	tst	r2, #KO_LINK
	it	ne
	orrne	r1, r1, #FL_LINK	@ a link part: its own 1 kHz phase (fit.s)
	orr	r0, r0, r1, lsl #16
	orr	r0, r0, #REC_END_TAG << 24
	ldr	r1, [r4, #AM_KEPT]
	ldr	r2, [r4, #AM_FAC]
	ldr	r3, [r4, #AM_KNOWN]
	bl	pool_put
	cmp	r0, #FL_OK
	bne	.Lnx_flash
	movs	r0, #AW_DONE
	bl	amp_end
	b	.Lnx_out
.Lnx_flash:
	movs	r0, #AW_FLASH
	bl	amp_end
.Lnx_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Lnx_pred:
	.word	F_PRED

	.ltorg

@ ----------------------------------------------------------------------------
@ amp_end - r0 = why (AW_*): the lock and the test amplitude released, idle, the copy closed and
@   the pool's table read again (pool_end), the settings back; after a finished resistor the
@   coverage masks. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_end, %function
amp_end:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	str	r0, [r4, #AM_WHY]
	bl	amp_unlock
	movs	r0, #0
	str	r0, [r4, #AM_ST]
	str	r0, [r4, #AM_KNOWN]	@ known value and precision options: used once
	str	r0, [r4, #AM_KOPT]
	bl	pool_end
	bl	amp_restore
	ldr	r0, [r4, #AM_WHY]
	cmp	r0, #AW_DONE
	bne	.Len_out
	bl	amp_cover
.Len_out:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_cover - the coverage masks from the records of finished resistors at 1 kHz (fi 2):
@   AM_COV6 bit c8 x 8 + c6 and AM_COV5 bit c5 with >= 3 points, AM_LINK bit i when one resistor
@   has >= 3 points on range i and on i + 1; AM_FIN bit p for the parts with a complete copy
@   (recs.s RC_FIN; the table read by pool_scan). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.global	amp_cover		@ also ampui.s
	.thumb_func
	.type	amp_cover, %function
amp_cover:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AMP
	add	r0, r4, #AM_CNTP
	movs	r1, #0
	movs	r2, #(AM_END - AM_CNTP) / 4
1:	str	r1, [r0], #4
	subs	r2, r2, #1
	bne	1b
	ldr	r6, =OWN_REC
	ldr	r6, [r6, #RC_FIN]	@ r6 = finished parts
	str	r6, [r4, #AM_FIN]
	bl	pool_first
	mov	r7, r0			@ r7 = cursor
.Lcv_pt:
	cmp	r7, #0
	beq	.Lcv_masks
	mov	r0, r7
	bl	pool_read
	mov	r7, r1
	ldr	r0, [r0]
	lsrs	r1, r0, #24
	cmp	r1, #REC_END_TAG
	beq	.Lcv_pt
	ubfx	r1, r0, #16, #8
	cmp	r1, #2
	bne	.Lcv_pt			@ 1 kHz only
	ubfx	r1, r0, #8, #8		@ part
	cmp	r1, #32
	bhs	.Lcv_pt
	lsr	r2, r6, r1
	tst	r2, #1
	beq	.Lcv_pt			@ not finished
	ubfx	r2, r0, #6, #2		@ c8
	ubfx	r3, r0, #3, #3		@ c6
	and	r0, r0, #7		@ c5
	add	r8, r4, #AM_CNTP
	add	r8, r8, r1, lsl #2
	ldrb	r12, [r8, r2]
	cmp	r12, #255
	it	lo
	addlo	r12, r12, #1
	strb	r12, [r8, r2]
	add	r8, r4, #AM_CNT6
	add	r3, r3, r2, lsl #3
	ldrb	r12, [r8, r3]
	cmp	r12, #255
	it	lo
	addlo	r12, r12, #1
	strb	r12, [r8, r3]
	add	r8, r4, #AM_CNT5
	ldrb	r12, [r8, r0]
	cmp	r12, #255
	it	lo
	addlo	r12, r12, #1
	strb	r12, [r8, r0]
	b	.Lcv_pt
.Lcv_masks:
	movs	r0, #0			@ COV6
	add	r8, r4, #AM_CNT6
	movs	r1, #0
2:	ldrb	r2, [r8, r1]
	cmp	r2, #3
	itt	hs
	movhs	r3, #1
	lslhs	r3, r3, r1
	it	hs
	orrhs	r0, r0, r3
	adds	r1, r1, #1
	cmp	r1, #32
	blo	2b
	str	r0, [r4, #AM_COV6]
	movs	r0, #0			@ COV5
	add	r8, r4, #AM_CNT5
	movs	r1, #0
3:	ldrb	r2, [r8, r1]
	cmp	r2, #3
	itt	hs
	movhs	r3, #1
	lslhs	r3, r3, r1
	it	hs
	orrhs	r0, r0, r3
	adds	r1, r1, #1
	cmp	r1, #8
	blo	3b
	str	r0, [r4, #AM_COV5]
	movs	r0, #0			@ LINK
	add	r8, r4, #AM_CNTP
	movs	r1, #0			@ part
4:	movs	r2, #0			@ range i
5:	add	r3, r8, r1, lsl #2
	ldrb	r12, [r3, r2]
	cmp	r12, #3
	blo	6f
	adds	r3, r3, #1
	ldrb	r12, [r3, r2]
	cmp	r12, #3
	blo	6f
	movs	r3, #1
	lsls	r3, r3, r2
	orrs	r0, r0, r3
6:	adds	r2, r2, #1
	cmp	r2, #3
	blo	5b
	adds	r1, r1, #1
	cmp	r1, #32
	blo	4b
	str	r0, [r4, #AM_LINK]
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ============================================================================
@ Tables
@ ============================================================================
	.section .rodata.own.amp,"a",%progbits
	.p2align 2
@ zombu4's ocal_run LADDER as amp_sweep.py: round(0.05 x 2^(m / 3), 6), m 0..13, then 1.1 (f32)
amp_ladder:
	.word	0x3D4CCCCD, 0x3D81040C, 0x3DA28CBD, 0x3DCCCCCD, 0x3E01040C
	.word	0x3E228CBD, 0x3E4CCCCD, 0x3E81040C, 0x3EA28CBD, 0x3ECCCCCD
	.word	0x3F01040C, 0x3F228CBD, 0x3F4CCCCD, 0x3F810414, 0x3F8CCCCD
@ the frequency steps: Hz and frequency index
amp_freqs:
	.word	1000, 10000, 100000, 100
amp_fis:
	.byte	2, 3, 4, 0
@ cells_around after the auto cell, entry by entry: c5 -1 / +1, c6 -1 / +1, c8 -1 with c6 +0..+3,
@ c8 +1 with c6 -0..-3, then c5 -2 with c6 -1 (E_C50: only onto c5 0) (signed bytes: d5, d6, d8)
amp_d5:
	.byte	-1, 1, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   -2
amp_d6:
	.byte	0, 0, -1, 1,   0, 1, 2, 3,   0, -1, -2, -3,   -1
amp_d8:
	.byte	0, 0, 0, 0,   -1, -1, -1, -1,   1, 1, 1, 1,   0
