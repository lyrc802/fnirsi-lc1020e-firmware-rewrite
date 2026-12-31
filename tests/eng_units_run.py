# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_units_run.py F - the built app on the emulated meter with 10 nF: with option 0x08 (ne_units) the generator's table changes from round to round of the 16 shifts, no batch is lost, C is the same as without. Exit 0 = fine."""
import math, os, struct, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]
import test_own_eng as T
from measure_model import DutSource
DutSource.RS = 136.0
f = int(sys.argv[1]); TAB = 0x20010648; rig = T.own_rig(DutSource('C', 1e-8, noise_lsb=1.0), usb=True, freq=f, cpi=2)
rig.wr(T.V_FREQ, f)


def table(e): return [rig.rd(TAB + 4 * j) for j in range(e.dn // 2)]


def look(what):
    rig.run(1.); a = T.eng(rig)
    for _ in range(12):
        rig.run(.5); e = T.eng(rig); n = T.eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0')); z = n['z']
        if n['ready'] and n['n'] >= 3: break
    if not abs(z): sys.exit(what + ': no reading in 7 s')
    seen, r0 = {tuple(table(e))}, e.round
    for _ in range(4): rig.run(16.5 / f); seen.add(tuple(table(T.eng(rig))))
    e = T.eng(rig); c = 1e9 / (2 * math.pi * e.hz * abs(z)); print('%-7s %d Hz: %d steps, %d averaged, C %.4f nF, lost %d, tables %d, rounds %d in 4, late %d' % (what, f, e.dn, e.many, c, e.lost - a.lost, len(seen), e.round - r0, e.late), flush=True); return c, len(seen), e


a = look('usual'); opt = a[2].opt; rig.ask_ok('ENG', struct.pack('<BH', 5, opt ^ 8)); b = look('switched'); rig.ask_ok('ENG', struct.pack('<BH', 5, opt)); c = look('usual')
on, off = (a, b) if opt & 8 else (b, a); ok = opt & 8 and b[2].opt == opt ^ 8 and off[1] == 1 and on[1] >= 4 and c[1] >= 4 and abs(b[0] / a[0] - 1) < 3e-4 and b[2].lost == a[2].lost; print('ok' if ok else 'FAIL'); sys.exit(not ok)
