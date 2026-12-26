# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""own_img_row (own/pics.s) on every packed picture of the built image, against assets/own/pic: each row whole and
from many x / counts, nothing written past the output. Prints the instructions per pixel of both row readers.
    venv/bin/python -I tests/test_own_pics.py"""
import os, re, struct, subprocess, sys
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_HOOK_CODE
from unicorn.arm_const import *

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FW, APP, RAM = os.path.join(ROOT, 'firmware'), 0x08006000, 0x20000000
sys.path.insert(0, os.path.join(ROOT, 'tools', 'redraw'))
import pack_pics

OBJ, REC, COL, ALP, OUT, STACK, STOP = (RAM + x for x in (0x100, 0x200, 0x300, 0x600, 0x1000, 0x8000, 0x9000))


def main():
    img = open(os.path.join(FW, 'build/own/APP_OWN.bin'), 'rb').read()
    sym = {p[2]: int(p[0], 16) for p in (l.split() for l in subprocess.run(
        ['arm-none-eabi-nm', os.path.join(FW, 'build/own/app_own.elf')], capture_output=True, text=True).stdout.split('\n')) if len(p) == 3}
    uc = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
    uc.mem_map(0x08000000, 0x80000); uc.mem_map(RAM, 0x10000)
    uc.mem_write(APP, img)
    uc.mem_write(COL, b''.join(struct.pack('<H', 0xA500 | i) for i in range(256)))      # color = its index
    uc.mem_write(ALP, bytes(255 - i for i in range(256)))
    uc.mem_write(REC + 0xC, struct.pack('<II', COL, ALP))
    count = [0]
    uc.hook_add(UC_HOOK_CODE, lambda *a: count.__setitem__(0, count[0] + 1))

    def call(dsc, hdr, x, y, n):
        uc.mem_write(OBJ, bytes(0x40))
        uc.mem_write(OBJ + 4, struct.pack('<I', dsc)); uc.mem_write(OBJ + 0x14, struct.pack('<I', hdr & ~0x3E0))    # as gui_19.s copies it
        uc.mem_write(OBJ + 0x24, struct.pack('<I', REC))
        uc.mem_write(OUT, b'\xEE' * (3 * n + 4)); uc.mem_write(STACK, struct.pack('<I', OUT))
        keep = [0x40404040 + i for i in range(8)]
        for i, v in enumerate(keep):
            uc.reg_write(UC_ARM_REG_R4 + i, v)
        for r, v in ((UC_ARM_REG_R0, OBJ), (UC_ARM_REG_R1, x), (UC_ARM_REG_R2, y), (UC_ARM_REG_R3, n),
                     (UC_ARM_REG_SP, STACK), (UC_ARM_REG_LR, STOP | 1)):
            uc.reg_write(r, v)
        uc.emu_start(sym['own_img_row'] | 1, STOP, count=200000)
        assert uc.reg_read(UC_ARM_REG_PC) == STOP and uc.reg_read(UC_ARM_REG_R0) == 1
        assert uc.reg_read(UC_ARM_REG_SP) == STACK and [uc.reg_read(UC_ARM_REG_R4 + i) for i in range(8)] == keep, 'registers'
        b = bytes(uc.mem_read(OUT, 3 * n + 4))
        assert b[3 * n:] == b'\xEE' * 4, 'written past the output'
        assert all(b[3 * i + 1] == 0xA5 and b[3 * i + 2] == 255 - b[3 * i] for i in range(n))
        return [b[3 * i] for i in range(n)]

    pks = {(v, sym[k + '_n']): k for k, v in sym.items() if re.fullmatch(r'pk_(let_.|cal_[a-z]+|[0-9a-f]{8})', k) and k + '_n' in sym}     # some share a block: told by the size
    seen, checked, px, ins = set(), 0, 0, 0
    for off in range(0, len(img) - 11, 4):                       # every descriptor with bit 8 and our data
        hdr, size, data = struct.unpack_from('<III', img, off)
        w, h = hdr >> 10 & 0x7FF, hdr >> 21
        if (data, size) not in pks or hdr & 0x3E0 != 0x100 or hdr & 0x1F not in (9, 10):
            continue
        name = pks[data, size][3:]
        pal, rows = pack_pics.pixels(open(os.path.join(FW, 'assets/own/pic/%s.bin' % name), 'rb').read(), w, h)
        packed = img[data - APP:data - APP + size]
        for y in range(h):
            want = [pal[c] for c in rows[y]]
            for x, n in [(0, w)] + [(x, k) for x in {0, 1, 7, 8, w // 3, w // 2, w - 1} if x < w
                                    for k in {0, 1, 5, (w - x) // 2, w - x} if k <= w - x]:
                count[0] = 0
                got = [packed[4 * c:4 * c + 4] for c in call(APP + off, hdr, x, y, n)]
                assert got == want[x:x + n], (name, y, x, n)
                if (x, n) == (0, w):
                    px += w; ins += count[0]
                checked += 1
        seen.add((data, size))
    assert seen == set(pks), [pks[a] for a in set(pks) - seen]     # (one picture may have two names)
    print('%d pictures, %d row reads equal, %.1f instructions per pixel' % (len(seen), checked, ins / px))
    print('test_own_pics: OK')


main()
