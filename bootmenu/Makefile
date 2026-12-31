# make                      menu for the tablet (bootmenu.bin)
# make KEYS=qemu OUT=...    menu for tests/bootmenu/run_qemu.py
KEYS ?= nabu
OUT ?= out
LLVM ?=
CC = $(LLVM)clang --target=aarch64-linux-gnu
LD = $(LLVM)ld.lld
OBJCOPY = $(LLVM)llvm-objcopy
# No floating point and no unaligned access: the MMU is off.
CFLAGS = -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding -fno-builtin -fpie -fno-jump-tables \
	-mgeneral-regs-only -mstrict-align -fno-stack-protector -fno-asynchronous-unwind-tables

$(OUT)/bootmenu.bin: $(OUT)/bootmenu.elf
	$(OBJCOPY) -O binary --set-section-flags .bss=alloc,load,contents $< $@

$(OUT)/bootmenu.elf: $(OUT)/start.o $(OUT)/menu.o $(OUT)/keys_$(KEYS).o bootmenu.lds
	$(LD) --no-undefined -static -T bootmenu.lds -o $@ $(filter %.o,$^)

$(OUT)/%.o: %.c menu.h br_draw.h br_frames.h Makefile | $(OUT)
	$(CC) $(CFLAGS) -c -o $@ $<

$(OUT)/%.o: %.S Makefile | $(OUT)
	$(CC) -c -o $@ $<

$(OUT):
	mkdir -p $@
