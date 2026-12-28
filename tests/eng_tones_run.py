#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_tones_run.py - the built app (make own): many sines at once over USB (C_ENG 16 .. 19, eng.h struct ne_tones), a fast table (1.5625 ms) and a slow one (50 ms): the generator plays
the table sent, every place of the sums holds its entry, round after round; again from 0; then the meter measures as before, after request 4, after a setting is changed, and by itself
when the host is silent. Volume 0 over USB and back."""
import ctypes, os, random, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host
import test_own_eng as T
from measure_model import DutSource
from test_own_eng import check
DutSource.RS = 136.0


class Src(DutSource):
    def samples(self, path, adc, channel, times):
        g = path.gen or path._gen_epoch()
        if adc > 2 or not g or g['n'] != 625 or not Src.on:
            return super().samples(path, adc, channel, times)
        base, n = g['t0'] + (g['k_ref'] + 1) * g['period'], g['n']
        tab = [g['table'][int((g['p_ref'] + (t - base) / g['period']) // 1) % n] for t in times]
        return [2048 + (x - 2048) // adc for x in tab]


Src.on, HEAD = False, ctypes.sizeof(eng_host.Tones)
rig = T.own_rig(Src('R', 1000.0), usb=True, freq=1000, cpi=2)
eng = lambda *a: rig.ask_ok('ENG', a[0] if len(a) == 1 else struct.pack(*a))
state = lambda: eng_host.Tones.from_buffer_copy(eng('<BH', 19, 0)[:HEAD])
irq, back, inside = rig.m._irq, rig.m._exc_return, [0.0, 0.0, 0.0]


def _irq():
    n = len(rig.m.tm['active'])
    irq()
    if not n and rig.m.tm['active']:
        inside[0] = rig.m.now()


def _back(p):
    back(p)
    if not rig.m.tm['active']:
        inside[1] += rig.m.now() - inside[0]
        inside[2] = max(inside[2], rig.m.now() - inside[0])


rig.m._irq, rig.m._exc_return = _irq, _back


def table(seed):
    rnd = random.Random(seed)
    x = [2 * rnd.randrange(700, 1350) for _ in range(625)]
    for j in range(0, 625, 200):
        eng(struct.pack('<BH', 16, j) + struct.pack('<%dH' % len(x[j:j + 200]), *x[j:j + 200]))
    check(eng('<BH', 19, 0)[HEAD:HEAD + 400] == struct.pack('<200H', *x[:200]), 'the table did not arrive')
    return x


def sums(n):
    d = b''.join(eng('<BH', 19, j)[HEAD:] for j in range(0, 2 * n, 114))
    return struct.unpack_from('<%dI' % (2 * n), d)


def look(tab, step, a, n, avg, rounds, what):
    t = state()
    check(t.on == 2 and t.rounds == 0 and t.lost == 0, '%s: on %d, rounds left %d, lost %d' % (what, t.on, t.rounds, t.lost))
    s = sums(n)
    whole = len(tab) * step
    for x in range(0, whole, 5):                       # where the generator stood at the first conversion
        if all(s[p] == rounds * sum(tab[(x + a * (p * avg + q)) % whole // step] for q in range(avg)) for p in range(0, n, 7)):
            break
    else:
        raise SystemExit('FAIL %s: the sums are not the table' % what)
    want = [rounds * sum(tab[(x + a * (p * avg + q)) % whole // step] for q in range(avg)) for p in range(n)]
    check(list(s[:n]) == want, '%s: V' % what)
    check(all(2 * y - v == rounds * avg * 2048 for v, y in zip(s[:n], s[n:])), '%s: I' % what)
    print('  %s: %d places right, start at tick %d, V %d .. %d' % (what, n, x, *t.ext[0]), flush=True)


def measuring(what):
    e = T.eng(rig)
    rig.run(1.5)
    h = T.eng(rig)
    check(h.head > e.head + 50 and state().on == 0, '%s: does not measure again' % what)
    z = struct.unpack_from('<I3f', eng('<BH', 1, 0), 32)
    check(z[0] and abs(z[1] / 1000 - 1) < 2e-3, '%s: reads %r' % (what, z))
    print('  %s: measures again, %.2f ohm' % (what, z[1]), flush=True)


rig.run(1.0)
for step, avg, rounds, secs in ((360, 1, 200, .6), (11520, 32, 4, .6)):
    tab, name = table(step), 'step %.1f us' % (step / 144)
    Src.on = True
    inside[1:], t0 = [0.0, 0.0], rig.m.now()
    eng('<BHIIHHHI', 17, 625, step, 225, 1000, avg, 5, rounds)
    rig.run(secs)
    print('  interrupts %.0f %% of the time, the longest %.0f us' % (100 * inside[1] / (rig.m.now() - t0), 1e6 * inside[2]))
    look(tab, step, 225, 1000, avg, rounds, name)
    eng('<BHI', 18, 3, rounds)
    rig.run(secs)
    look(tab, step, 225, 1000, avg, rounds, name + ', again')
    Src.on = False
    if step == 360:
        eng('<BH', 4, 10)
        measuring('request 4')
    else:
        rig.ask_ok('LCR_SET', bytes((2, 3)))
        measuring('another frequency')
table(3)
eng('<BHIIHHHI', 17, 625, 360, 250, 900, 1, 0, 1)
rig.run(.1)
check(state().on == 2, 'third start')
rig.wr(T._H['NE_TON'] + eng_host.Tones.seen.offset, (rig.rd(0x20000480) - 120001) & 0xFFFFFFFF)
rig.run(.1)
measuring('the host silent')
was = rig.rd(0x20001160)
for v in (0, was):
    rig.ask_ok('SET_SET', struct.pack('<BH', 1, v))
    check(rig.rd(0x20001160) == v, 'volume %d' % v)
print('eng_tones_run: OK')
