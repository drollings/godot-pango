.PHONY: all help init build assets sfx levels run shots clean test verify smoke profile profile-scenarios replay format export verify-headers repo-check boot-log-test clean-clone-check boundary-report quality-report quality-calibrate quality-verify lint

GODOT ?= godot
PYTHON ?= python3
EXPORT_PRESET ?= Linux
PROJECT_DIR := $(shell dirname $(realpath $(firstword $(MAKEFILE_LIST))))
BUILD_DIR := $(PROJECT_DIR)/build/linux

VERIFY_SUITES := \
	res://tools/verify_grid_and_blocks.gd \
	res://tools/verify_ai_and_progression.gd \
	res://tools/verify_smoke.gd \
	res://tools/verify_determinism.gd \
	res://tools/verify_characterization.gd

# Fast between-milestone gate: build check only (headless boot, compile-checks
# all scripts). No verification suites run here; heavyweight suites
# (determinism bot waves, golden characterization replay, calibration) run
# under `make test` / their own commands, never in `make smoke`.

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
	@echo "smoke      - Build check only: headless boot compile-check (~2s), no suites"
	@echo "test       - Run all headless verification suites (alias: verify; comprehensive)"
	@echo "verify     - Run all 5 deterministic/grid/AI/smoke/characterization suites"
	@echo "profile    - Tick-time probe (tools/profile_ticks.gd, prints us/tick)"
	@echo "replay     - Golden characterization replay (tools/verify_characterization.gd)"
	@echo "profile-scenarios - Deterministic operation-counter profile scenarios"
	@echo "repo-check - Verify project sources/UIDs are tracked and caches ignored"
	@echo "boot-log-test - Control tests for the startup log error checker"
	@echo "quality-report - Print quality/architecture/performance diagnostics"
	@echo "quality-calibrate - Rebuild and verify labeled quality/performance calibration"
	@echo "quality-verify - Verify existing calibration report freshness and schema"
	@echo "lint       - Run exact and calibrated quality/architecture/performance gates"
	@echo "clean-clone-check - Export clean tree to temp dir, init, smoke, lint, and test"
	@echo "verify-headers - Print Godot version (toolchain sanity)"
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

smoke:
	@if [ ! -f $(PROJECT_DIR)/.godot/global_script_class_cache.cfg ]; then $(MAKE) init; fi
	@tmp=$$(mktemp /tmp/pango-smoke.XXXXXX.log); \
		timeout 15 $(GODOT) --headless --path $(PROJECT_DIR) --quit-after 2 >$$tmp 2>&1; \
		status=$$?; \
		cat $$tmp; \
		$(PYTHON) $(PROJECT_DIR)/tools/check_boot_log.py $$tmp; \
		check=$$?; \
		rm -f $$tmp; \
		[ $$status -eq 0 ] && [ $$check -eq 0 ]

repo-check:
	$(PYTHON) $(PROJECT_DIR)/tools/check_repo_files.py

boundary-report:
	$(PYTHON) $(PROJECT_DIR)/tools/check_boundaries.py

quality-report:
	$(PYTHON) $(PROJECT_DIR)/tools/check_quality.py report

quality-calibrate:
	$(PYTHON) $(PROJECT_DIR)/tools/check_quality.py calibrate

quality-verify:
	$(PYTHON) $(PROJECT_DIR)/tools/check_quality.py verify

lint:
	$(PYTHON) $(PROJECT_DIR)/tools/check_quality.py lint

boot-log-test:
	$(PYTHON) $(PROJECT_DIR)/tools/check_boot_log.py --self-test
	$(PYTHON) $(PROJECT_DIR)/tools/boot_log_fixture_test.py

clean-clone-check:
	@tmp=$$(mktemp -d /tmp/pango-clean.XXXXXX); \
		trap 'rm -rf "$$tmp"' EXIT; \
		cd $(PROJECT_DIR); \
		while IFS= read -r -d '' f; do \
			if [ -e "$$f" ]; then mkdir -p "$$tmp/$$(dirname "$$f")"; cp -p "$$f" "$$tmp/$$f"; fi; \
		done < <(git ls-files -z --cached --others --exclude-standard); \
		$(MAKE) -C "$$tmp" init >/dev/null && \
		$(MAKE) -C "$$tmp" smoke && \
		$(MAKE) -C "$$tmp" quality-calibrate && \
		$(MAKE) -C "$$tmp" lint && \
		$(MAKE) -C "$$tmp" test

profile:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/profile_ticks.gd

profile-scenarios:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/profile_scenarios.gd

replay:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/verify_characterization.gd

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
