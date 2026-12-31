#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_open.py - when does the engine take a part for clipped in or out (eng_core.c nc_contact)? A part near 11 Mohm whose slices swing does not start the average again and again; a real open and a new part are still seen, 10 Mohm too.
Exit 0 = fine."""
import ctypes as C, math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eng_host as H
L = H.load(); L.eng.nb = 104; bad = 0; CODES = 3 | 5 << 3 | 3 << 6; K = L.ne_factor(CODES)


def feed(c, ohm, n, hz=65., swing=.05, tick=[0]):
    """n slices of one wave each: the impedance beats by swing at 5 Hz"""
    for j in range(n):
        tick[0] += int(1000 / hz) if hz < 1000 else 10; z = ohm * (1 + swing * math.sin(2 * math.pi * 5.1 * tick[0] / 1000)); v = 1400.
        s = H.Slice(vr=v, vi=0, ir=0, ii=v * K / z + random.gauss(0, .02), vn=4., in_=4., tick=tick[0], state=1, n=1, hz=hz, level=1024, codes=CODES, k=1); s.vmin = s.imin = 1000; s.vmax = s.imax = 3000
        L.ne_core_add(C.byref(c), C.byref(s), 6)


def check(ok, what):
    global bad
    bad += not ok; print('%s %s' % ('ok  ' if ok else 'FAIL', what))


for hz, near in ((65., 10.89e6), (145., 10.9e6), (10000., 1.09e6)):
    c = H.Core(); feed(c, 5e6 * min(1, 1000 / hz), 200, hz, 0); a, p = c.resets, c.parts; feed(c, near, 700, hz); check(c.resets == a and c.ready == 1 and c.wn > 50, '%g Hz, a part of %.3g Mohm, slices +- 5 %%: %d restarts, window %d frames' % (hz, near / 1e6, c.resets - a, c.wn))
    feed(c, 300e6 * min(1, 1000 / hz), 60, hz, 0); check(c.open == 1, '%g Hz: sockets empty: seen' % hz); p = c.parts
    feed(c, 10e6 * min(1, 1000 / hz), 200, hz, .01); check(c.open == 0 and c.parts == p + 1 and c.ready == 1, '%g Hz: a part of 10 Mohm (at 1 kHz) put in: seen, once' % hz)
c = H.Core(); feed(c, 5e6, 100, 65., 0); feed(c, 300e6, 60, 65., 0); a = c.resets; feed(c, 10.89e6, 700); check(c.resets - a <= 1 and c.wn > 50, '65 Hz, 10.89 Mohm put into empty sockets: %d restart, window %d frames' % (c.resets - a, c.wn))
c = H.Core(); feed(c, 5e6, 100, 48., 0); a = c.resets; feed(c, 15e6, 700, 48.); check(c.resets - a <= 1 and c.wn > 50, '48 Hz, 15 Mohm: %d restart, window %d frames' % (c.resets - a, c.wn))
for hz in (20., 65., 1000.):
    c = H.Core(); feed(c, 5e6, int(4 * min(hz, 100)), hz, 0); a, p = c.resets, c.parts; per = max(1000 / hz, 10)
    for _ in range(10): feed(c, 300e6, max(1, int(150 / per)), hz, 0); feed(c, 5e6, int(1000 / per), hz, 0)
    check(c.resets == a and c.parts == p, '%g Hz: ten breaks of 0.15 s: %d restarts, still the same part' % (hz, c.resets - a))
    t = 0
    while not c.open and t < 100: feed(c, 300e6, 1, hz, 0); t += 1
    check(c.open == 1 and t * per <= 460, '%g Hz: really taken out: seen after %.2f s' % (hz, t * per / 1000))
sys.exit(bad)
