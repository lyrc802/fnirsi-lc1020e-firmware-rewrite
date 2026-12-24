/* Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md. */
/* link_own.ld - memory layout of our application build (make own): the port's code at its
 * fixed addresses, then the packed data, then our modules (firmware/own/*.s).
 *
 * 0x08006000 vector table, 0x08006198 every function of the port in its original address
 * order (link_units.ld), up to 0x0802AE94, as in link.ld: the .ifdef OWN hooks are same-size
 * changes, so every ported function keeps its address (the hook sites, own/power.s
 * LR_VENDOR_DEL and the 30 code pointers of the initial RAM image rely on it).
 *
 * From 0x0802AE94 the read-only data (link_rodata.ld: src/rodata_01.s .. rodata_04.s in V1.1
 * order), packed: each freed range of the English-only build (the CJK font tails, the Chinese
 * speed icons, the Chinese strings) is reduced to its size mod 4 bytes of 0xFF, so every
 * kept byte keeps its V1.1 address mod 4 and stays next to its V1.1 neighbours; every pointer
 * to the data is a label (code literals, descriptor and font words, the typed initial RAM
 * image), so the linker sets it. In this build a d_<address> name is the V1.1 address of its
 * data, no longer its address (tests/check_pack.py maps one to the other). The packed V1.1
 * RAM image is replaced by the typed image d_08051530 directly after the region table
 * d_08051510 (src/rodata_04.s): __scatterload compares the table walk against d_08051530
 * (unsigned, 0x08007860) and loads the table with ldm.w (0x08007858, faults on an unaligned
 * address), hence the ASSERTs below.
 *
 * Then the code (.text.own.*) and the constant data (.rodata.own.*) of own/*.s (some of them sit
 * in the code holes instead: link_units.ld); their end own_image_end must stay at or below
 * 0x08059000 (the spare record area follows) and 0x08062000, the end of the application area of the
 * two-part bootloader (bootloader/src/slot.inc APP_END).
 *
 * Our RAM 0x20018000..0x2001DFFF and the no-init words 0x2001FFE8..0x2001FFFF are absolute
 * addresses in own/own.inc: no section is placed in RAM, and the ASSERT below refuses an
 * image whose objects hold any .data or .bss bytes.
 */
MEMORY
{
  FLASH (rx) : ORIGIN = 0x08006000, LENGTH = 0x5C000
}
ENTRY(Reset_Handler)
SECTIONS
{
  /* Holes (lyrc802): vendor code nobody reaches in our build (tools: flash audit reach2.py), discarded
   * here so its bytes take our sections (link_units.ld "hole" lines; tests/check_pack.py CODE_HOLES).
   * First in SECTIONS: an input section goes to the first statement that names it. The link fails
   * if any kept code or data still refers to one of these functions. */
  /DISCARD/ :
  {
    /* 0x08006198 192 B */ *(.text.fn_08006198) *(.text.fn_08006202)
    /* 0x08006308 3540 B */ *(.text.complex_magnitude_f32) *(.text.fn_08006404) *(.text.fn_08006592) *(.text.fn_080069dc) *(.text.float_array_max_with_index) *(.text.fn_08006c00)
    /* 0x08007112 18 B */ *(.text.fill_bytes_returning_destination)
    /* 0x080074A0 92 B */ *(.text.fn_080074a0)
    /* 0x08007954 88 B */ *(.text.__decompress)
    /* 0x08007BDC 860 B */ *(.text.fn_08007bdc) *(.text.fn_08007e24) *(.text.fn_08007e7c) *(.text.fn_08007efc)
    /* 0x0800811C 4 B */ *(.text.fn_0800811c)
    /* 0x08008638 4 B */ *(.text.store_word_offset_4)
    /* 0x08008786 14 B */ *(.text.test_bits)
    /* 0x08008814 1096 B */ *(.text.fn_08008814) *(.text.fn_08008968) *(.text.fn_08008a1c) *(.text.fn_08008ac0)
    /* 0x08008D14 12 B */ *(.text.write_word_40010414)
    /* 0x08008E04 24 B */ *(.text.fn_08008e04)
    /* 0x08008E40 612 B */ *(.text.fn_08008e40) *(.text.fn_08008ea8) *(.text.fn_08008f94) *(.text.fn_0800901c)
    /* 0x08009BA0 116 B */ *(.text.fn_08009ba0) *(.text.fn_08009bfc)
    /* 0x0800A068 2436 B */ *(.text.fn_0800a068) *(.text.fn_0800a7ec)
    /* 0x0800ADCC 212 B */ *(.text.fn_0800adcc)
    /* 0x0800B634 168 B */ *(.text.fn_0800b634) *(.text.fn_0800b6c4)
    /* 0x0800BECC 292 B */ *(.text.fn_0800becc) *(.text.fn_0800bfc8)
    /* 0x0800C00C 612 B */ *(.text.fn_0800c00c) *(.text.fn_0800c034) *(.text.fn_0800c0c8) *(.text.fn_0800c100) *(.text.fn_0800c124) *(.text.fn_0800c1ac) *(.text.fn_0800c1f4)
    /* 0x0800FB40 20 B */ *(.text.fn_0800fb40) *(.text.swap_bytes_16)
    /* 0x0800FC1C 348 B */ *(.text.fn_0800fc1c)
    /* 0x0800FDEC 244 B */ *(.text.fn_0800fdec) *(.text.fn_0800fe80) *(.text.fn_0800fe84)
    /* 0x0800FEE4 244 B */ *(.text.fn_0800fee4) *(.text.fn_0800ff2c) *(.text.fn_0800ff70)
    /* 0x08011C3C 16 B */ *(.text.copy_words_ascending) *(.text.return_only_08011c4a)
    /* 0x08014B74 96 B */ *(.text.copy_flash_block_to_ram) *(.text.fn_08014b94)
  }

  .vectors 0x08006000 : { KEEP(*(.vectors)) } > FLASH
  ASSERT(. == 0x08006198, "vector table does not end at 0x08006198")

  .text 0x08006198 :
  {
    INCLUDE link_units.ld
  } > FLASH
  ASSERT(. == 0x0802AE94, "code does not end at 0x0802AE94")

  .rodata 0x0802AE94 :
  {
    INCLUDE link_rodata.ld
  } > FLASH
  ASSERT((d_08051510 & 3) == 0, "region table d_08051510 is not word aligned")
  ASSERT(d_08051530 - d_08051510 == 32, "the RAM image does not follow the region table")

  .own :
  {
    KEEP(*(.text.own.*))
    KEEP(*(.rodata.own.*))
    /* the new measurement engine, C (own/eng_*.c, `make eng` only; no such object in `make own`) */
    KEEP(*eng_*.o(.text .text.* .rodata .rodata.*))
    . = ALIGN(4);
    own_image_end = .;
  } > FLASH
  ASSERT(own_image_end <= 0x08062000, "our build does not end at or below 0x08062000")
  /* lyrc802, on-meter calibration: the 18 pages 0x08059000..0x08061FFF are the spare record area
   * (own.inc SPARE_BASE; a firmware update erases only the pages of the image, so they survive an
   * update). Lower SPARE_BASE by a page only together with the record planning. */
  ASSERT(own_image_end <= 0x08059000, "our build reaches the spare record area 0x08059000")
  /* `make eng`: the clips' pages (own.inc CLIP_BASE) below it */
  ASSERT(!DEFINED(ne_init) || own_image_end <= 0x08057000, "our build reaches the clips' pages 0x08057000")

  .ramcheck (NOLOAD) :
  {
    *(.data) *(.data.*) *(.bss) *(.bss.*) *(COMMON)
  }
  ASSERT(SIZEOF(.ramcheck) == 0, "an object holds .data or .bss: our RAM is absolute only")

  /DISCARD/ : { *(.ARM.attributes) *(.comment) *(.ARM.exidx*) }
}
