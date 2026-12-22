#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_fit.py - the amplitude fit on the meter (firmware/own/fit.s, idea 2 step 5), emulator
tests f01..f11. Sweep records are made from lyrc802's one-clip runs of 2026-12-15 (JSON files in
LC_AMP_DATA, default ~/projects/lc1020e/tools/ppm; the cases are skipped without them), written into
the record pool by the firmware (recs.s pool_begin / pool_put), then amp_fit_start, amp_save_start and
amp_step run until the fit is saved. The committed record's body is compared byte for byte with
tests/fit_model.py (its input: the records as recs.s pool_rdc gives them, the drift smoothed).

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_fit.py [case prefixes]
"""
import glob
import json
import math
import os
import re
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from unicorn.arm_const import UC_ARM_REG_R1  # noqa: E402
import test_own_ocal as O  # noqa: E402
from test_own_ocal import check, _equ, INC  # noqa: E402
import fit_model as M  # noqa: E402

DATA = os.environ.get('LC_AMP_DATA', os.path.expanduser('~/projects/lc1020e/tools/ppm'))
AMP_BASE, AMP_END = _equ('AMP_BASE', INC), _equ('AMP_END', INC)
FIT_RAM = _equ('FIT_RAM', INC)
V_CAL_COPY, V_PROBES = _equ('V_CAL_COPY', INC), _equ('V_PROBES', INC)
OWN_AMP = O.OWN_OCAL + 0x380
STG = _equ('OCAL_STG', INC)
AM_KEY, AM_ST, AM_WHY = 0x00, 0x04, 0x08
FT = dict(PASS=0x04, G=0x34, GK=0x38, RES=0x3C, LEN=0x44, P=0x140, FCK=0x10A0)
FCK_LEN = 4 + 8 * 16
AW_STOP, AW_FITOK, AW_FITNONE, AW_FITRDY = 2, 10, 11, 15
SPARE = _equ('SPARE_BASE', INC)
PAGES = frozenset(range(AMP_BASE, AMP_END, 0x800)) | frozenset(range(SPARE, 0x08062000, 0x800))
FCAL = _equ('FCAL_BASE', INC)
PHYS = {'10km': '10k', '10kmA': '10k'}
CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def sweep_records(fac=lambda first: first * 1.001, known=None, fac3=None, kcode=None):
    """The 2026-12-15 runs as sweep records: per physical part 1k, 10k, 100k, 100 Hz points (both
    channels 200..2047.5 counts, as the engine keeps), then its end record."""
    parts = {}
    for f in sorted(glob.glob(os.path.join(DATA, '2026-12-15-amp-*-fi*.json'))):
        m = re.search(r'amp-(\w+?)-fi(\d)(b?)\.json$', f)
        tag, fi = PHYS.get(m.group(1), m.group(1)), int(m.group(2))
        for c in json.load(open(f))['cells']:
            for p in c['points']:
                r = p['recs'][-1] if p['status'] == 'ok' else None
                if m.group(3) or (fi == 0 and abs(p['drive'] - 0.2) > 1e-6):
                    continue        # repeat runs out; 100 Hz: one 0.2 V point per cell (the engine)
                if r and 200.0 <= r['cv'] <= 2047.5 and 200.0 <= r['ci'] <= 2047.5:
                    parts.setdefault(tag, {}).setdefault((fi, m.group(3)), []).append((tuple(c['cell']), r))
    recs = []
    for pn, (tag, fs) in enumerate(sorted(parts.items())):
        first = None
        for key in sorted(fs, key=lambda k: ([2, 3, 4, 0].index(k[0]), k[1])):
            for (c5, c6, c8), r in fs[key]:
                recs.append((c5 | c6 << 3 | c8 << 6 | pn << 8 | key[0] << 16,
                             int(r['cv'] * 2 + 0.5) << 3 | int(r['ci'] * 2 + 0.5) << 19, M.f2u(r['re']), M.f2u(r['im'])))
                if first is None and key[0] == 2:
                    first = math.hypot(r['re'], r['im'])
        kv = known.get(pn, 0.0) if known else 0.0
        if fac3:                    # step 6: flags, readings at 10 kHz, 100 kHz, 100 Hz
            fl, r10, r100, r1 = fac3(pn, first)
            recs.append((fl | pn << 8 | 0xFF << 16 | 0xF1 << 24, M.f2u(r10), M.f2u(r100), M.f2u(r1)))
        kc = kcode.get(pn, 0) if kcode else 0     # 1.02.34: the tolerance code in flags bits 4..6
        recs.append((pn << 8 | kc << 20 | 0xF0 << 24, 0, M.f2u(fac(first)), M.f2u(kv)))
    return recs


def clip_table(cp=2.4e-12, rp=1.2e6, zs=0.02, th0=30.0):
    """A user table (0x5A0 bytes) as Kelvin clips would leave it: at every point the short zs at th0 and
    the open cp parallel rp (type 11 stored as |Zo| - |Zs|); references at their nominal values."""
    import cmath
    b = bytearray(0x5A0)
    for fi, f in enumerate((100.0, 120.0, 1e3, 1e4, 1e5)):
        zo = 1 / complex(1 / rp, 2 * math.pi * f * cp)
        for li in range(3):
            off = 0x90 * fi + 0x30 * li
            z = [zs] + [0.01 * 10 ** k for k in range(10)] + [abs(zo) - zs]
            th = [th0] + [0.0] * 10 + [math.degrees(cmath.phase(zo))]
            for t in range(12):
                struct.pack_into('<f', b, off + 4 * t, z[t])
                struct.pack_into('<f', b, off + 0x2D0 + 4 * t, th[t])
    return bytes(b)


class Rig:
    def __init__(self, recs, table=None):
        self.r = r = O.DRig()
        if table is not None:
            r.wr(V_CAL_COPY, table)
            r.wr(V_PROBES, 0)
        r.m.app_pages = r.m.app_pages | PAGES | frozenset((FCAL, FCAL + 0x800))
        part, new = None, 1
        for w in recs:                  # a copy per run of records of one part (its end record last)
            if part is None:
                part = w[0] >> 8 & 0xFF
                check(r.call('pool_begin', part, new) == 0, 'pool_begin part %d' % part)
                new = 0
            check(r.call('pool_put', *w) == 0, 'pool_put')
            if w[0] >> 24 == 0xF0:
                r.call('pool_end')
                part = None
        self.recs = []
        if recs:
            r.call('pool_scan')
            r.call('pool_rdrst')
            c = r.call('pool_first')
            while c:
                a = r.call('pool_rdc', c)
                c = r.m.uc.reg_read(UC_ARM_REG_R1)
                self.recs.append(struct.unpack('<4I', r.rd(a, 16)))

    def co_sets(self):
        """{fi: meas.s co_act of the 0.2 V entry} as fit_model.co_load gives it: None, or (Re Zs, Im Zs,
        Yo or None), read from the firmware itself."""
        from unicorn import arm_const as A
        r, out = self.r, {}
        reg = lambda k: M.u2f(r.m.uc.reg_read(getattr(A, 'UC_ARM_REG_S%d' % k)))
        for fi in (0, 2, 3, 4):
            r.m.uc.reg_write(A.UC_ARM_REG_R7, V_CAL_COPY + 0x90 * fi + 0x30)
            if not r.call('co_act'):
                out[fi] = None
                continue
            out[fi] = (reg(24), reg(25), (reg(26), reg(27)) if r.m.uc.reg_read(A.UC_ARM_REG_R8) else None)
        return out

    def ft(self, name):
        return self.r.rd(FIT_RAM + FT[name])

    def run(self, key_at=None, limit=20000, save=False):
        r = self.r
        check(r.call('amp_fit_start' if not save else 'amp_save_start') == 0, 'the fit or Save refused')
        for i in range(limit):
            if r.rd(OWN_AMP + AM_ST) == 0:
                return i
            if key_at is not None and i == key_at:
                r.wr(OWN_AMP + AM_KEY, 1)
            r.call('amp_step')
        raise AssertionError('the fit did not end in %d passes' % limit)


def full(recs, what, table=None):
    t = time.time()
    rig = Rig(recs, table)
    check(rig.r.rd(V_PROBES) != 1, '%s: the rig runs with the pointy probes (the model knows Kelvin only)' % what)
    model = M.fit(rig.recs, table=rig.r.rd(V_CAL_COPY, 0x5A0), cs=rig.co_sets())
    n = rig.run()
    why = rig.r.rd(OWN_AMP + AM_WHY)
    check(why in (AW_FITRDY, AW_FITRDY + 1), '%s: the fit ended %d' % (what, why))
    fck = rig.r.rd(FIT_RAM + FT['FCK'], FCK_LEN)
    check(M.u2f(rig.ft('G')) == model['g'] and rig.ft('GK') == model['gk'], '%s: gauge differs' % what)
    rig.run(save=True)
    why = rig.r.rd(OWN_AMP + AM_WHY)
    check(why == AW_FITOK, '%s: end %d, detail 0x%x' % (what, why, rig.ft('RES')))
    mb = model['body']
    ln = len(mb)
    body = rig.r.slot(0)[0x40:0x40 + ln]
    if body != mb:
        diff = [i for i in range(ln) if body[i] != mb[i]]
        raise AssertionError('%s: %d body bytes differ from the model, first at 0x%x (fw %s model %s)'
                             % (what, len(diff), diff[0], body[diff[0]:diff[0] + 8].hex(), mb[diff[0]:diff[0] + 8].hex()))
    check(fck == model['fck'], '%s: factory list differs:\n fw    %s\n model %s' % (what, fck.hex(), model['fck'].hex()))
    check(rig.r.ocs('GFREQ') & 0x3F == 0x3F, '%s: GAIN not in use after the commit (GFREQ 0x%x)' % (what, rig.r.ocs('GFREQ')))
    print('  %s: %d passes, gauge kind %d g %.6f, body %d bytes, %.1f s' % (what, n, model['gk'], model['g'], ln, time.time() - t))
    return rig, model


@case
def f01_factory_gauge():
    full(sweep_records(), 'G2 factory readings')


@case
def f02_known_value():
    full(sweep_records(known={2: 1000.0}), 'G3 known value 1k')


@case
def f03_nominal():
    full(sweep_records(fac=lambda first: 0.0), 'G1 nominal')


def fck_entries(b):
    return [struct.unpack('<4Bi', b[4 + 8 * i:12 + 8 * i]) for i in range(b[0])]


@case
def f06_factory_check():
    """Step 6: readings planted at 10 kHz / 100 kHz / 100 Hz (part 1 +13.3 % at 100 kHz, part 2's
    100 Hz with a GAIN applied); the list matches the model and holds the planted point."""
    def fac3(pn, first):
        return (4 if pn == 2 else 0, first * 1.0005, first * (1.133 if pn == 1 else 1.002), first * 0.9995)
    rig, model = full(sweep_records(fac3=fac3), 'step 6 factory readings')
    b = model['fck']
    ent = fck_entries(b)
    for e in ent:
        print('    fi %d point %d (%g Ohm) part %d parts %d: %+.2f %%' % (e[0], e[1], 0.01 * 10 ** (e[1] - 1), e[2], e[3], e[4] / 1e4))
    print('    checked %d, skipped %d' % (b[1], b[2]))
    check(b[2] == 1, 'one reading skipped (GAIN applied), got %d' % b[2])
    check(any(e[0] == 4 and e[2] == 1 and 120000 < e[4] < 145000 for e in ent), 'the +13.3 %% at 100 kHz is missing')


@case
def f07_weighted_known_values():
    """1.02.34: two known values, a 0.1 % part (code 1) and a 0.01 % part (code 4): the gauge is
    their 1 / u^2 weighted mean (weights 1 and 100), byte for byte as the model; a third value
    above 33 kOhm counts too (1.02.71: up to 2.42 MOhm)."""
    recs = sweep_records()
    firsts = {}
    for w in recs:
        if w[0] >> 24 not in (0xF0, 0xF1) and (w[0] >> 16) & 0xFF == 2:
            firsts.setdefault((w[0] >> 8) & 0xFF, math.hypot(M.u2f(w[2]), M.u2f(w[3])))
    near = lambda v: min(firsts, key=lambda p: abs(math.log(firsts[p] / v)))
    p1k, p10k = near(1000.0), near(10000.0)
    big = [p for p in firsts if firsts[p] > 34000.0]
    known = {p1k: firsts[p1k] * 1.0004, p10k: firsts[p10k] * 0.9998}
    if big:
        known[big[0]] = firsts[big[0]]
    rig, model = full(sweep_records(known=known, kcode={p1k: 1, p10k: 4}), 'G3 weighted 0.1 % + 0.01 %')
    check(model['gk'] == 3, 'gauge kind %d' % model['gk'])
    m2 = M.fit(sweep_records(known=known))       # both measured (code 0): equal weights
    check(model['g'] != m2['g'], 'the weights changed nothing')


@case
def f08_clips_taken_out():
    """1.02.36 fit_fix: with a clip table (short 0.02 ohm at 30 degrees, open 2.4 pF parallel 1.2 Mohm at
    every point) every row loses the term meas_comp adds back; the body equals the model's. Input check:
    the model's body differs from the one without the table (the term reaches the record), and the
    model's 100 kHz term on a 33 kohm point is a few % (the size seen on the meter's table)."""
    recs = sweep_records()
    tab = clip_table()
    m0 = M.fit(recs)
    m1 = M.fit(recs, table=tab)
    check(m0['body'] != m1['body'], 'f08: the table does not change the body (input)')
    fix = M.fixture(tab)
    t = fix(dict(fi=4, re=33000.0, im=0.0), 0, 0.0)
    b = 1 / abs(1 / complex(1 / 1.2e6, 2 * math.pi * 1e5 * 2.4e-12))   # |Yo|: the open as a capacitance
    want = 0.5 * math.log(1 + (33000.0 * b) ** 2)                        # (1.02.38 co_cap; short ~0)
    check(abs(t - want) < 2e-4, 'f08: 100 kHz term on 33 kohm %.5f, the capped open gives %.5f (input)' % (t, want))
    full(recs, 'G2 with a clip table', table=tab)


@case
def f09_open_as_capacitance():
    """1.02.38 co_cap: meas.s co_act of each 0.2 V entry, then co_cap: a clip table whose open is 2.4 pF
    parallel 1.2 Mohm (beyond 10 deg from a capacitance at every frequency) gives Yo = (0, |Yo|) exactly
    as fit_model.co_cap; a clean open (2.4 pF parallel 1e12) stays as co_load left it. meas_comp with the
    gain applied (ocal_gain_on patched to 1): a 31.5 kohm part seen through the short and the capped open
    reads 31.5 kohm at 0 deg (within 1e-5 / 0.001 deg); with the uncapped open it would read
    ~2.5 % high (input check)."""
    from unicorn import arm_const as A
    reg = lambda r, k: M.u2f(r.m.uc.reg_read(getattr(A, 'UC_ARM_REG_S%d' % k)))
    setr = lambda r, k, v: r.m.uc.reg_write(getattr(A, 'UC_ARM_REG_S%d' % k), M.f2u(v))
    for rp, capped in ((1.2e6, True), (1e12, False)):
        rig = Rig([], table=clip_table(rp=rp))
        r = rig.r
        for fi in (0, 2, 3, 4):
            r.m.uc.reg_write(A.UC_ARM_REG_R7, V_CAL_COPY + 0x90 * fi + 0x30)
            check(r.call('co_act') == 1, 'f09: co_act fi %d' % fi)
            check(r.m.uc.reg_read(A.UC_ARM_REG_R8) == 1, 'f09: open not usable fi %d' % fi)
            yo = (reg(r, 26), reg(r, 27))
            r.call('co_cap')
            got = (reg(r, 26), reg(r, 27))
            want = M.co_cap(yo)
            check(got == want, 'f09 rp %g fi %d: co_cap %r, model %r' % (rp, fi, got, want))
            check((got != yo) == capped, 'f09 rp %g fi %d: capped %s, expected %s' % (rp, fi, got != yo, capped))
    rig = Rig([], table=clip_table())
    r = rig.r
    r.wr(r.s['ocal_gain_on'] & ~1, struct.pack('<HH', 0x2001, 0x4770))   # movs r0, #1; bx lr
    w, R = 2 * math.pi * 1e5, 31500.0
    zs = 0.02 * complex(math.cos(math.radians(30)), math.sin(math.radians(30)))
    yo_raw = 1 / (1 / complex(1 / 1.2e6, w * 2.4e-12) - zs)
    yo = complex(0.0, abs(yo_raw))
    zm = zs + R / (1 + R * yo)
    r.m.uc.reg_write(A.UC_ARM_REG_R7, V_CAL_COPY + 0x90 * 4 + 0x30)
    setr(r, 16, zm.real); setr(r, 17, zm.imag)
    check(r.call('meas_comp') == 1, 'f09: meas_comp did not give a reading')
    zc, th = reg(r, 22), reg(r, 19)
    check(abs(zc / R - 1) < 1e-5 and abs(th) < 1e-3, 'f09: 31.5k through the capped open reads %.6g at %.4f deg' % (zc, th))
    old = (zm - zs) / (1 - (zm - zs) * yo_raw)
    check(abs(old) / R - 1 > 0.02, 'f09: the uncapped open would read %.6g (input)' % abs(old))


@case
def f10_redo_newer_copy():
    """A redone resistor: a 5 % off copy of part 0, then its good copy: only the newer one is used."""
    recs = sweep_records()
    own = [w for w in recs if w[0] >> 8 & 0xFF == 0]
    off = [w if w[0] >> 24 == 0xF0 else (w[0], w[1], M.f2u(M.u2f(w[2]) * 1.05), M.f2u(M.u2f(w[3]) * 1.05)) for w in own]
    plain = Rig(recs)
    want = M.fit(plain.recs, table=plain.r.rd(V_CAL_COPY, 0x5A0), cs=plain.co_sets())['body']
    _, model = full(off + recs, 'a redone part')
    check(model['body'] == want, 'the older copy changed the fit')


@case
def f11_large_parts_own_constant():
    """1.02.76: a part above 11 kOhm loses 10 % of |Z| and 0.2 rad at 100 kHz to its stray C: it goes into the
    part's own constant, the level curves and gains of the record stay as without it (before: into every
    cell's level curve)."""
    recs = sweep_records()
    firsts = {}
    for w in recs:
        if w[0] >> 24 < 0xF0 and w[0] >> 16 & 0xFF == 2:
            firsts.setdefault(w[0] >> 8 & 0xFF, math.hypot(M.u2f(w[2]), M.u2f(w[3])))
    big = max(firsts, key=firsts.get)
    check(firsts[big] > 11000.0, 'no part above 11 kOhm in the data')
    out = []
    for w in recs:
        if w[0] >> 24 < 0xF0 and w[0] >> 8 & 0xFF == big and w[0] >> 16 & 0xFF == 4:
            z = complex(M.u2f(w[2]), M.u2f(w[3])) * 0.9 * complex(math.cos(0.2), -math.sin(0.2))
            w = (w[0], w[1], M.f2u(z.real), M.f2u(z.imag))
        out.append(w)
    a, b = M.fit(recs), full(out, 'a large part with stray C')[1]
    for comp, lim in ((0, 2e-5), (1, 2e-3)):        # phase: points beyond 26 deg fall out, not the same rows
        for k in ('nu', 'z'):
            d = max(abs(x - y) for x, y in zip(a['sets'][(3, comp)][k], b['sets'][(3, comp)][k]))
            check(d < lim, 'comp %d %s moved by %.1e' % (comp, k, d))


@case
def f04_stop():
    rig = Rig(sweep_records())
    rig.run(key_at=40)
    check(rig.r.rd(OWN_AMP + AM_WHY) == AW_STOP, 'stop: end %d' % rig.r.rd(OWN_AMP + AM_WHY))
    check(rig.r.slot(0) == b'\xff' * len(rig.r.slot(0)) and rig.r.slot(1) == b'\xff' * len(rig.r.slot(1)),
          'stop: something was written')


@case
def f05_no_data():
    rig = Rig([])
    got = rig.r.call('amp_fit_start')
    check(got == 3 and rig.r.rd(OWN_AMP + AM_ST) == 0, 'no data: answer %d (AR_NONEW 3)' % got)


def main():
    if not glob.glob(os.path.join(DATA, '2026-12-15-amp-*-fi*.json')):
        print('test_own_fit: SKIP (no run data in %s)' % DATA)
        return 0
    want = sys.argv[1:]
    bad = 0
    for c in CASES:
        if want and not any(c.__name__.startswith(w) for w in want):
            continue
        try:
            c()
            print('%s: ok' % c.__name__)
        except AssertionError as e:
            bad += 1
            print('%s: FAIL %s' % (c.__name__, e))
    print('test_own_fit: %s' % ('FAIL' if bad else 'OK'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
