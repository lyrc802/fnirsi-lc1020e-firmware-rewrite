# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_plan.py - make eng: own_fplan of the built app against the rule in Python (fold of the DAC staircase, 2026-12-23), and what it promises."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


def order(n, s):
    return next(j for j in range(1, s + 1) if (j * n) % s in (0, 2, s - 2))


def plan(f):
    f = min(max(f, 20), 100000)
    p0 = (72000000 + f // 2) // f
    kk, k = min(-(-f // 4500), 16), 1
    while k < kk:
        k *= 2
    q, s = 64 // k, 128 // k
    if k == 16:
        k, q, s = 20, 16, 32
    need = min(900000 // f, 20000) if s >= 32 and k < 16 else 0
    pa = p0 // q * q
    pb = pa + q
    for _ in range(200):
        if p0 - pa <= pb - p0:
            P, pa = pa, pa - q
        else:
            P, pb = pb, pb + q
        if k == 1 and P // 64 >= 450 and all(P // 64 % a for a in range(225, 451)):
            continue                                        # no sampling at 320 .. 640 kS/s (ne_many)
        for lo, hi in ((12, 180), (181, 625 if k == 1 else 0)):
            for n in range(min(hi, P // 20), lo - 1, -1):
                if P % n or P // n > 65536:
                    continue
                if need:
                    j = order(n, s)
                    if j >= 5 and j * n >= need:
                        return n, k, P
                elif all((j * n) % s not in (0, 2, s - 2) for j in range(1, 5) if not (s <= 8 and j % 2 == 0)):
                    return n, k, P


if __name__ == '__main__':
    import test_own_measure as M
    from measure_model import DutSource
    from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R3
    rig = M.own_rig(DutSource('C', 1e-7))
    rig.run(0.5)
    uc, bad, low = rig.m.uc, 0, 1e9
    todo = list(range(20, 400)) + list(range(400, 5000, 47)) + list(range(5000, 100001, 997)) + [1000, 10000, 100000]
    for f in todo:
        ctx = uc.context_save()
        n = rig.m.call(rig.s['own_fplan'], f)
        got, end = (n, uc.reg_read(UC_ARM_REG_R1), uc.reg_read(UC_ARM_REG_R3)), rig.m.st['end']
        uc.context_restore(ctx)
        rig.m.st['end'] = None
        w = plan(f)
        if got != w or end != 'return':
            bad += 1
            print('FAIL %d Hz: %r, rule %r, %r' % (f, got, w, end))
        if 45 <= f <= 4500:
            low = min(low, order(w[0], 128) * w[0] * 72e6 / w[2])
    print('%d frequencies, %d wrong; first image that lands, 45..4500 Hz: %.2f MHz at the lowest' % (len(todo), bad, low / 1e6))
    for f in (60, 100, 120, 1000, 10000, 100000):
        print(f, plan(f))
    sys.exit(bool(bad))
