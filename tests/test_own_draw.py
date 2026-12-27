# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""own_draw_row (own/eng_draw.c), the pictures made of shapes, in the built image: every descriptor with bits 8 and 9.
Rows read whole and in pieces are the same, nothing written past the output, registers kept, only opaque pixels;
the socket's face, slots and arrow are where they belong. Prints the instructions for a whole picture.
    venv/bin/python -I tests/test_own_draw.py"""
import os, struct, subprocess
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_HOOK_CODE
from unicorn.arm_const import *

FW, APP, RAM = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'firmware'), 0x08006000, 0x20000000
OBJ, REC, COL, ALP, OUT, STACK, STOP = (RAM + x for x in (0x100, 0x200, 0x300, 0x600, 0x1000, 0x8000, 0x9000))


def main():
    img = open(os.path.join(FW, 'build/own/APP_OWN.bin'), 'rb').read()
    sym = {p[2]: int(p[0], 16) for p in (l.split() for l in subprocess.run(
        ['arm-none-eabi-nm', os.path.join(FW, 'build/own/app_own.elf')], capture_output=True, text=True).stdout.split('\n')) if len(p) == 3}
    uc = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
    uc.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_M4)
    uc.mem_map(0x08000000, 0x80000); uc.mem_map(RAM, 0x10000); uc.mem_map(0xE000E000, 0x1000)
    uc.mem_write(APP, img)
    uc.mem_write(0xE000ED88, struct.pack('<I', 0xF << 20)); uc.reg_write(UC_ARM_REG_FPEXC, 1 << 30)
    uc.mem_write(REC + 0xC, struct.pack('<II', COL, ALP))
    count = [0]
    uc.hook_add(UC_HOOK_CODE, lambda *a: count.__setitem__(0, count[0] + 1))

    def row(dsc, x, y, n):
        uc.mem_write(OBJ + 4, struct.pack('<I', dsc)); uc.mem_write(OBJ + 0x24, struct.pack('<I', REC))
        uc.mem_write(OUT, b'\xEE' * (3 * n + 4)); uc.mem_write(STACK, struct.pack('<I', OUT))
        keep = [0x40404040 + i for i in range(8)]
        for i, v in enumerate(keep):
            uc.reg_write(UC_ARM_REG_R4 + i, v)
        for r, v in ((UC_ARM_REG_R0, OBJ), (UC_ARM_REG_R1, x), (UC_ARM_REG_R2, y), (UC_ARM_REG_R3, n),
                     (UC_ARM_REG_SP, STACK), (UC_ARM_REG_LR, STOP | 1)):
            uc.reg_write(r, v)
        uc.emu_start(sym['own_img_row'] | 1, STOP, count=2000000)
        assert uc.reg_read(UC_ARM_REG_PC) == STOP and uc.reg_read(UC_ARM_REG_R0) == 1, hex(uc.reg_read(UC_ARM_REG_PC))
        assert uc.reg_read(UC_ARM_REG_SP) == STACK and [uc.reg_read(UC_ARM_REG_R4 + i) for i in range(8)] == keep, 'registers'
        b = bytes(uc.mem_read(OUT, 3 * n + 4))
        assert b[3 * n:] == b'\xEE' * 4, 'written past the output'
        assert all(b[3 * i + 2] == 255 for i in range(n)), 'not opaque'
        return [b[3 * i] | b[3 * i + 1] << 8 for i in range(n)]

    seen = 0
    for name in ('plate_img', 'none_img', 'res_img'):
        d = sym[name]; hdr, lst, pal = struct.unpack_from('<III', img, d - APP); w, h = hdr >> 10 & 0x7FF, hdr >> 21
        assert hdr & 0x3FF == 0x309 and (w, h) == (300, 104)
        c = [(r >> 3) << 11 | (g >> 2) << 5 | b >> 3 for b, g, r, _ in struct.iter_unpack('4B', img[pal - APP:pal - APP + 64])]
        uc.mem_write(COL, struct.pack('<16H', *c))
        count[0] = 0
        P = [row(d, 0, y, w) for y in range(h)]
        n = count[0]
        for y in range(0, h, 5):
            for x, k in ((0, 1), (0, 0), (1, 7), (53, 60), (99, 32), (150, 150), (299, 1)):
                assert row(d, x, y, k) == P[y][x:x + k], (name, y, x, k)
        assert P[0] == [c[0]] * w and P[90][150] == c[1] and P[73][220] == c[3] and P[60][0] == c[0] and P[60][299] == c[0], name
        assert P[25][200] == c[8] and P[4][100] == c[0], name
        assert P[90] == P[90][::-1] or all(abs(i - 150) > 130 for i in range(w) if P[90][i] != P[90][w - 1 - i]), name
        print('%-10s %7d instructions = about %.0f ms' % (name, n, n * 1.5 / 144e3)); seen += 1
    assert seen == 3
    print('test_own_draw: OK')


main()
