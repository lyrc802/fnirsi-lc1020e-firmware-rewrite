#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_sweep.py - the calibration sweep of one resistor (own/amp.s) on the emulated meter, with the old or the new engine.

  PYTHONPATH=$PWD/tests venv/bin/python tests/eng_sweep.py OHM old|new [points a step (12)] [steps, e.g. 0,1,2,3,10]

Every point as amp.s ends it: step, cell, drive, result, |Z| and angle against the part, the time it took. To save time each step
is cut after so many points and steps not asked for are skipped (a whole sweep takes hours here); the settling is real.
"""
import os
import re
import struct
import sys

import test_own_eng as T                                # sets OWN_BUILD
import eng_host
from measure_model import DutSource
from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R0
from test_own_amp import AMP_PAGES_SET, OWN_AMP
from test_own_store import STORE_PAGES

with open(os.path.join(eng_host.OWN, 'amp.s')) as _f:
    AM = {n: int(v, 16) for n, v in re.findall(r'\.equ\s+AM_(\w+),\s*(0x[0-9A-F]+)', _f.read())}
AM.update(ST=0x04, WHY=0x08)
FREQS = (1000, 10000, 100000, 100, 20, 50, 20000, 30000, 50000, 69231, 100, 1000, 10000, 100000, 1000)
WHAT = ('ok', 'overload', 'clip', 'lost')


def run(ohm, new, most=12, steps=(0, 1, 2, 3, 10), out=print, cpi=5):
    DutSource.RS = 136.0
    rig = T.own_rig(DutSource('R', ohm, noise_lsb=1.0), usb=True, freq=1000, cpi=cpi)
    m, uc = rig.m, rig.m.uc
    m.app_pages = m.app_pages | AMP_PAGES_SET | STORE_PAGES
    am = lambda n: rig.rd(OWN_AMP + AM[n])
    f = lambda n: T.flt(am(n))
    rig.run(1.0)
    if new:
        rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_ALL))
    rig.run(2.0)
    rows, st = [], dict(lr=None, go=False, n={}, t0=m.now())

    def step(uc_, a, size, user):                       # amp_start(1), called at the place amp_step is called from
        if st['go'] and st['lr'] is None:
            st['lr'] = uc.reg_read(UC_ARM_REG_LR)
            rig.wr(OWN_AMP + AM['NPART'], 2)
            uc.reg_write(UC_ARM_REG_R0, 1)
            uc.reg_write(UC_ARM_REG_LR, a | 1)
            uc.reg_write(UC_ARM_REG_PC, m.app_sym['amp_start'] | 1)
        elif st['go']:
            st['go'] = False
            st['ret'] = uc.reg_read(UC_ARM_REG_R0)
            uc.reg_write(UC_ARM_REG_LR, st['lr'])

    def done(uc_, a, size, user):
        s, c, r = am('FSTEP'), am('CELL'), uc.reg_read(UC_ARM_REG_R0)
        z = complex(f('RZR'), f('RZI'))
        d = dict(step=s, op=am('OP'), ref=am('REF'), cell=(c & 255, c >> 8 & 255, c >> 16), k=am('K'), what=WHAT[r], z=z, av=f('RAV'), ai=f('RAI'),
                 t=(rig.rd(0x20000480) - am('T0')) / 1000, n=am('NREC'))
        rows.append(d)
        e = z / ohm - 1
        out('step %2d%s %6d Hz cell %r drive %2d %-8s %+8.1f ppm %+8.1f urad  V %6.1f I %6.1f  %5.2f s, %d windows' %
            (s, ' ref' if d['ref'] else ' on ' if s >= 10 and d['op'] != 1 and s < 14 else '    ', 1000 if d['ref'] else FREQS[s], d['cell'], d['k'], d['what'],
             1e6 * e.real, 1e6 * e.imag, d['av'], d['ai'], d['t'], d['n']))
        if not d['ref'] and s < 14:
            st['n'][s] = st['n'].get(s, 0) + 1

    for name, fn in (('amp_step', step), ('amp_done', done)):
        a = m.app_sym[name] & ~1
        uc.hook_add(UC_HOOK_CODE, fn, begin=a, end=a)
    st['go'], seen = True, None
    while True:
        rig.run(0.2)
        s, state = am('FSTEP'), am('ST')
        if st['go'] is False and state == 0:
            break
        if (s, state) != seen:
            seen = (s, state)
            out('  %.1f s: step %d, state %d' % (m.now() - st['t0'], s, state))
        if state in (2, 3) and s < 14 and (s not in steps or st['n'].get(s, 0) >= most) and not am('REF') and state == 3:
            rig.wr(OWN_AMP + AM['CI'], am('NC') - 1)    # the last cell of the step, its last pass
            rig.wr(OWN_AMP + AM['OP'], 2 if s >= 10 else 0)
            rig.wr(OWN_AMP + AM['PH'], 2)
            rig.wr(OWN_AMP + AM['K'], am('LOW'))
    out('end: start %r, why %d, %.0f s, %d batches lost; engine %s' % (st.get('ret'), am('WHY'), m.now() - st['t0'], T.eng(rig).lost, 'new' if new else 'old'))
    return rows, am('WHY')


if __name__ == '__main__':
    a = sys.argv[1:]
    run(float(a[0]), a[1] == 'new', int(a[2]) if len(a) > 2 else 12, tuple(map(int, a[3].split(','))) if len(a) > 3 else (0, 1, 2, 3, 10),
        out=lambda *x: print(*x, flush=True))
