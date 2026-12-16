#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_ampui.py - the Cal. amplitude screen of our build (firmware/own/ampui.s, idea 2 step 7),
emulator tests u01..u03 on the full rig of test_own_control.py (keys pressed, main loop running).
The texts are taken from the label calls (fn_0802285c text, fn_080228d0 format + arguments).

  u01 menu: page 1 = Probes, Mains, Cal. Kelvin clips, Cal. probes, Cal. amplitude; OK on it opens
      the measuring screen with SETUP (no calibration stored), the setup texts.
  u02 known value 1.0000 kOhm typed (UP on field 0), OK starts a new sweep with AM_KNOWN = 1000;
      the strip; a key stops it (AW_STOP) -> DONE "Resistor 1 not kept" / "Stopped by a key".
  u03 RIGHT on DONE: the fit with nothing finished -> RESULT "Not saved" / "No finished resistor";
      OK: back to the settings screen on item 13.

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_ampui.py [case prefixes]
"""
import re
import struct
import sys

from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3, UC_ARM_REG_SP

import test_own_control as T
from test_own_control import Ctl, check
from test_own_ocal import _equ, INC, OWN_RAM, OWN_OCAL, OCAL_PAGES

from test_own_control import V_SCREEN, V_MENU
V_KEY_CODE = 0x20001192
KEY_UP, KEY_RIGHT, KEY_OK, KEY_LEFT, KEY_DOWN = 0x02, 0x04, 0x08, 0x10, 0x20
OWN_AMP = OWN_OCAL + 0x380
OWN_AUI = OWN_OCAL + 0x380 + 0x200
AM_KEY, AM_ST, AM_WHY, AM_KNOWN = 0x00, 0x04, 0x08, 0x1CC
AU_MODE = 0x00
M_ASK, M_SETUP, M_RUN, M_DONE, M_FIT, M_RESULT = 1, 2, 3, 4, 5, 6

AMP_PAGES = frozenset(range(_equ('AMP_BASE', INC), _equ('AMP_END', INC), 0x800))
CASES = []


def new_rig():
    rig = Ctl().up()
    rig.m.app_pages = rig.m.app_pages | AMP_PAGES | OCAL_PAGES   # the sweep area, the fit's records
    return rig


def case(fn):
    CASES.append(fn)
    return fn


class Texts:
    """Every label text set, rendered: fn_0802285c(obj, text), fn_080228d0(obj, fmt, args...)."""

    def __init__(self, rig):
        self.rig, self.log = rig, []
        uc = rig.m.uc
        uc.hook_add(UC_HOOK_CODE, self.plain, begin=rig.s['fn_0802285c'] & ~1, end=rig.s['fn_0802285c'] & ~1)
        uc.hook_add(UC_HOOK_CODE, self.fmt, begin=rig.s['fn_080228d0'] & ~1, end=rig.s['fn_080228d0'] & ~1)

    def cstr(self, a):
        if not a:
            return ''
        b = bytes(self.rig.m.uc.mem_read(a, 96))
        return b.split(b'\0')[0].decode('utf-8', 'replace')

    def plain(self, uc, addr, size, user):
        self.log.append(self.cstr(uc.reg_read(UC_ARM_REG_R1)))

    def fmt(self, uc, addr, size, user):
        f = self.cstr(uc.reg_read(UC_ARM_REG_R1))
        sp = uc.reg_read(UC_ARM_REG_SP)
        args = [uc.reg_read(UC_ARM_REG_R2), uc.reg_read(UC_ARM_REG_R3)] + \
            list(struct.unpack('<4I', bytes(uc.mem_read(sp, 16))))
        out, i = [], 0
        for m in re.finditer(r'%%|%[-+0-9.]*[ds]|[^%]+', f):
            t = m.group(0)
            if t == '%%':
                out.append('%')
            elif t.startswith('%') and t.endswith('s'):
                out.append(self.cstr(args[i])); i += 1
            elif t.startswith('%'):
                v = args[i] - (1 << 32) if args[i] & 0x80000000 else args[i]
                out.append(t % v); i += 1
            else:
                out.append(t)
        self.log.append(''.join(out))

    def take(self):
        t, self.log = self.log, []
        return t


def tap(rig, mask, ms=60):
    rig.press(mask, ms)
    end = rig.m.run_for(seconds=3.0, until=lambda mm: rig.rd16(V_KEY_CODE) == 0)
    check(end is None and rig.rd16(V_KEY_CODE) == 0, 'key 0x%X: event not consumed within 3 s' % mask)
    rig.run(0.1)


def open_screen(rig, tx):
    tap(rig, KEY_OK, 1200)                       # long OK: settings, item 9 (Probes)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 9, 'settings: screen %d item %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU)))
    items = []
    for _ in range(4):
        tap(rig, KEY_DOWN)
        items.append(rig.rd(V_MENU))
    check(items == [12, 5, 10, 13], 'page 1 items %r, expected Mains, Cal. Kelvin, Cal. probes, Cal. amplitude' % items)
    tx.take()
    tap(rig, KEY_OK)
    rig.run(0.5)
    check(rig.rd(V_SCREEN) == 1, 'Cal. amplitude: screen %d, expected the measuring screen' % rig.rd(V_SCREEN))


@case
def u01_menu_and_setup():
    rig = new_rig()
    tx = Texts(rig)
    open_screen(rig, tx)
    check(rig.rd(OWN_AUI + AU_MODE) == M_SETUP, 'mode %d, expected SETUP' % rig.rd(OWN_AUI + AU_MODE))
    t = tx.take()
    for want in ('Cal. amplitude: resistor 1', 'Clip in one resistor, any tolerance:', '10-47 Ω', '1k (820-1.2k)',
                 '10k (8.2k-12k)', '33k (27k-39k)', 'metal film recommended', '(better / quicker), carbon works too',
                 'touch the part as briefly as possible', 'Known value, 0 = none:', '[0].0000 kΩ'):
        check(want in t, 'SETUP text %r missing from %r' % (want, t))
    check(not [x for x in t if 'tweezers' in x], 'no tweezers line (owner 2026-12-16)')
    return True


@case
def u02_known_value_start_stop():
    rig = new_rig()
    tx = Texts(rig)
    open_screen(rig, tx)
    tx.take()
    tap(rig, KEY_UP)                              # field 0: 1 -> 1.0000 kOhm
    t = tx.take()
    check(t and t[-1] == '[1].0000 kΩ', 'value text %r' % t)
    tap(rig, KEY_LEFT)                            # to the scale field
    tap(rig, KEY_DOWN)                            # scale 2 -> 1: ddd.dd Ohm (100.00 Ohm)
    t = tx.take()
    check(t and t[-1] == '100.00 [Ω]', 'scale text %r' % t)
    tap(rig, KEY_UP)                              # back to d.dddd kOhm
    tx.take()
    tap(rig, KEY_OK)
    rig.run(0.3)
    st, known = rig.rd(OWN_AMP + AM_ST), struct.unpack('<f', struct.pack('<I', rig.rd(OWN_AMP + AM_KNOWN)))[0]
    check(rig.rd(OWN_AUI + AU_MODE) == M_RUN and st != 0, 'start: mode %d AM_ST %d' % (rig.rd(OWN_AUI + AU_MODE), st))
    check(abs(known - 1000.0) < 1e-3, 'AM_KNOWN %r, expected 1000' % known)
    rig.run(1.0)
    t = tx.take()
    check(any(x.startswith('Resistor 1: 0 points') for x in t), 'strip line 1 missing from %r' % t[-4:])
    check(any(x.startswith('Warming up 0:0') for x in t), 'strip line 2 missing from %r' % t[-4:])
    tap(rig, KEY_RIGHT)                           # any key: Stop
    rig.run(0.5)
    check(rig.rd(OWN_AMP + AM_ST) == 0 and rig.rd(OWN_AMP + AM_WHY) == 2, 'stop: AM_ST %d why %d'
          % (rig.rd(OWN_AMP + AM_ST), rig.rd(OWN_AMP + AM_WHY)))
    check(rig.rd(OWN_AUI + AU_MODE) == M_DONE, 'mode %d, expected DONE' % rig.rd(OWN_AUI + AU_MODE))
    t = tx.take()
    for want in ('Resistor 1 not kept', 'Stopped by a key', 'Missing codes at 1 kHz, per range:', '10-47 Ω: none yet',
                 '33k: none yet', 'Next: 10-47 Ω'):
        check(want in t, 'DONE text %r missing from %r' % (want, t))
    rig.case_rig = rig
    return rig, tx


@case
def u03_finish_nothing_and_leave():
    rig, tx = u02_known_value_start_stop()
    tap(rig, KEY_RIGHT)                           # finish
    rig.run(1.0)
    check(rig.rd(OWN_AUI + AU_MODE) == M_RESULT, 'mode %d, expected RESULT' % rig.rd(OWN_AUI + AU_MODE))
    t = tx.take()
    for want in ('Not saved', 'No finished resistor', 'The calibration in use is unchanged.'):
        check(want in t, 'RESULT text %r missing from %r' % (want, t))
    tap(rig, KEY_OK)
    rig.run(0.5)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 13 and rig.rd(OWN_AUI + AU_MODE) == 0,
          'leave: screen %d item %d mode %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU), rig.rd(OWN_AUI + AU_MODE)))
    tap(rig, KEY_OK)                              # again: something stored now (header), nothing finished: SETUP
    rig.run(0.5)
    check(rig.rd(OWN_AUI + AU_MODE) == M_SETUP, 'reopen: mode %d' % rig.rd(OWN_AUI + AU_MODE))
    return True


def main():
    want = sys.argv[1:]
    fails = 0
    for fn in CASES:
        if want and not any(fn.__name__.startswith(w) for w in want):
            continue
        try:
            fn()
            print('PASS', fn.__name__)
        except AssertionError as e:
            fails += 1
            print('FAIL', fn.__name__, e)
    print('test_own_ampui: %s' % ('OK' if not fails else '%d FAILED' % fails))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
