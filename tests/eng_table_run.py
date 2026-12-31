# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_table_run.py - the built app on the emulated meter with 51 kohm: a generator table of the host's own (request 17: 12 short kicks a period of 5 kHz, their heights along a sine) is played as sent, stays over a restart of
the generator, the resistor reads the same with it, and f 0 brings the sine back.
Argument: the engine's options. Without 0x10 the kicks are sorted out as disturbances, too much work at 5000 batches a second: the watchdog."""
import math, os, struct, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]
import test_own_eng as T
from measure_model import DutSource
DutSource.RS = 136.0; DAC = 0x20010648; F, M = 5000, 600
rig = T.own_rig(DutSource('R', 51e3, noise_lsb=1.0), usb=True, freq=F, cpi=2); rig.wr(T.V_FREQ, F)
own = [2048 + (round(400 * math.cos(2 * math.pi * (j // 50 * 50) / M)) if j % 50 < 12 else 0) for j in range(M)]     # wide kicks: this meter plays only the strongest sine of a table (measure_model _gen_epoch); of kicks one entry wide all are alike
table = lambda: list(struct.unpack('<%dH' % M, b''.join(rig.ask_ok('MEM_READ', struct.pack('<IH', DAC + a, 240)) for a in range(0, 2 * M, 240))))
K = int(sys.argv[2]) if len(sys.argv) > 2 else 3              # waves a batch: 1 = 5000 batches a second, the most the meter takes
plan = lambda f: rig.ask_ok('ENG', struct.pack('<BHIBHHBHHBB', 16, *((f, 225 * K, 128, 1, M, 0, 0, 0, K, 0) if f else (0,) * 10)))
def look(what):
    rig.run(1.)
    for _ in range(12):
        rig.run(.5); e = T.eng(rig); n = T.eng_host.now_of(rig.ask_ok('ENG', b'\1\0\0'))
        if n['ready'] and n['n'] >= 3: break
    print('%-14s %d steps, made %.2f Hz, |Z| %.1f ohm, lost %d, batches with a spike %d of %d' % (what, e.dn, e.hz, abs(n['z']), e.lost, e.spikes, e.batches), flush=True); return abs(n['z']), table()
OPT = int(sys.argv[1], 0) if len(sys.argv) > 1 else 0x8018      # as after a start (0x8008) + 0x10: no sample is left out
rig.ask_ok('ENG', struct.pack('<BH', 5, OPT)); rig.run(.2); plan(F); z0, t0 = look('sine')
for a in range(0, M, 200): rig.ask_ok('ENG', struct.pack('<BH200H', 17, a, *own[a:a + 200]))
z1, t1 = look('kicks'); rig.ask_ok('ENG', b'\4\0\0'); z2, t2 = look('started again'); plan(0); z3, t3 = look('back')
ok = t0 != own and t1 == own and t2 == own and t3 != own and max(t3) - min(t3) > 100 and all(abs(z / 51e3 - 1) < .001 for z in (z0, z1, z2, z3)); print('ok' if ok else 'FAIL'); sys.exit(not ok)
