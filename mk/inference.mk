# Phase 1: Linux inference and math kernels.
P1_DIR  := 01-qwen3-inference
TARGET  := $(BUILD)/asm-llm
TEST    := $(BUILD)/test_math
TEST_Q4 := $(BUILD)/test_q4

P1_SHARED_OBJS := \
	$(BUILD)/syscalls.o \
	$(BUILD)/math.o \
	$(BUILD)/matmul.o \
	$(BUILD)/threads.o \
	$(BUILD)/tokenizer.o \
	$(BUILD)/pretok.o \
	$(BUILD)/transformer.o

P1_OBJS := $(P1_SHARED_OBJS) $(BUILD)/main.o

TEST_OBJS := \
	$(BUILD)/syscalls.o \
	$(BUILD)/math.o \
	$(BUILD)/matmul.o \
	$(BUILD)/test_math.o

TEST_Q4_OBJS := \
	$(BUILD)/syscalls.o \
	$(BUILD)/math.o \
	$(BUILD)/matmul.o \
	$(BUILD)/test_q4.o

.PHONY: inference test-math test-q4 check q4-avx-guard

LINUX_CONFIG := $(BUILD)/.linux-config
LINUX_SIGNATURE := $(NASM) $(AFLAGS) | $(LD) $(LDFLAGS)

inference: $(TARGET)

test-math: $(TEST)

$(BUILD):
	mkdir -p $(BUILD)

$(LINUX_CONFIG): $(call config-prerequisite,$(LINUX_CONFIG),$(LINUX_SIGNATURE)) | $(BUILD)
	$(call update-config,$(LINUX_SIGNATURE))

$(BUILD)/%.o: $(SHARED_DIR)/%.asm $(LINUX_CONFIG) | $(BUILD)
	$(call assemble,$(AFLAGS))

$(BUILD)/main.o $(BUILD)/test_math.o $(BUILD)/test_q4.o: $(BUILD)/%.o: $(P1_DIR)/%.asm $(LINUX_CONFIG) | $(BUILD)
	$(call assemble,$(AFLAGS))

$(BUILD)/test_q4.o $(TEST_Q4): | q4-avx-guard

$(TARGET): $(P1_OBJS)
	$(LD) $(LDFLAGS) $(P1_OBJS) -o $@

$(TEST): $(TEST_OBJS)
	$(LD) $(LDFLAGS) $(TEST_OBJS) -o $@

$(TEST_Q4): $(TEST_Q4_OBJS)
	$(LD) $(LDFLAGS) $(TEST_Q4_OBJS) -o $@

-include $(addsuffix .d,$(sort $(P1_OBJS) $(TEST_OBJS) $(TEST_Q4_OBJS)))

q4-avx-guard:
	@test "$(AVX1)" != 1 -a "$(SSE2)" != 1 || { echo "test-q4 has no AVX1/SSE2 build (Q4 kernels need AVX2+FMA+F16C)" >&2; exit 2; }

test-q4: $(TEST_Q4)
	$(PYTHON) scripts/test_q4.py --bin $(TEST_Q4)

check: $(TARGET)
	ls -la $(TARGET)
	file $(TARGET)
	readelf -d $(TARGET) || true
	wc -l $(SHARED_DIR)/*.asm $(SHARED_DIR)/*.inc $(P1_DIR)/*.asm
