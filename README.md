# Pango — Godot 4 Block-Maze Arcade Remake

A fun remake of Sheng-Chung Liu's **Pango** - itself a clone of Sega's 1982 maze/block arcade classic *Pengo* - built in **Godot 4 (GDScript)**.

---

## Quick Start

```bash
make init      # import assets and build global class cache (godot --headless --path . --import)
make build     # headless boot of main scene for 2 frames (compile verification)
make run       # play the game (godot --path .)
make smoke     # build check only (headless boot compile-check, no suites)
make test      # run all headless verification suites listed by tools/run_verification.py
make profile   # measure sim tick time (tools/profile_ticks.gd)
make profile-scenarios # deterministic operation-counter profile scenarios
make replay    # replay golden characterization trace (tools/verify_characterization.gd)
make quality-report     # print quality/architecture/performance diagnostics
make quality-calibrate  # rebuild/validate labeled quality + performance calibration
make lint      # exact + calibrated quality/architecture/performance gates
make repo-check      # verify project sources/UID sidecars are tracked
make boot-log-test   # control tests for startup script/parse error detection
make clean-clone-check # clean temp tree: init, smoke, verify, lint, strict, test
make release   # full ordered release cycle (clean-clone, format-check, gd-lint, lint, perf-verify, test)
make perf-verify # calibrated performance policy gate
make format-check # verify gdformat formatting (see requirements-dev.txt)
make gd-lint     # gdlint style checks (.gdlintrc)
make sfx       # regenerate all chiptune WAVs (pure Python 3 stdlib: pulse, triangle, LFSR noise)
make levels    # regenerate data/levels/round_01..14.tres via MazeBuilder with layout checks
make shots     # capture 8 showcase PNGs (kick, wall wave-shake, views, tally...) to /tmp/opencode/pango_shots
```

Or just run `godot` from the path you've unpacked this to.

---

## Controls & Core Moves

| Input | Action |
|-------|--------|
| **Arrows / WASD** / **Gamepad D-pad or Left Stick** | Move Pango along grid lanes (input buffering + cornering) |
| **Walk into a block** | **Slow push:** pushes a normal BLOCK slowly ahead of Pango (Pango follows 1 tile behind at push speed). Walking into a block NEVER launches it. **Diamond blocks can never be slow-pushed** — walking into one only bumps it. |
| **Space / Z / X** / **Gamepad A or X** (`action_kick`) | **Kick block:** Pango jabs its beak (kick animation) and kicks an adjacent block or diamond **flying** down its lane.
| **P / Esc** / **Gamepad Start** (`pause`) | Pause / resume |
| **R** (`restart`) | Instant restart of run |
| **F9** | Debug HUD (enemy FSM state labels, BFS version/recompute count, last tick time, accumulator remainder, JSON event logging) |
| **F11** | Toggle fullscreen |
| **Title screen:** kick key / `S` start (labels show the configured kick key, `Space` by default; `Enter` no longer starts), `1` configure, `2` key layouts, `3` window mode, `Esc` quit. **Game Over:** kick plays again (replaces `R`/`Enter`); **Round Clear:** kick starts the next round | |

### Kick vs. Push vs. Crush Rules
- **Kick sends blocks flying:** a kicked block with open corridor space slides at `slide_speed` along the row/column until it hits a wall/boundary or another block, crushing every bee it overlaps along the way (`combo_score_table` escalates per kill in the same kick: `400, 800, 1600, ...` by default, with brief hit-stop and rising SFX pitch on multi-kicks).
- **Kicking a block that has nowhere to go crushes it:** if `target + dir` is immediately blocked by a `WALL`, map edge, or another block, the kicked block itself is crushed/cracked (normalized 0.0-1.0 damage: round-1 kick deals 0.70, -0.02 per round; `block_durability` 2 needs cumulative raw damage >= 2.0). The obstacle behind it is untouched.
- **Squishing stunned bees:** Pango walking over (touching) a `STUNNED` bee **squishes** it.
- **Angry bees:** bees can become **angry** (hot-orange flush, angry brows/frown; burnt-orange back stripes) — when a bee feels trapped, or another bee is squished**, or as the round progresses. An angry bee seeking a path out **chews the block in front of it** (0.25 damage per chew bite in round 1, +0.05 per round, capped at 1.0; player blocked-kick damage floors at 0.20) until it breaks; chasers only chew through a block when doing so is a much more direct route to the player than any open path (saves at least 4 BFS cells), turning to face the player under the same test. Angry bees never dig or chew sideways/backward blocks — only the block directly ahead, repeatedly, until it breaks.

### Diamond Blocks (`LevelConfig.diamond_behavior`) — Never Spawn Against Walls
Every `DIAMOND_BLOCK` spawns with **all 4 orthogonal neighbors on open floor** (never adjacent to a `WALL` or touching another block), and **there are never more than 3 diamond blocks in a level** (`GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL`, enforced in `MazeBuilder`, endless generation, layout parsing — extra `D` cells parse as floor — and at spawn time). Diamonds **may not be pushed**: walking into one only bumps it; they can only be **kicked and sent flying**. On higher rounds the three diamonds spawn progressively **further apart** (minimum Manhattan spacing grows from 2 cells on round 1 to 8 by round 13+, still never against a wall; `MazeBuilder.diamond_spacing_for_round`). Diamond blocks are also only ever regrown as normal `BLOCK`s.

---

## Architecture & Quality Gates

- **Owners:** `GameTuning` (constants/formulas), `GamePalette` (colors), `GameDrawing` (shape/SVG/font primitives; `SvgManager` is the sole texture cache), and one typed service boundary: six narrow role ports (`RunStatePort`, `SettingsPort`, `AudioPort`, `EffectsPort`, `GraphicsPort`, `LogPort`) assembled by `AppPorts`/`BoardServicePorts` over concrete autoload adapters in `scripts/ports/`. `MatchState` + `BoardCommon` are the dependency root with `GridNavigation`/`GridRules`/`GridSpawning`/`GridPresentation`/`GridEntityFactory`/`BoardEventBus`/`BlockSystem`/`CombatSystem`/`RoundDirector` behind the `GridBoard` Node2D facade. Entities use `GridMover`/`ObliqueView` and draw through `PlayerDrawModel`/`EnemyDrawModel` + `PlayerRenderer`/`EnemyRenderer`. Registries and owners: `AIStates` (enemy state identity/scripts), `SfxCatalog` (SFX rows/mix cache/path validation/aliases) + `SoundManager`, `BlockCatalog`/`BlockSpec` (block-kind capabilities), `GameModeCatalog`/`GameOverlay`/`OverlayContext`/`OverlayMenu`, `ActionCatalog` (input action definitions), `SettingsController` (settings mutations), and `GameConfigPersistence` + `ConfigPayloadSchema` (single JSON read/write/merge and schema decode owner).
- **Data boundary:** dictionaries are kept for setup/control data and external boundaries only — persisted JSON payloads (`ConfigPayloadSchema`/`GameConfigPersistence`), static catalog tables (`ActionCatalog`, `SfxCatalog`, `BlockCatalog`, `AIStates`, `GameModeCatalog`), menu definitions, and serialized telemetry/summary payloads (`RoundSummary.to_dictionary()`). Per-tick/per-event simulation and audio hot paths use typed values and caches (`SpawnTarget`, `SfxMixConfig`, flat `DistanceField` arrays, cached block capability flags, coalesced draw-model snapshots) instead of allocating lookup dictionaries.
- **Performance/render flow:** `MatchState` maintains O(1) block/diamond counters, operation counters, active visual blocks, and overlap tracking. `GridBoard.mark_visual_dirty()` batches redraws per render frame through `BoardVisualQueue`; only animated blocks tick; draw models own field snapshot/diff logic; HUD readouts are signal-driven via `readout_changed`/GameManager signals; timing samples are gated by `profile_enabled` (debug HUD or `profile_ticks.gd`).
- **Validation commands:** `make smoke` (headless boot + boot-log error scan), `make test`/`make verify` (all suites listed by `tools/run_verification.py`; see `tools/TESTING.md` for the suite and calibration map), `make replay` (golden characterization), `make profile`/`make profile-scenarios`, `make quality-report` (diagnostics), `make quality-calibrate` (regenerate `tools/golden/quality_gate_calibration.json` after changing check rules/thresholds/fixtures), `make quality-verify` (quality + gameplay calibration verification), `make quality-self-test` (fault-injection checks for gates and fixtures), `make lint` (exact TC gates including the removed-legacy-symbol production boundary scan + live-calibrated v2 PC gates + strict production warning gate + repo/UID strict check), `make perf-verify`, `make format-check`, `make gd-lint`, `make boot-log-test`, `make repo-check`, and `make clean-clone-check` (init/smoke/verify/lint/strict/test in a temp copy). Exact outcome (TC) gates always block; producer-confidence (PC) gates block only under the active calibrated policy and never waive TC failures (wall-clock profiling stays advisory due to host-load variance).

## Settings & Keystroke Configuration Storage (OS-Appropriate JSON)

Game settings (high score, volumes, stun rule), graphics settings (window mode/resolution), and keyboard bindings share one plain-**JSON** file at an OS-appropriate per-app config location:

- **Linux / Unix:** `~/.config/godot-pango/config.json` (honors `XDG_CONFIG_HOME` if set: `$XDG_CONFIG_HOME/godot-pango/config.json`)
- **macOS:** `~/Library/Application Support/godot-pango/config.json`
- **Windows:** `%APPDATA%\godot-pango\config.json`
- **Android:** `<OS.get_data_dir()>/godot-pango/config.json` (app-private data dir)

Schema version stays `1`. Existing sections are `settings` and `keybindings`; optional `graphics` holds `window_mode`, `resolution_x`, and `resolution_y`. All writers merge through `GameConfigPersistence.update_payload()` and preserve unknown fields. Corrupt or future-version (`version > 1`) files are treated as read-only/protected: defaults may be used in memory, but the file is never overwritten until the process restarts. Legacy `user://save.cfg`, `user://keybindings.cfg`, and `user://graphics.cfg` files are migrated read-only when needed and never rewritten or deleted.

### Behavior decisions
- **Volume stepping:** Title and Pause share `GameTuning.next_volume_step` (`0.0, 0.2, 0.4, 0.6, 0.8, 1.0`, then wrap to `0.0`) for both SFX and music. Fresh defaults are SFX 0.8 / music 0.4 (fade 0.25s); a legacy `.cfg` missing its music value falls back to 0.35. Volume 0 is a true mute on the bus.
- **Click SFX:** every UI button activation — mouse, touch, or equivalent keyboard shortcut — plays exactly one `UI_SELECT` sound.
- **Config protection:** future-version/corrupt config JSON and future `LevelConfig` schemas are refused/protected without overwriting or mutating data.
- **Graphics migration:** new writes use the unified JSON `graphics` section; `user://graphics.cfg` is read only for first-time migration when the JSON section is absent.

---

## How to Add New Rounds

1. Create `data/levels/my_round.tres` with script `res://scripts/resources/level_config.gd` (or via Godot's resource editor).
2. Set `layout` (PackedStringArray ASCII rows — full 15×17 with `#` border or borderless interior which auto-wraps) or `layout_text` multi-line. Legend: `#` WALL, `.` EMPTY, `X` (or `B`) BLOCK, `H` hatch BLOCK, `D` DIAMOND_BLOCK, `P` player start, `E` initial bee spawn floor. Keep all walkways 1 tile wide and keep `D` cells with open floor on all 4 sides so they pass the round validation rules.
3. Tune exported properties grouped in the Inspector (`Enemy Quota & Hatching`, `Speeds`, `Block & Impact Rules`, `Vibration Stun`, `Diamond Block Rules`, etc.).
4. Add `"res://data/levels/my_round.tres"` to `LEVEL_PATHS` in `scripts/resources/level_catalog.gd`. Handcrafted count is `LEVEL_PATHS.size()` automatically; waves past that use `LevelCatalog.generate_endless_config` (which also builds 1-wide `MazeBuilder` mazes).
5. Or generate `.tres` files from specs in `tools/build_levels.gd` with `make levels` (validates 1-wide walkways, `E`/`H` reachability, and diamond clearances before saving).

---

**Export Linux release** (requires Godot export templates; the export excludes `tools/*`, and CI boots the exported binary as a smoke check):
```bash
make export    # build/linux/pango.x86_64 via export_presets.cfg preset "Linux"
```
