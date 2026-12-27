#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_side_run.py - the built app (make own): the Open of the socket on a meter whose current grows with the V gain (eng_path.c's form, numbers chosen here): the 20 points
at its end must come through, be kept, and tell that growth (the numbers from them: ne_side_fit, tried on the host)."""
import math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_eng as T
import eng_host
import measure_model as M
M.DutSource.RS = 136.0
import test_own_control as O; O.OwnMeter.app_top = 0x08056000       # the clips' pages: real flash operations, not program
AB = {0: (0, 0), 1: (2 - 1j, 1j), 2: (5 - 1j, -2j), 3: (9 + 1j, -4j), 4: (16 + 2j, -9j)}       # nS
def side(f, c5):
    x = f / 73.5e3; a, b = AB.get(c5, (0, 0)); return 1e-9 * (a * x * x + b * x) / (1 - x * x + 1j * x / 2.1)
class Src(M.DutSource):
    def samples(self, path, adc, channel, times):
        if adc != 2: return super().samples(path, adc, channel, times)
        c5 = path.front_end()[0]; self.zf = lambda f: 1 / (2j * math.pi * f * .98e-12 + side(f, c5)) if f > 0 else 1e18
        try: return super().samples(path, adc, channel, times)
        finally: self.zf = lambda f: 1 / (2j * math.pi * f * .98e-12) if f > 0 else 1e18
rig = T.own_rig(Src('C', .98e-12, noise_lsb=1.0), usb=True, freq=1000, cpi=2)
rig.m.app_pages = rig.m.app_pages | frozenset(0x08056000 + 0x800 * k for k in range(6))
rig.wr(0x2000117C, 2)                                               # Settings -> Probes -> Socket
rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL)); rig.run(1.0)
before = [rig.rd(a) for a in (T.V_FREQ, T.V_LEVEL, T.V_BIAS, T.V_SPEED)]
rig.ask_ok('ENG', bytes((14, 2, 1)))                                # the socket (2), its Open (1); it is kept
Q = 0x20022000; rig.run(0.3)
rig.wr(Q + 36 + 1400, 27); rig.wr(Q + 36 + 1404, 0); rig.wr(Q + 8, 13)      # the points and gain steps before are eng_clips_run.py's
for n in range(400):
    rig.run(0.5); why, save = rig.rd(Q + 12), rig.rd(Q + 32)
    if n % 8 == 0: print('%.0f s: steps %d, last ones %d' % (n / 2, rig.rd(Q + 36 + 1400), rig.rd(Q + 1796)), flush=True)
    if why: break
rig.run(1.0)
after = [rig.rd(a) for a in (T.V_FREQ, T.V_LEVEL, T.V_BIAS, T.V_SPEED)]
print('why', why, 'save %#x' % save, 'took %.0f s' % (rig.rd(Q + 24) / 1000), 'settings back', before == after)
keep = [bytes(rig.m.uc.mem_read(0x08056000 + 0x800 * k, 0x800)) for k in range(6)]; keep = [p for p in keep if p[:4] == b'CLP4' and struct.unpack_from('<H', p, 14)[0] == 13]
raw = keep[0][1924 - 240:] if keep else bytes(240)                 # as it is in the flash: struct ne_cliprec.y
y = [struct.unpack_from('<2f2H', raw, 12 * j) for j in range(20)]; bad = 0
for j, f in enumerate((30000, 50000, 69231, 100000)):
    z0 = complex(*y[5 * j][:2])
    for g in range(5):
        z = complex(*y[5 * j + g][:2]); d = 1e9 * ((1 / z if z else 0) - (1 / z0 if z0 else 0)); t = 1e9 * side(f, g); bad = max(bad, abs(d - t))
        print('  %6d Hz V gain %d: %5.0f / %5.0f counts, more than gain 0: %7.2f %+7.2fj nS, made %7.2f %+7.2fj' % (f, g, y[5 * j + g][2] / 16, y[5 * j + g][3] / 16, d.real, d.imag, t.real, t.imag))
print('worst %.2f nS' % bad, 'kept', len(keep)); sys.exit(not (why == 1 and save == 2 and keep and before == after and bad < 1.5))
