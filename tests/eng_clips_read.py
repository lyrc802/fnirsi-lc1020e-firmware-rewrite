"""eng_clips_read.py terms.bin ocal-area.bin short.json open.json - the built app (make eng) with a real calibration and real clips in the flash: readings
with the clips' record against the old Short / Open (NE_O_OLDCLIPS) and against the sum in Python. The part is ideal, so the reading must move by exactly
what the clips take out."""
import binascii, cmath, json, math, os, struct, sys
os.environ['OWN_BUILD'] = 'eng'
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.expanduser('~/projects/lc1020e/tools/ppm')]
import meter_model as MM
MM.APP_END = 0x08057000
import test_own_eng as T, test_own_control as TC, test_own_measure as TM
import eng_host
from measure_model import DutSource
from clip_apply import Cal
DutSource.RS = 136.0
fcal, area, S, Op = open(sys.argv[1], 'rb').read(), bytearray(open(sys.argv[2], 'rb').read()), *(json.load(open(x))['points'] for x in sys.argv[3:5])
C = Cal(fcal, bytes(area))
import test_own_ocal as O
imgs = []
for s in (0, 8192):                                     # the test chip's own number in the records
    n, seq = struct.unpack_from('<II', area, s + 8); imgs.append(O.record(bytes(area[s + 64:s + n]), seq, socrc=struct.unpack_from('<I', area, s + 0x1C)[0]))
body = struct.pack('<I2H', 7, 32, 10) + b''.join(struct.pack('<I4B7f2H', *p) for p in S + Op)
rec = struct.pack('<II', 0x32504C43, binascii.crc32(body)) + body
load = MM.Meter.load_own if hasattr(MM, 'Meter') else TC.OwnMeter.load_own
def load_own(self, *a, **k):
    r = load(self, *a, **k)
    for ad, d in ((0x08062000, imgs[0]), (0x08064000, imgs[1]), (0x08067000, fcal), (0x08057800, rec)):
        self.put(ad, d)
    return r
MM.Meter.load_own = load_own
NODES = (100, 1000, 10000, 20000, 30000, 50000, 70000, 100000)
def clips(f, c):
    g = min(c, 4) if c < 8 else 0
    def br(fs):
        k = 0
        while k < len(fs) - 2 and f > fs[k + 1]: k += 1
        return k, min(1, max(0, (f - fs[k]) / (fs[k + 1] - fs[k])))
    on = [p[0] for p in Op]; k, w = br(on); y = f * ((1 - w) / C.point(Op[k]) / on[k] + w / C.point(Op[k + 1]) / on[k + 1])
    pt = lambda k: C.point(S[k if k < 2 else 2 + (k - 2) * 5 + g])
    k, w = br(NODES); a, b = pt(k), pt(k + 1); la, lb = a.imag / NODES[k], b.imag / NODES[k + 1]
    return complex(a.real + w * (b - a).real, f * (lb if k == 0 else la + w * (lb - la))), y
bad = 0
for kind, v, fs in (('R', 10.0, (1000, 100000, 60, 12000)), ('R', 1.0, (50000,)), ('C', 220e-12, (1000, 10000, 100000)), ('R', 470e3, (1000, 20000))):
    rig = T.own_rig(DutSource(kind, v, noise_lsb=.3), usb=True, freq=fs[0], cpi=3)
    for f in fs:
        rig.wr(T.V_FREQ, f); z = {}
        for o in (eng_host.O_ALL | 0x80, eng_host.O_ALL, 0):
            rig.ask_ok('ENG', b'\5' + struct.pack('<H', o)); rig.run(3.5)
            z[o] = cmath.rect(T.flt(rig.rd(T.V_Z)), math.radians(T.flt(rig.rd(0x200050CC))))
        c5, c6, c8 = (rig.rd8(a) for a in (0x200011C5, 0x200011C6, 0x200011C8))
        zs, yo = clips(T.eng(rig).hz, 8 * c8 + c6); D = z[eng_host.O_ALL | 0x80] - zs; want = D / (1 - D * yo)
        e = abs(z[eng_host.O_ALL] / want - 1); eo = abs(z[0] / want - 1)
        ok = e < 2e-4 and rig.m.st['end'] is None and not rig.m.st['viol']; bad += not ok
        print('%s %g, %6d Hz cell %d %d %d: old clips %.6g %+.4f deg, new %.6g %+.4f deg, off the sum %.1e (old engine %.1e) %s' % (kind, v, f, c5, c6, c8, abs(z[eng_host.O_ALL | 0x80]), math.degrees(cmath.phase(z[eng_host.O_ALL | 0x80])), abs(z[eng_host.O_ALL]), math.degrees(cmath.phase(z[eng_host.O_ALL])), e, eo, 'ok' if ok else 'BAD'), flush=True)
sys.exit(bool(bad))
