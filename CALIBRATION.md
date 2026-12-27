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
- **a curve for each gain over the strength of the signal**, because an amplifier's gain changes a little when the signal gets larger (it goes
  by the logarithm of the signal),
- how each gain changes with the frequency,
- what the DC offset adds.

A single bad reading can't pull the result away: readings that don't fit the rest lose their weight. And a correction is only used where the
readings really determine it. What the meter couldn't see, it doesn't invent.

**Curves, not straight lines.** Between the measured points the meter uses the fitted curves. A straight line between two points is
only right at those two points.

## What happens to every reading

1. What the meter adds by itself is taken out (see below).
2. The errors of the gains in use are taken out: size and angle, for this signal strength, this frequency, with or without the offset.
3. The Short and the Open of the leads in use are taken out. For the clips, the cable itself too.
4. From what's left, R, C, L, D, Q and the rest are worked out.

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

## What the meter adds by itself

Empty sockets and a bare plate showed errors that don't belong to a gain at all. The meter makes them itself, and they'd be there with a
perfect calibration too:

- **Two humps.** Near 9 kHz a small extra voltage appears, near 74 kHz a small extra current that grows with the voltage gain. Both rise and
  fall with the frequency like a resonance. The second one matters most for parts above about 10 kΩ.
- **A climb at the low end.** Below 100 Hz the voltage reads a little too high again. It only shows when the voltage is very small.
- **A leak between the channels.** About 0.06 % of the current signal shows up in the voltage signal, and the other way around.

The *form* of these errors is the same equation for every meter. The *numbers* aren't: where a hump sits, how wide and how high it is, comes
from the Short and the Open in your own meter's socket. Both measure a few extra points at their end for that. If the readings don't fit the
equation, nothing is corrected.

They also get in the way of the seven resistors. So Save works in three rounds: first the gains, then the gains again without the humps and the
leak, then once more with the small capacitance that every resistor has.

**How well it works so far:** worked out with recorded readings of my meter. Six parts that weren't used for the calibration scattered by 0.022 %
at 100 kHz, instead of 0.045 % before. The next step is to see the same on the meter itself.

**Still in work:** a meter with more than one hump in the same region, and the hump near 9 kHz in the current (it only matters for a few pF and
for megohms).

## What comes from where

The whole-meter calibration, the calibration for each kind of leads and the curves are new in this version. Two ideas come from
[zombu4's version](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite): that a gain's error changes with the size of the signal, measured
by holding each gain at 15 levels, and keeping two copies of what is stored. The [README](README.md) has the full comparison.
