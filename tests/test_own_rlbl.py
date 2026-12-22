# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""test_own_rlbl.py - own/rlbl.s: own_range_ptr returns the RANGE field text.

Runs own_range_ptr of firmware/build/own/app_own.elf under Unicorn for every Func (and AUTO
class), frequency and range, and checks the text it returns and the MF_RLBL word it stores:
the vendor names for R, Z, AUTO undecided / R and frequencies outside the six; a C or L band (no
unit letter) otherwise; range AUTO as the range in use (byte 0x200011C8 0..3, v1.02.6). Also checks every band text against C = 1 / (2 pi f |Z|), L = |Z| /
(2 pi f) at the boundaries R / sqrt(10), R * sqrt(10), and its width (70 pixels at most, the columns are 80 apart, in the font 0x0802ce5c, its characters only
only characters of the font 0x0802ce5c).

Usage: venv/bin/python -I tests/test_own_rlbl.py   (needs unicorn and arm-none-eabi-nm)
"""
import math, os, struct, subprocess, sys
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS
from unicorn.arm_const import UC_ARM_REG_PC, UC_ARM_REG_LR, UC_ARM_REG_SP, UC_ARM_REG_R1, UC_ARM_REG_R4

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ELF = os.path.join(REPO, 'firmware', 'build', 'own', 'app_own.elf')
BIN = os.path.join(REPO, 'firmware', 'build', 'own', 'APP_OWN.bin')
APP = 0x08006000
V_FREQ, V_FUNC, V_RANGE = 0x20001144, 0x20001148, 0x2000114C
NAMES = 0x20000244
V_C8 = 0x200011C8                    # the range in use, 0..3
OWN_FUNC = 0x20018000 + 0x5DE0
MF_AUTO, MF_RLBL = 0x10, 0xA0
RET = 0x20000F00                     # a halt address in RAM (bkpt never reached: stop at it)
FONT = set('\n %+,-./0123456789:=ABCDEFGHIJKLMNOPQRSTUVWXYZ[]abcdefghijklmnopqrstuvwxyz')
VENDOR = ['AUTO', 'n100', 'n1k', 'n10k', 'n100k']   # stand-in names in the RAM table

syms = {}
for line in subprocess.run(['arm-none-eabi-nm', ELF], capture_output=True, text=True, check=True).stdout.split('\n'):
    p = line.split()
    if len(p) == 3:
        syms[p[2]] = int(p[0], 16)

uc = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
img = open(BIN, 'rb').read()
uc.mem_map(0x08000000, 0x80000)
uc.mem_write(APP, img)
uc.mem_map(0x20000000, 0x20000)
name_at = {}
for i, n in enumerate(VENDOR):
    a = 0x20001800 + 16 * i
    uc.mem_write(a, n.encode() + b'\0')
    uc.mem_write(NAMES + 4 * i, a.to_bytes(4, 'little'))
    name_at[a] = n


VDIR = os.path.join(REPO, 'firmware', 'assets', 'vendor')
CMAP = bytes([0x0A, 0x00]) + open(os.path.join(VDIR, '0802c702.bin'), 'rb').read()   # ranges 0x0802c700
GLYPHS = open(os.path.join(VDIR, '0802c2a4.bin'), 'rb').read()                       # 8-byte entries
ASCII_GID = {}
for _i in range(1, 6):                   # the type-2 ASCII ranges of the font 0x0802ce5c
    _st, _ln, _g0 = struct.unpack('<IHH', CMAP[_i * 20:_i * 20 + 8])
    for _k in range(_ln):
        ASCII_GID[chr(_st + _k)] = _g0 + _k


def width(t):
    """advance width in pixels (adv_w, 1/16 px, bits 20..31 of the glyph entry; kerning left out)"""
    return sum((struct.unpack('<I', GLYPHS[ASCII_GID[c] * 8:ASCII_GID[c] * 8 + 4])[0] >> 20) / 16 for c in t)


def w(a, v):
    uc.mem_write(a, (v & 0xFFFFFFFF).to_bytes(4, 'little'))


def cstr(a):
    b = uc.mem_read(a, 16)
    return bytes(b[:b.index(0)]).decode()


def run(func, cls, freq, rng, used=0):
    uc.mem_write(V_C8, bytes([used])); w(V_FUNC, func); w(OWN_FUNC + MF_AUTO, cls); w(V_FREQ, freq); w(V_RANGE, rng)
    w(OWN_FUNC + MF_RLBL, 0)
    uc.reg_write(UC_ARM_REG_SP, 0x20001F00)
    uc.reg_write(UC_ARM_REG_LR, RET | 1)
    uc.reg_write(UC_ARM_REG_R4, 0x1234ABCD)
    uc.emu_start(syms['own_range_ptr'] | 1, RET, count=2000)
    r1 = uc.reg_read(UC_ARM_REG_R1)
    stored = int.from_bytes(uc.mem_read(OWN_FUNC + MF_RLBL, 4), 'little')
    kept = uc.reg_read(UC_ARM_REG_R4) == 0x1234ABCD
    return r1, stored, kept


def band(kind, f, rng):
    """(lo, hi) of C in F or L in H for range 1..4 (None: open end)."""
    r = 10.0 ** (rng + 1)
    zlo = None if rng == 1 else r / math.sqrt(10)
    zhi = None if rng == 4 else r * math.sqrt(10)
    w2 = 2 * math.pi * f
    if kind == 'C':     # bigger C -> smaller |Z|
        return (None if zhi is None else 1 / (w2 * zhi)), (None if zlo is None else 1 / (w2 * zlo))
    return (None if zlo is None else zlo / w2), (None if zhi is None else zhi / w2)


UNIT = {'p': 1e-12, 'n': 1e-9, 'u': 1e-6, 'm': 1e-3, '': 1.0}


def parse(t, kind):
    """band text -> (lo, hi), None for an open end."""
    plus = t.endswith('+')               # no unit letter: Func shows F or H
    body = t[:-1] if plus else t
    pre = body[-1] if body[-1] in 'pnum' else ''
    body = body[:-1] if pre else body
    k = UNIT[pre]
    if plus:
        return float(body) * k, None
    a, b = body.split('-')
    return (None if float(a) == 0 else float(a) * k), float(b) * k


fails = 0
n = 0


def check(ok, msg):
    global fails, n
    n += 1
    if not ok:
        fails += 1
        print('FAIL', msg)


FREQS = (60, 100, 120, 1000, 10000, 100000)
for func, cls, kind in ((0, 0, None), (0, 1, None), (0, 2, 'C'), (0, 3, 'L'), (1, 0, None),
                        (2, 0, 'C'), (2, 3, 'C'), (3, 0, 'L'), (3, 2, 'L'), (4, 0, None)):
    for f in FREQS + (500,):
        for sel, used in [(r, (r + 1) % 4) for r in range(1, 5)] + [(0, u) for u in range(4)]:
            r1, stored, kept = run(func, cls, f, sel, used)
            rng = sel or used + 1            # AUTO: the range in use
            tag = 'func %d class %d %d Hz range %d (in use %d)' % (func, cls, f, sel, used + 1)
            check(kept, tag + ': r4 kept')
            check(stored == r1, tag + ': MF_RLBL = r1')
            if kind is None or f not in FREQS:
                check(name_at.get(r1) == VENDOR[rng], tag + ': vendor name, got 0x%08X' % r1)
                continue
            t = cstr(r1)
            check(set(t) <= FONT and width(t) <= 70, tag + ': %r fits the field (%.1f px)' % (t, width(t)))
            lo, hi = parse(t, kind)
            elo, ehi = band(kind, f, rng)
            for got, exp, side in ((lo, elo, 'lower'), (hi, ehi, 'upper')):
                if exp is None or got is None:
                    check(exp is None and got is None, tag + ': %r %s end open' % (t, side))
                else:
                    check(abs(math.log10(got / exp)) < 0.11, tag + ': %r %s %.3g vs %.3g' % (t, side, got, exp))

print('%d checks, %d failed' % (n, fails))
sys.exit(1 if fails else 0)
