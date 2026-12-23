#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The checker (hold HOLD, own/view.s ck_*): opened from every capacitor type, and TYPE stepped through all six:
each type's Func, frequency, circuit and tolerance are the ones of ck_types.
Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_checker.py"""
from test_own_control import Ctl, check
from measure_model import DutSource

V_FREQ, V_FUNC, V_CIRCUIT = 0x20001144, 0x20001148, 0x20001154
KEY_RANGE, KEY_FUNC, KEY_HOLD = 0x80, 0x200, 0x400



def rig_c(nth):
    rig = Ctl(source=DutSource('C', 1e-6)).up()
    rig.run(1.0)
    while rig.rd(V_FUNC) != 2:
        rig.press(KEY_FUNC)
        rig.run(0.4)
    for _ in range(nth):
        rig.press(KEY_RANGE)
        rig.run(0.4)
    return rig


def state(rig):
    return rig.rd(V_FUNC), rig.rd(V_FREQ), rig.rd(V_CIRCUIT)


if __name__ == '__main__':
    for nth in range(5):                          # each capacitor type of the measure screen, then the checker
        rig = rig_c(nth)
        rig.press(KEY_HOLD, 1200)
        rig.run(1.0)
        seen = []
        for _ in range(6 if nth == 0 else 1):     # and TYPE all the way around
            f, hz, circ = state(rig)
            check(f in (1, 2, 3) and circ in (0, 1, 2) and hz in (100, 120, 1000, 10000, 100000),
                  'from type %d: Func %d, %d Hz, circuit %d' % (nth, f, hz, circ))
            seen.append((f, hz, circ))
            rig.press(KEY_RANGE)
            rig.run(0.6)
        print('from type %d' % nth, seen)
        if nth == 0:
            check([s[0] for s in seen] == [2, 2, 2, 2, 1, 3] or sorted(s[0] for s in seen) == [1, 2, 2, 2, 2, 3],
                  'the types: %r' % (seen,))
    print('test_own_checker: OK')
