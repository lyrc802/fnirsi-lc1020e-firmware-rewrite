# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_avg.py - speed 1 = AVG (own/meas.s, owner 2026-12-02; was MEDIUM), in the emulator:
  - AVG: a publish every ~0.25 s; the window's accepted count 0x200011F4 keeps growing from publish
    to publish (the sums run on); a noisy 1 kohm reads within 2 ohm; FAST for comparison (its count
    starts over at every publish);
  - AVG, part change 1 kohm -> 2 kohm: the count starts over, the reading follows to 2 kohm; the
    running average starts only with a window begun >= 250 ms after the change (meas_avghold);
  - AVG, probes lifted, then the part back: the count starts over both times;
  - SLOW (speed 0): a publish every ~1 s and the count starts over at every publish (unchanged).
Usage: venv/bin/python -I tests/test_own_avg.py   (from the repository root; needs unicorn; ~1-2 min)
"""
import os, statistics, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn import UC_HOOK_CODE

V_N = 0x200011F4          # accepted count of the open window (meas_add)
V_R = 0x200050B8          # R (series) of the last publish
fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


def run(speed, z, seconds):
    """Publishes as (time, N before the close's reset, R after it) over the run."""
    rig = M.own_rig(DutSource(z=z, noise_lsb=12), speed=speed)
    uc = rig.m.uc
    pub, pend = [], []
    a = rig.s['meas_publish'] & ~1
    t = rig.s['meas_tail'] & ~1

    def on_pub(uc_, addr, size, u):
        pend[:] = [(rig.m.now(), struct.unpack('<I', bytes(uc_.mem_read(V_N, 4)))[0])]

    def on_tail(uc_, addr, size, u):
        if pend:
            pub.append(pend[0])
            pend.clear()
    uc.hook_add(UC_HOOK_CODE, on_pub, begin=a, end=a)
    uc.hook_add(UC_HOOK_CODE, on_tail, begin=t, end=t)
    rig.run(seconds)
    return rig, pub


def r_after(rig):
    return struct.unpack('<f', bytes(rig.m.uc.mem_read(V_R, 4)))[0]


# AVG on a steady part, also recording R at each publish
rs = {}
for speed in (1, 2):
    rig, pub = run(speed, lambda f: 1000.0, 6.0)
    late = [p for p in pub if p[0] > pub[0][0] + 2.0]
    gaps = [b[0] - a[0] for a, b in zip(late, late[1:])]
    check(gaps and max(gaps) < 0.4 and min(gaps) > 0.2, 'speed %d: publish gaps %r' % (speed, [round(g, 3) for g in gaps]))
    ns = [p[1] for p in late]
    if speed == 1:
        check(all(b > a for a, b in zip(ns, ns[1:])), 'AVG: count does not keep growing %r' % ns)
        check(ns[-1] > 2 * ns[0], 'AVG: count %r' % ns)
    else:
        check(max(ns) < 3 * min(ns) + 3, 'FAST: count should restart each publish %r' % ns)
    r = r_after(rig)
    check(abs(r - 1000) < 2.0, 'speed %d: R %.3f' % (speed, r))
    print('speed %d: %d publishes, N %s .. %s, R %.3f' % (speed, len(pub), ns[:1], ns[-1:], r))

# AVG, part change at t0 + 3 s
sw = {}


def zsw(f):
    return 2000.0 if sw.get('on') else 1000.0


rig = M.own_rig(DutSource(z=zsw, noise_lsb=12), speed=1)
rig.run(3.0)
n_before = struct.unpack('<I', bytes(rig.m.uc.mem_read(V_N, 4)))[0]
sw['on'] = True
rig.run(3.0)
n_after = struct.unpack('<I', bytes(rig.m.uc.mem_read(V_N, 4)))[0]
r = r_after(rig)
check(abs(r - 2000) < 4.0, 'AVG after the part change: R %.3f' % r)
check(n_after < 1.5 * n_before, 'AVG: count %d before, %d after the change (should start over)' % (n_before, n_after))
print('AVG part change: N %d -> %d, R %.3f' % (n_before, n_after, r))
# the running average starts only with a window begun 250 ms or more after the part change
# (meas_avghold, owner 2026-12-02), and it does start (within 1 s)
rig = M.own_rig(DutSource(z=zsw, noise_lsb=12), speed=1)
sw['on'] = False
rig.run(3.0)
t_sw = rig.m.now()
tick_sw = struct.unpack('<I', bytes(rig.m.uc.mem_read(0x20000480, 4)))[0]
sw['on'] = True
rig.run(3.0)
pubs = [p for p in rig.probe.normal(t_sw)]
k = len(pubs) - 1
while k > 0 and pubs[k - 1]['n'] < pubs[k]['n'] and pubs[k - 1]['tick'] > tick_sw:
    k -= 1
base = pubs[k]
check(pubs and any(p['n'] < 150 for p in pubs[:3]), 'AVG hold-off: no restart after the change %r' % [p['n'] for p in pubs[:4]])
check(tick_sw + 250 <= base['tfirst'] <= tick_sw + 1000,
      'AVG hold-off: the average starts at tick %d, the change at %d (want +250..+1000)' % (base['tfirst'], tick_sw))
print('AVG hold-off: change at tick %d, average from tick %d (+%d ms), N %r'
      % (tick_sw, base['tfirst'], base['tfirst'] - tick_sw, [p['n'] for p in pubs[:8]]))

# AVG, probes lifted and the part put back: both start the average over
lift = {'z': 1000.0}
rig = M.own_rig(DutSource(z=lambda f: lift['z'], noise_lsb=12), speed=1)
rd_n = lambda: struct.unpack('<I', bytes(rig.m.uc.mem_read(V_N, 4)))[0]
rig.run(3.0)
n_on = rd_n()
lift['z'] = 1e12
rig.run(0.5)
n_lift = rd_n()
rig.run(1.5)
n_open = rd_n()
lift['z'] = 1000.0
rig.run(0.5)
n_back = rd_n()
check(n_lift < n_on / 4, 'AVG lifted: count %d -> %d (should start over)' % (n_on, n_lift))
check(n_back < n_open, 'AVG part back: count %d -> %d (should start over)' % (n_open, n_back))
check(abs(r_after(rig) - 1000) < 2.0, 'AVG part back: R %.3f' % r_after(rig))
print('AVG lift: N %d, lifted %d / %d, back %d' % (n_on, n_lift, n_open, n_back))

# SLOW unchanged
rig, pub = run(0, lambda f: 1000.0, 6.0)
late = [p for p in pub if p[0] > pub[0][0] + 1.5]
gaps = [b[0] - a[0] for a, b in zip(late, late[1:])]
check(gaps and min(gaps) > 0.9 and max(gaps) < 1.4, 'SLOW: publish gaps %r' % [round(g, 3) for g in gaps])
ns = [p[1] for p in late]
check(max(ns) < 2 * min(ns) + 3, 'SLOW: count should restart each publish %r' % ns)
print('SLOW: N %r' % ns)

print('test_own_avg: %d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
