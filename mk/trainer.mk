# Phase 3: Mini-GPT trainer.
P3_DIR       := 03-minigpt-train
TRAIN_BUILD  := $(BUILD)/train
TRAIN_TARGET := $(BUILD)/asm-gpt-train
TRAIN_AFLAGS := -f elf64 -I$(SHARED_DIR)/ -I$(P3_DIR)/

TRAIN_OBJS := \
	$(BUILD)/syscalls.o \
	$(BUILD)/math.o \
	$(TRAIN_BUILD)/sgemm.o \
	$(TRAIN_BUILD)/kernels.o \
	$(TRAIN_BUILD)/model.o \
	$(TRAIN_BUILD)/tui.o \
	$(TRAIN_BUILD)/main.o

.PHONY: train train-check avx1-guard

TRAIN_CONFIG := $(TRAIN_BUILD)/.config
TRAIN_SIGNATURE := $(NASM) $(TRAIN_AFLAGS)

$(TRAIN_BUILD):
	mkdir -p $(TRAIN_BUILD)

$(TRAIN_CONFIG): $(call config-prerequisite,$(TRAIN_CONFIG),$(TRAIN_SIGNATURE)) | $(TRAIN_BUILD)
	$(call update-config,$(TRAIN_SIGNATURE))

$(TRAIN_BUILD)/%.o: $(P3_DIR)/%.asm $(TRAIN_CONFIG) | $(TRAIN_BUILD)
	$(call assemble,$(TRAIN_AFLAGS))

-include $(filter $(TRAIN_BUILD)/%,$(TRAIN_OBJS:%=%.d))

$(TRAIN_TARGET): $(TRAIN_OBJS)
	$(LD) $(LDFLAGS) $(TRAIN_OBJS) -o $@

train: $(TRAIN_TARGET)

# Phase 3 has its own AVX2 + FMA kernels; an AVX1 math.o would make a mixed, untested trainer
$(TRAIN_TARGET): | avx1-guard
avx1-guard:
	@test "$(AVX1)" != 1 || { echo "Phase 3 (train) has no AVX1 build; build it without AVX1=1" >&2; exit 2; }

train-check: $(TRAIN_TARGET)
	ls -la $(TRAIN_TARGET)
	file $(TRAIN_TARGET)
	readelf -d $(TRAIN_TARGET) || true
	readelf -S $(TRAIN_TARGET)
	wc -l $(P3_DIR)/*.asm $(P3_DIR)/*.inc
