#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_amp.py - the amplitude sweep engine of our build (firmware/own/amp.s, idea 2 step 4),
emulator tests a01..a23. The engine's functions are called directly (DRig of test_own_ocal); a small
model stands in for the measurement: at every pass one acquisition closes a window in OCAL_RAW from
the locked cell (else the frequency's auto cell) and the test amplitude, then amp_step runs once.
fn_08009f10, fn_0800da6c and meas_restart_dac are stubbed (counted). The sequence of points and the
records in the pool (recs.s) are compared with a Python model of the plan (amp.s, file header).

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_amp.py [case prefixes]
"""
import math
import os
import random
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from unicorn import UC_HOOK_CODE  # noqa: E402
from unicorn.arm_const import UC_ARM_REG_PC, UC_ARM_REG_LR, UC_ARM_REG_R0, UC_ARM_REG_R1  # noqa: E402
import test_own_ocal as O  # noqa: E402
from test_own_ocal import check, f2u, _equ, INC  # noqa: E402

CASES = []


def case(fn):
    CASES.append(fn)
    return fn


AMP_BASE, AMP_END = _equ('AMP_BASE', INC), _equ('AMP_END', INC)
AMP_PAGES_SET = frozenset(range(AMP_BASE, AMP_END, 0x800)) | frozenset(range(_equ('SPARE_BASE', INC), _equ('SPARE_END', INC), 0x800))
OWN_AMP = O.OWN_OCAL + 0x380
OWN_MAN = O.OWN_RAM + _equ('O_MAN', INC)
AMP_GATE = O.OWN_SAVE + 0x20
V_SPEED = 0x20001150
V_TICK = 0x20000480
LOCK = O.OWN_OCAL + 0x48
DAMP = O.OWN_OCAL + 0x10
RAW = O.OWN_OCAL + 0xA0
LOCK_ON = 0x01000000
RND = random.Random(16)
RFL = O.OWN_OCAL + _equ('OCS_RFL', INC)
AM = dict(CELLS=0x238, ACELL=0xCC, ACL=0xE8, KEY=0x00, ST=0x04, WHY=0x08, PART=0x0C, NPART=0x10, FSTEP=0x1C, NC=0x20,
          K=0x28, PH=0x2C, DRV=0x40, KEPT=0x78, FL=0x7C, REC=0x98, COV6=0xD8, COV5=0xDC, LINK=0xE0, FIN=0xE4,
          KNOWN=0x1CC, KOPT=0x1E4, REF=0x108, OP=0x100, CI=0x24, RES=0x1F8, PB=0x1F4)
AW_DIFF = 18
AW_DONE, AW_STOP, AW_LEFT, AW_STALL, AW_LOST, AW_NOAUTO, AW_NOPART, AW_FLASH, AW_FULL = range(1, 10)
AR_OK, AR_BUSY, AR_NOTNOW, AR_NONEW, AR_FULL = range(5)
AS_SETTLE, AS_AUTO, AS_POINT = 1, 2, 3

LADDER = tuple(round(0.05 * 2 ** (m / 3.0), 6) for m in range(14)) + (1.1,)
LBITS = (0x3D4CCCCD, 0x3D81040C, 0x3DA28CBD, 0x3DCCCCCD, 0x3E01040C, 0x3E228CBD, 0x3E4CCCCD, 0x3E81040C,
         0x3EA28CBD, 0x3ECCCCCD, 0x3F01040C, 0x3F228CBD, 0x3F4CCCCD, 0x3F810414, 0x3F8CCCCD)
FSTEPS = (1000, 10000, 100000, 100)
FOFS = 10                   # the first step of the offset pass (amp.s FSTEP_OFS)
FI = {1000: 2, 10000: 3, 100000: 4, 100: 0}
AUTO = {1000: (3, 3, 1), 10000: (3, 4, 1), 100000: (2, 3, 2), 100: (3, 3, 0)}
FSCALE = {1000: 1.0, 10000: 0.9, 100000: 0.7, 100: 1.0}
DT = 200                    # ms per pass (one acquisition each)
ORIG = dict(freq=10000, level=f2u(0.5), bias=f2u(0.1), speed=2, range=3, man=0)


def f32(x):
    return struct.unpack('<f', struct.pack('<f', x))[0]


def u2f(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


def cw(c):
    return c[0] | c[1] << 8 | c[2] << 16


def amps(cell, drive, freq):
    """The model's window means A_V, A_I (f32 counts) of a cell at a drive."""
    c5, c6, c8 = cell
    s = FSCALE[freq]
    return (f32(drive * 3000 * 1.6 ** (c5 - 3) * s),
            f32(drive * 2500 * 1.6 ** (c6 - 3) * 2.0 ** (c8 - 1) * s))


def status(av, ai):
    m = max(av, ai)
    return 'ovl' if m > 3500 else 'clip' if m > 2047.5 else 'ok'


def zof(freq):
    fi = FI[freq]
    return f32(1000.0 + fi), f32(-0.5 * fi)


def cells_around(c5, c6, c8):
    """amp.s amp_cells, steps 0..2: the auto cell, then its neighbours (amp_d5 / d6 / d8)."""
    out = [(c5, c6, c8)]
    for d5, d6 in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        if 0 <= c5 + d5 <= 7 and 0 <= c6 + d6 <= 7:
            out.append((c5 + d5, c6 + d6, c8))
    for d8, n in ((-1, 5), (1, 4)):
        for k in range(n):
            if 0 <= c8 + d8 <= 3 and 0 <= c6 - d8 * k <= 7 and not (k == 4 and c8 == 3):
                out.append((c5, c6 - d8 * k, c8 + d8))
    if c5 == 2 and c6 >= 1:             # fix A (2026-12-20): c5 0, the V gain of 0.6 V
        out.append((0, c6 - 1, c8))
    return out


def plan(part=0, freqs=FSTEPS[:3]):
    """Steps 0..2 (a ladder of drives in every cell): [(cell word, ladder bits)] in order, the records kept [w0, w1, re, im].
    A drive above 1900 counts is lowered to land on 1800 (amp_full): one more point, the last one going up."""
    seq, recs = [], []

    def pt(f, cell, k, ph):
        drive = u2f(LBITS[k])
        seq.append((cw(cell), f2u(drive)))
        av, ai = amps(cell, drive, f)
        s = status(av, ai)
        if s == 'ok' and max(av, ai) > 1900:
            if ph == 0:
                return 'clip', av, ai
            s = 'low'
            drive = f32(drive * f32(f32(1800) / max(av, ai)))
            seq.append((cw(cell), f2u(drive)))
            av, ai = amps(cell, drive, f)
        if s in ('ok', 'low') and av >= 200 and ai >= 200:
            zr, zi = zof(f)
            w0 = cell[0] | cell[1] << 3 | cell[2] << 6 | part << 8 | FI[f] << 16 | (k | ph << 4) << 24
            recs.append((w0, round(av * 2) << 3 | round(ai * 2) << 19, zr, zi))
        return s, av, ai
    for f in freqs:
        for cell in cells_around(*AUTO[f]):
            s, av, ai = pt(f, cell, 6, 0)
            if s == 'ok':
                m = min(av, ai)
                low = next((k for k in range(15) if k != 6 and f32(m * u2f(LBITS[k])) >= f32(40.8)), None)
                if low is None:
                    continue
                prb, top, k = 1, 6, low
            else:
                prb, low, top, k = 0, 0, -1, 0
            while True:
                s, av, ai = pt(f, cell, k, 1)
                if s in ('ovl', 'clip'):
                    break
                top = k
                if s == 'low':
                    break
                k += 1
                if k == 6 and prb:
                    top, k = 6, 7
                if k >= 15:
                    break
            k = top - 3
            while k >= low:
                pt(f, cell, k, 2)
                k -= 3
    return seq, recs


class Sim:
    """The rig, the measurement model and the stubs."""

    def __init__(self):
        O.OwnMeter.app_top = _equ('SPARE_BASE', INC)        # the pool's spare pages: real flash operations
        self.r = r = O.DRig()
        r.m.app_pages = r.m.app_pages | AMP_PAGES_SET
        self.calls = dict(restart=0, labels=0, dac=0)
        self.gos = []
        self.tick = 1000
        self.win = 0
        self.n = 0
        self.key = None
        self.tarm = True        # acquisitions running
        self.valid = True       # windows with readings
        self.drift = 0.0        # |Z| drift per window (relative)
        self.bad = None         # f(freq, cell, drive) -> 'lost' (no window closes), 'burst' (the same, overload noted), 'ovl' or None
        self.auto_1v = None     # the auto cell at 1.0 / 1.1 V (None: as at 0.2 V)
        self.zmul = 1.0         # |Z| of the part, x 1000 Ohm
        self.noise = None       # f(drive) -> relative noise of a window (sigma)
        self.settled = []       # (V_LEVEL) of every window in the settle check
        self.refs = []          # per amp_go: 1 a reference reading
        self.steps = []         # per amp_go: the frequency step
        self.k = 0
        uc = r.m.uc

        def stub(name, what):
            def hit(uc_, a, size, user):
                self.calls[what] += 1
                if what == 'dac':
                    self.key = None         # the window starts again
                uc_.reg_write(UC_ARM_REG_PC, uc_.reg_read(UC_ARM_REG_LR) | 1)
            a = r.s[name] & ~1
            uc.hook_add(UC_HOOK_CODE, hit, begin=a, end=a)
        stub('fn_08009f10', 'restart')
        stub('fn_0800da6c', 'labels')
        stub('meas_restart_dac', 'dac')

        def go(uc_, a, size, user):
            self.gos.append((uc_.reg_read(UC_ARM_REG_R0), uc_.reg_read(UC_ARM_REG_R1)))
            self.refs.append(r.rd(OWN_AMP + AM['REF']))
            self.steps.append(r.rd(OWN_AMP + AM['FSTEP']))
        a = r.s['amp_go'] & ~1
        uc.hook_add(UC_HOOK_CODE, go, begin=a, end=a)
        w = r.wr
        w(O.V_SCREEN, 1)
        w(V_TICK, self.tick)
        w(O.V_FREQ, ORIG['freq'])
        w(O.V_LEVEL, ORIG['level'])
        w(O.V_BIAS, ORIG['bias'])
        w(V_SPEED, ORIG['speed'])
        w(O.V_RANGE, ORIG['range'])
        w(OWN_MAN, ORIG['man'])

    def am(self, name):
        return self.r.rd(OWN_AMP + AM[name])

    def acquire(self):
        """One acquisition: the window of the state the engine set, published in OCAL_RAW."""
        r = self.r
        self.tick += DT
        r.wr(V_TICK, self.tick)
        if not self.tarm:
            return
        r.wr(O.OWN_MEAS + O.MO['TARM'], self.tick)
        freq = r.rd(O.V_FREQ)
        lock, damp = r.rd(LOCK), r.rd(DAMP)
        cell = (lock & 0xFF, lock >> 8 & 0xFF, lock >> 16 & 0xFF) if lock & LOCK_ON else AUTO.get(freq, (3, 3, 1))
        if not lock & LOCK_ON and self.auto_1v and u2f(r.rd(O.V_LEVEL)) > 0.9:
            cell = self.auto_1v
        drive = u2f(damp) if damp else u2f(r.rd(O.V_LEVEL))
        bad = self.bad(freq, cell, drive) if self.bad and lock & LOCK_ON else None
        if bad == 'burst':                  # overload in bursts: noted (OCS_RFL bit 1), no window closes
            r.wr(RFL, r.rd(RFL) | 2)
        if bad in ('lost', 'burst'):
            self.key = None                 # the engine restarted its window at the change
            return
        r.wr(RFL, 0)
        key = (cell, damp, freq)
        self.n = 300 if key != self.key else min(self.n + 300, 60000)
        self.key = key
        self.win += 1
        av, ai = amps(cell, drive, FSTEPS[0] if freq not in FSCALE else freq)
        s = bad or status(av, ai)
        zr, zi = zof(freq if freq in FI else 1000)
        zr, zi = f32(zr * self.zmul), f32(zi * self.zmul)
        zr = f32(zr * (1 + self.drift * self.win))
        if self.noise:
            zr = f32(zr * (1 + RND.gauss(0, self.noise(drive))))
        if self.am('ST') == AS_SETTLE:
            self.settled.append(u2f(r.rd(O.V_LEVEL)))
        n, fl, mx = self.n, 0, int(2048 + 0.9 * max(av, ai))
        if s == 'ovl':
            n, fl, mx = 0, 3, 4095
        elif s == 'clip':
            fl, mx = 1, 4095
        if not self.valid:
            n = 0
        raw = bytearray(64)
        struct.pack_into('<IBBBB', raw, 0, self.win, cell[0], cell[1], cell[2], 1 if lock & LOCK_ON else 0)
        struct.pack_into('<I', raw, 8, freq)
        struct.pack_into('<H', raw, 20, n)
        raw[23] = fl
        struct.pack_into('<ffff', raw, 24, zr, zi, av, ai)
        struct.pack_into('<HHHHHH', raw, 48, mx, 4096 - mx, 2048, mx, 4096 - mx, 2048)
        struct.pack_into('<I', raw, 60, damp)
        r.wr(RAW, bytes(raw))
        r.wr(O.V_Z, f2u(zr))                # the |Z| shown (step 6 reads it at the auto cell)

    def step(self):
        self.acquire()
        self.r.call('amp_step')
        check(self.r.rd(AMP_GATE) == 0, 'gate left open after amp_step')

    def run(self, until=lambda s: s.am('ST') == 0, limit=40000):
        for _ in range(limit):
            if until(self):
                return
            self.step()
        raise AssertionError('no end within %d passes (state %d)' % (limit, self.am('ST')))

    def start(self, new):
        return self.r.call('amp_start', new)

    def settings_back(self):
        r = self.r
        got = dict(freq=r.rd(O.V_FREQ), level=r.rd(O.V_LEVEL), bias=r.rd(O.V_BIAS), speed=r.rd(V_SPEED),
                   range=r.rd(O.V_RANGE), man=r.rd(OWN_MAN))
        check(got == ORIG, 'settings not back: %r' % got)
        check(r.rd(LOCK) == 0 and r.rd(DAMP) == 0, 'lock / test amplitude not released')
        check(self.am('REC') == 0, 'settings still recorded')


def full_run(sim, new=1, part=0):
    check(sim.start(new) == AR_OK, 'amp_start')
    check(sim.r.rd(O.V_FREQ) == 1000 and sim.r.rd(O.V_LEVEL) == f2u(0.2) and sim.r.rd(O.V_RANGE) == 0
          and sim.r.rd(V_SPEED) == 1 and sim.r.rd(OWN_MAN) == 1 and sim.r.rd(O.V_BIAS) == 0,
          'sweep settings not set')
    sim.run()
    check(sim.am('WHY') == AW_DONE, 'end reason %d' % sim.am('WHY'))
    return plan(part)


def fac_rec(part):
    """Step 6: the readings shown at the auto cell of 10 kHz, 100 kHz, 100 Hz (no GAIN)."""
    return (part << 8 | 0xFF << 16 | 0xF1 << 24, f2u(zof(10000)[0]), f2u(zof(100000)[0]), f2u(zof(100)[0]))


def pool(sim, fn):
    """The copies in the pool read record by record with recs.s fn."""
    out, c = [], sim.r.call('pool_first')
    while c:
        a = sim.r.call(fn, c)
        c = sim.r.m.uc.reg_read(UC_ARM_REG_R1)
        out.append(struct.unpack('<4I', sim.r.rd(a, 16)))
    return out


def is_ref(w):
    return w[0] >> 24 < 0xF0 and w[0] >> 16 & 0xFF == 15


def check_part(sim, part, known=0, flags=0x80):
    """The records of one resistor in the pool: the ladder steps as planned, the one-point steps, the offset pass, the end."""
    got = [w for w in pool(sim, 'pool_read') if w[0] >> 8 & 0xFF == part]
    check(is_ref(got[0]), 'part %d: the first record is no reference' % part)
    check(got[-2] == fac_rec(part), 'factory record %r' % (got[-2],))
    kept = len(got) - 2
    check(got[-1] == (flags << 16 | part << 8 | 0xF0 << 24, kept, f2u(zof(1000)[0]), known), 'end record %r, %d kept' % (got[-1], kept))
    pts = [w for w in got[:-2] if not is_ref(w)]
    want = plan(part)[1]
    check(len(want) > 100 and len(pts) > len(want), '%d points, %d planned in the ladder steps' % (len(pts), len(want)))
    for i, (g, e) in enumerate(zip(pts, want)):
        check(g[:2] == e[:2], 'record %d: %08X %08X, expected %08X %08X' % ((i,) + g[:2] + e[:2]))
        check(all(abs(u2f(a) - b) <= 1e-6 * abs(e[2]) for a, b in zip(g[2:], e[2:])), 'record %d: Z %g %g, expected %g %g' % (
            (i, u2f(g[2]), u2f(g[3])) + e[2:]))
    fis = {w[0] >> 16 & 0xFF for w in pts[len(want):]}
    check(fis == set(range(15)) - {1}, 'frequency indices after the ladder steps %r' % sorted(fis))
    return pts, want


@case
def a01_full_sweep():
    """One resistor: settle, the 15 steps; the ladder steps (0..2) in the planned order and stored as planned, one point per
    entry at the other frequencies, the offset pass on / off / on, reference readings between the cells and at the end."""
    sim = Sim()
    seq = full_run(sim)[0]
    gos = [(g, n) for g, n, ref in zip(sim.gos, sim.steps, sim.refs) if not ref]
    got = [g for g, n in gos if n < 3]
    check(got == seq, 'point order differs: first difference at %d of %d / %d' % (
        next((i for i, (a, b) in enumerate(zip(got, seq)) if a != b), min(len(got), len(seq))), len(got), len(seq)))
    pts, want = check_part(sim, 0)
    # steps 3..9: the auto cell at 0.2, 0.1, 0.635, 1.008, 1.1, 0.05 V, then the cells of step 0
    for step in range(3, 10):
        cells = [g[0] for g, n in gos if n == step]
        check(set(cw(c) for c in cells_around(*AUTO[1000])) <= set(cells), 'step %d: a cell of step 0 missing' % step)
    for step in range(10, 14):
        cells = [g for g, n in gos if n == step]
        check(len(cells) == 9 and cells[:3] == cells[3:6] == cells[6:] and [g[1] for g in cells[:3]] == [LBITS[k] for k in (6, 3, 8)],
              'offset step %d: %r' % (step, cells))
    check(sim.refs[0] == 1 and sim.refs[-1] == 1 and sim.steps[-1] == 14, 'the references')
    check(sim.am('NPART') == 0 and sim.am('FIN') == 1, 'counts')
    sim.settings_back()
    check(sim.calls['labels'] == 1, 'labels redrawn %d times' % sim.calls['labels'])
    pages = {O._equ('AMP_BASE', INC) + 0x800 * i for i in range(8)}
    lo, hi = O._equ('SPARE_BASE', INC), O._equ('SPARE_END', INC)
    check(all(o[1] & ~0x7FF in pages or lo <= o[1] < hi for o in sim.r.ops()), 'flash operation outside the record pool')
    cnt = {}
    for w in pts:
        if w[0] >> 16 & 0xFF == 2:
            k = (w[0] >> 6 & 3) * 8 + (w[0] >> 3 & 7)
            cnt[k] = cnt.get(k, 0) + 1
    exp = sum(1 << k for k, c in cnt.items() if c >= 3)
    check(sim.am('COV6') == exp, 'COV6 %08X, expected %08X' % (sim.am('COV6'), exp))
    O.NOTES.append('a01: %d points, %d kept, %d s' % (len(gos), len(pts), (sim.tick - 1000) // 1000))
    return sim


@case
def a02_next_resistor():
    """The next resistor goes to its own copy: the records of the first stay as they were, also after a restart."""
    sim = a01_full_sweep()
    first = pool(sim, 'pool_read')
    off_on(sim)
    sim.r.wr(OWN_AMP + AM['NPART'], 1)
    full_run(sim, new=0, part=1)
    check(sim.am('PART') == 1, 'part number')
    check([w for w in pool(sim, 'pool_read') if w[0] >> 8 & 0xFF == 0] == first, 'part 0 changed')
    check_part(sim, 1)
    check(sim.am('FIN') == 3, 'FIN %d' % sim.am('FIN'))
    return True


@case
def a03_start_refused():
    """amp_start refuses: off screen 1, a USB lock, while running (busy), next without a header."""
    sim = Sim()
    check(sim.start(0) == AR_NONEW, 'next on an erased area')
    sim.r.wr(O.V_SCREEN, 2)
    check(sim.start(1) == AR_NOTNOW, 'screen 2')
    sim.r.wr(O.V_SCREEN, 1)
    sim.r.wr(LOCK, LOCK_ON | 0x010303)
    check(sim.start(1) == AR_NOTNOW, 'USB lock held')
    sim.r.wr(LOCK, 0)
    sim.r.wr(O.V_CAL_RUN, 1)
    check(sim.start(1) == AR_NOTNOW, 'calibration running')
    sim.r.wr(O.V_CAL_RUN, 0)
    check(sim.start(1) == AR_OK, 'start')
    check(sim.start(1) == AR_BUSY, 'second start')
    check(sim.r.call('ocal_busy') != 0, 'ocal_busy while the sweep runs')
    check(sim.r.call('ocal_lock_ok') != 0, 'ocal_lock_ok while the sweep runs')
    return True


def until_point(sim, k=None):
    sim.run(until=lambda s: s.am('ST') == AS_POINT and (k is None or s.am('K') == k))


@case
def a04_stop_key():
    """A key (ocal_unlock) in the middle of a point: stopped at the next pass, everything back."""
    sim = Sim()
    check(sim.start(1) == AR_OK, 'start')
    until_point(sim, k=8)
    check(sim.r.rd(LOCK) & LOCK_ON and sim.r.rd(DAMP) == LBITS[8], 'point not locked')
    sim.r.call('ocal_unlock')
    nrest = sim.calls['restart']
    sim.step()
    check(sim.am('ST') == 0 and sim.am('WHY') == AW_STOP, 'not stopped: %d %d' % (sim.am('ST'), sim.am('WHY')))
    sim.settings_back()
    check(sim.calls['restart'] == nrest + 1, 'no measurement restart with the settings back')
    return True


@case
def a05_stall():
    """No acquisition for 1.5 s: AW_STALL."""
    sim = Sim()
    sim.start(1)
    until_point(sim)
    sim.tarm = False
    for _ in range(7):
        sim.step()
    check(sim.am('ST') != 0, 'stalled too early')
    sim.step()
    sim.step()
    check(sim.am('ST') == 0 and sim.am('WHY') == AW_STALL, 'no stall end')
    sim.settings_back()
    return True


@case
def a06_left():
    """Screen 2: AW_LEFT; the power-off path: AW_LEFT, the words back without a restart."""
    sim = Sim()
    sim.start(1)
    until_point(sim)
    sim.r.wr(O.V_SCREEN, 2)
    sim.step()
    check(sim.am('WHY') == AW_LEFT and sim.am('ST') == 0, 'screen 2')
    sim.settings_back()
    sim.r.wr(O.V_SCREEN, 1)
    check(sim.start(0) == AR_OK, 'next start')
    until_point(sim)
    sim.r.wr(O.CT_FLAGS, O.CF_OFF)
    nrest, nlab = sim.calls['restart'], sim.calls['labels']
    sim.step()
    check(sim.am('WHY') == AW_LEFT, 'power-off path')
    sim.settings_back()
    check(sim.calls['restart'] == nrest and sim.calls['labels'] == nlab, 'restart while powered off')
    return True


@case
def a07_not_settled():
    """|Z| drifting: the sweep starts after 5 min, flag bit 0 in the end record."""
    sim = Sim()
    sim.drift = 2e-6
    sim.start(1)
    sim.run(until=lambda s: s.am('ST') != AS_SETTLE)
    t = (sim.tick - 1000) / 1000
    check(299 <= t <= 302, 'started after %.1f s' % t)
    check(sim.am('FL') == 1, 'flag')
    sim.drift = 0.0
    sim.run()
    check(sim.am('WHY') == AW_DONE, 'end %d' % sim.am('WHY'))
    end = pool(sim, 'pool_read')[-1]
    check(end[0] == (0x81 << 16 | 0xF0 << 24), 'end record flags %08X' % end[0])
    return True


@case
def a08_no_reading():
    """No usable window in 5 min: AW_NOPART, no record."""
    sim = Sim()
    sim.valid = False
    sim.start(1)
    sim.run()
    check(sim.am('WHY') == AW_NOPART, 'end %d' % sim.am('WHY'))
    check(pool(sim, 'pool_read') == [] and sim.am('FIN') == 0, 'a record written')
    sim.settings_back()
    return True


@case
def a09_stage_fix():
    """A save during the sweep stages the recorded settings; idle: the staged block untouched."""
    sim = Sim()
    st = O.OWN_STAGE
    off = dict(freq=O.V_FREQ, level=O.V_LEVEL, bias=O.V_BIAS, speed=V_SPEED, range=O.V_RANGE)
    for k, a in off.items():
        sim.r.wr(st + a - O.V_BLOCK, 0x5A5A5A5A)
    sim.r.call('amp_stage_fix')
    check(all(sim.r.rd(st + a - O.V_BLOCK) == 0x5A5A5A5A for a in off.values()), 'idle changed the stage')
    sim.start(1)
    sim.r.call('amp_stage_fix')
    got = {k: sim.r.rd(st + a - O.V_BLOCK) for k, a in off.items()}
    check(got == {k: ORIG[k] for k in off}, 'staged %r' % got)
    return True


@case
def a10_full_pool():
    """Resistors one after another until the record pool (26 pages) has no room for a whole one: AR_FULL, and every finished
    one is still there. The settings stay the user's."""
    sim = Sim()
    n = 0
    while True:
        sim.r.wr(OWN_AMP + AM['NPART'], n)
        ret = sim.start(0 if n else 1)
        if ret != AR_OK:
            break
        sim.run()
        check(sim.am('WHY') == AW_DONE, 'resistor %d: end %d' % (n, sim.am('WHY')))
        n += 1
        check(n < 15, 'never full')
    check(ret == AR_FULL and n >= 6, '%d resistors, then %d' % (n, ret))
    check(sim.am('FIN') == (1 << n) - 1, 'FIN %X after %d resistors' % (sim.am('FIN'), n))
    for part in range(n):
        check_part(sim, part)
    sim.settings_back()
    O.NOTES.append('a10: %d resistors fit' % n)
    return True


@case
def a11_known_value():
    """A resistor with a known value (ampui.s): the settings set while waiting (amp_record, recorded once), AM_KNOWN 4990 ohm,
    AM_KOPT a link part (16) with tolerance code 2 (0.05 %): both in the end record; the settings back."""
    sim = Sim()
    sim.r.call('amp_record')
    check(sim.r.rd(O.V_FREQ) == 1000 and sim.am('REC') == 1, 'amp_record: settings not set')
    sim.r.call('amp_record')                # again: the recorded ones stay the user's
    sim.r.wr(OWN_AMP + AM['KNOWN'], f2u(4990.0))
    sim.r.wr(OWN_AMP + AM['KOPT'], 16 | 2)
    full_run(sim)
    check_part(sim, 0, known=f2u(4990.0), flags=0x80 | 2 << 4 | 4)
    check(sim.am('KNOWN') == 0 and sim.am('KOPT') == 0, 'known value / options not cleared')
    sim.settings_back()
    return True


@case
def a12_redo():
    """A resistor measured again: its old records count until the new ones are complete, then only the new ones."""
    sim = Sim()
    full_run(sim)
    first = pool(sim, 'pool_read')
    sim.zmul = 1.01
    sim.r.wr(OWN_AMP + AM['NPART'], 0)
    check(sim.start(0) == AR_OK, 'redo not started')
    sim.run(until=lambda s: s.am('FSTEP') == 5)
    check(pool(sim, 'pool_read') == first, 'the old records changed before the new ones are complete')
    sim.run()
    check(sim.am('WHY') == AW_DONE and sim.am('FIN') == 1, 'end %d, FIN %d' % (sim.am('WHY'), sim.am('FIN')))
    got = pool(sim, 'pool_read')
    check(len(got) == len(first) and sum(w[0] >> 24 == 0xF0 for w in got) == 1, '%d records, first run %d' % (len(got), len(first)))
    check(got[-1][2] == f2u(f32(zof(1000)[0] * 1.01)), 'the old copy still counts')
    return True


@case
def a13_cells_grid():
    """Fix A (2026-12-20): amp_cells for every auto cell (c5 0..7, c6 0..7, c8 0..3) gives
    cells_around's list in its order: c5 0 with c6 - 1 only after an auto c5 of 2."""
    sim = Sim()
    r = sim.r
    most = 0
    r.wr(OWN_AMP + AM['FSTEP'], 0)
    for i in range(1, 6):                   # no auto cell found at the other levels
        r.wr(OWN_AMP + AM['ACL'] + 4 * i, 0xFFFFFFFF)
    for c8 in range(4):
        for c6 in range(8):
            for c5 in range(8):
                r.wr(OWN_AMP + AM['ACL'], cw((c5, c6, c8)))
                r.call('amp_cells')
                n = sim.am('NC')
                got = [r.rd(OWN_AMP + AM['CELLS'] + 4 * i) for i in range(n)]
                want = [cw(c) for c in cells_around(c5, c6, c8)]
                check([g & 0xFFFFFF for g in got] == want and all(g >> 24 == 0x66 for g in got), 'auto %r: %r, expected %r' % (
                    (c5, c6, c8), ['%08X' % g for g in got], ['%06X' % w for w in want]))
                most = max(most, n)
    check(most == 15, 'most cells %d (expected 15)' % most)
    return True


@case
def a14_lost_is_an_overload():
    """1.02.75 (2.2 M at 30 kHz, 2026-12-22): a point whose window never closes goes on as an overloaded one (one
    drive lower, the next entry): the same points and records as a run where the same states overload, for an
    overload in bursts (found after T_BURST, a whole frequency of them) and for points lost without a sign of
    one (12 s each, fewer than LOST_MAX in a row); a lost reference reading is read again."""
    cells = {}

    def run(kind, bad):
        cells.clear()
        sim = Sim()
        hits, ref = [], []

        def f(freq, cell, drive):
            if sim.refs and sim.refs[-1]:
                if kind != 'ovl' and not ref:      # the first reference reading: lost once
                    ref.append(len(sim.refs))
                return 'lost' if ref and ref[0] == len(sim.refs) else None
            for bf, bd in bad:
                if freq == bf and drive > bd and (bf != 70000 or cells.setdefault(bf, cell) == cell):
                    hits.append(len(sim.gos))
                    return kind
        sim.bad = f
        check(sim.start(1) == AR_OK, 'amp_start')
        sim.run(limit=80000)
        check(sim.am('WHY') == AW_DONE, '%s: end reason %d after %d points (step %d)' % (
            kind, sim.am('WHY'), len(sim.gos), sim.am('FSTEP')))
        check(kind == 'ovl' or ref, 'no reference reading')
        gos = [g for g, x in zip(sim.gos, sim.refs) if not x]
        gos = [g for i, g in enumerate(gos) if not i or g != gos[i - 1]]    # the offset pass tries a point again for 30 s
        return gos, sim.am('KEPT') - sum(sim.refs) + len(ref), len(set(hits))
    # (frequency, from this drive up); 70 kHz: one cell only
    for kind, bad, least in (('burst', ((30000, 0.0), (10000, 0.35), (100000, 0.19), (70000, 0.0)), 20),
                             ('lost', ((10000, 0.35), (100000, 0.19), (70000, 0.9)), 10)):
        ovl, got = run('ovl', bad), run(kind, bad)
        check(ovl[2] >= least, 'only %d points overloaded' % ovl[2])
        check(ovl[:2] == got[:2], 'overloaded: %d points, %d kept, %d bad; %s: %d, %d, %d' % (
            len(ovl[0]), ovl[1], ovl[2], kind, len(got[0]), got[1], got[2]))
        O.NOTES.append('a14: %d points, %d kept, %d of them %s' % (len(got[0]), got[1], got[2], kind))


@case
def a15_all_lost_ends():
    """No window at all any more: LOST_MAX (5) points of 12 s, then AW_LOST, the settings back."""
    sim = Sim()
    check(sim.start(1) == AR_OK, 'amp_start')
    sim.run(until=lambda s: s.am('FSTEP') == 1 and s.am('ST') == AS_POINT and s.am('REF') == 0)
    n, t = len(sim.gos), sim.tick
    sim.bad = lambda *a: 'lost'
    sim.run()
    check(sim.am('WHY') == AW_LOST, 'end reason %d' % sim.am('WHY'))
    check(len(sim.gos) - n == 4 and 59000 <= sim.tick - t <= 62000, '%d more points, %d ms' % (len(sim.gos) - n, sim.tick - t))
    sim.settings_back()


@case
def a16_high_ohm_at_1v():
    """1.02.76: from 50 k up the settle check (after its first block) and the reference readings run at 1 V;
    a noisy one ends within a minute though its blocks differ by more than 30 ppm; the first reference comes
    before any other point. Below 50 k: everything at 0.2 V. The 1 V reading fails: 0.2 V."""
    for zmul, bad, k in ((2200.0, None, 13), (470.0, 'ovl', 6), (1.0, None, 6)):
        sim = Sim()
        sim.zmul = zmul
        sim.auto_1v = (1, 1, 1)
        sim.noise = (lambda d: min(1e-4 * 0.2 / d * 5, 2e-4 if bad else 1)) if zmul > 1 else None      # bad: no reference read again for its noise
        if bad:
            sim.bad = lambda f, c, d: bad if sim.refs and sim.refs[-1] and d > 0.9 else None
        check(sim.start(1) == AR_OK, 'amp_start')
        sim.run(until=lambda s: s.am('ST') != AS_SETTLE)
        t = (sim.tick - 1000) / 1000
        check(t <= (60 if zmul > 1 else 26), '%g: settled after %.1f s' % (zmul, t))
        check(sim.am('FL') & 1 == 0, '%g: not settled' % zmul)
        want = {f32(0.2), 1.0} if zmul > 1 else {f32(0.2)}
        check(set(sim.settled) == want and sorted(sim.settled) == sim.settled, '%g: settle levels %r' % (zmul, set(sim.settled)))
        sim.run()
        check(sim.am('WHY') == AW_DONE, '%g: end reason %d' % (zmul, sim.am('WHY')))
        check(sim.refs[0] == 1 and sum(sim.refs) >= 3, '%g: no reference first' % zmul)
        kept = [w for w in pool(sim, 'pool_read') if is_ref(w)]
        check(is_ref(pool(sim, 'pool_read')[0]), '%g: the first record is no reference' % zmul)
        check({w[0] >> 24 & 15 for w in kept} == {k}, '%g: reference drives %r' % (zmul, {w[0] >> 24 & 15 for w in kept}))
        check({w[0] & 0xFF for w in kept} == {1 | 1 << 3 | 1 << 6 if k == 13 else 3 | 3 << 3 | 1 << 6}, '%g: reference cell' % zmul)
        check(len(kept) == sum(sim.refs) - (1 if bad else 0), '%g: %d references kept of %d' % (zmul, len(kept), sum(sim.refs)))
        sim.settings_back()
    return True


@case
def a17_drift_smoothed():
    """1.02.76 (recs.s pool_rdc): a drifting part with noisy reference readings: the points read back x the
    smoothed factor stand still, much better than as stored; quiet references change nothing; the references
    come as stored; a second read gives the same."""
    for noisy in (True, False):
        sim = Sim()
        sim.zmul = 2200.0
        check(sim.start(1) == AR_OK, 'amp_start')
        sim.run(until=lambda s: s.am('ST') != AS_SETTLE)
        sim.drift = 5e-8 if noisy else 0.0         # about 100 ppm over the run
        sim.noise = lambda d: 1.5e-4 if noisy and sim.am('REF') else 0.0
        sim.run()
        check(sim.am('WHY') == AW_DONE, 'end reason %d' % sim.am('WHY'))
        raw = pool(sim, 'pool_read')
        sim.r.call('pool_rdrst')
        cor, again = pool(sim, 'pool_rdc'), pool(sim, 'pool_rdc')
        check(cor == again, 'a second read differs')
        check([w for w in raw if is_ref(w)] == [w for w in cor if is_ref(w)], 'references changed')

        def scatter(ws):
            v = [u2f(w[2]) / zof(1000)[0] for w in ws if w[0] >> 24 < 0xF0 and w[0] >> 16 & 0xFF == 2]
            m = sum(v) / len(v)
            return (sum((x / m - 1) ** 2 for x in v) / len(v)) ** 0.5
        a, b = scatter(raw), scatter(cor)
        O.NOTES.append('a17: %d references, points at 1 kHz scatter %.0f -> %.0f ppm' % (
            sum(map(is_ref, raw)), a * 1e6, b * 1e6))
        if noisy:
            check(a > 5e-5 and b < 0.5 * a, 'scatter %.1e -> %.1e' % (a, b))
        else:
            check(raw == cor, 'quiet references: points changed')
    return True


@case
def a18_offset_pass_settles():
    """1.02.80, the offset pass: three levels (0.2, 0.1, 0.35 V: drives 6, 3, 8) on, off, on at the 4 frequencies. The
    cells differ in the V gain; after each change of it with the offset the DC settles for 12 s and the point clips:
    every point is still stored. A cell that never comes in is left after 30 s, the others stay."""
    on = {6: (2, 3, 1), 3: (3, 4, 1), 8: (1, 3, 1)}
    for never in (None, 3):
        sim = Sim()
        st = dict(c5=None, t=0)
        acq = sim.acquire

        def acquire():
            if FOFS <= sim.am('FSTEP') < FOFS + 4:
                lv = u2f(sim.r.rd(O.V_LEVEL))
                cell = on[6 if abs(lv - 0.2) < 0.01 else 3 if lv < 0.15 else 8]
                AUTO.update({f: cell for f in FSTEPS})
            acq()

        def f(freq, cell, drive):
            if not FOFS <= sim.am('FSTEP') < FOFS + 4 or sim.refs[-1]:
                return None
            if cell[0] != st['c5']:
                st.update(c5=cell[0], t=sim.tick)
            if never and cell == on[never]:
                return 'ovl'
            return 'clip' if sim.tick - st['t'] < 12000 else None
        sim.acquire, sim.bad = acquire, f
        puts, put = [], sim.r.s['pool_put'] & ~1
        sim.r.m.uc.hook_add(UC_HOOK_CODE, lambda uc, *_: puts.append(uc.reg_read(UC_ARM_REG_R0)), begin=put, end=put)
        keep = dict(AUTO)
        try:
            check(sim.start(1) == AR_OK, 'amp_start')
            sim.run(limit=120000)
        finally:
            AUTO.clear()
            AUTO.update(keep)
        check(sim.am('WHY') == AW_DONE, 'end reason %d' % sim.am('WHY'))
        got = {}
        for w0 in puts:
            fi, k, c = w0 >> 16 & 0xFF, w0 >> 24 & 15, w0 & 0xFF
            if 11 <= fi <= 14:
                got[fi, k, c] = got.get((fi, k, c), 0) + 1
        code = lambda c: c[0] | c[1] << 3 | c[2] << 6
        want = {(fi, k, code(c)): 2 for fi in range(11, 15) for k, c in on.items() if k != never}
        check(got == want, 'offset-on points %r, want %r' % (got, want))
        O.NOTES.append('a18: %d offset-on points, sweep %d s' % (sum(got.values()), sim.tick // 1000))


@case
def a19_health_offset_stays_out():
    """1.02.80: the health check's own offset (vw_hbias: here made to want 0.5 V) is not set while the sweep runs, and
    is when it does not: vw_bauto alone, AM_ST 1 / 0."""
    sim = Sim()
    r = sim.r
    want = 0x3F000000

    def hb(uc, *_):
        uc.reg_write(UC_ARM_REG_R0, 1)
        uc.reg_write(UC_ARM_REG_R1, want)
        uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))
    a = r.s['vw_hbias'] & ~1
    r.m.uc.hook_add(UC_HOOK_CODE, hb, begin=a, end=a)
    for st, bias in ((1, 0), (0, want)):
        r.wr(O.V_BIAS, 0)
        r.wr(O.V_LEVEL, 0x3E4CCCCD)
        r.wr(OWN_AMP + AM['ST'], st)
        r.call('vw_bauto')
        check(r.rd(O.V_BIAS) == bias, 'AM_ST %d: offset %08X' % (st, r.rd(O.V_BIAS)))
    r.wr(OWN_AMP + AM['ST'], 0)


@case
def a20_amplifier_noise():
    """Noise at the current amplifier's input (ADC3 p-p, 400 here) refuses no point (owner's meter 2026-12-24: a limit of 60 ended every
    resistor at its first reading); states that clip do."""
    def run(kind):
        sim = Sim()
        hits = []

        def f(freq, cell, drive):
            over = freq in (10000, 100000) and drive > 0.35 and not sim.refs[-1]
            hits.append(over)
            sim.r.m.uc.mem_write(0x200011DE, struct.pack('<H', 400 if kind == 'adc3' else 26))
            return 'clip' if over and kind == 'clip' else None
        sim.bad = f
        check(sim.start(1) == AR_OK, 'amp_start')
        sim.run(limit=120000)
        check(sim.am('WHY') == AW_DONE, '%s: end reason %d' % (kind, sim.am('WHY')))
        return [g for g, x in zip(sim.gos, sim.refs) if not x], sim.am('KEPT') - sum(sim.refs), sum(hits)
    clip, a3, none = run('clip'), run('adc3'), run('none')
    check(a3 == none, 'noise: %d points, %d kept; none: %d, %d' % (len(a3[0]), a3[1], len(none[0]), none[1]))
    check(clip[2] > 20 and none[1] > clip[1], 'clipping refused nothing: %d kept with, %d without' % (clip[1], none[1]))


def off_on(sim):
    """The meter off and on again: our RAM is gone, the flash stays."""
    sim.r.wr(OWN_AMP, bytes(0x300 + 0xC8 + 0x50))
    sim.key = None


def resume(sim, part=0):
    sim.r.wr(OWN_AMP + AM['NPART'], part)
    return sim.r.call('amp_resume')


def points(sim):
    """The finished copy: (word 0, re, im) of every point but the references, and the references' |Z|."""
    recs = [w for w in pool(sim, 'pool_read') if w[0] >> 24 < 0xF0]
    return [(w[0], w[2], w[3]) for w in recs if not is_ref(w)], [u2f(w[2]) for w in recs if is_ref(w)]


@case
def a21_pause_resume():
    """Paused anywhere, off, on, resumed with the same resistor: the finished run has the very same points (the offset pass: its step
    again), the known value and the place in the list kept; a pause before the first reference keeps nothing."""
    sim = Sim()
    check(sim.start(1) == AR_OK, 'start')
    sim.run()
    whole, _ = points(sim)
    ngo = len(sim.gos)
    spots = {
        'point': lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 0 and s.am('CI') == 3 and s.am('PH') == 1 and s.am('K') == 9 and not s.am('REF'),
        'down': lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 1 and s.am('CI') == 2 and s.am('PH') == 2 and not s.am('REF'),
        'reference': lambda s: s.am('REF') and s.am('FSTEP') == 2,
        'search': lambda s: s.am('ST') == AS_AUTO and s.am('FSTEP') == 4,
        'node': lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 6 and s.am('CI') == 5 and not s.am('REF'),
        'offset': lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 11 and s.am('OP') == 1 and s.am('CI') == 1,
        'last': lambda s: s.am('REF') and s.am('FSTEP') == 14,
    }
    for name, at in spots.items():
        for how in ('stop', 'power'):
            sim = Sim()
            sim.r.wr(OWN_AMP + AM['KNOWN'], f2u(999.5))
            sim.r.wr(OWN_AMP + AM['KOPT'], 3)
            check(sim.start(1) == AR_OK, 'start')
            sim.run(until=at)
            if how == 'stop':
                sim.r.call('ocal_unlock')
                sim.step()
            else:
                sim.r.call('amp_left')
            check(sim.am('ST') == 0 and sim.am('WHY') == (AW_STOP if how == 'stop' else AW_LEFT), '%s: not ended' % name)
            sim.settings_back()
            check(sim.r.rd(AMP_GATE) == 0, 'gate left open')
            before = len(sim.gos)
            off_on(sim)
            check(resume(sim) == AR_OK, '%s: not resumed' % name)
            check(sim.am('RES') != 0 and sim.r.rd(O.V_FREQ) == 1000, 'the settle check')
            sim.run()
            check(sim.am('WHY') == AW_DONE and sim.am('FIN') == 1, '%s: end %d' % (name, sim.am('WHY')))
            got, _ = points(sim)
            if name == 'offset':
                check(set(got) == set(whole) and len(got) - len(whole) <= 9, 'offset: %d points, whole %d' % (len(got), len(whole)))
            else:
                check(got == whole, '%s: %d points, whole %d, first difference %s' % (name, len(got), len(whole), next(
                    (i for i, (a, b) in enumerate(zip(got, whole)) if a != b), None)))
            end = [w for w in pool(sim, 'pool_read') if w[0] >> 24 == 0xF0]
            check(len(end) == 1 and end[0][3] == f2u(999.5) and end[0][0] >> 20 & 7 == 3, '%s: end record %r' % (name, end))
            check(resume(sim) == AR_NONEW, '%s: still held after the end' % name)
            check(ngo - 2 <= len(sim.gos) <= ngo + 40, '%s: %d + %d points measured, whole %d' % (name, before, len(sim.gos) - before, ngo))
    sim = Sim()
    sim.start(1)
    sim.run(until=lambda s: s.am('ST') == AS_AUTO)
    sim.r.call('ocal_unlock')
    sim.step()
    check(resume(sim) == AR_NONEW, 'held without a reference')
    return True


@case
def a22_resume_same_or_not():
    """After a pause: 0.03 % more (another day) goes on, scaled out; 0.08 % does not, and the place stays held: later the same one goes
    on; no part, or one that wanders: neither; paused again on the way: held; another resistor begun: gone."""
    def held(sim):
        sim.start(1)
        sim.run(until=lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 1 and s.am('CI') == 4 and not s.am('REF'))
        sim.r.call('ocal_unlock')
        sim.step()
        off_on(sim)
    whole = Sim()
    whole.start(1)
    whole.run()
    sim = Sim()
    held(sim)
    for z in (1.0008, 0.9992):
        sim.zmul = z
        check(resume(sim) == AR_OK, 'resume')
        sim.run()
        check(sim.am('WHY') == AW_DIFF, '%g: end %d' % (z, sim.am('WHY')))
        sim.settings_back()
    sim.zmul, sim.valid = 1.0, False                    # nothing in the socket
    check(resume(sim) == AR_OK, 'resume')
    sim.run()
    check(sim.am('WHY') == AW_DIFF, 'no part: end %d' % sim.am('WHY'))
    sim.valid, sim.drift = True, 2e-6                   # never steady
    check(resume(sim) == AR_OK, 'resume')
    sim.run()
    check(sim.am('WHY') == AW_DIFF, 'wanders: end %d' % sim.am('WHY'))
    sim.drift, sim.win = 0.0, 0
    check(resume(sim) == AR_OK, 'resume')
    for _ in range(5):
        sim.step()
    sim.r.call('ocal_unlock')                           # paused again before it was sure
    sim.step()
    check(sim.am('WHY') == AW_STOP, 'paused again')
    off_on(sim)
    sim.zmul = 1.0003
    check(resume(sim) == AR_OK, 'held no more after a second pause')
    sim.run()
    check(sim.am('WHY') == AW_DONE, 'the same one: end %d' % sim.am('WHY'))
    sim.r.call('pool_rdrst')
    a = [w for w in pool(whole, 'pool_read') if not is_ref(w)]
    b = [w for w in pool(sim, 'pool_rdc') if not is_ref(w)]
    check(len(a) == len(b), '%d points, whole %d' % (len(b), len(a)))
    off = max(abs(u2f(y[2]) / u2f(x[2]) - 1) for x, y in zip(a, b) if x[0] >> 24 < 0xF0)
    O.NOTES.append('a22: 300 ppm between: points off by %.1f ppm at most' % (off * 1e6))
    check(off < 25e-6, 'points off by %.0f ppm' % (off * 1e6))
    sim = Sim()
    held(sim)
    sim.r.wr(OWN_AMP + AM['NPART'], 1)
    check(sim.start(0) == AR_OK, 'another resistor')
    sim.r.call('ocal_unlock')
    sim.step()
    check(resume(sim) == AR_NONEW, 'held although another one was begun')
    return True


@case
def a23_resume_stray_and_redo():
    """From 50 k up the stray capacitance counts: 0.1 pF more after the pause = not the same, 0.02 pF goes on. A redo paused: the
    old copy stays in force until the resumed one is done."""
    global zof
    was, w = zof, 2 * math.pi * 1000
    for dc, why in ((0.1e-12, AW_DIFF), (0.02e-12, AW_DONE)):
        c = [0.5e-12]
        zof = lambda f: (lambda z: (f32(z.real / 1000), f32(z.imag / 1000)))(1 / (1 / 1e6 + 1j * w * c[0]))
        try:
            sim = Sim()
            sim.zmul = 1000.0
            sim.start(1)
            sim.run(until=lambda s: s.am('ST') == AS_POINT and s.am('FSTEP') == 1 and s.am('CI') == 4 and not s.am('REF'))
            sim.r.call('ocal_unlock')
            sim.step()
            off_on(sim)
            c[0] += dc
            check(resume(sim) == AR_OK, 'resume')
            sim.run()
            check(sim.am('WHY') == why, '%g pF: end %d' % (dc * 1e12, sim.am('WHY')))
        finally:
            zof = was
    sim = Sim()
    sim.start(1)
    sim.run()
    one, _ = points(sim)
    sim.r.wr(OWN_AMP + AM['NPART'], 0)
    check(sim.start(0) == AR_OK, 'redo')
    sim.zmul = 1.002
    sim.run(until=lambda s: s.am('FSTEP') == 5)
    sim.r.call('ocal_unlock')
    sim.step()
    check(points(sim)[0] == one, 'the old copy went at the pause')
    off_on(sim)
    check(resume(sim) == AR_OK, 'resume the redo')
    sim.run()
    check(sim.am('WHY') == AW_DONE and len(points(sim)[0]) == len(one) and points(sim)[0] != one, 'the new copy is not in force')
    return True


def main():
    sel = sys.argv[1:]
    bad = run = 0
    for fn in CASES:
        if sel and not any(fn.__name__.startswith(p) for p in sel):
            continue
        run += 1
        try:
            ok = fn() is not False
            msg = ''
        except AssertionError as e:
            ok, msg = False, str(e)
        except Exception as e:
            ok, msg = False, 'raised %r' % e
        print('%-40s %s %s' % (fn.__name__, 'ok' if ok else 'FAIL', msg), flush=True)
        bad += not ok
    for n in O.NOTES:
        print('  note:', n)
    print('%d tests, %d failed' % (run, bad))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
