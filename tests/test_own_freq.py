# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_freq.py - the custom frequency (owner 2026-12-01): meas.s own_fplan / fp_calc / own_fcal /
own_open_lim / own_freq_step and view.s vw_fed* / vw_ftext / own_freq_label.

Checks, calling the functions of the built image in a stopped own_rig (test_own_measure):
  - fp_calc (a Python copy of its rule) finds a plan for every whole frequency 20 .. 100000 Hz: k a power
    of two, P a multiple of 64 / k, n in 12 .. 180 dividing P, no DAC step image of order 1..4 on the bin, d = P / n in 20 .. 65536, sampling at
    most 800 kS/s, TIM1 count k P / 64 at most 65535, and the frequency made within 1.2 % up to
    100 kHz, 5 % above (measured: 0.2 % up to 10 kHz, 0.85 % up to 100 kHz, 1.7 % above: the DAC's
    3.6 MS/s and n >= 16 leave few P up there); the firmware's own_fplan gives the same n, k, P on a sample;
  - the six FREQ-key frequencies get the vendor's n and k and P = 72 MHz / f from the same rule (1.02.48);
  - own_fcal: the six their own entry (60 -> 100), w 0; a custom frequency the two nearest entries
    and the log weight; below 100 Hz one entry;
  - own_open_lim: the vendor's three values, ~1 / f in between;
  - own_freq_step (through fn_0800d940 mode 0): from a custom frequency up / down to the cycle;
  - vw_ftext: full and short texts; the short ones fit the FREQ field (as wide as "100KHz" + 2 digits);
  - the editor: long FREQ opens it, the keys change the digits, OK sets the word, long OK or another key cancels;
  - measured in the model at 20, 1325, 33333 and 70000 Hz: TIM1 / TIM8 (the table timer since the 18f port, PSC 1) / table
    length as planned,
    the generator at 72 MHz / P, every published |Z| / theta (after the first two) within 0.5 % /
    0.3 degree of the model part at that frequency.

Usage: venv/bin/python -I tests/test_own_freq.py   (from the repository root; needs unicorn)
OWN_BUILD=eng in front: the build with the new engine, k 20 instead of 16 and a coarser grid (up to 2.6 % off above 36 kHz)
"""
import cmath, math, os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R3, UC_ARM_REG_S0

K20 = os.environ.get('OWN_BUILD') == 'eng'              # make eng: 20 periods in 128 samples instead of 16, q = 32 phases (fp_calc)
K_TOP = 20 if K20 else 16
V_FREQ, V_MODE, V_KEY = 0x20001144, 0x200011A8, 0x20001192
OWN_PICK = 0x20018000 + 0x4800
VW_WIN, VW_WL1, VW_WL2, VW_FED, VW_FVAL, VW_FCUR = 0x3C, 0x40, 0x44, 0x168, 0x16C, 0x170
O_TEXT = 0x24
fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


def u2f(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


# ------------------------------------------------------------------ the rule, in Python
def plan(f):
    f = min(max(f, 20), 100000)
    p0 = (72000000 + f // 2) // f
    kk = min(-(-f // 4500), 16)
    k = 1
    while k < kk:
        k *= 2
    q = 64 // k
    s = 128 // k
    if k == 16 and K20:
        k, q, s = 20, 16, 32

    def lands(n):       # a DAC step image of order 1..4 aliases onto the bin (even orders free at s <= 8)
        return any((j * n) % s in (0, 2, s - 2) for j in range(1, 5) if not (s <= 8 and j % 2 == 0))

    def nof(p):
        if p < 240:
            return 0
        for n in range(min(180, p // 20), 11, -1):
            if p % n == 0:
                if p // n > 65536:
                    return 0
                if not lands(n):
                    return n
        return 0
    pa = p0 // q * q
    pb = pa + q
    for _ in range(200):
        if p0 - pa <= pb - p0:
            n = nof(pa)
            if n:
                return n, k, pa
            pa -= q
        else:
            n = nof(pb)
            if n:
                return n, k, pb
            pb += q
    return None


if K20:
    from eng_plan import plan
worst = 0
for f in range(20, 100001, 13 if K20 else 1):
    r = plan(f)
    if r is None:
        check(False, 'plan(%d): none' % f)
        continue
    n, k, p = r
    d = p // n
    ok = (p % n == 0 and 12 <= n <= (625 if K20 and k == 1 else 180) and 20 <= d <= 65536 and (k * p) % 64 == 0 and k * p // 64 <= 65535
          and 128 * 72e6 / p / k <= 800000 * 1.0001 and k in (1, 2, 4, 8, K_TOP))
    s_ = 32 if k == 20 else 128 // k
    if any((j * n) % s_ in (0, 2, s_ - 2) for j in range(1, 5) if not (s_ <= 8 and j % 2 == 0)):
        ok = False
    if not ok:
        check(False, 'plan(%d) = %r breaks a limit or an image lands on the bin' % (f, r))
    e = abs(72e6 / p / f - 1)
    worst = max(worst, e)
check(worst <= (0.026 if K20 else 0.012), 'frequency made: worst %r' % worst)
print('frequency made, worst relative error: %.3f %%' % (100 * worst))

# ------------------------------------------------------------------ the firmware
rig = M.own_rig(DutSource('C', 1e-7))
rig.run(0.5)
uc = rig.m.uc


def call(name, *regs):
    ctx = uc.context_save()
    r0 = rig.m.call(rig.s[name], *regs)
    out = (r0, uc.reg_read(UC_ARM_REG_R1), uc.reg_read(UC_ARM_REG_R3), uc.reg_read(UC_ARM_REG_S0))
    end = rig.m.st['end']
    uc.context_restore(ctx)
    rig.m.st['end'] = None
    check(end == 'return', '%s(%r) did not return: %r' % (name, regs, end))
    return out


def wr(a, v):
    uc.mem_write(a, struct.pack('<I', v & 0xFFFFFFFF))


def rdw(a):
    return struct.unpack('<I', bytes(uc.mem_read(a, 4)))[0]


def cstr(a, n=40):
    return bytes(uc.mem_read(a, n)).split(b'\0')[0].decode('latin-1')


for f, nk in ((60, (625 if K20 else 150, 1)), (100, (625 if K20 else 180, 1)), (120, (625 if K20 else 150, 1)), (1000, (180, 1)), (10000, (180, 4)),
              (100000, (36, K_TOP))):
    n, k, p, _ = call('own_fplan', f)
    check((n, k, p) == nk + (72000000 // f,), 'own_fplan(%d) = %r' % (f, (n, k, p)))
    check(plan(f) == nk + (72000000 // f,), 'rule(%d) = %r gives the old plan' % (f, plan(f)))
for f, want in ((10100, (178, 4, 7120)), (200000, (36, K_TOP, 720)), (99999, (36, K_TOP, 720))):
    check(call('own_fplan', f)[:3] == want, 'own_fplan(%d) = %r, want %r' % (f, call('own_fplan', f)[:3], want))
for f in [20, 21, 99, 101, 1325, 4499, 4501, 6250, 9999, 10001, 33333, 50000, 99999, 100001, 150000, 199999,
          200000, 5, 0, 300000] + list(range(23, 100000, 3911)):
    n, k, p, _ = call('own_fplan', f)
    check((n, k, p) == plan(f if f else 20), 'own_fplan(%d) = %r, rule %r' % (f, (n, k, p), plan(f)))
    if f:
        n2, k2, p2, _ = call('own_fplan', f)        # the cached plan
        check((n2, k2, p2) == (n, k, p), 'own_fplan(%d) again (cache) = %r' % (f, (n2, k2, p2)))

for f, a, b in ((60, 100, 100), (100, 100, 100), (120, 120, 120), (1000, 1000, 1000), (10000, 10000, 10000),
                (100000, 100000, 100000), (50, 100, 100), (20, 100, 100), (99999, 100000, 100000),
                (110, 100, 120), (1325, 1000, 10000), (500, 120, 1000), (33333, 10000, 100000)):
    ra, rb, _, s0 = call('own_fcal', f)
    w = u2f(s0)
    if a == b:
        want = 0.0
    else:
        fa = 72e6 / plan(f)[2]
        want = math.log(fa / a) / math.log(b / a)
    check((ra, rb) == (a, b) and abs(w - want) <= 0.02, 'own_fcal(%d) = %d %d %.4f, expected %d %d %.4f'
          % (f, ra, rb, w, a, b, want))

for f, want in ((60, 110000000), (100, 110000000), (120, 110000000), (1000, 110000000), (10000, 11000000),
                (100000, 1100000), (20, 110000000), (2000, 55000000), (50000, 2200000)):
    ctx = uc.context_save()
    r0 = rig.m.call(rig.s['own_open_lim'], 0, f)
    uc.context_restore(ctx)
    rig.m.st['end'] = None
    check(r0 == want, 'own_open_lim(%d) = %d, expected %d' % (f, r0, want))
saved = rdw(V_FREQ)
for f0, step, want in ((1325, 1, 10000), (1325, -1, 1000), (70000, 1, 100000), (20, -1, 100000), (50, 1, 60),
                       (110, -1, 100), (1000, 1, 10000), (60, -1, 100000)):
    wr(V_MODE, 0)
    wr(V_FREQ, f0)
    call('fn_0800d940', step & 0xFFFFFFFF)
    check(rdw(V_FREQ) == want, 'FREQ step %d from %d -> %d, expected %d' % (step, f0, rdw(V_FREQ), want))
wr(V_FREQ, saved)

GLYPH = None
img = open(os.path.join(os.path.dirname(M.__file__), '..', 'firmware', 'build', 'own', 'APP_OWN.bin'), 'rb').read()
VDIR = os.path.join(os.path.dirname(M.__file__), '..', 'firmware', 'assets', 'vendor')
CMAP = bytes([0x0A, 0x00]) + open(os.path.join(VDIR, '0802c702.bin'), 'rb').read()
GLY = open(os.path.join(VDIR, '0802c2a4.bin'), 'rb').read()
GID = {}
for _i in range(1, 6):
    _st, _ln, _g0 = struct.unpack('<IHH', CMAP[_i * 20:_i * 20 + 8])
    for _k in range(_ln):
        GID[chr(_st + _k)] = _g0 + _k
GID.update({' ': 2, '%': 3})


def width(t):
    return sum((struct.unpack('<I', GLY[GID[c] * 8:GID[c] * 8 + 4])[0] >> 20) / 16 for c in t)


BUF = 0x20014400
for f, full, short in ((1325, '1325.09 Hz', '1325Hz'), (20, '20.00 Hz', '20.0Hz'), (512, '512.06 Hz', '512.1Hz'),
                       (100000, '100.000 kHz', '100.0KHz'), (33333, '33.333 kHz', '33.3KHz'),
                       (999, None, None), (9999, None, None), (70001, None, None)):
    out = []
    for mode in (1, 0):
        wr(BUF, 0)
        call('vw_ftext', BUF, f, mode)
        out.append(cstr(BUF))
    fa = 72e6 / plan(f)[2]
    if full is not None:
        check(out == [full, short], 'vw_ftext(%d) = %r, expected %r' % (f, out, [full, short]))
    num = float(out[0].split()[0]) * (1000 if 'kHz' in out[0] else 1)
    check(abs(num - fa) <= 0.0051 * (1000 if 'kHz' in out[0] else 1), 'vw_ftext(%d) %r against %.4f Hz' % (f, out[0], fa))
    check(all(c in GID for c in out[1]) and width(out[1]) <= width('100KHz') + 2 * width('0'),
          'short %r %.0f px (100KHz %.0f px)' % (out[1], width(out[1]), width('100KHz')))
    check(all(c in GID for c in out[0]), 'full %r: glyphs' % out[0])
print('FREQ field: "100KHz" %.0f px, "204.5KHz" %.0f px, "1325Hz" %.0f px'
      % (width('100KHz'), width('204.5KHz'), width('1325Hz')))


# ------------------------------------------------------------------ the editor (keys on screen 1)
def key(code, mask):
    uc.mem_write(V_KEY, struct.pack('<HH', code, mask))
    call('own_vw_key')


def label(off):
    obj = rdw(OWN_PICK + off)
    return cstr(rdw(obj + O_TEXT)) if obj else None


wr(V_FREQ, 1000)
key(0xFE, 0x2000)                          # long FREQ
check(rdw(OWN_PICK + VW_FED) == 1 and rdw(OWN_PICK + VW_WIN) != 0, 'long FREQ: the editor open')
check(label(VW_WL1) == '00[1]000 Hz' and label(VW_WL2) == '= 1000.00 Hz', 'editor lines %r %r' % (label(VW_WL1), label(VW_WL2)))
key(0xFE, 0x2000)                          # its held events and release eaten
key(0xFF, 0x2000)
check(rdw(OWN_PICK + VW_FED) == 1 and rdw(V_FREQ) == 1000, 'the held FREQ eaten')
key(1, 0x0004)                             # right: the hundreds
key(1, 0x0002)
key(1, 0x0002)
key(1, 0x0002)                             # 1300
key(1, 0x0004)
key(1, 0x0004)                             # the units
key(1, 0x0020)                             # 1309
check(rdw(OWN_PICK + VW_FVAL) == 1309 and label(VW_WL1) == '00130[9] Hz', 'edited %d %r' % (rdw(OWN_PICK + VW_FVAL), label(VW_WL1)))
key(1, 0x0008)                             # OK
check(rdw(V_FREQ) == 1309 and rdw(0x20018000 + 0x5DE0 + 0xD8) == 1309 and rdw(OWN_PICK + VW_WIN) == 0 and rdw(OWN_PICK + VW_FED) == 0, 'OK: 1309 Hz set, closed (%d)' % rdw(V_FREQ))
key(0xFE, 0x2000)
key(0xFF, 0x2000)
key(1, 0x0002)                             # 2309
key(1, 0x0040)                             # another key: cancelled
check(rdw(V_FREQ) == 1309 and rdw(OWN_PICK + VW_WIN) == 0, 'cancel: frequency kept')
key(0xFE, 0x2000)
key(0xFF, 0x2000)
key(1, 0x0002)                             # 2309
key(0xFE, 0x0008)                          # long OK: cancelled (owner 2026-12-02)
check(rdw(V_FREQ) == 1309 and rdw(OWN_PICK + VW_WIN) == 0 and rdw(OWN_PICK + VW_FED) == 0, 'long OK: cancelled, kept')
check(rdw(OWN_PICK + 0x5C) == 1, 'long OK: the rest of the press marked eaten')
key(0xFE, 0x0008)
check(rdw(OWN_PICK + VW_WIN) == 0 and struct.unpack('<H', bytes(uc.mem_read(V_KEY, 2)))[0] == 0, 'long OK: held events eaten')
key(0xFF, 0x0008)
check(rdw(OWN_PICK + 0x5C) == 0 and rdw(V_FREQ) == 1309, 'long OK: release eaten, mark ended')
key(0xFE, 0x2000)
key(0xFF, 0x2000)
for _ in range(3):
    key(1, 0x0010)                         # left to the first digit
key(1, 0x0002)
key(1, 0x0002)
key(1, 0x0002)                             # 301309: clamped to 100000
key(1, 0x0008)
check(rdw(V_FREQ) == 100000, 'clamped to 100 kHz (%d)' % rdw(V_FREQ))
# the custom frequency joins the FREQ cycle (one, the last set)
OWN_FUNC, MF_CUST = 0x20018000 + 0x5DE0, 0xD8
for cust, f0, step, want in ((70000, 10000, 1, 70000), (70000, 70000, 1, 100000), (70000, 100000, -1, 70000),
                             (1300, 1000, 1, 1300), (1300, 1300, 1, 10000), (1300, 10000, -1, 1300),
                             (1300, 1300, -1, 1000), (13000, 10000, 1, 13000), (13000, 1000, 1, 10000)):
    wr(OWN_FUNC + MF_CUST, cust)
    wr(V_MODE, 0)
    wr(V_FREQ, f0)
    call('fn_0800d940', step & 0xFFFFFFFF)
    check(rdw(V_FREQ) == want, 'custom %d: step %d from %d -> %d, expected %d' % (cust, step, f0, rdw(V_FREQ), want))

# ------------------------------------------------------------------ own_dac_null (idea 2: folding spurs)
# own_dac_setup's rule bit-exact (float32, sine_radians on the image's table d_08050314), then own_dac_null's
# method in float64: targets = the bins b 2..n/2 with b, n - b or n + b = +-1 mod q (harmonics and first DAC
# images; k 1 plans have images only), M periods (4 / 2 / 1: M divides k, M n <= 180) when there are targets,
# greedy +-1 (each entry at most once). The firmware's table must hold N = M n entries within 1 code of the
# rule repeated (equal to the rule with no target), and
# equal the same method in float32 (null_f32) entry for entry; its worse spur (harmonics, or images weighted by
# the hold's sinc) below the rule's.
f32 = lambda x: struct.unpack('<f', struct.pack('<f', x))[0]
SIN_T = struct.unpack('<513f', bytes(uc.mem_read(rig.s['d_08050314'], 513 * 4)))


def sine_radians(x):
    t = f32(x * f32(0.15915494)); i = int(t); fr = f32(f32(t - i) * 512.0)
    idx = int(fr) & 0x1FF; fq = f32(fr - idx)
    return f32(f32(f32(1.0 - fq) * SIN_T[idx]) + f32(fq * SIN_T[idx + 1]))


def dac_rule(n, amp, div):
    s = f32(f32(amp) / f32(div)); tp, half = f32(6.2831855), f32(2047.5)
    return [min(4095, max(0, int(f32(f32(f32(sine_radians(f32(f32(f32(i) * tp) / f32(n))) * half) * s) + half))))
            for i in range(n)]


def null_plan(n, k):
    """(M, harmonic bins, image bins {b: hold weight}, targets) of own_dac_null, bins of one period."""
    q = 32 if k == 20 else 128 // k
    pm = lambda x: x % q in (1, q - 1)
    hs = [b for b in range(2, n // 2 + 1) if pm(b)]
    sinc = lambda x: math.sin(x) / x
    im = {}
    for b in range(2, n // 2 + 1):
        for fi in (n - b, n + b):
            if pm(fi):
                im[b] = max(im.get(b, 0), abs(sinc(math.pi * fi / n)) / sinc(math.pi / n))
    tg = sorted(set(hs) | set(im))[:32]
    if not tg:
        return 1, [], {}, []
    if n > 180:                         # make eng: steps this fine, nothing cancelled
        return 1, [], {}, []
    mp = next(m for m in (4, 2, 1) if k % m == 0 and m * n <= 180)
    return mp, hs, im, tg


def harm(t, h):
    n = len(t)
    return sum(v * cmath.exp(-2j * math.pi * h * i / n) for i, v in enumerate(t))


def null_py(t, hs, passes=6):
    n, t, mv = len(t), list(t), [False] * len(t)
    E = lambda h, i: cmath.exp(-2j * math.pi * h * i / n)
    S = {h: sum((v - 2048) * E(h, i) for i, v in enumerate(t)) for h in hs}
    for _ in range(passes):
        moved = 0
        for i in range(n):
            if mv[i]:
                continue
            G = sum((S[h] * E(h, i).conjugate()).real for h in hs)
            if abs(G) <= len(hs) / 2:
                continue
            d = -1 if G > 0 else 1
            if not 0 <= t[i] + d <= 4095:
                continue
            t[i] += d; mv[i] = True; moved += 1
            for h in hs:
                S[h] += d * E(h, i)
        if not moved:
            break
    return t


def null_f32(t, hs, passes=6):
    """null_py in the firmware's own arithmetic (float32, sine_radians, vmla rounding twice): the same table,
    entry for entry. Where |G| lies next to T / 2 the two may take different moves and end in different,
    equally valid minima (33,333 Hz 0.2 V: 131 against 64 ppm), so null_py is only shown for comparison."""
    n, t, mv = len(t), list(t), [False] * len(t)
    s16 = f32(f32(6.2831855) / f32(n)); hpi = f32(1.5707964)
    def cs(h, i):
        x = f32(f32(h * i % n) * s16)
        return sine_radians(f32(hpi + x)), sine_radians(x)
    mla = lambda a, b, c: f32(a + f32(b * c))
    S = [[0.0, 0.0] for _ in hs]
    for i, v in enumerate(t):
        for s, h in zip(S, hs):
            c, d = cs(h, i)
            s[0] = mla(s[0], float(v - 2048), c); s[1] = mla(s[1], -float(v - 2048), d)
    for _ in range(passes):
        moved = 0
        for i in range(n):
            if mv[i]:
                continue
            k = [cs(h, i) for h in hs]
            G = 0.0
            for s, (c, d) in zip(S, k):
                G = mla(G, s[0], c)
                G = f32(G - f32(s[1] * d))
            if abs(G) <= len(hs) / 2:
                continue
            d = -1 if G > 0 else 1
            if not 0 <= t[i] + d <= 4095:
                continue
            t[i] += d; mv[i] = True; moved += 1
            for s, (c, z) in zip(S, k):
                s[0] = mla(s[0], float(d), c); s[1] = f32(s[1] - f32(d * z))
        if not moved:
            break
    return t


def spur_worst(t, mp, hs, im):
    """max(worst harmonic, worst weighted image) in ppm of the fundamental (bin M of t)."""
    f1 = abs(harm(t, mp))
    a = max([abs(harm(t, mp * h)) for h in hs] or [0])
    b = max([abs(harm(t, mp * x)) * w for x, w in im.items()] or [0])
    return max(a, b) / f1 * 1e6


wr(0x2000113C, 0)                          # bias float 0
iw = rig.m.tm['iw']
t_dog = (iw['rl'] + 1) * iw['div'] / rig.m.timing['lsi']    # the watchdog period
t_max = 0.0
for f in (1000, 120, 100, 60, 10000, 100000, 33333, 70000, 25000, 50000):
    n, k, p = plan(f) if K20 or f not in (1000, 120, 60, 10000, 100000) else \
        {1000: (180, 1, 72000), 120: (150, 1, 600000), 60: (150, 1, 1200000), 10000: (180, 4, 7200),
         100000: (36, K_TOP, 720)}[f]                                   # 60 / 120 Hz: own_dac_setup's mains plan
    div = 2.1 if f >= 100000 else 2.34
    mp, hs, im, tg = null_plan(n, k)
    for amp in (0.05, 0.2, 1.0):
        uc.reg_write(UC_ARM_REG_S0, struct.unpack('<I', struct.pack('<f', amp))[0])
        iw['load_t'], iw['load_val'] = rig.m.now(), iw['rl']   # the main loop feeds the watchdog between builds
        t0 = rig.m.now()
        call('own_dac_setup', f)
        t_max = max(t_max, rig.m.now() - t0)
        N = mp * n
        t = list(struct.unpack('<%dH' % N, bytes(uc.mem_read(0x20010648 if K20 else 0x20005120, 2 * N))))
        cnt = uc.mem_read(0x40020430 + 4, 4)
        cnt = struct.unpack('<I', bytes(cnt))[0]
        check(cnt in (N, N - 1), '%d Hz %.2f V: DMA count %d, expected N %d (N - 1 once the first item is in)'
              % (f, amp, cnt, N))
        rule = dac_rule(n, amp, div) * mp
        dev = max(abs(a - b) for a, b in zip(t, rule))
        if not tg:
            check(t == rule, '%d Hz %.2f V: table differs from the rule (max %d) with nothing folding' % (f, amp, dev))
            continue
        py = null_py(rule, [mp * h for h in tg])
        w0, wf, wp = spur_worst(rule, mp, hs, im), spur_worst(t, mp, hs, im), spur_worst(py, mp, hs, im)
        check(dev <= 1, '%d Hz %.2f V: an entry %d codes off the rule' % (f, amp, dev))
        check(t == null_f32(rule, [mp * h for h in tg]), '%d Hz %.2f V: table differs from the float32 model' % (f, amp))
        check(wf < w0, '%d Hz %.2f V: worse spur %.0f ppm (rule %.0f, Python %.0f)' % (f, amp, wf, w0, wp))
        print('own_dac_null %6d Hz n %3d k %2d mp %d T %2d %.2f V: worse spur %5.0f -> %4.0f ppm (Python %4.0f), %d entries moved'
              % (f, n, k, mp, len(tg), amp, w0, wf, wp, sum(a != b for a, b in zip(t, rule))))
check(t_max < t_dog / 4, 'own_dac_setup took %.1f ms, watchdog %.0f ms' % (1e3 * t_max, 1e3 * t_dog))
print('own_dac_setup: longest %.1f ms (emulated), watchdog period %.0f ms' % (1e3 * t_max, 1e3 * t_dog))

# ------------------------------------------------------------------ measured in the model
TIM1, TIM8 = 0x40012C00, 0x40013400
for f, src in ((20, DutSource('C', 1e-5, esr=2.0)), (1325, DutSource('C', 1e-6, esr=0.5)),
               (33333, DutSource('L', 1e-3, esr=1.0)), (70000, DutSource('C', 1e-8))):
    r = M.own_rig(src)
    r.run(0.3)
    ruc = r.m.uc
    ruc.mem_write(V_FREQ, struct.pack('<I', f))
    ctx = ruc.context_save()
    r.m.call(r.s['fn_08009f10'])
    ruc.context_restore(ctx)
    r.m.st['end'] = None
    r.run(3.0 if f > 100 else 8.0)
    n, k, p = plan(f)
    fa = 72e6 / p
    check(r.meas.tim[TIM1].reg(0x2C) == k * p // 64 - 1, '%d Hz: TIM1 AR %d' % (f, r.meas.tim[TIM1].reg(0x2C)))
    t8 = r.meas.tim[TIM8]
    check(t8.reg(0x2C) == p // n - 1 and t8.psc_shadow == 1, '%d Hz: TIM8 AR %d PSC %d' % (f, t8.reg(0x2C), t8.psc_shadow))
    check(r.meas.dma[1][2].init == null_plan(n, k)[0] * n, '%d Hz: table %d (M n)' % (f, r.meas.dma[1][2].init))
    check(abs(r.meas.frequency() - fa) <= 1e-6 * fa, '%d Hz: generator %.4f, planned %.4f' % (f, r.meas.frequency(), fa))
    pubs = r.probe.normal()
    t0 = max(a['t'] for a in pubs) - 2.0 if pubs else 0
    pubs = [q for q in pubs if q['t'] > t0][2:]
    z = src.z(fa)
    check(len(pubs) >= 2, '%d Hz: %d windows' % (f, len(pubs)))
    bad = [(M.u32f(q['Z']), M.u32f(q['TH'])) for q in pubs
           if abs(M.u32f(q['Z']) / abs(z) - 1) > 0.005 or abs(M.u32f(q['TH']) - math.degrees(cmath.phase(z))) > 0.3]
    check(not bad, '%d Hz: |Z| / theta off %r, model %.5g / %.3f' % (f, bad[:3], abs(z), math.degrees(cmath.phase(z))))
    print('%6d Hz: made %.3f Hz, n %d k %d, %d windows, model |Z| %.5g theta %.2f' % (f, fa, n, k, len(pubs), abs(z),
                                                                                    math.degrees(cmath.phase(z))))
    r.watch.check(what='custom %d Hz' % f)

print('%d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
