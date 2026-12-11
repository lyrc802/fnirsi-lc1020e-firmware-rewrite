# FNIRSI LC1020E firmware rewrite (lyrc802's version)

<p align="center">
  <img src=".github/assets/fork/00-splash.png" alt="Splash screen: Reactance, for the LC1020E" width="320">
</p>

This is my version of **[zombu4's firmware rewrite](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite)**
for the FNIRSI LC1020E LCR meter. zombu4 did the hard part: the whole firmware rewritten from scratch,
a better measurement engine, better calibration, safe updates over USB and full USB control. Full credit
to them.

I built on top of it so the meter works the way I use it. The main additions are one big reading, part
types that set everything up for you, a capacitor health check, and a new look.

**Current version: 1.02.11.**
Based on zombu4's rewrite, revision 17 (commit 05ecb0f), which is built from FNIRSI's firmware V1.1.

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

- **[One big reading](#one-big-reading):** one large value, and two keys to choose what it shows.
- **[Part types](#part-types):** tell the meter what kind of capacitor it is, and it sets itself up.
- **[AUTO finds the part](#auto-finds-the-part):** resistor, capacitor or inductor, recognized by itself.
- **[Capacitor health check](#capacitor-health-check):** GOOD, CHECK or BAD for a capacitor, with the reasons.
- **[Checker](#checker):** sort parts against a value and tolerance you set on the screen.
- **[AVG mode](#avg-mode):** a steady value from a continuous average of the readings.
- **[MEASURING and settle beep](#measuring-and-settle-beep):** see, or hear, when a reading is ready.
- **[Screen saver](#screen-saver):** a dark screen after 1, 5 or 10 minutes without a key press.
- **[Custom frequency](#custom-frequency):** measure at any frequency from 20 Hz to 200 kHz.
- **[Display](#display):** `----` and `SHORT` instead of `0L`, and a few smaller changes.
- **[Calibration](#calibration):** separate calibrations for Kelvin clips and pointy probes; Full or Quick; each point averages until it is steady.
- **[New look and key help](#new-look-and-key-help):** redrawn screens, and a help page for every key.

## One big reading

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

## Part types

In **C**, the **RANGE** key picks the kind of capacitor: electrolytic (ELCO), tantalum, ceramic or film. The
meter then sets the right test frequency, level and DC offset for it. Ceramic and film even pick their
frequency from the value they measure.

In **L**, RANGE picks an inductance band (µH to H, each with its own test frequency). On AUTO the meter finds
the band by itself.

In **R** and **Z**, RANGE picks the resistor range (100Ω, 1KΩ, 10KΩ, 100KΩ). On AUTO the meter finds the right
range by itself, and the field shows the range it is using.

In **R, Z, C and L** the meter also picks the test level for in-circuit readings. 0.6 V can switch on diodes and
transistors that sit in parallel with the part, so a resistor reads low and a ceramic capacitor can read picofarads
instead of microfarads. Once the part is on the probes, the meter measures at the normal level and again at 0.1 V
with no DC offset (if both read 100 kΩ or more, 0.1 V is too weak to trust, so it stays). If the two agree (R within
2 %, C, L and Z within 10 %, since ceramics and ferrite cores really change a little with the level), it goes back
to the normal level; if not, it tries 0.3 V with no offset and keeps 0.3 V if that matches 0.1 V, otherwise 0.1 V.
The normal level is 0.6 V, except ELCO and TANTAL: 0.3 V with no offset in C and D (in circuit the polarity is
unknown; ESR, HEALTH and the checker keep the 0.5 V offset). In C the steps must agree on both C and D (a junction
adds loss before C moves). C checks every part type (not in ESR or HEALTH);
L checks once AUTO has found the band. LEVEL and OFFSET show the choice, and MEASURING... stays on until it is done
(about 1-3 s). Lifting the probes, or shorting them, goes back to the normal settings, and in C and L a
clearly different part (impedance 3 times off) starts the check again. This only catches parallel paths that change
with the voltage; a plain resistor in parallel reads the same at every level.

**AUTO or MANUAL.** A small tag above the RANGE title shows which one is on. Each Func starts on **AUTO**. As soon
as you set RANGE, FREQ, LEVEL or OFFSET yourself, it says **MANUAL**, and the meter stops changing anything by
itself: no range lock, no level check, no automatic frequency or band, and lifting the probes or changing the part
no longer resets anything. **Hold RANGE** to go back to AUTO (or press the Func key). AUTO is not one of the RANGE
choices any more: in R and Z the first RANGE press keeps the range in use and makes it manual, the next ones step
through the four ranges. In C, picking a part type with RANGE stays on AUTO (it is a preset); in L, picking a band
is manual.

<p align="center">
  <img src=".github/assets/fork/24-range-auto.png" alt="R on AUTO: the tag AUTO above RANGE, the field shows the range in use, 100KΩ" width="260">
  <img src=".github/assets/fork/25-range-manual.png" alt="R after a RANGE press: the tag MANUAL above RANGE, range 100Ω" width="260">
</p>
<p align="center"><sub>R on AUTO, then MANUAL after RANGE presses. Hold RANGE to go back to AUTO.</sub></p>

<p align="center">
  <img src=".github/assets/fork/02-c-esr.png" alt="C:[ESR] with part type ELCO: 100 kHz, 0.3 V, offset 0.5 V" width="260">
</p>

<details>
<summary>More detail</summary>

In C, RANGE picks the kind of capacitor, and in L an inductance band; that sets frequency, level, DC offset
and circuit. The RANGE field always shows the item; changing one of those by hand turns on the small MANUAL tag
above it (RANGE brings the item's settings back).

| Reading | Part types |
|---|---|
| `[C]`, `C:[PHASE]`, `C:[Q]`, `C:[X]` | **ELCO** (electrolytic: 120 Hz, 0.3 V, offset 0.5 V, series) · **TANTAL** (same) · **CERAMIC** · **FILM** |
| `C:[ESR]` | **ELCO** (100 kHz, 0.3 V, offset 0.5 V, series) · **TANTAL** (same) · **FILM** (100 kHz, 0.6 V, series) |
| `C:[D]` | **ELCO** (120 Hz) · **TANTAL** · **CERAMIC** · **FILM** (both 1 kHz, 0.6 V) |
| `C:[HEALTH]` | ELCO · TANTAL · X7R · C0G · PP FILM · PET FILM |
| L | 0-100u (100 kHz) · 0.1-10m (10 kHz) · 10m-1 (1 kHz) · 1+ (100 Hz) (henries, 0.6 V) |

- C starts on ELCO. Only ELCO and TANTAL get the DC offset and the series circuit; the others use 0.6 V, no
  offset and automatic circuit.
- **CERAMIC and FILM pick their own frequency:** they start at 1 kHz, and once the reading settles they move
  to 100 kHz below 1 nF, 1 kHz below 10 µF, or 120 Hz above. Setting FREQ by hand turns this off (MANUAL)
  until you hold or press RANGE.
- **L on AUTO finds the band:** a rough reading at 10 kHz, then the band for that inductance. Taking the part
  off goes back to AUTO (not in MANUAL).
- **R and Z on AUTO lock the range** once the reading settles (the field then shows it, e.g. `1KΩ`), so the
  value stops hopping between ranges. R also sets the frequency (100 Hz from 100 kΩ up, else 1 kHz). Taking
  the part off, or putting on a very different one, unlocks it (not in MANUAL).

</details>

## AUTO finds the part

Clip on any part with the meter on AUTO, and it works out whether it's a resistor, capacitor or inductor and
switches to it. For a capacitor, it reminds you that RANGE sets the type.

<p align="center">
  <img src=".github/assets/fork/11a-auto-waiting.png" alt="AUTO waiting for a part: 1 kHz, 0.6 V" width="260">
  <img src=".github/assets/fork/11-auto-finder.png" alt="A capacitor found: switched to C, hint CAPACITOR - RANGE sets type" width="260">
</p>
<p align="center"><sub>AUTO waiting for a part, then a capacitor found and the meter switched to C.</sub></p>

<details>
<summary>More detail</summary>

AUTO measures at 1 kHz, 0.6 V, no offset. Once it's sure what the part is, it switches:

- resistor → **R** (with the range lock),
- inductor → **L**, with its band found,
- capacitor → **C** as **CERAMIC**, never with the electrolytic offset on an unknown part, plus the hint
  *"CAPACITOR - RANGE sets type"*. The first RANGE press then goes straight to ELCO.

Taking the part off returns to AUTO. Once you press <img src=".github/assets/fork/key-sec.png" alt="Secondary key (X, D, Q, theta, ESR)" height="44" align="absmiddle"> yourself, it stays in the function it found.

</details>

## Capacitor health check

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
   clip and the **−** lead (the stripe) to black. The meter puts a small DC offset (0.5 V) across the part
   while measuring, which is how these capacitors are tested properly. Reversed, the readings are less
   accurate, mostly the loss (D) and ESR. A short test at that low voltage is unlikely to harm the part.
   The meter runs the steps for that type and waits for each reading to
   settle, showing the limits it will judge by:

   | Type | Steps |
   |---|---|
   | ELCO, TANTAL | ESR at 100 kHz, then C and D at 120 Hz |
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

All checks run at a low test voltage (0.3-0.6 V) and room temperature. A fault that only appears near the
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

## Checker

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

## AVG mode

A steady value from a continuous average of the readings. The longer the part stays on, the steadier the value
gets, and it starts over by itself when you change parts. **SPEED** steps SLOW → AVG → FAST; AVG takes
MEDIUM's place.

<details>
<summary>More detail</summary>

SPEED steps SLOW → AVG → FAST. AVG takes the place of zombu4's MEDIUM.

- The display updates 4 times a second, but what it shows is a running average of **every measurement
  since the part went on**, so it settles closer to the true value the longer the part stays on.
- It averages the raw impedance and works out C, L, R, D, Q and θ from that, so all readings agree.
- It starts over by itself on a new part, lifted probes, overload, any setting change, the meter's own
  range or band switches, and HOLD.
- It skips the first quarter second after contact, and a brief wobble of the clips on the same part
  doesn't restart it.

</details>

## MEASURING and settle beep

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

## Screen saver

Settings → page 2 → **Screen saver**: OFF, 1min, 5min or 10min. When no key has been pressed for that long, the
screen goes black and "Reactance" moves to a new place every few seconds. Press any key to get the screen back;
that press does nothing else.

<p align="center">
  <img src=".github/assets/fork/23-screen-saver.png" alt="Screen saver: Reactance on a black screen (drawn from the meter font; a USB screenshot wakes it)" width="260">
  <img src=".github/assets/fork/19-settings-2.png" alt="Settings page 2: Screen saver 1min" width="260">
</p>

<details>
<summary>More detail</summary>

Only times shorter than **Off Time** are offered: with Off Time 5min the choices are OFF and 1min; with 15min,
30min or NO, all of them. If Off Time is later set shorter than the screen saver time, the screen saver shows OFF.
◀ steps back, OK and ▶ step forward. Measuring goes on under the screen saver, and a computer talking to the
meter over USB keeps it away, as it keeps the meter from turning off. The setting is saved like the other settings.

</details>

## Custom frequency

Long-press **FREQ** to set a custom frequency from 20 Hz to 200 kHz.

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

## Display

- **Fewer digits than the factory firmware, on purpose.** The factory firmware shows up to 19,999 counts
  (4½ digits) and up to 4 decimals. This one shows 4 digits (9,999 counts) for R, C, L, |Z| and X,
  3 decimals for D, 1 decimal for Q below 100 (none above) and 0.1° for θ. The meter's accuracy (see the
  accuracy table in its manual) doesn't reach that fifth digit: on the factory screen it was mostly noise
  that kept changing. The readings sent over USB keep the full 19,999 counts.
- Capacitance stays in µF up to 9999 µF; values below 1 Ω show in mΩ.
- `----` when nothing is connected (no part, no reading, or out of range) and, in C, `SHORT` for shorted
  probes, instead of `0L`.
- At SLOW and FAST, the shown value only changes once the reading moves by 1.5 counts of the last digit
  (at once for a new part), so the last digit doesn't flicker. At AVG every new value shows, since the
  running average settles on its own.
- **Orange digits** mean the reading is outside the manual's accuracy table for that range and frequency.

## Calibration

Settings → **Cal. Kelvin clips** or **Cal. probes** runs a short or an open calibration over all 15 points (100 Hz, 120 Hz, 1 kHz,
10 kHz and 100 kHz, each at 0.1, 0.3 and 0.6 V). Calibrate with the leads you measure with, laid out the way
you use them, and don't touch them while it runs.

- **Short:** clip both Kelvin clips onto a short piece of thick bare wire, side by side where a part's leads
  would go.
- **Open:** the clips apart, not touching anything.

**Two calibrations: Kelvin clips and pointy probes.** Each kind of lead keeps its own short and open
calibration. Settings page 1 has an entry for each: **Cal. Kelvin clips** and **Cal. probes**. Calibrating
also makes those leads the ones in use. **Probes** (Kelvin / Pointy), the first row of Settings, switches leads
without calibrating: it asks first ("Use pointy probes? Make sure the pointy probes are attached."), then
switches to that calibration at once. The pointy set starts empty (no correction) until you calibrate it.

> **Twist the pointy probe leads.** The pointy probes that come with the meter are very noisy: they have no
> extra guard wire, so untwisted leads pick up a lot of noise. For best results, twist the two leads together
> as much as possible, so that the untwisted part near the tips is as short as possible. That cancels out
> most of the noise. Twist them before you calibrate, and keep them that way when you measure.

<p align="center">
  <img src=".github/assets/fork/20-calibrate-probes.png" alt="The calibration screen for the pointy probes" width="260">
  <img src=".github/assets/fork/20b-probes-question.png" alt="Switching Probes asks first" width="260">
</p>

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

## New look and key help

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
| **LEVEL** | next test level | - |
| **OFFSET** | next DC offset | checker: clear the counters |
| **RANGE** | next part type or range (MANUAL) | back to AUTO; health check: open its window |
| **SPEED** | SLOW → AVG → FAST | series / parallel / auto |
| **HOLD** | hold the reading; in the checker: Sorting screen | checker |
| **OK** | open / set | settings |
| **▲ ▼** | change a value, move in a menu | - |
| **◀ ▶** | next field, next health-check page | - |
| **⏻** | - | power off |

The fonts are Chakra Petch and Share Tech Mono (SIL Open Font License); the tools that drew the screens are in `tools/redraw/`.

</details>

## Versions

- **1.02.11** (2026-12-10): In C the level check compares C and D, not just the impedance. CERAMIC and FILM move to a higher frequency when a resistor in parallel dominates the reading (D x frequency). ELCO and TANTAL measure without the 0.5 V offset in C and D (ESR, HEALTH and the checker keep it).
- **1.02.10** (2026-12-10): The level check skips readings below about 50 pF (lifted probes read a few pF from the hand nearby, and the check ran on thin air). A diode or transistor in parallel can only lower the impedance, so a few-pF reading is never a junction effect.
- **1.02.9** (2026-12-10): C and L level check: a short (probes together) counts as no part and resets it, and a clearly different part (3x impedance) starts it again; before, open probes reading their own few pF counted as the part, and the real one was never checked.
- **1.02.8** (2026-12-10): Fixes for the C level check: a ceramic whose 0.6 V reading looked like a few pF skipped the check; now 0.1 V is always tried, and only when both read 100 kΩ or more does it stay. In C, lifted probes at 100 kHz (reading a few pF at an impossible phase) now count as lifted, so CERAMIC goes back to 1 kHz instead of getting stuck at 100 kHz.
- **1.02.7** (2026-12-10): The automatic test level (0.6 V checked against 0.1 V and 0.3 V) now also runs in C, L and Z, not just R. ELCO and TANTAL are checked with the DC offset off. In C, CERAMIC and FILM pick their frequency after the level is chosen, and lifting the probes goes back to the part type's own settings.
- **1.02.6** (2026-12-10): AUTO or MANUAL: a small tag above RANGE shows which; setting RANGE, FREQ, LEVEL or OFFSET yourself turns on MANUAL, and then nothing changes by itself (no range lock, level check, automatic frequency or band, no return to AUTO when the probes are lifted); hold RANGE (or press the Func key) for AUTO again. AUTO is no longer a RANGE choice; R and Z on AUTO show the range in use. R level check only below 100 kΩ (a 200 kΩ resistor read 400-650 kΩ at 0.1 V, so the check kept switching levels and starting over). The splash picture uses 10 colours instead of 16 (flash space).
- **1.02.5** (2026-12-10): Fixes: using the checker (compare screen) could change the ELCO grade of C:HEALTH (Standard / Low ESR) or show garbage in its window (the two shared one memory word). In R, open probes reading as inductive (100 Hz, 100 kΩ range) now count as lifted, so the range, frequency and level reset. The screen saver no longer wakes on a new part (keys only, as in 1.02.3).
- **1.02.4** (2026-12-10): R: automatic test level for in-circuit resistors (0.6 V, checked against 0.1 V, then 0.3 V; a level set by hand is kept until the probes are lifted). The screen saver also wakes when a new part's reading settles.
- **1.02.3** (2026-12-03): Screen saver (Settings page 2: OFF, 1min, 5min or 10min, only times shorter than Off Time): a black screen with "Reactance" moving around; any key brings the screen back (that key does nothing else). System moved to a page 3 of its own.
- **1.02.2** (2026-12-03): Pointy probes: the reading is now corrected with the probes' calibration as a full vector. Before, the meter's factory references were adjusted with the probes' open calibration, which broke them at 10 kHz and 100 kHz, and the meter fell back to subtracting only the size of the short: small inductors read too low, or 0.0 at 10 kHz. The references now always use the Kelvin calibration.
- **1.02.1** (2026-12-03): Calibration: separate calibrations for Kelvin clips and pointy probes (Cal. Kelvin clips / Cal. probes; Settings → Probes asks before switching) on a new full calibration screen; Full or Quick (▲ / ▼); each point averages until it is steady (at most 180 readings in Full, 7 in Quick) instead of taking 3 (short) or 7 (open), on a fixed range; the open calibration no longer fails with probe leads (lead capacitance up to 200 pF is used). The splash screen's small text lines use the menu font. Settings: Probes and the two calibrations first, Sorting moves to page 2; HOLD in the checker opens and closes the Sorting screen. From now on versions go 1.02.1, 1.02.2, ...
- **1.02** (2026-12-03): Health check, TANTAL: loss limits raised a little (0.10 up to 68 µF, 0.15 up to 220 µF), so no tantalum within its datasheet is called BAD. AVG: the display no longer holds the last digit, so the running average settles on its own.
- **1.01** (2026-12-03): Health check, ELCO: choose Standard or Low ESR. Standard (the default) judges ESR against typical values for ordinary electrolytics (Peak Atlas table), so a good ordinary part is no longer called BAD.
- **1.00** (2026-12-03): first release.

## Installing and building

Install and build as in zombu4's instructions below; `make -C firmware own` builds this version. There's no
ready-made firmware file to download: a build contains data from FNIRSI's own firmware, which can't be
shared (see [LICENSE](LICENSE), section 8), so everyone builds from their own copy of the vendor's update file.

<details>
<summary><b>Notes for developers</b></summary>

- Every file I changed or added says so in its first line, as the license asks. To see every change,
  compare this repository with zombu4's on GitHub.
- USB: speed 1 is AVG, and the Sorting warn type has a third value, 2 = BOTH ([PROTOCOL.md](PROTOCOL.md)).
  I haven't tested the FNIRSI Companion app with this version.
- A few of zombu4's emulator tests now fail because the screens changed: `tests/test_own_func.py` f21, f27,
  f29 and f31, and `tests/test_own_dset.py` d06. New tests: `test_own_view.py`, `test_own_freq.py`,
  `test_own_avg.py`, `test_own_hys.py`, `test_own_rlbl.py`, `test_own_warn.py`.
- The tools that drew the pictures, fonts and splash screen are in `tools/redraw/`, with the fonts (Chakra
  Petch and Share Tech Mono, SIL Open Font License). `tools/redraw/vendor_fonts.json` isn't included:
  `vfonts.py --save` makes it from your own vendor build.
- The version is in two places: the splash (`tools/redraw/gen_splash.py`) and the System page text in
  `firmware/src/rodata_03.s`. The USB INFO text stays `LC1020E V1.1 OWN`, the FNIRSI version it's based on.
- The application flash is nearly full: about 1 KB is left.

</details>

<br>

<p align="center">
  <img src=".github/assets/fork/zombu4-banner.png" alt="zombu4's original README. Everything below is zombu4's, unchanged, and describes their original firmware." width="100%">
</p>

*Its install and build steps apply to my version too.*

# FNIRSI LC1020E firmware rewrite

Replacement firmware for the **FNIRSI LC1020E** LCR meter in **Thumb-2 assembly**:
a new measurement core, calibration and display, a two-part bootloader that an interrupted update
cannot break, and full control over USB.

<p align="center">
  <img src=".github/assets/screen-measure.png" alt="Measure screen: the main reading and the secondary reading" width="320">
  <img src=".github/assets/screen-compare.png" alt="Compare screen: nominal value, tolerance, verdict and counters" width="320">
  <img src=".github/assets/screen-settings.png" alt="Settings menu: sorting, brightness, volume, off time, calibration" width="320">
</p>
<p align="center"><sub>Screenshots taken over USB from a meter running this firmware.</sub></p>

## What's new compared to the vendor firmware

| | |
|---|---|
| **Measurement** | New core: whole signal periods, DFT with a noise estimate, complex averaging, settle times, saturation detection |
| **60 Hz** | A test frequency next to 100 Hz, 120 Hz, 1 kHz, 10 kHz and 100 kHz |
| **Honest readings** | OL outside the manual's measurement range, amber digits outside its accuracy table, no impossible negative values |
| **AUTO** | R / C / L and series / parallel chosen with hysteresis, so the display does not flip back and forth |
| **Calibration** | New open / short sweep with complex compensation, adaptive averaging per point, plus a separate gain calibration area |
| **Compare mode** | HI / IN / LO judged once per part, asymmetric and IEC-letter tolerances, a secondary limit, counters |
| **Settings** | Kept in two copies, so a power cut during a save never loses them or the calibration |
| **Updates** | Copy a `.uf2` file to the meter's USB drive; an interrupted update leaves the meter in update mode |
| **USB control** | Every key, setting and reading, screenshots, backups and updates over USB ([PROTOCOL.md](PROTOCOL.md)) |
| **Everyday use** | English only, Off Time and low-battery power-off, a crystal-fault message instead of silent restarts |

Everything in detail: [FEATURES.md](FEATURES.md).

## Companion app

[**FNIRSI Companion**](https://github.com/zombu4/fnirsi-companion) is a desktop program for Windows,
macOS and Linux that works with this firmware: live readings, compare mode, the meter's settings,
calibration, backups and updates.

## Installing

> [!WARNING]
> The vendor firmware locks the flash. Unlocking it **erases the whole chip**, including the meter's
> calibration. Back it up first, exactly as the guide describes, and read the guide's warnings before
> you start.

The first installation needs an SWD probe. [GUIDE.md](GUIDE.md) walks through it, with the output to
expect at every step:

1. Wire the probe and back up the flash (sections 3 to 6).
2. Remove the read protection and write the backup back (sections 7 to 9).
3. Install the two-part bootloader and this firmware (sections 10 and 11).

After that, updates need no probe and no key press:

    python3 -I tools/lc1020e.py update APP_OWN.uf2 --yes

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
