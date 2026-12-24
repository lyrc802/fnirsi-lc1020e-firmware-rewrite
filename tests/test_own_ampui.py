#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_ampui.py - the calibration screens of our build (firmware/own/ampui.s; notes
lc1020e/notes/calibration-screens.md), emulator tests u01..u08 on the full rig of test_own_control.py
(keys pressed, main loop and the measurement path running, DutSource the part clipped in). The texts
are taken from the label calls (fn_0802285c text, fn_080228d0 format + arguments).

  u01 Settings -> Calibration: the three tabs, Exit back on item 5.
  u02 Kelvin clips: the checklist, Short runs (type 0, Full) behind the ring; a key does not stop it;
      Stop asks, Keep going goes on, Stop ends it at once with the settings back.
  u03 Probes: the pointy set in use, Quick; an open sweep over a short fails and says why.
  u04 a sweep that ends well (its last point planted): done, the other step next; both: Done.
  u05 Whole meter, nothing stored: the list, Kelvin checklist, Skip -> resistor 1; ordinary: the wrong
      part does not start, the right one does; Pause asks; Pause -> PAUSED, settings back at Exit.
  u06 3 stored: Welcome back; Start over asks, erases nothing before the next start; Resume -> resistor
      4: tight tolerance (0.05 %) and measured (6 digits, refused outside 10 %) reach amp.s.
  u07 all 7 stored: the fit by itself (no points: not finished, why); Redo of one keeps the others.
  u11 make eng: the leads moved during a run: Redo / Keep.
  u08 the CALIBRATE screen of factory mode is still the vendor's dialog.

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_ampui.py [case prefixes]
"""
import os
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
OWN_CAL, CAO_QUICK = _equ('OWN_RAM', INC) + _equ('O_CAL', INC), _equ('CAO_QUICK', INC)
OWN_FUNC = 0x20018000 + 0x5DE0
AM_ST, AM_WHY, AM_REC, AM_KNOWN, AM_KOPT = 0x04, 0x08, 0x98, 0x1CC, 0x1E4
AU_MODE, AU_SEL, AU_NEW, AU_DONE, AU_IDX, AU_TAB, AU_KDONE = 0x00, 0x10, 0x18, 0x24, 0x6C, 0xC0, 0xC3
(M_MENU, M_LIST, M_KCHK, M_KCHKS, M_KALL, M_KALLN, M_KRUN, M_KASK, M_KFAIL, M_RESUME, M_ASKN, M_PASK, M_PVAL,
 M_CLIP, M_RUN, M_ASKP, M_PAUSED, M_DONE, M_FAIL, M_FIT, M_SAVING, M_END, M_ENDF, M_SAVED, M_NOSAVE,
 M_REDO, M_MOVED, M_LEADS) = range(1, 29)
V_CAL_TYPE, V_CAL_RUN, V_CAL_STATUS, V_DIALOG = 0x200050E0, 0x200050E4, 0x200050EC, 0x200011AC
V_PROBES, V_FACTORY = 0x2000117C, 0x200011C0

AMP_BASE, AMP_END = _equ('AMP_BASE', INC), _equ('AMP_END', INC)
AMP_PAGES = frozenset(range(AMP_BASE, AMP_END, 0x800))
TIM1_CTRL1 = 0x40012C00
CASES = []
ENG = os.environ.get('OWN_BUILD', 'own') == 'eng'


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def new_rig(ohm=1000.0):
    rig = Ctl(source=DutSource('R', ohm), cpi=2 if ENG else 5).up()   # (make eng: with 5 the model's core is too slow for it)
    rig.m.app_pages = rig.m.app_pages | AMP_PAGES | OCAL_PAGES   # the sweep area, the fit's records
    return rig


def plant(rig, ends):
    """The record pool (recs.s): one complete copy per part, only its end record (settle, known value)."""
    for p, (fac, known) in enumerate(ends):
        w1, w2 = 1, p | 1 << 8
        page = struct.pack('<3I', _equ('REC_MAGIC', INC), w1, w2)
        page += struct.pack('<3I', 0x80 << 8 | 3 << 16 | 0xF0 << 18, 0, f2u(fac)) + struct.pack('<3I', f2u(known), 0, 0)
        page = page.ljust(0x7F8, b'\xff') + struct.pack('<2I', w1 ^ 0xFFFFFFFF, w2 ^ 0xFFFFFFFF)
        rig.m.put(AMP_BASE + 0x800 * p, page)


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


def open_screen(rig, tx, tab=0):
    tap(rig, KEY_OK, 1200)                       # long OK: settings, item 9 (Probes)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 9, 'settings: screen %d item %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU)))
    tap(rig, KEY_DOWN)
    tap(rig, KEY_DOWN)
    check(rig.rd(V_MENU) == 5, 'item %d, expected Calibration' % rig.rd(V_MENU))
    tx.take()
    tap(rig, KEY_OK)
    rig.run(0.3)
    check(mode(rig) == M_MENU, 'Calibration: mode %d' % mode(rig))
    for _ in range(tab):
        tap(rig, KEY_RIGHT)
    check(rig.rd8(OWN_AUI + AU_TAB) == tab, 'tab %d' % rig.rd8(OWN_AUI + AU_TAB))


def go(rig, m, *keys):
    """The keys, then the mode expected."""
    for k in keys:
        tap(rig, k)
    if mode(rig) != m:
        rig.m.run_for(seconds=3.0, until=lambda mm: mode(rig) in (m, M_LEADS))   # (the probe set's save)
    if mode(rig) == M_LEADS and m in (M_KCHK, M_KCHKS):               # the twisted leads come before the Kelvin checklist
        tap(rig, KEY_OK)
    rig.run(0.2)
    check(mode(rig) == m, 'mode %d after %r, expected %d' % (mode(rig), keys, m))


def wait_mode(rig, m, seconds):
    end = rig.m.run_for(seconds=seconds, until=lambda mm: mode(rig) == m)
    check(end is None and mode(rig) == m, 'mode %d after %.0f s, expected %d' % (mode(rig), seconds, m))


def left(rig):
    rig.run(0.5)
    check(rig.rd(V_SCREEN) == 3 and rig.rd(V_MENU) == 5 and mode(rig) == 0 and rig.rd(V_DIALOG) == 0,
          'leave: screen %d item %d mode %d' % (rig.rd(V_SCREEN), rig.rd(V_MENU), mode(rig)))


@case
def u01_menu():
    rig = new_rig()
    tx = Texts(rig)
    open_screen(rig, tx)
    want(tx.take(), 'Calibration', 'Kelvin clips', 'Probes', 'Whole meter', 'Removes the error that the clips and',
         'about 15 min', 'Unplug USB, run it on battery', 'Start', 'Exit')
    tap(rig, KEY_RIGHT)
    want(tx.take(), 'Removes the error that the probes')
    tap(rig, KEY_RIGHT)
    want(tx.take(), 'Need 7 resistors, each within 10 %:')
    tap(rig, KEY_RIGHT)                           # around
    check(rig.rd8(OWN_AUI + AU_TAB) == 0, 'tab %d' % rig.rd8(OWN_AUI + AU_TAB))
    st = lambda: (rig.rd(OWN_AUI + AU_SEL), rig.rd8(OWN_AUI + AU_TAB))
    for key, sel in ((KEY_UP, 0), (KEY_DOWN, 1), (KEY_DOWN, 1), (KEY_LEFT, 1), (KEY_RIGHT, 2), (KEY_RIGHT, 2), (KEY_DOWN, 2), (KEY_UP, 0),
                     (KEY_DOWN, 1), (KEY_RIGHT, 2), (KEY_LEFT, 1), (KEY_RIGHT, 2)):     # one selection: 0 the calibrations, 1 Start, 2 Exit
        tap(rig, key)
        check(st() == (sel, 0), 'key %#x: selection, tab %r, want (%d, 0)' % (key, st(), sel))
    tap(rig, KEY_OK)                              # Exit
    left(rig)
    tap(rig, KEY_UP)                              # the menu goes on working
    check(rig.rd(V_MENU) == 12, 'item %d' % rig.rd(V_MENU))


@case
def u02_kelvin_short_stop():
    rig = new_rig(0.0011)
    tx = Texts(rig)
    open_screen(rig, tx)
    freq0 = rig.rd(V_FREQ)
    go(rig, M_LEADS, KEY_OK)
    want(tx.take(), 'Calibrate Kelvin clips', 'Twist the leads, tape them down', 'only the ends by the clips stay loose', 'Next', 'Exit')
    go(rig, M_KCHK, KEY_OK)
    seen = tx.take()
    want(seen, 'Calibrate Kelvin clips', 'Both clips on one bare wire')
    check(not any(s in ('to do', 'done') for s in seen), 'a mark before anything is done: %r' % (seen,))
    go(rig, M_KRUN, KEY_OK)
    rig.run(1.5)
    check(rig.rd(V_CAL_RUN) == 1 and rig.rd(V_CAL_TYPE) == 0 and rig.rd(OWN_CAL + CAO_QUICK) == 0,
          'run %d type %d' % (rig.rd(V_CAL_RUN), rig.rd(V_CAL_TYPE)))
    want(tx.take(), 'Short calibration', 'Point 1 of 16', '100 Hz at 0.1 V', 'Reading now', "Don't touch the clips", 'Stop')
    go(rig, M_KRUN, KEY_LEFT, KEY_UP)             # other keys: nothing
    go(rig, M_KASK, KEY_OK)
    want(tx.take(), 'Stop the calibration?', 'will be lost.', 'Your old calibration stays.')
    check(rig.rd(V_CAL_RUN) == 1, 'the question stopped it')
    go(rig, M_KRUN, KEY_OK)                       # Keep going
    go(rig, M_KCHK, KEY_OK, KEY_RIGHT, KEY_OK)    # Stop
    check(rig.rd(V_CAL_RUN) == 0 and rig.rd(V_FREQ) == freq0, 'not stopped, or %d Hz' % rig.rd(V_FREQ))
    go(rig, M_KRUN, KEY_OK)                       # and it starts again
    rig.run(0.5)
    check(rig.rd(V_CAL_RUN) == 1, 'no second start')
    tap(rig, KEY_OK, 1200)                        # long OK: the question, not the stop
    check(mode(rig) == M_KASK and rig.rd(V_CAL_RUN) == 1, 'long OK: mode %d' % mode(rig))


@case
def u03_probes_open_fails():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    open_screen(rig, tx, 1)
    go(rig, M_KCHK, KEY_OK)
    want(tx.take(), 'Calibrate probes', 'Tips apart, touching nothing')
    go(rig, M_KRUN, KEY_DOWN, KEY_OK)
    rig.run(0.5)
    check(rig.rd(V_CAL_TYPE) == 11 and rig.rd(OWN_CAL + CAO_QUICK) == 1 and rig.rd(V_PROBES) == 1,
          'type %d quick %d probes %d' % (rig.rd(V_CAL_TYPE), rig.rd(OWN_CAL + CAO_QUICK), rig.rd(V_PROBES)))
    want(tx.take(), 'Open calibration', 'Hands away from the tips')
    rig.meas.write(rig.m, TIM1_CTRL1 + 8, 4, 0)   # no more samples (test_own_cal c03): the stall fail
    rig.meas.write(rig.m, TIM1_CTRL1, 4, 0)
    wait_mode(rig, M_KFAIL, 10.0)
    rig.run(0.2)
    want(tx.take(), 'Not finished', 'No readings came in', 'Point 1 of 16', 'Try again')
    go(rig, M_KCHK, KEY_RIGHT, KEY_OK)            # Back
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    tap(rig, KEY_OK, 1200)
    left(rig)


@case
def u09_open_is_stored():
    """An Open right after the dialog's idle passes held type 0 (short): swept to the end, stored as an open (1.02.79)."""
    rig = new_rig(5e7)
    tx = Texts(rig)
    open_screen(rig, tx, 1)
    go(rig, M_KCHK, KEY_OK)
    row = lambda typ: struct.unpack('<f', bytes(rig.m.uc.mem_read(0x20000B20 + 0x90 * 2 + 4 * typ, 4)))[0]   # 1 kHz, 0.1 V
    short0 = row(0)
    go(rig, M_KRUN, KEY_DOWN, KEY_OK)
    rig.run(0.5)
    check(rig.rd(V_CAL_TYPE) == 11 and rig.rd(OWN_CAL + 0x3C) == 11, 'type %d, recorded %d'
          % (rig.rd(V_CAL_TYPE), rig.rd(OWN_CAL + 0x3C)))
    end = rig.m.run_for(seconds=120.0, until=lambda mm: rig.rd(V_CAL_RUN) == 0)
    rig.run(0.5)
    check(end is None and rig.rd(OWN_CAL + 0x24) == 0 and mode(rig) != M_KFAIL,
          'not stored: end %r why %d point %d mode %d' % (end, rig.rd(OWN_CAL + 0x24), rig.rd(OWN_CAL + 0x20), mode(rig)))
    check(row(11) > 1e7 and row(0) == short0, 'open entry %g, short %g (was %g)' % (row(11), row(0), short0))


@case
def u04_steps_done():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    open_screen(rig, tx)
    go(rig, M_KCHK, KEY_OK)
    for step, m in ((0, M_KCHK), (1, M_KALL)):
        go(rig, M_KRUN, KEY_OK)
        check(rig.rd(V_CAL_TYPE) == (11 if step else 0), 'type %d' % rig.rd(V_CAL_TYPE))
        tx.take()
        rig.wr(OWN_CAL + 0x00, 0)                 # the sweep over, finished
        rig.wr(V_CAL_RUN, 0)
        rig.wr(V_CAL_STATUS, 2)
        rig.run(0.5)
        check(mode(rig) == m and rig.rd8(OWN_AUI + AU_KDONE) == (3 if step else 1), 'step %d: mode %d' % (step, mode(rig)))
        want(tx.take(), 'done')
    tap(rig, KEY_OK, 1200)                        # long OK: Done, not Redo
    rig.run(0.3)
    check(mode(rig) == M_MENU, 'Done: mode %d' % mode(rig))


@case
def u05_whole_meter_start_pause():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    open_screen(rig, tx, 2)
    freq0 = rig.rd(V_FREQ)
    go(rig, M_LIST, KEY_OK)
    want(tx.take(), 'You need 7 resistors', '10 Ω', '2.2 MΩ', 'Got a precision one? Use it.')
    go(rig, M_KCHKS, KEY_OK)
    want(tx.take(), 'Calibrate Kelvin clips', 'Skip')
    go(rig, M_PASK, KEY_RIGHT, KEY_OK)
    check(rig.rd(V_SCREEN) == 1, 'screen %d' % rig.rd(V_SCREEN))
    want(tx.take(), 'Resistor 1 of 7: 10 Ω', 'Ordinary', 'Tight tolerance', 'Measured', 'Pause')
    go(rig, M_CLIP, KEY_OK)
    check(rig.rd(V_FREQ) == 1000 and rig.rd(OWN_AMP + AM_REC) == 1, 'CLIP: the sweep settings not set')
    rig.run(1.5)
    want(tx.take(), 'Resistor 1 of 7', 'Clip in 10 Ω', '1.00 kΩ', 'Not 10 Ω')
    check(rig.rd(OWN_AMP + AM_ST) == 0, 'started with the wrong part')
    rig.wr(OWN_AUI + 0x70, f2u(42.3))             # (the model of the circuit reads 10 Ω as open: 47 Ω
    rig.wr(OWN_AUI + 0x74, f2u(51.7))             # and its window instead)
    rig.meas.source.value = 47.0
    wait_mode(rig, M_RUN, 8.0)
    check(rig.rd(OWN_AMP + AM_ST) != 0 and rig.rd(OWN_AMP + AM_KNOWN) == 0 and rig.rd(OWN_AMP + AM_KOPT) == 0
          and rig.rd(OWN_AUI + AU_NEW) == 0, 'RUN: AM_ST %d' % rig.rd(OWN_AMP + AM_ST))
    rig.run(1.0)
    want(tx.take(), 'Good, starting by itself', 'Warming up', 'Please keep the leads still' if ENG else 'Hands off until it is done', 'Pause')
    go(rig, M_RUN, KEY_LEFT, KEY_DOWN)            # other keys: nothing
    go(rig, M_ASKP, KEY_OK)
    want(tx.take(), 'Pause now?', 'will have to start over.')
    check(rig.rd(OWN_AMP + AM_ST) != 0, 'the question stopped it')
    go(rig, M_RUN, KEY_OK)
    tap(rig, KEY_OK)
    tap(rig, KEY_RIGHT)
    tx.take()
    tap(rig, KEY_OK)                              # Pause
    wait_mode(rig, M_PAUSED, 2.0)
    rig.run(0.2)
    want(tx.take(), 'Paused', '0 of 7 resistors are saved.', '10 Ω will start over.')
    go(rig, M_PASK, KEY_OK)                       # Resume
    go(rig, M_PAUSED, KEY_LEFT, KEY_OK)           # Pause here: nothing to lose, no question
    want(tx.take(), 'Next: 10 Ω')
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    check(rig.rd(V_FREQ) == freq0 and rig.rd(OWN_AMP + AM_REC) == 0, 'settings not back: %d Hz' % rig.rd(V_FREQ))
    tap(rig, KEY_OK, 1200)
    left(rig)


def signal(rig, what):
    """1.02.80 (owner 2026-12-22): a step is done: 3 beeps with the light green, red, green; then it stays green."""
    leds, beeps, last = [], 0, 0
    for _ in range(110):
        led, b = rig.rd(OWN_FUNC + 0x70), rig.rd(OWN_FUNC + 0x7C)
        if led and (not leds or leds[-1] != led):
            leds.append(led)
        beeps += b == 1 and last != 1
        last = b
        rig.run(0.02)
    check((leds, beeps, led, b) == ([1, 2, 1], 3, 1, 0), '%s: lights %r, %d beeps, then light %d' % (what, leds, beeps, led))


@case
def u10_done_signal():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    led = lambda: rig.rd(OWN_FUNC + 0x70)
    open_screen(rig, tx)
    go(rig, M_KCHK, KEY_OK)
    go(rig, M_KRUN, KEY_OK)
    rig.wr(OWN_CAL + 0x00, 0)                     # the sweep over, finished
    rig.wr(V_CAL_RUN, 0)
    rig.wr(V_CAL_STATUS, 2)
    signal(rig, 'short')
    go(rig, M_KRUN, KEY_OK)                       # the open starts: light off
    check(led() == 0, 'open running: light %d' % led())
    rig.wr(OWN_CAL + 0x00, 0)
    rig.wr(V_CAL_RUN, 0)
    rig.wr(V_CAL_STATUS, 2)
    signal(rig, 'open')
    tap(rig, KEY_OK, 1200)
    rig.run(0.3)
    check(mode(rig) == M_MENU and led() == 0, 'left: mode %d light %d' % (mode(rig), led()))
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_RIGHT)
    go(rig, M_LIST, KEY_OK)
    go(rig, M_KCHKS, KEY_OK)
    go(rig, M_PASK, KEY_RIGHT, KEY_OK)

    def clip():
        go(rig, M_CLIP, KEY_OK)
        rig.wr(OWN_AUI + 0x70, f2u(42.3))         # (47 Ω, as u05)
        rig.wr(OWN_AUI + 0x74, f2u(51.7))
        rig.meas.source.value = 47.0
        wait_mode(rig, M_RUN, 8.0)
        rig.run(0.1)
        check(led() == 0, 'measuring: light %d' % led())
    clip()
    rig.wr(OWN_AMP + AM_WHY, 1)             # the resistor over, kept
    rig.wr(OWN_AMP + AM_ST, 0)
    wait_mode(rig, M_DONE, 2.0)
    signal(rig, 'resistor')
    go(rig, M_PASK, KEY_OK)
    check(led() == 1, 'the next resistor asked for: light %d' % led())
    clip()


@case
def u11_leads_moved():
    """make eng: a kept resistor whose leads moved: Redo / Keep, also when all 7 are stored (no fit by itself)."""
    if not ENG:
        return
    for ends, keep in ((0, M_PASK), (7, M_ENDF)):
        rig = new_rig(1000.0)
        tx = Texts(rig)
        plant(rig, [(v, 0.0) for v in (10.0, 47.0, 1000.0, 10000.0, 120000.0, 470000.0, 2200000.0)][:ends])
        open_screen(rig, tx, 2)
        if ends:
            tap(rig, KEY_OK)
            wait_mode(rig, M_ENDF, 5.0)
            go(rig, M_REDO, KEY_RIGHT, KEY_OK)
            go(rig, M_PASK, KEY_UP, KEY_UP, KEY_OK)
        else:
            go(rig, M_LIST, KEY_OK)
            go(rig, M_KCHKS, KEY_OK)
            go(rig, M_PASK, KEY_RIGHT, KEY_OK)
        tx.take()
        go(rig, M_CLIP, KEY_OK)
        want(tx.take(), 'Please keep the leads still')
        rig.wr(OWN_AUI + 0x70, f2u(900.0))
        rig.wr(OWN_AUI + 0x74, f2u(1100.0))
        for again in (1, 0):
            wait_mode(rig, M_RUN, 8.0)
            rig.run(0.1)
            check(not rig.rd(OWN_AMP + 0x7C) & 8, 'the flag stays from the last run')
            want(tx.take(), 'Please keep the leads still')
            rig.wr(OWN_AMP + 0x7C, 8)
            rig.wr(OWN_AMP + AM_WHY, 1)
            rig.wr(OWN_AMP + AM_ST, 0)
            wait_mode(rig, M_MOVED, 2.0)
            rig.run(0.2)
            got = tx.take()
            want(got, 'The leads moved during this run.', 'Redo this resistor for best accuracy.', 'Redo', 'Keep')
            check(not any(t.startswith('Next') or 'saved' in t for t in got), 'other lines under it: %r' % got)
            if again:
                go(rig, M_CLIP, KEY_OK)
                rig.wr(OWN_AUI + 0x70, f2u(900.0))
                rig.wr(OWN_AUI + 0x74, f2u(1100.0))
        tap(rig, KEY_RIGHT)
        tap(rig, KEY_OK)
        wait_mode(rig, keep, 5.0)


@case
def u06_resume_precision():
    rig = new_rig(1000.0)
    plant(rig, [(10.0, 0.0), (47.0, 0.0), (1001.0, 1000.5)])
    tx = Texts(rig)
    open_screen(rig, tx, 2)
    go(rig, M_RESUME, KEY_OK)
    want(tx.take(), 'Welcome back', '3 of 7 resistors are saved.', 'Next: 10 kΩ', 'Resume', 'Start over', 'Exit')
    go(rig, M_ASKN, KEY_RIGHT, KEY_OK)
    want(tx.take(), 'Start over?', 'The 3 stored measurements', 'will be erased.', 'saved calibration until you press', 'Go back')
    go(rig, M_PASK, KEY_RIGHT, KEY_OK)            # straight to the first resistor
    want(tx.take(), 'Resistor 1 of 7: 10 Ω')
    check(rig.m.uc.mem_read(AMP_BASE, 4) != b'\xff' * 4, 'erased before the start')
    go(rig, M_PAUSED, KEY_UP, KEY_OK)             # Pause, Exit: nothing lost
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    go(rig, M_RESUME, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    want(tx.take(), 'Resistor 4 of 7: 10 kΩ')
    go(rig, M_PVAL, KEY_DOWN, KEY_OK)             # tight tolerance: the tolerance is chosen
    want(tx.take(), 'Tight tolerance', 'Value marked on the resistor', '▲  0.1 %  ▼')
    tap(rig, KEY_UP)
    want(tx.take(), '▲  0.05 %  ▼')
    rig.meas.source.value = 9990.0
    go(rig, M_CLIP, KEY_OK)
    want(tx.take(), 'Clip in 10.0000 kΩ')
    wait_mode(rig, M_RUN, 8.0)
    known = struct.unpack('<f', struct.pack('<I', rig.rd(OWN_AMP + AM_KNOWN)))[0]
    check(abs(known - 10000.0) < 0.01 and rig.rd(OWN_AMP + AM_KOPT) == 2, 'known %r options %d' % (known, rig.rd(OWN_AMP + AM_KOPT)))
    tap(rig, KEY_OK)
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)
    wait_mode(rig, M_PAUSED, 2.0)
    go(rig, M_PASK, KEY_OK)
    tx.take()
    go(rig, M_PVAL, KEY_UP, KEY_UP, KEY_OK)       # around over Pause to Measured
    want(tx.take(), 'Measured value', 'What did the good meter read?', 'Must be between 9 and 11 kΩ')
    go(rig, M_PVAL, KEY_LEFT, KEY_UP, KEY_UP, KEY_OK)     # 12.0000: refused
    check(rig.rd(OWN_AUI + 0x28) == 1, 'not refused')
    go(rig, M_PASK, KEY_LEFT, KEY_LEFT, KEY_OK)   # around: Back


@case
def u07_all_stored():
    rig = new_rig(1000.0)
    plant(rig, [(v, 0.0) for v in (10.0, 47.0, 1000.0, 10000.0, 120000.0, 470000.0, 2200000.0)])
    tx = Texts(rig)
    open_screen(rig, tx, 2)
    tap(rig, KEY_OK)
    wait_mode(rig, M_ENDF, 5.0)                   # no points: the fit refuses
    rig.run(0.2)
    want(tx.take(), 'Not finished', 'The 7 resistors stay saved.', 'Try again', 'Redo')
    go(rig, M_REDO, KEY_RIGHT, KEY_OK)
    want(tx.take(), 'Redo a resistor', '▲  10 Ω  ▼', 'The old one is kept until the')
    tap(rig, KEY_DOWN)                            # around: all seven = Start over
    got = tx.take()
    want(got, '▲  All seven (start over)  ▼', 'Starts again from the first one.')
    check(not any('kept until' in s for s in got), '"kept" with all seven')
    go(rig, M_ASKN, KEY_OK)
    want(tx.take(), 'Measure all 7 again?', 'The 7 stored measurements')
    tap(rig, KEY_OK)                              # Go back: the fit again
    wait_mode(rig, M_ENDF, 5.0)
    go(rig, M_REDO, KEY_RIGHT, KEY_OK)
    go(rig, M_PASK, KEY_UP, KEY_UP, KEY_OK)
    want(tx.take(), 'Resistor 3 of 7: 1 kΩ')
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 8.0)
    tap(rig, KEY_OK)
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)
    wait_mode(rig, M_REDO, 2.0)                   # paused: the old one is still there
    check(rig.rd(OWN_AUI + AU_DONE) == 0x7F, 'stored 0x%X' % rig.rd(OWN_AUI + AU_DONE))


@case
def u08_factory_mode():
    rig = new_rig(1000.0)
    tap(rig, KEY_OK, 1200)
    rig.wr(V_FACTORY, 2)
    tap(rig, KEY_DOWN)
    tap(rig, KEY_DOWN)
    tap(rig, KEY_OK)
    rig.run(0.3)
    check(mode(rig) == 0 and rig.rd(V_DIALOG) == 1, 'factory: mode %d dialog %d' % (mode(rig), rig.rd(V_DIALOG)))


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
