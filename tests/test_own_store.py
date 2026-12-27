#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_store.py [case ..] - the calibration kept in the flash and what a reading gets out of it (own/eng_cal.c), on the built app.

Bench: the whole app in the emulator, its functions called one by one, nothing else running. The other calibration tests
(test_own_amp, test_own_fit, test_own_fq ..) use it from here. The model below works the correction out in double precision from
the same numbers; the firmware must agree within a few steps of its float32.
"""
import cmath
import math
import os
import random
import re
import struct
import sys
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R4, UC_ARM_REG_R5, UC_ARM_REG_S0, UC_ARM_REG_S1, UC_ARM_REG_SP  # noqa: E402
from test_own_control import OwnMeter, check  # noqa: E402
from meter_model import REPO, ERASE_CUTS, WORD_CUTS  # noqa: E402

OWN = os.path.join(REPO, 'firmware', 'own')
INC = os.path.join(OWN, 'own.inc')
CASES, NOTES = [], []


def _equ(name, path=INC):
    """A constant of an assembler file: a number, or 1 << n."""
    m = re.search(r'^\s*\.equ\s+%s,\s*([^@\n]+)' % name, open(path).read(), re.M)
    if m is None:
        raise AssertionError('%s not defined in %s' % (name, path))
    s = re.fullmatch(r'1\s*<<\s*(\d+)', m.group(1).strip())
    return 1 << int(s.group(1)) if s else int(m.group(1).strip(), 0)


OWN_RAM = 0x20018000
OWN_GC, OWN_STAGE, OWN_MEAS = (OWN_RAM + _equ(n) for n in ('O_GC', 'O_STAGE', 'O_MEAS'))
OWN_CTL, OWN_SAVE = OWN_RAM + _equ('O_CTL'), OWN_RAM + _equ('O_SAVE')
OWN_AMP = OWN_GC + 0x380
STORE, STORE_END, FIT_RAM = _equ('STORE_BASE'), _equ('STORE_END'), _equ('FIT_RAM')
STORE_PAGES = frozenset(range(STORE, STORE_END, 0x800))
FCAL = _equ('FCAL_BASE')
V_FREQ, V_LEVEL, V_SCREEN, V_RANGE, V_BIAS, V_FUNC = 0x20001144, 0x20001138, 0x20001168, 0x2000114C, 0x2000113C, 0x20001148
V_CAL_RUN, V_BLOCK, V_Z = 0x200050E4, 0x2000057C, 0x200050C4
CT_FLAGS, CT_J_ACTIVE, CT_J_CMD, CF_OFF = OWN_CTL + 0x004, OWN_CTL + 0x0B0, OWN_CTL + 0x0B4, 0x02
MO_TARM = 0x08
GC = {n: OWN_GC + _equ('GC_' + n) for n in ('REC', 'TICK', 'DAMP', 'LOCK', 'FL', 'RFL', 'RAW')}
GF = {n: _equ('GF_' + n) for n in ('ON', 'NONE', 'HELD', 'BEND', 'TERM')}
LOCK_ON = _equ('LOCK_ON')
SP_TOP = 0x200163A8
PAY = 0x20023800                                # the top of the parity SRAM: what a call is given and gives back
FT_SETS, FT_SIZE = FIT_RAM + 0x660, 2624        # fit.s: the eight sets, the ranges behind them
MAGIC = struct.unpack('<I', b'CAL1')[0]
REC_SIZE = 16 + FT_SIZE
COPY = 0x1000
S_OK, S_BAD_ARG, S_NOT_NOW, S_BUSY, S_SAFETY = 0, 2, 3, 4, 6
AW_FITOK, AW_FITBAD, AW_FITWR = 10, 13, 14


def case(fn):
    CASES.append(fn)
    return fn


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def u2f(v):
    return struct.unpack('<f', struct.pack('<I', v & 0xFFFFFFFF))[0]


# ---- what goes between the frequencies measured, worked out another way ----

def curve(x, y, at):
    """The cubic of Hermite on each piece, slopes after Fritsch and Butland, at the ends the parabola's, held back."""
    n = len(x)
    if at <= x[0] or n == 1:
        return y[0]
    if at >= x[-1]:
        return y[-1]
    d = [(y[k + 1] - y[k]) / (x[k + 1] - x[k]) for k in range(n - 1)]
    if n == 2:
        return y[0] + d[0] * (at - x[0])

    def end(h0, h1, d0, d1):
        m = ((2 * h0 + h1) * d0 - h0 * d1) / (h0 + h1)
        if m * d0 <= 0:
            return 0.0
        return 3 * d0 if d0 * d1 < 0 and abs(m) > 3 * abs(d0) else m
    h = [x[k + 1] - x[k] for k in range(n - 1)]
    m = [end(h[0], h[1], d[0], d[1])]
    for k in range(1, n - 1):
        w1, w2 = 2 * h[k] + h[k - 1], h[k] + 2 * h[k - 1]
        m.append((w1 + w2) / (w1 / d[k - 1] + w2 / d[k]) if d[k - 1] * d[k] > 0 else 0.0)
    m.append(end(h[-1], h[-2], d[-1], d[-2]))
    k = max(j for j in range(n - 1) if x[j] <= at)
    t = (at - x[k]) / h[k]
    return ((2 * t ** 3 - 3 * t ** 2 + 1) * y[k] + (t ** 3 - 2 * t ** 2 + t) * h[k] * m[k]
            + (3 * t ** 2 - 2 * t ** 3) * y[k + 1] + (t ** 3 - t ** 2) * h[k] * m[k + 1])


def over(f, y, at, powers):
    """The powers of f that fit y best from 1 kHz up (normal equations), what they miss on the curve."""
    g = [(a / 1e5, b) for a, b in zip(f, y) if a >= 1000]
    if len(g) <= len(powers):
        return curve(f, y, at)
    M = [[sum(a ** (p + q) for a, _ in g) for q in powers] + [sum(b * a ** p for a, b in g)] for p in powers]
    for i in range(len(M)):
        k = max(range(i, len(M)), key=lambda j: abs(M[j][i]))
        M[i], M[k] = M[k], M[i]
        for j in range(len(M)):
            if j != i:
                r = M[j][i] / M[i][i]
                M[j] = [u - r * v for u, v in zip(M[j], M[i])]
    c = [M[i][-1] / M[i][i] for i in range(len(M))]

    def eq(a):
        return sum(k * (a / 1e5) ** p for k, p in zip(c, powers))
    return eq(at) + curve(f, [b - eq(a) for a, b in zip(f, y)], at)


# ---- the bench ----

class DRig:
    """Our app in the emulator, not started: call() runs one function. rec = what the first copy of the store holds."""

    def __init__(self, rec=None):
        self.m = m = OwnMeter(slots=(), records=(), starter=False, flash_mode='app')
        m.load_own()
        m.app_pages = m.app_pages | STORE_PAGES
        if rec is not None:
            m.put(STORE, rec)
        m.make()
        self.s = m.app_sym
        if rec is not None:
            self.call('gc_start')
            check(self.rd(GC['REC']) == STORE, 'the record given is not taken')

    def call(self, name, *args, r4=None, r5=None, expect_return=True):
        uc = self.m.uc
        uc.reg_write(UC_ARM_REG_SP, SP_TOP)
        for reg, v in ((UC_ARM_REG_R4, r4), (UC_ARM_REG_R5, r5)):
            if v is not None:
                uc.reg_write(reg, v)
        r = self.m.call(self.s[name], *args)
        if expect_return:
            check(r is not None, '%s did not return: %r, %r' % (name, self.m.st['end'], self.m.st['viol']))
            check(not self.m.st['viol'], '%s: %r' % (name, self.m.st['viol']))
        return r

    def rd(self, addr, n=4):
        b = bytes(self.m.uc.mem_read(addr, n))
        return struct.unpack('<I', b)[0] if n == 4 else b

    def wr(self, addr, v):
        self.m.uc.mem_write(addr, struct.pack('<I', v) if isinstance(v, int) else v)

    def fl(self, *v):
        """floats as the first arguments of a call"""
        for reg, x in zip((UC_ARM_REG_S0, UC_ARM_REG_S1), v):
            self.m.uc.reg_write(reg, f2u(x))

    def s01(self):
        return complex(*(u2f(self.m.uc.reg_read(r)) for r in (UC_ARM_REG_S0, UC_ARM_REG_S1)))

    def ops(self):
        return self.m.flash_ops()

    def copy(self, n):
        return self.m.get(STORE + n * COPY, REC_SIZE)


# ---- the record, and what a reading must get out of it ----

LOG = 0x200                             # GC_LOG, in the kind: the curves go by the logarithm of the signal


class Cal:
    """The eight sets and the ranges, as the fit leaves them: s[place][0 size, 1 angle]."""

    def __init__(self, rnd=None, kind=3):
        self.kind = kind
        u = (lambda a: rnd.uniform(-a, a)) if rnd else (lambda a: 0.0)
        self.s = [[dict(nu=[u(.02) for _ in range(8)], z=[u(.02) for _ in range(32)],
                        cv=[[u(4e-3), u(4e-3)] for _ in range(8)], ci=[[u(4e-3), u(4e-3)] for _ in range(8)],
                        nuok=0xFF, cvok=0xFF, ciok=0xFF, zok=0xFFFFFFFF) for _ in range(2)] for _ in range(4)]
        self.r = [[[200 * 16] * 8, [32760] * 8, [200 * 16] * 8, [32760] * 8] for _ in range(4)]

    def body(self):
        b = b''
        for q in self.s:
            for s in q:
                b += struct.pack('<8f32f', *s['nu'], *s['z']) + b''.join(struct.pack('<2f', *c) for c in s['cv'] + s['ci'])
                b += struct.pack('<4BI', s['nuok'], s['cvok'], s['ciok'], 0, s['zok'])
        for r in self.r:
            b += b''.join(struct.pack('<8H', *x) for x in r)
        check(len(b) == FT_SIZE, 'size')
        return b

    def rec(self, seq=1, kind=None):
        b = struct.pack('<2I', seq, self.kind if kind is None else kind) + self.body()
        return struct.pack('<2I', MAGIC, zlib.crc32(b)) + b

    def cell(self, q, c):
        c5, k = c[0], 8 * c[2] + c[1]
        a, b = self.s[q]
        if not (a['nuok'] & b['nuok']) >> c5 & 1 or not (a['zok'] & b['zok']) >> k & 1:
            return None
        return -complex(a['nu'][c5] + a['z'][k], b['nu'][c5] + b['z'][k])

    def bend(self, q, c, v, i):
        p, c5, c6 = q or 1, c[0], c[1]
        a, b = self.s[p]
        r = self.r[p]
        ok = (self.s[q][0]['nuok'] & self.s[q][1]['nuok'] & a['cvok']) >> c5 & a['ciok'] >> c6 & 1
        if not ok or not (16 * v <= r[1][c5] and 16 * i <= r[3][c6]):
            return None
        size = (lambda n: math.log(n / 1141)) if self.kind & LOG else lambda n: n / 1000 - 1.141
        x, y = size(max(v, r[0][c5] / 16)), size(max(i, r[2][c6] / 16))      # below what was measured: the end's value
        d = [(s['ci'][c6][0] + s['ci'][c6][1] * y) * y - (s['cv'][c5][0] + s['cv'][c5][1] * x) * x for s in (a, b)]
        return complex(*d)


PLACE = {100: 0, 60: 0, 1000: 1, 10000: 2, 100000: 3}


def gain_call(rig, codes, v, i, si=0.0, freq=1000, bias=0.0, z=1 + 0j, func=1):
    """gc_gain for one reading -> (1 / 0, what it says it did, F)."""
    rig.wr(V_FREQ, freq)
    rig.wr(V_BIAS, f2u(bias))
    rig.wr(V_FUNC, func)
    rig.wr(GC['RAW'] + _equ('RW_C5'), bytes(codes) + b'\0')
    rig.wr(GC['RAW'] + _equ('RW_AV'), struct.pack('<4f', v, i, 0.0, si))
    rig.wr(PAY, bytes(8))
    rig.fl(z.real, z.imag)
    r = rig.call('gc_gain', PAY)
    return r, rig.rd(GC['FL']), complex(*struct.unpack('<2f', rig.rd(PAY, 8)))


def near(a, b, what, tol=6e-7):
    check(abs(a - b) <= tol, '%s: %r, expected %r (%.2e off)' % (what, a, b, abs(a - b)))


# ---- cases ----

@case
def s01_the_correction():
    """Every place, random gains and signals: F = e^-(V + I) x the curves; outside the measured signals no curve; 100 Hz with 1 kHz's."""
    rnd = random.Random(1)
    cal = Cal(rnd)
    rig = DRig(cal.rec())
    n = 0
    for hz, q in PLACE.items():
        for _ in range(60):
            c = (rnd.randrange(8), rnd.randrange(8), rnd.randrange(4))
            v, i = (u2f(f2u(rnd.uniform(150, 2100))) for _ in range(2))
            r, fl, f = gain_call(rig, c, v, i, freq=hz)
            y, d = cal.cell(q, c), cal.bend(q, c, v, i)
            check(r == 1 and fl == (GF['ON'] | (GF['BEND'] if d is not None else 0)), '%d Hz %r: says 0x%X' % (hz, c, fl))
            near(f, cmath.exp(y + (d or 0)), '%d Hz %r %.0f %.0f' % (hz, c, v, i))
            n += d is not None
    check(n > 200, 'too few with a curve: the test tests nothing')


@case
def s02_not_known():
    """A gain that was not measured, in size or in angle: no correction, and it says so. No record: neither."""
    cal = Cal(random.Random(2))
    cal.s[1][0]['nuok'] &= ~(1 << 3)
    cal.s[1][1]['zok'] &= ~(1 << 13)
    rig = DRig()
    rig.wr(FT_SETS, cal.body())
    check(rig.call('gc_save', 3) == AW_FITOK, 'save')
    for c, on in (((3, 1, 0), 0), ((2, 5, 1), 0), ((2, 1, 0), 1)):
        r, fl, f = gain_call(rig, c, 900.0, 900.0)
        check((r, fl & 3) == (on, GF['ON'] if on else GF['NONE']), '%r: %d 0x%X' % (c, r, fl))
    check(gain_call(rig, (3, 1, 0), 900.0, 900.0, freq=10000)[0] == 1, '10 kHz has its own')
    rig = DRig()
    rig.call('gc_start')
    check(gain_call(rig, (2, 1, 0), 900.0, 900.0)[:2] == (0, 0) and rig.call('gc_none') == 1 and rig.call('gc_kind') == 0, 'no record')


@case
def s03_between_and_a_calibration():
    """120 Hz, 5 and 40 kHz without a frequency term: the curve through 100 Hz .. 100 kHz, at the frequency made; a neighbor that
    does not know the gain: no correction. While a calibration runs: nothing."""
    cal = Cal(random.Random(3))
    rig = DRig(cal.rec())
    c, v, i = (2, 3, 1), 800.0, 1200.0
    y = [cal.cell(q, c) + cal.bend(q, c, v, i) for q in range(4)]
    for hz, made in ((120, 120.0), (5000, 5000.0), (40000, 40000.0)):
        r, fl, f = gain_call(rig, c, v, i, freq=hz)
        check(r == 1 and fl == GF['ON'] | GF['BEND'], 'says 0x%X' % fl)
        x = [100.0, 1e3, 1e4, 1e5]
        near(f, cmath.exp(complex(curve(x, [k.real for k in y], made), curve(x, [k.imag for k in y], made))), '%d Hz' % hz)
    cal.s[3][0]['nuok'] &= ~(1 << 2)
    dark = DRig(cal.rec())
    check(gain_call(dark, c, v, i, freq=40000)[:2] == (0, GF['NONE']), 'above 10 kHz 100 kHz is needed')
    check(gain_call(dark, c, v, i, freq=5000)[0] == 1, 'below 10 kHz it is not')
    rig.wr(OWN_AMP + 4, 3)
    check(gain_call(rig, c, v, i)[:2] == (0, 0), 'a calibration runs: corrected')


@case
def s04_noise_in_the_current():
    """Slices turned by their own noisy current read too small by 1 + n / (64 A^2); nothing when that is no small number."""
    cal = Cal()
    rig = DRig(cal.rec())
    near(gain_call(rig, (1, 1, 1), 900.0, 300.0, si=4e4)[2], 1 + 4e4 / 64 / 300.0 ** 2, 'noise')
    near(gain_call(rig, (1, 1, 1), 900.0, 300.0, si=4e5)[2], 1.0, 'too much')


@case
def s05_save_and_start():
    """Three saves: the copies in turn, each used at once and after a start; the newest counts; a damaged one does not."""
    rnd = random.Random(5)
    rig = DRig()
    rig.call('gc_start')
    for n in range(3):
        cal = Cal(rnd)
        rig.wr(FT_SETS, cal.body())
        check(rig.call('gc_save', 3 + n % 2) == AW_FITOK, 'save %d' % n)
        at = STORE + (n % 2) * COPY
        for _ in range(2):
            check(rig.rd(GC['REC']) == at, 'save %d: copy 0x%08X in use' % (n, rig.rd(GC['REC'])))
            check(rig.copy(n % 2) == cal.rec(n + 1, 3 + n % 2 | LOG), 'save %d: what is kept is not what was found' % n)
            rig.call('gc_start')
    check(rig.call('gc_none') == 0 and rig.call('gc_kind') == 3, 'none / kind')
    rig.m.flash[STORE + 1000 - 0x08000000] ^= 4                # copy 0 (the third) damaged: the second counts
    rig.call('gc_start')
    check(rig.rd(GC['REC']) == STORE + COPY, 'the damaged copy counts')


@case
def s06_no_sense():
    """Not a number, or a gain off by 3 times: not known. A curve that makes no sense: nothing is written."""
    cal = Cal(random.Random(6))
    cal.s[2][0]['nu'][4] = float('nan')
    cal.s[2][1]['z'][9] = 1.2
    cal.s[3][0]['z'][31] = -1.1
    cal.r[1][0][5] = cal.r[1][1][5]                            # c5 5 had one signal only: no curve
    rig = DRig()
    rig.wr(FT_SETS, cal.body())
    check(rig.call('gc_save', 3) == AW_FITOK, 'save')
    for c, hz, want in (((4, 0, 0), 10000, 0), ((1, 1, 1), 10000, 0), ((1, 7, 3), 100000, 0), ((1, 2, 1), 10000, 1)):
        check(gain_call(rig, c, 900.0, 900.0, freq=hz)[0] == want, '%r at %d Hz' % (c, hz))
    check(gain_call(rig, (5, 0, 0), 900.0, 900.0)[1] == GF['ON'], 'a curve from one signal')
    old = rig.copy(0), rig.copy(1)
    cal.s[1][0]['ci'][2][1] = float('inf')
    rig.wr(FT_SETS, cal.body())
    check(rig.call('gc_save', 3) == AW_FITBAD and (rig.copy(0), rig.copy(1)) == old, 'written all the same')


@case
def s07_power_cut():
    """The power goes at every erase and at many words of a save: the calibration of before is there again, or the new one, whole."""
    rnd = random.Random(7)
    a, b, c = Cal(rnd), Cal(rnd), Cal(rnd)
    base = DRig()
    for x in (a, b):
        base.wr(FT_SETS, x.body())
        check(base.call('gc_save', 3) == AW_FITOK, 'save')
    before = bytes(base.m.flash)
    base.m.st['log'][:] = []
    base.wr(FT_SETS, c.body())
    base.call('gc_save', 3)
    log = [x[0] for x in base.m.st['log'] if x[0] in ('erase', 'word')]
    ops = len(log)
    check(log.count('erase') == 2 and ops > 600, '%d flash operations' % ops)
    cuts = sorted({1, 2, 3, ops - 1, ops, *(j + 1 for j, x in enumerate(log) if x == 'erase'), *rnd.sample(range(1, ops), 12)})
    for n in cuts:
        for how in range(5):
            rig = DRig()
            rig.m.flash[:] = before
            rig.call('gc_start')
            rig.wr(FT_SETS, c.body())
            if not cut(rig, n, how, ERASE_CUTS if log[n - 1] == 'erase' else WORD_CUTS):
                continue
            rig2 = DRig()
            rig2.m.flash[:] = rig.m.flash
            rig2.call('gc_start')
            at = rig2.rd(GC['REC'])
            check(at in (STORE, STORE + COPY), 'cut %d/%d: nothing left' % (n, how))
            got = rig2.copy((at - STORE) // COPY)
            check(got in (b.rec(2, 3 | LOG), c.rec(3, 3 | LOG)), 'cut %d/%d: neither the old nor the new one' % (n, how))
    NOTES.append('s07: cut at %d places' % len(cuts))


def cut(rig, n, how, kinds):
    """gc_save with the power going at flash operation n (how: which kind of a half-done one). False: no such kind."""
    kinds = list(kinds)
    if how >= len(kinds):
        return False
    rig.m.cut_pattern = kinds[how]
    rig.m.st['ops'] = 0
    rig.m.st['cut_after'] = n
    rig.call('gc_save', 3, expect_return=False)
    check(rig.m.st['end'] == 'cut', 'cut %d: %r' % (n, rig.m.st['end']))
    return True


@case
def s08_holding():
    """Over USB: gains and a level held, looked at, let go; what is refused; let go by itself after 30 s, off the measuring screen, by a key."""
    rig = DRig()
    rig.call('gc_start')
    TICK, LINE = 0x20000480, OWN_RAM + _equ('O_USB') + _equ('UO_LINE', os.path.join(OWN, 'usb.s'))
    look = lambda what, x=0: rig.call('gc_usb', what, x)
    rig.wr(V_SCREEN, 1)
    rig.wr(LINE, b'\1')
    rig.wr(TICK, 1000)
    check(look(2, f2u(0.3)) == S_NOT_NOW, 'a level without gains')
    check(look(1, 0x040302) == S_BAD_ARG and look(1, 0x030802) == S_BAD_ARG, 'c8 4 / c6 8')
    check(look(1, 0x030502) == S_OK and rig.rd(GC['LOCK']) == 0x030502 | LOCK_ON, 'hold')
    check(look(2, f2u(2.5)) == S_BAD_ARG and look(2, 0x7FC00000) == S_BAD_ARG, 'level 2.5 V / not a number')
    check(rig.call('gc_drive') == 0, 'a level before one is held')
    rig.wr(GC['DAMP'], f2u(0.3))
    check(rig.call('gc_drive') == f2u(0.3), 'the level held')
    for t, held in ((30990, True), (31000, False)):
        rig.wr(TICK, t)
        rig.call('gc_step')
        check(bool(rig.rd(GC['LOCK'])) == held and bool(rig.rd(GC['DAMP'])) == held, '%d ms: %s' % (t, held))
    for undo in ('screen', 'dtr', 'key', 'off'):
        rig.wr(V_SCREEN, 1)
        rig.wr(LINE, b'\1')
        rig.wr(CT_FLAGS, 0)
        check(look(1, 0x000102) == S_OK, 'hold again')
        look(3)
        rig.call('gc_step')
        check(rig.rd(GC['LOCK']) != 0 and rig.call('gc_flags') == GF['HELD'], 'held')
        if undo == 'screen':
            rig.wr(V_SCREEN, 3)
        elif undo == 'dtr':
            rig.wr(LINE, b'\0')
        elif undo == 'off':
            rig.wr(CT_FLAGS, CF_OFF)
        else:
            rig.call('gc_key')
            check(rig.rd(OWN_AMP) == 1, 'a key: the calibration is not told')
        rig.call('gc_step')
        check(rig.rd(GC['LOCK']) == 0, 'not let go: %s' % undo)
    rig.wr(CT_FLAGS, 0)
    rig.wr(OWN_AMP + 4, 3)
    check(look(1, 0x000102) == S_BUSY and rig.call('gc_busy', 1) == S_BUSY, 'a calibration runs')
    rig.wr(OWN_AMP + 4, 0)
    rig.wr(V_CAL_RUN, 1)
    check(look(1, 0x000102) == S_SAFETY and rig.call('gc_busy', 0) == S_SAFETY, "FNIRSI's calibration runs")
    rig.wr(V_CAL_RUN, 0)
    rig.wr(CT_J_ACTIVE, 1)
    rig.wr(CT_J_CMD, _equ('C_KEY'))
    check(rig.call('gc_busy', 0) == S_BUSY and rig.call('gc_busy', 1) == 0, 'a key pressed over USB')


@case
def s09_holding_over_usb():
    """The whole app running, a 1 kohm part, the requests as tools/lc1020e.py sends them: gains held, a level held, the raw record says so,
    let go again; a wrong length or value is refused."""
    from test_own_control import Ctl, C
    from measure_model import DutSource
    C['ENG'] = _equ('C_ENG')
    DutSource.RS = 136.0
    rig = Ctl(source=DutSource('R', 1000.0)).up()
    ask = lambda b: rig.ask('ENG', b)
    look = lambda: ask(b'\x0d\0\0')
    rig.run(1.5)
    st, d = look()
    check(st == S_OK and len(d) == 64 and not d[7], 'look: status %d, %d bytes' % (st, len(d)))
    for b, want in ((b'\x0b\1\2\4', S_BAD_ARG), (b'\x0b\1\2', S_BAD_ARG), (b'\x0c\0\0' + struct.pack('<f', 0.3), S_NOT_NOW),
                    (b'\x0b\1\2\1', S_OK), (b'\x0c\0\0' + struct.pack('<f', 0.3), S_OK), (b'\x0c\0\0' + struct.pack('<f', 9.0), S_BAD_ARG)):
        check(ask(b)[0] == want, '%s: status %d, expected %d' % (b.hex(), ask(b)[0], want))
    rig.run(1.5)
    d = look()[1]
    check(tuple(d[4:8]) == (1, 2, 1, 1) and abs(struct.unpack_from('<f', d, 60)[0] - 0.3) < 1e-6, 'held: %s' % d.hex())
    check(ask(b'\x0b\xff\xff\xff')[0] == S_OK, 'let go')
    rig.run(1.5)
    d = look()[1]
    check(d[7] == 0 and struct.unpack_from('<f', d, 60)[0] == 0.0, 'still held: %s' % d.hex())


NODES = (20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000)


def made(rig, hz):
    rig.call('own_fact', hz)
    return rig.s01().real


@case
def s10_the_curve():
    """ne_curve against the model: random points, few and many, peaks, flat pieces, both ends; never past its two neighbors."""
    rnd = random.Random(10)
    rig = DRig()
    for _ in range(300):
        n = rnd.randrange(2, 11)
        x = sorted(rnd.sample(NODES, n))
        y = [u2f(f2u(rnd.choice((0.0, 1.0)) if rnd.random() < 0.2 else rnd.uniform(-1, 1))) for _ in x]
        at = u2f(f2u(rnd.choice([10.0, 2e5, float(rnd.choice(x))] + [math.exp(rnd.uniform(math.log(x[0]), math.log(x[-1]))) for _ in range(6)])))
        rig.wr(PAY, struct.pack('<%df' % n, *map(float, x)))
        rig.wr(PAY + 64, struct.pack('<%df' % n, *y))
        rig.fl(at)
        rig.call('ne_curve', PAY, PAY + 64, n)
        got, want = rig.s01().real, curve([float(k) for k in x], y, at)
        check(abs(got - want) < 1e-6, '%r %r at %g: %r, expected %r' % (x, y, at, got, want))
        k = max([j for j in range(n) if x[j] <= at] or [0])
        a, b = y[k], y[min(k + 1, n - 1)]
        check(min(a, b) - 1e-6 <= got <= max(a, b) + 1e-6, 'past a point')


@case
def s11_the_terms():
    """gc_term: at the ten frequencies what is kept, bit for bit; between them the equation and the curve at the frequency really
    made; a neighbor without the cell: none; too few for an equation: the curve alone; the frequency the generator makes of the
    ten is the one the code takes for it."""
    rnd = random.Random(11)
    rig = DRig()
    m = rig.m
    m.app_pages = m.app_pages | frozenset((FCAL, FCAL + 0x800))
    real = [made(rig, f) for f in NODES]
    check([f2u(a) for a in real] == [f2u(72e6 / 1040 if f == 69231 else float(f)) for f in NODES], 'made: %r' % real)
    V, I, masks, body = [], [], [], b''
    for f in NODES:
        x = f / 1e5
        V.append([complex(.04 * x * x * rnd.uniform(.5, 1) + rnd.uniform(-3e-4, 3e-4), .4 * x * rnd.uniform(.9, 1.1)) for _ in range(8)])
        I.append([complex(.02 * x * x * rnd.uniform(.5, 1) + rnd.uniform(-3e-4, 3e-4), .3 * x * rnd.uniform(.9, 1.1)) for _ in range(32)])
        if f == 1000:
            V[-1], I[-1] = [0j] * 8, [0j] * 32
        mk = [0xFFFFFFFF] * 8
        if f == 30000:
            mk[1] &= ~(1 << 9)
        if f in (20000, 30000, 50000, 69231):
            mk[2] &= ~(1 << 5)
        masks.append(mk)
        body += struct.pack('<I16f64f8I', f, *[k for z in V[-1] for k in (z.real, z.imag)], *[k for z in I[-1] for k in (z.real, z.imag)], *mk)
    rig.wr(PAY - 0x2000, body)
    check(rig.call('fc_store', PAY - 0x2000, len(body)) == 0, 'fc_store')
    f32 = lambda z: complex(u2f(f2u(z.real)), u2f(f2u(z.imag)))

    def term(c5, cell, hz):
        r = rig.call('gc_term', c5, cell, hz, PAY)
        return complex(*struct.unpack('<2f', rig.rd(PAY, 8))) if r else None
    worst = 0.0
    for c5, cell in ((0, 0), (3, 17), (7, 31), (1, 9), (2, 5), (4, 26)):
        has = [k for k in range(10) if masks[k][c5] >> cell & 1]
        y = [f32(V[k][c5]) - f32(I[k][cell]) for k in range(10)]
        for k, f in enumerate(NODES):
            check(term(c5, cell, f) == (f32(y[k]) if k in has else None), 'at %d Hz not what is kept' % f)
        for hz in (25, 60, 120, 333, 999, 2000, 5000, 12345, 15000, 25000, 40000, 60000, 69000, 71000, 85000, 99000):
            at = made(rig, hz)
            lo, hi = max(k for k in range(10) if real[k] <= at), min(k for k in range(10) if real[k] >= at)
            got = term(c5, cell, hz)
            if lo not in has or hi not in has:
                check(got is None, '%r at %d Hz: a neighbor is missing' % ((c5, cell), hz))
                continue
            x = [real[k] for k in has]
            want = complex(over(x, [y[k].real for k in has], at, (2, 3, 4)), over(x, [y[k].imag for k in has], at, (0, 1)))
            worst = max(worst, abs(got - want))
    check(worst < 1e-6, 'off by %.2e' % worst)
    NOTES.append('the terms between the ten: within %.1e of the model' % worst)


def main():
    names = sys.argv[1:]
    bad = 0
    for fn in CASES:
        if names and not any(fn.__name__.startswith(n) for n in names):
            continue
        t = time.time()
        try:
            fn()
            print('%-34s ok  (%.0f s)' % (fn.__name__, time.time() - t), flush=True)
        except AssertionError as e:
            bad += 1
            print('%-34s FAIL %s' % (fn.__name__, e), flush=True)
    for n in NOTES:
        print('  ' + n)
    print('test_own_store: %d failed' % bad)
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
