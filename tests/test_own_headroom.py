# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Rule 7 of meas.s (lyrc802 1.02.80): with the DC offset no range is used whose current amplifier the offset overdrives.

The front end here: 130 ohm source, gains of the meter (V 1753 counts, I 1.72e5 counts at 1 V / 1 A, nominal), the current amplifier
clipped at +-1.65 V (at 1 count = 0.82 mV, c6 0) with the offset's direct current in it (none through a capacitor, all of the wire's
through an inductor), then AC coupled into c6. Per part, level and offset: the cell the meter settles on, its volts, the reading.
Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_headroom.py [k/n: every n-th case from k, to run in parallel]"""
import math
import struct
import sys

import test_own_measure as M
from measure_model import DutSource
from test_own_control import check

KEY_OFFSET = 0x0100
V_LEVEL, V_BIAS, V_RANGE, CODES, V_Z = 0x20001138, 0x2000113C, 0x2000114C, 0x200011C5, 0x200050C4
RAIL, CNT = 1.65, 1.65 / 2048


class Amp(DutSource):
    level = 0.0
    clip = 0            # samples with the current amplifier at its rail
    _gen = None
    dcv = 0.0

    def bias_now(self, path):
        """The offset the DAC table in force carries (620 codes per volt about 2047)."""
        if path.gen is not self._gen:
            self._gen = path.gen
            n = path.gen['n'] if path.gen else 0
            x = struct.unpack('<%dH' % n, bytes(path.m.uc.mem_read(0x20005120, 2 * n)))
            self.dcv = round((sum(x) / n - 2047) / 620, 2) if n else 0.0
        return self.dcv

    def cur(self, f, bias):
        """Source and part, ohm; the direct current."""
        z = self.z(f) + 130
        g = 0.0 if self.kind == 'C' else 1 / (self.esr + 130) if self.kind == 'L' else 1 / z.real
        return z, bias * g

    def samples(self, path, adc, channel, times):
        if adc not in (1, 2, 3):
            return super().samples(path, adc, channel, times)
        g = path.generator(times)
        c5, c6, c8 = path.front_end()
        f = path.frequency()
        if f <= 0:
            return 2048
        z, dc = self.cur(f, self.bias_now(path))
        r = 1.72e5 / math.sqrt(2) * CNT * 10 ** c8
        if adc == 3:                                                # the amplifier's input node (seen on 5.1k: 26 p-p, 7 at 100 kHz; overdriven 2000 / 290 per volt)
            over = r * (self.level * math.sqrt(2) / abs(z) + abs(dc)) > RAIL
            h = 25 + 2000 * self.level * over if f < 20000 else 7 + 290 * self.level * over
            return [2048 + int(round(h / 2 * math.sin(k))) for k in range(len(times))]
        amp = max(abs(x) for x in g) or 1.0
        g = [x * self.level * math.sqrt(2) / amp for x in g]        # the table's peak = the level's
        if adc == 1:
            k = 1753 / math.sqrt(2) * 2 ** c5
            v = [2048 + k * (x * (1 - 130 / z)).real for x in g]
        else:
            raw = [r * ((x / z).real + dc) for x in g]
            u = [min(max(x, -RAIL), RAIL) for x in raw]
            self.clip += u != raw
            m = min(max(r * dc, -RAIL), RAIL)
            v = [2048 + (x - m) / CNT * 2 ** c6 for x in u]
        return [min(max(int(round(x)), 0), 4095) for x in v]


def f32(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def look(rig, wait=3.0):
    """After `wait` s: the cells of the next 0.8 s, |Z| shown."""
    rig.run(wait)
    seen = set()
    for _ in range(8):
        rig.run(0.1)
        b = rig.rd(CODES & ~3) | rig.rd((CODES & ~3) + 4) << 32
        seen.add((b >> 8 & 0xFF, b >> 16 & 0xFF, b >> 32 & 0xFF))
    return seen, struct.unpack('<f', struct.pack('<I', rig.rd(V_Z)))[0]


def volts(src, cell, level, bias, f=1000):
    z, dc = src.cur(f, bias)
    return 1.72e5 / math.sqrt(2) * CNT * 10 ** cell[2] * (level * math.sqrt(2) / abs(z) + dc)


def one(name, src, level, rng=0, freq=1000, same=False, contact=False):
    """Offset off, on, off by its key; contact: the part comes off, the offset goes on, the part is clipped in."""
    src.level = level
    rig = M.own_rig(src, freq=freq, range=rng)
    rig.wr(V_LEVEL, f32(level))
    rig.m.run_for(seconds=0.2)
    off = look(rig)
    if contact:
        kind, val = src.kind, src.value
        src.kind, src.value = 'C', 2.5e-12                          # empty clips: their stray C
        rig.run(1.5)
    src.clip = 0
    rig.press(KEY_OFFSET)
    if contact:
        rig.run(2.0)
        src.kind, src.value = kind, val
    on = look(rig)
    clip, bias = src.clip, rig.rd(V_BIAS)
    line = '%-8s %.2f V range %d %6d Hz%s: off %s |Z| %.5g; on %s |Z| %.5g' % (name, level, rng, freq, ' clipped in with the offset on' if contact else '', sorted(off[0]), off[1], sorted(on[0]), on[1])
    check(bias == 0x3F000000, 'the offset is not on: ' + line)
    check(len(on[0]) == 1 and len(off[0]) == 1, 'hunting: ' + line)
    c, = on[0]
    u = volts(src, c, level, 0.5, freq)
    print('  %s  %.2f V, %d overdriven reads' % (line, u, clip), flush=True)
    check(u <= 1.65, 'overdriven: ' + line)
    check(c[1] < 4 or c[2] == 3 or volts(src, (0, 0, c[2] + 1), level, 0.5, freq) > 1.35, 'a range lower than it must: ' + line)
    check(contact or not clip, 'overdriven on the way: ' + line)
    check(abs(on[1] / off[1] - 1) < 0.01, 'reading moved: ' + line)
    if same:
        check(on[0] == off[0], 'range changed for no reason: ' + line)
    if rng:
        check(c[2] <= rng - 1, 'above the forced range: ' + line)
    rig.press(KEY_OFFSET)
    back = look(rig)
    b, = back[0] if len(back[0]) == 1 else (None,)
    o, = off[0]
    # clipped in with the offset on: the meter keeps the range it found the part with (vw_rfind); else the same cell, or one I gain apart
    # where both fit (1750 counts step up, 1800 step down)
    same_c = b and (contact or b == o or (b[0], b[2]) == (o[0], o[2]) and abs(b[1] - o[1]) == 1)
    check(rig.rd(V_BIAS) == 0 and same_c and abs(back[1] / off[1] - 1) < 0.002, 'not back %r: %s' % (back, line))


def main():
    rs = (10, 200, 470, 2200, 4700, 10e3, 31.55e3, 47e3, 68e3, 120e3, 2.2e6)
    jobs = [(name, lambda v=v, k=k, e=e: Amp(k, v, esr=e), 0.2, rng, f, same) for name, k, v, e, rng, f, same in (
        ('10 nF', 'C', 10e-9, 0.0, 0, 1000, True), ('1 uF', 'C', 1e-6, 0.0, 0, 1000, True), ('1 nF', 'C', 1e-9, 0.0, 0, 10000, True),
        ('10 mH', 'L', 10e-3, 30.0, 0, 10000, False),
        ('31550', 'R', 31.55e3, 0.0, 4, 1000, False), ('3300', 'R', 3.3e3, 0.0, 3, 1000, False), ('300', 'R', 300.0, 0.0, 2, 1000, False))]
    jobs += [('%g' % r, lambda r=r: Amp('R', r), lv, 0, 1000, False) for lv in (0.05, 0.1, 0.2, 0.35) for r in rs]
    jobs = [j + (False,) for j in jobs]
    jobs += [('%g' % r, lambda r=r: Amp('R', r), lv, 0, 1000, False, True) for lv in (0.05, 0.1, 0.35) for r in (10, 470, 10e3, 31.55e3, 2.2e6)]
    jobs += [('%g' % r, lambda r=r: Amp('R', r), lv, 0, f, False, True) for lv in (0.05, 0.1, 0.35) for r, f in ((470, 100000), (4700, 100000), (4700, 30000))]
    k, n = (int(x) for x in sys.argv[1].split('/')) if len(sys.argv) > 1 else (0, 1)
    jobs = jobs[k::n]
    for name, src, lv, rng, f, same, contact in jobs:
        one(name, src(), lv, rng, f, same, contact)
    print('PASS (%d parts)' % len(jobs))


if __name__ == '__main__':
    main()
