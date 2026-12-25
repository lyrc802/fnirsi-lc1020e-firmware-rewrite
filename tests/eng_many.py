# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_many.py [cpi] - the built app (make eng), new engine on: many samples a period (ne_many) at low frequencies: reading, lost samples, room in time."""
import math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_eng as T
import eng_host
from measure_model import DutSource

cpi = float(sys.argv[1]) if len(sys.argv) > 1 else 3
fs = [int(x) for x in sys.argv[2].split(',')] if len(sys.argv) > 2 else (1000, 100, 60, 120, 700, 2500, 10000)
rig = T.own_rig(DutSource('R', 1000.0, noise_lsb=1.0), usb=True, freq=1000, cpi=cpi)
rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL | (0x20 if 'plain' in sys.argv else 0)))
rig.run(1.0)
bad = 0
for f in fs:
    rig.wr(T.V_FREQ, f)
    rig.run(2.0)
    a = T.eng(rig)
    rig.run(1.0)
    b = T.eng(rig)
    per = (b.batches - a.batches) * b.k / b.hz if b.hz else 0
    zz = struct.unpack('<f', struct.pack('<I', rig.rd(0x200050C4)))[0]
    d = [x for x in b.ring if x.n][-12:]
    print('   ', ' '.join('%.0f/%.0f' % (abs(complex(x.vr, x.vi)), abs(complex(x.ir, x.ii))) for x in d), 'level %.2f' % struct.unpack('<f', struct.pack('<I', rig.rd(T.V_LEVEL)))[0], 'codes', d[-1].codes)
    ok = b.lost == a.lost and b.k and b.dw - b.dr < 2 and (per > .85 or b.half) and b.m.own == 1
    bad += not ok
    print('cpi %g %6d Hz: made %.3f, %d in one, %d batches in 1 s (%.0f %% of the time), lost %d, late %d of 128, end %r, |Z| %.2f %s' % (
        cpi, f, b.hz, b.many, b.batches - a.batches, 100 * per, b.lost - a.lost, b.late, rig.m.st['end'], zz, 'ok' if ok else 'FAIL'), flush=True)
sys.exit(bool(bad))
