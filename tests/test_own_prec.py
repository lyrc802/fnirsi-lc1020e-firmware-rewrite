# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_prec.py - speed 1 = PREC (own/meas.s, v1.02.13; AVG before, MEDIUM in the vendor's), in the
emulator:
  - the helpers: prec_push (a ring of 9), prec_hampel (median, MAD, the limit and its 1 % floor);
  - PREC: a publish every ~0.25 s; the accepted count 0x200011F4 keeps growing (about 140 acquisitions a second), and halves at
    8192 (v1.02.15; 1024 before: a memory of only 4-7 s), checked by setting MO_N near the cap; a noisy 1 kohm reads within 2 ohm; PR_SER (the
    relative standard error for the display digits) is set; FAST: the count starts over at every
    publish, PR_SER 0;
  - PREC, part change 1 kohm -> 2 kohm: the count starts over, the reading follows; the running
    average starts only with a window begun >= 250 ms after the change (meas_avghold, MF_PGATE);
  - PREC, probes lifted, then the part back: the count starts over both times;
  - PREC with rare spikes of 3 % (a noisy part, wide spread): the Hampel test keeps them out;
  - the speed key: PREC -> FAST -> PREC (0 no longer by key); a settings block with speed 0 loads as
    PREC; speed 0 written directly (the calibration's 1 s window): a publish every ~1 s, the count
    starts over at every publish.
Usage: venv/bin/python -I tests/test_own_prec.py   (from the repository root; needs unicorn; ~2-3 min)
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_S0, UC_ARM_REG_S1

V_N = 0x200011F4          # accepted count of the open window (meas_add)
V_R = 0x200050B8          # R (series) of the last publish
V_SPEED = 0x20001150
OWN_PREC = 0x20018000 + 0x4C80
PR_Z, PR_SER = OWN_PREC, OWN_PREC + 0xA0
RG_CNT, RG_HEAD = 0x48, 0x4C
SCRATCH = OWN_PREC + 0xA8  # unused bytes of the area: a candidate value
MN_ON = 0x20018000 + 0x4C40  # OWN_MAN + MN_ON: MANUAL (view.s makes no automatic change)
KEY_SPEED = 0x1000
fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


def rd(rig, a, fmt='<I'):
    return struct.unpack(fmt, bytes(rig.m.uc.mem_read(a, 4)))[0]


def wrf(rig, a, *vals):
    rig.m.uc.mem_write(a, struct.pack('<%df' % len(vals), *vals))


def manual(rig):
    """MANUAL: no level check, auto frequency or range lock (their setting changes restart the
    average and would hide what is tested here)"""
    rig.m.uc.mem_write(MN_ON, struct.pack('<I', 1))
    return rig


def run(speed, z, seconds, noise=12, man=True):
    """Publishes as (time, N before the close's reset) over the run."""
    rig = M.own_rig(DutSource(z=z, noise_lsb=noise), speed=speed)
    if man:
        manual(rig)
    uc = rig.m.uc
    pub, pend = [], []
    a = rig.s['meas_publish'] & ~1
    t = rig.s['meas_tail'] & ~1

    def on_pub(uc_, addr, size, u):
        pend[:] = [(rig.m.now(), rd(rig, V_N))]

    def on_tail(uc_, addr, size, u):
        if pend:
            pub.append(pend[0])
            pend.clear()
    uc.hook_add(UC_HOOK_CODE, on_pub, begin=a, end=a)
    uc.hook_add(UC_HOOK_CODE, on_tail, begin=t, end=t)
    rig.run(seconds)
    return rig, pub


def r_after(rig):
    return rd(rig, V_R, '<f')


def hampel(rig, ring, cand):
    """prec_hampel on the ring (list of complex) and the candidate -> (d^2, L^2)"""
    uc = rig.m.uc
    wrf(rig, PR_Z, *[x for z in ring for x in (z.real, z.imag)])
    wrf(rig, SCRATCH, cand.real, cand.imag)
    ctx = uc.context_save()
    rig.m.call(rig.s['prec_hampel'], PR_Z, len(ring), SCRATCH)
    end = rig.m.st['end']
    s0 = struct.unpack('<f', struct.pack('<I', uc.reg_read(UC_ARM_REG_S0)))[0]
    s1 = struct.unpack('<f', struct.pack('<I', uc.reg_read(UC_ARM_REG_S1)))[0]
    uc.context_restore(ctx)
    rig.m.st['end'] = None
    check(end == 'return', 'prec_hampel did not return: %r' % end)
    return s0, s1


def want_hampel(ring, cand):
    def med(v):
        v = sorted(v)
        return v[len(v) // 2]
    m = complex(med([z.real for z in ring]), med([z.imag for z in ring]))
    mad = med([abs(z - m) for z in ring])
    return abs(cand - m) ** 2, max((3.5 * 1.4826 * mad) ** 2, 1e-4 * abs(m) ** 2)


# ---- the helpers
rig = M.own_rig(DutSource(z=lambda f: 1000.0), speed=2)
rig.run(0.3)
uc = rig.m.uc
rig.m.uc.mem_write(PR_Z + RG_CNT, bytes(8))
for k in range(11):
    wrf(rig, SCRATCH, 100.0 + k, -k)
    ctx = uc.context_save()
    rig.m.call(rig.s['prec_push'], PR_Z, SCRATCH)
    uc.context_restore(ctx)
    rig.m.st['end'] = None
vals = struct.unpack('<18f', bytes(uc.mem_read(PR_Z, 72)))
check(rd(rig, PR_Z + RG_CNT) == 9 and rd(rig, PR_Z + RG_HEAD) == 2, 'prec_push: count %d head %d'
      % (rd(rig, PR_Z + RG_CNT), rd(rig, PR_Z + RG_HEAD)))
check(sorted(vals[0::2]) == [float(100 + k) for k in range(2, 11)], 'prec_push: ring %r' % (vals[0::2],))
cases = [
    ([1000 + 0.1 * k for k in range(-4, 5)], 1000.5),          # tight: the 1 % floor decides -> in
    ([1000 + 0.1 * k for k in range(-4, 5)], 1011.0),          # beyond 1 % -> out
    ([1000 + 30 * (-1) ** k * (k % 3) for k in range(9)], 1100), # wide: 5.19 MAD decides
    ([1000 + 30 * (-1) ** k * (k % 3) for k in range(9)], 1200),
    ([complex(10, 5 + 0.2 * k) for k in range(5)], complex(10, 5.3)),  # 5 held, complex
    ([complex(10, 5 + 0.2 * k) for k in range(6)], complex(10.5, 5.3)),
]
for ring, cand in cases:
    ring = [complex(z) for z in ring]
    d2, l2 = hampel(rig, ring, complex(cand))
    w2, wl = want_hampel(ring, complex(cand))
    check(abs(d2 - w2) <= 1e-4 * max(w2, 1e-6) + 1e-6 and abs(l2 - wl) <= 1e-4 * wl,
          'prec_hampel %r / %r: d2 %g L2 %g, want %g %g' % (ring[:2], cand, d2, l2, w2, wl))
    print('hampel n %d cand %s: %s (d2 %.4g, L2 %.4g)' % (len(ring), cand, 'in' if d2 <= l2 else 'out', d2, l2))

# ---- PREC: the running sums halve at N = 8192 (MO_N is set just below it)
MO_N = 0x20018000 + 0x5EE0 + 0x3C
rig, pub = run(1, lambda f: 1000.0, 2.0)
rig.wr(MO_N, 8190)
rig.run(1.0)
check(rd(rig, MO_N) < 8192 and rd(rig, MO_N) > 2000, 'PREC: MO_N after the cap %d (want halved: 2000..8191)' % rd(rig, MO_N))
print('PREC halving: MO_N set to 8190 -> %d' % rd(rig, MO_N))

# ---- PREC on a steady part, FAST for comparison (MANUAL)
for speed in (1, 2):
    rig, pub = run(speed, lambda f: 1000.0, 7.0)
    late = [p for p in pub if p[0] > pub[0][0] + 2.0]
    gaps = [b[0] - a[0] for a, b in zip(late, late[1:])]
    check(gaps and max(gaps) < 0.4 and min(gaps) > 0.2, 'speed %d: publish gaps %r' % (speed, [round(g, 3) for g in gaps]))
    ns = [p[1] for p in late]
    ser = rd(rig, PR_SER, '<f')
    if speed == 1:
        check(max(ns) > 600 and max(ns) < 8192 and all(b >= a for a, b in zip(ns, ns[1:])),
              'PREC: the count should keep growing, no halving yet %r' % ns)
        check(0 < ser < 1e-3, 'PREC: PR_SER %g' % ser)
    else:
        check(max(ns) < 3 * min(ns) + 3, 'FAST: count should restart each publish %r' % ns)
        check(ser == 0, 'FAST: PR_SER %g' % ser)
    r = r_after(rig)
    check(abs(r - 1000) < 2.0, 'speed %d: R %.3f' % (speed, r))
    print('speed %d: %d publishes, N %s, R %.3f, PR_SER %.3g' % (speed, len(pub), ns, r, ser))

# ---- AUTO (the level check may change the level a few times at first): PREC still ends averaging
rig, pub = run(1, lambda f: 1000.0, 8.0, man=False)
ns = [p[1] for p in pub if p[0] > pub[0][0] + 5.0]
check(ns and all(b > a for a, b in zip(ns, ns[1:])) or (ns and max(ns) >= 512),
      'PREC AUTO: no running average after 5 s %r' % ns)
check(abs(r_after(rig) - 1000) < 2.0, 'PREC AUTO: R %.3f' % r_after(rig))
print('PREC AUTO: N %r, R %.3f' % (ns, r_after(rig)))

# ---- PREC, part change (MANUAL)
sw = {}


def zsw(f):
    return 2000.0 if sw.get('on') else 1000.0


rig = manual(M.own_rig(DutSource(z=zsw, noise_lsb=12), speed=1))
rig.run(2.0)
n_before = rd(rig, V_N)
sw['on'] = True
rig.run(2.0)
n_after = rd(rig, V_N)
r = r_after(rig)
check(abs(r - 2000) < 4.0, 'PREC after the part change: R %.3f' % r)
check(n_after < 1.5 * n_before, 'PREC: count %d before, %d after the change (should start over)' % (n_before, n_after))
print('PREC part change: N %d -> %d, R %.3f' % (n_before, n_after, r))
# the running average starts only with a window begun 250 ms or more after the part change
rig = manual(M.own_rig(DutSource(z=zsw, noise_lsb=12), speed=1))
sw['on'] = False
rig.run(3.0)
t_sw = rig.m.now()
tick_sw = rd(rig, 0x20000480)
sw['on'] = True
rig.run(3.0)
pubs = [p for p in rig.probe.normal(t_sw)]
# the first window kept after the change: the first publish whose follower has a larger count (the
# halving at 1024 makes a later drop, so the search goes forward)
k = next((i for i in range(len(pubs) - 1) if pubs[i]['tick'] > tick_sw and pubs[i + 1]['n'] > pubs[i]['n']), 0)
base = pubs[k]
# (v1.02.20: continuous capture, about twice the acquisitions per second; a running average would be above 1000)
check(pubs and any(p['n'] < 400 for p in pubs[:3]), 'PREC hold-off: no restart after the change %r' % [p['n'] for p in pubs[:4]])
check(tick_sw + 250 <= base['tfirst'] <= tick_sw + 1000,
      'PREC hold-off: the average starts at tick %d, the change at %d (want +250..+1000)' % (base['tfirst'], tick_sw))
print('PREC hold-off: change at tick %d, average from tick %d (+%d ms), N %r'
      % (tick_sw, base['tfirst'], base['tfirst'] - tick_sw, [p['n'] for p in pubs[:8]]))

# ---- PREC, probes lifted and the part put back: both start the average over
lift = {'z': 1000.0}
rig = manual(M.own_rig(DutSource(z=lambda f: lift['z'], noise_lsb=12), speed=1))
rig.run(2.0)
n_on = rd(rig, V_N)
lift['z'] = 1e12
rig.run(0.5)
n_lift = rd(rig, V_N)
rig.run(1.5)
n_open = rd(rig, V_N)
lift['z'] = 1000.0
rig.run(0.5)
n_back = rd(rig, V_N)
check(n_lift < n_on / 4, 'PREC lifted: count %d -> %d (should start over)' % (n_on, n_lift))
check(n_back < n_open, 'PREC part back: count %d -> %d (should start over)' % (n_open, n_back))
check(abs(r_after(rig) - 1000) < 2.0, 'PREC part back: R %.3f' % r_after(rig))
print('PREC lift: N %d, lifted %d / %d, back %d' % (n_on, n_lift, n_open, n_back))

# ---- PREC with spikes: +20 % for 3 ms in every 100 ms (one or two acquisitions; z() is called per
# sample, so the spike follows the emulated time). Taken in, they would pull R up by ~6 ohm.
clock = {}


def zspike(f):
    rig_ = clock.get('rig')
    return 1200.0 if rig_ is not None and (rig_.m.now() % 0.1) < 0.003 else 1000.0


rig = manual(M.own_rig(DutSource(z=zspike, noise_lsb=12), speed=1))
clock['rig'] = rig
rig.run(5.0)
r = r_after(rig)
check(abs(r - 1000) < 1.0, 'PREC spikes: R %.3f (the 20 %% spikes should stay out)' % r)
print('PREC spikes: R %.3f, N %d' % (r, rd(rig, V_N)))

# ---- the speed key, a saved 0, and speed 0 written directly (the calibration's window)
rig = M.own_rig(DutSource(z=lambda f: 1000.0, noise_lsb=12), speed=1)
seen = [rd(rig, V_SPEED)]
for _ in range(3):
    rig.press(KEY_SPEED)
    rig.run(0.3)
    seen.append(rd(rig, V_SPEED))
check(seen == [1, 2, 1, 2], 'speed key: %r (want PREC, FAST, PREC, FAST)' % seen)
print('speed key: %r' % seen)
rig = M.own_rig(DutSource(z=lambda f: 1000.0, noise_lsb=12), speed=0)
check(rd(rig, V_SPEED) == 1, 'a saved speed 0 loads as %d (want 1, PREC)' % rd(rig, V_SPEED))
rig, pub = run(1, lambda f: 1000.0, 0.5)
rig.m.uc.mem_write(V_SPEED, struct.pack('<I', 0))
pub.clear()
rig.run(6.0)
late = [p for p in pub if p[0] > pub[0][0] + 1.5] if pub else []
gaps = [b[0] - a[0] for a, b in zip(late, late[1:])]
check(gaps and min(gaps) > 0.9 and max(gaps) < 1.4, 'speed 0: publish gaps %r' % [round(g, 3) for g in gaps])
ns = [p[1] for p in late]
check(ns and max(ns) < 2 * min(ns) + 3, 'speed 0: count should restart each publish %r' % ns)
print('speed 0: N %r' % ns)

# ---- v1.02.46 (engine review option B): PREC's estimate from window means
ENG = 0x20018000 + 0x4D40           # OWN_ENG
EN_NS, EN_SEP = ENG + 0x38, ENG + 0x48
MO_CLS = 0x20018000 + 0x5EE0 + 0x30


def eng_run(z, seconds, noise=12, poke=None):
    # PREC (MANUAL) on z(f, t): (time, EN_NS, PR_SER, EN_SEP) at every publish
    clk = {}
    rig = manual(M.own_rig(DutSource(z=lambda f: z(f, clk['rig'].m.now() if 'rig' in clk else 0.0),
                                     noise_lsb=noise), speed=1))
    clk['rig'] = rig
    out = []
    t = rig.s['meas_tail'] & ~1

    def on_tail(uc_, addr, size, u):
        out.append((rig.m.now(), rd(rig, EN_NS), rd(rig, PR_SER, '<f'), rd(rig, EN_SEP, '<f')))
    rig.m.uc.hook_add(UC_HOOK_CODE, on_tail, begin=t, end=t)
    if poke:
        rig.run(seconds / 2)
        poke(rig)
        rig.run(seconds / 2)
    else:
        rig.run(seconds)
    return rig, out


# steady part: the windows count up with no restart, both errors set, the |Z| one shrinking
rig, out = eng_run(lambda f, t: 1000.0, 8.0)
ns = [o[1] for o in out]
late = [o for o in out if o[1] >= 4]
check(ns and max(ns) >= 20 and all(b == a + 1 for a, b in zip(ns[-20:], ns[-19:])),
      'B steady: windows should count up by 1, %r' % ns)
check(late and all(o[2] > 0 and o[3] > 0 for o in late), 'B steady: errors %r' % [(o[2], o[3]) for o in late[:3]])
check(late and late[-1][2] < late[0][2], 'B steady: |Z| error should shrink, %g -> %g' % (late[0][2], late[-1][2]))
check(abs(r_after(rig) - 1000) < 1.0, 'B steady: R %.3f' % r_after(rig))
print('B steady: n %s, PR_SER %.3g -> %.3g, EN_SEP %.3g' % (ns[-1:], late[0][2], late[-1][2], late[-1][3]))

# the memory stops at 240 windows (60 s)
rig, out = eng_run(lambda f, t: 1000.0, 4.0, poke=lambda r: r.wr(EN_NS, 236))
ns = [o[1] for o in out]
check(ns and ns[-1] == 240, 'B cap: n %r (want it to stop at 240)' % ns[-8:])
print('B cap: n %r' % ns[-6:])

# a part that drifts 0.2 %/s: the reading follows (the slow estimate starts again from the fast one)
rig, out = eng_run(lambda f, t: 1000.0 * (1 + 0.002 * t), 10.0)
ns = [o[1] for o in out]
now_z = 1000.0 * (1 + 0.002 * rig.m.now())
r = r_after(rig)
check(abs(r - now_z) < 4.0, 'B drift: R %.3f, part now %.3f (a full average would lag ~10 ohm)' % (r, now_z))
check(any(b < a for a, b in zip(ns, ns[1:])), 'B drift: no restart of the slow estimate %r' % ns)
print('B drift: R %.3f, part %.3f, n %r' % (r, now_z, ns[-10:]))

# a noise-limited window (class 0) gets an error too (before 1.02.46: 0, every digit shown). The emulated
# source gives no class-0 window that still reads, so the class is set to 0 for prec_se and put back after
rig = manual(M.own_rig(DutSource(z=lambda f: 1000.0, noise_lsb=12), speed=1))
keep, seen = {}, []


def to0(uc_, addr, size, u):
    keep['c'] = rd(rig, MO_CLS)
    rig.wr(MO_CLS, 0)


def back(uc_, addr, size, u):
    if 'c' in keep:
        seen.append((rd(rig, EN_NS), rd(rig, PR_SER, '<f'), rd(rig, EN_SEP, '<f')))
        rig.wr(MO_CLS, keep.pop('c'))
rig.m.uc.hook_add(UC_HOOK_CODE, to0, begin=rig.s['prec_se'] & ~1, end=rig.s['prec_se'] & ~1)
rig.m.uc.hook_add(UC_HOOK_CODE, back, begin=rig.s['meas_tail'] & ~1, end=rig.s['meas_tail'] & ~1)
rig.run(3.0)
late = [x for x in seen if x[0] >= 4]
early = [x for x in seen if x[0] < 4]
check(late and all(x[1] > 0 and x[2] > 0 for x in late), 'B class 0: errors %r' % late[:3])
check(early and all(x[1] == 0 and x[2] == 0 for x in early), 'B class 0, under 4 windows: no error yet %r' % early)
print('B class 0: %r' % [(x[0], '%.3g' % x[1]) for x in seen[-4:]])

# ---- v1.02.74: a change below the 1 % outlier limit, and one in the noise-limited class (no outlier test there):
# the average starts again from windows after the change, nothing of the old value left, and the spread is not
# swollen by the step (1.02.73: 1003.5 of 1005 0.75 s after the restart; open -> part 41 % high 1 s after it)
V_Z = 0x200050C4


def change(z0, z1, noise):
    rig, out = eng_run(lambda f, t: z0 if t < 5.0 else z1, 7.6, noise)
    ns = [o[1] for o in out if o[0] > 5.0]
    k = [i for i, (a, b) in enumerate(zip(ns, ns[1:])) if b < a]
    return rd(rig, V_Z, '<f'), ns, k, rd(rig, MO_CLS), out[-1][2]


z, ns, k, cls, ser = change(1000.0, 1005.0, 12)
check(len(k) == 1 and k[0] <= 3 and ns[k[0] + 1] == 2, 'step 0.5 %%: one restart within 4 windows, n %r' % ns)
check(abs(z - 1005) < 0.2 and 0 < ser < 1e-4, 'step 0.5 %%: |Z| %.3f, error %g' % (z, ser))
print('step 0.5 %%: |Z| %.3f, error %.2g, n %r' % (z, ser, ns))
for name, z0, z1 in (('open -> part', -2e10j, -4e8j), ('part -> part', -6e8j, -4e8j)):
    z, ns, k, cls, ser = change(z0, z1, 40)
    check(cls == 0, '%s: class %d (want 0, noise-limited)' % (name, cls))
    check(len(k) == 1 and k[0] <= 4 and ns[k[0] + 1] == 2, '%s: one restart within 5 windows, n %r' % (name, ns))
    check(abs(z / 4e8 - 1) < 0.02 and 0 < ser < 0.01, '%s: |Z| %.4g (want 4e8), error %g' % (name, z, ser))
    print('%s, noise-limited: |Z| %.4g, error %.2g, n %r' % (name, z, ser, ns))

print('test_own_prec: %d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
