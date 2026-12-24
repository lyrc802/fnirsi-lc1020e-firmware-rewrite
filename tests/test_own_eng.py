#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_eng.py - the build with the new measurement engine (`make -C firmware eng`), emulator tests.

  e01 the meter starts with the 36 KiB GUI heap and measures 1 k; only the engine writes its RAM
  e02 C and assembly agree on the call: ne_plan (float in s0, k in r0, float result in s0)
  e03 the slices of a real run give the part's Z, batches without a gap, at 100 Hz .. 100 kHz
  e04 the ARM code does bit for bit what the same source does on this computer (eng_host.py), the estimate too
  e05 100 kHz: no batch lost while the screens are redrawn and USB is busy; interrupt load
  e06 level, offset, gain: no slice mixes the time before and after a change
  e07 the USB command at 100 kHz while results are asked for too: every slice, bit for bit; the estimate
  e08 rest: no interrupt, the old engine measures on; go on; the generator restart asked for over USB
  e09 100 kHz, 16 or 20 periods in a batch, changed over USB: timers, both engines' reading, the gains
  e10 the new engine makes the reading (option 4, switched over USB): PREC, FAST, another part, and off again
      (locked cells, calibration, part changes: test_eng_host.py h10)
  e11 the new engine alone (option 8): old against new at five frequencies, six parts one after the other
  e12 table, timers, ADCs and DMA after our start as after the old one, at eight settings

Run: PYTHONPATH=$PWD/tests venv/bin/python tests/test_own_eng.py [case prefixes]
"""
import ctypes
import os
import struct
import sys

os.environ['OWN_BUILD'] = 'eng'                         # before meter_model is imported

from unicorn import UC_HOOK_BLOCK, UC_HOOK_CODE     # noqa: E402
from unicorn.arm_const import UC_ARM_REG_R0, UC_ARM_REG_S0       # noqa: E402

import eng_host                                         # noqa: E402

from measure_model import DutSource                     # noqa: E402
from test_own_control import C, KEY_OK, OK2, check, stretch_in           # noqa: E402
from test_own_measure import V_BIAS, V_FREQ, V_LEVEL, V_SPEED, own_rig, tap      # noqa: E402
from test_own_ocal import _equ, INC                     # noqa: E402

NE_RAM, NE_SIZE = _equ('NE_RAM', INC), _equ('NE_RAM_SIZE', INC)
V_Z = 0x200050C4
CAP_V = _equ('CAP_V', INC)
with open(os.path.join(eng_host.ROOT, 'firmware', 'build', 'eng', 'c', 'own_inc.h')) as _f:
    _H = {w[1]: int(w[2].rstrip('U'), 0) for w in map(str.split, _f) if w[:1] == ['#define'] and len(w) == 3}
PR_SER = _H['OWN_PREC'] + _H['PR_SER']
C.update(ENG=_equ('C_ENG', INC))


def bits(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def flt(v):
    return struct.unpack('<f', struct.pack('<I', v & 0xFFFFFFFF))[0]


def eng(rig):
    return eng_host.Eng.from_buffer_copy(rig.rd(NE_RAM, ctypes.sizeof(eng_host.Eng)))


def slices(rig, seconds):
    """The slices made in the next seconds (the ring holds about 1.28 s)."""
    first, out = eng(rig).head, []
    t_end = rig.m.now() + seconds
    while rig.m.now() < t_end:
        rig.run(0.5)
        e = eng(rig)
        check(e.head - first - len(out) < eng_host.SLICES, 'ring overrun in the test')
        out += [e.ring[j % eng_host.SLICES] for j in range(first + len(out), e.head)]
    return out


def z_of(rig, sl):
    """K sum V / sum I of the slices, with the codes the engine saw."""
    w = eng(rig).w_codes
    c5, c6, c8 = w & 0xFF, w >> 8 & 0xFF, w >> 16
    k = 100.0 * 10 ** c8 * 2.0 ** (c6 - c5)
    return k * sum(s.v * s.n for s in sl) / sum(s.i * s.n for s in sl)


def set_freq(rig, f):
    rig.ask_ok('LCR_SET', bytes([2, (100, 120, 1000, 10000, 100000).index(f)]))
    for _ in range(20):                     # until the old engine has ranged and nothing changed for 1.2 s
        st = eng(rig).state
        rig.run(1.2)
        if eng(rig).state == st:
            break
    check(abs(eng(rig).hz / f - 1) < 1e-6, '%d Hz: the engine has %g' % (f, eng(rig).hz))


def one_state(sl, what):
    """The slices of the last state among them; no gap, nothing lost."""
    sl = [s for s in sl if s.state == sl[-1].state]
    check(not any(s.flags for s in sl), '%s: flags %r' % (what, [s.flags for s in sl]))
    return sl


def e01_start(rig):
    ours = [v & ~1 for k, v in rig.m.app_sym.items() if k.startswith(('ne_', 'nc_')) and k not in ('ne_cos', 'ne_cal')]
    lo, hi = min(ours), min(v & ~1 for v in rig.m.app_sym.values() if v & ~1 > max(ours))
    bad = []

    # No write hook: with one, unicorn 2.1.4 skips the first instruction of the block after a conditional store
    # (shown with 15 lines of code, 2026-12-23). Instead: the RAM as our code left it is as it finds it again.
    left = [None]

    def block(uc, a, n, u):
        inside = lo <= a < hi
        if inside and left[0] is not None:
            now = rig.rd(NE_RAM, NE_SIZE)
            if now != left[0]:
                bad.append((a, NE_RAM + next(j for j in range(NE_SIZE) if now[j] != left[0][j])))
            left[0] = None
        elif not inside and left[0] is None:
            left[0] = rig.rd(NE_RAM, NE_SIZE)
    rig.m.uc.hook_add(UC_HOOK_BLOCK, block)
    rig.m.uc.ctl_flush_tb()                             # code translated before the hook would run without it
    rig.run(2.0)
    z = flt(rig.rd(V_Z))
    check(abs(z / 1000.0 - 1) < 0.02, 'e01: 1 k reads %g' % z)
    check(not bad, 'e01: NE_RAM changed from outside %d times, first seen at 0x%08X, address 0x%08X' % ((len(bad),) + (bad or [(0, 0)])[0]))


def e03_slices(rig):
    for f, k in ((100, 1), (1000, 1), (10000, 4), (100000, 20), (120, 1)):
        set_freq(rig, f)
        sl = one_state(slices(rig, 1.0), '%d Hz' % f)
        e = eng(rig)
        check(e.k == k and e.lost == 0, '%d Hz: k %d, lost %d' % (f, e.k, e.lost))
        t = sum(s.n for s in sl) * k / f
        check(abs(t - 1.0) < 0.06, '%d Hz: %.3f s of batches in 1 s' % (f, t))
        z = z_of(rig, sl)
        check(abs(z / 1000.0 - 1) < 1e-3, '%d Hz: 1 k is %r' % (f, z))
        print('  %6d Hz: |Z| %.3f, angle %.5f rad, %d slices, late %d samples' % (f, abs(z), z.imag / z.real, len(sl), e.late))


def e04_same(rig):
    lib = eng_host.load()
    dma, uc = rig.meas.dma[1][4], rig.m.uc
    for f in (1000, 100000):
        set_freq(rig, f)
        rec, size = [], ctypes.sizeof(eng_host.Eng)

        def entry(uc_, a, n, u):
            if len(rec) < 200:
                e = eng(rig)
                rec.append((bytes(e), rig.meas.flags[1] & 0x60000, dma.txnum, rig.rd(0x20000480), rig.rd(CAP_V, 1536)))
        h = uc.hook_add(UC_HOOK_CODE, entry, begin=rig.m.app_sym['ne_irq'] & ~1, end=rig.m.app_sym['ne_irq'] & ~1)
        rig.run(0.5)
        uc.hook_del(h)
        check(len(rec) == 200, 'e04: %d interrupts' % len(rec))
        ctypes.memmove(ctypes.addressof(lib.eng), rec[0][0], size)
        for (st, flags, tx, tick, buf), nxt in zip(rec, rec[1:]):
            e = eng_host.Eng.from_buffer_copy(st)
            ctypes.memmove(lib.buf, buf, 1536)
            for n, v in dict(sts=flags, sts_late=0, txnum=tx, tick=tick, codes=e.w_codes, level=e.w_level, bias=e.w_bias).items():
                lib.reg[n].value = v
            lib.ne_irq()
            want = eng_host.Eng.from_buffer_copy(nxt[0])
            lib.eng.late = want.late
            core = eng_host.Eng.core.offset             # (the main loop works on the estimate meanwhile)
            check(bytes(lib.eng)[:core] == bytes(want)[:core], 'e04: %d Hz: the ARM code and the host differ' % f)
        rec = []                                        # the estimate: the same slices give the same bits

        def step(uc_, a, n, u):
            e = eng(rig)
            if not rec or e.core.seq - rec[-1].core.seq >= 40:
                rec.append(e)
        h = uc.hook_add(UC_HOOK_CODE, step, begin=rig.m.app_sym['ne_step'] & ~1, end=rig.m.app_sym['ne_step'] & ~1)
        rig.run(2.2)
        uc.hook_del(h)
        c = eng_host.Core.from_buffer_copy(rec[0].core)
        for e in rec[1:]:
            for j in range(c.seq, e.core.seq):
                c.seq += 1
                lib.ne_core_add(ctypes.byref(c), ctypes.byref(e.ring[j % eng_host.SLICES]), e.fs)
            check(bytes(c) == bytes(e.core), 'e04: %d Hz: the estimate differs after slice %d' % (f, c.seq))
        check(len(rec) >= 4 and c.wn > 5 and c.ready, 'e04: %d looks, %d frames' % (len(rec), c.wn))
        print('  %6d Hz: estimate the same bits after %d slices, %d frames in it' % (f, c.seq - rec[0].core.seq, c.wn))


def e05_busy(rig):
    # 2 clocks an instruction (5 is the emulator's usual, for code out of flash): the interrupt then takes 23 %
    # of the processor at 100 kHz; counted instruction by instruction it is 3700 of 23040 clocks, 16 %
    rig = own_rig(DutSource('R', 1000.0), usb=True, freq=1000, cpi=2)
    m = rig.m
    irqs = lambda: m.tm['irq_count'].get(76, 0)
    halves = lambda: rig.meas.stats['transfers'][1][4] / 128

    def busy():
        for _ in range(5):
            rig.ask_ok('INFO')
            check(len(rig.ask_ok('MEM_READ', struct.pack('<IH', 0x20000000, 256))) >= 256, 'e05: MEM_READ')
    set_freq(rig, 100000)
    n0, h0, t0, st0 = irqs(), halves(), m.now(), eng(rig).state
    for ms in (1200, 60, 1200):                         # Settings and back: whole screens drawn
        tap(rig, KEY_OK, ms)
        busy()
    e = eng(rig)
    print('  %d interrupts, %.1f halves in %.2f s, lost %d, late %d of 128 samples, longest time without a main-loop pass %.3f s'
          % (irqs() - n0, halves() - h0, m.now() - t0, e.lost, e.late, stretch_in(m, t0, m.now())))
    check(e.lost == 0, 'e05: %d batches lost' % e.lost)
    check(halves() - h0 - (irqs() - n0) < 5 * (e.state - st0 + 1), 'e05: halves without an interrupt')
    # a save: flash is erased, the processor stops; what is lost must be marked
    first = e.head
    rig.ask_ok('SET_SAVE', OK2, timeout=5.0)
    rig.run(0.3)
    e = eng(rig)
    sl = [e.ring[j % eng_host.SLICES] for j in range(max(first, e.head - 127), e.head)]
    marked = [s for s in sl if s.flags]
    print('  a save: lost %d times, %d of %d slices marked' % (e.lost, len(marked), len(sl)))
    check(all(s.flags == eng_host.F_LOST for s in marked) and (len(marked) > 0) == (e.lost > 0), 'e05: marks after a save')
    check(all(abs(abs(s.v / s.i) / abs(sl[-1].v / sl[-1].i) - 1) < 1e-4 for s in sl), 'e05: a wrong slice around the save')


def e06_change(rig):
    set_freq(rig, 1000)
    first = eng(rig).head
    sl = []
    for item, v in ((3, 0), (3, 2), (4, 1), (4, 0), (3, 1)):    # level 0.1, 0.6 V, offset on, off, level 0.3 V
        rig.ask_ok('LCR_SET', bytes([item, v]))
        sl += slices(rig, 1.0)
    by = {}
    for s in sl:
        by.setdefault(s.state, []).append(s)
    for st, x in sorted(by.items()):
        v = [abs(s.v) for s in x]
        check(max(v) / min(v) - 1 < 1e-4, 'e06: state %d holds V %.2f..%.2f counts' % (st, min(v), max(v)))
        z = [abs(s.v / s.i) for s in x]
        check(max(z) / min(z) - 1 < 1e-4, 'e06: state %d holds V / I %.6f..%.6f' % (st, min(z), max(z)))
    print('  %d states, %d slices, each state one level' % (len(by), len(sl)))
    check(len(by) >= 5, 'e06: %d states' % len(by))


def e07_usb(rig):
    set_freq(rig, 100000)
    host, want = [], []
    seq = eng(rig).head
    t_end, polls = rig.m.now() + 2.0, 0
    while rig.m.now() < t_end:
        h, sl = eng_host.slices_of(rig.ask_ok('ENG', b'\0' + struct.pack('<I', seq)))
        check(h['first'] == seq and h['lost'] == 0, 'e07: %r' % h)
        e = eng(rig)
        want += [bytes(e.ring[j % eng_host.SLICES]) for j in range(seq, seq + h['n'])]
        host += [bytes(s) for s in sl]
        seq += h['n']
        polls += 1
        if h['n'] < 7:                          # caught up: the old engine's result, as the recorder does
            rig.ask_ok('MEASURE')
            rig.ask_ok('OCAL_RAW')
    check(host == want and len(host) > 180, 'e07: %d slices in 2 s, the same: %s' % (len(host), host == want))
    h = eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0'))
    check(h['ready'] == 1 and h['n'] >= 5 and abs(h['z'] / 1000 - 1) < 1e-3 and abs(h['fast'] / 1000 - 1) < 1e-3, 'e07: the estimate %r' % h)
    print('  %d slices in %d answers; estimate %.4f ohm +- %.1f ppm from %d frames' % (len(host), polls, abs(h['z']), h['se'][0] * 1e6, h['n']))


def e08_turns(rig):
    set_freq(rig, 100000)
    ask = lambda op, a: rig.ask_ok('ENG', struct.pack('<BH', op, a))
    irqs = lambda: rig.m.tm['irq_count'].get(76, 0)
    ask(3, 0)
    n, h, r0 = irqs(), eng(rig).head, rig.ask_ok('OCAL_RAW')      # (its first word: the window number)
    rig.run(1.0)
    check((irqs(), eng(rig).head) == (n, h), 'e08: the engine does not rest')
    r1 = rig.ask_ok('OCAL_RAW')
    check(struct.unpack_from('<I', r1)[0] >= struct.unpack_from('<I', r0)[0] + 3, 'e08: the old engine stands still')
    ask(4, 100)                                         # a restart while it rests: it must stay off
    rig.run(1.0)
    check((irqs(), eng(rig).head) == (n, h), 'e08: the restart woke it')
    ask(3, 1)
    sl = one_state(slices(rig, 0.5), 'e08')
    check(len(sl) >= 45, 'e08: %d slices after it goes on' % len(sl))
    st, g = eng(rig).state, rig.rd(0x200011FC)
    ask(4, 100)
    rig.run(0.05)
    check(eng(rig).state == st, 'e08: the restart came too early')
    rig.run(1.0)
    check(eng(rig).state > st and eng(rig).lost == 0, 'e08: no restart')
    z = z_of(rig, one_state(slices(rig, 0.5), 'e08 after the restart'))
    check(abs(z / 1000.0 - 1) < 1e-3, 'e08: %r after the restart' % z)
    check(abs(flt(rig.rd(V_Z)) / 1000.0 - 1) < 0.02, 'e08: the old engine reads %g' % flt(rig.rd(V_Z)))


def e09_option(rig):
    rig = own_rig(DutSource('R', 1000.0), usb=True, freq=100000)
    got = []
    for o, k, ar in ((0, 20, 224), (1, 16, 179), (0, 20, 224), (3, 16, 179), (0, 20, 224)):
        rig.ask_ok('ENG', b'\5' + struct.pack('<H', o))
        rig.run(2.0)
        e = eng(rig)
        sl = one_state(slices(rig, 0.5), 'e09')
        z, old = z_of(rig, sl), flt(rig.rd(V_Z))
        got.append((o, e.k, rig.rd(0x40012C2C) & 0xFFFF, abs(z), old, bytes(rig.rd(0x200011C5, 4))))
        print('  option %d: k %d, TIM1 AR %d, new %.3f, old %.3f, lost %d, slices of %d batches' % (o, e.k, got[-1][2], abs(z), old, e.lost, sl[0].n))
        check((e.opt, e.k, got[-1][2]) == (o, k, ar) and e.lost == 0, 'e09: option %d' % o)
        check(abs(z / 1000.0 - 1) < 1e-3 and abs(old / 1000.0 - 1) < 0.02, 'e09: 1 k is %r / %g' % (z, old))
    check(len({(g[5][0], g[5][1], g[5][3]) for g in got}) == 1, 'e09: another cell: %r' % got)


def e10_reading(rig):
    dut = DutSource('R', 1000.0)
    rig = own_rig(dut, usb=True, freq=1000)
    now = lambda: eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0'))

    def see(what, by, z, tol=2e-4):
        h, r = now(), flt(rig.rd(V_Z))
        ser = flt(rig.rd(PR_SER))
        print('  %-26s by %d: %.4f ohm, claims %.1f ppm; window of %d frames %.4f' % (what, h['by'], r, ser * 1e6, h['n'], abs(h['z'])))
        check(h['by'] == by, 'e10 %s: by %d' % (what, h['by']))
        check(abs(r / z - 1) < tol, 'e10 %s: %g' % (what, r))
        if by == 2:
            check(20e-6 <= ser < 1e-3 and abs(r / abs(h['z']) - 1) < 5e-5, 'e10 %s: error %g, window %r' % (what, ser, h['z']))
        return r

    rig.run(4.0)
    old = see('option off, PREC', 0, 1000.0, 2e-3)
    rig.ask_ok('ENG', b'\5' + struct.pack('<H', eng_host.O_READ))
    rig.run(4.0)
    new = see('option on, PREC', 2, old)
    rig.wr(V_SPEED, 2)
    rig.run(1.5)
    see('FAST', 1, new)
    rig.wr(V_SPEED, 1)
    rig.run(1.5)
    see('PREC again', 2, new)
    dut.value = 1030.0
    rig.run(3.0)
    see('1030 ohm', 2, new * 1.03, 5e-4)
    raw = rig.ask_ok('OCAL_RAW')
    rig.run(0.6)
    check(rig.ask_ok('OCAL_RAW') != raw, 'e10: the raw record stands still')
    rig.ask_ok('ENG', b'\5\0\0')
    rig.run(3.0)
    see('option off again', 0, new * 1.03, 5e-4)


def e11_alone(rig):
    """Its own rig per case would take long: one, with everything in a row."""
    dut = DutSource('R', 1000.0, noise_lsb=1.0)
    rs, DutSource.RS = DutSource.RS, 130.0
    rig = own_rig(dut, usb=True, freq=1000)
    codes = lambda: tuple(rig.rd8(a) for a in (0x200011C5, 0x200011C6, 0x200011C8))
    z = lambda: (flt(rig.rd(V_Z)), flt(rig.rd(0x200050CC)))
    option = lambda o: rig.ask_ok('ENG', b'\5' + struct.pack('<H', o))
    pair = lambda: [(option(o), rig.run(2.6), codes(), z())[2:] for o in (0, eng_host.O_ALL)]

    def settings(text, tol=3e-4):
        old, new = pair()
        print('  %-26s old %r %.6g ohm %.3f deg, new %r %.6g ohm %.3f deg' % ((text, old[0]) + old[1] + (new[0],) + new[1]), flush=True)
        check(eng(rig).m.own == 1, 'e11 %s: the new engine does not measure' % text)
        check(abs(new[1][0] / old[1][0] - 1) < tol and abs(new[1][1] - old[1][1]) < 0.05, 'e11 %s: old %r, new %r' % (text, old, new))

    rig.run(2.0)
    settings('1 k, 1 kHz')
    for f in (5000, 60, 73000, 100000):
        rig.wr(V_FREQ, f)
        rig.ask_ok('ENG', b'\4\1\0')
        settings('1 k, %d Hz' % f)
    rig.wr(V_FREQ, 1000)
    rig.ask_ok('ENG', b'\4\1\0')
    rig.run(1.5)
    # parts one after the other: how long until the reading is right, how many changes
    for r in (10.0, 470e3, 1e9, 5100.0, 47.0, 10e3):
        dut.value, t0, n0 = r, rig.m.now(), eng(rig).m.moves
        while rig.m.now() - t0 < 3 and not abs(z()[0] / r - 1) < 1e-3:
            rig.run(0.05)
        t = rig.m.now() - t0
        rig.run(0.7)
        print('  -> %8g ohm: right after %.2f s, %d changes, cell %r, %.6g' % (r, t, eng(rig).m.moves - n0, codes(), z()[0]), flush=True)
        if r < 1e8:
            check(t < 1.0 and abs(z()[0] / r - 1) < 1e-3, 'e11: %g ohm reads %g after %.2f s' % (r, z()[0], t))
    e = eng(rig)
    check(e.lost == 0, 'e11: %d batches lost' % e.lost)
    DutSource.RS = rs


def e12_start(rig):
    """The same end state of the hardware after the old start and after ours."""
    rs, DutSource.RS = DutSource.RS, 130.0      # without it 1.1 V at 100 kHz overloads, with either engine
    rig = own_rig(DutSource('R', 1000.0, noise_lsb=1.0), usb=True, freq=1000)
    rig.run(1.5)
    regs = [('TIM8', 0x40013400, (0x04, 0x08, 0x0C, 0x18, 0x1C, 0x20, 0x28, 0x2C, 0x30, 0x44)), ('TIM1', 0x40012C00, (0x04, 0x08, 0x0C, 0x18, 0x1C, 0x20, 0x28, 0x2C, 0x30, 0x3C, 0x44)),
            ('DAC', 0x40007400, (0,)), ('DMA V', 0x40020008, (0, 8, 12)), ('DMA I', 0x40020094, (0, 8, 12)), ('DMA 3', 0x40020458, (0, 8, 12)), ('DMA DAC', 0x40020430, (0, 8, 12))]
    regs += [('ADC%d' % (i + 1), b, (0x04, 0x08, 0x0C, 0x10, 0x2C, 0x30, 0x34, 0x58, 0x60)) for i, b in enumerate((0x40020800, 0x40020C00, 0x40021800))]
    for f, level, bias in ((1000, 0.2, 0.0), (60, 0.6, 0.0), (120, 1.0, 0.0), (4501, 0.05, 0.0), (33333, 0.2, 0.5), (73000, 0.35, 0.0), (100000, 0.2, 0.5), (100000, 1.1, 0.0)):
        rig.wr(V_FREQ, f)
        rig.wr(V_LEVEL, struct.pack('<f', level))
        rig.wr(V_BIAS, struct.pack('<f', bias))
        got = []
        for o in (0, eng_host.O_ALL):
            rig.ask_ok('ENG', b'\5' + struct.pack('<H', o))
            rig.run(2.0)        # (the level limit has to know the part again after a change)
            rig.ask_ok('ENG', b'\4\1\0')
            rig.run(0.5)
            check(eng(rig).m.own == (o != 0), 'e12: owner with option %d' % o)
            d = dict(('%s +%02X' % (n, x), rig.rd(b + x)) for n, b, off in regs for x in off)
            d['level'], d['clamped'] = rig.rd(V_LEVEL), rig.rd(_H['OWN_OCAL'] + 0x18)
            d['table'] = rig.rd(_H['NE_DAC'], 1250)[:2 * rig.meas.dma[1][2].init]
            d['length'] = rig.meas.dma[1][2].init
            if o and eng(rig).neg:      # at a multiple of the mains it may stand turned round just now
                t = struct.unpack('<%dH' % d['length'], d['table'])
                d['table'] = struct.pack('<%dH' % d['length'], *(eng(rig).td - x for x in t))
            got.append(d)
        diff = dict((n, (got[0][n], got[1][n])) for n in got[0] if got[0][n] != got[1][n])
        print('  %6d Hz %.2f V offset %g: %d entries, %s' % (f, level, bias, got[1]['length'],
              'all the same' if not diff else ', '.join('%s %s' % (n, 'differs' if n == 'table' else '%X / %X' % x) for n, x in diff.items())), flush=True)
        check(not diff, 'e12: %r' % sorted(diff))
    DutSource.RS = rs


def e02_call(rig):
    m = rig.m
    end = m.st['end']
    n0 = eng(rig).state
    for n, (hz, k) in enumerate(((100.0, 1), (100000.0, 20)), n0 + 1):
        m.uc.reg_write(UC_ARM_REG_S0, bits(hz))
        check(m.call(m.app_sym['ne_plan'], k) is not None, 'e02: ne_plan did not return')
        t = m.uc.reg_read(UC_ARM_REG_S0)
        check(t == bits(k / hz), 'e02: ne_plan(%g, %d) = %g' % (hz, k, flt(t)))
        check(struct.unpack('<IIf', rig.rd(NE_RAM + 12, 12)) == (n, k, hz), 'e02: state after ne_plan')
    m.st['end'] = end


def main():
    rig = own_rig(DutSource('R', 1000.0), usb=True, freq=1000)
    for fn in (e01_start, e03_slices, e04_same, e05_busy, e06_change, e07_usb, e08_turns, e09_option, e10_reading, e11_alone, e12_start, e02_call):    # e02 calls into the running image: last
        if len(sys.argv) > 1 and not fn.__name__.startswith(tuple(sys.argv[1:])):
            continue
        fn(rig)
        print('PASS %s' % fn.__name__, flush=True)
    print('test_own_eng: OK')


if __name__ == '__main__':
    main()
