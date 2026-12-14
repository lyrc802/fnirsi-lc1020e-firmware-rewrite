# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_view.py - own/view.s (the one-reading screen) and the display digit rules of own/fmt.s.

Checks, in a stopped own_rig (test_own_measure), calling the functions of the built image:
  - the RANGE part lists vl_c / vl_esr / vl_d / vl_l: names of the font 0x0802ce5c only and at most
    70 px wide (the RANGE field), frequency / level / bias / circuit values of the meter's lists,
    bias only with level 0.2 V or below, AUTO with F_ONLYR last in the C lists (which start with ELCO); vl_l's AUTO first, at 10 kHz;
  - the display texts (MF_DISP 1, as own_dfmt_* format a row): C in units of 1 .. 999 (uF up to 9999),
    4 digits; D 3 decimals; Q 1 decimal below 100, none from 100; theta 0.1 degree; R 4 digits; a whole
    number gets a blank after it (fmt_pad). USB texts (MF_DISP 0) keep 19,999 counts;
  - vw_limit: Low ESR against the fitted Panasonic FC model (view.s header) within 3 % on and between the
    grid; Standard = max(k / C, Low ESR) and never below the Peak typical table; vw_hest by grade;
  - vw_band: the frequency for a C;
  - the health check: vw_dlimit (D limits by type / voltage / C), vw_hfreq0, vw_hjudge (ESR / D / C
    verdict), vw_hsignal (LED and beeps); the window titles fit.

Usage: venv/bin/python -I tests/test_own_view.py   (from the repository root; needs unicorn)
"""
import math, os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn.arm_const import UC_ARM_REG_S0

OWN_FUNC = 0x20018000 + 0x5DE0
MF_DISP = 0xBC
OWN_PICK = 0x20018000 + 0x4800
VW_HC, VW_HV = 0x34, 0x38
TXT, UNIT, IDX = 0x20014400, 0x20014410, 0x20014418
APP = 0x08006000

fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def u2f(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


rig = M.own_rig(DutSource('C', 1e-7))
rig.run(0.5)
uc = rig.m.uc


def call(name, *regs, s0=None):
    """name(r0..r3) with s0 set; returns (r0, s0 bits); the CPU context restored."""
    ctx = uc.context_save()
    if s0 is not None:
        uc.reg_write(UC_ARM_REG_S0, f2u(s0))
    r = rig.m.call(rig.s[name], *regs)
    s = uc.reg_read(UC_ARM_REG_S0)
    end = rig.m.st['end']
    uc.context_restore(ctx)
    check(end == 'return', '%s did not return: %r' % (name, end))
    rig.m.st['end'] = None
    return r, s


def wr(a, v):
    uc.mem_write(a, struct.pack('<I', v & 0xFFFFFFFF))


def rdw(a):
    return struct.unpack('<I', bytes(uc.mem_read(a, 4)))[0]


V_SBEEP, SB_MAINS50 = 0x20001180, 0x20
# The checks below were written for 120 Hz; since v1.02.18 the default (60 Hz mains) is 100 Hz, so they run
# with the 50 Hz mains setting; the default is checked at the end ("mains 60 Hz").
wr(V_SBEEP, rdw(V_SBEEP) | SB_MAINS50)


def cstr(a, n=16):
    return bytes(uc.mem_read(a, n)).split(b'\0')[0].decode('latin-1')


# ------------------------------------------------------------------ the part lists
img = open(os.path.join(os.path.dirname(M.__file__), '..', 'firmware', 'build', 'own', 'APP_OWN.bin'), 'rb').read()
VDIR = os.path.join(os.path.dirname(M.__file__), '..', 'firmware', 'assets', 'vendor')
CMAP = bytes([0x0A, 0x00]) + open(os.path.join(VDIR, '0802c702.bin'), 'rb').read()
GLY = open(os.path.join(VDIR, '0802c2a4.bin'), 'rb').read()
GID = {}
for _i in range(1, 6):                    # the type-2 ASCII ranges of the font 0x0802ce5c
    _st, _ln, _g0 = struct.unpack('<IHH', CMAP[_i * 20:_i * 20 + 8])
    for _k in range(_ln):
        GID[chr(_st + _k)] = _g0 + _k
GID.update({' ': 2, '%': 3})               # range 0 (sparse): newline, space, % = glyphs 1..3


def iw(a):
    return struct.unpack('<I', img[a - APP:a - APP + 4])[0]


def istr(a):
    o = a - APP
    return img[o:img.index(b'\0', o)].decode()


def width(t):
    return sum((struct.unpack('<I', GLY[GID[c] * 8:GID[c] * 8 + 4])[0] >> 20) / 16 for c in t)


LEVELS = {0x3E4CCCCD: 0.2, 0x3F19999A: 0.6}
for name in ('vl_c', 'vl_esr', 'vl_d', 'vl_l', 'vl_health'):
    a = rig.s[name]
    n = iw(a)
    check(2 <= n <= 6, '%s: %d items' % (name, n))
    check(name != 'vl_health' or all(iw(a + 4 + 24 * k + 20) == 4 for k in range(n)), 'vl_health: F_HEALTH on every item')
    for i in range(n):
        it = a + 4 + 24 * i
        nm, hz, lv, bs, ci, fl = (iw(it + 4 * k) for k in range(6))
        t = istr(nm)
        check(all(c in GID for c in t), '%s[%d] chars %r' % (name, i, t))
        check(width(t) <= 70, '%s[%d] %r %.0f px' % (name, i, t, width(t)))
        if t == 'AUTO' and name != 'vl_l':
            check(fl == 1 and i == n - 1, '%s[%d] AUTO: only the range, last' % (name, i))
            continue
        if name == 'vl_l' and i == 0:          # L AUTO: the rough reading at 10 kHz (vw_lfind)
            check(t == 'AUTO' and hz == 10000 and fl == 0, 'vl_l[0] AUTO at 10 kHz')
            continue
        check(i > 0 or name == 'vl_l' or t == 'ELCO', '%s: ELCO first' % name)
        check(fl & 1 == 0, '%s[%d] F_ONLYR on a real item' % (name, i))
        check(hz in (100, 120, 1000, 10000, 100000) or (hz == 0 and fl & 2), '%s[%d] Hz %d' % (name, i, hz))
        check(lv in LEVELS, '%s[%d] level %#x' % (name, i, lv))
        check(bs in (0, 0x3F000000), '%s[%d] bias %#x' % (name, i, bs))
        check(bs == 0 or LEVELS.get(lv) == 0.2, '%s[%d] bias with level %#x' % (name, i, lv))
        check(ci in (0, 1, 2), '%s[%d] circuit %d' % (name, i, ci))
check(width('MANUAL') <= 70, 'MANUAL width')
for k in range(6):                        # the window titles: 300 px window, 10 px margins
    t = istr(iw(rig.s['vw_wtitles'] + 4 * k))
    check(all(c in GID for c in t) and width(t) <= 280, 'title %r' % t)
for t in ('max ESR 0.332O est.  D 0.240', 'max ESR 234.0O est.  D 0.240', 'ESR 9999%  D 9999%  C -100%',
          'max D 0.025 est.', 'Rated voltage  [450] V  Standard', 'Rated voltage  450 V  [Standard]',
          'Rated voltage  450 V  [Low ESR]', '9999 uF 450 V Low ESR'):   # line 2, O for ohm
    check(width(t) <= 300, 'line 2 %r %.0f px' % (t, width(t)))

# ------------------------------------------------------------------ display texts
wr(0x200011EC, 0)                         # series values
wr(0x20001144, 1000)                      # 1 kHz


def disp(fn, v, on=1):
    wr(OWN_FUNC + MF_DISP, on)
    uc.mem_write(TXT, bytes(24))
    call(fn, TXT, UNIT, IDX, s0=v)
    wr(OWN_FUNC + MF_DISP, 0)
    return cstr(TXT), cstr(UNIT)


C_CASES = [(0.0473, '47.3', 'pF'), (0.5, '500.0', 'pF'), (0.99994, '999.9', 'pF'), (1.0, '1.000', 'nF'),
           (99.99, '99.99', 'nF'), (100.0, '100.0', 'nF'), (999.9, '999.9', 'nF'), (1000.0, '1.000', 'uF'),
           (47000.0, '47.00', 'uF'), (100030.0, '100.0', 'uF'), (999940.0, '999.9', 'uF'),
           (1.0e6, '1000 ', 'uF'), (4.7e6, '4700 ', 'uF'), (9.9994e6, '9999 ', 'uF'), (1.0e7, '10.00', 'mF')]
for v, want, unit in C_CASES:
    got = disp('own_fmt_c', v)
    check(got == (want, unit), 'C %g nF: %r, want %r' % (v, got, (want, unit)))
for fn, v, want in [('own_fmt_q', 14.553, '14.6'), ('own_fmt_q', 99.94, '99.9'), ('own_fmt_q', 230.4, '230 '),
                    ('own_fmt_d', 0.0691, '0.069'), ('own_fmt_d', 1.2345, '1.235'), ('own_fmt_th', -89.73, '-89.7'),
                    ('own_fmt_r', 47.003, '47.00'), ('own_fmt_r', 1234.5, '1.235')]:
    got = disp(fn, v)[0]
    check(got == want, '%s %g: %r, want %r' % (fn, v, got, want))
# USB (MF_DISP 0): the 19,999-count texts as before
for fn, v, want in [('own_fmt_c', 100030.0, '100.03'), ('own_fmt_q', 14.553, '14.553'), ('own_fmt_d', 0.0691, '0.0691')]:
    got = disp(fn, v, on=0)[0]
    check(got == want, 'USB %s %g: %r, want %r' % (fn, v, got, want))

# ------------------------------------------------------------------ the ESR limit
VOLTS = [6.3, 10, 16, 25, 35, 50, 63, 100, 160, 200, 250, 350, 400, 450]


def zmodel(c, v):
    lc = math.log(c)
    z = math.exp(4.26101 - 0.99208 * lc - 0.42256 * math.log(min(v, 100)) + 0.0177476 * lc * lc)
    return z * (v / 100) ** 0.5 if v > 100 else z


VW_HGR = 0x100                                  # (0x1EC is the checker's block since v1.02.x)
KSTD = [234, 200, 165, 140, 113, 101, 94, 87, 80, 73, 66, 66, 66, 66]    # Standard: ESR = k / C
PEAK = {10: [20, 16, 14, 11, 9.3, 7.7, 6.3], 22: [9, 7.5, 6.2, 5.1, 4.2, 3.5, 2.9],     # Peak Atlas typical
        47: [4.2, 3.5, 2.9, 2.4, 2.0, 1.6, 1.4], 100: [2.0, 1.6, 1.4, 1.1, .93, .77, .63],   # ESR, 10 16 25 35
        220: [.9, .75, .62, .51, .42, .35, .29], 470: [.42, .35, .29, .24, .2, .16, .13],    # 63 160 250 V
        1000: [.2, .16, .14, .11, .09, .08, .06]}
for c in (1, 3, 10, 33, 100, 150, 330, 1000, 1500, 3300, 6800, 9999):
    for k, v in enumerate(VOLTS):
        wr(OWN_PICK + VW_HC, c)
        wr(OWN_PICK + VW_HV, k)
        wr(OWN_PICK + VW_HGR, 1)                # Low ESR: the Panasonic FC fit
        z = u2f(call('vw_limit')[1])
        m = zmodel(c, v)
        check(abs(z / m - 1) < 0.03, 'limit %d uF %g V: %.4g, model %.4g' % (c, v, z, m))
        wr(OWN_PICK + VW_HGR, 0)                # Standard: k / C, never below Low ESR
        zs = u2f(call('vw_limit')[1])
        want = max(KSTD[k] / c, z)
        check(abs(zs / want - 1) < 1e-4, 'Standard limit %d uF %g V: %.4g, want %.4g' % (c, v, zs, want))
# Standard: never below the Peak typical value (no ordinary part called BAD at its typical ESR)
for c, row in PEAK.items():
    for v, typ in zip((10, 16, 25, 35, 63, 160, 250), row):
        wr(OWN_PICK + VW_HC, c)
        wr(OWN_PICK + VW_HV, VOLTS.index(v))
        zs = u2f(call('vw_limit')[1])
        check(zs >= typ * 0.995, 'Standard %d uF %g V: limit %.3g below Peak %.3g' % (c, v, zs, typ))
# est.: Standard at 6.3 V and above 250 V; Low ESR above 100 V
wr(OWN_PICK + 0x04, 0)
for g in (0, 1):
    wr(OWN_PICK + VW_HGR, g)
    for k, v in enumerate(VOLTS):
        wr(OWN_PICK + VW_HV, k)
        want = (v == 6.3 or v > 250) if g == 0 else v > 100
        check(call('vw_hest')[0] == want, 'est. grade %d %g V: want %r' % (g, v, want))
wr(OWN_PICK + VW_HGR, 0)
for c, f in [(0.05, 100000), (0.0999, 100000), (0.1, 100000), (0.99, 100000), (1.0, 1000), (9999.0, 1000),
             (10000.0, 120), (1e6, 120)]:
    got = call('vw_band', s0=c)[0]
    check(got == f, 'band %g nF: %d, want %d' % (c, got, f))

# ------------------------------------------------------------------ the health check
MF_LED, MF_BEEPN, MF_LEDT = 0x70, 0x74, 0xC8
VW_CH, VW_HU = 0x04, 0x104
VW_HESR, VW_HD, VW_HCM, VW_HVER, VW_HPE, VW_HPD, VW_HPC = 0x124, 0x128, 0x12C, 0x130, 0x134, 0x138, 0x13C
VI = {v: k for k, v in enumerate(VOLTS)}


def hset(t, c, unit, v):
    wr(OWN_PICK + VW_CH, t)
    wr(OWN_PICK + VW_HC, c)
    wr(OWN_PICK + VW_HU, unit)
    wr(OWN_PICK + VW_HV, VI[v])


# D limits: type, C, unit (0 uF, 1 nF, 2 pF), V -> limit
for t, c, u, v, want in [(0, 82, 0, 200, 0.150), (0, 100, 0, 16, 0.160), (0, 2200, 0, 16, 0.184), (0, 1000, 0, 6.3, 0.22),
                         (0, 10, 0, 450, 0.24), (0, 47, 0, 63, 0.09), (1, 1, 0, 16, 0.06), (1, 33, 0, 10, 0.10),
                         (1, 100, 0, 16, 0.15), (1, 470, 0, 10, 0.30), (2, 10, 0, 6.3, 0.10), (2, 100, 1, 6.3, 0.05),
                         (2, 100, 1, 16, 0.035), (2, 100, 1, 50, 0.025), (3, 100, 2, 50, 0.005), (4, 1, 0, 400, 0.005),
                         (5, 470, 1, 100, 0.010)]:
    hset(t, c, u, v)
    got = u2f(call('vw_dlimit')[1])
    check(abs(got - want) < 1e-5, 'D limit type %d %d/%d %g V: %.4f, want %.4f' % (t, c, u, v, got, want))
# the voltage is asked only where a limit uses it: ELCO, X7R
for t, want in enumerate([1, 2, 1, 0, 0, 0]):     # 2: the case (TANTAL)
    wr(OWN_PICK + VW_CH, t)
    check(call('vw_needv')[0] == want, 'type %d voltage used: want %d' % (t, want))
# first frequency: ELCO 100 kHz, TANTAL 120 Hz, the others by the C set
for t, c, u, want in [(0, 82, 0, 100000), (1, 10, 0, 100000), (2, 100, 1, 1000), (3, 220, 2, 100000), (3, 47, 2, 100000),
                      (4, 22, 0, 120), (5, 470, 1, 1000)]:
    hset(t, c, u, 16)
    got = call('vw_hfreq0')[0]
    check(got == want, 'first frequency type %d %d/%d: %d, want %d' % (t, c, u, got, want))
# the verdict: ESR % (ELCO), D %, C deviation %, worst class
for t, c, u, v, esr, d, cm, want in [
        (0, 82, 0, 200, 0.23, 0.0344, 80000.0, (round(23 / zmodel(82, 200)), 23, -2, 1)),   # the owner's 82 uF / 200 V
        (0, 82, 0, 200, 0.23, 0.0344, 60000.0, (None, 23, -27, 2)),
        (0, 82, 0, 200, 0.23, 0.0344, 50000.0, (None, 23, -39, 3)),
        (0, 82, 0, 200, 0.23, 0.40, 80000.0, (None, 267, -2, 3)),
        (0, 82, 0, 200, 0.23, 0.0344, 110000.0, (None, 23, 34, 2)),
        (0, 82, 0, 200, 0.60, 0.0344, 80000.0, (None, 23, -2, 3)),
        (2, 100, 1, 50, 0, 0.01, 104.0, (None, 40, 4, 1)),
        (2, 100, 1, 50, 0, 0.04, 104.0, (None, 160, 4, 2)),
        (3, 100, 2, 50, 0, 0.0004, 0.096, (None, 8, -4, 1)),
        (3, 100, 2, 50, 0, 0.0004, 0.092, (None, 8, -8, 2)),
        (4, 1, 0, 400, 0, 0.0003, float('nan'), (None, 6, -100, 3))]:
    hset(t, c, u, v)
    wr(OWN_PICK + VW_HGR, 1)                        # Low ESR (zmodel)
    wr(OWN_PICK + VW_HESR, f2u(esr))
    wr(OWN_PICK + VW_HD, f2u(d))
    wr(OWN_PICK + VW_HCM, f2u(cm))
    call('vw_hjudge')
    pe, pd = rdw(OWN_PICK + VW_HPE), rdw(OWN_PICK + VW_HPD)
    pc = struct.unpack('<i', struct.pack('<I', rdw(OWN_PICK + VW_HPC)))[0]
    ver = rdw(OWN_PICK + VW_HVER)
    ok = (want[0] is None or t != 0 or abs(pe - want[0]) <= 3) and abs(pd - want[1]) <= 1 and pc == want[2] and ver == want[3]
    check(ok, 'judge type %d C %g D %g ESR %g: ESR %d%% D %d%% C %d%% class %d, want %r' % (t, cm, d, esr, pe, pd, pc, ver, want))
wr(OWN_PICK + VW_HGR, 0)
# Standard: 100 uF 25 V, k 140 -> limit 1.40 ohm: 1.0 GOOD, 2.5 CHECK, 3.0 BAD (Low ESR would say BAD at 1.0)
for esr, pe, ver in [(1.0, 71, 1), (2.5, 179, 2), (3.0, 214, 3)]:
    hset(0, 100, 0, 25)
    wr(OWN_PICK + VW_HESR, f2u(esr)); wr(OWN_PICK + VW_HD, f2u(0.05)); wr(OWN_PICK + VW_HCM, f2u(100000.0))
    call('vw_hjudge')
    got = (rdw(OWN_PICK + VW_HPE), rdw(OWN_PICK + VW_HVER))
    check(abs(got[0] - pe) <= 1 and got[1] == ver, 'Standard 100 uF 25 V ESR %g: %r, want %r' % (esr, got, (pe, ver)))
# the steps by type and C (vw_hplan): 1 ESR, 2 C/D, 3 leak, 4 D at 10 kHz
for t, c, u, want in [(0, 82, 0, [1, 2]), (1, 10, 0, [1, 2]), (2, 47, 1, [2]), (2, 100, 1, [2, 3]), (2, 22, 0, [2, 3]),
                      (3, 100, 2, [2]), (4, 470, 2, [2]), (4, 2200, 2, [2, 4]), (4, 470, 1, [2, 3, 4]), (5, 22, 0, [2, 3])]:
    hset(t, c, u, 16)
    call('vw_hplan')
    got = list(bytes(uc.mem_read(OWN_PICK + 0x70, 4))).copy()
    got = got[:got.index(0)]
    check(got == want, 'steps type %d %d/%d: %r, want %r' % (t, c, u, got, want))
# tantalum ESR limit by case (tan_tab, KYOCERA AVX TAJ fits): C uF, case -> ohm
for c, case, want in [(10, 1, 6.0), (100, 2, 2.22), (100, 4, 1.512), (10, 0, 6.14), (100, 6, 0.1611)]:
    hset(1, c, 0, 16)
    wr(OWN_PICK + 0x18, case)
    got = u2f(call('vw_limit')[1])
    check(abs(got / want - 1) < 0.03, 'tantalum ESR limit %g uF case %d: %.3f, want %.3f' % (c, case, got, want))
wr(OWN_PICK + 0x18, 0)
# leak (D rise at 120 Hz) and D at 10 kHz: PET 220 nF, C/D at 1 kHz
hset(5, 220, 1, 16)
call('vw_hplan')
wr(OWN_PICK + VW_HD, f2u(0.005)); wr(OWN_PICK + VW_HCM, f2u(225.0))
for dl, dh, want in [(0.006, 0.010, (10, 67, 1)), (0.030, 0.010, (250, 67, 3)), (0.006, 0.025, (10, 167, 2))]:
    wr(OWN_PICK + 0x20, f2u(dl)); wr(OWN_PICK + 0x24, f2u(dh))
    call('vw_hjudge')
    got = (rdw(OWN_PICK + 0x28), rdw(OWN_PICK + 0x2C), rdw(OWN_PICK + VW_HVER))
    check(got == want, 'PET leak %g / 10 kHz %g: %r, want %r' % (dl, dh, got, want))
    order = list(bytes(uc.mem_read(OWN_PICK + 0x79, 6)))
    check(order[5] == 4 and sorted(order[:4]) == [0, 2, 3, 4], 'PET pages %r' % order)
# the page texts fit (300 px) and use only the font's characters
for name in ('vt_xok', 'vt_xclo', 'vt_xchi', 'vt_xesr', 'vt_xd', 'vt_xleak', 'vt_xhf', 'vt_xest', 'vt_xcase'):
    for line in istr(rig.s[name]).split('\n'):
        check(all(ch in GID for ch in line) and width(line) <= 300, '%s line %r %.0f px' % (name, line, width(line)))
hset(0, 0, 0, 6.3)
wr(OWN_PICK + VW_CH, 0)
# the signal: LED level and beeps by class
for cls, led, beeps in [(1, 1, 1), (2, 3, 1), (3, 2, 2)]:
    wr(OWN_FUNC + MF_LED, 0)
    wr(OWN_FUNC + MF_BEEPN, 0)
    call('vw_hsignal', cls)
    check(rdw(OWN_FUNC + MF_LED) == led and rdw(OWN_FUNC + MF_BEEPN) == beeps,
          'class %d: LED %d beeps %d, want %d %d' % (cls, rdw(OWN_FUNC + MF_LED), rdw(OWN_FUNC + MF_BEEPN), led, beeps))
    check(rdw(OWN_FUNC + MF_LEDT) & 1, 'class %d: LED timer set' % cls)
call('own_beep', 0)                                 # (leave the beeper as found)

# meas.s own_fplan / own_fcal and the custom frequency: tests/test_own_freq.py

# save.s stage_freq_fix: no saved copy holds 60 Hz or a custom frequency (60 -> 100, other -> 1000)
STAGE_FREQ = 0x20018000 + 0x2400 + 0xBC8
for f, want in ((60, 100), (100, 100), (120, 120), (1000, 1000), (10000, 10000), (100000, 100000),
                (20, 1000), (1325, 1000), (50000, 1000), (200000, 1000)):
    wr(STAGE_FREQ, f)
    call('stage_freq_fix')
    check(rdw(STAGE_FREQ) == want, 'stage_freq_fix(%d) -> %d, expected %d' % (f, rdw(STAGE_FREQ), want))

# mains 60 Hz (the default): 100 Hz instead of 120 Hz; D at 100 Hz is judged against limit / 1.2
wr(V_SBEEP, rdw(V_SBEEP) & ~SB_MAINS50)
for c, f in [(10000.0, 100), (1e6, 100), (100.0, 1000)]:
    got = call('vw_band', s0=c)[0]
    check(got == f, 'mains 60 Hz band %g nF: %d, want %d' % (c, got, f))
for t, c, u, v, want in [(0, 82, 0, 200, 0.150), (0, 100, 0, 16, 0.160), (1, 33, 0, 10, 0.10), (2, 10, 0, 6.3, 0.10),
                         (3, 100, 2, 50, 0.005)]:
    hset(t, c, u, v)
    got = u2f(call('vw_dlimit')[1])
    w = want / 1.2 if t in (0, 1, 2) else want        # ELCO / TANTAL / X7R: D at 100 Hz; the others keep theirs
    check(abs(got - w) < 1e-5, 'mains 60 Hz D limit type %d: %.4f, want %.4f' % (t, got, w))
hset(4, 22, 0, 16)
got = call('vw_hfreq0')[0]
check(got == 100, 'mains 60 Hz first frequency type 4: %d, want 100' % got)
wr(V_SBEEP, rdw(V_SBEEP) | SB_MAINS50)
print('%d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
