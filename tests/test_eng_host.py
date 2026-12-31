#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_eng_host.py - the new engine's capture side on this computer, against double precision.

  h01 the sine and cosine tables (ne_plan) worked out again, typed frequencies too (all of them: eng_wave.py)
  h02 the bin, DC and noise of a slice against a DFT in double: V / I under 1 ppm at every k, typed frequencies too
      (signals over 10 counts; a smaller one: far below the random error of the slice)
  h03 every whole frequency 20 Hz..100 kHz: any fs slices in a row are one frame of fm batches
  h04 hum of 60 / 120 Hz (50 / 100 Hz at 120 Hz) gone from a frame with equal weights
  h05 lost, torn and clipped batches, changes, the ring
  h06 the USB command: slices, a number already gone, settings of a slice, the estimate, rest, restart
  h07 85 .. 100 kHz: overtones up to 17 do not touch the reading, wherever the signal starts
  h09 the estimate: a made-up part with noise, DC settling, a stray frame, another part, a drift, a contact lost,
      slips of the generator at 100 kHz; the error it claims
  h11 measuring by itself: the cell for 24 parts at every level, with and without the offset, coming from any other part;
      how many changes, how soon a reading, none of them wrong
  h11b a capacitor with its bumps: the same gains every time, no going back and forth, far from the converter's end
  h12 around it: the offset by hand, screen 2, a range by hand, overload, hold, part changes, the fit of the resistors
  h16 hum that comes and goes on a large part: the cell does not hop
  h15 100 kHz: slices made too small by USB do not move the signal size the corrections are taken with
  h14 the log of the readings in RAM: every one once, off on another screen
  h13 100 kHz: slips of the start position do not start the estimate over, a change of 2 % and more does, within 0.6 s, and is not another part
  h08 batches with a mains spike are left out from 9 kHz on, all of them and hardly any other; not below

  h17 single samples thrown off by the mains are left out at every frequency (6 sigma), none of a clean or a clipped signal
  h18 the calibration sweep: a locked cell keeps its codes, records and N as amp.s wants them, overload, lock released
  h19 many samples a period at low frequencies: echoes of the generator do not fold, a lost half, the option
  h20 hum on the test frequency itself cancels at multiples of the Mains setting, 50 or 60 Hz, and only there

Run: python3 -I tests/test_eng_host.py   (after `make -C firmware own`; a few seconds)
  h21 the calibration screen (cal.s, speed 0): a reading a second, each of its own frames
  h23 the moment of sampling moves from batch to batch: echoes cancel, at every frequency, averaged or not
  h24 typed frequencies whose periods are a little longer or shorter than the samples: V / I, noise and spikes as good as with whole periods
  h22 FAST: an accurate first reading, steadier with time (2 s), four a second; a change of the part and a drift are followed
"""
import cmath
import ctypes as C
import math
import os
import random
import re
import statistics
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host             # noqa: E402
from eng_host import F_BIAS, F_CLIP, F_LOST, HTX, O_RAW, O_READ, O_SPIKES, OWN, SLICES, TXC, Cf, Core, Slice, load, now_of, slices_of      # noqa: E402

LIB = load()
E, REG = LIB.eng, LIB.reg
MENU = (20, 50, 60, 100, 120, 1000, 10000, 50000, 100000)
TYPED = (194, 437, 3000, 5693, 9500, 23000, 40200, 85000, 98356)      # other numbers of samples and periods in a batch


def check(cond, text):
    if not cond:
        raise SystemExit('FAIL ' + text)


def ne_arm(f, still=True):
    """The generator starts; still: these tests make their samples without the shifts, whole periods (struct ne_shift; h23, h24 have them)."""
    w = LIB.ne_wave(f)
    if still:
        w.contents.d = 0
    LIB.ne_arm(w)
    if still:
        LIB.shift.k = 0


def arm(f):
    """The capture starts at about f (ne_wave), nothing averaged; returns the frequency made and the periods in a batch."""
    w = LIB.ne_wave(f).contents
    REG['ar'].value = w.a - 1
    ne_arm(f)
    arm.half = 0
    return 144e6 * w.k / (w.n * w.a), w.k                   # (d is 0 now)


def feed(v, i, a=None, both=False, torn=False):
    """One batch into the half that is due, then the interrupt."""
    o = E.nb * arm.half
    for ch, x in enumerate((v, i, a or [2048] * E.nb)):
        LIB.buf[ch][o:o + E.nb] = x
    REG['sts'].value = TXC | HTX if both else (TXC if arm.half else HTX)
    REG['sts_late'].value = HTX if torn else 0
    REG['txnum'].value = 2 * E.nb if arm.half else E.nb
    LIB.ne_irq()
    REG['sts'].value = REG['sts_late'].value = 0
    arm.half ^= 1


def settle():
    while E.skip:
        feed([2048] * E.nb, [2048] * E.nb)


def get(seq):
    s = Slice()
    r = LIB.ne_get(seq, C.byref(s))
    return s if r == 1 else r


def h01():
    for f in MENU + TYPED:
        hz, k = arm(f)
        n, t = E.nb, [list(x)[:E.nb] for x in E.tab]
        want = [[round(32767 * g(2 * math.pi * k * j / n)) for j in range(n)] for g in (math.sin, math.cos)]
        ss = sum(x * x for x in t[0])
        check(max(abs(a - b) for x, y in zip(t, want) for a, b in zip(x, y)) <= 1, 'h01: %d Hz: sine or cosine' % f)
        check(ss == sum(x * x for x in t[1]) and not sum(a * b for a, b in zip(*t)) and not sum(t[0]) and not sum(t[1]), 'h01: %d Hz: the two are not even' % f)
        check(abs(E.rm - n * 2 ** 60 / ss) < 2 and abs(E.hz / hz - 1) < 1e-7, 'h01: %d Hz: constants' % f)


def h02():
    rnd = random.Random(1)
    worst = worst_z = worst_n = small = weighted = 0.0
    for f in (100, 1000, 5000, 10000, 20000, 50000, 100000) + TYPED:
        for av, ai, dc, noise in ((1750, 1700, 2048, 0.5), (900, 60, 2600, 1.0), (20, 1500, 1700, 0.3), (1750, 5, 2048, 3.0)):
            hz, k = arm(f)
            settle()
            m = E.nb
            seq, pv, pi = E.head, rnd.uniform(-3, 3), rnd.uniform(-3, 3)
            w = 2 * math.pi * k / m
            raw = [], []
            while E.head == seq:
                for x, a, p in ((raw[0], av, pv), (raw[1], ai, pi)):
                    x.append([min(4095, max(0, round(dc + a * math.cos(w * n + p) + a * 1e-3 * math.cos(3 * w * n)
                                                     + rnd.gauss(0, noise)))) for n in range(m)])
                feed(raw[0][-1], raw[1][-1])
            s = get(seq)
            check(s.n == len(raw[0]) and s.flags == 0, 'h02: %g Hz: n %d, flags %d' % (f, s.n, s.flags))
            z = []
            for x, got, dcg, ng, lo, hi in ((raw[0], s.v, s.vdc, s.vn, s.vmin, s.vmax), (raw[1], s.i, s.idc, s.in_, s.imin, s.imax)):
                e = [cmath.exp(-1j * w * n) for n in range(m)]
                bins = [sum(a * b for a, b in zip(y, e)) / (m / 2) for y in x]
                want = sum(bins) / len(bins)
                rest = sum(sum(a * a for a in y) / m - (sum(y) / m) ** 2 - abs(b) ** 2 / 2 for y, b in zip(x, bins)) / len(x)
                if f > 500:                             # each batch counts by 1 / its noise (E5n): within the random error of the plain mean
                    weighted = max(weighted, abs(got - want) / (math.hypot(noise, 0.3) * math.sqrt(2 / m / len(x))))
                elif abs(want) > 10:
                    worst = max(worst, abs(got / want - 1))
                else:
                    small = max(small, abs(got - want) / (noise * math.sqrt(2 / m / len(x))))
                worst_n = max(worst_n, abs(ng - rest))
                check(abs(dcg - sum(map(sum, x)) / m / len(x)) < 1e-3, 'h02: DC %r' % dcg)
                check((lo, hi) == (min(map(min, x)), max(map(max, x))), 'h02: extremes')
                z.append(want)
            if min(av, ai) > 10 and f < 500:
                worst_z = max(worst_z, abs(s.v / s.i / (z[0] / z[1]) - 1))
    print('  bin off by %.3f ppm at most, V / I by %.3f ppm, noise by %.4f counts^2;\n  a signal of 5 counts: %.1e of the random error of its slice'
          % (worst * 1e6, worst_z * 1e6, worst_n, small))
    check(worst < 5e-6 and worst_z < 1e-6, 'h02: over 1 ppm')      # (V and I alike: the steps of the table, not in V / I)
    check(small < 1e-2, 'h02: against the random error')
    check(weighted < 1.5, 'h02: weighted by the noise, %.2f of the random error off' % weighted)
    check(worst_n < 0.02, 'h02: noise')     # (an ADC step alone is 0.083)


def h03():
    for f in range(20, 100001):
        hz, k = arm(f)
        fm, fs = E.fm, E.fs
        check(abs(fm * k / hz - 0.1) <= 0.5 * k / hz + 1e-9 or fm == 1, 'h03: %d Hz: frame of %d batches' % (f, fm))
        ph, ends = 0, []
        for b in range(2 * fm if f % 97 == 0 or f in MENU else 0):
            ph += fs
            if ph >= fm:
                ph -= fm
                ends.append(b + 1)
        if ends:
            check(len(ends) == 2 * fs and all(ends[j + fs] - ends[j] == fm for j in range(fs)), 'h03: %d Hz: slices' % f)
            check(max(b - a for a, b in zip([0] + ends, ends)) <= 63, 'h03: %d Hz: over 63 batches' % f)
    for f in MENU:
        hz, k = arm(f)
        check(abs(E.fm * k / hz - 0.1) < 2e-6 or f == 50000,   # (312.5 batches: 99.84 ms)
              'h03: %d Hz: the frame is not 0.1 s' % f)
        settle()
        seq, fm = E.head, E.fm
        while E.head - seq < E.fs:
            feed([2048] * E.nb, [2048] * E.nb)
        check(sum(get(seq + j).n for j in range(E.fs)) == fm, 'h03: %d Hz: batches of a frame' % f)


def h04():
    rnd = random.Random(2)
    for f, hums in ((100, (60, 120, 50)), (120, (50, 100, 60)), (20, (50, 60))):
        for hum in hums:
            hz, k = arm(f)
            settle()
            seq, t, dt = E.head, 0, k / hz / E.nb
            while E.head - seq < E.fs:
                x = [round(2048 + 1000 * math.cos(2 * math.pi * k * n / E.nb) + 200 * math.cos(2 * math.pi * hum * (t + n) * dt + 1)
                           + rnd.uniform(-.5, .5)) for n in range(E.nb)]
                t += E.nb
                feed(x, x)
            sl = [get(seq + j) for j in range(E.fs)]
            one = max(abs(s.v - 1000) for s in sl)
            all_ = abs(sum(s.v * s.n for s in sl) / sum(s.n for s in sl) - 1000)
            lim = 4 * 0.41 * math.sqrt(4 / (128 * E.fm))        # 4 x the ADC steps and dither of a frame
            check(all_ < lim, 'h04: %d Hz with %d Hz hum: frame off by %.3f counts (a slice: %.1f)' % (f, hum, all_, one))


def h05():
    arm(1000)
    flat = [2048] * E.nb
    check(E.skip == 28 and REG['ch'].value & 6 == 6, 'h05: 26 ms after a start: skip %d' % E.skip)
    settle()
    lost, seq = E.lost, E.head

    def one(**kw):
        nonlocal seq
        while E.head == seq:
            feed(flat, flat, **kw)
            kw = {}
        seq += 1
        return get(seq - 1)

    s = one(both=True)
    check(s.flags == F_LOST and s.n == 10 and E.lost == lost + 1, 'h05: both flags')
    s = one(torn=True)
    check(s.flags == F_LOST and s.n == 9 and E.lost == lost + 2, 'h05: torn')
    for lo, ch in ((0, 0), (4095, 1), (0, 1), (4095, 0)):
        x = [lo] + flat[1:]
        for E.opt, want in ((O_RAW, F_CLIP), (0, 0)):   # one sample alone at a rail: a spike, left out (a clipped signal: h17)
            feed(*((x, flat) if ch == 0 else (flat, x)))
            check(one().flags == want, 'h05: clip')
    s = one()
    check(s.flags == 0 and s.n == 10, 'h05: clean again')
    for reg, skip in (('codes', 6), ('level', 27), ('bias', 27)):
        for _ in range(4):
            feed(flat, flat)
        st = E.state
        REG[reg].value += 1
        feed([0] * E.nb, flat)                           # the batch the change fell into
        check(E.state == st + 1 and E.n == 0 and E.skip == skip, 'h05: %s changed: skip %d' % (reg, E.skip))
        for _ in range(skip):
            feed([0] * E.nb, flat)
        s = one()
        check(s.flags == (F_BIAS if reg == 'bias' else 0) and s.n == 10 and s.state == (st + 1) & 0xFFFF, 'h05: first slice after %s: flags %d, n %d, state %d after %d' % (reg, s.flags, s.n, s.state, st))
    REG['bias'].value = 0
    REG['ar'].value += 1                                # a start with the timers of another frequency
    ne_arm(1000)
    for _ in range(50):
        feed(flat, flat)
    check(E.head == seq and E.n == 0, 'h05: timers that do not fit')
    arm(1000)
    settle()
    LIB.ne_change(26)
    feed(flat, flat)
    LIB.ne_change(5)
    check(E.skip == 27, 'h05: the longer settle stays')
    settle()
    check(get(seq) == 0, 'h05: a slice that is not there')
    while E.head < seq + SLICES:
        feed(flat, flat)
    check(get(seq) == -1 and get(seq + 1).n == 10, 'h05: the ring')


def usb(req, status=0):
    """C_ENG; the answer lands at an odd address, as in cmd.s."""
    buf = C.create_string_buffer(b'\xEE' * 600, 600)
    at = C.cast(C.addressof(buf) + 1, C.c_char_p)
    r = LIB.ne_cmd(req, len(req), at)
    n = r >> 32
    check(r & 0xFFFFFFFF == status and n <= 511, 'h06: %r: status %d, %d bytes' % (req, r & 0xFFFFFFFF, n))
    check(buf.raw[1 + n:] == b'\xEE' * (599 - n) and buf.raw[0] == 0xEE, 'h06: wrote outside the answer')
    return buf.raw[1:1 + n]


def h06():
    rnd = random.Random(3)
    hz, k = arm(100000)
    REG['codes'].value, REG['bias'].value = 7 | 3 << 8 | 2 << 16, 0x3F000000
    REG['level'].value, REG['dc'].value = struct.unpack('<I', struct.pack('<f', 0.2))[0], 1
    batch = lambda: [round(2048 + 900 * math.cos(2 * math.pi * k * n / 128 + 1) + rnd.gauss(0, 1)) for n in range(128)]
    feed([2048] * E.nb, [2048] * E.nb)
    settle()
    first = E.head
    pool = [batch() for _ in range(16)]
    while E.head < first + 10:
        feed(pool[E.batches % 16], pool[(E.batches + 5) % 16])
    h, sl = slices_of(usb(b'\0' + struct.pack('<I', first)))
    check((h['first'], h['n'], h['head'], h['k'], h['dc'], h['hz']) == (first, 7, first + 10, 20, 1, 100000.0), 'h06: %r' % h)
    h, more = slices_of(usb(b'\0' + struct.pack('<I', first + 7)))
    check(h['n'] == 3 and [bytes(s) for s in sl + more] == [bytes(get(first + j)) for j in range(10)], 'h06: the slices')
    s = sl[0]
    check((s.codes, s.flags, s.k, s.hz) == (7 | 3 << 3 | 2 << 6, F_BIAS, 20, 100000.0) and 512 < s.level < 2048, 'h06: settings of a slice')
    check(slices_of(usb(b'\0' + struct.pack('<I', first + 10)))[0]['n'] == 0, 'h06: none there yet')
    while E.head < first + SLICES + 20:
        feed(pool[0], pool[1])
    h, sl = slices_of(usb(b'\0' + struct.pack('<I', first)))
    check(h['first'] == E.head - SLICES + 8 and h['n'] == 7 and bytes(sl[0]) == bytes(get(h['first'])), 'h06: a number already gone')
    # the estimate as it stands
    n = LIB.ne_core_run()
    h = now_of(usb(b'\1\0\0'))
    z = [s.v / s.i for s in (get(E.head - 30 + j) for j in range(30))]
    want = LIB.ne_factor(s.codes) * sum(z) / 30
    check(n >= 8 and h['frames'] == E.core.frames and h['ready'] == (h['n'] > 0) and h['codes'] == s.codes, 'h06: %r' % h)
    check(abs(h['fast'] / want - 1) < 1e-5, 'h06: the last 0.3 s: %r, not %r' % (h['fast'], want))
    # rest and go on; the generator's restart
    st = E.state
    usb(b'\3\0\0')
    check(REG['irq'].value == 0 and E.state == st, 'h06: rest')
    usb(b'\3\1\0')
    check(REG['irq'].value == 1 and E.state == st + 1 and E.skip >= 2, 'h06: go on')
    REG['tick'].value, REG['cal'].value = 5000, 0
    usb(b'\4' + struct.pack('<H', 100))
    for t, n in ((5000, 0), (5090, 0), (5110, 1), (5120, 1)):
        REG['tick'].value = t
        LIB.ne_step()
        check(REG['again'].value == n, 'h06: restart at %d' % t)
    REG['cal'].value = 1
    usb(b'\4\0\0', 3)
    REG['cal'].value = 0
    for bad in (b'', b'\0', b'\0\0\0\0', b'\13\0\0', b'\1\0'):
        usb(bad, 2)


def option(o):
    if not E.magic:
        arm(1000)
    usb(b'\5' + struct.pack('<H', o))
    n = REG['again'].value + (E.opt != o)
    LIB.ne_step()
    check(E.opt == o and REG['again'].value == n, 'option %d' % o)


def h07():
    over = ((1, 1400, 0), (2, 2, 1), (3, 7, 2), (5, 6, .5), (7, 1.8, 1), (9, .5, 2), (15, .3, 0), (17, .3, 1))
    rnd = random.Random(5)
    for f in (100000, 85000, 98356):
        z = []
        for deg in range(0, 45, 5):
            hz, k = arm(f)
            feed([2048] * E.nb, [2048] * E.nb)
            settle()
            seq, th = E.head, lambda n: math.radians(deg) + 2 * math.pi * k * n / E.nb
            i = [2048 + sum(a * math.cos(h * th(n) + p) for h, a, p in over) for n in range(E.nb)]
            v = [2048 + 1400 * math.cos(th(n)) for n in range(E.nb)]
            while E.head == seq:                        # (with the converter's own noise: without it the steps alone make 100 ppm)
                feed(*([round(x + rnd.gauss(0, 1.3)) for x in y] for y in (v, i)))
            s = get(seq)
            z.append(s.v / s.i)
        m = sum(z) / len(z)
        w = max(abs(x / m - 1) for x in z) * 1e6
        print('  %6.0f Hz, k %d of %d: V / I moves by up to %.0f ppm with the start position' % (hz, k, E.nb, w))
        check(w < 80, 'h07')


def h08():
    rnd = random.Random(4)
    for f, o, want in ((10000, O_RAW, True), (10000, O_RAW | O_SPIKES, False), (100000, O_RAW, True), (1000, O_RAW, False), (9500, O_RAW, True), (40200, O_RAW, True), (85000, O_RAW, True), (5693, O_RAW, False)):
        option(o)
        hz, k = arm(f)
        settle()
        every = round(1 / 120 / (k / hz))
        seq, n0, sp0, hit, total = E.head, E.batches, E.spikes, 0, 0
        while E.head < seq + 40:
            y = [2048 + 1000 * math.cos(2 * math.pi * k * n / E.nb) + rnd.gauss(0, 2) for n in range(E.nb)]
            total += 1
            if total % every == 5:
                hit += 1
                at = rnd.randrange(E.nb - 28)
                for j in range(20):
                    y[at + j] += 60 * math.exp(-j / 4)
            y = [round(q) for q in y]
            feed([round(2048 + 1000 * math.cos(2 * math.pi * k * n / E.nb) + rnd.gauss(0, 1)) for n in range(E.nb)], y)
        used, seen = E.batches - n0, E.spikes - sp0
        err = max(abs(get(seq + j).i - 1000) for j in range(40))
        print('  %6d Hz, option %d: %d batches, %d with a spike, %d seen, %d used; worst slice off by %.2f counts' % (f, o, total, hit, seen, used, err))
        check((seen == hit) == (f >= 9000) and used == (total - seen if want else total), 'h08')
        check(sum(get(seq + j).n for j in range(40)) == used, 'h08: n of the slices')
    option(0)


def h09():
    rnd = random.Random(6)
    c, z, se, state = Core(), Cf(), Cf(), [0]

    def run(zt, frames, hz=1000.0, noise=1.0, dc=lambda t: 0.0, bump=None, turn=lambda j: 0.0, flags=0):
        """frames x 10 slices of a part of zt ohm (codes 0 0 1: K 1000) -> [n in the window]"""
        out, sg = [], noise / math.sqrt(640)
        for j in range(frames * 10):
            i = 1000 * cmath.exp(1j * (0.3 + turn(j)))
            v = zt(j / 100) / 1000 * i * (1 + (bump(j) if bump else 0))
            v, i = (x + complex(rnd.gauss(0, sg), rnd.gauss(0, sg)) for x in (v, i))
            run.tick += 10
            s = Slice(level=1024, vr=v.real, vi=v.imag, ir=i.real, ii=i.imag, vdc=2048 + dc(j / 100), idc=2048, vn=noise ** 2, in_=noise ** 2,
                      tick=run.tick, state=state[0], n=10, codes=1 << 6, hz=hz, k=1, flags=flags)
            LIB.ne_core_add(C.byref(c), C.byref(s), 10)
            if j % 10 == 9:
                out.append(LIB.ne_core_est(C.byref(c), C.byref(z), C.byref(se)))
        return out
    run.tick = 0
    A, B = lambda t: 700 + 300j, lambda t: 715 + 300j
    off = lambda want: complex(z) / want - 1
    n = run(A, 60)
    check(n.index(3) == 4 and n[-1] == 58 and c.starts == 1, 'h09: ready after %r' % n[:12])
    e = off(A(0))
    check(max(abs(e.real) / se.r, abs(e.imag) / se.i) < 4 and se.r < 2e-5, 'h09: %r off, claimed %r %r' % (e, se.r, se.i))
    n = run(A, 1, bump=lambda j: 0.02)
    check(n == [58] and c.strays == 1, 'h09: a stray frame counts')
    n = run(A, 20)
    check(n[-1] == 78 and c.starts == 1, 'h09: after the stray %r' % n)
    n = run(B, 10)
    check(n[:4] == [78, 78, 3, 4] and c.starts == 2 and c.parts == 0 and abs(off(B(0))) < 6 * abs(complex(se)), 'h09: another value: %r' % n)
    n = run(lambda t: B(0) * (1 + 1e-4 * t), 60)
    check(c.drifts > 0 and c.starts == 2, 'h09: what still settles is not dropped')
    run(B, 200)
    k = c.drifts
    n = run(lambda t: B(0) * 1.003, 650)                # small and late: faded in, nothing starts again
    check(c.drifts == k and c.starts == 2 and n[-1] == 600 and abs(off(B(0) * 1.003)) < 1e-4, 'h09: 0.3 %% more: %d frames, off %r' % (n[-1], off(B(0) * 1.003)))
    k = c.wilds
    n = run(A, 1, bump=lambda j: -1 if j > 4 else 0)
    check(c.wilds == k + 1, 'h09: a contact lost inside a frame')
    d, k = Core(), 0                                    # an Open at 50 Hz in 60 Hz hum: only a calibration looks at whole frames alone
    for still, hum, touch in ((0, 0, 0), (0, 65, 0), (1, 65, 0), (1, 65, 1)):
        d = Core(still=still)
        for j in range(250):
            i = 8.3 * (2 if touch and 100 <= j < 115 else 1) + 0.935 * hum * cmath.exp(2j * math.pi * 10 * j / 50) + complex(rnd.gauss(0, .5), rnd.gauss(0, .5))
            s = Slice(level=1, vr=0, vi=-1900, ir=i.real, ii=i.imag, vdc=2048, idc=2048, vn=3, in_=25, tick=1000 + 20 * j, state=1, n=1, codes=7 << 3 | 3 << 6, hz=50.0, k=1)
            LIB.ne_core_add(C.byref(d), C.byref(s), 5)
        k, i = LIB.ne_core_est(C.byref(d), C.byref(z), C.byref(se)), 1900 * 128e5 / abs(complex(z)) if d.wn else 0
        check((k == 0 and d.wilds > 40) if hum and not still else (k > 40 and abs(i / 8.3 - 1) < .04 and d.strays == 3 * touch), 'h09: hum %d, still %d, touch %d: %d frames, %.2f counts' % (hum, still, touch, k, i))
    state[0] += 1
    n = run(A, 60, dc=lambda t: 3000 * math.exp(-t / 0.8), flags=F_BIAS)
    want = 0.8 * math.log(3000 / 50)
    first = next(j for j, x in enumerate(n) if x) / 10
    check(want - 0.3 < first < want + 1.2, 'h09: ready %.1f s after the offset, 50 counts are left at %.1f' % (first, want))
    state[0] += 1
    n = run(A, 40, hz=100000.0, turn=lambda j: math.radians(10) * (j // 7 * 17 % 36))
    check(n[-1] >= 34 and abs(off(A(0))) < 6 * abs(complex(se)), 'h09: 100 kHz with slips: n %d, off %r' % (n[-1], off(A(0))))
    state[0] += 1                                       # the error it claims, over many starts
    r = []
    for _ in range(150):
        state[0] += 1
        run(A, 30, noise=5.0)
        e = off(A(0))
        r += [abs(e.real) / se.r, abs(e.imag) / se.i]
    r.sort()
    print('  error / claimed error over 300 readings: median %.2f (0.67 = right), %d over 3' % (r[150], sum(x > 3 for x in r)))
    check(0.4 < r[150] < 0.8 and sum(x > 3 for x in r) <= 6, 'h09: the claimed error')
    state[0] += 1
    n = run(A, 650)
    check(n[-1] == 600 and abs(off(A(0))) < 5 * abs(complex(se)), 'h09: the window holds 60 s: %d' % n[-1])


class Bench:
    """The meter around ne_measure: part, level, offset -> a slice every 10 ms (model of the master file ch. 2 and 6)."""
    W = dict(freq=0x20001144, level=0x20001138, bias=0x2000113C, range=0x2000114C, speed=0x20001150, screen=0x20001168)

    def __init__(self, z, level=0.2, hz=1000, bias=0.0, noise=0.4, seed=1):
        self.rnd = random.Random(seed)
        self.z, self.noise, self.dc, self.hum, self.bumps = z, noise, [0.0, 0.0], 0.0, 0.0        # bumps: a capacitor's current as on the meter, 1 = up to the ceiling
        C.memset(C.byref(E), 0, C.sizeof(E))
        C.memset(LIB.ram, 0, len(LIB.ram))
        REG['ar'].value = 72000 // 64 - 1
        for n, x in dict(tick=5000, codes=0, lock=0, parts=0, cal=0).items():
            REG[n].value = x
        self.set(freq=hz, level=level, bias=bias, range=0, speed=1, screen=1)
        ne_arm(1000)
        E.hz = E.core.hz = hz
        E.opt = eng_host.O_ALL | 0x8000                     # NE_O_START: the plans the meter has once it runs
        self.pubs, self.shows, self.seen, self.wait, self.log = [], REG['shows'].value, None, 0, []

    def set(self, **w):
        for n, x in w.items():
            v = struct.unpack('<I', struct.pack('<f', x))[0] if n in ('level', 'bias') else x
            struct.pack_into('<I', LIB.ram, self.W[n] - 0x20000000, v)
            if n in REG:
                REG[n].value = v
        for n in ('level', 'bias'):
            if n in w:
                setattr(self, n, w[n])

    def word(self, a, f='<I'):
        return struct.unpack_from(f, LIB.ram, a - 0x20000000)[0]

    def restart(self):
        LIB.nh_restart()

    def codes(self):
        c = REG['codes'].value
        return c & 255, c >> 8 & 255, c >> 16

    def volts(self, c8):
        """At the range resistor (master file ch. 6)."""
        t = abs(self.z + 130)
        g = 1 / (self.z.real + 130) if self.z.imag >= 0 else self.z.real / (abs(self.z) ** 2 + 130 * self.z.real)
        return 100 * 10 ** c8 * (self.bias * g + 1.414 * self.level / t)

    def step(self):
        c5, c6, c8 = self.codes()
        if self.seen != (E.state, c5, c6, c8):          # settling: nothing for 20 ms
            self.seen, self.wait = (E.state, c5, c6, c8), 2
        REG['tick'].value += 10
        self.dc = [x * math.exp(-0.01) for x in self.dc]
        if self.wait:
            self.wait -= 1
        else:
            drive, t = self.level * 1753, self.z + 130
            v = drive * 2 ** c5 * self.z / t
            i = self.level * 1.753e5 * 10 ** c8 * 2 ** c6 / t
            a3, mid3 = self.rnd.choice((19, 25, 25, 26, 33, 45, 52)), 1864 if E.hz > 7e4 else 2032      # as on the meter, 2026-12-24
            if self.bias and self.volts(c8) > 1.65:
                i, a3, mid3 = i * 0.01, 25 + int(1000 * self.level), mid3 + 290
            f, x = [], []
            for a, gain, dc in ((v, 2 ** c5, self.dc[0]), (i, 2 ** c6, self.dc[1])):
                sg = math.hypot(0.3, self.noise * gain / 30)
                mid = 2048 + dc * gain
                pk = abs(a) + 2.4 * sg + self.hum * gain        # hum: slow, moves the extremes of a slice only
                if self.bumps and len(x) == 4:                  # the highest sample changes from wave to wave
                    pk = max(pk, abs(a) * self.peak() * self.bumps * self.rnd.uniform(0.80, 1.0))
                    sg = math.hypot(sg, pk * 0.25)
                lo, hi = max(0, min(4095, mid - pk)), max(0, min(4095, mid + pk))
                am = min(abs(a), 2607) if lo < 4095 and hi > 0 else 0
                q = complex(self.rnd.gauss(0, min(sg, 9 + abs(a) / 50)), self.rnd.gauss(0, min(sg, 9 + abs(a) / 50))) / 25
                f.append((a * am / abs(a) if a else 0) + q)
                x += [int(round(lo)), int(round(hi)), min(4095, max(0, mid)), sg * sg]
            E.ring[E.head % SLICES] = Slice(level=1024,
                vr=f[0].real, vi=f[0].imag, ir=f[1].real, ii=f[1].imag, vmin=x[0], vmax=x[1], vdc=x[2], vn=x[3],
                imin=x[4], imax=x[5], idc=x[6], in_=x[7], amin=mid3 - a3 // 2, amax=mid3 + a3 - a3 // 2, tick=REG['tick'].value, state=E.state & 0xFFFF,
                n=10, codes=c5 | c6 << 3 | c8 << 6, hz=E.hz, k=1,
                flags=(F_CLIP if min(x[0], x[4]) <= 0 or max(x[1], x[5]) >= 4095 else 0) | (F_BIAS if REG['bias'].value else 0))
            E.head += 1
        LIB.ne_measure()
        if REG['shows'].value != self.shows:
            self.shows = REG['shows'].value
            z = cmath.rect(self.word(0x200050C4, '<f'), math.radians(self.word(0x200050CC, '<f')))
            self.pubs.append((REG['tick'].value, z, self.codes()))

    def run(self, s):
        for _ in range(int(s * 100)):
            self.step()

    def peak(self):
        """Highest sample of a capacitor's current over its sine, the ceiling (eng_meas.c nm_peak); 0 = not a capacitor."""
        if not self.z.imag < -abs(self.z.real):
            return 0.0
        w = LIB.ne_wave(int(self.word(self.W['freq']))).contents
        per, m = w.per, w.m
        units, om = 875 * self.level, 2e-6 * math.pi * E.hz
        own = om * 1.87 / (om * 1.87 + 130 / -self.z.imag)
        m = min(m / per, 590, 1.35e6 / E.hz)                # NM_STAIRS
        b = 1.13 * math.ceil(units * 2 * math.pi / m) / units / (om * 1.87) * own
        self.bump = b
        return 0.02 + math.sqrt(1 + b * b) + 0.1 * min(b, 1) + 0.025 / self.level * own * min(1, 3000 / E.hz)

    def cells(self):
        """The cells allowed: the calibration's rule, half a percent of play at the edges."""
        out, tops = set(), {3}
        if self.bias:
            tops = {max(r for r in range(4) if r == 0 or self.volts(r) <= lim) for lim in (1.38, 1.51)}
        t = self.z + 130
        v, i = self.level * 1753 * abs(self.z / t), self.level * 1.753e5 / abs(t)
        most = self.peak() * 3500 / 3700                # a capacitor's current: by its bumps, 1850 counts, noise left out,
        if most:                                        # 1300 where the bump makes the peak; and at most 490 counts of bump at I gain 0
            most *= 1850 / (1300 + 550 * min(1, 1 / self.bump ** 2))
            tops = {max(r for r in range(top + 1) if r == 0 or i * self.bump * 10 ** r <= lim) for top in tops for lim in (475, 490, 505)}
        for lim in (3400, 3480, 3500, 3510, 3600) if most else (3480, 3500, 3510):
            for top in tops:
                def fit(a, g, r=1, more=0):
                    return 2 * a * g * r + 4.8 * math.hypot(0.3, self.noise * g / 30) <= lim + more
                c5 = max([c for c in range(8) if fit(v, 2 ** c, more=70)] or [0])       # NM_V_MORE
                fi = (lambda a, g, r=1: 2 * a * g * r * max(1, most) <= lim) if most else fit
                c8 = max([r for r in range(top + 1) if fi(i, 1, 10 ** r)] or [0])
                out.add((c5, max([c for c in range(8) if fi(i, 2 ** c, 10 ** c8)] or [0]), c8))
        return out


def h11():
    parts = [0.02, 1, 10, 47, 130, 330, 1000, 3300, 5100, 10e3, 15e3, 31.55e3, 47e3, 120e3, 470e3, 1e6, 2.2e6, -1591j, -20j, 5 - 3j, -159e3j, 63j, 6283j, 0.4 + 0.1j]
    worst = {}
    for bias, hz in ((0.0, 1000), (0.5, 1000), (0.5, 100000)):
        for level in (0.05, 0.1, 0.2, 0.35) if bias else (0.05, 0.1, 0.2, 0.6, 1.1):
            for z in parts:
                z = complex(z)
                b = Bench(z, level, hz=hz, bias=bias, seed=int(abs(z)) + int(level * 100))
                b.run(1.6)
                what = 'h11 %r %g V offset %g, %d Hz' % (z, level, bias, hz)
                check(b.codes() in b.cells(), '%s: cell %r, allowed %r' % (what, b.codes(), b.cells()))
                check(E.m.moves <= 5, '%s: %d changes' % (what, E.m.moves))
                check(b.pubs and all(abs(p[1] / z - 1) < 0.01 + 1.0 / max(abs(z), 1) for p in b.pubs), '%s: readings %r' % (what, b.pubs[:3]))
                first = (b.pubs[0][0] - 5000) / 1000
                worst[bias] = max(worst.get(bias, (0,)), (first, what, E.m.moves))
                # another part, from here and back: the cell does not depend on where it came from
                for z2 in (complex(b.rnd.choice(parts)), z):
                    if hz > 1000:                       # off, then on, as by hand: a swap within one slice may linger 2 s
                        b.z = complex(1e9)
                        b.run(0.1)
                    m0, n0, b.z = E.m.moves, len(b.pubs), z2
                    b.run(1.6)
                    check(b.codes() in b.cells(), '%s: then %r: cell %r, allowed %r' % (what, z2, b.codes(), b.cells()))
                    check(E.m.moves - m0 <= 6, '%s: then %r: %d changes' % (what, z2, E.m.moves - m0))
                    check(abs(b.pubs[-1][1] / z2 - 1) < 0.01 + 1.0 / max(abs(z2), 1), '%s: then %r reads %r' % (what, z2, b.pubs[-1]))
    for k, x in worst.items():
        print('  offset %g V: slowest first reading %.2f s after the start (%s, %d changes)' % ((k,) + x))
    REG['bias'].value = 0


def h11b():
    """A capacitor's bumps, their highest sample another one in every slice: the gains are the same every time, whatever was there before, and no sample
    comes near the converter's end; over the frequency the whole gain of the current only goes down."""
    top, n, edges = 0, 0, 0
    for nf in (0.22, 1, 10, 100, 1000):
        for level in (0.05, 0.1, 0.2, 0.3, 0.6, 1.1):
            last = None
            for hz in (20, 21, 33, 55, 60, 90, 98, 105, 120, 200, 300, 500, 1000, 3000, 10000, 30000, 100000):
                z = complex(0.3, -1e9 / (2 * math.pi * hz * nf))
                got = set()
                for seed, before in ((1, z), (2, 50 + 0j), (3, 2e6 + 0j), (4, z * 3)):
                    b = Bench(before, level, hz=hz, seed=seed)
                    b.bumps = 1.0
                    b.run(0.6)
                    b.z = z
                    b.restart()
                    b.run(1.5)
                    got.add(b.codes())
                    i = b.level * 1.753e5 / abs(z + 130) * 2 ** b.codes()[1] * 10 ** b.codes()[2]
                    top = max(top, i * b.peak())
                    m0 = E.m.moves
                    b.run(1.5)
                    check(E.m.moves == m0, 'h11b %g nF %g V %d Hz: the gains change on their own' % (nf, level, hz))
                    n += 1
                edge = any(abs(b.level * 1.753e5 / abs(z + 130) * 2 ** c * 10 ** a * max(b.peak() / (1300 + 550 * min(1, 1 / b.bump ** 2)), 1.0573 / 1850) - 1) < 0.03 for c in range(8) for a in range(4))
                edge = edge or any(abs(b.level * 1.753e5 / abs(z + 130) * b.bump * 10 ** a / 490 - 1) < 0.03 for a in range(4))
                edges += edge
                check(len(got) == 1 or edge, 'h11b %g nF %g V %d Hz: %r' % (nf, level, hz, got))
                check(got <= b.cells(), 'h11b %g nF %g V %d Hz: %r, allowed %r' % (nf, level, hz, got, b.cells()))
                whole = min(2 ** c6 * 10 ** c8 for _, c6, c8 in got)
                check(last is None or whole <= last * 1.001 or hz == 100000, 'h11b %g nF %g V: more gain at %d Hz than below' % (nf, level, hz))
                last = max(2 ** c6 * 10 ** c8 for _, c6, c8 in got)
    print('  %d starts of %d settings, %d of these within 3 %% of the edge between two gains; highest sample reckoned %.0f counts from the middle' % (n, n // 4, edges, top))


def h12():
    H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'own', 'c', 'own_inc.h')))
         if w[:1] == ['#define'] and len(w) == 3}
    F, OVL, BIASP, PCHG = H['OWN_FUNC'], H['OWN_MEAS'] + 0x34, H['OWN_FUNC'] + H['MF_BIASP'], H['OWN_FUNC'] + H['MF_PCHG']
    theta = lambda b: b.word(0x200050CC, '<f')

    # the offset switched on and off by hand: the DC jumps and dies away in a second
    for z in (10, 5100, 120e3, 2.2e6, -1591j):
        b = Bench(complex(z))
        b.run(2)
        b.set(bias=0.5)
        b.restart()
        b.dc = [12.0, 12.0]
        n = len(b.pubs)
        b.run(0.8)
        check(b.word(BIASP) == 1, 'h12 %r: the DC counts as settled at once' % z)
        b.run(6)
        check(b.word(BIASP) == 0, 'h12 %r: the DC never settles' % z)
        check(b.codes() in b.cells(), 'h12 %r offset on: cell %r, allowed %r' % (z, b.codes(), b.cells()))
        check(all(abs(p[1] / z - 1) < 0.05 for p in b.pubs[n:]), 'h12 %r offset on: %r' % (z, b.pubs[n:n + 4]))
        b.set(bias=0.0)
        b.restart()
        b.dc = [-12.0, -12.0]
        b.run(6)
        check(b.codes() in b.cells() and b.word(BIASP) == 0, 'h12 %r offset off: cell %r, allowed %r' % (z, b.codes(), b.cells()))

    # screen 2: nothing is published while the DC settles
    b = Bench(1000 + 0j)
    b.run(1)
    b.set(screen=2, bias=0.5)
    b.restart()
    b.dc = [12.0, 12.0]
    n = len(b.pubs)
    b.run(0.9)
    check(len(b.pubs) == n, 'h12: published on screen 2 while the DC settles')
    b.run(4)
    check(len(b.pubs) > n, 'h12: nothing on screen 2 after the DC has settled')

    # a range by hand: too low a range measures, too high a one is overloaded, once; the part lifted, then AUTO
    b = Bench(1000 + 0j)
    b.set(range=1)
    b.run(1)
    check(b.codes()[2] == 0 and abs(b.pubs[-1][1] / 1000 - 1) < 0.01, 'h12: range 1 by hand: %r' % (b.pubs[-1:],))
    b.set(range=4)
    n = len(b.pubs)
    b.run(3)
    check(b.codes()[1:] == (0, 3) and len(b.pubs) == n + 1 and theta(b) == -400 and b.word(OVL) == 3,
          'h12: range 4 by hand: %r, %d publishes, overload %d' % (b.codes(), len(b.pubs) - n, b.word(OVL)))
    b.set(range=0)
    b.run(1)
    check(b.codes() in b.cells() and b.word(OVL) == 0 and abs(b.pubs[-1][1] / 1000 - 1) < 0.01, 'h12: AUTO again: %r' % (b.pubs[-1:],))
    # ... and with the offset a lower range than the overdriven one by hand
    b.set(range=4, bias=0.5)
    b.restart()
    b.run(3)
    check(b.volts(b.codes()[2]) < 1.55 and abs(b.pubs[-1][1] / 1000 - 1) < 0.01, 'h12: range 4 with the offset: %r %r' % (b.codes(), b.pubs[-1:]))

    # hold: nothing until it ends; it ends at a change of a setting
    b = Bench(1000 + 0j)
    b.run(1)
    hold = lambda x: struct.pack_into('<I', LIB.ram, H['V_HOLD'] - 0x20000000, x)
    hold(1)
    n = len(b.pubs)
    b.run(3)
    check(len(b.pubs) == n, 'h12: published under hold')
    b.set(level=0.1)
    b.restart()
    b.run(1)
    check(b.word(H['V_HOLD']) == 0 and len(b.pubs) > n, 'h12: the hold does not end')

    # another value without an open is followed, but it is not another part; one clipped in after an open is, once
    b = Bench(1000 + 0j)
    b.run(5)
    check(b.word(PCHG) == 0, 'h12: %d part changes on a steady part' % b.word(PCHG))
    b.z = 1200 + 0j
    b.run(2)
    check(b.word(PCHG) == 0 and abs(b.pubs[-1][1] / 1200 - 1) < 1e-3, 'h12: 1 k -> 1.2 k: %d part changes, %r' % (b.word(PCHG), b.pubs[-1]))
    for k, z in enumerate((1000, 1000, 10, 470e3, -1591j)):
        b.z = 60e6 + 0j
        b.run(1)
        check(b.word(PCHG) == k, 'h12: %d part changes with nothing clipped in' % b.word(PCHG))
        b.z = complex(z)
        b.run(3)
        check(b.word(PCHG) == k + 1 and abs(b.pubs[-1][1] / z - 1) < 1e-2, 'h12: %r clipped in: %d part changes, %r' % (z, b.word(PCHG), b.pubs[-1]))

    # a word written alone: no reading under the wrong name; the generator starts again by itself after half a second
    a0, n = REG['again'].value, len(b.pubs)
    b.set(level=0.1)
    b.run(0.4)
    check(len(b.pubs) == n and REG['again'].value == a0, 'h12: a reading with another level than set')
    b.run(1)
    check(REG['again'].value == a0 + 1 and len(b.pubs) > n, 'h12: the generator does not follow the level')

    # no slices at all (the capture stands still): the no-reading set every 2 s
    seen, E.k = E.head, E.k
    for _ in range(450):
        REG['tick'].value += 10
        LIB.ne_measure()
    check(theta(b) == -400, 'h12: an old reading stays when the capture stands still')

    # the fit of the resistors: nobody measures, then a new start
    for text, addr, x, back in (('fit', H['OWN_AMP'] + H['AM_ST'], H['AS_FIT'], 0),):
        b = Bench(1000 + 0j)
        b.run(1)
        struct.pack_into('<I', LIB.ram, addr - 0x20000000, x)
        LIB.ne_measure()
        check(E.m.own == 0, 'h12 %s: it measures on' % text)
        struct.pack_into('<I', LIB.ram, addr - 0x20000000, back)
        n = len(b.pubs)
        b.run(1)
        check(E.m.own == 1 and len(b.pubs) > n, 'h12 %s: not taken over again' % text)
    REG['bias'].value = 0


def h13():
    """100 kHz: the start position slips every 0.2..3 s and moves the reading (1 k on the meter, 2026-12-23)."""
    rnd, z, se = random.Random(7), Cf(), Cf()

    def feed_part(c, tick, z0, secs, est):
        nonlocal jump, until
        for _ in range(int(secs * 100)):
            tick += 10
            if tick >= until:
                until, jump = tick + rnd.uniform(200, 3000), complex(max(-85, min(85, rnd.gauss(0, 45))), max(-85, min(85, rnd.gauss(0, 45)))) * 1e-6
            i = 700.0
            v = z0 * (1 + jump) * i / LIB.ne_factor(74) * (1 + complex(rnd.gauss(0, 25e-6), rnd.gauss(0, 25e-6)))
            x = Slice(level=1024, vr=v.real, vi=v.imag, ir=i, vn=1.0, in_=1.0, n=50, vmin=1000, vmax=3000, imin=1000, imax=3000, vdc=2048, idc=2048,
                      tick=tick, state=1, codes=74, hz=100000.0, k=20)
            n = c.frames
            LIB.ne_core_add(C.byref(c), C.byref(x), 10)
            if c.frames != n and LIB.ne_core_est(C.byref(c), C.byref(z), C.byref(se)):
                est.append((tick, complex(z)))
        return tick

    LIB.ne_factor.restype, LIB.ne_factor.argtypes = C.c_float, [C.c_uint32]
    for step in (0.02, -0.05, 0.1, 0.03j):
        jump, until, c, est = 0j, 0, Core(), []
        t1 = feed_part(c, 1000, 1000 + 0j, 60, est)
        check(c.starts == 1 and c.drifts == 0, 'h13: a steady part starts over %d times, drops %d' % (c.starts - 1, c.drifts))
        off = [abs(q / 1000 - 1) * 1e6 for t, q in est if t > 11000]
        # 45 ppm a position, a new one every 1.6 s: 3 x 45 / sqrt(6) after 10 s, 3 x 45 / sqrt(37) after 60 s
        check(max(off) < 55 and off[-1] < 22, 'h13: off by at most %.0f ppm, %.0f at the end' % (max(off), off[-1]))
        z1, est = 1000 * (1 + step), []
        feed_part(c, t1, z1, 5, est)
        seen = next((t - t1 for t, q in est if abs(q / z1 - 1) < 2e-4), None)
        check(seen is not None and seen <= 600, 'h13: a change of %r is seen after %r ms' % (step, seen))
        check(c.starts == 2 and c.parts == 0, 'h13: %d starts, %d parts after a change' % (c.starts, c.parts))
        print('  steady: at most %.0f ppm off after 10 s, mean %.0f; a change of %g %% shown after %d ms' % (max(off), statistics.mean(off), abs(step) * 100, seen))


def h14():
    """The log of the readings: what is published, once each, by either engine; off on another screen."""
    LOG, PSEQ = 0x20022000, None
    H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'own', 'c', 'own_inc.h')))
         if w[:1] == ['#define'] and len(w) == 3}
    b, out = Bench(1000 + 0j), (C.c_uint8 * 600)()
    b.run(1)
    check(LIB.ne_cmd(bytes((6, 1, 0)), 3, C.cast(out, C.c_char_p)) & 0xFFFFFFFF == 0, 'h14: refused')
    n = len(b.pubs)
    for _ in range(60):
        b.run(0.1)
        LIB.ne_log()
    k = b.word(LOG)
    rows = [struct.unpack_from('<IffI', LIB.ram, LOG - 0x20000000 + 16 * (j + 1)) for j in range(k)]
    got = []
    while len(got) < k:
        r = LIB.ne_cmd(b'\7' + struct.pack('<H', len(got)), 3, C.cast(out, C.c_char_p))
        d = bytes(out)[:r >> 32]
        check(r & 0xFFFFFFFF == 0 and struct.unpack_from('<I', d)[0] == k and len(d) > 4, 'h14: read back')
        got += list(struct.iter_unpack('<IffI', d[4:]))
    check(got == rows, 'h14: the answer is not the log')
    check(k == len(b.pubs) - n and k > 15, 'h14: %d in the log, %d published' % (k, len(b.pubs) - n))
    check(all(abs(r[1] / abs(p[1]) - 1) < 1e-6 for r, p in zip(rows, b.pubs[n:])) and all(x[0] < y[0] for x, y in zip(rows, rows[1:])), 'h14: %r' % rows[:2])
    check(rows[-1][3] & 0xFFFF == E.core.wn or rows[-1][3] & 0xFFFF > 50, 'h14: window %d' % (rows[-1][3] & 0xFFFF))
    b.set(screen=3)
    LIB.ne_log()
    b.set(screen=1)
    b.run(1)
    LIB.ne_log()
    check(b.word(LOG) == k and E.log == 0, 'h14: goes on after another screen')


def h15():
    """100 kHz, USB busy: every 7th slice is too small by up to a tenth, V and I alike; the size the corrections see stays."""
    H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'own', 'c', 'own_inc.h')))
         if w[:1] == ['#define'] and len(w) == 3}
    raw, sizes = H['OWN_GC'] + H['GC_RAW'], []
    b = Bench(1000 + 0j)
    keep, E.hz = E.hz, 100000.0                         # (the bench has no timers)
    b.run(2)
    want = b.word(raw + H['RW_AI'], '<f')
    for j in range(600):
        b.level_was = b.level
        b.level = b.level * (0.9 if j % 7 == 0 else 1)
        b.step()
        b.level = b.level_was
        sizes.append(b.word(raw + H['RW_AI'], '<f') / want)
    E.hz = keep
    check(max(sizes) < 1.002 and min(sizes) > 0.998, 'h15: the size moves %.4f..%.4f' % (min(sizes), max(sizes)))


def h16():
    """A large part in hum that comes and goes: the signal is now too large for its cell, now not: at most two steps down, then it stays."""
    worst, seen = 0, 0
    for z in range(300000, 3000000, 90000):
        b = Bench(complex(z))
        for hum in (0, 1) * 12:
            b.noise = 40.0 if hum else 0.3
            b.run(1.3)
        m0 = E.m.moves
        for hum in (0, 1) * 12:
            b.noise = 40.0 if hum else 0.3
            b.run(1.3)
        worst, seen = max(worst, E.m.moves - m0), max(seen, E.m.held)
        b.noise = 0.3
        b.z = 60e6 + 0j                                 # taken off, another one: free again
        b.run(1)
        b.z = 1000 + 0j
        b.run(2)
        check(b.codes() in b.cells() and E.m.held == 0, 'h16: %d ohm, then 1 k: %r' % (z, b.codes()))
    print('  changes of the cell in the second half minute: at most %d; held %d' % (worst, seen))
    for z in range(300000, 3000000, 90000):             # slow hum that reaches no rail: the cell of the part, as without it
        b = Bench(complex(z))
        b.run(2)
        c, m0 = b.codes(), E.m.moves
        s = E.ring[(E.head - 1) % SLICES]
        for hum in (0, 1) * 8:
            b.hum = hum * 0.95 * min(min(x, 4095 - y) / 2 ** g for x, y, g in ((s.vmin, s.vmax, c[0]), (s.imin, s.imax, c[1])))
            b.run(1.3)
        check(b.codes() == c and E.m.moves == m0 and E.m.held == 0, 'h16: %d ohm: slow hum moves the cell %r -> %r' % (z, c, b.codes()))
    check(seen >= 1 and worst == 0, 'h16: it goes on hopping (%d) or the hum is too small (held %d)' % (worst, seen))


def h17():
    rnd = random.Random(17)
    for f in (100, 1000, 10000, 100000) + TYPED:
        for sg, hum in ((0.3, 0), (3, 0), (30, 0)) + (((30, 60),) if f == 100 else ()):
            res = {}
            for o in (O_RAW, 0):
                option(o)
                hz, k = arm(f)
                settle()
                seq, n0, bad, nb, t = E.head, E.outs, 0, 0, 0.0
                while E.head < seq + 60:
                    a = [1000 * math.cos(2 * math.pi * k * n / E.nb + 1.7) for n in range(E.nb)]
                    y = [2048 + v + rnd.gauss(0, sg) + hum * math.sin(2 * math.pi * 60 * (t + n / E.nb * k / hz)) for n, v in enumerate(a)]
                    t += k / hz
                    nb += 1
                    if nb > 3 and rnd.random() < 0.15:  # against the signal: toward the far end of the scale
                        for at in rnd.sample(range(E.nb), 3):
                            y[at] = 3900 if a[at] < 0 else 150
                            bad += 1
                    y = [min(4095, max(0, round(q))) for q in y]
                    feed([round(2048 + v + rnd.gauss(0, 0.5)) for v in a], y)
                m = sum(abs(get(seq + j).i) * get(seq + j).n for j in range(60)) / sum(get(seq + j).n for j in range(60))
                res[o] = (1e6 * (m / 1000 - 1), E.outs - n0, bad, max(get(seq + j).imax for j in range(60)))
            (e0, c0, _, _), (e1, c1, b1, top) = res[O_RAW], res[0]
            print('  %6d Hz, noise %4.1f, hum %2d: |I| off by %+6.0f ppm as it is, %+5.0f with the filter; %d samples thrown off, %d left out' % (f, sg, hum, e0, e1, b1, c1))
            lim = 30 + 4e3 * sg * math.sqrt(2 / E.nb / sum(get(seq + j).n for j in range(60))) + (3000 if hum else 0) + (10 * sg * (128 / E.nb) ** 2 if f >= 9000 else 0)     # 4 sigma of the mean; the pull of three full-scale samples in one batch (fewer samples, more pull)
            # (from k 4 on a batch thrown far off is dropped whole: ne_spike)
            check(c0 == 0 and (abs(c1 - b1) <= 2 if f < 9000 else c1 <= 2 * b1) and abs(e1) < lim, 'h17: %d Hz, noise %g: off by %.0f, at most %.0f' % (f, sg, e1, lim))
            check(top < 3200 + 5 * sg, 'h17: extremes of a slice with the spikes: %d' % top)
    option(0)
    for f in (100, 1000, 10000, 100000) + TYPED:                # nothing thrown off: nothing left out; over the scale: seen as before
        for amp, clip in ((1000, False), (3, False), (2060, True), (2150, True), (2600, True)):
            hz, k = arm(f)
            settle()
            seq, n0 = E.head, E.outs
            while E.head < seq + 30:
                y = [min(4095, max(0, round(2048 + amp * math.cos(2 * math.pi * k * n / E.nb + .3) + 0.002 * amp * math.cos(6 * math.pi * k * n / E.nb) + rnd.gauss(0, .5)))) for n in range(E.nb)]
                feed(y, y)
            check(E.outs == n0, 'h17: %d Hz, size %d: %d samples of a good signal left out' % (f, amp, E.outs - n0))
            check(all(bool(get(seq + j).flags & F_CLIP) == clip for j in range(30)), 'h17: %d Hz, size %d: clipping' % (f, amp))


def h18():
    H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'own', 'c', 'own_inc.h')))
         if w[:1] == ['#define'] and len(w) == 3}
    raw, st, lock = H['OWN_GC'] + H['GC_RAW'], H['OWN_AMP'] + H['AM_ST'], H['OWN_GC'] + H['GC_LOCK']
    put = lambda a, v: struct.pack_into('<I', LIB.ram, a - 0x20000000, v)

    def point(b, cell, level, secs):
        """as amp_go: the lock, the drive (a new start), the point -> the records [(ms, number, N, flags, codes, lock, Z)]"""
        put(lock, cell[0] | cell[1] << 8 | cell[2] << 16 | H['LOCK_ON'])
        if level != b.level:
            b.level = level                             # (the bench drives with it; V_LEVEL stays)
            b.restart()
        LIB.ne_point()
        t0, seen, out = REG['tick'].value, b.word(raw), []
        for _ in range(int(secs * 100)):
            b.step()
            w = b.word(raw)
            if w != seen:
                seen = w
                c = b.word(raw + H['RW_C5'])
                out.append((REG['tick'].value - t0, w, b.word(raw + H['RW_N'], '<H'), b.word(raw + H['RW_FL'], '<B'), c & 0xFFFFFF, c >> 24,
                            complex(b.word(raw + H['RW_ZR'], '<f'), b.word(raw + H['RW_ZI'], '<f'))))
        return out

    for hz, per in ((1000, 64), (100, 32)):
        b = Bench(1000 + 0j, 0.2, hz=hz)
        b.run(1.5)
        auto, parts = b.codes(), E.core.parts
        check(b.word(raw + H['RW_C5']) >> 24 == 0, 'h18: a lock without one')
        put(st, 3)
        for cell, level in ((auto, 0.2), (auto, 0.2), ((auto[0] - 1, auto[1], auto[2]), 0.2), ((auto[0], auto[1] - 1, auto[2]), 0.05)):
            r = point(b, cell, level, 3.0)
            what = 'h18 %d Hz %r %g V' % (hz, cell, level)
            check(r, '%s: no record; ready %d nl %d state %d / %d fs %d over %d head %d' % (what, E.core.ready, E.core.nl, E.core.state, E.state, E.fs, E.m.over, E.head))
            check(b.codes() == cell and all(x[4] == cell[0] | cell[1] << 8 | cell[2] << 16 and x[5] == 1 and x[3] == 0 for x in r), '%s: %r' % (what, r[:2]))
            check(r[0][0] < 800 and r[0][2] in (3 * per, 4 * per) and len(r) >= 1700 // (100 if per == 64 else 200), '%s: first after %d ms, N %d; %d records' % (what, r[0][0], r[0][2], len(r)))
            check(all(q[2] >= p[2] + per for p, q in zip(r, r[1:])), '%s: N %r' % (what, [x[2] for x in r]))
            check(abs(r[-1][6] / 1000 - 1) < 2e-4, '%s: %r' % (what, r[-1][6]))
        # too large for the cell: an overload record every 0.25 s, the cell stays; then a good point again
        r = point(b, (7, auto[1], auto[2]), 0.2, 2.0)
        check(b.codes()[0] == 7 and len(r) >= 6 and all(x[2] == 0 and x[3] == 3 and cmath.isnan(x[6]) for x in r), 'h18: overload %r' % r[:2])
        check(b.word(H['OWN_GC'] + H['GC_RFL']) & 2, 'h18: the overload is not noted')
        r = point(b, auto, 0.2, 2.0)
        check(r[0][3] == 0 and abs(r[-1][6] / 1000 - 1) < 2e-4, 'h18: after an overload %r' % r[:1])
        check(E.core.parts == parts, 'h18: a part change inside the sweep')
        # the lock released: it ranges by itself again; the sweep over: a lock over USB holds the cell too, and its release ranges anew
        put(lock, 0)
        put(st, 2)
        b.restart()
        b.run(1.5)
        check(b.codes() == auto and E.m.own == 1, 'h18: %r after the lock, before %r' % (b.codes(), auto))
        put(st, 0)
        put(lock, H['LOCK_ON'])
        n = len(b.pubs)
        b.run(1.5)
        check(E.m.own == 1 and b.codes() == (0, 0, 0) and len(b.pubs) > n + 2 and abs(b.pubs[-1][1] / 1000 - 1) < 5e-3,
              'h18: a lock over USB: own %d, %r, %r' % (E.m.own, b.codes(), b.pubs[-1:]))
        put(lock, 0)
        b.run(1.5)
        check(b.codes() == auto, 'h18: %r after a lock over USB, before %r' % (b.codes(), auto))
        put(st, H['AS_FIT'])
        b.run(0.1)
        check(E.m.own == 0, 'h18: while the fit runs')


def h21():
    """cal.s on screen 3, speed 0: a reading a second, none shares a frame with the one before (their scatter is that of 1 s)."""
    H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'own', 'c', 'own_inc.h')))
         if w[:1] == ['#define'] and len(w) == 3}
    for z, hz in ((0.02 + 0.001j, 1000), (-159e3j, 1000), (1000 + 0j, 100000), (1e6 + 0j, 10000)):
        b = Bench(z, 0.2, hz=hz, noise=2.0)
        struct.pack_into('<I', LIB.ram, H['V_CAL_RUN'] - 0x20000000, 1)
        b.set(speed=0, screen=3)
        b.run(40)
        what = 'h21 %r %d Hz' % (z, hz)
        t = [p[0] for p in b.pubs]
        check(30 <= len(t) <= 40 and all(990 <= q - p <= 1010 for p, q in zip(t[1:], t[2:])), '%s: readings at %r' % (what, t[:6]))
        d = [p[1] - z for p in b.pubs]
        m = sum(d) / len(d)
        s1 = sum(abs(x - m) ** 2 for x in d) / (len(d) - 1)
        s2 = sum(abs(q - p) ** 2 for p, q in zip(d, d[1:])) / 2 / (len(d) - 1)      # neighbors that share frames would differ less
        check(0.5 < s2 / s1 < 1.8 and abs(m) < 5 * math.sqrt(s1 / len(d)) + 2e-4 * abs(z), '%s: scatter %g / %g, off %r' % (what, s2, s1, m))


def h22():
    for z, hz in ((947 + 0j, 1000), (947 + 0j, 100000), (-1591j, 1000)):
        what = 'h22 %r %d Hz' % (z, hz)
        first, late = [], []
        for seed in range(40):
            b = Bench(1e9 + 0j, 0.2, hz=hz, noise=2.0, seed=seed)
            b.set(speed=2)
            b.run(2)
            n, t0, b.z = len(b.pubs), REG['tick'].value, z
            b.run(6)
            p = [x for x in b.pubs[n:] if abs(x[1]) < 1e6]
            check(p[0][0] - t0 <= 800 and abs(p[0][1] / z - 1) < 2e-3, '%s: first reading %r after %d ms' % (what, p[0][1], p[0][0] - t0))
            t = [x[0] for x in p]
            check(all(240 <= y - x <= 270 for x, y in zip(t[2:], t[3:])), '%s: readings at %r' % (what, t[:8]))
            first.append(abs(p[0][1] / z - 1))
            late += [abs(x[1] / z - 1) for x in p if x[0] - t0 > 3500]
        r1, r2 = (math.sqrt(sum(x * x for x in v) / len(v)) for v in (first, late))
        check(r2 < 0.55 * r1, '%s: not steadier with time: %g, then %g' % (what, r1, r2))
        for step in (1.05, 1.01, 1.003, 1.0005):                # turned by hand, then drifting slowly
            m, b.z, t0 = len(b.pubs), b.z * step, REG['tick'].value
            b.run(3)
            slow = [x[0] - t0 for x in b.pubs[m:] if abs(x[1] / b.z - 1) > 0.15 * (step - 1)]
            check(not slow or max(slow) <= 600, '%s: %g: the old value stays for %r ms' % (what, step, slow))
        for _ in range(100):
            b.z *= 1 + 1e-4
            b.run(0.1)
        check(abs(b.pubs[-1][1] / b.z - 1) < 1e-3, '%s: 1 s behind a drift at most: %r' % (what, abs(b.pubs[-1][1] / b.z - 1)))
        print('  %s: scatter of the first reading %.0f ppm, after 3.5 s %.0f ppm' % (what, 1e6 * r1, 1e6 * r2))


def h19():
    """Many samples a period (ne_many, ne_thin): lines next to 128 times the frequency do not fold; phase, size, lost halves, the option."""
    rnd = random.Random(19)
    keep = E.opt
    E.opt = E.opt & ~0x20 | 4          # the plans up to 1.02.89
    LIB.ne_wave(1)
    for f, p, many in ((60, 1200000, 75), (100, 720000, 50), (120, 600000, 25), (1000, 72000, 5)):
        t = p // 64
        check(LIB.ne_many(128, 1, t) == many, 'h19: %d Hz: %d samples in one' % (f, LIB.ne_many(128, 1, t)))
        out = {}
        for m in (1, many):
            REG['ar'].value = t // m - 1
            ne_arm(f)
            arm.half = 0
            check((E.k, E.many) == (1, m), 'h19: armed with k %d, many %d' % (E.k, E.many))
            at, s, seq = 0, None, E.head
            for _ in range(m * (12 + int(.6 * f))):
                x = [], []
                for n in range(128):
                    a = 2 * math.pi * (at + n) / (128 * m)
                    x[0].append(round(2048 + 900 * math.cos(a) + rnd.gauss(0, 2)))
                    x[1].append(round(2100 + 700 * math.cos(a + 1.2) + 40 * math.cos(127 * a) + 40 * math.cos(257 * a + 1) + rnd.gauss(0, 2)))
                at += 128
                feed(*x)
                if E.head - seq >= 3:
                    s = get(E.head - 1)
                    break
            check(s and not s.flags and E.lost == 0, 'h19: no clean slice')
            out[m] = complex(s.ir, s.ii) / complex(s.vr, s.vi)
            check(abs(s.vdc - 2048) < .5 and abs(s.idc - 2100) < 2, 'h19: DC %.2f %.2f' % (s.vdc, s.idc))
        want = 700 / 900 * cmath.exp(1.2j)
        e = {m: 1e6 * abs(z / want - 1) for m, z in out.items()}
        print('  %5d Hz: echoes of 6 %% of I: off by %.0f ppm with 128 samples, %.0f with %d' % (f, e[1], e[many], 128 * many))
        check(e[1] > 20000 and e[many] < 1200, 'h19: %r' % e)
    # a half missed (the last armed: 1 kHz, 5 halves a period, table of 180): the place is found again, one slice is marked
    E.dn = 180
    seq, at, marked, zs = E.head, 0, 0, []
    for j in range(200):
        gone = j == 60
        x = [round(2048 + 900 * math.cos(2 * math.pi * (at + 128 * gone + n) / 640)) for n in range(128)]
        at = (at + 128 + 128 * gone) % 640
        arm.half ^= gone
        REG['dacnum'].value = 180 - at * 180 // 640
        feed(x, x, both=gone)
    lost = E.lost
    while seq < E.head:
        s = get(seq)
        seq += 1
        marked += bool(s.flags & F_LOST)
        if not s.flags & F_LOST:
            zs.append(complex(s.vr, s.vi))
    check(E.k == 1 and lost == 1 and marked == 1 and len(zs) >= 2 and all(abs(z - zs[0]) < .1 and abs(abs(z) - 900) < 1 for z in zs), 'h19: after a lost half: lost %d, marked %d, V %r' % (lost, marked, zs))
    E.lost = 0
    E.opt |= 0x20
    REG['ar'].value = 224                               # five in one at 1 kHz: not what the option asks for
    ne_arm(1000)
    check(E.many == 1 and E.k == 0, 'h19: the option')
    E.opt = keep


def h20():
    """The signal turned round at multiples of the mains and 1 Hz beside them: 50 or 60 Hz by the setting (V_SBEEP bit 5)."""
    mains = C.c_uint32.in_dll(LIB, 'nh_sbeep')
    keep = E.opt, E.tn, E.m.own
    E.opt |= 0x20
    try:
        for bit, base in ((0, 60), (0x20, 50), (0x5F, 60)):
            mains.value = bit
            for f in (48, 49, 50, 51, 59, 60, 61, 62, 100, 119, 120, 150, 180, 240, 250, 300, 450, 480, 481, 500, 1000):
                hz, k = arm(f)
                E.tn, E.m.own = 1, 1
                ne_arm(f)              # (tn is the generator's: set before it)
                turns = min(f % base, -f % base) <= 1 and f <= 500
                check(bool(E.half) == turns, 'h20: mains %d, %d Hz: half %d' % (base, f, E.half))
                seq, zs = E.head, []
                for _ in range(4000):
                    if E.head >= seq + 6:
                        break
                    sg = -1 if E.neg else 1
                    x = [round(2048 + sg * 900 * math.cos(2 * math.pi * k * n / E.nb) + 50 * math.cos(2 * math.pi * k * n / E.nb + 2)) for n in range(E.nb)]
                    feed(x, x)
                zs = [complex(get(seq + j).vr, get(seq + j).vi) for j in range(1, 6)]
                off = max(abs(abs(z) / 900 - 1) for z in zs) * 1e6
                check(len(zs) == 5 and (off < 200 if turns else off > 10000), 'h20: mains %d, %d Hz: off by %.0f ppm' % (base, f, off))
    finally:
        mains.value = 0
        E.opt, E.tn, E.m.own = keep


def h23():
    """The moment of sampling moves (struct ne_shift): TIM1 takes CCDAT3 over at the end of every nb conversions."""
    rnd = random.Random(23)
    keep = E.opt
    for f in (100, 1000, 1500, 2000, 4500, 9900, 10000, 23000, 100000):
        out = {}
        for o in (0x40, 0):
            E.opt = o
            w = LIB.ne_wave(f).contents
            n, k, many = w.n, w.k, (lambda: LIB.ne_many(w.n, w.k, w.a), lambda: LIB.ne_apart(w.a), lambda: LIB.ne_dense(w.a))[w.wait]()
            t, turn = w.a // many, n * w.a + w.d
            REG['ar'].value, REG['cc3'].value = t - 1, 1
            ne_arm(f, False)
            arm.half = 0
            check(E.many == many and E.k == k, 'h23: %d Hz: armed with k %d, many %d' % (f, E.k, E.many))
            check((many == 1 and not o) == (REG['cc3'].value != 1), 'h23: %d Hz: the second batch' % f)
            check(max(LIB.shift.tick) == (0 if o else round(15 * t / 16 + 1e-6)), 'h23: %d Hz: shifts %r' % (f, list(LIB.shift.tick)))
            lines = [(k, 600, 0)] + [(k + n * j, 12 * rnd.uniform(.3, 1) * many / abs(j), rnd.uniform(-3, 3)) for j in range(-15 * many, 15 * many + 1) if j and j % many == 0]
            now, at, seen, last, seq, s = 1, 0, set(), None, None, []
            for h in range(many * (16 * 60 + E.skip)):
                if E.skip == 0 and seq is None:
                    LIB.ne_change(0)                    # (whole rounds from here on)
                    E.skip, seq = 0, E.head
                x = [], []
                for j in range(n):
                    p = 2 * math.pi * (at + j * t + now) / turn
                    x[0].append(round(2048 + 700 * math.cos(k * p) + rnd.gauss(0, 1)))
                    x[1].append(round(2048 + sum(a * math.cos(q * p + b) for q, a, b in lines) + rnd.gauss(0, 1)))
                at = (at + n * t) % turn
                check(last is None or t + now - last >= max(64, 0.43 * t + min(w.d, 0)), 'h23: %d Hz: two conversions too close' % f)
                seen.add(now)
                last, now = now, REG['cc3'].value       # taken over with the last conversion of the half, before the interrupt
                feed(*x)
                s += [get(j) for j in range(seq + len(s), E.head)] if seq is not None else []
                m = sum(y.n for y in s)
                if m >= 144 and m % 16 == 0:            # whole rounds of shifts
                    break
            check(m % 16 == 0, 'h23: %d Hz: no whole rounds' % f)
            v, i = (sum(getattr(y, c) * y.n for y in s) for c in 'vi')
            out[o] = abs(i / v / (600 / 700) - 1)
            check(E.lost == 0 and (len(seen) == (1 if o else 16) or not o and w.d and len(seen) > 16), 'h23: %d Hz: %d shifts, lost %d' % (f, len(seen), E.lost))
            check(o or abs(abs(v) / sum(y.n for y in s) / 700 - 1) < 1e-3, 'h23: %d Hz: V turned back the wrong way: %.1f' % (f, abs(v) / sum(y.n for y in s)))
        print('  %6d Hz (%2d in one): echoes of up to 2 %%: I / V off by %.3f %% standing still, %.4f %% shifted' % (f, many, 1e2 * out[0x40], 1e2 * out[0]))
        check(out[0] < 6e-4 and (w.d or out[0x40] > 20 * out[0]), 'h23: %d Hz: %r' % (f, out))
    E.opt = keep


def h24():
    """The k periods d ticks longer than the samples: V / I and the noise as good as with whole periods, with a DC, in every batch; spikes found.
    (the noise alone: 15 ppm in 200 batches; the leak left in would be up to 5000)"""
    rnd = random.Random(24)
    E.opt = eng_host.O_ALL                              # the plans of before NE_O_EVEN: those of today have no d
    worst = [0, 0, 0]
    fs = [f for f in list(range(1200, 100000, 1777)) + [4500, 5089, 33290, 75948, 97893] if LIB.ne_wave(f).contents.d]
    check(len(fs) > 25 and any(LIB.ne_wave(f).contents.d < 0 for f in fs) and any(LIB.ne_wave(f).contents.d > 9 for f in fs), 'h24: too few with d')
    for f in fs:
        w = LIB.ne_wave(f).contents
        n, k, turn, t = w.n, w.k, w.n * w.a + w.d, w.a // LIB.ne_many(w.n, w.k, w.a)
        REG['ar'].value = w.a - 1                           # none averaged
        REG['cc3'].value = 1
        ne_arm(f, False)
        arm.half = 0
        check(E.many == 1 and abs(E.hz / (144e6 * k / turn) - 1) < 2e-7, 'h24: %d Hz: armed %r' % (f, E.hz))
        for spiky in (0, 1):
            ph, dcv, dci, now, at, seq, s, outs = [rnd.uniform(-3, 3) for _ in range(2)], rnd.uniform(-300, 300), rnd.uniform(-300, 300), REG['cc3'].value, 0, None, [], 0
            if not spiky:
                now = 1
            else:
                now, at = later
            for h in range(E.skip + 200):
                if E.skip == 0 and seq is None:
                    LIB.ne_change(0)
                    E.skip, seq, outs = 0, E.head, E.outs
                x = []
                for dc, amp, q in ((dcv, 1500, ph[0]), (dci, 900, ph[1])):
                    x.append([round(2048 + dc + amp * math.cos(2 * math.pi * k * (at + j * w.a + now - 1) / turn + q) + rnd.gauss(0, .7)) for j in range(n)])
                if spiky and seq is not None:
                    x[1][rnd.randrange(n)] += 90
                at, now = (at + n * w.a) % turn, REG['cc3'].value
                check(1 <= now <= w.a - 13, 'h24: %d Hz: sampled at tick %d of %d' % (f, now, w.a))
                feed(*x)
                s += [get(j) for j in range(seq + len(s), E.head)] if seq is not None else []
            later = now, at
            want = 1500 / 900 * cmath.exp(1j * (ph[0] - ph[1]))
            z = [y.v / y.i / want - 1 for y in s if y.n]
            mean, noise = abs(sum(z) / len(z)), statistics.mean(y.vn for y in s)
            if spiky:
                if E.hz <= 9000:
                    check(E.outs - outs > 150, 'h24: %d Hz: %d of 200 spikes found' % (f, E.outs - outs))
                    worst[2] = max(worst[2], mean)
                continue
            check(E.outs == outs and E.lost == 0, 'h24: %d Hz: %d samples left out of a clean signal, lost %d' % (f, E.outs - outs, E.lost))
            worst[0], worst[1] = max(worst[0], mean), max(worst[1], abs(noise / (.49 + 1 / 12) - 1))
            check(mean < 5e-5 and abs(noise / (.49 + 1 / 12) - 1) < .08, 'h24: %d Hz, d %d: V / I off by %.1f ppm, noise %.3f counts^2' % (f, w.d, 1e6 * mean, noise))
    print('  %d frequencies: V / I at most %.1f ppm off (with spikes up to 9 kHz %.1f), noise measured within %.0f %%' % (len(fs), 1e6 * worst[0], 1e6 * worst[2], 1e2 * worst[1]))


def main():
    for fn in (h01, h02, h03, h04, h05, h06, h07, h08, h09, h11, h11b, h12, h13, h14, h15, h16, h17, h18, h19, h20, h21, h22, h23, h24):
        if len(sys.argv) > 1 and fn.__name__ not in sys.argv[1:]:
            continue
        fn()
        print('PASS %s %s' % (fn.__name__, (__doc__.split(fn.__name__ + ' ')[1]).split('\n')[0]), flush=True)
    print('test_eng_host: OK')


if __name__ == '__main__':
    main()
