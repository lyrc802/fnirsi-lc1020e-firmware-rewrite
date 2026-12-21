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
    truth = {}
    z1k = {}
    for p, (R, _) in enumerate(PARTS):
        z1k[p] = R * cmath.exp(1j * rnd.uniform(-2e-3, 2e-3))
    check(rig.call('fq_start') is not None, 'fq_start')
    passes = 0
    while rig.rd(FQ + SUB) != 0 and passes < 400:
        passes += 1
        sub = rig.rd(FQ + SUB)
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
            lq = -cmath.log(1 + R * (G_US * 1e-6 * k + 1j * wf * cp)) + cmath.log(1 + 1j * w1 * R * cp)
            for (c5, c6, c8) in CELLS[p]:
                cell = 8 * c8 + c6
                for lad in (0, 1):
                    zk = z1k[p] * (1 + 1e-3 * lad)
                    zf = zk * cmath.exp(V[c5] - I[cell] + lq)
                    for fi, z in ((2, zk), (FIS[node], zf)):
                        w0 = c5 | cell << 3 | p << 8 | fi << 16 | lad << 24
                        rig.wr(REC, struct.pack('<4I', w0, 0, f2u(z.real), f2u(z.imag)))
                        rig.call('fq_rec', REC)
        rig.call('fq_cols')
        if rig.rd(FQ + SUB) == 2:
            dq = [u2f(rig.rd(FQ + DQ + 4 * i)) for i in range(2 * len(PARTS))]
            print('  node %6d Hz: %d rows, ref c5 %d, firmware dq (re, im) %s' % (
                f, rig.rd(FQ + NR), rig.rd(FQ + REF), ' '.join('%.1e' % v for v in dq[:6])))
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
    q02_usb_write(rig, m.get(FCAL, 16 + 10 * FN))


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
    check(m.get(FCAL, 16 + len(body)) == rec, 'q02: the record differs from the one fq wrote')
    print('q02: PASS')


if __name__ == '__main__':
    main()
