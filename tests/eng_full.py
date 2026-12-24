#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_full.py - a whole sweep on the model meter of test_own_amp: points above 1900 counts are taken again at a lower level (amp.s amp_full).

  PYTHONPATH=$PWD/tests OWN_BUILD=own|eng venv/bin/python tests/eng_full.py OUT.json     then    ... eng_full.py --cmp own.json eng.json
"""
import json
import sys

import test_own_amp as A


def sweep():
    s = A.Sim()
    A.check(s.start(1) == A.AR_OK, 'amp_start')
    s.run()
    A.check(s.am('WHY') == A.AW_DONE, 'end reason %d' % s.am('WHY'))
    s.settings_back()
    return dict(gos=len(s.gos), secs=(s.tick - 1000) / 1000, recs=[[w[0] & 0xFF, w[0] >> 16 & 0xFF, w[0] >> 24 & 15, w[0] >> 28, (w[1] & 0xFFFF) / 16, (w[1] >> 16) / 16]
                for w in A.pool(s, 'pool_read') if w[0] >> 24 < 0xF0])


def compare(o, n):
    top = lambda d: {k: max(max(r[4:6]) for r in d['recs'] if tuple(r[:2]) == k) for k in {tuple(r[:2]) for r in d['recs']}}
    a, b = top(o), top(n)
    A.check(set(a) == set(b), 'other cells: %r' % (set(a) ^ set(b)))
    high = [k for k in a if a[k] > 1900 and k[1] not in (11, 12, 13, 14, 15)]
    A.check(high, 'nothing above 1900 in the old sweep')
    over = [r for r in n['recs'] if max(r[4:6]) > 1900 and r[1] not in (11, 12, 13, 14, 15)]
    print('old: %d points, %d kept, %d s, %d (cell, frequency) with a top above 1900; new: %d points, %d kept, %d s' % (
        o['gos'], len(o['recs']), o['secs'], len(high), n['gos'], len(n['recs']), n['secs']))
    print('tops now, counts:', sorted(round(b[k]) for k in high))
    A.check(len(over) <= 3 * 2, 'above 1900 still: %r' % over)          # the offset pass' off points only
    print('above 1900 still:', over)
    A.check(all(b[k] >= 1790 for k in high), 'a top not at 1800')
    low = [k for k in a if k not in high and abs(a[k] - b[k]) > 1]
    A.check(not low, 'other tops moved: %r' % [(k, a[k], b[k]) for k in low])
    print('ok')


if __name__ == '__main__':
    if sys.argv[1] == '--cmp':
        compare(*[json.load(open(p)) for p in sys.argv[2:4]])
    else:
        json.dump(sweep(), open(sys.argv[1], 'w'))
