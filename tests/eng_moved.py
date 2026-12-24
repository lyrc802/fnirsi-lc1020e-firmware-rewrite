#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_moved.py - make eng: whole sweeps on the model meter of test_own_amp with leads whose capacitance steps halfway (amp.s amp_refchk).
The run always finishes; flag bit 3 (AM_FL and the end record) only from 50 kOhm up and for a step above 0.05 pF.

  PYTHONPATH=$PWD/tests OWN_BUILD=eng venv/bin/python tests/eng_moved.py
"""
import math
import random

import test_own_amp as A

RUNS = ((120e3, 0.0, 0), (120e3, 0.03, 0), (120e3, 0.10, 1), (470e3, -0.19, 1), (2.2e6, 0.03, 0), (2.2e6, -0.19, 1), (10e3, -0.19, 0))


def sweep(ohm, step):
    s, rnd, was = A.Sim(), random.Random(1), A.zof
    s.zmul = ohm / 1000
    lead = lambda: 3.0 + rnd.gauss(0, 0.007) + (step if sum(s.refs) > 5 else 0)

    def zof(f):
        z = 1 / complex(1 / ohm, 2 * math.pi * f * lead() * 1e-12) / s.zmul
        return z.real, z.imag
    A.zof = zof
    try:
        A.check(s.start(1) == A.AR_OK, 'amp_start')
        s.run()
    finally:
        A.zof = was
    A.check(s.am('WHY') == A.AW_DONE, 'end reason %d' % s.am('WHY'))
    A.check(sum(s.refs) > 7, 'only %d reference readings' % sum(s.refs))
    end = [w for w in A.pool(s, 'pool_read') if w[0] >> 24 == 0xF0]
    A.check(len(end) == 1, 'end records %r' % end)
    fl = s.r.rd(A.OWN_AMP + 0x7C) >> 3 & 1
    A.check(end[0][0] >> 19 & 1 == fl, 'flag %d, the end record %08X' % (fl, end[0][0]))
    return fl, sum(s.refs)


bad = 0
for ohm, step, exp in RUNS:
    fl, n = sweep(ohm, step)
    bad += fl != exp
    print('%7.0f Ohm, step %+.2f pF, %d reference readings: %s%s' % (ohm, step, n, 'MOVED' if fl else 'quiet', '' if fl == exp else '   WRONG'), flush=True)
print('eng_moved: %s' % ('%d WRONG' % bad if bad else 'OK'))
raise SystemExit(bool(bad))
