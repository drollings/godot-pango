.PHONY: all help init build assets sfx levels run shots clean test verify format export verify-headers

GODOT ?= godot
PYTHON ?= python3
EXPORT_PRESET ?= Linux
PROJECT_DIR := $(shell dirname $(realpath $(firstword $(MAKEFILE_LIST))))
BUILD_DIR := $(PROJECT_DIR)/build/linux

VERIFY_SUITES := \
	res://tools/verify_grid_and_blocks.gd \
	res://tools/verify_ai_and_progression.gd \
	res://tools/verify_smoke.gd \
	res://tools/verify_determinism.gd

all: help

help:
	@echo "Pango (Godot 4) - Build & Verification Targets"
	@echo "=============================================="
	@echo "init       - Import assets & build .godot cache and global class list"
	@echo "build      - Boot main scene headless for 2 frames to compile-check all scripts"
	@echo "assets     - Regenerate procedural chiptune WAVs + block/diamond SVG import cache"
	@echo "sfx        - Regenerate chiptune SFX & music WAVs (pure Python stdlib)"
	@echo "levels     - Regenerate data/levels/*.tres from tools/build_levels.gd"
	@echo "run        - Launch the game"
	@echo "shots      - Capture showcase PNGs to /tmp/opencode/pango_shots (clean quit(0), ~3s)"
	@echo "test       - Run all headless verification suites (alias: verify)"
	@echo "verify     - Run all 4 deterministic/grid/AI/smoke verification suites"
	@echo "clean      - Remove .godot cache folder"
	@echo "export     - Export Linux release build to build/linux/pango.x86_64"
	@echo ""
	@echo "Environment Variables:"
	@echo "  GODOT   - Path to Godot 4 binary (default: godot)"
	@echo "  PYTHON  - Path to Python 3 binary (default: python3)"

init:
	$(GODOT) --headless --path $(PROJECT_DIR) --import

build: init
	timeout 15 $(GODOT) --headless --path $(PROJECT_DIR) --quit-after 2

assets: sfx
	$(GODOT) --headless --path $(PROJECT_DIR) --import

sfx:
	$(PYTHON) $(PROJECT_DIR)/tools/retro_sfx.py all --project $(PROJECT_DIR)

levels:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/build_levels.gd

run:
	$(GODOT) $(PROJECT_DIR)

shots:
	timeout -k 5 30 $(GODOT) --path $(PROJECT_DIR) --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x960 --script res://tools/capture_screenshots.gd

clean:
	rm -rf $(PROJECT_DIR)/.godot

test: verify

verify:
	@set -e; for suite in $(VERIFY_SUITES); do \
		echo ">>> Running $$suite"; \
		$(GODOT) --headless --path $(PROJECT_DIR) --script $$suite; \
	done

format:
	@if command -v gdformat >/dev/null 2>&1; then \
		find $(PROJECT_DIR)/scripts $(PROJECT_DIR)/tools -name "*.gd" -exec gdformat {} +; \
	else \
		echo "gdformat not found; install gdtoolkit to enable formatting."; \
	fi

verify-headers:
	@$(GODOT) --version | head -1

export: verify-headers
	mkdir -p $(BUILD_DIR)
	$(GODOT) --headless --path $(PROJECT_DIR) --export-release "$(EXPORT_PRESET)" $(BUILD_DIR)/pango.x86_64
