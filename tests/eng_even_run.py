# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_even_run.py F - the built app on the emulated meter with 10 nF, nothing sent over USB: the plan it uses by itself is that of eng_plan.py even(), it reads 10 nF at -90 degrees and loses nothing."""
import cmath, math, os, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]
import eng_plan as P, test_own_eng as T
from measure_model import DutSource
DutSource.RS = 136.0
f = int(sys.argv[1]); w = P.even(f); rig = T.own_rig(DutSource('C', 1e-8, noise_lsb=1.0), usb=True, freq=f, cpi=2); rig.wr(T.V_FREQ, f); rig.run(1.2); a = T.eng(rig)
for _ in range(12):
    rig.run(.5); e = T.eng(rig); n = T.eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0')); z = n['z']
    if n['ready'] and n['n'] >= 3: break
c = 1e9 / (2 * math.pi * e.hz * abs(z)) if abs(z) else 0; ang = math.degrees(cmath.phase(z)) if abs(z) else 0
ok = (e.many, e.dn, e.nb) == (w['many'], w['m'], w['n']) and abs(c - 10) < .01 and abs(ang + 90) < .1 and e.lost == a.lost
print('%6d Hz: made %.2f, %d averaged, %d steps (rule %d, %d), C %.4f nF, angle %.3f, lost %d: %s' % (f, e.hz, e.many, e.dn, w['many'], w['m'], c, ang, e.lost - a.lost, 'ok' if ok else 'FAIL'), flush=True); sys.exit(not ok)
