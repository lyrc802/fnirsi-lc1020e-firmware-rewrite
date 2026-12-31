#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_self.py - the self-calibration's fit on the meter (own/eng_self.c, fit.s, eng_cal.c), the built app in the emulator. A made-up meter with known errors (gains, roll-offs, delays, one bend, count
curves) reads five resistors 1 to 5 % off by its list (own/self_list.h) through eight frequencies; the readings go into the record pool, the app fits, saves, starts again, and must take those errors out
of other readings. No real meter's numbers. Cases: s01 fit, save, use; s02 a bad reading, and a resistor that does not fit; s03 the list; s04 an old run; s05 the DC offset: found, taken out of other readings; s06 a run without it, and a record stored before there was one stays good.
Run: PYTHONPATH=tests venv/bin/python tests/test_own_self.py [s01 ..]"""
import cmath, math, os, random, re, struct, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from unicorn import arm_const as A
import test_own_store as O
from test_own_store import check, _equ, INC
FIT_RAM, OWN_AMP, OWN_GC, GC_RAW = _equ('FIT_RAM', INC), O.OWN_AMP, O.OWN_GC if hasattr(O, 'OWN_GC') else None, _equ('GC_RAW', INC)
FACTORY = _equ('V_BLOCK', INC) + 4; FCAL = _equ('FCAL_BASE', INC); AM_KEY, AM_ST, AM_WHY, AM_SELFR = 0, 4, 8, _equ('AM_SELFR', INC)
PAGES = frozenset(range(_equ('AMP_BASE', INC), _equ('AMP_END', INC), 0x800)) | frozenset(range(_equ('SPARE_BASE', INC), 0x08062000, 0x800)) | frozenset((FCAL, FCAL + 0x800))
f2u = lambda x: struct.unpack('<I', struct.pack('<f', x))[0]; u2f = lambda x: struct.unpack('<f', struct.pack('<I', x))[0]
LAD = {0: .05, 3: .1, 6: .2, 8: .3, 11: .635, 13: 1.008}; FI = {20: 5, 50: 6, 100: 0, 1000: 2, 10000: 3, 20000: 7, 30000: 8, 50000: 9, 69231: 10, 100000: 4}; ORDER = (10000, 20000, 30000, 50000, 69231, 100000, 1000, 100, 50, 20)
LIST = [tuple(map(int, m)) for m in re.findall(r'S\((\d+), (\d+), (\d+), (\d+), (\d+)\)', open(os.path.join(HERE, '../firmware/own/self_list.h')).read())]
LDC = [tuple(map(int, m)) for m in re.findall(r'D\((\d+), (\d+), (\d+), (\d+), (\d+), (\d+)\)', open(os.path.join(HERE, '../firmware/own/self_list.h')).read())]; VDC = (0., .5, .2, .1)
NOM = (10., 1e3, 1e4, 1e5, 1e6)


class World:
    def __init__(self, seed=1):
        r = random.Random(seed); self.g = [(r.uniform(-4e-3, 4e-3), r.uniform(-.02, .02), r.uniform(-.05, .05)) for _ in range(40)]; self.ohm = [n * (1 + s * r.uniform(.01, .05)) for n, s in zip(NOM, (1, -1, 1, 1, -1))]
        self.r = r

    def err(self, f, c, v, i):
        """ln (read / true)"""
        g = f / 1e5; a, b = self.g[c[0]], self.g[8 + 8 * c[2] + c[1]]; u = math.log(max(i / 1746 / 2 ** c[1], .03) / .03) / math.log(1 / .03)
        k = lambda n, s: s * (min(max(n, 100), 1800) - 100) / 1700
        return complex(a[0] + b[0] + (a[1] + b[1]) * g * g + 5e-3 * u * u * (1 - .2 * g ** 1.5) + k(v, 6e-4) - k(i, 9e-4), (a[2] + b[2]) * g + 1e-3 * u)

    def dc(self, f, c, i, b):
        """ln: what b volts of DC at the range amplifier change (a made-up curve: a step near 0, then a slope; at 100 kHz less, in the highest range more; the angle a delay)"""
        a = 1.41421 * i / 1746 / 2 ** c[1]; g = f / 1e5; h = lambda v: -.0012 * math.log(1 + abs(v) / .02) - .008 * v; N = 200; m = 0.
        for n in range(N): x = math.sin(2 * math.pi * (n + .5) / N); m += 2 / N * x / a * (h(b + a * x) * (b + a * x) - h(a * x) * a * x)
        return complex(m * (1 + (.6 if c[2] == 3 else -.1) * g ** 3), -1.1 * m * g)

    def read(self, z, f, l, c, bias=0.):
        """counts of V and I, and the ohms read"""
        t = l / abs(z + 136); v, i = 1750 * t * abs(z) * 2 ** c[0], 174600 * t * 2 ** c[1] * 10 ** c[2]; return v, i, z * cmath.exp(self.err(f, c, v, i) + (self.dc(f, c, i, bias * 100 * 10 ** c[2] / (z.real + 136)) if bias else 0))

    def records(self, noise=2e-5, bad=None, part=None, ofs=True):
        o = []
        for p in range(5):
            R = self.ohm[p]
            for n, (q, k, *c) in enumerate(LIST):
                if q != p: continue
                for f in ORDER:
                    if p == 4 and f > 1e4: continue
                    z = R / (1 + 2j * math.pi * f * R * .31e-12); v, i, m = self.read(z, f, LAD[k], c); m *= 1 + self.r.gauss(0, noise) + 1j * self.r.gauss(0, noise)
                    if bad == (n, f): m *= 1.01
                    if part == p: m *= 1 + .004 * (-1) ** n
                    o.append((c[0] | c[1] << 3 | c[2] << 6 | p << 8 | FI[f] << 16 | k << 24 | 1 << 28, int(v * 2 + .5) << 3 | int(i * 2 + .5) << 19, f2u(m.real), f2u(m.imag)))
            for q, k, *c, b in LDC if ofs else ():
                for f, fi in ((1e5, 14), (1e4, 13), (1e3, 12)):
                    if q != p or p == 4 and f > 1e4: continue
                    z = R / (1 + 2j * math.pi * f * R * .31e-12); v, i, m = self.read(z, f, LAD[k], c, VDC[b]); m *= 1 + self.r.gauss(0, noise) + 1j * self.r.gauss(0, noise)
                    o.append((c[0] | c[1] << 3 | c[2] << 6 | p << 8 | fi << 16 | k << 24 | b - 1 << 28, int(v * 2 + .5) << 3 | int(i * 2 + .5) << 19, f2u(m.real), f2u(m.imag)))
            o.append((0x51 | p << 8 | 0x88 << 16 | 0xF0 << 24, 0, f2u(R), 0))
        return o

    def factory(self):
        """FNIRSI's table: its three references as this meter reads them in the gains 1-1"""
        b = bytearray(0x5A0)
        for fi, f in enumerate((100., 120., 1e3, 1e4, 1e5)):
            for li, l in enumerate((.1, .3, .6)):
                z = [0.] + [self.read(.01 * 10 ** k, 1000., l, (1, 1, max(0, min(3, k - 4))))[2].real if 5 <= k <= 7 else .01 * 10 ** k for k in range(10)] + [1 / (2 * math.pi * f * 2.35e-12)]
                for t, x in enumerate(z): struct.pack_into('<f', b, 0x90 * fi + 0x30 * li + 4 * t, x); struct.pack_into('<f', b, 0x90 * fi + 0x30 * li + 0x2D0 + 4 * t, -90. if t == 11 else 0.)
        return bytes(b)


class Rig:
    def __init__(self, recs, factory):
        self.r = r = O.DRig(); r.wr(FACTORY, factory); r.wr(_equ('V_CAL_COPY', INC), bytes(0x5A0)); r.m.app_pages = r.m.app_pages | PAGES; part, new = None, 1
        for w in recs:
            if part is None: part = w[0] >> 8 & 0xFF; check(r.call('pool_begin', part, new) == 0, 'pool_begin'); new = 0
            check(r.call('pool_put', *w) == 0, 'pool_put')
            if w[0] >> 24 == 0xF0: r.call('pool_end'); part = None

    def run(self, start='amp_fit_start'):
        r = self.r; a = r.call(start); n = 0; check(a == 0, '%s answers %r' % (start, a))
        while r.rd(OWN_AMP + AM_ST): r.call('amp_step'); n += 1; check(n < 5000, 'no end')
        return n, r.rd(OWN_AMP + AM_WHY)

    def gain(self, f, c, v, i, z, swing=None, bias=0., func=1):
        """gc_gain for a raw reading -> its factor, None = none"""
        r = self.r; g = O.GC['RAW'] if 'RAW' in O.GC else GCB + GC_RAW; e = lambda n: _equ(n, INC); s = swing or i
        r.wr(g + e('RW_C5'), struct.pack('<3B', *c)); r.wr(g + e('RW_AV'), struct.pack('<2f', v, i)); r.wr(g + e('RW_SI'), 0); r.wr(g + e('RW_MAX2'), struct.pack('<2H', int(2048 + s), int(2048 - s)))
        r.wr(_equ('V_FREQ', INC), int(f)); r.wr(_equ('V_BIAS', INC), f2u(bias)); r.wr(_equ('V_FUNC', INC), func); r.m.uc.reg_write(A.UC_ARM_REG_S0, f2u(z.real)); r.m.uc.reg_write(A.UC_ARM_REG_S1, f2u(z.imag)); y = _equ('PSRAM_BASE', INC)
        return complex(*struct.unpack('<2f', r.rd(y, 8))) if r.call('gc_gain', y) else None


GCB = next((getattr(O, n) for n in ('OWN_GC',) if hasattr(O, n)), None) or O.GC['REC']


def s01_fit_save_use():
    w = World(); t = time.time(); rig = Rig(w.records(), w.factory()); n, why = rig.run(); print('  fit: %d passes, end %d, %.0f s' % (n, why, time.time() - t)); check(why == 15, 'the fit ended %d' % why)
    check(rig.r.rd(OWN_AMP + AM_SELFR) == 0, 'in use before Save'); n, why = rig.run('amp_save_start'); check(why == 10, 'Save ended %d' % why); a = rig.r.rd(OWN_AMP + AM_SELFR); check(0x08064000 <= a < 0x08066000, 'kept at 0x%X' % a)
    rig.r.wr(OWN_AMP + AM_SELFR, 0); rig.r.call('gc_start'); check(rig.r.rd(OWN_AMP + AM_SELFR) == a, 'not found at a start'); b = rig.r.rd(a, 60); print('  record %d, k %.3f, left %.0f ppm, ohms off by ppm:' % (struct.unpack('<I', b[8:12])[0], u2f(struct.unpack('<I', b[20:24])[0]), 1e6 * struct.unpack('<f', b[24:28])[0]), ['%.0f' % (1e6 * (x / y - 1)) for x, y in zip(struct.unpack('<5f', b[28:48]), w.ohm)])
    E = []; r = random.Random(5); used = sorted({tuple(x[2:]) for x in LIST})
    while len(E) < 150:
        c = r.choice(used); f = r.choice((20, 37, 120, 600, 1000, 3000, 7000, 10000, 15000, 30000, 42000, 80000, 100000)); l = r.choice((.1, .3, .6, 1.)); z = 10 ** r.uniform(1, 6) * cmath.exp(-1j * r.uniform(0, math.pi / 2)); v, i, m = w.read(z, f, l, c)
        if c[2] == 3 and c[1] > 3 and f > 1e4 or not (150 < min(v, i) and max(v, i) < 1750): continue
        g = rig.gain(f, c, v, i, m); check(g is not None, 'no correction in %r at %d Hz' % (c, f)); e = cmath.log(m * g / z); E.append((abs(e.real), abs(e.imag), f, c, round(v), round(i)))
    s = sorted(x[0] for x in E); p = sorted(x[1] for x in E); print('  150 other readings: size middle %.0f, 95 %% %.0f, worst %.0f ppm; angle worst %.4f deg; %r' % (1e6 * s[75], 1e6 * s[142], 1e6 * s[-1], math.degrees(p[-1]), max(E)[2:])); check(s[142] < 3e-4 and s[-1] < 1e-3 and p[-1] < 2e-3, 'too far off')


def s02_bad_ones():
    w = World(2); n = next(j for j, x in enumerate(LIST) if x[0] == 1); rig = Rig(w.records(bad=(n, 20000)), w.factory()); _, why = rig.run(); check(why == 15, 'one bad reading: end %d' % why)
    w = World(2); rig = Rig(w.records(part=3), w.factory()); _, why = rig.run(); res = rig.r.rd(FIT_RAM + 0x3C); print('  a resistor that jumps: end %d, detail 0x%X' % (why, res)); check(why == 16 and res == 0x103, 'not named')


def s03_list():
    for p, k, *c in LIST:
        v, i, _ = World().read(NOM[p], 1000., LAD[k], c); check(200 < min(v, i) / 1.1 and max(v, i) * 1.1 < 1900, 'part %d step %d %r: %d %d counts' % (p, k, c, v, i))
    check([x[0] for x in LIST] == sorted(x[0] for x in LIST) and len(set(LIST)) == len(LIST), 'the order'); print('  %d settings' % len(LIST))


def s04_old_run():
    w = World(); rig = Rig([(x[0] & ~0xFF, *x[1:]) if x[0] >> 24 == 0xF0 else x for x in w.records()], w.factory()); check(rig.r.call('amp_fit_start') == 3 and rig.r.rd(OWN_AMP + AM_ST) == 0, 'an old run is fitted')


def s05_offset():
    w = World(3); rig = Rig(w.records(), w.factory()); n, why = rig.run(); check(why == 15, 'the fit ended %d' % why); _, why = rig.run('amp_save_start'); check(why == 10, 'Save ended %d' % why); a = rig.r.rd(OWN_AMP + AM_SELFR); at = a + 60 + 4 * (2 * 40 * 10 + 2 * 34) - 12
    q = a + 28 + 20 + 4 * (2 * 40 * 10 + 2 * 34); has, left = struct.unpack('<If', rig.r.rd(q, 8)); print('  offset found %d, left %.0f ppm' % (has, 1e6 * left)); check(has == 1, 'no offset found'); r = random.Random(7); used = sorted({tuple(x[2:]) for x in LIST}); E = []; F = []
    while len(E) < 150:
        c = r.choice(used); f = r.choice((20, 120, 1000, 3000, 10000, 30000, 60000, 100000)); l = r.choice((.05, .1, .2, .3, .35)); z = complex(10 ** r.uniform(.5, 6)); b = .5 * 100 * 10 ** c[2] / (z.real + 136); v, i, m = w.read(z, f, l, c, .5)
        if c[2] == 3 and c[1] > 3 and f > 1e4 or b > 1.2 or b < .004 or b + 1.4142 * l * 100 * 10 ** c[2] / (z.real + 136) > 1.5 or not (150 < min(v, i) and max(v, i) < 1750): continue
        g = rig.gain(f, c, v, i, m, bias=.5); e = cmath.log(m * g / z); E.append((abs(e.real), abs(e.imag), f, c, l, round(b, 3))); F.append(abs(w.dc(f, c, i, b)))
    s = sorted(x[0] for x in E); print('  150 readings with 0.5 V (it changes them by %.0f ppm in the middle): size middle %.0f, 95 %% %.0f, worst %.0f ppm; angle worst %.4f deg; %r' % (1e6 * sorted(F)[75], 1e6 * s[75], 1e6 * s[142], 1e6 * s[-1], math.degrees(max(x[1] for x in E)), max(E)[2:])); check(s[142] < 5e-4 and s[-1] < 1e-3, 'too far off')
    z = -1j * 1e4; c = (1, 1, 2); v, i, m = w.read(z, 1000., .3, c); g = [rig.gain(1000, c, v, i, m, bias=b, func=2) for b in (0., .5)]; check(abs(g[0] - g[1]) < 1e-7, 'a capacitor is changed by the offset')


def s06_before_the_offset():
    """a run without offset readings, and a record stored before there was an offset in it (SLF1)"""
    w = World(3); rig = Rig(w.records(ofs=False), w.factory()); _, why = rig.run(); check(why == 15, 'without offset readings: end %d' % why); rig.run('amp_save_start'); a = rig.r.rd(OWN_AMP + AM_SELFR); L = 48 + 4 * (2 * 40 * 10 + 2 * 34)
    check(rig.r.rd(a + L) == 0, 'an offset found without readings'); c = (1, 1, 2); v, i, m = w.read(1e4 + 0j, 1000., .3, c); g0 = rig.gain(1000, c, v, i, m)
    b = b'SLF2'; rig.r.m.flash[a - 0x08000000:a - 0x08000000 + 4] = b; rig.r.wr(OWN_AMP + AM_SELFR, 0); rig.r.call('ne_self_load'); check(rig.r.rd(OWN_AMP + AM_SELFR) != a, 'a record of eight frequencies is read as one of ten')


if __name__ == '__main__':
    bad = 0
    for n, f in sorted((n, f) for n, f in globals().items() if re.match(r's\d\d_', n)):
        if sys.argv[1:] and not any(n.startswith(a) for a in sys.argv[1:]): continue
        try: f(); print('ok  ', n, flush=True)
        except AssertionError as e: bad += 1; print('FAIL', n, e, flush=True)
    sys.exit(bad)
