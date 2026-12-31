# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_load.py F,F,.. - the built app: how much of the time the interrupts of the measurement take at typed frequencies, and that no batch is lost. At 2 clocks an instruction (counted on the
real processor's own timer: see notes); above LIMIT the main loop starves and the watchdog restarts the meter (seen on the meter at 5089 Hz, 5088 batches a second, 2026-12-25)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_eng as T
from measure_model import DutSource

DutSource.RS, LIMIT = 136.0, 75
rig = T.own_rig(DutSource('C', 1e-8, noise_lsb=1.0), usb=True, freq=1000, cpi=2)
m, inside, bad = rig.m, [0.0, 0.0, 0.0], 0              # since when, in all, the longest
irq, back = m._irq, m._exc_return


def _irq():
    n = len(m.tm['active'])
    irq()
    if not n and m.tm['active']:
        inside[0] = m.now()


def _back(p):
    back(p)
    if not m.tm['active']:
        t = m.now() - inside[0]
        inside[1] += t
        inside[2] = max(inside[2], t)


m._irq, m._exc_return = _irq, _back
OPT = int(os.environ.get('NE_OPT', 0))                    # eng.h NE_O_..
if OPT:
    rig.wr(T.NE_RAM + T.eng_host.Eng.want.offset, OPT)
    rig.run(.3)
    assert T.eng(rig).opt == OPT
for f in [int(x) for x in sys.argv[1].split(',')]:
    try:
        rig.wr(T.V_FREQ, f)
        rig.run(1.5)
        a = T.eng(rig)
        inside[1:] = 0.0, 0.0
        t0 = m.now()
        rig.run(1.0)
        e = T.eng(rig)
    except AssertionError as x:
        print('%6d Hz: FAIL %s' % (f, str(x)[:100]), flush=True)
        bad = 1
        break
    load, ok = 100 * inside[1] / (m.now() - t0), e.lost == a.lost
    ok = ok and load < LIMIT
    bad += not ok
    print('%6d Hz: made %.2f, %d batches a second, interrupts %.0f %% of the time, the longest %.0f us, lost %d %s'
          % (f, e.hz, e.batches - a.batches, load, 1e6 * inside[2], e.lost - a.lost, '' if ok else 'FAIL'), flush=True)
sys.exit(bool(bad))
