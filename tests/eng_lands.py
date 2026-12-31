#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_lands.py - the meter's own sampling plans, every whole Hz from 20 to 1400 (eng_freq.c nf_dense): none whose stairs meet the averaged samples (nf_lands), where the angle of a capacitor was up to 0.23 degrees off. Exit 0 = fine."""
import ctypes as C, math, os, sys
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
import eng_host as H
L = H.load(); L.eng.opt = 0x8E08; L.ne_dense.argtypes = [C.c_uint32] * 2; L.ne_dense.restype = C.c_uint32; L.ne_apart.argtypes = [C.c_uint32]; L.ne_apart.restype = C.c_uint32; bad, off, few = [], 0, []
for f in range(20, 1401):
    w = L.ne_wave(f).contents; many = {0: lambda: L.ne_many(w.n, w.k, w.a), 1: lambda: L.ne_apart(w.a), 2: lambda: L.ne_dense(w.a, f)}[w.wait]()
    if many > 1 and w.n // math.gcd(w.n, w.m * w.k) < 8: bad.append(f)
    off = max(off, abs(144e6 * w.k / (w.n * w.a + w.d) / f - 1)); few.append(w.m)
print('20 .. 1400 Hz: %d plans with an echo %s; steps %d .. %d; at most %.2f %% beside the frequency' % (len(bad), bad[:8], min(few), max(few), 100 * off)); sys.exit(bool(bad) or min(few) < 550)
