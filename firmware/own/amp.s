@ Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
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
@ - settle: the window's |Z_nom| (the raw record, unlocked, 1 kHz) averaged over 5 s blocks; a block
@   with no usable window, or a change of the cell, starts again. Settled when the newest block
@   differs from the one 20 s before by < 30 ppm, or (1.02.76) by less than the blocks' own scatter
@   and 300 ppm; from F_ZHI (50 k) up at 1 V, from the first block on; after 5 min it starts anyway with flag bit 0
@   ("not settled"), or ends with AW_NOPART when no block was ever filled.
@ - steps (amp_freqs / amp_fis): 0..2 = 1 kHz, 10 kHz, 100 kHz (ladder sweep per cell), 3..9 =
@   100 Hz, 20 Hz, 50 Hz, 20 kHz, 30 kHz, 50 kHz, 70 kHz (one point per entry; 100 Hz like the others since
@   1.02.80: at 0.2 V only, the V code 7 and c8 0 c6 0 cells got none), 10..13 = the offset pass at 100 Hz, 1 kHz, 10 kHz, 100 kHz (B4, below), 14 = the 1 kHz
@   recheck. Per step: lock released, the frequency set; the auto cell =
@   the first 3 usable windows on one cell after the change, found at 0.2, 0.1, 0.6, 1.0, 1.1 and
@   0.05 V (the highest gains, 1.02.80) in turn (V_LEVEL, T_AUTO each; only 0.2 V in steps 0..3 is required), then 0.2 V again.
@   Cells of steps 0..3 as amp_sweep.py cells_around the 0.2 V auto cell (0..2): auto, c5 -1 / +1, c6 -1
@   / +1, c8 -1 with c6 +0..+3 (+4 from c8 1 / 2: the offset's headroom rule of meas.s uses it), c8 +1 with c6 -0..-3, and for an auto c5 of 2 also c5 0 with c6
@   -1 (fix A 2026-12-20: the V gain autorange takes at 0.6 V, never locked before) (codes in
@   range only), then the other levels' auto cells (at most NL1_MAX). Step 0 keeps each cell's
@   usable drives (AM_L1: k = top - 1, low). Steps 3..9: each level's auto cell at that level's
@   ladder drive, then every AM_L1 cell at its k (the same cell and drive as at 1 kHz). One-point
@   entries: overload / clip -> one drive lower while >= low.
@ - offset pass (B4, lyrc802 2026-12-21; design 3e): offset 0.5 V on (V_BIAS), the DC wait, the auto
@   cells at 0.2, 0.1 and 0.35 V (below 30 ohm 0.05 V) WITH the offset (what a user gets; amp_levelo), each at its ladder drive
@   (6 / 3 / 8, no drive step: on / off pairs at one drive); three passes over them: offset on, off, on,
@   each after its DC wait. A failed point (overload, clip, lost) is taken again in the same locked cell for
@   up to T_OFS (a change of the V gain moves the DC, which settles in 10..20 s and clips until then:
@   1.02.80), then skipped. No cell found at a level: the one of the offset step before. Offset-on points are stored with fi
@   11..14 (100 Hz, 1 kHz, 10 kHz, 100 kHz; today's readers ignore them), the offset-off ones as
@   ordinary points. The DC wait (AS_DC, amp_dcw): after any change of V_BIAS (also the recheck's
@   step back to 0) until meas.s has seen the change (MO_BIAS) and its S4.4 wait ended (MF_BIASP 0:
@   DC midpoints steady, or its 30 s bound), at most T_DC; unlocked meanwhile. view.s vw_bauto
@   leaves the offset alone while a sweep runs.
@ - reference readings (1.02.71): the resistor and the meter drift 70..170 ppm in |Z| over a run.
@   Before step 0's first cell (1.02.76; before: its first probe) the reference Z0 is read at 1 kHz
@   and stored as read (fi 15, the copy's first record): from F_ZHI (50 k) up in 1 V's auto cell at
@   1 V (5 x less noise than 0.2 V), else, or when that reading fails, in 0.2 V's at 0.2 V (no
@   self-heating of low parts). Between two cells of steps 0..9, T_REF after the last one, and as
@   step 14 it is read again (amp_ref), stored the same way; the fits smooth these (recs.s
@   pool_rdc); every point after it is stored x AM_SCL = |Z0| / |Z now|, so the fits see a
@   resistor that stands still. |Z| more than 1000 ppm from Z0 (or no reading) REF_TRY times in a
@   row: a clip or the resistor moved, the sweep ends AW_MOVED (never a good one: AW_LOST); ampui.s then starts it over by itself, once (au_over).
@   The known value goes into the end record x the last AM_SCL (it is the settled resistor's).
@ - pause: a run ended by Pause, the power key or a left screen, with its first reference read, keeps its
@   place (amp_hold: the last reference stored once more, so that the drift curve of the points before the pause ends there;
@   recs.s pool_hold). amp_resume, hours or days later: the settle check, then the reference in the same cell at the same
@   drive. |Z| within 500 ppm of the last one before the pause (F_RES2: its own noise is 10..50 ppm, but the room's warmth moves
@   an ordinary resistor up to 0.05 %: that is scaled out as any drift, AM_SCL) and from 50 k up the stray capacitance within
@   F_BMOVE: the run goes on with the very point it was in (amp_refend; the auto search and the offset steps: the step
@   again). Else, after REF_TRY tries, or not settled in 5 min: AW_DIFF, the place stays held (ampui.s DIFF).
@ - per cell of a sweep: 0.2 V first (the probe). Usable: the lowest ladder
@   drive k (not the probe's) whose predicted smaller amplitude min(A_V, A_I) x L[k] / 0.2 >=
@   204 counts, then up (the probe's drive skipped) to the first overload / clip or the ladder's
@   end; then down on every third drive from the top - 3 while k >= that lowest drive (the
@   script's down pass). Probe overloaded / clipped: from the
@   ladder's first drive up, down to it, like the script. The ladder: 0.05 x 2^(m / 3), m 0..13,
@   then 1.1 V (zombu4's ocal_run LADDER, rounded to 6 decimals as the script); step 8 is 0.3 V, FNIRSI's own (was 0.31748).
@ - one point: GC_LOCK = the cell, GC_DAMP = the drive (meas_restart_dac when the drive
@   changes; both before the next acquisition, so no other state is ever driven). A window is the
@   point's when its number is above the one at the change, RW_TAMP = the drive and its codes are
@   the cell. Started when its N is not above the N before (a window only grows until it restarts;
@   the script's "below" misses a restart that lands on the same N, 256 / 512) or the N at the
@   change was below 300. A started window with N > 0 and a finite Z is taken (the last one counts). Ends:
@   N >= 3000 or the adaptive stop (ok: blocks of >= 64 samples between taken windows give the
@   per-sample variance; done when 8 blocks say the window mean is within ~10 ppm / 10 urad,
@   amp_seacc / amp_seok), 12 s after the change (ok with a window taken, else lost: treated as an
@   overload, one drive lower or the next entry; LOST_MAX in a row end the sweep AW_LOST. v1.02.75), overload flags 0 + 1 with N 0 for 1.5 s (overload) or T_BURST without a
@   window taken but an overload noted (GC_RFL bit 1: hum on top of the signal clips in bursts, each
@   burst starts meas.s's settle time again and no window closes; 2.2 M at 30 kHz; v1.02.75), clip: ADC max >= 4094 or min
@   <= 1, flags bit 0 / 2 (not on the first window taken: they cover the time before it), or
@   A_V / A_I > 2047.5 counts. (No limit on ADC3's p-p: eng_meas.c's is mostly noise; its ranging
@   works out the volts.) Kept (written) when ok and both A_V and A_I within 200..2047.5.
@ - after the last step the factory-readings record (step 6), the end record, settings back, the coverage masks (amp_cover).
@ - Stop: any key and a USB lock release (gc_key sets AM_KEY), screen not 1, a
@   calibration, the power-off path, no acquisition for 1.5 s (stall): the lock and the test
@   amplitude released, the settings back, AM_WHY says why. Every test runs at every pass and no
@   step waits inside a pass, so a Stop takes effect at the next main-loop pass.
@
@ Records (the 16-byte form; recs.s stores them as 12 bytes and gives them back in this form, part by
@   part; a part counts only with its complete copy, the last one of a redo; AM_NPART = the part the
@   caller (ampui.s) sets before amp_start):
@   point: byte 0 cell c5 | c6 << 3 | c8 << 6, byte 1 part, byte 2 fi (0 100 Hz, 2 1 kHz, 3
@   10 kHz, 4 100 kHz, 5..10 20 Hz, 50 Hz, 20 kHz, 30 kHz, 50 kHz, 70 kHz, 11..14 offset 0.5 V on at
@   100 Hz, 1 kHz, 10 kHz, 100 kHz), byte 3 ladder index | phase << 4 (0 probe, 1 up, 2 down); word 1 A_V2 << 3
@   | A_I2 << 19 (A_V2, A_I2 = the raw record's means in counts x 2, rounded: word 1 / 16 = the
@   counts, the axis of the curves); words 2, 3 Z_nom re, im (f32, the raw record's). end of a resistor:
@   byte 1 part, byte 2 flags (bit 0 not settled, bit 1 a GAIN was applied at the settle end, bit 2
@   a link part, bit 3 ladder step 8 was 0.3 V (before 2026-12-25 0.31748), bits 4..6 the tolerance code of a known value: 0 measured, 1..4 = 0.1 / 0.05 /
@   0.02 / 0.01 %, bit 7 always set since 1.02.68: parts of older runs lack it), byte 3 0xF0; word 1 the points kept; word 2 the |Z| shown at the settle end
@   (V_Z, f32); word 3 the known value AM_KNOWN (f32, 0 none).
@   A precision part (word 3 not 0) is one of the 7 resistors, swept like any other (1.02.71).
@   A link part (AM_KOPT bit 4, 1.02.57; the 120k / 470k / 2.2M since 1.02.68, swept like any other
@   part) has end record flags bit 2 (fit.s: its own 1 kHz phase constant = its stray C).
@   factory readings (step 6, written just before the end record): byte 0 bit 0 / 1 / 2 a GAIN was
@   applied at 10 kHz / 100 kHz / 100 Hz, byte 1 part, byte 2 0xFF, byte 3 0xF1; words 1..3 the |Z|
@   shown (V_Z, f32) when the auto cell was found at 10 kHz, 100 kHz, 100 Hz (0.2 V); 0xFFFFFFFF
@   none. A point is written only with room left for the factory and end records (pool_room).

@ Never-brick: this file erases and programs nothing itself; recs.s does it through the save.s
@ gate (check_never_brick A7 covers both files).
@ RAM written: OWN_AMP (own.inc; inside OWN_GC's unused end), GC_LOCK / GC_DAMP of OWN_GC,
@ the vendor words of the frequency, level, bias, speed and range, OWN_MAN MN_ON, OWN_STAGE
@ (amp_stage_fix, inside a save). Calling convention: AAPCS; r0..r3, r12, s0..s15 clobbered.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"
	.include "own/ctl.inc"

	.equ	NDELTA,		14		@ amp_d5 / d6 / d8 entries
	.equ	NLVL,		6		@ auto search levels (amp_levels)
@ ---- OWN_AMP offsets (AM_KEY 0x00, AM_ST 0x04 in own.inc) ----
						@ 0x08 AM_WHY (own.inc): why the last run ended (AW_*)
	.equ	AM_PART,	0x0C		@ part number of the resistor in progress
	.equ	AM_NPART,	0x10		@ part number of the next resistor
	.equ	AM_RFC,		0x14		@ the reference readings' cell and ladder drive (step 0's search)
	.equ	AM_RFK,		0x18
	.equ	AM_FSTEP,	0x1C		@ step 0..14 (amp_freqs)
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
	.equ	AM_ACL,		0xE8		@ auto cell per level (NLVL words; -1 none)
	.equ	AM_OP,		0x100		@ offset pass: 0 on, 1 off, 2 on
	.equ	AM_DCN,		0x104		@ after the DC wait: DCN_FREQ the step's start, DCN_CELLS the list
	.equ	AM_REF,		0x108		@ 1: the point in progress is a reference reading (ampui.s too)
	.equ	AM_SCL,		0x10C		@ |Z0| / |Z| of the last one (f32): the points' factor
	.equ	AM_TREF,	0x110		@ its tick
	.equ	AM_NLOST,	0x114		@ lost points in a row (outside the offset pass)
	.equ	AM_TOF,		0x118		@ tick of the entry's first try (offset pass)
	.equ	AM_CNTP,	0x120		@ amp_cover counts: per part (32) and c8 (4), bytes
	.equ	AM_CNT6,	0x1A0		@   per c8 x 8 + c6 (32 bytes)
	.equ	AM_CNT5,	0x1C0		@   per c5 (8 bytes)
	.equ	AM_FAC,		0x1C8		@ |Z| shown at 0.2 V, 1 kHz: when the settle check ended, from F_ZHI up in step 0's search (f32; end record word 2)
	.equ	AM_KNOWN,	0x1CC		@ known value of the resistor (f32, 0 none; set before amp_start,
						@   end record word 3, then 0)
	.equ	AM_FV,		0x1D0		@ |Z| shown when the auto cell was found, per frequency step
						@   (f32 x 4; step 6 factory-point check: F1 record)
	.equ	AM_FG,		0x1E0		@ bit step: a GAIN was applied to that reading
	.equ	AM_KOPT,	0x1E4		@ precision part (set with AM_KNOWN before amp_start, then 0):
						@   bits 0..2 tolerance code (end record flags bits 4..6),
						@   bit 4 a link part (end record flags bit 2)
	.equ	AM_COVEND,	0x1E8		@ amp_cover clears AM_CNTP..here
	.equ	AM_LI,		0x1E8		@ auto search: level index 0..5 (amp_levels)
	.equ	AM_TRIM,	0x1EC		@ the point's drive is the ladder's x this (f32; 0 = the ladder's own)
	.equ	AM_TRN,		0x1F0		@   how often lowered in this point
	.equ	AM_PB,		0x1F4		@ Im Z / |Z|^2 of the last good reference reading (f32, 0 none)
	.equ	AM_RES,		0x1F8		@ going on after a pause, until the reference is found the same: the held page
						@   (recs.s pool_reopen); 0 not (ampui.s too)
						@ 0x1FC AM_SELF (own.inc): eng_self.c's run
	.equ	AM_PZR,		0x200		@ recheck reference: step 0's first probe, Z re, im (f32; re 0 none)
	.equ	AM_PZI,		0x204
	.equ	AM_RETRY,	0x208		@ reference readings in a row that were off
	.equ	AM_ZIR,		0x20C		@ adaptive stop: conj(Z0) / |Z0|^2 (f32)
	.equ	AM_ZII,		0x210
	.equ	AM_NP,		0x214		@   N at the last block
	.equ	AM_UPR,		0x218		@   u = Z / Z0 - 1 at the last block (f32)
	.equ	AM_UPI,		0x21C
	.equ	AM_S0,		0x220		@   sum n (f32)
	.equ	AM_S1R,		0x224		@   sum n d (f32)
	.equ	AM_S1I,		0x228
	.equ	AM_S2,		0x22C		@   sum n |d|^2 (f32)
	.equ	AM_J,		0x230		@   blocks
	.equ	AM_NL1,		0x234		@ entries in AM_L1
	.equ	NCELL_MAX,	NLVL + NL1_MAX	@ AM_CELLS: steps 3..9 = the level points + AM_L1
	.equ	NL1_MAX,	NDELTA + NLVL	@ the auto cell, its neighbours, the other level cells
	.equ	AM_CELLS,	0x238		@ NCELL_MAX entries: cell c5 | c6 << 8 | c8 << 16 | k << 24 | low << 28
	.equ	AM_L1,		AM_CELLS + 4 * NCELL_MAX	@ the 1 kHz list (step 0), NL1_MAX entries, same form
	.equ	AM_END,		AM_L1 + 4 * NL1_MAX
	.if	(AM_OP != 0x100) || (AM_DCN != 0x104) || (AM_REF != 0x108) || (AM_RES != 0x1F8) || (AM_PZR != 0x200) || (AM_ACL + 4 * NLVL > AM_OP)
	.error	"amp.s: ampui.s has other offsets of AM_OP / AM_DCN / AM_REF / AM_RES / AM_PZR"
	.endif
	.if	(AM_PART != 0x0C) || (AM_FSTEP != 0x1C) || (AM_RFC != 0x14) || (AM_RFK != 0x18) || (AM_REF != 0x108) || (AM_END > AM_SELFR)
	.error	"amp.s: eng_self.c has other offsets"
	.endif
	.if	AM_END > AMP_SIZE
	.error	"amp.s: the state does not fit AMP_SIZE"
	.endif

@ states, reasons, answers, point results
	.equ	AS_AUTO,	2
	.equ	AS_POINT,	3
	.equ	AS_DC,		4		@ the DC wait after an offset change (amp_dcw)
	.equ	DCN_FREQ,	0
	.equ	DCN_CELLS,	1
	.equ	DCN_SELF,	2		@ eng_self.c goes on (ne_self_again)
	.equ	MO_BIAS,	0x1C		@ OWN_MEAS: the bias meas.s has seen (meas.s MO_BIAS)
	.equ	AW_DONE,	1		@ the resistor is finished
	.equ	AW_STOP,	2		@ a key or a USB lock release
	.equ	AW_LEFT,	3		@ screen not 1, a calibration, the power-off path
	.equ	AW_STALL,	4		@ no acquisition for 1.5 s
	.equ	AW_LOST,	5		@ LOST_MAX points in a row without a window within 12 s
	.equ	AW_NOAUTO,	6		@ no steady cell within 20 s after a frequency change
	.equ	AW_NOPART,	7		@ no usable reading in 5 min of settling
	.equ	AW_FLASH,	8		@ an erase or a program failed
	.equ	AW_FULL,	9		@ no room for another point
	.equ	AW_CLIP,	32		@ + 1..3: ne_clips.why
	.equ	AW_MOVED,	17		@ the reference reading moved > 1000 ppm (10..16: fit.s)
	.equ	AW_DIFF,	18		@ after a pause: the resistor does not read the same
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
	.equ	SELF_MARK,	0x51		@ byte 0 of an end record (eng_self.c SF_MARK, ampui.s)
	.equ	REC_FAC_TAG,	0xF1		@ byte 3 of a factory-readings record
	.equ	KO_LINK,	16		@ AM_KOPT: a link part (end record flags bit 2)
	.equ	FL_LINK,	4		@ end record flags: a link part
	.equ	FL_LEADS,	8		@ AM_FL and end record flags: the leads moved (amp_refchk)
	.equ	FL_03V,		8		@ end record flags: ladder step 8 was 0.3 V
	.equ	FL_W7,		0x80		@ end record flags: written by 1.02.68 or later (7-part wizard)
	.equ	E_C50,		NDELTA - 1	@ the last entry: kept only when it lands on c5 0
	.equ	E_C4U,		8		@ the entry c8 -1 c6 +4: not from c8 3
	.equ	NLVLO,		3		@ in the offset pass (amp_levelo)
	.equ	NLAD,		15		@ ladder drives
	.equ	K_PROBE,	6		@ 0.2 V
	.equ	K_NONE,		15		@ AM_L1: no ok point going up
	.equ	NFSTEP,		15		@ steps (amp_freqs)
	.equ	FSTEP_100,	3		@ 100 Hz; from here one point per entry
	.equ	FSTEP_NODE,	4		@ the in-between nodes 4..9
	.equ	FSTEP_OFS,	10		@ the offset pass 10..13
	.equ	FSTEP_CHK,	14		@ the 1 kHz recheck
	.equ	FI_ON,		11		@ fi of the first offset-on step's points
	.equ	F_BIAS05,	0x3F000000	@ 0.5 V offset (ctl.s tab_bias entry 1)
	.equ	T_DC,		35000		@ longest DC wait (meas.s's own bound is 30 s)
	.equ	T_OFS,		30000		@ offset pass: a failed point is tried again this long
	.equ	FI_REF,		15		@ fi of a stored reference reading
	.equ	T_REF,		90000		@ ms between reference readings
	.equ	LOST_MAX,	5		@ lost points in a row that end the sweep (AW_LOST)
	.equ	LV_1V,		3		@ amp_levels / AM_ACL: 1.0 V
	.equ	K_1V,		13		@ amp_ladder: 1.008 V
	.equ	F_ZLO,		0x41F00000	@ 30 Ohm
	.equ	F_ZHI,		0x47435000	@ 50e3 Ohm: settle check and references at 1 V from here up
	.equ	F_300PPM,	0x399D4952
	.equ	F_ZHI2,		0x4F1502F9	@ (50e3 Ohm)^2: from here up the reference readings watch the leads
	.equ	F_BMOVE,	0x2FACB5FC	@ 0.05 pF at 1 kHz, S (good runs: steps up to 0.03 pF)
	.equ	REF_TRY,	3
	.equ	N_NEED,		3000
	.equ	N_BLK,		64		@ adaptive stop: smallest block
	.equ	J_MIN,		8		@   blocks before it may stop
	.equ	N_FRESH,	300
	.equ	ADC_HI,		4094
	.equ	T_STALL,	1500
	.equ	T_OVL,		1500
	.equ	T_POINT,	12000
	.equ	T_BURST,	3000		@ no window and an overload noted: overload in bursts
	.equ	T_AUTO,		30000
	.equ	T_BLOCK,	5000
	.equ	T_SETTLE,	300000
	.equ	N_RING,		5
	.equ	F_0P2,		0x3E4CCCCD	@ 0.2 V
	.equ	F_FS,		0x44FFF000	@ 2047.5 counts
	.equ	F_200,		0x43480000	@ 200.0 counts
	.equ	F_PRED,		0x42233333	@ 40.8 = 204 counts x 0.2 V
	.equ	F_2,		0x40000000	@ 2.0
	.equ	F_30PPM,	0x37FBA882	@ 30e-6
	.equ	F_SE2,		0x2F5BE6FF	@ 2e-10: (10 ppm)^2 in |Z| plus (10 urad)^2 in phase
	.equ	F_DRIFT2,	0x3B03126F	@ 2e-3: |Z|^2 ratio limit (1000 ppm in |Z|)
	.equ	F_RES2,		0x3A83126F	@ 1e-3: |Z|^2 ratio limit after a pause (500 ppm in |Z|)
	.equ	F_1,		0x3F800000	@ 1.0

	.section .text.own.amp,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ amp_start - r0 = 1: a new calibration (a new run in the pool); 0: the next resistor of the run
@   in force. AM_NPART = its part (0..14, set by the caller; a part already stored is replaced
@   once the new copy is complete). Returns AR_OK (running), AR_BUSY (already running),
@   AR_NOTNOW (off screen 1, gc_busy refuses: a calibration, powered off, a job other than KEY,
@   a pending rewrite; USB holds a gain; the first page could not be written), AR_NONEW
@   (the next resistor without a run in the pool), AR_FULL (no page left, a bad part).
@ ----------------------------------------------------------------------------
	.global	amp_start
	.thumb_func
	.type	amp_start, %function
amp_start:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0
	bl	amp_ready
	cbnz	r0, .Lst_out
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
	bl	amp_init
	movs	r0, #AR_OK
	b	.Lst_out
.Lst_notnow:
	movs	r0, #AR_NOTNOW
	b	.Lst_out
.Lst_full:
	movs	r0, #AR_FULL
.Lst_out:
	pop	{r4, r5, r6, pc}

@ amp_ready - r4 = OWN_AMP -> r0 = AR_OK, AR_BUSY or AR_NOTNOW: may a sweep begin now.
	.thumb_func
	.type	amp_ready, %function
amp_ready:
	push	{r3, lr}
	ldr	r0, [r4, #AM_ST]
	cbnz	r0, 8f
	ldr	r0, =V_SCREEN
	ldr	r0, [r0]
	cmp	r0, #1
	bne	7f
	movs	r0, #1
	bl	gc_busy			@ the KEY job of a press over USB may still be active
	cbnz	r0, 7f
	ldr	r0, =OWN_GC
	ldr	r0, [r0, #GC_LOCK]
	cbz	r0, 9f
7:	movs	r0, #AR_NOTNOW		@ (also: a USB lock holds)
	pop	{r3, pc}
8:	movs	r0, #AR_BUSY
9:	pop	{r3, pc}

@ ----------------------------------------------------------------------------
@ amp_resume - the paused run of resistor AM_NPART goes on: its copy open again, OWN_AMP as it was but for the settings
@   recorded, the settle check. Returns as amp_start; AR_NONEW: nothing is held.
@ ----------------------------------------------------------------------------
	.global	amp_resume
	.thumb_func
	.type	amp_resume, %function
amp_resume:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	bl	amp_ready
	cbnz	r0, 9f
	ldr	r0, [r4, #AM_NPART]
	bl	pool_reopen
	movs	r5, r0			@ r5 = the held page
	itt	eq
	moveq	r0, #AR_NONEW
	beq	9f
	add	r2, r5, #HD_RAM
	movs	r1, #AM_PART
1:	ldr	r0, [r2, r1]
	cmp	r1, #AM_SFREQ
	blo	2f
	cmp	r1, #AM_REC
	bls	3f			@ the settings of now
2:	str	r0, [r4, r1]
3:	adds	r1, r1, #4
	cmp	r1, #AM_END
	blo	1b
	str	r5, [r4, #AM_RES]
	bl	amp_begin
	movs	r0, #AR_OK
9:	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ amp_init - the resistor from its start (amp_start): points, flags, AM_L1 and the recheck reference cleared, amp_begin.
@ amp_begin - the lock and the test amplitude released, step, settle ring and counts cleared,
@   the sweep's settings (amp_record), the settle check (AS_SETTLE). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_init, %function
amp_init:
	ldr	r1, =OWN_AMP
	movs	r0, #0
	str	r0, [r1, #AM_FG]
	str	r0, [r1, #AM_KEPT]
	str	r0, [r1, #AM_FL]
	str	r0, [r1, #AM_NL1]
	str	r0, [r1, #AM_PZR]
	str	r0, [r1, #AM_PB]
	str	r0, [r1, #AM_RES]
	mov	r0, #F_1
	str	r0, [r1, #AM_SCL]
	@ fall through to amp_begin

	.thumb_func
	.type	amp_begin, %function
amp_begin:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	bl	amp_unlock		@ also AM_DRV = 0
	movs	r0, #0
	str	r0, [r4, #AM_KEY]
	str	r0, [r4, #AM_WHY]
	str	r0, [r4, #AM_FSTEP]
	str	r0, [r4, #AM_RN]
	str	r0, [r4, #AM_BN]
	str	r0, [r4, #AM_BSUM]	@ +0.0
	str	r0, [r4, #AM_RETRY]
	str	r0, [r4, #AM_NLOST]
	str	r0, [r4, #AM_REF]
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
	ldr	r1, =OWN_GC + GC_RAW
	ldr	r0, [r1, #RW_WIN]
	str	r0, [r4, #AM_LASTW]
	movs	r0, #AS_SETTLE
	str	r0, [r4, #AM_ST]
	pop	{r4, pc}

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
	cmp	r0, #AS_CLIP
	bne	1f
	bl	ne_clip_step
	b	.Lsp_ret
1:
	cmp	r0, #AS_SETTLE
	bne	1f
	bl	amp_settle
	b	.Lsp_ret
1:	cmp	r0, #AS_AUTO
	bne	2f
	bl	amp_auto
	b	.Lsp_ret
2:	cmp	r0, #AS_DC
	bne	3f
	bl	amp_dcw
	b	.Lsp_ret
3:	bl	amp_point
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
@ amp_newwin - r0 = 1 when the raw record holds a window not looked at yet (AM_LASTW updated), else 0.
@ amp_valid - r0 = 1 when the raw record is a reading: N > 0, no overload since the previous
@   close (flags bit 1), Z re and im finite. Both change r0..r2 only.
@ amp_wcell - r0 = the raw record's codes c5 | c6 << 8 | c8 << 16. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_newwin, %function
amp_newwin:
	ldr	r1, =OWN_GC + GC_RAW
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
	ldr	r1, =OWN_GC + GC_RAW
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
	ldr	r1, =OWN_GC + GC_RAW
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
	ldr	r1, =OWN_GC + GC_RAW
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
	cmp	r0, #0
	beq	.Lse_empty
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vldr	s0, [r4, #AM_BSUM]
	vdiv.f32	s0, s0, s1	@ the block's mean
	ldr	r0, =V_LEVEL
	ldr	r0, [r0]
	cmp	r0, #F_1
	beq	3f
	ldr	r0, =F_ZHI
	vmov	s1, r0
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	blt	3f
	movs	r0, #LV_1V		@ from 50 k up the settle check runs at 1 V (less noise): once, anew
	bl	amp_level
	movs	r0, #0
	str	r0, [r4, #AM_RN]
	str	r0, [r4, #AM_BN]
	str	r0, [r4, #AM_BSUM]
	mvn	r0, #0
	str	r0, [r4, #AM_BCELL]
	b	.Lse_limit
3:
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
	vldr	s3, .Lse_300ppm		@ noisy (1.02.76): settled too when the change is within the blocks'
	vmul.f32	s3, s3, s1	@   own scatter (d^2 < sum (d_i - d / 4)^2 over the 4 differences: about
	vcmp.f32	s2, s3		@   2 sigma of noise alone), up to 300 ppm
	vmrs	APSR_nzcv, fpscr
	bge	.Lse_limit
	vsub.f32	s2, s0, s1
	vmov.f32	s3, #0.25
	vmul.f32	s3, s2, s3	@ d / 4
	vmul.f32	s2, s2, s2	@ d^2
	movs	r0, #4
2:	vldr	s4, [r1]
	vldr	s5, [r1, #4]
	adds	r1, r1, #4
	vsub.f32	s4, s5, s4
	vsub.f32	s4, s4, s3
	vmls.f32	s2, s4, s4
	subs	r0, r0, #1
	bne	2b
	vcmp.f32	s2, #0
	vmrs	APSR_nzcv, fpscr
	blt	.Lse_go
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
	ldr	r0, [r4, #AM_RES]
	cbnz	r0, .Lse_nopart		@ after a pause: not as steady as it was (AW_DIFF, amp_hold)
	ldr	r0, [r4, #AM_FL]
	orr	r0, r0, #1		@ not settled after 5 min: on anyway
	str	r0, [r4, #AM_FL]
.Lse_go:
	ldr	r0, [r4, #AM_RES]
	cbz	r0, 1f
	bl	amp_ref			@ after a pause: the reference says whether it is the same
	b	.Lse_out
1:
	ldr	r0, =V_Z
	ldr	r0, [r0]
	str	r0, [r4, #AM_FAC]	@ the reading shown now (factory path: gc_gain applies no GAIN while a sweep runs, 1.02.39)
	ldr	r0, =OWN_GC
	ldr	r0, [r0, #GC_FL]
	and	r0, r0, #1
	ldr	r1, [r4, #AM_FL]
	orr	r1, r1, r0, lsl #1	@ flag bit 1: a GAIN was applied
	str	r1, [r4, #AM_FL]
	ldr	r0, [r4, #AM_SELF]
	cbz	r0, 2f
	bl	ne_self_first		@ the self-calibration has its own list
	b	.Lse_out
2:	bl	amp_freq_go		@ AM_FSTEP 0: 1 kHz
	b	.Lse_out
.Lse_nopart:
	movs	r0, #AW_NOPART
	bl	amp_end
.Lse_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Lse_30ppm:
	.word	F_30PPM
.Lse_300ppm:
	.word	F_300PPM

@ ----------------------------------------------------------------------------
@ amp_freq_go - the lock and the test amplitude released, the frequency of AM_FSTEP set at 0.2 V,
@   the step's offset (amp_obias; a change: its DC wait first, amp_dc); then amp_freq_cont: the
@   auto-cell search starts (AS_AUTO, level 0); step 14 instead takes a reference
@   reading (amp_ref). Keep r4..r11.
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
	movs	r0, #0
	str	r0, [r4, #AM_LI]
	str	r0, [r4, #AM_OP]
	bl	amp_obias		@ r0 = the offset of this step
	ldr	r1, =V_BIAS
	ldr	r2, [r1]
	cmp	r0, r2
	beq	1f
	movs	r1, #DCN_FREQ
	bl	amp_dc			@ the offset changes: its DC wait, then amp_freq_cont
	pop	{r4, pc}
1:	movs	r0, #0
	bl	amp_level		@ 0.2 V, the restart (the normal table: no lock), the search state
	pop	{r4, lr}
	@ fall through to amp_freq_cont

	.thumb_func
	.type	amp_freq_cont, %function
amp_freq_cont:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_CHK
	beq	.Lfg_chk
	movs	r0, #AS_AUTO
	str	r0, [r4, #AM_ST]
	pop	{r4, pc}
.Lfg_chk:
	pop	{r4, lr}
	@ fall through to amp_ref

@ ----------------------------------------------------------------------------
@ amp_ref - a reference reading: cell AM_RFC at drive AM_RFK, 1 kHz (AM_REF 1; amp_done ends it).
@ amp_cell_due - entry AM_CI: a reference reading first when T_REF is over (steps 0..9, with a
@   reference), else amp_cell_start. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.global	amp_self_ref
	.thumb_func
	.type	amp_ref, %function
amp_self_ref:
amp_ref:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	movs	r0, #1
	str	r0, [r4, #AM_REF]
	movs	r0, #0
	str	r0, [r4, #AM_PH]
	ldr	r0, [r4, #AM_RFK]
	str	r0, [r4, #AM_K]
	mov	r0, #1000
	bl	amp_setf
	ldr	r0, [r4, #AM_RFC]
	ldr	r2, [r4, #AM_RFK]
	ldr	r1, =amp_ladder
	ldr	r1, [r1, r2, lsl #2]
	pop	{r4, lr}
	b	amp_go

@ amp_rfdef - the reference in the 0.2 V auto cell at 0.2 V. Changes r0, r1.
	.thumb_func
	.type	amp_rfdef, %function
amp_rfdef:
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_ACL]
	str	r0, [r1, #AM_RFC]
	movs	r0, #K_PROBE
	str	r0, [r1, #AM_RFK]
	bx	lr

@ amp_setf - r0 = Hz: the lock and the test amplitude released, the frequency, 0.2 V, the restart.
	.thumb_func
	.type	amp_setf, %function
amp_setf:
	push	{r4, lr}
	mov	r4, r0
	bl	amp_unlock
	ldr	r1, =V_FREQ
	str	r4, [r1]
	movs	r0, #0
	pop	{r4, lr}
	b	amp_level

	.thumb_func
	.type	amp_cell_due, %function
amp_cell_due:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_OFS
	bhs	1f			@ the offset pass compares on / off at one factor
	ldr	r0, [r4, #AM_PZR]
	cbz	r0, 2f			@ no reference yet: now, before step 0's first cell
	ldr	r0, [r4, #AM_TREF]
	bl	since
	ldr	r1, =T_REF
	cmp	r0, r1
	blo	1f
2:	pop	{r4, lr}
	b	amp_ref
1:	pop	{r4, lr}
	b	amp_cell_start

@ ----------------------------------------------------------------------------
@ amp_level - r0 = level index (amp_levels, from the offset pass on amp_levelo): V_LEVEL set, fn_08009f10, the snapshot; the auto search
@   from now (window number, count, cell, tick). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_level, %function
amp_level:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r2, [r4, #AM_FSTEP]
	ldr	r1, =amp_levels
	cmp	r2, #FSTEP_OFS
	blo	1f
	ldr	r1, =amp_levelo
	bl	amp_rlow
	it	lt
	addlt	r1, r1, #4 * NLVLO
1:	ldr	r0, [r1, r0, lsl #2]
	ldr	r1, =V_LEVEL
	str	r0, [r1]
	bl	fn_08009f10		@ the measurement restart
	movs	r0, #1
	bl	vw_msnap		@ our change is no change by hand
	bl	amp_arm
	pop	{r4, pc}

@ amp_rlow - lt when the part is below F_ZLO: the second row of the offset pass's levels and drives. r4 = OWN_AMP. Changes r2, r3.
	.thumb_func
	.type	amp_rlow, %function
amp_rlow:
	ldr	r2, [r4, #AM_FV]	@ |Z| at 0.2 V, 1 kHz (step 0)
	ldr	r3, =F_ZLO
	cmp	r2, r3
	bx	lr

@ amp_arm - the auto search from now: window number, count, cell, tick. Keep r4..r11.
	.thumb_func
	.type	amp_arm, %function
amp_arm:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r1, =OWN_GC + GC_RAW
	ldr	r0, [r1, #RW_WIN]
	str	r0, [r4, #AM_REFW]
	str	r0, [r4, #AM_LASTW]
	movs	r0, #0
	str	r0, [r4, #AM_ACNT]
	mvn	r0, #0
	str	r0, [r4, #AM_ACELL]
	bl	now
	str	r0, [r4, #AM_T0]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_obias - r0 = the offset AM_FSTEP / AM_OP want: F_BIAS05 in the offset steps except pass 1,
@   else 0. Changes r0, r1.
@ amp_dc - r0 = the offset (f32 bits), r1 = what follows (DCN_*): V_BIAS set, the lock released,
@   0.2 V and the restart (amp_level), the DC wait (AS_DC). Keep r4..r11.
@ amp_dcw - one pass of the DC wait: done when meas.s has seen the offset (MO_BIAS = V_BIAS) and
@   its S4.4 wait ended (MF_BIASP 0), or after T_DC; then DCN_FREQ: the search armed anew,
@   amp_freq_cont; DCN_CELLS: the list from its first entry. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_obias, %function
amp_obias:
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_FSTEP]
	subs	r0, r0, #FSTEP_OFS
	cmp	r0, #FSTEP_CHK - FSTEP_OFS
	bhs	9f			@ not an offset step (unsigned: below too)
	ldr	r0, [r1, #AM_OP]
	cmp	r0, #1
	beq	9f			@ pass 1: off
	mov	r0, #F_BIAS05
	bx	lr
9:	movs	r0, #0
	bx	lr

	.thumb_func
	.type	amp_dc, %function
	.global	amp_self_dc
	.thumb_func
amp_self_dc:				@ eng_self.c: r0 = the offset
	movs	r1, #DCN_SELF
amp_dc:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	str	r1, [r4, #AM_DCN]
	ldr	r1, =V_BIAS
	str	r0, [r1]
	bl	amp_unlock
	movs	r0, #0
	bl	amp_level		@ 0.2 V, the restart, the snapshot, T0
	movs	r0, #AS_DC
	str	r0, [r4, #AM_ST]
	pop	{r4, pc}

	.thumb_func
	.type	amp_dcw, %function
amp_dcw:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r1, =OWN_MEAS
	ldr	r0, [r1, #MO_BIAS]
	ldr	r1, =V_BIAS
	ldr	r1, [r1]
	cmp	r0, r1
	bne	2f			@ meas.s has not seen the change yet
	ldr	r1, =OWN_FUNC
	ldr	r0, [r1, #MF_BIASP]
	cmp	r0, #0
	beq	1f			@ the DC midpoints are steady (or meas.s's bound)
2:	ldr	r0, [r4, #AM_T0]
	bl	since
	ldr	r1, =T_DC
	cmp	r0, r1
	blo	9f
1:	ldr	r0, [r4, #AM_DCN]
	cmp	r0, #DCN_CELLS
	beq	3f
	bhi	4f
	bl	amp_arm
	bl	amp_freq_cont
	b	9f
3:	movs	r0, #0
	str	r0, [r4, #AM_CI]
	bl	amp_cell_start
9:	pop	{r4, pc}
4:	pop	{r4, lr}
	b.w	ne_self_again

@ ----------------------------------------------------------------------------
@ amp_unlock - GC_LOCK = 0, GC_DAMP = 0, AM_DRV = 0 (gc_step rebuilds a test table; not
@   gc_key, which would set AM_KEY). Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_unlock, %function
amp_unlock:
	ldr	r1, =OWN_GC
	movs	r0, #0
	str	r0, [r1, #GC_LOCK]
	str	r0, [r1, #GC_DAMP]
	ldr	r1, =OWN_AMP
	str	r0, [r1, #AM_DRV]
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_auto - the auto cell after a frequency or level change: 3 usable windows in a row on one
@   cell, all after the change, = AM_ACL[AM_LI]; then the next level (amp_levels), after the last
@   back to 0.2 V, the cell list and its first entry. T_AUTO at most per level: AW_NOAUTO at 0.2 V
@   in steps 0..3, else that level is skipped (-1). Keep r4..r11.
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
	bhs	.Lau_tout
	bl	amp_newwin
	cmp	r0, #0
	beq	.Lau_out
	ldr	r1, =OWN_GC + GC_RAW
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
	ldr	r0, [r4, #AM_LI]
	cbnz	r0, .Lau_lvl		@ the factory reading at 0.2 V only (level 0)
	ldr	r1, [r4, #AM_FSTEP]	@ the reading shown now at 0.2 V, auto cell (step 6)
	cmp	r1, #FSTEP_NODE
	bhs	.Lau_lvl		@ steps 0..3 only (AM_FV x 4)
	ldr	r0, =V_Z
	ldr	r0, [r0]
	add	r2, r4, r1, lsl #2
	str	r0, [r2, #AM_FV]
	ldr	r0, =OWN_GC
	ldr	r0, [r0, #GC_FL]
	and	r0, r0, #1
	lsls	r0, r0, r1
	ldr	r2, [r4, #AM_FG]
	orrs	r2, r2, r0
	str	r2, [r4, #AM_FG]
.Lau_lvl:
	ldr	r0, [r4, #AM_LI]	@ this level's cell (-1: none)
	ldr	r1, [r4, #AM_ACELL]
	add	r2, r4, #AM_ACL
	str	r1, [r2, r0, lsl #2]
	adds	r0, r0, #1
	ldr	r1, [r4, #AM_FSTEP]
	cmp	r1, #FSTEP_OFS
	it	hs
	movhs	r2, #NLVLO
	bhs	1f
	movs	r2, #NLVL
1:	cmp	r0, r2
	bhs	.Lau_list
	str	r0, [r4, #AM_LI]
	bl	amp_level		@ the next level, the search again
	b	.Lau_out
.Lau_list:
	movs	r0, #0
	bl	amp_level		@ back to 0.2 V
	ldr	r0, [r4, #AM_FSTEP]
	cbnz	r0, 5f
	bl	amp_rfdef		@ step 0: where the reference is read
	ldr	r1, [r4, #AM_FV]	@ |Z| shown at 0.2 V, 1 kHz
	ldr	r2, =F_ZHI
	cmp	r1, r2
	blt	5f
	str	r1, [r4, #AM_FAC]	@ the settle check's reading was at 1 V
	ldr	r1, [r4, #AM_ACL + 4 * LV_1V]
	adds	r2, r1, #1
	beq	5f			@ no cell found at 1 V
	str	r1, [r4, #AM_RFC]
	movs	r1, #K_1V
	str	r1, [r4, #AM_RFK]
5:
	bl	amp_cells
	movs	r0, #0
	str	r0, [r4, #AM_CI]
	ldr	r0, [r4, #AM_NC]
	cbz	r0, 1f
	bl	amp_cell_due
	b	.Lau_out
1:	bl	amp_nstep		@ nothing to measure here: the next step
	b	.Lau_out
.Lau_tout:
	ldr	r0, [r4, #AM_LI]
	cbnz	r0, 2f			@ another level: skipped
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_NODE
	blo	.Lau_fail		@ 0.2 V in steps 0..3: the cell list needs it
2:	mvn	r0, #0
	ldr	r1, [r4, #AM_FSTEP]	@ the offset pass from its second frequency on: the cell of the
	cmp	r1, #FSTEP_OFS		@   step before (AM_ACL still has it)
	bls	3f
	ldr	r2, [r4, #AM_LI]
	add	r1, r4, #AM_ACL
	ldr	r0, [r1, r2, lsl #2]
3:	str	r0, [r4, #AM_ACELL]
	b	.Lau_lvl
.Lau_fail:
	movs	r0, #AW_NOAUTO
	bl	amp_end
.Lau_out:
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_cells - AM_CELLS / AM_NC for AM_FSTEP (entries cell | k << 24 | low << 28). Steps 0..2:
@   cells_around of the 0.2 V auto cell AM_ACL[0] (amp_sweep.py: amp_d5 / d6 / d8), then the other
@   levels' auto cells not in the list yet; k = low = the probe. Steps 3..9: the
@   level points (each found level's auto cell, k = amp_lvk, low = k - 1), then the AM_L1 entries
@   with a k. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_cells, %function
amp_cells:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_AMP
	movs	r8, #0			@ r8 = count
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_OFS
	bhs	.Lce_ofs
	cmp	r0, #FSTEP_100
	bhs	.Lce_node
	ldr	r0, [r4, #AM_ACL]	@ the 0.2 V auto cell (always found in steps 0..3)
	uxtb	r5, r0			@ r5 = c5
	ubfx	r6, r0, #8, #8		@ r6 = c6
	ubfx	r7, r0, #16, #8		@ r7 = c8
	bl	amp_cadd		@ the auto cell first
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
1:	cmp	r3, #E_C4U
	bne	8f
	cmp	r7, #3
	beq	.Lce_skip		@ c8 2 is never taken with that much gain
8:	orr	r0, r0, r1, lsl #8
	orr	r0, r0, r2, lsl #16
	bl	amp_cadd
.Lce_skip:
	adds	r3, r3, #1
	cmp	r3, #NDELTA
	blo	.Lce_next
	movs	r3, #1			@ the other levels' auto cells
2:	add	r0, r4, #AM_ACL
	ldr	r0, [r0, r3, lsl #2]
	adds	r1, r0, #1
	beq	3f			@ -1: not found
	bl	amp_cadd
3:	adds	r3, r3, #1
	cmp	r3, #NLVL
	blo	2b
	b	.Lce_out
.Lce_ofs:
	ldr	r7, =amp_lvko
	bl	amp_rlow
	it	lt
	addlt	r7, r7, #NLVLO
	movs	r2, #0			@ low = k: on / off pairs at one drive
	movs	r12, #NLVLO
	b	.Lce_lv
.Lce_node:
	movs	r2, #1			@ low = k - 1
	movs	r12, #NLVL
	ldr	r7, =amp_lvk
.Lce_lv:
	movs	r3, #0			@ the level points
4:	add	r0, r4, #AM_ACL
	ldr	r0, [r0, r3, lsl #2]
	adds	r1, r0, #1
	beq	5f
	ldrb	r1, [r7, r3]
	orr	r0, r0, r1, lsl #24
	subs	r1, r1, r2
	it	mi
	movmi	r1, #0			@ the ladder's first drive
	orr	r0, r0, r1, lsl #28
	add	r1, r4, #AM_CELLS
	str	r0, [r1, r8, lsl #2]
	adds	r8, r8, #1
5:	adds	r3, r3, #1
	cmp	r3, r12
	blo	4b
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_OFS
	bhs	.Lce_out		@ the offset pass: no 1 kHz list
	movs	r3, #0			@ the 1 kHz list
6:	ldr	r1, [r4, #AM_NL1]
	cmp	r3, r1
	bhs	.Lce_out
	add	r0, r4, #AM_L1
	ldr	r0, [r0, r3, lsl #2]
	ubfx	r1, r0, #24, #4
	cmp	r1, #K_NONE
	beq	7f
	add	r1, r4, #AM_CELLS
	str	r0, [r1, r8, lsl #2]
	adds	r8, r8, #1
7:	adds	r3, r3, #1
	b	6b
.Lce_out:
	str	r8, [r4, #AM_NC]
	pop	{r4, r5, r6, r7, r8, pc}

@ amp_cadd - inside amp_cells: r0 = cell (24 bits), r4 = OWN_AMP, r8 = count: the cell added with
@   k = low = the probe unless AM_CELLS[0..r8) has it already. Changes r0..r2, r12; keeps r3.
	.thumb_func
	.type	amp_cadd, %function
amp_cadd:
	add	r1, r4, #AM_CELLS
	movs	r2, #0
1:	cmp	r2, r8
	bhs	2f
	ldr	r12, [r1, r2, lsl #2]
	bic	r12, r12, #0xFF000000
	cmp	r12, r0
	it	eq
	bxeq	lr			@ in the list already
	adds	r2, r2, #1
	b	1b
2:	orr	r0, r0, #(K_PROBE | K_PROBE << 4) << 24
	str	r0, [r1, r8, lsl #2]
	adds	r8, r8, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_cell_start - entry AM_CI: a sweep (steps 0..2) from its probe (0.2 V), else its one point at
@   the entry's k (AM_LOW = the entry's low). amp_go_k - the point of AM_K on entry AM_CI.
@   amp_go - r0 = cell, r1 = drive (f32 bits): the lock and the test amplitude, the point's state
@   from the raw record (AS_POINT). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_cell_start, %function
amp_cell_start:
	push	{r3, lr}
	bl	now
	pop	{r3, lr}
	ldr	r1, =OWN_AMP
	str	r0, [r1, #AM_TOF]
	movs	r0, #0
	str	r0, [r1, #AM_TRIM]
	str	r0, [r1, #AM_TRN]
	str	r0, [r1, #AM_PH]
	str	r0, [r1, #AM_PRB]
	str	r0, [r1, #AM_LOW]
	mvn	r0, #0
	str	r0, [r1, #AM_TOP]
	movs	r0, #K_PROBE
	str	r0, [r1, #AM_K]
	ldr	r2, [r1, #AM_FSTEP]
	cmp	r2, #FSTEP_100
	blo	amp_go_k		@ a sweep: from the probe
	ldr	r2, [r1, #AM_CI]	@ one point: the entry's k and low
	add	r0, r1, #AM_CELLS
	ldr	r0, [r0, r2, lsl #2]
	ubfx	r2, r0, #24, #4
	str	r2, [r1, #AM_K]
	lsrs	r0, r0, #28
	str	r0, [r1, #AM_LOW]

	b	amp_go_k

@ amp_self_go - eng_self.c: r0 = Hz, r1 = cell (c5 | c6 << 8 | c8 << 16), r2 = ladder index, r3 = AM_FSTEP: that point. The gains and
@   the level stay held while the frequency changes.
	.global	amp_self_go
	.thumb_func
	.type	amp_self_go, %function
amp_self_go:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	str	r1, [r4, #AM_CELLS]
	str	r2, [r4, #AM_K]
	str	r3, [r4, #AM_FSTEP]
	movs	r1, #0
	str	r1, [r4, #AM_CI]
	str	r1, [r4, #AM_TRIM]
	str	r1, [r4, #AM_TRN]
	movs	r1, #1
	str	r1, [r4, #AM_PH]
	ldr	r1, =V_FREQ
	ldr	r2, [r1]
	cmp	r0, r2
	beq	1f
	str	r0, [r1]
	bl	fn_08009f10		@ the measurement restart
	movs	r0, #1
	bl	vw_msnap		@ our change is no change by hand
1:	pop	{r4, lr}
	@ fall through to amp_go_k

	.thumb_func
	.type	amp_go_k, %function
amp_go_k:
	ldr	r2, =OWN_AMP
	ldr	r0, [r2, #AM_CI]
	add	r1, r2, #AM_CELLS
	ldr	r0, [r1, r0, lsl #2]
	bic	r0, r0, #0xFF000000	@ the cell
	ldr	r1, [r2, #AM_K]
	ldr	r3, =amp_ladder
	ldr	r1, [r3, r1, lsl #2]
	ldr	r3, [r2, #AM_TRIM]
	cbz	r3, 1f
	vmov	s0, r1
	vmov	s1, r3
	vmul.f32	s0, s0, s1
	vmov	r1, s0
1:
	@ fall through to amp_go

	.thumb_func
	.type	amp_go, %function
amp_go:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	ldr	r5, =OWN_GC
	str	r0, [r4, #AM_CELL]
	orr	r0, r0, #LOCK_ON
	str	r0, [r5, #GC_LOCK]	@ meas.s applies the codes at the next acquisition
	ldr	r2, [r4, #AM_DRV]
	cmp	r1, r2
	beq	.Lgo_same
	str	r1, [r4, #AM_DRV]
	str	r1, [r5, #GC_DAMP]
	bl	meas_restart_dac	@ the test table now
.Lgo_same:
@ the engine (when it measures) begins the point anew
	bl	ne_point
	add	r5, r5, #GC_RAW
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
	ldr	r5, =OWN_GC + GC_RAW
	ldr	r0, [r4, #AM_T0]
	bl	since
	ldr	r1, [r4, #AM_NREC]
	cbnz	r1, 1f
	movw	r1, #T_BURST
	cmp	r0, r1
	blo	.Lpt_win
	ldr	r1, =OWN_GC
	ldr	r1, [r1, #GC_RFL]
	tst	r1, #2
	itt	ne
	movne	r0, #P_OVL		@ overload in bursts: no window closes between them
	bne	.Lpt_done
1:	movw	r1, #T_POINT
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
	mov	r1, r0
	mov	r0, r6
	bl	amp_seacc		@ the adaptive stop's blocks
	ldr	r0, [r4, #AM_NREC]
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
	bl	amp_full		@ too near full scale: the same cell again at a lower level
	cmp	r0, #1
	beq	.Lpt_out
	bhi	.Lpt_clip
	ldr	r1, .Lpt_fs		@ (f32 >= 0 compare as integers)
	ldr	r0, [r4, #AM_RAV]
	cmp	r0, r1
	bgt	.Lpt_clip		@ past full scale with the ADC not at its rails (100 kHz)
	ldr	r0, [r4, #AM_RAI]
	cmp	r0, r1
	bgt	.Lpt_clip
	movw	r0, #N_NEED
	cmp	r6, r0
	bhs	1f
	mov	r0, r6
	bl	amp_seok		@ the adaptive stop
	cmp	r0, #0
	beq	.Lpt_out
1:	movs	r0, #P_OK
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
@ amp_full - the last window's larger amplitude above A_FULL16 (1900 counts; at 100 kHz readings bend from about 2000 on, the ADC not
@   yet at its rails): the point started again in its cell with the level lowered to land on 1800, the most a normal reading uses.
@   r0 = 0 fine, 1 started again, 2 a clip (the probe: it predicts the other drives; or lowered TRIM_MAX times already). Reference
@   readings and the offset pass stay in the auto cell at its own drive: 0. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.equ	TRIM_MAX,	3
	.thumb_func
	.type	amp_full, %function
amp_full:
	ldr	r3, =OWN_AMP
	vldr	s0, [r3, #AM_RAV]
	vldr	s1, [r3, #AM_RAI]
	vcmp.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s1
	vldr	s1, .Lfu_max
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	.Lfu_ok
	ldr	r0, [r3, #AM_REF]
	cbnz	r0, .Lfu_ok
	ldr	r1, [r3, #AM_FSTEP]
	cmp	r1, #FSTEP_OFS
	bhs	.Lfu_ok
	cmp	r1, #FSTEP_100
	bhs	1f			@ one point per entry
	ldr	r0, [r3, #AM_PH]
	cbz	r0, .Lfu_clip
1:	ldr	r0, [r3, #AM_TRN]
	cmp	r0, #TRIM_MAX
	bhs	.Lfu_clip
	adds	r0, r0, #1
	str	r0, [r3, #AM_TRN]
	vldr	s1, .Lfu_aim
	vdiv.f32	s0, s1, s0
	ldr	r0, [r3, #AM_TRIM]
	cbz	r0, 1f
	vmov	s1, r0
	vmul.f32	s0, s0, s1
1:	vstr	s0, [r3, #AM_TRIM]
	push	{r3, lr}
	bl	amp_go_k
	movs	r0, #1
	pop	{r3, pc}
.Lfu_ok:
	movs	r0, #0
	bx	lr
.Lfu_clip:
	movs	r0, #2
	bx	lr
	.p2align 2
.Lfu_max:
	.float	1900.0			@ A_FULL16 / 16
.Lfu_aim:
	.float	1800.0
	.if	A_FULL16 != 1900 * 16
	.error	"amp.s: .Lfu_max is not A_FULL16"
	.endif

@ ----------------------------------------------------------------------------
@ amp_done - r0 = the point's result (P_*): LOST_MAX lost in a row end the sweep; an ok point with both amplitudes
@   200..2047.5 written (room for the factory and end records kept: else AW_FULL); then amp_next.
@   Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_done, %function
amp_done:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0
	ldr	r0, [r4, #AM_REF]
	cbz	r0, 1f
	mov	r0, r6			@ a reference reading: off or lost -> read again or ended there
	bl	amp_refchk
	cmp	r0, #0
	bne	.Ldn_out
	b	2f
1:	cmp	r6, #P_LOST
	itt	ne
	movne	r0, #0
	strne	r0, [r4, #AM_NLOST]
	bne	2f
	ldr	r0, [r4, #AM_FSTEP]
	subs	r0, r0, #FSTEP_OFS
	cmp	r0, #FSTEP_CHK - FSTEP_OFS
	blo	.Ldn_next		@ the offset pass: skipped, not counted
	ldr	r0, [r4, #AM_NLOST]
	adds	r0, r0, #1
	str	r0, [r4, #AM_NLOST]
	cmp	r0, #LOST_MAX
	bhs	.Ldn_lost
	b	.Ldn_next		@ as an overload (amp_next)
2:	cmp	r6, #P_OK
	bne	.Ldn_next
	bl	ne_self_drop
	cmp	r0, #0
	bne	.Ldn_next		@ the first point after a change of gains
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
	bl	amp_word0
	ldr	r0, [r4, #AM_FSTEP]
	ldr	r3, =amp_fis
	ldrh	r0, [r3, r0, lsl #1]
	ldr	r3, =V_BIAS
	ldr	r3, [r3]
	cbz	r3, 1f			@ offset on (the offset pass only): fi 11..14
	ldr	r0, [r4, #AM_FSTEP]
	adds	r0, r0, #FI_ON - FSTEP_OFS
1:	ldr	r3, [r4, #AM_REF]
	cmp	r3, #0
	it	ne
	movne	r0, #FI_REF
	orr	r2, r2, r0, lsl #16
	ldr	r0, [r4, #AM_K]
	ldr	r3, [r4, #AM_PH]
	orr	r0, r0, r3, lsl #4
	orr	r0, r2, r0, lsl #24
	vldr	s0, [r4, #AM_RZR]
	vldr	s1, [r4, #AM_RZI]
	ldr	r3, [r4, #AM_REF]
	cbnz	r3, 1f			@ a reference reading: as read
	vldr	s2, [r4, #AM_SCL]
	vmul.f32	s0, s0, s2	@ the drift since the reference out
	vmul.f32	s1, s1, s2
1:	vmov	r2, s0
	vmov	r3, s1
	bl	pool_put
	cmp	r0, #FL_OK
	bne	.Ldn_flash
	cbz	r1, .Ldn_next		@ outside the record format: left out
	ldr	r0, [r4, #AM_KEPT]
	adds	r0, r0, #1
	str	r0, [r4, #AM_KEPT]
.Ldn_next:
	ldr	r0, [r4, #AM_REF]
	cbz	r0, 1f
	bl	amp_refend
	b	.Ldn_out
1:	mov	r0, r6
	bl	amp_next
	b	.Ldn_out
.Ldn_lost:
	movs	r0, #AW_LOST
	b	.Ldn_end
.Ldn_full:
	movs	r0, #AW_FULL
	b	.Ldn_end
.Ldn_flash:
	cmp	r0, #FL_GATE		@ no page left is "storage full", not a flash failure
	ite	eq
	moveq	r0, #AW_FULL
	movne	r0, #AW_FLASH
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

@ amp_word0 - r0 = cell (c5 | c6 << 8 | c8 << 16), r4 = OWN_AMP -> r2 = a record's cell byte | part << 8. Changes r0, r3.
	.thumb_func
	.type	amp_word0, %function
amp_word0:
	uxtb	r2, r0			@ c5
	ubfx	r3, r0, #8, #8
	orr	r2, r2, r3, lsl #3	@ c6
	ubfx	r3, r0, #16, #8
	orr	r2, r2, r3, lsl #6	@ c8
	ldr	r0, [r4, #AM_PART]
	orr	r2, r2, r0, lsl #8
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_next - r0 = the point's result (P_OK, P_OVL, P_CLIP, P_LOST = as P_OVL): the next point of the cell, the next
@   cell, the next frequency, or the resistor's end (file header). Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_next, %function
amp_next:
	ldr	r1, =OWN_AMP
	ldr	r1, [r1, #AM_SELF]
	cmp	r1, #0
	bne.w	ne_self_next
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	mov	r6, r0			@ r6 = result
	ldr	r5, [r4, #AM_TRIM]	@ r5 = not 0: this point's level was lowered (amp_full)
	movs	r0, #0
	str	r0, [r4, #AM_TRIM]
	str	r0, [r4, #AM_TRN]
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_100
	bhs	.Lnx_single		@ one point per entry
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
	cmp	r5, #0
	bne	.Lnx_turn		@ lowered: that is the top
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
.Lnx_single:
	cmp	r6, #P_OK
	beq	.Lnx_cell
	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_OFS
	blo	1f
	ldr	r0, [r4, #AM_TOF]	@ the offset pass: again while the DC settles in this cell
	bl	since
	movw	r1, #T_OFS
	cmp	r0, r1
	bhs	1f
	movs	r0, #0
	str	r0, [r4, #AM_DRV]	@ the same cell and drive: amp_go restarts the window by this
	b	.Lnx_go
1:
	ldr	r0, [r4, #AM_K]		@ overload / clip: one drive down while >= low
	subs	r0, r0, #1
	ldr	r1, [r4, #AM_LOW]
	cmp	r0, r1
	blt	.Lnx_cell
	str	r0, [r4, #AM_K]
	b	.Lnx_go
.Lnx_cell:
	ldr	r0, [r4, #AM_FSTEP]
	cbnz	r0, 3f
	bl	amp_l1put		@ step 0: the cell's 1 kHz drives into AM_L1
3:	ldr	r0, [r4, #AM_CI]
	adds	r0, r0, #1
	str	r0, [r4, #AM_CI]
	ldr	r1, [r4, #AM_NC]
	cmp	r0, r1
	bhs	.Lnx_freq
	bl	amp_cell_due
	b	.Lnx_out
.Lnx_freq:
	bl	amp_nstep
.Lnx_out:
	pop	{r4, r5, r6, pc}
	.p2align 2
.Lnx_pred:
	.word	F_PRED

	.ltorg

@ ----------------------------------------------------------------------------
@ amp_nstep - the entries of the step are done: the next step (amp_freq_go; step 14 only with
@   a reference), or the resistor's end: the factory-readings record,
@   the end record, AW_DONE. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_nstep, %function
amp_nstep:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	ldr	r0, [r4, #AM_FSTEP]
	subs	r0, r0, #FSTEP_OFS
	cmp	r0, #FSTEP_CHK - FSTEP_OFS
	bhs	2f			@ not an offset step
	ldr	r0, [r4, #AM_NC]
	cbz	r0, 2f			@ no cell: nothing to switch for
	ldr	r0, [r4, #AM_OP]
	cmp	r0, #2
	bhs	2f			@ the three passes are done
	adds	r0, r0, #1
	str	r0, [r4, #AM_OP]
	bl	amp_obias
	movs	r1, #DCN_CELLS
	bl	amp_dc			@ the next pass after its DC wait
	pop	{r4, pc}
2:	ldr	r0, [r4, #AM_FSTEP]
	adds	r0, r0, #1
	cmp	r0, #FSTEP_CHK
	bne	1f
	ldr	r1, [r4, #AM_PZR]
	cbnz	r1, 1f
	adds	r0, r0, #1		@ no reference: no step 14
1:	str	r0, [r4, #AM_FSTEP]
	cmp	r0, #NFSTEP
	bhs	.Lns_fin
	bl	amp_freq_go
	pop	{r4, pc}
.Lns_fin:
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
	bne	.Lns_flash
	ldr	r0, [r4, #AM_PART]	@ the end record (the copy is complete with it)
	lsls	r0, r0, #8
	ldr	r1, [r4, #AM_SELF]
	cmp	r1, #0
	it	ne
	orrne	r0, r0, #SELF_MARK	@ of eng_self.c's list
	ldr	r1, [r4, #AM_KOPT]	@ flags: bits 0, 1 and the tolerance code in 4..6
	and	r1, r1, #7
	ldr	r2, [r4, #AM_FL]
	orr	r1, r2, r1, lsl #4
	ldr	r2, [r4, #AM_KOPT]
	tst	r2, #KO_LINK
	it	ne
	orrne	r1, r1, #FL_LINK	@ a link part: its own 1 kHz phase (fit.s)
	orr	r1, r1, #FL_W7 | FL_03V	@ stored by the 7-part wizard (ampui.s au_count)
	orr	r0, r0, r1, lsl #16
	orr	r0, r0, #REC_END_TAG << 24
	ldr	r1, [r4, #AM_KEPT]
	ldr	r2, [r4, #AM_FAC]
	vldr	s0, [r4, #AM_KNOWN]	@ of the settled resistor: at the reference's state (0 stays 0)
	vldr	s1, [r4, #AM_SCL]
	vmul.f32	s0, s0, s1
	vmov	r3, s0
	bl	pool_put
	cmp	r0, #FL_OK
	bne	.Lns_flash
	movs	r0, #AW_DONE
	bl	amp_end
	pop	{r4, pc}
.Lns_flash:
	cmp	r0, #FL_GATE
	ite	eq
	moveq	r0, #AW_FULL
	movne	r0, #AW_FLASH
	bl	amp_end
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ amp_l1put - step 0, entry AM_CI ended: AM_L1[AM_CI] = its cell | k << 24 | low << 28 with low =
@   AM_LOW and k = AM_TOP - 1 (AM_TOP when that is below low; K_NONE when no point going up was
@   ok), AM_NL1 = AM_CI + 1. Every drive low..top was measured going up. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_l1put, %function
amp_l1put:
	ldr	r3, =OWN_AMP
	ldr	r0, [r3, #AM_CI]
	cmp	r0, #NL1_MAX
	bhs	9f
	ldr	r1, [r3, #AM_TOP]	@ signed
	ldr	r2, [r3, #AM_LOW]
	cmp	r1, r2
	blt	1f
	subs	r1, r1, #1
	cmp	r1, r2
	it	lt
	addlt	r1, r1, #1		@ the top itself
	b	2f
1:	movs	r1, #K_NONE
2:	add	r12, r3, #AM_CELLS
	ldr	r12, [r12, r0, lsl #2]
	bic	r12, r12, #0xFF000000
	orr	r12, r12, r1, lsl #24
	orr	r12, r12, r2, lsl #28
	add	r1, r3, #AM_L1
	str	r12, [r1, r0, lsl #2]
	adds	r0, r0, #1
	str	r0, [r3, #AM_NL1]
9:	bx	lr

@ ----------------------------------------------------------------------------
@ amp_refchk - r0 = the result of a reference reading (P_*; AM_RZR / RZI): r0 = 0
@   good: AM_SCL, AM_TREF set; else 1: read again, or the REF_TRY-th in a row: the sweep ended
@   (AW_MOVED). Keep r4..r11.
@ amp_refend - after a good one: step 14 the resistor's end, else back to the step's frequency and
@   entry AM_CI. Keep r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_refchk, %function
amp_refchk:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	cmp	r0, #P_OK
	bne	.Lrc_off
	ldr	r0, [r4, #AM_PZR]
	cbnz	r0, 1f
	ldr	r0, [r4, #AM_RZR]	@ the first one: Z0
	str	r0, [r4, #AM_PZR]
	ldr	r0, [r4, #AM_RZI]
	str	r0, [r4, #AM_PZI]
1:	vldr	s0, [r4, #AM_RZR]
	vldr	s1, [r4, #AM_RZI]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vldr	s2, [r4, #AM_PZR]
	vldr	s3, [r4, #AM_PZI]
	vmul.f32	s2, s2, s2
	vmla.f32	s2, s3, s3
	vdiv.f32	s0, s2, s0	@ |Z0|^2 / |Z|^2
	vmov.f32	s4, s2			@ |Z0|^2
	ldr	r3, [r4, #AM_RES]	@ r3 = not 0: the first one after a pause
	cbz	r3, 3f
	vldr	s3, [r4, #AM_SCL]	@ against the last one before it: s0 / AM_SCL^2
	vmul.f32	s3, s3, s3
	vsub.f32	s1, s0, s3
	vabs.f32	s1, s1
	ldr	r0, =F_RES2
	vmov	s2, r0
	vmul.f32	s2, s2, s3
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bhi	.Lrc_off
3:
	vmov.f32	s1, #1.0
	vsub.f32	s1, s0, s1
	vabs.f32	s1, s1
	vldr	s2, .Lrc_lim
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	bhi	.Lrc_off		@ more, or not a number
	ldr	r0, =F_ZHI2
	vmov	s1, r0
	vcmp.f32	s4, s1
	vmrs	APSR_nzcv, fpscr
	blt	2f
	vldr	s3, [r4, #AM_RZI]	@ the stray capacitance's susceptance (its sign turned): Zi / |Z|^2
	vmul.f32	s3, s3, s0
	vdiv.f32	s3, s3, s4
	vldr	s1, [r4, #AM_PB]
	ldr	r0, [r4, #AM_PB]
	cbz	r0, 4f			@ the first one
	vsub.f32	s1, s3, s1
	vabs.f32	s1, s1
	ldr	r0, =F_BMOVE
	vmov	s2, r0
	vcmp.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	ble	4f
	cbnz	r3, .Lrc_off		@ after a pause: not as it was
	ldr	r0, [r4, #AM_FL]	@ a step since the last one: the leads moved; the run goes on (ampui.s M_MOVED)
	orr	r0, r0, #FL_LEADS
	str	r0, [r4, #AM_FL]
4:	vstr	s3, [r4, #AM_PB]
2:
	vsqrt.f32	s0, s0
	vstr	s0, [r4, #AM_SCL]
	movs	r0, #0
	str	r0, [r4, #AM_RETRY]
	bl	now
	str	r0, [r4, #AM_TREF]
	movs	r0, #0
	pop	{r4, pc}
.Lrc_off:
	ldr	r0, [r4, #AM_PZR]
	cbnz	r0, 3f
	bl	amp_rfdef		@ the first one failed: at 0.2 V
3:	ldr	r0, [r4, #AM_RETRY]
	adds	r0, r0, #1
	str	r0, [r4, #AM_RETRY]
	cmp	r0, #REF_TRY
	bhs	1f
	bl	amp_ref
	b	2f
1:	ldr	r1, [r4, #AM_PZR]	@ (never a good one: nothing to have moved from)
	movs	r0, #AW_MOVED
	cmp	r1, #0
	it	eq
	moveq	r0, #AW_LOST
	bl	amp_end
2:	movs	r0, #1
	pop	{r4, pc}
	.p2align 2
.Lrc_lim:
	.word	F_DRIFT2

	.thumb_func
	.type	amp_refend, %function
amp_refend:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_AMP
	movs	r5, #0			@ r5 = 1: entry AM_CI goes on with the point AM_K / AM_PH
	movs	r6, #0			@ r6 = 1: the step from its start
	str	r5, [r4, #AM_REF]
	ldr	r0, [r4, #AM_RES]
	cbz	r0, 3f
	str	r5, [r4, #AM_RES]	@ the same resistor after a pause: where it was, and the page is free again
	add	r1, r0, #HD_RAM
	ldr	r2, [r1, #AM_FSTEP]
	str	r2, [r4, #AM_FSTEP]
	ldr	r3, [r1, #AM_ST]
	cmp	r2, #FSTEP_OFS		@ the offset pass compares on / off: its step again
	bhs	5f
	cmp	r3, #AS_POINT
	beq	6f
5:	movs	r6, #1
6:	ldr	r2, [r1, #AM_REF]
	cbnz	r2, 2f			@ it was a reference reading: the entry had not begun
	ldr	r2, [r1, #AM_K]
	str	r2, [r4, #AM_K]
	ldr	r2, [r1, #AM_PH]
	str	r2, [r4, #AM_PH]
	movs	r5, #1
2:	bl	pool_unhold
3:	ldr	r0, [r4, #AM_FSTEP]
	cmp	r0, #FSTEP_CHK
	beq	1f
	ldr	r1, [r4, #AM_SELF]
	cbz	r1, 7f
	pop	{r4, r5, r6, lr}
	b.w	ne_self_again
7:	cbnz	r6, 4f
	ldr	r1, =amp_freqs
	ldr	r0, [r1, r0, lsl #2]
	bl	amp_setf
	cmp	r5, #0
	pop	{r4, r5, r6, lr}
	beq	amp_cell_start
	b	amp_go_k
4:	pop	{r4, r5, r6, lr}
	b	amp_freq_go
1:	pop	{r4, r5, r6, lr}
	b	amp_nstep

	.ltorg

@ ----------------------------------------------------------------------------
@ amp_seacc - r0 = N of the window just taken (AM_RZR / RZI), r1 = windows taken in the point (1 =
@   the first): the adaptive stop's blocks (file header). The first window is the reference Z0;
@   u = Z / Z0 - 1; a block closes when N has grown by N_BLK since the last one; N falling (a
@   restart) starts the blocks again. Changes r0..r3, r12, s0..s7.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_seacc, %function
amp_seacc:
	ldr	r3, =OWN_AMP
	vldr	s0, [r3, #AM_RZR]
	vldr	s1, [r3, #AM_RZI]
	cmp	r1, #1
	bne	.Lsa_u
	vmul.f32	s2, s0, s0	@ the reference: conj(Z0) / |Z0|^2
	vmla.f32	s2, s1, s1
	vdiv.f32	s3, s0, s2
	vneg.f32	s4, s1
	vdiv.f32	s4, s4, s2
	vstr	s3, [r3, #AM_ZIR]
	vstr	s4, [r3, #AM_ZII]
	movs	r1, #0
	str	r1, [r3, #AM_UPR]	@ u(Z0) = 0
	str	r1, [r3, #AM_UPI]
	b	.Lsa_zero
.Lsa_u:
	vldr	s2, [r3, #AM_ZIR]	@ u = Z (ZIR + j ZII) - 1
	vldr	s3, [r3, #AM_ZII]
	vmul.f32	s4, s0, s2
	vmls.f32	s4, s1, s3	@ re: zr ir - zi ii
	vmov.f32	s6, #1.0
	vsub.f32	s4, s4, s6
	vmul.f32	s5, s0, s3
	vmla.f32	s5, s1, s2	@ im: zr ii + zi ir
	ldr	r2, [r3, #AM_NP]
	cmp	r0, r2
	blo	.Lsa_rst		@ the window restarted
	subs	r12, r0, r2		@ r12 = n
	cmp	r12, #N_BLK
	blo	.Lsa_out		@ the block is not full yet
	vmov	s6, r0
	vcvt.f32.u32	s6, s6		@ N
	vmov	s7, r2
	vcvt.f32.u32	s7, s7		@ Np
	vldr	s0, [r3, #AM_UPR]
	vldr	s1, [r3, #AM_UPI]
	vmul.f32	s0, s0, s7
	vmul.f32	s1, s1, s7
	vmul.f32	s2, s4, s6
	vsub.f32	s2, s2, s0	@ n d re = N u - Np up
	vmul.f32	s3, s5, s6
	vsub.f32	s3, s3, s1	@ n d im
	vmov	s7, r12
	vcvt.f32.u32	s7, s7		@ n
	vldr	s0, [r3, #AM_S0]
	vadd.f32	s0, s0, s7
	vstr	s0, [r3, #AM_S0]
	vldr	s0, [r3, #AM_S1R]
	vadd.f32	s0, s0, s2
	vstr	s0, [r3, #AM_S1R]
	vldr	s0, [r3, #AM_S1I]
	vadd.f32	s0, s0, s3
	vstr	s0, [r3, #AM_S1I]
	vmul.f32	s2, s2, s2
	vmla.f32	s2, s3, s3
	vdiv.f32	s2, s2, s7	@ n |d|^2
	vldr	s0, [r3, #AM_S2]
	vadd.f32	s0, s0, s2
	vstr	s0, [r3, #AM_S2]
	ldr	r1, [r3, #AM_J]
	adds	r1, r1, #1
	str	r1, [r3, #AM_J]
	vstr	s4, [r3, #AM_UPR]
	vstr	s5, [r3, #AM_UPI]
	str	r0, [r3, #AM_NP]
	bx	lr
.Lsa_rst:
	vstr	s4, [r3, #AM_UPR]
	vstr	s5, [r3, #AM_UPI]
.Lsa_zero:
	str	r0, [r3, #AM_NP]
	movs	r1, #0
	str	r1, [r3, #AM_S0]	@ +0.0
	str	r1, [r3, #AM_S1R]
	str	r1, [r3, #AM_S1I]
	str	r1, [r3, #AM_S2]
	str	r1, [r3, #AM_J]
.Lsa_out:
	bx	lr

@ ----------------------------------------------------------------------------
@ amp_seok - r0 = N: r0 = 1 when the adaptive stop is reached: J >= J_MIN blocks and the variance
@   of the window mean v / N <= F_SE2, v = (S2 - |S1|^2 / S0) / (J - 1) per sample. Else 0.
@   Changes r0..r3, s0..s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	amp_seok, %function
amp_seok:
	ldr	r3, =OWN_AMP
	ldr	r1, [r3, #AM_J]
	cmp	r1, #J_MIN
	blo	9f
	vldr	s0, [r3, #AM_S1R]
	vldr	s1, [r3, #AM_S1I]
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vldr	s1, [r3, #AM_S0]
	vdiv.f32	s0, s0, s1	@ |S1|^2 / S0
	vldr	s1, [r3, #AM_S2]
	vsub.f32	s0, s1, s0	@ (J - 1) v
	subs	r1, r1, #1
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vmov	s2, r0
	vcvt.f32.u32	s2, s2
	vmul.f32	s1, s1, s2	@ (J - 1) N
	vldr	s2, .Lso_lim
	vmul.f32	s1, s1, s2
	vcmp.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bls	8f			@ (J - 1) v <= (J - 1) N F_SE2 (not a number: no)
9:	movs	r0, #0
	bx	lr
8:	movs	r0, #1
	bx	lr
	.p2align 2
.Lso_lim:
	.word	F_SE2

	.ltorg

@ amp_clip_start - eng_clips.c begins: the settings recorded, AM_ST = AS_CLIP. amp_clip_end - r0 = 1..3: it is over.
	.global	amp_clip_start
	.thumb_func
	.type	amp_clip_start, %function
amp_clip_start:
	push	{r4, lr}
	ldr	r4, =OWN_AMP
	bl	amp_record
	movs	r0, #0
	str	r0, [r4, #AM_KEY]
	str	r0, [r4, #AM_DRV]
	ldr	r0, =OWN_MEAS
	ldr	r0, [r0, #MO_TARM]
	str	r0, [r4, #AM_TG]
	bl	now
	str	r0, [r4, #AM_TGT]
	movs	r0, #AS_CLIP
	str	r0, [r4, #AM_ST]
	pop	{r4, pc}

	.global	amp_clip_end
	.thumb_func
	.type	amp_clip_end, %function
amp_clip_end:
	adds	r0, r0, #AW_CLIP
	b	amp_end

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
	bl	amp_hold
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

@ amp_left - the meter's power-off path (ctl.s own_off_save, before it saves): a sweep in progress ends now, its place held.
	.global	amp_left
	.thumb_func
	.type	amp_left, %function
amp_left:
	ldr	r1, =OWN_AMP
	ldr	r0, [r1, #AM_ST]
	subs	r0, r0, #1
	cmp	r0, #AS_CLIP - 1	@ (idle, the fit: no)
	it	hi
	bxhi	lr
	movs	r0, #AW_LEFT
	b	amp_end

@ amp_hold - inside amp_end (r4 = OWN_AMP, the copy still open): stopped or left with a reference read: its place is held
@   (file header "pause"). A run that was going on after a pause and did not find the resistor the same: held already; ended
@   by anything but Stop: AW_DIFF.
	.thumb_func
	.type	amp_hold, %function
amp_hold:
	push	{r3, lr}
	ldr	r1, [r4, #AM_RES]
	movs	r0, #0
	str	r0, [r4, #AM_RES]
	ldr	r0, [r4, #AM_WHY]
	subs	r0, r0, #AW_STOP
	cmp	r0, #AW_LEFT - AW_STOP
	bls	1f
	cbz	r1, 9f
	movs	r0, #AW_DIFF
	str	r0, [r4, #AM_WHY]
	b	9f
1:	cbnz	r1, 9f
	ldr	r0, [r4, #AM_ST]
	subs	r0, r0, #AS_AUTO
	cmp	r0, #AS_DC - AS_AUTO
	bhi	9f
	ldr	r0, [r4, #AM_PZR]
	cbz	r0, 9f			@ no reference yet: nothing worth keeping
	bl	pool_room
	cbz	r0, 9f
	ldr	r0, [r4, #AM_RFC]
	bl	amp_word0
	orr	r0, r2, #FI_REF << 16
	ldr	r1, [r4, #AM_RFK]
	orr	r0, r0, r1, lsl #24
	movs	r1, #0			@ no amplitudes: a copy of the last reference, not a reading
	vldr	s0, [r4, #AM_PZR]	@ (its |Z| = |Z0| / AM_SCL)
	vldr	s1, [r4, #AM_PZI]
	vldr	s2, [r4, #AM_SCL]
	vdiv.f32	s0, s0, s2
	vdiv.f32	s1, s1, s2
	vmov	r2, s0
	vmov	r3, s1
	bl	pool_put
	cmp	r0, #FL_OK
	bne	9f
	bl	pool_hold
9:	pop	{r3, pc}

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
	movs	r2, #(AM_COVEND - AM_CNTP) / 4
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
@ zombu4's ocal_run LADDER as amp_sweep.py: round(0.05 x 2^(m / 3), 6), m 0..13, then 1.1 (f32); step 8 = 0.3
amp_ladder:
	.word	0x3D4CCCCD, 0x3D81040C, 0x3DA28CBD, 0x3DCCCCCD, 0x3E01040C
	.word	0x3E228CBD, 0x3E4CCCCD, 0x3E81040C, 0x3E99999A, 0x3ECCCCCD
	.word	0x3F01040C, 0x3F228CBD, 0x3F4CCCCD, 0x3F810414, 0x3F8CCCCD
@ the frequency steps: Hz and frequency index
amp_freqs:
	.word	1000, 10000, 100000, 100, 20, 50, 20000, 30000, 50000, 69231
	.word	100, 1000, 10000, 100000, 1000
amp_fis:					@ halfwords: no word of the table looks like a flash address
	.hword	2, 3, 4, 0, 5, 6, 7, 8, 9, 10, 0, 2, 3, 4, 2
	.p2align 2
@ the auto search levels: 0.2, 0.1, 0.6, 1.0, 1.1, 0.05 V (f32), level 0 first (the cell list's centre)
amp_levels:
	.word	0x3E4CCCCD, 0x3DCCCCCD, 0x3F19999A, 0x3F800000, 0x3F8CCCCD, 0x3D4CCCCD
@ their ladder drives for the level points at the nodes: 0.2, 0.1, 0.635, 1.008, 1.1, 0.05 V
amp_lvk:
	.byte	6, 3, 11, 13, 14, 0
@ the offset pass: 0.2, 0.1, 0.35 V (the highest level with the offset), drives 0.2, 0.1, 0.315 V; second row, below F_ZLO:
@ 0.05 V in place of 0.35 V (V code 7: on a meter with more gain nothing else takes it)
amp_lvko:
	.byte	6, 3, 8,   6, 3, 0
	.p2align 2
amp_levelo:
	.word	0x3E4CCCCD, 0x3DCCCCCD, 0x3EB33333
	.word	0x3E4CCCCD, 0x3DCCCCCD, 0x3D4CCCCD
@ cells_around after the auto cell, entry by entry: c5 -1 / +1, c6 -1 / +1, c8 -1 with c6 +0..+4,
@ c8 +1 with c6 -0..-3, then c5 -2 with c6 -1 (E_C50: only onto c5 0) (signed bytes: d5, d6, d8)
amp_d5:
	.byte	-1, 1, 0, 0,   0, 0, 0, 0, 0,   0, 0, 0, 0,   -2
amp_d6:
	.byte	0, 0, -1, 1,   0, 1, 2, 3, 4,   0, -1, -2, -3,   -1
amp_d8:
	.byte	0, 0, 0, 0,   -1, -1, -1, -1, -1,   1, 1, 1, 1,   0
