# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_wave.py [step] [up to Hz] - eng_freq.c on this computer (tests/eng_host.py) for every whole frequency 20 .. 100000 Hz: the same plan as the rule in Python (eng_plan.py), its limits, how near it comes, and that the
core's tables (ne_plan) are exact with it: each adds up to 0, the squares of both to the same, sine times cosine to 0, half a turn on = the exact negative. Python 3, no packages."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host, eng_plan as P

LIB = eng_host.load()
many = lambda w: (lambda: LIB.ne_many(w.n, w.k, w.a), lambda: LIB.ne_apart(w.a), lambda: LIB.ne_dense(w.a, w.f))[w.wait]()
bad, off, plans, free, slow, few = 0, [], {}, 0, 0, 999
LIB.ne_init()                                              # (a start sets NE_O_START)
LIB.eng.opt = (4 if P.CLOSE else 0) | P.FINE // 100 << 8 | P.EVEN << 15                           # NE_CLOSE=1: the rule up to 1.02.89
for f in range(20, int(sys.argv[2]) + 1 if len(sys.argv) > 2 else 100001, int(sys.argv[1]) if len(sys.argv) > 1 else 1):
    w, r = LIB.ne_wave(f).contents, P.wave(f)
    got = dict(n=w.n, k=w.k, a=w.a, d=w.d, m=w.m, per=w.per, many=many(w))
    t = (w.n * w.a + w.d) * w.per
    ok = got == r and w.f == f and t % (w.k * w.m) == 0 and t // (w.k * w.m) >= (48 if P.EVEN else 40) and w.m <= 625
    bad += not ok
    if not ok and bad < 9:
        print('FAIL %d Hz: %r, rule %r' % (f, got, r))
    slow += w.wait > 0; few = min(few, w.m // w.k if w.wait else 999)
    if not w.d:
        plans[w.n, w.k] = f
    if f not in P.FIXED:
        off.append((abs(P.TICK * w.k / (w.n * w.a + w.d) - f), f))
        free += w.d != 0
print('%d by nf_dense or nf_wait, %d steps a period at least' % (slow, few))
off.sort()
print('%d frequencies: off by %.2f Hz (middle), 99 %% within %.1f, worst %.1f Hz at %d; %.2f %% within 0.5 Hz, %d with d; %d wrong' % (len(off), off[len(off) // 2][0], off[int(.99 * len(off))][0], *off[-1],
      1e2 * sum(e <= .5 for e, _ in off) / len(off), free, bad))
for (n, k), f in plans.items():
    LIB.reg['ar'].value = (lambda w: w.a // many(w))(LIB.ne_wave(f).contents) - 1
    LIB.ne_arm(LIB.ne_wave(f))
    e = LIB.eng
    s, c = list(e.tab[0])[:n], list(e.tab[1])[:n]
    ss, cc = sum(x * x for x in s), sum(x * x for x in c)
    ok = e.k == k and e.nb == n and not sum(s) and not sum(c) and ss == cc and not sum(x * y for x, y in zip(s, c)) and abs(e.rm - n * 2 ** 60 / ss) < 2 \
        and max(abs(x - 32767 * __import__('math').sin(2 * 3.141592653589793 * k * j / n)) for j, x in enumerate(s)) < .52
    bad += not ok
    if not ok:
        print('FAIL tables n %d k %d: sums %d %d, squares %d %d, rm %d, wanted %.1f' % (n, k, sum(s), sum(c), ss, cc, e.rm, n * 2 ** 60 / ss))
print('%d pairs n, k: tables exact; %d wrong in all' % (len(plans), bad))
sys.exit(1 if bad else 0)
