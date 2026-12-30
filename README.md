# Pango — Godot 4 Block-Maze Arcade Remake

A fun remake of Sheng-Chung Liu's **Pango** - itself a clone of Sega's 1982 maze/block arcade classic *Pengo* - built in **Godot 4 (GDScript)**.

---

## Quick Start

```bash
make init      # import assets and build global class cache (godot --headless --path . --import)
make build     # headless boot of main scene for 2 frames (compile verification)
make run       # play the game (godot --path .)
make test      # run all 4 headless verification suites
make sfx       # regenerate all chiptune WAVs (pure Python 3 stdlib: pulse, triangle, LFSR noise)
make levels    # regenerate data/levels/round_01..14.tres via MazeBuilder with layout checks
make shots     # capture 8 showcase PNGs (peck, wall wave-shake, views, tally...) to /tmp/opencode/pango_shots
```

Or just run `godot` from the path you've unpacked this to.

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
- **Squishing stunned bees:** Pango walking over (touching) a `STUNNED` bee **squishes** it.
- **Wall vibration stun (facing + section-scoped):** the player must be **facing the wall section** to kick it — pecking the wall directly, or pecking a normal block backed against that wall while facing it.
- **Block breakage %:** block integrity is `block_durability × 100%`. A peck that finds a block blocked from flying deals **100% breakage in round 1** (one kick breaks it) and **70% per kick from round 2 on** (first kick cracks it to 30% HP, second breaks it). Angry-bee bonks deal 30% (below).
- **Angry bees:** bees can become **angry** (hot-orange flush, angry brows/frown; burnt-orange back stripes) — when a bee feels trapped, or another bee is squished**, or as the round progresses. An angry bee **bonks** adjacent blocks until they break.

### Diamond Blocks (`LevelConfig.diamond_behavior`) — Never Spawn Against Walls
Every `DIAMOND_BLOCK` spawns with **all 3 orthogonal neighbors on open floor** (never adjacent to a `WALL` or touching another block), and **there are never more than 3 diamond blocks in a level** (`GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL`, enforced in `MazeBuilder`, endless generation, layout parsing — extra `D` cells parse as floor — and at spawn time). Diamonds **may not be pushed**: walking into one only bumps it; they can only be **pecked and sent flying**. On higher rounds the three diamonds spawn progressively **further apart** (minimum Manhattan spacing grows from 2 cells on round 1 to 8 by round 13+, still never against a wall; `MazeBuilder.diamond_spacing_for_round`). Diamond blocks are also only ever regrown as normal `BLOCK`s.

### Hatching, Maze Walkways & Anti-Softlock
- **Maze construction (`MazeBuilder`):** corridor lattice on odd coordinates with long straight 1-wide lanes, a central cross boulevard, spanning-tree carving + extra loop passages, and solid block pillars at **all `(even, even)`** cells. Since every 2×2 cell square contains an `(even, even)` corner and those are never carved open, **no 2×2 open floor exists anywhere** — every walkway is mathematically guaranteed to be **1 tile wide**.
- **Hatching / reinforcements:** `enemy_count` is total wave quota (`BEES LEFT` in HUD = live non-dead bees + `pending_spawn_budget`, never double-counted when telegraphs start). `initial_enemies` telegraph on start; reserves hatch on timer (`hatch_interval`) and after crushes (`hatch_after_crush_delay`) up to `max_active_enemies`. Bees hatch out of designated `H` blocks (locked & cracking visibly during telegraph, then bursting open) or floor hatch pads / reachable spawn fallbacks if `H` blocks were destroyed. **Round win** triggers only when active and pending bees both reach `0` (after flying blocks settle); **Game Over** when lives hit `0`.
- **Block replenishment (`min_blocks`):** if pushable normal blocks run below `min_blocks`, fresh normal `BLOCK`s regrow on safe open floor cells so a wave never runs out of ammunition (never regrows diamonds). Set `min_blocks = 0` to disable.
- **Enemy anti-trap:** trapped enemies chew open adjacent normal `BLOCK`s after `ENEMY_DIG_DELAY`, and an unconditional relocate failsafe after `unstuck_timeout` moves any wall/diamond-boxed bee to reachable floor (relocate check has priority over digging so digging can never starve it).
- **Lives & score:** vulnerable contact with a non-stunned hostile bee costs 1 life, plays a hit-freeze, and respawns Pango with `spawn_invuln_duration` grace (`reset_enemies_on_respawn` resets surviving bees to spawn telegraphs). Extra life at `10,000` points and every `15,000` thereafter, up to a **maximum of 8 lives** (HUD shows a 2×4 lives grid); bee quota caps at **16**. Round clear awards clear bonus + time bonus in the tally screen.

---

## Settings & Keystroke Configuration Storage (OS-Appropriate JSON)

Game settings (high score, volumes, stun rule) and keyboard bindings share one plain-**JSON** file at an OS-appropriate per-app config location:

- **Linux / Unix:** `~/.config/godot-pango/config.json` (honors `XDG_CONFIG_HOME` if set: `$XDG_CONFIG_HOME/godot-pango/config.json`)
- **macOS:** `~/Library/Application Support/godot-pango/config.json`
- **Windows:** `%APPDATA%\godot-pango\config.json`
- **Android:** `<OS.get_data_dir()>/godot-pango/config.json` (app-private data dir)

---

## How to Add New Rounds

1. Create `data/levels/my_round.tres` with script `res://scripts/resources/level_config.gd` (or via Godot's resource editor).
2. Set `layout` (PackedStringArray ASCII rows — full 15×17 with `#` border or borderless interior which auto-wraps) or `layout_text` multi-line. Legend: `#` WALL, `.` EMPTY, `X` (or `B`) BLOCK, `H` hatch BLOCK, `D` DIAMOND_BLOCK, `P` player start, `E` initial bee spawn floor. Keep all walkways 1 tile wide and keep `D` cells with open floor on all 4 sides so they pass the round validation rules.
3. Tune exported properties grouped in the Inspector (`Enemy Quota & Hatching`, `Speeds`, `Block & Impact Rules`, `Vibration Stun`, `Diamond Block Rules`, etc.).
4. Add `"res://data/levels/my_round.tres"` to `LEVEL_PATHS` in `scripts/resources/level_catalog.gd`. Handcrafted count is `LEVEL_PATHS.size()` automatically; waves past that use `LevelCatalog.generate_endless_config` (which also builds 1-wide `MazeBuilder` mazes).
5. Or generate `.tres` files from specs in `tools/build_levels.gd` with `make levels` (validates 1-wide walkways, `E`/`H` reachability, and diamond clearances before saving).

---

**Export Linux release** (requires Godot export templates):
```bash
make export    # build/linux/pango.x86_64 via export_presets.cfg preset "Linux"
```
