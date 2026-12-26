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

**Current version: 1.02.88.** Built on [zombu4's firmware rewrite](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite),
which turned FNIRSI's firmware into source code. Thank you, zombu4. [Who made what](#who-made-what) is at the end of this page.

> [!IMPORTANT]
> **Made with Claude, and tested on one meter.** I'm not a programmer. I designed these changes, and
> [Claude Code](https://claude.com/claude-code) wrote them. Use this at your own risk, and keep the backup that the install steps make.

## What it does

### Measuring

- **A new measuring engine.** It samples without gaps, picks the best range by itself, and measures from 20 Hz to 100 kHz.
- **PREC mode.** It averages as long as the part stays connected, so the reading gets steadier and steadier. Digits appear
  as they become certain. **FAST** gives four readings a second for a quick look.
- **AUTO finds the part.** Connect anything, and the meter switches to resistance, capacitance or inductance.
- **You name the kind of capacitor,** electrolytic, tantalum, ceramic or film, and it uses the right test for it.
- **Gentle by default.** Every part is tested with 0.2 V. A larger capacitor stays at 0.2 V even if you set more, so an
  electrolytic or tantalum connected the wrong way round isn't harmed.
- **It cancels mains hum, even at the mains frequency itself.** At 60 Hz, hum looks exactly like the test signal, so no filter
  can tell them apart. So the meter flips its test signal upside down several times a second. The reading flips with it, the
  hum doesn't, and the hum cancels out. It does this at 50 or 60 Hz, whichever you set, and at every multiple below 500 Hz. On
  my meter, 2.1 MΩ at 60 Hz wandered between 2.03 and 2.10 MΩ without it. With it, the reading stayed within 0.02 %.
- **Your own frequency and level,** and a 0.5 V DC offset. The generator can't make every frequency exactly: it takes the
  closest one it can measure cleanly, shows it, and calculates with that one.

### Calibration

Everything happens on the meter, without a computer.

- **Socket, Kelvin clips and pointy probes each have their own calibration.** Each takes about 5 minutes: once shorted, once
  open. Switch between them whenever you like, without calibrating again.
- **The whole meter calibrates itself with seven ordinary resistors:** 10 Ω, 47 Ω, 1 kΩ, 10 kΩ, 120 kΩ, 470 kΩ and 2.2 MΩ.
  Each may be up to 10 % off. It takes a few hours, and you can pause at any time. On my meter, the readings of one
  resistor at 1 kHz then agreed within about 0.01 %, over all ranges and levels.
- **It uses curves, not straight lines.** The factory calibration knows one resistance per decade (… 1 kΩ, 10 kΩ, 100 kΩ …) and
  draws straight lines in between. Here every gain has its own curve over the strength of the signal. I checked it at 1 kHz with
  resistors alone, in series and in parallel: from 330 Ω to 40 kΩ the sums came out right within 0.03 %. The same readings
  worked out with straight lines were up to 0.3 % off. Between the ten calibrated frequencies it's curves, too.
- **Precision resistors are welcome.** If you know a resistor's exact value, the meter uses it as its reference.

<p align="center">
  <img src=".github/assets/fork/socket-short.png" alt="Short calibration of the socket: push the U plate in" width="260">
  <img src=".github/assets/fork/whole-3-list.png" alt="The seven resistors" width="260">
  <img src=".github/assets/fork/whole-run.png" alt="Measuring the first resistor" width="260">
</p>

Leads that move are the main reason for unsteady readings at high frequencies. Twist them, and keep them in one shape:

<p align="center"><img src=".github/assets/fork/leads-twisted.svg" alt="How to twist the leads of the Kelvin clips" width="620"></p>

### Checking parts

- **Capacitor health check.** Enter what's printed on the capacitor. The meter says **GOOD**, **CHECK** or **BAD**, and why.
  The limits come from manufacturers' datasheets.
- **Checker.** Sorts a pile of parts against a value and a tolerance, with counters, a light and beeps.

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
- [FEATURES.md](FEATURES.md) is zombu4's description of their own version; only its calibration section is rewritten for this one.

</details>

You're welcome to fork this and change it to suit you, under the [license](#license). I'm not accepting pull requests. If
something is wrong in this version, please don't report it to zombu4.

## Who made what

- **New:** written for this version, all of it. Where it uses an idea of zombu4's, the row names the idea.
- **Substantially modified:** most of it is new, the rest is zombu4's.
- **Modified:** most of it is zombu4's, with changes.
- **zombu4's:** all of it.
- **FNIRSI's:** the meter's own program and its bootloader, turned into source code by zombu4.

The last two columns say what comes from zombu4 and what comes from FNIRSI.

| Part | | From zombu4 | From FNIRSI |
|---|---|---|---|
| **Measuring** | | | |
| Measuring engine: sampling, ranges, FAST and PREC (`eng_*.c`) | **New** | Ideas: sampling whole waves only, starting the generator and the converters in step, taking the noise from beside the signal, when to change range, waiting for a steady DC level, not flipping back and forth between series and parallel. The clock that starts everything in step is their code (`meas.s`) | |
| AUTO: tells resistor, capacitor and coil apart, switches to it, and comes back when the part is off (`eng_kind.c`, `view.s`) | **New** | How the screen changes over to the kind it found | AUTO as a function |
| Your own frequency and level, and the safe test level (`view.s`, `meas.s`) | **New** | Idea: 60 Hz as a test frequency | The fixed frequencies and levels |
| DC offset: red warning, its own level limit, off by itself (`view.s`, `eng_meas.c`) | **New** | | The 0.5 V offset and its key |
| Correcting every reading for leads, gain and frequency (`meas.s`, `eng_cal.c`, `fcal.s`) | **Substantially modified** | Taking out Short and Open with the factory table, working out the angle | Short and Open, and the factory table |
| **Calibration** | | | |
| Short and Open, a set each for the socket, the clips and the probes (`eng_clips.c`, `clips.s`) | **New** | | Short and Open as a function, one set for all |
| Whole-meter calibration on the meter itself: measures seven ordinary resistors at many frequencies and levels, with and without the offset, and fits its own curves to them (`amp.s`, `fit.s`, `fq.s`, `recs.s`, `fcal.s`) | **New** | Ideas: holding each gain and stepping the test voltage through 15 levels, up and then down; a correction of its own for each voltage gain and each current gain, which changes with the size of the signal; correcting size and angle together | Idea: calibrating at more than one voltage. Its scale starts from the factory value at 10 kΩ |
| Storing the finished calibration, and taking the errors it found out of every reading (`eng_cal.c`) | **New** | Idea: two copies, so a power cut loses nothing | |
| Readings without a whole-meter calibration (`eng_tab.c`) | **New** | | The numbers: the factory table |
| Calibration screens (`ampui.s`) | **New** | | |
| Short and Open the factory way, started over USB (`cal.s`) | **Modified** | About 60 % of it | The 15 points it measures and where they are stored |
| **Screen and keys** | | | |
| The look: layout, colors, pictures (`redraw.s`, `colors.s`, `fonts.s`, `pics.s`) | **New** | | |
| One large reading, part types, what the keys do (`view.s`, `keys.s`, `rlbl.s`) | **New** | | |
| Digits on the display (`fmt.s`) | **Substantially modified** | Turning a value into digits and a unit | The accuracy table that turns them orange |
| Settings menu: look, order, pages, and the items Probes, Mains, Settle beep, Screen saver and Keys (`keys.s`, `redraw.s`, `view.s`) | **New** | | The items Brightness, Volume, Off Time, Sorting and System |
| Moving through the settings list (`lang.s`) | **Modified** | Drawing the rows, moving up and down | |
| Capacitor health check (`view.s`) | **New** | | |
| Checker: screen, setting it up, light and beeps (`view.s`, `keys.s`) | **New** | | Sorting as a function |
| Checker: judging a part, kinds of tolerance, counters (`cmp.s`) | **Modified** | Nearly all of it | |
| **Storage, USB and power** | | | |
| Storing the settings (`save.s`) | **Modified** | Two checked copies, so a power cut loses nothing | |
| USB commands (`usb.s`, `cmd.s`, `ctl.s`, `dset.s`, [PROTOCOL.md](PROTOCOL.md)) and the computer tool (`tools/lc1020e.py`) | **Modified** | Nearly all of it | |
| Screenshots over USB (`screen.s`) | **zombu4's** | All of it | |
| Automatic power-off, battery display (`power.s`) | **Modified** | All but a few lines | |
| Start-up (`boot.s`, `init.s`, `xtal.s`), fixes of FNIRSI's bugs (`fix.s`) | **zombu4's** | All of it | |
| Starting without a logo (`logo.s`) | **Substantially modified** | The place where it starts, and a few lines | |
| **The rest** | | | |
| The meter's own program (`firmware/src/`): drawing library, display, keys | **FNIRSI's** | Turning it into source code, and about 1,200 lines of changes | The program, with the drawing library LVGL in it. About 800 of its 68,000 lines of code are new here |
| Bootloader (`bootloader/`) | **FNIRSI's** | Turning it into source code, and about 1,700 lines of changes: updates that can't break the meter | The bootloader it is built from |
| Starter, dumper, [GUIDE.md](GUIDE.md) | **zombu4's** | All of it | |
| SWD tools (`swd/`) | **Modified** | All but one line | |
| Tools for the pictures and fonts (`tools/redraw/`) | **New** | | |
| Building the firmware (`Makefile`, `link_*.ld`, `tools/`) | **Modified** | Nearly all of it | |
| Automatic tests (`tests/`) | **Modified** | About two thirds | |

The fonts are Chakra Petch and Share Tech Mono, both under the SIL Open Font License 1.1; its text is next to them in
[`tools/redraw/fonts/`](tools/redraw/fonts/). LVGL, the drawing library in FNIRSI's program, is © LVGL Kft, under the MIT license.

The new parts also call small services in zombu4's and FNIRSI's code, such as the clock, some math and writing to the flash
memory. Every file that was added or changed here says so in its first lines ("Added by lyrc802" or "Modified by lyrc802").
Files without such a line are zombu4's or, as zombu4's source code, FNIRSI's.

## License

- **zombu4's work:** © 2026 zombu4. Their [LICENSE](LICENSE) is kept unchanged.
- **My additions and changes:** © 2026 lyrc802, shared under the same terms. [NOTICE.md](NOTICE.md) says what they are.

You may use, change and share it for free, **as an individual and for personal or hobby use**. Businesses and paid use need
written permission from zombu4, and from me for my parts. If you share it, keep the license and both copyright notices, credit
both, mark what you changed, and share the source. FNIRSI's own data isn't covered by the license and isn't in this repository.

This is a summary; the LICENSE file is what counts. Not affiliated with FNIRSI.
