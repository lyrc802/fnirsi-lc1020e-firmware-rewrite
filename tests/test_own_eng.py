#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_eng.py - the build with the new measurement engine (`make -C firmware eng`), emulator tests.

  e01 the meter starts with the 40 KiB GUI heap and measures 1 k; the engine's RAM is zero after the
      start and nobody writes there.
  e02 C and assembly agree on the call: ne_init, ne_plan (float in s0, k in r0, float result in s0).

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_eng.py [case prefixes]
"""
import os
import struct
import sys

os.environ['OWN_BUILD'] = 'eng'                         # before meter_model is imported

from unicorn import UC_HOOK_MEM_WRITE                   # noqa: E402
from unicorn.arm_const import UC_ARM_REG_S0             # noqa: E402

from measure_model import DutSource                     # noqa: E402
from test_own_control import Ctl, check                 # noqa: E402
from test_own_ocal import _equ, INC                     # noqa: E402

NE_RAM, NE_SIZE = _equ('NE_RAM', INC), _equ('NE_RAM_SIZE', INC)
V_Z = 0x200050C4


def bits(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def flt(v):
    return struct.unpack('<f', struct.pack('<I', v & 0xFFFFFFFF))[0]


def e01_start(rig):
    rig.up()
    check(not any(rig.rd(NE_RAM, NE_SIZE)), 'e01: NE_RAM is not zero after the start')
    hits = []                               # from here on: the scatter-load's zero fill is over
    rig.m.uc.hook_add(UC_HOOK_MEM_WRITE, lambda uc, acc, a, n, v, u: hits.append(a), begin=NE_RAM, end=NE_RAM + NE_SIZE - 1)
    rig.run(3.0)
    z = flt(rig.rd(V_Z))
    check(abs(z / 1000.0 - 1) < 0.02, 'e01: 1 k reads %g' % z)
    check(not hits, 'e01: %d writes into NE_RAM, first at 0x%08X' % (len(hits), hits[0] if hits else 0))


def e02_call(rig):
    m = rig.m
    end = m.st['end']
    check(m.call(m.app_sym['ne_init']) is not None, 'e02: ne_init did not return')
    check(rig.rd(NE_RAM) == 0x31454E45, 'e02: magic 0x%08X' % rig.rd(NE_RAM))
    for n, (hz, k) in enumerate(((100.0, 1), (100000.0, 16)), 1):
        m.uc.reg_write(UC_ARM_REG_S0, bits(hz))
        check(m.call(m.app_sym['ne_plan'], k) is not None, 'e02: ne_plan did not return')
        t = m.uc.reg_read(UC_ARM_REG_S0)
        check(t == bits(k / hz), 'e02: ne_plan(%g, %d) = %g' % (hz, k, flt(t)))
        check(struct.unpack('<IIf', rig.rd(NE_RAM + 4, 12)) == (n, k, hz), 'e02: state after ne_plan')
    m.st['end'] = end


def main():
    rig = Ctl(source=DutSource('R', 1000.0))
    for fn in (e01_start, e02_call):                    # e02 calls into the running image: last
        if len(sys.argv) > 1 and fn is not e01_start and not fn.__name__.startswith(tuple(sys.argv[1:])):
            continue
        fn(rig)
        print('PASS %s' % fn.__name__, flush=True)
    print('test_own_eng: OK')


if __name__ == '__main__':
    main()
