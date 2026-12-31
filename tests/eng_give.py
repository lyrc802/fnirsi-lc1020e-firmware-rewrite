# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_give.py - a sampling plan over USB (eng_usb.c request 16) on this computer: taken as it was sent, refused where timers or converters cannot do it, gone after f 0 and after a start; and the 16 moments of
sampling each come once a round, two conversions never closer than 64 ticks, in both orders (eng_isr.c ne_after). Python 3, no packages."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ctypes as C, eng_host
LIB = eng_host.load(); bad = 0; LIB.ne_wave(100); LIB.ne_arm(LIB.ne_wave(100)); out = C.create_string_buffer(512)
def give(f, a=0, n=0, many=0, m=0, small=0): return LIB.ne_cmd(struct.pack('<BHIBHHB', 16, f, a, n, many, m, small), 13, out) & 0xFFFFFFFF
def check(ok, what):
    global bad
    bad += not ok; print('ok  ' if ok else 'FAIL', what)
for f, a, n, many, m, small in ((500, 2250, 128, 30, 600, 1), (500, 2250, 128, 15, 600, 0), (20, 56250, 128, 750, 625, 1), (1000, 1125, 128, 15, 600, 1), (400, 3000, 120, 1, 400, 0)):
    s = give(f, a, n, many, m, small); LIB.ne_wave(77); w = LIB.ne_wave(f).contents; LIB.ne_arm(LIB.ne_wave(f))
    check(s == 0 and (w.a, w.n, w.m, w.k, w.per, w.wait, LIB.eng.many) == (a, n, m, 1, 1, 3, many), '%d Hz, %d conversions a wave, %.2f us, %d steps, small %d: taken as sent' % (f, n * many, a / many / 144, m, small))
    t, i, seen, near = a // many, 0, [], 1e9
    for _ in range(16):
        j = (i + 7) % 16 if not small else (i - 2 if i > 1 else 0) if i & 1 else (i + 2 if i < 14 else 15); near = min(near, t + (j - i) * t / 16); i = j; seen.append(i)
    check(sorted(seen) == list(range(16)) and near >= 64, '   16 different moments, the closest two conversions %.0f ticks' % near)
for x, what in (((500, 2250, 128, 45, 600, 1), 'closer than a conversion takes'), ((500, 2250, 128, 7, 600, 0), 'no whole ticks'), ((500, 2250, 128, 30, 611, 1), 'steps that do not divide the wave'), ((600, 2250, 128, 30, 600, 1), 'another frequency than it makes')):
    check(give(*x) != 0, 'refused: ' + what)
    LIB.ne_wave(77); check(LIB.ne_wave(x[0]).contents.wait != 3, '   and not used')
give(500, 2250, 128, 30, 600, 1); check(give(0) == 0, 'f 0: none'); LIB.ne_wave(77); check(LIB.ne_wave(500).contents.wait != 3, '   the usual plan again')
# the group: 16 moments from, from + by ..
ar = C.c_uint32.in_dll(LIB, 'nh_ar')                       # the timer as the generator's start would set it
def group(f, a, n, many, m, start, by): return LIB.ne_cmd(struct.pack('<BHIBHHBHH', 16, f, a, n, many, m, 0, start, by), 17, out) & 0xFFFFFFFF
for f, a, n, many, m, start, by in ((20, 60000, 120, 5, 600, 0, 50), (20, 60000, 120, 5, 600, 11000, 50), (20, 60000, 120, 5, 600, 300, 1), (100, 12000, 120, 5, 600, 700, 60), (300, 4000, 120, 5, 600, 0, 45)):
    s = group(f, a, n, many, m, start, by); t = a // many; ar.value = t - 1; LIB.ne_wave(77); LIB.ne_arm(LIB.ne_wave(f)); h = LIB.shift
    check(s == 0 and list(h.tick) == [start + i * by for i in range(16)] and max(h.tick) + 14 <= t, '%d Hz: a group from %d, %d ticks apart, in %d: as sent' % (f, start, by, t))
for x, what in (((20, 60000, 120, 5, 600, 11500, 50), 'beyond the time between two conversions'), ((300, 4000, 120, 5, 600, 0, 60), 'too wide for it')): check(group(*x) != 0, 'refused: a group ' + what)
give(500, 2250, 128, 15, 600, 0); ar.value = 149; LIB.ne_wave(77); LIB.ne_arm(LIB.ne_wave(500)); check(list(LIB.shift.tick) == [(i * 150 + 8) // 16 for i in range(16)], 'without a group: spread evenly as before')
# a table of the host's own (request 17)
TAB = (C.c_uint16 * 625).in_dll(LIB, 'nh_tab')
def table(at, x): return LIB.ne_cmd(struct.pack('<BH%dH' % len(x), 17, at, *x), 3 + 2 * len(x), out) & 0xFFFFFFFF
own = [2048 + (j % 50 == 0) * 200 for j in range(600)]
give(0); LIB.ne_wave(77); LIB.ne_wave(5000); LIB.eng.dn = 600; check(table(0, own[:240]) == 3, 'a table without a plan: not now')
def plan5k(): s = give(5000, 225, 128, 1, 600, 0); LIB.ne_wave(77); LIB.ne_wave(5000); LIB.eng.dn = 600; LIB.eng.tn = LIB.eng.un = 600; LIB.eng.again = 0; return s
check(plan5k() == 0 and LIB.shift.own == 0, '5000 Hz, 600 steps of 48 ticks: taken, still the sine')
check(table(0, own[:240]) == 0 and LIB.shift.own == 0 and LIB.eng.again == 0 and LIB.eng.tn == LIB.eng.un == 0, 'its first part: in, the interrupt leaves the table alone, no restart yet')
check(table(240, own[240:480]) == 0 and table(480, own[480:]) == 0 and list(TAB)[:600] == own and LIB.shift.own == 600 and LIB.eng.again != 0, 'all of it: as sent, the generator starts again')
for at, x, what in ((599, [2048, 2048], 'beyond the end'), (0, [4096], 'more than 12 bits'), (0, [], 'nothing in it')): check(table(at, x) == 2 and list(TAB)[:600] == own, 'refused: ' + what)
LIB.ne_wave(77); check(table(0, own[:10]) == 3, 'another frequency in use: not now')
plan5k(); check(LIB.shift.own == 0, 'the plan once more: the sine again')
print('%d wrong' % bad); sys.exit(bool(bad))
