# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_clips_run.py [short|open] - the built app (make eng): the clips' run (eng_clips.c) goes through and gives the meter back."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_eng as T
import eng_host
from measure_model import DutSource
DutSource.RS = 136.0
import test_own_control as O; O.OwnMeter.app_top = 0x08056000       # the clips' pages: real flash operations, not program
op = 'open' in sys.argv
rig = T.own_rig(DutSource('C', 3.5e-12, noise_lsb=.5) if op else DutSource('R', 0.02, noise_lsb=.5), usb=True, freq=1000, cpi=2)
rig.m.app_pages = rig.m.app_pages | frozenset(0x08056000 + 0x800 * k for k in range(6))      # it is kept at the end (the clips' pages)
rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL)); rig.run(1.0)
before = [rig.rd(a) for a in (T.V_FREQ, T.V_LEVEL, T.V_BIAS, T.V_SPEED)]
rig.ask_ok('ENG', bytes((14, 0, op)))
seen = 0
for _ in range(400):
    rig.run(0.5)
    d = rig.ask_ok('ENG', b'\x09' + struct.pack('<H', seen)); h = struct.unpack('<7If', d[:32]); H = 32 + (len(d) - 32) % 40    # 32 bytes up to E5y, 36 since
    for j in range((len(d) - H) // 40):
        f, c5, c6, c8, _p, lv, zr, zi, sr, si, av, ai, n, t = struct.unpack_from('<I4B7f2H', d, H + 40 * j)
        print('%6d Hz %d %d %d %.3f V: %.5g %+.5gj se %.1e %.1e  %4.0f %4.0f n %d %.2f s' % (f, c5, c6, c8, lv, zr, zi, sr, si, av, ai, n, t / 100), flush=True); seen += 1
    if h[3]:
        break
rig.run(1.0)
after = [rig.rd(a) for a in (T.V_FREQ, T.V_LEVEL, T.V_BIAS, T.V_SPEED)]
print('why', h[3], 'points', h[2], 'took %.1f s' % (h[6] / 1000), 'settings back', before == after, 'end', rig.m.st['end'])
sys.exit(not (h[3] == 1 and before == after))
