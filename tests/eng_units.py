#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_units.py - ne_units (eng_isr.c; option 0x08) on this computer: the table changes only after a whole round of 16 shifts, over 16 rounds
its mean is the ideal wave to 1/16 unit (any four in a row: 1/4), then it is back at the first one; the other way round (ne_turn) too. And what a
capacitor reads with it: 16 batches of one round cancel the echoes of the steps as before. Exit 0 = fine."""
import ctypes as C, math, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host as H
L = H.load(); E, S = L.eng, L.shift; tab = (C.c_uint16 * 625).in_dll(L, 'nh_tab'); bad = 0


def check(ok, what):
    global bad
    bad += not ok; print('%s %s' % ('ok  ' if ok else 'FAIL', what))


def ideal(m, volts, turned=False):
    x = np.sin(2 * np.pi * np.arange(m) / m) * 2047.5 * volts / 2.34 + 2047.5
    return x


def setup(m, volts, small, neg=0):
    x = ideal(m, volts); y = np.floor(x).astype(int); f = np.floor((x - y) * 16).astype(int)
    for j in range(m): tab[j] = int(4095 - y[j]) if neg else int(y[j])
    for j in range(0, m, 2): E.part[j // 2] = int(f[j]) | (int(f[j + 1]) << 4 if j + 1 < m else 0)
    E.un, E.round, E.neg, S.small = m, 0, neg, small; return x


def order(small):
    o, i = [], 0
    for _ in range(16):
        o.append(i); i = (i + 7) % 16 if not small else (i - 2 if i > 1 else 0) if i & 1 else i + 2 if i < 14 else 15
    return o


units = L.nt_units; units.argtypes = [C.c_uint32]; tables = {}
for m, volts, small, neg in ((625, .1, 0, 0), (600, .1, 1, 0), (608, .3, 0, 0), (625, 1.1, 1, 0), (625, .1, 0, 1)):
    x = setup(m, volts, small, neg); T = []; within = 0
    for r in range(17):
        now = np.array(tab[:m]); T.append(4095 - now if neg else now)
        for i in order(small):
            if (np.array(tab[:m]) != now).any(): within += 1
            units(i)
    T = np.array(T); full = T[:16].mean(0) - x; four = max(np.ptp(T[k:k + 4].mean(0) - x) for k in range(0, 16, 4)); name = '%d steps, %.1f V%s: ' % (m, volts, ', turned' if neg else '')
    check(within == 0, name + 'the same table all through a round'); check((T[16] == T[0]).all(), name + 'back at the first table after 16 rounds')
    check(np.ptp(full) <= 1 / 16 + 1e-6, name + 'the mean follows the ideal wave within %.3f unit (one table: %.3f; four: %.3f)' % (np.ptp(full), np.ptp(T[0] - x), four)); check(four <= .25 + 1e-6, name + 'four rounds within a quarter')
    check(max(abs(np.diff(T.mean(1)))) < .3, name + 'DC moves by %.2f unit at most from round to round' % max(abs(np.diff(T.mean(1))))); tables[m, volts, neg] = T

# the echoes: V through the whole chain = sum over a round of what lands in the bin, n samples each shifted by i / 16 of the spacing, turned back
for m, n in ((625, 128), (600, 120)):
    T = tables[m, .1, 0]; fine = 16 * 625 * 6
    def lands(t, rounds=1):
        """the bin of a staircase t sampled with 16 shifts, relative to its true fundamental: the echoes that are left"""
        z = 0
        for i in range(16):
            at = (np.arange(n) + i / 16) / n; w = t[np.floor(at * m + 1e-9).astype(int) % m]; z += (w * np.exp(-2j * np.pi * at)).sum() / n / 16
        c = np.fft.fft(t)[1] / m * np.sinc(1 / m) * np.exp(-1j * np.pi / m); return abs(z / c - 1) * 1e6
    own, turning = [lands(t) for t in T[:16]], 0
    z = c = 0                                                          # for comparison: another table for every wave of the round
    for i in range(16):
        at = (np.arange(n) + i / 16) / n; t = T[i]; z += (t[np.floor(at * m + 1e-9).astype(int) % m] * np.exp(-2j * np.pi * at)).sum() / n / 16; c += np.fft.fft(t)[1] / m * np.sinc(1 / m) * np.exp(-1j * np.pi / m) / 16
    print('     %d steps, %d samples: echoes left in one round, ppm: first table %.0f, all tables %.0f .. %.0f; with another table in every wave it would be %.0f' % (m, n, own[0], min(own), max(own), abs(z / c - 1) * 1e6)); check(max(own) < 3 * max(own[0], 20), '%d steps: a round with another table cancels as well as the first' % m)
sys.exit(bad)
