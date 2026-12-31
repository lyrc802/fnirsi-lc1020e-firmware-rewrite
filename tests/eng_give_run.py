# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_give_run.py F US [STEPS [FROM,BY]] - the built app on the emulated meter with 10 nF: a sampling plan sent over USB (request 16, lc1020e/tools/ppm/give.py) is used, reads the same C as the usual plan, loses nothing, and f 0 brings the usual plan back."""
import math, os, struct, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + '/../../lc1020e/tools/ppm']
import test_own_eng as T, give
from measure_model import DutSource
DutSource.RS = 136.0
f, us = int(sys.argv[1]), float(sys.argv[2]); p = give.plan(f, us, int(sys.argv[3]) if len(sys.argv) > 3 else 625); grp = tuple(map(int, sys.argv[4].split(','))) if len(sys.argv) > 4 else (0, 0); rig = T.own_rig(DutSource('C', 1e-8, noise_lsb=1.0), usb=True, freq=f, cpi=2)
rig.wr(T.V_FREQ, f)
def look(what):
    rig.run(1.); a = T.eng(rig)
    for _ in range(12):                                     # the meter may start again by itself (gains): wait for a reading
        rig.run(.5); e = T.eng(rig); n = T.eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0')); z = n['z']
        if n['ready'] and n['n'] >= 3: break
    if not abs(z): sys.exit(what + ': no reading in 7 s')
    print('%-6s %d Hz: made %.3f, %d averaged, %d steps, C %.4f nF, lost %d' % (what, f, e.hz, e.many, e.dn, 1e9 / (2 * math.pi * e.hz * abs(z)), e.lost - a.lost), flush=True); return e
a = look('usual'); rig.ask_ok('ENG', struct.pack('<BHIBHHBHH', 16, f, p['a'], p['n'], p['many'], p['m'], p['small'], *grp)); b = look('given'); rig.ask_ok('ENG', struct.pack('<BHIBHHB', 16, 0, 0, 0, 0, 0, 0)); c = look('back')
ok = (b.many, b.dn) == (p['many'], p['m']) and abs(b.hz - p['made']) < .01 and (c.many, c.dn) == (a.many, a.dn); print('ok' if ok else 'FAIL'); sys.exit(not ok)
