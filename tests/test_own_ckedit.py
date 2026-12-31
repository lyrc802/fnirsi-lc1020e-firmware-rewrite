#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""The checker's editor (own/view.s ck_key, ck_nom_step, own_cmp_again): a first digit 0, the unit, the point; OK judges the part anew and counts it once.
Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_ckedit.py"""
from test_own_control import Ctl, check
from measure_model import DutSource
from test_own_checker import rig_c, KEY_HOLD
import struct, sys
UP, DOWN, LEFT, RIGHT, OK = 0x0002, 0x0020, 0x0010, 0x0004, 0x0008
NOM, TOL, PASS, FAIL, LATCH = 0x20001184, 0x20001188, 0x200050F0, 0x200050F4, 0x200001D5
PICK = 0x20018000                                   # own.inc OWN_PICK, set in main from the image


def f(rig, a): return struct.unpack('<f', struct.pack('<I', rig.rd(a)))[0]


def go(rig, *keys):
    for k in keys:
        rig.press(k)
        rig.run(0.25)


if __name__ == '__main__':
    rig = rig_c(0)                                  # 1 uF
    rig.press(KEY_HOLD, 1200)
    rig.run(1.0)
    near = lambda v, what: check(abs(f(rig, NOM) / v - 1) < 1e-4, '%s: nominal %r nF, expected %r' % (what, f(rig, NOM), v))
    rig.wr(NOM, struct.unpack('<I', struct.pack('<f', 1000.))[0])
    go(rig, UP, OK)                                 # the NOM row, edit, the cursor on the point of 1.000 uF
    go(rig, RIGHT, UP, UP, UP, UP, UP)              # 1.500
    near(1500, 'the second digit')
    go(rig, LEFT, LEFT, DOWN)                       # 0.500 uF
    near(500, 'a first digit 0')
    go(rig, DOWN); near(500, 'below 0')
    go(rig, RIGHT, RIGHT, DOWN, DOWN, DOWN, DOWN, DOWN)     # 0.000: the last value is kept
    near(100, 'all digits 0')
    go(rig, UP, UP, UP, UP, UP)
    near(500, 'and back')
    go(rig, RIGHT, RIGHT, RIGHT, RIGHT, UP); near(500e3, 'the unit up')
    go(rig, UP); near(500e3, 'no unit above mF')
    go(rig, DOWN, DOWN); near(.5, 'the unit down to nF')
    go(rig, UP); near(500, 'uF')
    go(rig, OK)
    rig.run(4.0)
    n0 = rig.rd(PASS), rig.rd(FAIL)
    print('0.5 uF nominal, 1 uF in: pass %d, fail %d, latch %d' % (*n0, rig.rd8(LATCH)))
    check(rig.rd8(LATCH) == 2 and n0[1] == 1 and n0[0] == 0, 'outside: %r' % (n0,))
    go(rig, OK, UP, UP, UP)                         # 500.0 nF: point right and on: 500 nF -> wherever it stops
    rig.wr(NOM, struct.unpack('<I', struct.pack('<f', 1000.))[0])
    go(rig, OK)
    rig.run(4.0)
    n1 = rig.rd(PASS), rig.rd(FAIL)
    print('1 uF nominal after OK: pass %d, fail %d, latch %d, nominal %.1f' % (*n1, rig.rd8(LATCH), f(rig, NOM)))
    check(rig.rd8(LATCH) == 1 and n1 == (1, 0), 'judged anew, counted once: %r' % (n1,))
    print('test_own_ckedit: OK')
