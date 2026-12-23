# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_ptype.py - own/view.s: a part type picked by hand stays across the C readings (v1.02.45).

Checks, in a stopped own_rig (test_own_measure), calling the functions of the built image:
  - vw_pmatch: nothing picked -> item 0; the same name, else the first of the family, in each list;
  - vw_keep: eq only when frequency (F_AUTOF: VW_AFSET), level, offset and range AUTO are the item's;
  - the flow: RANGE to CERAMIC in [C], then C:ESR (CERAMIC at 100 kHz, applied), then C:D (CERAMIC, auto
    frequency kept at 100 kHz, no restart), then Func R (the pick forgotten);
  - the lists: vl_esr has CERAMIC, vl_d's CERAMIC / FILM have F_AUTOF.

Usage: venv/bin/python -I tests/test_own_ptype.py   (from the repository root; needs unicorn)
"""
import os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_own_measure as M
from measure_model import DutSource
from unicorn.arm_const import UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_CPSR

OWN_RAM = 0x20018000
OWN_PICK = OWN_RAM + 0x4800
OWN_ENG = OWN_RAM + 0x4D40
EN_PNAME, EN_PMAT = 0x00, 0x04
VW_CH, VW_LIST, VW_SEC, VW_OLDL, VW_AFSET, VW_LCK = 0x04, 0x08, 0x00, 0x114, 0x14C, 0x208
V_FREQ, V_LEVEL, V_BIAS, V_FUNC, V_RANGE = 0x20001144, 0x20001138, 0x2000113C, 0x20001148, 0x2000114C
V_CIRCUIT, V_SECONDARY = 0x20001154, 0x200011E8
LV2 = 0x3E4CCCCD
IT_SIZE, L_ITEMS, F_AUTOF = 16, 4, 2

fails = checks = 0


def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


rig = M.own_rig(DutSource('C', 1e-7))
rig.run(0.5)
uc = rig.m.uc
S = rig.s


def call(name, *regs):
    """name(r0..r3) -> (r0, r1, r2, Z flag); the CPU context restored."""
    ctx = uc.context_save()
    r0 = rig.m.call(S[name], *regs)
    r1, r2 = uc.reg_read(UC_ARM_REG_R1), uc.reg_read(UC_ARM_REG_R2)
    z = (uc.reg_read(UC_ARM_REG_CPSR) >> 30) & 1
    end = rig.m.st['end']
    uc.context_restore(ctx)
    check(end == 'return', '%s did not return: %r' % (name, end))
    rig.m.st['end'] = None
    return r0, r1, r2, z


def wr(a, v):
    uc.mem_write(a, struct.pack('<I', v & 0xFFFFFFFF))


def rdw(a):
    return struct.unpack('<I', bytes(uc.mem_read(a, 4)))[0]


def names(lst):
    n = rdw(lst)
    return [rdw(lst + L_ITEMS + i * IT_SIZE) for i in range(n)]


def item(lst, i):
    return lst + L_ITEMS + i * IT_SIZE


N = {k: S['vn_' + k] for k in ('elco', 'tant', 'ceramic', 'x7r', 'c0g', 'film', 'pp', 'pet')}

# ------------------------------------------------------------------ the lists
check(names(S['vl_esr']) == [N['elco'], N['tant'], N['ceramic'], N['film']], 'vl_esr: ELCO TANTAL CERAMIC FILM')
check(rdw(item(S['vl_esr'], 2) + 4) == 100000, 'vl_esr CERAMIC at 100 kHz')
for i in (2, 3):
    check(rdw(item(S['vl_d'], i) + 12) & F_AUTOF, 'vl_d item %d has F_AUTOF' % i)

# ------------------------------------------------------------------ vw_pmatch (and vw_fam through it)
wr(OWN_ENG + EN_PNAME, 0)
_, r1, r2, _ = call('vw_pmatch', S['vl_esr'])
check((r1, r2) == (0, 0), 'pmatch nothing picked: (%d, %d)' % (r1, r2))
cases = [('ceramic', 'vl_esr', 2), ('ceramic', 'vl_health', 2), ('c0g', 'vl_c', 2), ('c0g', 'vl_health', 3),
         ('pp', 'vl_c', 3), ('pet', 'vl_esr', 3), ('film', 'vl_health', 4), ('tant', 'vl_d', 1),
         ('x7r', 'vl_d', 2), ('elco', 'vl_health', 0)]
for k, lst, want in cases:
    wr(OWN_ENG + EN_PNAME, N[k])
    _, r1, r2, _ = call('vw_pmatch', S[lst])
    check((r1, r2) == (want, 1), 'pmatch %s in %s: (%d, %d), want (%d, 1)' % (k, lst, r1, r2, want))
wr(OWN_ENG + EN_PNAME, S['vn_l1'])               # an L band name: no family
_, r1, r2, _ = call('vw_pmatch', S['vl_c'])
check((r1, r2) == (0, 0), 'pmatch L name in vl_c: (%d, %d)' % (r1, r2))
wr(OWN_ENG + EN_PNAME, 0)


# ------------------------------------------------------------------ vw_keep
def settings(f, afset, lv=LV2, bias=0, circ=1, rng=0):
    wr(V_FREQ, f); wr(OWN_PICK + VW_AFSET, afset); wr(V_LEVEL, lv); wr(0x20018000 + 0x4D34, lv); wr(V_BIAS, bias)
    wr(V_CIRCUIT, circ); wr(V_RANGE, rng)


esr_cer = item(S['vl_esr'], 2)                   # 100 kHz, series
d_cer = item(S['vl_d'], 2)                       # F_AUTOF, circuit auto
settings(100000, 0)
check(call('vw_keep', esr_cer)[3] == 1, 'keep ESR CERAMIC at 100 kHz series')
for kw, msg in [(dict(f=10000, afset=0), 'frequency'), (dict(f=100000, afset=0, lv=0x3F19999A), 'level'),
                (dict(f=100000, afset=0, bias=0x3F000000), 'offset'), (dict(f=100000, afset=0, rng=2), 'range')]:
    settings(**kw)
    check(call('vw_keep', esr_cer)[3] == 0, 'no keep ESR CERAMIC: other %s' % msg)
settings(100000, 100000, circ=0)
check(call('vw_keep', d_cer)[3] == 1, 'keep D CERAMIC: auto frequency at VW_AFSET')
settings(100000, 1000, circ=0)
check(call('vw_keep', d_cer)[3] == 0, 'no keep D CERAMIC: FREQ by hand (not VW_AFSET)')
settings(100000, 100000, circ=1)
check(call('vw_keep', d_cer)[3] == 1, 'keep D CERAMIC from series: the circuit is only the display model')

# ------------------------------------------------------------------ the flow
wr(V_FUNC, 2)
wr(OWN_PICK + VW_SEC, 0)                         # [C]: vl_c
wr(OWN_PICK + VW_LIST, 0)
wr(OWN_PICK + VW_OLDL, 0)
wr(OWN_PICK + VW_CH, 0)
call('vw_enter')                                 # ELCO applied
check(rdw(OWN_PICK + VW_LIST) == S['vl_c'] and rdw(OWN_PICK + VW_CH) == 0, 'start: vl_c ELCO')
check(rdw(OWN_ENG + EN_PNAME) == 0, 'start: nothing picked')
call('vw_step', S['vl_c'], 1)
call('vw_step', S['vl_c'], 1)                    # RANGE twice: CERAMIC
check(rdw(OWN_PICK + VW_CH) == 2, '[C] CERAMIC picked: VW_CH %d' % rdw(OWN_PICK + VW_CH))
check(rdw(OWN_ENG + EN_PNAME) == N['ceramic'], 'EN_PNAME = CERAMIC')
check(rdw(V_FREQ) == 1000, '[C] CERAMIC starts at 1 kHz: %d' % rdw(V_FREQ))

wr(OWN_PICK + VW_SEC, 1); wr(V_SECONDARY, 0)    # C:ESR
wr(OWN_PICK + VW_OLDL, rdw(OWN_PICK + VW_LIST))
wr(OWN_PICK + VW_LCK, 4)
call('vw_enter')
check(rdw(OWN_PICK + VW_LIST) == S['vl_esr'] and rdw(OWN_PICK + VW_CH) == 2, 'C:ESR on CERAMIC')
check(rdw(V_FREQ) == 100000 and rdw(OWN_PICK + VW_LCK) == 0, 'C:ESR applied: 100 kHz, restart (%d, LCK %d)'
      % (rdw(V_FREQ), rdw(OWN_PICK + VW_LCK)))

wr(V_SECONDARY, 2)                               # C:D: CERAMIC, auto frequency from 100 kHz
wr(OWN_PICK + VW_OLDL, rdw(OWN_PICK + VW_LIST))
wr(OWN_PICK + VW_LCK, 4)
call('vw_enter')
check(rdw(OWN_PICK + VW_LIST) == S['vl_d'] and rdw(OWN_PICK + VW_CH) == 2, 'C:D on CERAMIC')
check(rdw(V_FREQ) == 100000 and rdw(OWN_PICK + VW_LCK) == 4, 'C:D kept: 100 kHz, no restart (%d, LCK %d)'
      % (rdw(V_FREQ), rdw(OWN_PICK + VW_LCK)))
check(rdw(V_CIRCUIT) == 0, 'C:D: circuit auto (item) without a restart: %d' % rdw(V_CIRCUIT))

wr(V_FUNC, 1)                                    # Func R: forgotten
call('vw_enter')
check(rdw(OWN_ENG + EN_PNAME) == 0, 'Func R: the pick forgotten')
wr(V_FUNC, 2)
wr(OWN_PICK + VW_SEC, 0)
wr(OWN_PICK + VW_OLDL, 0)
call('vw_enter')
check(rdw(OWN_PICK + VW_CH) == 0, 'back to C: ELCO')

print('%d checks, %d failed' % (checks, fails))
sys.exit(1 if fails else 0)
