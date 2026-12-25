# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_level.py - the one measuring mode (v1.02.17) and the Mains setting (v1.02.18), in the emulator.

Usage (from the repository root, after `make -C firmware own`):
    PYTHONPATH=tests venv/bin/python tests/test_own_level.py [case-name-prefix ...]

Specification: firmware/own/view.s (vw_cval, vw_apply, vw_bauto, own_lowf), lang.s (item 12 "Mains" on page 1,
row 2), view.s vw_fed* / meas.s own_level_step (the custom level), save.s load_fix (bias 0 and V_SBEEP bits 3..4 cleared at load).
  Every item starts at 0.2 V with no offset (there is no IN / OUT of circuit any more).
  OFFSET (KEY 0x0100) turns the 0.5 V offset on (MANUAL while it is on) and off; a hand offset goes off by itself when the
  part comes off (a publish of a part, then one of open probes); long LEVEL (KEY 0x0800) opens the custom level.
  Mains (V_SBEEP bit 5, SB_MAINS50): the low test frequency of ELCO C is 100 Hz (60 Hz mains), 120 Hz (50 Hz).
"""

import struct
import os
import sys

import test_own_measure as M
from measure_model import DutSource

DutSource.RS = 136.0            # as the meter

V_SBEEP, V_LEVEL, V_BIAS, V_FUNC, V_FREQ = 0x20001180, 0x20001138, 0x2000113C, 0x20001148, 0x20001144
V_SCREEN, V_MENU = 0x20001168, 0x200011A8
V_RANGE = 0x2000114C
OWN_MAN = 0x2001CC40
MN_ON = OWN_MAN
LV2, B5 = 0x3E4CCCCD, 0x3F000000
SB_MAINS50 = 0x20
OWN_OCAL, OCS_LOCK, OCS_LOCKT, LOCK_ON = 0x20018000 + 0x4F00, 0x48, 0x4C, 0x01000000
MS_TICK = 0x20000480
KEY_OFFSET, KEY_LEVEL, KEY_RANGE = 0x0100, 0x0800, 0x0080
K_UP, K_DOWN, K_LEFT, K_RIGHT, K_OK = 0x0002, 0x0020, 0x0010, 0x0004, 0x0008
OWN_PICK, VW_WIN, VW_WL1, VW_WL2, VW_FED, VW_FVAL, O_TEXT = 0x20018000 + 0x4800, 0x3C, 0x40, 0x44, 0x168, 0x16C, 0x24
MENU_ROWS = 0x200058F0
CASES, fails = [], 0


def case(fn):
    CASES.append(fn)
    return fn


def check(cond, msg):
    global fails
    if not cond:
        fails += 1
        print('FAIL', msg, flush=True)
    return cond


def rd(rig, a):
    return struct.unpack('<I', bytes(rig.m.uc.mem_read(a, 4)))[0]


def wr(rig, a, v):
    rig.m.uc.mem_write(a, struct.pack('<I', v & 0xFFFFFFFF))


def f32(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


def text(rig, obj):
    """The text of a label object."""
    return bytes(rig.m.uc.mem_read(rd(rig, obj + O_TEXT), 40)).split(b'\0')[0].decode('latin-1') if obj else None


def rig_for(func, sbeep, src):
    blk = M.block_with(**{'0x%08x' % V_FUNC: func, '0x%08x' % V_SBEEP: sbeep})
    return M.own_rig(src, block=blk)


@case
def c01_c_item_02v_no_offset():
    """Func C (ELCO first) starts at 0.2 V, no offset; a block saved by 1.02.16 or older with OUT (2 << 3) or IN
    (1 << 3) loses that mode (bits 3..4 cleared at load) and still measures at 0.2 V, no offset."""
    for sbeep in (0, 2 << 3, 1 << 3):
        rig = rig_for(2, sbeep, DutSource('C', 1e-7))
        rig.run(2.5)
        got = (rd(rig, V_LEVEL), rd(rig, V_BIAS))
        check(got == (LV2, 0), 'saved %#x: level %#x bias %#x, want 0.2 V and no offset' % ((sbeep,) + got))
        check(rd(rig, V_SBEEP) >> 3 & 3 == 0, 'saved %#x: old circuit bits %#x kept' % (sbeep, rd(rig, V_SBEEP)))
        check(rd(rig, MN_ON) == 0, 'saved %#x: MANUAL on' % sbeep)
    return True


@case
def c02_offset_key():
    """OFFSET: 0.5 V on (level stays 0.2 V, MANUAL by the offset only: MN_BIAS 2), again: off and AUTO (1.02.53)."""
    rig = rig_for(2, 0, DutSource('C', 1e-7))
    rig.run(2.0)
    seen = []
    for _ in range(2):
        rig.press(KEY_OFFSET)
        rig.run(1.0)
        seen.append((rd(rig, V_BIAS), rd(rig, V_LEVEL), rd(rig, MN_ON)))
    check(seen == [(B5, LV2, 2), (0, LV2, 0)], 'OFFSET presses give %r, want [(B5, 0.2 V, 2), (0, 0.2 V, AUTO)]' % seen)
    return True


@case
def c03_custom_level_editor():
    """Long LEVEL opens the custom level window (nothing set by the hold itself); LEFT / RIGHT pick tenths / hundredths,
    UP / DOWN carry within 0.05 .. 1.10 V (0.35 V with the offset on); OK sets it (MANUAL), long OK cancels; it joins
    the LEVEL cycle; OFFSET keeps 0.35 V and lowers a level above it to 0.35 V; the field shows 2 decimals only when needed."""
    rig = M.own_rig(DutSource('R', 1000.0), block=M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV2}))    # (a capacitor: c14)
    rig.run(3.0)

    def lab(off):
        return text(rig, rd(rig, OWN_PICK + off))

    def field():
        return text(rig, rd(rig, 0x200059FC))

    def keys(*masks):
        for k in masks:
            rig.press(k)
            rig.run(0.15)

    def lvl():
        return round(f32(rd(rig, V_LEVEL)), 6)

    def hold(k, ms=1500):
        rig.press(k, ms)
        rig.run(0.3)
    before = (rd(rig, V_LEVEL), rd(rig, V_BIAS), rd(rig, MN_ON))
    hold(KEY_LEVEL, 2500)
    check((rd(rig, V_LEVEL), rd(rig, V_BIAS), rd(rig, MN_ON)) == before, 'the hold changed a setting')
    check(rd(rig, OWN_PICK + VW_FED) == 2, 'long LEVEL: the level editor is not open')
    check((lab(VW_WL1), lab(VW_WL2)) == ('0.[2]0 V', '0.05 to 1.10 V'), 'window %r / %r' % (lab(VW_WL1), lab(VW_WL2)))
    keys(K_UP, K_RIGHT, *[K_UP] * 5)
    check(lab(VW_WL1) == '0.3[5] V', 'edited %r' % lab(VW_WL1))
    keys(K_OK)
    check((lvl(), rd(rig, MN_ON), field(), rd(rig, OWN_PICK + VW_WIN)) == (0.35, 1, '0.35V', 0),
          'OK: %r' % ((lvl(), rd(rig, MN_ON), field(), rd(rig, OWN_PICK + VW_WIN)),))
    seen = []
    for _ in range(6):
        keys(KEY_LEVEL)
        seen.append((lvl(), field()))
    check(seen == [(0.6, '0.6V'), (1.0, '1.0V'), (0.1, '0.1V'), (0.2, '0.2V'), (0.35, '0.35V'), (0.6, '0.6V')], 'LEVEL cycle %r' % seen)
    hold(KEY_LEVEL)
    keys(*[K_UP] * 8)
    check(lab(VW_WL1) == '1.[1]0 V', 'upper limit %r' % lab(VW_WL1))
    keys(*[K_DOWN] * 12)
    check(lab(VW_WL1) == '0.[0]5 V', 'lower limit %r' % lab(VW_WL1))
    hold(K_OK)
    check((lvl(), rd(rig, OWN_PICK + VW_WIN)) == (0.6, 0), 'long OK did not cancel: %r' % lvl())
    keys(KEY_LEVEL, KEY_LEVEL, KEY_LEVEL, KEY_LEVEL)
    check(lvl() == 0.35, 'cancel lost the custom level: %r' % lvl())
    keys(KEY_OFFSET)
    check((rd(rig, V_BIAS), lvl()) == (B5, 0.35), 'OFFSET at 0.35 V: level %r' % lvl())
    keys(KEY_OFFSET, KEY_LEVEL)
    check((rd(rig, V_BIAS), lvl()) == (0, 0.6), 'offset off, LEVEL: level %r' % lvl())
    keys(KEY_OFFSET)
    check((rd(rig, V_BIAS), lvl()) == (B5, 0.35), 'OFFSET at 0.6 V: level %r' % lvl())
    seen = []
    for _ in range(4):
        keys(KEY_LEVEL)
        seen.append(lvl())
    check(seen == [0.1, 0.2, 0.35, 0.1], 'LEVEL cycle with the offset %r' % seen)
    hold(KEY_LEVEL)
    keys(*[K_UP] * 3)
    check((lab(VW_WL1), lab(VW_WL2)) == ('0.[3]5 V', '0.05 to 0.35 V (offset on)'), 'offset: %r / %r' % (lab(VW_WL1), lab(VW_WL2)))
    keys(K_RIGHT, K_DOWN, K_OK)
    check((lvl(), rd(rig, V_BIAS)) == (0.34, B5), 'offset: %r' % lvl())
    keys(KEY_LEVEL)
    check(lvl() == 0.35, 'the custom level is in the offset cycle: %r' % lvl())
    return True


@case
def c03b_custom_level_measures():
    """1 kohm at 0.05, 0.35, 1.0 and 1.1 V set in the window: every reading after the first two within 0.5 %."""
    for want in (5, 35, 100, 110):
        rig = rig_for(1, 0, DutSource('R', 1000.0))
        rig.run(1.5)
        rig.press(KEY_LEVEL, 1500)
        rig.run(0.2)
        wr(rig, OWN_PICK + VW_FVAL, want)
        rig.press(K_OK)
        rig.run(3.0)
        check(abs(f32(rd(rig, V_LEVEL)) - want / 100) < 1e-6, 'level %r' % f32(rd(rig, V_LEVEL)))
        pubs = rig.probe.normal()
        t0 = max(q['t'] for q in pubs) - 1.8
        z = [M.u32f(q['Z']) for q in pubs if q['t'] > t0][2:]
        check(len(z) >= 2 and all(abs(v / 1000 - 1) < 0.005 for v in z), '%.2f V: %r' % (want / 100, z[:6]))
        print('  %.2f V: %d windows, %.2f .. %.2f ohm' % (want / 100, len(z), min(z), max(z)))
    return True


@case
def c04_mains_menu():
    """Settings page 1, third row: "Mains" (item 12); RIGHT / LEFT / OK each toggle 60 Hz <-> 50 Hz (bit 5)."""
    import test_own_control as T
    rig = T.Ctl().up()
    rig.run(1.0)
    rig.press(0x0008, 1200)                          # long OK: the settings screen
    rig.run(1.5)
    check(rig.rd(V_SCREEN) == 3, 'settings screen not reached: %d' % rig.rd(V_SCREEN))
    for _ in range(16):
        if rig.rd(V_MENU) == 12:
            break
        rig.press(0x0020)
        rig.run(0.6)
    check(rig.rd(V_MENU) == 12, 'item 12 not reached: item %d' % rig.rd(V_MENU))
    lbl = lambda i: rig.rd(rig.rd(MENU_ROWS + 0x14 + 4 * i) + 0x24)
    txt = lambda a: bytes(rig.m.uc.mem_read(a, 16)).split(b'\0')[0]
    names = [txt(lbl(i)) for i in range(5)]
    check(names == [b'Probes', b'Calibration', b'Mains', b'Brightness', b'Volume'], 'page 1: %r' % names)
    shown = [not rig.rd(rig.rd(MENU_ROWS + 4 * i) + 0x1C) & 1 for i in range(5)]
    check(shown == [True] * 5, 'page 1 rows shown %r' % shown)
    seq = []
    for key in (0x0004, 0x0004, 0x0004, 0x0010, 0x0008):
        rig.press(key)
        rig.run(0.6)
        seq.append(rig.rd(V_SBEEP) >> 5 & 1)
    check(seq == [1, 0, 1, 0, 1], 'Mains steps %r, want [1, 0, 1, 0, 1]' % seq)
    print('menu: page 1 %r, steps %r' % ([txt(lbl(i)) for i in range(5)], seq))
    return True


@case
def c05_mains_low_frequency():
    """ELCO C: 100 Hz on 60 Hz mains (the default), 120 Hz on 50 Hz mains; a change of the setting moves it."""
    for sbeep, want in ((0, 100), (SB_MAINS50, 120)):
        rig = rig_for(2, sbeep, DutSource('C', 1e-5))
        rig.run(2.5)
        check(rd(rig, V_FREQ) == want, 'mains bit %#x: ELCO frequency %d, want %d' % (sbeep, rd(rig, V_FREQ), want))
    rig = rig_for(2, 0, DutSource('C', 1e-5))
    rig.run(2.5)
    wr(rig, V_SBEEP, rd(rig, V_SBEEP) | SB_MAINS50)
    rig.run(2.5)
    check(rd(rig, V_FREQ) == 120, 'setting changed to 50 Hz: frequency %d, want 120' % rd(rig, V_FREQ))
    return True


class Lifted(M.OpenGauss):
    """A 10 uF capacitor on the probes until lift[0] (s), then open probes with noise (OpenGauss)."""

    def __init__(self, lift, part=None):
        super().__init__(80.0)
        self.part, self.lift = part or DutSource('C', 1e-5), lift

    def samples(self, path, adc, channel, times):
        if times and times[0] < self.lift[0]:
            return self.part.samples(path, adc, channel, times)
        return super().samples(path, adc, channel, times)


@case
def c06_hand_offset_goes_off_when_lifted():
    """A hand offset stays on while the part is on the probes and goes to 0 when it comes off (vw_bauto)."""
    lift = [1e9]
    rig = rig_for(2, 0, Lifted(lift))
    rig.run(2.5)
    rig.press(KEY_OFFSET)
    rig.run(4.0)
    check(rd(rig, V_BIAS) == B5, 'with the part on: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    lift[0] = rig.m.now()
    rig.run(6.0)
    check(rd(rig, V_BIAS) == 0, 'after the lift: bias %#x, want 0' % rd(rig, V_BIAS))
    return True


class Phases(M.OpenGauss):
    """A part on the probes, open probes (OpenGauss) for times in [opn[0], opn[1]), and both ADC1 / ADC2
    midpoints moved by mid(t) counts (a DC transient or a channel without headroom), clipped to 0..4095."""

    def __init__(self, part):
        super().__init__(80.0)
        self.part, self.opn, self.dmid = part, [1e9, 1e9], lambda t: 0.0
        self.dadc = (1, 2)                           # the channels dmid moves

    def samples(self, path, adc, channel, times):
        if times and self.opn[0] <= times[0] < self.opn[1]:
            out = super().samples(path, adc, channel, times)
        else:
            out = self.part.samples(path, adc, channel, times)
        if adc not in self.dadc or isinstance(out, int):
            return out
        return [max(0, min(4095, int(round(v + self.dmid(t))))) for v, t in zip(out, times)]


@case
def c08_offset_kept_while_dc_unsettled():
    """v1.02.49 (owner chose B, 2026-12-20; 0.1 V lost the offset in P0): a publish that looks open does not end a
    hand offset (a) while the bias wait runs (MF_BIASP != 0: DC midpoints decaying 300 e^(-t / 1 s) counts after the
    OFFSET press) with an ADC at a rail (from 1 to 2 s after it, then the part again), (a2) but does when no ADC is: a part taken off
    before the DC has settled (1.02.80; it was ignored for up to 11 s, owner 2026-12-22); or (b) with the codes locked (OCAL_LOCK)
    while a DC midpoint is more than 600 counts off 2048 (+1700 counts, open, 2 s, long after the wait); (c) a
    real lift (open, midpoints centered) still ends it; (d) unlocked the off-center open is a lift and ends it
    within 3 s (1.02.52, owner 2026-12-20)."""
    src = Phases(DutSource('R', 1000.0))
    rig = rig_for(1, 0, src)
    rig.run(2.5)
    tb = rig.m.now()
    src.dmid = lambda t: 2040.0 if tb + 1 <= t < tb + 2 else 300.0 * M.math.exp(-(t - tb)) if t >= tb else 0.0
    src.opn[:] = [tb + 1.0, tb + 2.0]
    rig.press(KEY_OFFSET)
    rig.run(1.9)
    check(rd(rig, M.OWN_FUNC + 0x80) != 0, '(a) the bias wait (MF_BIASP) already over 1.9 s after the press')
    rig.run(6.0)
    check(rd(rig, V_BIAS) == B5, '(a) open during the bias wait: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    c = [bytes(rig.m.uc.mem_read(0x200011C0 + n, 1))[0] for n in (5, 6, 8)]     # OCAL_LOCK on the codes in use
    rig.m.uc.mem_write(0x20018000 + 0x3060 + 0x11, b'\1')                      # DTR (usb.s UO_LINE): the lock goes without it
    wr(rig, OWN_OCAL + OCS_LOCKT, rd(rig, MS_TICK))
    wr(rig, OWN_OCAL + OCS_LOCK, c[0] | c[1] << 8 | c[2] << 16 | LOCK_ON)
    t1 = rig.m.now()
    src.dadc = (2,)                                  # I only: V would clip (an overload is open, 1.02.50)
    src.dmid = lambda t: 1700.0 if t1 <= t < t1 + 2.0 else 0.0
    src.opn[:] = [t1, t1 + 2.0]
    rig.run(1.9)
    check(rd(rig, V_BIAS) == B5, '(b) locked, open with the DC off center: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    wr(rig, OWN_OCAL + OCS_LOCK, 0)
    src.opn[1] = 1e9
    rig.run(5.0)
    check(rd(rig, V_BIAS) == 0, '(c) a lift, DC centered: bias %#x, want 0' % rd(rig, V_BIAS))
    # (a2) a new rig: off 1.5 s after the press
    src = Phases(DutSource('R', 1000.0))
    rig = rig_for(1, 0, src)
    rig.run(2.5)
    tb2 = rig.m.now()
    src.dmid = lambda t: 300.0 * M.math.exp(-(t - tb2) / 2) if t >= tb2 else 0.0
    src.opn[:] = [tb2 + 1.5, 1e9]
    rig.press(KEY_OFFSET)
    rig.run(1.3)
    check(rd(rig, V_BIAS) == B5 and rd(rig, M.OWN_FUNC + 0x80) != 0, '(a2) no offset or no bias wait before the lift')
    rig.run(1.7)
    check(rd(rig, V_BIAS) == 0, '(a2) a lift in the bias wait: bias %#x, want 0' % rd(rig, V_BIAS))
    # (d) a new rig, not locked
    src = Phases(DutSource('R', 1000.0))
    rig = rig_for(1, 0, src)
    rig.run(2.5)
    rig.press(KEY_OFFSET)
    rig.run(6.0)
    check(rd(rig, V_BIAS) == B5, '(d) the offset on: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    t2 = rig.m.now()
    src.dmid = lambda t: 1700.0 if t >= t2 else 0.0
    src.opn[:] = [t2, 1e9]
    rig.run(3.0)                                     # 2.0 s after the lift
    check(rd(rig, V_BIAS) == 0, '(d) unlocked, open with the DC off center: bias %#x, want 0' % rd(rig, V_BIAS))
    return True


@case
def c09_level_and_offset_measure_again():
    """1.02.80 (owner 2026-12-22): a new level or offset shows MEASURING again (VW_BST 1) until the reading is steady (2, where the
    settle beep sounds), as a new frequency or range does."""
    rig = rig_for(1, 0, DutSource('R', 1000.0))
    bst = lambda: rd(rig, OWN_PICK + 0x18C)

    def settle(what):
        for _ in range(60):
            rig.run(0.25)
            if bst() == 2:
                return
        check(False, '%s: never ready (%d)' % (what, bst()))
    settle('start')
    for what, key in (('LEVEL', KEY_LEVEL), ('OFFSET on', KEY_OFFSET), ('OFFSET off', KEY_OFFSET)):
        rig.press(key)
        rig.run(0.2)
        check(bst() == 1, '%s: %d, want measuring' % (what, bst()))
        settle(what)
    return True


OWN_LVL, V_RES_C, V_RES_Z = 0x20018000 + 0x4D34, 0x200050BC, 0x200050C4
LV6, LV35, LV11 = 0x3F19999A, 0x3EB33333, 0x3F8CCCCD
VW_CH = OWN_PICK + 4


def amber(rig):
    return rd(rig, 0x20018000 + 0x5DE0 + 0xF4) != 0


def field(rig):
    return text(rig, rd(rig, 0x200059FC))


def watch(rig, secs, step=0.1):
    """Runs and returns the highest level put out (V_LEVEL, volts)."""
    top = 0.0
    for _ in range(int(round(secs / step))):
        rig.run(step)
        top = max(top, f32(rd(rig, V_LEVEL)))
    return top


@case
def c10_capacitor_held_at_02v():
    """1.02.83 (owner 2026-12-22): whatever the level set, a part is identified at 0.2 V. A capacitor stays there in every Func (amber
    LEVEL value); a resistor goes to the level set; open probes wait at 0.2 V."""
    for func in (1, 4, 0):
        blk = M.block_with(**{'0x%08x' % V_FUNC: func, '0x%08x' % V_LEVEL: LV6})
        rig = M.own_rig(DutSource('C', 1e-6), block=blk)
        top = watch(rig, 6.0)
        check(top < 0.21, 'Func %d, 1 uF: the level reached %.2f V' % (func, top))
        check(rd(rig, OWN_LVL + 8) & 3 == 1, 'Func %d, 1 uF: class %#x, want 1' % (func, rd(rig, OWN_LVL + 8)))
        if func != 0:                             # (Func AUTO: the finder sets the item's own 0.2 V)
            check(rd(rig, OWN_LVL) == LV6 and amber(rig), 'Func %d: set %#x amber %d' % (func, rd(rig, OWN_LVL), amber(rig)))
            check(field(rig) == '0.2V', 'Func %d: the field says %r' % (func, field(rig)))
        rig = M.own_rig(DutSource('R', 1000.0), block=blk)
        rig.run(4.0)
        check(rd(rig, V_LEVEL) == LV6 and not amber(rig), 'Func %d, 1 kohm: level %#x amber %d, want 0.6 V' % (func, rd(rig, V_LEVEL), amber(rig)))
        rig = M.own_rig(M.OpenGauss(80.0), block=blk)
        top = watch(rig, 4.0)
        check(top < 0.21 and not amber(rig), 'Func %d, open: %.2f V amber %d' % (func, top, amber(rig)))
    return True


@case
def c11_swap_part():
    """A resistor at 0.6 V, taken off (0.2 V again), then a capacitor clipped in: it never gets more than 0.2 V once the meter saw the
    probes open."""
    src = Phases(DutSource('R', 1000.0))
    rig = M.own_rig(src, block=M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV6}))
    rig.run(4.0)
    check(rd(rig, V_LEVEL) == LV6, 'resistor: %#x' % rd(rig, V_LEVEL))
    src.opn[:] = [rig.m.now(), 1e9]
    rig.run(4.0)
    check(rd(rig, V_LEVEL) == LV2, 'taken off: %#x' % rd(rig, V_LEVEL))
    rig.press(KEY_LEVEL)                           # by hand, nothing clipped in
    rig.run(1.0)
    check((field(rig), rd(rig, V_LEVEL)) == ('0.6V', LV2), 'open, LEVEL: the field says %r, in force %#x' % (field(rig), rd(rig, V_LEVEL)))
    src.part = DutSource('C', 1e-5)
    src.opn[1] = rig.m.now()
    top, seen = 0.0, []
    for _ in range(100):                          # 5 s: held, the value blinks on amber, then stays amber
        rig.run(0.05)
        top = max(top, f32(rd(rig, V_LEVEL)))
        if field(rig) == '0.2V' and (not seen or seen[-1] != amber(rig)):
            seen.append(amber(rig))
    check(top < 0.21, '10 uF clipped in: %.2f V' % top)
    check(3 <= sum(seen) <= 6 and seen[-1], 'blinking: %r' % seen)
    check(field(rig) == '0.2V', '10 uF: the field says %r' % field(rig))
    src.opn[:] = [rig.m.now(), 1e9]                 # unclipped: the level set by hand again, no amber
    rig.run(4.0)
    check((field(rig), amber(rig), rd(rig, V_LEVEL)) == ('0.6V', False, LV2), 'unclipped: %r amber %d in force %#x' % (field(rig), amber(rig), rd(rig, V_LEVEL)))
    src.part = DutSource('R', 1000.0)
    src.opn[1] = rig.m.now()
    rig.run(4.0)
    check((field(rig), amber(rig), rd(rig, V_LEVEL)) == ('0.6V', False, LV6), 'then a resistor: %r amber %d in force %#x' % (field(rig), amber(rig), rd(rig, V_LEVEL)))


@case
def c16_offset_holds_the_level():
    """Func R, 1 V set by hand: OFFSET holds it at 0.35 V (amber) and it comes back with the offset off; a capacitor with the offset: 0.35 V
    can be chosen at once, LEVEL goes on to 0.1 V before the offset has settled."""
    F1 = 0x3F800000
    rig = M.own_rig(DutSource('R', 1000.0), block=M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV6}))
    rig.run(3.0)
    rig.press(KEY_LEVEL)
    rig.run(1.0)
    check((field(rig), rd(rig, V_LEVEL)) == ('1.0V', F1), 'LEVEL: %r' % field(rig))
    rig.press(KEY_OFFSET)
    rig.run(3.0)
    check((field(rig), rd(rig, V_LEVEL), amber(rig)) == ('0.35V', LV35, True), 'offset on: %r %#x amber %d' % (field(rig), rd(rig, V_LEVEL), amber(rig)))
    rig.press(KEY_OFFSET)
    rig.run(3.0)
    check((field(rig), rd(rig, V_LEVEL), amber(rig)) == ('1.0V', F1, False), 'offset off: %r %#x amber %d' % (field(rig), rd(rig, V_LEVEL), amber(rig)))
    for func in (1, 2):
        rig = M.own_rig(DutSource('C', 1e-6), block=M.block_with(**{'0x%08x' % V_FUNC: func, '0x%08x' % V_LEVEL: LV2}))
        rig.run(3.0)
        rig.press(KEY_OFFSET)
        rig.run(0.2)
        got = []
        for _ in range(3):
            rig.press(KEY_LEVEL)
            rig.run(0.2)
            got.append(field(rig))
            check(rd(rig, M.OWN_FUNC + 0x80) == 0 or f32(rd(rig, V_LEVEL)) < 0.21, 'Func %d: %#x before the offset settled' % (func, rd(rig, V_LEVEL)))
        check(got == ['0.35V', '0.1V', '0.2V'], 'Func %d, offset on: LEVEL %r' % (func, got))
    return True


@case
def c17_overload_in_the_locked_range():
    """1.02.88: Func Z on AUTO, 4.7 kohm, 1 V: too much for the range the meter had locked at 0.2 V: it ranges again (a reading, not ----).
    Then a capacitor swapped in quickly reads too (it overloaded the resistor's range for good: 0L)."""
    DutSource.RS = 136.0
    try:
        src = Phases(DutSource('R', 4683.0))
        rig = rig_for(4, 0, src)
        rig.run(4.0)
        for _ in range(2):
            rig.press(KEY_LEVEL)
            rig.run(1.5)
        rig.run(1.0)
        check(rd(rig, OWN_LVL) == 0x3F800000 and abs(f32(rd(rig, V_RES_Z)) / 4683.0 - 1) < 0.02, '1 V: |Z| %g' % f32(rd(rig, V_RES_Z)))
        src.opn[:] = [rig.m.now(), 1e9]
        rig.run(2.0)
        src.part = DutSource('C', 1e-6)
        src.opn[1] = rig.m.now()
        rig.run(3.0)
        z = f32(rd(rig, V_RES_Z)) * 2 * 3.14159265 * rd(rig, V_FREQ) * 1e-6
        check(abs(z - 1) < 0.03, 'the capacitor: |Z| w C = %g' % z)
    finally:
        DutSource.RS = 0.0


@case
def c20_level_by_hand_frees_the_range():
    """Func R on AUTO: the range the meter locked at 0.2 V does not stay when LEVEL is raised by hand (0L before): 100 ohm, 4.7 k and
    47 k read at 0.6 and 1 V, MANUAL is on."""
    for ohm in (100.0, 4683.0, 47000.0):
        rig = rig_for(1, 0, DutSource('R', ohm))
        rig.run(5.0)
        check(rd(rig, V_RANGE) != 0 and rd(rig, MN_ON) == 0, '%g ohm: not locked: range %d, manual %d' % (ohm, rd(rig, V_RANGE), rd(rig, MN_ON)))
        for level in (0.6, 1.0):
            rig.press(KEY_LEVEL)
            rig.run(3.0)
            r = f32(rd(rig, 0x200050B8))
            check(abs(f32(rd(rig, OWN_LVL)) - level) < 1e-6 and rd(rig, V_RANGE) == 0 and rd(rig, MN_ON) == 1 and abs(r / ohm - 1) < 0.02,
                  '%g ohm at %.1f V: level %g, range %d, manual %d, R %g' % (ohm, level, f32(rd(rig, OWN_LVL)), rd(rig, V_RANGE), rd(rig, MN_ON), r))


@case
def c12_offset_order():
    """A capacitor with the offset: 0.35 V only once the offset has settled (MF_BIASP 0); offset off: 0.2 V in the same restart; off
    and on again quickly: 0.2 V until it has settled again."""
    rig = M.own_rig(DutSource('C', 1e-6), block=M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV6}))
    rig.run(4.0)
    rig.press(KEY_OFFSET)
    early = settled = False
    for _ in range(200):
        rig.run(0.1)
        hi = f32(rd(rig, V_LEVEL)) > 0.21
        early |= hi and not settled and rd(rig, M.OWN_FUNC + 0x80) != 0
        settled |= hi
        if settled:
            break
    check(settled and not early, 'offset on: raised %d, before it settled %d' % (settled, early))
    check(rd(rig, V_LEVEL) == LV35, 'offset on: %#x, want 0.35 V' % rd(rig, V_LEVEL))
    rig.press(KEY_OFFSET)
    rig.run(0.05)
    check((rd(rig, V_BIAS), rd(rig, V_LEVEL)) == (0, LV2), 'offset off: bias %#x level %#x' % (rd(rig, V_BIAS), rd(rig, V_LEVEL)))
    rig.press(KEY_OFFSET)
    rig.run(0.05)
    check((rd(rig, V_BIAS), rd(rig, V_LEVEL)) == (B5, LV2), 'on again at once: bias %#x level %#x' % (rd(rig, V_BIAS), rd(rig, V_LEVEL)))
    return True


@case
def c13_func_c_types():
    """Func C: ELCO / TANTAL held at 0.2 V, FILM / CERAMIC chosen by hand get every level."""
    for part in (M.OpenGauss(80.0), DutSource('C', 1e-6), DutSource('R', 1000.0)):     # ELCO, TANTAL: nothing higher can be set
        for ch in (0, 1):
            rig = rig_for(2, 0, part)
            rig.run(2.0)
            wr(rig, VW_CH, ch)
            for off, most in ((0, 0.2), (1, 0.35)):
                if off:
                    rig.press(KEY_OFFSET)
                    rig.run(2.0)
                    if rd(rig, V_BIAS) == 0:
                        continue                  # (open probes end the offset)
                seen = set()
                for _ in range(4):
                    rig.press(KEY_LEVEL)
                    rig.run(0.5)
                    seen.add(round(f32(rd(rig, OWN_LVL)), 2))
                check(max(seen) == most and (off == 1 or not amber(rig)), 'type %d offset %d: LEVEL key %r' % (ch, off, sorted(seen)))
                rig.press(KEY_LEVEL, 2500)
                rig.run(0.3)
                for _ in range(4):
                    rig.press(K_UP)
                    rig.run(0.2)
                most = 0.35 if rd(rig, V_BIAS) else 0.2       # (open probes may end the offset meanwhile)
                check(rd(rig, OWN_PICK + VW_FVAL) == round(most * 100), 'type %d offset %d: window %d' % (ch, off, rd(rig, OWN_PICK + VW_FVAL)))
                rig.press(K_OK, 1500)
                rig.run(0.3)
            if rd(rig, V_BIAS):
                rig.press(KEY_OFFSET)
                rig.run(0.2)
            check(rd(rig, OWN_LVL) in (0x3DCCCCCD, LV2), 'type %d, offset off again: set %#x' % (ch, rd(rig, OWN_LVL)))
    for ch, want in ((0, LV2), (1, LV2), (2, LV6), (3, LV6)):
        rig = rig_for(2, 0, DutSource('C', 1e-6))
        rig.run(2.0)
        wr(rig, VW_CH, ch)
        wr(rig, OWN_LVL + 4, 0)
        wr(rig, V_LEVEL, LV6)
        rig.run(4.0)
        check(rd(rig, VW_CH) == ch and rd(rig, V_LEVEL) == want, 'type %d (now %d): %#x, want %#x' % (ch, rd(rig, VW_CH), rd(rig, V_LEVEL), want))
    return True


@case
def c18_ceramic_by_hand():
    """make eng (owner 2026-12-23): CERAMIC / FILM by hand: open probes wait at 0.2 V, a capacitor is held there (amber); LEVEL with it
    on = the level set, until it is unclipped; RANGE to CERAMIC keeps the level set. A 1 nF part gets the level set."""
    if os.environ.get('OWN_BUILD') != 'eng':
        return
    st = lambda: (field(rig), amber(rig), round(f32(rd(rig, V_LEVEL)), 2))
    src = Phases(DutSource('C', 1e-5))
    rig = rig_for(2, 0, src)
    src.opn[:] = [0, 1e9]
    rig.run(2.0)
    wr(rig, VW_CH, 2)
    wr(rig, OWN_LVL + 4, 0)
    wr(rig, V_LEVEL, LV6)
    top = watch(rig, 3.0)
    check(top < 0.61 and st() == ('0.6V', False, 0.2), 'open: %r' % (st(),))
    src.opn[1] = rig.m.now()
    top = watch(rig, 5.0)
    check(top < 0.21 and st() == ('0.2V', True, 0.2), '10 uF on: top %.2f %r' % (top, st()))
    rig.press(KEY_LEVEL)
    rig.run(5.0)
    check(st() == ('0.6V', False, 0.6), 'LEVEL pressed: %r' % (st(),))
    src.opn[:] = [rig.m.now(), 1e9]
    rig.run(4.0)
    check(st() == ('0.6V', False, 0.2), 'unclipped: %r' % (st(),))
    src.opn[1] = rig.m.now()
    top = watch(rig, 5.0)
    check(top < 0.21 and st() == ('0.2V', True, 0.2), '10 uF again: top %.2f %r' % (top, st()))
    src.opn[:] = [rig.m.now(), 1e9]
    rig.run(4.0)
    src.part = DutSource('C', 1e-8)
    src.opn[1] = rig.m.now()
    rig.run(5.0)
    check(st() == ('0.6V', False, 0.6), '10 nF: %r' % (st(),))


@case
def c19_offset_off_after_a_capacitor():
    """make eng: in R, L and C the offset goes off when a capacitor is unclipped, the level set is back; 0.35 V blinks anew."""
    if os.environ.get('OWN_BUILD') != 'eng':
        return
    for func in (1, 3, 2):
        src = Phases(DutSource('C', 1e-5))
        rig = M.own_rig(src, block=M.block_with(**{'0x%08x' % V_FUNC: func, '0x%08x' % V_LEVEL: LV6}))
        rig.run(5.0)
        rig.press(KEY_OFFSET)
        seen = []
        for _ in range(60):
            rig.run(0.05)
            if not seen or seen[-1] != amber(rig):
                seen.append(amber(rig))
        rig.run(20.0)
        if func != 2:
            check(sum(seen) >= 3 and field(rig) == '0.35V', 'Func %d, offset on: %r %r' % (func, field(rig), seen))
        check(rd(rig, V_BIAS) != 0, 'Func %d: the offset did not stay on' % func)
        src.opn[:] = [rig.m.now(), 1e9]
        rig.run(8.0)
        check(rd(rig, V_BIAS) == 0, 'Func %d, unclipped: the offset is still on' % func)
        if func != 2:
            check((field(rig), amber(rig)) == ('0.6V', False), 'Func %d, unclipped: %r amber %d' % (func, field(rig), amber(rig)))


@case
def c14_level_key_and_window():
    """The LEVEL key and window with a capacitor in Func R: only 0.1 / 0.2 V, the window stops at 0.20 V; with a resistor 0.6 and 1.0 V are there."""
    blk = M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV2})
    for part, most in ((DutSource('C', 1e-6), 0.2), (DutSource('R', 1000.0), 1.0)):
        rig = M.own_rig(part, block=blk)
        rig.run(4.0)
        seen = set()
        for _ in range(4):
            rig.press(KEY_LEVEL)
            rig.run(2.5)
            seen.add(round(f32(rd(rig, V_LEVEL)), 2))
        check(seen == ({0.1, 0.2} if most == 0.2 else {0.1, 0.2, 0.6, 1.0}), 'LEVEL key: %r, want up to %.1f V' % (sorted(seen), most))
        rig.press(KEY_LEVEL, 2500)
        rig.run(0.3)
        check(rd(rig, OWN_PICK + VW_FED) == 2, 'the window did not open')
        for _ in range(4):
            rig.press(K_UP)
            rig.run(0.2)
        v = rd(rig, OWN_PICK + VW_FVAL)
        check((v == 20) if most == 0.2 else v > 20, 'window: %d hundredths' % v)
    return True


@case
def c15_level_set_is_saved():
    """The saved settings hold the level set, not the one a capacitor holds."""
    rig = M.own_rig(DutSource('C', 1e-6), block=M.block_with(**{'0x%08x' % V_FUNC: 1, '0x%08x' % V_LEVEL: LV6}))
    rig.run(4.0)
    check((rd(rig, OWN_LVL), rd(rig, V_LEVEL)) == (LV6, LV2), 'set %#x, in force %#x' % (rd(rig, OWN_LVL), rd(rig, V_LEVEL)))
    rig.press(0x0001, 1300)                        # power off: the save
    rig.run(1.9)
    for base in (0x0807F000, 0x08066000):
        got = struct.unpack('<I', bytes(rig.m.uc.mem_read(base + V_LEVEL - 0x2000057C, 4)))[0]
        check(got == LV6, 'copy %#x: level %#x, want 0.6 V' % (base, got))
    return True


@case
def c07_z_auto_is_range_only():
    """Func Z (v1.02.25): a hand OFFSET, LEVEL or FREQ keeps AUTO (MANUAL 0) and survives a lift of the part
    (level and frequency kept; the offset goes to 0 by vw_bauto); a hand RANGE is MANUAL, and long RANGE back to AUTO
    keeps level and frequency."""
    lift = [1e9]
    rig = rig_for(4, 0, Lifted(lift, DutSource('R', 1000.0)))    # (a capacitor is "open" in Z: |theta| > 45)
    rig.run(2.5)
    rig.press(KEY_OFFSET)
    rig.run(1.0)
    check(rd(rig, V_BIAS) == B5 and rd(rig, MN_ON) == 0, 'Z hand OFFSET: bias %#x MANUAL %d, want 0.5 V and 0' % (rd(rig, V_BIAS), rd(rig, MN_ON)))
    LV6 = 0x3F19999A
    rig.press(KEY_OFFSET)                          # (0.6 V needs the offset off)
    rig.run(1.0)
    wr(rig, V_LEVEL, LV6)
    wr(rig, V_FREQ, 100000)
    rig.run(4.0)
    got = (rd(rig, V_LEVEL), rd(rig, V_FREQ), rd(rig, MN_ON))
    check(got == (LV6, 100000, 0), 'Z hand LEVEL / FREQ: %r, want (0.6 V, 100000, 0)' % (got,))
    lift[0] = rig.m.now()
    rig.run(6.0)
    got = (rd(rig, V_LEVEL), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, V_BIAS))
    check(got == (LV2, 100000, 0, 0) and rd(rig, OWN_LVL) == LV6, 'Z after the lift: %r set %#x, want 0.2 V waiting, 0.6 V set, 100000, AUTO, offset 0' % (got, rd(rig, OWN_LVL)))
    wr(rig, V_RANGE, 2)
    rig.run(1.5)
    check(rd(rig, MN_ON) == 1, 'Z hand RANGE: MANUAL %d, want 1' % rd(rig, MN_ON))
    rig.press(KEY_RANGE, 2500)
    rig.run(2.0)
    got = (rd(rig, OWN_LVL), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, V_RANGE))
    check(got == (LV6, 100000, 0, 0), 'Z long RANGE: %r, want (0.6 V, 100000, AUTO, range 0)' % (got,))
    return True


def main():
    sel = sys.argv[1:]
    for fn in CASES:
        if sel and not any(fn.__name__.startswith(p) for p in sel):
            continue
        before = fails
        try:
            fn()
        except Exception as e:      # a failing case must not hide the others
            check(False, '%s raised %r' % (fn.__name__, e))
        print('%-36s %s' % (fn.__name__, 'ok' if fails == before else 'FAIL'), flush=True)
    print('test_own_level: %d failed' % fails)
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
