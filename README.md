# FNIRSI LC1020E firmware rewrite

**>>>WORK IN PROGRESS<<<**

*Built on [zombu4's firmware rewrite](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite) and changed from it by lyrc802 (2026), with Claude.*

<p align="center">
  <img src=".github/assets/fork/measure-r.png" alt="Measuring a resistor: 4.683 kilohm" width="260">
  <img src=".github/assets/fork/health-good.png" alt="Capacitor health check: GOOD" width="260">
  <img src=".github/assets/fork/cal-whole.png" alt="Calibration screen, whole meter" width="260">
</p>

Replacement firmware for the **FNIRSI LC1020E** LCR meter. It adds a calibration you can do on the meter itself with
seven ordinary resistors, a health check for capacitors, one big reading, a precision mode, and a new look.

**Credit where it's due.** [zombu4](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite) did the hard part:
FNIRSI's firmware turned into source code that rebuilds byte for byte, a new measuring engine, a safe way to
update, and full control over USB. This version stands on that work. Thank you, zombu4.

**Current version: 1.02.88.** Based on zombu4's revision 17 (commit 05ecb0f), which is built from FNIRSI's firmware V1.1.

> [!IMPORTANT]
> **Made with Claude, and lightly tested.** I'm not a programmer. These changes were written with
> [Claude Code](https://claude.com/claude-code) and tested on one meter, mine. The newest changes (1.02.86 to
> 1.02.88) have only run in the test emulator so far. Use it at your own risk, and keep the backup that the
> install steps make.

> [!NOTE]
> **Shared as is.** You're welcome to fork it and change it to suit you, under the [license](#license). I'm not
> accepting pull requests. If something is wrong in this version, please don't report it to zombu4.

## Features at a glance

Every feature says where it comes from:

- **`NEW`** means it isn't in zombu4's version.
- **`SUBSTANTIALLY MODIFIED`** means zombu4's version has it too, but most of how it works here is different. Some of their code still runs.
- **`MODIFIED`** means it's in zombu4's version and still uses their code. The text says what is different here.

| Feature | | In one line |
|---|---|---|
| **[Calibration](#calibration)** | | |
| [Whole-meter calibration](#whole-meter-calibration) | `NEW` | Makes every range, level and frequency agree, with 7 ordinary resistors and no computer |
| [Clips and probes calibration](#clips-and-probes-calibration) | `SUBSTANTIALLY MODIFIED` | Removes the error of the leads; Kelvin clips and pointy probes each keep their own |
| **[The screen and the keys](#the-screen-and-the-keys)** | | |
| [What each key does](#what-each-key-does) | `MODIFIED` | Short and long press of every key, also shown on the meter |
| [One big reading](#one-big-reading) | `NEW` | One large value; a key steps through the others |
| [New look](#new-look) | `NEW` | Every screen redesigned: colors, fonts, icons and settings pages |
| [Screen saver](#screen-saver) | `NEW` | Protects the display when the meter sits idle |
| **[Measuring](#measuring)** | | |
| [AUTO finds the part](#auto-finds-the-part) | `MODIFIED` | Clip on any part and the meter switches to the right function |
| [Part types and ranges](#part-types-and-ranges) | `NEW` | Pick the kind of part and the meter sets itself up |
| [FAST and PREC](#fast-and-prec) | PREC is `NEW` | A quick look, or an average that keeps getting steadier |
| [Safe test level](#safe-test-level) | `NEW` | 0.2 V for everything; capacitors can't get too much by accident |
| [DC offset](#dc-offset) | `MODIFIED` | A steady 0.5 V for big electrolytics; switches itself off |
| [Custom frequency](#custom-frequency) | `NEW` | Any test frequency from 20 Hz to 100 kHz |
| [Mains setting](#mains-setting) | `NEW` | Keeps 50 or 60 Hz hum away from the reading |
| [MEASURING note and settle beep](#measuring-note-and-settle-beep) | `NEW` | Tells you when the reading is ready |
| **[Checking parts](#checking-parts)** | | |
| [Capacitor health check](#capacitor-health-check) | `NEW` | GOOD, CHECK or BAD, with the reason |
| [Checker](#checker) | `MODIFIED` | Sorts a pile of parts against a value and tolerance |

What this version takes from zombu4 as it is: [Kept from zombu4](#kept-from-zombu4).

---

## Calibration

The most important part of this version. Everything is under **Settings → Calibration**, in three tabs: **Kelvin
clips**, **Probes** and **Whole meter**. Each screen says what you need and how long it takes.

<p align="center">
  <img src=".github/assets/fork/cal-kelvin.png" alt="Calibration, Kelvin clips tab" width="260">
  <img src=".github/assets/fork/cal-probes.png" alt="Calibration, Probes tab" width="260">
  <img src=".github/assets/fork/cal-whole.png" alt="Calibration, Whole meter tab" width="260">
</p>

Do the whole meter first if you want the best accuracy, then the clips. If you only change your clips, redo just the clips.

### Whole-meter calibration

**`NEW`** Not in zombu4's version.

The meter has many ranges and gain steps inside, and each one is slightly off in its own way. So the same resistor can
read a little differently at another level, range or frequency. This calibration measures those differences and
removes them.

You need **seven resistors: 10 Ω, 47 Ω, 1 kΩ, 10 kΩ, 120 kΩ, 470 kΩ and 2.2 MΩ**. Ordinary ones are fine: each can be up
to 10 % off. You don't need precision parts or a computer. The meter asks for them one at a time, starts by itself when
the right one is clipped in, and beeps with a green light when it's done.

<p align="center">
  <img src=".github/assets/fork/whole-list.png" alt="The seven resistors you need" width="260">
  <img src=".github/assets/fork/whole-clip.png" alt="The meter asks for the first resistor" width="260">
  <img src=".github/assets/fork/whole-run.png" alt="Measuring the first resistor" width="260">
</p>

<details>
<summary><b>More details</b></summary>

**How it goes**

1. Unplug USB and run the meter on its battery. The computer adds noise.
2. Settings → Calibration → **Whole meter** → Start. The first time, it offers to calibrate the Kelvin clips first.
3. For each resistor, say what kind it is:
   - **Ordinary**: anything within 10 %.
   - **Tight tolerance**: 0.1, 0.05, 0.02 or 0.01 %. You enter the value printed on it.
   - **Measured**: you know its exact value from a good meter, and enter that.
4. Clip it in and leave it alone. If it's the wrong one, the meter says so and doesn't start.
5. After the seventh, the meter does the math by itself. Press **Save**, then calibrate the Kelvin clips again (and the
   probes, if you use them).

<p align="center">
  <img src=".github/assets/fork/whole-kind.png" alt="What kind of resistor is it: Ordinary, Tight tolerance or Measured" width="260">
  <img src=".github/assets/fork/whole-end.png" alt="Ready to save" width="260">
  <img src=".github/assets/fork/whole-saved.png" alt="Saved; last step: the Kelvin clips" width="260">
</p>

**It takes a few hours, but not in one go.** You can pause between resistors, or turn the meter off. Finished resistors are
kept. Only the one being measured starts over. You can also redo a single resistor later. Until you press Save, the meter
keeps using its old calibration.

**How ordinary resistors can be enough.** The meter measures the same resistor in many different ways: other ranges, gains,
test levels and frequencies. The resistor doesn't change, so any difference between those readings is the meter's own
error. The seven resistors overlap, so together they tie all the ranges to each other.

What ordinary resistors can't tell is the true value of an ohm. For that, the meter keeps FNIRSI's factory setting at 1 kHz.
If one or more of your resistors is a precision part, or you know its exact value, the meter uses it to correct that too.

**What it corrects**

- the size and the phase of the reading, in every range and gain step;
- small changes with the size of the test signal;
- the frequency, from 20 Hz to 100 kHz, also between the standard frequencies;
- the small shift the 0.5 V [DC offset](#dc-offset) causes with resistors and coils.

While it runs, the meter goes back to a 1 kHz check again and again, so a resistor that warms up slowly doesn't spoil the
result. If a clip moves, it notices.

**What it achieved on my meter** (one meter, one run). This is how far the readings of each resistor at 1 kHz still
disagreed with each other afterward, over all ranges and levels:

| 10 Ω | 47 Ω | 1 kΩ | 10 kΩ | 120 kΩ | 470 kΩ | 2.2 MΩ |
|---|---|---|---|---|---|---|
| 0.007 % | 0.007 % | 0.009 % | 0.009 % | 0.009 % | 0.011 % | 0.032 % |

That says how well the meter agrees with itself. How close it is to the true value still depends on the factory setting or
on your precision resistor.

**Whose code.** The measuring run, the math and the screens are new (`amp.s`, `recs.s`, `fit.s`, `fq.s`, `fcal.s`,
`ampui.s`). The results are saved and applied through zombu4's gain correction (`ocal.s`), which I extended. zombu4 has
a calibration tool for the same job that runs on a computer. This version doesn't use it, but the 15 test levels it steps
through (0.05 to 1.1 V) come from there.

</details>

### Clips and probes calibration

**`SUBSTANTIALLY MODIFIED`** New here: averaging until each point is steady, a fixed range for Short and for Open, a check at
31.6 kHz, a correction at any frequency, separate calibrations for clips and probes (zombu4's version has no probe
calibration), and all the screens. From zombu4: the order of the steps, the Open math, and keeping the old calibration if
the new one fails. The idea of 15 points at three levels comes from FNIRSI.

Clips, probes and their cables add a little resistance and capacitance of their own to every reading. This calibration
measures them and takes them out. There are two steps: **Short** (both clips on one piece of bare wire) and **Open** (clips
apart, touching nothing).

The Kelvin clips and the pointy probes **each keep their own calibration**. Settings → **Probes** switches between them.

<p align="center">
  <img src=".github/assets/fork/cal-short-ask.png" alt="The checklist: Short, then Open" width="260">
  <img src=".github/assets/fork/cal-short-run.png" alt="Short calibration running, 29 percent" width="260">
</p>

<details>
<summary><b>Leads for the most accurate readings</b></summary>

You don't need this for everyday measuring. It helps with very small resistances and inductances, and with small capacitors.

<p align="center">
  <img src=".github/assets/fork/leads-twisted.svg" alt="Twist the two wires of each clip, then the two pairs around each other, and leave only as much loose as the part needs" width="760">
</p>

1. Twist the two wires of each Kelvin clip around each other.
2. Twist the two pairs together, leaving just enough loose at the ends to reach the part.
3. Lay the leads the way they'll be when you measure. Hold the two clips together with a rubber band, so they can't move.
4. **Short:** clip both clips onto the same very short piece of bare wire, close together.
   - Don't clip the clips to each other. That gives a false reading, which can even be negative.
   - Don't plug FNIRSI's U-shaped shorting plate into the meter's slots for this. The clips have to be part of the Short. You
     can clip both clips onto the plate instead of a wire.
5. **Open:** close each clip on itself, with the clips as far apart as they'll be on the part.
6. If you move the clips or change how the leads lie, do the Short and Open again.

Twisted leads give steadier readings, because moving them changes less. How much it helps depends on your leads and your meter.

</details>

<details>
<summary><b>More details</b></summary>

- **Time:** about 15 minutes for Kelvin clips and about 5 minutes for probes, Short and Open together. Hands off while it
  runs.
- **When to redo it:** when you change clips or probes, and after a whole-meter calibration.
- **15 points plus a check.** It measures 100 Hz, 120 Hz, 1 kHz, 10 kHz and 100 kHz at three test levels. A 16th
  measurement at 31.6 kHz checks that the result also holds in between. If that check misses, you get one beep and no green light.
- **Frequencies in between** are worked out from what a lead really is (a little resistance, inductance and capacitance), so a
  [custom frequency](#custom-frequency) is corrected too.
- **Stop** asks first, and your old calibration stays until the new one is finished.
- One whole-meter calibration serves both the clips and the probes.

</details>

---

## The screen and the keys

### What each key does

**`MODIFIED`** Already there: most short presses, and holding OK, HOLD, SPEED, OFFSET and power. Different here: a short press of power, holding FREQ,
LEVEL and RANGE, what some short presses step through, and the help pages on the meter.

Most keys do one thing on a short press and another on a long press (hold about a second). You don't have to remember it:
Settings → **Keys** shows this list on the meter.

| Key | Short press | Long press |
|---|---|---|
| <img src=".github/assets/fork/key-func.png" alt="Function key: AUTO, R, C, L, Z" height="44" align="absmiddle"> | Next function: AUTO, R, C, L, Z | |
| <img src=".github/assets/fork/key-sec.png" alt="Second key: X, D, Q, theta, ESR" height="44" align="absmiddle"> | Next reading of the same part: ESR, D, Q and so on | |
| **FREQ** | Next test frequency | Type your own frequency |
| **LEVEL** | Next test level | Type your own level |
| **OFFSET** | 0.5 V DC offset on or off | Checker: clear the counters |
| **RANGE** | Next part type or range | Back to AUTO. In the health check: open its window |
| **SPEED** | FAST or PREC | Series, parallel or automatic circuit |
| **HOLD** | Freeze the reading. In the checker: sorting alarm | Open or close the checker |
| **OK** | Open or set | Settings |
| **▲ ▼** | Change a value, move in a menu | |
| **◀ ▶** | Next field or page | |
| **⏻** | Home: straight to the measuring screen, from any menu | Power off |

<p align="center">
  <img src=".github/assets/fork/keys-1.png" alt="Keys help, page 1" width="260">
  <img src=".github/assets/fork/keys-2.png" alt="Keys help, page 2" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- **In a window** (frequency, level, health check): ◀ ▶ pick a digit or field, ▲ ▼ change it, OK accepts, long OK cancels.
- **On the calibration screens** the keys work real buttons: move to one with the arrows and press OK. A button that would
  lose something asks first.
- **AUTO or MANUAL** shows above RANGE. When you change the frequency, level, offset or range yourself, the tag turns to MANUAL
  and the meter stops adjusting things on its own. Hold RANGE to go back to AUTO. In Z, only RANGE does this.

</details>

### One big reading

**`NEW`** Not in zombu4's version.

The measuring screen shows one large value, easy to read from across the bench. The corner says what it is: `[C]` is
capacitance, `C:[ESR]` is the ESR of a capacitor.

<img src=".github/assets/fork/key-func.png" alt="Function key: AUTO, R, C, L, Z" height="44" align="absmiddle"> picks what to measure. <img src=".github/assets/fork/key-sec.png" alt="Second key: X, D, Q, theta, ESR" height="44" align="absmiddle"> steps through the other readings of the same part.

<p align="center">
  <img src=".github/assets/fork/measure-c.png" alt="Capacitance: 94.60 microfarad" width="260">
  <img src=".github/assets/fork/c-esr.png" alt="The same capacitor, ESR: 182.9 milliohm" width="260">
  <img src=".github/assets/fork/measure-l.png" alt="Inductance: 1.013 millihenry" width="260">
</p>

<details>
<summary><b>More details</b></summary>

| Function | <img src=".github/assets/fork/key-sec.png" alt="Second key: X, D, Q, theta, ESR" height="44" align="absmiddle"> steps through |
|---|---|
| C | C → ESR → HEALTH → PHASE → D → Q → X |
| L | L → Q → ESR → PHASE → X |
| R | R → X |
| Z | Z → PHASE |

- **At most 4 digits.** The meter's stated accuracy doesn't reach a fifth digit. D has 3 decimals and the phase has 0.1°.
  Over USB, the readings keep their extra digits.
- **`0L`**: nothing is connected, or the value is beyond the range.
- **`SHORT`**: the clips touch each other (in C and L).
- **`----`**: waiting for the first reading after a change.
- **Orange digits**: outside the accuracy table in the meter's manual, so take the value with some care. The orange marking and
  the over-range rules come from zombu4's version.
- The part type stays the same when you step from C to ESR, D and so on.

</details>

### New look

**`NEW`** Not in zombu4's version.

Every screen has been redesigned: flat dark blue with light blue highlights, larger text, new icons, and settings on short pages.

<p align="center">
  <img src=".github/assets/fork/settings-1.png" alt="Settings, page 1" width="260">
  <img src=".github/assets/fork/settings-2.png" alt="Settings, page 2" width="260">
  <img src=".github/assets/fork/system.png" alt="System page with the version" width="260">
</p>

<details>
<summary><b>More details</b></summary>

| Settings page | What's on it |
|---|---|
| 1 | Probes, Mains, Calibration, Brightness, Volume |
| 2 | Off Time, Sorting, Settle beep, Screen saver, Keys |
| 3 | System: the version, and Restore |

- The four fields along the bottom (FREQ, LEVEL, OFFSET, RANGE) stay where they were, so the keys still match the screen.
- The pictures, fonts and colors are all new. The code that puts them on the screen comes from FNIRSI's firmware, through zombu4's.
- The fonts are Chakra Petch and Share Tech Mono (SIL Open Font License).
- There's no start-up picture. The meter starts right on the measuring screen.
- The pictures are stored packed: only the colors each one uses, and repeated pixels counted instead of listed. That freed about
  58 KB of the meter's memory for later features.
- The tools that drew the pictures and fonts are in `tools/redraw/`.

</details>

### Screen saver

**`NEW`** Not in zombu4's version.

If you don't press a key for 5, 10 or 20 minutes, the screen goes black and the name "Reactance" moves around slowly. Any key
brings the screen back. Turn it on at Settings → **Screen saver**.

<p align="center">
  <img src=".github/assets/fork/saver-row.png" alt="Settings: Screen saver, 5 minutes" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- The key that wakes the screen does nothing else.
- Measuring goes on in the background.
- Only times shorter than **Off Time** can be chosen, since the meter would already be off.
- It stays away while a computer is talking to the meter.

</details>

---

## Measuring

### AUTO finds the part

**`MODIFIED`** From zombu4: recognizing a resistor, capacitor or coil. Different here: the meter then switches to that function and sets itself up for the part.

Leave the meter on AUTO and clip on a part. It works out whether it's a resistor, a capacitor or a coil, and switches to
R, C or L. Take the part off and it goes back to AUTO.

<p align="center">
  <img src=".github/assets/fork/auto-waiting.png" alt="AUTO, nothing connected" width="260">
  <img src=".github/assets/fork/measure-l.png" alt="A coil was found: 1.013 millihenry" width="260">
</p>
<p align="center"><sub>Waiting for a part, and the screen after it found a coil.</sub></p>

<details>
<summary><b>More details</b></summary>

- A **resistor** gets its best range. A **coil** gets the right test frequency for its size.
- A **capacitor** is measured as an ordinary ceramic one at first. The meter can't see what kind it is, so it reminds you
  that RANGE sets the type. The first RANGE press goes to electrolytic.
- AUTO looks at 1 kHz and 0.2 V, without a DC offset, so it's safe for an unknown part.
- If you pick another reading with <img src=".github/assets/fork/key-sec.png" alt="Second key: X, D, Q, theta, ESR" height="44" align="absmiddle">, the meter stays in the function it found.
- The range choice itself includes zombu4's later improvement against flipping between two ranges, with my own rules on top.

</details>

### Part types and ranges

**`NEW`** Not in zombu4's version. The four resistor ranges were already there; the capacitor types and coil sizes are new.

Tell the meter what kind of part you have and it picks the right test frequency and circuit. **RANGE** steps through the
choices:

- **C:** electrolytic (ELCO), tantalum, ceramic, film.
- **L:** the size of the coil, from µH to H.
- **R and Z:** the range, 100 Ω to 100 kΩ. On AUTO the meter finds it.

<p align="center">
  <img src=".github/assets/fork/range-auto.png" alt="R on AUTO, range 10 kilohm" width="260">
  <img src=".github/assets/fork/range-manual.png" alt="R on MANUAL after a RANGE press" width="260">
</p>
<p align="center"><sub>The tag above RANGE shows AUTO or MANUAL.</sub></p>

<details>
<summary><b>More details</b></summary>

| Choice | Test frequency |
|---|---|
| ELCO, TANTAL | 100 Hz (120 Hz with [50 Hz mains](#mains-setting)); 100 kHz for ESR |
| CERAMIC, FILM | By value: 100 kHz below 1 nF, 1 kHz up to 10 µF, 100 or 120 Hz above |
| Coil up to 100 µH | 100 kHz |
| Coil 0.1 to 10 mH | 10 kHz |
| Coil 10 mH to 1 H | 1 kHz |
| Coil above 1 H | 100 Hz |
| R | 1 kHz; 100 Hz from 100 kΩ up |

- On AUTO, once R or Z has found its range it stays there, so the value doesn't hop between two ranges. Taking the part off, or
  putting on a very different one, frees it again.
- On MANUAL nothing changes by itself, even when you change the part.

</details>

### FAST and PREC

**`NEW`** PREC: zombu4's version has three fixed speeds instead. **`MODIFIED`** FAST: their quickest speed. Both run on zombu4's
measuring engine, with my changes: sampling without gaps, more time per sample, and how many digits are shown.

**SPEED** switches between the two:

- **FAST**: about four new readings a second. For a quick look.
- **PREC**: averages for as long as the part stays on, so the reading gets steadier. Digits appear as they become certain.
  It starts over by itself when you change the part.

<p align="center">
  <img src=".github/assets/fork/fast.png" alt="FAST" width="260">
  <img src=".github/assets/fork/prec.png" alt="PREC" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- PREC averages everything from up to the last minute, and then keeps following slowly, so it can still follow a part that warms up.
- A reading that is far off from the others is left out. If several in a row agree on a new value, the meter takes it as a new part.
- PREC only shows a digit when the average is good enough for it. The last digit changes only when the value has really
  moved, so it doesn't flicker between two numbers.
- The meter samples without gaps, so more of the time is used for measuring.
- The converters also get more time for each sample than before. On my meter that removed an error of up to about 0.9 % with some small
  signals.

</details>

### Safe test level

**`NEW`** Not in zombu4's version.

Every measurement starts at **0.2 V**. That's too low to turn on the diodes and transistors around a part on a circuit board, and
safe for a capacitor whichever way round it's connected.

**LEVEL** steps through 0.1, 0.2, 0.6 and 1.0 V. If you clip in a capacitor while a higher level is set, the meter **holds it at
0.2 V**: the LEVEL value blinks amber and stays amber. Take the capacitor off and your own level is back.

<p align="center">
  <img src=".github/assets/fork/level-held.png" alt="A capacitor clipped in with 1 V set: LEVEL shows 0.2 V on amber" width="260">
  <img src=".github/assets/fork/level-edit.png" alt="Typing your own level" width="260">
</p>
<p align="center"><sub>Held at 0.2 V for a capacitor, and typing your own level.</sub></p>

<details>
<summary><b>More details</b></summary>

- **Every new part is first looked at with 0.2 V or less.** The higher level only comes on when the meter knows it isn't a
  capacitor.
- The limit is for capacitors from about 0.1 µF up. Smaller ones aren't at risk.
- With **ELCO** or **TANTAL** chosen, a higher level can't be set at all. With **CERAMIC** or **FILM** chosen by hand you can use every level.
- **Your own level:** hold LEVEL and enter 0.05 to 1.10 V. It joins the LEVEL key's list until you turn the meter off.
- With the [DC offset](#dc-offset) on, the levels are 0.1, 0.2 and 0.35 V, and 0.35 V only starts once the offset has settled.
- The LEVEL key was there before. New are the limits, the 1.0 V step and typing your own level.

</details>

### DC offset

**`MODIFIED`** From zombu4: the 0.5 V offset and waiting for it to settle. Different here: it shows in red, limits the level, and switches itself off.

**OFFSET** adds a steady 0.5 V to the test signal. Big electrolytic capacitors can read more quietly with it. The value shows on
red as a reminder: **the red clip is +**, so connect the capacitor's + lead there.

<p align="center">
  <img src=".github/assets/fork/offset.png" alt="DC offset on: 0.5 V on red" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- It goes off by itself when you take the part off, and it's always off after turning the meter on.
- When it goes on or off, the test signal is always lowered first, so the part never gets the higher level without the offset.
- A big capacitor needs time to charge. The meter waits for that before it shows a reading.
- The [health check](#capacitor-health-check) has its own offset choice.

</details>

### Custom frequency

**`NEW`** Not in zombu4's version.

Hold **FREQ** and type any test frequency from **20 Hz to 100 kHz**.

<p align="center">
  <img src=".github/assets/fork/freq-edit.png" alt="Typing a frequency: 1032 Hz" width="260">
  <img src=".github/assets/fork/freq-set.png" alt="Measuring at 1032 Hz" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- The second line shows the frequency the meter can really make. It's within 0.6 % of yours up to 10 kHz, and within 1 % up to
  100 kHz. The meter calculates with the real one.
- Your frequency joins the FREQ key's list until you turn the meter off.
- The [calibrations](#calibration) cover the whole span, not just the standard frequencies.
- The digits are orange, because the accuracy table in the manual only covers the standard frequencies.

</details>

### Mains setting

**`NEW`** Not in zombu4's version.

Settings → **Mains**: choose 60 Hz or 50 Hz, whichever your wall outlets use. The meter then measures electrolytic and tantalum
capacitors at a frequency that mains hum doesn't disturb.

<details>
<summary><b>More details</b></summary>

Wiring in the walls gives off hum at the mains frequency and at twice that. With 60 Hz mains the hum is at 60 and 120 Hz, so the
meter measures at 100 Hz. With 50 Hz mains it's at 50 and 100 Hz, so the meter measures at 120 Hz.

</details>

### MEASURING note and settle beep

**`NEW`** Not in zombu4's version.

*MEASURING...* shows under the value until the reading is ready. If you turn on Settings → **Settle beep**, the meter also
beeps once at that moment, so you don't have to watch it.

<p align="center">
  <img src=".github/assets/fork/measuring.png" alt="MEASURING... under a value that is still settling" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- "Ready" means the value has stopped moving and the meter has finished picking its range and frequency.
- Any change you make, or a new part, starts it again.

</details>

---

## Checking parts

### Capacitor health check

**`NEW`** Not in zombu4's version.

Is this capacitor still good? Enter what's printed on it, clip it on, and the meter answers **GOOD**, **CHECK** or **BAD**, then
explains why. It knows electrolytic, tantalum, ceramic (X7R and C0G) and film (PP and PET) capacitors.

<p align="center">
  <img src=".github/assets/fork/health-window.png" alt="Entering the capacitance and voltage" width="260">
  <img src=".github/assets/fork/health-good.png" alt="Result: GOOD" width="260">
  <img src=".github/assets/fork/health-bad.png" alt="Result: BAD" width="260">
</p>

<details>
<summary><b>How to use it</b></summary>

1. In C, press <img src=".github/assets/fork/key-sec.png" alt="Second key: X, D, Q, theta, ESR" height="44" align="absmiddle"> twice to reach `C:[HEALTH]`. A window opens.
2. **RANGE** picks the type. Enter the capacitance, and for some types the rated voltage, the case size or the grade. For
   electrolytics, leave the grade on **Standard** unless you know it's a low-ESR part.
3. Press OK and clip the capacitor on. It takes about 10 seconds. Leave the DC offset **OFF** and it doesn't matter which way round you
   connect it. With the offset **ON**, + goes to the red clip.
4. Read the result: green light and 1 beep for GOOD, orange and 1 beep for CHECK, red and 2 beeps for BAD. **◀ ▶** show a page
   for each check, worst first.

<p align="center">
  <img src=".github/assets/fork/health-value.png" alt="Page: the capacitance is OK" width="260">
  <img src=".github/assets/fork/health-esr.png" alt="Page: the ESR is OK" width="260">
  <img src=".github/assets/fork/health-bad-value.png" alt="Page: the capacitance is BAD, with the likely cause" width="260">
</p>

</details>

<details>
<summary><b>What the checks mean</b></summary>

| Check | What it means | Done for |
|---|---|---|
| **Value** | Is the capacitance still close to what's printed? Aging capacitors lose capacitance. | All |
| **ESR** | Resistance inside the capacitor. When an electrolytic dries out, this often rises long before the capacitance drops. | Electrolytic, tantalum |
| **Loss (D)** | How much energy it wastes as heat. | All |
| **Leakage** | Extra loss at a low frequency, a sign of a cracked ceramic or moisture. This is a hint, not a real leakage test at full voltage. | X7R, film, from 100 nF |
| **HF loss** | Extra loss at 10 kHz, a sign of a bad contact inside. | Film, 1 nF to 1 µF |

- **GOOD**: within the limit.
- **CHECK**: over the limit, but less than twice. It doesn't mean the part is bad. Compare it with the datasheet of your exact part.
- **BAD**: more than twice the limit, or it has lost too much capacitance. Very likely worn or damaged.

The meter tests at a low voltage and at room temperature. A fault that only shows at full voltage or when hot can pass, so GOOD means
"nothing wrong found", not a guarantee.

</details>

<details>
<summary><b>Where the limits come from</b></summary>

The limits come from manufacturers' datasheets, not from my own measurements. Your part's own datasheet always wins.

**Value**

| Type | GOOD within | BAD when lower by more than |
|---|---|---|
| Electrolytic, tantalum, X7R | ±20 % | 30 % |
| Film | ±10 % | 20 % |
| C0G | ±5 % | 10 % |

**Loss, ESR, leakage and HF loss**

| Check | Type | Limit is based on |
|---|---|---|
| ESR | Electrolytic, Standard | The table of typical ESR values for the Peak Atlas ESR meter. Below 10 V and above 250 V it's an estimate |
| ESR | Electrolytic, Low ESR | Panasonic FC-A, 310 parts. Above 100 V it's an estimate |
| ESR | Tantalum, by case size | KYOCERA AVX TAJ, 599 parts |
| ESR | Tantalum, unknown case or polymer | AVX TAJ and AVX TCJ (403 parts). An estimate |
| Loss | Electrolytic | The usual datasheet maximum at 120 Hz, by voltage: from 0.22 at 6.3 V down to 0.08 at 100 V, and 0.15 to 0.24 above that |
| Loss | Tantalum | AVX TAJ: 0.06 to 0.30, by capacitance |
| Loss | X7R | Typical datasheets: 0.025 to 0.10, by voltage and capacitance |
| Loss | C0G, PP film | 0.005. Good parts are far better than the meter can see, so this only finds clearly bad ones |
| Loss | PET film | WIMA MKS: 0.010 |
| HF loss | PET, PP film | 0.015 (WIMA MKS) and 0.005 |
| Leakage | X7R, film | The type's loss limit, applied to how much the loss rises at a low frequency |

The result page says so when a limit is an estimate. "Twice the limit" for BAD is my own choice.

</details>

### Checker

**`MODIFIED`** From zombu4: the comparing itself: HI, IN or LO, once for each part, and the counters. Different here: part types, editing right on the screen, and an alarm for both good and bad parts.

For sorting a pile of parts. Hold **HOLD** to open it, pick the part type, and set the value and tolerance. The meter judges
each part as **IN**, **HI** or **LO**, and counts the good and the bad ones.

<p align="center">
  <img src=".github/assets/fork/checker.png" alt="Checker: a part inside the tolerance" width="260">
  <img src=".github/assets/fork/checker-edit.png" alt="Changing the nominal value" width="260">
  <img src=".github/assets/fork/sorting.png" alt="Sorting alarm settings" width="260">
</p>

<details>
<summary><b>More details</b></summary>

- **TYPE** (the RANGE key) steps through ELCO, TANTAL, CERAMIC, FILM, RES and IND. It sets the function, the frequency and a usual
  tolerance.
- **To change the value or tolerance:** ▲ goes to that row, ◀ ▶ pick **NOM** (the value), **TOL** (0.1 to 20 %) or **CNT** (the
  counters), OK starts, ▲ ▼ change, OK finishes. OK on CNT clears the counters.
- **The alarm:** press HOLD in the checker, or go to Settings → **Sorting**. **Warn** chooses when it sounds: for **BAD** parts,
  for **OK** parts, or for **BOTH** (green and 1 beep if good, red and 2 beeps if not).
- Hold **HOLD** again to go back to measuring.

</details>

---

## Kept from zombu4

This version uses these parts as zombu4 made them, or nearly so:

| Part | What it does |
|---|---|
| **The source code itself** | FNIRSI's firmware rebuilt as assembly source, the base of everything here |
| **Safe updates** | A two-part bootloader. If an update is interrupted, the meter stays in update mode instead of breaking |
| **USB control** | Readings, keys, settings, screenshots, backups and updates over USB ([PROTOCOL.md](PROTOCOL.md)) |
| **Measuring engine** | The base of it, with my changes in [Measuring](#measuring) |
| **Safe settings** | Two copies, so a power cut during saving loses nothing |
| **Power and faults** | Automatic off, low-battery off, and a clear message when the crystal fails |
| **Install tools and guide** | [GUIDE.md](GUIDE.md), the dumper, the starter and the SWD tools |

[FEATURES.md](FEATURES.md) is zombu4's own description of their version, unchanged.

<details>
<summary><b>zombu4's newer changes</b></summary>

GitHub shows this version as some commits behind zombu4's. None of their later commits is merged, but four of them are in here
anyway, carried over by hand:

| zombu4's commit | What it does | In this version |
|---|---|---|
| [798d778](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/798d778) | The test signal and the sampling always start together | Yes, adjusted for custom frequencies |
| [8c84749](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/8c84749) | Steadier choice of range | Yes, with my own rules on top |
| [7dd73bd](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/7dd73bd) | Sets an exact test signal over USB | Yes |
| [6098963](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite/commit/6098963) | Correction that follows the size of the signal | The part that runs on the meter |
| 940b4fb, bdb040d, 5d0431f, 8fb534c, 3377aa3, 8089f89, f2a4049, edc43dc, 7b963a3 | zombu4's calibration tool for the computer | No. This version calibrates [on the meter](#whole-meter-calibration) |

</details>

---

## Installing

There's no ready-made file to download. A finished build contains data from FNIRSI's own firmware, which can't be shared, so
everyone builds it from their own copy of FNIRSI's update file. See [Building](#building).

> [!WARNING]
> FNIRSI's firmware locks the chip. Unlocking it **erases everything**, including the meter's factory calibration. Back it up
> first, exactly as the guide says, and read the guide's warnings before you start.

- **First time:** follow zombu4's [GUIDE.md](GUIDE.md). It needs an SWD probe (a small programming tool) and an opened meter.
- **After that:** updates go over USB, with nothing to open or press:

      python3 -I tools/lc1020e.py update firmware/build/own/APP_OWN.uf2 --yes

zombu4's desktop program, [FNIRSI Companion](https://github.com/zombu4/fnirsi-companion), is made for zombu4's version. I haven't
tested it with this one.

## For developers

<details>
<summary><b><a id="building"></a>Building</b></summary>

You need `arm-none-eabi` binutils, Python 3 and your own copy of FNIRSI's update file (`LC1020E_V1.1_250702.bin`). FNIRSI's
data isn't in this repository; `make vendor-data` copies it out of your file.

    make -C firmware vendor-data IMAGE=<LC1020E_V1.1_250702.bin>
    make -C firmware check own      # FNIRSI's V1.1 rebuilt byte for byte, then this version and its .uf2

The result is `firmware/build/own/APP_OWN.uf2`.

</details>

<details>
<summary><b>Testing</b></summary>

The tests run the firmware in an emulator of the chip and its measuring circuit. They need
[Unicorn](https://www.unicorn-engine.org/) and a C compiler:

    python3 -m venv venv && venv/bin/pip install unicorn==2.1.4
    venv/bin/python -I tests/check_never_brick.py --app
    PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_measure.py

`check_never_brick.py` makes sure an update can't break the meter; run it before every install. zombu4's tests are described in
[FEATURES.md](FEATURES.md#tests-tests). The ones added here say in their first lines what they test. The pictures
in this README were drawn by the firmware itself, in the same emulator, with simulated parts.

</details>

<details>
<summary><b>What is where, and who wrote it</b></summary>

| Folder | What's in it |
|---|---|
| [`firmware/src/`](firmware/src/) | FNIRSI's application as assembly source, by zombu4 |
| [`firmware/own/`](firmware/own/) | The modules that replace or add to it, by zombu4 and by me |
| [`bootloader/`](bootloader/), [`starter/`](starter/) | The two-part bootloader, by zombu4 |
| [`dumper/`](dumper/), [`swd/`](swd/) | Tools for the first backup and installation, by zombu4 |
| [`tools/`](tools/) | `lc1020e.py` (USB control) and the build tools; `redraw/` (pictures and fonts) is mine |
| [`tests/`](tests/) | Tests in the emulator, and checks of the build |

**Who wrote which module in `firmware/own/`**

| | Files |
|---|---|
| **New here** | `amp.s`, `ampui.s`, `fcal.s`, `fit.s`, `fq.s`, `recs.s` (whole-meter calibration); `view.s`, `keys.s`, `rlbl.s` (screens and keys); `redraw.s`, `colors.s`, `fonts.s`, `pal.inc`, `pics.s` (the look) |
| **zombu4's, changed a lot** | `meas.s`, `fmt.s`, `cal.s`, `ocal.s`, `lang.s`, `save.s`, `own.inc` |
| **zombu4's, changed a little** | `cmp.s`, `fix.s`, `cmd.s`, `ctl.s`, `dset.s`, `power.s`, `usb.s` and others |

- The version number is in two places: `firmware/src/rodata_03.s` and near the top of this README.
- Over USB, speed 1 is PREC and 2 is FAST, and the sorting alarm has a third value for BOTH ([PROTOCOL.md](PROTOCOL.md)).

</details>

## License

- **zombu4's work:** © 2026 zombu4. Their [LICENSE](LICENSE) is kept unchanged.
- **My additions and changes:** © 2026 lyrc802, shared under the same terms. [NOTICE.md](NOTICE.md) says what they are.

What that means for you:

- **For individuals, for personal and hobby use.** You may use it, change it and share it for free. Businesses and paid use
  need written permission from zombu4, and from me for my parts.
- If you share it, keep the license and both copyright notices (zombu4's and mine), credit both, mark what you changed, and share the source.
- Every file I changed or added says so in its first lines ("Modified by lyrc802" or "Added by lyrc802"). Files
  without such a line are zombu4's.
- FNIRSI's own data isn't covered by the license and isn't in this repository.

This is a summary; the LICENSE file is what counts. Not affiliated with FNIRSI.
