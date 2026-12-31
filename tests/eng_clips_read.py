# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_clips_read.py terms.bin store.bin - the built app: readings with a Short / Open in the flash (clips.s, eng_clips.c ne_clip_zy) against the sum
in Python: true = (D - Zs) / (1 - (D - Zs) Yo), D = the same part read in the socket without a record. Socket and Kelvin set;
the planted points: 20 mohm / 50 nH, 3.5 pF, the same in every range, so the clips' cable factor is 1. The two files: a stored correction of a meter
(without one the leads' own way is not used), 0x08067000 and 0x08062000 (a CAL1 record)."""
import binascii, cmath, math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meter_model as MM
MM.APP_END = 0x08056000
import test_own_eng as T
from measure_model import DutSource
from test_own_ampui import clip_page
import test_own_store as O
DutSource.RS = 136.0
fcal, store = (open(a, 'rb').read() for a in sys.argv[1:3])
base = [(O.FCAL, fcal), (O.STORE, store)]
C = O.DRig(store[:O.REC_SIZE]); C.m.app_pages |= {O.FCAL, O.FCAL + 0x800}; C.m.put(O.FCAL, fcal)


def F(f, c5, c6, c8):
    """The firmware's own correction of these gains, at the signal where its curves are 0."""
    k, _, z = O.gain_call(C, (c5, c6, c8), 1141.0, 1141.0, freq=f)
    return z if k else 1


def planted(f, c5, c6, c8, lv, z):
    """As the chip reads it: at the frequency really made (69231 Hz: 69230.77), gains not corrected."""
    m = O.made(C, f) / f
    return (complex(z.real, z.imag * m) if abs(z) < 1e3 else z / m) / F(f, c5, c6, c8)


page = clip_page(1, raw=planted)
CABLE = 8.4, 2.84                               # a cable (eng_clips.c nk_cable) like that of real clips: 1 / a, b / a, R in 100 kohm, f in 100 kHz
cable = lambda c8, f: 1 - (1e-3, 1e-2, .1, 1)[c8] * (f / 1e5) ** 2 / complex(CABLE[0], CABLE[1] * f / 1e5)


def cable_page():
    """The same leads read through the cable: the Open's last three in range 10 kohm."""
    b = bytearray(clip_page(1, raw=planted)[8:]); fo = (20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000, 50000, 69231, 100000)
    for j, f in enumerate(fo):
        c = (0, 7, 3) if j < 10 else (0, 4, 2); q = planted(f, *c, .2, 1 / (2j * math.pi * f * 3.5e-12)) * cable(c[2], O.made(C, f))
        struct.pack_into('<2BH4f', b, 8 + 20 * (34 + j), c[0] | c[1] << 3 | c[2] << 6, 0, 2000, q.real, q.imag, 900., 900.)
    return struct.pack('<2I', 0x34504C43, binascii.crc32(bytes(b))) + bytes(b)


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
        rig = T.own_rig(DutSource(kind, v, noise_lsb=.3), usb=False, freq=fs[0], cpi=2)
        rig.wr(0x2000117C, probes)
        for f in fs:
            rig.wr(T.V_FREQ, f); rig.run(4.0)
            z[name, f] = cmath.rect(T.flt(rig.rd(T.V_Z)), math.radians(T.flt(rig.rd(0x200050CC))))
        bad += rig.m.st['end'] is not None or bool(rig.m.st['viol'])
    for f in fs:
        w = 2 * math.pi * O.made(C, f); D = z['none', f] - complex(.02, w * 5e-8); want = D / (1 - D * 1j * w * 3.5e-12)
        e = [abs(z[n, f] / want - 1) for n in ('socket', 'kelvin')]; ok = max(e) < 2e-4; bad += not ok
        print('%s %g, %6d Hz: as is %.6g %+.4f deg, socket %.6g %+.4f, the sum %.6g %+.4f; off %.1e, Kelvin %.1e %s' % (kind, v, f, *(g(x) for x in (z['none', f], z['socket', f], want)
              for g in (abs, lambda q: math.degrees(cmath.phase(q)))), *e, 'ok' if ok else 'BAD'), flush=True)
z = {}
for name, probes in (('none', 2), ('kelvin', 0)):       # and through the cable
    plant[:] = [(0x08056000, cable_page())] if probes == 0 else []
    rig = T.own_rig(DutSource('R', 470e3, noise_lsb=.3), usb=False, freq=20000, cpi=2); rig.wr(0x2000117C, probes)
    for f in (20000, 100000):
        rig.wr(T.V_FREQ, f); rig.run(4.0)
        z[name, f] = cmath.rect(T.flt(rig.rd(T.V_Z)), math.radians(T.flt(rig.rd(0x200050CC))))
for f in (20000, 100000):
    w = 2 * math.pi * O.made(C, f); D = z['none', f] / cable(3, O.made(C, f)) - complex(.02, w * 5e-8); want = D / (1 - D * 1j * w * 3.5e-12)
    e = abs(z['kelvin', f] / want - 1); bad += e > 3e-4
    print('cable, R 470000, %6d Hz: as is %.6g %+.4f deg, clips %.6g %+.4f, the sum %.6g %+.4f; off %.1e %s' % (f, *(g(x) for x in (z['none', f], z['kelvin', f], want)
          for g in (abs, lambda q: math.degrees(cmath.phase(q)))), e, 'ok' if e <= 3e-4 else 'BAD'), flush=True)
sys.exit(bool(bad))
