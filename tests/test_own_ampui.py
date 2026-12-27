#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_ampui.py - the calibration screens of our build (firmware/own/ampui.s; notes
lc1020e/notes/calibration-screens.md), emulator tests u01..u08 on the full rig of test_own_control.py
(keys pressed, main loop and the measurement path running, DutSource the part clipped in). The texts
are taken from the label calls (fn_0802285c text, fn_080228d0 format + arguments).

  u01 Settings -> Calibration: the four tabs, Exit back on item 5.
  u02 Kelvin clips: leads, checklist, Short runs (the engine, screen 1) behind the ring; a key does not stop it;
      Stop asks, Keep going goes on, Stop ends it at once with the settings back; the setting stays until the start.
  u03 Probes: the pointy set in use from the start on; an Open over a resistor is refused and says why.
  u04 Socket: the pictures; a Short and an Open that end well: done, the other next; both: Done; Redo; back by long OK.
  u05 Whole meter, nothing stored: list, clips, socket (planted as done), resistor 1: the wrong part does not start, the
      right one does; Pause asks; Pause -> PAUSED; the leads of the setting are never changed.
  u06 3 stored: Welcome back; Start over asks, the socket first (back, measured, Skip), erases nothing before the next start; Resume -> resistor
      4: tight tolerance (0.05 %) and measured (6 digits, refused outside 10 %) reach amp.s.
  u07 all 7 stored: the fit by itself (no points: not finished, why); Redo of one, of the clips, of all.
  u08 the calibration screen of factory mode is still the vendor's dialog.
  u09 the run begun, clips stored: Welcome back; clips from another day: Skip.
  u10 the signal of a step done. u11 the resistor moved: Redo / Keep. u12 Settings: Probes, three choices. u15 no noise shown.
  u18 the power key, short, is Home from everywhere.
  u19 the leads' calibration started, watched, stopped and read over USB (C_ENG 14, 15), and when it is refused.
  u16 paused after the first reference: goes on where it was; another resistor: Try again / Start over.

SHOT=folder: the screen after every step as a picture there.
Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_ampui.py [case prefixes]
"""
import binascii
import math
import os
import re
import struct
import sys

from unicorn import UC_HOOK_CODE
from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3, UC_ARM_REG_SP

from test_own_control import Ctl, check
from test_own_store import _equ, INC, GC, STORE_PAGES
from measure_model import DutSource

from test_own_control import V_SCREEN, V_MENU, OWN_CTL
V_KEY_CODE = 0x20001192
V_FREQ = 0x20001144
KEY_UP, KEY_RIGHT, KEY_OK, KEY_LEFT, KEY_DOWN = 0x02, 0x04, 0x08, 0x10, 0x20
OWN_AMP = GC['REC'] + 0x380
OWN_AUI = OWN_AMP + 0x300
OWN_CAL, CAO_QUICK = _equ('OWN_RAM', INC) + _equ('O_CAL', INC), _equ('CAO_QUICK', INC)
OWN_FUNC = 0x20018000 + 0x5DE0
AM_ST, AM_WHY, AM_REC, AM_KNOWN, AM_KOPT = 0x04, 0x08, 0x98, 0x1CC, 0x1E4
AM_FSTEP, AM_RES, AM_PZR, AU_PG, M_DIFF = 0x1C, 0x1F8, 0x200, 0xB0, 30
AU_OBJ, AU_GO, KEY_POWER, V_LEVEL, V_ROOT = 0x04, 0x20, 0x0001, 0x20001138, 0x200001D8
AU_MODE, AU_SEL, AU_NEW, AU_DONE, AU_IDX, AU_TAB, AU_KSTEP, AU_KDONE = 0x00, 0x10, 0x18, 0x24, 0x6C, 0xC0, 0xC2, 0xC3
(M_MENU, M_LIST, M_KCHK, M_KCHKN, M_KRUN, M_KASK, M_KFAIL, M_RESUME, M_ASKN, M_PASK, M_PVAL,
 M_CLIP, M_RUN, M_ASKP, M_PAUSED, M_DONE, M_FAIL, M_FIT, M_SAVING, M_END, M_ENDF, M_SAVED, M_NOSAVE,
 M_REDO, M_MOVED, M_LEADS, M_SPIC, M_SPICS, M_RESUMN) = range(1, 30)
V_CAL_TYPE, V_CAL_RUN, V_CAL_STATUS, V_DIALOG = 0x200050E0, 0x200050E4, 0x200050EC, 0x200011AC
V_PROBES, V_FACTORY = 0x2000117C, 0x200011C0

AMP_BASE, AMP_END = _equ('AMP_BASE', INC), _equ('AMP_END', INC)
AMP_PAGES = frozenset(range(AMP_BASE, AMP_END, 0x800))
TIM1_CTRL1 = 0x40012C00
CASES = []
DutSource.RS = 136.0
SHOT = os.environ.get('SHOT')
CLIP_BASE, PSRAM_FIT = _equ('CLIP_BASE', INC), _equ('PSRAM_FIT', INC)
CLIP_PAGES = frozenset(CLIP_BASE + 0x800 * k for k in range(6))
V_SBEEP, SB_WHOLE, AUI_SET = _equ('V_SBEEP', INC), _equ('SB_WHOLE', INC), _equ('AUI_SET', INC)
AS_CLIP = 5


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def clip_page(seq, short=True, opn=True, raw=lambda f, c5, c6, c8, lv, z: z):
    """A record of eng_clips.c (eng.h ne_cliprec): plain leads, 20 mohm / 50 nH, 3.5 pF; raw: what the
    chip read for it."""
    pt = lambda f, c5, c6, c8, z: (lambda q: struct.pack('<2BH4f', c5 | c6 << 3 | c8 << 6, 0, 2000, q.real, q.imag, 900., 900.))(raw(f, c5, c6, c8, .2, z))
    fs = (100, 1000) + tuple(f for f in (10000, 20000, 30000, 50000, 69231, 100000) for _ in range(5)) + (69231, 100000)
    fo = (20, 50, 100, 1000, 10000, 20000, 30000, 50000, 69231, 100000, 50000, 69231, 100000)
    p = b''.join(pt(f, 7, 0, 0, complex(.02, 2 * math.pi * f * 5e-8)) for f in fs)
    p += b''.join(pt(f, 0, 7, 3, 1 / (2j * math.pi * f * 3.5e-12)) for f in fo)
    b = struct.pack('<I2H', seq, 34 if short else 0, 13 if opn else 0) + p + struct.pack('<3f', 850., 1700., 0.) * 56
    return struct.pack('<2I', 0x34504C43, binascii.crc32(b)) + b


def new_rig(ohm=1000.0, leads=(), whole=False):
    """leads: the sets (0 clips, 1 probes, 2 socket) with a stored Short and Open; whole: the run has begun."""
    def patch(m):
        for k in leads:
            m.put(CLIP_BASE + 0x1000 * k, clip_page(1))
    rig = Ctl(source=DutSource('R', ohm), patch=patch, panel=bool(SHOT)).up()
    rig.m.app_pages = rig.m.app_pages | AMP_PAGES | STORE_PAGES | CLIP_PAGES | {0x08067000, 0x08067800}
    rig.fb, rig.nshot = [0] * (320 * 240), 0
    if whole:
        rig.wr(V_SBEEP, rig.rd(V_SBEEP) | SB_WHOLE)
    return rig


def shot(rig):
    if not SHOT:
        return
    from PIL import Image
    rig.run(0.3)
    for x1, y1, x2, y2, p in rig.m.panel.flushes:
        w = x2 - x1 + 1
        for k, v in enumerate(p):
            if x1 + k % w < 320 and y1 + k // w < 240:
                rig.fb[(y1 + k // w) * 320 + x1 + k % w] = v
    rig.m.panel.flushes[:] = []
    im = Image.new('RGB', (320, 240))
    im.putdata([((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31) for v in rig.fb])
    case_ = next(f.function for f in __import__('inspect').stack() if re.match(r'u\d\d_', f.function))
    im.save('%s/%s-%02d-m%d.png' % (SHOT, case_[:3], rig.nshot, mode(rig)))
    rig.nshot += 1


def clips_end(rig, save=2):
    """The Short / Open running is over (as eng_clips.c nk_done leaves it, without the table fit)."""
    rig.wr(PSRAM_FIT + 12, 1)
    rig.wr(PSRAM_FIT + 32, save)
    rig.wr(GC['LOCK'], 0)
    rig.wr(OWN_AMP + AM_WHY, 33)
    rig.wr(OWN_AMP + AM_ST, 0)
    rig.run(0.5)
    shot(rig)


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
    check(rig.rd(V_MENU) == 5, 'item %d, expected Calibration' % rig.rd(V_MENU))
    tx.take()
    tap(rig, KEY_OK)
    rig.run(0.3)
    check(mode(rig) == M_MENU, 'Calibration: mode %d' % mode(rig))
    for _ in range(4):                           # (the one marked last time is marked again)
        if rig.rd8(OWN_AUI + AU_TAB) == tab:
            break
        tap(rig, KEY_RIGHT)
    check(rig.rd8(OWN_AUI + AU_TAB) == tab, 'tab %d' % rig.rd8(OWN_AUI + AU_TAB))


def go(rig, m, *keys):
    """The keys, then the mode expected."""
    for k in keys:
        tap(rig, k)
    if mode(rig) != m:
        rig.m.run_for(seconds=3.0, until=lambda mm: mode(rig) == m)
    rig.run(0.2)
    check(mode(rig) == m, 'mode %d after %r, expected %d' % (mode(rig), keys, m))
    shot(rig)


def back(rig, m):
    """Long OK: one screen back."""
    tap(rig, KEY_OK, 1200)
    go(rig, m)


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
    want(tx.take(), 'Calibration', 'Clips', 'Probes', 'Socket', 'Whole meter', 'Removes the error that the clips and',
         'about 5 min', 'Unplug USB, run it on battery', 'Exit')
    shot(rig)
    for t in ('Removes the error that the probes', "own socket. For parts you push", 'Need 7 resistors, each within 10 %:'):
        tap(rig, KEY_RIGHT)
        want(tx.take(), t)
        shot(rig)
    tap(rig, KEY_RIGHT)                           # around
    check(rig.rd8(OWN_AUI + AU_TAB) == 0, 'tab %d' % rig.rd8(OWN_AUI + AU_TAB))
    st = lambda: (rig.rd(OWN_AUI + AU_SEL), rig.rd8(OWN_AUI + AU_TAB))
    for key, sel in ((KEY_UP, 0), (KEY_DOWN, 1), (KEY_DOWN, 1), (KEY_LEFT, 1), (KEY_RIGHT, 1), (KEY_UP, 0), (KEY_DOWN, 1)):     # 0 the calibrations, 1 Exit
        tap(rig, key)
        check(st() == (sel, 0), 'key %#x: selection, tab %r, want (%d, 0)' % (key, st(), sel))
    tap(rig, KEY_OK)                              # Exit
    left(rig)
    tap(rig, KEY_UP)                              # the menu goes on working
    check(rig.rd(V_MENU) == 9, 'item %d' % rig.rd(V_MENU))


@case
def u02_kelvin_short_stop():
    rig = new_rig(0.02)
    tx = Texts(rig)
    rig.wr(V_PROBES, 2)
    open_screen(rig, tx)
    freq0 = rig.rd(V_FREQ)
    go(rig, M_LEADS, KEY_OK)
    want(tx.take(), 'Calibrate Kelvin clips', 'Twist the leads. Use a rubber band', 'to keep them in a fixed orientation', 'Next', 'Exit')
    go(rig, M_KCHK, KEY_OK)
    seen = tx.take()
    want(seen, 'Calibrate Kelvin clips', 'Both clips on one bare wire')
    check(not any(w in ('to do', 'done') for w in seen), 'a mark before anything is done: %r' % (seen,))
    check(rig.rd(V_PROBES) == 2, 'the setting changed before the start')
    back(rig, M_LEADS)
    back(rig, M_MENU)
    go(rig, M_LEADS, KEY_OK)
    go(rig, M_KCHK, KEY_OK)
    tx.take()
    go(rig, M_KRUN, KEY_OK)
    rig.run(1.0)
    check(rig.rd(OWN_AMP + AM_ST) == AS_CLIP and rig.rd(PSRAM_FIT + 4) == 0 and rig.rd(V_PROBES) == 0 and rig.rd(V_SCREEN) == 1,
          'state %d open %d probes %d' % (rig.rd(OWN_AMP + AM_ST), rig.rd(PSRAM_FIT + 4), rig.rd(V_PROBES)))
    want(tx.take(), 'Short calibration', 'Point 1 of 62', '100 Hz at 1100 mV', 'Reading now', 'Please keep your hands away', 'Stop')
    go(rig, M_KRUN, KEY_LEFT, KEY_UP)             # other keys: nothing
    go(rig, M_KASK, KEY_OK)
    want(tx.take(), 'Stop the calibration?', 'will be lost.', 'Your old calibration stays.')
    check(rig.rd(OWN_AMP + AM_ST) == AS_CLIP, 'the question stopped it')
    go(rig, M_KRUN, KEY_OK)                       # Keep going
    go(rig, M_KCHK, KEY_OK, KEY_RIGHT, KEY_OK)    # Stop
    check(rig.rd(OWN_AMP + AM_ST) == 0 and rig.rd(V_FREQ) == freq0, 'not stopped, or %d Hz' % rig.rd(V_FREQ))
    go(rig, M_KRUN, KEY_OK)                       # and it starts again
    rig.run(0.5)
    check(rig.rd(OWN_AMP + AM_ST) == AS_CLIP, 'no second start')
    back(rig, M_KASK)                             # long OK: the question, not the stop
    check(rig.rd(OWN_AMP + AM_ST) == AS_CLIP, 'long OK stopped it')
    back(rig, M_KRUN)


@case
def u03_probes_open_fails():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    open_screen(rig, tx, 1)
    go(rig, M_KCHK, KEY_OK)
    want(tx.take(), 'Calibrate probes', 'Tips apart, touching nothing')
    go(rig, M_KRUN, KEY_DOWN, KEY_OK)
    check(rig.rd(PSRAM_FIT + 4) == 1 and rig.rd(V_PROBES) == 1, 'open %d probes %d' % (rig.rd(PSRAM_FIT + 4), rig.rd(V_PROBES)))
    want(tx.take(), 'Open calibration', 'Please keep your hands away')
    wait_mode(rig, M_KFAIL, 20.0)
    rig.run(0.2)
    shot(rig)
    want(tx.take(), 'Not finished', 'Something is still connected', 'Your old calibration stays.', 'Try again')
    go(rig, M_KCHK, KEY_RIGHT, KEY_OK)            # Back
    tx.take()
    go(rig, M_KRUN, KEY_UP, KEY_OK)               # the Short: 1 kohm is none
    wait_mode(rig, M_KFAIL, 20.0)
    rig.run(0.2)
    want(tx.take(), 'That is not a Short')
    back(rig, M_KCHK)
    back(rig, M_MENU)
    tap(rig, KEY_OK, 1200)
    left(rig)


@case
def u04_socket():
    rig = new_rig(0.02)
    tx = Texts(rig)
    open_screen(rig, tx, 2)
    go(rig, M_SPIC, KEY_OK)
    want(tx.take(), 'Calibrate socket', 'Push the U plate into HCUR and LCUR', 'all the way in, nothing in GUARD', 'Start', 'Exit')
    for step, m in ((0, M_SPIC), (1, M_KCHK)):
        go(rig, M_KRUN, KEY_OK)
        check(rig.rd(PSRAM_FIT + 4) == step and rig.rd(V_PROBES) == 2 and rig.rd8(OWN_AUI + AUI_SET) == 3, 'step %d not running' % step)
        want(tx.take(), 'Please keep your hands away')
        clips_end(rig)
        check(mode(rig) == m and rig.rd8(OWN_AUI + AU_KDONE) == (3 if step else 1), 'step %d: mode %d' % (step, mode(rig)))
        want(tx.take(), *(('Take the U plate out', 'leave all the slots empty') if not step else ('U plate in HCUR and LCUR', 'Slots empty', 'done', 'Both done and saved', 'Done', 'Exit')))
    check(rig.rd(OWN_AUI + AU_SEL) == 2, 'both done: %d chosen, not Done' % rig.rd(OWN_AUI + AU_SEL))
    go(rig, M_SPIC, KEY_UP, KEY_OK)               # the Open again: its picture first
    want(tx.take(), 'Take the U plate out')
    back(rig, M_SPIC)                             # the Short
    want(tx.take(), 'Push the U plate into HCUR and LCUR')
    back(rig, M_MENU)


@case
def u05_whole_meter_start_pause():
    rig = new_rig(1200.0, leads=(0, 2))
    tx = Texts(rig)
    rig.wr(V_PROBES, 1)
    open_screen(rig, tx, 3)
    freq0 = rig.rd(V_FREQ)
    go(rig, M_LEADS, KEY_OK)                      # (the clips and the socket are from another day)
    want(tx.take(), 'Step 1 of 3: Kelvin clips')
    go(rig, M_KCHKN, KEY_OK)
    want(tx.take(), 'Next', 'Exit', 'done')
    back(rig, M_LEADS)
    back(rig, M_MENU)                             # (not begun yet)
    go(rig, M_LEADS, KEY_OK)
    go(rig, M_KCHKN, KEY_OK)
    tx.take()
    go(rig, M_SPICS, KEY_DOWN, KEY_DOWN, KEY_OK)  # Next: what is stored stays
    want(tx.take(), 'Step 2 of 3: Socket', 'Unplug the clips, then push', 'the U plate into HCUR and LCUR', 'Skip')
    back(rig, M_KCHKN)                            # back to the clips, on Next
    want(tx.take(), 'Step 1 of 3: Kelvin clips')
    go(rig, M_SPICS, KEY_OK)
    go(rig, M_LIST, KEY_RIGHT, KEY_OK)            # Skip: the list once, right after the socket
    want(tx.take(), 'Step 3 of 3: 7 resistors', '10 Ω', '2.2 MΩ', 'They go into the socket, one at a time')
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    go(rig, M_RESUMN, KEY_OK)
    got = tx.take()
    want(got, 'Welcome back', 'Clips and socket are done.', 'Next: 10 Ω', 'Resume', 'Exit')
    check('Start over' not in got, 'Start over with no resistor stored')
    go(rig, M_PASK, KEY_OK)
    check(rig.rd(V_SCREEN) == 1 and rig.rd8(OWN_AUI + AUI_SET) == 3, 'screen %d, leads %d' % (rig.rd(V_SCREEN), rig.rd8(OWN_AUI + AUI_SET)))
    want(tx.take(), 'Resistor 1 of 7', '10 Ω', 'Ordinary', 'Tight tolerance', 'Measured', 'Pause')
    go(rig, M_CLIP, KEY_OK)
    check(rig.rd(V_FREQ) == 1000 and rig.rd(OWN_AMP + AM_REC) == 1, 'CLIP: the sweep settings not set')
    rig.run(1.5)
    want(tx.take(), 'Resistor 1 of 7', '10 Ω', 'Not 10 Ω: it reads 1.20 kΩ', 'Push in the 10 Ω one')
    shot(rig)
    check(rig.rd(OWN_AMP + AM_ST) == 0, 'started with the wrong part')
    rig.meas.source.value = 5e8
    rig.run(3.0)
    want(tx.take(), 'Push its leads into HCUR and LCUR', 'Take your time, it waits')
    shot(rig)
    rig.meas.source.value = 10.0
    end = rig.m.run_for(seconds=8.0, until=lambda mm: any(t.startswith('Starting') for t in tx.log))
    shot(rig)
    for part in (5e8, 10.1):                      # contact made and broken, moved by 1 %: the 5 s start over
        rig.run(3.5)
        check(mode(rig) == M_CLIP, 'started too early')
        rig.meas.source.value = part
        rig.run(1.0)
        rig.meas.source.value = part if part < 11 else 10.0
    rig.run(1.5)
    check(mode(rig) == M_CLIP, 'started too early after a jump')
    wait_mode(rig, M_RUN, 14.0)
    check(rig.rd(OWN_AMP + AM_ST) != 0 and rig.rd(OWN_AMP + AM_KNOWN) == 0 and rig.rd(OWN_AMP + AM_KOPT) == 0
          and rig.rd(OWN_AUI + AU_NEW) == 0, 'RUN: AM_ST %d' % rig.rd(OWN_AMP + AM_ST))
    rig.run(1.0)
    want(tx.take(), 'Starting in 5 s, reads 10.0 Ω', 'Please let go and keep it still', 'Warming up', 'Please keep your hands away', 'Pause')
    go(rig, M_RUN, KEY_LEFT, KEY_DOWN)            # other keys: nothing
    go(rig, M_ASKP, KEY_OK)
    want(tx.take(), 'Pause now?', 'will have to start over.')
    check(rig.rd(OWN_AMP + AM_ST) != 0, 'the question stopped it')
    go(rig, M_RUN, KEY_OK)
    back(rig, M_ASKP)
    tap(rig, KEY_RIGHT)
    tx.take()
    tap(rig, KEY_OK)                              # Pause
    wait_mode(rig, M_PAUSED, 2.0)
    rig.run(0.2)
    shot(rig)
    want(tx.take(), 'Paused', '0 of 7 resistors are saved.', '10 Ω will start over.')
    go(rig, M_PASK, KEY_OK)                       # Resume: no list again
    go(rig, M_PAUSED, KEY_LEFT, KEY_OK)           # Pause here: nothing to lose, no question
    want(tx.take(), 'Next: 10 Ω')
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    check(rig.rd(V_FREQ) == freq0 and rig.rd(OWN_AMP + AM_REC) == 0, 'settings not back: %d Hz' % rig.rd(V_FREQ))
    check(rig.rd(V_PROBES) == 1 and rig.rd8(OWN_AUI + AUI_SET) == 0, 'the setting: %d, screen %d' % (rig.rd(V_PROBES), rig.rd8(OWN_AUI + AUI_SET)))
    tap(rig, KEY_OK, 1200)
    left(rig)


@case
def u13_steady_wait():
    """The start of a resistor: only after 5 s in a row steady; a lost contact or a jump starts the 5 s over."""
    rig = new_rig(5e8, leads=(0, 2), whole=True)
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    rig.run(1.0)

    def until_run(limit):
        t = 0.0
        while mode(rig) == M_CLIP and t < limit:
            rig.run(0.1)
            t += 0.1
        return t

    for _ in range(3):                            # pushing it in: contact for 2 s, lost for 1 s
        rig.meas.source.value = 10.0
        t = until_run(2.0)
        check(mode(rig) == M_CLIP, 'started %.1f s after a first contact' % t)
        rig.meas.source.value = 5e8
        rig.run(1.0)
    rig.meas.source.value = 10.0
    until_run(3.5)
    check(mode(rig) == M_CLIP, 'started within 3.5 s')
    rig.meas.source.value = 10.1                  # moved by 1 %
    t = until_run(12.0)
    print('   started %.1f s after the last change' % t, flush=True)
    check(5.0 <= t <= 8.0 and mode(rig) == M_RUN, 'started %.1f s after the last change, mode %d' % (t, mode(rig)))


@case
def u15_no_noise_shown():
    """The calibration shows no noise (owner 2026-12-25): a part that drifts slowly (30 ppm a second, no jump) starts after its 5 s, and no
    screen of the run says ppm."""
    rig = new_rig(5e8, leads=(0, 2), whole=True)
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    rig.run(1.0)
    for k in range(120):
        rig.meas.source.value = 10.0 * (1 + 3e-6 * k)
        rig.run(0.1)
        if mode(rig) == M_RUN:
            break
    check(mode(rig) == M_RUN and k > 45, 'mode %d after %.1f s' % (mode(rig), k / 10))
    rig.run(6.0)
    shot(rig)
    bad = [t for t in tx.take() if 'ppm' in t or 'oise' in t]
    check(not bad, 'noise shown: %r' % bad[:3])


@case
def u16_pause_goes_on():
    """Paused after the first reference: it goes on where it was, with the value typed in; another resistor: Try again / Start over."""
    rig = new_rig(10.0, leads=(0, 2), whole=True)
    tx = Texts(rig)

    def pause(after):
        rig.m.run_for(seconds=400.0, until=lambda mm: after() or mode(rig) != M_RUN)
        check(mode(rig) == M_RUN and after(), 'mode %d, end reason %d' % (mode(rig), rig.rd(OWN_AMP + AM_WHY)))
        tx.take()
        go(rig, M_ASKP, KEY_OK)
        want(tx.take(), 'Pause now?', 'will go on from there.')
        go(rig, M_PAUSED, KEY_RIGHT, KEY_OK)
        got = tx.take()
        check(any(re.match(r'10(\.0000)? Ω will go on from \d+ %\.', t) for t in got), 'PAUSED: %r' % got)
        want(got, 'Best leave it in the socket.')

    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_PVAL, KEY_DOWN, KEY_OK)             # tight tolerance, 0.1 %
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 14.0)
    pause(lambda: rig.rd(OWN_AMP + AM_PZR) and rig.rd(OWN_AMP + AM_FSTEP) >= 1)
    step, pg = rig.rd(OWN_AMP + AM_FSTEP), rig.rd(OWN_AUI + AU_PG)
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)            # Exit; the words of the resistor lost as by the power key
    rig.wr(OWN_AMP + AM_KNOWN, 0)
    rig.wr(OWN_AUI + AU_PG, 0)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_CLIP, KEY_OK)                       # Resume: no questions about it again
    wait_mode(rig, M_RUN, 14.0)
    rig.run(1.0)
    want(tx.take(), 'Still the same?')
    check(rig.rd(OWN_AUI + AU_PG) == pg, 'progress %d, was %d' % (rig.rd(OWN_AUI + AU_PG), pg))
    known = struct.unpack('<f', struct.pack('<I', rig.rd(OWN_AMP + AM_KNOWN)))[0]
    check(abs(known - 10.0) < 1e-4 and rig.rd(OWN_AMP + AM_KOPT) == 1, 'known %r options %d' % (known, rig.rd(OWN_AMP + AM_KOPT)))
    pause(lambda: rig.rd(OWN_AMP + AM_RES) == 0 and rig.rd(OWN_AMP + AM_FSTEP) == step and rig.rd(OWN_AMP + AM_ST) == 3)
    rig.meas.source.value = 10.05
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 14.0)
    wait_mode(rig, M_DIFF, 400.0)
    rig.run(0.3)
    shot(rig)
    want(tx.take(), '10.0000 Ω reads different', 'Not the same as before the pause', 'Try again', 'Start over', 'Exit')
    rig.meas.source.value = 10.0
    go(rig, M_CLIP, KEY_OK)                       # Try again, now the right one
    wait_mode(rig, M_RUN, 14.0)
    rig.m.run_for(seconds=400.0, until=lambda mm: rig.rd(OWN_AMP + AM_RES) == 0 or mode(rig) != M_RUN)
    check(mode(rig) == M_RUN and rig.rd(OWN_AMP + AM_FSTEP) == step, 'the same one: mode %d step %d' % (mode(rig), rig.rd(OWN_AMP + AM_FSTEP)))
    pause(lambda: rig.rd(OWN_AMP + AM_ST) == 3)
    rig.meas.source.value = 10.05
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_DIFF, 420.0)
    go(rig, M_PASK, KEY_RIGHT, KEY_OK)            # Start over: from its kind, nothing held
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 14.0)
    check(rig.rd(OWN_AMP + AM_RES) == 0 and rig.rd(OWN_AMP + AM_KNOWN) == 0, 'not from the start')


@case
def u14_first_reading():
    """The run's first reading is taken, also with the noise of the real current amplifier (ADC3; owner's meter 2026-12-24: 'The resistor
    moved' each time, with a good 10.005 Ohm)."""
    rig = new_rig(10.0, leads=(0, 2), whole=True)
    rnd = __import__('random').Random(1)
    rig.meas.source.adc3 = lambda path, times: [2024 + rnd.choice((-45, 45, 0, 0)) for _ in times]
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 14.0)
    rig.m.run_for(seconds=150.0, until=lambda mm: rig.rd(OWN_AMP + 0x200) != 0 or rig.rd(OWN_AMP + AM_ST) == 0)
    check(rig.rd(OWN_AMP + 0x200) != 0, 'no first reading: end reason %d' % rig.rd(OWN_AMP + 0x08))


@case
def u09_begun():
    rig = new_rig(1000.0, leads=(0,), whole=True)
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    want(tx.take(), 'Welcome back', 'Kelvin clips are done.', 'Next: Socket', 'Resume', 'Exit')
    go(rig, M_SPIC, KEY_OK)                       # not stored: no Skip
    want(tx.take(), 'Step 2 of 3: Socket')
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)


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
    rig = new_rig(0.02, leads=(0, 1, 2), whole=True)       # (over() stores nothing: Done asks for what is stored)
    tx = Texts(rig)
    led = lambda: rig.rd(OWN_FUNC + 0x70)

    def over():
        rig.wr(PSRAM_FIT + 12, 1)
        rig.wr(PSRAM_FIT + 32, 2)
        rig.wr(GC['LOCK'], 0)
        rig.wr(OWN_AMP + AM_WHY, 33)
        rig.wr(OWN_AMP + AM_ST, 0)
    open_screen(rig, tx, 1)
    go(rig, M_KCHK, KEY_OK)
    go(rig, M_KRUN, KEY_OK)
    over()
    signal(rig, 'short')
    go(rig, M_KRUN, KEY_OK)                       # the open starts: light off
    check(led() == 0, 'open running: light %d' % led())
    over()
    signal(rig, 'open')
    go(rig, M_MENU, KEY_OK)
    check(led() == 0, 'left: light %d' % led())
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_RIGHT)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    rig.meas.source.value = 10.0
    wait_mode(rig, M_RUN, 18.0)
    rig.run(0.1)
    check(led() == 0, 'measuring: light %d' % led())
    tx.take()
    rig.wr(OWN_AMP + AM_WHY, 1)             # the resistor over, kept
    rig.wr(OWN_AMP + AM_ST, 0)
    wait_mode(rig, M_DONE, 2.0)
    signal(rig, 'resistor')
    shot(rig)
    want(tx.take(), '10 Ω done', 'Take it out of the socket.')
    go(rig, M_PASK, KEY_OK)
    check(led() == 1, 'the next resistor asked for: light %d' % led())


@case
def u11_moved():
    """A kept resistor that moved: Redo / Keep, also when all 7 are stored (no fit by itself)."""
    for ends, keep in ((0, M_PASK), (7, M_ENDF)):
        rig = new_rig(1000.0, leads=(0, 2), whole=True)
        tx = Texts(rig)
        plant(rig, [(v, 0.0) for v in (10.0, 47.0, 1000.0, 10000.0, 120000.0, 470000.0, 2200000.0)][:ends])
        open_screen(rig, tx, 3)
        if ends:
            tap(rig, KEY_OK)
            wait_mode(rig, M_ENDF, 5.0)
            go(rig, M_REDO, KEY_RIGHT, KEY_OK)
            go(rig, M_PASK, KEY_UP, KEY_UP, KEY_OK)
        else:
            go(rig, M_RESUMN, KEY_OK)
            go(rig, M_PASK, KEY_OK)
        go(rig, M_CLIP, KEY_OK)
        for again in (1, 0):
            rig.wr(OWN_AUI + 0x70, f2u(900.0))
            rig.wr(OWN_AUI + 0x74, f2u(1100.0))
            wait_mode(rig, M_RUN, 18.0)
            rig.run(0.1)
            check(not rig.rd(OWN_AMP + 0x7C) & 8, 'the flag stays from the last run')
            tx.take()
            rig.wr(OWN_AMP + 0x7C, 8)
            rig.wr(OWN_AMP + AM_WHY, 1)
            rig.wr(OWN_AMP + AM_ST, 0)
            wait_mode(rig, M_MOVED, 2.0)
            rig.run(0.2)
            shot(rig)
            got = tx.take()
            want(got, 'The resistor moved during this run.', 'Redo this one for best accuracy.', 'Redo', 'Keep')
            check(not any(t.startswith('Next') or 'saved' in t for t in got), 'other lines under it: %r' % got)
            if again:
                go(rig, M_CLIP, KEY_OK)
        tap(rig, KEY_RIGHT)
        tap(rig, KEY_OK)
        wait_mode(rig, keep, 5.0)


@case
def u17_starts_over_once():
    """Owner 2026-12-25: a resistor whose reading wandered starts over by itself, once; the second time, or when it cannot start within a
    minute, or for another reason, it is not kept: one long beep, the light red until the next one measures or the screen is left."""
    rig = new_rig(1000.0, leads=(0, 2), whole=True)
    tx = Texts(rig)

    def ends(why):
        rig.run(0.5)
        tx.take()
        rig.wr(OWN_AMP + AM_WHY, why)
        rig.wr(OWN_AMP + AM_ST, 0)

    def lost(what, wait=2.0):
        wait_mode(rig, M_FAIL, wait)
        on = 0
        for _ in range(60):
            b = rig.rd(OWN_FUNC + 0x7C)
            on += b == 1
            rig.run(0.02)
        led = rig.rd(OWN_FUNC + 0x70)
        check(led == 2 and 45 <= on <= 55 and b == 0, '%s: light %d, beep %.2f s, still %d' % (what, led, on * 0.02, b))
        shot(rig)

    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    rig.meas.source.value = 10.0
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 18.0)
    ends(17)
    wait_mode(rig, M_CLIP, 2.0)                   # by itself, no signal
    check(rig.rd(OWN_FUNC + 0x7C) == 0 and rig.rd(OWN_FUNC + 0x70) == 0, 'a signal at the start over')
    wait_mode(rig, M_RUN, 18.0)
    want(tx.take(), 'It was not steady: starts over')
    check(rig.rd(OWN_AMP + AM_FSTEP) == 0 and rig.rd(OWN_AMP + AM_ST) == 1, 'not from its beginning')
    ends(17)
    lost('the second time')
    want(tx.take(), 'The reading did not stay steady', 'Try again')
    go(rig, M_CLIP, KEY_OK)                       # Try again: counts from the beginning
    wait_mode(rig, M_RUN, 18.0)
    rig.run(0.1)
    check(rig.rd(OWN_FUNC + 0x70) == 0, 'measuring: the light stays')
    rig.meas.source.value = 5e8                   # fell out: it cannot start
    ends(17)
    wait_mode(rig, M_CLIP, 2.0)
    lost('nothing there', 65.0)
    rig.meas.source.value = 10.0
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 18.0)
    ends(5)
    lost('lost')
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    check(rig.rd(OWN_FUNC + 0x70) == 0, 'left: the light stays')


@case
def u18_power_key_is_home():
    """Owner 2026-12-25: the power key, short: the measuring screen from anywhere. A calibration step stops, a resistor keeps its place;
    held, the key still turns the meter off."""
    rig = new_rig(10.0, leads=(0, 2), whole=True)
    tx = Texts(rig)

    def home(what, wait=1.0):
        tap(rig, KEY_POWER)
        rig.m.run_for(seconds=wait, until=lambda mm: rig.rd(V_SCREEN) == 1 and mode(rig) == 0 and rig.rd(OWN_AUI + AU_GO) == 0)
        rig.run(0.3)
        got = (rig.rd(V_SCREEN), mode(rig), rig.rd(OWN_AUI + AU_GO), rig.rd(OWN_AUI + AU_OBJ), rig.rd(V_DIALOG), rig.rd(OWN_AMP + AM_ST))
        check(got == (1, 0, 0, 0, 0, 0), 'home from %s: screen, mode, switch, panel, dialog, sweep %r' % (what, got))
        check(rig.rd(V_FREQ) == f0 and rig.rd(V_LEVEL) == l0, 'home from %s: %d Hz, level 0x%X' % (what, rig.rd(V_FREQ), rig.rd(V_LEVEL)))
        shot(rig)

    rig.run(1.0)
    f0, l0 = rig.rd(V_FREQ), rig.rd(V_LEVEL)
    root = rig.rd(V_ROOT)
    home('the measuring screen')
    check(rig.rd(V_ROOT) == root, 'the measuring screen was built again')
    tap(rig, KEY_OK, 1200)
    home('the settings')
    tap(rig, KEY_OK, 1200)
    for _ in range(3):
        tap(rig, KEY_DOWN)
    tap(rig, KEY_OK)
    home('a settings row')
    tap(rig, 0x0400, 1200)
    check(rig.rd(V_SCREEN) == 2, 'not in the checker')
    home('the checker')
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_PVAL, KEY_DOWN, KEY_OK)
    home('the value of a resistor')
    tap(rig, 0x2000)                              # the keys are the measuring screen's again
    check(rig.rd(V_FREQ) != f0, 'FREQ does nothing')
    f0 = rig.rd(V_FREQ)
    open_screen(rig, tx, 0)
    go(rig, M_LEADS, KEY_OK)
    go(rig, M_KCHK, KEY_OK)
    go(rig, M_KRUN, KEY_OK)
    rig.run(1.0)
    home('a Short', 5.0)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    home('the wait for a resistor')
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 14.0)
    rig.m.run_for(seconds=400.0, until=lambda mm: (rig.rd(OWN_AMP + AM_PZR) and rig.rd(OWN_AMP + AM_FSTEP) >= 1) or mode(rig) != M_RUN)
    check(mode(rig) == M_RUN, 'mode %d' % mode(rig))
    step = rig.rd(OWN_AMP + AM_FSTEP)
    home('a resistor half done', 5.0)
    open_screen(rig, tx, 3)
    go(rig, M_RESUMN, KEY_OK)
    go(rig, M_CLIP, KEY_OK)                       # it goes on, no questions about it
    wait_mode(rig, M_RUN, 14.0)
    rig.m.run_for(seconds=400.0, until=lambda mm: rig.rd(OWN_AMP + AM_RES) == 0 or mode(rig) != M_RUN)
    check(mode(rig) == M_RUN and rig.rd(OWN_AMP + AM_FSTEP) == step, 'after home: mode %d step %d, was %d' % (mode(rig), rig.rd(OWN_AMP + AM_FSTEP), step))
    rig.press(KEY_POWER, 1500)
    rig.run(0.5)
    check(rig.rd(OWN_CTL + 4) & 0x06, 'held: not off, flags 0x%X' % rig.rd(OWN_CTL + 4))


@case
def u12_settings_probes():
    rig = new_rig(1000.0)
    tx = Texts(rig)
    tap(rig, KEY_OK, 1200)
    seen = []
    for key, to in ((KEY_RIGHT, 2), (KEY_OK, 1), (KEY_RIGHT, 0), (KEY_LEFT, 1), (KEY_LEFT, 2)):
        tx.take()
        tap(rig, key)
        rig.run(0.5)
        check(rig.rd(V_PROBES) == to, 'probes %d, want %d' % (rig.rd(V_PROBES), to))
        got = tx.take()
        want(got, ('Kelvin', 'Pointy', 'Socket')[to])
        check(not any(t.startswith(('Use ', 'CANCEL')) for t in got), 'a question: %r' % got)
    shot(rig)


@case
def u06_resume_precision():
    rig = new_rig(1000.0, leads=(0, 2))
    plant(rig, [(10.0, 0.0), (47.0, 0.0), (1001.0, 1000.5)])
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    go(rig, M_RESUME, KEY_OK)
    want(tx.take(), 'Welcome back', 'Clips and socket are done,', '3 of 7 resistors are saved.', 'Next: 10 kΩ', 'Resume', 'Start over', 'Exit')
    go(rig, M_ASKN, KEY_RIGHT, KEY_OK)
    want(tx.take(), 'Start over?', 'The 3 stored measurements', 'will be erased.', 'saved calibration until you press', 'Go back')
    go(rig, M_SPICS, KEY_RIGHT, KEY_OK)           # the socket first
    want(tx.take(), 'Step 2 of 3: Socket', 'Unplug the clips, then push', 'the U plate into HCUR and LCUR', 'Start', 'Skip', 'Exit')
    back(rig, M_RESUME)                           # one screen back: the start over is off, nothing lost
    want(tx.take(), 'Welcome back', '3 of 7 resistors are saved.', 'Next: 10 kΩ')
    check(rig.rd(OWN_AUI + AU_NEW) == 0, 'still a start over')
    go(rig, M_ASKN, KEY_RIGHT, KEY_OK)
    go(rig, M_SPICS, KEY_RIGHT, KEY_OK)
    for step, m in ((0, M_SPICS), (1, M_KCHKN)):  # measured anew
        go(rig, M_KRUN, KEY_OK)
        check(rig.rd(PSRAM_FIT + 4) == step, 'step %d not running' % step)
        clips_end(rig)
        check(mode(rig) == m, 'step %d: mode %d' % (step, mode(rig)))
    tx.take()
    go(rig, M_LIST, KEY_OK)
    want(tx.take(), 'Step 3 of 3: 7 resistors')
    go(rig, M_PASK, KEY_OK)
    want(tx.take(), 'Resistor 1 of 7', '10 Ω')
    check(rig.rd(OWN_AUI + AU_NEW) == 1 and rig.rd(OWN_AUI + AU_DONE) == 0, 'no start over any more')
    go(rig, M_MENU, KEY_UP, KEY_OK, KEY_RIGHT, KEY_OK)    # Pause, Exit
    go(rig, M_RESUME, KEY_OK)                     # nothing erased
    go(rig, M_ASKN, KEY_RIGHT, KEY_OK)
    go(rig, M_SPICS, KEY_RIGHT, KEY_OK)
    go(rig, M_LIST, KEY_RIGHT, KEY_OK)            # Skip
    go(rig, M_PASK, KEY_OK)
    want(tx.take(), 'Resistor 1 of 7', '10 Ω')
    check(rig.m.uc.mem_read(AMP_BASE, 4) != b'\xff' * 4, 'erased before the start')
    go(rig, M_PAUSED, KEY_UP, KEY_OK)             # Pause, Exit: nothing lost
    go(rig, M_MENU, KEY_RIGHT, KEY_OK)
    go(rig, M_RESUME, KEY_OK)
    go(rig, M_PASK, KEY_OK)
    want(tx.take(), 'Resistor 4 of 7', '10 kΩ')
    go(rig, M_PVAL, KEY_DOWN, KEY_OK)             # tight tolerance: the tolerance is chosen
    want(tx.take(), 'Tight tolerance', 'Value marked on the resistor', '▲  0.1 %  ▼')
    tap(rig, KEY_UP)
    want(tx.take(), '▲  0.05 %  ▼')
    rig.meas.source.value = 9990.0
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 18.0)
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
    rig = new_rig(1000.0, leads=(0, 2))
    plant(rig, [(v, 0.0) for v in (10.0, 47.0, 1000.0, 10000.0, 120000.0, 470000.0, 2200000.0)])
    tx = Texts(rig)
    open_screen(rig, tx, 3)
    tap(rig, KEY_OK)
    wait_mode(rig, M_ENDF, 5.0)                   # no points: the fit refuses
    rig.run(0.2)
    want(tx.take(), 'Not finished', 'The 7 resistors stay saved.', 'Try again', 'Redo')
    go(rig, M_REDO, KEY_RIGHT, KEY_OK)
    want(tx.take(), 'Redo a step', '▲  10 Ω  ▼', 'The old one is kept until the')
    tap(rig, KEY_DOWN)                            # around: all seven = Start over
    got = tx.take()
    want(got, '▲  All seven (start over)  ▼', 'The socket first, then all seven.')
    check(not any('kept until' in s for s in got), '"kept" with all seven')
    go(rig, M_ASKN, KEY_OK)
    want(tx.take(), 'Measure all 7 again?', 'The 7 stored measurements')
    tap(rig, KEY_OK)                              # Go back: the fit again
    wait_mode(rig, M_ENDF, 5.0)
    go(rig, M_REDO, KEY_RIGHT, KEY_OK)
    go(rig, M_PASK, KEY_UP, KEY_UP, KEY_OK)
    want(tx.take(), 'Resistor 3 of 7', '1 kΩ')
    go(rig, M_CLIP, KEY_OK)
    wait_mode(rig, M_RUN, 18.0)
    tap(rig, KEY_OK)
    tap(rig, KEY_RIGHT)
    tap(rig, KEY_OK)
    wait_mode(rig, M_REDO, 2.0)                   # paused: the old one is still there
    check(rig.rd(OWN_AUI + AU_DONE) == 0x7F, 'stored 0x%X' % rig.rd(OWN_AUI + AU_DONE))
    tx.take()
    for _ in range(5):
        tap(rig, KEY_UP)
    want(tx.take(), '▲  Kelvin clips  ▼', 'The old one is kept until the')
    go(rig, M_LEADS, KEY_OK)
    want(tx.take(), 'Step 1 of 3: Kelvin clips')
    back(rig, M_REDO)
    tap(rig, KEY_UP)
    go(rig, M_SPIC, KEY_OK)                       # the socket alone, then the fit again
    want(tx.take(), 'Step 2 of 3: Socket', 'Push the U plate into HCUR and LCUR')
    back(rig, M_REDO)


@case
def u08_factory_mode():
    rig = new_rig(1000.0)
    tap(rig, KEY_OK, 1200)
    rig.wr(V_FACTORY, 2)
    tap(rig, KEY_DOWN)
    tap(rig, KEY_OK)
    rig.run(0.3)
    check(mode(rig) == 0 and rig.rd(V_DIALOG) == 1, 'factory: mode %d dialog %d' % (mode(rig), rig.rd(V_DIALOG)))


@case
def u19_leads_over_usb():
    rig = new_rig(0.02, leads=(0,))
    tx = Texts(rig)
    S_OK, S_BAD, S_NOT, S_BUSY = 0, 2, 3, 4

    def ask(want_, *b):
        st, d = rig.ask('ENG', bytes((14,) + b))
        check(st == want_, 'C_ENG 14 %r: status %d, want %d' % (b, st, want_))
        return struct.unpack('<8B3I2HI', d) if d else None
    s = ask(S_OK, 0, 3)
    check(s[0] == 0 and s[4:7] == (3, 0, 0) and s[8:11] == (1, 0, 0), 'look: %r' % (s,))
    zy = lambda leads, f: rig.ask('ENG', struct.pack('<3Bf', 15, leads, 0, f))
    st, d = zy(0, 1000.0)
    r, x, g, b = struct.unpack('<4f', d)
    w = 2 * math.pi * 1000
    check(st == S_OK and abs(r - .02) < 1e-4 and abs(x / w - 5e-8) < 1e-9 and abs(b / w - 3.5e-12) < 2e-14 and abs(g) < b / 100,
          'the clips at 1 kHz: %d, %g ohm %g H, %g S %g F' % (st, r, x / w, g, b / w))
    check(zy(1, 1000.0)[0] == S_NOT and zy(0, 10.0)[0] == S_BAD and zy(3, 1000.0)[0] == S_BAD, 'C_ENG 15: refusals')
    ask(S_BAD, 3, 0)
    ask(S_BAD, 0, 4)
    ask(S_OK, 0, 2)                               # stop with nothing open: nothing
    check(rig.rd(OWN_AUI + AU_GO) == 0, 'a stop left something to do')
    # from the measuring screen: the clips' Short on its screen, stopped over USB
    freq0 = rig.rd(V_FREQ)
    tx.take()
    ask(S_OK, 0, 0)
    ask(S_BUSY, 0, 1)
    wait_mode(rig, M_KRUN, 3.0)
    rig.run(1.0)
    check(rig.rd(OWN_AMP + AM_ST) == AS_CLIP and rig.rd(PSRAM_FIT + 4) == 0 and rig.rd(V_SCREEN) == 1, 'not running')
    want(tx.take(), 'Short calibration', 'Stop')
    s = ask(S_OK, 0, 3)
    check(s[:3] == (1, 0, 0) and s[12] > s[11] and s[13] == 100, 'while it runs: %r' % (s,))
    ask(S_BUSY, 1, 0)
    ask(S_OK, 0, 2)
    rig.run(1.0)
    check(mode(rig) == 0 and rig.rd(OWN_AMP + AM_ST) == 0 and rig.rd(V_SCREEN) == 1 and rig.rd(V_FREQ) == freq0,
          'after the stop: mode %d state %d screen %d' % (mode(rig), rig.rd(OWN_AMP + AM_ST), rig.rd(V_SCREEN)))
    s = ask(S_OK, 0, 3)
    check(s[0] == 0 and s[8:11] == (1, 0, 0), 'after the stop: %r' % (s,))
    # from the settings (screen 3) and from the Calibration menu
    tap(rig, KEY_OK, 1200)
    check(rig.rd(V_SCREEN) == 3, 'no settings')
    ask(S_OK, 1, 0)                               # the probes' Short, over 20 mohm: runs
    wait_mode(rig, M_KRUN, 3.0)
    rig.run(0.5)
    check(rig.rd(V_PROBES) == 1 and rig.rd(OWN_AMP + AM_ST) == AS_CLIP, 'probes %d' % rig.rd(V_PROBES))
    clips_end(rig)
    s = ask(S_OK, 0, 3)
    check(mode(rig) == M_KCHK and s[:3] == (2, 1, 1), 'the Short done, the Open next: mode %d %r' % (mode(rig), s))
    ask(S_OK, 1, 1)                               # its Open over 20 mohm: refused by the measurement
    wait_mode(rig, M_KFAIL, 30.0)
    s = ask(S_OK, 0, 3)
    check(s[:4] == (3, 1, 1, 35), 'the Open over a short: %r' % (s,))
    ask(S_OK, 0, 2)
    rig.run(0.5)
    open_screen(rig, tx, 2)
    ask(S_OK, 2, 0)                               # the socket's Short from the menu
    wait_mode(rig, M_KRUN, 3.0)
    ask(S_OK, 0, 2)
    rig.run(1.0)
    check(mode(rig) == 0 and rig.rd(OWN_AMP + AM_ST) == 0, 'stopped: mode %d' % mode(rig))
    # not now: a dialog of the settings, the whole-meter run, factory mode
    tap(rig, KEY_OK, 1200)
    for _ in range(12):
        if rig.rd(V_MENU) == 6:                   # System, last
            break
        tap(rig, KEY_DOWN)
    tap(rig, KEY_OK)
    check(rig.rd(V_DIALOG) == 1, 'no dialog')
    ask(S_NOT, 0, 0)
    tap(rig, KEY_OK, 1200)
    tap(rig, KEY_OK, 1200)
    check(rig.rd(V_SCREEN) == 1, 'screen %d' % rig.rd(V_SCREEN))
    open_screen(rig, tx, 3)
    tap(rig, KEY_OK)
    rig.run(0.5)
    check(mode(rig) not in (0, M_MENU), 'the whole-meter run did not open')
    ask(S_NOT, 0, 0)
    ask(S_OK, 0, 2)
    rig.run(0.5)
    rig.wr(V_FACTORY, 2)
    ask(S_NOT, 0, 0)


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
