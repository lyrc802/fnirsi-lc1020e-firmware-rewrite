#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_amps.py - a Short: what is taken off in counts (ne_path_z) does not swing with the V of the last 0.3 s (ne_amps, eng_core.c); a part of ordinary size and an Open keep their readings. Exit 0 = fine."""
import ctypes as C, math, os, random, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host as H
L = H.load(); P = C.POINTER(C.c_float); L.ne_amps.argtypes = [H.Cf, C.c_float, P, P]; L.ne_amps.restype = None; L.ne_path_z.argtypes = [C.c_void_p, H.Cf] + [C.c_float, C.c_uint32] + [C.c_float] * 3; L.ne_path_z.restype = H.Cf; bad = 0
path = (C.c_float * 14)(*[.03, .02, .01, 70, 1, 2, .1, 1, 1, 1, 1, 1, 1, 1]); rnd = random.Random(5)


def check(ok, what):
    global bad
    bad += not ok; print('%s %s' % ('ok  ' if ok else 'FAIL', what))


def amps(z, k, v, i):
    a, b = C.c_float(v), C.c_float(i); L.ne_amps(H.Cf(z.real, z.imag), k, C.byref(a), C.byref(b)); return a.value, b.value


K = L.ne_factor(7 | 2 << 3); z0 = 190e-6 + 175e-6j; v0 = abs(z0) * 1031 / K; old, new = [], []
for _ in range(400):
    z = z0 + complex(rnd.gauss(0, 3e-6), rnd.gauss(0, 1.5e-6)); v = abs(v0 + complex(rnd.gauss(0, .3 * v0), rnd.gauss(0, .3 * v0))); i = 1031 + rnd.gauss(0, .1)
    for l, (a, b) in ((old, (v, i)), (new, amps(z, K, v, i))): l.append(L.ne_path_z(path, H.Cf(z.real, z.imag), 1000., 7, 0., a, b).r * 1e6)
print('     a Short, V %.3f counts: R wobbles by %.1f millionths of an ohm before, %.1f now (measured: 3.0)' % (v0, st.pstdev(old), st.pstdev(new))); check(st.pstdev(new) < 4 < st.pstdev(old), 'a Short wobbles no more than its measurement')
for name, codes, z in (('1 kohm', 3 | 3 << 3 | 1 << 6, 1000 + 0j), ('220 pF, 100 Hz', 3 | 5 << 3 | 3 << 6, -7.2e6j), ('Open', 3 | 7 << 3 | 3 << 6, -3e8j)):
    k = L.ne_factor(codes); i = 700.; v = abs(z) * i / k
    if v > 1500: v, i = 1500., 1500. * k / abs(z)
    a, b = amps(z, k, v, i); check(abs(a / v - 1) < 1e-5 and abs(b / i - 1) < 1e-5, '%s: V %.2f, I %.4f counts, unchanged' % (name, a, b))
a, b = amps(-3e8j, k, 1500., 9.); check(abs(b - 1500 * k / 3e8) < 1e-4, 'Open: I, all noise, from Z: %.4f counts' % b); check(amps(0j, K, 1., 2.) == (1., 2.), 'Z = 0: left as they are')
sys.exit(bad)
