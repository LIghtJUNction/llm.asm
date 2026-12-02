# Phase 2: Qwen3 and Qwen3.5 Multiboot kernels.
P2_DIR     := 02-baremetal-os
OS_BUILD   := $(BUILD)/os$(OS_SUFFIX)
OS_ELF64   := $(OS_BUILD)/asm-llm-os.elf64
OS_ELF     := $(BUILD)/asm-llm-os$(OS_SUFFIX).elf
OS_ISO     := $(BUILD)/asm-llm-os$(OS_SUFFIX).iso
OS_AFLAGS  := -f elf64 -DBARE_METAL -DFAST_Q8=$(FAST_Q8) -DAVX1=$(AVX1) -DSSE2=$(SSE2) -I$(SHARED_DIR)/ -I$(P2_DIR)/
ifeq ($(MODEL_ARCH),qwen35)
OS_AFLAGS  += -DQWEN35=1
endif
OS_LDFLAGS := -m elf_x86_64 -T $(P2_DIR)/linker.ld --gc-sections -s -z max-page-size=0x1000 -z noexecstack

OS_OBJS := \
	$(OS_BUILD)/boot.o \
	$(OS_BUILD)/drivers.o \
	$(OS_BUILD)/fbcon.o \
	$(OS_BUILD)/runtime.o \
	$(OS_BUILD)/smp.o \
	$(OS_BUILD)/kernel.o \
	$(OS_BUILD)/math.o \
	$(OS_BUILD)/matmul.o \
	$(OS_BUILD)/tokenizer.o \
	$(OS_BUILD)/transformer.o \
	$(OS_BUILD)/ctxshift.o

.PHONY: os os-qwen35 os-check os-iso os-iso-dual os-run isa-check need-isa

OS_CONFIG := $(OS_BUILD)/.config
OS_SIGNATURE := $(NASM) $(OS_AFLAGS) | $(OS_LD) $(OS_LDFLAGS) | $(OBJCOPY)

$(OS_BUILD):
	mkdir -p $(OS_BUILD)

$(OS_CONFIG): $(call config-prerequisite,$(OS_CONFIG),$(OS_SIGNATURE)) | $(OS_BUILD)
	$(call update-config,$(OS_SIGNATURE))

$(OS_BUILD)/%.o: $(P2_DIR)/%.asm $(OS_CONFIG) | $(OS_BUILD)
	$(call assemble,$(OS_AFLAGS))

$(addprefix $(OS_BUILD)/,math.o tokenizer.o transformer.o ctxshift.o): $(OS_BUILD)/%.o: $(SHARED_DIR)/%.asm $(OS_CONFIG) | $(OS_BUILD)
	$(call assemble,$(OS_AFLAGS))

$(OS_BUILD)/matmul.o: $(SHARED_DIR)/$(MATMUL_SRC).asm $(OS_CONFIG) | $(OS_BUILD)
	$(call assemble,$(OS_AFLAGS))

-include $(OS_OBJS:%=%.d)

$(OS_ELF64): $(OS_OBJS) $(P2_DIR)/linker.ld
	$(OS_LD) $(OS_LDFLAGS) $(OS_OBJS) -o $@

$(OS_ELF): $(OS_ELF64)
	$(OBJCOPY) -O elf32-i386 $< $@

os: $(OS_ELF)

ifeq ($(MODEL_ARCH),qwen35)
os-qwen35: os
else
os-qwen35:
	$(MAKE) os MODEL_ARCH=qwen35
endif

os-check: $(OS_ELF)
	ls -la $(OS_ELF)
	file $(OS_ELF)
	readelf -S $(OS_ELF)
	readelf -l $(OS_ELF)
	readelf -d $(OS_ELF) || true
	wc -l $(P2_DIR)/*.asm $(P2_DIR)/*.inc $(P2_DIR)/linker.ld

os-iso: $(OS_ELF)
	bash scripts/mkiso.sh "$(OS_ELF)" "$(MODEL)" "$(OS_ISO)" '$(CMDLINE)'

# Scan built binaries for instructions outside the selected baseline.
#   AVX1=1: Phase 1 + Phase 2 binaries against the AVX1 (Sandy Bridge) profile
#   SSE2=1: the Phase 2 kernel against the x86-64 SSE2 profile
# need-isa comes first, so a run without AVX1=1 / SSE2=1 stops before it rebuilds anything
ifeq ($(SSE2),1)
isa-check: need-isa $(OS_ELF)
	$(PYTHON) scripts/check_isa.py --profile sse2 $(OS_ELF)
else
isa-check: need-isa $(TARGET) $(OS_ELF)
	$(PYTHON) scripts/check_isa.py --profile avx1 $(TARGET) $(OS_ELF)
endif

need-isa:
	@test "$(AVX1)" = 1 -o "$(SSE2)" = 1 || { echo "isa-check needs AVX1=1 or SSE2=1 (it scans the AVX1 / SSE2 binaries)" >&2; exit 2; }

# One ISO with a GRUB menu: MODEL on the default kernel (Qwen3) and MODEL2 on the qwen35 kernel
# (Qwen3.5-2B); needs a 4G+ VM
MODEL2  ?= models/qwen35-2b-q8_0-v3.asmbin
os-iso-dual:
	$(MAKE) os
	$(MAKE) os-qwen35
	KERNEL2=$(BUILD)/asm-llm-os-qwen35.elf MODEL2="$(MODEL2)" bash scripts/mkiso.sh $(BUILD)/asm-llm-os.elf "$(MODEL)" $(BUILD)/asm-llm-os-dual.iso '$(CMDLINE)'

os-run: $(OS_ELF)
	qemu-system-x86_64 -enable-kvm -cpu host -m $(RAM) -smp $(SMP) \
		-kernel $(OS_ELF) -initrd "$(MODEL)" \
		-append '$(CMDLINE)' -nographic
