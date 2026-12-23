#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_eng_host.py - the new engine's capture side on this computer, against double precision.

  h01 the constants of eng_isr.c worked out again
  h02 the bin, DC and noise of a slice against a DFT in double: under 1 ppm at every k
      (signals over 10 counts; a smaller one: far below the random error of the slice)
  h03 every whole frequency 20 Hz..100 kHz: any fs slices in a row are one frame of fm batches
  h04 hum of 60 / 120 Hz (50 / 100 Hz at 120 Hz) gone from a frame with equal weights
  h05 lost, torn and clipped batches, changes, the ring
  h06 the USB command: slices, a number already gone, settings of a slice, a burst
  h07 100 kHz: overtones 7 and 9 do not touch the reading with k 20, wherever the signal starts (they do with k 16)
  h08 batches with a mains spike are left out from 9 kHz on, all of them and hardly any other; not below

Run: python3 -I tests/test_eng_host.py   (after `make -C firmware eng`; a few seconds)
"""
import cmath
import ctypes as C
import math
import os
import random
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from eng_host import BURST, F_BIAS, F_CLIP, F_LOST, HTX, O_K16, O_SPIKES, OWN, SLICES, TXC, Slice, burst_of, load, slices_of      # noqa: E402

LIB = load()
E, REG = LIB.eng, LIB.reg
MENU = (20, 50, 60, 100, 120, 1000, 10000, 50000, 100000)


def check(cond, text):
    if not cond:
        raise SystemExit('FAIL ' + text)


def plan_k(f):
    k = 1
    while k * 4500 < f and k < 16:
        k *= 2
    return k if k < 16 or E.opt & O_K16 else 20


def arm(f):
    """The capture starts at about f (P a multiple of 64 / k, as own_fplan); returns the frequency made."""
    k = plan_k(f)
    q = 16 if k == 20 else 64 // k
    p = round(72e6 / f / q) * q
    REG['ar'].value = k * p // 64 - 1
    LIB.ne_arm(k, p)
    arm.half = 0
    return 72e6 / p, k


def feed(v, i, a=None, both=False, torn=False):
    """One batch into the half that is due, then the interrupt."""
    o = 128 * arm.half
    for ch, x in enumerate((v, i, a or [2048] * 128)):
        LIB.buf[ch][o:o + 128] = x
    REG['sts'].value = TXC | HTX if both else (TXC if arm.half else HTX)
    REG['sts_late'].value = HTX if torn else 0
    REG['txnum'].value = 256 if arm.half else 128
    LIB.ne_irq()
    REG['sts'].value = REG['sts_late'].value = 0
    arm.half ^= 1


def settle():
    while E.skip:
        feed([2048] * 128, [2048] * 128)


def get(seq):
    s = Slice()
    r = LIB.ne_get(seq, C.byref(s))
    return s if r == 1 else r


def h01():
    src = open(os.path.join(OWN, 'eng_isr.c')).read()
    tab = [int(x) for x in re.search(r'ne_cos\[NE_BATCH\] = \{(.*?)\};', src, re.S).group(1).replace(',', ' ').split()]
    check(tab == [round(32767 * math.cos(math.pi * n / 64)) for n in range(128)], 'h01: ne_cos')
    cal = re.findall(r'\{ ([\d.e-]+)f, (\d+)U \}', src)
    check(len(cal) == 5, 'h01: ne_cal')
    for j, (g, m) in enumerate(cal):
        ss = sum(tab[(n << j) & 127] ** 2 for n in range(128))
        check(abs(float(g) * 8 * math.sqrt(ss) - 1) < 1e-9 and int(m) == round(2 ** 67 / ss), 'h01: ne_cal[%d]' % j)


def h02():
    rnd = random.Random(1)
    worst = worst_z = worst_n = small = 0.0
    for f in (100, 1000, 5000, 10000, 20000, 50000, 100000):
        for av, ai, dc, noise in ((1750, 1700, 2048, 0.5), (900, 60, 2600, 1.0), (20, 1500, 1700, 0.3), (1750, 5, 2048, 3.0)):
            hz, k = arm(f)
            settle()
            seq, pv, pi = E.head, rnd.uniform(-3, 3), rnd.uniform(-3, 3)
            w = 2 * math.pi * k / 128
            raw = [], []
            while E.head == seq:
                for x, a, p in ((raw[0], av, pv), (raw[1], ai, pi)):
                    x.append([min(4095, max(0, round(dc + a * math.cos(w * n + p) + a * 1e-3 * math.cos(3 * w * n)
                                                     + rnd.gauss(0, noise)))) for n in range(128)])
                feed(raw[0][-1], raw[1][-1])
            s = get(seq)
            check(s.n == len(raw[0]) and s.flags == 0, 'h02: %g Hz: n %d, flags %d' % (f, s.n, s.flags))
            z = []
            for x, got, dcg, ng, lo, hi in ((raw[0], s.v, s.vdc, s.vn, s.vmin, s.vmax), (raw[1], s.i, s.idc, s.in_, s.imin, s.imax)):
                e = [cmath.exp(-1j * w * n) for n in range(128)]
                bins = [sum(a * b for a, b in zip(y, e)) / 64 for y in x]
                want = sum(bins) / len(bins)
                rest = sum(sum(a * a for a in y) / 128 - (sum(y) / 128) ** 2 - abs(b) ** 2 / 2 for y, b in zip(x, bins)) / len(x)
                if abs(want) > 10:
                    worst = max(worst, abs(got / want - 1))
                else:
                    small = max(small, abs(got - want) / (noise * math.sqrt(2 / 128 / len(x))))
                worst_n = max(worst_n, abs(ng - rest))
                check(abs(dcg - sum(map(sum, x)) / 128 / len(x)) < 1e-3, 'h02: DC %r' % dcg)
                check((lo, hi) == (min(map(min, x)), max(map(max, x))), 'h02: extremes')
                z.append(want)
            if min(av, ai) > 10:
                worst_z = max(worst_z, abs(s.v / s.i / (z[0] / z[1]) - 1))
    print('  bin off by %.3f ppm at most, V / I by %.3f ppm, noise by %.4f counts^2;\n  a signal of 5 counts: %.1e of the random error of its slice'
          % (worst * 1e6, worst_z * 1e6, worst_n, small))
    check(worst < 1e-6 and worst_z < 1e-6, 'h02: over 1 ppm')
    check(small < 1e-2, 'h02: against the random error')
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
        check(abs(E.fm * k / hz - 0.1) < 1e-9 or f == 50000,   # (312.5 batches: 99.84 ms)
              'h03: %d Hz: the frame is not 0.1 s' % f)
        settle()
        seq, fm = E.head, E.fm
        while E.head - seq < E.fs:
            feed([2048] * 128, [2048] * 128)
        check(sum(get(seq + j).n for j in range(E.fs)) == fm, 'h03: %d Hz: batches of a frame' % f)


def h04():
    rnd = random.Random(2)
    for f, hums in ((100, (60, 120, 50)), (120, (50, 100, 60)), (1000, (60, 120)), (20, (50, 60))):
        for hum in hums:
            hz, k = arm(f)
            settle()
            seq, t, dt = E.head, 0, k / hz / 128
            while E.head - seq < E.fs:
                x = [round(2048 + 1000 * math.cos(2 * math.pi * k * n / 128) + 200 * math.cos(2 * math.pi * hum * (t + n) * dt + 1)
                           + rnd.uniform(-.5, .5)) for n in range(128)]
                t += 128
                feed(x, x)
            sl = [get(seq + j) for j in range(E.fs)]
            one = max(abs(s.v - 1000) for s in sl)
            all_ = abs(sum(s.v * s.n for s in sl) / sum(s.n for s in sl) - 1000)
            lim = 4 * 0.41 * math.sqrt(4 / (128 * E.fm))        # 4 x the ADC steps and dither of a frame
            check(all_ < lim, 'h04: %d Hz with %d Hz hum: frame off by %.3f counts (a slice: %.1f)' % (f, hum, all_, one))


def h05():
    flat = [2048] * 128
    arm(1000)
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
        feed(*((x, flat) if ch == 0 else (flat, x)))
        check(one().flags == F_CLIP, 'h05: clip')
    s = one()
    check(s.flags == 0 and s.n == 10, 'h05: clean again')
    for reg, skip in (('codes', 6), ('level', 27), ('bias', 27)):
        for _ in range(4):
            feed(flat, flat)
        st = E.state
        REG[reg].value += 1
        feed([0] * 128, flat)                           # the batch the change fell into
        check(E.state == st + 1 and E.n == 0 and E.skip == skip, 'h05: %s changed: skip %d' % (reg, E.skip))
        for _ in range(skip):
            feed([0] * 128, flat)
        s = one()
        check(s.flags == (F_BIAS if reg == 'bias' else 0) and s.n == 10 and s.state == (st + 1) & 0xFFFF, 'h05: first slice after %s: flags %d, n %d, state %d after %d' % (reg, s.flags, s.n, s.state, st))
    REG['bias'].value = 0
    REG['ar'].value += 1                                # a start with the timers of another frequency
    LIB.ne_arm(1, 72000)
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
    feed([2048] * 128, [2048] * 128)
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
    check((s.codes, s.level, s.flags, s.k, s.hz) == (7 | 3 << 3 | 2 << 6, 2000, F_BIAS, 20, 100000.0), 'h06: settings of a slice')
    check(slices_of(usb(b'\0' + struct.pack('<I', first + 10)))[0]['n'] == 0, 'h06: none there yet')
    while E.head < first + SLICES + 20:
        feed(pool[0], pool[1])
    h, sl = slices_of(usb(b'\0' + struct.pack('<I', first)))
    check(h['first'] == E.head - SLICES + 8 and h['n'] == 7 and bytes(sl[0]) == bytes(get(h['first'])), 'h06: a number already gone')
    # a burst: gapless, starts over after a lost batch and after a change
    usb(b'\1' + struct.pack('<H', 1000))
    check((E.bn, E.bw) == (0, BURST), 'h06: burst asked')
    for _ in range(40):
        feed(pool[0], pool[1])
    check(E.bn == 40 and burst_of(usb(b'\2\0\0'))[4] == [], 'h06: not done, nothing sent')
    feed(pool[0], pool[1], both=True)
    check(E.bn == 1, 'h06: a gap: it starts over with this batch')
    feed(pool[0], pool[1], torn=True)
    check(E.bn == 0, 'h06: a torn batch')
    feed(pool[0], pool[1])
    LIB.ne_change(5)
    check(E.bn == 0, 'h06: a change')
    settle()
    fed = []
    while E.bn < BURST:
        fed.append((pool[rnd.randrange(16)], pool[rnd.randrange(16)]))
        feed(*fed[-1])
    feed(pool[0], pool[1])
    LIB.ne_change(5)
    got = []
    while len(got) < BURST:
        n, want, bk, bhz, b = burst_of(usb(b'\2' + struct.pack('<H', len(got))))
        check((n, want, bk, bhz) == (BURST, BURST, 20, 100000.0) and b, 'h06: burst head')
        got += b
    g = 4 * float(re.findall(r'\{ ([\d.e-]+)f, \d+U \}', open(os.path.join(OWN, 'eng_isr.c')).read())[2])
    for x, z in zip(fed, got):
        for y, v in zip(x, z):
            w = sum(a * cmath.exp(-2j * math.pi * k * n / 128) for n, a in enumerate(y)) / 64
            check(abs(v * g / w - 1) < 1e-6, 'h06: a batch of the burst: %r, not %r' % (v * g, w))
        for y, p in zip(x, z[2:]):
            w = sum(a * cmath.exp(-2j * math.pi * k * n / 128) for n, a in enumerate(y)) / 64
            w = sum(a * a for a in y) / 128 - (sum(y) / 128) ** 2 - abs(w) ** 2 / 2
            check(abs(p / w - 1) < 0.02, 'h06: noise power %.4f, not %.4f' % (p, w))
    check(burst_of(usb(b'\2' + struct.pack('<H', BURST)))[4] == [], 'h06: past the end')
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
    for bad in (b'', b'\0', b'\0\0\0\0', b'\6\0\0', b'\1\0'):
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
    for o in (O_K16, 0):
        option(o)
        z = []
        for deg in range(0, 45, 5):
            hz, k = arm(100000)
            check(k == (16 if o else 20), 'h07: k %d' % k)
            feed([2048] * 128, [2048] * 128)
            settle()
            seq, th = E.head, lambda n: math.radians(deg) + 2 * math.pi * k * n / 128
            i = [2048 + sum(a * math.cos(h * th(n) + p) for h, a, p in over) for n in range(128)]
            v = [2048 + 1400 * math.cos(th(n)) for n in range(128)]
            while E.head == seq:                        # (with the converter's own noise: without it the steps alone make 100 ppm)
                feed(*([round(x + rnd.gauss(0, 1.3)) for x in y] for y in (v, i)))
            s = get(seq)
            z.append(s.v / s.i)
        m = sum(z) / len(z)
        w = max(abs(x / m - 1) for x in z) * 1e6
        print('  k %d: V / I moves by up to %.0f ppm with the start position' % (k, w))
        check(w > 1000 if o else w < 80, 'h07')
    option(0)


def h08():
    rnd = random.Random(4)
    for f, o, want in ((10000, 0, True), (10000, O_SPIKES, False), (100000, 0, True), (1000, 0, False)):
        option(o)
        hz, k = arm(f)
        settle()
        every = round(1 / 120 / (k / hz))
        seq, n0, sp0, hit, total = E.head, E.batches, E.spikes, 0, 0
        while E.head < seq + 40:
            y = [2048 + 1000 * math.cos(2 * math.pi * k * n / 128) + rnd.gauss(0, 2) for n in range(128)]
            total += 1
            if total % every == 5:
                hit += 1
                at = rnd.randrange(100)
                for j in range(20):
                    y[at + j] += 60 * math.exp(-j / 4)
            y = [round(q) for q in y]
            feed([round(2048 + 1000 * math.cos(2 * math.pi * k * n / 128) + rnd.gauss(0, 1)) for n in range(128)], y)
        used, seen = E.batches - n0, E.spikes - sp0
        err = max(abs(get(seq + j).i - 1000) for j in range(40))
        print('  %6d Hz, option %d: %d batches, %d with a spike, %d seen, %d used; worst slice off by %.2f counts' % (f, o, total, hit, seen, used, err))
        check((seen == hit) == (k >= 4) and used == (total - seen if want else total), 'h08')
        check(sum(get(seq + j).n for j in range(40)) == used, 'h08: n of the slices')
    option(0)


def main():
    for fn in (h01, h02, h03, h04, h05, h06, h07, h08):
        if len(sys.argv) > 1 and fn.__name__ not in sys.argv[1:]:
            continue
        fn()
        print('PASS %s %s' % (fn.__name__, (__doc__.split(fn.__name__ + ' ')[1]).split('\n')[0]), flush=True)
    print('test_eng_host: OK')


if __name__ == '__main__':
    main()
