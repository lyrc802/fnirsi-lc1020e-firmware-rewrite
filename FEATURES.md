# Features in detail

> Modified by lyrc802 (2026): changed from zombu4's original; see README.md.

What the firmware does and how, part by part. The [README](README.md) has the short version.

## Measurement (`firmware/own/eng_*.c`)

- **Every sample counts**: both converters run without a pause, and each block of samples is added up in its own interrupt into
  slices of 10 ms, ten of them a frame. Voltage and current start on the same conversion.
- **Any frequency from 20 Hz to 100 kHz**, typed or by the keys, made within 2 Hz nearly everywhere and within 4 Hz at worst; those of the FREQ key within 0.05 Hz.
  The frequency really made is shown and used. The conversions of a signal are about 2.08 us apart at every frequency.
- **Any test level from 0.10 to 1.10 V** in steps of 0.01 V; at most 0.35 V while the 0.5 V offset is on. Capacitors stay at 0.2 V unless a level is
  set by hand.
- **Sampling that moves on**: the samples of one signal are taken at 16 places in turn, so the steps of the generator cancel in the sum.
- **Mains hum**: below 500 Hz the signal is turned round at multiples of the mains period (Settings, Mains: 50 or 60 Hz), so the hum cancels.
- **Spikes**: a sample more than 6 sigma off the sine is left out.
- **The range at once**: from one look at the signals the gains are worked out, not searched step by step.
- **PREC** averages for as long as the part stays on, with a memory of up to 60 s; the digits shown follow from the standard error. A changed part or
  setting starts it again. A bar at the left edge shows that error on a logarithmic scale, from 1 % (red) to 20 ppm (green): how settled the
  reading is, not how correct. **FAST** is the average of the last moments. Both show a new result 4 times a second.
- The phase is not folded: a negative R keeps its sign.
- Saturation and no-reading detection; after the offset is switched the reading waits for a steady DC level.

## Display and instrument functions (`firmware/own/view.s`, `firmware/own/fmt.s`, `firmware/own/cmp.s`)

- **One large reading** with its name beside it; X/D/Q steps through the others (D, Q, ESR, phase, X, health), Func returns to the value.
- **RANGE picks the kind of part** for a capacitor (electrolytic, tantalum, ceramic, film: frequency, level and circuit are set for it) and a step of size for a
  resistor or a coil.
- **Func AUTO** (`firmware/own/eng_kind.c`) tells R, C and L by the reactance: what the leads may store themselves is taken off first (1 mohm,
  0.3 uH, 0.3 pF); is more than 1/6 of |Z| left, its sign decides. Two readings in a row must agree. Lifting the clips goes back to AUTO.
- **Series / parallel** by itself: parallel above 10 kohm, series below 1 kohm, in between as it was.
- **AUTO / MANUAL**: in R the range and the frequency follow the part (100 Hz from 100 kohm up, else 1 kHz); a setting made by hand stays.
- **Health check** of a capacitor: C, D and ESR judged by the type of part, with pages that say why.
- **`----`** without a reading, **`SHORT`**, **`0L`** and **`OVER`** where a number would mean nothing. Digits in another color when the value lies outside the
  manual's accuracy table.
- **Compare screen**: TYPE sets everything for a kind of part, nominal and tolerance are edited in place; judged once per part put in, with HI / IN / LO,
  a deviation, counters, LED and beeper. Lower and upper limits, IEC letters and a limit for D, Q or ESR over USB.
  A first digit 0, the decimal point and the unit can be changed; OK judges the part in the socket anew and counts it once.
- **Limits of the display**: resistors up to 30 Mohm at every frequency; capacitors from 0.5 pF, with two decimals below 100 pF.
- **Continuity tester** (`firmware/own/eng_cont.c`): hold Func (or LEFT) and press RIGHT. R at 1 kHz, 0.1 V, held gains; a tone and the green light below
  10 ohm, open again above 15 ohm, judged from slices of 10 ms. The settings from before come back at its end.
- **HOLD**, a **settle beep** when the reading is final, a **screen saver**.

## Calibration (`firmware/own/eng_clips.c`, `eng_self.c`, `eng_cal.c`, `eng_tab.c`, `ampui.s`, `amp.s`, `fit.s`)

- **Three sets of leads**, each with a Short and an Open of its own: the Kelvin clips, the probes, the meter's own socket. The setting Probes says which
  one is in use. Measured at 1.1 V; from the points an equation gives the correction at every frequency. For the clips the cable itself is taken out too.
- **The whole meter** (`firmware/own/eng_self.c`) with five resistors (10 ohm, 1, 10, 100 kohm, 1 Mohm; their exact values need not be known), step by step on
  the screen: 78 held settings at ten frequencies and 23 of them again with a DC offset (`self_list.h`). One fit finds the error of every gain in size
  and angle at each frequency, one curve over the volts at the current amplifier, one over the counts of each channel, the ohms, and what the offset
  adds. The scale comes from FNIRSI's points at 1, 10 and 100 kohm. It can be paused, and single resistors redone.
- **What the meter adds by itself** (`firmware/own/eng_path.c`): a hump near 9 kHz in the voltage and one near 74 kHz that goes with the voltage
  gain, a climb below 100 Hz, and a leak between the voltage and the current channel. The form of each is one equation; its numbers come from extra
  points at the end of the socket's Short and Open, so every meter finds its own. Points that don't fit the equation: nothing is corrected. Used
  with a whole-meter calibration.
- Kept apart from FNIRSI's calibration, which stays as it is: the Shorts and Opens at 0x08056000..0x08058FFF, the whole meter's at
  0x08064000..0x08065FFF (one made with 1.02.89, still used until a new one is saved: 0x08062000..0x08063FFF), each in two copies written in turn.
- **Over USB** the Short and the Open of each set are started as on the meter's own screen, and what is stored of them is read back
  ([`PROTOCOL.md`](PROTOCOL.md) 5.3.3).
- In FNIRSI's factory mode its own calibration still runs, with a sweep that stores nothing before its end (`firmware/own/cal.s`).

## Settings and power (`firmware/own/save.s`, `firmware/own/power.s`, `firmware/own/xtal.s`)

- Settings and calibration are kept in two copies, each read back after writing; a power cut never loses
  both. A save writes nothing when nothing changed, and loaded settings are checked in RAM.
- The vendor's own flash routines are switched off.
- Off Time, the low-voltage power-off and the battery icon kept up to date every 30 s.
- A crystal fault is shown on the display with its repair for 20 s, then a clean power-off, instead of
  the vendor's silent restarts.
- Start-up (`firmware/own/boot.s`): the clock is switched to the internal oscillator and the switch is
  waited for before the PLL is turned off (after a restart the PLL still drives the core); every clock
  wait of the application has a bound, and a PLL that does not lock or switch ends in the crystal-fault
  screen (with the timer clocks of the vendor's crystal-fault start) instead of a hang. The slot
  bootloader, which runs first on every start, bounds its own three clock waits from version 3 on
  (Bootloader, below); a version-2 slot still waits for them without a bound. A progress word in RAM records the last start-up stage reached. A soft restart keeps
  RAM powered and does not reset the chip, so the next start finds the word; after a chip reset that
  keeps the power (watchdog, reset pin) the word is found only if main SRAM keeps its contents through
  it, which the chip's user manual does not state (it names Stop2, Standby and VBAT as losing SRAM; the
  emulator tests assume it is kept); a power loss clears it. INFO reports the word for this start and
  the previous one, with the chip's reset-cause flags, and the last update result stays until an INFO
  answer has been queued for the host.

## Interface (`firmware/own/lang.s`, `firmware/own/keys.s`, `firmware/own/redraw.s`, `firmware/own/fix.s`)

- English only.
- Settings on three pages: Probes, Calibration, Mains, Brightness, Volume; Off Time, Sorting, Settle beep, Screen saver, Keys; System.
- Start-up logo and look of its own.
- Fixes of vendor defects found in the code.

## USB control (`firmware/own/`, [`PROTOCOL.md`](PROTOCOL.md), [`tools/lc1020e.py`](tools/lc1020e.py))

A USB serial port (CDC ACM) with a framed request / answer protocol, events and streams:

- every key, screen, measurement setting and reading; the screen, settings, hold and compare values can
  be set directly, without key presses;
- the compare mode, the menu settings, the Short and Open of the leads;
- settings backup and restore, screenshots, memory read;
- restart, power off;
- application updates (the slot bootloader's update drive, entered by command) and bootloader updates
  into the free slot (trial and rollback by the starter).

`PROTOCOL.md` is the specification for companion applications; `tools/lc1020e.py` is a host library
with a command-line tool.

## Bootloader (`starter/`, `bootloader/`)

- **Starter** (flash page 0, 1064 bytes): holds the power latch, reads the control records and starts
  one of three bootloader slots (factory F, A, B). An installed slot is first recorded as on trial, a
  slot that never confirmed is replaced by the newest confirmed one, and slot F is the fallback. The
  records fill two flash pages of 128 cells; when the page in use is full, the other page is erased
  and used next, and the records it held are gone. A bootloader update writes three records, so after
  about 40 updates a slot whose newest record was on the erased page no longer counts as confirmed,
  and a slot that then fails its trial is replaced by slot F instead of that slot. Every
  slot is checked (header, CRC-32 of the image, vector table) before it starts; every record it writes
  is read back.
- **Slot bootloader** (`make -C bootloader slot`): the vendor bootloader port built for the three slots,
  with a flash gate inside the erase and program routines (application area and record pages only),
  checks of the application's vector table before it starts, and its own **UF2 update path**. Each
  512-byte block names its address, so host write order, cluster layout and extra files do not matter;
  the application's vector page is written last, after the rest has been written and read back, so an
  interrupted update leaves the meter in update mode.
- **Bounded start-up clock waits** (slot version 3, `bootloader/src/board_02.s`): the switch to the
  internal oscillator, the PLL lock and the switch to the PLL each end after 0x8000 polls. When the
  switch to the internal oscillator does not happen, the PLL keeps running the core and nothing of the
  clock is changed; when the PLL does not lock or switch, the core stays on the internal oscillator
  (the PLL turned off or deselected, the bus prescalers undone once the internal oscillator is seen to
  run the core) and the start goes on: the application
  starts and shows its crystal-fault screen. Update mode is still entered with the key, but USB needs
  the PLL's 48 MHz, so no update is possible on such a meter.
- `tools/bin2uf2.py` converts a `.bin`; `tools/iap_write.py` writes the `.uf2` to the drive.

## The port

- `firmware/`: the vendor application V1.1 in assembly, 1107 functions in 46 source files plus the
  vector table and the fixed data, every function commented. `make check` rebuilds it byte for byte
  (309080 bytes).
- `bootloader/`: the vendor bootloader in assembly, 208 functions in nine source files plus the vector
  table and the data. `make check` rebuilds it byte for byte.
- Our build (`make own`) joins our modules to the port by same-size hooks (`.ifdef OWN`), so `make check`
  still rebuilds V1.1. The code keeps its addresses; the data is packed (every data pointer is a label,
  the Chinese texts, glyphs and pictures are cut out, the initial RAM image is typed out), so the free
  space lies in one block after our image. `tests/check_pack.py` checks every byte against V1.1.
- The fonts, pictures and packed RAM image are not in this repository: `make vendor-data` copies them
  out of your own vendor files (each block checked by SHA-256, `firmware/vendor_blobs.tsv`).

## Backup tools (`dumper/`, `swd/`, `tools/`)

- **SRAM dumper**: an assembly program installed through the vendor update drive. It copies the vendor
  bootloader, the drive and settings area (which holds the calibration) and the option bytes into SRAM,
  stores a CRC-32 of each flash part, and runs from SRAM so that a debugger can read the copies.
- **OpenOCD scripts**: identify the chip, back up the flash under read protection through the halted
  CPU (`cpu_read.tcl`) or read the dumper's copies (`read_dump.tcl`), remove the read protection
  (`unprotect.tcl`), write the backup back and read it back (`program.tcl`), reset (`reset.tcl`).
- `tools/iap_write.py` installs an image through the vendor update drive (macOS); `tools/make_restore.py`
  builds and checks the images `program.tcl` writes.

## Tests (`tests/`)

All run in an emulator of the chip, its USB device and the measurement hardware:

- the whole start chain (starter, slots, application start; records, faults, power cuts after every
  record write, the slot's bounded clock waits) and the UF2 update path (any block order, junk, repeated and foreign blocks, flash
  errors, power cuts);
- a static never-brick check of every image (no option-byte or protection register, nothing in the
  settings page, flash-controller access only in the listed routines);
- the settings save with power cuts (`test_own_save.py`);
- USB control and the start-up (clock order with a strict clock model, the bounded clock waits, the
  progress word and reset flags over a watchdog reset, the kept update result) (`test_own_control.py`);
- the direct changes of screen, measurement settings, hold, menu settings and compare values against
  the meter's own key path, word by word and pixel by pixel (`test_own_dset.py`);
- power-off (`test_own_power.py`) and English only with the reset path (`test_own_lang.py`);
- the measurement engine: with recorded signals on the computer (`test_eng_host.py`) and in the emulator (`test_own_eng.py`, `test_own_measure.py`);
- the display and instrument functions and 60 Hz (`test_own_func.py`);
- the calibration screens, by keys and over USB (`test_own_ampui.py`), a Short and Open into the flash (`eng_clips_save.py`), what the meter adds by itself,
  made up and found again (`eng_path_run.py`, `eng_side_run.py`), the resistors
  (`test_own_amp.py`); the factory mode's sweep (`test_own_cal.py`);
- the open / short compensation and the bias wait (`test_own_comp.py`);
- the kept calibration and what a reading gets out of it (`test_own_store.py`);
- the byte check of the packed image (`check_pack.py`).
