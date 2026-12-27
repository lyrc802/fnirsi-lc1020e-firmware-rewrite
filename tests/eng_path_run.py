#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_path_run.py - the built app (make own): the Short of the socket on a short that has an error added to V (eng_path.c's form, numbers chosen here): the meter has to find them and take them out."""
import cmath, math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_eng as T
import eng_host
import measure_model as M
M.DutSource.RS = 136.0
import test_own_control as O; O.OwnMeter.app_top = 0x08056000       # the clips' pages: real flash operations, not program
A = dict(a=.25, b=-.09, c=-.17, fa=30.0, f0=8.4, q=1.5, s=.3, g={4: 1.1, 5: 1, 6: .8 + .1j, 7: .5 + .25j}, leak=.08e-4)
def hum(k, c5, lv):
    y = k / A['f0']; return (A['a'] / (1 + 1j * k * 1e3 / A['fa']) + (A['b'] + A['c'] * (k / 9) ** 2) / (1 - y * y + 1j * y / A['q']) / (1 + 1j * k / 14.1)) * max(.3, 1 + A['s'] * math.log(lv / .35)) * A['g'].get(c5, 0)
class Src(M.DutSource):
    def samples(self, path, adc, channel, times):
        v = super().samples(path, adc, channel, times)
        if adc != 1 or not isinstance(v, list): return v
        g = path.generator(times); c5, c6, c8 = path.front_end(); k = path.frequency() / 1e3
        if k <= 0 or not any(abs(x) > 1e-6 for x in g): return v
        lv = max(abs(x) for x in g) / math.sqrt(2); i = self.k * 2 ** c6 * M.RANGE_OHM[c8] * lv * math.sqrt(2) / 136; h = hum(k, c5, lv) + 1j * k * A['leak'] * i
        z = self.z(k * 1e3); s = self.k * 2 ** c5; self.noise, n = 0, self.noise; self.noise = n     # (rounded only once: from the start)
        return [int(round(self.mid + s * (x * z / (z + 136)).real + (h * x / abs(x)).real + self._noise())) if abs(x) > 1e-9 else w for x, w in zip(g, v)]
rig = T.own_rig(Src('R', noise_lsb=1.0, z=lambda f: complex(.285e-3, .15e-6 * f)), usb=True, freq=1000, cpi=2)
rig.m.app_pages = rig.m.app_pages | frozenset(0x08056000 + 0x800 * k for k in range(6))
rig.wr(0x2000117C, 2)                                               # Settings -> Probes -> Socket
rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL)); rig.run(1.0)
rig.ask_ok("ENG", bytes((14, 2, 0)))                                # the socket (2), its Short (0); it is kept
Q = 0x20022000; F = lambda a: struct.unpack('<f', struct.pack('<I', rig.rd(a)))[0]
if 'all' not in sys.argv:                                           # the points and gain steps before are eng_clips_run.py's: only the three the fit needs, as a run leaves them
    rig.run(0.3); p = lambda j: Q + 36 + 40 * j; w = lambda a, *v: [rig.wr(a + 4 * i, struct.unpack('<I', struct.pack('<f', x))[0]) for i, x in enumerate(v)]
    for j, k in ((1, 1), (2, 10), (7, 20)):
        i = 1024 * 1.1 * 1.4142 * 100 * 4095 / 3.3 / 1024 / 136.0; v = complex(.285e-3, .15e-3 * k) + (hum(k, 7, 1.1) + 1j * k * A['leak'] * i) * .78125 / i
        rig.wr(p(j), k * 1000); rig.wr(p(j) + 4, 7); w(p(j) + 8, 1.1, v.real, v.imag); w(p(j) + 28, abs(v) * i / .78125, i)
    w(Q + 28, 1.2); rig.wr(Q + 36 + 1400, 27); rig.wr(Q + 36 + 1404, 0); rig.wr(Q + 8, 34)
for _ in range(900):
    rig.run(0.5); n, why, save = rig.rd(Q + 8), rig.rd(Q + 12), rig.rd(Q + 32)
    if _ % 4 == 0: print('%.0f s: point %d, steps %d, last ones %d' % (_ / 2, n, rig.rd(Q + 36 + 1400), rig.rd(Q + 1796)), flush=True)
    if why: break
x = [F(Q + 1796 + 4 + 192 + 4 * j) for j in range(14)]
print('why', why, 'save %#x' % save, 'took %.0f s' % (rig.rd(Q + 24) / 1000))
print('found: ' + ' '.join('%s %.4g' % (n, v) for n, v in zip('a b c fa f0 q s g4r g4i g6r g6i g7r g7i left'.split(), x)))
print('made:  ' + ' '.join('%s %s' % kv for kv in A.items()))
bad = 0
for k in (.02, .1, 1, 5, 9, 12):
    for c5 in (5, 7):
        for lv in (.1, 1.1):
            y = k / x[4]; h = (x[0] / (1 + 1j * k / x[3]) + (x[1] + x[2] * (k / 9) ** 2) / (1 - y * y + 1j * y / x[5]) / (1 + 1j * k / 14.1)) * max(.3, 1 + x[6] * math.log(lv / .35)) * (1 if c5 == 5 else complex(x[11], x[12]))
            t = hum(k, c5, lv); bad = max(bad, abs(h - t)); print('  %5g kHz V gain %d %.1f V: made %.3f, off by %.3f counts' % (k, c5, lv, abs(t), abs(h - t)))
print('worst %.3f counts' % bad); sys.exit(not (why == 1 and save == 2 and bad < .05))
