# Reactance: firmware for the FNIRSI LC1020E

**>>>WORK IN PROGRESS<<<**

<p align="center">
  <img src=".github/assets/fork/measure-r.png" alt="Measuring a resistor: 4.683 kilohm" width="260">
  <img src=".github/assets/fork/health-good.png" alt="Capacitor health check: GOOD" width="260">
  <img src=".github/assets/fork/cal-whole.png" alt="Calibration screen, whole meter" width="260">
</p>

New firmware for the **FNIRSI LC1020E** LCR meter: a new measuring engine, a precision mode, calibration on the meter itself,
a health check for capacitors, and a clear new look.

### 📖 [User's manual](manual/LC1020E-manual.pdf) (PDF, prints on US Letter and A4)

It shows every key, every screen and every calibration, step by step, and it's made to be printed. This page is only the overview.

**Current version: 1.02.90.** Built on [zombu4's firmware rewrite](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite),
which turned FNIRSI's firmware into source code. Thank you, zombu4.
[How this version differs from theirs](#how-this-version-differs-from-zombu4s) is at the end of this page.

> [!IMPORTANT]
> **Made with Claude, and tested on one meter.** I'm not a programmer. I designed these changes, and
> [Claude Code](https://claude.com/claude-code) wrote them. Use this at your own risk, and keep the backup that the install steps make.

## What it does

### Measuring

- **A new measuring engine.** It samples without gaps, picks the best range by itself, and measures from 20 Hz to 100 kHz.
- **PREC mode.** It averages as long as the part stays connected, so the reading gets steadier and steadier. Digits appear
  as they become certain, and a colored bar at the left edge gets shorter as the reading settles. **FAST** gives four readings
  a second for a quick look.
- **From 0.5 pF, and up to 30 MΩ.** Small capacitors are shown with two decimals, at every frequency.
- **AUTO finds the part.** Connect anything, and the meter switches to resistance, capacitance or inductance.
- **You name the kind of capacitor,** electrolytic, tantalum, ceramic or film, and it uses the right test for it.
- **Gentle by default.** Every part is tested with 0.2 V. A larger capacitor stays at 0.2 V even if you set more, so an
  electrolytic or tantalum connected the wrong way round isn't harmed.
- **It cancels mains hum, even at the mains frequency itself.** At 60 Hz, hum looks exactly like the test signal, so no filter
  can tell them apart. So the meter flips its test signal upside down several times a second. The reading flips with it, the
  hum doesn't, and the hum cancels out. It does this at 50 or 60 Hz, whichever you set, and at every multiple below 500 Hz. On
  my meter, 2.1 MΩ at 60 Hz wandered between 2.03 and 2.10 MΩ without it. With it, the reading stayed within 0.02 %.
- **Custom frequency and level,** and a 0.5 V DC offset. Type a frequency between 20 Hz and 100 kHz. The generator can't make
  every one exactly, but it gets close: nearly always within 2 Hz, and never more than 4 Hz off. The meter shows the frequency
  it really makes and calculates with that one. The level goes from 0.1 to 1.1 V, in steps of 0.01 V.

### Calibration

Everything happens on the meter, without a computer. The meter first finds out what it does wrong itself, then what the leads
add: [how the calibration works](CALIBRATION.md).

- **Socket, Kelvin clips and pointy probes each have their own calibration.** Each takes about 5 minutes, the socket a
  little longer: once shorted, once open. Switch between them whenever you like, without calibrating again.
- **The whole meter calibrates itself with five ordinary resistors:** 10 Ω, 1 kΩ, 10 kΩ, 100 kΩ and 1 MΩ. Each may be up to
  10 % off, and you don't need to know its exact value. Push them into the socket one after the other; the meter measures each
  one in many ways, at up to ten frequencies from 20 Hz to 100 kHz, and works out its own errors from that. It takes roughly an
  hour, and you can pause at any time.
- **It uses curves, not straight lines.** The factory calibration knows one resistance per decade (… 1 kΩ, 10 kΩ, 100 kΩ …) and
  draws straight lines in between. Here one large calculation finds smooth curves for the whole meter: over the strength of the
  signal, over the frequency, and for the DC offset.
- **It finds the meter's own resonances.** Near certain frequencies the electronics add a small error by themselves, whatever is
  connected. The meter finds these spots in the Short and Open of its socket and takes them out, together with a small leak
  between its two channels. Every meter looks for its own; no numbers are copied from mine.
- **How well it works so far:** I checked it with recorded readings of my meter, worked out on a computer. Six parts that weren't
  used for the calibration (15, 22 and 51 kΩ, 68 and 220 pF, 10 nF) stayed within 0.1 % of their own 1 kHz value from 10 to
  100 kHz. With the DC offset on, 96 % of the readings did. The same check with the finished firmware comes next.

<p align="center">
  <img src=".github/assets/fork/socket-short.png" alt="Short calibration of the socket: push the U plate in" width="260">
  <img src=".github/assets/fork/whole-3-list.png" alt="The five resistors" width="260">
  <img src=".github/assets/fork/whole-count.png" alt="The first resistor is in, it starts by itself" width="260">
</p>

Leads that move are the main reason for unsteady readings at high frequencies. Twist them, and keep them in one shape:

<p align="center"><img src=".github/assets/fork/leads-twisted.svg" alt="How to twist the leads of the Kelvin clips" width="620"></p>

### Checking parts

- **Capacitor health check.** Enter what's printed on the capacitor. The meter says **GOOD**, **CHECK** or **BAD**, and why.
  The limits come from manufacturers' datasheets.
- **Checker.** Sorts a pile of parts against a value and a tolerance, with counters, a light and beeps.
- **Continuity tester.** Hold AUTO/R/C/L/Z and press ▶. Below 10 Ω it beeps and the light turns green, for as long as the contact
  lasts. The same keys end it, and your settings are back as they were.

<p align="center">
  <img src=".github/assets/fork/health-window.png" alt="Entering what is printed on the capacitor" width="260">
  <img src=".github/assets/fork/health-bad.png" alt="The verdict: BAD" width="260">
  <img src=".github/assets/fork/checker.png" alt="The checker: a part inside the tolerance" width="260">
</p>

### The screen and the keys

- **One large reading.** A key steps through the others: ESR, D, Q, phase, X.
- **Honest digits.** At most four. Orange means outside FNIRSI's accuracy table, and a Q too high to measure shows as >1700.
- **The power key is the way home.** One short press leads back to the measuring screen from anywhere.
- **Every key explained on the meter** too, under Settings → Keys.

<p align="center"><img src=".github/assets/fork/keys.png" alt="The meter with every key: what a press does and what holding it does" width="840"></p>

## Installing

There's no ready-made file to download. A finished build contains data from FNIRSI's own firmware, which can't be shared, so
everyone builds it from their own copy of FNIRSI's update file. See [Building](#building).

> [!WARNING]
> FNIRSI's firmware locks the chip. Unlocking it **erases everything**, including the meter's factory calibration. Back it up
> first, exactly as the guide says, and read the guide's warnings before you start.

- **First time:** follow zombu4's [GUIDE.md](GUIDE.md). It needs an SWD probe (a small programming tool) and an opened meter.
- **After that:** updates go over USB, with nothing to open or press:

      python3 -I tools/lc1020e.py update firmware/build/own/APP_OWN.uf2 --yes

- **Coming from 1.02.89:** everything stays. The whole-meter calibration is a new one, with five resistors; the one you have stays
  in use until you save the new one.
- **Coming from 1.02.88 or earlier:** your settings stay, but calibrations are stored in a new way now. Do the ones you use again
  after the update. FNIRSI's factory calibration isn't touched.

## For developers

<details>
<summary><b><a id="building"></a>Building</b></summary>

You need the GNU Arm Embedded toolchain (`arm-none-eabi-gcc` and binutils), Python 3 and your own copy of FNIRSI's update file
(`LC1020E_V1.1_250702.bin`). FNIRSI's data isn't in this repository; `make vendor-data` copies it out of your file.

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

`check_never_brick.py` makes sure an update can't break the meter; run it before every install. The first lines of each test say
what it tests. The screens on this page and in the manual were drawn by the firmware itself, in the same emulator, with
simulated parts.

</details>

<details>
<summary><b>What is where</b></summary>

| Folder | What's in it |
|---|---|
| [`firmware/src/`](firmware/src/) | FNIRSI's application as assembly source |
| [`firmware/own/`](firmware/own/) | The modules that replace or add to it |
| [`bootloader/`](bootloader/), [`starter/`](starter/) | The two-part bootloader |
| [`dumper/`](dumper/), [`swd/`](swd/) | Tools for the first backup and installation |
| [`tools/`](tools/) | `lc1020e.py` (USB control), the build tools, `redraw/` (pictures and fonts) |
| [`tests/`](tests/) | Tests in the emulator, and checks of the build |

- The version number is in two places: `firmware/src/rodata_03.s` and near the top of this README.
- The USB commands are in [PROTOCOL.md](PROTOCOL.md). Speed 1 is PREC and 2 is FAST.
- [FEATURES.md](FEATURES.md) says what the firmware does, part by part; [CALIBRATION.md](CALIBRATION.md) explains the calibration.

</details>

You're welcome to fork this and change it to suit you, under the [license](#license). I'm not accepting pull requests. If
something is wrong in this version, please don't report it to zombu4.

## How this version differs from zombu4's

This version is built on what zombu4 published. The table only says how the two differ. What zombu4 changed in FNIRSI's own
firmware is explained in [their README](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite#readme).

Design and code don't always change together, so each has its own column.

- **Design** is what a feature does, how its screen looks and how you use it. **New:** zombu4's version doesn't have it.
  **Redesigned:** it does, and here it's done differently. The rest is **the same** or **mostly the same**.
- **Code:** **New** was written for this version. In **Substantially modified** most of it is new, in **Modified** most of it is
  as in zombu4's version, and **Unchanged** is exactly as there.

The overall look changed everywhere, so it has one row of its own and isn't counted again for every feature. Where an idea or code
of zombu4's is in use, the last column says so.

| Part | Design | Code | What's different here | From zombu4's version |
|---|---|---|---|---|
| **Measuring** | | | | |
| Measuring engine, as a whole (`eng_*.c`) | **Redesigned** | New | Written from scratch, and in C instead of assembly. The next rows say what it does differently | |
| Sampling (`eng_isr.c`, `eng_hw.c`) | **Redesigned** | New | Goes on without pauses in the background, whatever the screen or USB is doing, instead of one block at a time | Idea: starting the test signal and the sampling together, so a reading doesn't jump at every restart. The clock that does it is their code (`meas.s`) |
| Finding the right range (`eng_meas.c`) | **Redesigned** | New | Works out the range and the gains from the first moments of the signal and goes there at once, instead of step by step | |
| Noticing another part (`eng_core.c`) | **Redesigned** | New | Compares with how much the readings scatter by themselves: one odd moment is left out, after a slow drift the old readings are dropped, and a new part starts over | |
| Waiting for a steady DC level (`eng_core.c`) | **Redesigned** | New | Works out how much is still to come, and whether that still matters for the reading | |
| Taking out spikes (`eng_isr.c`) | **New** | New | Single samples thrown off by a spike from the mains are left out | |
| Taking out the generator's own errors (`eng_isr.c`) | **New** | New | The generator makes its wave in small steps, and those disturb the reading of small capacitors. The moment of sampling keeps moving a little, so the errors cancel out | |
| Taking out what the meter adds by itself (`eng_path.c`, `eng_clips.c`) | **New** | New | Small errors near the electronics' own resonances and at the lowest frequencies, and a leak between the voltage and the current channel. Each meter finds its own in the Short and Open of its socket | |
| Canceling mains hum (`eng_isr.c`, `eng_core.c`) | **New** | New | Also at 50 or 60 Hz itself and its multiples | |
| PREC (`eng_core.c`, `eng_meas.c`) | **New** | New | Averages for as long as the part stays connected, and works out how certain the reading is. That decides how many digits you see, and how long the bar at the left edge is | |
| Custom frequency and level (`view.s`, `eng_freq.c`) | **New** | New | A custom frequency between 20 Hz and 100 kHz: nearly always within 2 Hz, and never more than 4 Hz off. A custom level between 0.1 and 1.1 V, in steps of 0.01 V | |
| Kinds of capacitors (`view.s`, `rlbl.s`) | **New** | New | Electrolytic, tantalum, ceramic or film, each with the right test, and a safe level for larger ones | |
| AUTO (`eng_kind.c`, `view.s`) | **Redesigned** | New | Tells the parts apart in a new way, and comes back when the part is off | |
| DC offset (`view.s`, `eng_meas.c`) | **Redesigned** | New | Red warning, its own level limit, goes off by itself | |
| Correcting every reading for leads, gain and frequency (`meas.s`, `eng_cal.c`, `fcal.s`) | **Redesigned** | Substantially modified | Curves instead of straight lines, at any frequency | The math for Short and Open when there is no whole-meter calibration |
| **Calibration** | | | | |
| A calibration of its own for the socket, the Kelvin clips and the probes (`clips.s`, `save.s`) | **New** | New | Switch between them at any time, without calibrating again | |
| Measuring Short and Open (`eng_clips.c`) | **Redesigned** | New | With the new engine, at many more frequencies | |
| Whole-meter calibration on the meter itself (`eng_self.c`, `amp.s`, `fit.s`, `recs.s`) | **New** | New | No computer, five ordinary resistors whose exact values don't matter. Measures at many frequencies and levels, with and without the offset, and fits its own curves in one calculation. Takes the place of zombu4's calibration from a computer | Idea: a gain's error changes with the size of the signal, found by holding each gain at fixed levels. The levels are taken from their list of 15 |
| Storing the finished calibration and using it (`eng_self.c`, `eng_cal.c`) | **Redesigned** | New | Made for the new curves | Idea: two copies, so a power cut loses nothing |
| Readings without a whole-meter calibration (`eng_tab.c`) | **Redesigned** | New | Curves worked out from the factory table | |
| Calibration screens for the whole meter, the socket and the probes (`ampui.s`) | **New** | New | Every step explained on the screen; the whole-meter run can be paused | |
| Calibration screen for the Kelvin clips (`ampui.s`) | **Redesigned** | New | Every step explained on the screen | |
| Calibrating the leads from a computer (`eng_usb.c`, `ampui.s`) | **Redesigned** | New | Starts the meter's own calibration of the Kelvin clips, the probes or the socket, with its screen, and reads the result back | |
| Short and Open in FNIRSI's factory mode (`cal.s`) | Mostly the same | Modified | Uses the new engine, averages longer | About 60 % of it |
| **Screen and keys** | | | | |
| The look (`redraw.s`, `colors.s`, `fonts.s`, `pics.s`) | **Redesigned** | New | Layout, colors, pictures and fonts | |
| Measuring screen and keys (`view.s`, `keys.s`) | **Redesigned** | New | One large reading, and what the keys do | |
| Digits on the display (`fmt.s`) | **Redesigned** | Substantially modified | Digits appear as they become certain; the words OVER and SHORT | Just under half of it: turning a value into digits and a unit, and orange digits outside FNIRSI's accuracy table |
| Settings menu (`keys.s`, `lang.s`, `redraw.s`) | **Redesigned** | Substantially modified | A new order, on pages, starting with what you need most | Drawing the rows, moving up and down |
| Probes, Mains, Settle beep, Screen saver and Keys in the settings (`keys.s`) | **New** | New | Which leads are in use, 50 or 60 Hz mains, a beep when the reading is steady, a screen saver, and help for every key | |
| Capacitor health check (`view.s`) | **New** | New | Says GOOD, CHECK or BAD, and why | |
| Continuity tester (`eng_cont.c`) | **New** | New | Two keys together. A tone and a green light below 10 Ω, for as long as the contact lasts | |
| Checker (`view.s`, `keys.s`, `cmp.s`) | **Redesigned** | Substantially modified | You set everything on the checker's own screen: the kind of part, which also picks the right test, the value, the tolerance and the counters. In zombu4's version the value and the tolerance are on a page in the settings. The alarm can sound for bad parts, good ones or both | Judging a part, the counters, the beeper and the light |
| **Storage, USB and power** | | | | |
| Storing the settings (`save.s`) | Mostly the same | Modified | The new settings, and a calibration for each kind of leads | About three quarters of it. Idea: two copies, so a power cut loses nothing |
| USB commands (`usb.s`, `cmd.s`, `ctl.s`, `dset.s`, [PROTOCOL.md](PROTOCOL.md)) and the computer tool (`tools/lc1020e.py`) | Mostly the same | Modified | Commands for the new engine; the ones for calibrating from a computer are gone | Nearly all of it |
| Screenshots over USB (`screen.s`) | The same | Unchanged | | |
| Automatic power-off, battery display (`power.s`) | Mostly the same | Modified | The screen saver; stays on during a whole-meter calibration | All but a few lines |
| Start-up and the crystal check (`boot.s`, `init.s`, `xtal.s`) | The same | Unchanged | | |
| Bug fixes (`fix.s`) | Mostly the same | Modified | Without the ones for the old measuring code | All that's left |
| The start (`logo.s`) | **Redesigned** | Substantially modified | No logo, straight to the measuring screen | A few lines |
| **The rest** | | | | |
| The meter's main program (`firmware/src/`) | Mostly the same | Modified | About 800 of its 68,000 lines | Everything else |
| Bootloader, starter, dumper, [GUIDE.md](GUIDE.md) | The same | Unchanged | | |
| SWD tools (`swd/`) | The same | Modified | One line | Everything else |
| Tools for the pictures and fonts (`tools/redraw/`) | **New** | New | They draw this version's pictures and letters | |
| Building the firmware (`Makefile`, `link_*.ld`, `tools/`) | Mostly the same | Modified | The new files and where they go | Nearly all of it |
| Automatic tests (`tests/`) | Mostly the same | Modified | Tests for the new parts | About 60 % of it |

The fonts are Chakra Petch and Share Tech Mono, both under the SIL Open Font License 1.1; its text is next to them in
[`tools/redraw/fonts/`](tools/redraw/fonts/).

The new parts also call small services in zombu4's version, such as the clock, some math and writing to the flash memory. Every
file that was added or changed here says so in its first lines ("Added by lyrc802" or "Modified by lyrc802"). Files without such
a line are unchanged.

## License

- **zombu4's work:** © 2026 zombu4. Their [LICENSE](LICENSE) is kept unchanged.
- **My additions and changes:** © 2026 lyrc802, shared under the same terms. [NOTICE.md](NOTICE.md) says what they are.

You may use, change and share it for free, **as an individual and for personal or hobby use**. Businesses and paid use need
written permission from zombu4, and from me for my parts. If you share it, keep the license and both copyright notices, credit
both, mark what you changed, and share the source. FNIRSI's own data isn't covered by the license and isn't in this repository.

This is a summary; the LICENSE file is what counts. Not affiliated with FNIRSI.
