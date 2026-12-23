#!/usr/bin/env python3
# Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
"""check_pack.py - static check of the packed data of our application build.

Usage (from the repository root, after `make -C firmware vendor-data IMAGE=...` and
`make -C firmware own`):
    python3 -I tests/check_pack.py

Checks 1 to 4 of the packing (revision 2). Inputs: the vendor
application vendor/LC1020E_V1.1_250702.bin (V1.1, at 0x08006000), our build
firmware/build/own/APP_OWN.bin with app_own.elf and app_own.map, the objects
firmware/build/own/src/*.o and firmware/build/own/mod/*.o, and the vendor block
firmware/assets/vendor/08051530.bin (the packed initial RAM image).

The piece map: our build keeps V1.1 0x08006000..0x0805152F in order and reduces each of the 18
freed ranges to (its size mod 4) bytes of 0xFF; the packed RAM
image 0x08051530..0x08051757 is replaced by the typed image d_08051530. So a kept V1.1 address a
sits at map(a) = a - (sum of size - size mod 4 over the freed ranges below a). The map is checked
against the ELF first (P0: every d_<address> label of a kept address sits at map(address)).

Pointer words come from `arm-none-eabi-objdump -r` of the objects (R_ARM_ABS32 and R_ARM_REL32,
with their symbols), placed through the input-section addresses of app_own.map.

  P0  every label d_<a> (a in 0x0802AE94..0x0805152F, outside the freed ranges) is at map(a)
  C1  every V1.1 byte of 0x08006000..0x0805152F outside the freed ranges sits at map(old) with
      its V1.1 value, except the listed .ifdef OWN sites (PATCHES) and the pointer words: an
      ABS32 word holds map(V1.1 value) and V1.1 value + (S_own - S_v11) of its symbol S, a REL32
      word the V1.1 distance moved by S_own - S_v11 (pc-relative: the code does not move)
  C2  every 4-aligned V1.1 word of 0x08006000..0x0805152F (outside the freed ranges) whose value
      lies in 0x0802B703..0x08051757 is a relocated word of our build or on DATA_WORDS
  C3  the typed RAM image (0x57C bytes at d_08051530) equals the unpacked vendor image (the
      __decompress format, 0x08007954..0x080079A8) with row 0 := row 1 of the 17 per-language
      tables, except that each flash word holds map(V1.1 value); the region table entry 0 names
      d_08051530, 0x20000000, 0x57C and copy_init_addr
  C4  each freed range left (size mod 4) bytes of 0xFF; the free block from own_image_end to
      0x08062000 is reported
  C5  code holes (CODE_HOLES, lyrc802): every vendor function section of a hole is discarded in our
      build, every input section placed in a hole is one of ours (.text.own.* / .rodata.own.*) and
      lies inside it, and nothing else of ours lies in a hole; C1 / C2 skip the hole bytes. The
      free bytes of the holes are reported.
Exit status 0 only when every check passes. check() raises AssertionError; run() returns the
notes (test_own_lang.py l08 calls it).
"""

import hashlib
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
FW = os.path.join(REPO, 'firmware')
VENDOR_APP = os.path.join(REPO, 'vendor', 'LC1020E_V1.1_250702.bin')
V11_ELF = os.path.join(FW, 'build', 'app.elf')
OWN_BIN = os.path.join(FW, 'build', 'own', 'APP_OWN.bin')
OWN_ELF = os.path.join(FW, 'build', 'own', 'app_own.elf')
OWN_MAP = os.path.join(FW, 'build', 'own', 'app_own.map')
PACKED_RAM = os.path.join(FW, 'assets', 'vendor', '08051530.bin')
OBJDUMP = 'arm-none-eabi-objdump'
NM = 'arm-none-eabi-nm'

APP = 0x08006000
APP_END = 0x08062000            # bootloader/src/slot.inc APP_END
CODE_END = 0x0802AE94           # link_own.ld: the vendor code ends here
DATA_END = 0x08051530           # V1.1: region table end = start of the packed RAM image
V11_END = 0x08051758            # V1.1 image end
TABLE = 0x08051510              # region table d_08051510
RAM_IMAGE_SIZE = 0x57C
RAM_IMAGE_SHA256 = '1fda84d6edcc3e8f6535c6351bf73e576655cb3405b312ba23fd2e815185217d'
FIRST_FREED = 0x0802AFD8

# the 15 freed ranges (first, last), 44424 bytes, + the 17 shrunk picture tails below = 79220 (the CJK tails, then the vendor fonts whole: redraw;
# the start-up animation's pictures 0x0804499C..0x08048F8B: flash audit 2026-12-15; the duplicate
# selected-field picture d_08038eb4 + descriptor d_0803a114 0x08038EB4..0x0803A11F: 1.02.41; the FFT
# descriptor d_0804fcec and its tables 0x0804FD74..0x08050313, users discarded with the code holes: B1)
FREED = [(0x0802AFD8, 0x0802CE43), (0x0802CE78, 0x0802F0BF), (0x0802F0F4, 0x0802F5CF), (0x08038EB4, 0x0803A11F), (0x0803C410, 0x0803CBB3),
         (0x0804499C, 0x08048F8B), (0x0804FCEC, 0x0804FCFB), (0x0804FD74, 0x08050313),
         (0x080510E0, 0x080510EB), (0x08051100, 0x0805110F), (0x08051268, 0x080512D7), (0x080512E8, 0x08051413),
         (0x0805144C, 0x080514BB), (0x080514DC, 0x080514EB), (0x08051500, 0x0805150F)]
# redraw: the 8-bit pictures stored in 4 bits (gen_pics.py TO4, same pixels; flash audit 2026-12-21): the
# freed tail of each data block
FREED = sorted(FREED + [
    # redraw shrunk (generated by lc1020e/tools/redraw/patch_src.py)
    (0x0802F8D8, 0x0802FF27),
    (0x08030208, 0x08030857),
    (0x08030B38, 0x08031187),
    (0x08031468, 0x08031AB7),
    (0x08031D98, 0x080323E7),
    (0x080326C8, 0x08032D17),
    (0x08032FF8, 0x08033647),
    (0x08033928, 0x08033F77),
    (0x08034258, 0x080348A7),
    (0x08034B88, 0x080351D7),
    (0x0803532A, 0x0803570D),
    (0x080359F0, 0x0803603F),
    (0x08036320, 0x0803696F),
    (0x080383B8, 0x08038EA7),
    (0x0803A780, 0x0803B15B),
    (0x0803B7C8, 0x0803C1A3),
    (0x080427B0, 0x0804414F),
    # redraw shrunk end
])

# the per-language pointer tables of the initial RAM image {row 0 address: words per row}
# (row 1 follows row 0)
# RAM image words our build points at its own data (redraw texts, own/redraw.s): address -> symbol
RAM_OWN = {0x2000002C: 'own_s_settings', 0x20000030: 'own_s_settings',
           0x20000070: 'own_s_keys', 0x20000094: 'own_s_keys',
           0x20000074: 'own_s_sbeep', 0x20000098: 'own_s_sbeep',
           0x20000044: 'own_s_reset', 0x20000048: 'own_s_reset', 0x20000168: 'own_s_cancel', 0x20000170: 'own_s_cancel',
           0x20000228: 'own_s_level', 0x2000022C: 'own_s_offset', 0x20000238: 'own_s_level', 0x2000023C: 'own_s_offset'}
TABLES = {0x20000024: 1, 0x2000002C: 1, 0x20000034: 1, 0x2000003C: 1, 0x20000044: 1, 0x20000054: 9,
          0x2000009C: 12, 0x200000FC: 4, 0x2000011C: 5, 0x20000144: 2, 0x20000154: 2, 0x20000164: 2,
          0x20000174: 4, 0x20000194: 2, 0x20000224: 4, 0x20000258: 6, 0x200002A8: 1}

# code holes (lyrc802, on-meter calibration B1, 2026-12-21): vendor code at fixed addresses that nothing
# reaches in our build (flash audit reach2.py), discarded by link_own.ld; link_units.ld places some of
# our sections in these bytes. (first, end exclusive, the vendor function sections of the hole; '' = the
# body of fn_0800ce54 / fn_0800f294 after its entry b.w, left out by .ifndef OWN in the source)
CODE_HOLES = [
    (0x08006198, 0x08006258, 'fn_08006198 fn_08006202'),
    (0x08006308, 0x080070DC, 'complex_magnitude_f32 fn_08006404 fn_08006592 fn_080069dc float_array_max_with_index fn_08006c00'),
    (0x08007112, 0x08007124, 'fill_bytes_returning_destination'),
    (0x080074A0, 0x080074FC, 'fn_080074a0'),
    (0x08007954, 0x080079AC, '__decompress'),
    (0x08007E24, 0x08007F38, 'fn_08007e24 fn_08007e7c fn_08007efc'),
    (0x0800811C, 0x08008120, 'fn_0800811c'),
    (0x08008638, 0x0800863C, 'store_word_offset_4'),
    (0x08008786, 0x08008794, 'test_bits'),
    (0x08008814, 0x08008C5C, 'fn_08008814 fn_08008968 fn_08008a1c fn_08008ac0'),
    (0x08008D14, 0x08008D20, 'write_word_40010414'),
    (0x08008E04, 0x08008E1C, 'fn_08008e04'),
    (0x08008E40, 0x080090A4, 'fn_08008e40 fn_08008ea8 fn_08008f94 fn_0800901c'),
    (0x08009BA0, 0x08009C14, 'fn_08009ba0 fn_08009bfc'),
    (0x0800A068, 0x0800A9EC, 'fn_0800a068 fn_0800a7ec'),
    (0x0800ADCC, 0x0800AEA0, 'fn_0800adcc'),
    (0x0800B634, 0x0800B6DC, 'fn_0800b634 fn_0800b6c4'),
    (0x0800BECC, 0x0800BFF0, 'fn_0800becc fn_0800bfc8'),
    (0x0800C00C, 0x0800C270, 'fn_0800c00c fn_0800c034 fn_0800c0c8 fn_0800c100 fn_0800c124 fn_0800c1ac fn_0800c1f4'),
    (0x0800CE58, 0x0800CF68, ''),
    (0x0800F298, 0x0800F5E8, ''),
    (0x0800FB40, 0x0800FB54, 'fn_0800fb40 swap_bytes_16'),
    (0x0800FC1C, 0x0800FD78, 'fn_0800fc1c'),
    (0x0800FDEC, 0x0800FEE0, 'fn_0800fdec fn_0800fe80 fn_0800fe84'),
    (0x0800FEE4, 0x0800FFD8, 'fn_0800fee4 fn_0800ff2c fn_0800ff70'),
    (0x08011C3C, 0x08011C4C, 'copy_words_ascending return_only_08011c4a'),
    (0x08014B74, 0x08014BD4, 'copy_flash_block_to_ram fn_08014b94'),
]


def in_hole(a):
    return any(f <= a < e for f, e, _ in CODE_HOLES)


# .ifdef OWN sites outside the data pointers (V1.1 address, length, what): bytes that differ from
# V1.1 by design. Each is a same-size change at a fixed code address or a patched data field.
PATCHES = [
    # redraw code colors (notes/redraw.md): the screen backgrounds navy #0A1424
    (0x0800CA6C, 8, 'screen 1/2 background rgb(0x0a,0x14,0x24): movs r2/r1/r0 (redraw)'),
    (0x0800D72A, 8, 'settings background rgb(0x0a,0x14,0x24): movs r2/r1/r0 (redraw)'),
    (0x0800C9C2, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800C9DE, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800D89A, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800D8B4, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E4D4, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E7AC, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E7F4, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E9A6, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E9FE, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800EB48, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800EB5C, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800EB70, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800F1BE, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800F1DA, 6, 'vendor yellow -> accent blue #5CB8FF: movs r2/r1/r0 (redraw)'),
    (0x0800E842, 6, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E86A, 6, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E8EA, 2, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E8F4, 2, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E908, 2, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E914, 2, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E91A, 4, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E922, 2, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E932, 6, 'reset dialog: card colours, 72 px buttons, CANCEL left / YES right (redraw)'),
    (0x0800E784, 6, 'System page Restore button card #12223A: movs r2/r1/r0 (redraw)'),
    (0x08009440, 4, 'screen 3 keys: bl own_keys_key, the Keys help pages (redraw)'),
    (0x0800948A, 4, 'screen 3 keys: bl own_keys_key, the Keys help pages (redraw)'),
    (0x0800CCDA, 2, 'part letter centred in its box (movs r3, #0) (redraw)'),
    (0x0800CCE6, 2, 'part letter centred in its box (movs r3, #0) (redraw)'),
    (0x0800ED04, 4, 'sorting dialog: no OFF / ON beside the switch (adr.w r1, empty string) (redraw)'),
    (0x0800ED16, 4, 'sorting dialog: no OFF / ON beside the switch (adr.w r1, empty string) (redraw)'),
    (0x0800ED26, 4, 'sorting dialog: no OFF / ON beside the switch (adr.w r1, empty string) (redraw)'),
    (0x0800ED38, 4, 'sorting dialog: no OFF / ON beside the switch (adr.w r1, empty string) (redraw)'),
    (0x0800E97E, 8, 'sorting dialog (mode 0): bl own_sort_show + b.w epilogue, three rows (redraw)'),
    (0x0800CA66, 4, 'measure screen build: bl own_vw_root (our object words cleared before the new root; view.s)'),
    (0x0800D50E, 4, 'compare build: bl own_ck_pre (the bar with TYPE; checker, view.s)'),
    (0x0800D694, 4, 'compare build tail: b.w own_ck_build (CNT box, TOL; checker, view.s)'),
    (0x0800F25A, 4, 'reset dialog: bl own_rb_yes (YES label kept; redraw, keys.s)'),
    (0x0800F26E, 4, 'reset dialog: b.w own_rb_style (selected solid, other outline; redraw, keys.s)'),
    # redraw fonts (generated by lc1020e/tools/redraw/patch_fonts.py)
    (0x0802CE44, 20, 'font F1 record +0..+0x13: our tables (redraw, own/fonts.s)'),
    (0x0802F0C0, 20, 'font F2 record +0..+0x13: our tables (redraw, own/fonts.s)'),
    (0x0802F5D0, 20, 'font F3 record +0..+0x13: our tables (redraw, own/fonts.s)'),
    # redraw fonts end
    # redraw pictures (generated by lc1020e/tools/redraw/patch_src.py)
    (0x0802F604, 724, 'picture data of d_0802ff28, cf 9 (redraw, assets/own/pic/0802ff28.bin)'),
    (0x0802FF28, 8, 'descriptor of d_0802ff28: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x0802FF34, 724, 'picture data of d_08030858, cf 9 (redraw, assets/own/pic/08030858.bin)'),
    (0x08030858, 8, 'descriptor of d_08030858: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08030864, 724, 'picture data of d_08031188, cf 9 (redraw, assets/own/pic/08031188.bin)'),
    (0x08031188, 8, 'descriptor of d_08031188: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08031194, 724, 'picture data of d_08031ab8, cf 9 (redraw, assets/own/pic/08031ab8.bin)'),
    (0x08031AB8, 8, 'descriptor of d_08031ab8: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08031AC4, 724, 'picture data of d_080323e8, cf 9 (redraw, assets/own/pic/080323e8.bin)'),
    (0x080323E8, 8, 'descriptor of d_080323e8: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x080323F4, 724, 'picture data of d_08032d18, cf 9 (redraw, assets/own/pic/08032d18.bin)'),
    (0x08032D18, 8, 'descriptor of d_08032d18: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08032D24, 724, 'picture data of d_08033648, cf 9 (redraw, assets/own/pic/08033648.bin)'),
    (0x08033648, 8, 'descriptor of d_08033648: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08033654, 724, 'picture data of d_08033f78, cf 9 (redraw, assets/own/pic/08033f78.bin)'),
    (0x08033F78, 8, 'descriptor of d_08033f78: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x08033F84, 724, 'picture data of d_080348a8, cf 9 (redraw, assets/own/pic/080348a8.bin)'),
    (0x080348A8, 8, 'descriptor of d_080348a8: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x080348B4, 724, 'picture data of d_080351d8, cf 9 (redraw, assets/own/pic/080351d8.bin)'),
    (0x080351D8, 8, 'descriptor of d_080351d8: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x080351E4, 205, 'picture data of d_080352b4 (redraw, assets/own/pic/080352b4.bin)'),
    (0x080352C0, 106, 'picture data of d_08035710, cf 9 (redraw, assets/own/pic/08035710.bin)'),
    (0x08035710, 8, 'descriptor of d_08035710: cf 9, size 106 (redraw, gen_pics.py TO4)'),
    (0x0803571C, 724, 'picture data of d_08036040, cf 9 (redraw, assets/own/pic/08036040.bin)'),
    (0x08036040, 8, 'descriptor of d_08036040: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x0803604C, 724, 'picture data of d_08036970, cf 9 (redraw, assets/own/pic/08036970.bin)'),
    (0x08036970, 8, 'descriptor of d_08036970: cf 9, size 722 (redraw, gen_pics.py TO4)'),
    (0x0803697C, 421, 'picture data of d_08036b24 (redraw, assets/own/pic/08036b24.bin)'),
    (0x08036B30, 421, 'picture data of d_08036cd8 (redraw, assets/own/pic/08036cd8.bin)'),
    (0x08036CE4, 421, 'picture data of d_08036e8c (redraw, assets/own/pic/08036e8c.bin)'),
    (0x08036E98, 421, 'picture data of d_08037040 (redraw, assets/own/pic/08037040.bin)'),
    (0x0803704C, 421, 'picture data of d_080371f4 (redraw, assets/own/pic/080371f4.bin)'),
    (0x08037200, 421, 'picture data of d_080373a8 (redraw, assets/own/pic/080373a8.bin)'),
    (0x080373B4, 439, 'picture data of d_0803756c (redraw, assets/own/pic/0803756c.bin)'),
    (0x08037578, 421, 'picture data of d_08037720 (redraw, assets/own/pic/08037720.bin)'),
    (0x0803772C, 421, 'picture data of d_080378d4 (redraw, assets/own/pic/080378d4.bin)'),
    (0x080378E0, 421, 'picture data of d_08037a88 (redraw, assets/own/pic/08037a88.bin)'),
    (0x08037A94, 421, 'picture data of d_08037c3c (redraw, assets/own/pic/08037c3c.bin)'),
    (0x08037C48, 1904, 'picture data of d_08038ea8, cf 9 (redraw, assets/own/pic/08038ea8.bin)'),
    (0x08038EA8, 8, 'descriptor of d_08038ea8: cf 9, size 1904 (redraw, gen_pics.py TO4)'),
    (0x0803A120, 1632, 'picture data of d_0803b15c, cf 9 (redraw, assets/own/pic/0803b15c.bin)'),
    (0x0803B15C, 8, 'descriptor of d_0803b15c: cf 9, size 1630 (redraw, gen_pics.py TO4)'),
    (0x0803B168, 1632, 'picture data of d_0803c1a4, cf 9 (redraw, assets/own/pic/0803c1a4.bin)'),
    (0x0803C1A4, 8, 'descriptor of d_0803c1a4: cf 9, size 1630 (redraw, gen_pics.py TO4)'),
    (0x0803C1B0, 593, 'picture data of d_0803c404 (redraw, assets/own/pic/0803c404.bin)'),
    (0x0803CBB4, 526, 'picture data of d_0803cdc4 (redraw, assets/own/pic/0803cdc4.bin)'),
    (0x0803CDD0, 548, 'picture data of d_0803cff4 (redraw, assets/own/pic/0803cff4.bin)'),
    (0x0803D000, 548, 'picture data of d_0803d224 (redraw, assets/own/pic/0803d224.bin)'),
    (0x0803D230, 204, 'picture data of d_0803d2fc (redraw, assets/own/pic/0803d2fc.bin)'),
    (0x0803D308, 204, 'picture data of d_0803d3d4 (redraw, assets/own/pic/0803d3d4.bin)'),
    (0x0803D3E0, 204, 'picture data of d_0803d4ac (redraw, assets/own/pic/0803d4ac.bin)'),
    (0x0803D4B8, 204, 'picture data of d_0803d584 (redraw, assets/own/pic/0803d584.bin)'),
    (0x0803D590, 204, 'picture data of d_0803d65c (redraw, assets/own/pic/0803d65c.bin)'),
    (0x0803D668, 204, 'picture data of d_0803d734 (redraw, assets/own/pic/0803d734.bin)'),
    (0x0803D740, 204, 'picture data of d_0803d80c (redraw, assets/own/pic/0803d80c.bin)'),
    (0x0803D818, 204, 'picture data of d_0803d8e4 (redraw, assets/own/pic/0803d8e4.bin)'),
    (0x0803D8F0, 340, 'picture data of d_0803da44 (redraw, assets/own/pic/0803da44.bin)'),
    (0x0803DA50, 340, 'picture data of d_0803dba4 (redraw, assets/own/pic/0803dba4.bin)'),
    (0x0803DBB0, 340, 'picture data of d_0803dd04 (redraw, assets/own/pic/0803dd04.bin)'),
    (0x0803DD10, 340, 'picture data of d_0803de64 (redraw, assets/own/pic/0803de64.bin)'),
    (0x0803DE70, 340, 'picture data of d_0803dfc4 (redraw, assets/own/pic/0803dfc4.bin)'),
    (0x0803DFD0, 640, 'picture data of d_0803e250 (redraw, assets/own/pic/0803e250.bin)'),
    (0x0803E25C, 9984, 'picture data of d_0804095c (redraw, assets/own/pic/0804095c.bin)'),
    (0x08040968, 192, 'picture data of d_08040a28 (redraw, assets/own/pic/08040a28.bin)'),
    (0x08040A34, 616, 'picture data of d_08040c9c (redraw, assets/own/pic/08040c9c.bin)'),
    (0x08040CA8, 616, 'picture data of d_08040f10 (redraw, assets/own/pic/08040f10.bin)'),
    (0x08040F1C, 616, 'picture data of d_08041184 (redraw, assets/own/pic/08041184.bin)'),
    (0x08041190, 5664, 'picture data of d_08044150, cf 9 (redraw, assets/own/pic/08044150.bin)'),
    (0x08044150, 8, 'descriptor of d_08044150: cf 9, size 5664 (redraw, gen_pics.py TO4)'),
    (0x0804415C, 389, 'picture data of d_080442e4 (redraw, assets/own/pic/080442e4.bin)'),
    (0x080442F0, 336, 'picture data of d_08044440 (redraw, assets/own/pic/08044440.bin)'),
    (0x0804444C, 336, 'picture data of d_0804459c (redraw, assets/own/pic/0804459c.bin)'),
    (0x080445A8, 320, 'picture data of d_080446e8 (redraw, assets/own/pic/080446e8.bin)'),
    (0x080446F4, 336, 'picture data of d_08044844 (redraw, assets/own/pic/08044844.bin)'),
    (0x08044850, 320, 'picture data of d_08044990 (redraw, assets/own/pic/08044990.bin)'),
    (0x08048F8C, 5680, 'picture data of d_0804a5bc (redraw, assets/own/pic/0804a5bc.bin)'),
    (0x0804A5C8, 5680, 'picture data of d_0804bbf8 (redraw, assets/own/pic/0804bbf8.bin)'),
    (0x0804BC04, 288, 'picture data of d_0804bd24 (redraw, assets/own/pic/0804bd24.bin)'),
    (0x0804BD30, 116, 'picture data of d_0804bda4 (redraw, assets/own/pic/0804bda4.bin)'),
    (0x0804BDB0, 3344, 'picture data of d_0804cac0 (redraw, assets/own/pic/0804cac0.bin)'),
    (0x0804CACC, 168, 'picture data of d_0804cb74 (redraw, assets/own/pic/0804cb74.bin)'),
    (0x0804CB80, 192, 'picture data of d_0804cc40 (redraw, assets/own/pic/0804cc40.bin)'),
    (0x0804CC4C, 3396, 'picture data of d_0804d990 (redraw, assets/own/pic/0804d990.bin)'),
    (0x0804D99C, 190, 'picture data of d_0804da5c (redraw, assets/own/pic/0804da5c.bin)'),
    (0x0804DA68, 7656, 'picture data of d_0804f850 (redraw, assets/own/pic/0804f850.bin)'),
    (0x0804F85C, 570, 'picture data of d_0804fa98 (redraw, assets/own/pic/0804fa98.bin)'),
    (0x0804FAA4, 570, 'picture data of d_0804fce0 (redraw, assets/own/pic/0804fce0.bin)'),
    # redraw pictures end
    # the hook sites of the earlier stages (vectors.s, periph_34.s, app_01.s, app_02.s, measure_33.s,
    # ui_42.s, gui_21.s, gui_24.s, gui_25.s, system_40.s)
    (0x08006090, 4, 'hook'), (0x080060E8, 4, 'hook'), (0x08008210, 4, 'hook'), (0x080085F0, 4, 'hook'),
    (0x080085FC, 4, 'hook'), (0x08008608, 4, 'hook'), (0x08008D30, 4, 'hook'), (0x08008DC0, 4, 'hook'),
    (0x08008E04, 2, 'hook'), (0x08009474, 4, 'hook'), (0x08009A68, 4, 'hook'), (0x0800A8A0, 2, 'hook'),
    (0x0800B5C0, 4, 'hook'), (0x0800BD1A, 4, 'hook'), (0x0800D922, 4, 'hook'), (0x08023690, 4, 'hook'),
    (0x0802636A, 4, 'hook'), (0x08026A3C, 4, 'hook'), (0x08028018, 4, 'hook'), (0x08028030, 4, 'hook'),
    (0x080281D0, 4, 'hook'),
    (0x0800F294, 4, 'b.w own_menu at the entry of fn_0800f294'),
    # F8 / F9: the battery icon tail call, the logo entry
    (0x0800C862, 4, 'b.w own_batt_icon for the tail b.w fn_0800c724 of fn_0800c848'),
    (0x0800CE54, 4, 'b.w own_logo at the entry of fn_0800ce54'),
    (0x0800CF50, 4, 'dead animation pool word: freed picture d_08046c9c -> 0'),
    (0x0800CF58, 12, 'dead animation pool words: freed d_08048e5c / d_08048edc / d_08048f3c -> 0'),
    (0x0800CF64, 4, 'dead animation pool word: freed picture d_0804499c -> 0'),
    # stage 1: S1.1 timer / DAC set-up calls, the measurement core call,
    # S1.6 the I-channel upper limit, S1.9 the factory-table protection
    (0x0800B5EC, 4, 'fn_0800b4c8: default level 0.2 V for 0.6 V'),
    (0x08007CD6, 2, 'ADC1 sample time 13.5 clocks: movs r3, #2'), (0x08007D3A, 2, 'ADC2 sample time 13.5 clocks: movs r3, #2'),
    (0x08007C00, 4, 'bl own_tim1_setup for bl fn_08007e7c'), (0x08008808, 4, 'bl own_dac_setup for bl fn_08008814'),
    (0x08009F20, 4, 'bl own_dac_setup for bl fn_08008814'), (0x080281D4, 4, 'bl own_measure for bl fn_0800a068'),
    (0x0800B072, 4, 'movw r1, #0xe10 for movw r1, #0xbb8'), (0x0800BD0A, 2, 'b.n for bne.n .L0800bd1a'),
    (0x08009A64, 2, 'nop.n for beq.n .L08009a82'),
    (0x0800860C, 28, 'the enables of fn_080085d0 as b.w own_dma_enable, 7 nop.n (V / I together)'),
    # stages 2 / 2F / 2G (revision 6): the formatter calls and row draws
    # (S2.1, S2.2, S2.4), the AUTO block and the compare block of fn_0800f854 (S2.5, S2.8, S2.9),
    # the frequency key, the 60 Hz OL group (S2.12), the vendor compare call (S2.8)
    (0x0800D2E4, 4, 'bl own_fmt_rs for bl fn_0800e028'), (0x0800D32A, 4, 'bl own_fmt_x for bl fn_0800e028'),
    (0x0800D356, 4, 'bl own_fmt_dqs for bl fn_0800dd44'), (0x0800D378, 4, 'bl own_fmt_th for bl fn_0800dfc4'),
    (0x0800D380, 4, 'bl own_row_draw for bl fn_0800d14c'), (0x0800D43C, 4, 'bl own_fmt_rz for bl fn_0800e028'),
    (0x0800D452, 4, 'bl own_fmt_c for bl fn_0800db24'), (0x0800D48C, 4, 'bl own_fmt_l for bl fn_0800de2c'),
    (0x0800D4B8, 4, 'bl own_row_draw for bl fn_0800d14c'),
    # revision 14: the value-word address for the two shared formatter calls
    # (r3 instead of s0)
    (0x0800D340, 4, 'addw r3, r5, #0x358 for vldr s0, [r5, #0x358] (D)'),
    (0x0800D34C, 4, 'addw r3, r5, #0x354 for vldr s0, [r5, #0x354] (Q)'),
    (0x0800D406, 4, 'addw r3, r0, #0x348 for vldr s0, [r0, #0x348] (|Z|)'),
    (0x0800D432, 4, 'addw r3, r0, #0x33c for vldr s0, [r0, #0x33c] (R)'),
    (0x0800F874, 0x78, 'bl own_auto_class, b.n, nop.n, the kept .L0800f8d6 b.n (AUTO block)'),
    (0x0800DAE4, 10, 'bl own_range_ptr, 3 nop.n for the range name lookup (rlbl.s)'),
    (0x0800DB00, 4, 'own_sel_img for d_0803a114: the selected setting field flat blue (colors.s)'),
    # row colours (own/pal.inc, own/colors.s): the palettes of the eight letter images, and the
    # second row's R image pointer (a blue copy)
    (0x0803D230, 64, 'palette of R 0x0803d2fc, row 1 green'), (0x0803D308, 64, 'palette of C 0x0803d3d4, row 1'),
    (0x0803D4B8, 64, 'palette of L 0x0803d584, row 1'), (0x0803D818, 64, 'palette of Z 0x0803d8e4, row 1'),
    (0x0803D740, 64, 'palette of X 0x0803d80c, row 2 blue'), (0x0803D3E0, 64, 'palette of D 0x0803d4ac, row 2'),
    (0x0803D668, 64, 'palette of Q 0x0803d734, row 2'), (0x0803D590, 64, 'palette of theta 0x0803d65c, row 2'),
    (0x0800D3B0, 4, 'literal own_r2_img for d_0803d2fc (fn_0800d294 case 0, R of row 2)'),
    (0x0800F8FC, 0x108, 'bl own_cmp_show, b.n, nop.n, the kept .L0800f94a b.n (compare block)'),
    (0x0800D97A, 4, 'b.w own_freq_step for ldr r1 / movs r5'),
    (0x0800DA50, 4, 'level literal 0.35 V for 0.3 V (set with the offset)'),
    (0x0800DA5C, 4, 'level literal 0.35 V for 0.2 V (highest with the offset)'),
    (0x0800D958, 4, 'ldr.w r7, 0.35 V for mov.w r7, 0.5 V (highest level with the offset)'),
    (0x0800D9DC, 6, 'b.w own_level_step / nop.n for ldr r2 / vldr s2 (custom level)'),
    (0x0800DAC8, 4, 'bl own_level_label for bl fn_080228d0 (custom level)'),
    (0x0800A036, 4, 'b.w own_open_lim for ldr r0 / cmp r1, #0x64 (custom frequency)'),
    (0x0800DAAE, 4, 'bl own_freq_label for bl fn_080228d0 (custom frequency)'),
    (0x08040F1C, 616, 'picture data of the speed-1 icon d_08041184: PREC for MEDIUM (assets/own/pic/08041184.bin)'),
    (0x0800ECDA, 18, 'bl own_warn_text, 7 nop.n for the WarnType name lookup (BOTH)'),
    (0x0800F684, 4, 'bl own_warn_up for str.w r3, [r4, #0xbf0] (WarnType up to BOTH)'),
    (0x08009A22, 8, 'dialog title suffix: bl own_dlg_sfx + 2 nop (FACT / probes of Calibration, cal.s)'),
    (0x0800EF68, 8, 'calibration dialog: bl own_cal_show + b.w 0x0800EF64 (v1.02.1 screen, keys.s)'),
    (0x0800F6B6, 4, 'bl own_warn_down for str.w r5, [r4, #0xbf0] (WarnType down)'),
    (0x080510D0, 16, 'System page text Version:1.02.1 for Version:V1.1 and its padding (lyrc802 version)'),
    (0x080281E2, 4, 'nop.w for bl fn_0800a7ec'),
    # stage 3 (revision 7): the vendor sweep's running test (own/cal.s runs it)
    (0x0800BDBA, 4, 'movs.n r0, #0 / nop.n for ldr.w r0, [r1, #0xb68]'),
    # English-only build: the factory suffix, the menu toggle, the font counts
    (0x08009B08, 12, 'factory suffix "(FACT)"'), (0x0800D844, 12, 'factory suffix "(FACT)"'),
    (0x0800F78E, 4, 'nop.w for str.w r0, [r4, #0xbe0]'), (0x0800F796, 4, 'nop.w for str.w r5, [r4, #0xbe0]'),
    # the region table: entry 0 handler (copy_init_addr), entry 1 source (image_end)
    (0x0805151C, 4, 'region table entry 0 handler'), (0x08051520, 4, 'region table entry 1 source'),
    # revision 17: the reset handler's clock call, the bounded clock
    # waits of fn_0800ba4c and its cbz as cmp / beq.n / nop, the start-up stage calls of the main
    # function, the secondary-key mark at the dispatch; 0x08028030 and 0x08009474 above
    (0x0800628C, 4, 'own_reset for fn_0800c274 (Reset_Handler literal)'),
    (0x0800BA8C, 6, 'cmp r1, #0 / beq.n / nop for ldrb.w r1, [sp] / cbz r1'),
    (0x0800BAD6, 6, 'bl own_pll_wait / beq.n for the PLLRDF wait'),
    (0x0800BAEC, 10, 'bl own_sw_wait / beq.n / nop.w for the SCLKSTS wait'),
    (0x0802817C, 4, 'bl own_stg_814c'), (0x08028180, 4, 'bl own_stg_lcd'), (0x0802818A, 4, 'bl own_stg_logo'),
    (0x0802818E, 4, 'bl own_stg_b0d8'), (0x08028192, 4, 'bl own_stg_87d4'), (0x08028196, 4, 'bl own_stg_8024'),
    (0x0802819A, 4, 'bl own_stg_first for ldr.w r0, [r4, #0xbc4]'),
    (0x080097B8, 4, 'bl own_sec_key for ldr.w r0, [r4, #0xc6c]'),
    (0x080097FE, 6, 'speed key: above 2 back to 1 (FAST <-> PREC, v1.02.13), str.w r6 + b.n .L0800981a'),
    # zombu4's revision 18f (798d778, ported): DAC_CTRL T1SEL 001 (TIM8 TRGO) in fn_080087d4's block, and
    # TIM1 (with TIM8) started by a TIM5 update instead of by its CNTEN store in fn_08007bdc
    (0x080087DA, 2, 'movs r0, #0x08 for movs r0, #0 (fn_080087d4, T1SEL TIM8)'),
    (0x08007DE4, 4, 'bl own_gen_start for bl set_or_clear_bit_0_0800c404'),
    # zombu4's revision 18c (B6, 8c84749, ported): the 16-bit style setters store the value zero-extended
    # (uxth) instead of a word whose upper half is unwritten stack; each keeps its vendor length and its b.w
    (0x0802657A, 20, 'mov.w / uxth.w / movs.w #0x20 / 2 nop.w (fn_0802657a)'),
    (0x0802659C, 20, 'mov.w / uxth.w / movs.w #0x30 / 2 nop.w (fn_0802659c)'),
    (0x080265DC, 20, 'mov.w / uxth.w / movs.w #0x47 / 2 nop.w (fn_080265dc)'),
    (0x080265FE, 20, 'mov.w / uxth.w / movs.w #0x4d / 2 nop.w (fn_080265fe)'),
    (0x08026694, 20, 'mov.w / uxth.w / movs.w #0x55 / 2 nop.w (fn_08026694)'),
    (0x0802714A, 18, 'uxth.w / movs.w #0x52 / 2 nop.w / nop (fn_0802714a)'),
    (0x08027170, 18, 'uxth.w / movs.w #0x20 / 2 nop.w / nop (fn_08027170)'),
    (0x0802718E, 18, 'uxth.w / movs.w #0x30 / 2 nop.w / nop (fn_0802718e)'),
    (0x080271DC, 18, 'uxth.w / movs.w #0x4d / 2 nop.w / nop (fn_080271dc)'),
    (0x080271FA, 18, 'uxth.w / movs.w #0x36 / 2 nop.w / nop (fn_080271fa)'),
    (0x08027392, 18, 'uxth.w / movs.w #0x44 / 2 nop.w / nop (fn_08027392)'),
    (0x080273DE, 18, 'uxth.w / movs.w #0x55 / 2 nop.w / nop (fn_080273de)'),
    (0x08026FCC, 4, 'str.w r0, [sp] (fn_08026f20, 18c critique S1)'),
    (0x0802AB34, 4, 'str.w r0, [sp] (fn_0802aa00, 18c critique S1)'),
]
# the speed icon pool words (V1.1 address, V1.1 target of our build): pointer words whose target
# differs by design
POOL_RETARGET = {0x08009954: 0x08040F10, 0x0800995C: 0x08041184, 0x08009964: 0x08040C9C,
                 0x0800CE00: 0x08040F10, 0x0800CE08: 0x08041184, 0x0800CE14: 0x08040C9C}
# the expected bytes of the patched fields whose value is fixed (checked as they are)
PATCH_BYTES = {0x08009B08: b'(FACT)' + bytes(6), 0x0800D844: b'(FACT)' + bytes(6),
               0x0800F78E: bytes.fromhex('aff30080'), 0x0800F796: bytes.fromhex('aff30080'),
               # (the F1 / F2 range code counts 0x0802C788 / 0x0802EBD4: freed with the vendor fonts, redraw)
               # S1.6 (movw T3, imm16 0x0E10), S1.9 (b.n T2 offset 12, nop.n)
               0x0800B072: bytes.fromhex('40f61061'), 0x0800BD0A: struct.pack('<H', 0xE006),
               0x08009A64: struct.pack('<H', 0xBF00),
               # stage 2G: nop.w
               0x080281E2: bytes.fromhex('aff30080'),
               # stage 3: movs T1 r0, #0 (0x2000), nop T1 (0xBF00)
               0x0800BDBA: struct.pack('<HH', 0x2000, 0xBF00),
               # revision 14: addw T4 (0xF200 | i << 10 | Rn, imm3 << 12 | Rd << 8 | imm8; imm12 0x358 /
               # 0x354 / 0x348 / 0x33C: i 0, imm3 3, Rd r3)
               0x0800D340: struct.pack('<HH', 0xF205, 0x3358), 0x0800D34C: struct.pack('<HH', 0xF205, 0x3354),
               0x0800D406: struct.pack('<HH', 0xF200, 0x3348), 0x0800D432: struct.pack('<HH', 0xF200, 0x333C),
               # zombu4's revision 18f (ported): movs T1 r0, #0x08 (0x2000 | Rd << 8 | imm8)
               0x080087DA: struct.pack('<H', 0x2008)}
# zombu4's revision 18c (B6, ported): mov.w r3, r2 (MOV register T3: 0xEA4F, Rd << 8 | Rm), uxth.w r2, r1
# (UXTH T2: 0xFA1F, 0xF000 | Rd << 8 | 0x80 | Rm), movs.w r1, #key (MOV immediate T2, S = 1: 0xF05F, Rd << 8 |
# imm8), nop.w (0xF3AF, 0x8000), nop (0xBF00)
UXTH_R2_R1 = struct.pack('<HH', 0xFA1F, 0xF281)
NOP_W = struct.pack('<HH', 0xF3AF, 0x8000)
for _a, _key in ((0x0802657A, 0x20), (0x0802659C, 0x30), (0x080265DC, 0x47), (0x080265FE, 0x4D),
                 (0x08026694, 0x55)):
    PATCH_BYTES[_a] = (struct.pack('<HH', 0xEA4F, 0x0302) + UXTH_R2_R1 + struct.pack('<HH', 0xF05F, 0x0100 | _key)
                       + NOP_W + NOP_W)
for _a, _key in ((0x0802714A, 0x52), (0x08027170, 0x20), (0x0802718E, 0x30), (0x080271DC, 0x4D),
                 (0x080271FA, 0x36), (0x08027392, 0x44), (0x080273DE, 0x55)):
    PATCH_BYTES[_a] = UXTH_R2_R1 + struct.pack('<HH', 0xF05F, 0x0100 | _key) + NOP_W + NOP_W + struct.pack('<H', 0xBF00)
# 18c critique S1: str.w r0, [sp] (STR immediate T3: 0xF8C0 | Rn, Rt << 12 | imm12; Rn sp 13, Rt r0, imm12 0)
for _a in (0x08026FCC, 0x0802AB34):
    PATCH_BYTES[_a] = struct.pack('<HH', 0xF8CD, 0x0000)

# 4-aligned V1.1 words with a value in 0x0802B703..0x08051757 that are data, not addresses
# (V1.1 address -> what)
DATA_WORDS = {
    # 32-bit Thumb-2 instructions with Rd = r8 (objdump of build/app.elf)
    0x08006C1C: 'add.w r8, r5, r3',
    0x0800E508: 'mov.w r8, #3',
    0x08012EB0: 'add.w r8, r8, #4',
    0x08013AF8: 'add.w r8, sp, #4',
    0x0801A618: 'sub.w r8, r5, #4',
    0x0801A72C: 'bfi r8, r3, #0, #5',
    0x0801EB58: 'mov.w r8, #3',
    0x080298A8: 'mla r8, ip, r4, r0',
    # literals and tables that are numbers
    0x0800BB10: 'system_40.s literal 0x08040000: RCC_CFG bits ORed in at 0x0800BAC8',
    0x0802AEE4: 'byte table 1, 2, 4, 8, .. (d_0802aee4)',
    # pixel bytes
    0x0803A5C0: 'pixel bytes of the image 0x0803b15c (data 0x0803a120..)',
    0x0803B0F0: 'pixel bytes of the image 0x0803b15c (data 0x0803a120..)',
    0x0803B608: 'pixel bytes of the image 0x0803c1a4 (data 0x0803b168..)',
    0x0803C138: 'pixel bytes of the image 0x0803c1a4 (data 0x0803b168..)',
}


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def nm(elf):
    out = subprocess.run([NM, elf], capture_output=True, text=True, check=True).stdout
    sym = {}
    for line in out.splitlines():
        p = line.split()
        if len(p) == 3:
            sym.setdefault(p[2], int(p[0], 16))
    return sym


def w32(b, off):
    return struct.unpack_from('<I', b, off)[0]


class PieceMap:
    """V1.1 address -> address in our build, from the freed list (module docstring)."""

    def __init__(self):
        self.freed = sorted(FREED)
        self.kept = []                       # (V1.1 first, V1.1 end, our first)
        shift, a = 0, APP
        for f, l in self.freed:
            self.kept.append((a, f, a - shift))
            n = l - f + 1
            shift += n - n % 4
            a = l + 1
        self.kept.append((a, DATA_END, a - shift))
        self.total_shift = shift

    def __call__(self, old):
        for a, e, n in self.kept:
            if a <= old < e:
                return n + old - a
        return None

    def inverse(self, new):
        for a, e, n in self.kept:
            if n <= new < n + e - a:
                return a + new - n
        return None

    def remainder_at(self, f):
        """Our address of the (size mod 4) bytes left of the freed range starting at f."""
        for a, e, n in self.kept:
            if e == f:
                return n + e - a
        raise KeyError(hex(f))


def unpack(data, size):
    """The __decompress format (0x08007954..0x080079A8): token; literal count token & 7 (0: next
    byte), copies count - 1 bytes; run token >> 4 (0: next byte); bit 3: offset byte, run + 2 bytes
    from dst - offset, else run zero bytes; while dst < dst + size."""
    out, src = bytearray(), 0
    while len(out) < size:
        tok = data[src]; src += 1
        lit = tok & 7
        if lit == 0:
            lit = data[src]; src += 1
        run = tok >> 4
        if run == 0:
            run = data[src]; src += 1
        out += data[src:src + lit - 1]
        src += lit - 1
        if tok & 8:
            off = data[src]; src += 1
            p = len(out) - off
            for _ in range(run + 2):
                out.append(out[p]); p += 1
        else:
            out += bytes(run)
    return bytes(out)


def map_value(x, so, pm):
    """Our value of a V1.1 flash word x (so: symbols of our build): code (and the vector table)
    does not move, the packed image start and the image end are their labels, data words map."""
    if APP <= x < CODE_END:
        return x
    if x == DATA_END:
        return so['d_08051530']
    if x == V11_END:
        return so['image_end']
    return pm(x)


def expected_ram(so, pm=None):
    """The initial RAM image our build must produce (C3): the vendor block 08051530.bin unpacked,
    row 0 := row 1 of the 17 tables, each flash word mapped."""
    pm = pm or PieceMap()
    v = open(VENDOR_APP, 'rb').read()
    packed = open(PACKED_RAM, 'rb').read()
    check(packed == v[DATA_END - APP:DATA_END - APP + len(packed)], 'C3: 08051530.bin differs from V1.1')
    ram = bytearray(unpack(packed, RAM_IMAGE_SIZE))
    check(len(ram) == RAM_IMAGE_SIZE and hashlib.sha256(ram).hexdigest() == RAM_IMAGE_SHA256,
          'C3: unpacked V1.1 image: %d bytes, sha256 %s' % (len(ram), hashlib.sha256(ram).hexdigest()))
    for base, n in TABLES.items():
        off = base - 0x20000000
        ram[off:off + 4 * n] = ram[off + 4 * n:off + 8 * n]
    for off in range(0, RAM_IMAGE_SIZE, 4):
        x = w32(ram, off)
        if APP <= x < APP_END:
            want = map_value(x, so, pm)
            check(want is not None, 'C3: 0x%08X = 0x%08X lies in a freed range' % (0x20000000 + off, x))
            struct.pack_into('<I', ram, off, want)
    for a, sym in RAM_OWN.items():          # our own texts (redraw)
        struct.pack_into('<I', ram, a - 0x20000000, so[sym])
    return bytes(ram)


def input_sections(map_path):
    """{(object path, section name): address} from the linker map (placed sections only)."""
    text = open(map_path).read().split('Linker script and memory map', 1)[1]
    sec = {}
    for m in re.finditer(r'^ (\.[^\s*]+)\s+0x([0-9a-f]+)\s+0x([0-9a-f]+)\s+(\S+\.o)$', text, re.M):
        name, addr, size, obj = m.group(1), int(m.group(2), 16), int(m.group(3), 16), m.group(4)
        if size:
            sec[(obj, name)] = addr
    return sec


def relocations(sections):
    """[(address in our build, type, symbol)] of every R_ARM_ABS32 / R_ARM_REL32 of the objects."""
    out = []
    discarded = {'.text.' + f for _, _, fs in CODE_HOLES for f in fs.split()}
    objs = sorted({o for o, _ in sections})
    for obj in objs:
        dump = subprocess.run([OBJDUMP, '-r', os.path.join(FW, obj)], capture_output=True, text=True,
                              check=True).stdout
        name = None
        for line in dump.splitlines():
            m = re.match(r'RELOCATION RECORDS FOR \[(.+)\]:', line)
            if m:
                name = m.group(1)
                continue
            m = re.match(r'([0-9a-f]{8}) (R_ARM_ABS32|R_ARM_REL32)\s+(\S+)', line)
            if m and name is not None:
                base = sections.get((obj, name))
                if base is None and name in discarded:
                    continue
                check(base is not None, '%s: section %s not in the map' % (obj, name))
                sym = re.sub(r'[+-]0x[0-9a-f]+$', '', m.group(3))
                out.append((base + int(m.group(1), 16), m.group(2), sym))
    return out


def run():
    notes = []
    v = open(VENDOR_APP, 'rb').read()
    o = open(OWN_BIN, 'rb').read()
    so, sv = nm(OWN_ELF), nm(V11_ELF)
    pm = PieceMap()
    check(len(v) == V11_END - APP, 'V1.1 size %d' % len(v))
    check(sum(l - f + 1 for f, l in FREED) == 79220 and pm.total_shift == 79220,
          'freed list: %d bytes, shift %d' % (sum(l - f + 1 for f, l in FREED), pm.total_shift))
    check(so['own_image_end'] == APP + len(o), 'own_image_end 0x%08X, image end 0x%08X'
          % (so['own_image_end'], APP + len(o)))

    def vword(a):
        return w32(v, a - APP)

    def oword(a):
        return w32(o, a - APP)

    def in_freed(a):
        return any(f <= a <= l for f, l in FREED)

    # P0: the labels against the map
    labels = 0
    for name, addr in so.items():
        m = re.fullmatch(r'd_(0[0-9a-f]{7})', name)
        if not m:
            continue
        old = int(m.group(1), 16)
        if CODE_END <= old < DATA_END and not in_freed(old):
            check(addr == pm(old), 'P0: %s at 0x%08X, map 0x%08X' % (name, addr, pm(old)))
            labels += 1
    check(so['d_08051510'] == pm(TABLE) and so['d_08051530'] == pm(TABLE) + 32,
          'P0: region table 0x%08X, image 0x%08X' % (so['d_08051510'], so['d_08051530']))
    notes.append('P0: %d labels at map(address)' % labels)

    # pointer words of our build in the mapped part
    sections = input_sections(OWN_MAP)
    relocs = relocations(sections)
    own_start = so['d_08051530']
    ptr = {}                                  # our address -> (type, symbol)
    for addr, typ, sym in relocs:
        if APP <= addr < own_start:
            check(addr % 4 == 0, 'relocated word at unaligned 0x%08X' % addr)
            ptr[addr] = (typ, sym)

    # C1
    patched = set()
    for a, n, what in PATCHES:
        patched |= set(range(a, a + n))
    for f, e, _ in CODE_HOLES:
        patched |= set(range(f, e))
    for a, want in PATCH_BYTES.items():
        check(o[pm(a) - APP:pm(a) - APP + len(want)] == want, 'C1: %s at 0x%08X' % (hex(a), pm(a)))
    n_abs = n_rel = 0
    covered = set()
    for new, (typ, sym) in sorted(ptr.items()):
        old = pm.inverse(new)
        check(old is not None, 'C1: relocated word at 0x%08X outside the mapped pieces' % new)
        covered |= set(range(old, old + 4))
        if old in patched:
            continue
        vv, ov = vword(old), oword(new)
        if typ == 'R_ARM_REL32':
            check(sym in sv and sym in so, 'C1: REL32 0x%08X symbol %s' % (old, sym))
            check(ov == (vv + so[sym] - sv[sym]) & 0xFFFFFFFF, 'C1: REL32 at 0x%08X (V1.1 0x%08X) holds 0x%08X, '
                  'V1.1 0x%08X moved by %d' % (new, old, ov, vv, so[sym] - sv[sym]))
            n_rel += 1
            continue
        if old in POOL_RETARGET:
            check(ov == pm(POOL_RETARGET[old]), 'C1: pool word 0x%08X holds 0x%08X' % (old, ov))
            n_abs += 1
            continue
        want = map_value(vv, so, pm)
        check(want is not None, 'C1: ABS32 at 0x%08X: V1.1 value 0x%08X lies in a freed range' % (old, vv))
        check(ov == want, 'C1: ABS32 at 0x%08X (V1.1 0x%08X, %s) holds 0x%08X, map(0x%08X) = 0x%08X'
              % (new, old, sym, ov, vv, want))
        if sym in sv and sym in so:
            check(ov == (vv + so[sym] - sv[sym]) & 0xFFFFFFFF, 'C1: ABS32 at 0x%08X: symbol %s moved by %d'
                  % (new, sym, so[sym] - sv[sym]))
        n_abs += 1
    bad = []
    for a, e, n in pm.kept:
        for old in range(a, e):
            if old in covered or old in patched:
                continue
            if v[old - APP] != o[n + old - a - APP]:
                bad.append(old)
    check(not bad, 'C1: %d bytes differ from V1.1, first V1.1 addresses %r' % (len(bad), [hex(x) for x in bad[:8]]))
    notes.append('C1: %d kept bytes, %d ABS32 and %d REL32 words checked, %d patched sites'
                 % (sum(e - a for a, e, _ in pm.kept), n_abs, n_rel, len(PATCHES)))

    # C2
    raw = []
    for a in range(APP, DATA_END, 4):
        if any(in_freed(x) for x in range(a, a + 4)):
            continue
        x = vword(a)
        if FIRST_FREED <= x < V11_END and pm(a) not in ptr and a not in DATA_WORDS \
                and not any(pa <= a < pa + pn for pa, pn, _ in PATCHES) \
                and not in_hole(a):                                         # a patched site (e.g. a font's kerning 0)
            raw.append((a, x))
    check(not raw, 'C2: %d raw words with an address value, first %r'
          % (len(raw), [(hex(a), hex(x)) for a, x in raw[:8]]))
    for a in DATA_WORDS:
        if any(pa <= a < pa + pn for pa, pn, _ in PATCHES) or in_hole(a) or in_freed(a):
            continue            # inside a replaced or freed block (e.g. a redraw picture)
        check(FIRST_FREED <= vword(a) < V11_END and pm(a) not in ptr and o[pm(a) - APP:pm(a) - APP + 4] == v[a - APP:a - APP + 4],
              'C2: data word 0x%08X not as listed' % a)
    notes.append('C2: no raw address word; %d data words listed' % len(DATA_WORDS))

    # C3
    want = expected_ram(so, pm)
    img = so['d_08051530']
    typed = o[img - APP:img - APP + RAM_IMAGE_SIZE]
    check(len(typed) == RAM_IMAGE_SIZE, 'C3: typed image cut short')
    flash = 0
    for off in range(0, RAM_IMAGE_SIZE, 4):
        x, y = w32(want, off), w32(typed, off)
        check(y == x, 'C3: 0x%08X holds 0x%08X, expected 0x%08X' % (0x20000000 + off, y, x))
        flash += APP <= x < APP_END
    tab = so['d_08051510']
    check(struct.unpack_from('<4I', o, tab - APP) == (img, 0x20000000, RAM_IMAGE_SIZE, so['copy_init_addr']),
          'C3: region table entry 0 %r' % [hex(x) for x in struct.unpack_from('<4I', o, tab - APP)])
    check(struct.unpack_from('<4I', o, tab + 16 - APP) == (so['image_end'], 0x2000057C, 0x15E2C,
                                                            sv['zero_fill_words_addr']),
          'C3: region table entry 1 %r' % [hex(x) for x in struct.unpack_from('<4I', o, tab + 16 - APP)])
    check(so['image_end'] == img + RAM_IMAGE_SIZE, 'C3: image_end 0x%08X' % so['image_end'])
    notes.append('C3: typed RAM image at 0x%08X equals the unpacked V1.1 image (row 0 := row 1), %d flash words '
                 'mapped' % (img, flash))

    # C4
    left = 0
    for f, l in FREED:
        r = (l - f + 1) % 4
        at = pm.remainder_at(f)
        check(o[at - APP:at - APP + r] == b'\xff' * r, 'C4: remainder of 0x%08X at 0x%08X' % (f, at))
        left += r
    check(left == 0, 'C4: %d bytes left of the freed ranges' % left)
    end = so['own_image_end']
    notes.append('C4: 0 bytes of 0xFF left of 79220 freed; free block 0x%08X..0x%08X, %d bytes'
                 % (end, APP_END - 1, APP_END - end))

    # C5
    text = open(OWN_MAP).read()
    body = text.split('Linker script and memory map', 1)[1]
    placed = input_sections(OWN_MAP)
    used = 0
    for f, e, fs in CODE_HOLES:
        check(e > f and (e - f) % 2 == 0, 'C5: hole 0x%08X..0x%08X' % (f, e))
        for fn in fs.split():
            check(fn not in so and not any(n == '.text.' + fn for _, n in placed), 'C5: %s is not discarded' % fn)
    for m in re.finditer(r'^ (\.[^\s*]+)\s+0x([0-9a-f]+)\s+0x([0-9a-f]+)\s+(\S+\.o)$', body, re.M):
        name, addr, size, obj = m.group(1), int(m.group(2), 16), int(m.group(3), 16), m.group(4)
        if not size:
            continue
        hole = [(f, e) for f, e, _ in CODE_HOLES if f <= addr < e or f < addr + size <= e]
        if not hole:
            continue
        check(re.fullmatch(r'\.(text|rodata)\.own\..+', name), 'C5: %s %s in a hole' % (obj, name))
        check(hole[0][0] <= addr and addr + size <= hole[0][1], 'C5: %s %s crosses a hole end' % (obj, name))
        used += size
    room = sum(e - f for f, e, _ in CODE_HOLES)
    notes.append('C5: %d code holes, %d bytes: %d of ours placed, %d free' % (len(CODE_HOLES), room, used, room - used))
    return notes


def main():
    try:
        notes = run()
    except AssertionError as e:
        print('check_pack: FAIL %s' % e)
        sys.exit(1)
    for n in notes:
        print('  ' + n)
    print('check_pack: OK')


if __name__ == '__main__':
    main()
