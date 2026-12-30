# Pango — Godot 4 Block-Maze Arcade Remake

A warm, crisp remake of **Pango** — the early-80s home-computer clone of Sega's 1982 maze/block arcade classic *Pengo* — built in **Godot 4 (GDScript)** on the architecture, naming and scene conventions of the reference **Godot Sopwith** project (found at `/opt/src/games/godot-sopwith` in this environment).

Reviewing `./Pango.jpg` directly drives the look and feel: coral-red blocks with pale-yellow `+` crosses and cream bottom highlight bars, coral-framed diamond blocks with big pale-yellow diamonds, mint-green pinstripe borders, a green Pango hero, warm cream-yellow bees, black floor, and warm yellow arcade HUD bars — with mazes built from runs of blocks separated by **one-space-wide walkways**.

---

## Quick Start

Tested with **Godot 4.7.2** (GL Compatibility renderer; `config/features` tagged `"4.7"`).

```bash
make init      # import assets and build global class cache (godot --headless --path . --import)
make run       # play the game (godot --path .)
make test      # run all 4 headless verification suites
```

Open `project.godot` in Godot and press **F5** to play in the editor. Main scene is `res://scenes/main.tscn` (root `res://main.tscn` wrapper also included).

---

## Controls & Core Moves

| Input | Action |
|-------|--------|
| **Arrows / WASD** / **Gamepad D-pad or Left Stick** | Move Pango along grid lanes (input buffering + cornering) |
| **Walk into a block** | **Slow push:** pushes a normal BLOCK slowly ahead of Pango (Pango follows 1 tile behind at push speed). Walking into a block NEVER launches it. **Diamond blocks can never be slow-pushed** — walking into one only bumps it. |
| **Space / Z / X** / **Gamepad A or X** (`action_peck`) | **Peck block:** Pango jabs its beak (peck animation) and pecks an adjacent block or diamond **flying** down its lane. Pecking the WALL itself (or a block backed against it) kicks the wall: see Wall Vibration below. |
| **P / Esc** / **Gamepad Start** (`pause`) | Pause / resume |
| **R** (`restart`) | Instant restart of run |
| **F9** | Debug HUD (enemy FSM state labels + JSON event logging) |
| **F11** | Toggle fullscreen |
| **Title screen:** peck key / `S` start (labels show the configured peck key, `Space` by default; `Enter` no longer starts), `1` configure, `2` key layouts, `3` window mode, `Esc` quit. **Game Over:** peck plays again (replaces `R`/`Enter`); **Round Clear:** peck starts the next round | |

### Peck vs. Push vs. Crush Rules
- **Peck sends blocks flying:** a pecked block with open corridor space slides at `slide_speed` along the row/column until it hits a wall/boundary or another block, crushing every bee it overlaps along the way (`combo_score_table` escalates per kill in the same peck: `400, 800, 1600, ...` by default, with brief hit-stop and rising SFX pitch on multi-pecks).
- **Pecking into another block never crushes the far block:** `block_impact_mode` defaults to `STOP` on `LevelConfig` and on **every shipped round** — a pecked block sliding into another stationary block **halts in the cell before it**, leaving the far block intact. (Optional non-default tuning overrides `SHATTER_HIT_AND_STOP` and `BOTH_SHATTER` exist on `LevelConfig` for experimentation only; no shipped round uses them.)
- **Pecking a block that has nowhere to go crushes it:** if `target + dir` is immediately blocked by a `WALL`, map edge, or another block, the pecked block itself is crushed/cracked (`block_durability` 1 = shatters immediately; 2 = first peck cracks it, second crushes). The obstacle behind it is untouched.
- **Slow push into a bee (always shoved away):** pushing a block slowly into a bee **always shoves the bee away** — first **backwards relative to the bee's own facing** (`-bee.facing`, sliding smoothly one cell into open floor), and if that cell is occupied, **away from the block** along the push direction. Only when there is **no empty space** in either direction (wall, block, another bee, map edge) is the bee **squished**. This also catches bees entering the block's cell **perpendicularly** mid-step — including blocks whose push just finished this tick, and bees found inside a settled block — so they are displaced/crushed instead of flying through the block — awarded the same crush points, VFX and SFX as a block squish. (Telegraphing bees are shoved when possible but cannot be squished until hatched.)
- **Walking over stunned bees:** Pango walking over (touching) a `STUNNED` bee **squishes** it, using the exact same crush score/VFX/SFX path as a block squish (`get_combo_points(1)`).
- **Wall vibration stun (facing + section-scoped):** the player must be **facing the wall section** to kick it — pecking the wall directly, or pecking a normal block backed against that wall while facing it. The wall is four sections (top/bottom/left/right): **only the kicked section visibly shakes** in a wave rippling outward from the impact point (the other three edges stay still; `trigger_wall_vibration`, `WALL_SHAKE_DURATION`, per-cell pinstripe offsets in `GridBoard._draw`), and **only bees next to that section are stunned — period**: no distance limit along the section and no post-stun immunity grace. Bees next to other sections (or no wall) are unaffected, and telegraphing bees cannot be stunned. Kicking the wall is also **risky**: a **10% chance** it adds **2 bees to the quota** (more reinforcements coming), and it always **makes the bees mad** (+1 hive madness per wall kick, shared) — the madder the hive, the more likely angry chasers are to bonk through blocks toward the player. Pecking a block backed by another block (not a map wall) crushes the kicked block with **no** wall vibration.
- **Block breakage %:** block integrity is `block_durability × 100%`. A peck that finds a block blocked from flying deals **100% breakage in round 1** (one kick breaks it) and **70% per kick from round 2 on** (first kick cracks it to 30% HP, second breaks it). Angry-bee bonks deal 30% (below).
- **Angry bees:** bees can become **angry** (hot-orange flush, angry brows/frown; burnt-orange back stripes) — when a bee **cannot find a path to the player** for 2s (sealed off by blocks/walls), or on a **20% chance when another bee is squished**, or a flat **1% chance per second** of non-paused level time (rolled per bee, seeded). An angry bee **bonks** adjacent blocks for **30% damage** instead of digging when trapped, and an angry bee **chasing** the player may bonk through a blocking block toward them. Anger is **shared hive-wide** (angering one bee angers them all) and **destroying blocks does not calm the bees** — it only clears on respawn/level restart.
- **Push sounds:** starting a slow push plays only a **short, faint rustle/grind** (`RUSTLE`); landing is silent unless the settled block **presses against another rock/wall ahead**, which adds a little rock-on-rock bump (`BUMP`).

### Diamond Blocks (`LevelConfig.diamond_behavior`) — Never Spawn Against Walls
Every `DIAMOND_BLOCK` spawns with **all 4 orthogonal neighbors on open floor** (never adjacent to a `WALL` or touching another block), and **there are never more than 3 diamond blocks in a level** (`GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL`, enforced in `MazeBuilder`, endless generation, layout parsing — extra `D` cells parse as floor — and at spawn time). Diamonds **may not be pushed**: walking into one only bumps it; they can only be **pecked and sent flying**. On higher rounds the three diamonds spawn progressively **further apart** (minimum Manhattan spacing grows from 2 cells on round 1 to 8 by round 13+, still never against a wall; `MazeBuilder.diamond_spacing_for_round`). Diamond blocks are also only ever regrown as normal `BLOCK`s.

| Mode | Rule (summarized live on HUD right card via `get_diamond_rule_summary()`) | Rounds |
|------|----------|--------|
| `SLIDE_AND_ALIGN_BONUS` (**default**) | Diamonds are **indestructible and never slow-pushable**; a peck sends them flying like blocks (stop cleanly on walls/blocks). When a diamond finishes sliding into a contiguous row/column run of `diamond_align_count` (3) — i.e. all 3 diamonds aligned — awards `diamond_align_points` (5000+) per qualifying line and stuns **all** active enemies. **Pays out only once per level.** | Rounds 1–6, 9–10, endless |
| `INDESTRUCTIBLE_ANCHORED` | Legacy mode: indestructible, no align bonus. Still **never slow-pushable**, and a peck sends it flying in an open lane; a backed peck produces a metallic clink and recoil (no wall vibration). | Round 7 (*Anchor Pillars*) |
| `HIGH_VALUE_SHATTER` | Bonus blocks (never slow-pushable) that fly when pecked into an open lane and shatter for `diamond_shatter_points` bonus points when pecked with nowhere to go. | Round 8 (*Shatter Fever*) |

### Hatching, Maze Walkways & Anti-Softlock
- **Maze construction (`MazeBuilder`):** corridor lattice on odd coordinates with long straight 1-wide lanes, a central cross boulevard, spanning-tree carving + extra loop passages, and solid block pillars at **all `(even, even)`** cells. Since every 2×2 cell square contains an `(even, even)` corner and those are never carved open, **no 2×2 open floor exists anywhere** — every walkway is mathematically guaranteed to be **1 tile wide**.
- **Hatching / reinforcements:** `enemy_count` is total wave quota (`BEES LEFT` in HUD = live non-dead bees + `pending_spawn_budget`, never double-counted when telegraphs start). `initial_enemies` telegraph on start; reserves hatch on timer (`hatch_interval`) and after crushes (`hatch_after_crush_delay`) up to `max_active_enemies`. Bees hatch out of designated `H` blocks (locked & cracking visibly during telegraph, then bursting open) or floor hatch pads / reachable spawn fallbacks if `H` blocks were destroyed. **Round win** triggers only when active and pending bees both reach `0` (after flying blocks settle); **Game Over** when lives hit `0`.
- **Block replenishment (`min_blocks`):** if pushable normal blocks run below `min_blocks`, fresh normal `BLOCK`s regrow on safe open floor cells so a wave never runs out of ammunition (never regrows diamonds). Set `min_blocks = 0` to disable.
- **Enemy anti-trap:** trapped enemies chew open adjacent normal `BLOCK`s after `ENEMY_DIG_DELAY`, and an unconditional relocate failsafe after `unstuck_timeout` moves any wall/diamond-boxed bee to reachable floor (relocate check has priority over digging so digging can never starve it).
- **Lives & score:** vulnerable contact with a non-stunned hostile bee costs 1 life, plays a hit-freeze, and respawns Pango with `spawn_invuln_duration` grace (`reset_enemies_on_respawn` resets surviving bees to spawn telegraphs). Extra life at `10,000` points and every `15,000` thereafter, up to a **maximum of 8 lives** (HUD shows a 2×4 lives grid); bee quota caps at **16**. Round clear awards clear bonus + time bonus in the tally screen.

---

## Speed Pacing (60% on Round 1, +2% per Round)

Global movement pacing is centralized in `GameConfig`:

```gdscript
const INITIAL_SPEED_FACTOR := 0.60      # Round 1 runs at 60% of base speeds
const SPEED_FACTOR_PER_ROUND := 0.02    # +2% of base speed per round (R2 = 62%, R3 = 64%, ...)

static func round_speed_scale(round_num: int) -> float:
    return INITIAL_SPEED_FACTOR + SPEED_FACTOR_PER_ROUND * float(maxi(1, round_num) - 1)
```

`LevelConfig` base speeds (`player_speed`, `push_speed`, `enemy_speed`, `slide_speed`) are multiplied by this factor via `get_player_speed()`, `get_push_speed()`, `get_enemy_speed()` and `get_slide_speed()`. Right HUD card displays the live `SPEED XX%` label. Base `player_speed` (7.6) > `push_speed` (4.2) so slow pushing is visibly slower than walking.

---

## Directional Character Views (Oblique Sprites — Never Rotated Top-Down)

Both Pango and bees choose an upright screen-space view from `facing` (`get_view_mode()` -> `View.SIDE / FRONT / BACK`, exposed for tests):

- **Moving sideways (`facing.x != 0`) — `SIDE`:** side-profile sprite, horizontally mirrored for left vs. right (never rotated). Pango shows one big pale-yellow-ringed eye, beak pointing travel direction, side flipper, tail accent, stepping feet. Bees show profile eye, antenna leaning forward, side wing, stepping feet.
- **Moving down (`facing.y > 0`) — `FRONT`:** facing toward our perspective — Pango with two eyes and beak facing camera, flippers at sides; bees facing camera with two eyes, antennae, mouth/beak.
- **Moving up (`facing.y < 0`) — `BACK`:** facing away from our perspective — Pango's green back with head crest and pale-yellow tail patch (**no face/beak**); bees' back with **bold amber honey-stripes** and antenna tips peeking from behind (no eyes/mouth).
- **Peck animation:** pressing peck makes Pango's **body lean forward** toward the target block — head/upper body shifts over the planted feet in all three views (`peck_anim_timer`, `GameConfig.PECK_ANIM_DURATION`): forward in SIDE view, down toward the camera in FRONT view, and up/away in BACK view (no face shown). The beak itself does **not** grow or thrust out; it simply rides along with the leaning head. Distinct from the flipper-brace lean during slow pushes.

### Warm Palette & Block Terminology
- All normal blocks are simply **`BLOCK`s** (`GridBoard.TileType.BLOCK`, `Block` class in `scripts/entities/block.gd`, `scenes/block.tscn`, `assets/svg/block.svg`, `Block.Kind.BLOCK`). There is no "ice block" terminology in game UI or logic.
- Palette sampled from `Pango.jpg`: coral block red `#fb585b`, pale-yellow `+` / diamond `#fff09d`, mint pinstripes `#c1ff9a` / `#7bf282`, Pango green `#58f88e`, bee cream-yellow `#ffeb8a`, warm yellow HUD text `#ffe566`, warm black floor `#0a0704`.

---

## Settings & Keystroke Configuration Storage (OS-Appropriate JSON)

Game settings (high score, volumes, stun rule) and keyboard bindings share one plain-**JSON** file at an OS-appropriate per-app config location:

- **Linux / Unix:** `~/.config/godot-pango/config.json` (honors `XDG_CONFIG_HOME` if set: `$XDG_CONFIG_HOME/godot-pango/config.json`)
- **macOS:** `~/Library/Application Support/godot-pango/config.json`
- **Windows:** `%APPDATA%\godot-pango\config.json`
- **Android:** `<OS.get_data_dir()>/godot-pango/config.json` (app-private data dir)

Resolved by `GameManager.get_keybindings_config_path()`. Example file contents:

```json
{
	"app": "pango",
	"keybindings": {
		"action_peck": [
			{ "keycode": 75, "physical_keycode": 75 }
		],
		"move_up": [
			{ "keycode": 0, "physical_keycode": 4194320 }
		]
	},
	"settings": {
		"high_score": 128400,
		"music_volume": 0.35,
		"sound_fx_volume": 0.8,
		"stun_enabled_global": true
	},
	"version": 1
}
```

Rebinding a keyboard key (`GameManager.rebind_action_key` / Title → `KEY LAYOUTS` → `1–5`) replaces **only** keyboard events on `action_peck` / movement actions while preserving gamepad button/stick bindings. `save_game()` / `save_keybindings()` each merge their section into the same payload (neither overwrites the other) and create the directory as needed; assigning a key in the KEY LAYOUTS menu saves immediately, so leaving via Q/Esc never loses a custom key; `load_game()` / `_load_keybindings()` read it at startup. Legacy files migrate once when the JSON lacks those sections: `user://save.cfg` settings and `user://keybindings.cfg` bindings (incl. legacy `action_kick` JSON key → `action_peck`) are read, then persisted to JSON on next save. Menu buttons that follow the peck action (title Start, game-over Play Again) label it with the currently configured key (`UIKit.action_primary_key_name`).

---

## Architecture & Reference Integration

Mirrors `/opt/src/games/godot-sopwith` layout, naming, signals, `StateMachine`/`State` FSM pattern, `SvgManager` SVG caching + vector drawing, `SoundManager` polyphonic SFX + loops + crossfading music, `GameManager` autoload and FSM-driven overlays.

```
scenes/            main.tscn (run main scene), grid_board.tscn, player.tscn, enemy.tscn, block.tscn,
                   title_screen.tscn, level_complete.tscn, game_over.tscn, pause_menu.tscn
scripts/
  main.gd          Root coordinator, Camera2D micro-shake, FSM overlay sync, manual_drive test hook
  grid_board.gd    GridBoard: grid state, slide/peck/crush/wall-vibration, slow push & push-bee shove/squish,
                   stunned squish, hatching, lives/respawn/round clear, 1-wide maze floor & pinstripe render
  game_config.gd   GameConfig: tuning constants, speed pacing formula, warm palette, static helpers
  game_manager.gd  Autoload GameManager: score/high score/lives/round, OS JSON keybindings, Game FSM
  sound_manager.gd Autoload SoundManager: SoundEvent (incl. KICK stream, also played for pecks), polyphonic SFX, slide loop, music
  svg_manager.gd   Autoload SvgManager: SVG texture cache & draw helpers
  effect_manager.gd Autoload EffectManager: deterministic vector shards, rings, sparkles, score text
  graphics_settings.gd, dlog.gd
  state.gd, state_machine.gd, ui.gd, ui_kit.gd, background.gd
  title_screen.gd, level_complete.gd, game_over.gd, pause_menu.gd
  entities/        player.gd (Player), enemy.gd (Enemy), block.gd (Block), effect_node.gd (EffectNode)
  resources/       level_config.gd (LevelConfig), level_catalog.gd (LevelCatalog), maze_builder.gd (MazeBuilder)
  states/game/     game_state_machine.gd + 5 game state scripts
  states/ai/       ai_state_machine.gd + spawning / patrol / chase / stunned state scripts
data/levels/       round_01.tres … round_14.tres (MazeBuilder-generated mazes, rule-tuned per round)
tools/             retro_sfx.py (pure Python stdlib chiptune synth), build_levels.gd, generate_project.gd,
                   verify_*.gd (4 suites + harness + bot), capture_screenshots.gd
```

### Determinism & Testing Hooks
- Fixed timestep `GameConfig.FIXED_DT = 1/120s`; `GridBoard.advance_sim(delta)` accumulates into fixed substeps, and `step_ticks(n)` advances exact ticks.
- `Main` and `GridBoard` use owner-driven stepping (`self_driven = false` / `Main.manual_drive = true` -> `Main.step_manual(dt)`). Simulation only advances during `GameManager.game_state == &"playing"` (never `get_tree().paused`).
- Seeded `board.rng` and per-enemy `enemy.rng` only — never global `randf()`/`randi()` in simulation.
- Autoloads are accessed via `GameConfig.gm()`/`sound()`/`fx()`/`svg()`/`gfx()` (`/root` `Variant` lookups) so every game script also compiles and runs under `godot --headless --script ...` (which doesn't register autoload global identifiers).

---

## Deviations & Notes (vs. Reference Codebase and Original Micro Pango)

1. **Reference location & engine:** prompt path `/opt/src/game/godot-sopwith` didn't exist; actual reference at `/opt/src/games/godot-sopwith` was used. Engine installed here is **Godot 4.7.2** (reference tagged `4.6`), using `GL Compatibility`.
2. **No "ice":** normal blocks are warm coral-red `BLOCK`s with Pango.jpg's `+` and cream bottom bar, not icy blue ice blocks. Class/file/tile enums are renamed `Block` / `block.gd` / `BLOCK` accordingly; the launch action is a **peck** (`action_peck`, beak-jab animation) using the crisp kick stream layered with block rumble.
3. **Mechanics per user direction:** peck key required to launch blocks (walking slowly pushes normal blocks only — diamonds can never be pushed, only pecked flying, and never more than 3 per level); pecks never crush far blocks and crush only nowhere-to-go pecked blocks; kicking the wall (directly or via a wall-backed block) shakes the wall in a wave and stuns every wall-adjacent bee, period; player squishes stunned bees on contact; slow-pushed blocks always shove bees away (backwards vs facing, else away from the block) and squish them only when no empty space exists; directional oblique sprites instead of top-down rotated sprites; maze layouts with strictly 1-wide corridors; speed starts at 60% and gains +2% per round. Anti-softlock extensions (`min_blocks` regrowth, digging + relocate) prevent unwinnable dead-ends that classic Pengo allowed.
4. **Scene-tree pause avoided:** unlike reference `SoundManager.pause_all()` and level screens that toggle `get_tree().paused`, Pango gates simulation in `Main` via `GameManager` FSM state so overlays and UI never suffer pause-mode callback issues. `SoundManager` uses `Dummy`-safe playback skipping on headless/dummy drivers and queues early title music requests until `_ready()` completes.
5. **Autoloads omitted:** Sopwith's flight/3D-specific singletons (`BuildingRegistry`, `RespawnManager`, network helpers) are not applicable; board handles respawn and `GameManager` handles run state.

---

## How to Add New Rounds

1. Create `data/levels/my_round.tres` with script `res://scripts/resources/level_config.gd` (or via Godot's resource editor).
2. Set `layout` (PackedStringArray ASCII rows — full 15×17 with `#` border or borderless interior which auto-wraps) or `layout_text` multi-line. Legend: `#` WALL, `.` EMPTY, `X` (or `B`) BLOCK, `H` hatch BLOCK, `D` DIAMOND_BLOCK, `P` player start, `E` initial bee spawn floor. Keep all walkways 1 tile wide and keep `D` cells with open floor on all 4 sides so they pass the round validation rules.
3. Tune exported properties grouped in the Inspector (`Enemy Quota & Hatching`, `Speeds`, `Block & Impact Rules`, `Vibration Stun`, `Diamond Block Rules`, etc.).
4. Add `"res://data/levels/my_round.tres"` to `LEVEL_PATHS` in `scripts/resources/level_catalog.gd`. Handcrafted count is `LEVEL_PATHS.size()` automatically; waves past that use `LevelCatalog.generate_endless_config` (which also builds 1-wide `MazeBuilder` mazes).
5. Or generate `.tres` files from specs in `tools/build_levels.gd` with `make levels` (validates 1-wide walkways, `E`/`H` reachability, and diamond clearances before saving).

---

## Build, Test, Audio & Screenshots

```bash
make init      # godot --headless --path . --import
make build     # headless boot of main scene for 2 frames (compile verification)
make test      # all 4 headless suites (661 assertions)
make sfx       # regenerate all chiptune WAVs (pure Python 3 stdlib: pulse, triangle, LFSR noise)
make levels    # regenerate data/levels/round_01..14.tres via MazeBuilder with layout checks
make shots     # capture 8 showcase PNGs (peck, wall wave-shake, views, tally...) to /tmp/opencode/pango_shots
```

The 4 suites (661 assertions total, all passing with zero `SCRIPT ERROR` output and full backup/restore of user settings and `~/.config/godot-pango/config.json`):
- **`verify_grid_and_blocks.gd`** — tile/block enum parity, all 14 handcrafted + 4 endless layouts have 1-wide walkways (zero 2×2 open squares) and dense block walls, `E`/`H` BFS reachability, diamonds never against walls/blocks and never more than 3 per level, default `STOP` impact on all rounds, warm coral block SVG & cream bevel pixel checks, speed pacing formula (`0.60, 0.62, ...`), peck physics, nowhere-to-go crushes vs far block survival, wall-kick stun of EVERY wall-adjacent bee (direct wall peck + wall-backed block peck, immunity ignored) with wall wave-shake state, slow-push bee always shoved away (backward vs facing, else away from block) & squished only when no empty space, stunned squish parity, all 3 diamond modes (peck-fly, never slow-push) + alignment bonus + stun-all, block regrowth, OS JSON config path & keybinding persistence round-trip (incl. legacy `action_kick` migration) preserving gamepad buttons, audio buses, streams & sprite checks.
- **`verify_ai_and_progression.gd`** — 60%-paced movement math, alignment, reversal, buffered turns, slow push vs peck separation, wall clamps, spawn grace, single life deduction & respawn grace, game over + OS config JSON settings persistence/reload, hatching `H` burst & fallback pads, `max_active` cap, block dig escape & anchored-diamond relocate escape, speed scaling, and oblique view selection (`SIDE`/`FRONT`/`BACK`) for player and bees.
- **`verify_smoke.gd`** — full `Main` scene loop with real `InputEventAction`/`_input` events: slow push on walk vs peck on `action_peck` (Space), pause/resume, bot-cleared Round 1 tally → Round 2 next level, Game Over & instant restart → Title, shake signals.
- **`verify_determinism.gd`** — extra life threshold & signal, bit-identical replay over 7200 ticks, ArcadeBot legitimately clearing waves 1–12 (handcrafted rounds 1–12) on 3 lives, 45s chaotic-input invariant & anti-trap fuzz on all 12 waves, extreme stress waves with all `H` and initial blocks pre-destroyed still cleared, extra life checks.

**Screenshots** (non-headless OpenGL render; saves 8 PNGs — including `02_maze_peck_action.png` and `08_wall_shake.png` — to `PANGO_SHOT_DIR` or `/tmp/opencode/pango_shots` and **quits cleanly with `quit(0)` on the last rendered frame** — never tears down to a black window — with a 20-second wall-clock watchdog and `--audio-driver Dummy` safe execution, typically finishing in ~4 seconds; or simply `make shots`):
```bash
godot --path . --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x960 --script res://tools/capture_screenshots.gd
```

**Export Linux release** (requires Godot export templates):
```bash
make export    # build/linux/pango.x86_64 via export_presets.cfg preset "Linux"
```
