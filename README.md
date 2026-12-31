# Pango — Godot 4 Block-Maze Arcade Remake

A fun remake of Sheng-Chung Liu's **Pango** - itself a clone of Sega's 1982 maze/block arcade classic *Pengo* - built in **Godot 4 (GDScript)**.

---

## Quick Start

```bash
make init      # import assets and build global class cache (godot --headless --path . --import)
make build     # headless boot of main scene for 2 frames (compile verification)
make run       # play the game (godot --path .)
make smoke     # build check only (headless boot compile-check, no suites)
make test      # run all 5 headless verification suites (comprehensive)
make profile   # measure sim tick time (tools/profile_ticks.gd)
make replay    # replay golden characterization trace (tools/verify_characterization.gd)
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
| **Space / Z / X** / **Gamepad A or X** (`action_peck`) | **Peck block:** Pango jabs its beak (peck animation) and pecks an adjacent block or diamond **flying** down its lane.
| **P / Esc** / **Gamepad Start** (`pause`) | Pause / resume |
| **R** (`restart`) | Instant restart of run |
| **F9** | Debug HUD (enemy FSM state labels, BFS version/recompute count, last tick time, accumulator remainder, JSON event logging) |
| **F11** | Toggle fullscreen |
| **Title screen:** peck key / `S` start (labels show the configured peck key, `Space` by default; `Enter` no longer starts), `1` configure, `2` key layouts, `3` window mode, `Esc` quit. **Game Over:** peck plays again (replaces `R`/`Enter`); **Round Clear:** peck starts the next round | |

### Peck vs. Push vs. Crush Rules
- **Peck sends blocks flying:** a pecked block with open corridor space slides at `slide_speed` along the row/column until it hits a wall/boundary or another block, crushing every bee it overlaps along the way (`combo_score_table` escalates per kill in the same peck: `400, 800, 1600, ...` by default, with brief hit-stop and rising SFX pitch on multi-pecks).
- **Pecking a block that has nowhere to go crushes it:** if `target + dir` is immediately blocked by a `WALL`, map edge, or another block, the pecked block itself is crushed/cracked (normalized 0.0-1.0 damage: round-1 peck deals 0.70, -0.02 per round; `block_durability` 2 needs cumulative raw damage >= 2.0). The obstacle behind it is untouched.
- **Squishing stunned bees:** Pango walking over (touching) a `STUNNED` bee **squishes** it.
- **Angry bees:** bees can become **angry** (hot-orange flush, angry brows/frown; burnt-orange back stripes) — when a bee feels trapped, or another bee is squished**, or as the round progresses. An angry bee seeking a path out **chews the block in front of it** (0.25 damage per chew bite in round 1, +0.05 per round, capped at 1.0; player blocked-peck damage floors at 0.20) until it breaks; chasers only chew through a block when doing so is a much more direct route to the player than any open path (saves at least 4 BFS cells), turning to face the player under the same test. Angry bees never dig or chew sideways/backward blocks — only the block directly ahead, repeatedly, until it breaks.

### Diamond Blocks (`LevelConfig.diamond_behavior`) — Never Spawn Against Walls
Every `DIAMOND_BLOCK` spawns with **all 4 orthogonal neighbors on open floor** (never adjacent to a `WALL` or touching another block), and **there are never more than 3 diamond blocks in a level** (`GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL`, enforced in `MazeBuilder`, endless generation, layout parsing — extra `D` cells parse as floor — and at spawn time). Diamonds **may not be pushed**: walking into one only bumps it; they can only be **pecked and sent flying**. On higher rounds the three diamonds spawn progressively **further apart** (minimum Manhattan spacing grows from 2 cells on round 1 to 8 by round 13+, still never against a wall; `MazeBuilder.diamond_spacing_for_round`). Diamond blocks are also only ever regrown as normal `BLOCK`s.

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
