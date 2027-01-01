.PHONY: all help init build assets sfx levels run shots clean test verify smoke profile profile-scenarios replay format format-check gd-lint quality-self-test export verify-headers repo-check boot-log-test clean-clone-check boundary-report quality-report quality-calibrate quality-verify lint perf-verify release release-deps

GODOT ?= godot
PYTHON ?= python3
EXPORT_PRESET ?= Linux
PROJECT_DIR := $(shell dirname $(realpath $(firstword $(MAKEFILE_LIST))))
BUILD_DIR := $(PROJECT_DIR)/build/linux

# Fast iteration gate: build check only (headless boot, compile-checks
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
	@echo "verify     - Run all suites listed by tools/run_verification.py (process-isolated)"
	@echo "profile    - Tick-time probe (tools/profile_ticks.gd, prints us/tick)"
	@echo "replay     - Golden characterization replay (tools/verify_characterization.gd)"
	@echo "profile-scenarios - Deterministic operation-counter profile scenarios"
	@echo "repo-check - Verify project sources/UIDs are tracked and caches ignored"
	@echo "boot-log-test - Control tests for the startup log error checker"
	@echo "quality-report - Print quality/architecture/performance diagnostics"
	@echo "quality-calibrate - Rebuild and verify labeled quality/performance calibration"
	@echo "quality-verify - Verify existing calibration report freshness and schema"
	@echo "lint       - Run exact and calibrated quality/architecture/performance/style gates"
	@echo "format-check - Verify gdformat formatting (gdtoolkit)"
	@echo "gd-lint    - Run gdlint style checks (gdtoolkit, .gdlintrc)"
	@echo "quality-self-test - Fault-injection self-test for quality gates"
	@echo "clean-clone-check - Export clean tree to temp dir, init, smoke, lint, and test"
	@echo "release    - Run full release validation cycle in order (clean-clone, format, style, lint, perf, tests)"
	@echo "release-deps - Verify external tools required by make release"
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
	$(PYTHON) $(PROJECT_DIR)/tools/calibrate_gameplay_policy.py verify

lint:
	$(PYTHON) $(PROJECT_DIR)/tools/check_quality.py lint
	$(PYTHON) $(PROJECT_DIR)/tools/performance_gate.py verify-calibration
	$(PYTHON) $(PROJECT_DIR)/tools/calibrate_gameplay_policy.py verify
	$(PYTHON) $(PROJECT_DIR)/tools/check_script_warnings.py check
	$(PYTHON) $(PROJECT_DIR)/tools/quality_gate_self_test.py
	$(PYTHON) $(PROJECT_DIR)/tools/check_repo_files.py --strict

post-test-clean-check:
	git diff --exit-code -- scripts tools scenes data project.godot
	@test -z "$$(git status --porcelain --untracked-files=all -- scripts tools | grep '^??' || true)"

perf-verify:
	$(PYTHON) $(PROJECT_DIR)/tools/performance_gate.py gate

boot-log-test:
	$(PYTHON) $(PROJECT_DIR)/tools/check_boot_log.py --self-test
	$(PYTHON) $(PROJECT_DIR)/tools/boot_log_fixture_test.py

clean-clone-check:
	@tmp=$$(mktemp -d /tmp/pango-clean.XXXXXX); \
		trap 'rm -rf "$$tmp"' EXIT; \
		$(PYTHON) $(PROJECT_DIR)/tools/make_clean_tree_snapshot.py --root $(PROJECT_DIR) --extract "$$tmp" && \
		$(MAKE) -C "$$tmp" init >/dev/null && \
		test -z "$$(git -C "$$tmp" status --porcelain)" && \
		$(MAKE) -C "$$tmp" smoke && \
		$(PYTHON) "$$tmp/tools/check_quality.py" verify && \
		$(PYTHON) "$$tmp/tools/calibrate_gameplay_policy.py" verify && \
		$(MAKE) -C "$$tmp" lint && \
		$(PYTHON) "$$tmp/tools/check_repo_files.py" --strict && \
		$(MAKE) -C "$$tmp" test

profile:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/profile_ticks.gd

profile-scenarios:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/profile_scenarios.gd

replay:
	$(GODOT) --headless --path $(PROJECT_DIR) --script res://tools/verify_characterization.gd

test: verify

verify:
	$(PYTHON) $(PROJECT_DIR)/tools/run_verification.py --root $(PROJECT_DIR)

format:
	@if command -v gdformat >/dev/null 2>&1; then \
		find $(PROJECT_DIR)/scripts $(PROJECT_DIR)/tools -name "*.gd" -exec gdformat --line-length 1000 {} +; \
	else \
		echo "gdformat not found; install gdtoolkit (see requirements-dev.txt) and re-run."; \
		exit 1; \
	fi

format-check:
	@if command -v gdformat >/dev/null 2>&1; then \
		gdformat --check --line-length 1000 $(PROJECT_DIR)/scripts $(PROJECT_DIR)/tools; \
	else \
		echo "gdformat not found; install gdtoolkit (see requirements-dev.txt) and re-run."; \
		exit 1; \
	fi

gd-lint:
	@if command -v gdlint >/dev/null 2>&1; then \
		gdlint $(PROJECT_DIR)/scripts $(PROJECT_DIR)/tools; \
	else \
		echo "gdlint not found; install gdtoolkit (see requirements-dev.txt) and re-run."; \
		exit 1; \
	fi

release-deps:
	@for tool in $(GODOT) $(PYTHON) git gdformat gdlint; do \
		if ! command -v "$$tool" >/dev/null 2>&1; then \
			echo "release: missing required tool '$$tool' (install gdtoolkit via requirements-dev.txt for gdformat/gdlint)" >&2; \
			exit 1; \
		fi; \
	done

release: release-deps
	$(MAKE) --no-print-directory clean-clone-check
	$(MAKE) --no-print-directory format-check
	$(MAKE) --no-print-directory gd-lint
	$(MAKE) --no-print-directory lint
	$(MAKE) --no-print-directory perf-verify
	$(MAKE) --no-print-directory test

quality-self-test:
	$(PYTHON) $(PROJECT_DIR)/tools/quality_gate_self_test.py

verify-headers:
	@$(GODOT) --version | head -1

export: verify-headers
	mkdir -p $(BUILD_DIR)
	$(GODOT) --headless --path $(PROJECT_DIR) --export-release "$(EXPORT_PRESET)" $(BUILD_DIR)/pango.x86_64
