.PHONY: check-all export-check pretok-check verify

verify: all os-qwen35 zero-app-os test-q4 pretok-check
	$(PYTHON) scripts/test_math.py "$(TEST)"
	$(PYTHON) scripts/test_model_check.py "$(TARGET)"
	$(PYTHON) scripts/test_train_vocab.py "$(TRAIN_TARGET)"
	$(PYTHON) scripts/test_train_checkpoint.py "$(TRAIN_TARGET)"
	$(PYTHON) scripts/test_train_dump_path.py "$(TRAIN_TARGET)"
	$(PYTHON) scripts/test_train_windows.py "$(TRAIN_TARGET)"

check-all: check os-check train-check

# Exporter on fabricated checkpoints (no real weights): single file vs shards,
# tied lm_head.weight, untied lm_head (offset 112), engine loads the result.
export-check: $(TARGET)
	$(PYTHON) scripts/test_export.py --work $(BUILD)/export-test --engine $(TARGET)

# --pretok against the reference tokenizer (Hugging Face `tokenizers`; skipped
# without it) and the default against plain BPE, on a fabricated model.
pretok-check: $(TARGET)
	$(PYTHON) scripts/test_pretok.py $(TARGET)
