#!/usr/bin/env python3
# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_host.py - the new engine's C sources (firmware/own/eng_*.c) as a library on this computer.

load() compiles them with -DNE_HOST (own/eng_host.h stands in for the registers) and returns the ctypes
library; Slice / Eng mirror eng.h. Needs build/own/c/own_inc.h (`make -C firmware own`).
"""
import ctypes as C
import glob
import os
import struct
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OWN = os.path.join(ROOT, 'firmware', 'own')
TXC, HTX = 0x20000, 0x40000
F_CLIP, F_LOST, F_BIAS = 1, 2, 4
SLICES, KEEP = 96, 600
O_K16, O_SPIKES, O_READ, O_ALL, O_RAW = 1, 2, 4, 8, 16
BY_OLD, BY_FAST, BY_EST = 0, 1, 2


class Slice(C.Structure):
    _fields_ = [(n, C.c_float) for n in 'vr vi ir ii vdc idc vn in_'.split()] + \
               [(n, C.c_uint16) for n in 'vmin vmax imin imax amin amax'.split()] + \
               [('tick', C.c_uint32), ('state', C.c_uint16), ('n', C.c_uint8), ('flags', C.c_uint8)] + \
               [('hz', C.c_float), ('level', C.c_uint16), ('codes', C.c_uint8), ('k', C.c_uint8)]

    @property
    def v(self):
        return complex(self.vr, self.vi)

    @property
    def i(self):
        return complex(self.ir, self.ii)


class Acc(C.Structure):
    _fields_ = [('c', C.c_int64), ('s', C.c_int64), ('p', C.c_int64), ('sum', C.c_uint32),
                ('min', C.c_uint16), ('max', C.c_uint16)]


class Cf(C.Structure):
    _fields_ = [('r', C.c_float), ('i', C.c_float)]

    def __complex__(self):
        return complex(self.r, self.i)


class Frame(C.Structure):
    _fields_ = [('v', Cf), ('i', Cf), ('vdc', C.c_float), ('idc', C.c_float), ('noise', C.c_float), ('tick', C.c_uint32)]


class Core(C.Structure):
    _fields_ = [(n, C.c_uint32) for n in 'seq frames resets starts strays drifts wilds'.split()] + [('sv', Cf), ('si', Cf)] + \
               [(n, C.c_float) for n in 'sdv sdi svn sin vlo vhi ilo ihi'.split()] + \
               [('n', C.c_uint16), ('ns', C.c_uint16), ('state', C.c_uint16), ('codes', C.c_uint8), ('ready', C.c_uint8),
                ('k', C.c_float), ('hz', C.c_float), ('nl', C.c_uint16), ('wait', C.c_uint16), ('last', Frame * 9), ('z0', Cf)] + \
               [(n, C.c_uint16) for n in 'w0 wn since h0 hn hs has_odd'.split()] + [('open', C.c_uint8), ('none', C.c_uint8), ('bias', C.c_uint8), ('dc', C.c_uint8), ('still', C.c_uint8), ('pad', C.c_uint8)] + \
               [(n, C.c_uint32) for n in 'parts gate begun'.split()] + [('ion', C.c_float)] + \
               [('t0', C.c_uint32), ('odd', Cf), ('he', Cf), ('s0', C.c_float), ('h', Cf * 60), ('w', Cf * KEEP), ('sw', C.c_float)]


class Meas(C.Structure):
    _fields_ = [(n, C.c_uint32) for n in 'own seq freq level bias speed screen range tset tpub parts tb tdown tcap moves'.split()] + \
               [('pv', C.c_uint16 * 2), ('pi', C.c_uint16 * 2)] + \
               [(n, C.c_uint8) for n in 'fresh over out up pub cap trips said tries held sweep clamped'.split()] + [('drive', C.c_uint32), ('hot', C.c_uint16), ('mains', C.c_uint16), ('rest', C.c_uint16), ('frames', C.c_uint16), ('lock', C.c_uint32), ('cal', C.c_uint32), ('cut', C.c_uint32)]


class Eng(C.Structure):
    _fields_ = [('magic', C.c_uint32), ('opt', C.c_uint32), ('want', C.c_uint32), ('state', C.c_uint32), ('k', C.c_uint16), ('nb', C.c_uint16), ('hz', C.c_float),
                ('head', C.c_uint32), ('batches', C.c_uint32), ('lost', C.c_uint32), ('spikes', C.c_uint32), ('kind', C.c_uint32), ('kindn', C.c_uint32), ('vu', C.c_int64), ('iu', C.c_int64)] + \
               [(n, C.c_uint16) for n in 'fm fs ph skip n late'.split()] + \
               [(n, C.c_uint32) for n in 'flags w_codes w_level w_bias rm'.split()] + \
               [('amin', C.c_uint16), ('amax', C.c_uint16), ('v', Acc), ('i', Acc), ('ring', Slice * SLICES),
                ('again', C.c_uint32), ('from_', C.c_uint32), ('se', Cf), ('core', Core), ('m', Meas), ('log', C.c_uint32), ('lseq', C.c_uint32), ('outs', C.c_uint32), ('tn', C.c_uint16), ('td', C.c_uint16), ('half', C.c_uint16), ('neg', C.c_uint16), ('ws', C.c_uint32), ('wv', C.c_float), ('wi', C.c_float), ('wq', C.c_float), ('hist', C.c_uint8 * 128),
                ('many', C.c_uint16), ('need', C.c_uint16), ('fill', C.c_uint32), ('dw', C.c_uint32), ('dr', C.c_uint32), ('da', C.c_uint32 * 3), ('rem', C.c_uint16 * 3), ('dn', C.c_uint16), ('ext', C.c_uint16 * 8), ('hurt', C.c_uint8 * 2), ('torn', C.c_uint8), ('tab0', C.c_uint8), ('dec', C.c_uint16 * 768), ('clip', C.c_uint8 * 4), ('calm', C.c_uint32 * 5), ('tab', (C.c_int16 * 128) * 2)]


class Shift(C.Structure):
    _fields_ = [('tick', C.c_uint16 * 16), ('now', C.c_uint32), ('next', C.c_uint32), ('of', C.c_uint32 * 2), ('turn', C.c_uint32), ('k', C.c_uint32), ('t', C.c_uint32),
                ('begin', C.c_uint32), ('slip', C.c_uint32), ('d', C.c_int32), ('even', C.c_float), ('rc', C.c_uint32), ('gc', C.c_int32), ('gs', C.c_int32), ('noise', C.c_float * 16)]


class Tones(C.Structure):
    _fields_ = [(n, C.c_uint32) for n in 'on step a rounds'.split()] + [(n, C.c_uint16) for n in 'm n avg skip'.split()] + \
               [(n, C.c_uint32) for n in 'at left lost seen'.split()] + [('ext', (C.c_uint16 * 2) * 3)]


class Wave(C.Structure):
    _fields_ = [('f', C.c_uint32), ('a', C.c_uint32, 17), ('per', C.c_uint32, 6), ('d', C.c_int32, 9), ('n', C.c_uint8), ('k', C.c_uint8), ('m', C.c_uint16, 14), ('wait', C.c_uint16, 2)]


HEAD = struct.Struct('<7IfHHBBBB')
HEAD_NAMES = 'head first state batches lost tick dc hz late fm fs k n size'.split()
HEAD2 = struct.Struct('<II')           # spikes, opt: since E5; the recordings of E3 have none


def slices_of(d):
    """The answer of C_ENG 0 (eng_usb.c): (dict of the head, [Slice])."""
    h = dict(zip(HEAD_NAMES, HEAD.unpack_from(d)))
    at = len(d) - h['n'] * h['size']
    if h['size'] != C.sizeof(Slice) or at not in (HEAD.size, HEAD.size + HEAD2.size):
        raise ValueError('slices: %d bytes for %d of %d' % (len(d), h['n'], h['size']))
    if at > HEAD.size:
        h['spikes'], h['opt'] = HEAD2.unpack_from(d, HEAD.size)
    return h, [Slice.from_buffer_copy(d, at + j * h['size']) for j in range(h['n'])]


NOW = struct.Struct('<9I7f4B')
NOW_NAMES = 'frames resets starts strays drifts wilds state tick n zr zi ser sei fr fi hz codes ready dc by'.split()


def now_of(d):
    """The answer of C_ENG 1: the estimate as it stands (eng_usb.c ne_now)."""
    h = dict(zip(NOW_NAMES, NOW.unpack(d)))
    h['z'], h['fast'] = complex(h.pop('zr'), h.pop('zi')), complex(h.pop('fr'), h.pop('fi'))
    h['se'] = (h.pop('ser'), h.pop('sei'))
    return h


def load():
    out = os.path.join(tempfile.mkdtemp(), 'eng.dylib')
    stubs = out[:-9] + 'stubs.c'                                # what eng_usb.c calls and the host has not (assembly, flash): never reached here
    with open(stubs, 'w') as f:
        f.write(''.join('unsigned %s(void);\nunsigned %s(void) { return 0; }\n' % (n, n) for n in ('au_usb', 'au_look', 'ne_clip_zy', 'ne_start_tones')))
    subprocess.run(['cc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-ffp-contract=off', '-shared', '-fPIC',
                    '-DNE_HOST', '-I', os.path.join(ROOT, 'firmware', 'build', 'own', 'c'), '-I', OWN, '-o', out]
                   + sorted(p for p in glob.glob(os.path.join(OWN, 'eng_*.c')) if not p.endswith('eng_draw.c')) + [stubs], check=True)
    lib = C.CDLL(out)
    lib.ne_wave.argtypes, lib.ne_wave.restype = [C.c_uint32], C.POINTER(Wave)
    lib.ne_many.argtypes, lib.ne_many.restype = [C.c_uint32] * 3, C.c_uint32
    lib.ne_arm.argtypes = [C.POINTER(Wave)]
    lib.ne_get.argtypes = [C.c_uint32, C.POINTER(Slice)]
    lib.ne_cmd.argtypes, lib.ne_cmd.restype = [C.c_char_p, C.c_uint32, C.c_char_p], C.c_uint64
    lib.ne_factor.argtypes, lib.ne_factor.restype = [C.c_uint32], C.c_float
    lib.ne_core_add.argtypes = [C.POINTER(Core), C.POINTER(Slice), C.c_uint32]
    lib.ne_core_est.argtypes = [C.POINTER(Core), C.POINTER(Cf), C.POINTER(Cf)]
    lib.ne_core_fast.argtypes = [C.POINTER(Core), C.c_uint32, C.POINTER(Cf)]
    lib.err = [C.c_float.in_dll(lib, 'nh_' + n) for n in ('ser', 'sep')]
    lib.ne_measure.argtypes, lib.ne_measure.restype = [], C.c_uint32
    lib.ram = (C.c_uint8 * 0x24000).in_dll(lib, 'nh_ram')
    lib.eng, lib.shift = Eng.in_dll(lib, 'ne_host'), Shift.in_dll(lib, 'nh_shift')
    lib.tones, lib.sums = Tones.in_dll(lib, 'nh_tones'), (C.c_uint32 * 2048).in_dll(lib, 'nh_sums')
    lib.ne_tones_go.argtypes = [C.c_uint32] * 2
    lib.buf = ((C.c_uint16 * 256) * 3).in_dll(lib, 'nh_buf')
    lib.reg = {n: C.c_uint32.in_dll(lib, 'nh_' + n) for n in 'shows sts sts_late ch txnum dacnum ar tick codes level bias dc cal irq again freq speed screen lock parts cc3'.split()}
    return lib
