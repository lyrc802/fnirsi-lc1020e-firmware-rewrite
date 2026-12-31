# How the calibration works

> Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.

This page explains the idea behind the whole-meter calibration: what it looks for, how it finds it, and what it does with it. How to run it,
step by step, is in the [user's manual](manual/LC1020E-manual.pdf). The code is in `firmware/own/`: `amp.s` (measuring), `eng_self.c`
(what is measured, and working it out), `eng_cal.c` (using it), `eng_clips.c` (Short and Open), `eng_tab.c` (a meter without this calibration).

## The idea: the meter finds its own errors first

A meter like this doesn't have one error, it has many. To cover everything from milliohms to megohms it switches between 8 gains for the
voltage and 32 combinations of range and gain for the current. Every one of them is off by a slightly different amount.

You don't need perfect resistors to find those errors. **One resistor has one value.** If the meter reads it through ten different
combinations of gains and gets ten slightly different answers, the differences can't come from the resistor. They come from the meter, and
they show exactly how far each combination is off against the others.

That's why the five resistors may be ordinary ones, up to 10 % off. Nobody has to know their exact values: the calibration works out what each resistor really is and what each gain
does wrong, both at the same time.

## Three layers

| Layer | Question it answers | Where it comes from |
|---|---|---|
| 1. The scale | How big is an ohm? | Three factory references of your meter: 1, 10 and 100 kΩ at 1 kHz and 0.3 V |
| 2. The meter itself | What does each gain do wrong, at each signal strength and frequency? | Five resistors, pushed into the meter's own socket |
| 3. The leads | What do the socket, the clips or the probes add? | A Short and an Open for each of them |

The layers are kept apart. New clips only need a new Short and Open; what the meter knows about itself stays.

The resistors go into the socket, not into the clips, because nothing moves there. Otherwise the calibration would learn the cables too.

## What is measured

The five are 10 Ω, 1 kΩ, 10 kΩ, 100 kΩ and 1 MΩ. For each of them:

1. **Wait until it's steady.** A resistor that was just touched is still warm.
2. **Many settings.** A setting is a voltage gain, a current gain, a range and a test level, held still while it's measured. There are 78 in all,
   from 0.05 V to 1 V, chosen so that every gain a part may need is seen, most of them more than once. One level is finished before the next begins.
3. **Ten frequencies in each setting:** 20, 50 and 100 Hz, 1, 10, 20, 30, 50, 69.2 and 100 kHz. With 1 MΩ only up to 10 kHz.
4. **The DC offset.** 23 of the settings are measured again with an offset of 0.5, 0.2 or 0.1 V. The smaller ones are only used here; they fill the
   gaps between the five resistors.
5. **The first reading once more at the end.** If the resistor drifted a little, the readings are corrected for it. If it's more than 0.1 % off, the
   meter says that something moved.

Neighboring resistors share some of the gains. That ties all five together into one net: what the meter learns with 1 kΩ helps it to
understand 10 kΩ.

## Fitting curves

All these readings go into one large calculation (least squares). It looks for the set of numbers that explains all of them best:

- the real value of each resistor,
- the error of each gain, in size and in angle, at each of the ten frequencies,
- **one curve for the current amplifier**, over the voltage it has to deliver: it reads a little differently when it has to work harder. The same
  curve holds for all ranges and all parts,
- a curve for each of the two channels over the strength of the signal,
- **what the DC offset adds.** Through a resistor, the offset also flows through the current amplifier and moves the point where it works. So this is
  one more curve over the same voltage, found after everything else.

A capacitor draws its current in short spikes, because the generator makes its wave in small steps. The curves then go by how strong the spikes are, not by
the smooth wave in between.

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

- The result of the five resistors replaces the old one only when you press Save. A new Short or Open counts as soon as it's
  finished.
- Everything is stored in two copies, written in turn, so a power cut can't destroy it.
- You can pause at any time, also in the middle of a resistor.
- It never touches the factory calibration.

## What it can't do

- It can't know the absolute value of an ohm better than its references, the three from the factory.
- It can't correct leads that move. At high frequencies that's the largest error left; twist the leads and keep them in one shape.
- Above about 50 kHz it's less exact than at 1 kHz.
- A 1 MΩ resistor can only be used up to 10 kHz; above that, its own small capacitance gets in the way. So the highest gains,
  which only parts of about that size need, are less certain at high frequencies.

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

They also get in the way of the five resistors. So they are taken out of those readings before the curves are fitted.

## How well it works so far

I checked it with recorded readings of my meter, worked out on a computer. Six parts that weren't used for the calibration (15, 22 and 51 kΩ, 68 and
220 pF, 10 nF) were measured from 1 to 100 kHz at 0.1 and 0.2 V:

| | Readings within 0.1 % of the part's own 1 kHz value | Largest difference |
|---|---|---|
| Without the DC offset | all | 0.07 % |
| With the DC offset | 96 % | 0.16 % |

That says how well the readings agree with each other, not how close they are to the true value. The firmware now measures two more frequencies than it did for
this check. The next step is to see the same on the finished firmware.

**Still in work:** a meter with more than one hump in the same region, and the hump near 9 kHz in the current (it only matters for a few pF and
for megohms).

## What comes from where

The whole-meter calibration, the calibration for each kind of leads and the curves are new in this version. Two ideas come from
[zombu4's version](https://github.com/zombu4/fnirsi-lc1020e-firmware-rewrite): that a gain's error changes with the size of the signal, found
by holding each gain at fixed levels (the levels used here are taken from their list of 15), and keeping two copies of what is stored. The [README](README.md) has the full comparison.
