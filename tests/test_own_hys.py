#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_hys.py - the display hysteresis of fmt.s (own_dfmt_*, dfmt_hys), in the emulator.

The two display rows call own_dfmt_*; a row keeps its text while the same quantity moves by less
than 1.5 counts of the last digit shown (count = |shown| / N, N = the text's digits as one
integer), and shows the new value at 1.5 counts or more, after a quantity or sign change, after
OL or a text of 0, and for Inf / NaN. The host path (own_fmt_*) is never held. At speed AVG nothing
is held: the running average shows as it settles. The expected texts
come from the plain own_fmt_* of the same image (test_own_func.py checks those against the
vendor formats), so this file checks only the hold rule.

Usage (from the repository root, after `make -C firmware own`):
    venv/bin/python tests/test_own_hys.py      (PYTHONPATH=tests, unicorn 2.1.4)
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_own_func import (base_rig, fcall, cstr, check, TXT, UNIT, IDX, OWN_FUNC, V_FREQ, V_SERPAR,  # noqa: E402
                           V_Z, V_R, V_D, V_Q, V_MAIN_ROW, wf)

MF_HYS0, MF_HYS1 = 0xA4, 0xB0
V_SPEED = 0x20001150               # 0 SLOW, 1 AVG, 2 FAST
CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def reset(rig, freq=1000, speed=2):
    rig.wr(OWN_FUNC + MF_HYS0, bytes(24))
    rig.wr(V_SPEED, speed.to_bytes(4, 'little'))   # the hold runs at SLOW / FAST
    rig.wr(V_FREQ, freq)
    rig.wr(V_SERPAR, 0)
    rig.wr(V_MAIN_ROW, 1)            # main row R: D / Q need no C / L zero rule
    wf(rig, V_Z, 1000.0)             # |Z| below 1e7: no low-frequency OL


def show(rig, name, v, r3=None):
    """one formatter call with value v; the text it writes"""
    rig.wr(TXT, bytes(32))
    if r3 is not None:
        wf(rig, r3, v)
        fcall(rig, name, TXT, UNIT, IDX, r3, s0=0.0)
    else:
        fcall(rig, name, TXT, UNIT, IDX, s0=v)
    return cstr(rig, TXT)


def count(text, shown):
    n = int(''.join(c for c in text if c.isdigit()) or '0')
    return abs(shown) / n


@case
def h01_hold_and_release():
    """C at 1 kHz: within 1.5 counts the text stays, at 1.6 counts it follows; then it holds around
    the new value; the host wrapper own_fmt_c shows every value as it is"""
    rig = base_rig()
    reset(rig)
    v = 47.123
    t0 = show(rig, 'own_dfmt_c', v)
    check(t0 == show(rig, 'own_fmt_c', v), 'first call %r not the plain text' % t0)
    c = count(t0, v)
    for k in (0.4, -0.4, 1.0, -1.0, 1.45, -1.45):
        t = show(rig, 'own_dfmt_c', v + k * c)
        check(t == t0, '%+.2f counts: %r, expected the held %r' % (k, t, t0))
        check(show(rig, 'own_fmt_c', v + k * c) == show(rig, 'own_fmt_c', v + k * c), 'host path')
    v2 = v + 1.6 * c
    t2 = show(rig, 'own_dfmt_c', v2)
    check(t2 == show(rig, 'own_fmt_c', v2) and t2 != t0, '1.6 counts: %r, expected %r' % (
        t2, show(rig, 'own_fmt_c', v2)))
    t3 = show(rig, 'own_dfmt_c', v2 - 1.2 * c)
    check(t3 == t2, 'held at the new value: %r vs %r' % (t3, t2))
    return True


@case
def h02_boundary_flicker():
    """a value on a rounding boundary with +-0.3 counts of noise: the plain text alternates, the
    display text does not"""
    rig = base_rig()
    reset(rig)
    t = show(rig, 'own_fmt_c', 47.12)
    c = count(t, 47.12)
    v = float(t) + 0.5 * c            # the rounding boundary above the text shown
    plain, disp = set(), set()
    for i in range(20):
        x = v + (0.3 * c if i % 2 else -0.3 * c)
        plain.add(show(rig, 'own_fmt_c', x))
        disp.add(show(rig, 'own_dfmt_c', x))
    check(len(plain) == 2, 'the plain texts should alternate: %r' % plain)
    check(len(disp) == 1, 'the display should hold one text: %r' % disp)
    return True


@case
def h03_quantity_sign_ol():
    """no hold across a quantity change, a sign change, OL or a text of 0, Inf / NaN"""
    rig = base_rig()
    reset(rig)
    show(rig, 'own_dfmt_c', 47.123)
    t = show(rig, 'own_dfmt_l', 47.1235)                       # row 0, another quantity
    check(t == show(rig, 'own_fmt_l', 47.1235), 'L after C: %r' % t)
    show(rig, 'own_dfmt_x', 0.0015)                            # row 1: X keeps its sign
    t = show(rig, 'own_dfmt_x', -0.0014)
    check(t == show(rig, 'own_fmt_x', -0.0014) and t.startswith('-'), 'X sign change: %r' % t)
    show(rig, 'own_dfmt_c', float('inf'))                      # OL: N = 0
    t = show(rig, 'own_dfmt_c', 47.123)
    check(t == show(rig, 'own_fmt_c', 47.123), 'after OL: %r' % t)
    t = show(rig, 'own_dfmt_c', float('nan'))
    check(t == show(rig, 'own_fmt_c', float('nan')), 'NaN: %r' % t)
    return True


@case
def h04_rows_apart_and_shared_calls():
    """row 0 and row 1 keep their own state; R / |Z| (own_dfmt_rz) and D / Q (own_dfmt_dqs) by r3"""
    rig = base_rig()
    reset(rig)
    tc = show(rig, 'own_dfmt_c', 47.123)
    show(rig, 'own_dfmt_dqs', 0.01234, r3=V_D)                 # row 1 between two row-0 calls
    c = count(tc, 47.123)
    check(show(rig, 'own_dfmt_c', 47.123 + c) == tc, 'row 0 held after a row-1 call')
    tz = show(rig, 'own_dfmt_rz', 1000.4, r3=V_Z)
    check(tz == show(rig, 'own_fmt_z', 1000.4), '|Z| after C: %r' % tz)
    cz = count(tz, 1000.4)
    check(show(rig, 'own_dfmt_rz', 1000.4 + cz, r3=V_Z) == tz, '|Z| held')
    tr = show(rig, 'own_dfmt_rz', 1000.4 + cz, r3=V_R)
    check(tr == show(rig, 'own_fmt_r', 1000.4 + cz), 'R after |Z| (another quantity): %r' % tr)
    td = show(rig, 'own_dfmt_dqs', 0.01234, r3=V_D)
    cd = count(td, 0.01234)
    check(show(rig, 'own_dfmt_dqs', 0.01234 + cd, r3=V_D) == td, 'D held')
    tq = show(rig, 'own_dfmt_dqs', 0.01234 + cd, r3=V_Q)
    check(tq == show(rig, 'own_fmt_q', 0.01234 + cd), 'Q after D: %r' % tq)
    trs = show(rig, 'own_dfmt_rs', 0.0, r3=V_R)
    check(trs == show(rig, 'own_fmt_r', 0.0), 'secondary R: %r' % trs)
    th = show(rig, 'own_dfmt_th', -45.67)
    ct = count(th, -45.67)
    check(show(rig, 'own_dfmt_th', -45.67 - ct) == th, 'theta held (negative)')
    return True


@case
def h05_avg_no_hold():
    """speed AVG: every value shows, even 0.5 count away (the running average converges on its own);
    SLOW holds as FAST does"""
    rig = base_rig()
    reset(rig, speed=1)
    v = 47.123
    t0 = show(rig, 'own_dfmt_c', v)
    c = count(t0, v)
    for k in (0.5, -0.4, 1.0):
        t = show(rig, 'own_dfmt_c', v + k * c)
        check(t == show(rig, 'own_fmt_c', v + k * c), 'AVG %+.1f counts: %r, expected the new value' % (k, t))
    reset(rig, speed=0)
    t0 = show(rig, 'own_dfmt_c', v)
    check(show(rig, 'own_dfmt_c', v + 0.5 * c) == t0, 'SLOW 0.5 count: not held')
    return True


def main():
    bad = 0
    for fn in CASES:
        try:
            ok, msg = fn(), ''
        except AssertionError as e:
            ok, msg = False, str(e)
        print('%-40s %s %s' % (fn.__name__, 'ok' if ok else 'FAIL', msg), flush=True)
        bad += not ok
    print('%d tests, %d failed' % (len(CASES), bad))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
