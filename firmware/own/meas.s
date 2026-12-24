@ Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
@ meas.s - the measurement core of our build (stage 1, S1.1 to S1.8).
@ Part of the FNIRSI LC1020E firmware rewrite (Thumb-2 assembly).
@
@ own_measure replaces the vendor routine fn_0800a068 (measure_33.s) in the main loop
@ (system_40.s 0x080281D4, .ifdef OWN). fn_0800a068 stays in the image and is no longer called.
@ What it does differently, each item with its label:
@ - S1.1 coherent sampling: own_tim1_setup (TIM1 period AR = 144 MHz / (k f) - 1, so the 128
@   samples are exactly 1, 4 or 16 signal periods) and own_dac_setup (150 table entries at 120 Hz,
@   so the DAC period is exactly 1 / 120 s);
@ - S1.2 one known DFT bin per channel (k = 1 below 10 kHz, 4 below 100 kHz, 16 above: the bin
@   the TIM1 timing puts the signal in) and the noise power of the residual after removing the
@   mean and the fitted bin-k sine;
@ - S1.3 a complex window estimate: Zbar = K * sum(w V u) / sum(w I u) (w: noise weight, meas_weight, v1.02.19) with u = conj(X_ref) / |X_ref|
@   of a reference channel chosen once per window, the median-of-3 start, the outlier and
@   part-change rules for resolved acquisitions, no distance test for noise-limited ones, a window
@   that closes at the first accepted acquisition at least T_win after its first one; a class
@   change is a part change only when decisive (revision 9: S/N 24 to leave a noise-limited
@   window, below 4 to leave a resolved one, three in a row; meas_win);
@ - S1.4 an acquisition handshake by a re-arm generation word (MO_G, counted by own_dma_rearm in
@   fix.s) and a settle time after every change of a setting, of the codes or a restart;
@ - S1.5 saturation (a sample at code 0 or 4095) steps the range, three overload acquisitions in
@   a row publish the overload set;
@ - S1.6 ranging only from the third out-of-band acquisition in a row (meas_acq), so single
@   noise excursions of a noise-limited channel do not step a code and reset the window; a
@   gain step up (x 2) only when the p-p maximum of the last one to two history buckets (each at
@   least 100 ms and 8 settled acquisitions) is at most 1500, so the p-p after the step stays at
@   most 3000 (revision 8: meas_rhist, meas_rhscale, meas_rhclear; OWN_FUNC MF_RHV..MF_RHN);
@ - S1.7 the vendor's magnitude compensation (short, decade interpolation) on screens 1 and 2,
@   the raw value for the calibration store on screen 3;
@ - S1.8 theta not folded, the derived values from the complex Zbar, D and Q without NaN, the
@   no-reading set after 2 s without an in-band acquisition, or after 2 s of hunting (two windows
@   cut since the last window close, by our own range steps or, revision 9, by the window rules'
@   resets: part change by class or by outliers, three start-test drops; meas_cut: from then on
@   in-band acquisitions between the cuts no longer clear the count 0x2000120C; meas_acq,
@   MO_FL bits 5..7).
@ While hold (0x200011A4) is set the measurement runs on and windows close, but nothing is
@ published (the display freeze, D1).
@ Stage 2 (revision 6): S2.6 series / parallel with hysteresis (meas_serpar), S2.7 a hold that
@ ends at a change of frequency, level, bias, range, speed or circuit (meas_hold, D2), the
@ publish number MF_PSEQ and the compare judgement call in meas_tail (S2.8), 60 Hz (S2.12:
@ own_dac_setup n = 150, the 100 Hz calibration entry, own_freq_step for the frequency key).
@ A window always holds at least 3 accepted acquisitions: it closes at the first addition with
@ N >= 3 and T_win passed (meas_add), so a window that would hold fewer in T_win is extended
@ until the third (the A6 D bound needs N >= 3; revision 6).
@ Stage 4 (revision 7): S4.1 the complex open / short compensation with S4.2 option
@ (K), the references kept as magnitude breakpoints through the compensation, on screens 1 and 2
@ only (meas_comp; never on screen 3, so fn_0800bb64 stores the V1.1 format); S4.4 the bias
@ transient: after a bias change a window is published only once the DC midpoints are steady
@ (meas_bias_wait). S4.7 needs no code: ADC1 IN3 / ADC2 IN4 are fast channels (user manual
@ figure 9-3), 1.5 cycles allowed; 13.5 used (1.02.82, measure_32.s: 1.5 read codes near 2048 wrong).
@ The words of OWN_FUNC this file writes: MF_SP, MF_HOLDP, MF_HL, MF_PSEQ, MF_BIASP, MF_BMID,
@ MF_BT0, MF_RHV, MF_RHI, MF_RHT, MF_RHN, MF_A3T, MF_FPF / MF_FPP / MF_FPNK (own_fplan), and MF_AUTO = 0 at a setting change (own.inc).
@
@ Vendor RAM words written here (each also written by fn_0800a068 in V1.1, same meaning unless
@ stated otherwise): 0x20005090 / 94 (|Zm| / theta of the last
@ acquisition), 0x20005098..0x200050B4 (Xs, Xp, Rs, Rp, Cs, Cp, Ls, Lp), 0x200050B8 / BC / C0
@ (R, C, L by series / parallel), 0x200050C4 |Z|, 0x200050C8 X (= Xs in both modes), 0x200050CC
@ theta, 0x200050D0 Q, 0x200050D4 D, 0x200050DC (compare value), 0x200011EC (0 series,
@ 1 parallel), 0x200011F4 (accepted count of the open window), 0x200011FC (1 at the end of every
@ call with a measuring screen: finding 0 means fn_08009f10 ran since), 0x20001200 (1, then 0, at
@ every publish), 0x20001208 / 0x2000120C (no reading), bytes 0x2000000A (consecutive
@ rejected acquisitions) and 0x2000000B (presence, with word 0x2000511C), byte 0x200011C4 (the
@ re-arm request of the DMA interrupt fn_080085d0). The gain and range bytes 0x200011C5 / C6 /
@ C8 change only through the vendor ranging calls fn_0800b20c / fn_0800b000 and, while OCAL_LOCK
@ holds them (ocal.s), through meas_lockset (the vendor setters fn_0800b164 / fn_0800af58 /
@ fn_080093b8).
@ Own calibration area, revision 3: S4.3 the gain correction at meas_publish (ocal_gain: zeta nu, from
@ revision 8 F = (zeta g_I) (nu g_V) (1 +- b) with the amplitude tables of id 6; where
@ it is applied the decade interpolation and the S4.2 (K) references are skipped), S4.5 the clip
@ limits (ocal_clip), S4.6 the settle times per kind and frequency (ocal_settle, the maximum rule
@ of meas_watch, the kind in r1 of meas_change, the bound T_max + 10), S4.4's limit from the BIAS
@ section (ocal_bias_limit), the lock, the raw record at every close (ocal_raw, before the hold
@ test) and the settle trace (meas_ocal_acq). The only word of OWN_OCAL meas.s writes is the byte
@ OCS_KIND.
@
@ The state (OWN_MEAS, 0x100 bytes; own_start clears it to 0 at every start). Offsets:
@   0x00 MO_G       re-arm generation (own.inc; written only by own_dma_rearm)
@   0x04 MO_GEXP    the generation our own last request will produce (G + 1 when we set it)
@   0x08 MO_TARM    tick word 0x20000480 at the start of the acquisition last taken or armed (own.inc;
@                   v1.02.20: cap_take dates the half it copies, meas_arm the capture start)
@   0x0C MO_SETL    1 while a settle time is pending
@   0x10 MO_TSET    tick from which an acquisition may be used (change tick + T + 10)
@   0x14 MO_FREQ, 0x18 MO_LEVEL, 0x1C MO_BIAS, 0x20 MO_SPEED, 0x24 MO_SCREEN: the watched words
@        as last seen; 0x28 MO_CODES: c5 | c6 << 8 | c8 << 16 as last seen
@   0x2C MO_SEQ     number of windows closed (published or, under hold, suppressed)
@   0x30 MO_CLS     class of the window: 0 noise-limited, 1 resolved
@   0x34 MO_OVL     consecutive overload acquisitions (at most 4)
@   0x38..0x8B      the window (cleared by meas_reset):
@   0x38 MO_CLSN    consecutive acquisitions of the other class
@   0x3C MO_N       accepted acquisitions
@   0x40 MO_PH      phase: 0 the start triple is collected, 1 resolved start test, 2 steady
@   0x44 MO_ST      slots of MO_BUF in use (phase 0: the start triple; phase 2: held outliers)
@   0x48 MO_REF     reference channel as a slot offset: 0 V, 8 I
@   0x4C MO_DROP    consecutive drops of the start test
@   0x50 MO_TFIRST  tick of the first accepted acquisition
@   0x54 MO_K       K = R[c8] G[c6] / G[c5] of the window (float)
@   0x58 MO_ZREF    Zref (re, im) of the start test
@   0x60 MO_MU      running mean of the accepted Zm (re, im)
@   0x68 MO_M2      sum of the squared complex distances (Welford)
@   0x6C MO_SUM     sum V'r, V'i, I'r, I'i; 0x7C MO_KAH: their Kahan compensations
@   0x8C MO_BUF     three slots of 24 bytes: Vr, Vi, Ir, Ii, Zr, Zi
@   0xD4 MO_X       the acquisition being processed, as a slot
@   0xEC MO_SIG     noise power of V and I (count^2, float)
@   0xF4 MO_S1      sum of the 128 codes of V and I (integer)
@   0xFC MO_FL      bit 0: Zm defined, bit 1: resolved (the acquisition being processed); bit 2:
@                   MO_TFIRST holds the tick of the previous window's close (set by meas_publish,
@                   cleared by meas_reset and by the first addition that uses it); bits 3 / 4:
@                   1 / 2 or more consecutive out-of-band acquisitions of the ranging path
@                   (meas_acq; kept by meas_reset and meas_win, cleared by an in-band acquisition
@                   and by every acquisition while OCAL_LOCK holds the codes); bits 5..7, the
@                   hunting test of the no-reading path (S1.8 "hunting longer than 2 s"): bit 5
@                   an acquisition went to the window (meas_win) since our own last range step,
@                   bit 6 one own range step came after such an acquisition (a window cut by
@                   ranging) or one window rule reset the window (revision 9), bit 7 a second
@                   cut came (hunting: in-band acquisitions no longer clear 0x2000120C; both
@                   set by meas_cut); kept by meas_reset and by the no-reading set (meas_pub_nr:
@                   hunting that goes on gives the next set 2 s later), cleared by every window
@                   close (meas_publish, also under hold), the overload set (meas_pub_ovl), every
@                   change meas_watch finds and every acquisition while OCAL_LOCK holds the codes
@
@ Register use: own_measure keeps r4 = OWN_MEAS and r5 = 0x2000057C (V_BLOCK) for all the
@ helpers below, which may also use s16..s31 freely (own_measure saves d8..d15); each helper
@ states the other registers it changes. Every vendor routine called keeps r4..r11 and s16..s31
@ (AAPCS; fn_08010700 pushes d8 / d9 itself).

	.syntax unified
	.arch armv7e-m
	.fpu fpv4-sp-d16
	.thumb

	.include "own/own.inc"

@ ---- offsets in OWN_MEAS (MO_G in own.inc) ----
	.equ	MO_GEXP,	0x04
	.equ	MO_SETL,	0x0C
	.equ	MO_TSET,	0x10
	.equ	MO_FREQ,	0x14
	.equ	MO_LEVEL,	0x18
	.equ	MO_BIAS,	0x1C
	.equ	MO_SPEED,	0x20
	.equ	MO_SCREEN,	0x24
	.equ	MO_CODES,	0x28
	.equ	MO_SEQ,		0x2C
	.equ	MO_CLS,		0x30
	.equ	MO_OVL,		0x34
	.equ	MO_CLSN,	0x38
	.equ	MO_N,		0x3C
	.equ	MO_PH,		0x40
	.equ	MO_ST,		0x44
	.equ	MO_REF,		0x48
	.equ	MO_DROP,	0x4C
	.equ	MO_TFIRST,	0x50
	.equ	MO_K,		0x54
	.equ	MO_ZREF,	0x58
	.equ	MO_MU,		0x60
	.equ	MO_M2,		0x68
	.equ	MO_SUM,		0x6C
	.equ	MO_KAH,		0x7C
	.equ	MO_BUF,		0x8C
	.equ	MO_X,		0xD4
	.equ	MO_SIG,		0xEC
	.equ	MO_S1,		0xF4
	.equ	MO_FL,		0xFC
	.equ	WIN_WORDS,	21		@ 0x38..0x8B: the words meas_reset clears
	.equ	SLOT,		24		@ bytes of one slot (Vr, Vi, Ir, Ii, Zr, Zi)
	.equ	FL_ANCHOR,	4		@ MO_FL bit 2: MO_TFIRST is the previous close
	.equ	FL_OOB1,	8		@ MO_FL bits 3, 4: consecutive out-of-band acquisitions,
	.equ	FL_OOB2,	0x10		@   0, 1 (bit 3) or 2 and more (bit 4)
	.equ	FL_OOB,		0x18
	.equ	FL_USED,	0x20		@ MO_FL bit 5: an acquisition went to the window since our last step
	.equ	FL_CUT,		0x40		@ MO_FL bit 6: one window cut by our own range step
	.equ	FL_HUNT,	0x80		@ MO_FL bit 7: two cut: hunting
	.equ	FL_HTEST,	0xE0		@ the hunting test's bits 5..7
	.equ	FL_LOCKCLR,	0xF8		@ FL_OOB | FL_HTEST: what an acquisition under OCAL_LOCK clears
	.equ	PP_LO,		1500		@ ranging band of fn_0800b20c / fn_0800b000 (p-p counts)
	.equ	PP_HI,		3600		@   (3600 for I: the .ifdef OWN at 0x0800B072)
	.equ	A3_HI,		250		@ ADC3 p-p above it: fn_0800b000 steps c8 down (auto, c8 > 0)
	.equ	HR_M,		64		@ meas_hroom: codes kept from each rail after a x 2 step
	.equ	RH_LIM,		1750		@ S1.6 revision 8: a gain step up (x 2) only when the p-p
						@   maximum of the history is at most this: the p-p after the
						@   step is then at most 3500, 100 below PP_HI (owner 2026-12-02,
						@   was 1500: the higher gain whenever both fit; a p-p from PP_LO
						@   up to RH_LIM that may step is passed on as PP_LO - 1)
	.equ	RH_T,		110		@ a history bucket closes after at least 110 tick ms (more
						@   than 100 ms real: the tick moves in steps of 10, S1.4)
	.equ	RH_N,		24		@   and at least 24 settled acquisitions (zombu4 revision 18a S-5,
						@   8c84749: at 60 .. 120 Hz the bucket closes on this count)
	.equ	RH_X,		2800		@ zombu4 revision 18 rule 3: the x 1.25 step (c8 < 3, c6 3) ->
						@   (c8 + 1, c6 0) when H_I is at most this (lands at most 3500)
	.equ	A3_LOCK,	2000		@ rule 5: tick ms after an ADC3 c8 step without a x 1.25 step
	.equ	PP_K8,		16705		@ zombu4 revision 18b, extended: the p-p scale 2^14 / cos(pi / s)
	.equ	PP_K16,		17734		@   for s = 128 / k samples per period: k 8 (s 16), k 16 (s 8,
						@   zombu4's 100 kHz value; own_fplan's largest k)

	.if	MO_FL + 4 > MEAS_SIZE
	.error	"meas.s: the state does not fit O_MEAS"
	.endif

@ ---- vendor words, as offsets from V_BLOCK = 0x2000057C ----
	.equ	VB_LEVEL,	0xBBC		@ 0x20001138 level (float volts)
	.equ	F_LVL02,	0x3E4CCCCD	@ 0.2 V
	.equ	F_LVL035,	0x3EB33333	@ 0.35 V: the highest with the offset
	.equ	VB_BIAS,	0xBC0		@ 0x2000113C bias (float volts)
	.equ	VB_FREQ,	0xBC8		@ 0x20001144 frequency, Hz
	.equ	VB_SPEED,	0xBD4		@ 0x20001150 speed 0 / 1 / 2
	.equ	VB_RANGE,	0xBD0		@ 0x2000114C range 0 auto, 1..4 forced
	.equ	VB_CIRCUIT,	0xBD8		@ 0x20001154 circuit 0 auto, 1 series, 2 parallel
	.equ	VB_SCREEN,	0xBEC		@ 0x20001168 screen
	.equ	VB_CMP,		0xBFC		@ 0x20001178 compare quantity 1 R, 2 C, 3 L
	.equ	VB_HOLD,	0xC28		@ 0x200011A4 hold
	.equ	VB_C4,		0xC48		@ byte 0x200011C4 re-arm request (fn_080085d0)
	.equ	VB_C5,		0xC49		@ byte 0x200011C5 V gain code (fn_0800b20c)
	.equ	VB_C6,		0xC4A		@ byte 0x200011C6 I gain code (fn_0800b000)
	.equ	VB_C8,		0xC4C		@ byte 0x200011C8 range code (fn_0800b000)
	.equ	VB_MAX1,	0xC4E		@ halfword 0x200011CA ADC1 maximum (fn_08007fd4)
	.equ	VB_MIN1,	0xC50		@ halfword 0x200011CC ADC1 minimum
	.equ	VB_MAX2,	0xC56		@ halfword 0x200011D2 ADC2 maximum (fn_08007f38)
	.equ	VB_MIN2,	0xC58		@ halfword 0x200011D4 ADC2 minimum
	.equ	VB_MAXV,	0xC4E		@ halfwords 0x200011CA / CC ADC1 maximum, minimum (fn_08007fd4)
	.equ	VB_MINV,	0xC50
	.equ	VB_MIDV,	0xC54		@ halfword 0x200011D0 ADC1 (min + max) / 2 (fn_08007fd4)
	.equ	VB_MAXI,	0xC56		@ halfwords 0x200011D2 / D4 ADC2 maximum, minimum (fn_08007f38)
	.equ	VB_MINI,	0xC58
	.equ	VB_MIDI,	0xC5C		@ halfword 0x200011D8 ADC2 (min + max) / 2 (fn_08007f38)
	.equ	VB_PP3,		0xC62		@ halfword 0x200011DE ADC3 p-p (fn_08007f84, measure_32.s)
	.equ	VB_SERPAR,	0xC70		@ 0x200011EC 0 series, 1 parallel values in use
	.equ	VB_RING,	0xC78		@ 0x200011F4 accepted count of the open window
	.equ	VB_MARK,	0xC80		@ 0x200011FC restart marker (fn_08009f10 clears it)
	.equ	VB_NEW,		0xC84		@ 0x20001200 new result
	.equ	VB_NR,		0xC8C		@ 0x20001208 no reading
	.equ	VB_NRCNT,	0xC90		@ 0x2000120C SysTick count without a reading
@ ---- result words, as offsets from V_RES = 0x20004D7C (the base fn_0800a068 uses) ----
	.equ	V_RES,		0x20004D7C
	.equ	VR_ZRAW,	0x314		@ 0x20005090 |Zm| of the last acquisition
	.equ	VR_THRAW,	0x318		@ 0x20005094 theta of the last acquisition
	.equ	VR_XS,		0x31C		@ 0x20005098
	.equ	VR_XP,		0x320		@ 0x2000509C
	.equ	VR_RS,		0x324		@ 0x200050A0
	.equ	VR_RP,		0x328		@ 0x200050A4
	.equ	VR_CS,		0x32C		@ 0x200050A8 nF
	.equ	VR_CP,		0x330		@ 0x200050AC
	.equ	VR_LS,		0x334		@ 0x200050B0 uH
	.equ	VR_LP,		0x338		@ 0x200050B4
	.equ	VR_R,		0x33C		@ 0x200050B8
	.equ	VR_C,		0x340		@ 0x200050BC
	.equ	VR_L,		0x344		@ 0x200050C0
	.equ	VR_Z,		0x348		@ 0x200050C4
	.equ	VR_X,		0x34C		@ 0x200050C8
	.equ	VR_TH,		0x350		@ 0x200050CC
	.equ	VR_Q,		0x354		@ 0x200050D0
	.equ	VR_D,		0x358		@ 0x200050D4
	.equ	VR_CMPV,	0x360		@ 0x200050DC
	.equ	VR_CALT,	0x364		@ 0x200050E0 calibration type (0 short)
	.equ	VR_511C,	0x3A0		@ 0x2000511C
@ ---- other addresses ----
	.equ	MS_TICK,	0x20000480	@ GUI tick, +10 per 10-ms SysTick (system_40.s 764-765)
	.equ	MS_REJ,		0x2000000A	@ byte: consecutive rejects; +1: presence byte
	.equ	MS_BUF_V,	0x20005A38	@ ADC1 buffer (DMA1 ch1): the DUT voltage
	.equ	MS_BUF_I,	0x20005B38	@ ADC2 buffer (DMA1 ch8): the DUT current
	.equ	DMA1_STS,	0x40020000	@ INTSTS; INTCLR at +4; DMA2 at +0x400
	.equ	DMA1_TXN1,	0x4002000C	@ TXNUM of DMA1 ch1; ch8 at +0x8C (0x40020098)
	.equ	DMA2_TXN5,	0x4002045C	@ TXNUM of DMA2 ch5
	.equ	TC_DMA1,	0x20000002	@ TXCF1 (bit 1) | TXCF8 (bit 29), as fn_08007e24 tests
	.equ	TC_DMA2,	0x00020000	@ TXCF5 (bit 17)
	.equ	CAP_F1,		0x00000006	@ HTXF1 | TXCF1: a half of ch1 completed (cap_take)
	.equ	CAP_CLR1,	0xF000000F	@ DMA1 INTCLR: all flags of ch1 and ch8
	.equ	CAP_CLR2,	0x000F0000	@ DMA2 INTCLR: all flags of ch5
	.equ	EXP_MASK,	0x7F800000	@ exponent field of a float: all ones = Inf or NaN
	.equ	F_1E10,		0x501502F9	@ 1e10, the vendor's "0L" value (measure_33.s .L0800a7e4)
	.equ	F_M400,		0xC3C80000	@ -400.0, its theta (.L0800a7e0)
	.equ	F_OPEN,		0x4CD1CEF0	@ 1.1e8: the vendor's open exemption (fn_08008ea8)
	.equ	F_OPENDEF,	0x5368D4A5	@ 1e12: the default open entry (app_02.s .L0800b630)
	.equ	PH_OFF,		0x2D0		@ phase entries: + 0x2D0 from the |Z| entries (0x20000DF0)
	.equ	BIAS_LIM,	4		@ S4.4: midpoint counts for "steady" [J], marked for M6
	.equ	BIAS_MAX_MS,	30000		@ S4.4: publication resumes at the latest after this [J]
@ ---- offsets in the float table meas_ck (stage 4) ----
	.equ	CK_180,		0		@ 180.0
	.equ	CK_D2R,		4		@ pi / 180
	.equ	CK_ZOMIN,	8		@ 1e3: the smallest usable open, ohm (cal.s keeps only a lead
					@ stray of at most 200 pF: 8 kohm at 100 kHz)
	.equ	CK_1EM12,	12		@ 1e-12 = (1e-6)^2: the guard of S4.1
	.equ	CK_TAN10,	16		@ tan 10 deg: the phase limit of a (K) reference
@ ---- offsets in the float table meas_k ----
	.equ	K_Q12,		0		@ 1/12
	.equ	K_T12,		4		@ 64 * 12^2
	.equ	K_T8,		8		@ 64 * 8^2
	.equ	K_I128,		12		@ 1/128
	.equ	K_I64,		16		@ 1/64
	.equ	K_125,		20		@ 125
	.equ	K_1EM4,		24		@ 1e-4
	.equ	K_W,		28		@ 2 pi
	.equ	K_M1E9,		32		@ -1e9
	.equ	K_1E6,		36		@ 1e6
	.equ	K_SP1K,		40		@ 1000: parallel -> series below it (S2.6)
	.equ	K_SP10K,	44		@ 10000: series -> parallel above it
	.equ	K_SPMID,	48		@ 3162.28: the undecided start
	.equ	K_T24,		52		@ 64 * 24^2: decisively resolved (S1.3 revision 9)
	.equ	K_T4,		56		@ 64 * 4^2: decisively noise-limited below it
	.equ	K_HAMP,		60		@ 3.5 * 1.4826: the Hampel limit in MADs (v1.02.13)

@ ============================================================================
@ own_measure - one step of the measurement, called once per main-loop pass instead of
@   fn_0800a068. No arguments, no result; keeps every register AAPCS requires.
@   Order (S1.4): screen test; change and restart detection (meas_watch); the no-reading test;
@   then the acquisition handshake:
@   step 1: accept only when the request byte 0x200011C4 is 0, the generation G equals G_exp
@     (exactly one re-arm since our own request: the signed difference G - G_exp is 0), the three
@     counts TXNUM (DMA1 ch1, ch8, DMA2 ch5) are 0 and the three transfer-complete flags are set;
@     G - G_exp < 0 (ours not yet served) or anything not complete: return, test again next call;
@     G - G_exp > 0 (a foreign re-arm came after ours): the buffers are not ours, re-arm now;
@   step 2 / 3 (meas_acq): every use of the buffers, then G read again: changed = discarded;
@   step 4 (meas_arm): flags cleared, t_arm, G_exp = G + 1, request byte 1 (after an accepted or
@     discarded acquisition, after a restart and after the no-reading publish).
@   Returns at once, without the restart marker, when the screen word 0x20001168 is not 1, 2 or
@   3 (V1.1 dc:6085-6087).
@ ============================================================================
	.section .text.own.meas,"ax",%progbits
	.p2align 2
	.global	own_measure
	.thumb_func
	.type	own_measure, %function
own_measure:
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{d8, d9, d10, d11, d12, d13, d14, d15}
.ifdef NEWENG				@ make eng: the new engine measures by itself (eng_meas.c), when it may
	bl	ne_measure
	cmp	r0, #0
	bne	.Lom_ret
.endif
	ldr	r5, =V_BLOCK
	ldr	r4, =OWN_MEAS
	ldr	r0, [r5, #VB_SCREEN]
	subs	r0, r0, #1
	cmp	r0, #2
	bhi	.Lom_ret		@ screen 0 or another: nothing measured
	bl	meas_hold		@ S2.7: a latched hold ends at a change of its settings
	bl	meas_watch		@ r0 = 1: fn_08009f10 ran since the last call
	cmp	r0, #0
	bne	.Lom_arm		@ restart: our own request first (step 4)
	ldr	r0, [r5, #VB_NRCNT]
	cmp	r0, #200
	bls	.Lom_step1		@ 200 SysTicks = 2 s (V1.1 dc:6097-6098)
	movs	r0, #1
	str	r0, [r5, #VB_NR]	@ 0x20001208 = 1, as V1.1
	bl	meas_pub_nr		@ the no-reading set, 0x20001208 / 120C cleared, window reset
	b	.Lom_arm		@ and a fresh request (a stalled acquisition restarts)
.Lom_step1:
	ldrb	r0, [r5, #VB_C4]
	cmp	r0, #0
	bne	.Lom_arm		@ a re-arm was requested (vendor restart path, dset.s): the capture anew
	ldr	r6, [r4, #MO_G]		@ r6 = G, read once for this step
	ldr	r1, [r4, #MO_GEXP]
	cmp	r6, r1
	bne	.Lom_arm		@ a re-arm since our start, or its V / I pair not proven: anew
	ldr	r0, =DMA1_CH1
	ldr	r1, [r0]
	ldr	r2, [r0, #DMA1_CH8 - DMA1_CH1]
	ands	r1, r1, r2
	ldr	r2, =DMA2_CH5
	ldr	r2, [r2]
	ands	r1, r1, r2
	and	r1, r1, #DMA_CIRC | DMA_CHEN
	cmp	r1, #DMA_CIRC | DMA_CHEN
	bne	.Lom_arm		@ a channel not running circular (set up again by the vendor)
	ldr	r1, [r0, #12]		@ ch1 MADDR
	ldr	r2, =CAP_V
	cmp	r1, r2
	bne	.Lom_arm
	bl	cap_take		@ r0 = 1: a new half in the vendor buffers, MO_TARM its start
	cbz	r0, .Lom_mark
	bl	meas_acq		@ steps 2 and 3 and the window
	b	.Lom_mark
.Lom_arm:
	bl	meas_arm		@ step 4
.Lom_mark:
	movs	r0, #1
	str	r0, [r5, #VB_MARK]	@ 0x200011FC = 1: no restart since this call
.Lom_ret:
	vpop	{d8, d9, d10, d11, d12, d13, d14, d15}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ ----------------------------------------------------------------------------
@ meas_watch - change detection (S1.4).
@   Compares frequency, level, bias, speed, screen and the codes c5 / c6
@   / c8 with the values seen last and stores the new ones; the restart marker 0x200011FC = 0,
@   and a calibration record loaded by a commit or rollback (ocal_restart_take), count as a
@   restart. Each change kind k (0 restart, 1 frequency, 2 level, 3 bias, 4 speed, 5 screen,
@   6 codes) takes SETTLE[k][fi] (ocal_settle; defaults 26 / 5 ms) and the longest wins
@   (meas_wkind: r7 = the time, r8 = its kind, the first found on a tie). Any change:
@   meas_change with r0 = the time, r1 = the kind (window reset, new settle deadline); a change
@   of kinds 0..4 also lets the AUTO class and series / parallel decide anew. A bias change
@   also starts the S4.4 wait (MF_BIASP = 1, MF_BT0 = the tick; meas_bias_wait). Any change
@   also clears MO_FL bits 5..7 (the hunting test starts anew) and makes the p-p history of the
@   ranging not known (meas_rhclear: no gain step up until a bucket of new acquisitions closed).
@   Returns r0 = 1 when the restart marker was 0. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_watch, %function
meas_watch:
	push	{r6, r7, r8, r9, r10, lr}	@ r10 only keeps the stack 8-byte aligned
	movs	r7, #0			@ r7 = settle time of the changes found, ms
	movs	r8, #0			@ r8 = the kind of r7
	movs	r9, #0			@ r9 = 1: a change of kinds 0..4
	ldr	r0, [r5, #VB_MARK]
	clz	r6, r0
	lsrs	r6, r6, #5		@ r6 = 1 when the marker is 0 (a restart)
	bl	ocal_restart_take	@ r0 = 1 once after a new calibration record
	orrs	r0, r0, r6
	beq	.Lmw_freq
	movs	r0, #0
	bl	meas_wkind		@ kind 0: restart
.Lmw_freq:
	ldr	r0, [r5, #VB_FREQ]
	ldr	r1, [r4, #MO_FREQ]
	cmp	r0, r1
	beq	.Lmw_level
	str	r0, [r4, #MO_FREQ]
	movs	r0, #1
	bl	meas_wkind		@ kind 1: frequency (SETTLE of the new one)
.Lmw_level:
	ldr	r0, [r5, #VB_LEVEL]
	ldr	r1, [r4, #MO_LEVEL]
	cmp	r0, r1
	beq	.Lmw_bias
	str	r0, [r4, #MO_LEVEL]
	movs	r0, #2
	bl	meas_wkind		@ kind 2: level
.Lmw_bias:
	ldr	r0, [r5, #VB_BIAS]
	ldr	r1, [r4, #MO_BIAS]
	cmp	r0, r1
	beq	.Lmw_speed
	str	r0, [r4, #MO_BIAS]
	movs	r0, #3
	bl	meas_wkind		@ kind 3: bias
	ldr	r1, =OWN_FUNC		@ S4.4: publication waits for steady DC midpoints
	movs	r0, #1
	str	r0, [r1, #MF_BIASP]
	ldr	r0, =MS_TICK
	ldr	r0, [r0]
	str	r0, [r1, #MF_BT0]
.Lmw_speed:
	ldr	r0, [r5, #VB_SPEED]
	ldr	r1, [r4, #MO_SPEED]
	cmp	r0, r1
	beq	.Lmw_screen
	str	r0, [r4, #MO_SPEED]
	movs	r0, #4
	bl	meas_wkind		@ kind 4: speed
.Lmw_screen:
	ldr	r0, [r5, #VB_SCREEN]
	ldr	r1, [r4, #MO_SCREEN]
	cmp	r0, r1
	beq	.Lmw_codes
	str	r0, [r4, #MO_SCREEN]
	movs	r0, #5
	bl	meas_wkind		@ kind 5: screen (the analog path is unchanged)
.Lmw_codes:
	bl	meas_codes
	ldr	r1, [r4, #MO_CODES]
	cmp	r0, r1
	beq	.Lmw_done
	str	r0, [r4, #MO_CODES]
	movs	r0, #6
	bl	meas_wkind		@ kind 6: range or gain ([S12] p.35)
.Lmw_done:
	cbz	r7, .Lmw_ret
	ldr	r0, [r4, #MO_FL]
	bic	r0, r0, #FL_HTEST
	str	r0, [r4, #MO_FL]	@ a new setting, restart or foreign code: the hunting test anew
	bl	meas_rhclear		@ and the p-p history of the ranging not known (S1.6 revision 8)
	cmp	r9, #0
	beq	.Lmw_change
	ldr	r0, =OWN_FUNC		@ a setting change or a restart (S2.5, S2.6): AUTO class
	movs	r1, #0			@ and series / parallel decide anew
	str	r1, [r0, #MF_SP]
	str	r1, [r0, #MF_AUTO]
.Lmw_change:
	mov	r0, r7
	mov	r1, r8			@ the kind (meas_change stores it for the trace)
	bl	meas_change
.Lmw_ret:
	mov	r0, r6
	pop	{r6, r7, r8, r9, r10, pc}

@ ----------------------------------------------------------------------------
@ meas_wkind - the maximum rule of meas_watch: r0 = change kind 0..6.
@   r7 = SETTLE[kind][fi] and r8 = the kind when that value is larger than r7 (so the first kind
@   found wins a tie); kinds 0..4 set r9 = 1. Works on meas_watch's r7..r9 and is called only
@   from it. Changes r0..r2, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_wkind, %function
meas_wkind:
	push	{r6, lr}
	mov	r6, r0
	cmp	r6, #5
	it	lo
	movlo	r9, #1
	bl	ocal_settle		@ r0 = ms (1..500; 26 / 5 for a frequency outside the list)
	cmp	r0, r7
	itt	hi
	movhi	r7, r0
	movhi	r8, r6
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_hold - S2.7. Hold 0x200011A4 = 0: MF_HOLDP = 0. Hold set and MF_HOLDP 0
@   (hold went 0 -> 1, by the key 0x400, app_01.s 475-481, or HOLD, dset.s ds_hold): frequency,
@   level, bias, range, speed and circuit (0x20001144 / 38 / 3C / 4C / 50 / 54) latched in MF_HL,
@   MF_HOLDP = 1. Hold set and MF_HOLDP 1: any of the six differing from its latched value ends
@   the hold through ds_hold(0) (the HOLD object hidden, the restart request byte, as the key
@   release does) and MF_HOLDP = 0. Func and secondary are not watched (they show the held
@   measurement in another quantity). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_hold, %function
meas_hold:
	push	{r6, r7, r8, lr}
	ldr	r6, =OWN_FUNC
	ldr	r0, [r5, #VB_HOLD]
	cbnz	r0, .Lmh_on
	str	r0, [r6, #MF_HOLDP]	@ no hold: nothing latched
	pop	{r6, r7, r8, pc}
.Lmh_on:
	ldr	r7, =hold_words
	add	r8, r6, #MF_HL
	ldr	r0, [r6, #MF_HOLDP]
	cbnz	r0, .Lmh_cmp
	movs	r2, #6
.Lmh_latch:
	ldrh	r1, [r7], #2		@ block offset of the word
	ldr	r0, [r5, r1]
	str	r0, [r8], #4
	subs	r2, r2, #1
	bne	.Lmh_latch
	movs	r0, #1
	str	r0, [r6, #MF_HOLDP]
	pop	{r6, r7, r8, pc}
.Lmh_cmp:
	movs	r2, #6
.Lmh_next:
	ldrh	r1, [r7], #2
	ldr	r0, [r5, r1]
	ldr	r3, [r8], #4
	cmp	r0, r3
	bne	.Lmh_end
	subs	r2, r2, #1
	bne	.Lmh_next
	pop	{r6, r7, r8, pc}	@ unchanged: the hold stays
.Lmh_end:
	movs	r0, #0
	str	r0, [r6, #MF_HOLDP]
	bl	ds_hold			@ r0 = 0: hold off (dset.s)
	pop	{r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ meas_codes - r0 = c5 | c6 << 8 | c8 << 16 (bytes 0x200011C5, C6, C8). Changes r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_codes, %function
meas_codes:
	ldrb	r0, [r5, #VB_C5]
	ldrb	r1, [r5, #VB_C6]
	ldrb	r2, [r5, #VB_C8]
	orr	r0, r0, r1, lsl #8
	orr	r0, r0, r2, lsl #16
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_change - a change: r0 = its settle time T in ms, r1 = its kind 0..6 (stored first in
@   the byte OCS_KIND of OWN_OCAL for the settle trace; an armed trace starts here,
@   ocal_trace_change). The deadline is now + T + 10 (the tick moves in steps of 10 once per
@   10 ms, so t_arm >= deadline means more than T ms really passed, S1.4). A deadline still
@   pending (1..T_max + 10 ms ahead of now, the longest a deadline can be ahead; T_max from
@   ocal_load, 26 with the defaults) that lies later is kept. G_exp - 1, so step 1 starts the continuous
@   capture anew (v1.02.20: no half captured before the change is used). Then the window is reset
@   (meas_reset, tail call). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_change, %function
meas_change:
	ldr	r2, =OWN_OCAL + OCS_KIND
	strb	r1, [r2]		@ the kind of this change (G7)
	push	{r0, lr}
	bl	ocal_trace_change	@ changes r0..r3
	pop	{r0, lr}
	ldr	r1, =MS_TICK
	ldr	r1, [r1]		@ r1 = now
	adds	r0, r0, #10		@ r0 = T + 10
	ldr	r2, [r4, #MO_SETL]
	cbz	r2, .Lmc_new		@ nothing pending
	ldr	r2, [r4, #MO_TSET]
	subs	r2, r2, r1		@ r2 = old deadline - now
	subs	r3, r2, #1
	ldr	r12, =OWN_OCAL + OCS_TMAX
	ldr	r12, [r12]
	add	r12, r12, #10		@ T_max + 10
	cmp	r3, r12
	bhs	.Lmc_new		@ not 1..T_max + 10 ahead: the old one has passed
	cmp	r2, r0
	bgt	.Lmc_reset		@ the old deadline is later: kept
.Lmc_new:
	add	r1, r1, r0
	str	r1, [r4, #MO_TSET]
	movs	r1, #1
	str	r1, [r4, #MO_SETL]
.Lmc_reset:
	ldr	r0, [r4, #MO_TSET]	@ PREC (v1.02.13): no running average before the settle
	adds	r0, r0, #100		@ deadline + 100 ms
	ldr	r1, =OWN_FUNC
	ldr	r2, [r1, #MF_PGATE]
	subs	r2, r2, r0
	it	mi
	strmi	r0, [r1, #MF_PGATE]	@ later than the gate in force: the new gate
	ldr	r0, [r4, #MO_GEXP]
	subs	r0, r0, #1
	str	r0, [r4, #MO_GEXP]	@ continuous capture (v1.02.20): G != G_exp, so step 1 starts it anew:
	b	meas_reset		@   the halves captured before the change are never used

@ ----------------------------------------------------------------------------
@ meas_reset - the window starts again: MO_CLSN..MO_KAH cleared (counts, phase, start slots,
@   reference channel, drops, sums, mean, spread, first tick), the anchor bit of MO_FL cleared,
@   0x200011F4 = 0, the reject byte 0x2000000A = 0 and the Hampel ring PR_Z emptied; PREC's slow
@   estimate n = 0 and the window's own sums EN_WS cleared (v1.02.46). The class MO_CLS, the overload count and
@   the settle state are kept. Changes r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_reset, %function
meas_reset:
	movs	r0, #0
	add	r1, r4, #MO_CLSN
	movs	r2, #WIN_WORDS
.Lmr_clr:
	str	r0, [r1], #4
	subs	r2, r2, #1
	bne	.Lmr_clr
	ldr	r1, [r4, #MO_FL]
	bic	r1, r1, #FL_ANCHOR
	str	r1, [r4, #MO_FL]	@ the window starts at its first acquisition
	str	r0, [r5, #VB_RING]	@ 0x200011F4 = 0
	ldr	r1, =MS_REJ
	strb	r0, [r1]		@ 0x2000000A = 0
	ldr	r1, =OWN_PREC + PR_Z
	str	r0, [r1, #RG_CNT]	@ the Hampel ring empty (v1.02.13)
	str	r0, [r1, #RG_HEAD]
	ldr	r1, =OWN_ENG
	str	r0, [r1, #EN_NS]	@ PREC's slow estimate starts again (v1.02.46)
	b	eng_wclr

@ ----------------------------------------------------------------------------
@ meas_arm - step 4 of S1.4, continuous capture (v1.02.20, C1, owner 2026-12-14; before: one 128-sample
@   shot per acquisition, started by the request byte through fn_080085d0). With interrupts masked:
@   the request byte 0x200011C4 = 0 (the DAC interrupt leaves the channels alone), DMA1 ch1 (V), ch8 (I)
@   off (G_exp = G first; ch1 and ch8 as one pair, fix.s tq_pair, so no conversion end falls between them: that would leave
@   ch8 one item behind ch1, theta one sample off; ch5 alone), each set circular (DMA_CIRC) with 256 halfwords into CAP_V / CAP_I / CAP_3,
@   their flags cleared, then ch1 and ch8 on together in the quiet part of a TIM1 period
@   (fix.s tq_pair: not proven = G + 1, so step 1 starts again), ch5 on; t_arm = tick. TIM1 triggers a
@   conversion every sample period, so the DMA fills half after half without a gap, each half 128
@   samples = exactly k signal periods (S1.1), V and I in step for as long as the capture runs.
@   Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_arm, %function
meas_arm:
	push	{r6, lr}
	mrs	r6, PRIMASK
	cpsid	i
	movs	r0, #0
	strb	r0, [r5, #VB_C4]	@ no re-arm request
	ldr	r0, [r4, #MO_G]
	str	r0, [r4, #MO_GEXP]	@ G_exp = G (tq_pair adds 1 when a pair is not proven, off or on)
	ldr	r0, =DMA1_CH1
	ldr	r1, [r0]
	bic	r1, r1, #DMA_CHEN
	ldr	r2, =DMA1_CH8
	ldr	r3, [r2]
	bic	r3, r3, #DMA_CHEN
	bl	tq_pair			@ V and I off together (1.02.24: one after the other, a conversion
					@   end between the two left ch8 one item behind ch1 for the whole run)
	ldr	r0, =DMA1_CH1
	ldr	r1, =CAP_V
	bl	cap_setup
	ldr	r0, =DMA1_CH8
	ldr	r1, =CAP_I
	bl	cap_setup
	ldr	r0, =DMA2_CH5
	ldr	r1, =CAP_3
	bl	cap_setup
	ldr	r0, =DMA1_STS
	ldr	r1, =CAP_CLR1
	str	r1, [r0, #4]		@ DMA1 INTCLR: ch1, ch8 flags
	mov	r1, #CAP_CLR2
	str	r1, [r0, #0x404]	@ DMA2 INTCLR: ch5 flags
	ldr	r0, =DMA1_CH1
	ldr	r1, [r0]
	orr	r1, r1, #DMA_CHEN
	ldr	r2, =DMA1_CH8
	ldr	r3, [r2]
	orr	r3, r3, #DMA_CHEN
	bl	tq_pair			@ V and I on together
	ldr	r0, =DMA2_CH5
	ldr	r1, [r0]
	orr	r1, r1, #DMA_CHEN
	str	r1, [r0]		@ ADC3 (only its p-p is used)
	ldr	r1, =MS_TICK
	ldr	r1, [r1]
	str	r1, [r4, #MO_TARM]
	msr	PRIMASK, r6
	pop	{r6, pc}

@ cap_setup - DMA channel block r0 (CHCFG +0, TXNUM +4, MADDR +12) off, then circular, 256 items, MADDR r1
@   (a CHCFG / TXNUM / MADDR write is taken only with the channel off, manual 8.4.8). Changes r2.
	.thumb_func
	.type	cap_setup, %function
cap_setup:
	ldr	r2, [r0]
	bic	r2, r2, #DMA_CHEN
	str	r2, [r0]
	orr	r2, r2, #DMA_CIRC
	str	r2, [r0]
	mov	r2, #256
	str	r2, [r0, #4]
	str	r1, [r0, #12]
.ifdef NEWENG				@ make eng: ADC3's channel interrupts for the new engine (eng_isr.c)
	ldr	r2, =DMA2_CH5
	cmp	r0, r2
	beq	.Lcs_eng
.endif
	bx	lr
.ifdef NEWENG
.Lcs_eng:
	push	{r0, r1, r3, r4, r12, lr}
	vpush	{s0-s15}
	ldr	r0, =V_FREQ
	ldr	r0, [r0]
	bl	own_fplan		@ r1 = k, r3 = P
	mov	r0, r1
	mov	r1, r3
	bl	ne_arm
	vpop	{s0-s15}
	pop	{r0, r1, r3, r4, r12, pc}
.endif

@ ----------------------------------------------------------------------------
@ cap_take - step 1 of the continuous capture: r0 = 1 when a half completed since the last take
@   (HTXF1 / TXCF1 of DMA1, cleared here) was copied whole into the vendor buffers MS_BUF_V / I and
@   0x20005C38 (meas_acq, the peak scans and meas_dft read them as before) and MO_TARM = its start;
@   else r0 = 0. p = 256 - TXNUM of ch1 is the item being written, the other half the latest complete
@   one; p within 2 items past a half boundary: wait (ch8 / ch5 may be an item behind; flags kept).
@   The copy runs with interrupts masked; p read again after it: still in the same half = the copied
@   half untouched, else discarded (torn). Start = tick - ceil((128 + p mod 128) (AR + 1) / 144000) ms
@   (TIM1 AR + 1 ticks of 144 MHz per item; the 10-ms tick lags the time, so the start is never
@   later than the real one: the settle rule of meas_acq stays on the safe side). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	cap_take, %function
cap_take:
	push	{r6, r7, r8, r9, r10, lr}
	ldr	r0, =DMA1_STS
	ldr	r1, [r0]
	tst	r1, #CAP_F1
	beq	.Lct_no			@ no half completed since the last take
	ldr	r2, =DMA1_CH1
	ldr	r7, [r2, #4]
	rsb	r7, r7, #256
	and	r7, r7, #255		@ r7 = p (TXNUM 256 right after the reload: 0)
	and	r3, r7, #127
	cmp	r3, #2
	blo	.Lct_no			@ just past a boundary: next call
	ldr	r1, =CAP_CLR1
	str	r1, [r0, #4]
.ifndef NEWENG				@ (there ch5's flags are the new engine's: eng_isr.c ne_irq)
	mov	r1, #CAP_CLR2
	str	r1, [r0, #0x404]
.endif
	and	r8, r7, #128
	eor	r8, r8, #128
	lsl	r8, r8, #1		@ r8 = byte offset of the complete half (0 or 256)
	mrs	r6, PRIMASK
	cpsid	i
	ldr	r0, =CAP_V
	add	r0, r0, r8
	ldr	r1, =MS_BUF_V		@ V, I, ADC3 buffers 0x100 apart
	movs	r10, #3
.Lct_ch:
	movs	r9, #16
.Lct_cp:
	ldmia	r0!, {r2, r3, r12, lr}
	stmia	r1!, {r2, r3, r12, lr}
	subs	r9, r9, #1
	bne	.Lct_cp
	add	r0, r0, #0x100		@ the same half of the next channel (buffers 0x200 apart)
	subs	r10, r10, #1
	bne	.Lct_ch
	ldr	r2, =DMA1_CH1
	ldr	r3, [r2, #4]
	msr	PRIMASK, r6
	rsb	r3, r3, #256
	and	r3, r3, #255		@ p again
	subs	r3, r3, r7		@ items since the first read (wrapped: large)
	and	r0, r7, #127
	rsb	r0, r0, #128		@ items left in the half being written at the first read
	cmp	r3, r0
	bhs	.Lct_no			@ the DMA reached the copied half: torn
	and	r0, r7, #127
	adds	r0, r0, #128		@ items since the copied half began
	ldr	r1, =TIM1_BASE
	ldr	r1, [r1, #TIM_AR]
	adds	r1, r1, #1
	mul	r0, r0, r1		@ timer ticks (at most 256 x 65536)
	ldr	r1, =143999
	adds	r0, r0, r1
	ldr	r1, =144000
	udiv	r0, r0, r1		@ ms, rounded up
	ldr	r1, =MS_TICK
	ldr	r1, [r1]
	subs	r1, r1, r0
	str	r1, [r4, #MO_TARM]	@ t_arm = the half's start
	movs	r0, #1
	pop	{r6, r7, r8, r9, r10, pc}
.Lct_no:
	movs	r0, #0
	pop	{r6, r7, r8, r9, r10, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ meas_acq - steps 2 and 3 for an acquisition that passed step 1; r6 = G as read in step 1.
@   The peak scans fn_08007f84 (ADC3), fn_08007fd4 (ADC1, r0 = p-p), fn_08007f38 (ADC2), then
@   saturation (ocal_clip: maximum >= CLIP hi or minimum <= CLIP lo, defaults 4095 / 0, S1.5, S4.5) with p-p 4095 for
@   the saturated channel; before that, from k 8 of own_fplan (16 or fewer samples per period:
@   zombu4's revision 18b at 100 kHz, extended to custom frequencies) both p-p values are scaled
@   by 1 / cos(pi k / 128) (PP_K8 / PP_K16 over 2^14). While OCAL_LOCK holds the codes:
@   meas_lockset (no ranging, so no band
@   rule; the out-of-band run of MO_FL bits 3 / 4 ends; the p-p history not known, meas_rhclear).
@   zombu4's deterministic ranging (revision 18, 8c84749, ported by lyrc802): rule 6, an
@   acquisition taken before the settle deadline is not ranged and not counted in the out-of-band
@   run; rule 3, at c6 3 in auto range with c8 < 3 the own x 1.25 step to (c8 + 1, c6 0) when H_I
@   is at most RH_X 2800, ADC3 p-p at most 250, MF_A3T 0 or at least A3_LOCK tick ms old and
@   fn_0800b20c would not change c5 (else I below 1500 held); rule 5, a c8 step down by the vendor
@   ADC3 rule stores tick | 1 in MF_A3T; history buckets of RH_N 24.
@   Else first the step-up rule (S1.6 revision 8): the p-p values into the history (meas_rhist);
@   V below 1500 with c5 < 7, or I below 1500 with c6 < 7, while that channel's history maximum
@   (the larger bucket) exceeds RH_LIM 1750, is passed on as 1500 (in band: the code is held, a
@   x 2 step would land above 3500; from 1500 up to RH_LIM, may step: passed on as 1499); I below 1500 at c6 7 under a forced range likewise (the
@   vendor step there sets c6 0 with c8 kept, a gain / 128). At c6 7 in auto range the wrap to c6
@   0 with c8 + 1 (K x 10 / 128) and the in-band range step (c6 >= 4) stay as they are. Then
@   (S1.6) the band rule: out of band
@   is V or I p-p as passed on below 1500 or above 3600 (a saturated channel at 4095 included),
@   or ADC3 p-p 0x200011DE above 250 with range auto (0x2000114C = 0) and c8 > 0: the inputs on
@   which fn_0800b20c / fn_0800b000 step a code (app_02.s fn_0800b20c, 0x0800B01C..0x0800B072),
@   apart from a forced range. The first and the second out-of-band acquisition in a row are
@   discarded without ranging (MO_FL bits 3 / 4 count them; 0x2000120C kept; meas_ocal_acq with
@   r1 = 1 notes saturation and records them in the settle trace, flags bit 2); from the third in
@   a row on each one is ranged; an in-band acquisition ends the run. The reason: one ranging
@   step resets the window (a code change, S1.4), and a noise-limited channel (open terminals)
@   whose single acquisitions leave the band now and then reset it faster than T_win, so no
@   window closed (the meter, 2026-11-22: 4 of 7 boots without a window, 6 of 6 with the rule);
@   a real level change keeps every acquisition out of band and is ranged from the third one.
@   Ranged: fn_0800b20c (V) and, when it made no change, fn_0800b000 (I and range).
@   Codes changed: the history scaled to the new codes (meas_rhscale), a change of kind 6 with
@   SETTLE[6][fi] (default 5 ms; the overload count ends);
@   when an acquisition went to the window since the previous own step (MO_FL bit 5) the step cut
@   a window: the first such cut sets bit 6, the second bit 7 (hunting); bit 5 cleared. A
@   monotonic walk of steps without a used acquisition between them is no cut. While OCAL_LOCK
@   holds the codes, bits 5..7 are cleared at every acquisition (no ranging, no hunting).
@   Codes unchanged (in band, or no step left): 0x2000120C = 0 unless bit 7 (hunting) is set (so
@   hunting longer than 2 s gives the no-reading set, S1.8, also when in-band acquisitions come
@   between the steps: the meter, 2026-11-22, c6 3 / 2 / 3 seconds apart at open terminals),
@   then
@   - saturated: one more overload acquisition; under OCAL_LOCK, from the third one in a row
@     taken at or after the settle deadline, an OCAL_RAW overload record every T_win (zombu4's
@     revision 18a B4, meas_twin; N 0); at the third in a row the window is reset and
@     the overload set published (on the ranging path a saturated run is out of band, so its
@     first two are band-discarded before: the set comes at its fifth acquisition; locked, at
@     the third);
@   - not saturated after three or more overload acquisitions: a change (kind 6);
@   - a pending settle not yet over (t_arm before the deadline): discarded;
@   - else the two DFT bins (meas_dft), step 3 (G read again: a re-arm during the reads
@     discards it), MO_FL bit 5 set and the window (meas_win).
@   Changes r0..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_acq, %function
meas_acq:
	push	{r7, r8, r9, r10, r11, lr}
	bl	fn_08007f84		@ ADC3: 0x200011DA..E0 (fn_0800b000 reads the p-p)
	bl	fn_08007fd4		@ ADC1: 0x200011CA..D0, r0 = p-p
	mov	r7, r0
	bl	fn_08007f38		@ ADC2: 0x200011D2..D8, r0 = p-p
	mov	r8, r0
	bl	ocal_clip		@ S4.5: r0 = bit 0 ADC1, bit 1 ADC2 saturated (CLIP limits;
	mov	r9, r0			@ the defaults 0 / 4095 are the stage-1 test)
	@ zombu4 revision 18b (8c84749), extended to every plan: with s = 128 / k samples per period
	@ the sampled p-p of a sine is 2A cos d, d (the grid's offset from the crest) up to pi / s;
	@ from k 8 (s 16 or fewer) both p-p values are scaled by 1 / cos(pi / s), so the limits
	@ 1500 / 1750 / 2800 / 3600 bound 2A as at 32 or 128 samples per period. ADC3 (0x200011DE)
	@ stays unscaled (the vendor ADC3 rule and rules 3 / 5 read that same word).
	ldr	r0, [r5, #VB_FREQ]	@ 0x20001144, Hz
	bl	own_fplan		@ r1 = k (from its cache)
	cmp	r1, #8
	blo	.Lac_sat		@ k 1 / 2 / 4: 32 or more samples per period, p-p as sampled
.ifdef NEWENG
	cmp	r1, #20			@ k 20: 32 different phases, likewise
	beq	.Lac_sat
.endif
	movw	r0, #PP_K8		@ k 8: 16 samples per period
	it	ne
	movwne	r0, #PP_K16		@ k 16: 8 samples per period (zombu4's 100 kHz)
	mul	r7, r7, r0		@ V p-p x scale
	lsrs	r7, r7, #14		@ at most 4432 (a halfword for MF_RHV)
	mul	r8, r8, r0		@ I p-p x scale
	lsr	r8, r8, #14
.Lac_sat:
	movw	r2, #4095		@ a saturated channel is set to 4095 after the scaling
	tst	r9, #1
	it	ne
	movne	r7, r2			@ saturated V: "too big" for the ranging
	tst	r9, #2
	it	ne
	movne	r8, r2			@ saturated I
	bl	meas_codes
	mov	r10, r0			@ r10 = codes before the ranging
	bl	ocal_locked		@ r0 = the OCAL_LOCK word, 0 when not locked
	cbz	r0, .Lac_auto
	ldr	r1, [r4, #MO_FL]
	bic	r1, r1, #FL_LOCKCLR
	str	r1, [r4, #MO_FL]	@ locked: no band rule, an out-of-band run ends, no hunting
	bl	meas_lockset		@ the locked codes; no ranging call
	bl	meas_rhclear		@ locked: the p-p history is not known afterwards
	b	.Lac_ranged
.Lac_auto:
	@ S1.6 revision 8, the step-up rule: this acquisition into the p-p history, then (zombu4's
	@ revision 18 rule 6) only a settled acquisition is ranged; a channel below RH_LIM whose
	@ code can step up by x 2: when the history maximum exceeds RH_LIM or the look-ahead finds
	@ a clip, held (a p-p below PP_LO passed on as PP_LO, in band); else stepped (a p-p of
	@ PP_LO or more passed on as PP_LO - 1: the higher of two gains that both fit, owner
	@ 2026-12-02, so a part lands on the same gain at every contact); at c6 3 in auto range
	@ with c8 < 3 zombu4's rule 3 (the x 1.25 step to c8 + 1, c6 0) instead
	mov	r0, r7
	mov	r1, r8
	bl	meas_rhist		@ into the current history bucket (counted only when settled)
	ldr	r0, [r4, #MO_SETL]	@ rule 6: only a settled acquisition is ranged
	cbz	r0, .Lac_v		@ no settle pending: settled
	ldr	r0, [r4, #MO_TARM]	@ t_arm of this acquisition
	ldr	r1, [r4, #MO_TSET]	@ the settle deadline
	subs	r0, r0, r1		@ t_arm - deadline (signed, wrap-safe)
	bpl	.Lac_v			@ started at or after the deadline
	mov	r0, r9			@ the saturation bits
	movs	r1, #0			@ not band-discarded
	bl	meas_ocal_acq		@ settle trace (flags bit 0) and the saturation note
	b	.Lac_ret		@ not ranged, MO_FL bits 3 / 4 kept, not used
.Lac_v:
	ldr	r3, =OWN_FUNC
	bl	meas_c8top
	ldrb	r1, [r5, #VB_C8]
	cmp	r1, r0
	bls	.Lac_v0
	ldr	r0, [r4, #MO_FL]	@ rule 7: the DC offset overdrives this range: (c8 - 1, c6 + 3), x 0.8
	bic	r0, r0, #FL_OOB
	str	r0, [r4, #MO_FL]
	subs	r0, r1, #1
	movs	r1, #3
	bl	meas_c8step
	b	.Lac_ranged
.Lac_v0:
	movw	r2, #PP_LO
	movw	r12, #RH_LIM
	cmp	r7, r12
	bhs	.Lac_hi			@ V at RH_LIM or above: x 2 would not fit
	ldrb	r0, [r5, #VB_C5]
	cmp	r0, #7
	bhs	.Lac_hi			@ c5 7: fn_0800b20c has no step up
	ldr	r0, [r3, #MF_RHV]
	lsrs	r1, r0, #16		@ previous bucket
	uxth	r0, r0			@ current bucket
	cmp	r0, r1
	it	lo
	movlo	r0, r1			@ r0 = the history maximum of V
	cmp	r0, r12
	bhi	.Lac_vhold		@ the history maximum above RH_LIM: held
	ldrh	r0, [r5, #VB_MAXV]	@ the look-ahead (owner 2026-12-02): x 2 about the ADC middle
	ldrh	r1, [r5, #VB_MINV]	@ would clip (a DC offset after a bias change, amplified with
	bl	meas_hroom		@ the signal): held
	bne	.Lac_vhold
	cmp	r7, r2
	it	hs
	subhs	r7, r2, #1		@ in band but x 2 fits: stepped up
	b	.Lac_hi
.Lac_vhold:
	cmp	r7, r2
	it	lo
	movlo	r7, r2			@ held: V in band for the ranging
.Lac_hi:
	movw	r11, #PP_HI
	cmp	r8, r11
	bhi	.Lac_rule		@ I above the band: the vendor steps down
	ldrb	r0, [r5, #VB_C6]
	cmp	r0, #7
	bhs	.Lac_i7
	ldr	r1, [r3, #MF_RHI]
	lsrs	r11, r1, #16		@ previous bucket
	uxth	r1, r1			@ current bucket
	cmp	r1, r11
	it	lo
	movlo	r1, r11			@ r1 = H_I, the history maximum of I
	cmp	r0, #3
	bne	.Lac_ix2		@ not c6 3: a x 2 step
	bl	meas_c8top
	ldrb	r11, [r5, #VB_C8]
	cmp	r11, r0
	bhs	.Lac_ix2		@ c8 3, the forced range or the highest the offset allows (rule 7): x 2 steps on it
	@ zombu4's rule 3 (8c84749): the own x 1.25 step (c8, c6 3) -> (c8 + 1, c6 0)
	movw	r11, #RH_X		@ 2800
	cmp	r1, r11
	bhi	.Lac_ihold		@ x 1.25 would land above 3500
	ldrh	r0, [r5, #VB_PP3]	@ ADC3 p-p
	cmp	r0, #A3_HI
	bhi	.Lac_ihold		@ the ADC3 rule steps c8 down: not against it (18a S-1)
	ldr	r0, [r3, #MF_A3T]	@ tick | 1 of the last ADC3 c8 step, 0 none
	cbz	r0, .Lac_v1st		@ no ADC3 step recorded
	ldr	r11, =MS_TICK
	ldr	r11, [r11]		@ now
	sub	r11, r11, r0		@ tick ms since it (unsigned)
	movw	r0, #A3_LOCK		@ 2000
	cmp	r11, r0
	blo	.Lac_ihold		@ inside A3_LOCK: no x 1.25 step
	movs	r0, #0
	str	r0, [r3, #MF_A3T]	@ expired: the record cleared
.Lac_v1st:
	ldrb	r0, [r5, #VB_C5]	@ rule 3 waits while fn_0800b20c would change c5
	cmp	r7, r2
	bhs	.Lac_vtop		@ V (as passed on) not below the band
	cmp	r0, #7
	blo	.Lac_ihold		@ V below the band, c5 < 7 (or the x 2 step's 1499): c5 steps up first
	b	.Lac_x125		@ V below the band at c5 7: no V step
.Lac_vtop:
	movw	r11, #PP_HI
	cmp	r7, r11
	bls	.Lac_x125		@ V in band
	cmp	r0, #0
	bne	.Lac_ihold		@ V above the band, c5 > 0: c5 steps down first
.Lac_x125:
	ldr	r1, [r4, #MO_FL]	@ rule 3: own step to (c8 + 1, c6 0)
	bic	r1, r1, #FL_OOB
	str	r1, [r4, #MO_FL]	@ an out-of-band run ends
	movs	r0, #0
	strb	r0, [r5, #VB_C6]	@ c6 0
	bl	fn_0800af58		@ c6 0 from the byte (first, as .L0800b04a)
	ldrb	r0, [r5, #VB_C8]	@ c8 (the setter keeps r4..r11)
	adds	r0, r0, #1
	strb	r0, [r5, #VB_C8]	@ c8 + 1
	bl	fn_080093b8		@ the range, r0 = c8 + 1
	b	.Lac_ranged		@ codes changed: rhscale (x 1.25), meas_cut, change kind 6
.Lac_ix2:
	cmp	r8, r12
	bhs	.Lac_rule		@ I at RH_LIM or above: x 2 would not fit
	cmp	r1, r12
	bhi	.Lac_ihold		@ H_I above RH_LIM: held
	ldrh	r0, [r5, #VB_MAXI]	@ the look-ahead, as V
	ldrh	r1, [r5, #VB_MINI]
	bl	meas_hroom
	bne	.Lac_ihold
	cmp	r8, r2
	it	hs
	subhs	r8, r2, #1		@ in band but x 2 fits: stepped up
	b	.Lac_rule
.Lac_ihold:
	cmp	r8, r2
	it	lo
	movlo	r8, r2			@ held: I in band for the ranging
	b	.Lac_rule
.Lac_i7:
	ldr	r0, [r5, #VB_RANGE]
	cmp	r0, #0
	it	ne
	movne	r8, r2			@ c6 7 under a forced range: fn_0800b000 would set c6 0 with c8
					@ kept (gain / 128, app_02.s .L0800b04a), never a step up: held
.Lac_rule:
	@ S1.6 band rule: r0 = 1 when an input of the ranging calls is out of band
	movs	r0, #0
	movw	r1, #PP_LO
	movw	r2, #PP_HI
	cmp	r7, r1
	it	lo
	movlo	r0, #1			@ V p-p below 1500: fn_0800b20c steps c5 up
	cmp	r7, r2
	it	hi
	movhi	r0, #1			@ V p-p above 3600: c5 down
	cmp	r8, r1
	it	lo
	movlo	r0, #1			@ I p-p below 1500: fn_0800b000 steps c6 up (or c8)
	cmp	r8, r2
	it	hi
	movhi	r0, #1			@ I p-p above 3600: c6 down (or c8)
	ldrh	r1, [r5, #VB_PP3]
	cmp	r1, #A3_HI
	bls	.Lac_band		@ ADC3 p-p at most 250 (0x0800B020)
	ldr	r1, [r5, #VB_RANGE]
	cbnz	r1, .Lac_band		@ a forced range: the ADC3 test is skipped (0x0800B026)
	ldrb	r1, [r5, #VB_C8]
	cmp	r1, #0
	it	ne
	movne	r0, #1			@ c8 > 0: fn_0800b000 steps c8 down (0x0800B02C)
.Lac_band:
	ldr	r1, [r4, #MO_FL]
	cbz	r0, .Lac_inband
	tst	r1, #FL_OOB2
	bne	.Lac_range		@ the third out-of-band one in a row (or later): ranged
	adds	r1, r1, #FL_OOB1	@ the first or the second: counted, not ranged, not used
	str	r1, [r4, #MO_FL]	@ (0x2000120C kept: no in-band acquisition)
	mov	r0, r9
	movs	r1, #1			@ band-discarded
	bl	meas_ocal_acq		@ the saturation note and the settle trace (2.2)
	b	.Lac_ret
.Lac_inband:
	bic	r1, r1, #FL_OOB
	str	r1, [r4, #MO_FL]	@ in band: the out-of-band run ends
.Lac_range:
	mov	r0, r7
	bl	fn_0800b20c		@ V gain; 0 = it changed c5
	cbz	r0, .Lac_ranged
	ldr	r0, [r5, #VB_BIAS]
	cbz	r0, .Lac_vend
	bl	meas_irange		@ rule 7: I gain and range with the offset
	b	.Lac_a3
.Lac_vend:
	mov	r0, r8
	bl	fn_0800b000		@ I gain and range
.Lac_a3:
	ldrb	r0, [r5, #VB_C8]	@ zombu4's rule 5: the ADC3 record (vendor-ranging path only)
	cmp.w	r0, r10, lsr #16	@ c8 now against c8 before
	bhs	.Lac_ranged		@ c8 not lowered
	ldrh	r0, [r5, #VB_PP3]	@ ADC3 p-p
	cmp	r0, #A3_HI
	bls	.Lac_ranged		@ PP3 > 250 with c8 lower: the ADC3 branch did it (0x0800B01C runs first)
	ldr	r0, [r5, #VB_RANGE]	@ 0x2000114C range
	cbnz	r0, .Lac_ranged		@ a forced range store, not the ADC3 rule
	ldr	r0, =MS_TICK
	ldr	r0, [r0]		@ now
	orr	r0, r0, #1		@ never 0 (0: none)
	ldr	r1, =OWN_FUNC
	str	r0, [r1, #MF_A3T]	@ the ADC3 c8 step's time: rule 3 waits A3_LOCK after it
.Lac_ranged:
	bl	meas_codes
	cmp	r0, r10
	beq	.Lac_same
	str	r0, [r4, #MO_CODES]	@ our own ranging (or the lock): a change
	mov	r1, r10
	bl	meas_rhscale		@ the p-p history to the new codes (S1.6 revision 8)
	ldr	r1, [r4, #MO_FL]
	tst	r1, #FL_USED
	beq	.Lac_step		@ no acquisition used since the last step: a walk (bit 5 is clear)
	bl	meas_cut		@ the step cut a window: bit 6, the second one bit 7; bit 5 cleared
.Lac_step:
	movs	r0, #0
	str	r0, [r4, #MO_OVL]
	movs	r0, #6
	bl	ocal_settle		@ S4.6: SETTLE[6][fi]
	movs	r1, #6			@ kind 6
	bl	meas_change
	b	.Lac_ret
.Lac_same:
	mov	r0, r9
	movs	r1, #0			@ not band-discarded
	bl	meas_ocal_acq		@ the saturation note and the settle trace (2.2)
	movs	r0, #0
	ldr	r1, [r4, #MO_FL]
	tst	r1, #FL_HUNT
	it	eq
	streq	r0, [r5, #VB_NRCNT]	@ an in-band acquisition, no hunting: 0x2000120C = 0
	cmp	r9, #0
	beq	.Lac_unsat
	ldr	r0, [r4, #MO_OVL]
	adds	r0, r0, #1
	cmp	r0, #4
	it	hi
	movhi	r0, #4			@ counted up to 4 (3 = publish once)
	str	r0, [r4, #MO_OVL]
	cmp	r0, #3
	blo	.Lac_ret		@ the first and the second saturated one in a row
	bhi	.Lac_ovrec		@ the fourth and later (MO_OVL stays 4)
	bl	meas_reset		@ MO_TFIRST 0: no overload record in this run yet
	bl	meas_pub_ovl		@ the overload set, once
.Lac_ovrec:
	bl	ocal_locked		@ zombu4's B4: under OCAL_LOCK an overload record every T_win
	cbz	r0, .Lac_ovnote		@ not locked: no record
	ldr	r0, [r4, #MO_SETL]	@ a settle time pending?
	cbz	r0, .Lac_ovtw		@ no: settled
	ldr	r0, [r4, #MO_TARM]	@ t_arm of this acquisition
	ldr	r1, [r4, #MO_TSET]	@ the settle deadline
	subs	r0, r0, r1		@ t_arm - deadline (signed, wrap-safe)
	bmi	.Lac_ovnote		@ started inside the settle time: no record
.Lac_ovtw:
	ldr	r1, =MS_TICK
	ldr	r1, [r1]		@ r1 = now
	orr	r1, r1, #1		@ now | 1: the stored form, never 0 (0: none yet)
	ldr	r0, [r4, #MO_TFIRST]	@ tick | 1 of the last overload record, 0 none
	cbz	r0, .Lac_ovpub		@ the first record of this run: at once
	subs	r0, r1, r0		@ tick ms since the last record (unsigned)
	bl	meas_twin		@ r3 = T_win (changes r2, r3)
	cmp	r0, r3
	blo	.Lac_ret		@ less than T_win since it: no record yet
.Lac_ovpub:
	str	r1, [r4, #MO_TFIRST]	@ now | 1: the next record T_win later
	bl	ocal_ovl_note		@ flags bit 1
	ldr	r0, [r4, #MO_SEQ]
	adds	r0, r0, #1
	str	r0, [r4, #MO_SEQ]	@ a window number, as meas_publish
	bl	ocal_raw		@ N 0: A_V, A_I NaN; sum I' 0: Z NaN
	b	.Lac_ret
.Lac_ovnote:
	ldr	r0, [r4, #MO_OVL]	@ 3 .. 4
	cmp	r0, #3
	bne	.Lac_ret		@ the fourth and later: nothing
	bl	ocal_ovl_note		@ the third, no record: the next OCAL_RAW record flags bit 1
	b	.Lac_ret
.Lac_unsat:
	ldr	r0, [r4, #MO_OVL]
	cbz	r0, .Lac_settle
	movs	r1, #0
	str	r1, [r4, #MO_OVL]
	cmp	r0, #3
	blo	.Lac_settle		@ a short run of saturated ones: no change
	movs	r0, #6
	bl	ocal_settle		@ S4.6: SETTLE[6][fi]
	movs	r1, #6			@ kind 6
	bl	meas_change		@ the overload ends: a change
	b	.Lac_ret
.Lac_settle:
	ldr	r0, [r4, #MO_SETL]
	cbz	r0, .Lac_dft
	ldr	r0, [r4, #MO_TARM]
	ldr	r1, [r4, #MO_TSET]
	subs	r0, r0, r1
	bmi	.Lac_ret		@ started before the settle time was over
	movs	r0, #0
	str	r0, [r4, #MO_SETL]
.Lac_dft:
	bl	meas_dft
	ldr	r0, [r4, #MO_G]
	subs	r0, r0, r6		@ step 3: G again
	bne	.Lac_ret		@ re-armed during the reads: discarded
	ldr	r0, [r4, #MO_FL]
	orr	r0, r0, #FL_USED
	str	r0, [r4, #MO_FL]	@ an acquisition for the window since our last step
	bl	meas_c8lim
	bl	meas_win
.Lac_ret:
	pop	{r7, r8, r9, r10, r11, pc}

@ ----------------------------------------------------------------------------
@ Rule 7, the DC offset's headroom (lyrc802 1.02.80; notes calibration-audit 7): the offset drives a direct
@   current through the part and the range resistor (100 ohm x 10^c8); above ~1.4 V there (seen fine at 1.39 V, bad at 2.0 V:
@   |Z| +16 %, V and I -30 / -40 %) the current amplifier is overdriven while neither ADC clips. So the ranges it would
@   overdrive are not used; the gain comes from c6 (4 .. 7) of the highest one allowed, in a forced range too.
@ meas_c8low - the offset goes on (any way: key, USB, health check, sweep; called by own_dac_setup before the DAC has it): first the lowest
@   gains and range (owner 2026-12-22): never overdriven, and the jump of the DC does not hold V and I at a rail (seen on 10 ohm at c5 7 or
@   c6 3: 1.5 s); MF_C8R 3; meas_c8lim then lets it up. Not with locked codes. Changes r0..r3, r5, r12.
@ meas_c8lim - after an acquisition's bins (MO_X): MF_C8R from Z = V / I (nominal gains, 1..2 %; + 130 ohm source):
@   volts at c8 3 = 1e5 ohm x 0.5 V x (G + sqrt 2 / 0.5 V x level / |Z + 130|), G the direct conductance: capacitive or above 100 k 1 / (Rp + 130), Rp = |Z|^2 / R (a
@   capacitor carries none), else 1 / (R + 130) (an inductor's wire). Ranges off from the top while the volts are
@   above HD_UP, on the range in use above HD_DN. No offset: 0. Changes r0..r3, s0..s8.
@ meas_c8top - r0 = the highest c8 allowed: 3 - MF_C8R, a forced range no higher than that range. r3 = OWN_FUNC. Changes r0, r11.
@ meas_c8step - r0 = the new c8, r1 = added to c6 (signed; kept in 0..7). Changes r0..r3, r12.
@ meas_irange - in place of fn_0800b000 with the offset, r8 = I p-p as passed on: ADC3 p-p above A3_OV, or next to no
@   current at the lowest gain when that was reached by a step down (c6 0, below I_NONE, MF_C8R byte 2: far beyond the headroom; ADC3 shows too little of it at 100 kHz: 14 on 5.1k at 0.05 V, meter
@   2026-12-22): overdriven, MF_C8R 3, c8 - 1;
@   above the band c6 - 1, at c6 0 (c8 - 1, c6 3); below it c6 + 1, from c6 3 below the top range (c8 + 1, c6 - 3); in band that
@   step too while x 1.25 fits, else from c6 4 (c8 + 1, c6 - 4): the cell must not depend on where the ranging came from. Changes r0..r3, r11, r12.
@ ----------------------------------------------------------------------------
	.equ	HD_UP,		0x37EAE18B	@ 1.4 V / 1e5 ohm / 0.5 V (at c8 3)
	.equ	HD_DN,		0x37FBA882	@ 1.5 V / 1e5 ohm / 0.5 V
	.equ	F_HD130,	0x43020000	@ 130 ohm
	.equ	F_HDZ2,		0x501502F9	@ (100 kohm)^2: no inductor above
	.equ	I_NONE,		256		@ counts p-p; in use c6 0 has 1500 and more

	.thumb_func
	.type	meas_c8lim, %function
meas_c8lim:
	push	{r3, lr}
	ldr	r3, =OWN_FUNC
	movs	r2, #0
	ldr	r0, [r5, #VB_BIAS]
	cmp	r0, #0
	beq	.Lhl_out		@ no offset: no limit
	vldr	s1, [r4, #MO_X]		@ Vr, Vi, Ir, Ii
	vldr	s2, [r4, #MO_X + 4]
	vldr	s3, [r4, #MO_X + 8]
	vldr	s4, [r4, #MO_X + 12]
	vmul.f32	s5, s3, s3
	vmla.f32	s5, s4, s4	@ |I|^2
	vmul.f32	s6, s1, s3	@ (no current at all: NaN, only the lowest range)
	vmla.f32	s6, s2, s4
	vdiv.f32	s6, s6, s5	@ Re V / I
	vmul.f32	s7, s2, s3
	vmls.f32	s7, s1, s4
	vdiv.f32	s7, s7, s5	@ Im V / I
	bl	meas_kval
	vmov.f32	s2, #10.0
	ldrb	r1, [r5, #VB_C8]
	ldr	r0, =F_HD130
	vmov	s3, r0
	vmul.f32	s6, s6, s0
	vadd.f32	s6, s6, s3	@ R + 130
	vmul.f32	s7, s7, s0	@ X
	vmul.f32	s5, s6, s6
	vmla.f32	s5, s7, s7	@ |Z + 130|^2
	ldr	r12, =F_HDZ2
	vmov	s8, r12
	vcmp.f32	s5, s8
	vmrs	APSR_nzcv, fpscr
	bhi	3f			@ empty clips: the phase is noise
	vmov	r12, s7
	cmp	r12, #0
	blt	3f
	vmov	r12, s6
	cmp	r12, r0
	it	lt
	vmovlt.f32	s6, s3
	vmov.f32	s8, #1.0
	vdiv.f32	s8, s8, s6	@ G = 1 / (R + 130)
	b	4f
3:	vmov.f32	s8, s5
	vmls.f32	s8, s3, s6	@ |Z|^2 + 130 R
	vsub.f32	s6, s6, s3	@ R
	vdiv.f32	s8, s6, s8	@ capacitive: G = 1 / (|Z|^2 / R + 130), its parallel resistance
4:	vsqrt.f32	s5, s5
	ldr	r0, [r5, #VB_LEVEL]
	vmov	s1, r0
	vmov.f32	s4, #2.875	@ sqrt 2 / 0.5 V, 1.6 % to the safe side
	vmul.f32	s1, s1, s4
	vdiv.f32	s1, s1, s5
	vadd.f32	s8, s8, s1	@ + the level's peak
5:	rsbs	r0, r2, #3		@ r0 = the range looked at
	beq	.Lhl_out		@ c8 0 always stays
	cmp	r0, r1
	ite	eq
	ldreq	r0, =HD_DN
	ldrne	r0, =HD_UP
	vmov	s1, r0
	vcmp.f32	s8, s1
	vmrs	APSR_nzcv, fpscr
	bls	.Lhl_out
	vdiv.f32	s8, s8, s2
	adds	r2, r2, #1
	b	5b
.Lhl_out:
	str	r2, [r3, #MF_C8R]
	pop	{r3, pc}

	.ltorg

	.thumb_func
	.type	meas_c8top, %function
meas_c8top:
	ldrb	r0, [r3, #MF_C8R]
	rsb	r0, r0, #3
	ldr	r11, [r5, #VB_RANGE]
	cmp	r11, #0
	beq	1f
	sub	r11, r11, #1
	cmp	r0, r11
	it	hi
	movhi	r0, r11
1:	bx	lr

	.thumb_func
	.type	meas_c8low, %function
meas_c8low:
	ldr	r5, =V_BLOCK
	ldr	r3, =OWN_FUNC
	ldr	r0, [r5, #VB_BIAS]
	cbz	r0, 2f			@ off: the limit goes with it
	ldr	r1, =OWN_MEAS
	ldr	r1, [r1, #MO_BIAS]
	cmp	r0, r1
	beq	1f			@ on already
	ldr	r1, =OWN_OCAL
	ldr	r0, [r1, #OCS_LOCK]
	cbnz	r0, 1f			@ locked codes stay
	movs	r1, #3
	str	r1, [r3, #MF_C8R]
	b	meas_lockset		@ r0 = 0: codes 0 0 0
2:	str	r0, [r3, #MF_C8R]
1:	bx	lr

	.thumb_func
	.type	meas_c8step, %function
meas_c8step:
	push	{r7, lr}
	mov	r7, r1
	strb	r0, [r5, #VB_C8]
	bl	fn_080093b8		@ the range, r0 = c8
	ldrb	r0, [r5, #VB_C6]
	add	r0, r0, r7
	usat	r0, #3, r0
	strb	r0, [r5, #VB_C6]
	bl	fn_0800af58		@ c6 from the byte
	pop	{r7, pc}

	.thumb_func
	.type	meas_irange, %function
meas_irange:
	push	{r7, lr}
	ldr	r3, =OWN_FUNC
	bl	meas_c8top
	mov	r12, r0			@ r12 = the top range
	ldrb	r0, [r5, #VB_C8]
	ldrb	r2, [r5, #VB_C6]
	ldrh	r1, [r5, #VB_PP3]
	cbz	r0, 1f
	cbnz	r2, 4f
	ldrb	r7, [r3, #MF_C8R + 2]
	cbz	r7, 4f
	cmp	r8, #I_NONE
	blo	5f
4:	ldrh	r7, [r5, #VB_FREQ + 1]	@ f / 256
	cmp	r7, #A3_FHI
	ite	lo
	movlo	r7, #A3_OV
	movhs	r7, #A3_OVH
	cmp	r1, r7
	bls	1f
5:	movs	r1, #3			@ overdriven (a part clipped in with the offset on): down to the lowest
	str	r1, [r3, #MF_C8R]	@   range, until Z is known
	b	.Lir_dn
1:	movw	r1, #PP_HI
	cmp	r8, r1
	bls	2f
	mvn	r1, #0			@ above the band: c6 - 1
	strb	r1, [r3, #MF_C8R + 2]
	cbnz	r2, .Lir_step
	cbz	r0, .Lir_out
	movs	r1, #3
.Lir_dn:
	subs	r0, r0, #1
	b	.Lir_step
2:	movs	r1, #0
	strb	r1, [r3, #MF_C8R + 2]
	cmp	r0, r12
	bhs	3f
	cmp	r2, #3
	blo	3f
	movw	r1, #RH_X
	cmp	r8, r1
	ite	hi
	mvnhi	r1, #3			@ x 1.25 would land above the band: c6 - 4, x 0.625
	mvnls	r1, #2			@ (c8 + 1, c6 - 3)
	bls	6f
	cmp	r2, #4
	blo	.Lir_out
6:	adds	r0, r0, #1
	b	.Lir_step
3:	movw	r1, #PP_LO
	cmp	r8, r1
	bhs	.Lir_out
	cmp	r2, #7
	bhs	.Lir_out
	movs	r1, #1
.Lir_step:
	bl	meas_c8step
.Lir_out:
	pop	{r7, pc}

@ ----------------------------------------------------------------------------
@ meas_hroom - the gain look-ahead of the step-up rule (owner 2026-12-02): r0 = maximum, r1 =
@   minimum of a channel's codes; eq when a gain step x 2 keeps them inside HR_M of the rails
@   about the ADC middle (2 x - 2048 above HR_M and below 4096 - HR_M), ne when it would clip. A signal centred on the middle with p-p below PP_LO always passes, so
@   ranging without a DC offset is as before; the meter 2026-12-02: after a bias change the V
@   midpoint ran from 0 to 2048 over ~6 s (tau ~1 s) and the gain went 2 <-> 3 <-> 4 for 2 s, each
@   step down by a clip at the bottom rail. Changes r0, r1, flags.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_hroom, %function
meas_hroom:
	lsls	r0, r0, #1
	sub	r0, r0, #2048
	cmp	r0, #(4096 - HR_M)	@ (an encodable constant)
	bge	.Lhr_clip
	lsls	r1, r1, #1
	sub	r1, r1, #2048
	cmp	r1, #HR_M
	ble	.Lhr_clip
	movs	r0, #0
	cmp	r0, #0			@ eq: room
	bx	lr
.Lhr_clip:
	movs	r0, #1
	cmp	r0, #0			@ ne: it would clip
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_lockset - OCAL_LOCK: r0 = the lock word (c5 | c6 << 8 | c8 << 16 |
@   1 << 24). Each code that differs from its byte is stored and its vendor setter called:
@   fn_0800b164 (c5 from 0x200011C5, src/app_02.s 221-224), fn_0800af58 (c6 from 0x200011C6,
@   src/app_01.s 1096-1099), fn_080093b8 (r0 = c8 after 0x200011C8 is stored, src/app_01.s
@   23-31). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_lockset, %function
meas_lockset:
	push	{r6, lr}
	mov	r6, r0
	uxtb	r0, r6
	ldrb	r1, [r5, #VB_C5]
	cmp	r0, r1
	beq	.Lls_c6
	strb	r0, [r5, #VB_C5]
	bl	fn_0800b164		@ V gain from the byte
.Lls_c6:
	ubfx	r0, r6, #8, #8
	ldrb	r1, [r5, #VB_C6]
	cmp	r0, r1
	beq	.Lls_c8
	strb	r0, [r5, #VB_C6]
	bl	fn_0800af58		@ I gain from the byte
.Lls_c8:
	ubfx	r0, r6, #16, #8
	ldrb	r1, [r5, #VB_C8]
	cmp	r0, r1
	beq	.Lls_out
	strb	r0, [r5, #VB_C8]
	bl	fn_080093b8		@ the range, r0 = c8
.Lls_out:
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_rhist - S1.6 revision 8, the p-p history of the ranging (OWN_FUNC MF_RHV / MF_RHI /
@   MF_RHT / MF_RHN): r0 = V p-p, r1 = I p-p of this acquisition as the ranging gets them (4095
@   for a saturated channel). A settled acquisition (no settle pending, or t_arm at or after the
@   deadline: the test of meas_acq .Lac_settle) raises the current bucket's maximum of both
@   channels and is counted; an unsettled one raises it only for a channel above PP_HI (so the
@   acquisition that steps a code down is always in the history) and is not counted. At the
@   RH_N-th counted acquisition with at least RH_T tick ms since the bucket's start the bucket
@   closes: previous = current, current = 0, count 0, start = now. The history maximum is the
@   larger of the two buckets, so it covers the last one to two buckets. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_rhist, %function
meas_rhist:
	ldr	r12, =OWN_FUNC
	ldr	r2, [r4, #MO_SETL]
	cbz	r2, .Lrh_set		@ no settle pending
	ldr	r2, [r4, #MO_TARM]
	ldr	r3, [r4, #MO_TSET]
	subs	r2, r2, r3
	bpl	.Lrh_set		@ started at or after the deadline
	movs	r3, #0			@ r3 = 0: unsettled, not counted, only a channel above PP_HI
	movw	r2, #PP_HI
	cmp	r0, r2
	it	ls
	movls	r0, #0
	cmp	r1, r2
	it	ls
	movls	r1, #0
	b	.Lrh_max
.Lrh_set:
	movs	r3, #1			@ r3 = 1: settled, counted
.Lrh_max:
	ldrh	r2, [r12, #MF_RHV]
	cmp	r0, r2
	it	hi
	strhhi	r0, [r12, #MF_RHV]	@ the current bucket's V maximum
	ldrh	r2, [r12, #MF_RHI]
	cmp	r1, r2
	it	hi
	strhhi	r1, [r12, #MF_RHI]	@ the current bucket's I maximum
	cbz	r3, .Lrh_out
	ldr	r2, [r12, #MF_RHN]
	adds	r2, r2, #1
	str	r2, [r12, #MF_RHN]
	cmp	r2, #RH_N
	blo	.Lrh_out
	ldr	r0, =MS_TICK
	ldr	r0, [r0]		@ r0 = now
	ldr	r1, [r12, #MF_RHT]
	subs	r1, r0, r1		@ tick ms since the bucket's start (unsigned)
	cmp	r1, #RH_T
	blo	.Lrh_out
	ldrh	r1, [r12, #MF_RHV]
	lsls	r1, r1, #16
	str	r1, [r12, #MF_RHV]	@ previous = current, current = 0
	ldrh	r1, [r12, #MF_RHI]
	lsls	r1, r1, #16
	str	r1, [r12, #MF_RHI]
	movs	r1, #0
	str	r1, [r12, #MF_RHN]
	str	r0, [r12, #MF_RHT]
.Lrh_out:
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_rhclear - the p-p history not known: both channels current 0 and previous 0xFFFF (above
@   RH_LIM, so no step up until a bucket of new acquisitions closed), count 0, start = now.
@   Called at every change meas_watch finds and at every acquisition under OCAL_LOCK. Changes
@   r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_rhclear, %function
meas_rhclear:
	ldr	r2, =OWN_FUNC
	movw	r0, #0
	movt	r0, #0xFFFF		@ previous 0xFFFF (not known), current 0
	str	r0, [r2, #MF_RHV]
	str	r0, [r2, #MF_RHI]
	movs	r0, #0
	str	r0, [r2, #MF_RHN]
	ldr	r1, =MS_TICK
	ldr	r1, [r1]
	str	r1, [r2, #MF_RHT]
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_rhscale - the p-p history after an own code change: r0 = the codes now, r1 = the codes
@   before (c5 | c6 << 8 | c8 << 16, meas_codes). The counts each channel gets scale with its
@   factor in K = R[c8] G[c6] / G[c5] (S1.3; the vendor tables 0x0802AEEC, 0x0802AEE4): V by
@   G[c5 now] / G[c5 before], I by (R[c8] G[c6]) now / before (a c6 step x 2 or / 2, the wrap c6
@   7 -> 0 with c8 + 1 x 10 / 128, the in-band range step x 10, a range step down / 10). Both
@   buckets of the channel are scaled (meas_rhmul; 0xFFFF, not known, stays). Changes r0..r3,
@   r12, s0, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_rhscale, %function
meas_rhscale:
	push	{r6, lr}
	ldr	r12, =d_0802aee4	@ gains 1, 2, 4 .. 128 (bytes)
	uxtb	r2, r0			@ c5 now
	uxtb	r3, r1			@ c5 before
	cmp	r2, r3
	beq	.Lrs_i
	ldrb	r2, [r12, r2]
	ldrb	r3, [r12, r3]
	vmov	s0, r2
	vmov	s1, r3
	vcvt.f32.u32	s0, s0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1	@ G[c5 now] / G[c5 before]
	ldr	r6, =OWN_FUNC + MF_RHV
	bl	meas_rhmul
.Lrs_i:
	bic	r2, r0, #0xFF		@ c6 and c8 now
	bic	r3, r1, #0xFF		@ c6 and c8 before
	cmp	r2, r3
	beq	.Lrs_out
	ldr	r6, =d_0802aeec		@ range resistors 100, 1k, 10k, 100k (words)
	ubfx	r2, r0, #8, #8
	ldrb	r2, [r12, r2]		@ G[c6 now]
	ubfx	r3, r0, #16, #8
	ldr	r3, [r6, r3, lsl #2]	@ R[c8 now]
	mul	r2, r2, r3
	vmov	s0, r2
	ubfx	r2, r1, #8, #8
	ldrb	r2, [r12, r2]		@ G[c6 before]
	ubfx	r3, r1, #16, #8
	ldr	r3, [r6, r3, lsl #2]	@ R[c8 before]
	mul	r2, r2, r3
	vmov	s1, r2
	vcvt.f32.u32	s0, s0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1	@ (R G6) now / before
	ldr	r6, =OWN_FUNC + MF_RHI
	bl	meas_rhmul
.Lrs_out:
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_rhmul - the two halfwords at r6 (current, previous bucket) times s0, each truncated and
@   at most 0xFFFE; a halfword 0xFFFF (not known) is kept. Called only by meas_rhscale. Changes
@   r2, r3, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_rhmul, %function
meas_rhmul:
	ldrh	r2, [r6, #0]
	movw	r3, #0xFFFF
	cmp	r2, r3
	beq	.Lrm_prev		@ not known: kept
	vmov	s1, r2
	vcvt.f32.u32	s1, s1
	vmul.f32	s1, s1, s0
	vcvt.u32.f32	s1, s1		@ toward zero, saturating
	vmov	r2, s1
	subs	r3, r3, #1		@ 0xFFFE
	cmp	r2, r3
	it	hi
	movhi	r2, r3
	strh	r2, [r6, #0]
.Lrm_prev:
	ldrh	r2, [r6, #2]
	movw	r3, #0xFFFF
	cmp	r2, r3
	beq	.Lrm_out
	vmov	s1, r2
	vcvt.f32.u32	s1, s1
	vmul.f32	s1, s1, s0
	vcvt.u32.f32	s1, s1
	vmov	r2, s1
	subs	r3, r3, #1
	cmp	r2, r3
	it	hi
	movhi	r2, r3
	strh	r2, [r6, #2]
.Lrm_out:
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_slot - the acquisition at r7 into slot MO_ST of MO_BUF, MO_ST + 1 (= r6); flags of cmp r6, #3. Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_slot, %function
meas_slot:
	push	{r3, lr}
	ldr	r6, [r4, #MO_ST]
	add	r1, r4, #MO_BUF
	add	r2, r6, r6, lsl #1
	add	r1, r1, r2, lsl #3
	mov	r0, r7
	movs	r2, #6
	bl	meas_copyw
	adds	r6, r6, #1
	str	r6, [r4, #MO_ST]
	cmp	r6, #3
	pop	{r3, pc}

@ ----------------------------------------------------------------------------
@ meas_kval - s0 = K = R[c8] G[c6] / G[c5] of the codes now (the tables of meas_win). Changes
@   r0, r1, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_kval, %function
meas_kval:
	ldrb	r0, [r5, #VB_C8]
	ldr	r1, =d_0802aeec		@ range resistors 100, 1k, 10k, 100k (words)
	ldr	r0, [r1, r0, lsl #2]
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	ldr	r1, =d_0802aee4		@ gains 1, 2, 4 .. 128 (bytes)
	ldrb	r0, [r5, #VB_C6]
	ldrb	r0, [r1, r0]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vmul.f32	s0, s0, s1
	ldrb	r0, [r5, #VB_C5]
	ldrb	r0, [r1, r0]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_ocal_acq - an acquisition whose codes did not change (meas_acq .Lac_same, or discarded by
@   the S1.6 band rule before the ranging), r0 = its saturation bits, r1 = 1 when the band rule
@   discards it, else 0: ocal_sat_note; while the settle trace records (ocal_trace_on), meas_dft
@   for this acquisition (also when the settle rule or the band rule discards it; the window is
@   not fed) and one trace entry with K of the codes (meas_kval) and the flags bit 0 the settle
@   rule discards it (MO_SETL set and t_arm before MO_TSET), bit 1 saturated, bit 2 the band
@   rule discards it. Changes r0..r3, r12, s0..s13.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_ocal_acq, %function
meas_ocal_acq:
	push	{r6, lr}
	orr	r6, r0, r1, lsl #2	@ r6 = saturation bits 0 / 1 | band-discarded << 2
	bl	ocal_sat_note		@ r0 = the saturation bits
	bl	ocal_trace_on
	cbz	r0, .Loa_out
	bl	meas_dft
	bl	meas_kval		@ s0 = K
	movs	r0, #0
	tst	r6, #3
	it	ne
	movne	r0, #2			@ saturated
	tst	r6, #4
	it	ne
	orrne	r0, r0, #4		@ discarded by the band rule
	ldr	r1, [r4, #MO_SETL]
	cbz	r1, .Loa_add
	ldr	r1, [r4, #MO_TARM]
	ldr	r2, [r4, #MO_TSET]
	subs	r1, r1, r2
	it	mi
	orrmi	r0, r0, #1		@ the settle rule discards it
.Loa_add:
	bl	ocal_trace_add
.Loa_out:
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_dft - S1.2 for both buffers: the bin k of own_fplan (1, 4, 16 for the FREQ key's 1 kHz,
@   10 kHz, 100 kHz as fn_08007e7c; 1 .. 32 for a custom frequency) of V (0x20005A38) and I
@   (0x20005B38) into MO_X (Vr, Vi, Ir, Ii),
@   their noise powers into MO_SIG and their code sums into MO_S1. Changes r0..r3, r12,
@   s0..s13.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_dft, %function
meas_dft:
	push	{r7, lr}
	ldr	r0, [r5, #VB_FREQ]
	bl	own_fplan
	mov	r7, r1			@ r7 = the bin k of the frequency plan
	ldr	r0, =MS_BUF_V
	mov	r1, r7
	bl	meas_bin
	vstr	s0, [r4, #MO_X]
	vstr	s1, [r4, #MO_X + 4]
	vstr	s2, [r4, #MO_SIG]
	str	r0, [r4, #MO_S1]
	ldr	r0, =MS_BUF_I
	mov	r1, r7
	bl	meas_bin
	vstr	s0, [r4, #MO_X + 8]
	vstr	s1, [r4, #MO_X + 12]
	vstr	s2, [r4, #MO_SIG + 4]
	str	r0, [r4, #MO_S1 + 4]
	pop	{r7, pc}

@ ----------------------------------------------------------------------------
@ meas_bin - one channel: r0 = 128 signed halfwords (the right-aligned 12-bit codes), r1 = k.
@   Pass 1: S1 = sum of the codes (integer, < 2^24) and the mean m = S1 / 128 (exact in float).
@   Pass 2: X = sum (x[n] - m) (cos(2 pi k n / 128) - j sin(2 pi k n / 128)), with
@     cos = c[j], sin = c[(j - 32) & 127], j = k n & 127 (table meas_cos); x - m is exact, so a
@     constant buffer gives X = 0 exactly; the mean does not change bin k >= 1 (orthogonal over
@     128 samples).
@   Pass 3: sigma^2 = sum e[n]^2 / 125, e = (x - m) - (Xr c[j] - Xi s[j]) / 64 (the residual
@     after the mean and the fitted bin-k sine; a sum of rounded squares, never negative).
@   Returns s0 = Xr, s1 = Xi, s2 = sigma^2, r0 = S1. Changes r1..r3, r12, s0..s13.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_bin, %function
meas_bin:
	push	{r4, r5, r6, lr}
	movs	r4, #0			@ r4 = S1
	movs	r3, #0			@ r3 = n
.Lbn_sum:
	ldrsh	r5, [r0, r3, lsl #1]
	adds	r4, r4, r5
	adds	r3, r3, #1
	cmp	r3, #128
	blo	.Lbn_sum
	ldr	r6, =meas_k
	vmov	s8, r4
	vcvt.f32.s32	s8, s8
	vldr	s9, [r6, #K_I128]
	vmul.f32	s8, s8, s9	@ s8 = m = S1 / 128
	vldr	s10, [r6, #K_I64]	@ s10 = 1 / 64
	ldr	r2, =meas_cos
	movs	r6, #0
	vmov	s4, r6			@ s4 = Xr
	vmov	s5, r6			@ s5 = sum (x - m) sin = -Xi
	movs	r3, #0			@ r3 = j
	mov	r12, #0			@ r12 = n
.Lbn_bin:
	ldrsh	r5, [r0, r12, lsl #1]
	vmov	s6, r5
	vcvt.f32.s32	s6, s6
	vsub.f32	s6, s6, s8	@ x - m
	add	r6, r2, r3, lsl #2
	vldr	s7, [r6]		@ cos
	vmla.f32	s4, s6, s7
	sub	r6, r3, #32
	and	r6, r6, #127
	add	r6, r2, r6, lsl #2
	vldr	s7, [r6]		@ sin
	vmla.f32	s5, s6, s7
	add	r3, r3, r1
	and	r3, r3, #127
	add	r12, r12, #1
	cmp	r12, #128
	blo	.Lbn_bin
	movs	r6, #0
	vmov	s11, r6			@ s11 = sum e^2
	movs	r3, #0
	mov	r12, #0
.Lbn_res:
	ldrsh	r5, [r0, r12, lsl #1]
	vmov	s6, r5
	vcvt.f32.s32	s6, s6
	vsub.f32	s6, s6, s8	@ x - m
	add	r6, r2, r3, lsl #2
	vldr	s7, [r6]		@ cos
	sub	r6, r3, #32
	and	r6, r6, #127
	add	r6, r2, r6, lsl #2
	vldr	s12, [r6]		@ sin
	vmul.f32	s13, s4, s7
	vmla.f32	s13, s5, s12	@ Xr cos - Xi sin (Xi = -s5)
	vmul.f32	s13, s13, s10	@ / 64: the fitted sine
	vsub.f32	s6, s6, s13	@ e
	vmla.f32	s11, s6, s6
	add	r3, r3, r1
	and	r3, r3, #127
	add	r12, r12, #1
	cmp	r12, #128
	blo	.Lbn_res
	ldr	r6, =meas_k
	vldr	s12, [r6, #K_125]
	vdiv.f32	s2, s11, s12	@ sigma^2 = sum e^2 / 125 (128 - 3 fitted values)
	vmov.f32	s0, s4
	vneg.f32	s1, s5
	mov	r0, r4
	pop	{r4, r5, r6, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ meas_win - S1.3 for the acquisition in MO_X.
@   K = R[c8] G[c6] / G[c5] (tables 0x0802AEEC, 0x0802AEE4, as measure_33.s .L0800a28e).
@   Class: resolved when |X|^2 >= 64 T^2 max(sigma^2, 1/12) on both channels, T = 12 to enter
@   and 8 to stay (window class resolved), and Zm is defined.
@   Zm = K V conj(I) / |I|^2 when |I|^2 > 0 and the result is finite, else 0 and not defined;
@   0x20005090 = |Zm| and 0x20005094 = its angle in degrees (only when defined).
@   An empty window takes the acquisition's class. In a window that is not empty only a decisive
@   acquisition of the other class counts (S1.3 revision 9): in a noise-limited window one with
@   S/N at least 24 on both channels and Zm defined, in a resolved window one with S/N below 4 on
@   a channel or Zm not defined (twice / half the thresholds 12 / 8); it is not used, and the
@   third in a row is a part change (class set, window reset, a cut of the hunting test:
@   meas_cut). Every other acquisition is used in the window's class, also one between the
@   thresholds (a channel whose single-acquisition S/N lies around 8..12, the meter's open at
@   100 kHz 0.3 V, 2026-11-23: S/N 6.2..9.4, no longer cuts every window by class changes).
@   Then by phase: 0 the acquisition is held in the next start slot (the third completes the
@   start, meas_start); 1 the start test (meas_test); 2 added (noise-limited) or the outlier
@   rule (meas_outlier). Changes r0..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_win, %function
meas_win:
	push	{r6, r7, r8, r9, r10, lr}
	ldr	r8, =meas_k
	bl	meas_kval
	vmov.f32	s16, s0		@ s16 = K
	vstr	s16, [r4, #MO_K]
	@ class of this acquisition
	ldr	r0, [r4, #MO_CLS]
	vldr	s2, [r8, #K_T12]	@ 64 * 12^2
	cbz	r0, .Lwn_thr
	vldr	s2, [r8, #K_T8]		@ 64 * 8^2: stay resolved
.Lwn_thr:
	vldr	s3, [r8, #K_Q12]	@ 1/12
	movs	r6, #1			@ r6 = 1 while resolved
	add	r7, r4, #MO_X
	vldr	s4, [r4, #MO_SIG]
	vldr	s5, [r7, #0]
	vldr	s6, [r7, #4]
	bl	meas_snr		@ V
	vldr	s4, [r4, #MO_SIG + 4]
	vldr	s5, [r7, #8]
	vldr	s6, [r7, #12]
	bl	meas_snr		@ I
	@ the decisive test of S1.3 revision 9: r10 = 1 when both channels reach S/N 24 (in a
	@ noise-limited window) or 4 (in a resolved one)
	mov	r9, r6			@ r9 = the class at the window's threshold
	ldr	r0, [r4, #MO_CLS]
	vldr	s2, [r8, #K_T24]	@ 64 * 24^2: decisively resolved
	cbz	r0, .Lwn_dthr
	vldr	s2, [r8, #K_T4]		@ 64 * 4^2: not decisively noise-limited
.Lwn_dthr:
	movs	r6, #1
	vldr	s4, [r4, #MO_SIG]
	vldr	s5, [r7, #0]
	vldr	s6, [r7, #4]
	bl	meas_snr		@ V
	vldr	s4, [r4, #MO_SIG + 4]
	vldr	s5, [r7, #8]
	vldr	s6, [r7, #12]
	bl	meas_snr		@ I
	mov	r10, r6			@ r10 = 1: both at the decisive threshold
	mov	r6, r9
	@ Zm
	vldr	s0, [r7, #0]		@ Vr
	vldr	s1, [r7, #4]		@ Vi
	vldr	s2, [r7, #8]		@ Ir
	vldr	s3, [r7, #12]		@ Ii
	movs	r0, #0
	vmov	s5, r0
	vmov	s6, r0			@ Zm = 0 until it is defined
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3	@ |I|^2
	vcmp.f32	s4, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lwn_nozm
	vmul.f32	s5, s0, s2
	vmla.f32	s5, s1, s3	@ Re V conj(I) = Vr Ir + Vi Ii
	vmul.f32	s6, s1, s2
	vmls.f32	s6, s0, s3	@ Im V conj(I) = Vi Ir - Vr Ii
	vdiv.f32	s5, s5, s4
	vdiv.f32	s6, s6, s4
	vmul.f32	s5, s5, s16	@ Zr
	vmul.f32	s6, s6, s16	@ Zi
	vmov	r0, s5
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lwn_inf
	vmov	r0, s6
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lwn_inf
	vstr	s5, [r7, #16]
	vstr	s6, [r7, #20]
	ldr	r1, =V_RES
	vmul.f32	s7, s5, s5
	vmla.f32	s7, s6, s6
	vsqrt.f32	s7, s7
	vstr	s7, [r1, #VR_ZRAW]	@ 0x20005090 = |Zm|
	movs	r0, #0
	vmov	s0, r0			@ angle 0 for Zm = 0
	vcmp.f32	s7, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lwn_th
	vmov.f32	s0, s6
	vmov.f32	s1, s5
	bl	meas_deg
.Lwn_th:
	ldr	r1, =V_RES
	vstr	s0, [r1, #VR_THRAW]	@ 0x20005094 = angle of Zm
	movs	r0, #1			@ r0 = 1: Zm defined
	b	.Lwn_fl
.Lwn_inf:
	movs	r0, #0
	vmov	s5, r0
	vmov	s6, r0
.Lwn_nozm:
	vstr	s5, [r7, #16]
	vstr	s6, [r7, #20]
	movs	r0, #0
.Lwn_fl:
	and	r6, r6, r0		@ resolved needs Zm
	and	r10, r10, r0		@ so does decisively resolved
	ldr	r1, [r4, #MO_FL]
	bic	r1, r1, #3
	orr	r1, r1, r0
	orr	r1, r1, r6, lsl #1
	str	r1, [r4, #MO_FL]	@ bits 0 / 1 of this acquisition, the anchor bit kept
	@ class of the window
	ldr	r0, [r4, #MO_N]
	ldr	r1, [r4, #MO_ST]
	orrs	r0, r0, r1
	ldr	r1, [r4, #MO_PH]
	orrs	r0, r0, r1
	bne	.Lwn_cls
	str	r6, [r4, #MO_CLS]	@ an empty window takes this class
	b	.Lwn_phase
.Lwn_cls:
	ldr	r0, [r4, #MO_CLS]
	cmp	r0, r10			@ class 0 and r10 0, or class 1 and r10 1: not decisive
	beq	.Lwn_same		@ used in the window's class
	ldr	r0, [r4, #MO_CLSN]
	adds	r0, r0, #1
	str	r0, [r4, #MO_CLSN]
	cmp	r0, #3
	blo	.Lwn_ret		@ decisively the other class: not used
	str	r10, [r4, #MO_CLS]	@ held 3 times: a part change, the other class
	bl	meas_reset
	bl	meas_cut		@ a window cut before its close (S1.8)
	bl	meas_avghold
	b	.Lwn_ret
.Lwn_same:
	movs	r0, #0
	str	r0, [r4, #MO_CLSN]
.Lwn_phase:
	ldr	r0, [r4, #MO_PH]
	cmp	r0, #1
	beq	.Lwn_test
	bhi	.Lwn_steady
	bl	meas_slot		@ phase 0: hold it
	blo	.Lwn_ret
	bl	meas_start
	b	.Lwn_ret
.Lwn_test:
	mov	r0, r7
	bl	meas_test
	b	.Lwn_ret
.Lwn_steady:
	ldr	r0, [r4, #MO_CLS]
	cbnz	r0, .Lwn_res
	mov	r0, r7
	bl	meas_add		@ noise-limited: every one counts
	b	.Lwn_ret
.Lwn_res:
	bl	meas_outlier
.Lwn_ret:
	pop	{r6, r7, r8, r9, r10, pc}

@ ----------------------------------------------------------------------------
@ meas_cut - a window cut before its close (S1.8 hunting test; revision 9 adds the window
@   rules): MO_FL bit 7 (hunting: in-band acquisitions no longer clear 0x2000120C) when bit 6
@   (one cut since the last close) is already set, else bit 6; bit 5 cleared (a range step
@   right after it is no second cut of the same window). Called by meas_acq for an own range
@   step after a used acquisition, and after the meas_reset of each window rule: the part
@   change by class (meas_win), three start-test drops in a row (meas_test), the part change by
@   outliers (meas_outlier). So windows that keep restarting without a close give the
@   no-reading set 2 s after the second cut, whatever cuts them. Changes r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_cut, %function
meas_cut:
	ldr	r1, [r4, #MO_FL]
	tst	r1, #FL_CUT
	ite	ne
	orrne	r1, r1, #FL_HUNT	@ the second cut: hunting
	orreq	r1, r1, #FL_CUT		@ the first
	bic	r1, r1, #FL_USED
	str	r1, [r4, #MO_FL]
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_snr - one channel of the class test: s2 = 64 T^2, s3 = 1/12, s4 = sigma^2, s5 / s6 =
@   Xr / Xi. Clears r6 when |X|^2 < 64 T^2 max(sigma^2, 1/12) (S/N below T). Changes s4, s7.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_snr, %function
meas_snr:
	vcmpe.f32	s4, s3
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s4, s3		@ the 1-count quantiser floor
	vmul.f32	s4, s4, s2
	vmul.f32	s7, s5, s5
	vmla.f32	s7, s6, s6
	vcmpe.f32	s7, s4
	vmrs	APSR_nzcv, fpscr
	it	lt
	movlt	r6, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_start - the three start slots MO_BUF are complete (S1.3 "Start of a window"): the
@   reference channel is the one with the larger sum |X| over them (V on a tie). Resolved
@   class: Zref = their component-wise median, phase 1, each slot through the start test.
@   Noise-limited class: phase 2, all three added. MO_ST = 0 first (in phase 2 it counts held
@   outliers). Changes r0..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_start, %function
meas_start:
	push	{r6, r7, r8, lr}
	add	r6, r4, #MO_BUF
	movs	r0, #0
	vmov	s16, r0			@ s16 = sum |XV|
	vmov	s17, r0			@ s17 = sum |XI|
	mov	r7, r6
	movs	r8, #3
.Lst_ref:
	vldr	s0, [r7, #0]
	vldr	s1, [r7, #4]
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s2, s2
	vadd.f32	s16, s16, s2
	vldr	s0, [r7, #8]
	vldr	s1, [r7, #12]
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s2, s2
	vadd.f32	s17, s17, s2
	adds	r7, r7, #SLOT
	subs	r8, r8, #1
	bne	.Lst_ref
	vcmpe.f32	s16, s17
	vmrs	APSR_nzcv, fpscr
	ite	ge
	movge	r0, #0			@ V
	movlt	r0, #8			@ I
	str	r0, [r4, #MO_REF]
	movs	r0, #0
	str	r0, [r4, #MO_ST]
	movs	r7, #0			@ r7 = slot index
	ldr	r0, [r4, #MO_CLS]
	cbz	r0, .Lst_noise
	mov	r0, r6
	bl	meas_median
	vstr	s0, [r4, #MO_ZREF]
	vstr	s1, [r4, #MO_ZREF + 4]
	movs	r0, #1
	str	r0, [r4, #MO_PH]
.Lst_test:
	add	r0, r7, r7, lsl #1
	add	r0, r6, r0, lsl #3
	bl	meas_test
	cbnz	r0, .Lst_ret		@ the start was reset
	adds	r7, r7, #1
	cmp	r7, #3
	blo	.Lst_test
	b	.Lst_ret
.Lst_noise:
	movs	r0, #2
	str	r0, [r4, #MO_PH]
.Lst_add:
	add	r0, r7, r7, lsl #1
	add	r0, r6, r0, lsl #3
	bl	meas_add
	cbnz	r0, .Lst_ret		@ the window closed
	adds	r7, r7, #1
	cmp	r7, #3
	blo	.Lst_add
.Lst_ret:
	pop	{r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ meas_test - the start test of the resolved class for the slot r0: it passes when |Zm| is at
@   least 1.1e8 (the vendor's open exemption) or |Zm - Zref| <= 0.5 |Zref| (the 50 % rule of
@   fn_08008ea8, complex); a pass is added (the start ends at 3 accepted: phase 2), a drop
@   counts, and the third drop in a row resets the window (a new start, Zref and reference; a
@   cut of the hunting test, meas_cut). Returns r0 = 1 when the window was reset or closed (the caller stops), else 0.
@   Changes r1..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_test, %function
meas_test:
	push	{r6, lr}
	mov	r6, r0
	bl	meas_exempt
	cbnz	r0, .Lts_pass
	mov	r0, r6
	add	r1, r4, #MO_ZREF
	bl	meas_dist2		@ s0 = |Zm - Zref|^2
	vldr	s2, [r4, #MO_ZREF]
	vldr	s3, [r4, #MO_ZREF + 4]
	vmul.f32	s1, s2, s2
	vmla.f32	s1, s3, s3
	vmov.f32	s2, #0.25
	vmul.f32	s1, s1, s2	@ (0.5 |Zref|)^2
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bls	.Lts_pass
	bl	meas_rej_inc
	ldr	r0, [r4, #MO_DROP]
	adds	r0, r0, #1
	str	r0, [r4, #MO_DROP]
	cmp	r0, #3
	blo	.Lts_open
	bl	meas_reset		@ 3 drops in a row: the start begins again
	bl	meas_cut		@ a window cut before its close (S1.8)
	movs	r0, #1
	pop	{r6, pc}
.Lts_pass:
	movs	r0, #0
	str	r0, [r4, #MO_DROP]
	ldr	r1, =MS_REJ
	strb	r0, [r1]
	mov	r0, r6
	bl	meas_add
	cbnz	r0, .Lts_stop
	ldr	r0, [r4, #MO_N]
	cmp	r0, #3
	blo	.Lts_open
	movs	r0, #2
	str	r0, [r4, #MO_PH]	@ 3 accepted: the start is over
.Lts_open:
	movs	r0, #0
	pop	{r6, pc}
.Lts_stop:
	movs	r0, #1
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_outlier - phase 2 of the resolved class for MO_X (S1.3 "Resolved acquisitions"): with
@   L^2 = max(25 s^2, 1e-4 |mu|^2), an acquisition with |Zm| >= 1.1e8 or |Zm - mu|^2 <= L^2 is
@   added (PREC with 5 or more values in the ring PR_Z: the Hampel test instead, |Zm - med|^2 <=
@   L^2 with L of prec_hampel, v1.02.13); else it is an outlier, held in slot MO_ST. The third held outlier: when all three lie
@   within L of their component-wise median it is a part change (window reset and a cut of the
@   hunting test, meas_cut; the three are the new start: meas_start); else the oldest is dropped (slots 1, 2 move to 0, 1).
@   Changes r0..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_outlier, %function
meas_outlier:
	push	{r6, r7, r8, lr}
	add	r7, r4, #MO_X
	mov	r0, r7
	bl	meas_exempt
	cmp	r0, #0
	bne	.Lou_in
	ldr	r0, [r5, #VB_SPEED]	@ PREC with 5 or more in the ring: the Hampel test (v1.02.13)
	cmp	r0, #SPEED_PREC
	bne	.Lou_old
	ldr	r0, =OWN_PREC + PR_Z
	ldr	r1, [r0, #RG_CNT]
	cmp	r1, #5
	blo	.Lou_old
	add	r2, r7, #16
	bl	prec_hampel		@ s0 = |Zm - med|^2, s1 = its limit^2
	vmov.f32	s16, s1		@ s16 = L^2
	b	.Lou_cmp
.Lou_old:
	bl	meas_lim2
	vmov.f32	s16, s0		@ s16 = L^2
	mov	r0, r7
	add	r1, r4, #MO_MU
	bl	meas_dist2
.Lou_cmp:
	vcmpe.f32	s0, s16
	vmrs	APSR_nzcv, fpscr
	bls	.Lou_in
	bl	meas_xflip		@ r0 = 1: only a near-zero X moved (owner 2026-12-02)
	cmp	r0, #0
	bne	.Lou_in
	bl	meas_rej_inc		@ an outlier: not in the sums
	bl	meas_slot
	blo	.Lou_ret
	add	r0, r4, #MO_BUF
	bl	meas_median
	sub	sp, sp, #8
	vstr	s0, [sp]
	vstr	s1, [sp, #4]		@ their median
	movs	r6, #0
.Lou_chk:
	add	r0, r6, r6, lsl #1
	add	r0, r4, r0, lsl #3
	add	r0, r0, #MO_BUF
	mov	r1, sp
	bl	meas_dist2
	vcmpe.f32	s0, s16
	vmrs	APSR_nzcv, fpscr
	bhi	.Lou_keep		@ not all within L: no part change
	adds	r6, r6, #1
	cmp	r6, #3
	blo	.Lou_chk
	add	sp, sp, #8
	bl	meas_reset		@ a part change: the three start the new window
	bl	meas_cut		@ a window cut before its close (S1.8)
	bl	meas_avghold
	movs	r0, #3
	str	r0, [r4, #MO_ST]
	bl	meas_start
	b	.Lou_ret
.Lou_keep:
	add	sp, sp, #8
	add	r0, r4, #MO_BUF + SLOT
	add	r1, r4, #MO_BUF
	movs	r2, #12
	bl	meas_copyw		@ the oldest dropped
	movs	r0, #2
	str	r0, [r4, #MO_ST]
	b	.Lou_ret
.Lou_in:
	movs	r0, #0
	str	r0, [r4, #MO_ST]
	ldr	r1, =MS_REJ
	strb	r0, [r1]
	mov	r0, r7
	bl	meas_add
.Lou_ret:
	pop	{r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ meas_xflip - the outlier test for a near-zero reactance (owner 2026-12-02: AVG, which keeps one
@   window running, restarted on an electrolytic at 100 kHz, whose X of a few mohm beside its ESR
@   flips sign with the noise and leaves the 1 % limit L of |mu|): r7 = the acquisition's slot,
@   s16 = L^2. r0 = 1 (not an outlier: added) when |Im mu| <= |Re mu| / 8, |Im Zm| <= |Re mu| / 4
@   and (Re Zm - Re mu)^2 <= L^2: the resistance unchanged, only a reactance small beside it moved;
@   a part change moves Re or brings a large X and stays an outlier. Else r0 = 0. Changes r0,
@   s0..s5.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_xflip, %function
meas_xflip:
	vldr	s0, [r4, #MO_MU]	@ Re mu
	vldr	s1, [r4, #MO_MU + 4]	@ Im mu
	vldr	s2, [r7, #16]		@ Re Zm
	vldr	s3, [r7, #20]		@ Im Zm
	vabs.f32	s4, s0
	vmov.f32	s5, #0.125
	vmul.f32	s4, s4, s5	@ s4 = |Re mu| / 8
	vabs.f32	s1, s1
	movs	r0, #0
	vcmpe.f32	s1, s4
	vmrs	APSR_nzcv, fpscr
	bgt	.Lxf_ret		@ (also NaN: unordered)
	vabs.f32	s3, s3
	vadd.f32	s4, s4, s4	@ |Re mu| / 4
	vcmpe.f32	s3, s4
	vmrs	APSR_nzcv, fpscr
	bgt	.Lxf_ret
	vsub.f32	s2, s2, s0
	vmul.f32	s2, s2, s2
	vcmpe.f32	s2, s16
	vmrs	APSR_nzcv, fpscr
	it	ls
	movls	r0, #1
.Lxf_ret:
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_add - adds the slot r0 to the window (S1.3): u = conj(X_ref) / |X_ref| of the reference
@   channel (1 when |X_ref| = 0), V' = V u and I' = I u, each x its noise weight (meas_weight, v1.02.19),
@   into the four Kahan sums; in the resolved
@   class Zm into the running mean and spread (Welford, complex distance); N + 1 (also to
@   0x200011F4); the window's start tick: the tick of its first addition, or, for a window that
@   follows a close directly (MO_FL anchor bit), the tick of that close (so the publish's display
@   update, about 0.12 s of main-loop time in the emulator, does not lengthen the period); at
@   N >= 3 and T_win (1000 ms for speed 0, calibration only, else 250 ms: FAST and PREC, the
@   manual's 1 / 4 readings per second) since the start tick: meas_publish. Resolved class: Zm
@   also into the Hampel ring (prec_push). At N = 8192 (only PREC's running sums get there) N,
@   MO_M2, the sums and their Kahan terms halve (v1.02.13).
@   Returns r0 = 1 when the window closed (published and reset), else 0.
@   Changes r1..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_add, %function
meas_add:
	push	{r6, lr}
	mov	r6, r0
	ldr	r1, [r4, #MO_REF]
	add	r1, r6, r1
	vldr	s0, [r1]		@ reference re
	vldr	s1, [r1, #4]		@ reference im
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s2, s2
	vcmp.f32	s2, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lad_u
	vmov.f32	s0, #1.0	@ u = 1
	movs	r0, #0
	vmov	s1, r0
	b	.Lad_rot
.Lad_u:
	vdiv.f32	s0, s0, s2	@ ur = re / |X_ref|
	vdiv.f32	s1, s1, s2
	vneg.f32	s1, s1		@ ui = -im / |X_ref|
.Lad_rot:
	vldr	s2, [r6, #0]		@ Vr
	vldr	s3, [r6, #4]		@ Vi
	vmul.f32	s4, s2, s0
	vmls.f32	s4, s3, s1	@ V'r = Vr ur - Vi ui
	vmul.f32	s5, s2, s1
	vmla.f32	s5, s3, s0	@ V'i = Vr ui + Vi ur
	vldr	s2, [r6, #8]		@ Ir
	vldr	s3, [r6, #12]		@ Ii
	vmul.f32	s6, s2, s0
	vmls.f32	s6, s3, s1	@ I'r
	vmul.f32	s7, s2, s1
	vmla.f32	s7, s3, s0	@ I'i
	bl	meas_weight		@ s4..s7 x w (v1.02.19)
	sub	sp, sp, #16
	vstmia	sp, {s4-s7}
	add	r0, r4, #MO_SUM
	mov	r1, sp
	movs	r2, #4
.Lad_kahan:
	vldr	s8, [r1]		@ v
	vldr	s9, [r0]		@ sum
	vldr	s10, [r0, #MO_KAH - MO_SUM]	@ c
	vsub.f32	s11, s8, s10	@ y = v - c
	vadd.f32	s12, s9, s11	@ t = sum + y
	vsub.f32	s13, s12, s9
	vsub.f32	s10, s13, s11	@ c = (t - sum) - y
	vstr	s12, [r0]
	vstr	s10, [r0, #MO_KAH - MO_SUM]
	adds	r0, r0, #4
	adds	r1, r1, #4
	subs	r2, r2, #1
	bne	.Lad_kahan
	add	sp, sp, #16
	ldr	r0, =OWN_ENG + EN_WS	@ the window's own sums too (v1.02.46, PREC's window means)
	vldmia	r0, {s0-s3}
	vadd.f32	s0, s0, s4
	vadd.f32	s1, s1, s5
	vadd.f32	s2, s2, s6
	vadd.f32	s3, s3, s7
	vstmia	r0, {s0-s3}
	ldr	r0, [r4, #MO_N]
	adds	r0, r0, #1
	str	r0, [r4, #MO_N]
	str	r0, [r5, #VB_RING]	@ 0x200011F4 = N
	ldr	r1, [r4, #MO_CLS]
	cbz	r1, .Lad_time
	vmov	s0, r0
	vcvt.f32.u32	s0, s0		@ n
	vldr	s1, [r6, #16]
	vldr	s2, [r6, #20]
	vldr	s3, [r4, #MO_MU]
	vldr	s4, [r4, #MO_MU + 4]
	vsub.f32	s5, s1, s3	@ d = z - mu
	vsub.f32	s6, s2, s4
	vdiv.f32	s7, s5, s0
	vdiv.f32	s8, s6, s0
	vadd.f32	s3, s3, s7	@ mu + d / n
	vadd.f32	s4, s4, s8
	vstr	s3, [r4, #MO_MU]
	vstr	s4, [r4, #MO_MU + 4]
	vsub.f32	s7, s1, s3	@ d2 = z - new mu
	vsub.f32	s8, s2, s4
	vldr	s9, [r4, #MO_M2]
	vmla.f32	s9, s5, s7
	vmla.f32	s9, s6, s8	@ M2 + Re(d conj(d2))
	vstr	s9, [r4, #MO_M2]
	ldr	r0, =OWN_PREC + PR_Z	@ Zm into the Hampel ring (prec_hampel)
	add	r1, r6, #16
	bl	prec_push
	ldr	r0, [r4, #MO_N]
.Lad_time:
	cmp	r0, #8192		@ PREC (v1.02.13; 1024 until 1.02.14, v1.02.15: 8192 acquisitions,
	blo	.Lad_t			@ about 140 a second = 30..60 s): the spread and the sums with
	lsrs	r0, r0, #1		@ their Kahan terms halve with N, so the average follows a slow
	@ drift and its weights stay bounded
	str	r0, [r4, #MO_N]
	add	r1, r4, #MO_M2		@ MO_M2, MO_SUM, MO_KAH: 9 words in a row
	movs	r2, #9
	vmov.f32	s1, #0.5
.Lad_half:
	vldr	s0, [r1]
	vmul.f32	s0, s0, s1
	vstmia	r1!, {s0}
	subs	r2, r2, #1
	bne	.Lad_half
	ldr	r1, =OWN_PREC
	vldr	s0, [r1, #PR_WS]
	vmul.f32	s0, s0, s1
	vstr	s0, [r1, #PR_WS]	@ the weight sum halves with them (ocal_raw)
.Lad_t:
	ldr	r1, =MS_TICK
	ldr	r1, [r1]
	cmp	r0, #1
	bne	.Lad_close
	ldr	r2, [r4, #MO_FL]
	tst	r2, #FL_ANCHOR
	bne	.Lad_anchor		@ follows a close: timed from that close
	str	r1, [r4, #MO_TFIRST]	@ the first one
	b	.Lad_close
.Lad_anchor:
	bic	r2, r2, #FL_ANCHOR
	str	r2, [r4, #MO_FL]
.Lad_close:
	cmp	r0, #3
	blo	.Lad_open
	ldr	r2, [r4, #MO_TFIRST]
	subs	r1, r1, r2		@ time since the first one
	bl	meas_twin		@ r3 = T_win (r0 = N and r1 kept)
	cmp	r1, r3
	blo	.Lad_open
	bl	meas_publish
	movs	r0, #1
	pop	{r6, pc}
.Lad_open:
	movs	r0, #0
	pop	{r6, pc}

@ meas_weight - for meas_add (s4..s7 = V'r, V'i, I'r, I'i of the slot): the noise weight (v1.02.19, C3,
@   owner 2026-12-14): s4..s7 x w, w = 1 / (sV / PV + sI / PI), sV / sI the noise power of the acquisition
@   processed (MO_SIG, at least 1/12 count^2: the quantization floor), PV / PI = |V'|^2 / |I'|^2 of the
@   window's first addition (taken when MO_N = 0; OWN_PREC PR_PV / PR_PI): w is the inverse relative
@   variance of Zm with the window's fixed scale, so it depends on the noise only, never on the
@   acquisition's own (noisy) amplitude: no bias; Zbar = K sum w V' / sum w I'. A power of 0 leaves its
@   term out; w not finite or not above 0: 1. (A held start or outlier slot gets the noise of the
@   acquisition that adds it.) PR_WS = the sum of w over the window (w alone when MO_N = 0), for
@   ocal_raw's amplitudes (idea 2, lyrc802 2026: zombu4's OCAL_RAW A in counts). Changes r0, r1, s8..s14.
	.thumb_func
	.type	meas_weight, %function
meas_weight:
	ldr	r1, =OWN_PREC
	ldr	r0, [r4, #MO_N]
	cbnz	r0, .Lwt_w
	vmul.f32	s8, s4, s4
	vmla.f32	s8, s5, s5
	vmul.f32	s9, s6, s6
	vmla.f32	s9, s7, s7
	vstr	s8, [r1, #PR_PV]
	vstr	s9, [r1, #PR_PI]
.Lwt_w:
	ldr	r0, =0x3DAAAAAB		@ 1/12
	vmov	s12, r0
	movs	r0, #0
	vmov	s13, r0			@ s13 = the relative variance
	vldr	s10, [r4, #MO_SIG]
	vldr	s8, [r1, #PR_PV]
	vcmpe.f32	s10, s12
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s10, s12
	vcmpe.f32	s8, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lwt_i
	vdiv.f32	s14, s10, s8
	vadd.f32	s13, s13, s14
.Lwt_i:
	vldr	s11, [r4, #MO_SIG + 4]
	vldr	s9, [r1, #PR_PI]
	vcmpe.f32	s11, s12
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s11, s12
	vcmpe.f32	s9, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lwt_div
	vdiv.f32	s14, s11, s9
	vadd.f32	s13, s13, s14
.Lwt_div:
	vmov.f32	s14, #1.0
	vcmpe.f32	s13, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lwt_one		@ no term: w = 1
	vdiv.f32	s14, s14, s13	@ w
	vmov	r0, s14
	and	r0, r0, #0x7F800000
	cmp	r0, #0x7F800000
	bne	.Lwt_mul
	vmov.f32	s14, #1.0	@ not finite: 1
	b	.Lwt_mul
.Lwt_one:
.Lwt_mul:
	vmov.f32	s8, s14		@ the window's first: the sum starts at w
	ldr	r0, [r4, #MO_N]
	cbz	r0, .Lwt_ws
	vldr	s9, [r1, #PR_WS]
	vadd.f32	s8, s9, s14
.Lwt_ws:
	vstr	s8, [r1, #PR_WS]
	vmul.f32	s4, s4, s14
	vmul.f32	s5, s5, s14
	vmul.f32	s6, s6, s14
	vmul.f32	s7, s7, s14
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_cal - for meas_publish (r5 = V_BLOCK; s16..s18 = Re, Im, |Zbar|; s19..s21 = theta, cos,
@   sin of Zbar): the compensation by the calibration entry of frequency r0 and the level
@   (fn_080090a4) -> s19..s22 = theta, cos, sin, |Z|c and r0 = 0, or r0 = 2 for the overload set.
@   Screens 1 and 2: meas_comp (S4.1 / S4.2); where it cannot be used and on screen 3 the
@   magnitude chain (see meas_publish). Changes r0..r3, r6, r12, s0..s15, s22..s31.
@ ----------------------------------------------------------------------------
.ifdef NEWENG
	.global	meas_cal
	.global	meas_compl
	.global	own_dac_null
.endif
	.thumb_func
	.type	meas_cal, %function
meas_cal:
	push	{r7, lr}
	ldr	r1, [r5, #VB_LEVEL]
	vmov	s0, r1
	bl	fn_080090a4		@ r0 = table entry of this frequency and level
	mov	r7, r0
	ldr	r0, [r5, #VB_SCREEN]
	cmp	r0, #3
	beq	.Lmc_s1			@ screen 3: never compensated (S4.1): the store format of V1.1
	bl	meas_comp		@ S4.1 / S4.2 (K): r0 = 1 done, 2 overload, 0 stage 1
	cmp	r0, #1
	beq	.Lmc_ok			@ s19..s22 from the compensated Zdut
	cmp	r0, #2
	beq	.Lmc_ret		@ the guard of S4.1 or a non-finite Zdut: the overload set
.Lmc_s1:
	vmov.f32	s22, s18	@ s22 = |Z|c
	ldr	r0, [r5, #VB_SCREEN]
	cmp	r0, #3
	bne	.Lmc_short
	ldr	r6, =V_RES
	ldr	r1, [r6, #VR_CALT]
	cbz	r1, .Lmc_ok		@ screen 3, type 0: the raw value for the store
.Lmc_short:
	vldr	s0, [r7]
	vsub.f32	s22, s22, s0	@ minus the short entry
	cmp	r0, #3
	beq	.Lmc_ok			@ screen 3: no interpolation
	bl	ocal_gain_on		@ the gain applied: no decade interpolation (2.1)
	cbnz	r0, .Lmc_polar
	vmov.f32	s0, s22
	mov	r0, r7
	bl	meas_interp
	vmov.f32	s22, s0
.Lmc_polar:
	bl	meas_polar		@ screens 1 and 2: |Z|c >= 0 (revision 10 item 5)
.Lmc_ok:
	movs	r0, #0
.Lmc_ret:
	pop	{r7, pc}

@ ----------------------------------------------------------------------------
@ meas_twin - r3 = T_win in tick ms by the speed word 0x20001150: 1000 for speed 0, 250 for
@   FAST and PREC (speed 1, was MEDIUM 500 ms). Called by meas_add (the window close) and
@   meas_acq (zombu4's revision 18a B4: the overload records under OCAL_LOCK). Changes r2, r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_twin, %function
meas_twin:
	ldr	r2, [r5, #VB_SPEED]	@ speed 0 / 1 / 2
	movw	r3, #1000		@ speed 0: 1 s
	cbz	r2, .Ltw_out
	movs	r3, #250		@ FAST and PREC: 0.25 s
.Ltw_out:
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_publish - the window closes (S1.3 "Publish", S1.7, S1.8). MO_SEQ + 1. Under hold
@   nothing is written, nor while S4.4 waits for steady DC midpoints after a bias change
@   (meas_bias_wait). Else: sum I' = 0 gives the no-reading set; Zbar = K sum V' / sum I';
@   with OCAL GAIN for the cell (ocal_gain) Zbar = K F sum V' / sum I' (F = zeta nu, with id 6
@   (zeta g_I) (nu g_V) (1 +- b)) and no decade
@   interpolation / S4.2 (K) references; the OCAL_RAW record is taken first (ocal_raw);
@   Re, Im or |Zbar| not finite gives the overload set; theta = atan2(Im, Re) in degrees (0 for
@   Zbar = 0, cos 1, sin 0), cos = Re / |Zbar|, sin = Im / |Zbar|. On screens 1 and 2 the
@   complex open / short compensation of stage 4 (meas_comp, S4.1 with S4.2 option (K)) gives
@   |Z|c, theta, cos and sin from Zdut, or the overload set at its guard; where it cannot be
@   used (meas_comp r0 = 0) and on screen 3 the magnitude chain of
@   fn_0800a068: |Z|c = |Zbar| on screen 3 with calibration type 0, else |Zbar| minus the short
@   entry of fn_080090a4(frequency, level), and on screens 1 and 2 the decade interpolation
@   (meas_interp) and meas_polar (a negative |Z|c written as the same complex value with |Z|c
@   >= 0, theta +-180; revision 10 item 5; screen 3 keeps the signed store quantity of V1.1).
@   Then |Z|c to 0x200050C4, theta to 0x200050CC, Rs = |Z|c cos, Xs = |Z|c sin,
@   Rp = |Z|c / cos, Xp = |Z|c / sin (signed infinity for a zero divisor), Cs / Cp = -1e9 /
@   (w Xs / Xp), Ls / Lp = Xs / Xp 1e6 / w (w = 2 pi f, f the frequency made: own_fact), Q = 0 for Xs = 0, +Inf for Rs = 0, else
@   |Xs / Rs|; D = 0 for Rs = 0, +Inf for Xs = 0, else |Rs / Xs|; series / parallel: circuit 1
@   series, 2 parallel, 0 by meas_serpar (S2.6, with hysteresis). The compensation is meas_cal
@   with the calibration entry of the frequency and level (60 Hz: the 100 Hz entry, S2.12); for a
@   custom frequency on screens 1 / 2 with the gain applied the lead model (meas_compl, B2
@   2026-12-21: the short / open rebuilt at f, one compensation); else (factory path, or A's short
@   unusable) meas_cal of the two nearest entries (own_fcal) and the complex Z of the two
@   blended, Z = ZA + w (ZB - ZA), giving |Z|c, theta, cos, sin (owner 2026-12-01; either one at
@   the overload set: the overload set). Then meas_tail. Ends with meas_reset (not after a normal publish at
@   speed AVG: the sums, counts and mean run on, so the next publish averages all since the
@   window's last reset: part change, setting change, range step, no-reading, overload, hold), then
@   MO_TFIRST = the tick now and the anchor bit set (the next window is timed from this close)
@   and MO_FL bits 5..7 (the hunting test) cleared. Changes r0..r3, r12, s0..s31.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_publish, %function
meas_publish:
	push	{r6, r7, r8, lr}
	ldr	r0, [r4, #MO_SEQ]
	adds	r0, r0, #1
	str	r0, [r4, #MO_SEQ]
	bl	ocal_raw		@ the OCAL_RAW record of every close, also under hold (2.2)
	ldr	r0, [r5, #VB_HOLD]
	cmp	r0, #0
	bne	.Lpb_reset		@ hold: the display keeps its values
	bl	meas_bias_wait		@ S4.4: r0 = 1 while the DC midpoints still move
	cbz	r0, .Lpb_go
	ldr	r0, [r5, #VB_SCREEN]	@ screen 1 (owner 2026-12-02): published all the same, the drift
	cmp	r0, #1			@ hardly touches the test-frequency bins (meter: the first window
	bne	.Lpb_reset		@ 0.17 % from the settled one); screens 2 / 3 (judgements, the
.Lpb_go:				@ calibration store) wait as before
	bl	eng_win			@ s0..s3 = V'r, V'i, I'r, I'i: the window's sums, or PREC's slow estimate
	vcmp.f32	s2, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lpb_div
	vcmp.f32	s3, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lpb_div
	bl	meas_pub_nr		@ no current at all: no reading
	b	.Lpb_reset
.Lpb_div:
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3	@ |I'|^2
	vmul.f32	s5, s0, s2
	vmla.f32	s5, s1, s3
	vmul.f32	s6, s1, s2
	vmls.f32	s6, s0, s3
	vldr	s7, [r4, #MO_K]
	vdiv.f32	s5, s5, s4
	vdiv.f32	s6, s6, s4
.ifdef NEWENG				@ make eng: the new engine's V / I instead, when it has one (eng_out.c)
	vmov.f32	s0, s5
	vmov.f32	s1, s6
	vmov.f32	s2, s7
	bl	ne_reading		@ s0 / s1 = the new one, or the same as before
	vmov.f32	s5, s0
	vmov.f32	s6, s1
	vldr	s7, [r4, #MO_K]
.endif
	bl	ocal_gain		@ S4.3: r0 = 1, s0 / s1 = the factor F of the cell (keeps s4..s7)
	cbz	r0, .Lpb_nom
	vmul.f32	s2, s7, s0	@ Kr = K Re(F)
	vmul.f32	s3, s7, s1	@ Ki = K Im(F)
	vmul.f32	s16, s5, s2
	vmls.f32	s16, s6, s3	@ s16 = Re Z_inst = s5 Kr - s6 Ki
	vmul.f32	s17, s5, s3
	vmla.f32	s17, s6, s2	@ s17 = Im Z_inst = s5 Ki + s6 Kr
	b	.Lpb_mag
.Lpb_nom:
	vmul.f32	s16, s5, s7	@ s16 = Re Zbar (the stage-1 instructions, bit-identical)
	vmul.f32	s17, s6, s7	@ s17 = Im Zbar
.Lpb_mag:
	vmul.f32	s0, s16, s16
	vmla.f32	s0, s17, s17
	vsqrt.f32	s18, s0		@ s18 = |Zbar|
	vmov	r0, s16
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lpb_ovl
	vmov	r0, s17
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lpb_ovl
	vmov	r0, s18
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	beq	.Lpb_ovl
	vcmp.f32	s18, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lpb_angle
	movs	r0, #0
	vmov	s19, r0			@ theta = 0
	vmov.f32	s20, #1.0	@ cos
	vmov	s21, r0			@ sin
	b	.Lpb_comp
.Lpb_angle:
	vdiv.f32	s20, s16, s18	@ s20 = cos theta
	vdiv.f32	s21, s17, s18	@ s21 = sin theta
	vmov.f32	s0, s17
	vmov.f32	s1, s16
	bl	meas_deg
	vmov.f32	s19, s0		@ s19 = theta, degrees
.Lpb_comp:
	movs	r7, #0			@ r7 = 1: the lead model may compensate (B2)
	ldr	r0, [r5, #VB_SCREEN]
	cmp	r0, #3
	beq	1f			@ screen 3: never compensated (meas_cal)
	bl	ocal_gain_on
	mov	r7, r0
1:	ldr	r0, [r5, #VB_FREQ]
	bl	own_fcal		@ r0 / r1 = the entries A / B, s0 = the weight of B
	cbnz	r2, .Lpb_one		@ a frequency with an entry of its own
	cbz	r7, .Lpb_one
	push	{r0, r1}
	vpush	{s0}
	vmov.f32	s1, s3		@ the frequency made
	ldr	r2, [r5, #VB_LEVEL]
	bl	meas_compl		@ the lead model at f: r0 = 1 done, 2 overload, 0 not usable
	mov	r3, r0
	vpop	{s0}
	pop	{r0, r1}
	cmp	r3, #1
	beq	.Lpb_res
	cmp	r3, #2
	beq	.Lpb_ovl
.Lpb_one:
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lpb_blend
	bl	meas_cal		@ one entry (the six of the FREQ key)
	cmp	r0, #2
	beq	.Lpb_ovl
.Lpb_res:
	ldr	r6, =V_RES
	b	.Lpb_out
.Lpb_blend:
	sub	sp, sp, #32		@ w, B, theta / cos / sin of Zbar, Re / Im of A's Z
	vstr	s0, [sp]
	str	r1, [sp, #4]
	vstr	s19, [sp, #8]
	vstr	s20, [sp, #12]
	vstr	s21, [sp, #16]
	bl	meas_cal		@ entry A
	cmp	r0, #2
	beq	.Lpb_bovl
	vmul.f32	s0, s22, s20
	vstr	s0, [sp, #20]
	vmul.f32	s0, s22, s21
	vstr	s0, [sp, #24]
	vldr	s19, [sp, #8]
	vldr	s20, [sp, #12]
	vldr	s21, [sp, #16]
	ldr	r0, [sp, #4]
	bl	meas_cal		@ entry B
	cmp	r0, #2
	beq	.Lpb_bovl
	vmul.f32	s0, s22, s20	@ Re B
	vmul.f32	s1, s22, s21	@ Im B
	vldr	s2, [sp]
	vldr	s23, [sp, #20]
	vldr	s24, [sp, #24]
	add	sp, sp, #32
	vsub.f32	s0, s0, s23
	vmla.f32	s23, s0, s2	@ s23 = Re = Re A + w (Re B - Re A)
	vsub.f32	s1, s1, s24
	vmla.f32	s24, s1, s2	@ s24 = Im
	vmul.f32	s22, s23, s23
	vmla.f32	s22, s24, s24
	vsqrt.f32	s22, s22	@ |Z|c
	ldr	r6, =V_RES
	vcmp.f32	s22, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lpb_bang
	movs	r0, #0
	vmov	s19, r0			@ theta 0, cos 1, sin 0
	vmov.f32	s20, #1.0
	vmov	s21, r0
	b	.Lpb_out
.Lpb_bang:
	vdiv.f32	s20, s23, s22
	vdiv.f32	s21, s24, s22
	vmov.f32	s0, s24
	vmov.f32	s1, s23
	bl	meas_deg
	vmov.f32	s19, s0
	b	.Lpb_out
.Lpb_bovl:
	add	sp, sp, #32
	b	.Lpb_ovl
.Lpb_out:
	vstr	s22, [r6, #VR_Z]
	vstr	s19, [r6, #VR_TH]
	vmul.f32	s23, s22, s20	@ Rs
	vmul.f32	s24, s22, s21	@ Xs
	vstr	s23, [r6, #VR_RS]
	vstr	s24, [r6, #VR_XS]
	vmov.f32	s0, s22
	vmov.f32	s1, s20
	bl	meas_divinf
	vmov.f32	s25, s0		@ Rp
	vstr	s25, [r6, #VR_RP]
	vmov.f32	s0, s22
	vmov.f32	s1, s21
	bl	meas_divinf
	vmov.f32	s26, s0		@ Xp
	vstr	s26, [r6, #VR_XP]
	ldr	r8, =meas_k
	ldr	r0, [r5, #VB_FREQ]
	bl	own_fact		@ s0 = the frequency made (the word for the six)
	vldr	s1, [r8, #K_W]
	vmul.f32	s27, s0, s1	@ w = 2 pi f
	vldr	s2, [r8, #K_M1E9]
	vldr	s3, [r8, #K_1E6]
	vmul.f32	s0, s27, s24
	vdiv.f32	s28, s2, s0	@ Cs = -1e9 / (w Xs)
	vmul.f32	s0, s27, s26
	vdiv.f32	s29, s2, s0	@ Cp
	vmul.f32	s0, s24, s3
	vdiv.f32	s30, s0, s27	@ Ls = Xs 1e6 / w
	vmul.f32	s0, s26, s3
	vdiv.f32	s31, s0, s27	@ Lp
	vstr	s28, [r6, #VR_CS]
	vstr	s29, [r6, #VR_CP]
	vstr	s30, [r6, #VR_LS]
	vstr	s31, [r6, #VR_LP]
	ldr	r0, =EXP_MASK
	vmov	s2, r0			@ s2 = +Inf
	movs	r0, #0
	vmov	s3, r0			@ s3 = 0
	vmov.f32	s0, s3		@ Q
	vcmp.f32	s24, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lpb_qst		@ Xs = 0: Q = 0
	vmov.f32	s0, s2
	vcmp.f32	s23, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lpb_qst		@ Rs = 0: Q = +Inf
	vdiv.f32	s0, s24, s23
	vabs.f32	s0, s0
.Lpb_qst:
	vstr	s0, [r6, #VR_Q]
	vmov.f32	s0, s3		@ D
	vcmp.f32	s23, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lpb_dst		@ Rs = 0: D = 0
	vmov.f32	s0, s2
	vcmp.f32	s24, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lpb_dst		@ Xs = 0: D = +Inf
	vdiv.f32	s0, s23, s24
	vabs.f32	s0, s0
.Lpb_dst:
	vstr	s0, [r6, #VR_D]
	ldr	r0, [r5, #VB_CIRCUIT]
	cbz	r0, .Lpb_auto
	cmp	r0, #1
	beq	.Lpb_ser
	b	.Lpb_par
.Lpb_auto:
	bl	meas_serpar		@ S2.6: r0 = 0 series, 1 parallel
	cmp	r0, #0
	bne	.Lpb_par
.Lpb_ser:
	movs	r0, #0
	str	r0, [r5, #VB_SERPAR]
	vstr	s23, [r6, #VR_R]
	vstr	s28, [r6, #VR_C]
	vstr	s30, [r6, #VR_L]
	b	.Lpb_x
.Lpb_par:
	movs	r0, #1
	str	r0, [r5, #VB_SERPAR]
	vstr	s25, [r6, #VR_R]
	vstr	s29, [r6, #VR_C]
	vstr	s31, [r6, #VR_L]
.Lpb_x:
	vstr	s24, [r6, #VR_X]	@ X = Xs in both modes, as V1.1
	bl	prec_se			@ PR_SER for fmt.s (before the display reads the values)
.ifdef NEWENG
	bl	ne_error		@ the new engine's own, when the reading is its window
.endif
	bl	meas_tail
	ldr	r0, [r5, #VB_SPEED]
	cmp	r0, #SPEED_PREC		@ PREC (v1.02.13, AVG before): the window's sums run on, so
	bne	.Lpb_reset		@ each publish is the average of everything since its last
	ldr	r0, =OWN_FUNC		@ reset, but not during the S4.4 wait (its windows apart: the
	ldr	r0, [r0, #MF_BIASP]	@ average starts when the DC midpoints are steady),
	cmp	r0, #0
	bne	.Lpb_reset
	ldr	r0, =OWN_FUNC		@ nor of a window begun before the gate (a part change + 250 ms,
	ldr	r0, [r0, #MF_PGATE]	@ a setting or range change: its settle + 100 ms)
	ldr	r1, [r4, #MO_TFIRST]
	subs	r1, r1, r0
	bpl	.Lpb_keep
	b	.Lpb_reset
.Lpb_ovl:
	bl	meas_pub_set		@ not finite: the overload set
.Lpb_reset:
	bl	meas_reset
.Lpb_keep:
	bl	eng_wclr		@ the next window's own sums from 0 (v1.02.46)
	ldr	r0, =MS_TICK
	ldr	r0, [r0]
	str	r0, [r4, #MO_TFIRST]	@ the next window is timed from this close
	ldr	r0, [r4, #MO_FL]
	bic	r0, r0, #FL_HTEST	@ a close (also under hold): the hunting test anew
	orr	r0, r0, #FL_ANCHOR
	str	r0, [r4, #MO_FL]
	pop	{r6, r7, r8, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ meas_avghold - a part change: PREC starts its running average only with a window begun 250 ms
@   from now (MF_PGATE; owner 2026-12-02: the probes still wobble right after contact); MF_PCHG + 1
@   (view.s: MEASURING and the settle beep again for the new part). Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_avghold, %function
meas_avghold:
	ldr	r0, =MS_TICK
	ldr	r0, [r0]
	adds	r0, r0, #250
	ldr	r1, =OWN_FUNC
	str	r0, [r1, #MF_PGATE]
	ldr	r0, [r1, #MF_PCHG]
	adds	r0, r0, #1
	str	r0, [r1, #MF_PCHG]
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ PREC helpers (v1.02.13). A ring: 9 complex values (re, im) at +0, RG_CNT values held, RG_HEAD
@   the next slot (own.inc O_PREC: PR_Z of meas.s, PR_C of cal.s).
@ prec_push - r0 = ring, r1 = pointer to (re, im): stored at RG_HEAD, the oldest replaced once 9
@   are held. Changes r1..r3, r12.
@ ----------------------------------------------------------------------------
	.global	prec_push
	.thumb_func
	.type	prec_push, %function
prec_push:
	ldr	r2, [r0, #RG_HEAD]
	cmp	r2, #9
	it	hs
	movhs	r2, #0
	add	r3, r0, r2, lsl #3
	ldr	r12, [r1]
	str	r12, [r3]
	ldr	r12, [r1, #4]
	str	r12, [r3, #4]
	adds	r2, r2, #1
	cmp	r2, #9
	it	hs
	movhs	r2, #0
	str	r2, [r0, #RG_HEAD]
	ldr	r2, [r0, #RG_CNT]
	cmp	r2, #9
	ite	lo
	addlo	r2, r2, #1
	movhs	r2, #9
	str	r2, [r0, #RG_CNT]
	bx	lr

@ ----------------------------------------------------------------------------
@ prec_medn - s0 = the median of r1 (1..9) floats from r0, r2 bytes apart (for an even count the
@   upper middle one), by insertion into a sorted copy on the stack. Changes r0, r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	prec_medn, %function
prec_medn:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #40
	movs	r3, #0			@ r3 = values sorted
.Lmn_next:
	vldr	s0, [r0]
	add	r0, r0, r2
	mov	r4, r3			@ r4 = its place, from the end
.Lmn_shift:
	cbz	r4, .Lmn_put
	subs	r5, r4, #1
	add	r6, sp, r5, lsl #2
	vldr	s1, [r6]
	vcmpe.f32	s1, s0
	vmrs	APSR_nzcv, fpscr
	ble	.Lmn_put		@ (NaN: kept where it is)
	vstr	s1, [r6, #4]		@ the larger one up by one
	mov	r4, r5
	b	.Lmn_shift
.Lmn_put:
	add	r12, sp, r4, lsl #2
	vstr	s0, [r12]
	adds	r3, r3, #1
	cmp	r3, r1
	blo	.Lmn_next
	lsrs	r3, r1, #1
	add	r12, sp, r3, lsl #2
	vldr	s0, [r12]
	add	sp, sp, #40
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ prec_hampel - the Hampel test: r0 = ring, r1 = its count (1..9), r2 = pointer to the candidate
@   (re, im). med = the component-wise median of the ring, MAD = the median of |z_k - med| ->
@   s0 = |candidate - med|^2, s1 = L^2 = max((3.5 * 1.4826 MAD)^2, 1e-4 |med|^2) (the 1 % floor
@   of meas_lim2), s4 / s5 = med. Changes r0..r3, r12, s0..s7.
@ ----------------------------------------------------------------------------
	.global	prec_hampel
	.thumb_func
	.type	prec_hampel, %function
prec_hampel:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #40		@ the distances
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	movs	r2, #8
	bl	prec_medn
	vmov.f32	s4, s0		@ s4 = med re
	adds	r0, r4, #4
	mov	r1, r5
	movs	r2, #8
	bl	prec_medn
	vmov.f32	s5, s0		@ s5 = med im
	mov	r0, r4
	mov	r1, sp
	mov	r2, r5
.Lhm_d:
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	adds	r0, r0, #8
	vsub.f32	s0, s0, s4
	vsub.f32	s1, s1, s5
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vsqrt.f32	s0, s0
	vstmia	r1!, {s0}
	subs	r2, r2, #1
	bne	.Lhm_d
	mov	r0, sp
	mov	r1, r5
	movs	r2, #4
	bl	prec_medn		@ s0 = MAD
	ldr	r0, =meas_k
	vldr	s1, [r0, #K_HAMP]
	vmul.f32	s0, s0, s1
	vmul.f32	s6, s0, s0	@ (3.5 * 1.4826 MAD)^2
	vmul.f32	s7, s4, s4
	vmla.f32	s7, s5, s5
	vldr	s1, [r0, #K_1EM4]
	vmul.f32	s7, s7, s1	@ (0.01 |med|)^2
	vcmpe.f32	s6, s7
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s6, s7
	vldr	s0, [r6]
	vldr	s1, [r6, #4]
	vsub.f32	s0, s0, s4
	vsub.f32	s1, s1, s5
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	vmov.f32	s1, s6
	add	sp, sp, #40
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ prec_se - for meas_publish, the standard errors fmt.s fmt_limits turns into digits (0: no limit
@   from them). PREC with 2 or more windows in the slow estimate and a spread of 3 or more
@   differences (4 windows from a reset; at once after a restart, v1.02.74): from the spread of
@   the window means, PR_SER = sqrt(EN_VR / n) for |Z| and EN_SEP = sqrt(EN_VP / n) (radians) for
@   the phase; noise-limited both sqrt((EN_VR + EN_VP) / (2 n)) / |y slow| (eng_y: the spread is
@   absolute there and the same in all directions). Else, as before 1.02.46, PR_SER = sqrt(MO_M2 / (N (N - 1))) / |mu| of the
@   acquisitions, in PREC for a resolved window of N >= 3, else 0; EN_SEP = PR_SER.
@   Changes r0..r2, r12, s0..s4, s8..s13.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	prec_se, %function
prec_se:
	ldr	r2, =OWN_ENG
	ldr	r1, [r2, #EN_NS]
	cmp	r1, #2
	blo	.Lse_old
	ldr	r0, [r2, #EN_NV]
	cmp	r0, #3
	blo	.Lse_old
	ldr	r0, [r5, #VB_SPEED]
	cmp	r0, #SPEED_PREC
	bne	.Lse_old
	vmov	s1, r1
	vcvt.f32.u32	s1, s1		@ n
	ldr	r0, [r4, #MO_CLS]
	cbz	r0, .Lse_noise
	vldr	s2, [r2, #EN_VP]
	vdiv.f32	s2, s2, s1
	vsqrt.f32	s2, s2
	vstr	s2, [r2, #EN_SEP]
	vldr	s0, [r2, #EN_VR]
	vdiv.f32	s0, s0, s1
	vsqrt.f32	s0, s0
	ldr	r2, =OWN_PREC
	vstr	s0, [r2, #PR_SER]
	bx	lr
.Lse_noise:
	push	{r2, lr}
	add	r0, r2, #EN_SS
	vldmia	r0, {s8-s11}
	bl	eng_y
	pop	{r2, lr}
	vmul.f32	s3, s8, s8
	vmla.f32	s3, s9, s9	@ |y slow|^2
	vcmp.f32	s3, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lse_old
	vldr	s0, [r2, #EN_VR]
	vldr	s2, [r2, #EN_VP]
	vadd.f32	s0, s0, s2
	vmov.f32	s2, #0.5
	vmul.f32	s0, s0, s2
	vdiv.f32	s0, s0, s1
	vdiv.f32	s0, s0, s3
	vsqrt.f32	s0, s0
	ldr	r2, =OWN_PREC
	b	.Lse_st
.Lse_old:
	ldr	r2, =OWN_PREC
	movs	r0, #0
	vmov	s0, r0
	ldr	r1, [r5, #VB_SPEED]
	cmp	r1, #SPEED_PREC
	bne	.Lse_st
	ldr	r1, [r4, #MO_CLS]
	cbz	r1, .Lse_st
	ldr	r1, [r4, #MO_N]
	cmp	r1, #3
	blo	.Lse_st
	vmov	s1, r1
	vcvt.f32.u32	s1, s1		@ N
	vmov.f32	s2, #1.0
	vsub.f32	s2, s1, s2
	vmul.f32	s1, s1, s2	@ N (N - 1)
	vldr	s2, [r4, #MO_M2]
	vdiv.f32	s2, s2, s1
	vsqrt.f32	s2, s2		@ the standard error
	vldr	s3, [r4, #MO_MU]
	vldr	s4, [r4, #MO_MU + 4]
	vmul.f32	s3, s3, s3
	vmla.f32	s3, s4, s4
	vsqrt.f32	s3, s3		@ |mu|
	vcmp.f32	s3, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lse_st
	vdiv.f32	s0, s2, s3
.Lse_st:
	vstr	s0, [r2, #PR_SER]
	ldr	r2, =OWN_ENG
	vstr	s0, [r2, #EN_SEP]
	bx	lr

	.ltorg

@ ----------------------------------------------------------------------------
@ PREC's estimate from window means (v1.02.46, engine review option B, owner 2026-12-20; before:
@   one running sum of every acquisition, halved at N = 8192). meas_add adds each accepted
@   acquisition's weighted V', I' to the window's own sums EN_WS too. At a close that PREC keeps
@   (not during the S4.4 wait, the window begun at or after MF_PGATE: the same test as
@   meas_publish's keep), the window's sums W go into
@   - the slow estimate EN_SS = the mean of the last n windows' sums, n = EN_NS up to ENG_NMAX
@     (240 windows = 60 s), after that an exponential mean with the same memory (each window's
@     weight 1 / 240): the reading follows a slow drift and its weights stay bounded;
@   - the fast estimate EN_SF += (W - EN_SF) / 4 (about 1 s);
@   - the spread: q = (W's Z) / (the previous window's Z, EN_WP) - 1, Re q the relative |Z|
@     difference, Im q the phase difference (rad), each squared / 2 into a mean of its own count
@     EN_NV (up to ENG_NMAX - 1): EN_VR, EN_VP (prec_se: the standard errors sqrt(EN_VR / n),
@     sqrt(EN_VP / n)). Differences of neighbors, not deviations from slow: a drift does not swell
@     the spread (it would hide itself from the drift test below). From the 4th on one square counts
@     at most 9 x the spread + F^2: a step of the part does not swell it either (eng_var, v1.02.74);
@   - from n = 6: q of fast against slow; |Re q|^2 > 2.25 EN_VR + F^2 or |Im q|^2 > 2.25 EN_VP + F^2
@     (fast's spread is 1 / 7 of a window's: 4 of its standard errors; F = 5e-5, half a count of
@     9999) for 3 windows in a row (EN_DC) means the part changed or drifted: slow and fast start
@     again from the mean of the last two windows, both after the first hit, so nothing of the old
@     value stays (n = 2; until 1.02.73 from fast, with ~40 % of the old value in it). The spread is
@     kept, as if from 8 windows: a noise that changed is learned in ~2 s.
@   Noise-limited class (v1.02.74): q is not relative there. An open has I ~ 0, so Z = V / I and its
@   ratios have no finite spread and the test saw nothing (open -> a small part blended for tens of
@   seconds). q = y_A - y_B instead, y = the noisy channel / the reference channel MO_REF (I / V for
@   a high Z, V / I for a low one: eng_y), linear in the noise; F^2 is x |y slow|^2, and prec_se
@   divides by |y slow|.
@   Every meas_reset (FAST's every close, a part change, a setting change, no reading, overload)
@   sets n = 0; the next kept window starts slow, fast and the spread anew.
@ eng_win - meas_publish (r4, r5 as there): s0..s3 = the sums to publish, V'r, V'i, I'r, I'i: PREC's
@   slow estimate after this window, or (FAST, speed 0, a window PREC does not keep) MO_SUM as
@   before. Changes r0..r2, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	eng_win, %function
eng_win:
	push	{r6, lr}
	ldr	r6, =OWN_ENG
	ldr	r0, [r5, #VB_SPEED]
	cmp	r0, #SPEED_PREC
	bne	.Lew_raw
	ldr	r1, =OWN_FUNC
	ldr	r0, [r1, #MF_BIASP]
	cmp	r0, #0
	bne	.Lew_raw
	ldr	r0, [r1, #MF_PGATE]
	ldr	r2, [r4, #MO_TFIRST]
	subs	r2, r2, r0
	bmi	.Lew_raw		@ begun before the gate: reset after this publish, as before
	add	r0, r6, #EN_WS
	vldmia	r0, {s0-s3}
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3
	vcmp.f32	s4, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lew_ret		@ no current in the window: meas_publish's no-reading path
	ldr	r0, [r6, #EN_NS]
	adds	r0, r0, #1
	cmp	r0, #ENG_NMAX
	it	hi
	movhi	r0, #ENG_NMAX
	str	r0, [r6, #EN_NS]
	cmp	r0, #1
	bne	.Lew_upd
	add	r1, r6, #EN_SS		@ the first window: slow = fast = it, no spread yet
	vstmia	r1, {s0-s3}
	add	r1, r6, #EN_SF
	vstmia	r1, {s0-s3}
	add	r1, r6, #EN_WP
	vstmia	r1, {s0-s3}
	movs	r1, #0
	str	r1, [r6, #EN_VR]
	str	r1, [r6, #EN_VP]
	str	r1, [r6, #EN_DC]
	str	r1, [r6, #EN_NV]
.Lew_ret:
	pop	{r6, pc}
.Lew_upd:
	vpush	{s16}
	ldr	r1, =eng_f2
	vldr	s16, [r1]		@ s16 = F^2 ...
	ldr	r1, [r4, #MO_CLS]
	cbnz	r1, .Lew_sc
	add	r1, r6, #EN_SS
	vldmia	r1, {s8-s11}
	bl	eng_y
	vmul.f32	s8, s8, s8
	vmla.f32	s8, s9, s9
	vmul.f32	s16, s16, s8	@ ... noise-limited: x |y slow|^2, q is absolute there
.Lew_sc:
	add	r1, r6, #EN_WP
	vldmia	r1, {s4-s7}		@ the previous window
	bl	eng_q			@ s8, s9 = Re q, Im q of this window against it (keeps r1)
	vstmia	r1, {s0-s3}		@ this window is the previous one of the next,
	add	r1, r6, #EN_WQ
	vstmia	r1, {s4-s7}		@ that one the one before it
	vmov	s10, r0
	vcvt.f32.u32	s10, s10	@ n
	ldr	r1, [r6, #EN_NV]
	adds	r1, r1, #1
	cmp	r1, #ENG_NMAX - 1
	it	hi
	movhi	r1, #ENG_NMAX - 1
	str	r1, [r6, #EN_NV]
	vmov	s11, r1
	vcvt.f32.u32	s11, s11	@ m = the differences in the spread
	add	r2, r6, #EN_VR
	bl	eng_var
	vmov.f32	s8, s9
	add	r2, r6, #EN_VP
	bl	eng_var
	add	r1, r6, #EN_SS
	vldmia	r1, {s4-s7}		@ slow before this window
	vsub.f32	s8, s0, s4	@ slow += (W - slow) / n
	vdiv.f32	s8, s8, s10
	vadd.f32	s4, s4, s8
	vsub.f32	s8, s1, s5
	vdiv.f32	s8, s8, s10
	vadd.f32	s5, s5, s8
	vsub.f32	s8, s2, s6
	vdiv.f32	s8, s8, s10
	vadd.f32	s6, s6, s8
	vsub.f32	s8, s3, s7
	vdiv.f32	s8, s8, s10
	vadd.f32	s7, s7, s8
	add	r1, r6, #EN_SS
	vstmia	r1, {s4-s7}
	add	r1, r6, #EN_SF
	vldmia	r1, {s8-s11}
	vmov.f32	s12, #0.25	@ fast += (W - fast) / 4
	vsub.f32	s13, s0, s8
	vmla.f32	s8, s13, s12
	vsub.f32	s13, s1, s9
	vmla.f32	s9, s13, s12
	vsub.f32	s13, s2, s10
	vmla.f32	s10, s13, s12
	vsub.f32	s13, s3, s11
	vmla.f32	s11, s13, s12
	vstmia	r1, {s8-s11}
	cmp	r0, #6
	blo	.Lew_dc0
	vmov.f32	s0, s8
	vmov.f32	s1, s9
	vmov.f32	s2, s10
	vmov.f32	s3, s11
	bl	eng_q			@ fast against slow
	vmul.f32	s8, s8, s8
	vmul.f32	s9, s9, s9
	vmov.f32	s12, #2.25
	vldr	s13, [r6, #EN_VR]
	vmul.f32	s13, s13, s12
	vadd.f32	s13, s13, s16
	vcmpe.f32	s8, s13
	vmrs	APSR_nzcv, fpscr
	bgt	.Lew_hit
	vldr	s13, [r6, #EN_VP]
	vmul.f32	s13, s13, s12
	vadd.f32	s13, s13, s16
	vcmpe.f32	s9, s13
	vmrs	APSR_nzcv, fpscr
	ble	.Lew_dc0
.Lew_hit:
	ldr	r1, [r6, #EN_DC]
	adds	r1, r1, #1
	cmp	r1, #3
	blo	.Lew_dc
	add	r1, r6, #EN_WP		@ changed or drifted: slow and fast start again from
	vldmia	r1, {s0-s3}		@ the mean of the last two windows, n = 2
	add	r1, r6, #EN_WQ
	vldmia	r1, {s4-s7}
	vmov.f32	s12, #0.5
	vadd.f32	s0, s0, s4
	vadd.f32	s1, s1, s5
	vadd.f32	s2, s2, s6
	vadd.f32	s3, s3, s7
	vmul.f32	s0, s0, s12
	vmul.f32	s1, s1, s12
	vmul.f32	s2, s2, s12
	vmul.f32	s3, s3, s12
	add	r1, r6, #EN_SS
	vstmia	r1, {s0-s3}
	add	r1, r6, #EN_SF
	vstmia	r1, {s0-s3}
	movs	r1, #2
	str	r1, [r6, #EN_NS]
	movs	r1, #8
	str	r1, [r6, #EN_NV]	@ the spread stays, as if from 8 windows
.Lew_dc0:
	movs	r1, #0
.Lew_dc:
	str	r1, [r6, #EN_DC]
	add	r1, r6, #EN_SS
	vldmia	r1, {s0-s3}
	vpop	{s16}
	pop	{r6, pc}
.Lew_raw:
	add	r0, r4, #MO_SUM
	vldmia	r0, {s0-s3}
	pop	{r6, pc}

@ eng_var - for eng_win: one difference s8 into the mean of squares / 2 at r2 (EN_VR / EN_VP): r1 =
@   s11 = m, its count with this one; from m = 4 at most 9 x the mean before + s16. Changes s8, s12, s13.
	.thumb_func
	.type	eng_var, %function
eng_var:
	vmov.f32	s12, #0.5	@ the difference of two windows: twice a window's variance
	vmul.f32	s8, s8, s8
	vmul.f32	s8, s8, s12
	vldr	s13, [r2]
	cmp	r1, #4
	blo	1f
	vmov.f32	s12, #9.0
	vmul.f32	s12, s13, s12
	vadd.f32	s12, s12, s16
	vcmpe.f32	s8, s12
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s8, s12
1:	vsub.f32	s8, s8, s13
	vdiv.f32	s8, s8, s11
	vadd.f32	s13, s13, s8	@ += (d^2 / 2 - mean) / m
	vstr	s13, [r2]
	bx	lr

@ eng_q - s0..s3 = A (V re, im, I re, im), s4..s7 = B the same: s8 + j s9 = q = Z_A / Z_B - 1,
@   Z = V / I (eng_div; the sums reach ~1e15, so no product of two of them). 0 when a Z is 0 or
@   has no I. Noise-limited class: q = y_A - y_B (eng_y). r4 = OWN_MEAS. Keeps s0..s7. Changes
@   r12, s8..s15.
	.thumb_func
	.type	eng_q, %function
eng_q:
	push	{lr}
	vmov.f32	s8, s0
	vmov.f32	s9, s1
	vmov.f32	s10, s2
	vmov.f32	s11, s3
	bl	eng_y
	vmov.f32	s14, s8
	vmov.f32	s15, s9		@ Z_A
	vmov.f32	s8, s4
	vmov.f32	s9, s5
	vmov.f32	s10, s6
	vmov.f32	s11, s7
	bl	eng_y			@ s8, s9 = Z_B
	ldr	r12, [r4, #MO_CLS]
	cmp	r12, #0
	beq	.Leq_dif
	vmul.f32	s10, s8, s8
	vmla.f32	s10, s9, s9	@ |Z_B|^2
	vcmp.f32	s10, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Leq_zero
	vmul.f32	s11, s14, s8
	vmla.f32	s11, s15, s9
	vdiv.f32	s11, s11, s10
	vmov.f32	s12, #1.0
	vsub.f32	s11, s11, s12	@ Re q
	vmul.f32	s12, s15, s8
	vmls.f32	s12, s14, s9
	vdiv.f32	s9, s12, s10	@ Im q
	vmov.f32	s8, s11
	pop	{pc}
.Leq_dif:
	vsub.f32	s8, s14, s8
	vsub.f32	s9, s15, s9
	pop	{pc}
.Leq_zero:
	movs	r12, #0
	vmov	s8, r12
	vmov	s9, r12
	pop	{pc}

@ eng_y - s8..s11 = V re, im, I re, im: s8 + j s9 = V / I, but in the noise-limited class with V the
@   reference channel (a high Z) I / V. r4 = OWN_MEAS. Changes r12, s8..s13.
	.thumb_func
	.type	eng_y, %function
eng_y:
	ldr	r12, [r4, #MO_CLS]
	cmp	r12, #0
	bne	eng_div
	ldr	r12, [r4, #MO_REF]
	cmp	r12, #0
	bne	eng_div
	vmov.f32	s12, s8
	vmov.f32	s13, s9
	vmov.f32	s8, s10
	vmov.f32	s9, s11
	vmov.f32	s10, s12
	vmov.f32	s11, s13
	b	eng_div

@ eng_div - s8 + j s9 = (s8 + j s9) / (s10 + j s11), both first divided by max(|s10|, |s11|) (no
@   overflow); 0 when s10 = s11 = 0. Changes r12, s8..s13.
	.thumb_func
	.type	eng_div, %function
eng_div:
	vabs.f32	s12, s10
	vabs.f32	s13, s11
	vcmpe.f32	s12, s13
	vmrs	APSR_nzcv, fpscr
	bge	1f
	vmov.f32	s12, s13	@ s12 = the larger
1:	vcmp.f32	s12, #0
	vmrs	APSR_nzcv, fpscr
	beq	2f
	vdiv.f32	s8, s8, s12
	vdiv.f32	s9, s9, s12
	vdiv.f32	s10, s10, s12
	vdiv.f32	s11, s11, s12
	vmul.f32	s12, s10, s10
	vmla.f32	s12, s11, s11	@ 1 .. 2
	vmul.f32	s13, s8, s10
	vmla.f32	s13, s9, s11	@ Re(V conj I)
	vmul.f32	s9, s9, s10
	vmls.f32	s9, s8, s11	@ Im(V conj I)
	vdiv.f32	s8, s13, s12
	vdiv.f32	s9, s9, s12
	bx	lr
2:	movs	r12, #0
	vmov	s8, r12
	vmov	s9, r12
	bx	lr

@ eng_wclr - the window's own sums EN_WS = 0. Changes r0, r1.
	.thumb_func
	.type	eng_wclr, %function
eng_wclr:
	ldr	r1, =OWN_ENG + EN_WS
	movs	r0, #0
	str	r0, [r1]
	str	r0, [r1, #4]
	str	r0, [r1, #8]
	str	r0, [r1, #12]
	bx	lr

	.p2align 2
eng_f2:
	.float	2.5e-9			@ F^2, F = 5e-5

	.ltorg

@ ----------------------------------------------------------------------------
@ meas_divinf - s0 = s0 / s1, or for s1 = 0 an infinity with the sign of s0 (no 0 / 0).
@   Changes r0, r1, s0.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_divinf, %function
meas_divinf:
	vcmp.f32	s1, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Ldv_div
	vmov	r1, s0
	ldr	r0, =EXP_MASK
	tst	r1, #0x80000000
	it	ne
	orrne	r0, r0, #0x80000000
	vmov	s0, r0
	bx	lr
.Ldv_div:
	vdiv.f32	s0, s0, s1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_serpar - S2.6: r0 = 0 series, 1 parallel for |Z|c = s22, with the state
@   MF_SP (0 undecided after a setting change or restart, meas_watch; 1 series; 2 parallel):
@   series goes parallel above 10 kohm, parallel goes series below 1 kohm, in between the mode is
@   kept; undecided: series below sqrt(1 kohm * 10 kohm) = 3162.28 ohm, else parallel ([J]).
@   Replaces V1.1's single compare at 1.1 Mohm. Changes r0..r2, s0, s1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_serpar, %function
meas_serpar:
	ldr	r1, =OWN_FUNC
	ldr	r0, [r1, #MF_SP]
	ldr	r2, =meas_k
	cmp	r0, #1
	beq	.Lsp_series
	cmp	r0, #2
	beq	.Lsp_par
	vldr	s1, [r2, #K_SPMID]	@ undecided: 3162.28
	b	.Lsp_cmp
.Lsp_series:
	vldr	s1, [r2, #K_SP10K]	@ series: parallel above 10 kohm
	b	.Lsp_cmp
.Lsp_par:
	vldr	s1, [r2, #K_SP1K]	@ parallel: series below 1 kohm
	vcmpe.f32	s22, s1
	vmrs	APSR_nzcv, fpscr
	bge	.Lsp_isp
	b	.Lsp_iss
.Lsp_cmp:
	vcmpe.f32	s22, s1
	vmrs	APSR_nzcv, fpscr
	ble	.Lsp_iss		@ not above: series
.Lsp_isp:
	movs	r0, #2
	str	r0, [r1, #MF_SP]
	movs	r0, #1			@ parallel
	bx	lr
.Lsp_iss:
	movs	r0, #1
	str	r0, [r1, #MF_SP]
	movs	r0, #0			@ series
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_pub_set - the overload / no-reading set of V1.1 (measure_33.s 0x0800a712): theta
@   0x200050CC = -400, |Z|, X, R, C, L, D, Q (0x200050C4 / C8 / B8 / BC / C0 / D4 / D0) =
@   1e10; then meas_tail (tail call). Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_pub_set, %function
meas_pub_set:
	ldr	r0, =V_RES
	ldr	r1, =F_M400
	str	r1, [r0, #VR_TH]
	ldr	r1, =F_1E10
	str	r1, [r0, #VR_Z]
	str	r1, [r0, #VR_X]
	str	r1, [r0, #VR_R]
	str	r1, [r0, #VR_C]
	str	r1, [r0, #VR_L]
	str	r1, [r0, #VR_D]
	str	r1, [r0, #VR_Q]
	b	meas_tail

@ ----------------------------------------------------------------------------
@ meas_pub_ovl - S1.5: MO_FL bits 5..7 (the hunting test) cleared, then the overload set, unless
@   hold is set. Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_pub_ovl, %function
meas_pub_ovl:
	ldr	r0, [r4, #MO_FL]
	bic	r0, r0, #FL_HTEST
	str	r0, [r4, #MO_FL]	@ an overload: the hunting test anew
	ldr	r0, [r5, #VB_HOLD]
	cmp	r0, #0
	beq	meas_pub_set
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_pub_nr - S1.8 "No reading": the no-reading set (unless hold is set), then 0x20001208 and
@   0x2000120C cleared and the window reset. MO_FL bits 5..7 (the hunting test) are kept: hunting
@   that goes on after its own no-reading set gives the next one 2 s later (clearing them here
@   made it wait for two more cut windows first: 2.89 s between the sets in m18a, 2026-11-22).
@   Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_pub_nr, %function
meas_pub_nr:
	push	{r6, lr}
	ldr	r0, [r5, #VB_HOLD]
	cbnz	r0, .Lnr_clr
	bl	meas_pub_set
.Lnr_clr:
	movs	r0, #0
	str	r0, [r5, #VB_NR]
	str	r0, [r5, #VB_NRCNT]
	bl	meas_reset
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_tail - the end of every publish, as fn_0800a068 (measure_33.s .L0800a740..): presence
@   (byte 0x2000000B = 1 when float(fn_0800a030() / 10) < |Z| 0x200050C4; else, when it was 1,
@   0 and word 0x2000511C = 0), the compare value 0x200050DC from R / C / L by the word
@   0x20001178 = 1 / 2 / 3, the publish number MF_PSEQ + 1 and the compare judgement
@   (own_cmp_judge, cmp.s; S2.8: it replaces fn_0800a7ec), fn_0800f854 (the AUTO function and the
@   display), 0x20001208 = 0, and the new-result word 0x20001200 written 1 then 0 (set and
@   cleared within the call, as V1.1). Changes r0..r3, r12, s0..s15.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_tail, %function
meas_tail:
	push	{r6, lr}
	ldr	r0, =OWN_FUNC
	ldr	r1, [r0, #MF_PSEQ]
	adds	r1, r1, #1
	str	r1, [r0, #MF_PSEQ]	@ one more publish
	bl	fn_0800a030		@ the open limit of this frequency
	movs	r1, #10
	sdiv	r0, r0, r1
	vmov	s0, r0
	vcvt.f32.s32	s0, s0
	ldr	r6, =V_RES
	vldr	s1, [r6, #VR_Z]
	ldr	r2, =MS_REJ
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bcs	.Ltl_low		@ limit >= |Z| (or unordered)
	movs	r1, #1
	strb	r1, [r2, #1]		@ 0x2000000B = 1
	b	.Ltl_cmp
.Ltl_low:
	ldrb	r1, [r2, #1]
	cmp	r1, #1
	bne	.Ltl_cmp
	movs	r1, #0
	strb	r1, [r2, #1]		@ 0x2000000B = 0
	str	r1, [r6, #VR_511C]	@ 0x2000511C = 0
.Ltl_cmp:
	ldr	r0, [r5, #VB_CMP]
	cmp	r0, #1
	beq	.Ltl_r
	cmp	r0, #2
	beq	.Ltl_c
	cmp	r0, #3
	bne	.Ltl_auto
	vldr	s0, [r6, #VR_L]
	b	.Ltl_store
.Ltl_r:
	vldr	s0, [r6, #VR_R]
	b	.Ltl_store
.Ltl_c:
	vldr	s0, [r6, #VR_C]
.Ltl_store:
	vstr	s0, [r6, #VR_CMPV]	@ 0x200050DC
.Ltl_auto:
	bl	own_cmp_judge		@ S2.8 on screen 2 (cmp.s)
	bl	own_ah_tail		@ fn_0800f854, frozen in the ELCO health 120 Hz step (view.s)
	movs	r0, #0
	str	r0, [r5, #VB_NR]	@ 0x20001208 = 0
	movs	r0, #1
	str	r0, [r5, #VB_NEW]	@ 0x20001200 = 1 ...
	movs	r0, #0
	str	r0, [r5, #VB_NEW]	@ ... and consumed by this publish
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_deg - s0 = atan2(s0, s1) in degrees, as fn_0800a068 forms a phase: the two floats as
@   doubles, fn_08010700(d0 = y, d1 = x), times 180.0, divided by the double of the float pi
@   (0x400921FB60000000), back to float. Changes r0..r3, r12, s0..s15. Also called by cal.s
@   cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_deg
	.thumb_func
	.type	meas_deg, %function
meas_deg:
	push	{r6, r7, r8, lr}
	vmov	r6, s1			@ x
	vmov	r0, s0
	bl	float_to_double
	mov	r7, r0
	mov	r8, r1			@ r7:r8 = y
	mov	r0, r6
	bl	float_to_double
	vmov	d1, r0, r1		@ x
	vmov	d0, r7, r8		@ y
	bl	fn_08010700		@ d0 = atan2(y, x), radians
	vmov	r0, r1, d0
	movs	r2, #0
	ldr	r3, =0x40668000		@ 180.0
	bl	double_multiply
	ldr	r2, =0x60000000
	ldr	r3, =0x400921FB		@ the float pi as a double
	bl	double_divide
	bl	double_to_float
	vmov	s0, r0
	pop	{r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ meas_interp - the decade interpolation of fn_0800a068 (measure_33.s 0x0800a376..0x0800a55c),
@   written again from its formulas: s0 = |Z| minus the short entry, r0 = table entry (b1..b10
@   at +4..+0x28). Below b1: s0 / b1 * 0.01; in [b_k, b_k+1) for k = 1..8 and from b9 on (k = 9,
@   up to b10): (s0 - b_k) * S_k / (b_k+1 - b_k) + B_k with B_k = 0.01 * 10^(k-1) and S_k =
@   9 B_k (table meas_ib), the same operations in the same order as the vendor. Returns s0.
@   Changes r0..r3, s0..s5.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_interp, %function
meas_interp:
	vldr	s1, [r0, #4]		@ b1
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	bcs	.Lin_up
	vdiv.f32	s0, s0, s1
	ldr	r1, =meas_ib
	vldr	s2, [r1]		@ 0.01
	vmul.f32	s0, s0, s2
	bx	lr
.Lin_up:
	adds	r1, r0, #4		@ r1 = &b_k
	ldr	r2, =meas_ib		@ r2 = &(B_k, S_k)
	movs	r3, #1			@ r3 = k
.Lin_next:
	vldr	s1, [r1]		@ b_k
	vldr	s2, [r1, #4]		@ b_k+1
	cmp	r3, #9
	beq	.Lin_use		@ the last interval: from b9 up
	vcmpe.f32	s0, s2
	vmrs	APSR_nzcv, fpscr
	bcc	.Lin_use		@ below b_k+1
	adds	r1, r1, #4
	adds	r2, r2, #8
	adds	r3, r3, #1
	b	.Lin_next
.Lin_use:
	vsub.f32	s3, s0, s1
	vldr	s4, [r2, #4]		@ S_k
	vmul.f32	s3, s3, s4
	vsub.f32	s5, s2, s1
	vdiv.f32	s3, s3, s5
	vldr	s4, [r2]		@ B_k
	vadd.f32	s0, s3, s4
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_polar - the stage-1 chain of meas_publish on screens 1 and 2
@   (revision 10): s22 = |Z|c (|Zbar| minus the short entry, then the decade
@   interpolation unless the OCAL gain was applied), s19 =
@   theta, s20 / s21 = cos / sin of Zbar. The chain's value is the complex number s22 (s20 + j
@   s21); with |Zbar| below the short entry s22 is negative, and the same number is written with
@   a magnitude >= 0: s22 = -s22, s20 = -s20, s21 = -s21 (Rs, Xs, Rp, Xp and all that follows
@   unchanged bit for bit: IEEE negation is exact) and theta - 180 for theta > 0, else theta +
@   180 (theta stays in -180..180). s22 >= 0, -0.0 or unordered: nothing changed (bpl after
@   vcmpe: N clear). Changes r0, s0, s19..s22.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_polar, %function
meas_polar:
	vcmpe.f32	s22, #0
	vmrs	APSR_nzcv, fpscr
	bpl	.Lpo_ret		@ not below 0: as it is
	vneg.f32	s22, s22
	vneg.f32	s20, s20
	vneg.f32	s21, s21
	ldr	r0, =meas_ck
	vldr	s0, [r0, #CK_180]	@ 180.0
	vcmpe.f32	s19, #0
	vmrs	APSR_nzcv, fpscr
	ite	gt
	vsubgt.f32	s19, s19, s0	@ theta > 0: theta - 180
	vaddle.f32	s19, s19, s0	@ else theta + 180
.Lpo_ret:
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_exempt - r0 = 1 when |Zm| of the slot r0 (Zr, Zi at +16, +20) is at least 1.1e8 as a
@   signed bit compare (bits >= 0x4CD1CEF0, fn_08008ea8), else 0. Changes r0, r1, s0..s2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_exempt, %function
meas_exempt:
	vldr	s0, [r0, #16]
	vldr	s1, [r0, #20]
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s2, s2
	vmov	r0, s2
	ldr	r1, =F_OPEN
	cmp	r0, r1
	ite	ge
	movge	r0, #1
	movlt	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_dist2 - s0 = |Z - P|^2 for the slot r0 (Z at +16, +20) and the point r1 (re, im).
@   Changes s0..s3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_dist2, %function
meas_dist2:
	vldr	s0, [r0, #16]
	vldr	s1, [r0, #20]
	vldr	s2, [r1]
	vldr	s3, [r1, #4]
	vsub.f32	s0, s0, s2
	vsub.f32	s1, s1, s3
	vmul.f32	s0, s0, s0
	vmla.f32	s0, s1, s1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_lim2 - s0 = L^2 = max(25 s^2, 1e-4 |mu|^2), s^2 = MO_M2 / MO_N (the RMS spread of the
@   accepted Zm; N >= 3 in phase 2). Changes r0, s0..s3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_lim2, %function
meas_lim2:
	vldr	s0, [r4, #MO_M2]
	ldr	r0, [r4, #MO_N]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vdiv.f32	s0, s0, s1	@ s^2
	vmov.f32	s1, #25.0
	vmul.f32	s0, s0, s1	@ (5 s)^2
	vldr	s2, [r4, #MO_MU]
	vldr	s3, [r4, #MO_MU + 4]
	vmul.f32	s1, s2, s2
	vmla.f32	s1, s3, s3
	ldr	r0, =meas_k
	vldr	s2, [r0, #K_1EM4]
	vmul.f32	s1, s1, s2	@ (0.01 |mu|)^2
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_median - s0 / s1 = the component-wise median of Zr / Zi of the three slots from r0.
@   Changes s0..s4.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_median, %function
meas_median:
	push	{r0, lr}
	vldr	s0, [r0, #16]
	vldr	s1, [r0, #16 + SLOT]
	vldr	s2, [r0, #16 + 2 * SLOT]
	bl	meas_med3
	vmov.f32	s4, s0
	ldr	r0, [sp]
	vldr	s0, [r0, #20]
	vldr	s1, [r0, #20 + SLOT]
	vldr	s2, [r0, #20 + 2 * SLOT]
	bl	meas_med3
	vmov.f32	s1, s0
	vmov.f32	s0, s4
	pop	{r0, pc}

@ ----------------------------------------------------------------------------
@ meas_med3 - s0 = the median of s0, s1, s2: max(min(a, b), min(max(a, b), c)).
@   Changes s0..s3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_med3, %function
meas_med3:
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	ittt	gt
	vmovgt.f32	s3, s0
	vmovgt.f32	s0, s1
	vmovgt.f32	s1, s3		@ s0 = min(a, b), s1 = max(a, b)
	vcmpe.f32	s1, s2
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s1, s2		@ s1 = min(max(a, b), c)
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	lt
	vmovlt.f32	s0, s1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_copyw - copies r2 words from r0 to r1 (forward). Changes r0..r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_copyw, %function
meas_copyw:
	ldr	r3, [r0], #4
	str	r3, [r1], #4
	subs	r2, r2, #1
	bne	meas_copyw
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_rej_inc - the reject byte 0x2000000A + 1, at most 255. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_rej_inc, %function
meas_rej_inc:
	ldr	r1, =MS_REJ
	ldrb	r0, [r1]
	adds	r0, r0, #1
	cmp	r0, #255
	it	hi
	movhi	r0, #255
	strb	r0, [r1]
	bx	lr

	.ltorg

@ ============================================================================
@ own_fplan - r0 = frequency word (Hz) -> r0 = n, the DAC table entries of one period, r1 = k,
@   the signal periods in the 128 samples and their DFT bin, r3 = P = n d, d the TIM8 count (72 MHz) of one
@   DAC entry: the DAC makes 72 MHz / P exactly, and TIM1 counts k P / 64 (whole) a sample, so the
@   128 samples hold exactly k periods (S1.1). lyrc802 1.02.48: one rule for every frequency, the six
@   of the FREQ key included (fp_calc; it gives them the same n, k, P as before: 60 / 120 Hz n 150,
@   100 Hz / 1 kHz / 10 kHz n 180, 100 kHz n 36), kept in MF_FPF / MF_FPP / MF_FPNK so it is worked
@   out once per frequency. Changes r0..r3, r12.
@ ============================================================================
	.global	own_fplan
	.thumb_func
	.type	own_fplan, %function
own_fplan:
	ldr	r2, =OWN_FUNC
	cbz	r0, .Lfp_new		@ (0 marks an empty cache)
	ldr	r12, [r2, #MF_FPF]
	cmp	r12, r0
	bne	.Lfp_new
	ldrh	r0, [r2, #MF_FPNK]
	ldrh	r1, [r2, #MF_FPNK + 2]
	ldr	r3, [r2, #MF_FPP]
	bx	lr
.Lfp_new:
	push	{r4, lr}
	mov	r4, r0
	bl	fp_calc
	ldr	r2, =OWN_FUNC
	str	r4, [r2, #MF_FPF]
	str	r3, [r2, #MF_FPP]
	strh	r0, [r2, #MF_FPNK]
	strh	r1, [r2, #MF_FPNK + 2]
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ fp_calc - the plan of any frequency: r0 = f (clamped to 20 .. F_MAX_HZ) -> r0 = n, r1 = k, r3 = P.
@   k = the power of two at or above f / 4500, at most 16: 1 below 4.5 kHz, 4 at 10 kHz, 16 at 50 /
@   100 kHz (sampling 128 f / k at most 800 kS/s, the vendor's 100 kHz rate).
@   P must be a multiple of q = 64 / k (TIM1 count k P / 64 whole); of those the nearest to
@   72 MHz / f (either side, the nearer first) that has an n of fp_n. make eng: k 20 instead of 16
@   (f above 36 kHz): 32 different phases of the signal are sampled instead of 8, so its overtones
@   7, 9, 15, 17, 23, 25 no longer land on the measured bin, the first one that does is the 31st;
@   P a multiple of 16, for fp_n s = 32 (its test in j n mod s is the same). 20 Hz: P 3600000, n 180,
@   k 1; 10100 Hz: P 7120, n 178 (made 10112.4 Hz); 100 kHz: P 720, n 36, k 16. No plan within 200
@   tries (never: at most 11 for any whole Hz): the 1 kHz plan. Changes r2, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	fp_calc, %function
fp_calc:
.ifdef NEWENG
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
.else
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
.endif
	cmp	r0, #20
	it	lo
	movlo	r0, #20
	ldr	r1, =F_MAX_HZ
	cmp	r0, r1
	it	hi
	movhi	r0, r1
.ifdef NEWENG
	mov	r11, r0
.endif
	ldr	r4, =72000000
	add	r4, r4, r0, lsr #1
	udiv	r4, r4, r0		@ r4 = P0 = 72 MHz / f, rounded
	movw	r1, #4499
	add	r2, r0, r1
	movw	r1, #4500
	udiv	r2, r2, r1		@ f / 4500 rounded up
	cmp	r2, #16
	it	hi
	movhi	r2, #16
	movs	r5, #1			@ r5 = k
.Lfc_k:
	cmp	r5, r2
	bhs	.Lfc_q
	lsls	r5, r5, #1
	b	.Lfc_k
.Lfc_q:
	movs	r6, #64
	udiv	r6, r6, r5		@ r6 = q
	lsl	r10, r6, #1		@ r10 = s = 128 / k, the samples of one period (fp_n)
.ifdef NEWENG
	cmp	r5, #16
	bne	.Lfc_k20
	ldr	r0, =NE_RAM + NE_OPT
	ldr	r0, [r0]
	tst	r0, #1			@ eng.h NE_O_K16: as before
	bne	.Lfc_k20
	movs	r5, #20
	movs	r6, #16
	mov	r10, #32
.Lfc_k20:
	movs	r1, #0			@ r1 = what j n of the first image that lands must be at least:
	cmp	r5, #16			@   FP_IMG / f, FP_JN at most; 0 (s 16 and less, k 20): only the
	bhs	.Lfc_need		@   orders 1 .. 4 count
	cmp	r10, #32
	blo	.Lfc_need
	ldr	r1, =FP_IMG
	udiv	r1, r1, r11
	movw	r0, #FP_JN
	cmp	r1, r0
	it	hi
	movhi	r1, r0
.Lfc_need:
	mov	r11, r1
.endif
	udiv	r7, r4, r6
	mul	r7, r7, r6		@ r7 = Pa, the multiple of q at or below P0
	add	r8, r7, r6		@ r8 = Pb, the one above
	movs	r9, #200
.Lfc_try:
	sub	r0, r4, r7
	sub	r1, r8, r4
	cmp	r0, r1
	bhi	.Lfc_b			@ Pb nearer
	mov	r3, r7
	bl	fp_n
	cbnz	r0, .Lfc_ok
	sub	r7, r7, r6
	b	.Lfc_cnt
.Lfc_b:
	mov	r3, r8
	bl	fp_n
	cbnz	r0, .Lfc_ok
	add	r8, r8, r6
.Lfc_cnt:
	subs	r9, r9, #1
	bne	.Lfc_try
	movs	r0, #180		@ (never seen) the 1 kHz plan
	movs	r5, #1
	ldr	r3, =72000
.Lfc_ok:
	mov	r1, r5
.ifdef NEWENG
	add	sp, sp, #4
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}
.else
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}
.endif

@ fp_n - r3 = P, r10 = s (samples of one period) -> r0 = the largest n in 12 .. 180 dividing P with
@   d = P / n in 20 .. 65536 whose DAC step images do not alias onto the measured bin, 0 when there
@   is none. lyrc802 1.02.48 (custom-frequency notes, "Finding"): the zero-order hold repeats the
@   sine at (j n -+ 1) f, about 1 / (j n) of it; sampled s times a period such an image lands on the
@   bin when j n mod s is 0, 2 or s - 2 (measured 2026-12-20: n 32 at 10.1 kHz, s 32, read +330 ppm /
@   -0.18 deg). Orders j 1 .. 4 are checked (higher ones lie far up and are filtered: 10050 Hz,
@   n 128, read clean); at s 8 or 4 every even order lands for any n, so only the odd ones count
@   there. Changes r1, r2, r12.
	.thumb_func
	.type	fp_n, %function
fp_n:
	cmp	r3, #240
	blo	.Lfn_none		@ (also a Pa gone below 0)
.ifdef NEWENG
	cmp	r11, #0
	bne	.Lfm_new
.endif
	movs	r1, #20
	udiv	r0, r3, r1
	cmp	r0, #180
	it	hi
	movhi	r0, #180
.Lfn_loop:
	cmp	r0, #12
	blo	.Lfn_none
	udiv	r1, r3, r0		@ d
	mls	r2, r1, r0, r3
	cbnz	r2, .Lfn_down
	cmp	r1, #65536
	bhi	.Lfn_none		@ d only grows for smaller n
	movs	r1, #0			@ r1 = j, the image order
	movs	r12, #0			@ r12 = j n
.Lfn_j:
	adds	r1, r1, #1
	add	r12, r12, r0
	cmp	r1, #4
	bhi	.Lfn_out		@ no image of order 1 .. 4 lands on the bin: this n
	tst	r1, #1
	bne	.Lfn_chk
	cmp	r10, #8
	bls	.Lfn_j			@ an even order at s <= 8: lands for every n, not counted
.Lfn_chk:
	sub	r2, r10, #1
	and	r2, r12, r2		@ j n mod s
	cbz	r2, .Lfn_down
	cmp	r2, #2
	beq	.Lfn_down
	adds	r2, r2, #2
	cmp	r2, r10			@ j n mod s = s - 2
	beq	.Lfn_down
	b	.Lfn_j
.Lfn_down:
	subs	r0, r0, #1
	b	.Lfn_loop
.Lfn_none:
	movs	r0, #0
.Lfn_out:
	bx	lr
.ifdef NEWENG
@ The rule of k 1, 2 and 4 (2026-12-23): a capacitor's current does not shrink with the order of an image, only
@   the analog filter takes it (1 uF: the first at 15 kHz -23 %, 99 kHz -2.5 %, 260..650 kHz up to 0.3 %, over
@   700 kHz within 0.03 %). So the FIRST order that lands counts: at least 5 and j n >= r11. n from 180
@   down (the plans that were good stay), at k 1 then from FP_NMAX down to 181.
.Lfm_new:
	push	{r4, r5, lr}
	cmp	r5, #1			@ k 1: P / 64 (ticks of 144 MHz for one of 128 samples a period) must have a
	bne	.Lfm_begin		@   divisor in 225 .. 450, the ticks of a sample at 640 .. 320 kS/s, of which
	lsrs	r2, r3, #6		@   eng_isr.c ne_many averages so many into one; under 450 it is one itself
	cmp	r2, #450
	blo	.Lfm_begin
	movs	r0, #225
.Lfm_many:
	udiv	r1, r2, r0
	mls	r1, r1, r0, r2
	cbz	r1, .Lfm_begin
	adds	r0, r0, #1
	cmp	r0, #450
	bls	.Lfm_many
	b	.Lfm_none
.Lfm_begin:
	movs	r4, #12			@ r4 = the smallest n of this pass
	movs	r1, #20
	udiv	r0, r3, r1
	cmp	r0, #180
	it	hi
	movhi	r0, #180
.Lfm_loop:
	cmp	r0, r4
	blo	.Lfm_pass
	udiv	r1, r3, r0
	mls	r2, r1, r0, r3
	cbnz	r2, .Lfm_down
	cmp	r1, #65536
	bhi	.Lfm_pass
	movs	r1, #0			@ r1 = j, r12 = j n
	movs	r12, #0
	sub	lr, r10, #1
.Lfm_j:
	adds	r1, r1, #1
	add	r12, r12, r0
	add	r2, r12, #2
	and	r2, r2, lr		@ 0, 2 or 4: it lands
	cmp	r2, #4
	bhi	.Lfm_j
	tst	r2, #1
	bne	.Lfm_j			@ (ends at j = s at the latest)
	cmp	r1, #5
	blo	.Lfm_down
	cmp	r12, r11
	bhs	.Lfm_out
.Lfm_down:
	subs	r0, r0, #1
	b	.Lfm_loop
.Lfm_pass:
	cmp	r5, #1
	bne	.Lfm_none
	cmp	r4, #12
	bne	.Lfm_none		@ the second pass is through
	movs	r4, #181
	movs	r1, #20
	udiv	r0, r3, r1
	movw	r1, #FP_NMAX
	cmp	r0, r1
	it	hi
	movhi	r0, r1
	b	.Lfm_loop
.Lfm_none:
	movs	r0, #0
.Lfm_out:
	pop	{r4, r5, pc}
.endif

@ ----------------------------------------------------------------------------
@ own_fact - r0 = frequency word -> s0 = the frequency the DAC makes, 72 MHz / P (own_fplan;
@   exactly the word for the six of the FREQ key). Changes r0..r3, r12, s0, s1.
@ ----------------------------------------------------------------------------
	.global	own_fact
	.thumb_func
	.type	own_fact, %function
own_fact:
	push	{r4, lr}
	bl	own_fplan
	vmov	s0, r3
	vcvt.f32.u32	s0, s0
	vldr	s1, .Lfa_72m
	vdiv.f32	s0, s1, s0
	pop	{r4, pc}
	.p2align 2
.Lfa_72m:
	.float	72000000.0

@ ----------------------------------------------------------------------------
@ own_fcal - r0 = frequency word -> r0 / r1 = the calibrated frequencies A <= B (of fn_080090a4)
@   whose entries are blended, s0 = w, the weight of B (0: A alone). The six of the FREQ key: their
@   own entry (60 Hz the 100 Hz one, S2.12), w = 0. Any other: the frequency made (own_fact)
@   between two of fplan_cal, w = log2 (f / A) / log2 (B / A) (owner 2026-12-01: blend the two
@   nearest by log frequency); below 100 Hz the 100 Hz entry, 100 kHz made: that entry.
@   r2 = 1 for the five with an entry of their own; else (60 Hz too: the 100 Hz entry's open is
@   not its own) r2 = 0 and s3 = the frequency made (meas_publish's lead model, B2).
@   Changes r0..r3, r12, s0..s3.
@ ----------------------------------------------------------------------------
	.global	own_fcal
	.thumb_func
	.type	own_fcal, %function
own_fcal:
	push	{r4, r5, r6, lr}
	ldr	r3, =fplan_tab
.Lfk_next:
	ldr	r12, [r3]
	cmp	r12, #0
	beq	.Lfk_calc
	cmp	r12, r0
	beq	.Lfk_hit
	adds	r3, r3, #8
	b	.Lfk_next
.Lfk_hit:
	cmp	r0, #60
	bne	.Lfk_own
	vmov	s3, r0			@ 60 Hz: the leads of the 100 Hz entry scaled to 60 Hz
	vcvt.f32.u32	s3, s3
	ldr	r0, =fplan_cal
	ldr	r0, [r0]
	b	.Lfk_one
.Lfk_own:
	ldrb	r2, [r3, #7]
	ldr	r3, =fplan_cal
	ldr	r0, [r3, r2, lsl #2]
	movs	r2, #1			@ its own entry
	b	.Lfk_w0
.Lfk_calc:
	bl	own_fact
	vmov.f32	s3, s0		@ s3 = f made
	ldr	r4, =fplan_cal
	movs	r5, #0			@ r5 = index of A
	ldr	r0, [r4]
	vmov	s1, r0
	vcvt.f32.u32	s1, s1
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	bls	.Lfk_one		@ at or below 100 Hz: the 100 Hz entry
.Lfk_up:
	adds	r6, r5, #1
	cmp	r6, #5
	bhs	.Lfk_top
	ldr	r1, [r4, r6, lsl #2]	@ B
	vmov	s1, r1
	vcvt.f32.u32	s1, s1
	vcmpe.f32	s3, s1
	vmrs	APSR_nzcv, fpscr
	blo	.Lfk_pair
	mov	r5, r6
	b	.Lfk_up
.Lfk_top:
	ldr	r0, [r4, r5, lsl #2]	@ 100 kHz made (99999 Hz): its entry
	b	.Lfk_one
.Lfk_pair:
	ldr	r0, [r4, r5, lsl #2]	@ A
	push	{r0, r1}
	bl	meas_logw		@ w
	movs	r2, #0
	pop	{r0, r1}
	pop	{r4, r5, r6, pc}
.Lfk_one:
	movs	r2, #0
.Lfk_w0:
	mov	r1, r0
	movs	r3, #0
	vmov	s0, r3			@ w = 0
	pop	{r4, r5, r6, pc}

@ meas_logw - s3 = f, r0 = f_A, r1 = f_B (Hz, whole) -> s0 = w = log2 (f / f_A) / log2 (f_B / f_A), kept in 0..1 (log2 is
@   approximate near A). Also fcal_term. Changes r0, r1, s0..s2.
	.global	meas_logw
	.thumb_func
	.type	meas_logw, %function
meas_logw:
	push	{r4, lr}
	vpush	{s4, s5}
	vmov	s4, r0
	vmov	s0, r1
	vcvt.f32.u32	s4, s4
	vcvt.f32.u32	s0, s0
	vdiv.f32	s0, s0, s4
	bl	meas_log2
	vmov.f32	s5, s0
	vdiv.f32	s0, s3, s4
	bl	meas_log2
	vdiv.f32	s0, s0, s5
	vmov.f32	s1, #1.0
	vcmpe.f32	s0, s1
	vmrs	APSR_nzcv, fpscr
	it	gt
	vmovgt.f32	s0, s1
	vcmpe.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	it	lt
	vsublt.f32	s0, s0, s0
	vpop	{s4, s5}
	pop	{r4, pc}

@ meas_log2 - s0 = x > 0: s0 = log2 x (exponent + m (1.3466 - 0.3466 m), m the mantissa - 1;
@   within 0.005). Changes r0, r1, s0, s1, s2.
	.global	meas_log2
	.thumb_func
	.type	meas_log2, %function
meas_log2:
	vmov	r0, s0
	ubfx	r1, r0, #23, #8
	subs	r1, r1, #127
	bfc	r0, #23, #9
	orr	r0, r0, #0x3F800000
	vmov	s0, r0
	vmov.f32	s1, #1.0
	vsub.f32	s0, s0, s1	@ m
	vldr	s1, .Llg_a		@ 0.3466
	vldr	s2, .Llg_b		@ 1.3466
	vmls.f32	s2, s0, s1
	vmul.f32	s0, s0, s2
	vmov	s1, r1
	vcvt.f32.s32	s1, s1
	vadd.f32	s0, s0, s1
	bx	lr
	.p2align 2
.Llg_a:	.float	0.3466
.Llg_b:	.float	1.3466

@ ----------------------------------------------------------------------------
@ own_open_lim - fn_0800a030 (measure_33.s) from 0x0800A036 on (.ifdef OWN), r1 = the frequency
@   word: r0 = the open limit, 110000000 up to 1 kHz, else 110000000 / f * 1000: the vendor's
@   11000000 at 10 kHz and 1100000 at 100 kHz exactly, in between ~1 / f for a custom
@   frequency. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.global	own_open_lim
	.thumb_func
	.type	own_open_lim, %function
own_open_lim:
	ldr	r0, =110000000
	cmp	r1, #1000
	bls	.Lol_out
	cmp	r1, #0
	beq	.Lol_out
	udiv	r0, r0, r1
	mov	r1, #1000
	mul	r0, r0, r1
.Lol_out:
	bx	lr
	.ltorg

	.section .rodata.own.fplan,"a",%progbits
	.p2align 2
fplan_cal:
	.word	100, 120, 1000, 10000, 100000
	.macro	fp f, n, k, c
	.word	\f
	.short	\n
	.byte	\k, \c
	.endm
fplan_tab:
	fp	60, 150, 1, 0
	fp	100, 180, 1, 0
	fp	120, 150, 1, 1
	fp	1000, 180, 1, 2
	fp	10000, 180, 4, 3
	fp	100000, 36, 16, 4
	.word	0
	.section .text.own.meas,"ax",%progbits

@ ============================================================================
@ own_tim1_setup - S1.1: fn_08007e7c (measure_32.s) written again with one change, called by
@   fn_08007bdc at 0x08007C00 (.ifdef OWN). r0 = frequency (word 0x20001144); no result.
@   k and P of own_fplan; TIM1 0x40012C00 through fn_0800c33c, init_eleven_field_record and
@   fn_0800c590 with the period halfword (+4) = k P / 64 - 1 (= 144 MHz / (128 f / k) - 1 for
@   the six: 11250, 9375, 1125, 450, 180, 60 Hz 18750; the vendor has no - 1: the timer period
@   is AR + 1 ticks, so the vendor's 128 samples spanned 1.00089 periods at 1 kHz; here exactly
@   k periods of the frequency the DAC makes, also for a custom one), then the
@   channel block (0x70, 1, 1, 0) through fn_0800c504, as the vendor.
@   Revision 18e: the other four halfwords of that block (2, 5, 6, 7: CC3NE, CC3NP, OI3, OI3N)
@   are written 0; the vendor left them as the stack held them, so TIM1 CCEN and CTRL2 differed
@   between restart paths (the 2026-11-21 capture quoted in tests/test_own_dset.py: CTRL2 0
@   after the key path, 0x31920 after the direct change). TIM1 is left stopped at CNT 0
@   (fn_0800c590's EVTGEN UDGN); own_gen_start arms its trigger-mode start.
@ ============================================================================
	.global	own_tim1_setup
	.thumb_func
	.type	own_tim1_setup, %function
own_tim1_setup:
	push	{r4, r5, r6, lr}
	sub	sp, sp, #0x20
	bl	own_fplan
	mul	r4, r1, r3
	lsrs	r4, r4, #6		@ r4 = k P / 64: the TIM1 count of a sample, k periods in 128
	ldr	r6, =0x40012C00		@ TIM1
	mov	r0, r6
	bl	fn_0800c33c
	mov	r0, sp
	bl	init_eleven_field_record
	movs	r5, #0
	subs	r0, r4, #1		@ AR = k P / 64 - 1
	strh	r5, [sp, #6]
	strh	r5, [sp, #2]
	strh	r0, [sp, #4]
	strh	r5, [sp]
	mov	r1, sp
	mov	r0, r6
	bl	fn_0800c590
	movs	r0, #0x70
	strh	r0, [sp, #0x10]
	movs	r1, #1
	strh	r1, [sp, #0x12]
	strh	r1, [sp, #0x16]
	strh	r5, [sp, #0x18]
	strh	r5, [sp, #0x14]		@ 18e: halfword 2 (CC3NE) 0, not the stack's
	strh	r5, [sp, #0x1a]		@ halfword 5 (CC3NP) 0
	strh	r5, [sp, #0x1c]		@ halfword 6 (CTRL2 OI3) 0
	strh	r5, [sp, #0x1e]		@ halfword 7 (CTRL2 OI3N) 0
	add	r1, sp, #0x10
	mov	r0, r6
	bl	fn_0800c504
	add	sp, sp, #0x20
	pop	{r4, r5, r6, pc}

	.ltorg

@ ============================================================================
@ own_gen_start - revision 18f (B8): called by fn_08007bdc at 0x08007DE4 (measure_32.s, .ifdef
@   OWN) in place of set_or_clear_bit_0_0800c404(TIM1, 1), the TIM1 start before its MOE write;
@   r0, r1 as for that call, not used. fn_08007bdc is called only by fn_08009f10, after
@   own_dac_setup: by then the table is built, DMA2 channel 3 enabled with its first item already
@   in the DAC hold register, TIM8 set up and stopped at CNT 0 with MMSEL 010 and SMCTRL 0
@   (own_dac_setup), TIM1 set up and stopped at CNT 0 with CTRL2 MMSEL 000 and SMCTRL 0
@   (own_tim1_setup's RCC reset), and TIM5 counting since the program start (own_metro_setup).
@   1. TIM1 CTRL2 MMSEL 001 (fn_0800c6dc(TIM1, 0x10)): TIM1's TRGO is its counter enable
@      ("001: Enable - The TIMx_CTRL1.CNTEN bit is used as the trigger output (TRGO)", manual
@      11.4.3); TIM1 is stopped, so TRGO stays low and TIM8 sees no edge.
@   2. TIM8 SMCTRL = 0, then TIM8_SM_TIM1 (TSEL 000 = ITR0 = TIM1 for TIM8, manual table 11-3;
@      SMSEL 110, trigger mode): TIM8 waits for TIM1's enable. TIM8 is armed after own_tim1_setup,
@      whose EVTGEN UDGN of TIM1 (MMSEL 000 then) is a TRGO pulse ("000: Reset - When the
@      TIMx_EVTGEN.UDGN is set ... a TRGO pulse occurs", 11.4.3) that would start it.
@   3. TIM1 SMCTRL = 0, then TIM1_SM_GEN (MSMD, TSEL 000 = ITR0 = TIM5 for TIM1, SMSEL 110): the
@      next update of TIM5 starts TIM1 from CNT 0, and with MSMD that start is delayed "to allow a
@      perfect synchronization between the current timer (via TRGO) and its slaves" (11.4.4), so
@      TIM1 and TIM8 start counting on the same clock (12.3.14, "Start 2 timers synchronously":
@      master MMSEL 001, its SMSEL 110 and MSMD 1, slave TSEL 000 and SMSEL 110).
@   Each SMCTRL is written twice so that TSEL is written only while SMSEL is 000 ("These bits must
@   be changed only when not in use (e. g. TIMx_SMCTRL.SMSEL=000)", 11.4.4). There is no CNTEN
@   store: no CPU store sets the instant of the start. TIM5 updates lie 72 ticks of the 72 MHz
@   APB1 timer clock apart (144 HCLK, 36 APB1 clocks); the TIM8 period (PSC 1, 2 d ticks of 144
@   MHz: 16000, 8000, 800, 80 or 40 for the six) is a multiple of 4 HCLK, one APB1 clock, for an
@   even d (all six), so every DAC trigger lies at the same place in the APB1 clock that latches it
@   (manual 10.3.4, "3 APB1 clock cycles"); for an odd d (some custom frequencies) the pattern
@   alternates but is the same at every start. The TIM1 grid (CC3, the ADC triggers) starts on the same clock as the TIM8
@   grid (the DAC steps). Later TIM5 updates leave TIM1 as it is and TIM1's TRGO stays high, so
@   TIM8 sees no further edge (trigger mode: "only the start of the counter is controlled",
@   11.4.4). Interrupts are not masked: nothing here depends on the instruction time.
@   AAPCS: r0..r3 changed, r4 saved.
@ ============================================================================
	.global	own_gen_start
	.thumb_func
	.type	own_gen_start, %function
own_gen_start:
	push	{r4, lr}		@ r4 the TIM1 base across the call; lr for the call
	ldr	r4, =TIM1_BASE		@ r4 = TIM1 0x40012C00
	movs	r1, #TIM_MMS_EN		@ r1 = MMSEL 001 (bits 6:4 = 0x10)
	mov	r0, r4			@ r0 = TIM1
	bl	fn_0800c6dc		@ TIM1 CTRL2 MMSEL 001: TRGO = TIM1's counter enable (now 0)
	ldr	r2, =TIM8_BASE		@ r2 = TIM8 0x40013400
	movs	r3, #0			@ r3 = 0
	str	r3, [r2, #TIM_SMCTRL]	@ TIM8 slave mode off while TSEL is written
	movs	r3, #TIM8_SM_TIM1	@ r3 = TSEL 000 (ITR0 = TIM1), SMSEL 110
	str	r3, [r2, #TIM_SMCTRL]	@ TIM8 waits for the rising edge of TIM1's enable
	movs	r3, #0			@ r3 = 0
	str	r3, [r4, #TIM_SMCTRL]	@ TIM1 slave mode off while TSEL and MSMD are written
	movs	r3, #TIM1_SM_GEN	@ r3 = MSMD, TSEL 000 (ITR0 = TIM5), SMSEL 110
	str	r3, [r4, #TIM_SMCTRL]	@ TIM1 (and TIM8 with it) starts at the next TIM5 update
	pop	{r4, pc}		@ back to fn_08007bdc (its MOE write follows)

	.ltorg

@ ============================================================================
@ own_metro_setup - revision 18f (B8): TIM5 as the metronome, set up once per program start,
@   called by own_stg_87d4 (boot.s, start-up stage 10) before fn_080087d4; the clock of TIM5 is on
@   since fn_08008504 (RCC_APB1PCLKEN 0x8000003F, bit 3 TIM5EN, manual 6.3.9).
@   fn_0800c33c(TIM5): its RCC reset (APB1PRST bit 3, manual 6.3.6): reset values (SMCTRL 0,
@   CTRL2 0), also after a soft restart from an image that used TIM5 (18e: the DAC table timer).
@   A record (init_eleven_field_record: PSC 0, up-counting, CKD 0, bytes 8..14 0) with AR 71 to
@   fn_0800c590: PSC and AR written, EVTGEN UDGN loads them (its TRGO pulse, MMSEL 000 after the
@   reset, reaches no consumer: the DAC channel is off (own_stg_87d4 clears CH1EN first), TIM1
@   ITR0 acts only in a slave mode, and no other slave or ADC trigger selects TIM5, see
@   MEASUREMENT_FIX_DESIGN.md revision 18f). fn_0800c6dc(TIM5, 0x20): MMSEL 010, TRGO = update.
@   CTRL1 CNTEN set: TIM5 counts, one update every 72 ticks of the 72 MHz APB1 timer clock (1 us),
@   for as long as the program runs; nothing writes TIM5 again (own_gen_start only selects it as
@   TIM1's trigger). No argument, no result. AAPCS: r0..r3, r12 changed, r4 saved.
@ ============================================================================
	.global	own_metro_setup
	.thumb_func
	.type	own_metro_setup, %function
own_metro_setup:
	push	{r4, lr}		@ r4 the TIM5 base across the calls
	sub	sp, sp, #0x10		@ the timer record of fn_0800c590 (bytes 0..14)
	ldr	r4, =TIM5_BASE		@ r4 = TIM5 0x40000C00
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c33c		@ TIM5RST pulse: stopped, every register at its reset value
	mov	r0, sp			@ r0 = the record
	bl	init_eleven_field_record	@ PSC 0, mode 0, AR 0xFFFF, CKD 0, bytes 8..14 0
	movs	r0, #TIM5_METRO_AR	@ r0 = 71
	strh	r0, [sp, #4]		@ record AR = 71: 72 ticks per period
	mov	r1, sp			@ r1 = the record
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c590		@ PSC 0, AR 71, UDGN: both loaded, CNT 0
	movs	r1, #TIM_MMS_UPD	@ r1 = MMSEL 010 (bits 6:4 = 0x20)
	mov	r0, r4			@ r0 = TIM5
	bl	fn_0800c6dc		@ TIM5 CTRL2 MMSEL 010: TRGO = update
	ldr	r0, [r4, #TIM_CTRL1]	@ r0 = TIM5 CTRL1
	orr	r0, r0, #TIM_CNTEN	@ CNTEN
	str	r0, [r4, #TIM_CTRL1]	@ TIM5 counts from here on, never stopped
	add	sp, sp, #0x10		@ the record released
	pop	{r4, pc}		@ back to own_stg_87d4

	.ltorg

@ ============================================================================
@ own_dac_setup - S1.1: fn_08008814 (measure_32.s) written again with one change, called by
@   fn_08009f10 (0x08009F20) and fn_080087d4 (0x08008808) instead of it (.ifdef OWN).
@   r0 = frequency, s0 = amplitude (the level float); no result.
@   n and P of own_fplan; divisor 2.34 below 100 kHz, 2.1 from 100 kHz, as the vendor. The six of
@   the FREQ key keep the vendor's n (180, 36 at 100 kHz) except n = 150 at 120 Hz: TIM6 then
@   counts 72e6 / 120 / 150 = 4000 exactly (AR 3999), where the vendor's 72e6 / 120 / 180 = 3333
@   (truncated) gave 120.012 Hz; and n = 150 at 60 Hz (S2.12): AR 7999, exactly 60.0000 Hz. A
@   custom frequency makes 72 MHz / P exactly (TIM6 AR = P / n - 1). The table 0x20005120
@   (room for 180 halfwords) holds one period (lyrc802 idea 2: M = 1, 2 or 4 periods where
@   own_dac_null needs them, so the DMA2 ch3 interrupt comes once per M periods; DMA count N = M n,
@   TIM8 AR still P / n - 1). Table entry i = (short)(sin(2 pi i / n) * 2047.5 * amplitude / divisor + bias float
@   0x2000113C * 620.0 + 2047.5); DMA2 ch3 0x40020430 (0x40007408 DAC_DR12CH1, the table, 0x10,
@   n, 0, 0x80, 0x100, 0x400, 0x20, 0x2000, 0), set_or_clear_bits(block, 2, 1), enabled;
@   fn_0800ad68(0x3A, 0, 0, 1); TIM6 0x40001000 with period P / n - 1, fn_0800c6dc(
@   TIM6, 0x20), set_or_clear_bit_0_0800c404(TIM6, 1): the vendor's sequence.
@   Port of zombu4's revision 18e / 18f (798d778, lyrc802 2026): the table's timer is TIM8
@   (0x40013400) instead of TIM6, so that TIM1 and the table start on the same clock at a TIM5
@   update (own_gen_start, own_metro_setup). Changes against the sequence above: (1) at entry
@   fn_0800c33c(TIM8) (APB2PRST bit 13, manual 6.3.5): TIM8 stops, so no DAC trigger and no DMA
@   request comes while the table is rebuilt and DMA2 channel 3 is set up again; (2) after the
@   table, entry 0 is written to DAC_DR12CH1, so the TRGO pulse of fn_0800c590's EVTGEN UDGN (MMSEL
@   000 after the reset, manual 11.4.3) puts entry 0 out and its DMA request loads entry 0 again:
@   the DAC holds the table's midpoint until the start; (3) TIM8 MMSEL 010, left stopped with
@   SMCTRL 0 (no CNTEN): own_gen_start starts it with TIM1. DAC_CTRL T1SEL 001 (TIM8 TRGO,
@   periph_34.s 0x080087DA). TIM8 counts the 144 MHz TIM1/8 clock; with PSC 1 it counts 72 MHz as
@   TIM6 did, so AR = d - 1 = P / n - 1 is unchanged for every plan (own_fplan, d up to 65536;
@   zombu4's PSC 0 with AR 2 d - 1 would overflow 16 bits for d > 32768). From the start on, TIM8
@   update j (j >= 1) puts entry j - 1 out.
@   OCAL_LEVEL (zombu4's revision 7, ported): the amplitude is ocal_damp_now's test amplitude
@   when it gives one (only under OCAL_LOCK on screen 1, no calibration, not powered off), else
@   the level float; every entry is clamped to 0..4095 (usat; the normal levels never reach it),
@   and ocal_dac_note gets the amplitude used and the clamp count.
@   Idea 2 (lyrc802 2026): after the table, own_dac_null repeats the period M times where it fits
@   and moves single entries by one code so that the harmonics and DAC images that fold onto the
@   measured bin cancel (every plan; one period where k is 1: 1 kHz / 100 / 120 / 60 Hz).
@ ============================================================================
@ meas_restart_dac - for ocal.s (which calls no vendor routine): fn_08009f10, the DAC table
@   rebuilt (own_dac_setup), the ADCs re-initialised, the measurement restarted (the marker
@   0x200011FC cleared: meas_watch applies a settle of kind 0). Main loop only (ocal_step,
@   h_ocal_level), as the key paths and LCR_SET call it. AAPCS.
@ ============================================================================
	.global	meas_restart_dac
	.thumb_func
	.type	meas_restart_dac, %function
meas_restart_dac:
	b.w	fn_08009f10

	.global	own_dac_setup
	.thumb_func
	.type	own_dac_setup, %function
own_dac_setup:
.ifdef NEWENG				@ make eng: the generator is about to change while the capture still runs
	push	{r0-r3, r12, lr}
	vpush	{s0-s15}
	movs	r0, #26			@ eng.h NE_MS_SET
	bl	ne_change
	vpop	{s0-s15}
	pop	{r0-r3, r12, lr}
.endif
	push	{r4, r5, r6, r7, r8, lr}
	vpush	{d8, d9}
	sub	sp, sp, #0x40
	mov	r8, r0			@ the frequency across the call
	bl	lvl_apply		@ s0 = the level, limited by the part (view.s)
	vmov.f32	s16, s0		@ the level float across the call
	ldr	r0, .Lds_tim8		@ TIM8, the table's timer (18f port)
	bl	fn_0800c33c		@ its RCC reset (APB2PRST bit 13): stopped, no more DAC trigger
	bl	meas_c8low
	bl	ocal_damp_now		@ r0 = the OCAL_LEVEL test amplitude (f32 bits) or 0 (ocal.s)
	str	r0, [sp, #0x38]		@ the amplitude used, for ocal_dac_note (0 = the level float)
	cbz	r0, .Lds_lvl
	vmov	s16, r0			@ the test amplitude replaces the level float
.Lds_lvl:
	movs	r0, #0
	str	r0, [sp, #0x3c]		@ entries clamped to 0..4095
	vmov.f32	s0, s16
	mov	r0, r8
	vldr	s1, .Lds_234		@ 2.34 below 100 kHz
	movw	r1, #0x86A0
	movt	r1, #1			@ 100000
	cmp	r0, r1
	blo	.Lds_n
	vldr	s1, .Lds_21		@ 2.1 from 100 kHz (as the vendor)
.Lds_n:
	bl	own_fplan		@ (s0, the amplitude, and s1 kept)
	mov	r4, r0			@ r4 = n of the frequency plan
	str	r1, [sp, #0x34]		@ k, for own_dac_null
	mov	r8, r3			@ r8 = P
	movs	r5, #0			@ r5 = i
	vdiv.f32	s16, s0, s1	@ s16 = amplitude / divisor
	vldr	s18, .Lds_2pi
	vldr	s17, .Lds_2047
	ldr	r6, .Lds_d7c		@ 0x20000D7C
	vldr	s19, .Lds_620
	ldr	r7, .Lds_tab		@ 0x20005120, halfword table
.Lds_fill:
	vmov	s0, r5
	vcvt.f32.s32	s0, s0
	vmul.f32	s1, s0, s18
	vmov	s0, r4
	vcvt.f32.s32	s2, s0
	vdiv.f32	s0, s1, s2	@ 2 pi i / n
	bl	sine_radians
	vmul.f32	s0, s0, s17
	vldr	s1, [r6, #0x3c0]	@ bias float 0x2000113C
	vmul.f32	s0, s0, s16
	vmla.f32	s0, s1, s19
	vadd.f32	s0, s0, s17
	vcvt.s32.f32	s0, s0
	vmov	r0, s0
	usat	r1, #12, r0		@ the DAC's codes 0..4095 (an out-of-range value saturates)
	cmp	r1, r0
	beq	.Lds_inr
	ldr	r2, [sp, #0x3c]
	adds	r2, r2, #1
	str	r2, [sp, #0x3c]		@ one more clamped entry
.Lds_inr:
	strh	r1, [r7, r5, lsl #1]
	adds	r5, r5, #1
	cmp	r5, r4
	blt	.Lds_fill
	mov	r0, r7
	mov	r1, r4
	ldr	r2, [sp, #0x34]
	bl	own_dac_null		@ idea 2: M periods, cancel what folds onto the bin
	str	r0, [sp, #0x34]		@ N, the DMA count (r4 keeps n for the timer)
	ldr	r0, [sp, #0x38]
	ldr	r1, [sp, #0x3c]
	bl	ocal_dac_note		@ OCS_DUSED, OCS_DCLAMP for OCAL_RAW (ocal.s)
	ldrh	r0, [r7]		@ 18f port: table entry 0 (r7 = the table)
	ldr	r1, .Lds_dac		@ 0x40007408 DAC_DR12CH1
	str	r0, [r1]		@ the hold register: TIM8's UDGN trigger below puts it out
	ldr	r6, .Lds_ch3		@ 0x40020430, DMA2 channel 3
	mov	r0, r6
	bl	fn_0800864c
	ldr	r0, .Lds_dac		@ 0x40007408
	strd	r0, r7, [sp]
	add	r1, sp, #8
	movs	r0, #0x10
	ldr	r2, [sp, #0x34]		@ N = M n entries (own_dac_null)
	movs	r5, #0
	stm	r1, {r0, r2, r5}
	movs	r0, #0x80
	str	r0, [sp, #0x14]
	lsls	r0, r0, #1		@ 0x100
	str	r0, [sp, #0x18]
	lsls	r0, r0, #2		@ 0x400
	str	r0, [sp, #0x1c]
	movs	r0, #0x20
	str	r0, [sp, #0x20]
	lsls	r0, r0, #8		@ 0x2000
	strd	r0, r5, [sp, #0x24]
	mov	r1, sp
	mov	r0, r6
	bl	fn_08008794
	movs	r2, #1
	movs	r1, #2
	mov	r0, r6
	bl	set_or_clear_bits
	movs	r1, #1
	mov	r0, r6
	bl	fn_08008770
	movs	r0, #0x3a
	strb	r0, [sp, #0x3c]
	strb	r5, [sp, #0x3d]
	strb	r5, [sp, #0x3e]
	movs	r0, #1
	strb	r0, [sp, #0x3f]
	add	r0, sp, #0x3c
	bl	fn_0800ad68
	add	r0, sp, #0x2c
	bl	init_eleven_field_record
	movs	r0, #1
	strh	r0, [sp, #0x2c]		@ record PSC 1: TIM8 counts 72 MHz, as TIM6 did
	udiv	r0, r8, r4
	subs	r0, r0, #1
	strh	r0, [sp, #0x30]		@ TIM8 period: d - 1 = P / n - 1
	ldr	r4, .Lds_tim8		@ 0x40013400
	strh	r5, [sp, #0x32]
	strh	r5, [sp, #0x2e]
	add	r1, sp, #0x2c
	mov	r0, r4
	bl	fn_0800c590
	movs	r1, #0x20
	mov	r0, r4
	bl	fn_0800c6dc		@ MMSEL 010: TRGO = update; TIM8 stays stopped (own_gen_start)
	add	sp, sp, #0x40
	vpop	{d8, d9}
	pop	{r4, r5, r6, r7, r8, pc}
	.p2align 2
.Lds_234:
	.word	0x4015C28F		@ 2.34
.Lds_21:
	.word	0x40066666		@ 2.1
.Lds_2pi:
	.word	0x40C90FDB		@ 2 pi
.Lds_2047:
	.word	0x44FFF000		@ 2047.5
.Lds_d7c:
	.word	0x20000D7C
.Lds_620:
	.word	0x441B0000		@ 620.0
.Lds_tab:
.ifdef NEWENG
	.word	NE_DAC
.else
	.word	0x20005120
.endif
.Lds_ch3:
	.word	0x40020430
.Lds_dac:
	.word	0x40007408
.Lds_tim8:
	.word	TIM8_BASE

@ ============================================================================
@ own_dac_null - idea 2 (lyrc802 2026), called by own_dac_setup after the table: r0 = the table
@   (n halfwords, one period), r1 = n, r2 = k of own_fplan -> r0 = N, the entries the table now holds.
@   The ADC takes q = 128 / k samples a period (q a power of two). A table bin b (b f0) aliases onto
@   the measured DFT bin k when b = q m +- 1 (the harmonics), and the zero-order hold repeats every
@   bin at n f0 +- b (the first images), so b also counts when (n - b) or (n + b) = +-1 mod q.
@   (owner 2026-12-15, notes/dac-multiperiod.md; k 1 plans too: at 1 kHz / 100 / 60 Hz the images 51,
@   53, 75, 77 fold, at 120 Hz 21, 23, but no harmonic.)
@   1. Targets: every b in 2 .. n / 2 that counts (above), at most 32 (the most any plan needs); none:
@      the table is left as it is, N = n.
@   2. M periods: M = 4, 2 or 1, the largest that divides k with M n <= 180 (the buffer); entries
@      n .. M n - 1 copy the period, N = M n. Each 128-sample half holds k / M whole tables, so the
@      components at fractions of f0 that the moves below add land on other DFT bins, never on k.
@      Target h = M b, S_h = sum_i (t_i - 2048) e^(-2 pi j h i / N).
@   3. Greedy passes (at most 6, until one moves nothing) over the entries not moved yet: with c, s =
@      cos, sin (2 pi h i / N) and G = sum_h (Re S_h c - Im S_h s), moving entry i by d changes
@      sum_h |S_h|^2 by 2 d G + T (T targets), so d = -1 for G > 0, +1 for G < 0 when |G| > T / 2,
@      unless the entry would leave 0..4095; then S_h += d (c - j s). Each entry moves at most once:
@      the table stays within 1 code of own_dac_setup's rule (repeated).
@   Python (scratchpad mp6 / mp9), worst harmonic / worst image spur (the image weighted by the hold's
@   sinc, analog filter unknown) at 0.2 V: 100 kHz 1047 / 169 (rule) -> 77 / 33; 10 kHz 616 / 137 ->
@   128 / 51; 33,333 Hz 1127 / 498 -> 169 / 82.
@   About N T 7 x 2 sine_radians calls: ~25 ms at most (n 172, T 32), 100 kHz ~4 ms. AAPCS.
@   Frame: +0x000 S_h (re, im) x 32, +0x100 (c, s) of entry i x 32, +0x200 h x 32 halfwords,
@   +0x240 moved bits (6 words, 192 entries).
@ ============================================================================
	.equ	DN_CS,		0x100
	.equ	DN_H,		0x200
	.equ	DN_MV,		0x240
	.equ	DN_FRAME,	0x258
	.equ	DN_TMAX,	32
	.thumb_func
	.type	own_dac_null, %function
own_dac_null:
.ifdef NEWENG
	cmp	r1, #180		@ a longer table: steps this fine need no cancelling (and the frame holds 192)
	itt	hi
	movhi	r0, r1
	bxhi	lr
.endif
	push	{r3, r4, r5, r6, r7, r8, r9, r10, r11, lr}
	vpush	{s16-s23}
	sub	sp, sp, #DN_FRAME
	mov	r4, r0			@ r4 = the table
	mov	r5, r1			@ r5 = n (N after the targets)
	movs	r0, #128
	udiv	r12, r0, r2		@ r12 = q, ADC samples a period
.ifdef NEWENG
	cmp	r2, #20			@ k 20: bin b folds when 20 b = +-20 mod 128, b = +-1 mod 32
	it	eq
	moveq	r12, #32
.endif
	lsrs	r3, r5, #1		@ r3 = n / 2
	movs	r0, #0
	mov	r1, sp
	movs	r6, #DN_FRAME / 4
.Ldn_clr:
	str	r0, [r1], #4		@ the frame to 0 (S_h, moved bits)
	subs	r6, r6, #1
	bne	.Ldn_clr
	movs	r9, #0			@ r9 = T
	sub	r11, r12, #1		@ r11 = q - 1 (mask)
	movs	r8, #2			@ r8 = b
	add	r10, sp, #DN_H
.Ldn_b:
	cmp	r8, r3
	bhi	.Ldn_bend
	mov	r0, r8
	bl	.Ldn_pm
	beq	.Ldn_take		@ a harmonic that folds
	sub	r0, r5, r8
	bl	.Ldn_pm
	beq	.Ldn_take		@ its image n - b folds
	add	r0, r5, r8
	bl	.Ldn_pm
	bne	.Ldn_bnext		@ nor n + b
.Ldn_take:
	strh	r8, [r10, r9, lsl #1]	@ b (x M below)
	adds	r9, r9, #1
	cmp	r9, #DN_TMAX
	bhs	.Ldn_bend
.Ldn_bnext:
	adds	r8, r8, #1
	b	.Ldn_b
.Ldn_bend:
	cmp	r9, #0
	beq	.Ldn_out		@ nothing folds: the table as it is, N = n
	movs	r6, #4			@ r6 = M
.Ldn_m:
	subs	r0, r6, #1
	tst	r2, r0
	bne	.Ldn_mlo		@ M does not divide k (a power of two)
	mul	r0, r5, r6
	cmp	r0, #180
	bls	.Ldn_mok
.Ldn_mlo:
	lsrs	r6, r6, #1
	cmp	r6, #1
	bhi	.Ldn_m
.Ldn_mok:
	mul	r7, r5, r6		@ r7 = N = M n
	mov	r0, r5
.Ldn_cp:
	cmp	r0, r7
	bhs	.Ldn_cpe
	sub	r1, r0, r5
	ldrh	r1, [r4, r1, lsl #1]
	strh	r1, [r4, r0, lsl #1]	@ the period again
	adds	r0, r0, #1
	b	.Ldn_cp
.Ldn_cpe:
	movs	r0, #0
.Ldn_hm:
	ldrh	r1, [r10, r0, lsl #1]
	muls	r1, r6, r1
	strh	r1, [r10, r0, lsl #1]	@ h = M b, the bin in the N-entry table
	adds	r0, r0, #1
	cmp	r0, r9
	blo	.Ldn_hm
	mov	r5, r7			@ r5 = N from here on
	mov	r6, r9			@ r6 = T
.Ldn_hend:
	vldr	s0, .Ldn_2pi
	vmov	s1, r5
	vcvt.f32.u32	s1, s1
	vdiv.f32	s16, s0, s1	@ s16 = 2 pi / n
	vmov	s0, r6
	vcvt.f32.u32	s0, s0
	vmov.f32	s1, #0.5
	vmul.f32	s17, s0, s1	@ s17 = T / 2
	movs	r7, #0			@ S_h of the table
.Ldn_si:
	ldrh	r0, [r4, r7, lsl #1]
	sub	r0, r0, #2048
	vmov	s19, r0
	vcvt.f32.s32	s19, s19	@ s19 = t_i - 2048
	movs	r8, #0
.Ldn_sh:
	add	r0, sp, #DN_H
	ldrh	r0, [r0, r8, lsl #1]
	bl	.Ldn_cs
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s0, s19, s20	@ re += t c
	vmls.f32	s1, s19, s21	@ im -= t s
	vstr	s0, [r0]
	vstr	s1, [r0, #4]
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_sh
	adds	r7, r7, #1
	cmp	r7, r5
	blo	.Ldn_si
	mov	r10, #6			@ r10 = passes left
.Ldn_pass:
	movs	r9, #0			@ r9 = entries moved in this pass
	movs	r7, #0			@ r7 = i
.Ldn_i:
	add	r0, sp, #DN_MV
	lsrs	r1, r7, #5
	ldr	r2, [r0, r1, lsl #2]
	and	r3, r7, #31
	lsrs	r2, r2, r3
	tst	r2, #1
	bne	.Ldn_next		@ moved before
	movs	r0, #0
	vmov	s18, r0			@ s18 = G
	movs	r8, #0
.Ldn_g:
	add	r0, sp, #DN_H
	ldrh	r0, [r0, r8, lsl #1]
	bl	.Ldn_cs
	add	r0, sp, #DN_CS
	add	r0, r0, r8, lsl #3
	vstr	s20, [r0]		@ c, s kept for the update
	vstr	s21, [r0, #4]
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s18, s0, s20	@ + re S c
	vmls.f32	s18, s1, s21	@ - im S s
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_g
	vabs.f32	s0, s18
	vcmpe.f32	s0, s17
	vmrs	APSR_nzcv, fpscr
	bls	.Ldn_next		@ |G| <= T / 2: no gain
	mov	r11, #1			@ r11 = d
	vcmpe.f32	s18, #0
	vmrs	APSR_nzcv, fpscr
	it	gt
	rsbgt	r11, r11, #0
	ldrh	r0, [r4, r7, lsl #1]
	add	r0, r0, r11
	usat	r1, #12, r0
	cmp	r1, r0
	bne	.Ldn_next		@ it would leave 0..4095
	strh	r0, [r4, r7, lsl #1]
	add	r0, sp, #DN_MV
	lsrs	r1, r7, #5
	ldr	r2, [r0, r1, lsl #2]
	and	r3, r7, #31
	movs	r12, #1
	lsl	r12, r12, r3
	orr	r2, r2, r12
	str	r2, [r0, r1, lsl #2]	@ moved
	adds	r9, r9, #1
	vmov	s19, r11
	vcvt.f32.s32	s19, s19
	movs	r8, #0
.Ldn_u:
	add	r0, sp, #DN_CS
	add	r0, r0, r8, lsl #3
	vldr	s2, [r0]
	vldr	s3, [r0, #4]
	add	r0, sp, r8, lsl #3
	vldr	s0, [r0]
	vldr	s1, [r0, #4]
	vmla.f32	s0, s19, s2	@ re += d c
	vmls.f32	s1, s19, s3	@ im -= d s
	vstr	s0, [r0]
	vstr	s1, [r0, #4]
	adds	r8, r8, #1
	cmp	r8, r6
	blo	.Ldn_u
.Ldn_next:
	adds	r7, r7, #1
	cmp	r7, r5
	blo	.Ldn_i
	cmp	r9, #0
	beq	.Ldn_out		@ a pass that moved nothing
	subs	r10, r10, #1
	bne	.Ldn_pass
.Ldn_out:
	mov	r0, r5			@ N
	add	sp, sp, #DN_FRAME
	vpop	{s16-s23}
	pop	{r3, r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ .Ldn_pm - r0 = x, r11 = q - 1: Z set when x mod q is 1 or q - 1 (x = +-1 mod q). Changes r0.
.Ldn_pm:
	and	r0, r0, r11
	cmp	r0, #1
	it	ne
	cmpne	r0, r11
	bx	lr

@ .Ldn_cs - r0 = h, r5 = N, r7 = i, s16 = 2 pi / N -> s20 = cos, s21 = sin of 2 pi ((h i) mod N) / N.
@   Changes r0, r1, s0..s3, s22.
.Ldn_cs:
	push	{lr}
	mul	r0, r0, r7
	udiv	r1, r0, r5
	mls	r0, r1, r5, r0		@ (h i) mod n
	vmov	s0, r0
	vcvt.f32.u32	s0, s0
	vmul.f32	s22, s0, s16	@ x
	vmov.f32	s0, s22
	bl	sine_radians
	vmov.f32	s21, s0		@ sin x
	vldr	s0, .Ldn_hpi
	vadd.f32	s0, s0, s22
	bl	sine_radians
	vmov.f32	s20, s0		@ cos x = sin (x + pi / 2)
	pop	{pc}
	.p2align 2
.Ldn_2pi:
	.word	0x40C90FDB		@ 2 pi
.Ldn_hpi:
	.word	0x3FC90FDB		@ pi / 2

@ ============================================================================
@ own_freq_step - S2.12: the frequency step of fn_0800d940 mode 0, entered by b.w at 0x0800D97A
@   (src/ui_42.s, .ifdef OWN) with r0 = step, r2 = 0x2000057C and {r4, r5, r6, r7} pushed by
@   fn_0800d940 (ui_42.s 542-545). The word 0x20001144 steps through freq_cycle, both directions
@   wrapping as the vendor's (up 60 -> 100 -> 120 -> 1000 -> 10000 -> 100000 -> 60; down the
@   reverse, 100000 -> 10000 -> 1000 -> 120 -> 100 -> 60 -> 100000), with the custom frequency
@   set last (MF_CUST, view.s vw_fed*; one, until power-off; owner 2026-12-01) sorted in: the
@   next above (up) / below (down) the frequency now, around; step 0: no change. Then the vendor's exit .L0800da38: pop {r4, r5, r6, r7}, b.w fn_08009f10
@   (the measurement restarts at the new frequency).
@ ============================================================================
@ own_level_step - the same for the level (mode 1, b.w at 0x0800D9DC): level_cycle with the custom
@   level (MF_CUSTL); with the offset on level_cycleo and at most 0.35 V; a capacitor: at most lvl_ulim. Positive floats order as their bits.
@ ============================================================================
	.global	own_level_step
	.thumb_func
	.type	own_level_step, %function
own_level_step:
	push	{r0, lr}
	addw	r4, r2, #VB_LEVEL
	bl	lvl_shown
.ifdef NEWENG
	ldr	r5, [sp]
	cmp	r5, #0
	ble	1f			@ down
	mov	r5, r0
	bl	lvl_rel			@ up on a CERAMIC / FILM held at 0.2 V: known to stand it, back to the
	cmp	r0, #0			@   level set, no step
	mov	r0, r5
	beq	1f
	movs	r0, #0
	str	r0, [sp]
	ldr	r0, =OWN_LVL
	ldr	r0, [r0, #LV_SET]
1:
.endif
	str	r0, [r4]		@ from the level shown
	ldr	r5, =OWN_LVL
	movs	r0, #0
	str	r0, [r5, #LV_EFF]	@ a level set (lvl_apply)
	bl	lvl_ulim		@ r0 = the limit
	ldr	r1, =F_LVL035
	ldr	r3, =level_cycle
	cmp	r0, r1
	it	eq
	addeq	r3, r3, #level_cycleo - level_cycle
	it	lo
	addlo	r3, r3, #level_cyclec - level_cycle
	ldr	r6, =OWN_FUNC
	ldr	r6, [r6, #MF_CUSTL]	@ r6 = the custom level (0 none)
	cmp	r6, r0
	it	hi
	movhi	r6, #0
	mov	r2, r4
	pop	{r0, lr}
	b	.Lfs_step

	.global	own_freq_step
	.thumb_func
	.type	own_freq_step, %function
own_freq_step:
	ldr	r3, =OWN_FUNC
	ldr	r6, [r3, #MF_CUST]	@ r6 = the custom frequency (0 none)
	ldr	r3, =freq_cycle
	addw	r2, r2, #VB_FREQ
.Lfs_step:				@ r2 = the word, r3 = its cycle (6 words, 0: none), r6 = the custom one
	ldr	r1, [r2]		@ r1 = the value now
	cmp	r0, #0
	beq	.Lfs_out		@ step 0
	movs	r4, #0			@ down: r4 = the largest below, r5 = the largest
	movs	r5, #0
	cmp	r0, #0
	bgt	.Lfs_upi
	b	.Lfs_go
.Lfs_upi:
	mov	r4, #-1			@ up: r4 = the smallest above, r5 = the smallest
	mov	r5, #-1
.Lfs_go:
	movs	r7, #0
.Lfs_c:
	cmp	r7, #6
	ite	lo
	ldrlo	r12, [r3, r7, lsl #2]
	movhs	r12, r6
	cmp	r12, #0
	beq	.Lfs_n
	cmp	r0, #0
	blt	.Lfs_d
	cmp	r12, r5
	it	lo
	movlo	r5, r12
	cmp	r12, r1
	bls	.Lfs_n
	cmp	r12, r4
	it	lo
	movlo	r4, r12
	b	.Lfs_n
.Lfs_d:
	cmp	r12, r5
	it	hi
	movhi	r5, r12
	cmp	r12, r1
	bhs	.Lfs_n
	cmp	r12, r4
	it	hi
	movhi	r4, r12
.Lfs_n:
	adds	r7, r7, #1
	cmp	r7, #7
	blo	.Lfs_c
	cmp	r0, #0
	ite	gt
	addgt	r12, r4, #1		@ up: none above (r4 still all ones) -> 0
	movle	r12, r4			@ down: none below -> 0
	cmp	r12, #0
	it	eq
	moveq	r4, r5			@ none past it: around
	str	r4, [r2]
.Lfs_out:
	pop	{r4, r5, r6, r7}
	b.w	fn_08009f10

@ ----------------------------------------------------------------------------
@ meas_bias_wait - S4.4, the bias transient (built with the DC-midpoint rule; the
@   count limit BIAS_LIM and the time bound BIAS_MAX_MS are [J], marked for M6). After a bias change
@   (MF_BIASP != 0, set by meas_watch) a window is published only when the DC midpoints of ADC1 and
@   ADC2 (halfwords 0x200011D0 / 0x200011D8, written by fn_08007fd4 / fn_08007f38 for the
@   acquisition that closed the window) each differ by at most BIAS_LIM counts from those at the
@   previous window close (steady over two windows), or once BIAS_MAX_MS have passed since the
@   change. Returns r0 = 1 for a window not to be published (its midpoints kept in MF_BMID for the
@   next close, MF_BIASP = 2), r0 = 0 to publish (MF_BIASP = 0). Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_bias_wait, %function
meas_bias_wait:
	push	{r6, lr}
	ldr	r6, =OWN_FUNC
	ldr	r0, [r6, #MF_BIASP]
	cmp	r0, #0
	beq	.Lbw_ret		@ r0 = 0: no transient pending
	ldrh	r1, [r5, #VB_MIDV]
	ldrh	r2, [r5, #VB_MIDI]
	orr	r1, r1, r2, lsl #16	@ r1 = the midpoints of this close
	cmp	r0, #2
	bne	.Lbw_keep		@ the first close after the change: nothing to compare with
	ldr	r2, [r6, #MF_BMID]
	uxth	r0, r1
	uxth	r3, r2
	subs	r0, r0, r3
	it	mi
	rsbmi	r0, r0, #0		@ |delta V midpoint|
	push	{r0, r1}
	bl	ocal_bias_limit		@ S4.4 limit: BIAS section, default 4 = BIAS_LIM (r0, r1)
	mov	r12, r0
	pop	{r0, r1}
	cmp	r0, r12
	bhi	.Lbw_keep
	lsrs	r0, r1, #16
	lsrs	r3, r2, #16
	subs	r0, r0, r3
	it	mi
	rsbmi	r0, r0, #0		@ |delta I midpoint|
	push	{r0, r1}
	bl	ocal_bias_limit		@ S4.4 limit: BIAS section, default 4 = BIAS_LIM (r0, r1)
	mov	r12, r0
	pop	{r0, r1}
	cmp	r0, r12
	bls	.Lbw_done		@ both steady over two windows
.Lbw_keep:
	str	r1, [r6, #MF_BMID]
	movs	r0, #2
	str	r0, [r6, #MF_BIASP]
	ldr	r0, [r6, #MF_BT0]
	ldr	r1, =MS_TICK
	ldr	r1, [r1]
	subs	r0, r1, r0		@ ms since the change (unsigned difference)
	ldr	r1, =BIAS_MAX_MS
	cmp	r0, r1
	bhs	.Lbw_done		@ the time bound: published from now on
	movs	r0, #1
	pop	{r6, pc}
.Lbw_done:
	movs	r0, #0
	str	r0, [r6, #MF_BIASP]
.Lbw_ret:
	pop	{r6, pc}

@ ----------------------------------------------------------------------------
@ meas_comp - stage 4 on screens 1 and 2: S4.1, the complex open / short compensation, with
@   S4.2 option (K) (D11 = (K), computed per reading, 0 RAM). r7 = the user-table
@   entry of the frequency and level (fn_080090a4: type t at +4 t, its phase at +0x2D0 + 4 t),
@   s16 / s17 = Re / Im Zbar.
@   - Zs = |t0| e^(j theta0) (type 0 is stored raw). |t0| or theta0 not finite, or |theta0| > 180:
@     r0 = 0 (the stage-1 chain);
@   - Zo = (t11 + |t0|) e^(j theta11) (type 11 is stored as |Zm| - |Zs| of its time). The open is
@     unusable, and the compensation short-only (Zdut = Zm - Zs), when t11 is exactly 1e12 with
@     theta 0 (the default), 1e10 (no reading), theta11 not finite or beyond +-180 (-400 the
@     no-reading set, +400 an open "not resolved" by cal.s), t11 not finite, or |Zo| below 1e3 or
@     Zo = Zs; else Yo = 1 / (Zo - Zs) and Zdut = (Zm - Zs) / (1 - (Zm - Zs) Yo) (meas_cz);
@   - (K): b'_k = |comp((b_k + |t0|) e^(j theta_k))| for the references k = 1..10 (assumption A1:
@     b_k was stored as |Zm_k| - |t0|). A reference k >= 2 whose compensated phase is beyond
@     +-10 deg (Re <= 0 or |Im| > tan 10 deg Re) was not read as a resistor (FNIRSI's 10 Mohm at
@     10 kHz: -19 deg, its 10 kohm at 100 kHz: +27 deg): b'_k = 10 b'_(k-1) instead, the last
@     trusted point's gain (1.02.35, a general rule, no meter value). The references belong to the meter, not to the leads:
@     with the pointy probes in use (V_PROBES 1) comp and |t0| here are the Kelvin set's (co_kel;
@     with the probes' 29 pF open the 1 and 10 Mohm references came out not increasing, so every
@     reading at 10 kHz 0.6 V and 100 kHz fell back to the magnitude chain, v1.02.2). One not finite, a guard at one, or b'_k not
@     strictly increasing: r0 = 0 (the stage-1 chain for this reading); skipped where the OCAL
@     gain was applied (ocal_gain_on): |Z|c = |Zdut| then;
@   - Zdut = comp(Zbar): the guard |1 - (Zm - Zs) Yo| < 1e-6, or Zdut not finite: r0 = 2 (the
@     overload set). Else |Z|c = the decade interpolation (meas_interp) of |Zdut| against b'_k
@     (every reference reads its nominal by construction), theta = atan2(Im, Re) of Zdut in
@     degrees, cos / sin = Re / Im over |Zdut| (|Zdut| = 0: theta 0, cos 1, sin 0) into s19..s22,
@     r0 = 1.
@   Changes r0..r3, r12, s0..s15, s23..s31 (s16..s18 kept; s19..s22 only with r0 = 1).
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_comp, %function
meas_comp:
	push	{r6, r8, r9, r10, r11, lr}
	sub	sp, #48			@ b'_k at sp + 4 k, k = 1..10 (the layout meas_interp reads)
	.ifdef NEWENG
	bl	ocal_gain_on
	cbz	r0, 1f
	bl	clip_act		@ the clips as the new engine measured them
	cmp	r0, #0
	bne	.Lco_zdut
1:
	.endif
	bl	co_act			@ the set in use: s23..s27, r8
	cmp	r0, #0
	beq	.Lco_none		@ its short unusable
.Lco_refs:
	bl	ocal_gain_on		@ the gain applied: no S4.2 (K) references
	cmp	r0, #0
	bne	.Lco_gain
	bl	co_kel			@ pointy probes: the references by the Kelvin set (owner
	mov	r11, r0			@   2026-12-03, v1.02.2); r11 = 1: the set in use again after
	movs	r9, #1			@ r9 = k
.Lco_ref:
	add	r10, r7, r9, lsl #2	@ r10 = &b_k
	vldr	s0, [r10]
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_none
	vldr	s0, [r10, #PH_OFF]
	bl	meas_angok
	cmp	r0, #0
	beq	.Lco_none
	vldr	s0, [r10]
	vadd.f32	s30, s0, s23	@ s30 = |Zm_k| = b_k + |t0|
	vldr	s0, [r10, #PH_OFF]
	bl	meas_cis
	vmul.f32	s2, s30, s1
	vmul.f32	s0, s30, s0	@ Re Zm_k
	vmov.f32	s1, s2		@ Im Zm_k
	bl	meas_cz
	cmp	r0, #0
	bne	.Lco_none		@ the guard at a reference
	cmp	r9, #1
	beq	.Lco_mag		@ k = 1 keeps its own
	vabs.f32	s3, s1		@ |Im|
	ldr	r0, =meas_ck
	vldr	s4, [r0, #CK_TAN10]
	vmul.f32	s4, s4, s0	@ tan 10 deg * Re
	vcmpe.f32	s4, s3
	vmrs	APSR_nzcv, fpscr
	bmi	.Lco_rep		@ |phase| > 10 deg (ordered): not a resistor reading
.Lco_mag:
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s0, s2		@ b'_k
	b	.Lco_fin
.Lco_rep:
	vmov.f32	s0, #10.0
	vmul.f32	s0, s0, s29	@ b'_k = 10 b'_(k-1)
.Lco_fin:
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_none
	cmp	r9, #1
	beq	.Lco_put
	vcmpe.f32	s0, s29
	vmrs	APSR_nzcv, fpscr
	ble	.Lco_none		@ not strictly increasing (or not ordered)
.Lco_put:
	vmov.f32	s29, s0		@ s29 = b'_k for the next test
	add	r0, sp, r9, lsl #2
	vstr	s0, [r0]
	adds	r9, r9, #1
	cmp	r9, #10
	bls	.Lco_ref
	cmp	r11, #0
	beq	.Lco_zdut
	bl	co_act			@ the pointy set again for the reading (its short was usable)
	b	.Lco_zdut
.Lco_gain:
	movs	r0, #0			@ the neighbour by co_act, as this set
	bl	co_cap			@ a corrected reading: the open's loss angle (1.02.38, 1.02.55)
.Lco_zdut:
	vmov.f32	s0, s16
	vmov.f32	s1, s17
	bl	meas_cz			@ Zdut of the window
	cmp	r0, #0
	bne	.Lco_ovl
	vmov.f32	s30, s0		@ s30 = Re Zdut
	vmov.f32	s31, s1		@ s31 = Im Zdut
	vmul.f32	s2, s0, s0
	vmla.f32	s2, s1, s1
	vsqrt.f32	s28, s2		@ s28 = |Zdut|
	vmov.f32	s0, s28
	bl	meas_fin
	cmp	r0, #0
	beq	.Lco_ovl
	vmov.f32	s0, s28
	bl	ocal_gain_on		@ changes r0, r1 only
	cmp	r0, #0
	bne	.Lco_noint		@ the gain applied: |Z|c = |Zdut|
	vmov.f32	s0, s28
	mov	r0, sp
	bl	meas_interp		@ against b'_k (S4.2 (K))
.Lco_noint:
	vmov.f32	s22, s0		@ s22 = |Z|c
	vcmp.f32	s28, #0
	vmrs	APSR_nzcv, fpscr
	bne	.Lco_ang
	movs	r0, #0
	vmov	s19, r0			@ theta = 0
	vmov.f32	s20, #1.0	@ cos
	vmov	s21, r0			@ sin
	b	.Lco_done
.Lco_ang:
	vdiv.f32	s20, s30, s28	@ s20 = cos theta
	vdiv.f32	s21, s31, s28	@ s21 = sin theta
	vmov.f32	s0, s31
	vmov.f32	s1, s30
	bl	meas_deg
	vmov.f32	s19, s0		@ s19 = theta, degrees
.Lco_done:
	movs	r0, #1
	b	.Lco_ret
.Lco_ovl:
	movs	r0, #2
	b	.Lco_ret
.Lco_none:
	movs	r0, #0
.Lco_ret:
	add	sp, #48
	pop	{r6, r8, r9, r10, r11, pc}

@ ----------------------------------------------------------------------------
@ meas_compl - meas_comp for a frequency outside the six with the gain applied (B2, lyrc802
@   2026-12-21): the short / open of the lead model at the frequency made (co_lead: r0 / r1 =
@   the entries A / B, s0 = w, s1 = f, r2 = the level word), compensated once (no blend of two
@   results); then meas_comp's tail (meas_cz, |Z|c = |Zdut|, theta / cos / sin into s19..s22,
@   r0 = 1; the guard r0 = 2). A's short unusable: r0 = 0 (meas_publish takes the old path).
@   meas_comp's frame: it ends in meas_comp's tail. Same changes as meas_comp.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_compl, %function
meas_compl:
	push	{r6, r8, r9, r10, r11, lr}
	sub	sp, #48
	.ifdef NEWENG
	vpush	{s0, s1}
	push	{r0, r1, r2, r3}
	bl	clip_act		@ the clips as the new engine measured them
	cmp	r0, #0
	pop	{r0, r1, r2, r3}
	vpop	{s0, s1}
	bne	.Lco_zdut
	.endif
	bl	co_lead
	cmp	r0, #0
	beq	.Lco_none
	b	.Lco_zdut

@ ----------------------------------------------------------------------------
@ co_lead - the lead model (B2, lyrc802 2026-12-21): the clip / probe short and open at any
@   frequency from the calibration entries. Each entry's short Zs = R + j f L', its open (after
@   co_cap's loss-angle rule) Yo = f (G' + j C') (L', G', C' per Hz at the entry's frequency:
@   series L, shunt C, dielectric loss G = w C tan d with a constant loss angle). R, L', G', C'
@   of A and B are blended by the weight w (log frequency, own_fcal) and Zs / Yo rebuilt at f, so
@   the reactance scales with f (the old blend of two compensated results did not). w = 0, or B's
@   short unusable: A's alone at f. Only one open usable: that one's G', C'; none: r8 = 0. In:
@   r0 / r1 = the calibrated frequencies A / B, s0 = w, s1 = f, r2 = the level word (as
@   fn_080090a4). Out: r0 = 1 with s24 / s25 = Zs, s26 / s27 = Yo, r8 = 1 when the open is usable
@   (meas_cz's inputs); r0 = 0 when A's short is unusable. At f = A (w = 0): A's Zs / Yo as
@   co_act + co_cap give them. Changes r0..r3, r8, r12, s0..s15, s23..s28.
@ ----------------------------------------------------------------------------
	.global	co_lead
	.thumb_func
	.type	co_lead, %function
co_lead:
	push	{r4, r6, r7, r9, r10, lr}
	sub	sp, #24			@ w, f, then A's R, L', G', C'
	vstr	s0, [sp]
	vstr	s1, [sp, #4]
	mov	r6, r1			@ r6 = B
	mov	r9, r2			@ r9 = the level word
	mov	r1, r2
	bl	co_one			@ A
	cmp	r0, #0
	beq	.Lld_out
	mov	r10, r8			@ r10 = A's open usable
	vldr	s0, [sp]
	vcmp.f32	s0, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lld_f			@ w = 0: A alone
	vstr	s24, [sp, #8]
	vstr	s25, [sp, #12]
	vstr	s26, [sp, #16]
	vstr	s27, [sp, #20]
	mov	r0, r6
	mov	r1, r9
	bl	co_one			@ B
	cmp	r0, #0
	beq	.Lld_a			@ B's short unusable: A alone
	vldr	s0, [sp]		@ w
	vldr	s1, [sp, #8]
	vsub.f32	s24, s24, s1
	vmla.f32	s1, s0, s24
	vmov.f32	s24, s1		@ R = R_A + w (R_B - R_A)
	vldr	s1, [sp, #12]
	vsub.f32	s25, s25, s1
	vmla.f32	s1, s0, s25
	vmov.f32	s25, s1		@ L'
	cmp	r10, #0
	beq	.Lld_f			@ A's open unusable: B's (or none, r8 = 0)
	cmp	r8, #0
	beq	.Lld_ao			@ B's open unusable: A's
	vldr	s1, [sp, #16]
	vsub.f32	s26, s26, s1
	vmla.f32	s1, s0, s26
	vmov.f32	s26, s1		@ G'
	vldr	s1, [sp, #20]
	vsub.f32	s27, s27, s1
	vmla.f32	s1, s0, s27
	vmov.f32	s27, s1		@ C'
	b	.Lld_f
.Lld_a:
	vldr	s24, [sp, #8]
	vldr	s25, [sp, #12]
.Lld_ao:
	vldr	s26, [sp, #16]
	vldr	s27, [sp, #20]
	mov	r8, r10
.Lld_f:
	vldr	s0, [sp, #4]		@ f
	vmul.f32	s25, s25, s0	@ Im Zs = f L'
	vmul.f32	s26, s26, s0	@ Yo = f (G' + j C')
	vmul.f32	s27, s27, s0
	movs	r0, #1
.Lld_out:
	add	sp, #24
	pop	{r4, r6, r7, r9, r10, pc}

@ co_one - co_lead's entry: r0 = a calibrated frequency, r1 = the level word -> r7 = its user-table
@   entry (fn_080090a4), co_act + co_cap (r0 = 0); short unusable: r0 = 0; else r0 = 1, s24 = R,
@   s25 = L' = Im Zs / f_e, s26 / s27 = G' / C' = Yo / f_e, r8 = 1 when the open is usable.
@   Changes r0..r3, r7, r8, r12, s0..s15, s23..s28.
	.thumb_func
	.type	co_one, %function
co_one:
	push	{r4, lr}
	mov	r4, r0
	vmov	s0, r1
	bl	fn_080090a4		@ r0 = the entry of this frequency and level
	mov	r7, r0
	bl	co_act
	cbz	r0, 1f
	movs	r0, #0
	bl	co_cap			@ the open's loss angle, as meas_comp's gain path
	vmov	s0, r4
	vcvt.f32.u32	s0, s0
	vmov.f32	s1, #1.0
	vdiv.f32	s0, s1, s0	@ 1 / f_e
	vmul.f32	s25, s25, s0
	vmul.f32	s26, s26, s0
	vmul.f32	s27, s27, s0
	movs	r0, #1
1:	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ co_load - for meas_comp: one set's short and open, r0 = &t0, r1 = &theta0, r2 = &t11, r3 =
@   &theta11 (the user table: theta at + PH_OFF, t11 at + 0x2C; the stored other set: EXT_SET
@   order t0, t11, theta0, theta11). The short unusable (|t0| or theta0 not finite, or |theta0| >
@   180): r0 = 0. Else r0 = 1, s23 = |t0|, s24 / s25 = Re / Im Zs, r8 = 1 with s26 / s27 = Yo
@   when the open is usable (the rules in meas_comp's header), else r8 = 0. Changes r0..r3, r8,
@   r12, s0..s15, s23..s28.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	co_load, %function
co_load:
	push	{r3, r4, r5, r6, r11, lr}
	mov	r4, r0
	mov	r5, r1
	mov	r6, r2
	mov	r11, r3
	vldr	s0, [r4]		@ t0
	bl	meas_fin
	cmp	r0, #0
	beq	.Lcl_no
	vldr	s0, [r4]
	vabs.f32	s23, s0		@ s23 = |t0|
	vldr	s0, [r5]	@ theta0
	bl	meas_angok
	cmp	r0, #0
	beq	.Lcl_no
	vldr	s0, [r5]
	bl	meas_cis		@ s0 = cos theta0, s1 = sin theta0
	vmul.f32	s24, s23, s0	@ s24 = Re Zs
	vmul.f32	s25, s23, s1	@ s25 = Im Zs
	movs	r8, #0			@ r8 = 1: the open is usable
	ldr	r0, [r6]		@ t11 bits
	ldr	r1, [r11]	@ theta11 bits
	ldr	r2, =F_OPENDEF
	cmp	r0, r2
	bne	.Lcl_o1
	cmp	r1, #0
	beq	.Lcl_yes		@ the default open, 1e12 at 0 degrees
.Lcl_o1:
	ldr	r2, =F_1E10
	cmp	r0, r2
	beq	.Lcl_yes		@ the no-reading value
	vmov	s0, r0
	bl	meas_fin
	cmp	r0, #0
	beq	.Lcl_yes
	vldr	s0, [r11]
	bl	meas_angok
	cmp	r0, #0
	beq	.Lcl_yes		@ -400, +400 ("not resolved") or not finite
	vldr	s0, [r6]
	vadd.f32	s28, s0, s23	@ s28 = |Zo| = t11 + |t0|
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_ZOMIN]
	vcmpe.f32	s28, s1
	vmrs	APSR_nzcv, fpscr
	blt	.Lcl_yes		@ below 1 kohm (or not ordered)
	vldr	s0, [r11]
	bl	meas_cis
	vmul.f32	s2, s28, s0
	vsub.f32	s2, s2, s24	@ Re (Zo - Zs)
	vmul.f32	s3, s28, s1
	vsub.f32	s3, s3, s25	@ Im (Zo - Zs)
	vmul.f32	s4, s2, s2
	vmla.f32	s4, s3, s3	@ |Zo - Zs|^2
	vmov	r0, s4
	ldr	r1, =EXP_MASK
	and	r0, r0, r1
	cmp	r0, r1
	beq	.Lcl_yes		@ not finite
	vcmp.f32	s4, #0
	vmrs	APSR_nzcv, fpscr
	beq	.Lcl_yes		@ Zo = Zs
	vdiv.f32	s26, s2, s4	@ s26 = Re Yo
	vdiv.f32	s27, s3, s4
	vneg.f32	s27, s27	@ s27 = Im Yo
	movs	r8, #1
.Lcl_yes:
	movs	r0, #1
	pop	{r3, r4, r5, r6, r11, pc}
.Lcl_no:
	movs	r0, #0
	pop	{r3, r4, r5, r6, r11, pc}

@ co_cap - the open as a GAIN-corrected reading needs it (1.02.38): after co_load / co_act /
@   co_kel, r8 = 1 and the open further than 10 deg from a pure capacitance (Im Yo <= 0 or
@   |Re Yo| > tan 10 deg Im Yo): the open's phase is set anew (below), |Yo| kept. Such an open was read on a cell whose phase
@   no GAIN corrects (empty Kelvin clips at 100 kHz: c8 3 c6 4, ~30 deg); in raw coordinates it
@   cancels (factory path, K references: co_cap not called), but against a corrected reading its
@   false leak grows with |Z| (10k vs 31.5k 0.5-1 % apart at 100 kHz). The real leak of the leads
@   (dielectric loss, G = w C tan d, tan d ~0.03-0.06) is kept (1.02.55, ladder analysis
@   notes/open-leak.md): |Yo| with the loss angle of the neighbour entry (same level, fi - 1; fi 0:
@   fi 1), loaded like this one (r0 = 1 co_kel, 0 co_act), when that open passes the 10 deg rule
@   with Re Yo > 0: Yo = |Yo| (t + j) / sqrt(1 + t^2), t = Re / Im of the neighbour; else Yo =
@   j |Yo| (1.02.38). Callers: meas_comp with the gain applied (r0 = 0), fit.s fit_fix. r7 kept.
@   Changes r0..r3, r12, s0..s15, s28.
	.global	co_cap
	.thumb_func
	.type	co_cap, %function
co_cap:
	cmp	r8, #1
	bne	1f
	ldr	r1, =meas_ck
	vldr	s5, [r1, #CK_TAN10]
	vmul.f32	s5, s5, s27	@ tan 10 deg * Im Yo
	vabs.f32	s6, s26
	vcmpe.f32	s6, s5
	vmrs	APSR_nzcv, fpscr
	bls	1f			@ |Re Yo| <= tan 10 deg Im Yo: a capacitance
	vmul.f32	s6, s26, s26
	vmla.f32	s6, s27, s27
	vsqrt.f32	s27, s6		@ s27 = |Yo|
	vsub.f32	s26, s26, s26	@ s26 = 0 (finite here): the result without a neighbour
	push	{r4, r5, r7, lr}
	vpush	{s23-s27}
	mov	r4, r0
	ldr	r1, =V_CAL_COPY
	subs	r1, r7, r1
	cmp	r1, #0x90
	ite	hs
	subhs	r7, r7, #0x90		@ fi - 1
	addlo	r7, r7, #0x90		@ fi 0: fi 1
	cbz	r4, 2f
	bl	co_kel
	cbz	r0, .Lcc_none		@ the Kelvin set's neighbour unusable
	b	3f
2:	bl	co_act
	cbz	r0, .Lcc_none
3:	cmp	r8, #1
	bne	.Lcc_none		@ its open unusable
	vcmp.f32	s26, #0
	vmrs	APSR_nzcv, fpscr
	ble	.Lcc_none		@ Re Yo <= 0 (or not ordered): no loss angle
	ldr	r1, =meas_ck
	vldr	s5, [r1, #CK_TAN10]
	vmul.f32	s5, s5, s27
	vcmpe.f32	s26, s5
	vmrs	APSR_nzcv, fpscr
	bhi	.Lcc_none		@ the neighbour is off by > 10 deg too (or Im <= 0)
	vdiv.f32	s0, s26, s27	@ t = tan d of the neighbour
	vpop	{s23-s27}
	vmov.f32	s1, #1.0
	vmla.f32	s1, s0, s0
	vsqrt.f32	s1, s1
	vdiv.f32	s27, s27, s1	@ Im Yo = |Yo| / sqrt(1 + t^2)
	vmul.f32	s26, s27, s0	@ Re Yo = t Im Yo
	b	4f
.Lcc_none:
	vpop	{s23-s27}		@ Yo = j |Yo|
4:	movs	r8, #1
	pop	{r4, r5, r7, pc}
1:	bx	lr

@ co_act - co_load of the set in use: r7's entry of the user table. (co_act / co_kel are also
@   fit.s fit_fix's, 1.02.36.)
	.global	co_act
	.thumb_func
	.type	co_act, %function
co_act:
	mov	r0, r7
	add	r1, r7, #PH_OFF
	add	r2, r7, #0x2C
	add	r3, r7, #PH_OFF + 0x2C
	b	co_load

@ co_kel - Pointy probes in use (V_PROBES 1): co_load of the Kelvin set of r7's point, kept in
@   OWN_PRB (EXT_SET + 16 p; p = (r7 - V_CAL_COPY) / 0x30). r0 = 1 loaded; else r0 = 0 and the
@   set in use loaded again (Kelvin in use, r7 outside the table, or its short unusable).
	.global	co_kel
	.thumb_func
	.type	co_kel, %function
co_kel:
	push	{r4, lr}
	ldr	r0, =V_PROBES
	ldr	r0, [r0]
	cmp	r0, #1
	bne	.Lck_no
	ldr	r0, =V_CAL_COPY
	subs	r0, r7, r0
	cmp	r0, #14 * 0x30
	bhi	.Lck_no			@ (also below the table: unsigned)
	movs	r1, #3
	udiv	r0, r0, r1		@ 16 p
	ldr	r4, =OWN_PRB + EXT_SET
	add	r0, r0, r4		@ &t0; t11, theta0, theta11 follow
	add	r1, r0, #8
	add	r2, r0, #4
	add	r3, r0, #12
	bl	co_load
	cbz	r0, .Lck_act
	pop	{r4, pc}
.Lck_act:
	bl	co_act
.Lck_no:
	movs	r0, #0
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ meas_cz - comp(Zm) of S4.1 for s0 / s1 = Re / Im Zm, with s24 / s25 = Zs, s26 / s27 = Yo and
@   r8 = 1 when the open is usable (meas_comp): D = Zm - Zs; r8 = 0: Zdut = D; else W = 1 - D Yo,
@   |W|^2 < 1e-12 (|W| < 1e-6, or not ordered) is the guard (r0 = 1), else Zdut = D / W =
@   D conj(W) / |W|^2. Returns s0 / s1 = Zdut, r0 = 0. A leaf; changes r0, s0..s7.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_cz, %function
meas_cz:
	vsub.f32	s0, s0, s24	@ Re D
	vsub.f32	s1, s1, s25	@ Im D
	cmp	r8, #0
	beq	.Lcz_ok			@ short only
	vmul.f32	s2, s0, s26
	vmls.f32	s2, s1, s27	@ Re (D Yo)
	vmul.f32	s3, s0, s27
	vmla.f32	s3, s1, s26	@ Im (D Yo)
	vmov.f32	s4, #1.0
	vsub.f32	s4, s4, s2	@ Re W
	vneg.f32	s5, s3		@ Im W
	vmul.f32	s6, s4, s4
	vmla.f32	s6, s5, s5	@ |W|^2
	ldr	r0, =meas_ck
	vldr	s7, [r0, #CK_1EM12]
	vcmpe.f32	s6, s7
	vmrs	APSR_nzcv, fpscr
	blt	.Lcz_guard
	vmul.f32	s2, s0, s4
	vmla.f32	s2, s1, s5	@ Re D Re W + Im D Im W
	vmul.f32	s3, s1, s4
	vmls.f32	s3, s0, s5	@ Im D Re W - Re D Im W
	vdiv.f32	s0, s2, s6
	vdiv.f32	s1, s3, s6
.Lcz_ok:
	movs	r0, #0
	bx	lr
.Lcz_guard:
	movs	r0, #1
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_cis - s0 = an angle in degrees: s0 = cos, s1 = sin of it (radians = degrees * pi / 180,
@   then the vendor's single-precision cosine fn_08010900 and sine fn_08011780, runtime_37.s /
@   runtime_38.s; the angle is finite, meas_angok). Keeps s16..s31 (s16 / s17 saved around the
@   calls). Changes r0..r3, r12, s0..s15. Also called by cal.s cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_cis
	.thumb_func
	.type	meas_cis, %function
meas_cis:
	push	{r3, lr}
	vpush	{d8}
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_D2R]
	vmul.f32	s0, s0, s1	@ s0 = radians
	vmov.f32	s16, s0		@ kept for the sine
	bl	fn_08010900		@ cos
	vmov.f32	s17, s0
	vmov.f32	s0, s16
	bl	fn_08011780		@ sin
	vmov.f32	s1, s0
	vmov.f32	s0, s17
	vpop	{d8}
	pop	{r3, pc}

@ ----------------------------------------------------------------------------
@ meas_angok - r0 = 1 when s0 is a finite angle with |s0| <= 180 degrees (an ordered compare:
@   NaN and the infinities give 0), else 0. A leaf; changes r0, s1, s2. Also called by cal.s
@   cal_ores.
@ ----------------------------------------------------------------------------
	.global	meas_angok
	.thumb_func
	.type	meas_angok, %function
meas_angok:
	ldr	r0, =meas_ck
	vldr	s1, [r0, #CK_180]
	vabs.f32	s2, s0
	vcmpe.f32	s2, s1
	vmrs	APSR_nzcv, fpscr
	ite	ls
	movls	r0, #1
	movhi	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ meas_fin - r0 = 1 when s0 is finite (exponent field not all ones), else 0. A leaf; changes r0.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	meas_fin, %function
meas_fin:
	vmov	r0, s0
	and	r0, r0, #EXP_MASK
	cmp	r0, #EXP_MASK
	ite	ne
	movne	r0, #1
	moveq	r0, #0
	bx	lr

	.ltorg

@ ============================================================================
@ Constant data
@ ============================================================================
	.section .rodata.own.meas,"a",%progbits
	.p2align 2

@ meas_k - floats of the measurement core (offsets K_*, defined at the top)
meas_k:
	.word	0x3DAAAAAB		@ 1/12: variance of a 1-count quantiser
	.word	0x46100000		@ 9216 = 64 * 12^2: S/N 12 to become resolved
	.word	0x45800000		@ 4096 = 64 * 8^2: S/N 8 to stay resolved
	.word	0x3C000000		@ 1/128
	.word	0x3C800000		@ 1/64
	.word	0x42FA0000		@ 125 = 128 - 3 fitted values
	.word	0x38D1B717		@ 1e-4 = 0.01^2: the 1 % floor of the outlier limit
	.word	0x40C90FDB		@ 6.2831855 = 2 pi (as measure_33.s .L0800a7d4)
	.word	0xCE6E6B28		@ -1e9 (.L0800a7d8)
	.word	0x49742400		@ 1e6 (.L0800a4ac)
	.word	0x447A0000		@ 1000 (S2.6, D4)
	.word	0x461C4000		@ 10000
	.word	0x4545A471		@ 3162.2776 = sqrt(1000 * 10000)
	.word	0x47100000		@ 36864 = 64 * 24^2: S/N 24, a noise-limited window's part change
	.word	0x44800000		@ 1024 = 64 * 4^2: S/N 4, a resolved window's part change
	.word	0x40A60D1B		@ 5.1891 = 3.5 * 1.4826 (prec_hampel)

@ meas_ck - floats of stage 4 (offsets CK_*, defined at the top)
meas_ck:
	.word	0x43340000		@ 180.0
	.word	0x3C8EFA35		@ 0.017453292 = pi / 180
	.word	0x447A0000		@ 1000.0 (CK_ZOMIN)
	.word	0x2B8CBCCC		@ 1e-12
	.word	0x3E348F0F		@ 0.17632698 = tan 10 deg (CK_TAN10)

@ freq_cycle - the frequency key cycle of own_freq_step (S2.12), Hz
freq_cycle:
	.word	60, 100, 120, 1000, 10000, 100000
@ the LEVEL key's, overlapping, 6 words each (0: no entry): 0.1, 0.2, 0.6, 1.0 V; level_cyclec with a
@   capacitor on the probes and no offset 0.1, 0.2; level_cycleo with the offset on 0.1, 0.2, 0.35
level_cycle:
	.word	0x3F19999A, 0x3F800000
level_cyclec:
	.word	0, 0
level_cycleo:
	.word	0x3DCCCCCD, F_LVL02, 0, 0, F_LVL035, 0

@ hold_words - block offsets of the six words a hold latches (meas_hold, S2.7 / D2): frequency,
@   level, bias, range, speed, circuit
hold_words:
	.short	VB_FREQ, VB_LEVEL, VB_BIAS, VB_RANGE, VB_SPEED, VB_CIRCUIT
	.p2align 2

@ meas_ib - (B_k, S_k) of the decade interpolation, k = 1..9 (measure_33.s literals)
meas_ib:
	.word	0x3C23D70A, 0x3DB851EC	@ 0.01, 0.09
	.word	0x3DCCCCCD, 0x3F666666	@ 0.1, 0.9
	.word	0x3F800000, 0x41100000	@ 1, 9
	.word	0x41200000, 0x42B40000	@ 10, 90
	.word	0x42C80000, 0x44610000	@ 100, 900
	.word	0x447A0000, 0x460CA000	@ 1000, 9000
	.word	0x461C4000, 0x47AFC800	@ 10000, 90000
	.word	0x47C35000, 0x495BBA00	@ 100000, 900000
	.word	0x49742400, 0x4B095440	@ 1000000, 9000000

@ meas_cos - c[m] = cos(2 pi m / 128), m = 0..127, float32 rounded to nearest; c[32] = c[96] =
@   0 and c[64 - m] = -c[m], c[128 - m] = c[m] exactly (the 33 values of m = 0..32 with signs).
@   sin(2 pi m / 128) = c[(m - 32) & 127].
meas_cos:
	.word	0x3F800000		@  0  1.000000000
	.word	0x3F7FB10F		@  1  0.998795456
	.word	0x3F7EC46D		@  2  0.995184727
	.word	0x3F7D3AAC		@  3  0.989176510
	.word	0x3F7B14BE		@  4  0.980785280
	.word	0x3F7853F8		@  5  0.970031253
	.word	0x3F74FA0B		@  6  0.956940336
	.word	0x3F710908		@  7  0.941544065
	.word	0x3F6C835E		@  8  0.923879533
	.word	0x3F676BD8		@  9  0.903989293
	.word	0x3F61C598		@ 10  0.881921264
	.word	0x3F5B941A		@ 11  0.857728610
	.word	0x3F54DB31		@ 12  0.831469612
	.word	0x3F4D9F02		@ 13  0.803207531
	.word	0x3F45E403		@ 14  0.773010453
	.word	0x3F3DAEF9		@ 15  0.740951125
	.word	0x3F3504F3		@ 16  0.707106781
	.word	0x3F2BEB4A		@ 17  0.671558955
	.word	0x3F226799		@ 18  0.634393284
	.word	0x3F187FC0		@ 19  0.595699304
	.word	0x3F0E39DA		@ 20  0.555570233
	.word	0x3F039C3D		@ 21  0.514102744
	.word	0x3EF15AEA		@ 22  0.471396737
	.word	0x3EDAE880		@ 23  0.427555093
	.word	0x3EC3EF15		@ 24  0.382683432
	.word	0x3EAC7CD4		@ 25  0.336889853
	.word	0x3E94A031		@ 26  0.290284677
	.word	0x3E78CFCC		@ 27  0.242980180
	.word	0x3E47C5C2		@ 28  0.195090322
	.word	0x3E164083		@ 29  0.146730474
	.word	0x3DC8BD36		@ 30  0.098017140
	.word	0x3D48FB30		@ 31  0.049067674
	.word	0x00000000		@ 32  0
	.word	0xBD48FB30		@ 33 -0.049067674
	.word	0xBDC8BD36		@ 34 -0.098017140
	.word	0xBE164083		@ 35 -0.146730474
	.word	0xBE47C5C2		@ 36 -0.195090322
	.word	0xBE78CFCC		@ 37 -0.242980180
	.word	0xBE94A031		@ 38 -0.290284677
	.word	0xBEAC7CD4		@ 39 -0.336889853
	.word	0xBEC3EF15		@ 40 -0.382683432
	.word	0xBEDAE880		@ 41 -0.427555093
	.word	0xBEF15AEA		@ 42 -0.471396737
	.word	0xBF039C3D		@ 43 -0.514102744
	.word	0xBF0E39DA		@ 44 -0.555570233
	.word	0xBF187FC0		@ 45 -0.595699304
	.word	0xBF226799		@ 46 -0.634393284
	.word	0xBF2BEB4A		@ 47 -0.671558955
	.word	0xBF3504F3		@ 48 -0.707106781
	.word	0xBF3DAEF9		@ 49 -0.740951125
	.word	0xBF45E403		@ 50 -0.773010453
	.word	0xBF4D9F02		@ 51 -0.803207531
	.word	0xBF54DB31		@ 52 -0.831469612
	.word	0xBF5B941A		@ 53 -0.857728610
	.word	0xBF61C598		@ 54 -0.881921264
	.word	0xBF676BD8		@ 55 -0.903989293
	.word	0xBF6C835E		@ 56 -0.923879533
	.word	0xBF710908		@ 57 -0.941544065
	.word	0xBF74FA0B		@ 58 -0.956940336
	.word	0xBF7853F8		@ 59 -0.970031253
	.word	0xBF7B14BE		@ 60 -0.980785280
	.word	0xBF7D3AAC		@ 61 -0.989176510
	.word	0xBF7EC46D		@ 62 -0.995184727
	.word	0xBF7FB10F		@ 63 -0.998795456
	.word	0xBF800000		@ 64 -1.000000000
	.word	0xBF7FB10F		@ 65 -0.998795456
	.word	0xBF7EC46D		@ 66 -0.995184727
	.word	0xBF7D3AAC		@ 67 -0.989176510
	.word	0xBF7B14BE		@ 68 -0.980785280
	.word	0xBF7853F8		@ 69 -0.970031253
	.word	0xBF74FA0B		@ 70 -0.956940336
	.word	0xBF710908		@ 71 -0.941544065
	.word	0xBF6C835E		@ 72 -0.923879533
	.word	0xBF676BD8		@ 73 -0.903989293
	.word	0xBF61C598		@ 74 -0.881921264
	.word	0xBF5B941A		@ 75 -0.857728610
	.word	0xBF54DB31		@ 76 -0.831469612
	.word	0xBF4D9F02		@ 77 -0.803207531
	.word	0xBF45E403		@ 78 -0.773010453
	.word	0xBF3DAEF9		@ 79 -0.740951125
	.word	0xBF3504F3		@ 80 -0.707106781
	.word	0xBF2BEB4A		@ 81 -0.671558955
	.word	0xBF226799		@ 82 -0.634393284
	.word	0xBF187FC0		@ 83 -0.595699304
	.word	0xBF0E39DA		@ 84 -0.555570233
	.word	0xBF039C3D		@ 85 -0.514102744
	.word	0xBEF15AEA		@ 86 -0.471396737
	.word	0xBEDAE880		@ 87 -0.427555093
	.word	0xBEC3EF15		@ 88 -0.382683432
	.word	0xBEAC7CD4		@ 89 -0.336889853
	.word	0xBE94A031		@ 90 -0.290284677
	.word	0xBE78CFCC		@ 91 -0.242980180
	.word	0xBE47C5C2		@ 92 -0.195090322
	.word	0xBE164083		@ 93 -0.146730474
	.word	0xBDC8BD36		@ 94 -0.098017140
	.word	0xBD48FB30		@ 95 -0.049067674
	.word	0x00000000		@ 96  0
	.word	0x3D48FB30		@ 97  0.049067674
	.word	0x3DC8BD36		@ 98  0.098017140
	.word	0x3E164083		@ 99  0.146730474
	.word	0x3E47C5C2		@ 100 0.195090322
	.word	0x3E78CFCC		@ 101 0.242980180
	.word	0x3E94A031		@ 102 0.290284677
	.word	0x3EAC7CD4		@ 103 0.336889853
	.word	0x3EC3EF15		@ 104 0.382683432
	.word	0x3EDAE880		@ 105 0.427555093
	.word	0x3EF15AEA		@ 106 0.471396737
	.word	0x3F039C3D		@ 107 0.514102744
	.word	0x3F0E39DA		@ 108 0.555570233
	.word	0x3F187FC0		@ 109 0.595699304
	.word	0x3F226799		@ 110 0.634393284
	.word	0x3F2BEB4A		@ 111 0.671558955
	.word	0x3F3504F3		@ 112 0.707106781
	.word	0x3F3DAEF9		@ 113 0.740951125
	.word	0x3F45E403		@ 114 0.773010453
	.word	0x3F4D9F02		@ 115 0.803207531
	.word	0x3F54DB31		@ 116 0.831469612
	.word	0x3F5B941A		@ 117 0.857728610
	.word	0x3F61C598		@ 118 0.881921264
	.word	0x3F676BD8		@ 119 0.903989293
	.word	0x3F6C835E		@ 120 0.923879533
	.word	0x3F710908		@ 121 0.941544065
	.word	0x3F74FA0B		@ 122 0.956940336
	.word	0x3F7853F8		@ 123 0.970031253
	.word	0x3F7B14BE		@ 124 0.980785280
	.word	0x3F7D3AAC		@ 125 0.989176510
	.word	0x3F7EC46D		@ 126 0.995184727
	.word	0x3F7FB10F		@ 127 0.998795456
