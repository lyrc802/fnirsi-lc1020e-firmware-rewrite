# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_circuit.py - the Circuit setting AUTO / IN / OUT (v1.02.14), in the emulator.

Usage (from the repository root, after `make -C firmware own`):
    PYTHONPATH=tests venv/bin/python tests/test_own_circuit.py [case-name-prefix ...]

Specification: firmware/own/view.s (own_circ, vw_cval, vw_cput, vw_circ, vw_ctag, vw_lchk), lang.s
(item 12 on page 3), keys.s (.Lk_circ). V_SBEEP bits 3..4: 0 AUTO, 1 IN, 2 OUT.
  IN: 0.2 V and no offset for every item, no level check (VW_LCK 4 at once).
  OUT: the item's level; ELCO / TANTAL with 0.5 V offset; no level check.
  AUTO: the item's own settings (C / D / ESR ELCO without offset) and the level check.
  A change while not MANUAL applies the item again; MANUAL keeps the hand settings.
"""

import struct
import sys

import test_own_measure as M
from measure_model import DutSource

V_SBEEP, V_LEVEL, V_BIAS, V_FUNC = 0x20001180, 0x20001138, 0x2000113C, 0x20001148
V_SCREEN, V_MENU = 0x20001168, 0x200011A8
OWN_PICK, OWN_MAN = 0x2001C800, 0x2001CC40
VW_LCK = OWN_PICK + 0x208
MN_ON, MN_PIC, MN_CPIC = OWN_MAN, OWN_MAN + 0x20, OWN_MAN + 0x28
LV2, LV6, B5 = 0x3E4CCCCD, 0x3F19999A, 0x3F000000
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


def setc(rig, mode):
    wr(rig, V_SBEEP, (rd(rig, V_SBEEP) & ~0x18) | mode << 3)


def coords(rig, obj):
    return struct.unpack('<4h', bytes(rig.m.uc.mem_read(obj + 0x14, 8)))


def settle(rig, limit=8.0):
    """Run until the level check is none or done (AUTO steps through 0.1 V first)."""
    t = 0.0
    while t < limit:
        rig.run(0.5)
        t += 0.5
        if rd(rig, VW_LCK) in (0, 4):
            return
    check(False, 'level check still at step %d after %.1f s' % (rd(rig, VW_LCK), limit))


def rig_for(func, mode, src):
    blk = M.block_with(**{'0x%08x' % V_FUNC: func, '0x%08x' % V_SBEEP: mode << 3})
    return M.own_rig(src, block=blk)


@case
def c01_c_elco_levels():
    """Func C (ELCO first): AUTO 0.2 V no offset; IN 0.2 V no offset, level check done; OUT 0.2 V + 0.5 V;
    back to AUTO: no offset again. The tag: none in AUTO, OUT beside AUTO, the pair apart and centered."""
    rig = rig_for(2, 0, DutSource('C', 1e-7))
    rig.run(1.0)
    settle(rig)
    check((rd(rig, V_LEVEL), rd(rig, V_BIAS)) == (LV2, 0), 'C AUTO: level %#x bias %#x' % (rd(rig, V_LEVEL), rd(rig, V_BIAS)))
    for mode, want in ((1, (LV2, 0)), (2, (LV2, B5)), (0, (LV2, 0))):
        setc(rig, mode)
        rig.run(1.0)
        settle(rig)
        got = (rd(rig, V_LEVEL), rd(rig, V_BIAS))
        check(got == want, 'C ELCO mode %d: level %#x bias %#x, want %#x %#x' % ((mode,) + got + want))
        check(rd(rig, MN_ON) == 0, 'C mode %d: MANUAL on' % mode)
        if mode:
            check(rd(rig, VW_LCK) in (0, 4), 'C mode %d: level check %d (none expected)' % (mode, rd(rig, VW_LCK)))
        c = rd(rig, MN_CPIC)
        hidden = not c or rd(rig, c + 0x1C) & 1
        check(hidden == (mode == 0), 'C mode %d: tag hidden %s' % (mode, hidden))
        if mode == 2 and c:
            a, b = coords(rig, rd(rig, MN_PIC)), coords(rig, c)
            print('tags: AUTO %r, OUT %r' % (a, b))
            check(a[2] < b[0] and a[0] >= 240 and b[2] < 320, 'tags overlap or leave the column: %r %r' % (a, b))
            mid = (a[0] + b[2]) / 2
            check(abs(mid - 280) <= 2, 'tag pair centered at %.1f, want 280' % mid)
    return True


@case
def c02_r_in_out():
    """Func R: booted with IN: 0.2 V, no level check; OUT: 0.6 V and the level check done at once."""
    rig = rig_for(1, 1, DutSource('R', 1000.0))
    rig.run(2.5)
    check(rd(rig, V_LEVEL) == LV2, 'R IN: level %#x' % rd(rig, V_LEVEL))
    check(rd(rig, VW_LCK) in (0, 4), 'R IN: level check %d' % rd(rig, VW_LCK))
    setc(rig, 2)
    rig.run(2.5)
    check(rd(rig, V_LEVEL) == LV6 and rd(rig, V_BIAS) == 0, 'R OUT: level %#x bias %#x' % (rd(rig, V_LEVEL), rd(rig, V_BIAS)))
    check(rd(rig, VW_LCK) in (0, 4), 'R OUT: level check %d' % rd(rig, VW_LCK))
    return True


@case
def c03_manual_keeps():
    """MANUAL: a Circuit change leaves the hand settings alone."""
    rig = rig_for(2, 0, DutSource('C', 1e-7))
    rig.run(1.0)
    settle(rig)
    wr(rig, MN_ON, 1)
    rig.run(0.3)
    before = (rd(rig, V_LEVEL), rd(rig, V_BIAS))
    setc(rig, 2)
    rig.run(1.0)
    after = (rd(rig, V_LEVEL), rd(rig, V_BIAS))
    check(after == before, 'MANUAL: level / bias %r -> %r' % (before, after))
    check(rd(rig, MN_ON) == 1, 'MANUAL turned off')
    return True


@case
def c04_menu_keys():
    """Settings: item 12 "Circuit" on page 3 above System; RIGHT / OK step AUTO -> IN -> OUT -> AUTO,
    LEFT back."""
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
    check(txt(lbl(0)) == b'Circuit', 'page 3 row 0: %r' % txt(lbl(0)))
    shown = [not rig.rd(rig.rd(MENU_ROWS + 4 * i) + 0x1C) & 1 for i in range(5)]
    check(shown == [True, True, False, False, False], 'page 3 rows shown %r' % shown)
    seq = []
    for key in (0x0004, 0x0004, 0x0004, 0x0010, 0x0008):
        rig.press(key)
        rig.run(0.6)
        seq.append(rig.rd(V_SBEEP) >> 3 & 3)
    check(seq == [1, 2, 0, 2, 0], 'Circuit steps %r, want [1, 2, 0, 2, 0]' % seq)
    print('menu: page 3 %r, steps %r' % ([txt(lbl(i)) for i in range(2)], seq))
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
        print('%-28s %s' % (fn.__name__, 'ok' if fails == before else 'FAIL'), flush=True)
    print('test_own_circuit: %d failed' % fails)
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
