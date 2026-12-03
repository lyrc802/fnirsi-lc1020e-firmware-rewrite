# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_warn.py - the sorting WarnType BOTH (own/cmp.s), calling the functions of the built image:
  - own_warn_up / own_warn_down: NG 0 -> OK 1 -> BOTH 2 and back, no wrap, a value above 2 counts as 2;
  - own_warn_text and own_warn_names: "BAD", "OK", "BOTH";
  - cmp_alarm for every WarnType x result (IN / HI): which results alarm, LED level (1 green, 2 red)
    and the number of beeps (1 / 2); LED or sound off leaves that part out.
Usage: venv/bin/python -I tests/test_own_warn.py   (from the repository root; needs unicorn)
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn.arm_const import UC_ARM_REG_R2

OWN_FUNC = 0x20018000 + 0x5DE0
MF_LED, MF_BEEPN = 0x70, 0x74
V_WARN_TYPE, V_WARN_SOUND, V_WARN_LED = 0x2000116C, 0x20001170, 0x20001174
CR_IN, CR_HI = 1, 2
fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


rig = M.own_rig(DutSource('C', 1e-7))
rig.run(0.5)
uc = rig.m.uc


def call(name, *regs):
    ctx = uc.context_save()
    rig.m.call(rig.s[name], *regs)
    r2 = uc.reg_read(UC_ARM_REG_R2)
    end = rig.m.st['end']
    uc.context_restore(ctx)
    rig.m.st['end'] = None
    check(end == 'return', '%s(%r) did not return: %r' % (name, regs, end))
    return r2


def wr(a, v):
    uc.mem_write(a, struct.pack('<I', v & 0xFFFFFFFF))


def rd(a):
    return struct.unpack('<I', bytes(uc.mem_read(a, 4)))[0]


def cstr(a):
    return bytes(uc.mem_read(a, 16)).split(b'\0')[0].decode()


# key steps
for name, start, want in [('own_warn_up', 0, 1), ('own_warn_up', 1, 2), ('own_warn_up', 2, 2), ('own_warn_up', 7, 2),
                          ('own_warn_down', 2, 1), ('own_warn_down', 1, 0), ('own_warn_down', 0, 0),
                          ('own_warn_down', 7, 1)]:
    wr(V_WARN_TYPE, start)
    call(name)
    check(rd(V_WARN_TYPE) == want, '%s from %d: %d, want %d' % (name, start, rd(V_WARN_TYPE), want))

# names
names = rig.s['own_warn_names']
for t, want in enumerate(['BAD', 'OK', 'BOTH']):
    check(cstr(rd(names + 4 * t)) == want, 'own_warn_names[%d] %r' % (t, cstr(rd(names + 4 * t))))
for t, want in [(0, 'BAD'), (1, 'OK'), (2, 'BOTH'), (9, 'BOTH')]:
    wr(V_WARN_TYPE, t)
    check(cstr(call('own_warn_text')) == want, 'own_warn_text type %d: %r' % (t, cstr(call('own_warn_text'))))

# the alarm: (type, result) -> alarms?
ALARMS = {(0, CR_IN): False, (0, CR_HI): True, (1, CR_IN): True, (1, CR_HI): False, (2, CR_IN): True, (2, CR_HI): True}
for (t, res), on in ALARMS.items():
    for led, snd in [(1, 1), (1, 0), (0, 1)]:
        wr(V_WARN_TYPE, t)
        wr(V_WARN_LED, led)
        wr(V_WARN_SOUND, snd)
        wr(OWN_FUNC + MF_LED, 0)
        wr(OWN_FUNC + MF_BEEPN, 0)
        call('cmp_alarm', res)
        n = 1 if res == CR_IN else 2                          # LED level 1 green / 2 red, beeps 1 / 2
        want_led = n if on and led else 0
        want_beeps = n if on and snd else 0
        got = (rd(OWN_FUNC + MF_LED), rd(OWN_FUNC + MF_BEEPN))
        check(got == (want_led, want_beeps), 'type %d result %d LED %d sound %d: LED %d beeps %d, want %d %d'
              % (t, res, led, snd, got[0], got[1], want_led, want_beeps))

print('test_own_warn: %d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
