#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_fq.py - the frequency-terms fit on the meter (firmware/own/fq.s), emulator case q01.
Synthetic resistor points (decoded record form) with known terms V[c5], I[cell], own C per part >= 3 kOhm and a leak g from 200 kOhm
up (below, a part is a resistor and its own C) go through fq_rec node by node (the record pool itself is not used: fit_chunk is
skipped), then fq_cols / fq_step solve and write; the FCT1 record (fcal.s) must give T = V - I of
the truth on every masked cell. dq (meas.s co_lead) is zeroed after fq_cols: the points carry none.

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_fq.py
"""
import cmath
import math
import random
import re
import zlib
import struct
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_store as O  # noqa: E402
from test_own_store import check, _equ, INC  # noqa: E402

FIT_RAM, PSRAM = _equ('FIT_RAM', INC), _equ('PSRAM_BASE', INC)
FCAL = _equ('FCAL_BASE', INC)
FQ = FIT_RAM + 0x660
SUB, NODE, FI, NR, REF, ST, DQ, VR, G, C = 0x00, 0x04, 0x1C, 0x14, 0x18, 0x38, 0x90, 0x110, 0x250, 0x254
HZ = (20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000)
FIS = (5, 6, 0, 2, 3, 7, 8, 9, 10, 4)
REC = PSRAM + 0x3F00
FN = 356


def total(name):
    """an .equ of own.inc that is a sum of others"""
    x = re.search(r'\.equ\s+%s,\s*([^@\n]+)' % name, open(INC).read()).group(1)
    return sum(int(t, 0) if t[0].isdigit() else total(t) for t in x.replace(' ', '').replace('\t', '').split('+'))


HOLD = total('OWN_RAM') + total('O_SIDE') + total('SD_HOLD')
f2u = lambda v: struct.unpack('<I', struct.pack('<f', v))[0]
u2f = lambda u: struct.unpack('<f', struct.pack('<I', u))[0]

# parts: (R, own C pF), cells per part as (c5, c6, c8): overlapping so the cells are linked
PARTS = [(10.0, 0), (100.0, 0), (1e3, 0), (1e4, 0.25), (3.3e4, 0.4), (1e5, 0.3), (4.7e5, 0.2)]
CELLS = [[(0, 0, 0), (1, 0, 0), (0, 1, 0)], [(0, 1, 0), (1, 1, 0), (1, 2, 0)], [(1, 2, 0), (2, 2, 0), (2, 3, 0)],
         [(2, 3, 0), (3, 3, 0), (3, 4, 0)], [(3, 4, 0), (4, 4, 0), (4, 2, 1)], [(4, 2, 1), (5, 2, 1), (5, 3, 1)],
         [(5, 3, 1), (6, 3, 1), (6, 4, 1)]]
G_US = 0.4


def main(last=False):
    """last: the fit's last round, the own C of the parts below 200 kOhm given: angle and size"""
    rnd = random.Random(7)
    G5 = [complex(rnd.uniform(-.01, .01), rnd.uniform(-.01, .01)) for _ in range(8)]      # ln: what a gain reads too much at 1 kHz
    G6 = [complex(rnd.uniform(-.01, .01), rnd.uniform(-.01, .01)) for _ in range(32)]
    cal = O.Cal()
    for k in range(2):
        cal.s[1][k].update(nu=[(g.real, g.imag)[k] for g in G5], z=[(g.real, g.imag)[k] for g in G6])
    rig = O.DRig(cal.rec())
    m = rig.m
    if os.environ.get('FQ_CLIPS'):                       # Kelvin clips as test_own_fit leaves them: dq != 0
        import test_own_fit as F
        rig.wr(_equ('V_CAL_COPY', INC), F.clip_table())
        rig.wr(_equ('V_PROBES', INC), 0)
    m.app_pages = m.app_pages | frozenset((FCAL, FCAL + 0x800))
    rig.wr(FIT_RAM + 0x14, (1 << len(PARTS)) - 1)          # FT_U
    truth = {}
    z1k = {}
    for p, (R, cp) in enumerate(PARTS):                      # a big part's phase at 1 kHz is its own C
        z1k[p] = R * cmath.exp(1j * (rnd.uniform(-2e-3, 2e-3) if R < 3000 else -math.atan(2e-9 * math.pi * R * cp)))
    check(rig.call('fq_start') is not None, 'fq_start')
    if last:
        rig.wr(HOLD, struct.pack('<I16f', 1, *[-2e-7 * math.pi * R * cp for R, cp in PARTS], *[0.0] * 9))
    passes = 0
    while rig.rd(FQ + SUB) != 0 and passes < 400:
        passes += 1
        sub = rig.rd(FQ + SUB)
        if sub == 4:
            otruth = offset_points(rig, rnd, z1k)
            rig.call('fq_oflush')
            rig.call('fq_ocols')
            continue
        if sub != 1:
            rig.call('fq_step')
            continue
        node = rig.rd(FQ + NODE)
        f = HZ[node]
        k = f / 1e5
        V = [complex(rnd.uniform(-.02, .02), rnd.uniform(-.02, .02)) * k for _ in range(8)]
        I = [complex(rnd.uniform(-.02, .02), rnd.uniform(-.02, .02)) * k for _ in range(32)]
        truth[node] = (V, I)
        wf, w1 = 2 * math.pi * f * 1e-12, 2 * math.pi * 1e3 * 1e-12
        for p, (R0, cp) in enumerate(PARTS):
            R = abs(z1k[p])
            lq = -cmath.log(1 + R * (G_US * 1e-6 * k * (1 + p) * (f > 1000) + 1j * wf * cp)) + cmath.log(1 + 1j * w1 * R * cp)
            if R < 3000:                                 # the scale: nothing of their own; the big ones each their loss
                lq = 0
            elif R < 2e5:
                lq = -cmath.log(1 + 1j * wf * R * cp) + cmath.log(1 + 1j * w1 * R * cp)
                lq = lq if last else 1j * lq.imag        # (the size counts in the last round: before, the C is not known)
            for (c5, c6, c8) in CELLS[p]:
                cell = 8 * c8 + c6
                for lad in (0, 1):
                    zk = z1k[p]
                    zf = zk * cmath.exp(V[c5] - I[cell] + lq)
                    for fi, z in ((2, zk), (FIS[node], zf)):
                        z = z * cmath.exp(G5[c5] + G6[cell])     # as read: the gain takes it out
                        w0 = c5 | cell << 3 | p << 8 | fi << 16 | lad << 24
                        rig.wr(REC, struct.pack('<4I', w0, 24000 | 24000 << 16, f2u(z.real), f2u(z.imag)))
                        rig.call('fq_rec', REC)
        rig.call('fq_cols')
        if rig.rd(FQ + SUB) == 2:
            dq = [u2f(rig.rd(FQ + DQ + 4 * i)) for i in range(2 * len(PARTS))]
            print('  node %6d Hz: %d rows, ref c5 %d, firmware dq (re, im) %s' % (
                f, rig.rd(FQ + NR), rig.rd(FQ + REF), ' '.join('%.1e' % v for v in dq[:6])))
            if os.environ.get('FQ_CLIPS'):
                rig.wr(FQ + DQ, bytes(16 * 8))
    check(passes < 400, 'the fit did not end')
    st = rig.rd(FQ + ST)
    check(st == 0x80000000, 'fc_store answered 0x%x' % st)
    hdr = struct.unpack('<4I', m.get(FCAL, 16))
    check(hdr[0] == 0x31544346 and hdr[3] == 10, 'FCT1 header %r' % (hdr,))
    worst, nbits = 0.0, 0
    for node, (V, I) in truth.items():
        b = m.get(FCAL + 16 + node * FN, FN)
        fv = [complex(*struct.unpack_from('<2f', b, 4 + 8 * i)) for i in range(8)]
        fi_ = [complex(*struct.unpack_from('<2f', b, 68 + 8 * i)) for i in range(32)]
        mask = struct.unpack_from('<8I', b, 324)
        for p in range(len(PARTS)):
            for (c5, c6, c8) in CELLS[p]:
                cell = 8 * c8 + c6
                if not mask[c5] >> cell & 1:
                    continue
                nbits += 1
                d = abs((fv[c5] - fi_[cell]) - (V[c5] - I[cell]))
                worst = max(worst, d)
        print('  node %6d Hz: masks %s' % (HZ[node], ' '.join('%x' % x for x in mask)))
    print('  masked (c5, cell) checks %d, worst |T - T_true| %.2e' % (nbits, worst))
    check(nbits >= 9 * 10, 'too few masked cells: %d' % nbits)
    check(worst < 2e-5, 'terms differ from the truth by %.2e' % worst)
    print('q01: PASS (%d passes%s)' % (passes, ', last round' if last else ''))
    if last:
        return
    q03_offset(rig, otruth)
    q02_usb_write(rig, m.get(FCAL, 16 + 10 * FN))


OFI = ((11, 0, 100), (12, 2, 1000), (13, 3, 10000), (14, 4, 100000))   # on fi, off fi, Hz


# the auto cells at 0.2 / 0.1 V of 1.02.77's first run, at 0.35 V as expected (V gain one lower): c8 0 shares no c5
# with the rest, c8 3 is the table
OCELLS = [((6, 2, 0), (7, 3, 0), (5, 1, 0)), ((4, 3, 0), (5, 3, 0), (4, 2, 0)), ((2, 2, 1), (3, 3, 1), (1, 1, 1)),
          ((2, 2, 2), (3, 2, 2), (1, 1, 2)), ((2, 2, 3), (3, 3, 3), (1, 1, 3)), ((2, 4, 3), (3, 5, 3), (1, 3, 3)),
          ((2, 6, 3), (3, 6, 3), (1, 5, 3))]


def offset_points(rig, rnd, z1k):
    """The B4 offset pass per part: its auto cells at 0.2, 0.1 and 0.35 V on, off, on at the 4 frequencies (100 kHz: c8 3
    only, the others clip there). Truth O = Vo[c5] + Io[c8], a + b f / 100 kHz with b a phase only; c8 3 any value per
    (c5, c6) at 1 kHz and below / 10 kHz / 100 kHz. Also an earlier off point (the sweep's: no pair), one failed on point
    (+20 %: no pair) and one pair whose on points differ by 0.5 % (hum: no pair)."""
    Vo = [(complex(rnd.uniform(-3e-3, 3e-3), rnd.uniform(-1e-3, 1e-3)), 1j * rnd.uniform(-2e-3, 2e-3)) for _ in range(8)]
    Io = [(complex(rnd.uniform(-3e-3, 3e-3), rnd.uniform(-1e-3, 1e-3)), 1j * rnd.uniform(-2e-3, 2e-3)) for _ in range(3)]
    T3 = {(c5, c6): [complex(rnd.uniform(-8e-3, 8e-3), rnd.uniform(-4e-3, 4e-3)) for _ in range(3)]
          for cells in OCELLS for c5, c6, c8 in cells if c8 == 3}
    put = lambda w0, z: (rig.wr(REC, struct.pack('<4I', w0, 16000 << 16 | 16000, f2u(z.real), f2u(z.imag))), rig.call('fq_orec', REC))
    for p in range(len(PARTS)):
        pts = [(c, lad, on) for c, lad in zip(OCELLS[p], (6, 3, 8)) for on in OFI if on[2] < 1e5 or c[2] == 3]
        cb = lambda c: c[0] | (8 * c[2] + c[1]) << 3 | p << 8
        for c, lad, (fon, foff, f) in pts:
            put(cb(c) | foff << 16 | lad << 24, z1k[p] * 1.5)        # earlier: no pair
        for c, lad, (fon, foff, f) in pts:
            o = T3[c[:2]][max(fon - 12, 0)] if c[2] == 3 else Vo[c[0]][0] + Io[c[2]][0] + (Vo[c[0]][1] + Io[c[2]][1]) * f / 1e5
            zoff = z1k[p] * cmath.exp(1j * 1e-3 * lad) * (1 + 1e-4 * fon)
            if (p, fon) == (6, 14):
                zoff *= cmath.exp(-0.85j)                            # |im| above re: still a pair
            bad = {(2, 3, 13): 1.2, (6, 3, 11): 1.005}.get((p, lad, fon), 1)
            put(cb(c) | fon << 16 | lad << 24, zoff * cmath.exp(o))
            put(cb(c) | foff << 16 | lad << 24, zoff)
            put(cb(c) | fon << 16 | lad << 24, zoff * cmath.exp(o) * bad)
    return Vo, Io, T3


def q03_offset(rig, otruth):
    """The trailer and eng_cal.c gc_ofs against the offset truth (the gauge: only Vo[c5] + Io[c8] counts)."""
    from unicorn import arm_const as A
    m = rig.m
    Vo, Io, T3 = otruth
    hdr = struct.unpack('<4I', m.get(FCAL, 16))
    check(hdr[1] == 10 * FN + 488 and hdr[3] == 10, 'q03: body length %d, N %d' % (hdr[1], hdr[3]))
    t = m.get(FCAL + 16 + 10 * FN, 488)
    check(t[:4] == b'OFS3', 'q03: no OFS3')
    mask = struct.unpack_from('<I', t, 196)[0]
    print('  offset mask 0x%x, ref c5 %d' % (mask, rig.rd(FQ + REF)))
    check(mask == 0x77FE, 'q03: mask 0x%x' % mask)
    def ofs(c5, c6, c8, f):
        m.uc.reg_write(A.UC_ARM_REG_SP, O.SP_TOP - 16)
        m.uc.mem_write(O.SP_TOP - 16, struct.pack('<I', O.PAY))         # the fifth of a call: on the stack
        r = m.call(m.app_sym['gc_ofs'], c5, c8, c6, int(f))
        check(r is not None and not m.st['viol'], 'q03: gc_ofs did not return')
        return r and complex(*struct.unpack('<2f', rig.rd(O.PAY, 8)))

    def t3(c5, c6, f):
        y = T3[c5, c6]
        return complex(*(O.curve([1e3, 1e4, 1e5], p, f) for p in ([k.real for k in y], [k.imag for k in y])))
    worst = {0: 0.0, 3: 0.0}
    for cells in OCELLS:
        for c5, c6, c8 in cells:
            for f in (100, 1000, 4000, 10000, 55000, 100000):
                if c8 < 3 and f > 10000:
                    continue
                got, f = ofs(c5, c6, c8, f), O.made(rig, f)
                o = t3(c5, c6, f) if c8 == 3 else Vo[c5][0] + Io[c8][0] + (Vo[c5][1] + Io[c8][1]) * f / 1e5
                check(got != 0, 'q03: gc_ofs refused c5 %d c6 %d c8 %d' % (c5, c6, c8))
                k = 3 * (c8 == 3)
                worst[k] = max(worst[k], abs(got - o))
    print('  worst |O - O_true| c8 0..2 %.2e, c8 3 %.2e' % (worst[0], worst[3]))
    check(worst[0] < 4e-5 and worst[3] < 4e-6, 'q03: offset terms differ')
    near = lambda got, want: check(abs(got - want) < 4e-6, 'q03: %r, expected %r' % (got, want))
    near(ofs(2, 3, 3, 1000), (T3[2, 2][0] + T3[2, 4][0]) / 2)       # between two measured c6
    near(ofs(2, 0, 3, 1000), T3[2, 2][0])                           # outside: the nearest
    near(ofs(3, 7, 3, 1000), T3[3, 6][0])
    near(ofs(6, 6, 3, 1000), T3[3, 6][0] + ofs(6, 2, 0, 1000) - ofs(3, 2, 0, 1000))     # another c5: the row of c5 3
    near(ofs(1, 4, 3, 1000), (T3[1, 3][0] + T3[1, 5][0]) / 2)       # c5 1: its own row
    check(ofs(0, 4, 3, 1000) == 0 and ofs(0, 2, 1, 1000) == 0, 'q03: gc_ofs gave a cell with no pairs')
    # a record of 1.02.78 ("OFS2": no row of c5 1): still read, c5 1 by the row of c5 2
    want = ofs(2, 4, 3, 1000) + ofs(1, 2, 1, 1000) - ofs(2, 2, 1, 1000)
    old = m.get(FCAL, 16 + 10 * FN + 488)
    rig.wr(PSRAM, old[16:16 + 10 * FN] + b'OFS2' + t[4:196] + struct.pack('<I', 0x37FE) + t[200:392])
    check(rig.call('fc_store', PSRAM, 10 * FN + 392) == 0, 'q03: OFS2 not stored')
    near(ofs(1, 4, 3, 1000), want)
    near(ofs(2, 4, 3, 1000), T3[2, 4][0])
    rig.wr(PSRAM, old[16:])
    check(rig.call('fc_store', PSRAM, len(old) - 16) == 0 and m.get(FCAL, len(old)) == old, 'q03: OFS3 not back')
    print('q03: PASS')


def q02_usb_write(rig, rec):
    """The same record sent as FCAL_WRITE (h_fcal_write, chunks of 500 B, the header by fc_seal)."""
    m = rig.m
    body = rec[16:]
    crc = zlib.crc32(body)
    rig.call('fc_erase')
    check(m.get(FCAL, 4) == b'\xff' * 4, 'q02: not erased')
    pay, ans = PSRAM + 0x1000, PSRAM + 0x0F00
    off = 0
    while off < len(body):
        ch = body[off:off + 500]
        rig.wr(pay, struct.pack('<HHHI', 0x4F4B, off, len(body), crc) + ch)
        st = rig.call('h_fcal_write', pay, 10 + len(ch), ans)
        check(st == 0, 'q02: status %d at offset %d' % (st, off))
        off += len(ch)
    want = struct.pack('<4I', 0x31544346, len(body), crc, 10) + body
    check(m.get(FCAL, 16 + len(body)) == want, 'q02: the record is not the nodes sent')
    print('q02: PASS')


def lnl(rig, hz, codes, av, ai):
    """eng_cal.c gc_lnl: ln of the curves' part"""
    rig.fl(av, ai)
    rig.call('gc_lnl', hz, codes[0] | codes[1] << 8 | codes[2] << 16)
    return rig.s01()


def hump(y, f):
    """a + b f + c h(f) through 1, 10 and 100 kHz, h = 1 / (1 + (f / 10 kHz - 10 kHz / f)^2)"""
    f = max(f, 1e3)
    h = lambda x: 1 / (1 + (x / 1e4 - 1e4 / x) ** 2)
    line = lambda x: y[0] + (y[2] - y[0]) * (x - 1e3) / 99e3
    return line(f) + (y[1] - line(1e4)) * (h(f) - h(1e3)) / (1 - h(1e3))


def q04_level():
    """as q04_of, for the fits of before 2026-12-27 and for the present ones (GC_LOG)"""
    for kind in (3, 3 | O.LOG):
        q04_of(kind)


def q04_of(kind):
    """gc_lnl: at 100 Hz, 1, 10, 100 kHz the curves of there (100 Hz: 1 kHz's), between them the smooth curve through the three (GC_LOG: a line and a
    hump); a signal
    smaller than was measured: the curve's end; one larger, or a gain without a curve: 0."""
    cal = O.Cal(random.Random(4), kind)
    cal.s[1][0]['cvok'] = 0x7F
    rig = O.DRig(cal.rec())
    at = lambda q, c, v, i: cal.bend(q, c, v, i) or 0j
    n = 0
    for c in ((0, 0, 0), (3, 5, 1), (6, 7, 3), (7, 0, 0)):
        for v, i in ((900.0, 1100.0), (300.5, 2000.0), (1500.0, 260.25), (100.0, 900.0), (900.0, 30.0), (2050.0, 900.0)):
            y = [at(q, c, v, i) for q in (1, 2, 3)]
            for hz in (20, 100, 1000, 3000, 10000, 31600, 85000, 100000):
                f = O.made(rig, hz)
                want = hump(y, f) if kind & O.LOG else complex(*(O.curve([1e3, 1e4, 1e5], p, f) for p in ([k.real for k in y], [k.imag for k in y])))
                got = lnl(rig, hz, c, v, i)
                check(abs(got - want) < 2e-7, 'q04: %d Hz %r %r: %r, expected %r' % (hz, c, (v, i), got, want))
                n += 1
    check(at(1, (3, 5, 1), 900.0, 1100.0) and not at(1, (7, 0, 0), 900.0, 1100.0), 'q04: input')
    print('q04: PASS (kind 0x%x, %d checks)' % (kind, n))


def q05_apply():
    """gc_gain end to end (curves + an FCT1 record with the OFS1 trailer): at 31.6 kHz F = F_1k exp(-T) L_f / L_1k, T by gc_over; offset on: also
    exp(-O); at 1 kHz with the offset on: F_1k exp(-O) only."""
    rig = O.DRig(O.Cal(random.Random(5)).rec())
    m = rig.m
    m.app_pages = m.app_pages | frozenset((FCAL, FCAL + 0x800))
    T = complex(0.012, -0.004)
    body = bytearray()
    for f in HZ:
        t = 0j if f == 1000 else T
        body += struct.pack('<I', f) + struct.pack('<16f', *[0.0] * 16)
        body += b''.join(struct.pack('<2f', -t.real, -t.imag) for _ in range(32))      # T = V - I = -I
        body += struct.pack('<8I', *[0xFFFFFFFF] * 8)
    Vo = [(complex(1e-3 * i, -2e-4 * i), complex(5e-4, 3e-4 * i)) for i in range(8)]
    Io = [(complex(-4e-4 * i, 1e-4), complex(2e-4 * i, -1e-4)) for i in range(4)]
    tr = struct.pack('<I', 0x3153464F)
    for a_, b_ in Vo + Io:
        tr += struct.pack('<4f', a_.real, a_.imag, b_.real, b_.imag)
    tr += struct.pack('<I', 0xFFF)
    body += tr
    rig.wr(PSRAM + 0x1320, bytes(body))
    check(rig.call('fc_store', PSRAM + 0x1320, len(body)) == 0, 'q05: fc_store refused the record')
    codes, av, ai = (3, 5, 1), 900.0, 1100.0

    def F(freq, bias, func=1, z=1 + 0j):
        r, fl, f = O.gain_call(rig, codes, av, ai, 0.0, freq, bias, z, func)
        check(r == 1, 'q05: F not applied at %d Hz' % freq)
        return f, fl
    f1k, fl1k = F(1000, 0)
    check(fl1k & 0x10, 'q05: 1 kHz curve not applied (flags 0x%x)' % fl1k)
    o = lambda f: Vo[3][0] + Vo[3][1] * f / 1e5 + Io[1][0] + Io[1][1] * f / 1e5
    lf, l1, f31 = lnl(rig, 31600, codes, av, ai), lnl(rig, 1000, codes, av, ai), O.made(rig, 31600)
    x = [72e6 / 1040 if f == 69231 else float(f) for f in HZ]
    T = complex(*(O.over(x, [0.0 if f == 1000 else p for f in HZ], f31, q) for p, q in ((T.real, (2, 3, 4)), (T.imag, (0, 1)))))
    worst = 0.0
    for freq, bias, want in ((31600, 0, f1k * cmath.exp(-T + lf - l1)),
                             (31600, 0.5, f1k * cmath.exp(-T + lf - l1 - o(f31))),
                             (1000, 0.5, f1k * cmath.exp(-o(1000)))):
        got, fl = F(freq, bias)
        d = abs(got / want - 1)
        worst = max(worst, d)
        check(d < 3e-6, 'q05: %d Hz bias %g: F %r, expected %r (flags 0x%x)' % (freq, bias, got, want, fl))
    on = f1k * cmath.exp(-o(1000))                  # not for a capacitor (owner 2026-12-22): Func C, or below -45 deg in Func Z
    for func, x, want in ((2, 1 + 0j, f1k), (2, 0.1 - 1j, f1k), (1, 1 + 0j, on), (1, 0.1 - 1j, on), (3, 0.1 + 1j, on), (4, 1 + 0j, on),
                          (4, 0.1 + 1j, on), (4, 1 - 0.9j, on), (4, 0.9 - 1j, f1k), (4, -0.1 - 1j, f1k)):
        got = F(1000, 0.5, func, x)[0]
        check(abs(got / want - 1) < 3e-6, 'q05: Func %d Z %r: F %r, expected %r' % (func, x, got, want))
    check(abs(lf - l1) > 1e-6, 'q05: the level term is 0 (test does not test it)')
    print('q05: PASS (level term %.2e, worst %.1e)' % (abs(lf - l1), worst))


if __name__ == '__main__':
    main()
    main(last=True)
    q04_level()
    q05_apply()
