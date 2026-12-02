# Build entry point for the NASM targets. ASMR runs local checks via tests/run_test.sh.
.DEFAULT_GOAL := all
.DELETE_ON_ERROR:

include mk/toolchain.mk
include mk/config.mk
include mk/nasm.mk

SHARED_DIR := shared
AFLAGS     := -f elf64 -DFAST_Q8=$(FAST_Q8) -DAVX1=$(AVX1) -I$(SHARED_DIR)/
LDFLAGS    := --gc-sections -s -z noexecstack -z noseparate-code

include mk/inference.mk
include mk/baremetal.mk
include mk/trainer.mk
include mk/verify.mk

.PHONY: all help zero-app-os clean
all: inference test-math os train

help:
	@printf '%s\n' \
		'all          Build the Linux inference engine, math test, Qwen3 kernel and trainer' \
		'inference    Build build/asm-llm' \
		'os-qwen35    Build the Qwen3.5 bare-metal kernel' \
		'zero-app-os  Build the Zero-App OS kernel' \
		'verify       Build NASM targets and run tests with synthetic fixtures' \
		'isa-check    Check the AVX1 or SSE2 build for unsupported instructions'

zero-app-os:
	$(MAKE) -C 06-zero-app-os BUILD="$(abspath $(BUILD)/zero-app-os)" NASM="$(NASM)" LD="$(OS_LD)" OBJCOPY="$(OBJCOPY)"

clean:
	rm -rf $(BUILD)
