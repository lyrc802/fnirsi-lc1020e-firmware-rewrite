# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_auto.py - Func AUTO as the gate (view.s vw_finder, owner 2026-12-25), in the emulator.

Usage (from the repository root, after `make -C firmware own`):
    PYTHONPATH=tests venv/bin/python tests/test_own_auto.py [case-name-prefix ...]

AUTO finds the part and switches to R, C or L; whatever is pressed meanwhile (X / D / Q, RANGE, FREQ, LEVEL, OFFSET), taking
the part off goes back to AUTO with its own settings. Only the Func key makes a mode the user's own. RANGE does nothing
before a part is found; FREQ, LEVEL, OFFSET by hand do not stop the search and are taken along.
"""
import struct
import sys

import test_own_measure as M
import test_own_level as L
from test_own_level import (B5, DutSource, KEY_LEVEL, KEY_OFFSET, KEY_RANGE, MN_ON, OWN_PICK, Phases, V_BIAS, V_FREQ,
                            V_FUNC, V_LEVEL, V_RANGE, check, rd, text)

KEY_FREQ, KEY_SEC, KEY_FUNC, KEY_UP = 0x2000, 0x0040, 0x0200, L.K_UP
LV_SET = L.OWN_LVL
VW_CH, VW_SEC, VW_FIND, RL_OBJ = OWN_PICK + 4, OWN_PICK + 0x0, OWN_PICK + 0x1A8, 0x20005A04
PNAME = 0x20018000 + 0x4D40              # OWN_ENG EN_PNAME: the part type picked by hand
CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def start(part=None):
    """Func AUTO at its own settings, nothing on the probes; src.part / clip() put a part on."""
    src = Phases(part or DutSource('R', 1000.0))
    src.opn[:] = [0.0, 1e9]
    rig = M.own_rig(src, block=M.block_with(**{'0x%08x' % V_FUNC: 0}), keep_auto=True)
    rig.run(2.0)
    return rig, src


def clip(rig, src, part, secs=6.0):
    src.part = part
    src.opn[:] = [1e9, 1e9]
    rig.run(secs)


def lift(rig, src, secs=5.0):
    src.opn[:] = [rig.m.now(), 1e9]
    rig.run(secs)


def rng(rig):
    return text(rig, rd(rig, RL_OBJ))


def state(rig):
    return rd(rig, V_FUNC), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, V_BIAS), rd(rig, V_RANGE)


HOME = (0, 1000, 0, 0, 0)


@case
def a01_find_and_back():
    """R, C, L found one after the other; every lift: AUTO, 1 kHz."""
    rig, src = start()
    check(state(rig) == HOME, 'start: %r' % (state(rig),))
    for func, part in ((1, DutSource('R', 1000.0)), (2, DutSource('C', 1e-8)), (3, DutSource('L', 1e-2))):
        clip(rig, src, part)
        check(rd(rig, V_FUNC) == func, 'part of Func %d: Func %d' % (func, rd(rig, V_FUNC)))
        lift(rig, src)
        check(state(rig) == HOME, 'lifted from Func %d: %r' % (func, state(rig)))


@case
def a02_secondary_key():
    """X / D / Q pressed after the find (C: ESR; ESR, HEALTH, PHASE; R: X): the lift goes back to AUTO all the same."""
    rig, src = start()
    for func, n, part in ((2, 1, DutSource('C', 1e-8)), (2, 3, DutSource('C', 1e-8)), (1, 1, DutSource('R', 1000.0))):
        clip(rig, src, part)
        for _ in range(n):
            rig.press(KEY_SEC)
            rig.run(1.0)
        rig.run(2.0)
        check(rd(rig, V_FUNC) == func and rd(rig, VW_SEC) == 1, 'after X / D / Q: Func %d, want %d' % (rd(rig, V_FUNC), func))
        lift(rig, src)
        check(state(rig) == HOME and rd(rig, VW_SEC) == 0, 'Func %d, %d presses, lifted: %r' % (func, n, state(rig)))


@case
def a08_health_stays():
    """HEALTH after the find: the lift leaves it as it is (its result, the next part); X / D / Q out of it goes back to AUTO."""
    rig, src = start()
    clip(rig, src, DutSource('C', 1e-8))
    for _ in range(2):
        rig.press(KEY_SEC)
        rig.run(1.0)
    lift(rig, src)
    check(rd(rig, V_FUNC) == 2 and rd(rig, VW_SEC) == 2, 'HEALTH, lifted: %r' % (state(rig),))
    rig.press(KEY_SEC)
    rig.run(5.0)
    check(state(rig) == HOME, 'out of HEALTH: %r' % (state(rig),))


@case
def a03_settings_after_the_find():
    """FREQ, LEVEL, OFFSET, RANGE by hand after the find: MANUAL, and the lift goes back to AUTO with its own settings."""
    for keys in ((KEY_FREQ,), (KEY_LEVEL,), (KEY_OFFSET,), (KEY_RANGE, KEY_RANGE), (KEY_FREQ, KEY_LEVEL, KEY_RANGE)):
        rig, src = start()
        clip(rig, src, DutSource('R', 1000.0))
        for k in keys:
            rig.press(k)
            rig.run(1.0)
        rig.run(3.0)
        check(rd(rig, V_FUNC) == 1 and rd(rig, MN_ON) != 0, 'keys %r: Func %d MANUAL %d' % (keys, rd(rig, V_FUNC), rd(rig, MN_ON)))
        lift(rig, src, 7.0)
        check(state(rig) == HOME, 'keys %r, lifted: %r' % (keys, state(rig)))


@case
def a04_settings_before_the_find():
    """FREQ or LEVEL by hand while AUTO waits: the part is found all the same, at that setting; the lift: AUTO's own again."""
    rig, src = start()
    rig.press(KEY_FREQ)
    rig.run(1.0)
    f = rd(rig, V_FREQ)
    check(f != 1000 and rd(rig, MN_ON) == 1 and rd(rig, V_FUNC) == 0, 'FREQ in AUTO: %r' % (state(rig),))
    for func, part in ((1, DutSource('R', 1000.0)),):
        clip(rig, src, part)
        check((rd(rig, V_FUNC), rd(rig, V_FREQ), rd(rig, MN_ON)) == (func, f, 1), 'found: %r, want Func %d at %d' % (state(rig), func, f))
        lift(rig, src)
        check(state(rig) == HOME, 'lifted: %r' % (state(rig),))
    rig.press(KEY_FREQ)
    rig.run(1.0)
    clip(rig, src, DutSource('C', 1e-8))
    check((rd(rig, V_FUNC), rd(rig, V_FREQ), rd(rig, MN_ON), rd(rig, VW_CH)) == (2, f, 1, 2), 'C found: %r item %d' % (state(rig), rd(rig, VW_CH)))
    lift(rig, src)
    check(state(rig) == HOME, 'C lifted: %r' % (state(rig),))
    rig.press(KEY_OFFSET)
    rig.run(1.0)
    clip(rig, src, DutSource('R', 1000.0), 8.0)
    check((rd(rig, V_FUNC), rd(rig, V_BIAS)) == (1, B5), 'offset in AUTO, R: %r' % (state(rig),))
    lift(rig, src, 8.0)
    check(state(rig) == HOME, 'offset, lifted: %r' % (state(rig),))


@case
def a05_range_in_auto():
    """RANGE before a part is found does nothing; after a capacitor is found it goes through the four part types."""
    rig, src = start()
    was = rng(rig)
    for _ in range(3):
        rig.press(KEY_RANGE)
        rig.run(0.5)
    check(state(rig) == HOME and rng(rig) == was, 'RANGE in AUTO: %r, field %r (was %r)' % (state(rig), rng(rig), was))
    clip(rig, src, DutSource('C', 1e-8))
    seen = [rng(rig)]
    for _ in range(4):
        rig.press(KEY_RANGE)
        rig.run(1.5)
        seen.append(rng(rig))
    check(seen == ['CERAMIC', 'FILM', 'ELCO', 'TANTAL', 'CERAMIC'], 'C: %r' % seen)
    check(rd(rig, PNAME) != 0, 'no part type by hand')
    lift(rig, src)
    check(state(rig) == HOME, 'lifted: %r' % (state(rig),))


@case
def a09_level_as_in_capacitor_mode():
    """A capacitor AUTO found is capacitor mode itself (owner 2026-12-25): 1 V set in AUTO, 1 uF on: held at 0.2 V; LEVEL up: 1 V;
    X / D / Q keeps CERAMIC; the lift: AUTO. Then the same without a level set before: LEVEL up goes to 0.6 V."""
    F = lambda v: struct.unpack('<I', struct.pack('<f', v))[0]
    rig, src = start()
    for before in (True, False):
        if before:
            rig.press(KEY_LEVEL)                       # 0.6 V
            rig.run(0.5)
            rig.press(KEY_UP)                          # 1 V
            rig.run(0.5)
            check(rd(rig, LV_SET) == F(1.0) and rd(rig, V_FUNC) == 0, 'LEVEL in AUTO: %#x, Func %d' % (rd(rig, LV_SET), rd(rig, V_FUNC)))
        clip(rig, src, DutSource('C', 1e-6), 8.0)
        check((rd(rig, V_FUNC), rng(rig), rd(rig, V_LEVEL)) == (2, 'CERAMIC', F(0.2)), 'found: %r %r level %#x' % (state(rig), rng(rig), rd(rig, V_LEVEL)))
        rig.press(KEY_UP if before else KEY_LEVEL)     # the cursor is on LEVEL after the hand change
        rig.run(4.0)
        want = F(1.0) if before else F(0.6)
        check((rd(rig, V_FUNC), rd(rig, V_LEVEL)) == (2, want), 'LEVEL up: Func %d, level %#x, want %#x' % (rd(rig, V_FUNC), rd(rig, V_LEVEL), want))
        rig.press(KEY_SEC)
        rig.run(3.0)
        check((rd(rig, V_FUNC), rng(rig)) == (2, 'CERAMIC'), 'X / D / Q: %r %r' % (state(rig), rng(rig)))
        lift(rig, src)
        check(state(rig) == HOME and rd(rig, V_LEVEL) == F(0.2), 'lifted: %r level %#x' % (state(rig), rd(rig, V_LEVEL)))


@case
def a06_reads_open_at_the_new_setting():
    """1 Mohm found by AUTO, FREQ by hand up to 100 kHz, where it reads as open: Func R stays, it was not taken off."""
    rig, src = start()
    clip(rig, src, DutSource('R', 1e6), 8.0)
    check(rd(rig, V_FUNC) == 1, '1 Mohm: Func %d' % rd(rig, V_FUNC))
    for _ in range(8):
        if rd(rig, V_FREQ) == 100000:
            break
        rig.press(KEY_FREQ)
        rig.run(0.6)
    rig.run(6.0)
    check((rd(rig, V_FUNC), rd(rig, V_FREQ), rd(rig, MN_ON)) == (1, 100000, 1), 'at 100 kHz: %r' % (state(rig),))


@case
def a07_func_key_is_the_users_own():
    """The Func key after the find: that mode stays after the lift."""
    rig, src = start()
    clip(rig, src, DutSource('R', 1000.0))
    rig.press(KEY_FUNC)
    rig.run(1.0)
    f = rd(rig, V_FUNC)
    lift(rig, src)
    check(f != 0 and rd(rig, V_FUNC) == f and rd(rig, VW_FIND) == 0, 'Func %d, after the lift %d' % (f, rd(rig, V_FUNC)))


def main():
    sel, bad = sys.argv[1:], 0
    for fn in CASES:
        if sel and not any(fn.__name__.startswith(p) for p in sel):
            continue
        before = L.fails
        try:
            fn()
        except Exception as e:      # a failing case must not hide the others
            check(False, '%s raised %r' % (fn.__name__, e))
        print('%-36s %s' % (fn.__name__, 'ok' if L.fails == before else 'FAIL'), flush=True)
    print('test_own_auto: %d failed' % L.fails)
    sys.exit(1 if L.fails else 0)


if __name__ == '__main__':
    main()
