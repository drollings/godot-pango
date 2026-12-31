class_name LevelConfig
extends Resource

## Per-round definition and rule tuning resource (data/levels/*.tres).
##
## LAYOUT ASCII LEGEND (full grid including 1-cell WALL border; 15x17 default):
##   '#'  WALL          Indestructible border / maze wall. Outer ring always WALL.
##   '.'  EMPTY         Walkable floor.
##   'X'  BLOCK     Pushable destructible block.
##   'H'  BLOCK     Pushable block that is ALSO a designated hatch spawn.
##                      Reinforcements telegraph inside it, then burst out.
##   'D'  DIAMOND_BLOCK Bonus diamond block. Never spawned touching a WALL or other block
##                      (all 4 orthogonal neighbors must be open floor; enforced by MazeBuilder & tests).
##                      Diamond blocks may never be slow-pushed (peck them flying instead)
##                      and a level never contains more than 3 of them (extra 'D' cells
##                      in a layout parse as plain floor).
##   'P'  EMPTY         Player (Pango) start cell (exactly one recommended).
##   'E'  EMPTY         Preferred initial enemy spawn cell (floor).
##
## If `layout` omits the outer WALL ring (e.g. only 13x15 interior rows are given),
## GridBoard wraps it in a WALL border automatically via parse_layout().

enum BlockImpactMode {
	STOP,                  ## Sliding block stops in last free cell; hit block survives.
	SHATTER_HIT_AND_STOP,  ## Optional tuning: hit stationary BLOCK shatters (off in default game).
	BOTH_SHATTER,          ## Both stationary BLOCK and sliding block shatter.
}

enum DiamondBehavior {
	SLIDE_AND_ALIGN_BONUS,   ## Indestructible; peck to send flying (never slow-pushable); align N in a row/column for bonus + stun all.
	INDESTRUCTIBLE_ANCHORED, ## Legacy mode: indestructible, no align bonus; still peck-flyable in open lanes (never slow-pushable).
	HIGH_VALUE_SHATTER,      ## Bonus block: peck to send flying; backed peck (nowhere to go) shatters for bonus points.
}

@export_group("Identity & Layout")
## Resource schema version; bump with an explicit migration in _migrate_schema().
const SCHEMA_VERSION := 1
@export var schema_version: int = SCHEMA_VERSION
@export var round_number: int = 1
@export var display_name: String = "Crystal Alley"
@export var seed: int = 1001
@export var grid_width: int = GameConfig.DEFAULT_GRID_WIDTH
@export var grid_height: int = GameConfig.DEFAULT_GRID_HEIGHT
@export_multiline var layout_text: String = ""
@export var layout: PackedStringArray = PackedStringArray()

@export_group("Enemy Quota & Hatching")
## Total enemies that must be eliminated to clear the wave (active + pending).
@export var enemy_count: int = 6
## Enemies spawned (in telegraph state) immediately when the wave starts.
@export var initial_enemies: int = 3
## Maximum simultaneous enemies on the board (active + currently telegraphing).
@export var max_active_enemies: int = 4
## Additional explicit initial spawn cells (merged with 'E' layout markers).
@export var enemy_spawn_cells: Array[Vector2i] = []
## Additional explicit hatch pad cells (merged with 'H' markers).
@export var hatch_spawn_cells: Array[Vector2i] = []
## Maximum seconds between reinforcement telegraphs when below max_active_enemies.
@export var hatch_interval: float = GameConfig.HATCH_INTERVAL
## Delay after an enemy is crushed before the next reserve starts hatching.
@export var hatch_after_crush_delay: float = GameConfig.HATCH_AFTER_CRUSH_DELAY
## Duration of the hatching telegraph animation before an enemy becomes hostile.
@export var spawn_telegraph_duration: float = GameConfig.SPAWN_TELEGRAPH_DURATION
## Minimum pushable BLOCKs maintained on the board. If the player shatters
## nearly all blocks, spare-block pads regrow fresh blocks so rounds never run out of ammo
## (set 0 to disable for hardcore finite-block play).
@export var min_blocks: int = 8
## Seconds between block-regrowth pulses when below min_blocks.
@export var regrow_interval: float = 3.0

@export_group("Speeds")
## Player walking speed in cells per second (before round speed scale).
@export var player_speed: float = GameConfig.PLAYER_SPEED_CELLS
## Slow push speed when walking into a pushable block (cells/s before round scale).
## Walking into a block pushes it slowly at this speed; pecking sends it flying.
## (Diamond blocks are exempt: they can never be slow-pushed.)
@export var push_speed: float = GameConfig.PUSH_SPEED_CELLS
## Base enemy movement speed in cells per second.
@export var enemy_speed: float = GameConfig.ENEMY_BASE_SPEED_CELLS
## Multiplier applied to enemy_speed while in CHASE state.
@export var enemy_chase_speed_mult: float = GameConfig.ENEMY_CHASE_SPEED_MULT
## Sliding block speed in cells per second.
@export var slide_speed: float = GameConfig.SLIDE_SPEED_CELLS
## Post-spawn and post-respawn invulnerability grace window (seconds).
@export var spawn_invuln_duration: float = GameConfig.SPAWN_INVULN_DURATION

@export_group("Block & Impact Rules")
## Points awarded when the player shatters a block (0 encourages combos).
@export var shatter_block_points: int = GameConfig.SHATTER_BLOCK_POINTS
## Block toughness multiplier: a block tolerates block_durability * 1.0 raw normalized
## damage (damage taken on the block is normalized 0.0-1.0, destroyed at >= 1.0).
## A blocked peck deals 0.70 damage in round 1, -0.02/round (see get_blocked_peck_damage).
@export var block_durability: int = 1
## Resolution when a SLIDING block hits a stationary BLOCK. Default STOP so pecking
## a block into another block NEVER crushes the far block (pecked block halts before it).
@export var block_impact_mode: BlockImpactMode = BlockImpactMode.STOP
## If true, sliding-block impacts deal SLIDE_IMPACT_GRAZE_DAMAGE even in STOP mode.
@export var crack_blocks_on_impact: bool = false
## False (default): a sliding block plows through enemies so one slide can crush 2, 3,
## 4+ enemies for multi-kill combos. True: block halts after first enemy impact.
@export var slide_stops_on_enemy: bool = GameConfig.CRUSH_STOPS_BLOCK_DEFAULT
## If true, a sliding block shatters when it reaches a wall/boundary after sliding.
## Pecking a block with nowhere to go (wall or another block directly behind) always crushes it.
@export var shatter_on_wall_impact: bool = false

@export_group("Vibration Stun")
## Kicking the WALL (pecking it directly, or a block backed against it) stuns
## EVERY bee that is next to a wall on the board, period (classic Pengo
## wall-vibration stun) and the wall visibly shakes in an outward wave.
@export var stun_enabled: bool = true
@export var stun_duration: float = GameConfig.STUN_DURATION
## Post-stun immunity window preventing permanent stunlock.
@export var stun_cooldown: float = GameConfig.STUN_COOLDOWN

@export_group("Diamond Block Rules")
@export var diamond_behavior: DiamondBehavior = DiamondBehavior.SLIDE_AND_ALIGN_BONUS
## Number of contiguous diamonds horizontally or vertically for alignment bonus.
@export var diamond_align_count: int = GameConfig.DIAMOND_ALIGN_COUNT
@export var diamond_align_points: int = GameConfig.DIAMOND_ALIGN_POINTS
@export var diamond_align_stun_duration: float = GameConfig.DIAMOND_ALIGN_STUN_DURATION
@export var diamond_shatter_points: int = GameConfig.DIAMOND_SHATTER_POINTS

@export_group("Scoring & Round Bonus")
@export var enemy_crush_points: int = GameConfig.ENEMY_CRUSH_POINTS
## Escalating score table indexed by (crush number in a single slide - 1), clamped
## to the last entry for chains longer than the table.
@export var combo_score_table: Array[int] = [400, 800, 1600, 3200, 6400]
@export var round_clear_base_bonus: int = GameConfig.ROUND_CLEAR_BASE_BONUS
@export var par_time_seconds: float = GameConfig.PAR_TIME_SECONDS
@export var time_bonus_per_second: int = GameConfig.TIME_BONUS_PER_SECOND

@export_group("Enemy AI & Visuals")
@export var chase_duration: float = GameConfig.CHASE_DURATION
@export var patrol_duration_min: float = GameConfig.PATROL_DURATION_MIN
@export var patrol_duration_max: float = GameConfig.PATROL_DURATION_MAX
## Probability of continuing straight at open intersections while patrolling.
@export var patrol_straight_bias: float = GameConfig.PATROL_STRAIGHT_BIAS
## Probability of taking a true shortest-path step toward the player in CHASE.
@export var chase_turn_bias: float = GameConfig.CHASE_TURN_BIAS
@export var aggro_range_cells: float = GameConfig.AGGRO_RANGE_CELLS
## Trapped enemies chew through adjacent BLOCKs so they can never soft-lock.
@export var dig_blocks_when_trapped: bool = true
## Ultimate anti-softlock failsafe: fully walled-off enemies relocate to a reachable pad.
@export var unstuck_timeout: float = GameConfig.ENEMY_RELOCATE_TIMEOUT
## On player respawn, reset surviving enemies back to their spawn positions.
@export var reset_enemies_on_respawn: bool = true
## -1 cycles GameConfig.ENEMY_COLORS by spawn index; >=0 forces one palette color.
@export var enemy_color_index: int = -1

## Global speed multiplier for this round: 60% on round 1, +2% per round thereafter.
func get_speed_scale() -> float:
	return GameConfig.round_speed_scale(round_number)

## Effective movement speeds in cells per second after global round pacing.
func get_player_speed() -> float:
	return player_speed * get_speed_scale()

func get_push_speed() -> float:
	return push_speed * get_speed_scale()

func get_enemy_speed() -> float:
	return enemy_speed * get_speed_scale()

func get_slide_speed() -> float:
	return slide_speed * get_speed_scale()

## Total raw normalized damage a fresh block tolerates (durability 1 = 1.0, 2 = 2.0);
## damage stored on a block is that fraction taken, destroyed at >= 1.0.
func get_block_max_damage() -> float:
	return float(maxi(1, block_durability))

## Normalized damage dealt by one player peck that finds the block blocked from flying.
func get_blocked_peck_damage() -> float:
	return GameConfig.blocked_peck_damage_for_round(round_number)

## Normalized damage dealt by one angry-bee chew bite this round.
func get_chew_damage() -> float:
	return GameConfig.chew_damage_for_round(round_number)

func get_combo_points(chain: int) -> int:
	if combo_score_table.is_empty():
		return enemy_crush_points * maxi(1, chain)
	var idx := clampi(chain - 1, 0, combo_score_table.size() - 1)
	return combo_score_table[idx]

func get_diamond_rule_summary() -> String:
	match diamond_behavior:
		DiamondBehavior.SLIDE_AND_ALIGN_BONUS:
			return "Peck diamonds flying (no slow push). Align %d in a row/col: +%d & stun all!" % [diamond_align_count, diamond_align_points]
		DiamondBehavior.INDESTRUCTIBLE_ANCHORED:
			return "Peck diamonds flying (no slow push). Indestructible, no align bonus."
		DiamondBehavior.HIGH_VALUE_SHATTER:
			return "Peck diamonds flying (no slow push). Backed peck shatters for +%d!" % diamond_shatter_points
	return ""

func get_block_impact_summary() -> String:
	match block_impact_mode:
		BlockImpactMode.STOP:
			return "Stops at blocks"
		BlockImpactMode.SHATTER_HIT_AND_STOP:
			return "Breaks far block (opt)"
		BlockImpactMode.BOTH_SHATTER:
			return "Both break (opt)"
	return "STOP"

func get_layout_rows() -> PackedStringArray:
	if layout_text != "":
		var lines := PackedStringArray()
		for raw_line in layout_text.strip_edges().split("\n"):
			var l := raw_line.strip_edges()
			if l != "" and not l.begins_with("# "):
				lines.append(l)
		if lines.size() > 0:
			return lines
	return layout

## Parses layout into canonical grid arrays. Always guarantees a solid WALL border.
## Returns Dictionary with keys: width, height, walls (PackedByteArray of 0/1),
## block_cells, diamond_cells, hatch_cells, player_spawn, enemy_spawns.
## Explicit schema migration dispatch, run on every parse (idempotent).
## Files written before schema_version existed default to the current version.
func _migrate_schema() -> void:
	if schema_version > SCHEMA_VERSION:
		push_error("LevelConfig._migrate_schema: schema_version %d is newer than supported %d (round %d)" % [schema_version, SCHEMA_VERSION, round_number])
		return
	if schema_version < SCHEMA_VERSION:
		# v1: baseline schema, no field migrations required yet.
		schema_version = SCHEMA_VERSION

func parse_layout() -> Dictionary:
	_migrate_schema()
	var rows := get_layout_rows()
	var src_w := grid_width
	var src_h := grid_height
	if rows.size() > 0:
		src_h = rows.size()
		src_w = 0
		for r in rows:
			src_w = maxi(src_w, r.length())
		src_w = maxi(src_w, 3)
	src_h = maxi(src_h, 3)
	src_w = maxi(src_w, 3)

	# Normalize character matrix of src_w x src_h.
	var chars: Array = []
	for y in range(src_h):
		var row_chars: Array = []
		var line := rows[y] if y < rows.size() else ""
		for x in range(src_w):
			var ch := line.substr(x, 1) if x < line.length() else "."
			row_chars.append(ch)
		chars.append(row_chars)

	# Check if outer ring is already fully '#'.
	var ring_is_wall := true
	for x in range(src_w):
		if chars[0][x] != "#" or chars[src_h - 1][x] != "#":
			ring_is_wall = false
	for y in range(src_h):
		if chars[y][0] != "#" or chars[y][src_w - 1] != "#":
			ring_is_wall = false

	var offset := Vector2i.ZERO
	var w := src_w
	var h := src_h
	if not ring_is_wall:
		w = src_w + 2
		h = src_h + 2
		offset = Vector2i(1, 1)

	var walls := PackedByteArray()
	walls.resize(w * h)
	walls.fill(0)
	var block_cells: Array[Vector2i] = []
	var diamond_cells: Array[Vector2i] = []
	var hatch_cells: Array[Vector2i] = []
	var extra_hatch: Array[Vector2i] = []
	var final_enemy_spawns: Array[Vector2i] = []
	var marker_enemies: Array[Vector2i] = []
	var player_spawn := Vector2i(maxi(1, w / 2), maxi(1, h - 4))
	var found_p := false

	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var is_outer := x == 0 or y == 0 or x == w - 1 or y == h - 1
			if is_outer:
				walls[idx] = 1
				continue
			var src_x := x - offset.x
			var src_y := y - offset.y
			var ch := "."
			if src_x >= 0 and src_x < src_w and src_y >= 0 and src_y < src_h:
				ch = chars[src_y][src_x]
			var cell := Vector2i(x, y)
			match ch:
				"#", "W":
					walls[idx] = 1
				"X", "B":
					block_cells.append(cell)
				"H":
					block_cells.append(cell)
					hatch_cells.append(cell)
				"D":
					# Hard cap: never more than 3 diamond blocks per level (extras are floor).
					if diamond_cells.size() < GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL:
						diamond_cells.append(cell)
				"P":
					if not found_p:
						player_spawn = cell
						found_p = true
				"E":
					marker_enemies.append(cell)

	for c in hatch_spawn_cells:
		if c.x >= 1 and c.y >= 1 and c.x < w - 1 and c.y < h - 1 and not extra_hatch.has(c):
			extra_hatch.append(c)
	for hc in extra_hatch:
		if walls[hc.y * w + hc.x] == 1:
			walls[hc.y * w + hc.x] = 0
		if not block_cells.has(hc):
			block_cells.append(hc)
		if not hatch_cells.has(hc):
			hatch_cells.append(hc)

	# If P cell ended up on a wall or block, free it.
	if walls[player_spawn.y * w + player_spawn.x] == 1 or block_cells.has(player_spawn) or diamond_cells.has(player_spawn):
		player_spawn = _find_nearest_floor(player_spawn, walls, block_cells, diamond_cells, w, h)

	final_enemy_spawns = _collect_enemy_spawns(marker_enemies, walls, block_cells, diamond_cells, hatch_cells, player_spawn, w, h)

	return {
		"width": w,
		"height": h,
		"walls": walls,
		"block_cells": block_cells,
		"diamond_cells": diamond_cells,
		"hatch_cells": hatch_cells,
		"player_spawn": player_spawn,
		"enemy_spawns": final_enemy_spawns,
	}

func _collect_enemy_spawns(marker_enemies: Array[Vector2i], walls: PackedByteArray, block_cells: Array[Vector2i], diamond_cells: Array[Vector2i], hatch_cells: Array[Vector2i], player_spawn: Vector2i, w: int, h: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in marker_enemies:
		if not out.has(c):
			out.append(c)
	for c in enemy_spawn_cells:
		if c.x >= 1 and c.y >= 1 and c.x < w - 1 and c.y < h - 1 and not out.has(c):
			out.append(c)
	# Filter invalid spawn cells (walls, blocks, player spawn) to guarantee clean spawns.
	var clean: Array[Vector2i] = []
	for c in out:
		if c.x < 1 or c.y < 1 or c.x >= w - 1 or c.y >= h - 1:
			continue
		if walls[c.y * w + c.x] == 1 or block_cells.has(c) or diamond_cells.has(c) or hatch_cells.has(c):
			continue
		if c == player_spawn:
			continue
		if not clean.has(c):
			clean.append(c)
	# Deterministic fallback candidates around corners & side lanes.
	var fallbacks: Array[Vector2i] = [
		Vector2i(1, 1), Vector2i(w - 2, 1), Vector2i(1, h - 2), Vector2i(w - 2, h - 2),
		Vector2i(w / 2, 1), Vector2i(1, h / 2), Vector2i(w - 2, h / 2), Vector2i(w / 2, 2),
	]
	for fb in fallbacks:
		if clean.size() >= maxi(4, initial_enemies):
			break
		var cell := _find_nearest_floor(fb, walls, block_cells, diamond_cells, w, h)
		if cell != player_spawn and not clean.has(cell) and not hatch_cells.has(cell):
			clean.append(cell)
	# Return only valid spawn cells from the caller's ordered list; fallback cells
	# in `clean` are not appended here so existing RNG stream ordering is preserved.
	var valid_out: Array[Vector2i] = []
	for c in out:
		if c.x < 1 or c.y < 1 or c.x >= w - 1 or c.y >= h - 1:
			continue
		if walls[c.y * w + c.x] == 1 or block_cells.has(c) or diamond_cells.has(c) or hatch_cells.has(c):
			continue
		if c == player_spawn:
			continue
		if not valid_out.has(c):
			valid_out.append(c)
	return valid_out

func _find_nearest_floor(origin: Vector2i, walls: PackedByteArray, block_cells: Array[Vector2i], diamond_cells: Array[Vector2i], w: int, h: int) -> Vector2i:
	var best := Vector2i(maxi(1, w / 2), maxi(1, h / 2))
	var best_d := 99999
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var idx := y * w + x
			var c := Vector2i(x, y)
			if walls[idx] == 1 or block_cells.has(c) or diamond_cells.has(c):
				continue
			var d := absi(c.x - origin.x) + absi(c.y - origin.y)
			if d < best_d:
				best_d = d
				best = c
	return best
