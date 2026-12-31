# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_freq.py - the custom frequency: eng_freq.c ne_wave (the plan), meas.s own_fact / own_fcal /
own_open_lim / own_freq_step and view.s vw_fed* / vw_ftext / own_freq_label.

Checks, calling the functions of the built image in a stopped own_rig (test_own_measure):
  - ne_wave and own_fact on the meter: the plan and the frequency of the rule in Python (eng_plan.py; every whole frequency, on
    this computer: eng_wave.py), kept until another frequency is asked for; own_fact changes no register it may not;
  - own_fcal: the six their own entry (60 -> 100), w 0; a custom frequency the two nearest entries
    and the log weight; below 100 Hz one entry;
  - own_open_lim: the vendor's three values, ~1 / f in between;
  - own_freq_step (through fn_0800d940 mode 0): from a custom frequency up / down to the cycle;
  - vw_ftext: full and short texts; the short ones fit the FREQ field (as wide as "100KHz" + 2 digits);
  - the editor: long FREQ opens it, the keys change the digits, OK sets the word, long OK or another key cancels;
  - the generator's table is the rule's, entry for entry, and quickly made;
  - the moment of sampling moves (eng.h struct ne_shift): 220 pF with echoes of the generator's steps, 120 Hz .. 100 kHz;
  - measured in the model at 20, 1325, 33333 and 70000 Hz: TIM1 / TIM8 (the table timer since the 18f port, PSC 1) / table
    length as planned (eng_hw.c),
    the generator at the frequency planned, every published |Z| / theta (after the first two) within 0.5 % /
    0.3 degree of the model part at that frequency.

Usage: venv/bin/python -I tests/test_own_freq.py   (from the repository root; needs unicorn)
"""
import cmath, math, os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from eng_plan import FIXED, f32, made, plan, wave       # the rule of eng_freq.c, in Python; plan: before typed frequencies were made closely
from measure_model import GAIN, RANGE_OHM, DutSource
from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R1, UC_ARM_REG_R3, UC_ARM_REG_R4, UC_ARM_REG_S0

V_FREQ, V_MODE, V_KEY = 0x20001144, 0x200011A8, 0x20001192
OWN_PICK = 0x20018000 + 0x4800
HW_TABLE = 0x20010648                                   # own.inc NE_DAC: the generator's table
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


def wave_now():
    f, ap, n, k, m = struct.unpack('<IiBBH', bytes(uc.mem_read(WAVE, 12)))
    return dict(n=n, k=k, a=ap & 0x1FFFF, d=ap >> 23, m=m, per=ap >> 17 & 63, many=wave(f)['many'] if f else 0), f


WAVE = call('ne_wave', 1000)[0]
t_wave = 0.0
for f in list(FIXED) + [21, 99, 101, 194, 437, 1325, 4499, 4501, 5693, 6250, 9500, 9999, 10001, 23000, 33333, 85000, 98356, 99999, 100001, 200000, 5,
                        300000] + list(range(23, 100000, 3911)):
    fc = min(max(f, 20), 100000)
    for again in (0, 1):                                # the second time: the plan kept
        t0 = rig.m.now()
        got = u2f(call('own_fact', f)[3])
        t_wave = max(t_wave, rig.m.now() - t0)
        check(wave_now() == (wave(fc), f), 'ne_wave(%d) = %r, rule %r' % (f, wave_now(), wave(fc)))
        check(abs(got / made(fc) - 1) < 2e-7, 'own_fact(%d) = %.4f, rule %.4f' % (f, got, made(fc)))
for f in FIXED:                                         # as they always were (the calibration is of these)
    n, k, p_ = plan(f)
    check(abs(made(f) - 72e6 / p_) < 1e-6 and wave(f)['k'] == k, '%d Hz: made %.4f, before %.4f' % (f, made(f), 72e6 / p_))
print('ne_wave: longest %.1f ms (emulated)' % (1e3 * t_wave))
regs = list(range(UC_ARM_REG_R4, UC_ARM_REG_R4 + 8)) + list(range(UC_ARM_REG_S0 + 2, UC_ARM_REG_S0 + 32))
for f in (7777, 7777):                                  # searched, kept
    ctx = uc.context_save()
    for j, x in enumerate(regs):
        uc.reg_write(x, 0x3F800000 + j)
    rig.m.call(rig.s['own_fact'], f)
    bad = [j for j, x in enumerate(regs) if uc.reg_read(x) != 0x3F800000 + j]
    uc.context_restore(ctx)
    rig.m.st['end'] = None
    check(not bad, 'own_fact changes registers %r' % bad)

for f, a, b in ((60, 100, 100), (100, 100, 100), (120, 120, 120), (1000, 1000, 1000), (10000, 10000, 10000),
                (100000, 100000, 100000), (50, 100, 100), (20, 100, 100), (99999, 10000, 100000),
                (110, 100, 120), (1325, 1000, 10000), (500, 120, 1000), (33333, 10000, 100000)):
    ra, rb, _, s0 = call('own_fcal', f)
    w = u2f(s0)
    if a == b:
        want = 0.0
    else:
        fa = made(f)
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
for f in (1325, 20, 512, 100000, 33333, 999, 9999, 70001):
    fa = made(f)
    full = '%.2f Hz' % fa if fa < 9999.995 else '%.3f kHz' % (fa / 1000)
    short = '%.1fHz' % fa if fa < 999.95 else '%.0fHz' % fa if fa < 9999.5 else '%.1fKHz' % (fa / 1000)
    out = []
    for mode in (1, 0):
        wr(BUF, 0)
        call('vw_ftext', BUF, f, mode)
        out.append(cstr(BUF))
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
key(0xFE, 0x0008)                          # long OK: cancelled
check(rdw(V_FREQ) == 1309 and rdw(OWN_PICK + VW_WIN) == 0 and rdw(OWN_PICK + VW_FED) == 0, 'long OK: cancelled, kept')
check(rdw(OWN_PICK + 0x5C) == 1, 'long OK: the rest of the press marked eaten')
key(0xFE, 0x0008)
check(rdw(OWN_PICK + VW_WIN) == 0 and struct.unpack('<H', bytes(uc.mem_read(V_KEY, 2)))[0] == 0, 'long OK: held events eaten')
key(0xFF, 0x0008)
check(rdw(OWN_PICK + 0x5C) == 0 and rdw(V_FREQ) == 1309, 'long OK: release eaten, mark ended')
key(0xFE, 0x2000)
key(0xFF, 0x2000)
check(rdw(OWN_PICK + VW_FCUR) == 5, 'a custom frequency is set: opens on the digit changed last (%d)' % rdw(OWN_PICK + VW_FCUR))
for _ in range(5):
    key(1, 0x0010)                         # left to the first digit
key(1, 0x0002)
key(1, 0x0002)
key(1, 0x0002)                             # 301309: clamped to 100000
key(1, 0x0008)
check(rdw(V_FREQ) == 100000, 'clamped to 100 kHz (%d)' % rdw(V_FREQ))
# the custom frequency joins the FREQ cycle (one, the last set)
OWN_FUNC, MF_CUST = 0x20018000 + 0x5DE0, 0xD8
for f0, want in ((20, 4), (100, 3), (1000, 2), (69231, 1), (100000, 0)):    # none set: on the first digit that is not 0
    wr(OWN_FUNC + MF_CUST, 0)
    wr(V_FREQ, f0)
    key(0xFE, 0x2000)
    key(0xFF, 0x2000)
    check(rdw(OWN_PICK + VW_FCUR) == want, 'opens at %d Hz on digit %d, expected %d' % (f0, rdw(OWN_PICK + VW_FCUR), want))
    key(1, 0x0040)
for cust, f0, step, want in ((70000, 10000, 1, 70000), (70000, 70000, 1, 100000), (70000, 100000, -1, 70000),
                             (1300, 1000, 1, 1300), (1300, 1300, 1, 10000), (1300, 10000, -1, 1300),
                             (1300, 1300, -1, 1000), (13000, 10000, 1, 13000), (13000, 1000, 1, 10000)):
    wr(OWN_FUNC + MF_CUST, cust)
    wr(V_MODE, 0)
    wr(V_FREQ, f0)
    call('fn_0800d940', step & 0xFFFFFFFF)
    check(rdw(V_FREQ) == want, 'custom %d: step %d from %d -> %d, expected %d' % (cust, step, f0, rdw(V_FREQ), want))

# ------------------------------------------------------------------ the generator's table
# ne_start_table's rule bit-exact (float32, sine_radians on the image's table d_08050314).
SIN_T = struct.unpack('<513f', bytes(uc.mem_read(rig.s['d_08050314'], 513 * 4)))


def sine_radians(x):
    t = f32(x * f32(0.15915494)); i = int(t); fr = f32(f32(t - i) * 512.0)
    idx = int(fr) & 0x1FF; fq = f32(fr - idx)
    return f32(f32(f32(1.0 - fq) * SIN_T[idx]) + f32(fq * SIN_T[idx + 1]))


def dac_rule(m, per, amp, div):
    """ne_start_table's entries at bias 0 (eng_hw.c; the sum is one fused multiply-add)."""
    a, mid = f32(f32(2047.5 * f32(amp)) / f32(div)), 2047.5
    return [min(4095, max(0, int(f32(sine_radians(f32(f32(f32(6.2831855) * (j * per % m)) / m)) * a + mid)))) for j in range(m)]


wr(0x2000113C, 0)                          # bias float 0
iw = rig.m.tm['iw']
t_dog = (iw['rl'] + 1) * iw['div'] / rig.m.timing['lsi']    # the watchdog period
t_max = 0.0
LEVEL = [0.0]


def level_now(uc_, a, size, user):                      # lvl_apply (view.s): the level asked here, without the limit of the part
    uc_.reg_write(UC_ARM_REG_S0, struct.unpack('<I', struct.pack('<f', LEVEL[0]))[0])
    uc_.reg_write(UC_ARM_REG_PC, uc_.reg_read(UC_ARM_REG_LR))


hk = uc.hook_add(UC_HOOK_CODE, level_now, begin=rig.s['lvl_apply'] & ~1, end=rig.s['lvl_apply'] & ~1)
for f in FIXED[2:] + (437, 5693, 9500, 23000, 25000, 33333, 40200, 85000, 98356):
    w = wave(f)
    m, div = w['m'], 2.1 if f >= 100000 else 2.34
    for amp in (0.05, 0.2, 1.0):
        LEVEL[0] = amp
        iw['load_t'], iw['load_val'] = rig.m.now(), iw['rl']   # the main loop feeds the watchdog between builds
        t0 = rig.m.now()
        call('ne_start_table', f)
        t_max = max(t_max, rig.m.now() - t0)
        t = list(struct.unpack('<%dH' % m, bytes(uc.mem_read(HW_TABLE, 2 * m))))
        cnt = struct.unpack('<I', bytes(uc.mem_read(0x40020430 + 4, 4)))[0]
        check(cnt in (m, m - 1), '%d Hz %.2f V: DMA count %d, expected %d (one less once the first item is in)' % (f, amp, cnt, m))
        check(t == dac_rule(m, w['per'], amp, div), '%d Hz %.2f V: table differs from the rule' % (f, amp))
check(t_max < t_dog / 4, 'ne_start_table took %.1f ms, watchdog %.0f ms' % (1e3 * t_max, 1e3 * t_dog))
uc.hook_del(hk)
print('ne_start_table: longest %.1f ms (emulated), watchdog period %.0f ms' % (1e3 * t_max, 1e3 * t_dog))

# ------------------------------------------------------------------ the moment of sampling moves (eng.h struct ne_shift)
# 220 pF whose current also carries what the generator's steps send through it (periods k + n j of a batch: they land on the bin). TIM1's
# repetition counter and preload, the interrupts and the turning back together: with the option "still" the echo is in the reading, else not.
class Echo(DutSource):
    def set(self, f):
        w = wave(f)
        self.fm, self.lines = made(f), [((w['k'] + w['n'] * w['many'] * j) / w['k'], .02 / abs(j), 1.0 + j) for j in (-3, -2, -1, 1, 2, 3)]
        self.was, self.turned = 0, 1                        # the generator's table upside down (ne_turn, below 500 Hz): its echoes too

    def samples(self, path, adc, channel, times):
        x = DutSource.samples(self, path, adc, channel, times)
        if adc != 2 or path.frequency() <= 0 or isinstance(x, int):
            return x
        g = path.generator(times[:1])[0]
        at = g * cmath.exp(-2j * math.pi * self.fm * times[0])
        if (at * self.was).real < 0:
            self.turned = -self.turned
        self.was = at.conjugate()
        amp = self.turned * abs(g) * self.k * GAIN[path.front_end()[1]] * RANGE_OHM[path.front_end()[2]] / abs(self.z(self.fm) + self.RS)
        return [int(round(v + sum(a * amp * math.cos(2 * math.pi * o * self.fm * t + p) for o, a, p in self.lines))) for v, t in zip(x, times)]


NE_OPT = rig.s.get('NE_RAM', 0x20010B48) + 4                # struct ne_eng.opt
for f in (120, 1000, 1325, 2100, 4500, 5089, 9500, 10000, 23000, 66949, 70000, 99999, 100000):
    off = {}
    for still in (0x40, 0):
        src = Echo('C', 220e-12)
        src.set(f)
        r = M.own_rig(src)
        r.run(0.3)
        ruc = r.m.uc
        ruc.mem_write(V_FREQ, struct.pack('<I', f))
        ruc.mem_write(NE_OPT, struct.pack('<2I', still, still))
        ctx = ruc.context_save()
        r.m.call(r.s['fn_08009f10'])
        ruc.context_restore(ctx)
        r.m.st['end'] = None
        r.run(3.0 if f > 200 else 6.0)
        pubs = [q for q in r.probe.normal()][-3:]
        off[still] = max(abs(M.u32f(q['Z']) / abs(src.z(made(f))) - 1) for q in pubs) if pubs else 9.9
        if not still:
            w, t1 = wave(f), r.meas.tim[0x40012C00]
            seen = {c for _, c in t1.ccrs}
            check((len(seen) > 16 if w['d'] else len(seen) == 16) and t1.reg(0x30) == w['n'] - 1, '%d Hz: %d shifts, REPCNT %d' % (f, len(seen), t1.reg(0x30)))
        r.watch.check(what='echo %d Hz' % f)
    print('%6d Hz, 220 pF with echoes: |Z| off by %.3f %% standing still, %.4f %% shifted' % (f, 1e2 * off[0x40], 1e2 * off[0]))
    check(off[0] < 1e-3 and (w['d'] or off[0x40] > 5 * off[0]), '%d Hz: the echoes are in the reading: %r' % (f, off))

# ------------------------------------------------------------------ measured in the model
TIM1, TIM8 = 0x40012C00, 0x40013400
for f, src in ((20, DutSource('C', 1e-5, esr=2.0)), (1325, DutSource('C', 1e-6, esr=0.5)),
               (9500, DutSource('C', 220e-12)), (33333, DutSource('L', 1e-3, esr=1.0)), (70000, DutSource('C', 1e-8)), (85000, DutSource('R', 1e4))):
    r = M.own_rig(src)
    r.run(0.3)
    ruc = r.m.uc
    ruc.mem_write(V_FREQ, struct.pack('<I', f))
    ctx = ruc.context_save()
    r.m.call(r.s['fn_08009f10'])
    ruc.context_restore(ctx)
    r.m.st['end'] = None
    r.run(3.0 if f > 100 else 8.0)
    w, fa = wave(f), made(f)
    step = (w['n'] * w['a'] + w['d']) * w['per'] // w['k'] // w['m']
    check(r.meas.tim[TIM1].reg(0x2C) == w['a'] // w['many'] - 1, '%d Hz: TIM1 AR %d' % (f, r.meas.tim[TIM1].reg(0x2C)))
    t8 = r.meas.tim[TIM8]
    check((t8.reg(0x2C) + 1) * (t8.psc_shadow + 1) == step, '%d Hz: TIM8 AR %d PSC %d, a step of %d' % (f, t8.reg(0x2C), t8.psc_shadow, step))
    check(r.meas.dma[1][2].init == w['m'], '%d Hz: table %d' % (f, r.meas.dma[1][2].init))
    check(abs(r.meas.frequency() - fa) <= 1e-6 * fa, '%d Hz: generator %.4f, planned %.4f' % (f, r.meas.frequency(), fa))
    pubs = r.probe.normal()
    t0 = max(a['t'] for a in pubs) - 2.0 if pubs else 0
    pubs = [q for q in pubs if q['t'] > t0][2:]
    z = src.z(fa)
    check(len(pubs) >= 2, '%d Hz: %d windows' % (f, len(pubs)))
    bad = [(M.u32f(q['Z']), M.u32f(q['TH'])) for q in pubs
           if abs(M.u32f(q['Z']) / abs(z) - 1) > 0.005 or abs(M.u32f(q['TH']) - math.degrees(cmath.phase(z))) > 0.3]
    check(not bad, '%d Hz: |Z| / theta off %r, model %.5g / %.3f' % (f, bad[:3], abs(z), math.degrees(cmath.phase(z))))
    print('%6d Hz: made %.3f Hz, n %d k %d, %d windows, model |Z| %.5g theta %.2f' % (f, fa, w['n'], w['k'], len(pubs), abs(z),
                                                                                    math.degrees(cmath.phase(z))))
    r.watch.check(what='custom %d Hz' % f)

print('%d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
