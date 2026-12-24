"""eng_clips_zy.py terms.bin ocal-area.bin short.json open.json - the built app (make eng): with a real calibration and real raw points of the clips in
the flash, ne_clip_zy, a reading and the fits' share against the same sums in Python (lc1020e/tools/ppm/clip_apply.py)."""
import binascii, cmath, json, math, os, struct, sys
os.environ['OWN_BUILD'] = 'eng'
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.expanduser('~/projects/lc1020e/tools/ppm')]
from unicorn.arm_const import UC_ARM_REG_S0
import test_own_ocal as O
from clip_apply import Cal
a, b, sj, oj = sys.argv[1:5]
fcal, area = open(a, 'rb').read(), open(b, 'rb').read()
C = Cal(fcal, area)
S, Op = (json.load(open(x))['points'] for x in (sj, oj))
body = struct.pack('<I2H', 7, 32, 10) + b''.join(struct.pack('<I4B7f2H', *p) for p in S + Op)
rec = struct.pack('<II', 0x32504C43, binascii.crc32(body)) + body
O.OCAL_PAGES = O.OCAL_PAGES | frozenset(range(0x08057000, 0x08059000, 0x800))
rig = O.DRig(); m = rig.m
m.put(0x08067000, fcal)
gain = C.gain[:332]
m.uc.mem_write(0x08059000, gain * 6)
rig.wr(O.OWN_OCAL + 0x28, 0x08059000)
NE = 0x20010B48
rig.wr(NE, 0x31454E45)
m.put(0x08057800, rec); m.uc.mem_write(0x08057800, rec)            # page 1: the only one of the Kelvin set (below 0x08059000 the emulator has plain memory)
f2 = lambda x: struct.unpack('<f', struct.pack('<I', x))[0]
nodes = (100, 1000, 10000, 20000, 30000, 50000, 70000, 100000)
def want(f, c):
    g = min(c, 4) if c < 8 else 0
    pt = lambda fs, k: C.point(S[k if k < 2 else 2 + (k - 2) * 5 + g]) if fs is nodes else C.point(Op[k])
    def br(fs):
        k = 0
        while k < len(fs) - 2 and f > fs[k + 1]: k += 1
        return k, min(1, max(0, (f - fs[k]) / (fs[k + 1] - fs[k])))
    on = [p[0] for p in Op]; k, w = br(on)
    y = f * ((1 - w) / pt(on, k) / on[k] + w / pt(on, k + 1) / on[k + 1])
    k, w = br(nodes); z0, z1 = pt(nodes, k), pt(nodes, k + 1)
    l0, l1 = z0.imag / nodes[k], z1.imag / nodes[k + 1]
    return complex(z0.real + w * (z1 - z0).real, f * (l1 if k == 0 else l0 + w * (l1 - l0))), y
bad = 0
for f in (20, 60, 100, 700, 1000, 3000, 10000, 12000, 25000, 50000, 85000, 100000):
    for c in (0, 1, 4, 6, 25):
        m.uc.reg_write(UC_ARM_REG_S0, struct.unpack('<I', struct.pack('<f', f))[0])
        ok = rig.call('ne_clip_zy', c, 0, 0x20022000)
        v = struct.unpack('<4f', bytes(m.uc.mem_read(0x20022000, 16))); z, y = want(f, c)
        e = max(abs(complex(*v[:2]) - z) / abs(z), abs(complex(*v[2:]) - y) / abs(y))
        bad += not (ok == 1 and e < 2e-5)
        if c in (0, 4): print('%6d Hz c %2d: Zs %.4f %+.4f mohm, C %.4f pF, G as pF %.4f | off %.1e' % (f, c, 1e3*v[0], 1e3*v[1], v[3]*1e12/2/math.pi/f, v[2]*1e12/2/math.pi/f, e))
rig.wr(NE + 4, 0x80); bad += rig.call('ne_clip_zy', 0, 0, 0x20022000) != 0; rig.wr(NE + 4, 0)
bad += rig.call('ne_clip_zy', 0, 1, 0x20022000) != 0
print('option off and probes without a record: old way', 'ok' if not bad else 'BAD'); sys.exit(bool(bad))
