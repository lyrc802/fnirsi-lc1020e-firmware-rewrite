# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_clips_save.py [kelvin|probes|socket] - the built app: Short, then Open measured by the meter and kept (C_ENG 14): every point and gain
step, the record in the flash, the two pages of its set in turn, the other sets' pages untouched. TABLE=file: and
the table fit that follows. Some minutes."""
import binascii, math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meter_model as MM
MM.APP_END = 0x08056000                                 # what lies above is flash the firmware writes, not program
import test_own_eng as T
from test_own_store import STORE_PAGES
from measure_model import DutSource
DutSource.RS = 136.0
import test_own_control as O; O.OwnMeter.app_top = 0x08056000       # the clips' pages: real flash operations, not program
SET = ['kelvin', 'probes', 'socket'].index(sys.argv[1]) if len(sys.argv) > 1 else 0
PAGES = [0x08056000 + 0x800 * k for k in range(6)]
NS, NO, LEN = 34, 13, 16 + 47 * 20 + 56 * 12 + 56 + 240      # points, gain steps, ne_path, the Open's extra points
def rec(m, k):
    d = m.get(PAGES[k], LEN)
    mg, crc, seq, ns, no = struct.unpack('<3I2H', d[:16])
    return (seq, ns, no, d[16:]) if mg == 0x34504C43 and crc == binascii.crc32(d[8:]) else None
def points(d, n): return [(c & 7, c >> 3 & 7, c >> 6, lv / 1e4, complex(zr, zi), av, ai) for c, _p, lv, zr, zi, av, ai in struct.iter_unpack('<2BH4f', d[:20 * n])]
rig = T.own_rig(DutSource('R', 0.02, noise_lsb=.5), usb=True, freq=1000, cpi=2)
rig.m.app_pages = rig.m.app_pages | frozenset(PAGES) | STORE_PAGES | {0x08067000, 0x08067800}
rig.run(1.0)
if os.environ.get('TABLE'): rig.wr(0x20000580, open(os.environ['TABLE'], 'rb').read())      # a meter's factory table, 0x5A0 bytes
rig.wr(0x2000117C, SET and SET or 0)
def run(op):
    rig.ask_ok('ENG', bytes((14, SET, op))); rig.run(.5)
    for _ in range(300):
        rig.run(1.0)
        d = rig.ask_ok('ENG', b'\x09\0\0'); h = struct.unpack('<7IfI', d[:36])
        if h[3]: break
    print('Open' if op else 'Short', 'why', h[3], 'points', h[2], 'took %.1f s' % (h[6] / 1000), 'save', h[8], [r and r[:3] for r in (rec(rig.m, k) for k in range(6))], flush=True)
    return h
bad = 0
def show(d, op):
    global bad
    for c5, c6, c8, lv, z, av, ai in points(d[NS * 20:] if op else d, NO if op else NS):
        print('  %d%d%d %.4f V  %.5g %+.5gj  %.0f %.0f' % (c5, c6, c8, lv, z.real, z.imag, av, ai))
    st = d[47 * 20 + 336 * op:][:336]
    for j, (lo, hi, a) in enumerate(struct.iter_unpack('<3f', st)):
        ok = lo and abs(hi / lo / 2 - 1) < 1.5e-3 and abs(a) < 2e-3; bad += not ok
        print('  step %d -> %d  %.1f %.1f  %+.4f %%  %+.4f deg %s' % (*((j // 3, j // 3 + 1) if j < 21 else (j - 21, j - 20)), lo, hi, 100 * (hi / lo / 2 - 1) if lo else 9, math.degrees(a), '' if ok else 'BAD'))
h = run(0); a = 2 * SET; r = rec(rig.m, a); bad += not (h[3] == 1 and h[8] == 2 and r and r[:3] == (1, NS, 0)); show(r[3], 0)
rig.meas.source = DutSource('C', 3.5e-12, noise_lsb=.5)
h = run(1); r, q = rec(rig.m, a + 1), rec(rig.m, a); bad += not (h[3] == 1 and h[8] == 2 and r and r[:3] == (2, NS, NO) and q and r[3][:NS * 20] == q[3][:NS * 20]); show(r[3], 1)
bad += any(rec(rig.m, k) for k in range(6) if k // 2 != SET)
if os.environ.get('TABLE'):                             # the meter's own correction from it: made by itself after the Open (eng_tab.c), then in use
    own = None
    for _ in range(120):
        if not rig.rd(0x2001D284): break
        rig.run(1.0)
    why = rig.rd(0x2001D284 + 4); print('table fit: state', rig.rd(0x2001D284), 'why', why, 'raise count', rig.m.st['viol'][:1]); bad += why != 10
    rig.wr(0x2000117C, SET)
    for part, val in (('R', 1000.0), ('R', 10.0), ('C', 1e-9)):
        rig.meas.source = DutSource(part, val, noise_lsb=.5); rig.run(6.0); z, th = struct.unpack('<2f', struct.pack('<2I', rig.rd(T.V_Z), rig.rd(T.V_Z + 4))); print('  then reads', part, val, '|Z| %.6g' % z)
print('violations', rig.m.st['viol'][:3], 'BAD' if bad else 'ok'); sys.exit(bool(bad or rig.m.st['viol']))
