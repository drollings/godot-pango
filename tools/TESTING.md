# Pango Verification and Calibration Map

The project uses process-isolated headless suites plus independent calibration drivers. `make test` runs every verification suite through `tools/run_verification.py`; each suite is deterministic and restores `user://` and OS config files (tests isolate HOME/XDG paths to a temporary tree).

## Exact outcome suites (TC axis)

- `tools/verify_grid_and_blocks.gd` — core gameplay rules: movement/peck/push/crush/damage/diamonds/bees/block counters, generated layouts, persistence write protection, keybinding/config JSON, graphics persistence, and rule regressions.
- `tools/verify_ai_and_progression.gd` — player movement/buffering, spawn grace, death/respawn/game-over flow, enemy FSM transitions and state synchronization, hatching/reinforcement, anti-softlock escapes, speed pacing, views, and observed-chew subset.
- `tools/verify_smoke.gd` — headless boot/scene composition, main flow smoke, basic UI/flow wiring, and telemetry/port boot checks.
- `tools/verify_state_and_round_flow.gd` — FSM transition/restart/reentrancy invariants, game-flow timing, layout normalization table, failed-round atomicity, mode catalog/overlay context, and round-summary serialization.
- `tools/verify_extension_contracts.gd` — built-in registry validation and isolated extension contracts for SFX, actions, block specs, AI states, and rounds; audio volume/override behavior and settings persistence signals; input/project sync and overlay layout checks.
- `tools/verify_persistence_and_atomicity.gd` — atomic config writes, protected-file preservation, backup recovery, schema decoders, OS path matrix, harness config isolation, and oracle integrity.
- `tools/verify_port_contracts.gd` — typed role-port fakes versus concrete adapters: signal forwarding, override conversion, settings/audio/effects/log parity.

## Golden, determinism, and property suites

- `tools/verify_determinism.gd` — deterministic replay/fuzz invariants, extreme rounds, extra-life progression, resource destruction, and bot clearability checks.
- `tools/verify_characterization.gd` (`make replay`) — protected golden trace/hash manifests, layout goldens, contract/characterization repros, owner behavior, draw-model equivalence, performance counters, quality calibration controls, and extensibility contracts.
- `tools/verify_performance_and_draw.gd` — idle operation-counter controls, BFS/ring-scan reference equivalence, cached navigation/spawn targets, and fixture budget/quota properties.

## Calibration and policy tooling

- `tools/calibrate_heuristics.gd` / `tools/calibrate_gameplay_policy.py` — gameplay behavior policy calibration with controls, selection/held-out splits, and paired sabotage checks.
- `tools/calibrate_input_policies.py` — exact input/layout/config sanitizer policy cases and controls.
- `tools/calibrate_audio_policy.py` — SFX registry/path, name, volume mute-boundary, and RNG equivalence policy cases.
- `tools/calibrate_audio_policy.gd` — audio policy driver used by the Python calibration and detector self-tests.
- `tools/calibrate_quality_policy_v2.py` / `tools/check_quality.py` — generated quality/architecture/metadata policy calibration, control fixtures in `tools/quality_fixtures/`, and static/PC gates.
- `tools/calibrate_performance_candidates.py` / `tools/performance_gate.py` — flat-BFS, cache, AI lookup, and visual-dirty candidate calibration plus performance policy verification.
- `tools/calibrate_fsm_policy.gd` / `.py` — FSM recursion/deferred-transition policy calibration.
- `tools/check_boundaries.py`, `tools/check_script_warnings.py`, `tools/check_docs_consistency.py`, `tools/check_repo_files.py` — exact architecture/warning/docs/repository gates.
- `tools/simulation_oracle.gd`, `tools/arcade_bot.gd`, `tools/bot_seeds.gd`, `tools/gameplay_calibration_cases.gd` — independent oracle/bot and shared calibration fixtures kept for golden and calibration coverage.

## Consolidation equivalence map

- `verify_state_and_round_flow.gd::_test_state_audio_port_uses_injected_services_bridge` -> `_test_state_audio_port_uses_injected_port` (typed `AudioPort` injection remains; removed legacy facade assertion).
- `verify_characterization.gd::_test_owners_and_service_port` -> `_test_owners_and_typed_ports` (typed `TestPorts` domain path/port assertions; legacy wording removed).
- `verify_extension_contracts.gd::_test_unwired_audio_policy_candidate_controls` -> `_test_builtin_registries_validate` (mix-config cache, path validation, aliases, volume constants) and `_test_sfx_registry_extension_loads_and_dispatches_real_stream` (extension path/dispatch).
- `verify_extension_contracts.gd::_test_sfx_instance_catalog_custom_registration_and_legacy_statics` -> `_test_builtin_registries_validate` + `_test_sfx_registry_extension_loads_and_dispatches_real_stream` (duplicate registration/shared-catalog refusal assertions preserved).
- `verify_extension_contracts.gd::_test_sound_manager_loads_custom_catalog_stream_on_real_instance` -> `_test_sfx_registry_extension_loads_and_dispatches_real_stream` (stream presence/variants/silent playback assertions merged into the dispatch test).
- `verify_state_and_round_flow.gd::_test_runtime_layout_invalid_and_legacy_normalization_controls` + `verify_persistence_and_atomicity.gd::_test_layout_rules_preserve_legacy_normalization_controls` + borderless/future cases from `verify_characterization.gd::_test_typed_layout_and_summaries` -> `verify_state_and_round_flow.gd::_test_layout_normalization_table` (adds first-P and diamond-cap cases).
- Removed source-text/dead-symbol/dead-API assertions in `verify_characterization.gd` -> exact static gates in `tools/check_boundaries.py`/`tools/check_quality.py`/`tools/check_docs_consistency.py` and the removal-boundary gate.
- `verify_characterization.gd` typed-layout round coverage remains in `_test_typed_layout_and_summaries`; summary-text and serialization assertions remain there and in `verify_state_and_round_flow.gd`.
