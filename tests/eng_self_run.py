#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_self_run.py PART [SETTINGS [FROM]] - one resistor of the self-calibration (own/eng_self.c; PART 0..4 = 10 ohm, 1, 10, 100 kohm, 1 Mohm) on the emulated meter with the built app: every point as it ends,
its time and its error; SETTINGS: only so many of its list (FROM: beginning with this one, counted over the whole list), then the last reference and the end. Run: PYTHONPATH=tests venv/bin/python tests/eng_self_run.py 2"""
import os, struct, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]
import eng_sweep as E, eng_host, test_own_eng as T
from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R0
from measure_model import DutSource
OHM = (10., 1e3, 1e4, 1e5, 1e6); SELF = 0x1FC; BIAS = 0x2000113C; MO_BIAS, MF_BIASP = 0x2001DEE0 + 0x1C, 0x2001DDE0 + 0x80      # own.inc OWN_MEAS, OWN_FUNC


def run(part, most=999, out=print, frm=None):
    DutSource.RS = 136.0; ohm = OHM[part]; rig = T.own_rig(DutSource('R', ohm, noise_lsb=1.0), usb=False, freq=1000, cpi=2); m, uc = rig.m, rig.m.uc
    m.app_pages = m.app_pages | E.AMP_PAGES_SET | E.STORE_PAGES; am = lambda n: rig.rd(E.OWN_AMP + E.AM[n]); f = lambda n: T.flt(am(n)); rig.run(1.0); st = dict(lr=None, go=True); rows = []; first = []

    def step(uc_, a, size, user):
        if st['go'] and st['lr'] is None:
            st['lr'] = uc.reg_read(UC_ARM_REG_LR); rig.wr(E.OWN_AMP + E.AM['NPART'], part); rig.wr(E.OWN_AMP + SELF, 0x80000000)
            uc.reg_write(UC_ARM_REG_R0, 1); uc.reg_write(UC_ARM_REG_LR, a | 1); uc.reg_write(UC_ARM_REG_PC, m.app_sym['amp_start'] | 1)
        elif st['go']: st['go'] = False; st['ret'] = uc.reg_read(UC_ARM_REG_R0); uc.reg_write(UC_ARM_REG_LR, st['lr'])

    def done(uc_, a, size, user):
        c, r, w = am('CELL'), uc.reg_read(UC_ARM_REG_R0), rig.rd(E.OWN_AMP + SELF); z = complex(f('RZR'), f('RZI')); s = am('FSTEP')
        rows.append(d := dict(ref=am('REF'), set=w >> 8 & 0xFF, j=w & 0xFF, hz=1000 if am('REF') else E.FREQS[s], cell=(c & 255, c >> 8 & 255, c >> 16), k=am('K'), res=E.WHAT[r], z=z / ohm - 1, av=f('RAV'), ai=f('RAI'), t=(rig.rd(0x20000480) - am('T0')) / 1000))
        first.append(frm or d['set']) if not first else None; jump = frm and len(rows) == 1; rig.wr(E.OWN_AMP + SELF, 0x80000000 | frm << 8) if jump else None
        out('%s set %2d.%d %6d Hz %r drive %2d %-8s %+7.0f ppm %+7.0f urad V %6.0f I %6.0f %5.2f s' % ('ref' if d['ref'] else '   ', d['set'], d['j'], d['hz'], d['cell'], d['k'], d['res'], 1e6 * d['z'].real, 1e6 * d['z'].imag, d['av'], d['ai'], d['t']) + ('  offset %.2f, code %d' % (T.flt(rig.rd(BIAS)), am('PH')) if rig.rd(BIAS) else '') + ' at %.1f' % (m.now() - t0))
        if not d['ref'] and d['set'] - first[0] >= most - 1 and d['j'] >= (3 if rig.rd(BIAS) else 8): rig.wr(E.OWN_AMP + SELF, 0x80000000 | 0xF0 << 8 | 8)      # past the list: its end

    for name, fn in (('amp_step', step), ('amp_done', done)): a = m.app_sym[name] & ~1; uc.hook_add(UC_HOOK_CODE, fn, begin=a, end=a)
    t0 = m.now()
    while st['go'] or am('ST'):
        if am('ST') == 1 and am('BN') >= 1: rig.wr(E.OWN_AMP + E.AM['TB'], rig.rd(0x20000480) - 4950 & 0xFFFFFFFF)       # the settle check's blocks of 5 s: short here
        rig.run(.1); n = int(m.now() - t0)
        if am('ST') == 4 and n != st.get('n'): st['n'] = n; out('  %d s: DC wait, %.2f V set, %.2f V seen, waits %d' % (n, T.flt(rig.rd(BIAS)), T.flt(rig.rd(MO_BIAS)), rig.rd(MF_BIASP)))
        out('  %.1f s: state %d, blocks %d, readings %d' % (m.now() - t0, am('ST'), am('RN'), am('BN'))) if am('ST') == 1 else None
    out('start %r, why %d, %.0f s, kept %d' % (st.get('ret'), am('WHY'), m.now() - t0, am('KEPT'))); return rows, am('WHY')


if __name__ == '__main__':
    run(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 999, frm=int(sys.argv[3]) if len(sys.argv) > 3 else None, out=lambda *x: print(*x, flush=True))
