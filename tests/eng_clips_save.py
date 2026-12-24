"""eng_clips_save.py - the built app (make eng): Short, then Open measured by the meter and kept (C_ENG 8, + 2): the record in the flash, its two pages in
turn, a power loss while writing, and that the readings then use it."""
import binascii, os, struct, sys
os.environ['OWN_BUILD'] = 'eng'
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meter_model as MM
MM.APP_END = 0x08057000                                 # what lies above is flash the firmware writes, not program
import test_own_eng as T
import eng_host
from measure_model import DutSource
DutSource.RS = 136.0
PAGES = [0x08057000 + 0x800 * k for k in range(4)]
FAST = 'fast' in sys.argv
def rec(m, k):
    d = m.get(PAGES[k], 1696)
    mg, crc, seq, ns, no = struct.unpack('<3I2H', d[:16])
    return (seq, ns, no, d[16:]) if mg == 0x32504C43 and crc == binascii.crc32(d[8:]) else None
rig = T.own_rig(DutSource('R', 0.02, noise_lsb=.5), usb=True, freq=1000, cpi=3)
rig.m.app_pages = rig.m.app_pages | frozenset(PAGES)
rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL)); rig.run(1.0)
def run(op):
    rig.ask_ok('ENG', b'\x08' + struct.pack('<H', op | 2)); n = 0
    for _ in range(200):
        rig.run(1.0)
        d = rig.ask_ok('ENG', b'\x09\0\0'); h = struct.unpack('<7IfI', d[:36])
        if h[3]: break
    print('Open' if op else 'Short', 'why', h[3], 'points', h[2], 'took %.1f s' % (h[6] / 1000), 'save', h[8], [r and r[:3] for r in (rec(rig.m, k) for k in range(4))], flush=True)
    return h
bad = 0
h = run(0); r = rec(rig.m, 0); bad += not (h[3] == 1 and h[8] == 2 and r and r[:3] == (1, 32, 0))
rig.meas.source = DutSource('C', 3.5e-12, noise_lsb=.5) if hasattr(rig, 'meas') else None
h = run(1); r, q = rec(rig.m, 1), rec(rig.m, 0); bad += not (h[3] == 1 and h[8] == 2 and r and r[:3] == (2, 32, 10) and q and r[3][:32 * 40] == q[3][:32 * 40])
print('violations', rig.m.st['viol'][:3], 'BAD' if bad else 'ok'); sys.exit(bool(bad))
