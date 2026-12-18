# FNIRSI LC1020E firmware rewrite (lyrc802's version)

<p align="center">
  <img src=".github/assets/fork/00-measure-prec.png" alt="Measure screen: R 2.967 kohm in PREC mode" width="320">
</p>

This is my version of **[zombu4's firmware rewrite](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite)**
for the FNIRSI LC1020E LCR meter. zombu4 did the hard part: the whole firmware rewritten from scratch,
a better measurement engine, better calibration, safe updates over USB and full USB control. Full credit
to them.

I built on top of it so the meter works the way I use it. The main additions are one big reading, part
types that set everything up for you, a capacitor health check, a precision mode, an on-meter amplitude calibration
with four ordinary resistors (no precision parts or computer needed), and a new look.

**Current version: 1.02.43.** Every change is in the commit history.
Based on zombu4's rewrite, revision 17 (commit 05ecb0f), which is built from FNIRSI's firmware V1.1.
Four of zombu4's later changes are carried over by hand; the others are not in this version
([which ones](#zombu4s-newer-changes)).

> [!IMPORTANT]
> **Made with Claude, and lightly tested.** I'm not a programmer: these changes were written with
> [Claude Code](https://claude.com/claude-code) and tested on one meter, mine. They
> pass the build checks and many of the automated tests, but they could use more testing. Use at your own
> risk, and keep the backup the install steps make.

> [!NOTE]
> **Shared as is.** I won't be working on this further, and I'm not taking issues or pull requests. I hope
> this helps someone. Feel free to fork it and change it however you like. Please don't report problems with
> this version to zombu4.

## What's different from zombu4's version

- **[New look](#new-look):** [one big reading](#one-big-reading), cleaner [digits](#display), [redrawn screens and key help](#redrawn-screens-and-key-help), a [screen saver](#screen-saver).
- **[Measuring](#measuring):** [part types](#part-types) that set the meter up, [AUTO](#auto-finds-the-part) that recognizes the part, [FAST and PREC](#fast-and-prec) speeds, one safe [0.2 V test level](#test-level-and-dc-offset), [60 / 50 Hz mains](#mains-setting), a [custom frequency](#custom-frequency), a [settle beep](#measuring-and-settle-beep), and zombu4's newer [same timing at every restart](#same-timing-at-every-restart-from-zombu4) and [steadier gain and range choice](#steadier-gain-and-range-choice-from-zombu4).
- **[Checking parts](#checking-parts):** a GOOD / CHECK / BAD [health check](#capacitor-health-check) for capacitors, and a modified [checker](#checker) for sorting parts.
- **[Calibration](#calibration):** an [on-meter amplitude calibration](#on-meter-amplitude-calibration) with four ordinary resistors (no precision parts or computer needed) that makes every range and frequency agree and replaces bad factory calibration points, plus separate [short and open calibrations](#short-and-open-kelvin-clips-and-pointy-probes) for Kelvin clips and pointy probes.

## New look

What the screen shows, and how the keys work.

### One big reading

The measure screen shows one large value. The corner says what it is: `[C]` for capacitance, `C:[ESR]` for
ESR, and so on.

<img src=".github/assets/fork/key-func.png" alt="Function key (AUTO, R, C, L, Z)" height="44" align="absmiddle"> picks what to measure:

<p align="center">
  <img src=".github/assets/fork/01-measure-c.png" alt="[C]: 74.33 uF" width="260">
  <img src=".github/assets/fork/10-z.png" alt="[Z]: 384.6 milliohm" width="260">
</p>

<img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> steps through the other readings for it: ESR, the health check, phase, D, Q, X:

<p align="center">
  <img src=".github/assets/fork/02-c-esr.png" alt="C:[ESR]: 238.1 milliohm" width="260">
  <img src=".github/assets/fork/02b-c-q.png" alt="C:[Q]: 28.8" width="260">
</p>

<details>
<summary>More detail</summary>

On MANUAL there is no range lock and no automatic frequency or band, and lifting the probes or changing the part does not reset anything. AUTO is not one of the RANGE choices: in R and Z the first RANGE press keeps the range in use and makes it manual, the next ones step through the four ranges. In C, picking a part type stays on AUTO (it is a preset); in L, picking a band is manual.

<img src=".github/assets/fork/key-func.png" alt="Function key (AUTO, R, C, L, Z)" height="44" align="absmiddle"> steps AUTO → R → C → L → Z and shows the main value alone. <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> then steps
through the other readings of that function:

| Function | <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> steps through |
|---|---|
| C | `[C]` → `C:[ESR]` → `C:[HEALTH]` → `C:[PHASE]` → `C:[D]` → `C:[Q]` → `C:[X]` |
| L | `[L]` → `L:[Q]` → `L:[ESR]` → `L:[PHASE]` → `L:[X]` |
| R | `[R]` → `R:[X]` |
| Z | `[Z]` → `Z:[PHASE]` |
| AUTO | detects whether the part is a C, L or R and switches the meter to measure it; then steps through that function's list (C without the health check) |

ESR shows as Rp when the meter uses the parallel model.

</details>

### Display

- **Fewer digits than the factory firmware, on purpose.** The factory firmware shows up to 19,999 counts
  (4½ digits) and up to 4 decimals. This one shows 4 digits (9,999 counts) for R, C, L, |Z| and X,
  3 decimals for D, 1 decimal for Q below 100 (none above) and 0.1° for θ. The meter's accuracy (see the
  accuracy table in its manual) doesn't reach that fifth digit: on the factory screen it was mostly noise
  that kept changing. The readings sent over USB keep the full 19,999 counts.
- Capacitance stays in µF up to 9999 µF; values below 1 Ω show in mΩ.
- `OL` when nothing is connected or the value is beyond the range, and in C and L `SHORT` for shorted
  probes. `----` shows only for about a second after a change, until the first reading.
- FAST shows every reading as measured. In PREC the digits grow as the average settles and the last digit
  holds until the value has moved three quarters of a count (see [FAST and PREC](#fast-and-prec)).
- **Orange digits** mean the reading is outside the manual's accuracy table for that range and frequency.

### Redrawn screens and key help

Redrawn screens, fonts and colors; none of FNIRSI's artwork is used. Settings → **Keys** shows what every key
does.

<p align="center">
  <img src=".github/assets/fork/20-keys-1.png" alt="Keys help page 1" width="260">
  <img src=".github/assets/fork/21-keys-2.png" alt="Keys help page 2" width="260">
</p>

<details>
<summary>Keys, settings and the look</summary>

| Key | Press | Hold |
|---|---|---|
| <img src=".github/assets/fork/key-func.png" alt="Function key (AUTO, R, C, L, Z)" height="44" align="absmiddle"> | next function | - |
| <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> | next reading | - |
| **FREQ** | next frequency | custom frequency |
| **LEVEL** | next test level (0.1, 0.2, 0.6 V) | - |
| **OFFSET** | next DC offset | checker: clear the counters |
| **RANGE** | next part type or range (MANUAL) | back to AUTO; health check: open its window |
| **SPEED** | FAST ↔ PREC | series / parallel / auto |
| **HOLD** | hold the reading; in the checker: Sorting screen | checker |
| **OK** | open / set | settings |
| **▲ ▼** | change a value, move in a menu | - |
| **◀ ▶** | next field, next health-check page | - |
| **⏻** | - | power off |

The fonts are Chakra Petch and Share Tech Mono (SIL Open Font License); the tools that drew the screens are in `tools/redraw/`.

</details>

### Screen saver

Settings → page 2 → **Screen saver**: OFF, 5min, 10min or 20min. When no key has been pressed for that long, the
screen goes black and "Reactance" moves to a new place every few seconds. Press any key to get the screen back;
that press does nothing else.

<p align="center">
  <img src=".github/assets/fork/23-screen-saver.png" alt="Screen saver: Reactance on a black screen (drawn from the meter font; a USB screenshot wakes it)" width="260">
  <img src=".github/assets/fork/19-settings-2.png" alt="Settings page 2: the Screen saver row" width="260">
</p>

<details>
<summary>More detail</summary>

Only times shorter than **Off Time** are offered: with Off Time 5min the choices are only OFF; with 15min, OFF, 5min and 10min; with
30min or NO, all of them. If Off Time is later set shorter than the screen saver time, the screen saver shows OFF.
◀ steps back, OK and ▶ step forward. Measuring goes on under the screen saver, and a computer talking to the
meter over USB keeps it away, as it keeps the meter from turning off. The setting is saved like the other settings.

</details>

## Measuring

How the meter sets itself up and takes a reading.

### Part types and AUTO

#### Part types

**C**: the **RANGE** key picks the kind of capacitor: electrolytic (ELCO), tantalum, ceramic or film. The meter then sets the right test frequency for it. Ceramic and film even pick their frequency from the value they measure.

**L**: RANGE picks an inductance band (µH to H, each with its own test frequency). On AUTO the meter finds the band by itself.

**R** and **Z**: RANGE picks the best resistor range (100Ω, 1KΩ, 10KΩ, 100KΩ). On AUTO the meter finds the right range by itself, and the field shows the range it is using.

**Test level.** Every part is measured at 0.2 V with no DC offset: a level that is too high can switch on diodes
and transistors that sit in parallel with the part. See [Test level and DC offset](#test-level-and-dc-offset).

**AUTO or MANUAL.** A tag above RANGE shows AUTO or MANUAL. Each Func starts on AUTO; once you set RANGE, FREQ, LEVEL or OFFSET yourself it switches to MANUAL and the meter stops adjusting anything on its own. Hold RANGE (or press Func) to go back to AUTO.

<p align="center">
  <img src=".github/assets/fork/24-range-auto.png" alt="R on AUTO: the tag AUTO above RANGE, the field shows the range in use, 100KΩ" width="260">
  <img src=".github/assets/fork/25-range-manual.png" alt="R after a RANGE press: the tag MANUAL above RANGE, range 100Ω" width="260">
</p>
<p align="center"><sub>R on AUTO, then MANUAL after RANGE presses. Hold RANGE to go back to AUTO.</sub></p>

<p align="center">
  <img src=".github/assets/fork/02-c-esr.png" alt="C:[ESR] with part type ELCO" width="260">
</p>

<details>
<summary>More detail</summary>

In C, RANGE picks the kind of capacitor, and in L an inductance band; that sets the test frequency
and the circuit (series or parallel). The RANGE field always shows the item; changing one of those by hand turns on the small MANUAL tag
above it (RANGE brings the item's settings back).

| Reading | Part types |
|---|---|
| `[C]`, `C:[PHASE]`, `C:[Q]`, `C:[X]` | **ELCO** (electrolytic: 100 / 120 Hz, series) · **TANTAL** (same) · **CERAMIC** · **FILM** |
| `C:[ESR]` | **ELCO** (100 kHz, series) · **TANTAL** (same) · **FILM** (100 kHz, series) |
| `C:[D]` | **ELCO** (100 / 120 Hz) · **TANTAL** · **CERAMIC** · **FILM** (both 1 kHz) |
| `C:[HEALTH]` | ELCO · TANTAL · X7R · C0G · PP FILM · PET FILM |
| L | 0-100u (100 kHz) · 0.1-10m (10 kHz) · 10m-1 (1 kHz) · 1+ (100 Hz) (henries) |

- C starts on ELCO. Only ELCO and TANTAL get the series circuit; the others use the automatic circuit.
- **CERAMIC and FILM pick their own frequency:** they start at 1 kHz, and once the reading settles they move
  to 100 kHz below 1 nF, 1 kHz below 10 µF, or the low frequency (100 / 120 Hz, see [Mains setting](#mains-setting)) above. Setting FREQ by hand turns this off (MANUAL)
  until you hold or press RANGE.
- **L on AUTO finds the band:** a rough reading at 10 kHz, then the band for that inductance. Taking the part
  off goes back to AUTO (not in MANUAL).
- **R and Z on AUTO lock the range** once the reading settles (the field then shows it, e.g. `1KΩ`), so the
  value stops hopping between ranges. R also sets the frequency (100 Hz from 100 kΩ up, else 1 kHz). Taking
  the part off, or putting on a very different one, unlocks it (not in MANUAL).

</details>

#### AUTO finds the part

Clip on any part with the meter on AUTO, and it works out whether it's a resistor, capacitor or inductor and
switches to it. For a capacitor, it reminds you that RANGE sets the type.

<p align="center">
  <img src=".github/assets/fork/11a-auto-waiting.png" alt="AUTO waiting for a part, 1 kHz" width="260">
  <img src=".github/assets/fork/11-auto-finder.png" alt="A capacitor found: switched to C, hint CAPACITOR - RANGE sets type" width="260">
</p>
<p align="center"><sub>AUTO waiting for a part, then a capacitor found and the meter switched to C.</sub></p>

<details>
<summary>More detail</summary>

AUTO measures at 1 kHz, 0.2 V, no offset. Once it's sure what the part is, it switches:

- resistor → **R** (with the range lock),
- inductor → **L**, with its band found,
- capacitor → **C** as **CERAMIC**, never with the electrolytic offset on an unknown part, plus the hint
  *"CAPACITOR - RANGE sets type"*. The first RANGE press then goes straight to ELCO.

Taking the part off returns to AUTO. Once you press <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> yourself, it stays in the function it found.

</details>

### FAST and PREC

Two speeds. **SPEED** switches between them.

- **FAST:** a new reading about four times a second, as in zombu4's version. Nothing is checked or searched for
  first, so it is the quick look.
- **PREC** (precision): one running average of every measurement since the part went on. The longer the part
  stays on, the steadier the value, and the digits appear as it settles. It starts over by itself on a new part.

<p align="center">
  <img src=".github/assets/fork/26-fast.png" alt="FAST: R 2.967 kohm" width="260">
  <img src=".github/assets/fork/26b-prec.png" alt="PREC: R 2.968 kohm" width="260">
</p>

<details>
<summary>More detail</summary>

- The display updates 4 times a second, but what PREC shows is a running average of **every measurement
  since the part went on**. It averages the raw impedance and works out C, L, R, D, Q and θ from that, so all
  readings agree. About every 30 to 60 seconds (at 120 Hz; shorter at higher frequencies) the average halves its weight, so it still follows a slow drift.
- A reading that is far off the others (judged by the median of the recent ones) is thrown out; three
  agreeing outliers in a row count as a new part.
- It starts over on a new part, lifted probes, overload, any setting change, the meter's own range or band
  switches, and HOLD. It skips the first quarter second after contact, and a brief wobble of the clips on the
  same part doesn't restart it.
- **Digits:** R, C, L, |Z| and X show at most 4 digits, and in PREC only as many as the average has settled to
  (a digit shows once its uncertainty is under half a count). A quiet part reaches 4 digits within seconds.
- The automatic frequency of CERAMIC and FILM and the L band search run in PREC only. FAST measures with
  the settings as they are (range and AUTO R / C / L still work).
- **Steady last digit:** in PREC the last digit only changes once the value has moved three quarters of a count,
  so a value sitting between two numbers doesn't flip back and forth. FAST shows every reading as it is.
- Measured on one meter, with a 3 kΩ resistor at 1 kHz and 0.6 V: FAST readings varied by 0.002 %, so the
  4th digit stayed put; PREC's steps were several times smaller.

</details>

### Test level, DC offset and mains

#### Test level and DC offset

The meter measures every part the same way: **0.2 V and no DC offset** (zombu4's version used 0.3 V). That level is under the roughly 0.5 V it takes
to switch on a silicon junction, so a resistor or capacitor on a circuit board reads right (a higher level can make a
resistor read low, or a ceramic capacitor read picofarads instead of microfarads), and a polarized capacitor is safe
whichever way round it is clipped. **LEVEL** still steps through 0.1, 0.2 and 0.6 V when you want another level
(that turns on the small MANUAL tag).

- **OFFSET** turns the 0.5 V DC offset on and off. While it is on, the OFFSET value shows white on red. It helps with
  large electrolytic capacitors: the reading is quieter. **The offset is a DC voltage: the red clip is +.** Connect a
  polarized capacitor with its + lead on the red clip.
- The offset **goes off by itself** when you lift the part, so it can't stay on for the next one. (It stays on while a
  big capacitor is still charging.) The offset is always off after a restart.
- The capacitor health check has its own **DC offset OFF / ON** line for ELCO and TANTAL (see
  [Capacitor health check](#capacitor-health-check)).

#### Mains setting

**Settings → page 1 → Mains**: 60 Hz (the default) or 50 Hz. Set it to your mains frequency. The meter then measures electrolytic and tantalum capacitors at 100 Hz on 60 Hz mains and at 120 Hz on 50 Hz mains, so the hum picked up from the mains doesn't land on the test frequency.

### Custom frequency

Long-press **FREQ** and type any test frequency from 20 Hz to 200 kHz. The meter measures right there, and blends its nearest calibrations for it.

<p align="center">
  <img src=".github/assets/fork/13-custom-freq.png" alt="Custom frequency editor: 1325 Hz" width="260">
  <img src=".github/assets/fork/14-custom-freq-set.png" alt="Measuring at 1325 Hz" width="260">
</p>

<details>
<summary>More detail</summary>

- **Long-press FREQ** to open the editor: six digits in Hz. ◀ ▶ pick a digit, ▲ ▼ change it, **OK sets it**, long OK
  cancels. Anything from 20 Hz to 200 kHz.
- The line below shows the frequency the meter can actually make (`= 1325.09 Hz`): within 0.2 % up to
  10 kHz, 0.85 % up to 100 kHz, 1.7 % above. The calculations use that exact frequency.
- The meter is calibrated at 100 Hz, 120 Hz, 1 kHz, 10 kHz and 100 kHz; a custom frequency between them
  blends the two nearest calibrations. **Below 100 Hz and above 100 kHz there is no calibration:** the
  meter reuses the 100 Hz or 100 kHz one, so readings there are less accurate, and more so the further out
  you go.
- It joins the FREQ key's list until power-off (a new one replaces it).
- The accuracy table only covers the standard frequencies, so custom-frequency readings show in orange.

</details>

### Same timing at every restart (from zombu4)

**This is zombu4's work**, from their newer version (commit
[798d778](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/798d778), after the revision 17
this version started from), carried over into mine. Every time the meter restarts its measurement (a new
frequency, level or speed, each calibration point) the test signal and the sampling now start in the same
step, so a reading doesn't move by a few parts in 100,000 just because of a restart.

<details>
<summary>More detail</summary>

- zombu4 found that each restart started the sampling timer and the signal timer with a random offset
  between them, which moved a 1 kΩ reading at 10 kHz by about 75 ppm from one restart to the next. Their fix:
  a timer that runs freely from power-on starts both together. On their meter: 6 ppm instead of 75.
- Carried over as zombu4 wrote it, with one change of mine: the signal timer counts at half speed, the same
  rate as before, so every [custom frequency](#custom-frequency) keeps exactly the frequency it had.
- zombu4's gain calibration tool is not in this version; its firmware side is (see
  [zombu4's newer changes](#zombu4s-newer-changes)).

</details>

### Steadier gain and range choice (from zombu4)

**This is zombu4's work**, from their newer version (commit
[8c84749](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/8c84749)), carried over into
mine. The meter picks its gain and range by fixed rules, so the same part lands on the same setting every
time you connect it, and it doesn't flip back and forth between two settings:

- it changes gain or range only once the signal has settled after the previous change;
- where the next current range would be 10 times too much, it can take a 1.25 times step instead;
- at 100 kHz, where the meter takes only 8 samples per wave, the signal size is corrected for that before
  the gain is chosen.

<details>
<summary>More detail</summary>

- zombu4's rules (their revision 18): a measurement taken before the settle time is over is never used to
  change gain or range; from the highest gain of one range the meter can step to the lowest gain of the next
  range (1.25 times) when the largest recent signal is at most 2800 counts, but not within 2 seconds after
  it stepped the range down for a large signal; the "largest recent signal" now covers at least 24
  measurements, so slow signals (60 Hz) are judged on enough of them.
- My own ranging choices stay as they were: a gain step up is skipped when the signal's DC offset would
  clip after it (see [OFFSET](#test-level-and-dc-offset)), the higher of two gains that both fit is taken,
  and a setting picked by hand still stops every automatic change.
- One change of mine: the sample-count correction is applied at every frequency with 16 or fewer samples per
  wave (custom frequencies above 18 kHz too), each with its own factor, not only at 100 kHz.
- Also from the same commit: a fix in the screen code, where 12 drawing routines stored a 16-bit value
  with a random upper half.

</details>

### MEASURING and settle beep

*MEASURING...* shows under the value until the reading is ready. Turn on **Settle beep** in the settings, and
the meter beeps once when it is.

<p align="center">
  <img src=".github/assets/fork/12-range-elco.png" alt="MEASURING... while the reading settles" width="260">
  <img src=".github/assets/fork/19b-settle-beep.png" alt="Settings: Settle beep selected, ON" width="260">
</p>

<details>
<summary>More detail</summary>

*MEASURING...* shows from the moment a part goes on until the reading has settled and no automatic switch
(frequency, band, range) is still to come. It starts again when you change a setting or swap the part.

**Settle beep** (Settings → page 2, OFF / ON): one short beep when MEASURING ends, at the Volume setting.
Once per part or setting change; a quick swap or re-clip beeps again. The health check uses its own
verdict beeps instead.

</details>

## Checking parts

Two tools for deciding whether a part is good.

### Capacitor health check

Is this capacitor still good? Choose `C:[HEALTH]`, enter what's printed on the capacitor, clip it on, and the
meter answers **GOOD**, **CHECK** or **BAD**. It checks the capacitance, ESR and loss against datasheet limits
for that type of capacitor, and explains each result on its own page.

It works with electrolytic, tantalum, ceramic (X7R and C0G) and film (PP and PET) capacitors.

<p align="center">
  <img src=".github/assets/fork/03-health-window.png" alt="Health check: enter the capacitance, rated voltage and grade" width="260">
  <img src=".github/assets/fork/05-health-result.png" alt="Result: GOOD" width="260">
  <img src=".github/assets/fork/06-health-page2.png" alt="Result page: value OK" width="260">
</p>

<details>
<summary>How to use it</summary>

`C:[HEALTH]` is two presses of <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> from `[C]`.

1. **Set it up.** The window opens by itself.
   - **Type:** RANGE picks it: **ELCO · TANTAL · X7R · C0G · PP FILM · PET FILM**.
   - **Capacitance:** the value printed on the part.
   - **Rated voltage:** for ELCO and X7R.
   - **Case size:** for TANTAL: A-E or POLYMER, or leave it unknown.
   - **Grade:** for ELCO: **Standard** (the default, for ordinary electrolytics) or **Low ESR** (parts
     sold as low-ESR / low-impedance, such as those in switching power supplies). If you don't know,
     leave it on Standard.
2. **Measure.** Clip the part on. For **ELCO** and **TANTAL**, connect the part's **+** lead to the **red**
   clip and the **−** lead (the stripe) to black. The window has a **DC offset OFF / ON** line (UP / DOWN
   toggles it, OFF is the default). OFF measures at 0.2 V with no DC voltage, so polarity doesn't matter. ON puts
   a small DC offset (0.5 V) across the part during the check, which is how these capacitors are tested
   properly and gives the quietest reading on a big electrolytic. With it ON, the **red clip is +**: reversed,
   the readings are less accurate, mostly the loss (D) and ESR. A short test at that low voltage is unlikely to
   harm the part. The meter runs the steps for that type and waits for each reading to
   settle, showing the limits it will judge by:

   | Type | Steps |
   |---|---|
   | ELCO, TANTAL | ESR at 100 kHz, then C and D at 100 Hz (120 Hz on 50 Hz mains) |
   | X7R | C and D, then leakage |
   | C0G | C and D |
   | PP / PET film | C and D, leakage, then D at 10 kHz |

   Leakage is checked from 100 nF up, and the 10 kHz step for films up to 1 µF. A whole check takes about
   8-12 s. Lifting the part during the check cancels it; lifting it after the result keeps the result.
3. **Read the result.** **GOOD** (green LED, 1 beep), **CHECK** (orange, 1 beep) or **BAD** (red, 2 beeps).
   Page 1 is the summary; then one page per check, worst first, with the value, the limit and what it means.
   **◀ ▶ flip the pages.**

<p align="center">
  <img src=".github/assets/fork/04-health-measuring.png" alt="Health check measuring" width="260">
  <img src=".github/assets/fork/07-health-page3.png" alt="Result page: ESR OK, limit is an estimate" width="260">
  <img src=".github/assets/fork/08-health-page4.png" alt="Result page: Loss OK" width="260">
</p>

</details>

<details>
<summary>What the checks mean</summary>

**ESR (equivalent series resistance)** is the resistance inside the capacitor: the leads, the foils or
plates, and, in electrolytics, the liquid electrolyte. A perfect capacitor would have none. In
electrolytics and tantalums it is the best early warning. As an electrolytic ages, especially when hot,
its electrolyte slowly dries out and the ESR climbs, often long before the capacitance drops. A higher ESR
also makes the part heat itself under ripple current, which speeds up the drying, so a part that has
started to rise tends to fail faster. A worn electrolytic usually reads several times its normal ESR. The
meter measures ESR at 100 kHz, where an electrolytic's impedance is almost all ESR.

**Loss (D, the dissipation factor or tan δ)** is how much energy the capacitor wastes as heat on each
cycle, compared with the energy it stores. It is measured at the frequency datasheets use: 120 Hz for
electrolytics and tantalum, 1 kHz for most others. In electrolytics, D rises with ESR as the part dries
out. In ceramics and films it reflects the dielectric itself. A rise means the material is damaged, has
taken in moisture, or has been overheated. Good C0G and PP film parts have so little loss that the meter
can't resolve it, so for them it only catches a clearly bad part.

**Leakage** is current that flows straight through the dielectric instead of being stored. A real leakage
test applies the rated DC voltage and measures that current, which this meter can't do. Instead it uses a
side effect: a leakage path adds loss that grows as the frequency falls (about 8 times more at 120 Hz than
at 1 kHz). So for X7R and films from 100 nF up, it measures D at a second, lower frequency and judges the
rise. Typical causes are a cracked ceramic (often from board flexing or soldering heat) or moisture in a
film. A part that only leaks near its full rated voltage won't show up here.

**HF loss (films only)** is D measured again at 10 kHz. A film capacitor is a roll of plastic film whose
ends are sprayed with metal so the leads can be attached. If that end contact cracks or corrodes, it adds
a small series resistance. At 1 kHz it hides behind the normal loss, but at 10 kHz it stands out. Such
parts often still measure the right capacitance, then fail under load or get hot in audio and power
circuits. The check runs up to 1 µF, where WIMA publishes a 10 kHz limit.

**What the verdicts mean:**

- $\color{#4ADE80}{\mathbf{GOOD}}$: within the limit for this type of part.
- $\color{#F5B544}{\mathbf{CHECK}}$: doesn't mean the part is bad. It is above the typical limit but within twice it, and many good
  parts sit there, depending on the series. Try to find the datasheet for your exact part and compare its
  own maximum with the value on the result page. If the part matters, for example in a power supply,
  replace it when in doubt.
- $\color{#FF6B6B}{\mathbf{BAD}}$: more than twice the limit. The part is very likely worn or damaged, though its own datasheet still
  has the final word.

All checks run at a low test voltage (0.2 V, plus the optional 0.5 V offset) and room temperature. A fault that only appears near the
rated voltage or when hot can pass. A GOOD result means nothing wrong was found, not a guarantee.

</details>

<details>
<summary>How it judges, and where the limits come from</summary>

- **Value:** how far C is from what you entered. $\color{#4ADE80}{\mathbf{GOOD}}$ within the usual tolerance class: ±20 % (M) for
  electrolytics, tantalum and X7R, ±10 % (K) for films, ±5 % (J) for C0G. $\color{#FF6B6B}{\mathbf{BAD}}$ more than 30 % / 20 % / 10 %
  low (aging capacitors lose capacitance; this margin is my own choice). $\color{#F5B544}{\mathbf{CHECK}}$ in between, or too high.
- **ESR, loss (D), leakage, HF loss:** the measured value as a percentage of the limit: up to 100 % $\color{#4ADE80}{\mathbf{GOOD}}$,
  up to 200 % $\color{#F5B544}{\mathbf{CHECK}}$, beyond that $\color{#FF6B6B}{\mathbf{BAD}}$ (my own choice).
- The overall verdict is the worst of the checks.

The limits come from **manufacturers' published datasheet maximums** (and, for ordinary electrolytics, a
published table of typical values), not from my own measurements. Your part's own datasheet always wins.

Why electrolytics have two grades: ESR varies a lot between series. A low-ESR part can have 3-10 times
less ESR than an ordinary one of the same size, so a single limit either lets worn low-ESR parts pass or
calls good ordinary parts BAD. Makers also rarely publish ESR for parts above 100 V: of seven 160-450 V
datasheets checked (Rubycon BXW, BXC, BXG, QXW; Chemi-con KHVN, TXKN; one low-impedance series), none gives it.
A dried-out electrolytic usually reads many times its normal ESR, so the lenient Standard limits still
catch the bad ones.

| Check | Type | Based on |
|---|---|---|
| ESR | ELCO Standard | The Peak Atlas ESR meter's table of typical ESR for standard-grade electrolytics at 100 kHz (10-250 V, 4.7-10,000 µF; also in the Velleman ESR70 manual). Each voltage column of that table is one number divided by the capacitance, so the meter uses that rule, rounded toward the more lenient side. 50, 100 and 200 V are interpolated. 6.3 V and 350-450 V lie outside the table and are marked as an estimate (350-450 V use the 250 V value). Never stricter than the Low ESR limit |
| ESR | ELCO Low ESR | Panasonic **FC-A** (a low-impedance series): maximum impedance at 100 kHz, 20 °C, of 310 parts, fitted to one formula in capacitance and voltage. At 100 kHz an electrolytic's impedance is nearly all ESR. Above 100 V the limit is extrapolated and marked as an estimate |
| ESR | TANTAL A-E | KYOCERA AVX **TAJ** (standard tantalum), 599 parts: maximum ESR at 100 kHz, fitted per case size and raised until no TAJ part's own maximum is above it |
| ESR | TANTAL unknown, POLYMER | All TAJ parts, or the 403 AVX **TCJ** polymer parts, at their 95th percentile: an **estimate**. Setting the case size gives a firmer limit |
| D | ELCO | The standard maximum tan δ at 120 Hz that general-purpose aluminum series list (Panasonic, Nichicon and others): 0.22 at 6.3 V, 0.19 at 10 V, 0.16 at 16 V, 0.14 at 25 V, 0.12 at 35 V, 0.10 at 50 V, 0.09 at 63 V, 0.08 at 100 V, 0.15 at 160-250 V, 0.20 at 350 V, 0.24 at 400-450 V, plus 0.02 per 1000 µF above 1000 µF |
| D | TANTAL | AVX TAJ maximum DF at 120 Hz (599 parts): about the 90th percentile, raised so that no TAJ part at its own datasheet maximum can read BAD (CHECK at worst): 0.06 up to 4.7 µF, 0.10 up to 68 µF, 0.15 up to 220 µF, 0.30 above |
| D | X7R / X5R | Typical class 2 ceramic datasheets (Vishay, KEMET, Johanson) at 1 kHz: 0.025 above 25 V, 0.035 at 16-25 V, 0.05 at 10 V or below (0.10 from 1 µF) |
| D | C0G, PP film | Real parts are around 0.001 and 0.0005, below what the meter can resolve, so 0.005 is used: it only catches a clearly bad part |
| D | PET film | WIMA **MKS** polyester film: 0.008-0.010 at 1 kHz, so 0.010 |
| HF loss | PET / PP film | D at 10 kHz: WIMA MKS 0.015 (up to 1 µF); WIMA MKP gives 0.0008, below the meter's resolution, so 0.005 |
| Leakage | X7R, films | Not a datasheet number: a leaky dielectric adds loss at low frequency, so the rise of D at 120 Hz over D at the other frequency is judged against the type's D limit |

Test frequencies follow the usual IEC 60384-style conditions: 120 Hz for electrolytics and tantalum
(100 kHz for their ESR), otherwise 1 kHz, with 100 kHz below 1 nF and 120 Hz above 10 µF.

There's no ESR check for ceramics: a healthy ceramic's ESR is a few milliohms, too small for this meter to
judge, and ceramics fail by cracking (short, leakage, lost capacitance), which the other checks catch.

</details>

### Checker

For sorting a pile of parts. Hold **HOLD** to open the checker, pick the part type, and set the nominal value
and tolerance right on the screen. The meter judges each part as IN, HI or LO and counts the good and bad
ones. A new alarm setting can beep for every part, good or bad.

<p align="center">
  <img src=".github/assets/fork/15-checker.png" alt="Checker: 74.27 uF against 82 uF plus or minus 20 percent: IN" width="260">
  <img src=".github/assets/fork/16-checker-nom-focus.png" alt="Checker: NOM selected" width="260">
  <img src=".github/assets/fork/17-checker-nom-edit.png" alt="Checker: editing NOM" width="260">
</p>

<details>
<summary>More detail</summary>

**Hold HOLD** to open the checker (or Settings → Sorting → long OK); hold it again to go back. In the checker,
**press HOLD** to open the Sorting screen (the alarm, below) and press it again to come back.

- **TYPE** (the RANGE key here): ELCO → TANTAL → CERAMIC → FILM → RES → IND. It sets everything: the
  function, frequency, level, offset and tolerance (ELCO ±20 %, TANTAL ±10 %, CERAMIC ±10 %, FILM ±5 %,
  RES ±1 %, IND ±20 %). Opened from a capacitor part type or after a health check, it starts on that type.
- **Nominal and tolerance, edited in place:** ▲ moves up to the NOM row (▼ goes back), ◀ ▶ pick **NOM**,
  **TOL** or **CNT**, **OK** starts editing (amber):
  - **NOM** has 4 digits and a unit. Editing starts on the decimal point: ▲ ▼ move it, which also steps the
    unit. ◀ ▶ go to a digit, ▲ ▼ change it, OK when done.
  - **TOL**: ▲ ▼ step 0.1, 0.25, 0.5, 1, 2, 5, 10, 20 %.
  - **CNT**: OK clears the counters (so does holding OFFSET).
- The **CNT** box counts good (green) and bad (red) parts; **DEV** is the deviation from NOM; the verdict
  (IN / HI / LO) shows on the right.

**The alarm (Settings → Sorting)**

Settings → page 2 → **Sorting** (or HOLD in the checker) has three rows: **Warn**, **Beep** and **LED**. Warn picks when the checker alarms:

- **BAD**: only for a part outside the tolerance,
- **OK**: only for a part inside it,
- **BOTH** (new): for every part: green LED and 1 beep if it's good, red LED and 2 beeps if not.

<p align="center">
  <img src=".github/assets/fork/22-sorting.png" alt="Sorting: Warn BOTH, Beep ON, LED ON" width="260">
</p>

</details>

## Calibration

### Short and open (Kelvin clips and pointy probes)

Each kind of lead has its own calibration: **Kelvin clips** and **pointy probes**. Settings → **Cal. Kelvin clips** or **Cal. probes** runs a **Short** step (clips on a thick bare wire) and an **Open** step (clips apart, touching nothing).

- **Full** (about 8 to 9 minutes a step): the steadiest result, best for Kelvin clips.
- **Quick** (about 2 minutes a step): best for probe leads.

Each point keeps averaging until its value is steady and throws out stray spikes. **Probes** (the first row of Settings) switches between the two calibrations.

> **Twist the pointy probe leads.** The pointy probes that come with the meter are very noisy: they have no
> extra guard wire, so untwisted leads pick up a lot of noise. For best results, twist the two leads together
> as much as possible, so that the untwisted part near the tips is as short as possible. That cancels out
> most of the noise. Twist them before you calibrate, and keep them that way when you measure.

<p align="center">
  <img src=".github/assets/fork/20-calibrate-probes.png" alt="The calibration screen for the pointy probes" width="260">
  <img src=".github/assets/fork/20b-probes-question.png" alt="Switching Probes asks first" width="260">
</p>

<details>
<summary>More detail</summary>

Settings → **Cal. Kelvin clips** or **Cal. probes** runs a short or an open calibration over all 15 points (100 Hz, 120 Hz, 1 kHz,
10 kHz and 100 kHz, each at 0.1, 0.2 and 0.6 V). The open calibration can take 20 minutes or more in a room with a lot of mains hum: the 100 and 120 Hz points keep averaging until they are steady. Keep the clips apart and still, away from power cords, chargers and LED lamps, and run it on battery if you can. Calibrate with the leads you measure with, laid out the way
you use them, and don't touch them while it runs.

- **Short:** clip both Kelvin clips onto a short piece of thick bare wire, side by side where a part's leads
  would go.
- **Open:** the clips apart, not touching anything.

**Two calibrations: Kelvin clips and pointy probes.** Each kind of lead keeps its own short and open
calibration. Settings page 1 has an entry for each: **Cal. Kelvin clips** and **Cal. probes**. Calibrating
also makes those leads the ones in use. **Probes** (Kelvin / Pointy), the first row of Settings, switches leads
without calibrating: it asks first ("Use pointy probes? Make sure the pointy probes are attached."), then
switches to that calibration at once. The pointy set starts empty (no correction) until you calibrate it.

**The calibration screen** says which leads to attach, shows the step (Short / Open, ◀ / ▶), the mode (Full /
Quick, ▲ / ▼), what the step needs, the live value, the point being measured with a progress bar, and
"Short saved" / "Open saved" at the end. OK starts. Cal. Kelvin clips starts in Full, Cal. probes in Quick.

| | Full (best for Kelvin clips) | Quick (best for probe leads) |
|---|---|---|
| Readings per point | 5 to 180 | 5 to 7 |
| Time, short or open | about 8 to 9 minutes | about 2 minutes |
| Noisiest points (0.1 V at 100 / 120 Hz) | about ±0.07 mΩ | about ±0.35 mΩ |

**How a point is measured.** Each point keeps averaging one-second readings until its value is steady: the
short until R and X are both within ±0.05 mΩ, the open until the stray capacitance is within ±0.05 pF, or until
the mode's limit. Most points are done in 5 or 6 seconds in either mode; only the noisy ones at 0.1 V and low
frequency use the extra time of Full. The range is fixed while it runs (100 Ω for the short, 100 kΩ for the
open), and your settings come back afterwards.

**Probe leads.** The open calibration also works with the pointy + / − probes, which pick up much more
capacitance than Kelvin clips. An open point that looks like lead capacitance (up to 200 pF) is stored and
removed from every reading. A point that doesn't (a part left on the clips, a touching lead) is marked unused,
and that point uses the short calibration only; the calibration never fails for it. At 100 Hz and 120 Hz an
unused open point takes the capacitance measured at 1 kHz instead.

</details>

### On-meter amplitude calibration

**What it does.** It teaches the meter how its own measuring circuits behave, using four ordinary
resistors, **on the meter itself: no precision parts and no computer needed**. The meter measures each resistor on several ranges, at several signal strengths and at all four
frequencies, and works out a correction for each range. After that, a part reads the same value whichever
range or frequency the meter uses.

**Why it matters.** Without it, the meter relies on FNIRSI's factory calibration: a few reference points
per frequency, measured once at the factory. That calibration doesn't cover how the circuits change with
signal strength, and **some meters have bad factory points**. Mine had one at 100 kHz that made parts around
10 kΩ read about 9 % low at 100 kHz. The amplitude calibration makes its own corrections for every range
it reaches (resistances up to about 100 kΩ), so the factory points aren't used there any more, and it shows
you which factory points it found to be off.

On my meter, after the amplitude calibration:

| Part | at 1 kHz | at 100 kHz |
|---|---|---|
| 10 kΩ resistor | 9.940 kΩ | 9.939 kΩ |
| 27 kΩ + 5 kΩ in series | 31.53 kΩ | 31.52 kΩ |

**What you need:** four resistors, one of each: **47 Ω, 1 kΩ, 10 kΩ and 33 kΩ**. Anything within 10 % of
those values works. Their exact values don't matter, because the meter compares each resistor with itself on
different ranges, levels and frequencies. Metal film is recommended; carbon works too.

**How to run it:**

1. Calibrate the Kelvin clips first: Settings → **Cal. Kelvin clips**, short and open.
2. Settings → **Cal. amplitude**. The screen asks for each resistor in turn. Clip it in: the measurement
   starts by itself once the meter sees the right value. Keep your hands off until it says done. Any key
   stops it, and it remembers the finished resistors, so you can continue later. **Cancel** leaves without
   saving; the meter keeps its old calibration.
3. Optionally, add your own precision resistor (below): press **Precision** after the fourth resistor.
4. **Save.** If you also use the pointy probes, redo **Cal. probes** afterwards.

**Redo one resistor.** Open **Cal. amplitude** → **Redo**, pick the resistor with ▲▼ and clip it in. The old
reading stays in use until the new one is done; then the meter saves by itself. The same list has **Add a
precision part** and **All four (start over)**.

**Your own precision resistor (optional).** The four resistors set how the ranges relate to each other. The
overall scale comes from the factory calibration, unless you give the meter something better. You can add up
to two:

- a **precision resistor, 0.1 % or better**: type the value printed on it and its tolerance;
- **any resistor whose exact value you know**, measured on a better meter: type the measured value.

Values from 100 Ω to 33 kΩ. The meter then sets its scale from these, and the more precise one counts more.
Before you save, the screen says which scale it will use.

**Bad factory points.** After saving, the result screen lists the factory calibration points that disagree
with the new calibration, for example "100 kHz, 10 kΩ point: -4.28 %" (a report only: nothing to do). On the ranges the amplitude calibration
covers, those points are no longer used. On the higher ranges, which still use the factory points, a
factory point that doesn't look like a proper resistor reading is skipped automatically, and the last good one
is used in its place.

<details>
<summary>More detail</summary>

**What is measured, per resistor.** First a settle check at 1 kHz: the reading has to stay within 30 ppm
over 20 s (at most 5 minutes; after that it goes on and notes "not settled"). Then at 1 kHz, 10 kHz and
100 kHz: the range the meter picks plus its neighbors, the neighboring amplifier gain steps of both the
voltage and the current side (up to 13 combinations). Each one is driven up a ladder of test levels (0.05 V
to 1.1 V) until it overloads, then back down on every third level. At 100 Hz each combination gets one point at 0.2 V. A point is
kept only when both channels are between 200 and 2047 ADC counts. Points go into a separate 16 KB flash
area as they are measured (up to 1023 points); a power loss keeps the finished resistors.

**The required parts** are recognized by their 1 kHz reading: 42.3-51.7 Ω, 900-1100 Ω, 9-11 kΩ and
29.7-36.3 kΩ. The order doesn't matter, and a wrong part only blinks its value in orange. **All four
(start over)** erases the stored points at the next start. A redone resistor is stored as a new one, and the
old one is marked unused only once the new one has finished. While a resistor is measured, the saved
amplitude calibration is switched off, so the factory-point check always sees the factory readings. A long
press on OK leaves the screen from anywhere.

**The fit** runs on the meter (single-precision least squares). It finds a gain and phase for each range /
current-gain combination, a gain for each voltage-gain step, and for every gain step on both sides a curve of
how its gain changes with signal size. 1 kHz sets the values. 10 kHz and 100 kHz are fitted relative to 1 kHz,
so they need no known values; 100 Hz uses the 1 kHz curves. At 100 kHz the phase comes only from parts up to
about 11 kΩ (larger parts' own stray capacitance would bias it), except on ranges only larger parts reach.

**The scale.** With your own resistors: a weighted mean, each value weighted by 1 / u² of its tolerance (a
measured value counts as about 0.02 %). Without them: the median of the four resistors' factory readings at
the end of their settle checks (100 Ω to 100 kΩ).

**The clips are taken out.** Each point has the Kelvin clips' stored short and open removed before the
fit, so the result describes the meter itself; that's why the Kelvin clips are calibrated first. A later
short or open calibration of either kind of lead is fine: the amplitude calibration stays valid. The pointy
probes' open is much larger and is measured through the new corrections, so redo it once afterwards.

**The open at 100 kHz.** Empty Kelvin clips at 100 kHz are read on a high range the amplitude calibration
doesn't reach, whose phase is off by about 30°. The stored open then looks like a capacitor plus a 1.3 MΩ
leak, and taking that leak out of corrected readings would push them up more the larger the part (10 kΩ and
31.5 kΩ ended up 0.4 % apart). So for corrected readings, an open further than 10° from a pure capacitance is
used as a pure capacitance of the same size. Readings on uncorrected ranges keep the stored open, which
cancels there.

**Factory-point check.** After the fit, each resistor's factory reading is compared with the new value. A
factory reference point more than 0.3 % off (1 % at 100 kHz) is listed, with how far off it is.

**Factory points the calibration doesn't cover.** A factory reference whose phase is more than 10° from a
resistor's (FNIRSI's 10 MΩ point at 10 kHz was -19°, its 10 kΩ point at 100 kHz +27°) wasn't read
properly; it is replaced by ten times the previous point, the last trusted point's gain.

**A cleaner test signal.** The table that makes the test sine now spans several periods where it fits, and is
tuned so its harmonics no longer fold onto the measured frequency, which caused an error at 10 kHz.

**Storage.** The result is saved in zombu4's calibration record format (GAIN plus the level tables) in the
meter's own calibration area, and zombu4's firmware reads it the same way. The previous record is kept:
`tools/lc1020e.py ocal-rollback 0` goes back to it.

</details>

## zombu4's newer changes

GitHub shows this version as some commits **ahead** of zombu4's (my own changes) and 13 commits **behind**.
Both are right as git counts them: none of zombu4's 13 commits after revision 17 is merged into this
history. Four of them are in this version anyway, copied and adapted by hand, which git doesn't count. The
other nine are about zombu4's calibration tool (`tools/ocal_run.py`) and are not in this version, which has
its own [on-meter amplitude calibration](#on-meter-amplitude-calibration) instead.

| zombu4's commit | What it does | In this version? |
|---|---|---|
| [798d778](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/798d778) | [same timing at every restart](#same-timing-at-every-restart-from-zombu4) | Yes, since 1.02.27 (one change of mine) |
| [8c84749](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/8c84749) | [steadier gain and range choice](#steadier-gain-and-range-choice-from-zombu4) | Yes, since 1.02.28 (with my own ranging rules kept) |
| [7dd73bd](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/7dd73bd) | OCAL_LEVEL: a fixed test signal size over USB | Yes, since 1.02.29 (not the part for their calibration tool) |
| [6098963](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/6098963) | gain correction that follows the signal size (id 6 tables) | The firmware side, since 1.02.31: the on-meter amplitude calibration saves these tables and the meter applies them as zombu4's firmware does. Their collector and fit tools are not included. |
| [940b4fb](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/940b4fb) | `tools/ocal_run.py`, their calibration tool | No |
| [bdb040d](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/bdb040d) | calibration revision 10c: self-planning run, id 9 gain format | No |
| 5d0431f, 8fb534c, 3377aa3, 8089f89, f2a4049 | `ocal_run.py`: asking for each resistor's actual value, heating dwell | No |
| edc43dc, 7b963a3 | quick calibration in `ocal_run.py` | No |

## Installing and building

Install as in [zombu4's instructions](#installing-zombu4s-instructions) at the bottom of this page; `make -C firmware own` builds this version. There's no
ready-made firmware file to download: a build contains data from FNIRSI's own firmware, which can't be
shared (see [LICENSE](LICENSE), section 8), so everyone builds from their own copy of the vendor's update file.

<details>
<summary><b>Notes for developers</b></summary>

- Every file I changed or added says so in its first line, as the license asks. Files taken unchanged from
  zombu4's newer commits have no such line: they are zombu4's (`firmware/own/boot.s`,
  `firmware/src/measure_32.s`, `periph_34.s` from 798d778; `firmware/src/app_02.s`, `gui_24.s`, `gui_25.s`,
  `gui_27.s` from 8c84749). To see every change, compare this
  repository with zombu4's on GitHub.
- USB: speed 1 is PREC (speed 0 also means PREC; 2 is FAST), and the Sorting warn type has a third value, 2 = BOTH ([PROTOCOL.md](PROTOCOL.md)).
  I haven't tested the FNIRSI Companion app with this version.
- New tests: `test_own_view.py`, `test_own_freq.py`, `test_own_prec.py`, `test_own_level.py`, `test_own_rlbl.py`,
  `test_own_warn.py`, and for the amplitude calibration `test_own_amp.py` (sweep), `test_own_fit.py` (fit, with
  the Python model `tests/fit_model.py`) and `test_own_ampui.py` (screens).
- USB: zombu4's OCAL_LEVEL command (a fixed test amplitude while a range is locked) is carried over; the
  amplitude calibration itself runs only from the meter's screen.
- The tools that drew the pictures and fonts are in `tools/redraw/`, with the fonts (Chakra
  Petch and Share Tech Mono, SIL Open Font License). `tools/redraw/vendor_fonts.json` isn't included:
  `vfonts.py --save` makes it from your own vendor build.
- The version is in two places: the System page text in `firmware/src/rodata_03.s` and the line near the top
  of this README. The USB INFO text stays `LC1020E V1.1 OWN`, the FNIRSI version it's based on.
- The application flash is nearly full: about 4.7 KB are left (the old splash pictures and an unused copy of
  the selected-field picture were removed to make room for the amplitude calibration).

</details>

<br>

---

# Installing: zombu4's instructions

> [!IMPORTANT]
> **The installation steps are zombu4's, not mine.** I don't repeat them here: they are in
> [GUIDE.md](GUIDE.md) (zombu4's guide, kept unchanged in this repository) and in
> [zombu4's README](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite#readme), which also has the
> [FNIRSI Companion](https://github.com/zombu4/fnirsi-companion) desktop app for readings, settings, calibration
> and updates. The same steps install my version. Please don't report problems with them to zombu4 if the
> problem is in my version. Thank you, zombu4.

> [!WARNING]
> The vendor firmware locks the flash. Unlocking it **erases the whole chip**, including the meter's
> calibration. Back it up first, exactly as the guide describes, and read the guide's warnings before you start.

The first installation needs an SWD probe. After that, updates need no probe and no key press:

    python3 -I tools/lc1020e.py update APP_OWN.uf2 --yes

# This repository

## Building

You need `arm-none-eabi` binutils, Python 3 and your own copy of the vendor update file
(`LC1020E_V1.1_250702.bin`). The vendor's fonts and pictures are not in this repository;
`make vendor-data` copies them out of your file.

    make -C firmware vendor-data IMAGE=<LC1020E_V1.1_250702.bin>
    make -C firmware check own      # vendor V1.1 rebuilt byte for byte, then our build and its .uf2

The result is `firmware/build/own/APP_OWN.uf2`.

## Testing

The tests run in an emulator of the chip, its USB device and the measurement hardware. They need
[Unicorn](https://www.unicorn-engine.org/) and a C compiler (`cc`, for the emulator's instruction
counter `tests/blockcount.c`, built on first use):

    python3 -m venv venv && venv/bin/pip install unicorn==2.1.4
    venv/bin/python -I tests/check_never_brick.py --app
    venv/bin/python -I tests/test_chain.py
    venv/bin/python -I tests/test_own_measure.py

What each test covers: [FEATURES.md](FEATURES.md#tests-tests). GitHub Actions builds the dumper and the
starter and runs their tests on every push (the other parts need the vendor files).

## Repository layout

| Folder | Content |
|---|---|
| [`firmware/`](firmware/) | The vendor application ported to assembly (`src/`) and our modules (`own/`) |
| [`bootloader/`](bootloader/) | The vendor bootloader ported to assembly, and the slot bootloader built from it |
| [`starter/`](starter/) | First stage of the two-part bootloader (flash page 0) |
| [`dumper/`](dumper/), [`swd/`](swd/) | Tools for the first backup and installation over SWD |
| [`tools/`](tools/) | Host tools: `lc1020e.py` (USB control), UF2 converter, image builders |
| [`tests/`](tests/) | Emulator tests and static checks |

## License

Non-commercial, see [LICENSE](LICENSE). Not affiliated with FNIRSI.
