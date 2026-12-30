Contributor notes for maintaining and extending Pango (Godot 4.7, GDScript). Architecture and conventions mirror `/opt/src/games/godot-sopwith` adapted to warm 1-wide maze block-pushing arcade play.

## Commands

- `make init` — `godot --headless --path . --import`.
- `make build` — headless boot of main scene for 2 frames.
- `make run` — launch game (`run/main_scene = "res://scenes/main.tscn"`).
- `make test` / `make verify` — runs all 4 headless suites (`verify_grid_and_blocks`, `verify_ai_and_progression`, `verify_smoke`, `verify_determinism`, 666 assertions). Tests back up and restore `user://*.cfg` **and** the OS keybinding JSON file, cleaning up empty test dirs afterwards.
- `make sfx` — regenerates chiptune WAVs via `tools/retro_sfx.py` (pure Python stdlib, no numpy).
- `make levels` — regenerates `data/levels/round_*.tres` via `tools/build_levels.gd` and `MazeBuilder` (runs maze/diamond/reachability assertions before writing).
- Screenshots (non-headless; 8 shots incl. peck + wall wave-shake; closes itself cleanly in ~4s via `quit(0)` with a 20s watchdog; also `make shots`):
  `godot --path . --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x960 --script res://tools/capture_screenshots.gd`

## Critical GDScript / `--script` rules

1. **Never use bare autoload global identifiers** (`GameManager`, `SoundManager`, `SvgManager`, `EffectManager`, `GraphicsSettings`, `DLog`) inside scripts under `scripts/`. Godot's `--script` mode loads autoload nodes under `/root` without registering their names as GDScript globals — use `GameConfig.gm()`, `sound()`, `fx()`, `svg()`, `gfx()` (return `Variant`) instead.
2. **Avoid `:=` on untyped/Variant method returns.** Explicit type annotations (`var want_push: bool = ...`, `var back_dir: Vector2i = ...`) prevent `Cannot infer type` parse errors when `board` is untyped.
3. **Always call `quit(code)` explicitly in `SceneTree` scripts.** Never rely solely on reaching the end of `_run()`/`_process` without guarding script errors, and never remove `_main` to black before quitting. `capture_screenshots.gd` calls `quit(0)` immediately after saving the last PNG (scene still intact on screen), silences `SoundManager` teardown, and enforces a `Time.get_ticks_msec()` watchdog.
4. **Do not call `RenderingServer.force_draw` inside `_process`** — captures stale/blank frames after `remove_child`/`queue_free`. Queue a shot filename and read `root.get_texture().get_image()` at the start of the next `_process` before mutating the scene (normal render already presented it). Also read output screenshots only *after* the capture process has finished.
5. **Isolate screenshot capture from live desktop input:** disable `set_process_input`, `set_process_unhandled_input`, `set_process_shortcut_input`, and `set_process_unhandled_key_input` on `Main` and children so live X11 keystrokes can't rebind keys or trigger menus during staged captures.
6. **Wrapped `Label` widths:** use `UIKit.make_wrapped_label(...)` (sets anchors/offsets **last** so `size.x` stays the wrap width). Avoid raw `var help_text := "..."` multiline literals in regex patches without verifying.

## Determinism & Simulation Contract

- `GridBoard` owns grid state:
  - `_walls` (`PackedByteArray` 0/1) — `WALL` map, outer ring always 1.
  - `blocks` — `Vector2i -> Block` stationary `STATIONARY` blocks only.
  - `sliding_blocks` — fast pecked blocks in `SLIDING` state only.
  - `pushed_blocks` — blocks currently in slow push (`PUSHING` state) owned by `Player.push_block_ref`. Never put `PUSHING` blocks in `blocks` or `sliding_blocks`.
- Mobile `pos: Vector2` is continuous cell-space position (integer = exact tile center). Fixed step `GameConfig.FIXED_DT = 1/120s` via `advance_sim(dt)` or `step_ticks(n)`. `Main` advances only when `GameManager.game_state == &"playing"` and not in hit-stop.
- Seeded RNG only: `board.rng` and `enemy.rng` (never global `randf()`/`randi()` in simulation).
- `AIStateMachine` (`self_driven = false`) ticked only by `Enemy.step_sim(dt)`. Enemy `state` enum stays synced with `fsm.current_key` via `fsm.state_changed`. Enemy `knockback_timer > 0` slides `pos` from `kb_from` to `kb_to` (`cell` updated immediately by `apply_knockback_to`) and skips AI steering while sliding.

## FSM Contract (mirrors Sopwith)

- Add `State` children to FSM **before** `add_child(fsm)` so `_ready` registers them by `name.to_snake_case()`, then call `initialize(start_key)` explicitly.
- Game FSM keys `&"title"`, `&"playing"`, `&"paused"`, `&"level_complete"`, `&"game_over"`; enemy FSM `&"spawning"`, `&"patrol"`, `&"chase"`, `&"stunned"` matching `Enemy.State` ordinals. Enemy `View` enum (`SIDE=0, FRONT=1, BACK=2`) derived from `facing` (side horizontal mirror, front camera-facing, back no-face) — never rotate character bodies by facing angle.

## Core gameplay rules & invariants (tested — do not break without updating tests)

1. **Peck (`action_peck`, Space/Z/X) vs Slow Push (walk into block):**
   - Walking into a normal `BLOCK` NEVER launches it. It starts a continuous slow push (`config.get_push_speed()`, always `< player walking speed`) where block moves from `B` to `B+dir` and player from `P` to `B` in exact lockstep (`push_progress` shared). **Diamond blocks can never be slow-pushed** (`is_slow_pushable_block` = `BLOCK` kind only; `begin_slow_push` also guards) — walking into a diamond only bumps it. Push audio: short faint `RUSTLE` at push start only; silent landing unless the settled block presses against a rock/wall ahead (`block_landed_bump` + quiet `BUMP`).
   - Pecking (`Player` peck action) plays the body lean-forward `peck_anim_timer` animation — head/upper body shifts toward the target over planted feet, beak shape unchanged (never grows the beak) — in SIDE/FRONT/BACK variants in `player.gd`, calls `GridBoard.peck_block_at(target, dir)` (`kick_block_at`/`shove_block_at` kept as aliases). Peck cancels any active slow push first (snapping block to integer cell). A peck sends blocks AND diamonds flying in every diamond mode (`is_peckable_block`). The peck action also starts the game from the title screen, restarts from game over, and starts the next round from the round-clear tally (labels dynamically show the configured key via `UIKit.action_primary_key_name`); Enter/R no longer do any of these.
2. **Peck impact / nowhere-to-go:**
   - `block_impact_mode` defaults to `BlockImpactMode.STOP` on `LevelConfig`, all 10 `.tres` rounds and endless rounds. A pecked block sliding into another stationary block halts in the last free cell — **never crushes the far block**.
   - Pecking a block with nowhere to go (`beyond` is wall/boundary OR another stationary block) crushes/cracks **only that pecked block** (`apply_crack_damage` then `_destroy_block_entity(b, "backed_crush")`). Far block behind it is untouched. Damage is percent-based: integrity = `block_durability × 100%`; a blocked peck deals 100% in round 1, 70% from round 2 (`LevelConfig.get_blocked_peck_damage`). (Backed HIGH_VALUE diamonds shatter for bonus; other backed diamonds bump.)
3. **Wall vibration stun (period):**
   - Kicking the WALL means pecking it directly (`Player._perform_wall_peck` when target `is_wall`) OR pecking a normal block backed against a map `WALL` (`wall_backed := not is_in_bounds(beyond) or is_wall(beyond)`). Both call `GridBoard.trigger_wall_vibration(impact_cell)`.
   - `trigger_wall_vibration` starts the visible wall wave-shake on the KICKED SIDE ONLY (`_wall_shake_time_left/_elapsed/_origin/_side`, ticked in `_step_fixed`, rendered as per-cell pinstripe offsets in `_draw` via `_wall_shake_offset` scoped by `_wall_side_of`/`_cell_on_wall_side` — other edges return `Vector2.ZERO`; stripes must stay cell-local, never a global grid, or the wave won't show) and stuns **every** bee next to THAT section (`is_bee_against_wall_section(e, _wall_shake_side)`): `stun_enemies_around(impact, 99, config.stun_duration, true, false, _wall_shake_side)` — player must be facing the section's wall (direct wall peck target, or wall-backed block in facing direction); no distance limit along the section (`stun_radius_cells` legacy/unused), immunity ignored. Bees next to other sections are NOT stunned. Wall kicks also roll 10% (`WALL_KICK_QUOTA_RISK_CHANCE`) to add 2 to `quota_total`+`pending_spawn_budget`, and always anger the hive (`anger_enemy(..., "wall_kick")`, +1 `bee_madness` per kick; at max madness chasers turn toward the player and always chew through). Block-backed pecks and diamond bumps do NOT vibrate the wall. `stun_enemies_around` default `require_against_wall = false` is used by diamond-alignment board-wide stun. SPAWNING bees can't be stunned (`Enemy.apply_stun` returns false).
4. **Squishing bees:**
   - Pushing a slow block into a bee (`_resolve_slow_push_bees` after `player.step_sim`) ALWAYS shoves it away: first to `anchor + (-e.facing)` (anchor = bee's rounded pos cell), else away from the block (`anchor + push_dir`), if `_is_empty_space_for_bee(dest, b, e)` (no wall/block/slider/pushed block/player/other bee there; `apply_knockback_to`). Only when NO candidate is empty does it **squish** via `e.crush()` + `_eliminate_enemy(e, 1, null)` (SPAWNING bees: shove-only, never squish). Detection must also cover perpendicular mid-step entries: pushes finished this tick are resolved via `_just_finished_pushes`, and `_resolve_overlapping_bees` sweeps bees whose rounded cell contains a stationary block (enemy movement never re-validates a mid-step destination).
   - Player touching a `STUNNED` bee (`_check_stunned_squish` with segment sweep `[_player_prev_pos, player.pos] <= GameConfig.STUNNED_SQUISH_RADIUS`) also squishes via `_eliminate_enemy(e, 1, null)` (same points/VFX/SFX/signals as block squish).
5. **Quota & anti-softlock invariants:**
   - `enemies_remaining() == non_dead_enemies + pending_spawn_budget` and `0 <= enemies_remaining() <= quota_total <= GameConfig.MAX_QUOTA_BEES` (16; wall-kick risk additions clamp to the same cap). Lives cap at `MAX_LIVES_CAP` (8; HUD grid is 2×4). `pending_spawn_budget` decrements ONLY in `start_reinforcement_now()` (never hand-spawn test bees outside budget without adjusting `pending_spawn_budget`).
   - Enemy digging on ice-free block mazes + unconditional relocate failsafe (relocate check before dig so it can't be starved); `min_blocks` regrowth only spawns `Block.Kind.BLOCK` (never diamonds).
6. **Speed pacing:** `GameConfig.round_speed_scale(round_num) = 0.60 + 0.02*(round_num - 1)`. All gameplay speeds read `config.get_player_speed()`, `get_push_speed()`, `get_enemy_speed()`, `get_slide_speed()` — never raw `player_speed` etc.
7. **Angry bees:** `Enemy.angry` (angry face: hot-orange flush, brows/frown, burnt-orange back stripes). Sources (only these): squish rolls 20% in `_eliminate_enemy` (random eligible remaining bee via seeded `board.rng`, `_anger_random_bee`); no BFS path to the player for `ANGER_NO_PATH_DELAY` (2s) (`Enemy._update_anger` → `GridBoard.anger_enemy`); or a flat 1% per-bee roll per whole second of non-paused level time (`TIME_ANGER_CHANCE_PER_SECOND`, in `_step_fixed` keyed on `round_time`). Angry bees seeking a path out chew the BLOCK straight in front for 30% damage every 0.8s instead of digging (front-chew in `_advance_movement`; no sideways/backward bonking — trapped bees with no block ahead fall through to digging); angry CHASE bees chew a front blocking block toward the player (front block must improve BFS progress; at `BEE_MAX_MADNESS` they first turn to face the player when a block lies that way, then always chew through); anger is shared hive-wide (`anger_enemy` sets every live bee angry) and destroying blocks does NOT calm them (only respawn resets/level load clear it).

## Layout / Maze / Diamond placement invariants

- MazeBuilder keeps ALL `(even, even)` cells solid `BLOCK` -> no 2×2 open floor square can ever exist -> all walkways strictly 1 tile wide.
- All `D` (`DIAMOND_BLOCK`) cells are placed on clean crossroads where **all 4 orthogonal neighbors are open `EMPTY` floor** (`_open_floor_sides == 4`) — never adjacent to `WALL` or touching any block/diamond. Never pre-align 3 `D` initially. **Never more than 3 diamonds per level** (`GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL`): clamp in `MazeBuilder.generate_layout`, exactly 3 in endless/`build_levels` specs, extra `D` cells parse as floor in `LevelConfig.parse_layout`, and `_spawn_block_node`/`count_diamond_blocks` refuse a 4th spawn. Alignment bonus pays only once per level (`_diamond_bonus_awarded`). Diamond spacing grows with round (`MazeBuilder.diamond_spacing_for_round`: 2 + (round−1)/2, cap 8) in handcrafted + endless generation, with retry-and-relax placement if greedy placement fails.
- Add handcrafted `.tres` by appending path to `LevelCatalog.LEVEL_PATHS` only (handcrafted count is `LEVEL_PATHS.size()` automatically). Waves beyond use `MazeBuilder`-based `generate_endless_config`.
- Character SVGs (`pango_icon.svg`, `bee_icon.svg`) import at `svg/scale=4.0` with mipmaps on (256px raster from the 64px viewBox) so title/UI icons render at full resolution — don't reset their `.import` scale to 1.0 (asserted in `verify_grid_and_blocks`).

## Keybinding persistence

- Saved as JSON to `GameManager.get_keybindings_config_path()`:
  - Linux: `~/.config/godot-pango/config.json` (or `$XDG_CONFIG_HOME/godot-pango/config.json`)
  - macOS: `~/Library/Application Support/godot-pango/config.json`
  - Windows: `%APPDATA%/godot-pango/config.json`
  - Android: `<OS.get_data_dir()>/godot-pango/config.json`
- Format: `{"app": "pango", "version": 1, "keybindings": {action_name: [{"physical_keycode": int, "keycode": int}, ...]}}` (sorted keys). Rebind via `GameManager.rebind_action_key` preserves joypad events. The same file's `"settings"` section holds high_score/volumes/stun rule (`save_game`/`load_game`); both writers merge into one payload via `_read_config_payload`/`_write_config_payload`, and legacy `user://save.cfg` settings migrate on first load when JSON lacks settings. Title `KEY LAYOUTS` assignment persists immediately (`_assign_key` calls `save_keybindings`) — never gate persistence on leaving the menu. The peck action is `action_peck`; legacy saves keyed `action_kick` (JSON and `user://keybindings.cfg`) migrate onto `action_peck` in `_load_keybindings`. Tests must use in-memory `InputMap` resets between save and load (never call `reset_keybindings_to_default()` before `_load_keybindings()` in a round-trip test — it overwrites the JSON file!).
