# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_level.py - the one measuring mode (v1.02.17) and the Mains setting (v1.02.18), in the emulator.

Usage (from the repository root, after `make -C firmware own`):
    PYTHONPATH=tests venv/bin/python tests/test_own_level.py [case-name-prefix ...]

Specification: firmware/own/view.s (vw_cval, vw_apply, vw_bauto, own_lowf), lang.s (item 12 "Mains" on page 1,
row 2), keys.s (long LEVEL is eaten), save.s load_fix (bias 0 and V_SBEEP bits 3..4 cleared at load).
  Every item starts at 0.2 V with no offset (there is no IN / OUT of circuit any more).
  OFFSET (KEY 0x0100) turns the 0.5 V offset on (MANUAL on) and off; a hand offset goes off by itself when the
  part comes off (a publish of a part, then one of open probes); long LEVEL (KEY 0x0800) does nothing.
  Mains (V_SBEEP bit 5, SB_MAINS50): the low test frequency of ELCO C is 100 Hz (60 Hz mains), 120 Hz (50 Hz).
"""

import struct
import sys

import test_own_measure as M
from measure_model import DutSource

V_SBEEP, V_LEVEL, V_BIAS, V_FUNC, V_FREQ = 0x20001180, 0x20001138, 0x2000113C, 0x20001148, 0x20001144
V_SCREEN, V_MENU = 0x20001168, 0x200011A8
V_RANGE = 0x2000114C
OWN_MAN = 0x2001CC40
MN_ON = OWN_MAN
LV2, B5 = 0x3E4CCCCD, 0x3F000000
SB_MAINS50 = 0x20
KEY_OFFSET, KEY_LEVEL, KEY_RANGE = 0x0100, 0x0800, 0x0080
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
    """OFFSET: 0.5 V on (level stays 0.2 V, MANUAL on), again: off."""
    rig = rig_for(2, 0, DutSource('C', 1e-7))
    rig.run(2.0)
    seen = []
    for _ in range(2):
        rig.press(KEY_OFFSET)
        rig.run(1.0)
        seen.append((rd(rig, V_BIAS), rd(rig, V_LEVEL), rd(rig, MN_ON)))
    check(seen == [(B5, LV2, 1), (0, LV2, 1)], 'OFFSET presses give %r, want [(B5, 0.2 V, MANUAL), (0, 0.2 V, MANUAL)]' % seen)
    return True


@case
def c03_long_level_does_nothing():
    """A long LEVEL (held well past the repeat) changes neither level nor offset nor MANUAL."""
    rig = rig_for(2, 0, DutSource('C', 1e-7))
    rig.run(2.0)
    before = (rd(rig, V_LEVEL), rd(rig, V_BIAS), rd(rig, MN_ON), rd(rig, V_SBEEP))
    rig.press(KEY_LEVEL, 2500)
    rig.run(1.0)
    after = (rd(rig, V_LEVEL), rd(rig, V_BIAS), rd(rig, MN_ON), rd(rig, V_SBEEP))
    check(after == before, 'long LEVEL: %r -> %r' % (before, after))
    return True


@case
def c04_mains_menu():
    """Settings page 1, second row: "Mains" (item 12); RIGHT / LEFT / OK each toggle 60 Hz <-> 50 Hz (bit 5)."""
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
    check(txt(lbl(1)) == b'Mains', 'page 1 row 1: %r' % txt(lbl(1)))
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

    def samples(self, path, adc, channel, times):
        if times and self.opn[0] <= times[0] < self.opn[1]:
            out = super().samples(path, adc, channel, times)
        else:
            out = self.part.samples(path, adc, channel, times)
        if adc not in (1, 2) or isinstance(out, int):
            return out
        return [max(0, min(4095, int(round(v + self.dmid(t))))) for v, t in zip(out, times)]


@case
def c08_offset_kept_while_dc_unsettled():
    """v1.02.49 (owner chose B, 2026-12-20; 0.1 V lost the offset in P0): a publish that looks open does not end a
    hand offset (a) while the bias wait runs (MF_BIASP != 0: DC midpoints decaying 300 e^(-t / 1 s) counts after the
    OFFSET press, open from 1 to 2 s after it, then the part again) or (b) while a DC midpoint is more than 600
    counts off 2048 (+1700 counts, open, 2 s, long after the wait); (c) a real lift (open, midpoints centered)
    still ends it."""
    src = Phases(DutSource('R', 1000.0))
    rig = rig_for(1, 0, src)
    rig.run(2.5)
    tb = rig.m.now()
    src.dmid = lambda t: 300.0 * M.math.exp(-(t - tb)) if t >= tb else 0.0
    src.opn[:] = [tb + 1.0, tb + 2.0]
    rig.press(KEY_OFFSET)
    rig.run(1.9)
    check(rd(rig, M.OWN_FUNC + 0x80) != 0, '(a) the bias wait (MF_BIASP) already over 1.9 s after the press')
    rig.run(6.0)
    check(rd(rig, V_BIAS) == B5, '(a) open during the bias wait: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    t1 = rig.m.now()
    src.dmid = lambda t: 1700.0 if t1 <= t < t1 + 2.0 else 0.0
    src.opn[:] = [t1, t1 + 2.0]
    rig.run(1.9)
    check(rd(rig, V_BIAS) == B5, '(b) open with the DC off center: bias %#x, want 0.5 V' % rd(rig, V_BIAS))
    src.opn[1] = 1e9
    rig.run(5.0)
    check(rd(rig, V_BIAS) == 0, '(c) a lift, DC centered: bias %#x, want 0' % rd(rig, V_BIAS))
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
    wr(rig, V_LEVEL, LV6)
    wr(rig, V_FREQ, 100000)
    rig.run(4.0)
    got = (rd(rig, V_LEVEL), rd(rig, V_FREQ), rd(rig, MN_ON))
    check(got == (LV6, 100000, 0), 'Z hand LEVEL / FREQ: %r, want (0.6 V, 100000, 0)' % (got,))
    lift[0] = rig.m.now()
    rig.run(6.0)
    got = (rd(rig, V_LEVEL), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, V_BIAS))
    check(got == (LV6, 100000, 0, 0), 'Z after the lift: %r, want (0.6 V, 100000, AUTO, offset 0)' % (got,))
    wr(rig, V_RANGE, 2)
    rig.run(1.5)
    check(rd(rig, MN_ON) == 1, 'Z hand RANGE: MANUAL %d, want 1' % rd(rig, MN_ON))
    rig.press(KEY_RANGE, 2500)
    rig.run(2.0)
    got = (rd(rig, V_LEVEL), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, V_RANGE))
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
