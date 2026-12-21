#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_ampui.py - the Cal. amplitude wizard of our build (firmware/own/ampui.s, idea 2 step 7,
1.02.34), emulator tests u01..u05 on the full rig of test_own_control.py (keys pressed, main loop
and the measurement path running, DutSource the resistor clipped in). The texts are taken from the
label calls (fn_0802285c text, fn_080228d0 format + arguments).

  u01 menu: page 1 ends with Cal. amplitude; OK opens the measuring screen with INTRO (nothing
      stored): the 4 resistors, the 10 % line, Start / Cancel.
  u02 Start -> CLIP "Resistor 1 of 4" / "Clip in 47 Ω" at the sweep's settings; 1 kOhm clipped:
      "Reads 1.00 kΩ: not 47 Ω", no start; 47 Ohm: the sweep starts by itself (no known value);
      a key stops it -> FAIL "Stopped by a key"; Try again starts it again; long OK leaves with the
      settings back.
  u03 RESUME with 47 Ohm + 1k stored: "Resistors done: 2 of 4", Continue -> "Clip in 10 kΩ"
      (resistor 3); Start over -> resistor 1, erased only at the next start.
  u04 all 4 stored: Continue -> PASK 0.1 %, Skip -> PASK known value, Yes -> PVAL; 10.000 Ohm is
      refused; 5.0000 kOhm -> CLIP "Precision resistor 1", the sweep with AM_KNOWN 5000, 1 kHz only;
      then the 0.1 % path with 0.05 %: AM_KOPT 8 | 2.
  u05 Skip, Skip -> FINISH "Resistors: 4", factory scale; Save with no points -> NOSAVE "No finished
      resistor"; Try again -> FINISH; Exit -> the settings on item 13.

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_ampui.py [case prefixes]
"""
import re
import struct
import sys

from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3, UC_ARM_REG_SP

from test_own_control import Ctl, check
from test_own_ocal import _equ, INC, OWN_OCAL, OCAL_PAGES
from measure_model import DutSource

from test_own_control import V_SCREEN, V_MENU
V_KEY_CODE = 0x20001192
V_FREQ = 0x20001144
KEY_UP, KEY_RIGHT, KEY_OK, KEY_LEFT, KEY_DOWN = 0x02, 0x04, 0x08, 0x10, 0x20
OWN_AMP = OWN_OCAL + 0x380
OWN_AUI = OWN_OCAL + 0x380 + 0x300
AM_ST, AM_WHY, AM_REC, AM_KNOWN, AM_KOPT = 0x04, 0x08, 0x98, 0x1CC, 0x1E4
AU_MODE, AU_NEW, AU_DROP, AU_IDX = 0x00, 0x18, 0xB4, 0x6C
(M_INTRO, M_RESUME, M_CLIP, M_RUN, M_DONE, M_FAIL, M_PASK, M_PVAL, M_FINISH, M_FIT, M_RES1, M_RES2,
 M_NOSAVE, M_REDO, M_RESUME4, M_DONE4) = range(1, 17)

AMP_BASE, AMP_END = _equ('AMP_BASE', INC), _equ('AMP_END', INC)
AMP_PAGES = frozenset(range(AMP_BASE, AMP_END, 0x800))
CASES = []


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def new_rig(ohm=1000.0):
    rig = Ctl(source=DutSource('R', ohm)).up()
    rig.m.app_pages = rig.m.app_pages | AMP_PAGES | OCAL_PAGES   # the sweep area, the fit's records
    return rig


def plant(rig, ends):
    """The sweep area: the header and one end record per (settle reading, known value)."""
    img = struct.pack('<4I', 0x53504D41, 1, 0, 0)
    for p, (fac, known) in enumerate(ends):
        img += struct.pack('<4I', p << 8 | 0xF0 << 24, 0, f2u(fac), f2u(known))
    img += b'\xff' * 16
    rig.m.put(AMP_BASE, img)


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


def mode(rig):
    return rig.rd(OWN_AUI + AU_MODE)


def want(t, *texts):
    for w in texts:
        check(w in t, 'text %r missing from %r' % (w, t))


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


def wait_mode(rig, m, seconds):
    end = rig.m.run_for(seconds=seconds, until=lambda mm: mode(rig) == m)
    check(end is None and mode(rig) == m, 'mode %d after %.0f s, expected %d' % (mode(rig), seconds, m))


@case
def u01_menu_and_intro():
    rig = new_rig()
    tx = Texts(rig)
    open_screen(rig, tx)
    check(mode(rig) == M_INTRO, 'mode %d, expected INTRO' % mode(rig))
    want(tx.take(), 'Cal. amplitude', 'You need 4 resistors, one of each:', '47 Ω     1 kΩ     10 kΩ     33 kΩ',
         'Within 10 % of the value is fine.', 'Metal film recommended,', 'Start', 'Cancel')
    return rig, tx


@case
def u02_clip_auto_start_stop():
    rig, tx = u01_menu_and_intro()
    freq0 = rig.rd(V_FREQ)
    tap(rig, KEY_OK)                              # Start
    check(mode(rig) == M_CLIP and rig.rd(OWN_AUI + AU_NEW) == 1, 'Start: mode %d' % mode(rig))
    check(rig.rd(V_FREQ) == 1000 and rig.rd(OWN_AMP + AM_REC) == 1, 'CLIP: the sweep settings not set')
    rig.run(1.5)
    t = tx.take()
    want(t, 'Resistor 1 of 4', 'Clip in 47 Ω', 'Reads 1.00 kΩ: not 47 Ω')
    check(rig.rd(OWN_AMP + AM_ST) == 0, 'started with the wrong part')
    rig.meas.source.value = 47.0                  # the right one
    wait_mode(rig, M_RUN, 8.0)
    check(rig.rd(OWN_AMP + AM_ST) != 0 and rig.rd(OWN_AMP + AM_KNOWN) == 0 and rig.rd(OWN_AMP + AM_KOPT) == 0,
          'RUN: AM_ST %d known 0x%x options %d' % (rig.rd(OWN_AMP + AM_ST), rig.rd(OWN_AMP + AM_KNOWN),
                                                   rig.rd(OWN_AMP + AM_KOPT)))
    check(rig.rd(OWN_AUI + AU_NEW) == 0, 'AU_NEW still set after the start')
    rig.run(1.0)
    want(tx.take(), 'Measuring 47 Ω', '0 points so far', 'Any key = Stop')
    tap(rig, KEY_RIGHT, 250)                      # any key: Stop (a pass at precise speed is long)
    wait_mode(rig, M_FAIL, 2.0)
    check(rig.rd(OWN_AMP + AM_WHY) == 2, 'why %d' % rig.rd(OWN_AMP + AM_WHY))
    want(tx.take(), '47 Ω not kept', 'Stopped by a key', 'Try again', 'Cancel')
    tap(rig, KEY_OK)                              # Try again: the part is still clipped in
    check(mode(rig) == M_CLIP, 'Try again: mode %d' % mode(rig))
    wait_mode(rig, M_RUN, 8.0)
    tap(rig, KEY_UP, 250)
    wait_mode(rig, M_FAIL, 2.0)
    tap(rig, KEY_OK, 1200)                        # long OK: leave
    rig.run(0.5)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 13 and mode(rig) == 0,
          'leave: screen %d item %d mode %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU), mode(rig)))
    check(rig.rd(V_FREQ) == freq0 and rig.rd(OWN_AMP + AM_REC) == 0, 'settings not back: %d Hz' % rig.rd(V_FREQ))
    return True


@case
def u03_resume_continue_start_over():
    rig = new_rig()
    plant(rig, [(46.9, 0.0), (991.0, 0.0)])
    tx = Texts(rig)
    open_screen(rig, tx)
    check(mode(rig) == M_RESUME, 'mode %d, expected RESUME' % mode(rig))
    want(tx.take(), 'Resistors done: 2 of 4', 'Next: 10 kΩ', 'Continue', 'Redo')
    tap(rig, KEY_OK)                              # Continue
    check(mode(rig) == M_CLIP and rig.rd(OWN_AUI + AU_NEW) == 0, 'Continue: mode %d' % mode(rig))
    want(tx.take(), 'Resistor 3 of 4', 'Clip in 10 kΩ')
    tap(rig, KEY_OK, 1200)
    rig.run(0.3)
    tap(rig, KEY_OK)                              # open again: RESUME
    rig.run(0.5)
    check(mode(rig) == M_RESUME, 'reopen: mode %d' % mode(rig))
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Redo (1.02.40): the choice screen
    check(mode(rig) == M_REDO, 'Redo: mode %d' % mode(rig))
    want(tx.take(), 'Redo a resistor', '47 Ω')
    tap(rig, KEY_DOWN)                            # around to the last: all four
    want(tx.take(), 'All four (start over)')
    tap(rig, KEY_OK)                              # Redo = Start over
    check(mode(rig) == M_CLIP and rig.rd(OWN_AUI + AU_NEW) == 1, 'Start over: mode %d' % mode(rig))
    want(tx.take(), 'Resistor 1 of 4', 'Clip in 47 Ω')
    check(rig.m.uc.mem_read(AMP_BASE, 4) == b'AMPS', 'erased before the start')
    return True


@case
def u06_redo_one():
    """1.02.40: four stored; Redo -> UP UP = 10 kΩ -> Redo: CLIP of 10 kΩ, AU_DROP = its part + 1
    (part 2), no new calibration; Back returns to RESUME."""
    rig, tx = four_stored_resume()
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)
    check(mode(rig) == M_REDO, 'Redo: mode %d' % mode(rig))
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Back
    check(mode(rig) == M_RESUME4, 'Back: mode %d' % mode(rig))
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)
    tap(rig, KEY_UP)
    tap(rig, KEY_UP)
    want(tx.take(), '10 kΩ')
    tap(rig, KEY_OK)
    check(mode(rig) == M_CLIP and rig.rd(OWN_AUI + AU_NEW) == 0, 'Redo 10k: mode %d' % mode(rig))
    check(rig.rd(OWN_AUI + AU_IDX) == 2 and rig.rd(OWN_AUI + AU_DROP) == 3,
          'idx %d drop %d' % (rig.rd(OWN_AUI + AU_IDX), rig.rd(OWN_AUI + AU_DROP)))
    want(tx.take(), 'Clip in 10 kΩ')
    return True


@case
def u07_done_with_four():
    """1.02.41: a resistor ends (AW_DONE) with all 4 stored: DONE4 (Save / Precision / Cancel); after
    a redo (AU_DROP set) the fit starts by itself (here no points: NOSAVE); RESUME4 Save = the fit."""
    for drop in (0, 3):
        rig, tx = four_stored_resume()
        rig.wr(OWN_AUI + AU_IDX, 2)
        rig.wr(OWN_AUI + AU_DROP, drop)
        rig.wr(OWN_AMP + AM_WHY, 1)                 # AW_DONE, not running
        rig.wr(OWN_AUI + AU_MODE, M_RUN)
        rig.run(1.0)
        if drop:
            check(mode(rig) in (M_FIT, M_NOSAVE), 'redo: mode %d, expected the fit' % mode(rig))
        else:
            check(mode(rig) == M_DONE4, 'done: mode %d, expected DONE4' % mode(rig))
            want(tx.take(), 'Next: save', 'Save', 'Precision', 'Cancel')
    rig, tx = four_stored_resume()
    tap(rig, KEY_OK)                              # Save
    rig.run(1.0)
    check(mode(rig) in (M_FIT, M_NOSAVE), 'RESUME4 Save: mode %d' % mode(rig))
    return True


def four_stored_resume():
    rig = new_rig()
    plant(rig, [(46.9, 0.0), (991.0, 0.0), (10020.0, 0.0), (32900.0, 0.0)])
    tx = Texts(rig)
    open_screen(rig, tx)
    check(mode(rig) == M_RESUME4, 'mode %d, expected RESUME4' % mode(rig))
    want(tx.take(), 'Resistors done: 4 of 4', 'Next: save', 'Save', 'Redo', 'Cancel')
    return rig, tx


def four_stored():
    """1.02.41: four stored -> RESUME4; precision parts through Redo -> "Add a precision part"."""
    rig, tx = four_stored_resume()
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Redo
    tap(rig, KEY_DOWN)
    tap(rig, KEY_DOWN)                            # around: 5 all four, 4 a precision part
    want(tx.take(), 'Add a precision part')
    tap(rig, KEY_OK)
    check(mode(rig) == M_PASK, 'precision part: mode %d, expected PASK' % mode(rig))
    want(tx.take(), 'Precision resistor', 'Do you have a precision resistor,', 'Yes', 'Skip')
    return rig, tx


@case
def u04_precision_parts():
    rig, tx = four_stored()
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Skip: the known-value question
    check(mode(rig) == M_PASK, 'Skip: mode %d' % mode(rig))
    want(tx.take(), 'Known value', 'value you know (measured on a')
    tap(rig, KEY_OK)                              # Yes
    check(mode(rig) == M_PVAL, 'Yes: mode %d' % mode(rig))
    want(tx.take(), 'Measured value:', '[1].0000 kΩ')
    for _ in range(5):
        tap(rig, KEY_RIGHT)                       # to the scale
    tap(rig, KEY_DOWN)
    tap(rig, KEY_DOWN)                            # 10.000 Ohm
    want(tx.take(), '10.000 [Ω]')
    tap(rig, KEY_OK)
    check(mode(rig) == M_PVAL, 'out of range accepted: mode %d' % mode(rig))
    want(tx.take(), 'From 100 Ω to 33 kΩ, please')
    tap(rig, KEY_UP)
    tap(rig, KEY_UP)                              # d.dddd kOhm again
    tap(rig, KEY_RIGHT)                           # wraps over Next / Back to digit 0
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_RIGHT)
    for _ in range(4):
        tap(rig, KEY_UP)                          # 5.0000 kOhm
    want(tx.take(), '[5].0000 kΩ')
    rig.meas.source.value = 5003.0
    tap(rig, KEY_OK)                              # Next (on a field)
    check(mode(rig) == M_CLIP, 'Next: mode %d' % mode(rig))
    want(tx.take(), 'Precision resistor 1', 'Clip in 5.0000 kΩ')
    wait_mode(rig, M_RUN, 8.0)
    known = struct.unpack('<f', struct.pack('<I', rig.rd(OWN_AMP + AM_KNOWN)))[0]
    check(abs(known - 5000.0) < 1e-2 and rig.rd(OWN_AMP + AM_KOPT) == 8, 'known %r options %d' % (known, rig.rd(OWN_AMP + AM_KOPT)))
    tap(rig, KEY_OK, 250)                         # Stop
    wait_mode(rig, M_FAIL, 2.0)
    tap(rig, KEY_OK, 1200)                        # leave, then the 0.1 % path
    rig.run(0.3)
    tap(rig, KEY_OK)
    rig.run(0.5)
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # RESUME4: Redo
    tap(rig, KEY_DOWN)
    tap(rig, KEY_DOWN)
    tap(rig, KEY_OK)                              # Add a precision part -> PASK 0.1 %
    tap(rig, KEY_OK)                              # Yes
    check(mode(rig) == M_PVAL, 'Yes (0.1 %%): mode %d' % mode(rig))
    want(tx.take(), 'Value printed on it:', 'Tolerance:', '0.1 %')
    for _ in range(6):
        tap(rig, KEY_LEFT)                        # 0 -> Back -> Next -> tolerance (6)...
        if rig.rd(OWN_AUI + 0x10) == 6:
            break
    check(rig.rd(OWN_AUI + 0x10) == 6, 'tolerance field not reached: %d' % rig.rd(OWN_AUI + 0x10))
    tap(rig, KEY_UP)                              # 0.05 %
    want(tx.take(), '[0.05 %]')
    rig.meas.source.value = 1000.0
    tap(rig, KEY_OK)                              # Next: 1.0000 kOhm
    check(mode(rig) == M_CLIP, 'Next: mode %d' % mode(rig))
    wait_mode(rig, M_RUN, 8.0)
    check(rig.rd(OWN_AMP + AM_KOPT) == 8 | 2, 'options %d' % rig.rd(OWN_AMP + AM_KOPT))
    tap(rig, KEY_OK, 250)
    wait_mode(rig, M_FAIL, 2.0)
    return True


@case
def u05_finish_nothing_and_leave():
    rig, tx = four_stored()
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Skip
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Skip
    check(mode(rig) == M_FINISH, 'mode %d, expected FINISH' % mode(rig))
    want(tx.take(), 'Ready to save', 'Resistors: 4', 'Scale: factory calibration', 'Save')
    tap(rig, KEY_OK)                              # Save: no points stored
    rig.run(1.0)
    check(mode(rig) == M_NOSAVE, 'mode %d, expected NOSAVE' % mode(rig))
    want(tx.take(), 'Not saved', 'No finished resistor', 'The calibration in use is unchanged.')
    tap(rig, KEY_OK)                              # Try again
    check(mode(rig) == M_FINISH, 'Try again: mode %d' % mode(rig))
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)                              # Cancel
    rig.run(0.5)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 13 and mode(rig) == 0,
          'leave: screen %d item %d mode %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU), mode(rig)))
    return True


def main():
    sel = sys.argv[1:]
    fails = 0
    for fn in CASES:
        if sel and not any(fn.__name__.startswith(w) for w in sel):
            continue
        try:
            fn()
            print('PASS', fn.__name__, flush=True)
        except AssertionError as e:
            fails += 1
            print('FAIL', fn.__name__, e, flush=True)
    print('test_own_ampui: %s' % ('OK' if not fails else '%d FAILED' % fails))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
