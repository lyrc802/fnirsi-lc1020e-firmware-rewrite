# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_clips_read.py terms.bin ocal-area.bin - the built app: readings with a Short / Open in the flash (clips.s, eng_clips.c ne_clip_zy) against the sum
in Python: true = (D - Zs) / (1 - (D - Zs) Yo), D = the same part read in the socket without a record. Socket and Kelvin set;
the planted points: 20 mohm / 50 nH, 3.5 pF, the same in every range, so the clips' cable factor is 1. The two files: a stored correction of a meter
(without one the leads' own way is not used), 0x08067000 and 0x08062000."""
import cmath, math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.path.expanduser('~/projects/lc1020e/tools/ppm'))
import meter_model as MM
MM.APP_END = 0x08056000
import test_own_eng as T
from measure_model import DutSource
from test_own_ampui import clip_page
from test_own_ocal import record
from clip_apply import Cal
DutSource.RS = 136.0
fcal, area = (open(a, 'rb').read() for a in sys.argv[1:3]); C = Cal(fcal, area)
base = [(0x08067000, fcal)]
for s in (0, 8192):                                     # the test chip's own number in the records
    n, seq = struct.unpack_from('<II', area, s + 8); base.append((0x08062000 + s, record(area[s + 64:s + n], seq, socrc=struct.unpack_from('<I', area, s + 0x1C)[0])))
page = clip_page(1, raw=lambda f, c5, c6, c8, lv, z: z / (C.point([f, c5, c6, c8, 0, lv, 1.0, 0.0, 0, 0, 0, 0]) or 1))      # a cell without a correction: as measured
load, plant = MM.Meter.load_own, []
def load_own(self, *a, **k):
    r = load(self, *a, **k)
    for ad, d in base + plant: self.put(ad, d)
    return r
MM.Meter.load_own = load_own
bad = 0
for kind, v, fs in (('R', 1.0, (1000, 100000)), ('R', 10.0, (100, 12000, 100000)), ('C', 220e-12, (1000, 10000, 100000)), ('R', 470e3, (1000, 20000))):
    z = {}
    for name, sets, probes in (('none', (), 2), ('socket', (2,), 2), ('kelvin', (0,), 0)):
        plant[:] = [(0x08056000 + 0x1000 * s, page) for s in sets]
        rig = T.own_rig(DutSource(kind, v, noise_lsb=.3), usb=True, freq=fs[0], cpi=2)
        rig.wr(0x2000117C, probes)
        for f in fs:
            rig.wr(T.V_FREQ, f); rig.run(4.0)
            z[name, f] = cmath.rect(T.flt(rig.rd(T.V_Z)), math.radians(T.flt(rig.rd(0x200050CC))))
        bad += rig.m.st['end'] is not None or bool(rig.m.st['viol'])
    for f in fs:
        w = 2 * math.pi * f; D = z['none', f] - complex(.02, w * 5e-8); want = D / (1 - D * 1j * w * 3.5e-12)
        e = [abs(z[n, f] / want - 1) for n in ('socket', 'kelvin')]; ok = max(e) < 2e-4; bad += not ok
        print('%s %g, %6d Hz: as is %.6g %+.4f deg, socket %.6g %+.4f, the sum %.6g %+.4f; off %.1e, Kelvin %.1e %s' % (kind, v, f, *(g(x) for x in (z['none', f], z['socket', f], want)
              for g in (abs, lambda q: math.degrees(cmath.phase(q)))), *e, 'ok' if ok else 'BAD'), flush=True)
sys.exit(bool(bad))
