#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_eng_host.py - the new engine's capture side on this computer, against double precision.

  h01 the constants of eng_isr.c worked out again
  h02 the bin, DC and noise of a slice against a DFT in double: under 1 ppm at every k
      (signals over 10 counts; a smaller one: far below the random error of the slice)
  h03 every whole frequency 20 Hz..100 kHz: any fs slices in a row are one frame of fm batches
  h04 hum of 60 / 120 Hz (50 / 100 Hz at 120 Hz) gone from a frame with equal weights
  h05 lost, torn and clipped batches, changes, the ring
  h06 the USB command: slices, a number already gone, settings of a slice, the estimate, rest, restart
  h07 100 kHz: overtones 7 and 9 do not touch the reading with k 20, wherever the signal starts (they do with k 16)
  h09 the estimate: a made-up part with noise, DC settling, a stray frame, another part, a drift, a contact lost,
      slips of the generator at 100 kHz; the error it claims
  h10 the reading handed to the old engine: window, last 0.3 s or its own; part changes, settings, calibration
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
from eng_host import F_BIAS, F_CLIP, F_LOST, HTX, O_K16, O_READ, O_SPIKES, OWN, SLICES, TXC, Cf, Core, Slice, load, now_of, slices_of      # noqa: E402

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


def h09():
    rnd = random.Random(6)
    c, z, se, state = Core(), Cf(), Cf(), [0]

    def run(zt, frames, hz=1000.0, noise=1.0, dc=lambda t: 0.0, bump=None, turn=lambda j: 0.0):
        """frames x 10 slices of a part of zt ohm (codes 0 0 1: K 1000) -> [n in the window]"""
        out, sg = [], noise / math.sqrt(640)
        for j in range(frames * 10):
            i = 1000 * cmath.exp(1j * (0.3 + turn(j)))
            v = zt(j / 100) / 1000 * i * (1 + (bump(j) if bump else 0))
            v, i = (x + complex(rnd.gauss(0, sg), rnd.gauss(0, sg)) for x in (v, i))
            run.tick += 10
            s = Slice(vr=v.real, vi=v.imag, ir=i.real, ii=i.imag, vdc=2048 + dc(j / 100), idc=2048, vn=noise ** 2, in_=noise ** 2,
                      tick=run.tick, state=state[0], n=10, codes=1 << 6, hz=hz, k=1)
            LIB.ne_core_add(C.byref(c), C.byref(s), 10)
            if j % 10 == 9:
                out.append(LIB.ne_core_est(C.byref(c), C.byref(z), C.byref(se)))
        return out
    run.tick = 0
    A, B = lambda t: 700 + 300j, lambda t: 703 + 300j
    off = lambda want: complex(z) / want - 1
    n = run(A, 60)
    check(n.index(3) == 8 and n[-1] == 54 and c.starts == 1, 'h09: ready after %r' % n[:12])
    e = off(A(0))
    check(max(abs(e.real) / se.r, abs(e.imag) / se.i) < 4 and se.r < 2e-5, 'h09: %r off, claimed %r %r' % (e, se.r, se.i))
    n = run(A, 1, bump=lambda j: 0.01)
    check(n == [54] and c.strays == 1, 'h09: a stray frame counts')
    n = run(A, 20)
    check(n[-1] == 74 and c.starts == 1, 'h09: after the stray %r' % n)
    n = run(B, 10)
    check(n[:3] == [74, 2, 3] and c.starts == 2 and abs(off(B(0))) < 6 * abs(complex(se)), 'h09: another part: %r' % n)
    n = run(lambda t: B(0) * (1 + 1e-4 * t), 100)
    check(c.drifts > 1 and n[-1] < 60 and c.starts == 2 and abs(off(B(0) * 1.001)) < 3e-4, 'h09: drift %r, off %r' % (n[-1], off(B(0) * 1.001)))
    k = c.wilds
    n = run(A, 1, bump=lambda j: -1 if j > 4 else 0)
    check(c.wilds == k + 1, 'h09: a contact lost inside a frame')
    state[0] += 1
    n = run(A, 60, dc=lambda t: 3000 * math.exp(-t / 0.8))
    want = 0.8 * math.log(3000 / 50)
    first = next(j for j, x in enumerate(n) if x) / 10
    check(want - 0.3 < first < want + 1.2, 'h09: ready %.1f s after the offset, 50 counts are left at %.1f' % (first, want))
    state[0] += 1
    n = run(A, 40, hz=100000.0, turn=lambda j: math.radians(10) * (j // 7 * 17 % 36))
    check(n[-1] == 34 and abs(off(A(0))) < 6 * abs(complex(se)), 'h09: 100 kHz with slips: n %d, off %r' % (n[-1], off(A(0))))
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


def h10():
    rnd, q, k = random.Random(8), Cf(0.5, 0.25), 1000.0
    err = LIB.err

    def run(z, frames, noise=1.0, flags=0):
        for _ in range(frames * 10):
            i = 1000 + 0j
            v, i = (x + complex(rnd.gauss(0, noise), rnd.gauss(0, noise)) / 25 for x in (z / k * i, i))
            REG['tick'].value += 10
            E.ring[E.head % SLICES] = Slice(vr=v.real, vi=v.imag, ir=i.real, ii=i.imag, vdc=2048, idc=2048, vn=noise ** 2, in_=noise ** 2,
                                            tick=REG['tick'].value, state=E.state & 0xFFFF, n=10, codes=1 << 6, hz=1000.0, k=1, flags=flags)
            E.head += 1
            if E.head % 40 == 0:
                LIB.ne_core_run()

    def read(by, z=None, text='', kk=k):
        err[0].value = err[1].value = 7.0
        r = LIB.ne_reading(q, kk)
        LIB.ne_error()
        check(E.from_ == by, 'h10 %s: the reading is by %d, not %d' % (text, E.from_, by))
        if by == 0:
            check((r.r, r.i) == (q.r, q.i), 'h10 %s: the old value changed' % text)
        else:
            check(abs(complex(r) * k / z - 1) < 1e-4, 'h10 %s: %r' % (text, complex(r) * k))
        if by == 2:
            check(20e-6 <= err[0].value < 1e-4 and 20e-6 <= err[1].value < 1e-4, 'h10 %s: errors %g %g' % (text, err[0].value, err[1].value))
        else:
            check(err[0].value == err[1].value == 7.0, 'h10 %s: prec_se touched' % text)

    keep = {n: r.value for n, r in REG.items()}
    C.memset(C.byref(E), 0, C.sizeof(E))
    REG['ar'].value = 72000 // 64 - 1
    for n, x in dict(tick=5000, codes=1 << 16, freq=1000, speed=1, screen=1, lock=0, parts=0, cal=0, bias=0).items():
        REG[n].value = x
    LIB.ne_arm(1, 72000)
    A, B = 700 + 300j, 720 + 300j
    run(A, 2)
    E.opt = O_READ
    read(0, text='two frames')
    run(A, 2)
    read(1, A, 'not ready')
    run(A, 20)
    read(2, A, 'PREC')
    E.opt = 0
    read(0, text='option off')
    E.opt = O_READ
    REG['speed'].value = 2
    read(1, A, 'FAST')
    for n, x, back in (('speed', 0, 1), ('lock', 1 << 24, 0), ('cal', 1, 0), ('screen', 3, 1), ('codes', 2 << 16, 1 << 16),
                       ('level', 5, REG['level'].value), ('bias', 5, 0), ('freq', 1001, 1000)):
        REG[n].value = x
        read(0, text='%s %d' % (n, x))
        REG[n].value = back
    read(0, text='another K', kk=2000.0)
    read(2, A, 'PREC again')
    REG['parts'].value += 1                             # seen by both engines
    read(0, text='part change')
    run(B, 1)
    read(0, text='0.1 s after it')
    run(B, 1)
    read(2, B, '0.2 s after it')                        # two frames that agree: the window has begun anew
    run(B, 10)
    read(2, B, 'the new part')
    REG['parts'].value += 1                             # seen by the old one only
    LIB.ne_part()                                       # (ne_step, every main-loop pass)
    run(B, 4)
    read(1, B, 'a false part change')
    run(B, 7)
    read(2, B, '1.1 s after it')
    run(B, 4, flags=F_CLIP)
    read(0, text='clipped for 0.4 s')
    run(B, 1)
    read(2, B, 'good again')
    REG['tick'].value += 400
    read(0, text='no slices for 0.4 s')
    LIB.ne_change(26)
    read(0, text='a change')
    for n, x in keep.items():
        REG[n].value = x


def main():
    for fn in (h01, h02, h03, h04, h05, h06, h07, h08, h09, h10):
        if len(sys.argv) > 1 and fn.__name__ not in sys.argv[1:]:
            continue
        fn()
        print('PASS %s %s' % (fn.__name__, (__doc__.split(fn.__name__ + ' ')[1]).split('\n')[0]), flush=True)
    print('test_eng_host: OK')


if __name__ == '__main__':
    main()
