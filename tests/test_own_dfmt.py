#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""test_own_dfmt.py - the display-row formatters of fmt.s (own_dfmt_*), in the emulator.

The two display rows call own_dfmt_*: the own_fmt_* of the same name with MF_DISP 1. Since v1.02.12
there is no value hold: every value shows as it is, at every speed; MF_DISP is 0
again after each call. The expected texts come from fresh calls of the same wrapper (test_own_func.py
checks the formats themselves). row_ol_word (the display word for "0L", v1.02.12): SHORT in Func C / L
for shorted probes, "----" just after a setting change, else "0L" (open or beyond the range).

Usage (from the repository root, after `make -C firmware own`):
    venv/bin/python tests/test_own_dfmt.py      (PYTHONPATH=tests, unicorn 2.1.4)
"""
import os
import sys
from unicorn.arm_const import UC_ARM_REG_R0, UC_ARM_REG_R1
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_own_func import (base_rig, fcall, cstr, check, TXT, UNIT, IDX, OWN_FUNC, V_FREQ, V_SERPAR,  # noqa: E402
                           V_Z, V_R, V_D, V_Q, V_MAIN_ROW, wf)

MF_DISP = 0xBC
V_FUNC, V_TICK, V_ZABS, V_THETA = 0x20001148, 0x20000480, 0x200050C4, 0x200050CC
VW_BCHG = 0x2001C800 + 0x1A0      # OWN_PICK + view.s VW_BCHG
CHG_QUIET_MS = 1500
V_SPEED = 0x20001150               # 1 PREC, 2 FAST (0: calibration only)
PR_SER = 0x20018000 + 0x4C80 + 0xA0  # OWN_PREC + PR_SER: PREC's relative standard error of |Z| (float)
EN_SEP = 0x20018000 + 0x4D40 + 0x48  # OWN_ENG + EN_SEP: PREC's standard error of the phase, rad (v1.02.46)
CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def reset(rig, freq=1000, speed=2):
    rig.wr(V_SPEED, speed.to_bytes(4, 'little'))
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


WRAPPERS = (('own_dfmt_c', None, 47.123), ('own_dfmt_l', None, 47.1235), ('own_dfmt_x', None, 0.0015),
            ('own_dfmt_th', None, -45.67), ('own_dfmt_rz', V_Z, 1000.4), ('own_dfmt_rz', V_R, 1000.4),
            ('own_dfmt_dqs', V_D, 0.01234), ('own_dfmt_dqs', V_Q, 12.34), ('own_dfmt_rs', V_R, 100.4))


@case
def d01_every_value_shows():
    """each wrapper at FAST and PREC/AVG: after its text for v, a move of 1 count (held before
    v1.02.12, which kept 1.5 counts) shows the new text, the same as a fresh call; back to v shows
    v's text again"""
    for speed in (2, 1):
        rig = base_rig()
        reset(rig, speed=speed)
        for name, r3, v in WRAPPERS:
            t0 = show(rig, name, v, r3)
            c = count(t0, v)
            v1 = v + c if v > 0 else v - c
            t1 = show(rig, name, v1, r3)
            reset(rig, speed=speed)
            fresh = show(rig, name, v1, r3)
            check(t1 == fresh and t1 != t0, '%s (%s) speed %d: 1 count %r -> %r, fresh %r' % (
                name, r3 and hex(r3), speed, t0, t1, fresh))
            check(show(rig, name, v, r3) == t0, '%s back to v' % name)
    return True


HOLD_VALUES = (('own_dfmt_c', None, 47.123), ('own_dfmt_l', None, 47.1235), ('own_dfmt_x', None, 0.0015),
               ('own_dfmt_rz', V_Z, 2345.6), ('own_dfmt_rz', V_R, 2345.6),
               ('own_dfmt_dqs', V_D, 0.01234), ('own_dfmt_dqs', V_Q, 12.34), ('own_dfmt_rs', V_R, 234.4))


@case
def d05_prec_hold():
    """PREC (v1.02.15): a move of 0.7 count either way keeps the shown text (0.75 counts hold); at FAST at
    least one of the two moves shows another text (no hold); 1 count shows the new text at PREC too"""
    for name, r3, v in HOLD_VALUES:        # values away from a decade, where a move changes the length
        sign = 1 if v > 0 else -1
        res = {}
        for speed in (1, 2):
            rig = base_rig()
            reset(rig, speed=speed)
            t0 = show(rig, name, v, r3)
            c = count(t0, v)
            outs = []
            for d in (0.7, -0.7):
                reset(rig, speed=speed)
                show(rig, name, v, r3)
                outs.append(show(rig, name, v + sign * d * c, r3))
            res[speed] = (t0, outs, c)
        t0, outs, c = res[1]
        check(all(o == t0 for o in outs), '%s PREC: 0.7 count moved the text %r -> %r' % (name, t0, outs))
        t0, outs, c = res[2]
        check(any(o != t0 for o in outs), '%s FAST: 0.7 count moves never changed the text %r' % (name, outs))
        rig = base_rig()
        reset(rig, speed=1)
        t0 = show(rig, name, v, r3)
        moved = show(rig, name, v + sign * 1.0 * count(t0, v), r3)
        check(moved != t0, '%s PREC: 1 count did not show %r' % (name, moved))
    return True


@case
def d02_flag_cleared():
    """MF_DISP is 0 after every display call (the host calls get the plain rules)"""
    rig = base_rig()
    reset(rig)
    for name, r3, v in WRAPPERS:
        show(rig, name, v, r3)
        check(rig.rd(OWN_FUNC + MF_DISP) == 0, '%s left MF_DISP set' % name)
    return True


def ol_word(rig, func, z, th, since_ms, text=b'0L  '):
    """row_ol_word(1, text) with Func, |Z|, theta and the last setting change since_ms ago; the
    text it hands on (r1)"""
    rig.wr(V_FUNC, func)
    wf(rig, V_ZABS, z)
    wf(rig, V_THETA, th)
    rig.wr(VW_BCHG, (rig.rd(V_TICK) - since_ms) & 0xFFFFFFFF)
    rig.wr(TXT, text.ljust(8, b'\0'))
    uc = rig.m.uc
    ctx = uc.context_save()
    rig.m.call(rig.s['row_ol_word'], 1, TXT)
    end, r1 = rig.m.st['end'], uc.reg_read(UC_ARM_REG_R1)
    uc.context_restore(ctx)
    check(end == 'return', 'row_ol_word did not return: %r' % end)
    rig.m.st['end'] = None
    return cstr(rig, r1, 8)


@case
def d03_ol_short_dashes():
    """C short (0.2 ohm, theta 0 / +60) and L short (0.2 ohm, theta 0 / -60): SHORT; a big C or L of
    low |Z| (theta -89 / +89): 0L; Func R / Z / AUTO with 0.2 ohm: 0L; open (the no-reading set:
    |Z| 1e10, theta -400): 0L long after a change, ---- within CHG_QUIET_MS of one; a number is
    never changed"""
    rig = base_rig()
    late, soon = 10 * CHG_QUIET_MS, 200
    want = [((2, 0.2, 0.0, late), 'SHORT'), ((2, 0.2, 60.0, late), 'SHORT'), ((2, 0.2, -89.0, late), '0L'),
            ((3, 0.2, 0.0, late), 'SHORT'), ((3, 0.2, -60.0, late), 'SHORT'), ((3, 0.2, 89.0, late), '0L'),
            ((1, 0.2, 0.0, late), '0L'), ((4, 0.2, 0.0, late), '0L'), ((0, 0.2, 0.0, late), '0L'),
            ((2, 1e10, -400.0, late), '0L'), ((3, 1e10, -400.0, late), '0L'), ((1, 1e10, -400.0, late), '0L'),
            ((2, 1e10, -400.0, soon), '----'), ((1, 1e10, -400.0, soon), '----'), ((2, 0.2, 0.0, soon), 'SHORT')]
    for args, w in want:
        t = ol_word(rig, *args)
        check(t.strip() == w, 'Func %d |Z| %g theta %g, change %d ms ago: %r, expected %r' % (args + (t, w)))
    t = ol_word(rig, 2, 0.2, 0.0, soon, text=b'12.34')
    check(t == '12.34', 'a number changed: %r' % t)
    return True


@case
def d03b_large_resistor_is_no_open():
    """Func R: up to R_FAR (30 Mohm) and 45 degrees vw_is_open says a part and fmt_lowz no OL, at every frequency; above it OL; empty
    sockets (-90 degrees) stay open and OL; Func L keeps 1 pF. Func C: OL under
    0.5 pF at every frequency."""
    rig = base_rig()
    uc = rig.m.uc
    ctx = uc.context_save()
    for func, hz, z, th, opn, ol in ((1, 100000, 470e3, 7.0, 0, 0), (1, 100000, 2.2e6, 0.0, 0, 0), (1, 100000, 10e6, 20.0, 0, 0),
                                     (1, 100000, 31e6, 0.0, 1, 1), (1, 100000, 20e6, -90.0, 1, 1), (1, 100000, 470e3, -80.0, 1, 0),
                                     (1, 1000, 22e6, 0.0, 0, 0), (1, 1000, 160e6, -90.0, 1, 1), (1, 1000, 160e6, 3.0, 1, 1),
                                     (1, 100, 22e6, 0.0, 0, 0), (1, 100, 12e6, 0.0, 0, 0), (1, 100, 1.6e9, 10.0, 1, 1), (1, 20, 22e6, 0.0, 0, 0),
                                     (2, 100000, 470e3, -90.0, 1, 0), (2, 100000, 2.2e6, -90.0, 1, 0), (2, 100, 12e6, -90.0, 0, 0),
                                     (2, 60, 12e6, -90.0, 0, 0), (2, 120, 133e6, -90.0, 0, 0), (2, 1000, 200e6, -90.0, 1, 0), (2, 1000, 400e6, -90.0, 1, 1),
                                     (2, 100, 4e9, -90.0, 1, 1), (3, 100000, 2.2e6, 80.0, 1, 1),
                                     (3, 100000, 470e3, 80.0, 1, 0)):
        rig.wr(V_FUNC, func)
        rig.wr(V_FREQ, hz)
        wf(rig, V_ZABS, z)
        wf(rig, V_THETA, th)
        for name, want in (('vw_is_open', opn), ('fmt_lowz', ol)):
            rig.m.call(rig.s[name])
            got = uc.reg_read(UC_ARM_REG_R0)
            uc.context_restore(ctx)
            rig.m.st['end'] = None
            check(got == want, '%s, Func %d, %d Hz, %g ohm at %g deg: %d' % (name, func, hz, z, th, got))
    rig.wr(V_FUNC, 1)
    rig.wr(V_FREQ, 100)
    wf(rig, V_THETA, 0.0)
    for v, want in ((9.99e6, '9.99'), (15e6, '15.0'), (22e6, '22.0'), (31e6, '0L')):
        wf(rig, V_ZABS, v)
        t = show(rig, 'own_fmt_r', v)
        print('  %g ohm: %r %r' % (v, t, cstr(rig, UNIT)))
        check(t.startswith(want), '%g ohm at 100 Hz: %r' % (v, t))
    return True


@case
def d03c_small_c_two_decimals():
    """Func C on the screen: two decimals under 100 pF, one above; under 0.5 pF OL."""
    rig = base_rig()
    rig.wr(V_FUNC, 2)
    wf(rig, V_THETA, -90.0)
    for hz, nf, want in ((100000, 0.00079, '0.79'), (100000, 0.009647, '9.65'), (100, 0.06946, '69.46'), (60, 0.2222, '222.2'),
                         (1000, 0.0999, '99.90'), (1000, 0.1, '100.0'), (100000, 0.0004, '0L')):
        rig.wr(V_FREQ, hz)
        wf(rig, V_ZABS, 1 / (2 * 3.14159265 * hz * nf * 1e-9))
        t = show(rig, 'own_dfmt_c', nf)
        print('  %g pF at %d Hz: %r %r' % (nf * 1000, hz, t, cstr(rig, UNIT)))
        check(t.startswith(want), '%g pF at %d Hz: %r' % (nf * 1000, hz, t))
    return True


@case
def d04_prec_digits():
    """PREC (v1.02.13): R / C / L rows show no more counts than 1 / (2 PR_SER) (at least 99), only by
    dropping decimals; PR_SER 0 (FAST, or no spread yet) or tiny: the 4-digit rule. v1.02.42: D 2 decimals
    when PR_SER > 5e-4 (else 3), theta none when PR_SER > 8.7266e-4 (else 1), Q the count rule with
    |Q| x PR_SER. v1.02.46: here both errors (PR_SER of |Z|, EN_SEP of the phase) the same and V_D = V_Q = 0
    for R / C / L / X, so the phase adds nothing to their error (d07 checks that part)"""
    rig = base_rig()
    for ser, cap in ((0.0, 9999), (1e-6, 9999), (1e-3, 500), (2e-2, 99), (0.5, 99)):
        reset(rig, speed=1)
        wf(rig, PR_SER, ser)
        wf(rig, EN_SEP, ser)
        for name, r3, v in WRAPPERS:
            if r3 not in (V_D, V_Q):
                wf(rig, V_D, 0.0)
                wf(rig, V_Q, 0.0)
            t = show(rig, name, v, r3)
            n = int(''.join(c for c in t if c.isdigit()) or '0')
            dec = len(t.strip().split('.')[1]) if '.' in t else 0
            if name == 'own_dfmt_th':
                want = 0 if ser > 8.7266e-4 else 1
                check(dec == want, '%s PR_SER %g: %r has %d decimals, want %d' % (name, ser, t, dec, want))
            elif r3 == V_D:
                want = 2 if ser > 5e-4 else 3
                check(dec == want, '%s D PR_SER %g: %r has %d decimals, want %d' % (name, ser, t, dec, want))
            else:
                lim = cap
                if r3 == V_Q and ser > 0:
                    lim = max(99, min(9999, int(0.5 / (ser * abs(v)))))
                ok = n <= lim or '.' not in t
                check(ok, '%s %g PR_SER %g: %r has %d counts, limit %d' % (name, v, ser, t, n, lim))
        wf(rig, PR_SER, 0.0)
        wf(rig, EN_SEP, 0.0)
    return True


@case
def d07_prec_phase_error():
    """v1.02.46: two errors, r = PR_SER (|Z|) and p = EN_SEP (phase, rad). D / theta / Q follow p alone; |Z| r
    alone; R sqrt(r^2 + (Q p)^2) (a capacitor's ESR: few digits); C, L, X sqrt(r^2 + (D p)^2)"""
    rig = base_rig()

    def one(name, r3, v, r, p, d, q):
        reset(rig, speed=1)
        rig.wr(OWN_FUNC + 0xA4, bytes(24))
        wf(rig, PR_SER, r)
        wf(rig, EN_SEP, p)
        wf(rig, V_D, d)
        wf(rig, V_Q, q)
        t = show(rig, name, v, r3).strip()
        wf(rig, PR_SER, 0.0)
        wf(rig, EN_SEP, 0.0)
        return t
    want = [(('own_dfmt_rs', V_R, 10.04, 1e-5, 1e-4, 0.0, 0.0), '10.04'),     # resistor: r alone
            (('own_dfmt_rs', V_R, 10.04, 1e-5, 1e-4, 0.01, 100.0), '10'),     # ESR, Q 100: e = 0.01 -> 99 counts
            (('own_dfmt_rz', V_Z, 10.04, 1e-5, 1e-4, 0.01, 100.0), '10.04'),  # |Z|: r alone
            (('own_dfmt_c', None, 47.123, 1e-5, 1e-4, 0.001, 1000.0), '47.12'),  # C, low D: r
            (('own_dfmt_c', None, 47.123, 1e-5, 1e-3, 10.0, 0.1), '47'),      # C, D 10: e = 0.01
            (('own_dfmt_x', None, 47.123, 1e-5, 1e-4, 100.0, 0.01), '47'),    # X of a resistor: e = 0.01
            (('own_dfmt_dqs', V_D, 0.01234, 1e-2, 1e-4, 0.0, 0.0), '0.012'),  # D: p, not r
            (('own_dfmt_dqs', V_D, 0.01234, 0.0, 1e-3, 0.0, 0.0), '0.01'),
            (('own_dfmt_th', None, -45.67, 1e-2, 1e-4, 0.0, 0.0), '-45.7'),   # theta: p, not r
            (('own_dfmt_th', None, -45.67, 0.0, 1e-3, 0.0, 0.0), '-46')]
    for args, w in want:
        t = one(*args)
        check(t == w, '%s %g r %g p %g D %g Q %g: %r, want %r' % ((args[0],) + args[2:] + (t, w)))
    return True


@case
def d06_prec_hold_zero():
    """v1.02.42: D "0.000" holds at PREC (one count = 10^-decimals for D / Q / theta), also with 2 decimals;
    a negative D counts as +0 (no sign break); FAST shows every value"""
    def run(speed, ser, seq):
        rig = base_rig()
        reset(rig, speed=speed)
        rig.wr(OWN_FUNC + 0xA4, bytes(24))  # MF_HYS0 / MF_HYS1: no row shown yet (the rig keeps RAM)
        wf(rig, PR_SER, ser)
        wf(rig, EN_SEP, ser)
        return [show(rig, 'own_dfmt_dqs', v, V_D).strip() for v in seq]
    out = run(1, 0.0, (0.0004, 0.0006, 0.0011, 0.0013))
    check(out == ['0.000', '0.000', '0.000', '0.001'], 'PREC D near 0: %r' % out)
    out = run(2, 0.0, (0.0004, 0.0006))
    check(out == ['0.000', '0.001'], 'FAST D near 0: %r' % out)
    out = run(1, 0.0, (0.0002, -0.0003, 0.0006, -0.0001))
    check(out == ['0.000'] * 4, 'PREC D around 0 with negatives: %r' % out)
    out = run(1, 1e-3, (0.004, 0.006, 0.0110, 0.013))
    check(out == ['0.00', '0.00', '0.00', '0.01'], 'PREC D 2 decimals: %r' % out)
    return True


@case
def d08_high_q_is_a_floor():
    """eng_q.c: more than 10 % of doubt in Q: ">" and the least it can be, two digits, rounded down; else the number; USB always the number."""
    rig = base_rig()
    own = rig.s['ne_tab_own'] & ~1
    code = bytes(rig.m.uc.mem_read(own, 4))
    for freq, z, q, want in ((1000, 170.0, 8.4, '8.4'), (1000, 170.0, 60.2, '60.2'), (1000, 170.0, 800.0, '800'), (1000, 170.0, 2813.0, '>2200'),
                             (1000, 170.0, 2822.0, '>2200'), (1000, 1600.0, 20000.0, '>7100'), (1000, 1600.0, 1e9, '>11000'), (1000, 1600.0, -20000.0, '>11000'),
                             (1000, 170.0, -50.0, '0L'), (100, 1700.0, 2820.0, '>1800'), (10000, 170.0, 60.0, '60.0'), (10000, 170.0, 2000.0, '>620'),
                             (10000, 170.0, 150.0, '>120'), (100000, 170.0, 300.0, '>210'), (1000, 170.0, 0.0, '0.0')):
        reset(rig, freq=freq)
        rig.m.uc.mem_write(own, bytes.fromhex('02207047'))          # movs r0, #2; bx lr: a meter with the fit of the seven resistors
        rig.m.uc.ctl_remove_cache(own, own + 4)
        wf(rig, 0x200050C4, z)
        wf(rig, EN_SEP, 0.0)
        t = show(rig, 'own_dfmt_dqs', q, V_Q)
        check(t.strip() == want, '%d Hz, %g ohm, Q %g: %r, expected %r' % (freq, z, q, t, want))
    reset(rig)
    wf(rig, 0x200050C4, 170.0)
    rig.m.uc.mem_write(own, code)
    rig.m.uc.ctl_remove_cache(own, own + 4)
    t = show(rig, 'own_dfmt_dqs', 2820.0, V_Q)
    check(t.strip() == '>1500', 'without the seven resistors: %r' % t)
    wf(rig, V_Q, 2820.0)
    fcall(rig, 'own_fmt_dqs', TXT, UNIT, IDX, V_Q, s0=0.0)
    check('>' not in cstr(rig, TXT) and cstr(rig, TXT).startswith('2820'), 'USB: %r' % cstr(rig, TXT))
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
