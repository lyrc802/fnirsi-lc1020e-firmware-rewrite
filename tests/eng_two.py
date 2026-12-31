#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_two.py - NE_O_TWO (eng_isr.c ne_later): every other round of 16 begins half a shift later; two rounds = 32 different moments, evenly over the time between two conversions; off: 16, as before. Exit 0 = fine."""
import ctypes as C, os, sys
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
import eng_host as H
L = H.load(); f = L.nt_later; f.argtypes = []; f.restype = None; S = L.shift; bad = 0
for opt in (0, 1):
    for small, t, n in ((0, 300, 24000), (1, 76, 94720)):
        L.eng.opt = opt; S.t = t; S.small = small; S.d = 0; S.turn = n * t; S.now = S.next = S.begin = S.slip = S.late = 0
        for i in range(16): S.tick[i] = (i * t + 8) // 16 % t
        M = []
        for k in range(64): f(); M.append((S.next // 16) % t)
        first, both = M[15:31], sorted(set(M[15:47])); want = 32 if opt else 16; gaps = [b - a for a, b in zip(both, both[1:] + [both[0] + t])]
        ok = len(set(first)) == 16 and len(both) == want and max(gaps) <= (14 if opt else 19) if t > 100 else len(both) >= (27 if opt else 14) and max(gaps) <= 14       # the last 14 ticks are never used (NE_SHIFT_LAST); bad += not ok
        print('%s option %d, %d ticks between conversions: %d moments in a round, %d in two, largest gap %d ticks' % ('ok  ' if ok else 'FAIL', opt, t, len(set(first)), len(both), max(gaps)))
sys.exit(bad)
