# Modified by lyrc802 (2026), with Claude: changed from zombu4's original; see README.md.
# Makefile - build the FNIRSI LC1020E application from its assembly source and prove it byte for byte.
#
#   make vendor-data IMAGE=<LC1020E_V1.1_250702.bin>
#                 copy the vendor data blocks the source includes with .incbin (fonts, pictures,
#                 tables, the packed initial RAM image; listed with their SHA-256 in vendor_blobs.tsv)
#                 out of your own copy of the vendor update file into assets/vendor/; they are not
#                 part of this repository
#   make          build/APP.bin: assemble src/*.s, link with link.ld, 0x08006000..0x08051757
#                 (309080 bytes)
#   make check    build/APP.bin, then its size and SHA-256 compared with the vendor update file
#                 V1.1 (the byte proof of the port)
#   make uf2      build/APP.uf2 for the update drive of the slot bootloader (../tools/bin2uf2.py)
#   make own      our application build: src/*.s and own/*.s assembled with --defsym OWN=1 (the
#                 .ifdef OWN hooks in src/ and our modules), linked with link_own.ld (the port's
#                 code at its fixed addresses up to 0x0802AE94, then the packed data with the
#                 typed initial RAM image, then own/, end at or below 0x08062000, no RAM
#                 section), build/own/APP_OWN.bin and build/own/APP_OWN.uf2; check it with
#                 python3 -I ../tests/check_pack.py. Never-brick: own/
#                 reaches the flash controller only through own/save.s (flash_word,
#                 flash_erase_page and their gate); no other file of own/ addresses it.
#   make eng      the same build with the new measurement engine in C (own/eng_*.c, --defsym NEWENG=1),
#                 in build/eng/; check it with check_pack.py --eng and
#                 check_never_brick.py --app build/eng/APP_OWN.bin build/eng/app_own.elf
#   make clean    remove build/
#
# Needs the GNU Arm Embedded binutils (arm-none-eabi-as, -ld, -objcopy), shasum and python3; make eng
# arm-none-eabi-gcc too.

CROSS   ?= arm-none-eabi-
AS      := $(CROSS)as
LD      := $(CROSS)ld
OBJCOPY := $(CROSS)objcopy
ASFLAGS := -march=armv7e-m -mthumb -I .
SRC     := $(wildcard src/*.s)
OBJ     := $(patsubst src/%.s,build/%.o,$(SRC))
STAMP   := assets/vendor/.ok
ifeq ($(NEWENG),1)
OUT     := build/eng
OWNDEF  := --defsym OWN=1 --defsym NEWENG=1
ENG_OBJ := $(patsubst own/%.c,build/eng/c/%.o,$(wildcard own/eng_*.c))
else
OUT     := build/own
OWNDEF  := --defsym OWN=1
endif
CC      := $(CROSS)gcc
CFLAGS  := -std=c11 -O2 -mthumb -mcpu=cortex-m4 -mfpu=fpv4-sp-d16 -mfloat-abi=hard -ffreestanding \
           -fno-math-errno -ffp-contract=off -fno-common -fno-unwind-tables -fno-asynchronous-unwind-tables \
           -fno-tree-loop-distribute-patterns -ffunction-sections -fdata-sections \
           -Wall -Wextra -Wdouble-promotion -Werror
OWN_SRC := $(wildcard own/*.s)
OWN_INC := $(wildcard own/*.inc)
OWN_ASSETS := $(wildcard assets/own/*.bin assets/own/*/*.bin)
OWN_OBJ := $(patsubst src/%.s,$(OUT)/src/%.o,$(SRC)) $(patsubst own/%.s,$(OUT)/mod/%.o,$(OWN_SRC))

# the vendor update file V1.1 (LC1020E_V1.1_250702.bin)
APP_SIZE   := 309080
APP_SHA256 := 3920cebfec0c249714ac6345996c97f7aba358fdbbe283d58027dfe9dc9033ff

all: build/APP.bin

$(STAMP):
	@echo "missing assets/vendor: run make vendor-data IMAGE=<LC1020E_V1.1_250702.bin> first"; exit 1

vendor-data:
	@test -n "$(IMAGE)" || { echo "usage: make vendor-data IMAGE=<LC1020E_V1.1_250702.bin>"; exit 1; }
	python3 -I ../tools/vendor_data.py "$(IMAGE)" vendor_blobs.tsv assets/vendor
	@touch $(STAMP)

$(OUT)/src/%.o: src/%.s $(STAMP) $(OWN_ASSETS) | $(OUT)/src
	$(AS) $(ASFLAGS) $(OWNDEF) -o $@ $<

$(OUT)/mod/%.o: own/%.s $(OWN_INC) $(OWN_ASSETS) | $(OUT)/mod
	$(AS) $(ASFLAGS) $(OWNDEF) -o $@ $<

build/eng/c/own_inc.h: $(OWN_INC) ../tools/inc2h.py | build/eng/c
	python3 -I ../tools/inc2h.py own/own.inc $@ $(OWNDEF)

build/eng/c/%.o: own/%.c own/eng.h build/eng/c/own_inc.h | build/eng/c
	$(CC) $(CFLAGS) -I build/eng/c -c -o $@ $<

build/%.o: src/%.s $(STAMP) | build
	$(AS) $(ASFLAGS) -o $@ $<

build/app.elf: $(OBJ) link.ld link_units.ld link_rodata.ld
	@test -n "$(OBJ)" || { echo "src/ holds no .s file"; exit 1; }
	$(LD) --no-warn-rwx-segments -T link.ld -Map build/app.map -o $@ $(OBJ)

build/APP.bin: build/app.elf
	$(OBJCOPY) -O binary $< $@

check: build/APP.bin
	@test `wc -c < $<` -eq $(APP_SIZE) || { echo "$<: size differs from $(APP_SIZE)"; exit 1; }
	@echo "$(APP_SHA256)  $<" | shasum -a 256 -c -

uf2: build/APP.bin
	python3 -I ../tools/bin2uf2.py $< build/APP.uf2

own: $(OUT)/APP_OWN.bin $(OUT)/APP_OWN.uf2

eng:
	$(MAKE) NEWENG=1 own

$(OUT)/app_own.elf: $(OWN_OBJ) $(ENG_OBJ) link_own.ld link_units.ld link_rodata.ld
	@test -n "$(OWN_SRC)" || { echo "own/ holds no .s file"; exit 1; }
	$(LD) --no-warn-rwx-segments -T link_own.ld -Map $(OUT)/app_own.map -o $@ $(OWN_OBJ) $(ENG_OBJ)

$(OUT)/APP_OWN.bin: $(OUT)/app_own.elf
	$(OBJCOPY) -O binary $< $@

$(OUT)/APP_OWN.uf2: $(OUT)/APP_OWN.bin
	python3 -I ../tools/bin2uf2.py $< $@

build:
	mkdir -p build

$(OUT)/src $(OUT)/mod build/eng/c:
	mkdir -p $@

clean:
	rm -rf build

.PHONY: all vendor-data check uf2 own eng clean
