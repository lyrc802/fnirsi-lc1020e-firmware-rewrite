@ cal.s - the calibration sweep of our build (stage 3), on the measurement core of meas.s.
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ The vendor sweep fn_0800bd5c (app_02.s) counts 45 one-second steps and stores whatever the
@ averaging holds at the counts 3, 6 .. 45, so a point can store the previous point's result or a
@ single sample. In our build its running test reads 0 (the .ifdef OWN at
@ 0x0800BDBA, app_02.s) and cal_step, called by ctl_loop once per main-loop pass between off_step
@ and job_step, runs the sweep instead:
@ - guard: screen 0x20001168 = 3, menu item 0x200011A8 = 5, dialog 0x200011AC != 0 (as
@   fn_0800bd5c). While idle under the guard cal_step records the words the vendor start (key 8,
@   ui_44.s 0x0800F740) changes: frequency, level, bias, speed, the calibration type 0x200050E0 and
@   the 0x78 bytes 0x200010C0.. (it zero-fills them);
@ - begin: the running word 0x200050E4 != 0 seen while idle: point 0 is set;
@ - a point p (frequency index p / 3, level index p mod 3, the vendor's order 100, 120, 1000,
@   10000, 100000 Hz at 0.1 / 0.2 / 0.6 V; 0.3 V in the middle before v1.02.14): the frequency
@   and level words, fn_08009f10, then every window meas.s publishes (MF_PSEQ + 1) is one window of the point. Each published window holds
@   only acquisitions after the last change and its settle time (meas.s, S1.4), so none is
@   discarded for settling;
@ - a no-reading or overload window (theta -400 or |Z| 1e10) or a non-finite one is never used
@   (cal_usable). In a short or reference point (type != 11) it starts the point's windows again;
@   in an open point it is skipped and the windows taken stay (revision 10);
@ - short and reference points (type != 11): the last 3 windows: the median of |Z|, theta of the
@   same window (no unwrap). The point is accepted when each of the 3 lies within a
@   factor 2 of the median (|Zi| <= 2 |Zm| and 2 |Zi| >= |Zm|); otherwise the oldest is dropped and the next window taken;
@ - open points (type 11, revisions 10 and 11): every usable window is kept
@   in CAO_OWIN; the point ends at its CA_NO_OPEN-th usable window or at its time limit
@   CA_POINT_MS, whichever comes first. Its result (cal_ores, revision 11) is the vector mean Ybar
@   of the n windows' open admittances Y_i = 1 / (Zo_i - Zs), stored as Zo = 1 / Ybar + Zs in the
@   entry's form (|Zo| minus the short, arg Zo), when the mean is resolved: n >= 2 and n (n - 1)
@   |Ybar|^2 / sum |Y_i - Ybar|^2 above the 0.999 quantile of F(2, 2n - 2) (the chance that
@   windows of noise around no admittance at all pass is 1e-3), and (revision 14) when it is a lead
@   stray: Ybar = G + jB with B >= |G|, B > 0 (arg Ybar +45 .. +135 degrees: capacitive, G
@   allowed either sign by the noise, a real 1 kHz stray averaged +91.2 degrees) and C = B / (2
@   pi f) <= 50 pF; a mean below 100 kohm is kept for the open validity check below. Otherwise the
@   point is stored "not resolved": |Z| 1e10 and theta +400 (S4.1 then uses the short only at
@   that point, meas.s meas_comp). An open point never fails by its time;
@ - the low-frequency fill (revision 14), after the 15th point of an open sweep and before the
@   store: a 100 Hz or 120 Hz point "not resolved" takes the capacitance of the first resolved
@   point of: the same level at 1 kHz, at 10 kHz, the other 1 kHz levels (cal_ofill), as a pure
@   susceptance at its own frequency; with none it stays "not resolved";
@ - open validity: an open point needs |Zo| = |Z| + the point's short entry >= 100 kohm ([S10]
@   p.5), else the sweep fails naming the point;
@ - results stay in OWN_CAL; the table is written only at the end (item 4), point by point
@   through the vendor's fn_0800bb64 (its checks, then its store at 0x20000B20 + 0x90 fi + 0x30 li
@   + 4 type, phase + 0x2D0); the 30 words of the type are kept before and written back when any
@   store fails. A save during the sweep (power key, low voltage) therefore holds the old table, and
@   save.s stage_cal_fix replaces the settings the start changed by the recorded ones in the
@   staged block;
@ - finish (D10, S1.9): status 0x200050EC = 2, beep fn_08008120(0x32), the running word 0, the
@   recorded frequency, level, speed, bias, type and 0x200010C0 bytes back, fn_08009f10, own_save,
@   the vendor's status text. No factory-table copy in any mode;
@ - fails (status 3, the vendor's beeps fn_08008120 / fn_08011c68 / fn_08008120 (0x32), the
@   settings back, nothing stored or saved, the point and reason in the dialog): no change of the
@   acquisition start MO_TARM for 1.5 s (stall, item 8; the re-arm generation MO_G before v1.02.20,
@   which the continuous capture no longer moves per acquisition), the point not accepted within CA_POINT_MS
@   (20 s [J]; M0-3's figure replaces it after the flash; the time does not run while meas.s
@   holds publication for the S4.4 bias wait, MF_BIASP != 0, which the start's bias change to 0
@   begins and BIAS_MAX_MS = 30 s bounds; an open point ends there instead, see above), an open
@   below 100 kohm, the vendor's check at the store;
@ - the frequency, level or step word not the one cal_step set (the vendor start ran again by a
@   physical key 8, item 2): the sweep begins again at point 0 (nothing was stored, so nothing is
@   restored; the recording is kept);
@ - the running word cleared by a key (type keys 4 / 0x10, ui_44.s 0x0800F70A..) or the guard
@   lost (long key 8 closes the dialog, item 3): the settings and the type back (item 5),
@   0x200050E4 / E8 / EC = 0, nothing stored.
@ Progress: the step word 0x200050E8 = 3 x point + held windows (0..2; an open point: its usable
@ windows, at most 2 counted), 3 x (point + 1) once a point is accepted, 45 at the store (the
@ CALIBRATION event), and the dialog status text (word 0x20005960) "n/15" with the point's
@ frequency and level, in font F1 (d_0802ce5c: it has '/' and '.', the dialog's F2 has letters,
@ digits, space, '%', '(' and ')' only, by the cmap ranges of the two fonts). Every line of these texts
@ is at most 75 pixels wide in F1 (the sum of the glyph advances of d_0802ce5c; revision 10),
@ less than the 80-pixel width of the panel D that holds the text object (fn_0800e6c8 mode 5,
@ ui_43.s header). The names of revision 7 were 84 and 93 pixels wide ("100kHz 0.1V"), wider
@ than the panel; the meter showed "3/15" for "13/15" (owner, 2026-11-23).
@
@ RAM: OWN_CAL (own.inc CAO_*, 0x200 bytes), cleared by own_start. Calling convention: AAPCS; each
@ function states the registers it changes beyond r0..r3, r12, s0..s15 and the flags.

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

	.equ	CA_PTS,		15		@ points stored by a sweep
	.equ	CA_PCHK,	15		@ a short / open sweep's 16th point: the 31.6 kHz check (B6b)
	.equ	CA_FCHK,	31623		@ its frequency word (Hz; the custom-frequency path)
	.equ	F_LVL02,	0x3E4CCCCD	@ 0.2 V: its level, the entries of fq.s's lead model
	.equ	CA_MIN,		5		@ windows a short or open point takes at least (adaptive)
	.equ	CA_MAX,		180		@ and at most: a full calibration
	.equ	CA_QMAX,	7		@ a quick one (CAO_QUICK)
	.equ	CA_REFN,	10		@ windows of a reference point (types 1..10, factory mode)
	.equ	RNG_100,	1		@ range word 0x2000114C: 100 ohm, for a short sweep
	.equ	RNG_100K,	4		@ 100 kohm, for an open sweep
	.equ	CA_STALL_MS,	1500		@ no acquisition for this long: stall (1.5 s
						@ [J], so that the stall is seen before meas.s publishes the
						@ no-reading set after 2 s)
	.equ	CA_POINT_MS,	250000		@ time limit of one point (CA_MAX windows of about 1 s
						@ and margin); CAL_LIMIT_MS (ctl.inc) = 16 x this + 60 s
	.equ	CA_BEEP,	0x32		@ argument of the vendor's beeps (fn_0800bb64, fn_0800bcd8)
	.equ	CA_STEP_ALL,	45		@ step word at the store: 3 x 15
	.equ	F_M400,		0xC3C80000	@ -400.0: theta of the no-reading / overload set
	.equ	F_1E10,		0x501502F9	@ 1e10: |Z| of that set
	.equ	F_P400,		0x43C80000	@ +400.0: theta stored for an open "not resolved"
	.equ	EXPM,		0x7F800000	@ exponent field: all ones = Inf or NaN
	.equ	V_TYPE_TXT,	0x20005958	@ word: the dialog's type text object (fn_0800e6c8 mode 5)
	.equ	V_STAT_TXT,	0x20005960	@ word: the dialog's status text object
	.equ	V_TYPE_NAMES,	0x2000009C	@ type names [12 language + type] (fn_0800e6c8 mode 5)
	.equ	V_STAT_NAMES,	0x200000FC	@ status texts [4 language + status] (fn_0800bb64)
	.equ	VB_FREQ,	0xBC8		@ block offsets (from V_BLOCK) of 0x20001144
	.equ	VB_LEVEL,	0xBBC		@ 0x20001138
	.equ	VB_BIAS,	0xBC0		@ 0x2000113C
	.equ	VB_SPEED,	0xBD4		@ 0x20001150
	.equ	VB_RANGE,	0xBD0		@ 0x2000114C

@ ============================================================================
@ cal_step - one pass of the sweep (file header). No arguments, no result.
@   Keeps r4..r11, s16..s31.
@ ============================================================================
	.section .text.own.cal,"ax",%progbits
	.p2align 2
	.global	cal_step
	.thumb_func
	.type	cal_step, %function
cal_step:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_CAL
	bl	cal_guard
	mov	r6, r0			@ r6 = 1: screen 3, item 5, dialog open
	ldr	r0, =V_CAL_RUN
	ldr	r7, [r0]		@ r7 = the running word 0x200050E4
	ldr	r0, [r4, #CAO_ON]
	cmp	r0, #0
	bne	.Lcs_on
	cmp	r6, #0
	beq	.Lcs_ret		@ idle, no dialog: nothing
	cmp	r7, #0
	bne	.Lcs_begin
	bl	cal_record		@ idle in the dialog: what a start changes
	b	.Lcs_ret
.Lcs_begin:
	ldr	r0, [r4, #CAO_REC]
	cbnz	r0, .Lcs_go
	bl	cal_record		@ no recording yet: the words as they are now
.Lcs_go:
	movs	r0, #1
	str	r0, [r4, #CAO_ON]
	movs	r0, #0xFF
	str	r0, [r4, #CAO_FAILP]	@ no failed point
	movs	r0, #CAL_R_NONE
	str	r0, [r4, #CAO_WHY]
	movs	r0, #0
	str	r0, [r4, #CAO_MISS]	@ no check result shown
	ldr	r1, =OWN_PREC
	str	r0, [r1, #PR_CSKIP]	@ no window skipped yet (v1.02.13)
	bl	cal_point		@ point 0
	b	.Lcs_ret
.Lcs_on:
	cmp	r6, #0
	beq	.Lcs_close		@ the dialog closed or the screen left (item 3)
	cmp	r7, #0
	beq	.Lcs_abort		@ the running word cleared by a key (item 5)
	bl	cal_same
	cmp	r0, #0
	bne	.Lcs_stall
	movs	r0, #0
	bl	cal_point		@ the vendor start ran again (item 2): from point 0
	b	.Lcs_ret
.Lcs_close:
	movs	r0, #0
	bl	cal_abort		@ no text: the dialog's objects are gone
	b	.Lcs_ret
.Lcs_abort:
	movs	r0, #1
	bl	cal_abort		@ the dialog stays: its type text set again
	b	.Lcs_ret
.Lcs_stall:
	ldr	r1, =OWN_MEAS
	ldr	r0, [r1, #MO_TARM]
	ldr	r1, [r4, #CAO_G]
	cmp	r0, r1
	beq	.Lcs_still
	str	r0, [r4, #CAO_G]	@ an acquisition since the last pass
	bl	now
	str	r0, [r4, #CAO_TG]
	b	.Lcs_pub
.Lcs_still:
	ldr	r0, [r4, #CAO_TG]
	bl	since
	movw	r1, #CA_STALL_MS
	cmp	r0, r1
	bls	.Lcs_pub
	movs	r0, #CAL_R_STALL
	bl	cal_fail		@ no acquisition for 1.5 s
	b	.Lcs_ret
.Lcs_pub:
	ldr	r1, =OWN_FUNC
	ldr	r0, [r1, #MF_PSEQ]
	ldr	r1, [r4, #CAO_PSEQ]
	cmp	r0, r1
	beq	.Lcs_time		@ no new window
	str	r0, [r4, #CAO_PSEQ]
	subs	r0, r0, r1		@ r0 = publishes since the last pass
	bl	cal_window
	cmp	r0, #0
	bne	.Lcs_ret		@ the point was accepted (next point, store or fail done)
.Lcs_time:
	ldr	r1, =OWN_FUNC		@ the S4.4 bias wait of meas.s holds publication (the start
	ldr	r0, [r1, #MF_BIASP]	@ moved the bias to 0): MF_BIASP != 0
	cbz	r0, .Lcs_limit		@ no wait: the point's time runs
	bl	now			@ while it holds, the point's time starts again each pass,
	str	r0, [r4, #CAO_TPT]	@ so the wait (at most BIAS_MAX_MS) is not counted as the point's
	b	.Lcs_word		@ time; then the step word as usual
.Lcs_limit:
	ldr	r0, [r4, #CAO_TPT]
	bl	since
	ldr	r1, =CA_POINT_MS
	cmp	r0, r1
	bls	.Lcs_word
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	cmp	r0, #11
	beq	.Lcs_end		@ an open point ends with the windows it has
	ldr	r0, [r4, #CAO_NW]
	cmp	r0, #CA_MIN
	bhs	.Lcs_end		@ enough windows: the point's mean so far
	movs	r0, #CAL_R_TIME
	bl	cal_fail		@ fewer than CA_MIN usable windows in a row
	b	.Lcs_ret
.Lcs_end:
	bl	cal_pend
	b	.Lcs_ret
.Lcs_word:
	bl	cal_step_word
.Lcs_ret:
	pop	{r4, r5, r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_guard - r0 = 1 when screen 0x20001168 = 3, item 0x200011A8 = 5 and dialog 0x200011AC != 0
@   (the condition of fn_0800bd5c, app_02.s), else 0. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_guard, %function
cal_guard:
	ldr	r1, =V_SCREEN
	ldr	r0, [r1]
	cmp	r0, #3
	bne	.Lcg_no
	ldr	r1, =V_DISP_A8
	ldr	r0, [r1]
	cmp	r0, #5
	bne	.Lcg_no
	ldr	r1, =V_DIALOG
	ldr	r0, [r1]
	cmp	r0, #0
	beq	.Lcg_no
	movs	r0, #1
	bx	lr
.Lcg_no:
	movs	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_busy - r0 = 1 while a calibration runs: the running word 0x200050E4 != 0, or a sweep of
@   cal.s in progress (CAO_ON != 0; it ends in the next pass when the running word was cleared),
@   else 0. The test of ctl.s key_refused and dset.s ds_check (revision 10 item 4). Changes r0,
@   r1.
@ ----------------------------------------------------------------------------
	.global	cal_busy
	.thumb_func
	.type	cal_busy, %function
cal_busy:
	ldr	r1, =V_CAL_RUN
	ldr	r0, [r1]
	cmp	r0, #0
	bne	.Lcb_yes
	ldr	r1, =OWN_CAL
	ldr	r0, [r1, #CAO_ON]
	cmp	r0, #0
	bne	.Lcb_yes
	bx	lr			@ r0 = 0
.Lcb_yes:
	movs	r0, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_record - the words a calibration start changes, recorded into OWN_CAL: frequency, level,
@   bias, speed, range (cal_point forces it), the type 0x200050E0 and the 30 words 0x200010C0..0x20001137; CAO_REC = 1.
@   Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_record, %function
cal_record:
	ldr	r2, =OWN_CAL
	ldr	r1, =V_BLOCK
	ldr	r0, [r1, #VB_FREQ]
	str	r0, [r2, #CAO_SFREQ]
	ldr	r0, [r1, #VB_LEVEL]
	str	r0, [r2, #CAO_SLEVEL]
	ldr	r0, [r1, #VB_BIAS]
	str	r0, [r2, #CAO_SBIAS]
	ldr	r0, [r1, #VB_SPEED]
	str	r0, [r2, #CAO_SSPEED]
	ldr	r0, [r1, #VB_RANGE]
	str	r0, [r2, #CAO_SRANGE]
	ldr	r1, =V_CAL_TYPE
	ldr	r0, [r1]
	str	r0, [r2, #CAO_STYPE]
	movs	r0, #1
	str	r0, [r2, #CAO_REC]
	ldr	r1, =V_CAL_WORK
	add	r2, r2, #CAO_REL
	movs	r3, #30
.Lrc_copy:
	ldr	r0, [r1], #4
	str	r0, [r2], #4
	subs	r3, r3, #1
	bne	.Lrc_copy
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_restore - the recorded words back (frequency, level, bias, speed, range, type, the 30 words at
@   0x200010C0), then fn_08009f10 (the signal set up for the restored frequency and level).
@   Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_restore, %function
cal_restore:
	push	{r4, lr}
	ldr	r4, =OWN_CAL
	ldr	r1, =V_BLOCK
	ldr	r0, [r4, #CAO_SFREQ]
	str	r0, [r1, #VB_FREQ]
	ldr	r0, [r4, #CAO_SLEVEL]
	str	r0, [r1, #VB_LEVEL]
	ldr	r0, [r4, #CAO_SBIAS]
	str	r0, [r1, #VB_BIAS]
	ldr	r0, [r4, #CAO_SSPEED]
	str	r0, [r1, #VB_SPEED]
	ldr	r0, [r4, #CAO_SRANGE]
	str	r0, [r1, #VB_RANGE]
	ldr	r0, [r4, #CAO_STYPE]
	ldr	r1, =V_CAL_TYPE
	str	r0, [r1]
	add	r1, r4, #CAO_REL
	ldr	r2, =V_CAL_WORK
	movs	r3, #30
.Lrs_copy:
	ldr	r0, [r1], #4
	str	r0, [r2], #4
	subs	r3, r3, #1
	bne	.Lrs_copy
	bl	fn_08009f10		@ DAC, TIM1, ADC for the restored settings
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_settings - r0 = point 0..15: frequency word 0x20001144 = cal_freqs[point / 3], level word
@   0x20001138 = cal_levels[point mod 3] (the literals of app_02.s 760-806; the check point 15:
@   31623 Hz, 0.2 V). Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_settings, %function
cal_settings:
	movs	r1, #3
	udiv	r2, r0, r1		@ r2 = frequency index
	mls	r3, r2, r1, r0		@ r3 = level index
	cmp	r0, #CA_PCHK
	it	eq
	moveq	r3, #1			@ the check point: 0.2 V
	ldr	r1, =cal_freqs
	ldr	r1, [r1, r2, lsl #2]
	ldr	r0, =V_FREQ
	str	r1, [r0]
	ldr	r1, =cal_levels
	ldr	r1, [r1, r3, lsl #2]
	ldr	r0, =V_LEVEL
	str	r1, [r0]
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_expect - r0 = the step word cal_step keeps: 3 x CAO_PT + min(CAO_NW, 2), at most 44 (the
@   check point; 45 is the store's, the CALIBRATION event). Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_expect, %function
cal_expect:
	ldr	r1, =OWN_CAL
	ldr	r0, [r1, #CAO_NW]	@ the point's usable windows
	cmp	r0, #2
	it	hi
	movhi	r0, #2
	ldr	r1, [r1, #CAO_PT]
	add	r1, r1, r1, lsl #1
	add	r0, r0, r1
	cmp	r0, #CA_STEP_ALL - 1
	it	hi
	movhi	r0, #CA_STEP_ALL - 1
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_step_word - the step word 0x200050E8 = cal_expect. Changes r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_step_word, %function
cal_step_word:
	push	{r3, lr}
	bl	cal_expect
	ldr	r2, =V_CAL_STEP
	str	r0, [r2]
	pop	{r3, pc}

@ ----------------------------------------------------------------------------
@ cal_same - r0 = 1 when the frequency and level words hold the point's values and the step word
@   holds cal_expect (the vendor start, ui_44.s 0x0800F740, sets 100 Hz / 0.1 V and step 0), else
@   0. Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_same, %function
cal_same:
	push	{r4, lr}
	bl	cal_expect
	ldr	r1, =V_CAL_STEP
	ldr	r1, [r1]
	cmp	r0, r1
	bne	.Lsa_no
	ldr	r4, =OWN_CAL
	ldr	r0, [r4, #CAO_PT]
	movs	r1, #3
	udiv	r2, r0, r1
	mls	r3, r2, r1, r0
	cmp	r0, #CA_PCHK
	it	eq
	moveq	r3, #1
	ldr	r1, =cal_freqs
	ldr	r1, [r1, r2, lsl #2]
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	cmp	r0, r1
	bne	.Lsa_no
	ldr	r1, =cal_levels
	ldr	r1, [r1, r3, lsl #2]
	ldr	r0, =V_LEVEL
	ldr	r0, [r0]
	cmp	r0, r1
	bne	.Lsa_no
	movs	r0, #1
	pop	{r4, pc}
.Lsa_no:
	movs	r0, #0
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_point - r0 = point: it becomes the point in progress. Frequency and level words
@   (cal_settings), the range word forced (a short sweep 100 ohm, an open 100 kohm; the
@   recorded range comes back at the end), fn_08009f10 (the signal and a measurement restart, which meas.s sees as a
@   change: its window starts again after the 26-ms settle), no window taken (CAO_NW 0), the publish count, the generation and the ticks taken now, the step word, the progress
@   text. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_point, %function
cal_point:
	push	{r4, lr}
	ldr	r4, =OWN_CAL
	str	r0, [r4, #CAO_PT]
	bl	cal_settings
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	movs	r1, #RNG_100K
	cmp	r0, #11
	beq	.Lpt_rng		@ an open: 100 kohm
	movs	r1, #RNG_100
	cmp	r0, #0
	bne	.Lpt_sig		@ a reference (factory mode): the range as it is
.Lpt_rng:
	ldr	r0, =V_BLOCK
	str	r1, [r0, #VB_RANGE]	@ a short: 100 ohm
.Lpt_sig:
	bl	fn_08009f10
	movs	r0, #0
	str	r0, [r4, #CAO_NW]
	ldr	r1, =OWN_FUNC
	ldr	r0, [r1, #MF_PSEQ]
	str	r0, [r4, #CAO_PSEQ]	@ windows published from now on belong to this point
	ldr	r1, =OWN_MEAS
	ldr	r0, [r1, #MO_TARM]
	str	r0, [r4, #CAO_G]
	bl	now
	str	r0, [r4, #CAO_TPT]
	str	r0, [r4, #CAO_TG]
	bl	cal_step_word
	bl	cal_text_point
	pop	{r4, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_window - r0 = publishes since the last pass (>= 1); the window is the published |Z|
@   0x200050C4 and theta 0x200050CC. It is not used when more than one publish came (never with
@   one own_measure call per pass; then one of them would be unseen) or cal_usable refuses it
@   (the no-reading / overload set, a non-finite word): an open point (type 11) skips it, the other
@   types start their windows again (CAO_NW 0).
@   A used window gives the point's sample: short and reference points Z = |Z| e^(j theta); an
@   open point its admittance Y = conj(D) / |D|^2, D = Zo - Zs, Zo = (|Z| + |t0|) e^(j theta), Zs
@   and |t0| of the point's short entry (cal_zs; D = 0: skipped). cal_acc adds it; when the point
@   has its windows, cal_pend gives its result.
@   Returns r0 = 1 when cal_pend ran, else 0. Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_window, %function
cal_window:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{d8, d9}
	ldr	r4, =OWN_CAL
	mov	r7, r0			@ r7 = publishes since the last pass
	ldr	r1, =V_Z
	ldr	r5, [r1]		@ r5 = |Z| bits
	ldr	r1, =V_THETA
	ldr	r6, [r1]		@ r6 = theta bits
	mov	r0, r5
	mov	r1, r6
	bl	cal_usable		@ r0 = 1: a window that can be used
	cmp	r7, #1
	it	ne
	movne	r0, #0			@ more than one publish: not used
	ldr	r1, =V_CAL_TYPE
	ldr	r8, [r1]		@ r8 = type
	cbnz	r0, .Lcw_use
	cmp	r8, #11
	beq	.Lcw_no			@ an open point skips it; its windows stay
	str	r0, [r4, #CAO_NW]	@ a short / reference point starts its windows again
	b	.Lcw_no
.Lcw_use:
	vmov	s0, r6
	bl	meas_cis		@ s0 / s1 = cos / sin theta
	vmov	s2, r5			@ |Z|
	cmp	r8, #11
	beq	.Lcw_open
	vmul.f32	s0, s2, s0	@ Re Z
	vmul.f32	s1, s2, s1	@ Im Z
	b	.Lcw_add
.Lcw_open:
	vmov.f32	s16, s0
	vmov.f32	s17, s1
	vmov.f32	s18, s2
	ldr	r0, [r4, #CAO_PT]
	bl	cal_zs			@ s0 / s1 = Zs, s2 = |t0|
	vadd.f32	s18, s18, s2	@ |Zo| = |Z| + |t0|
	vmul.f32	s3, s18, s16
	vsub.f32	s3, s3, s0	@ s3 = Re D
	vmul.f32	s4, s18, s17
	vsub.f32	s4, s4, s1	@ s4 = Im D
	vmul.f32	s5, s3, s3
	vmla.f32	s5, s4, s4	@ s5 = |D|^2
	vcmp.f32	s5, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lcw_no			@ Zo = Zs: no admittance, skipped
	vdiv.f32	s0, s3, s5	@ Re Y
	vdiv.f32	s1, s4, s5
	vneg.f32	s1, s1		@ Im Y
.Lcw_add:
	bl	cal_acc			@ r0 = 1: the point has its windows
	cbz	r0, .Lcw_ret
	bl	cal_pend
	movs	r0, #1
	b	.Lcw_ret
.Lcw_no:
	movs	r0, #0
.Lcw_ret:
	vpop	{d8, d9}
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_acc - s0 / s1 = the sample (x, y) of a used window (v1.02.13): from the point's 6th window
@   on (5 or more in the ring PR_C, emptied at its first) the Hampel test of meas.s prec_hampel
@   against the last 9 taken: a sample outside is skipped (PR_CSKIP + 1, shown in the status
@   text of the next point) and r0 = 0; else it goes into the ring and cal_sum. Changes r0..r3,
@   r12, s0..s9.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_acc, %function
cal_acc:
	push	{r4, lr}
	sub	sp, sp, #8
	vstr	s0, [sp]
	vstr	s1, [sp, #4]
	ldr	r4, =OWN_PREC + PR_C
	ldr	r3, =OWN_CAL
	ldr	r1, [r3, #CAO_NW]
	cbnz	r1, .Lca_gate
	str	r1, [r4, #RG_CNT]	@ the point's first window: the ring empty
	str	r1, [r4, #RG_HEAD]
.Lca_gate:
	ldr	r1, [r4, #RG_CNT]
	cmp	r1, #5
	blo	.Lca_take
	mov	r0, r4
	mov	r2, sp
	bl	prec_hampel		@ s0 = |sample - med|^2, s1 = its limit^2
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bls	.Lca_take
	ldr	r0, =OWN_PREC		@ an outlier window: skipped, counted
	ldr	r1, [r0, #PR_CSKIP]
	adds	r1, r1, #1
	str	r1, [r0, #PR_CSKIP]
	movs	r0, #0
	b	.Lca_out
.Lca_take:
	mov	r0, r4
	mov	r1, sp
	bl	prec_push
	vldr	s0, [sp]
	vldr	s1, [sp, #4]
	bl	cal_sum
.Lca_out:
	add	sp, sp, #8
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_sum - s0 / s1 = the sample (x, y) of a used window: added to the point's sums in CAO_WIN
@   (the first sample x0 / y0 kept, then sums of the differences d = x - x0 and of d^2, so the
@   spread is not lost in float32 when the mean is far larger than it), CAO_NW + 1. r0 = 1 when
@   the point has its windows: CA_MAX of them (CA_QMAX in a quick calibration, CAO_QUICK); a reference point (types 1..10) CA_REFN; else
@   from CA_MIN on, when the standard error of the mean is within the target: a short (type 0)
@   both Re and Im within cal_tse (0.05 milliohm), an open (type 11) Im Y (the susceptance)
@   within 2 pi f x 0.05 pF (cal_tc), i.e. its capacitance within 0.05 pF. With v = sum d^2 -
@   (sum d)^2 / n, the test is v <= T^2 n (n - 1). Else r0 = 0. Changes r0..r3, s0..s9.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_sum, %function
cal_sum:
	ldr	r3, =OWN_CAL
	add	r2, r3, #CAO_WIN
	ldr	r1, [r3, #CAO_NW]
	cbnz	r1, .Lca_sum
	vstr	s0, [r2]		@ the first sample: the reference x0 / y0
	vstr	s1, [r2, #4]
	movs	r0, #0
	str	r0, [r2, #8]
	str	r0, [r2, #12]
	str	r0, [r2, #16]
	str	r0, [r2, #20]
.Lca_sum:
	vldr	s2, [r2]
	vsub.f32	s2, s0, s2	@ dx
	vldr	s3, [r2, #4]
	vsub.f32	s3, s1, s3	@ dy
	vldr	s4, [r2, #8]
	vadd.f32	s4, s4, s2
	vstr	s4, [r2, #8]		@ sum dx
	vldr	s5, [r2, #12]
	vadd.f32	s5, s5, s3
	vstr	s5, [r2, #12]		@ sum dy
	vldr	s6, [r2, #16]
	vmla.f32	s6, s2, s2
	vstr	s6, [r2, #16]		@ sum dx^2
	vldr	s7, [r2, #20]
	vmla.f32	s7, s3, s3
	vstr	s7, [r2, #20]		@ sum dy^2
	adds	r1, r1, #1
	str	r1, [r3, #CAO_NW]
	ldr	r0, [r3, #CAO_QUICK]
	cmp	r0, #0
	ite	eq
	moveq	r0, #CA_MAX
	movne	r0, #CA_QMAX
	cmp	r1, r0
	bhs	.Lca_yes
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lca_test
	cmp	r0, #11
	beq	.Lca_test
	cmp	r1, #CA_REFN		@ a reference point: a fixed count
	bhs	.Lca_yes
	b	.Lca_not
.Lca_test:
	cmp	r1, #CA_MIN
	blo	.Lca_not
	vmov	s0, r1
	vcvt.f32.u32	s0, s0		@ n
	vdiv.f32	s8, s4, s0
	vmls.f32	s6, s4, s8	@ s6 = vx = sum dx^2 - (sum dx)^2 / n
	vdiv.f32	s8, s5, s0
	vmls.f32	s7, s5, s8	@ s7 = vy
	vmov.f32	s1, #1.0
	vsub.f32	s1, s0, s1
	vmul.f32	s9, s0, s1	@ s9 = n (n - 1)
	cmp	r0, #11
	beq	.Lca_open
	ldr	r0, =cal_tse
	vldr	s8, [r0]		@ T^2, ohm^2
	b	.Lca_k
.Lca_open:
	movs	r0, #0
	vmov	s6, r0			@ an open: G is not judged
	ldr	r0, [r3, #CAO_PT]
	movs	r1, #3
	udiv	r0, r0, r1
	ldr	r1, =cal_freqs
	ldr	r0, [r1, r0, lsl #2]
	vmov	s8, r0
	vcvt.f32.u32	s8, s8		@ f
	ldr	r0, =cal_tc
	vldr	s1, [r0]
	vmul.f32	s8, s8, s1	@ T = 2 pi f 0.05 pF
	vmul.f32	s8, s8, s8	@ T^2
.Lca_k:
	vmul.f32	s8, s8, s9	@ T^2 n (n - 1)
	vcmpe.f32	s6, s8
	vmrs	APSR_nzcv, fpscr
	bgt	.Lca_not
	vcmpe.f32	s7, s8
	vmrs	APSR_nzcv, fpscr
	bgt	.Lca_not
.Lca_yes:
	movs	r0, #1
	bx	lr
.Lca_not:
	movs	r0, #0
	bx	lr

	.ltorg


@ ----------------------------------------------------------------------------
@ cal_usable - r0 = |Z| bits, r1 = theta bits of a published window: r0 = 1 when it can be used,
@   0 for the no-reading / overload set of meas.s (theta -400 or |Z| 1e10) and for a non-finite
@   word. Changes r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_usable, %function
cal_usable:
	ldr	r2, =F_M400
	cmp	r1, r2
	beq	.Lcu_no			@ theta of the no-reading / overload set
	ldr	r2, =F_1E10
	cmp	r0, r2
	beq	.Lcu_no			@ |Z| of that set
	ldr	r2, =EXPM
	and	r0, r0, r2
	cmp	r0, r2
	beq	.Lcu_no			@ |Z| Inf or NaN
	and	r1, r1, r2
	cmp	r1, r2
	beq	.Lcu_no			@ theta Inf or NaN
	movs	r0, #1
	bx	lr
.Lcu_no:
	movs	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_pend - the end of a point (when it has its windows, or at its time limit): an open (type
@   11) its result by cal_ores (the resolved mean open, or "not resolved" |Z| 1e10 and theta
@   +400); a short or reference point the vector mean of its n = CAO_NW (>= CA_MIN) samples, Zbar
@   = x0 + sum dx / n + j (y0 + sum dy / n), stored as |Zbar| and arg Zbar in degrees (meas_deg).
@   Then cal_accept (the open validity check, the next point or the store). Keeps r4..r11,
@   s16..s31; changes r0..r3, r12, s0..s15 and what cal_accept's callees change.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_pend, %function
cal_pend:
	push	{r4, lr}
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	cmp	r0, #11
	bne	.Lpe_z
	bl	cal_ores		@ r0 / r1 = |Z| bits / theta bits of the point's result
	b	.Lpe_acc
.Lpe_z:
	ldr	r1, =OWN_CAL
	ldr	r0, [r1, #CAO_NW]
	add	r1, r1, #CAO_WIN
	vmov	s4, r0
	vcvt.f32.u32	s4, s4		@ n
	vldr	s0, [r1, #12]
	vdiv.f32	s0, s0, s4
	vldr	s2, [r1, #4]
	vadd.f32	s0, s0, s2	@ s0 = Im Zbar
	vldr	s1, [r1, #8]
	vdiv.f32	s1, s1, s4
	vldr	s2, [r1]
	vadd.f32	s1, s1, s2	@ s1 = Re Zbar
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s2, s2
	vmov	r4, s2			@ r4 = |Zbar| bits
	bl	meas_deg		@ s0 = arg Zbar, degrees
	vmov	r1, s0
	mov	r0, r4
.Lpe_acc:
	bl	cal_accept
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_ores - the result of an open point from the sums of its n = CAO_NW usable windows'
@   admittances Y_i = conj(D_i) / |D_i|^2 (cal_window, cal_acc in CAO_WIN). The point's short entry
@   (cal_zs): Zs = |t0| e^(j theta0), or |t0| when theta0 is not a finite angle within +-180
@   (meas_angok; meas_comp then uses no open at that point). Ybar = y0 + sum d / n, S = sum |Y_i -
@   Ybar|^2 = sum |d|^2 - |sum d|^2 / n. Resolved when n >= 2 and
@   |Ybar|^2 > cal_rkn(n) x S, cal_rkn(n) = F(2, 2n - 2; 0.999) / (n (n - 1)): then r0 = |Zo|
@   - |t0| and r1 = arg Zo in degrees (meas_deg), Zo = Zs + conj(Ybar) / |Ybar|^2, the form
@   meas_comp reads back (Zo = (t11 + |t0|) e^(j theta11), Yo = 1 / (Zo - Zs) = Ybar), when
@   |Zo| is below 1e5 (cal_accept then fails the sweep "open low", reason 3) or
@   when the mean passes the gate of revision 14 (a lead stray): B = Im Ybar >= |G| (G = Re
@   Ybar), B > 0 (arg Ybar from +45 to +135 degrees) and B <= 2 pi f 50 pF (cal_cmax x the
@   point's frequency cal_freqs[point / 3]). Else, and when |Zo| - |t0| is not
@   finite (a NaN fails the compares as well): "not resolved", r0 = 1e10 (F_1E10) and r1 = +400
@   (F_P400). Keeps r4..r11, s16..s31; changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_ores, %function
cal_ores:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{d8, d9, d10, d11}
	ldr	r7, =OWN_CAL
	ldr	r5, [r7, #CAO_NW]	@ r5 = n
	cmp	r5, #2
	blo	.Lor_none		@ fewer than 2 windows: no scatter to judge the mean by
	ldr	r0, [r7, #CAO_PT]
	bl	cal_zs			@ s0 / s1 = Zs of the point's short entry, s2 = |t0|
	vmov.f32	s16, s0		@ s16 = Re Zs
	vmov.f32	s17, s1		@ s17 = Im Zs
	vmov.f32	s21, s2		@ s21 = |t0|
	add	r4, r7, #CAO_WIN
	vmov	s22, r5
	vcvt.f32.u32	s22, s22	@ s22 = n
	vldr	s0, [r4, #8]
	vdiv.f32	s2, s0, s22
	vldr	s1, [r4]
	vadd.f32	s18, s1, s2	@ s18 = Re Ybar
	vldr	s3, [r4, #16]
	vmls.f32	s3, s0, s2	@ sum dx^2 - (sum dx)^2 / n
	vldr	s0, [r4, #12]
	vdiv.f32	s2, s0, s22
	vldr	s1, [r4, #4]
	vadd.f32	s19, s1, s2	@ s19 = Im Ybar
	vldr	s4, [r4, #20]
	vmls.f32	s4, s0, s2
	vadd.f32	s20, s3, s4	@ s20 = S
	vmul.f32	s0, s18, s18
	vmla.f32	s0, s19, s19	@ s0 = |Ybar|^2
	vmov	r6, s0			@ |Ybar|^2 kept over the call
	mov	r0, r5
	bl	cal_rkn			@ s0 = F(2, 2n - 2; 0.999) / (n (n - 1))
	vmov.f32	s1, s0
	vmov	s0, r6
	vmul.f32	s1, s1, s20
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ble	.Lor_none		@ not above its scatter's limit (or unordered): not resolved
	vdiv.f32	s2, s18, s0	@ Re conj(Ybar) / |Ybar|^2
	vdiv.f32	s3, s19, s0
	vadd.f32	s2, s2, s16	@ s2 = Re Zo
	vsub.f32	s3, s17, s3	@ s3 = Im Zo
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3
	vsqrt.f32	s23, s4		@ |Zo|
	vabs.f32	s4, s18		@ the gate (revision 14): a lead stray; s4 = |G|
	vcmpe.f32	s19, s4
	vmrs	APSR_nzcv, fpscr
	blt	.Lor_none		@ B < |G| (or unordered): arg Ybar outside +45 .. +135 degrees
	vcmpe.f32	s19, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lor_none		@ B = G = 0: no susceptance
	ldr	r0, [r7, #CAO_PT]
	movs	r1, #3
	udiv	r0, r0, r1		@ frequency index
	ldr	r1, =cal_freqs
	ldr	r0, [r1, r0, lsl #2]
	vmov	s4, r0
	vcvt.f32.u32	s4, s4		@ f
	ldr	r0, =cal_cmax
	vldr	s5, [r0]		@ 2 pi 200 pF
	vmul.f32	s4, s4, s5	@ the susceptance of 200 pF at f
	vcmpe.f32	s19, s4
	vmrs	APSR_nzcv, fpscr
	bgt	.Lor_none		@ C above 200 pF: no lead stray
.Lor_keep:
	vsub.f32	s23, s23, s21	@ s23 = |Zo| - |t0|, the entry's form
	vmov	r0, s23
	and	r0, r0, #EXPM
	cmp	r0, #EXPM
	beq	.Lor_none		@ not finite
	vmov.f32	s0, s3
	vmov.f32	s1, s2
	bl	meas_deg		@ s0 = arg Zo, degrees
	vmov	r1, s0
	vmov	r0, s23
	b	.Lor_ret
.Lor_none:
	ldr	r0, =F_1E10		@ "not resolved"
	ldr	r1, =F_P400
.Lor_ret:
	vpop	{d8, d9, d10, d11}
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_zs - r0 = point: s0 / s1 = Re / Im Zs and s2 = |t0| of its short (type 0) entry in the user
@   table (cal_entry, read only): Zs = |t0| e^(j theta0), or |t0| when theta0 is not a finite angle
@   within +-180 (meas_angok), as meas_comp forms it. The check point 15 (cal_zck): Zs of the
@   lead model at 31.6 kHz (0 when it has no usable short) and s2 = the blended t0 that
@   meas_publish took off its |Z| (cal_lead). Keeps r4..r11, s16..s31; changes r0..r3, r12,
@   s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_zs, %function
cal_zs:
	cmp	r0, #CA_PCHK
	beq	cal_zck
	push	{r4, lr}
	vpush	{d8}			@ 16 bytes: the stack stays 8-aligned
	bl	cal_entry		@ r0 = the point's short entry
	mov	r4, r0
	vldr	s0, [r4]
	vabs.f32	s16, s0		@ s16 = |t0|
	vldr	s0, [r4, #0x2D0]	@ theta0
	bl	meas_angok
	cbz	r0, .Lzs_real		@ theta0 unusable: Zs = |t0|
	vldr	s0, [r4, #0x2D0]
	bl	meas_cis		@ s0 / s1 = cos / sin theta0
	vmul.f32	s0, s16, s0	@ Re Zs
	vmul.f32	s1, s16, s1	@ Im Zs
	b	.Lzs_ret
.Lzs_real:
	vmov.f32	s0, s16
	movs	r0, #0
	vmov	s1, r0
.Lzs_ret:
	vmov.f32	s2, s16
	vpop	{d8}
	pop	{r4, pc}

	.thumb_func
	.type	cal_zck, %function
cal_zck:
	push	{r4, r5, r8, lr}
	vpush	{s22-s29}
	bl	cal_lead
	vmov.f32	s0, s24
	vmov.f32	s1, s25
	vmov.f32	s2, s22
	cbnz	r0, 1f
	movs	r0, #0			@ no usable short: Zs = 0
	vmov	s0, r0
	vmov	s1, r0
1:	vpop	{s22-s29}
	pop	{r4, r5, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_lead - the lead model at the check frequency (B6b): own_fcal(31623) -> the entries A / B,
@   w, the frequency made; co_lead with the 0.2 V entries -> r0 = 1 with s24 / s25 = Zs and, r8
@   = 1, s26 / s27 = Yo; r0 = 0: A's short unusable. s22 = t0_A + w (t0_B - t0_A), the type-0
@   words of the two rows: what meas_publish's screen-3 blend took off an open point's |Z|.
@   Keeps r4..r7, r9..r11, s16..s21, s29..s31; changes r0..r3, r8, r12, s0..s15, s22..s28.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_lead, %function
cal_lead:
	push	{r4, r5, r6, lr}
	movw	r0, #CA_FCHK
	bl	own_fcal		@ r0 / r1 = A / B, s0 = w, s3 = the frequency made
	mov	r4, r0
	mov	r5, r1
	vmov.f32	s22, s0		@ w and f kept over fn_080090a4 (it keeps s16..s31)
	vmov.f32	s25, s3
	ldr	r6, =F_LVL02
	vmov	s0, r6
	bl	fn_080090a4		@ r0 = A's row
	vldr	s23, [r0]
	mov	r0, r5
	vmov	s0, r6
	bl	fn_080090a4		@ B's
	vldr	s0, [r0]
	vsub.f32	s0, s0, s23
	vmla.f32	s23, s22, s0	@ the blended t0
	vmov.f32	s0, s22		@ w
	vmov.f32	s22, s23
	vmov.f32	s1, s25		@ f
	mov	r0, r4
	mov	r1, r5
	mov	r2, r6
	bl	co_lead
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ cal_check - B6b: after a short / open sweep's store, its check point (CAO_CHK, measured at
@   31.6 kHz, 0.2 V) against the lead model of the entries just stored (cal_lead). Short: Zm =
@   |Z| e^(j theta), miss d = |Zm - Zs|, too big above 5 mohm + |Zs| / 10. Open (its result
@   resolved, the model with an open): Ym = 1 / (Zo - Zs), Zo = (|Z| + t0) e^(j theta), d = |Ym
@   - Yo|, too big above 2 pi f 0.2 pF + |Yo| / 10. Too big: CAO_MISS = 100 d / |model|
@   rounded, 1..999 (cal_text_status shows it); else 0. Nothing is stored. Keeps r4..r11,
@   s16..s31; changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_check, %function
cal_check:
	push	{r4, r5, r8, lr}
	vpush	{s16-s31}
	ldr	r4, =OWN_CAL
	movs	r0, #0
	str	r0, [r4, #CAO_MISS]
	bl	cal_npts
	cmp	r0, #CA_PTS
	bls	.Lkc_out		@ a reference sweep: no check point
	bl	cal_lead
	cmp	r0, #0
	beq	.Lkc_out		@ no usable short: no model
	add	r0, r4, #CAO_CHK
	ldr	r5, [r0, #4]		@ r5 = theta bits
	vldr	s16, [r0]		@ s16 = |Z|
	vmov	s0, r5
	bl	meas_angok
	cmp	r0, #0
	beq	.Lkc_out		@ no result (an open "not resolved": theta +400)
	vmov	s0, r5
	bl	meas_cis		@ s0 / s1 = cos / sin theta
	ldr	r2, =cal_chk
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	cmp	r0, #11
	beq	.Lkc_open
	vmul.f32	s2, s16, s0
	vsub.f32	s2, s2, s24
	vmul.f32	s3, s16, s1
	vsub.f32	s3, s3, s25	@ s2 / s3 = Zm - Zs
	vmul.f32	s4, s24, s24
	vmla.f32	s4, s25, s25
	vldr	s6, [r2]		@ 5 mohm
	b	.Lkc_cmp
.Lkc_open:
	cmp	r8, #0
	beq	.Lkc_out		@ the model has no open
	vadd.f32	s16, s16, s22	@ |Zo| = |Z| + t0
	vmul.f32	s2, s16, s0
	vsub.f32	s2, s2, s24	@ Re D
	vmul.f32	s3, s16, s1
	vsub.f32	s3, s3, s25	@ Im D
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3
	vcmp.f32	s4, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lkc_out
	vdiv.f32	s2, s2, s4	@ Re Ym
	vdiv.f32	s3, s3, s4
	vneg.f32	s3, s3		@ Im Ym
	vsub.f32	s2, s2, s26
	vsub.f32	s3, s3, s27	@ s2 / s3 = Ym - Yo
	vmul.f32	s4, s26, s26
	vmla.f32	s4, s27, s27
	vldr	s6, [r2, #4]		@ 2 pi f 0.2 pF
.Lkc_cmp:				@ s2 / s3 = the miss, s4 = |model|^2, s6 = the floor
	vsqrt.f32	s5, s4		@ |model|
	vmul.f32	s2, s2, s2
	vmla.f32	s2, s3, s3
	vsqrt.f32	s2, s2		@ d
	vmov.f32	s7, #10.0
	vmul.f32	s8, s2, s7	@ 10 d
	vmov.f32	s9, s5
	vmla.f32	s9, s6, s7	@ 10 floor + |model|
	vcmpe.f32	s8, s9
	vmrs	APSR_nzcv, fpscr
	ble	.Lkc_out		@ within (or unordered)
	vldr	s7, [r2, #8]		@ 100
	vmul.f32	s2, s2, s7
	vdiv.f32	s2, s2, s5
	vmov.f32	s3, #0.5
	vadd.f32	s2, s2, s3
	vcvt.u32.f32	s2, s2		@ saturates; |model| 0: the most
	vmov	r0, s2
	cmp	r0, #1
	it	lo
	movlo	r0, #1
	movw	r1, #999
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	str	r0, [r4, #CAO_MISS]
.Lkc_out:
	vpop	{s16-s31}
	pop	{r4, r5, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_npts - r0 = the points of the sweep: 16 for a short or open (type 0 / 11: 15 entries, then
@   the check point), 15 for a reference sweep (factory mode). Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_npts, %function
cal_npts:
	ldr	r1, =V_CAL_TYPE
	ldr	r1, [r1]
	movs	r0, #CA_PTS
	cmp	r1, #0
	it	ne
	cmpne	r1, #11
	it	eq
	addeq	r0, r0, #1
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_ofill - the low-frequency fill of an open sweep (revision 14, rule 3b),
@   from cal_accept after the 15th result and before cal_commit: every 100 Hz and 120 Hz
@   point (0..5) whose result in CAO_RES is "not resolved" (theta +400) takes the first resolved
@   source of cal_fsrc for its level (the same level at 1 kHz, at 10 kHz, then the other 1 kHz
@   levels ascending). A source passed cal_ores's gate, so it is a capacitive stray of at most 50
@   pF. Source: D = Zo_src - Zs_src, Zo_src = (|Z|_src + |t0_src|) e^(j theta_src) from its result,
@   Zs_src by cal_zs; its susceptance B_src = -Im D / |D|^2, its C = B_src / (2 pi f_src) kept at
@   f_low with no conductance: B_low = B_src f_low / f_src, so 1 / B_low = |D|^2 f_src / (-Im D
@   f_low). Target: Zo_low = Zs_low + 1 / (j B_low) = Zs_low - j / B_low (Zs_low by cal_zs), its
@   result |Zo_low| - |t0_low| and arg Zo_low in degrees (meas_deg), the form meas_comp reads back
@   (Yo = 1 / (Zo_low - Zs_low) = j B_low). 1 / B_low not above 0 or a non-finite result: the point
@   stays "not resolved". Writes only CAO_RES (the table is written by cal_commit). Keeps r4..r11,
@   s16..s31; changes r0..r3, r12, s0..s15.
@   Registers: r4 OWN_CAL, r5 target point, r6 source slot 0..3, r7 source point, r8 the level's
@   cal_fsrc row; s16 / s17 Zs_src, then Re / Im Zo_low, s18 |t0_src|, s19 1 / B_low.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_ofill, %function
cal_ofill:
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{d8, d9, d10, d11}	@ 56 bytes in all: the stack stays 8-aligned
	ldr	r4, =OWN_CAL
	movs	r5, #0			@ r5 = target point
.Lof_pt:
	add	r0, r4, #CAO_RES
	add	r0, r0, r5, lsl #3
	ldr	r1, [r0, #4]
	ldr	r2, =F_P400
	cmp	r1, r2
	bne	.Lof_next		@ resolved (passed the gate): kept
	movs	r1, #3
	udiv	r2, r5, r1
	mls	r3, r2, r1, r5		@ r3 = level index
	ldr	r8, =cal_fsrc
	add	r8, r8, r3, lsl #2	@ r8 = the 4 sources of this level
	movs	r6, #0
.Lof_src:
	ldrb	r7, [r8, r6]		@ r7 = source point
	add	r0, r4, #CAO_RES
	add	r0, r0, r7, lsl #3
	ldr	r1, [r0, #4]
	ldr	r2, =F_P400
	cmp	r1, r2
	bne	.Lof_have		@ the first resolved source
	adds	r6, r6, #1
	cmp	r6, #4
	blo	.Lof_src
	b	.Lof_next		@ none resolved: stays "not resolved"
.Lof_have:
	mov	r0, r7
	bl	cal_zs			@ the source's Zs and |t0|
	vmov.f32	s16, s0
	vmov.f32	s17, s1
	vmov.f32	s18, s2
	add	r0, r4, #CAO_RES
	add	r0, r0, r7, lsl #3
	vldr	s0, [r0, #4]		@ theta_src (a meas_deg angle within +-180)
	bl	meas_cis		@ s0 / s1 = cos / sin theta_src
	add	r0, r4, #CAO_RES
	add	r0, r0, r7, lsl #3
	vldr	s2, [r0]		@ |Z|_src = |Zo_src| - |t0_src|
	vadd.f32	s2, s2, s18	@ |Zo_src|
	vmul.f32	s3, s2, s0
	vsub.f32	s3, s3, s16	@ s3 = Re D
	vmul.f32	s4, s2, s1
	vsub.f32	s4, s4, s17	@ s4 = Im D
	vmul.f32	s5, s3, s3
	vmla.f32	s5, s4, s4	@ s5 = |D|^2
	vneg.f32	s4, s4		@ s4 = -Im D (B_src |D|^2)
	ldr	r2, =cal_freqs
	movs	r1, #3
	udiv	r0, r7, r1
	ldr	r0, [r2, r0, lsl #2]
	vmov	s6, r0
	vcvt.f32.u32	s6, s6		@ f_src
	udiv	r0, r5, r1
	ldr	r0, [r2, r0, lsl #2]
	vmov	s7, r0
	vcvt.f32.u32	s7, s7		@ f_low
	vmul.f32	s5, s5, s6
	vmul.f32	s4, s4, s7
	vdiv.f32	s19, s5, s4	@ s19 = 1 / B_low = |D|^2 f_src / (-Im D f_low)
	vcmpe.f32	s19, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lof_next		@ no positive susceptance (or unordered): stays
	mov	r0, r5
	bl	cal_zs			@ s0 / s1 = Zs_low, s2 = |t0_low|
	vmov.f32	s16, s0		@ s16 = Re Zo_low = Re Zs_low
	vsub.f32	s17, s1, s19	@ s17 = Im Zo_low = Im Zs_low - 1 / B_low
	vmov.f32	s18, s2		@ s18 = |t0_low|
	vmul.f32	s0, s16, s16
	vmla.f32	s0, s17, s17
	vsqrt.f32	s0, s0
	vsub.f32	s20, s0, s18	@ s20 = |Zo_low| - |t0_low|, the entry's form
	vmov	r0, s20
	and	r0, r0, #EXPM
	cmp	r0, #EXPM
	beq	.Lof_next		@ not finite: stays
	vmov.f32	s0, s17
	vmov.f32	s1, s16
	bl	meas_deg		@ s0 = arg Zo_low, degrees
	add	r0, r4, #CAO_RES
	add	r0, r0, r5, lsl #3
	vstr	s20, [r0]
	vstr	s0, [r0, #4]		@ the point's result: the filled open
.Lof_next:
	adds	r5, r5, #1
	cmp	r5, #6
	blo	.Lof_pt
	vpop	{d8, d9, d10, d11}
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_rkn - r0 = n (2..CA_MAX): s0 = (1000^(1 / (n - 1)) - 1) / n, the F-test limit of cal_ores;
@   n <= 9 from cal_rk, else e^x - 1 for x = ln 1000 / (n - 1) <= 0.768 by its series to x^7 / 7!
@   (Horner; the next term is below 2e-6 of the sum). Changes r0, r1, s0..s3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_rkn, %function
cal_rkn:
	cmp	r0, #9
	bhi	.Lrk_series
	ldr	r1, =cal_rk - 8
	add	r1, r1, r0, lsl #2
	vldr	s0, [r1]
	bx	lr
.Lrk_series:
	vmov	s2, r0
	vcvt.f32.u32	s2, s2		@ n
	vmov.f32	s1, #1.0
	vsub.f32	s3, s2, s1	@ n - 1
	ldr	r1, =cal_ln1k
	vldr	s0, [r1]
	vdiv.f32	s3, s0, s3	@ s3 = x
	vmov.f32	s0, s1		@ s0 = 1 (the innermost factor)
	movs	r1, #7
.Lrk_h:
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vdiv.f32	s1, s3, s1	@ x / k
	vmov.f32	s2, #1.0
	vmla.f32	s2, s1, s0	@ 1 + (x / k) acc
	vmov.f32	s0, s2
	subs	r1, r1, #1
	cmp	r1, #1
	bhi	.Lrk_h
	vmul.f32	s0, s0, s3	@ e^x - 1 = x (1 + x/2 (1 + x/3 (...)))
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1	@ / n
	bx	lr

@ ----------------------------------------------------------------------------
@ own_cal_key - in place of ldr.w r2, [r1, #0xb64] in fn_0800f5e8's calibration item (ui_44.s
@   0x0800F6F0): r2 = the type word 0x200050E0 ([r1 + 0xb64]); r0 = the key. Up (2) or down (0x20)
@   while no sweep runs (cal_busy 0) flips CAO_QUICK and gives r0 = 0 (no vendor branch then: the
@   dialog is redrawn by fn_0800e6c8, own_cal_mtitle shows the mode). Ends with cmp r0, #4 (the
@   flags of the vendor's beq after the site). Keeps r1, r3..r11.
@ ----------------------------------------------------------------------------
	.global	own_cal_key
	.thumb_func
	.type	own_cal_key, %function
own_cal_key:
	ldr	r2, [r1, #0xb64]
	cmp	r0, #2
	beq	.Lck_flip
	cmp	r0, #0x20
	bne	.Lck_out
.Lck_flip:
	push	{r1, r2, r3, lr}
	bl	cal_busy
	cbnz	r0, .Lck_busy
	ldr	r1, =OWN_CAL
	ldr	r0, [r1, #CAO_QUICK]
	eor	r0, r0, #1
	str	r0, [r1, #CAO_QUICK]
.Lck_busy:
	movs	r0, #0			@ busy too: the key does nothing
	pop	{r1, r2, r3, lr}
.Lck_out:
	cmp	r0, #4
	bx	lr

@ ----------------------------------------------------------------------------
@ own_cal_mtitle - in place of ldr.w r1, [r1, r0, lsl #2] (the dialog title 0x20000034[lang], ui_43.s
@   0x0800F16E) in fn_0800e6c8 mode 5: r1 = "Full" or "Quick" by CAO_QUICK. Changes r1.
@ ----------------------------------------------------------------------------
@ own_dlg_sfx - in place of the suffix choice at 0x08009A22 (app_01.s fn_08009974, OK on items
@   0 / 5 / 6: the dialog title "%s%s"); r1 = the menu item, r4 = 0x2000115C. Returns r3 =
@   "(FACT)" (0x08009B08) in factory mode (word 0x200011C0 = 2), else for item 5 r2 = "Calibrate"
@   and r3 = " Kelvin clips" / " probes" (V_PROBES 1: the set the sweep writes, v1.02.1), else ""
@   (0x08009AFC). Changes r0, r2 (item 5), r3, flags.
	.global	own_dlg_sfx
	.thumb_func
	.type	own_dlg_sfx, %function
own_dlg_sfx:
	ldr	r0, [r4, #0x64]
	cmp	r0, #2
	beq	.Lds_fact
	ldr	r3, =0x08009AFC
	cmp	r1, #5
	it	ne
	bxne	lr
	ldr	r2, =txt_calib
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	ite	eq
	ldreq	r3, =txt_pointy
	ldrne	r3, =txt_kelvin
	bx	lr
.Lds_fact:
	ldr	r3, =0x08009B08
	bx	lr

	.global	own_cal_mtitle
	.thumb_func
	.type	own_cal_mtitle, %function
own_cal_mtitle:
	ldr	r1, =OWN_CAL
	ldr	r1, [r1, #CAO_QUICK]
	cmp	r1, #0
	ite	eq
	ldreq	r1, =txt_full
	ldrne	r1, =txt_quick
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_accept - r0 = |Z| bits, r1 = theta bits: the result of the point in progress. An open
@   (type 11) needs |Z| + the point's short entry (cal_entry) >= 1e5, else cal_fail(CAL_R_OPEN).
@   The result is kept in CAO_RES (the check point's in CAO_CHK); then the next point, or the
@   store after the last (cal_npts; cal_commit),
@   for an open sweep after cal_ofill (revision 14: the 100 / 120 Hz points "not resolved" filled
@   from 1 / 10 kHz). Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_accept, %function
cal_accept:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_CAL
	mov	r5, r0
	mov	r6, r1
	ldr	r0, [r4, #CAO_PT]
	add	r1, r4, #CAO_RES
	add	r1, r1, r0, lsl #3
	cmp	r0, #CA_PCHK
	it	eq
	addweq	r1, r4, #CAO_CHK	@ the check point: kept apart, never stored
	strd	r5, r6, [r1]
	adds	r5, r0, #1
	bl	cal_npts
	cmp	r5, r0
	bhs	.Lac_store
	mov	r0, r5
	bl	cal_point		@ the next point
	pop	{r4, r5, r6, pc}
.Lac_store:
	ldr	r0, =V_CAL_TYPE
	ldr	r0, [r0]
	cmp	r0, #11
	bne	.Lac_commit
	bl	cal_ofill		@ an open sweep: 100 / 120 Hz "not resolved" from 1 / 10 kHz
.Lac_commit:
	bl	cal_commit		@ all 15: the table, then the finish
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ cal_entry - r0 = point: r0 = 0x20000B20 + 0x90 (point / 3) + 0x30 (point mod 3), the type-0
@   word of its user-table row (fn_0800bb64's offsets, app_02.s header). Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_entry, %function
cal_entry:
	movs	r1, #3
	udiv	r2, r0, r1		@ frequency index
	mls	r3, r2, r1, r0		@ level index
	movs	r1, #0x90
	mul	r2, r2, r1
	movs	r1, #0x30
	mla	r2, r3, r1, r2
	ldr	r0, =V_CAL_COPY
	add	r0, r0, r2
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_commit - the store of the 15 results. Step word 45; the published |Z| /
@   theta words kept; the type 0x200050E0 = the recorded type (item 5); its 30 entries copied to
@   CAO_SNAP; for each point: frequency and level words (no fn_08009f10), |Z| / theta words = the
@   result, fn_0800bb64 (the vendor checks and store). r0 = 0 from it (it has set status 3,
@   cleared 0x200050E4 / E8, beeped and set its text): the 30 entries written back, the words back,
@   the reason CAL_R_CHECK with the point, the settings back (cal_restore), the fail text. All
@   stored: the words back, cal_finish. ev_detect (ctl.s, later in the same pass) never sees the
@   results in the words. Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_commit, %function
cal_commit:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_CAL
	ldr	r0, =V_CAL_STEP
	movs	r1, #CA_STEP_ALL
	str	r1, [r0]
	ldr	r0, =V_Z
	ldr	r7, [r0]		@ r7 = |Z| word of the last publish
	ldr	r0, =V_THETA
	ldr	r8, [r0]		@ r8 = theta word
	ldr	r0, [r4, #CAO_STYPE]
	ldr	r1, =V_CAL_TYPE
	str	r0, [r1]
	movs	r0, #0
	bl	cal_snap		@ r0 = 0: the entries into CAO_SNAP
	movs	r5, #0			@ r5 = point
.Lcm_next:
	mov	r0, r5
	bl	cal_settings		@ the row fn_0800bb64 indexes (fn_0800a004, fn_08009fe0)
	add	r0, r4, #CAO_RES
	add	r0, r0, r5, lsl #3
	ldrd	r1, r2, [r0]
	ldr	r0, =V_Z
	str	r1, [r0]
	ldr	r0, =V_THETA
	str	r2, [r0]
	bl	fn_0800bb64
	cmp	r0, #0
	beq	.Lcm_fail
	adds	r5, r5, #1
	cmp	r5, #CA_PTS
	blo	.Lcm_next
	ldr	r0, =V_Z
	str	r7, [r0]
	ldr	r0, =V_THETA
	str	r8, [r0]
	bl	cal_check		@ the 31.6 kHz check against the entries just stored
	bl	cal_finish
	pop	{r4, r5, r6, r7, r8, pc}
.Lcm_fail:
	movs	r0, #1
	bl	cal_snap		@ r0 = 1: the entries written back
	ldr	r0, =V_Z
	str	r7, [r0]
	ldr	r0, =V_THETA
	str	r8, [r0]
	str	r5, [r4, #CAO_FAILP]
	movs	r0, #CAL_R_CHECK
	str	r0, [r4, #CAO_WHY]
	bl	cal_restore
	movs	r0, #0
	str	r0, [r4, #CAO_ON]
	bl	cal_text_fail
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_snap - r0 = 0: the 15 |Z| entries and the 15 theta entries (+0x2D0) of the type
@   CAO_STYPE, point by point, copied into CAO_SNAP; r0 = 1: copied back from it into the user
@   table (the only write of cal.s into the table). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_snap, %function
cal_snap:
	push	{r4, r5, r6, r7, r8, lr}
	mov	r8, r0			@ r8 = direction
	ldr	r4, =OWN_CAL
	ldr	r6, [r4, #CAO_STYPE]
	lsls	r6, r6, #2		@ r6 = 4 x type
	add	r5, r4, #CAO_SNAP	@ r5 = snapshot slot
	movs	r7, #0			@ r7 = point
.Lsn_next:
	mov	r0, r7
	bl	cal_entry
	add	r0, r0, r6		@ r0 = the type's |Z| entry of the point
	cmp	r8, #0
	bne	.Lsn_back
	ldr	r1, [r0]
	str	r1, [r5, #0]
	ldr	r1, [r0, #0x2D0]
	str	r1, [r5, #4]
	b	.Lsn_step
.Lsn_back:
	ldr	r1, [r5, #0]
	str	r1, [r0]
	ldr	r1, [r5, #4]
	str	r1, [r0, #0x2D0]
.Lsn_step:
	adds	r5, r5, #8
	adds	r7, r7, #1
	cmp	r7, #CA_PTS
	blo	.Lsn_next
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ cal_finish - the finish (S1.9; fn_0800bcd8's steps without its 1 kHz / 0.6 V and its
@   factory copy): status 0x200050EC = 2, fn_08008120(0x32), the running word 0, the recorded
@   settings back (cal_restore, with fn_08009f10), CAO_ON = 0, own_save (one save; cal_save_ret is
@   the return address the emulator's named-save gate expects), the vendor's status text in F2.
@   Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_finish, %function
cal_finish:
	push	{r4, lr}
	ldr	r4, =OWN_CAL
	ldr	r0, =V_CAL_STATUS
	movs	r1, #2
	str	r1, [r0]
	movs	r0, #CA_BEEP
	bl	fn_08008120		@ one beep, as fn_0800bcd8
	ldr	r0, =V_CAL_RUN
	movs	r1, #0
	str	r1, [r0]
	bl	cal_restore
	movs	r0, #0
	str	r0, [r4, #CAO_ON]
	bl	own_save
	.global	cal_save_ret
cal_save_ret:
	bl	cal_text_status
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_fail - r0 = reason CAL_R_*: the sweep fails at the point in progress, as fn_0800bb64's fail
@   path (app_02.s .L0800bc06): 0x200050E4 = 0, 0x200050E8 = 0, status 3, fn_08008120(0x32),
@   fn_08011c68(0x32), fn_08008120(0x32); then the settings back (cal_restore), CAO_ON = 0, the
@   point and the reason in the dialog. Nothing is stored or saved. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_fail, %function
cal_fail:
	push	{r4, lr}
	ldr	r4, =OWN_CAL
	str	r0, [r4, #CAO_WHY]
	ldr	r0, [r4, #CAO_PT]
	str	r0, [r4, #CAO_FAILP]
	movs	r1, #0
	ldr	r0, =V_CAL_RUN
	str	r1, [r0]
	ldr	r0, =V_CAL_STEP
	str	r1, [r0]
	ldr	r0, =V_CAL_STATUS
	movs	r1, #3
	str	r1, [r0]
	movs	r0, #CA_BEEP
	bl	fn_08008120
	movs	r0, #CA_BEEP
	bl	fn_08011c68
	movs	r0, #CA_BEEP
	bl	fn_08008120
	bl	cal_restore
	movs	r0, #0
	str	r0, [r4, #CAO_ON]
	bl	cal_text_fail
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ cal_abort - r0 = 1 when the dialog is still open: the sweep ends without a result (a type key
@   cleared the running word, or the dialog / the screen was left). 0x200050E4, E8 and EC = 0, the
@   reason CAL_R_ABORT with the point, the settings and the type back (cal_restore), CAO_ON = 0;
@   with the dialog open its type text set again from the restored type (the key handler drew the
@   new one: fn_080228d0(word 0x20005958, word 0x2000009C[12 language + type]), as fn_0800e6c8
@   mode 5 prints it). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_abort, %function
cal_abort:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_CAL
	mov	r5, r0
	movs	r1, #0
	ldr	r0, =V_CAL_RUN
	str	r1, [r0]
	ldr	r0, =V_CAL_STEP
	str	r1, [r0]
	ldr	r0, =V_CAL_STATUS
	str	r1, [r0]
	movs	r0, #CAL_R_ABORT
	str	r0, [r4, #CAO_WHY]
	ldr	r0, [r4, #CAO_PT]
	str	r0, [r4, #CAO_FAILP]
	bl	cal_restore
	movs	r0, #0
	str	r0, [r4, #CAO_ON]
	cmp	r5, #0
	beq	.Lab_ret
	ldr	r0, =V_TYPE_TXT
	ldr	r0, [r0]
	cmp	r0, #0
	beq	.Lab_ret
	ldr	r1, =V_LANGUAGE
	ldr	r1, [r1]
	add	r1, r1, r1, lsl #1	@ 3 language
	ldr	r2, =V_CAL_TYPE
	ldr	r2, [r2]
	add	r2, r2, r1, lsl #2	@ 12 language + type
	ldr	r1, =V_TYPE_NAMES
	ldr	r1, [r1, r2, lsl #2]
	bl	fn_080228d0
.Lab_ret:
	pop	{r4, r5, r6, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ cal_text_point - the dialog status text "n/15" ("n/15 skip k" once the Hampel test of cal_acc
@   skipped k windows in this sweep) and the point's frequency and level (cal_names), two lines,
@   font F1. Nothing when the object word 0x20005960 is 0. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_text_point, %function
cal_text_point:
	push	{r4, r5, r6, lr}
	sub	sp, #8
	bl	cal_npts
	mov	r5, r0			@ r5 = points of the sweep
	bl	cal_font_f1		@ r0 = the object, or 0
	cmp	r0, #0
	beq	.Ltp_ret
	ldr	r4, =OWN_CAL
	ldr	r3, [r4, #CAO_PT]
	ldr	r1, =cal_names
	ldr	r6, [r1, r3, lsl #2]	@ r6 = the point's name
	adds	r2, r3, #1		@ n = point + 1
	mov	r3, r5
	ldr	r1, =OWN_PREC
	ldr	r1, [r1, #PR_CSKIP]
	cbnz	r1, .Ltp_skip
	str	r6, [sp]
	ldr	r1, =txt_point		@ "n/16" over the point's name
	b	.Ltp_put
.Ltp_skip:				@ windows skipped by the Hampel test so far (v1.02.13):
	str	r1, [sp]		@   "n/16 skip k" over the point's name
	str	r6, [sp, #4]
	ldr	r1, =txt_pskip
.Ltp_put:
	bl	fn_080228d0
	ldr	r0, [r4, #CAO_PT]	@ the bar: the points done
	mov	r1, r5
	bl	cal_bar
.Ltp_ret:
	add	sp, #8
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ cal_text_fail - the dialog status text "Fail n/16" (of the sweep's points, cal_npts) and the
@   reason (cal_why), two lines, font F1 (FN 1.5: the point and the reason). Nothing when the
@   object word is 0. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_text_fail, %function
cal_text_fail:
	push	{r4, r5, r6, lr}
	sub	sp, #8
	bl	cal_npts
	mov	r5, r0
	bl	cal_font_f1
	cmp	r0, #0
	beq	.Ltf_ret
	ldr	r4, =OWN_CAL
	ldr	r2, [r4, #CAO_FAILP]
	adds	r2, r2, #1		@ n = point + 1
	ldr	r3, [r4, #CAO_WHY]
	ldr	r1, =cal_why
	ldr	r3, [r1, r3, lsl #2]
	str	r3, [sp]
	mov	r3, r5
	ldr	r1, =txt_fail
	bl	fn_080228d0
.Ltf_ret:
	add	sp, #8
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ cal_text_status - the status text when no point runs (v1.02.1): font F2 (d_0802f0d8) and
@   "Short saved" / "Open saved" (type 0x200050E0) after a finish (status 0x200050EC = 2, the
@   bar full), else "Ready" (the bar empty). A finish whose 31.6 kHz check missed (CAO_MISS, B6b):
@   F1, "Short saved" + "31.6k off n%". Nothing when the object word is 0. Changes r0..r3, r12.
@ own_cal_stxt - the status text of the state now, for own_cal_show (keys.s): status 1
@   cal_text_point, 3 cal_text_fail, else cal_text_status. Changes r0..r3, r12.
@ cal_bar - r0 = points done, r1 = of how many: the screen's bar fill (OWN_PCF PC_BAR) 296 * r0 /
@   r1 wide (at least 1). Nothing when the status object word is 0 or there is no bar. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_text_status, %function
cal_text_status:
	push	{r4, r5, r6, lr}
	ldr	r4, =V_STAT_TXT
	ldr	r0, [r4]
	cmp	r0, #0
	beq	.Lts_ret
	ldr	r2, =V_CAL_STATUS
	ldr	r5, [r2]		@ r5 = status
	movs	r0, #0
	cmp	r5, #2
	it	eq
	moveq	r0, #CA_PTS
	movs	r1, #CA_PTS
	bl	cal_bar			@ full after a finish, else empty
	ldr	r6, =txt_ready
	cmp	r5, #2
	bne	.Lts_f2
	ldr	r6, =txt_sshort
	ldr	r3, =V_CAL_TYPE
	ldr	r3, [r3]
	cmp	r3, #0
	it	ne
	ldrne	r6, =txt_sopen
	ldr	r0, =OWN_CAL
	ldr	r5, [r0, #CAO_MISS]
	cbz	r5, .Lts_f2
	bl	cal_font_f1		@ the 31.6 kHz check missed (cal_check): two lines in F1
	mov	r2, r6
	mov	r3, r5
	ldr	r1, =txt_smiss
	b	.Lts_put
.Lts_f2:
	ldr	r0, [r4]
	ldr	r1, =d_0802f0d8
	movs	r2, #0
	bl	fn_080266ac		@ the font back to F2
	mov	r1, r6
.Lts_put:
	ldr	r0, [r4]
	bl	fn_080228d0
.Lts_ret:
	pop	{r4, r5, r6, pc}

	.global	own_cal_stxt
	.thumb_func
	.type	own_cal_stxt, %function
own_cal_stxt:
	ldr	r0, =V_CAL_STATUS
	ldr	r0, [r0]
	cmp	r0, #1
	beq	cal_text_point
	cmp	r0, #3
	beq	cal_text_fail
	b	cal_text_status

	.thumb_func
	.type	cal_bar, %function
cal_bar:
	ldr	r2, =V_STAT_TXT
	ldr	r2, [r2]
	cbz	r2, .Lcb_ret
	ldr	r2, =OWN_PCF
	ldr	r3, [r2, #PC_BAR]
	cbz	r3, .Lcb_ret
	movw	r2, #296
	mul	r0, r0, r2
	udiv	r1, r0, r1
	cmp	r1, #1
	it	lo
	movlo	r1, #1
	mov	r0, r3
	movs	r2, #6
	movs	r3, #0
	b.w	fn_080263a8
.Lcb_ret:
	bx	lr

@ ----------------------------------------------------------------------------
@ cal_font_f1 - r0 = the status text object (word 0x20005960); when it is not 0 its font is set
@   to F1 (fn_080266ac(object, d_0802ce5c, 0): style key 0x57, an existing key is replaced,
@   fn_08027294). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cal_font_f1, %function
cal_font_f1:
	push	{r4, lr}
	ldr	r4, =V_STAT_TXT
	ldr	r0, [r4]
	cmp	r0, #0
	beq	.Lff_ret
	ldr	r1, =d_0802ce5c
	movs	r2, #0
	bl	fn_080266ac
	ldr	r0, [r4]
.Lff_ret:
	pop	{r4, pc}

	.ltorg

@ ============================================================================
@ Constant data
@ ============================================================================
	.section .rodata.own.cal,"a",%progbits
	.p2align 2
@ the frequency words of the points by frequency index (app_02.s 760-806)
cal_freqs:
	.word	100, 120, 1000, 10000, 100000, CA_FCHK	@ (the last: the check point only)
@ the level words by level index: 0.1, 0.2, 0.6 V (0x3DCCCCCD, 0x3E4CCCCD, 0x3F19999A; the
@ literals of fn_0800bd5c had 0.3 V in the middle, 0.2 V since v1.02.14: fn_080090a4 slot 1)
cal_levels:
	.word	0x3DCCCCCD, 0x3E4CCCCD, 0x3F19999A
@ cal_rk - the limits of cal_ores for n = 2..9 windows (cal_rkn computes the rest): x / (n (n - 1)),
@   x the 0.999 quantile of F(2, m), m = 2n - 2, x = (m / 2) (1e-3^(-2 / m) - 1) (P(F(2, m) > x) =
@   (1 + 2x / m)^(-m / 2)), so x / (n (n - 1)) = (1000^(1 / (n - 1)) - 1) / n
cal_rk:
	.word	0x43F9C000		@ n = 2: 499.5
	.word	0x4123524C		@ n = 3: 10.207592
	.word	0x40100000		@ n = 4: 2.25
	.word	0x3F6CB801		@ n = 5: 0.92468265
	.word	0x3EFE6281		@ n = 6: 0.49684528
	.word	0x3E9E27B9		@ n = 7: 0.30889681
	.word	0x3E576293		@ n = 8: 0.21033697
	.word	0x3E1C0828		@ n = 9: 0.15237486
@ cal_ln1k - ln 1000, the exponent of cal_rkn
cal_ln1k:
	.word	0x40DD0C55
@ cal_tse - the target of a short point (cal_acc): (0.05 milliohm)^2 = 2.5e-9 ohm^2
cal_tse:
	.word	0x312BCC77
@ cal_tc - the target of an open point (cal_acc): 2 pi x 0.05e-12 F; T = f cal_tc
cal_tc:
	.word	0x2AB0DB1F
@ cal_cmax - the gate's bound of cal_ores (the owner's 200 pF, for probe leads; was 50 pF): 2 pi x
@   200e-12; B <= f cal_cmax is C = B / (2 pi f) <= 200 pF
cal_cmax:
	.word	0x30ACB5FC
@ cal_chk - cal_check's floors and scale: 5 mohm (short), 2 pi 31623 Hz x 0.2 pF (open), 100
cal_chk:
	.float	0.005, 3.97389e-8, 100.0
@ cal_fsrc - the sources of cal_ofill by level index 0 / 1 / 2 (points: 6..8 1 kHz, 9..11 10 kHz):
@   the same level at 1 kHz, the same level at 10 kHz, the other 1 kHz levels ascending
cal_fsrc:
	.byte	6, 9, 7, 8		@ 0.1 V
	.byte	7, 10, 6, 8		@ 0.2 V
	.byte	8, 11, 6, 7		@ 0.6 V
@ the names of the 15 points (second line of the progress text): frequency in Hz, k for 1000, then
@ the level in V; each at most 73 pixels wide in F1 (cal.s header, revision 10 item 6)
cal_names:
	.word	nm_p00, nm_p01, nm_p02, nm_p03, nm_p04, nm_p05, nm_p06, nm_p07
	.word	nm_p08, nm_p09, nm_p10, nm_p11, nm_p12, nm_p13, nm_p14, nm_p15
@ the reasons CAL_R_NONE .. CAL_R_ABORT (second line of the fail text)
cal_why:
	.word	why_none, why_stall, why_time, why_open, why_check, why_spread, why_abort
nm_p00:	.asciz	"100 0.1V"
nm_p01:	.asciz	"100 0.2V"
nm_p02:	.asciz	"100 0.6V"
nm_p03:	.asciz	"120 0.1V"
nm_p04:	.asciz	"120 0.2V"
nm_p05:	.asciz	"120 0.6V"
nm_p06:	.asciz	"1k 0.1V"
nm_p07:	.asciz	"1k 0.2V"
nm_p08:	.asciz	"1k 0.6V"
nm_p09:	.asciz	"10k 0.1V"
nm_p10:	.asciz	"10k 0.2V"
nm_p11:	.asciz	"10k 0.6V"
nm_p12:	.asciz	"100k 0.1V"
nm_p13:	.asciz	"100k 0.2V"
nm_p14:	.asciz	"100k 0.6V"
nm_p15:	.asciz	"31.6k 0.2V"
why_none:	.asciz	""
why_stall:	.asciz	"no signal"
why_time:	.asciz	"time limit"
why_open:	.asciz	"open low"
why_check:	.asciz	"check"
why_spread:	.asciz	"spread"
why_abort:	.asciz	"aborted"
@ the format strings of fn_080228d0 (r2 = n, r3 = the second line)
txt_full:	.asciz	"Full"
txt_quick:	.asciz	"Quick"
txt_kelvin:	.asciz	" Kelvin clips"
txt_pointy:	.asciz	" probes"
txt_calib:	.asciz	"Calibrate"
txt_ready:	.asciz	"Ready"
txt_sshort:	.asciz	"Short saved"
txt_sopen:	.asciz	"Open saved"
txt_point:	.asciz	"%d/%d\n%s"
txt_pskip:	.asciz	"%d/%d skip %d\n%s"
txt_fail:	.asciz	"Fail %d/%d\n%s"
txt_smiss:	.asciz	"%s\n31.6k off %d%%"
