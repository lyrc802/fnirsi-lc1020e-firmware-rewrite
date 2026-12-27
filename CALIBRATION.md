# How the calibration works

> Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.

This page explains the idea behind the whole-meter calibration: what it looks for, how it finds it, and what it does with it. How to run it,
step by step, is in the [user's manual](manual/LC1020E-manual.pdf). The code is in `firmware/own/`: `amp.s` (measuring), `fit.s` and `fq.s`
(working it out), `eng_cal.c` (using it), `eng_clips.c` (Short and Open), `eng_tab.c` (a meter without this calibration).

## The idea: the meter finds its own errors first

A meter like this doesn't have one error, it has many. To cover everything from milliohms to megohms it switches between 8 gains for the
voltage and 32 combinations of range and gain for the current. Every one of them is off by a slightly different amount.

You don't need perfect resistors to find those errors. **One resistor has one value.** If the meter reads it through ten different
combinations of gains and gets ten slightly different answers, the differences can't come from the resistor. They come from the meter, and
they show exactly how far each combination is off against the others.

That's why the seven resistors may be ordinary ones, up to 10 % off. The calibration works out what each resistor really is and what each gain
does wrong, both at the same time.

## Three layers

| Layer | Question it answers | Where it comes from |
|---|---|---|
| 1. The scale | How big is an ohm? | One factory reference of your meter: 10 kΩ at 1 kHz and 0.3 V. Or a precision resistor, if you have one |
| 2. The meter itself | What does each gain do wrong, at each signal strength and frequency? | The seven resistors, pushed into the meter's own socket |
| 3. The leads | What do the socket, the clips or the probes add? | A Short and an Open for each of them |

The layers are kept apart. New clips only need a new Short and Open; what the meter knows about itself stays.

The resistors go into the socket, not into the clips, because nothing moves there. Otherwise the calibration would learn the cables too.

## What is measured

For each resistor (10 Ω, 47 Ω, 1 kΩ, 10 kΩ, 120 kΩ, 470 kΩ, 2.2 MΩ):

1. **Wait until it's steady.** A resistor that was just touched is still warm.
2. **Many gains, many signal strengths.** The gains the meter would choose by itself, and their neighbors. In each one the test signal climbs
   from 0.05 V to 1.1 V in small steps. This is done at 1, 10 and 100 kHz.
3. **Seven more frequencies**, from 20 Hz to 70 kHz: ten in all.
4. **With and without the DC offset**, at four frequencies.
5. **A check reading every 90 seconds.** If the resistor drifts a little, every reading is corrected for it. If it jumps, the meter says that
   something moved.

Neighboring resistors share some of the gains. That ties all seven together into one net: what the meter learns with 1 kΩ helps it to
understand 10 kΩ.

## Fitting curves

All these readings go into one large calculation (least squares). It looks for the set of numbers that explains all of them best:

- the real value of each resistor,
- the error of each gain, in size and in angle,
- **a curve for each gain over the strength of the signal**, because an amplifier's gain changes a little when the signal gets larger,
- how each gain changes with the frequency,
- what the DC offset adds.

A single bad reading can't pull the result away: readings that don't fit the rest lose their weight. And a correction is only used where the
readings really determine it. What the meter couldn't see, it doesn't invent.

**Curves, not straight lines.** Between the measured points the meter uses the fitted curves. A straight line between two points is
only right at those two points.

## What happens to every reading

1. The errors of the gains in use are taken out: size and angle, for this signal strength, this frequency, with or without the offset.
2. The Short and the Open of the leads in use are taken out. For the clips, the cable itself too.
3. From what's left, R, C, L, D, Q and the rest are worked out.

It's one formula for every part, level and frequency, also for frequencies you type in yourself.

## Keeping it safe

- The result of the seven resistors replaces the old one only when you press Save. A new Short or Open counts as soon as it's
  finished.
- Everything is stored in two copies, written in turn, so a power cut can't destroy it.
- You can pause at any time, also in the middle of a resistor.
- It never touches the factory calibration.

## What it can't do

- It can't know the absolute value of an ohm better than its reference: the factory's 10 kΩ, or your precision resistor.
- It can't correct leads that move. At high frequencies that's the largest error left; twist the leads and keep them in one shape.
- Above about 50 kHz it's less exact than at 1 kHz. That's what I'm working on.

## In work, not in the firmware yet

Measurements with empty sockets showed two more errors of the meter itself at high frequencies:

- **A hump.** Near 74 kHz a small extra current appears, and it grows with the voltage gain. It rises and falls with the frequency like a
  resonance. It matters most for parts above about 10 kΩ.
- **A leak between the channels.** About 0.06 % of the current signal shows up in the voltage signal, and the other way around.

Other meters may have their humps elsewhere, or more than one. So the plan is that the calibration looks for them by itself:

1. It measures a few frequencies far apart, then a second round shifted by half a step.
2. It fits a curve to the first round and foretells the second. Where the forecast is right, nothing special happens there, and it moves on.
3. Where it's wrong, it measures more, closer and closer together, until the curve fits.
4. It takes as many readings at each frequency as *this* meter needs: it goes on until its own uncertainty is small enough.
5. It adds a second or third hump only if the readings clearly ask for one, and it says so if something still doesn't fit.

## What comes from where

The whole-meter calibration, the calibration for each kind of leads and the curves are new in this version. Two ideas come from
[zombu4's version](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite): that a gain's error changes with the size of the signal, measured
by holding each gain at 15 levels, and keeping two copies of what is stored. The [README](README.md) has the full comparison.
