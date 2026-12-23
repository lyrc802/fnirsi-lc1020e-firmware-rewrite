#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""eng_host.py - the new engine's C sources (firmware/own/eng_*.c) as a library on this computer.

load() compiles them with -DNE_HOST (own/eng_host.h stands in for the registers) and returns the ctypes
library; Slice / Eng mirror eng.h. Needs build/eng/c/own_inc.h (`make -C firmware eng`).
"""
import ctypes as C
import glob
import os
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OWN = os.path.join(ROOT, 'firmware', 'own')
TXC, HTX = 0x20000, 0x40000
F_CLIP, F_LOST = 1, 2
SLICES = 128


class Slice(C.Structure):
    _fields_ = [(n, C.c_float) for n in 'vr vi ir ii vdc idc vn in_'.split()] + \
               [(n, C.c_uint16) for n in 'vmin vmax imin imax amin amax'.split()] + \
               [('tick', C.c_uint32), ('state', C.c_uint16), ('n', C.c_uint8), ('flags', C.c_uint8)]

    @property
    def v(self):
        return complex(self.vr, self.vi)

    @property
    def i(self):
        return complex(self.ir, self.ii)


class Acc(C.Structure):
    _fields_ = [('c', C.c_int64), ('s', C.c_int64), ('p', C.c_int64), ('sum', C.c_uint32),
                ('min', C.c_uint16), ('max', C.c_uint16)]


class Eng(C.Structure):
    _fields_ = [('magic', C.c_uint32), ('state', C.c_uint32), ('k', C.c_uint32), ('hz', C.c_float),
                ('head', C.c_uint32), ('batches', C.c_uint32), ('lost', C.c_uint32)] + \
               [(n, C.c_uint16) for n in 'fm fs ph skip n late'.split()] + \
               [(n, C.c_uint32) for n in 'flags w_codes w_level w_bias'.split()] + \
               [('amin', C.c_uint16), ('amax', C.c_uint16), ('v', Acc), ('i', Acc),
                ('tab', C.c_int16 * 160), ('ring', Slice * SLICES)]


def load():
    out = os.path.join(tempfile.mkdtemp(), 'eng.dylib')
    subprocess.run(['cc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-ffp-contract=off', '-shared', '-fPIC',
                    '-DNE_HOST', '-I', os.path.join(ROOT, 'firmware', 'build', 'eng', 'c'), '-I', OWN, '-o', out]
                   + sorted(glob.glob(os.path.join(OWN, 'eng_*.c'))), check=True)
    lib = C.CDLL(out)
    lib.ne_plan.argtypes, lib.ne_plan.restype = [C.c_float, C.c_uint32], C.c_float
    lib.ne_get.argtypes = [C.c_uint32, C.POINTER(Slice)]
    lib.eng = Eng.in_dll(lib, 'ne_host')
    lib.buf = ((C.c_uint16 * 256) * 3).in_dll(lib, 'nh_buf')
    lib.reg = {n: C.c_uint32.in_dll(lib, 'nh_' + n) for n in 'sts sts_late ch txnum ar tick codes level bias'.split()}
    return lib
