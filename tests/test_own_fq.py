#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_fq.py - the frequency-terms fit on the meter (firmware/own/fq.s), emulator case q01.
Synthetic resistor points (decoded record form) with known terms V[c5], I[cell], a leak g and own C
per part >= 3 kOhm go through fq_rec node by node (the record pool itself is not used: fit_chunk is
skipped), then fq_cols / fq_step solve and write; the FCT1 record (fcal.s) must give T = V - I of
the truth on every masked cell. dq (meas.s co_lead) is zeroed after fq_cols: the points carry none.

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_fq.py
"""
import cmath
import math
import random
import zlib
import struct
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_ocal as O  # noqa: E402
from test_own_ocal import check, _equ, INC  # noqa: E402

FIT_RAM, PSRAM = _equ('FIT_RAM', INC), _equ('PSRAM_BASE', INC)
FCAL = _equ('FCAL_BASE', INC)
FQ = FIT_RAM + 0x660
SUB, NODE, FI, NR, REF, ST, DQ, VR, G, C = 0x00, 0x04, 0x1C, 0x14, 0x18, 0x38, 0x90, 0x110, 0x250, 0x254
HZ = (20, 50, 100, 1000, 10000, 20000, 30000, 50000, 70000, 100000)
FIS = (5, 6, 0, 2, 3, 7, 8, 9, 10, 4)
REC = PSRAM + 0x3F00
FN = 356
f2u = lambda v: struct.unpack('<I', struct.pack('<f', v))[0]
u2f = lambda u: struct.unpack('<f', struct.pack('<I', u))[0]

# parts: (R, own C pF), cells per part as (c5, c6, c8): overlapping so the cells are linked
PARTS = [(10.0, 0), (100.0, 0), (1e3, 0), (1e4, 0.25), (3.3e4, 0.4), (1e5, 0.3), (4.7e5, 0.2)]
CELLS = [[(0, 0, 0), (1, 0, 0), (0, 1, 0)], [(0, 1, 0), (1, 1, 0), (1, 2, 0)], [(1, 2, 0), (2, 2, 0), (2, 3, 0)],
         [(2, 3, 0), (3, 3, 0), (3, 4, 0)], [(3, 4, 0), (4, 4, 0), (4, 2, 1)], [(4, 2, 1), (5, 2, 1), (5, 3, 1)],
         [(5, 3, 1), (6, 3, 1), (6, 4, 1)]]
G_US = 0.4


def main():
    rnd = random.Random(7)
    rig = O.DRig()
    m = rig.m
    if os.environ.get('FQ_CLIPS'):                       # Kelvin clips as test_own_fit leaves them: dq != 0
        import test_own_fit as F
        rig.wr(_equ('V_CAL_COPY', INC), F.clip_table())
        rig.wr(_equ('V_PROBES', INC), 0)
    m.app_pages = m.app_pages | frozenset((FCAL, FCAL + 0x800))
    rig.wr(FIT_RAM + 0x14, (1 << len(PARTS)) - 1)          # FT_U
    ocs, stg = O.OWN_OCAL, _equ('SPARE_BASE', INC)          # a GAIN record in force: per cell its own 1 kHz gain
    ge = [(1 << 32) - 1, (1 << 32) - 1, 0xFF, 0xFF, 0]
    G5 = [complex(1 + rnd.uniform(-.01, .01), rnd.uniform(-.01, .01)) for _ in range(8)]
    G6 = [complex(1 + rnd.uniform(-.01, .01), rnd.uniform(-.01, .01)) for _ in range(32)]
    e = struct.pack('<IIBBH', *ge) + b''.join(struct.pack('<2f', z.real, z.imag) for z in G6 + G5)
    check(len(e) == 332, 'GAIN entry size')
    m.uc.mem_write(stg, e * 6)
    rig.wr(ocs + 0x28, stg)
    truth = {}
    z1k = {}
    for p, (R, cp) in enumerate(PARTS):                      # a big part's phase at 1 kHz is its own C
        z1k[p] = R * cmath.exp(1j * (rnd.uniform(-2e-3, 2e-3) if R < 3000 else -math.atan(2e-9 * math.pi * R * cp)))
    check(rig.call('fq_start') is not None, 'fq_start')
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
            for (c5, c6, c8) in CELLS[p]:
                cell = 8 * c8 + c6
                for lad in (0, 1):
                    zk = z1k[p]
                    zf = zk * cmath.exp(V[c5] - I[cell] + lq)
                    for fi, z in ((2, zk), (FIS[node], zf)):
                        z = z / (G5[c5] * G6[cell])     # as read: the gain takes it out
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
    print('q01: PASS (%d passes)' % passes)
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
    """The trailer and fcal_ofs against the offset truth (the gauge: only Vo[c5] + Io[c8] counts)."""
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
    vfreq = _equ('V_FREQ', INC)

    def ofs(c5, c6, c8, f):
        rig.wr(vfreq, int(f))
        r = rig.call('fcal_ofs', c5, c8, c6)
        return r and complex(*[u2f(m.uc.reg_read(getattr(A, 'UC_ARM_REG_S%d' % k))) for k in (0, 1)])

    def t3(c5, c6, f):
        a, b = (10000, 100000) if f > 10000 else (1000, 10000)
        i = {1000: 0, 10000: 1}[a]
        w = min(max((f - a) / (b - a), 0), 1)
        return T3[c5, c6][i] * (1 - w) + T3[c5, c6][i + 1] * w
    worst = {0: 0.0, 3: 0.0}
    for cells in OCELLS:
        for c5, c6, c8 in cells:
            for f in (100, 1000, 4000, 10000, 55000, 100000):
                if c8 < 3 and f > 10000:
                    continue
                o = t3(c5, c6, f) if c8 == 3 else Vo[c5][0] + Io[c8][0] + (Vo[c5][1] + Io[c8][1]) * f / 1e5
                got = ofs(c5, c6, c8, f)
                check(got != 0, 'q03: fcal_ofs refused c5 %d c6 %d c8 %d' % (c5, c6, c8))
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
    check(ofs(0, 4, 3, 1000) == 0 and ofs(0, 2, 1, 1000) == 0, 'q03: fcal_ofs gave a cell with no pairs')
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


def q04_level():
    """ocal_lvl / ocal_lvlf (part C) against test_own_ocal's float32 model of the id-6 lookup: ln L = d_I - d_V
    for the cell at the given amplitudes; out of the extent or a c5 without its bit: 0."""
    from unicorn import arm_const as A
    blocks = O.r8_blocks(mv=0x7F)                       # c5 7 has no V entry
    rig = O.DRig(O.record(O.r8_body(blocks), 1))
    rig.load()
    m = rig.m
    md = O.OffsModel(blocks)
    fr = O.fr
    sreg = lambda k: u2f(m.uc.reg_read(getattr(A, 'UC_ARM_REG_S%d' % k)))

    def lvl(fi, cell, av, ai):
        m.uc.reg_write(A.UC_ARM_REG_S0, f2u(av))
        m.uc.reg_write(A.UC_ARM_REG_S1, f2u(ai))
        r = rig.call('ocal_lvl', fi, cell[0] | cell[1] << 8 | cell[2] << 16)
        return r, (sreg(0), sreg(1))
    n = 0
    for fi in range(6):
        for cell in ((0, 0, 0), (3, 5, 1), (6, 7, 3)):
            for av, ai in ((900.0, 1100.0), (300.5, 2000.0), (1500.0, 60.25)):
                av, ai = fr(av), fr(ai)
                dv = md.dlook32(blocks[fi]['ent'][cell[0]][2], av)
                di = md.dlook32(blocks[fi]['ent'][8 + cell[1]][2], ai)
                want = (fr(di[0] - dv[0]), fr(di[1] - dv[1]))
                r, got = lvl(fi, cell, av, ai)
                check(r == 1 and got == want, 'q04: fi %d %r: %r %r, model %r' % (fi, cell, r, got, want))
                n += 1
    check(lvl(2, (7, 0, 0), 900.0, 900.0) == (0, (0.0, 0.0)), 'q04: c5 without its V entry gave a term')
    check(lvl(2, (0, 0, 0), 0.3, 900.0)[0] == 0, 'q04: below the extent gave a term')
    # ocal_lvlf: one of the six = ocal_lvl of its fi; a blend point = A + w (B - A) with own_fcal's w
    cw = 3 | 5 << 8 | 1 << 16
    for f in (100, 1000, 10000, 100000, 31600, 20):
        rig.call('own_fcal', f)
        fa, fb = m.uc.reg_read(A.UC_ARM_REG_R0), m.uc.reg_read(A.UC_ARM_REG_R1)
        w = sreg(0)
        fia, fib = rig.call('ocal_fi_of', 0, fa), rig.call('ocal_fi_of', 0, fb)
        la, lb = lvl(fia, (3, 5, 1), 900.0, 1100.0)[1], lvl(fib, (3, 5, 1), 900.0, 1100.0)[1]
        want = la if w == 0 else (fr(la[0] + fr(w * fr(lb[0] - la[0]))), fr(la[1] + fr(w * fr(lb[1] - la[1]))))
        m.uc.reg_write(A.UC_ARM_REG_S0, f2u(900.0))
        m.uc.reg_write(A.UC_ARM_REG_S1, f2u(1100.0))
        rig.call('ocal_lvlf', f, cw)
        got = (sreg(0), sreg(1))
        check(abs(got[0] - want[0]) < 1e-9 and abs(got[1] - want[1]) < 1e-9,
              'q04: ocal_lvlf %d Hz %r, expected %r (w %g, fi %d / %d)' % (f, got, want, w, fia, fib))
        n += 1
    print('q04: PASS (%d checks)' % n)


def q05_apply():
    """ocal_gain end to end (id-6 curves with bias allowed + an FCT1 record with the OFS1 trailer): at 31.6 kHz
    F = F_1k exp(-T) L_f / L_1k; offset on: also exp(-O); at 1 kHz with the offset on: F_1k exp(-O) only."""
    from unicorn import arm_const as A
    blocks = O.r8_blocks(valid=3)
    rig = O.DRig(O.record(O.r8_body(blocks), 1))
    rig.load()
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
    sreg = lambda k: u2f(m.uc.reg_read(getattr(A, 'UC_ARM_REG_S%d' % k)))
    codes, av, ai = (3, 5, 1), 900.0, 1100.0
    cw = 3 | 5 << 8 | 1 << 16
    fi1k = rig.call('ocal_fi_of', 0, 1000)

    def F(freq, bias):
        g = O.gain_call(rig, fi1k, codes, av, ai, 20.0, 30.0, 1, bias, freq=freq)
        check(g[0] == 1, 'q05: F not applied at %d Hz' % freq)
        return complex(u2f(g[2]), u2f(g[3])), g[1]

    def lnl(fn, *a):
        m.uc.reg_write(A.UC_ARM_REG_S0, f2u(av))
        m.uc.reg_write(A.UC_ARM_REG_S1, f2u(ai))
        rig.call(fn, *a)
        return complex(sreg(0), sreg(1))
    f1k, fl1k = F(1000, 0)
    check(fl1k & 0x10, 'q05: 1 kHz curve not applied (flags 0x%x)' % fl1k)
    o = lambda f: Vo[3][0] + Vo[3][1] * f / 1e5 + Io[1][0] + Io[1][1] * f / 1e5
    lf, l1 = lnl('ocal_lvlf', 31600, cw), lnl('ocal_lvl', fi1k, cw)
    worst = 0.0
    for freq, bias, want in ((31600, 0, f1k * cmath.exp(-T + lf - l1)),
                             (31600, 0x3F000000, f1k * cmath.exp(-T + lf - l1 - o(31600))),
                             (1000, 0x3F000000, f1k * cmath.exp(-o(1000)))):
        got, fl = F(freq, bias)
        d = abs(got / want - 1)
        worst = max(worst, d)
        check(d < 3e-6, 'q05: %d Hz bias 0x%x: F %r, expected %r (flags 0x%x)' % (freq, bias, got, want, fl))
    def Z(func, x=0j):                              # the quotient ocal_gain gets in s5 / s6
        rig.wr(0x20001148, func)
        call = rig.call

        def with_z(fn, *b):
            m.uc.reg_write(A.UC_ARM_REG_S5, f2u(x.real))
            m.uc.reg_write(A.UC_ARM_REG_S6, f2u(x.imag))
            return call(fn, *b)
        rig.call = with_z
        try:
            return F(1000, 0x3F000000)[0]
        finally:
            rig.call = call
            rig.wr(0x20001148, 0)
    on = f1k * cmath.exp(-o(1000))                  # not for a capacitor (owner 2026-12-22): Func C, or below -45 deg in Func Z
    for func, x, want in ((2, 1 + 0j, f1k), (2, 0.1 - 1j, f1k), (1, 1 + 0j, on), (1, 0.1 - 1j, on), (3, 0.1 + 1j, on), (4, 1 + 0j, on),
                          (4, 0.1 + 1j, on), (4, 1 - 0.9j, on), (4, 0.9 - 1j, f1k), (4, -0.1 - 1j, f1k)):
        got = Z(func, x)
        check(abs(got / want - 1) < 3e-6, 'q05: Func %d Z %r: F %r, expected %r' % (func, x, got, want))
    check(abs(lf - l1) > 1e-6, 'q05: the level term is 0 (test does not test it)')
    print('q05: PASS (level term %.2e, worst %.1e)' % (abs(lf - l1), worst))


if __name__ == '__main__':
    main()
    q04_level()
    q05_apply()
