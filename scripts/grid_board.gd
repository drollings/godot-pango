class_name GridBoard
extends Node2D

## Deterministic grid arena & simulation coordinator.
##
## Owns:
## - Static WALL grid + stationary block map (`blocks`) + active `sliding_blocks`.
## - Player, Enemy, and Block entity nodes (rendering positions interpolated
##   from logical cell-space positions via `pos_cells_to_local`).
## - Fixed-timestep simulation (`FIXED_DT` = 1/120 s) advanced explicitly via
##   `advance_sim(delta)` (owner-driven; `self_driven = true` enables auto-physics
##   ticking when instantiated standalone).
## - Peck/slide/crush/combo rules, block-on-block impact resolution, diamond
##   behaviors, vibration stun, hatching/reinforcements, anti-softlock handling,
##   lives/respawn and round clear detection.

enum TileType { EMPTY = 0, WALL = 1, BLOCK = 2, DIAMOND_BLOCK = 3 }

signal round_loaded(config: LevelConfig)
signal round_cleared(summary: Dictionary)
signal game_over_triggered
signal player_hit_started(lives_left: int)
signal player_respawned
signal score_event(points: int, reason: String, world_pos: Vector2)
signal combo_achieved(chain: int, points: int, world_pos: Vector2)
signal diamond_bonus(points: int, world_pos: Vector2)
signal enemy_stunned_event(count: int, cell: Vector2i)
signal block_shattered(cell: Vector2i, cause: String)
signal block_slid(cell: Vector2i, dir: Vector2i)
signal board_event(kind: String, data: Dictionary)

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const BLOCK_SCENE := preload("res://scenes/block.tscn")

var config: LevelConfig = null
var width: int = GameConfig.DEFAULT_GRID_WIDTH
var height: int = GameConfig.DEFAULT_GRID_HEIGHT
var cell_size: float = GameConfig.CELL_SIZE
var board_origin: Vector2 = GameConfig.BOARD_ORIGIN
var self_driven: bool = false
var effects_enabled: bool = true

var _walls: PackedByteArray = PackedByteArray()
var blocks: Dictionary = {}             ## Vector2i -> stationary Block
var sliding_blocks: Array[Block] = [] ## Blocks currently in SLIDING state
var pushed_blocks: Array[Block] = []  ## Blocks currently being slow-pushed by player (PUSHING state)
var _just_finished_pushes: Array = []  ## [{block, dir}] pushes finished this tick (resolved once, then cleared).
var hatch_cells: Array[Vector2i] = []
var enemy_spawn_cells: Array[Vector2i] = []
var player_spawn: Vector2i = Vector2i(7, 13)

var player: Player = null
var enemies: Array[Enemy] = []

var rng := RandomNumberGenerator.new()

var round_time: float = 0.0
var quota_total: int = 0
var eliminated_count: int = 0
var pending_spawn_budget: int = 0

var round_crush_points: int = 0
var round_shatter_points: int = 0
var round_diamond_points: int = 0
var round_diamond_bonuses: int = 0
var round_enemies_crushed: int = 0
var round_best_chain: int = 0
var round_blocks_shattered: int = 0

var victory_pending: bool = false
var round_over: bool = false
var player_dying: bool = false
var game_over_active: bool = false

var _victory_wait: float = 0.0
var _death_timer: float = 0.0
var _death_game_over_fired: bool = false
var _spawn_timer: float = 0.0
var _regrow_timer: float = 0.0
var _spawn_index_counter: int = 0
var _local_lives: int = GameConfig.STARTING_LIVES
var _sim_accum: float = 0.0
var _player_prev_pos: Vector2 = Vector2.ZERO

var _bfs_cache: Dictionary = {}
var _bfs_version: int = 0  ## Bumped whenever _bfs_dirty is set (see setter); keys both BFS caches.
var _bfs_dirty: bool = true:
	set(value):
		_bfs_dirty = value
		if value:
			_bfs_version += 1
var _bfs_player_cell: Vector2i = Vector2i(-99, -99)
var _bfs_hatch_cache: Dictionary = {}  ## BFS treating hatch BLOCKs as passable (anger path checks).
var _bfs_hatch_player_cell: Vector2i = Vector2i(-99, -99)
var _bfs_hatch_version: int = -1

# Wall vibration wave-shake state (triggered by pecking the wall / a wall-backed block).
# Only the kicked side of the wall shakes (see _wall_shake_side / _wall_shake_offset).
const WALL_SIDE_TOP := 0
const WALL_SIDE_BOTTOM := 1
const WALL_SIDE_LEFT := 2
const WALL_SIDE_RIGHT := 3
var _wall_shake_time_left: float = 0.0
var _wall_shake_elapsed: float = 0.0
var _wall_shake_origin: Vector2i = Vector2i.ZERO
var _wall_shake_side: int = -1  ## TOP/BOTTOM/LEFT/RIGHT, or -1 for an interior wall run.
var _diamond_bonus_awarded: bool = false  ## Alignment bonus pays out only once per level.
var _anger_last_second: int = 0  ## Last whole level-time second checked for per-second anger rolls.
var bees_angry: bool = false  ## Shared hive anger state (all live bees share it; new spawns sync from it).
var bee_madness: int = 0  ## Hive madness level (>=1 while angry; +1 per angering event, wall kicks stack it).

func _ready() -> void:
	position = board_origin
	z_index = 0

func _physics_process(delta: float) -> void:
	if self_driven:
		advance_sim(delta)

# ---------------------------------------------------------------------------
# Coordinate conversion & static queries
# ---------------------------------------------------------------------------

func is_in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height

func is_wall(c: Vector2i) -> bool:
	if not is_in_bounds(c):
		return true
	return _walls[c.y * width + c.x] == 1

func get_tile_type(c: Vector2i) -> TileType:
	if is_wall(c):
		return TileType.WALL
	if blocks.has(c):
		var b: Block = blocks[c]
		if is_instance_valid(b) and not b.destroyed:
			return TileType.DIAMOND_BLOCK if b.kind == Block.Kind.DIAMOND else TileType.BLOCK
	return TileType.EMPTY

func has_block_at(c: Vector2i) -> bool:
	if not blocks.has(c):
		return false
	var b: Block = blocks[c]
	return is_instance_valid(b) and not b.destroyed

func is_sliding_at(c: Vector2i) -> bool:
	for b in sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and (Vector2(b.pos) - Vector2(c)).length() < 0.65:
			return true
	return false

func is_walkable_for_player(c: Vector2i) -> bool:
	if not is_in_bounds(c) or is_wall(c) or has_block_at(c):
		return false
	# Never walk directly into an incoming sliding block.
	if is_sliding_at(c) or is_pushed_block_near(c):
		return false
	return true

func can_turn_from(anchor_cell: Vector2i, dir: Vector2i) -> bool:
	var target := anchor_cell + dir
	return is_walkable_for_player(target) or has_block_at(target)

func can_enemy_enter(c: Vector2i) -> bool:
	if not is_in_bounds(c) or is_wall(c) or has_block_at(c):
		return false
	return true

func is_pushed_block_near(c: Vector2i) -> bool:
	for b in pushed_blocks:
		if is_instance_valid(b) and not b.destroyed and Vector2(b.pos).distance_to(Vector2(c)) < 0.58:
			return true
	return false

func get_open_enemy_dirs(from_c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in GameConfig.DIRS:
		if can_enemy_enter(from_c + d):
			out.append(d)
	return out

func tile_to_local(cell_pos: Vector2i) -> Vector2:
	return (Vector2(cell_pos) + Vector2(0.5, 0.5)) * cell_size

func pos_cells_to_local(p_cells: Vector2) -> Vector2:
	return (p_cells + Vector2(0.5, 0.5)) * cell_size

func local_to_pos_cells(local_px: Vector2) -> Vector2:
	return local_px / cell_size - Vector2(0.5, 0.5)

func tile_to_world(cell_pos: Vector2i) -> Vector2:
	return to_global(tile_to_local(cell_pos))

func pos_cells_to_world(p_cells: Vector2) -> Vector2:
	return to_global(pos_cells_to_local(p_cells))

func world_to_tile(world_pos: Vector2) -> Vector2i:
	var local_p := to_local(world_pos) / cell_size - Vector2(0.5, 0.5)
	return Vector2i(roundi(local_p.x), roundi(local_p.y))

func board_pixel_size() -> Vector2:
	return Vector2(width, height) * cell_size

# ---------------------------------------------------------------------------
# Round loading & cleanup
# ---------------------------------------------------------------------------

func load_round(cfg: LevelConfig) -> void:
	_clear_board_nodes()
	_clear_effects()

	config = cfg
	# Hive anger resets for the new level BEFORE any enemy spawns below
	# (Enemy.setup syncs its angry flag from bees_angry; resetting later would
	# let a reused board carry the previous level's anger into the opening wave).
	bees_angry = false
	bee_madness = 0
	position = board_origin
	var parsed := cfg.parse_layout()
	width = int(parsed["width"])
	height = int(parsed["height"])
	_walls = parsed["walls"] as PackedByteArray
	player_spawn = parsed["player_spawn"] as Vector2i
	hatch_cells.clear()
	for c in (parsed["hatch_cells"] as Array[Vector2i]):
		hatch_cells.append(c)
	enemy_spawn_cells.clear()
	for c in (parsed["enemy_spawns"] as Array[Vector2i]):
		enemy_spawn_cells.append(c)

	var seed_val := cfg.seed
	var gm = GameConfig.gm()
	if gm != null:
		seed_val += int(gm.get("seed_base"))
	rng.seed = seed_val

	# Instantiate blocks from layout.
	for c in (parsed["block_cells"] as Array[Vector2i]):
		_spawn_block_node(c, Block.Kind.BLOCK, hatch_cells.has(c))
	for c in (parsed["diamond_cells"] as Array[Vector2i]):
		_spawn_block_node(c, Block.Kind.DIAMOND, false)

	# Spawn player.
	player = PLAYER_SCENE.instantiate() as Player
	add_child(player)
	player.setup(self, player_spawn, cfg)

	quota_total = mini(GameConfig.MAX_QUOTA_BEES, maxi(1, cfg.enemy_count))  ## Quota caps at 16 bees.
	var n_init := clampi(cfg.initial_enemies, 0, mini(quota_total, maxi(1, cfg.max_active_enemies)))
	pending_spawn_budget = maxi(0, quota_total - n_init)

	var used_init: Dictionary = {}
	for i in range(n_init):
		var sc: Vector2i = enemy_spawn_cells[i] if i < enemy_spawn_cells.size() else Vector2i(-1, -1)
		if sc == Vector2i(-1, -1) or used_init.has(sc) or not can_enemy_enter(sc) or sc == player_spawn:
			var info := _pick_spawn_cell()
			sc = info["cell"] as Vector2i
		used_init[sc] = true
		_spawn_enemy_at(sc, minf(cfg.spawn_telegraph_duration, 1.05), null)

	_spawn_timer = cfg.hatch_interval
	_regrow_timer = cfg.regrow_interval
	_wall_shake_time_left = 0.0
	_wall_shake_elapsed = 0.0
	_wall_shake_side = -1
	_diamond_bonus_awarded = false
	_anger_last_second = 0
	round_time = 0.0  # Seconds timer resets on every round load (restart / new round / return to title reloads round 1).
	_just_finished_pushes.clear()
	bees_angry = false
	bee_madness = 0
	for e in enemies:
		if is_instance_valid(e):
			e.angry = false
	_sim_accum = 0.0
	_bfs_dirty = true
	_bfs_cache.clear()
	_bfs_player_cell = Vector2i(-99, -99)
	round_over = false
	victory_pending = false
	player_dying = false
	game_over_active = false
	_update_slide_audio()
	queue_redraw()
	round_loaded.emit(cfg)
	_emit_telemetry("round_loaded", {"round": cfg.round_number, "quota": quota_total})

func _clear_board_nodes() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	blocks.clear()
	sliding_blocks.clear()
	pushed_blocks.clear()
	enemies.clear()
	player = null

func _clear_effects() -> void:
	if not effects_enabled:
		return
	var fx = GameConfig.fx()
	if fx != null:
		fx.call("clear_all")

## Live diamond blocks anywhere on the board (stationary + sliding + pushed).
## Hard invariant: never more than GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL (3).
func count_diamond_blocks() -> int:
	var n := 0
	for k in blocks.keys():
		var b: Block = blocks[k]
		if is_instance_valid(b) and not b.destroyed and b.kind == Block.Kind.DIAMOND:
			n += 1
	for b in sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and b.kind == Block.Kind.DIAMOND:
			n += 1
	for b in pushed_blocks:
		if is_instance_valid(b) and not b.destroyed and b.kind == Block.Kind.DIAMOND:
			n += 1
	return n

func _spawn_block_node(cell_pos: Vector2i, kind: int, is_hatch: bool) -> Block:
	if has_block_at(cell_pos) or is_wall(cell_pos):
		return null
	if kind == Block.Kind.DIAMOND and count_diamond_blocks() >= GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL:
		return null  ## Cap: no level ever holds more than 3 diamond blocks.
	var b := BLOCK_SCENE.instantiate() as Block
	add_child(b)
	b.setup(self, cell_pos, kind, config.block_durability, is_hatch)
	b.position = pos_cells_to_local(b.pos)
	b.z_index = 5
	blocks[cell_pos] = b
	return b

func _next_spawn_index() -> int:
	var idx := _spawn_index_counter
	_spawn_index_counter += 1
	return idx

func _spawn_enemy_at(spawn_cell: Vector2i, telegraph: float, hatch_blk) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	add_child(e)
	e.z_index = 15
	var seed_val := int(rng.randi() & 0x7fffffff)
	e.setup(self, spawn_cell, config, seed_val, _next_spawn_index(), telegraph, hatch_blk)
	e.position = pos_cells_to_local(e.pos)
	enemies.append(e)
	return e

# ---------------------------------------------------------------------------
# Simulation stepping
# ---------------------------------------------------------------------------

func advance_sim(delta: float) -> void:
	if delta <= 0.0:
		return
	_sim_accum += minf(delta, 0.25)
	var steps := 0
	while _sim_accum >= GameConfig.FIXED_DT and steps < GameConfig.MAX_SUBSTEPS:
		_step_fixed(GameConfig.FIXED_DT)
		_sim_accum -= GameConfig.FIXED_DT
		steps += 1
	if steps >= GameConfig.MAX_SUBSTEPS:
		_sim_accum = 0.0

func step_ticks(count: int) -> void:
	## Exact fixed-tick stepping helper for deterministic tests.
	for _i in range(maxi(0, count)):
		_step_fixed(GameConfig.FIXED_DT)

func _step_fixed(dt: float) -> void:
	if game_over_active or round_over or config == null:
		return

	# Wall wave-shake animation clock (simulation-driven, deterministic).
	if _wall_shake_time_left > 0.0:
		_wall_shake_time_left = maxf(0.0, _wall_shake_time_left - dt)
		_wall_shake_elapsed += dt
		queue_redraw()

	if player_dying:
		_death_timer -= dt
		if player != null:
			player.step_sim(dt)
		_tick_block_visuals(dt)
		if _death_timer <= 0.0 and not _death_game_over_fired:
			_death_game_over_fired = true
			_resolve_death_end()
		return

	if victory_pending:
		_victory_wait += dt
		if player != null:
			_player_prev_pos = player.pos
			player.invuln_timer = maxf(player.invuln_timer, 1.0)
			player.step_sim(dt)
		for b in sliding_blocks.duplicate():
			_step_sliding_block(b, dt)
		_tick_block_visuals(dt)
		_update_slide_audio()
		if (_victory_wait >= GameConfig.ROUND_CLEAR_SETTLE_DELAY and sliding_blocks.is_empty()) or _victory_wait >= GameConfig.ROUND_CLEAR_MAX_WAIT:
			_emit_round_cleared()
		return

	round_time += dt
	# Every second of non-paused level time, each eligible bee has a flat 1%
	# chance to anger (seeded board.rng; round_time only advances while playing).
	var elapsed_sec := int(floor(round_time))
	if elapsed_sec > _anger_last_second:
		_anger_last_second = elapsed_sec
		for e in enemies.duplicate():
			if _is_anger_eligible(e) and rng.randf() < GameConfig.TIME_ANGER_CHANCE_PER_SECOND:
				anger_enemy(e, "time")
	if player != null:
		_player_prev_pos = player.pos
		player.step_sim(dt)
	_resolve_slow_push_bees()

	for b in sliding_blocks.duplicate():
		_step_sliding_block(b, dt)
	_update_slide_audio()

	_compact_enemies()
	for e in enemies.duplicate():
		if is_instance_valid(e) and not e.dead:
			e.step_sim(dt)

	_tick_block_visuals(dt)

	# Block replenishment safety net: never let a wave run out of pushable blocks.
	if config.min_blocks > 0 and count_blocks() < config.min_blocks:
		_regrow_timer -= dt
		if _regrow_timer <= 0.0:
			_regrow_timer = config.regrow_interval
			regrow_blocks()

	# Reinforcements: hatch on timer when below max active cap.
	if pending_spawn_budget > 0:
		_spawn_timer -= dt
		if _spawn_timer <= 0.0:
			if _active_enemy_count() < maxi(1, config.max_active_enemies):
				start_reinforcement_now()
				_spawn_timer = config.hatch_interval
			else:
				_spawn_timer = minf(config.hatch_interval, 0.5)

	# Running over STUNNED bees squishes them (same reward/VFX as block crush).
	if player != null and not player_dying and not victory_pending:
		_check_stunned_squish()

	# Player-enemy contact.
	if player != null and not player.dying and player.invuln_timer <= 0.0:
		for e in enemies:
			if is_instance_valid(e) and not e.dead and e.is_hostile():
				if Vector2(player.pos).distance_to(e.pos) < GameConfig.PLAYER_HIT_RADIUS:
					_handle_player_hit()
					break

	# Victory check: no active enemies AND no pending reserves remaining.
	if not victory_pending and not player_dying and not round_over:
		if enemies_remaining() == 0:
			victory_pending = true
			_victory_wait = 0.0
			if player != null:
				player.invuln_timer = maxf(player.invuln_timer, GameConfig.ROUND_CLEAR_MAX_WAIT + 2.0)
			_emit_telemetry("victory_pending", {})

func _tick_block_visuals(dt: float) -> void:
	for c in blocks.keys():
		var b: Block = blocks[c]
		if is_instance_valid(b) and not b.destroyed:
			b.tick_visual(dt)

func _active_enemy_count() -> int:
	_compact_enemies()
	return enemies.size()

func _compact_enemies() -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var e := enemies[i]
		if e == null or not is_instance_valid(e) or e.dead:
			enemies.remove_at(i)

func enemies_remaining() -> int:
	_compact_enemies()
	return enemies.size() + maxi(0, pending_spawn_budget)

func current_lives() -> int:
	return _get_gm_lives()

func count_blocks() -> int:
	var n := 0
	for k in blocks.keys():
		var b: Block = blocks[k]
		if is_instance_valid(b) and not b.destroyed and b.kind == Block.Kind.BLOCK:
			n += 1
	for b in sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and b.kind == Block.Kind.BLOCK:
			n += 1
	return n

## Block regrowth: spawns fresh BLOCKs on safe open floor cells when pushable
## blocks run low (keeps every wave winnable). Returns count spawned.
func regrow_blocks(max_count: int = 4) -> int:
	if config == null or config.min_blocks <= 0:
		return 0
	var deficit := mini(max_count, config.min_blocks - count_blocks())
	if deficit <= 0:
		return 0
	# Interior lane positions first (most useful tactical position), perimeter edges as fallback.
	var interior_candidates: Array[Vector2i] = []
	var edge_candidates: Array[Vector2i] = []
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var c := Vector2i(x, y)
			var depth := mini(mini(x, width - 1 - x), mini(y, height - 1 - y))
			if depth >= 2:
				interior_candidates.append(c)
			else:
				edge_candidates.append(c)
	interior_candidates = _shuffled_vec2i(interior_candidates)
	edge_candidates = _shuffled_vec2i(edge_candidates)

	var spawned := 0
	# Pass 1: interior cells with at least 3 non-block orthogonal neighbors (clean shooting lanes).
	for c in interior_candidates:
		if spawned >= deficit:
			break
		if not _can_grow_block_at(c, 2):
			continue
		if _spawn_regrown_block(c):
			spawned += 1
	# Pass 2 (fallback only): edge / hatch pads with at least 2 open neighbors.
	if spawned < deficit:
		for c in edge_candidates:
			if spawned >= deficit:
				break
			if not _can_grow_block_at(c, 2):
				continue
			if _spawn_regrown_block(c):
				spawned += 1
	if spawned > 0:
		_bfs_dirty = true
		GameConfig.play_sfx_named("CRACK", {"volume_db": -7.0, "pitch": 1.25})
		_emit_telemetry("blocks_regrown", {"count": spawned})
	return spawned

func _spawn_regrown_block(c: Vector2i) -> bool:
	var b := _spawn_block_node(c, Block.Kind.BLOCK, hatch_cells.has(c))
	if b != null:
		b.hatch_progress = 0.0
		spawn_puff_at_cell(c, GameConfig.COLOR_BLOCK_SHARD)
		return true
	return false

func _can_grow_block_at(c: Vector2i, min_open_neighbors: int = 2) -> bool:
	if not is_walkable_for_player(c):
		return false
	if player != null and Vector2(player.pos).distance_to(Vector2(c)) < 1.6:
		return false
	var open_adj := 0
	for d in GameConfig.DIRS:
		var nc := c + d
		if is_in_bounds(nc) and not is_wall(nc) and not has_block_at(nc):
			open_adj += 1
	if open_adj < min_open_neighbors:
		return false
	for e in enemies:
		if is_instance_valid(e) and not e.dead and Vector2(e.pos).distance_to(Vector2(c)) < 1.1:
			return false
	return true

# ---------------------------------------------------------------------------
# Shove, slide, impact & shatter mechanics
# ---------------------------------------------------------------------------

## Peck block at `target` in orthogonal direction `dir`.
## Returns one of: "slid", "shattered", "cracked", "anchored_bump", "hatch_locked", "no_block", "invalid".
func shove_block_at(target: Vector2i, dir: Vector2i) -> String:
	return peck_block_at(target, dir)  ## Legacy alias.

func kick_block_at(target: Vector2i, dir: Vector2i) -> String:
	return peck_block_at(target, dir)  ## Legacy alias (peck replaced the kick).

## Diamond blocks may NEVER be slow-pushed (walking into one just bumps it);
## only normal BLOCKs can be slow-pushed. Diamonds are moved solely by pecking.
func is_slow_pushable_block(b: Block) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	return b.kind == Block.Kind.BLOCK

## Legacy name: now means "can be slowly pushed by walking into it" (BLOCKs only).
func is_pushable_block(b: Block) -> bool:
	return is_slow_pushable_block(b)

## Any block a peck can send flying (normal blocks and diamonds in every mode).
func is_peckable_block(b: Block) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	return b.kind == Block.Kind.BLOCK or b.kind == Block.Kind.DIAMOND

## Can `target` block be slowly pushed one cell in `dir` into an open corridor cell?
func can_slow_push_block(target: Vector2i, dir: Vector2i) -> bool:
	if config == null or absi(dir.x) + absi(dir.y) != 1:
		return false
	if not has_block_at(target):
		return false
	var b: Block = blocks[target]
	if not is_slow_pushable_block(b):
		return false  ## Diamonds (and hatch-locked blocks) can never be slow-pushed.
	var beyond := target + dir
	if not is_in_bounds(beyond) or is_wall(beyond) or has_block_at(beyond):
		return false
	if is_sliding_at(beyond) or is_pushed_block_near(beyond):
		return false
	# Bees in `beyond` do not block slow push: pushing into a bee shoves it back (or squishes it).
	return true

## Removes block from stationary map and starts continuous slow-push tracking.
func begin_slow_push(b: Block, dir: Vector2i) -> void:
	if b == null or b.destroyed or b.kind == Block.Kind.DIAMOND:
		return  ## Diamonds may not be pushed — they can only be pecked flying.
	blocks.erase(b.cell)
	if not pushed_blocks.has(b):
		pushed_blocks.append(b)
	b.state = Block.BlockState.PUSHING
	b.push_dir = dir
	b.hatch_locked = false
	b.hatch_progress = 0.0
	b.z_index = 8
	_bfs_dirty = true
	GameConfig.play_sfx_named("RUSTLE", {"volume_db": -11.0, "pitch": 0.95})  ## Short faint scrape at push start (no end sound).

func finish_slow_push(b: Block, target_cell: Vector2i) -> void:
	pushed_blocks.erase(b)
	if b == null or b.destroyed:
		return
	var press_dir := b.push_dir
	b.state = Block.BlockState.STATIONARY
	b.slide_dir = Vector2i.ZERO
	b.push_dir = Vector2i.ZERO
	b.frac = 0.0
	b.crush_chain = 0
	if not is_in_bounds(target_cell) or is_wall(target_cell) or has_block_at(target_cell):
		target_cell = _nearest_free_block_cell(target_cell)
	b.cell = target_cell
	b.pos = Vector2(target_cell)
	blocks[target_cell] = b
	b.z_index = 5
	b.position = pos_cells_to_local(b.pos)
	b.queue_redraw()
	_bfs_dirty = true
	if press_dir != Vector2i.ZERO:
		_just_finished_pushes.append({"block": b, "dir": press_dir})
	# Landing: silent unless the settled block presses against a rock/wall ahead.
	if press_dir != Vector2i.ZERO:
		var ahead := target_cell + press_dir
		if not is_in_bounds(ahead) or is_wall(ahead) or has_block_at(ahead):
			GameConfig.play_sfx_named("BUMP", {"volume_db": -10.0, "pitch": 0.95})
			_emit_telemetry("block_landed_bump", {"cell": [target_cell.x, target_cell.y]})

func peck_block_at(target: Vector2i, dir: Vector2i) -> String:
	if config == null or absi(dir.x) + absi(dir.y) != 1:
		return "invalid"
	if not has_block_at(target):
		return "no_block"
	var b: Block = blocks[target]

	if b.hatch_locked:
		b.trigger_recoil(Vector2(dir))
		GameConfig.play_sfx_named("CLINK", {"volume_db": -3.0, "pitch": 0.8})
		return "hatch_locked"

	var beyond := target + dir
	var wall_backed := (not is_in_bounds(beyond)) or is_wall(beyond)
	var backed := wall_backed or has_block_at(beyond)

	if b.kind == Block.Kind.BLOCK:
		if backed:
			var breaks := b.apply_crack_damage(config.get_blocked_peck_damage())
			b.trigger_recoil(Vector2(dir))
			if breaks:
				_destroy_block_entity(b, "backed_crush")
			else:
				GameConfig.play_sfx_named("CRACK")
				GameConfig.request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.6)
				b.queue_redraw()
				_emit_telemetry("block_cracked", {"cell": [b.cell.x, b.cell.y], "damage": b.damage})
			# Pecking a block backed against the map's WALL kicks the wall itself:
			# every bee next to a wall anywhere is stunned, period (see trigger_wall_vibration).
			if wall_backed:
				trigger_wall_vibration(beyond)
			return "shattered" if breaks else "cracked"
		_launch_block_slide(b, dir)
		return "slid"

	# Diamond block rules: diamonds may not be slow-pushed, but a peck sends
	# them flying down an open lane in EVERY mode. A backed diamond has nowhere
	# to fly: HIGH_VALUE_SHATTER shatters for bonus points; all other modes
	# give an indestructible bump (clink + recoil, no wall-stun).
	if not backed:
		_launch_block_slide(b, dir)
		return "slid"
	if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		_destroy_block_entity(b, "diamond_bonus")
		return "shattered"

	# Backed indestructible diamond: metallic clink + recoil (no wall-stun).
	b.trigger_recoil(Vector2(dir))
	GameConfig.play_sfx_named("CLINK")
	GameConfig.request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.45)
	if effects_enabled:
		var fx = GameConfig.fx()
		if fx != null:
			fx.call("spawn_sparkle_puff", tile_to_world(target), GameConfig.COLOR_GOLD_SHARD)
	_emit_telemetry("diamond_bump", {"cell": [target.x, target.y]})
	return "anchored_bump"

func _launch_block_slide(b: Block, dir: Vector2i) -> void:
	var start_cell := b.cell
	blocks.erase(start_cell)
	pushed_blocks.erase(b)
	b.hatch_locked = false
	b.hatch_progress = 0.0
	sliding_blocks.append(b)
	b.start_slide(dir, config.get_slide_speed())
	b.position = pos_cells_to_local(b.pos)
	b.z_index = 8
	_bfs_dirty = true
	GameConfig.play_sfx_named("PUSH")
	GameConfig.request_shake(1.6)
	emit_signal("block_slid", start_cell, dir)
	_emit_telemetry("block_slid", {"from": [start_cell.x, start_cell.y], "dir": [dir.x, dir.y]})

func _classify_slide_target(next_cell: Vector2i) -> int:
	## 0 = free for block center, 1 = wall/edge, 2 = stationary block, 4 = soft (player / spawning).
	if not is_in_bounds(next_cell) or is_wall(next_cell):
		return 1
	if has_block_at(next_cell):
		return 2
	# Soft obstacles prevent a block from settling on top of the player or a telegraphing critter.
	if player != null and not player.dying and not player.dead:
		if Vector2(player.pos).distance_to(Vector2(next_cell)) < 0.52:
			return 4
	for e in enemies:
		if is_instance_valid(e) and not e.dead and e.state == Enemy.State.SPAWNING:
			if Vector2(e.pos).distance_to(Vector2(next_cell)) < 0.52:
				return 4
	return 0

func _step_sliding_block(b: Block, dt: float) -> void:
	if b == null or b.destroyed or b.state != Block.BlockState.SLIDING:
		return
	var dir := b.slide_dir
	var dv := Vector2(dir)
	var budget := b.slide_speed * dt
	var guard := 0

	while budget > 0.00001 and guard < 8 and not b.destroyed and b.state == Block.BlockState.SLIDING:
		guard += 1
		var next_cell: Vector2i = b.cell + dir
		var obstacle := _classify_slide_target(next_cell)

		if obstacle != 0:
			# Cannot advance block center into blocked cell — settle on b.cell.
			var stop_pos := Vector2(b.cell)
			_sweep_crush_enemies(b, b.pos, stop_pos)
			if b.destroyed:
				return
			b.pos = stop_pos
			b.frac = 0.0
			_on_slide_impact(b, next_cell, obstacle)
			return

		var avail := 1.0 - b.frac
		var move_f := minf(budget, avail)
		var seg_end := Vector2(b.cell) + dv * (b.frac + move_f)
		var killed_now := _sweep_crush_enemies(b, b.pos, seg_end)
		b.pos = seg_end
		b.frac += move_f
		budget -= move_f
		b.position = pos_cells_to_local(b.pos)

		if killed_now > 0 and config.slide_stops_on_enemy:
			_settle_block_at(b, b.cell, true)
			return

		if b.frac >= 0.999999:
			b.cell = next_cell
			b.frac = 0.0
			b.pos = Vector2(b.cell)
			b.position = pos_cells_to_local(b.pos)

func _on_slide_impact(b: Block, next_cell: Vector2i, obstacle: int) -> void:
	if b.destroyed:
		return
	match obstacle:
		4:
			# Soft obstacle (player or hatching critter): stop cleanly without breaking anything.
			_settle_block_at(b, b.cell, true)
			b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
			GameConfig.play_sfx_named("BUMP", {"volume_db": -5.0, "pitch": 1.1})
		1:
			# WALL / boundary impact.
			if config.shatter_on_wall_impact:
				_destroy_block_entity(b, "wall_impact")
			else:
				_settle_block_at(b, b.cell, true)
				b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
				GameConfig.play_sfx_named("BUMP", {"volume_db": -3.0, "pitch": 0.85})
		2:
			if not has_block_at(next_cell):
				_settle_block_at(b, b.cell, true)
				return
			var other: Block = blocks[next_cell]
			var dir_v := Vector2(b.slide_dir)
			if other.kind == Block.Kind.DIAMOND:
				if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
					match config.block_impact_mode:
						LevelConfig.BlockImpactMode.STOP:
							other.trigger_recoil(dir_v)
							GameConfig.play_sfx_named("CLINK")
							_settle_block_at(b, b.cell, true)
						LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
							_destroy_block_entity(other, "block_impact")
							_settle_block_at(b, b.cell, true)
						LevelConfig.BlockImpactMode.BOTH_SHATTER:
							_destroy_block_entity(other, "mutual_impact")
							_destroy_block_entity(b, "mutual_impact")
							return
				else:
					# Indestructible diamond blocks stop sliding blocks!
					other.trigger_recoil(dir_v)
					GameConfig.play_sfx_named("CLINK")
					_settle_block_at(b, b.cell, true)
					if effects_enabled and GameConfig.fx() != null:
						GameConfig.fx().call("spawn_sparkle_puff", tile_to_world(next_cell), GameConfig.COLOR_GOLD_SHARD)
			else:
				# Stationary BLOCK impact — deterministic BlockImpactMode table.
				match config.block_impact_mode:
					LevelConfig.BlockImpactMode.STOP:
						if config.crack_blocks_on_impact:
							var br := other.apply_crack_damage(GameConfig.SLIDE_IMPACT_GRAZE_DAMAGE)  ## Impact graze.
							if br:
								_destroy_block_entity(other, "block_impact_cracked")
							else:
								other.queue_redraw()
								GameConfig.play_sfx_named("CRACK")
						other.trigger_recoil(dir_v)
						GameConfig.play_sfx_named("BUMP", {"pitch": 0.9})
						_settle_block_at(b, b.cell, true)
					LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
						_destroy_block_entity(other, "block_impact")
						_settle_block_at(b, b.cell, true)
					LevelConfig.BlockImpactMode.BOTH_SHATTER:
						_destroy_block_entity(other, "mutual_impact")
						_destroy_block_entity(b, "mutual_impact")
						return

func _settle_block_at(b: Block, stop_cell: Vector2i, evaluate_diamond: bool) -> void:
	if b.destroyed:
		return
	b.last_slide_crushes = b.crush_chain
	b.crush_chain = 0
	b.state = Block.BlockState.STATIONARY
	b.cell = stop_cell
	b.pos = Vector2(stop_cell)
	b.frac = 0.0
	b.slide_dir = Vector2i.ZERO
	sliding_blocks.erase(b)
	if has_block_at(stop_cell):
		# Extremely defensive: if occupied unexpectedly, nudge to nearest free cell.
		var alt := _nearest_free_block_cell(stop_cell)
		b.cell = alt
		b.pos = Vector2(alt)
		stop_cell = alt
	blocks[stop_cell] = b
	b.z_index = 5
	b.position = pos_cells_to_local(b.pos)
	b.queue_redraw()
	_bfs_dirty = true
	if b.kind == Block.Kind.DIAMOND and config.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS and evaluate_diamond:
		_check_diamond_alignment(b)

func _nearest_free_block_cell(origin: Vector2i) -> Vector2i:
	for r in range(0, maxi(width, height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if is_in_bounds(c) and not is_wall(c) and not has_block_at(c):
					return c
	return origin

func _sweep_crush_enemies(b: Block, seg_a: Vector2, seg_b: Vector2) -> int:
	var killed := 0
	for e in enemies.duplicate():
		if not is_instance_valid(e) or e.dead or not e.can_be_crushed():
			continue
		if _point_segment_distance(e.pos, seg_a, seg_b) <= GameConfig.SLIDE_HIT_RADIUS:
			b.crush_chain += 1
			var chain := b.crush_chain
			if e.crush():
				_eliminate_enemy(e, chain, b)
				killed += 1
	return killed

func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

## Angers the hive (angry faces, chew-ready). Anger is SHARED hive-wide: every
## live bee shares the same state (new spawns sync from bees_angry), and each
## angering event stacks +1 madness. It persists until
## enemies are reset on respawn / a new level loads — destroying blocks does
## NOT calm the bees. `e` may be null (wall kick with no live bee yet).
func anger_enemy(e: Enemy, cause: String) -> void:
	var newly := not bees_angry
	bees_angry = true
	bee_madness = mini(GameConfig.BEE_MAX_MADNESS, bee_madness + 1)
	for other in enemies:
		if is_instance_valid(other) and not other.dead:
			other.angry = true
			other.chew_cooldown = 0.0
			other.no_path_timer = 0.0
	if not newly:
		return
	if e != null and is_instance_valid(e) and effects_enabled and GameConfig.fx() != null:
		GameConfig.fx().call("spawn_sparkle_puff", pos_cells_to_world(e.pos), Color("ff7a3c"))
	var cell_dbg := [e.cell.x, e.cell.y] if e != null and is_instance_valid(e) else [-1, -1]
	_emit_telemetry("bee_angered", {"cause": cause, "cell": cell_dbg, "madness": bee_madness})

## Anger eligibility: alive, hatched, not stunned, not already angry.
func _is_anger_eligible(e: Enemy) -> bool:
	return is_instance_valid(e) and not e.dead and not e.angry and e.state != Enemy.State.SPAWNING and e.state != Enemy.State.STUNNED

## Picks a random remaining eligible bee and angers it. Deterministic via board.rng.
func _anger_random_bee(cause: String) -> bool:
	var candidates: Array[Enemy] = []
	for e in enemies:
		if _is_anger_eligible(e):
			candidates.append(e)
	if candidates.is_empty():
		return false
	var chosen: Enemy = candidates[rng.randi_range(0, candidates.size() - 1)]
	anger_enemy(chosen, cause)
	return true

func _eliminate_enemy(e: Enemy, chain: int, _b: Block) -> void:
	enemies.erase(e)
	var world_p := pos_cells_to_world(e.pos)
	var pts := config.get_combo_points(chain)
	round_crush_points += pts
	round_enemies_crushed += 1
	eliminated_count += 1
	round_best_chain = maxi(round_best_chain, chain)

	var gm = GameConfig.gm()
	if gm != null:
		gm.set("total_enemies_crushed", int(gm.get("total_enemies_crushed")) + 1)
		gm.set("best_chain_run", maxi(int(gm.get("best_chain_run")), chain))
		gm.call("add_score", pts)

	var label := "+%d" % pts
	if chain >= 2:
		label = "x%d CRUSH! +%d" % [chain, pts]
	var text_col := GameConfig.COLOR_HUD_GOLD if chain >= 2 else GameConfig.COLOR_HUD_CREAM
	if effects_enabled:
		var fx = GameConfig.fx()
		if fx != null:
			fx.call("spawn_crush_burst", world_p, e.body_color, chain)
			fx.call("spawn_score_text", world_p, label, text_col, 23 if chain >= 2 else 20)

	GameConfig.play_sfx_named("SQUISH", {"pitch": clampf(1.0 + float(chain - 1) * 0.13, 1.0, 1.85)})
	GameConfig.request_shake(GameConfig.SHAKE_ENEMY_CRUSH + float(chain - 1) * GameConfig.SHAKE_COMBO_STEP)
	if chain >= 2 and gm != null:
		var stop := minf(GameConfig.HIT_STOP_MAX, float(chain - 1) * GameConfig.HIT_STOP_PER_EXTRA_KILL)
		gm.call("request_hit_stop", stop)

	# Crushes pull reinforcements in promptly (capped by hatch_after_crush_delay).
	_spawn_timer = minf(_spawn_timer, config.hatch_after_crush_delay)

	# Squishing a bee may anger a remaining bee (20% chance, seeded).
	if rng.randf() < GameConfig.SQUISH_ANGER_CHANCE:
		_anger_random_bee("squish")
	_retire_node(e)
	emit_signal("combo_achieved", chain, pts, world_p)
	emit_signal("score_event", pts, "crush", world_p)
	_emit_telemetry("enemy_crushed", {"chain": chain, "points": pts, "remaining": enemies_remaining()})

func _destroy_block_entity(b: Block, cause: String) -> void:
	if b == null or b.destroyed:
		return
	var bcell := b.cell
	var kind := b.kind
	if blocks.get(bcell) == b:
		blocks.erase(bcell)
	sliding_blocks.erase(b)
	pushed_blocks.erase(b)
	b.destroyed = true
	b.state = Block.BlockState.SHATTERED
	b.hatch_locked = false
	b.visible = false

	var world_p := tile_to_world(bcell)
	var is_player_shatter := cause in ["backed_crush", "diamond_bonus"]
	if cause not in ["enemy_dig", "hatch_burst", "respawn_clear"] and kind == Block.Kind.BLOCK:
		round_blocks_shattered += 1

	if kind == Block.Kind.BLOCK:
		if config.shatter_block_points > 0 and is_player_shatter:
			round_shatter_points += config.shatter_block_points
			var gm = GameConfig.gm()
			if gm != null:
				gm.call("add_score", config.shatter_block_points)
			emit_signal("score_event", config.shatter_block_points, "shatter", world_p)
		if effects_enabled and GameConfig.fx() != null:
			GameConfig.fx().call("spawn_block_shatter", world_p, true)
		GameConfig.play_sfx_named("SHATTER")
		GameConfig.request_shake(GameConfig.SHAKE_WALL_SHATTER)
	else:
		# Destructible HIGH_VALUE_SHATTER diamond.
		if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
			var pts := config.diamond_shatter_points
			round_diamond_points += pts
			var gm2 = GameConfig.gm()
			if gm2 != null:
				gm2.call("add_score", pts)
			if effects_enabled and GameConfig.fx() != null:
				GameConfig.fx().call("spawn_diamond_burst", world_p)
				GameConfig.fx().call("spawn_score_text", world_p, "DIAMOND +%d" % pts, GameConfig.COLOR_GOLD_SHARD, 22)
			GameConfig.play_sfx_named("DIAMOND")
			GameConfig.request_shake(GameConfig.SHAKE_DIAMOND)
			emit_signal("diamond_bonus", pts, world_p)
			emit_signal("score_event", pts, "diamond", world_p)

	_retire_node(b)
	_bfs_dirty = true
	emit_signal("block_shattered", bcell, cause)
	_emit_telemetry("block_shatter", {"cell": [bcell.x, bcell.y], "cause": cause})

func shatter_block_at(cell_pos: Vector2i, cause: String = "backed_crush", _award_points: bool = true) -> bool:
	if not has_block_at(cell_pos):
		return false
	var b: Block = blocks[cell_pos]
	if b.kind == Block.Kind.DIAMOND and config.diamond_behavior != LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		return false
	_destroy_block_entity(b, cause)
	return true

# ---------------------------------------------------------------------------
# Diamond alignment bonus
# ---------------------------------------------------------------------------

func _is_diamond_cell(c: Vector2i) -> bool:
	return has_block_at(c) and int((blocks[c] as Block).kind) == Block.Kind.DIAMOND

func _check_diamond_alignment(anchor: Block) -> void:
	if _diamond_bonus_awarded:
		return  ## Align-3 bonus pays out only once per level.
	var c := anchor.cell
	var qualifying_runs: Array = []
	for axis_dir in [Vector2i.RIGHT, Vector2i.DOWN]:
		var start_c := c
		while _is_diamond_cell(start_c - axis_dir):
			start_c -= axis_dir
		var run_cells: Array[Vector2i] = []
		var p := start_c
		while _is_diamond_cell(p):
			run_cells.append(p)
			p += axis_dir
		if run_cells.size() >= maxi(2, config.diamond_align_count):
			qualifying_runs.append(run_cells)

	if qualifying_runs.is_empty():
		return
	_diamond_bonus_awarded = true

	var total_pts := 0
	for run_arr in qualifying_runs:
		var cells_in_run: Array = run_arr
		total_pts += config.diamond_align_points
		round_diamond_bonuses += 1
		for dc in cells_in_run:
			if effects_enabled and GameConfig.fx() != null:
				GameConfig.fx().call("spawn_diamond_burst", tile_to_world(dc))

	round_diamond_points += total_pts
	var gm = GameConfig.gm()
	if gm != null:
		gm.call("add_score", total_pts)
		gm.set("diamond_bonuses_run", int(gm.get("diamond_bonuses_run")) + 1)
		if gm.has_signal("diamond_bonus_awarded"):
			gm.emit_signal("diamond_bonus_awarded", total_pts)

	# Classic Pengo diamond reward: stuns every active critter on the board.
	stun_enemies_around(c, 99, config.diamond_align_stun_duration, true)
	GameConfig.play_sfx_named("DIAMOND")
	GameConfig.request_shake(GameConfig.SHAKE_DIAMOND)
	if gm != null:
		gm.call("request_hit_stop", 0.06)
	var center_world := tile_to_world(c)
	if effects_enabled and GameConfig.fx() != null:
		GameConfig.fx().call("spawn_score_text", center_world, "DIAMOND BONUS! +%d" % total_pts, GameConfig.COLOR_GOLD_SHARD, 26)
	emit_signal("diamond_bonus", total_pts, center_world)
	emit_signal("score_event", total_pts, "diamond", center_world)
	_emit_telemetry("diamond_alignment", {"points": total_pts, "lines": qualifying_runs.size()})

func get_longest_diamond_run() -> int:
	var best := 0
	var visited_h: Dictionary = {}
	var visited_v: Dictionary = {}
	for k in blocks.keys():
		var c: Vector2i = k
		if not _is_diamond_cell(c):
			continue
		if not visited_h.has(c) and not _is_diamond_cell(c - Vector2i.RIGHT):
			var run := 0
			var p := c
			while _is_diamond_cell(p):
				visited_h[p] = true
				run += 1
				p += Vector2i.RIGHT
			best = maxi(best, run)
		if not visited_v.has(c) and not _is_diamond_cell(c - Vector2i.DOWN):
			var run_v := 0
			var pv := c
			while _is_diamond_cell(pv):
				visited_v[pv] = true
				run_v += 1
				pv += Vector2i.DOWN
			best = maxi(best, run_v)
	return best

# ---------------------------------------------------------------------------
# Stun & vibration helpers
# ---------------------------------------------------------------------------

func _is_stun_enabled() -> bool:
	if config == null or not config.stun_enabled:
		return false
	var gm = GameConfig.gm()
	if gm != null and not bool(gm.get("stun_enabled_global")):
		return false
	return true

## The player kicked/pecked the WALL facing it (either directly, or a block backed
## against it). ONLY the kicked section (top/bottom/left/right) of the wall
## visibly shakes, in a wave rippling outward from `impact_cell` along that side,
## and every bee NEXT TO THAT SECTION is stunned — period: no distance limit
## along the section, no stun-immunity grace. Bees next to other sections (or no
## wall) are unaffected; telegraphing (SPAWNING) bees cannot be stunned.
## Returns count.
## True if the bee touches a WALL belonging to the given section (TOP/BOTTOM/
## LEFT/RIGHT border side). For interior impacts (side == -1), the touched wall
## must be in the same contiguous run as the shake origin.
func is_bee_against_wall_section(e: Enemy, side: int) -> bool:
	if e == null or e.dead:
		return false
	var cells_to_check: Array[Vector2i] = [e.cell, Vector2i(roundi(e.pos.x), roundi(e.pos.y))]
	for c in cells_to_check:
		for d in GameConfig.DIRS:
			var nc := c + d
			if not is_wall(nc):
				continue
			if side >= 0:
				if _cell_on_wall_side(nc, side):
					return true
			elif _is_in_same_wall_run(nc):
				return true
	return false

func trigger_wall_vibration(impact_cell: Vector2i) -> int:
	_wall_shake_origin = impact_cell
	_wall_shake_side = _wall_side_of(impact_cell)
	_wall_shake_elapsed = 0.0
	_wall_shake_time_left = GameConfig.WALL_SHAKE_DURATION
	queue_redraw()
	var count := 0
	if _is_stun_enabled():
		count = stun_enemies_around(impact_cell, 99, config.stun_duration, true, false, _wall_shake_side)
		GameConfig.request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.5)
	# RISK: kicking the wall has a 10% chance to add a bee to the quota.
	if rng.randf() < GameConfig.WALL_KICK_QUOTA_RISK_CHANCE:
		var bonus_bees := mini(GameConfig.WALL_KICK_BONUS_BEES, GameConfig.MAX_QUOTA_BEES - quota_total)
		if bonus_bees > 0:
			quota_total += bonus_bees  # quota never exceeds 16
			pending_spawn_budget += bonus_bees
			if effects_enabled and GameConfig.fx() != null:
				GameConfig.fx().call("spawn_score_text", tile_to_world(impact_cell) + Vector2(0, -cell_size * 1.6), "MORE BEES! +%d" % bonus_bees, GameConfig.COLOR_HUD_RED, 19)
			_emit_telemetry("wall_kick_quota_risk", {"cell": [impact_cell.x, impact_cell.y], "quota": quota_total})
	# Kicking the wall also makes the bees mad (shared hive anger, stacks madness).
	var any_bee: Enemy = null
	for e in enemies:
		if is_instance_valid(e) and not e.dead:
			any_bee = e
			break
	anger_enemy(any_bee, "wall_kick")
	_emit_telemetry("wall_vibration", {"cell": [impact_cell.x, impact_cell.y], "stunned": count})
	return count

## Which border side a wall cell belongs to (TOP/BOTTOM/LEFT/RIGHT), or -1 for
## interior (non-border) wall cells.
func _wall_side_of(cell: Vector2i) -> int:
	if cell.y == 0:
		return WALL_SIDE_TOP
	if cell.y == height - 1:
		return WALL_SIDE_BOTTOM
	if cell.x == 0:
		return WALL_SIDE_LEFT
	if cell.x == width - 1:
		return WALL_SIDE_RIGHT
	return -1

## True if `cell` lies on the given border side (corners count for both edges).
func _cell_on_wall_side(cell: Vector2i, side: int) -> bool:
	match side:
		WALL_SIDE_TOP:
			return cell.y == 0
		WALL_SIDE_BOTTOM:
			return cell.y == height - 1
		WALL_SIDE_LEFT:
			return cell.x == 0
		WALL_SIDE_RIGHT:
			return cell.x == width - 1
	return false

## Interior impacts: true if `cell` is in the same contiguous straight wall run
## (shared row or column with no gaps) as the shake origin.
func _is_in_same_wall_run(cell: Vector2i) -> bool:
	if cell == _wall_shake_origin:
		return true
	if cell.y == _wall_shake_origin.y:
		var step_x := signi(cell.x - _wall_shake_origin.x)
		var c := _wall_shake_origin
		while c.x != cell.x:
			c.x += step_x
			if not is_in_bounds(c) or _walls[c.y * width + c.x] != 1:
				return false
		return true
	if cell.x == _wall_shake_origin.x:
		var step_y := signi(cell.y - _wall_shake_origin.y)
		var c2 := _wall_shake_origin
		while c2.y != cell.y:
			c2.y += step_y
			if not is_in_bounds(c2) or _walls[c2.y * width + c2.x] != 1:
				return false
		return true
	return false

## Per-cell wall-shake offset while a vibration wave is active. ONLY the kicked
## side shakes: a damped wave travels outward from the impact point along that
## side (cells shake along the side's outward normal). All other edges — and,
## for interior impacts, walls outside the impact run — stay perfectly still.
func _wall_shake_offset(cell: Vector2i) -> Vector2:
	if _wall_shake_time_left <= 0.0:
		return Vector2.ZERO
	var env := clampf(_wall_shake_time_left / GameConfig.WALL_SHAKE_DURATION, 0.0, 1.0)
	if _wall_shake_side >= 0:
		if not _cell_on_wall_side(cell, _wall_shake_side):
			return Vector2.ZERO
		var along := absi(cell.x - _wall_shake_origin.x) if (_wall_shake_side == WALL_SIDE_TOP or _wall_shake_side == WALL_SIDE_BOTTOM) else absi(cell.y - _wall_shake_origin.y)
		var normal := Vector2(0, -1)
		match _wall_shake_side:
			WALL_SIDE_BOTTOM:
				normal = Vector2(0, 1)
			WALL_SIDE_LEFT:
				normal = Vector2(-1, 0)
			WALL_SIDE_RIGHT:
				normal = Vector2(1, 0)
		return normal * sin(_wall_shake_elapsed * 30.0 - float(along) * 2.6) * 6.0 * env
	# Interior wall impact: shake only the contiguous wall run through the origin.
	if not _is_in_same_wall_run(cell):
		return Vector2.ZERO
	var delta := Vector2(cell - _wall_shake_origin)
	var dist := delta.length()
	var dirv := delta / dist if dist > 0.01 else Vector2(1, 0)
	return dirv * sin(_wall_shake_elapsed * 30.0 - dist * 2.6) * 6.0 * env

func is_bee_against_wall(e: Enemy) -> bool:
	if e == null or e.dead:
		return false
	var cells_to_check: Array[Vector2i] = [e.cell, Vector2i(roundi(e.pos.x), roundi(e.pos.y))]
	for c in cells_to_check:
		for d in GameConfig.DIRS:
			if is_wall(c + d):
				return true
	return false

func stun_enemies_around(center_cell: Vector2i, radius_cells: int, duration: float, ignore_immunity: bool, require_against_wall: bool = false, wall_section: int = 99) -> int:
	var count := 0
	for e in enemies.duplicate():
		if not is_instance_valid(e) or e.dead:
			continue
		if wall_section == 99:
			if require_against_wall and not is_bee_against_wall(e):
				continue
		elif not is_bee_against_wall_section(e, wall_section):
			continue  # Section-scoped wall stun: only bees next to the kicked section.
		var dx_c := absi(e.cell.x - center_cell.x) + absi(e.cell.y - center_cell.y)
		var dx_p := int(ceil(absf(e.pos.x - float(center_cell.x)) + absf(e.pos.y - float(center_cell.y))))
		if mini(dx_c, dx_p) <= radius_cells:
			if e.apply_stun(duration, ignore_immunity):
				count += 1
				if effects_enabled and GameConfig.fx() != null:
					GameConfig.fx().call("spawn_sparkle_puff", pos_cells_to_world(e.pos), GameConfig.COLOR_GOLD_SHARD)
	if count > 0:
		GameConfig.play_sfx_named("STUN")
		if effects_enabled and GameConfig.fx() != null:
			GameConfig.fx().call("spawn_score_text", tile_to_world(center_cell) + Vector2(0, -cell_size * 1.05), "STUN!" if count == 1 else "STUN x%d!" % count, GameConfig.COLOR_HUD_ACCENT, 19)
		emit_signal("enemy_stunned_event", count, center_cell)
	return count

# ---------------------------------------------------------------------------
# Reinforcements & hatching
# ---------------------------------------------------------------------------

func start_reinforcement_now() -> bool:
	if config == null or round_over or victory_pending or game_over_active:
		return false
	if pending_spawn_budget <= 0:
		return false
	var info := _pick_spawn_cell()
	var sc: Vector2i = info["cell"] as Vector2i
	if sc == Vector2i(-1, -1):
		return false
	var blk = info["block"]
	if blk != null and is_instance_valid(blk):
		blk.hatch_locked = true
		blk.hatch_progress = 0.0
		blk.queue_redraw()
	pending_spawn_budget -= 1
	var e := _spawn_enemy_at(sc, config.spawn_telegraph_duration, blk)
	_spawn_timer = config.hatch_interval
	GameConfig.play_sfx_named("HATCH")
	if effects_enabled and GameConfig.fx() != null:
		GameConfig.fx().call("spawn_telegraph_ring", tile_to_world(sc), cell_size * 0.5, GameConfig.COLOR_HUD_GOLD, 0.6)
	_emit_telemetry("hatch_start", {"cell": [sc.x, sc.y], "pending_left": pending_spawn_budget})
	return e != null

func _pick_spawn_cell() -> Dictionary:
	_compact_enemies()
	var spawning_cells: Dictionary = {}
	for e in enemies:
		if e.state == Enemy.State.SPAWNING:
			spawning_cells[e.cell] = true

	# Stage A: designated hatch cells with living BLOCK or empty hatch pad.
	var h_candidates := _shuffled_vec2i(hatch_cells)
	for hc in h_candidates:
		if not _is_valid_hatch_target(hc, spawning_cells):
			continue
		if has_block_at(hc):
			var blk: Block = blocks[hc]
			if blk.kind == Block.Kind.BLOCK and not blk.hatch_locked:
				return {"cell": hc, "block": blk}
		elif can_enemy_enter(hc):
			return {"cell": hc, "block": null}

	# Stage B: preferred E spawn cells on open floor.
	var e_candidates := _shuffled_vec2i(enemy_spawn_cells)
	for ec in e_candidates:
		if _is_valid_open_spawn(ec, spawning_cells):
			return {"cell": ec, "block": null}

	# Stage C: any walkable cell in player's reachable component.
	var reachable := _reachable_floor_cells()
	var avail: Array[Vector2i] = []
	for rc in reachable:
		if _is_valid_open_spawn(rc, spawning_cells):
			avail.append(rc)
	if not avail.is_empty():
		avail.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
		return {"cell": avail[rng.randi_range(0, avail.size() - 1)], "block": null}

	# Ultimate fallback: any non-wall interior floor cell (digging/relocate guarantees escape).
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var c := Vector2i(x, y)
			if not is_wall(c) and not has_block_at(c) and c != player_spawn and not spawning_cells.has(c):
				return {"cell": c, "block": null}
	return {"cell": player_spawn, "block": null}

func _is_valid_hatch_target(hc: Vector2i, spawning_cells: Dictionary) -> bool:
	if not is_in_bounds(hc) or is_wall(hc) or spawning_cells.has(hc):
		return false
	if player != null and (player.get_reference_cell() == hc or Vector2(player.pos).distance_to(Vector2(hc)) < 1.3):
		return false
	if _near_sliding_block(hc):
		return false
	# Ensure hatched enemy will not be permanently sealed by permanent WALLs alone.
	var open_adj := 0
	for d in GameConfig.DIRS:
		if not is_wall(hc + d):
			open_adj += 1
	return open_adj > 0

func _is_valid_open_spawn(c: Vector2i, spawning_cells: Dictionary) -> bool:
	if not can_enemy_enter(c) or spawning_cells.has(c):
		return false
	if player != null and (player.get_reference_cell() == c or Vector2(player.pos).distance_to(Vector2(c)) < 1.3):
		return false
	if _near_sliding_block(c):
		return false
	return true

func _near_sliding_block(c: Vector2i) -> bool:
	for b in sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and Vector2(b.pos).distance_to(Vector2(c)) < 1.1:
			return true
	return false

func _shuffled_vec2i(src: Array[Vector2i]) -> Array[Vector2i]:
	var arr := src.duplicate()
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr

func spawn_puff_at_cell(c: Vector2i, col: Color) -> void:
	if not effects_enabled:
		return
	var fx = GameConfig.fx()
	if fx != null:
		fx.call("spawn_sparkle_puff", tile_to_world(c), col)

func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	var cells := _reachable_floor_cells()
	var best := Vector2i(-1, -1)
	var best_score := -INF
	for c in cells:
		if not can_enemy_enter(c):
			continue
		if player != null and Vector2(player.pos).distance_to(Vector2(c)) < 2.0:
			continue
		var score := 0.0
		if prefer_edge:
			score = -float(_min_dist_to_spawn_markers(c)) + float(abs(c.x - width / 2)) * 0.5
		else:
			score = float(-abs(c.x - width / 2) - abs(c.y - height / 2))
		score += rng.randf_range(0.0, 2.0)
		if score > best_score:
			best_score = score
			best = c
	return best

func _min_dist_to_spawn_markers(c: Vector2i) -> int:
	var best := 99
	for hc in hatch_cells:
		best = mini(best, absi(c.x - hc.x) + absi(c.y - hc.y))
	for ec in enemy_spawn_cells:
		best = mini(best, absi(c.x - ec.x) + absi(c.y - ec.y))
	return best

# ---------------------------------------------------------------------------
# BFS navigation field (enemy chase steering & reachability proofs)
# ---------------------------------------------------------------------------

func get_player_bfs_distances() -> Dictionary:
	if player == null:
		return {}
	var ref := player.get_reference_cell()
	if _bfs_dirty or ref != _bfs_player_cell:
		_bfs_cache = _compute_bfs_from(ref)
		_bfs_player_cell = ref
		_bfs_dirty = false
	return _bfs_cache

func _compute_bfs_from(start: Vector2i) -> Dictionary:
	var dist: Dictionary = {}
	if not is_in_bounds(start):
		return dist
	var queue: Array[Vector2i] = [start]
	dist[start] = 0
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var dcur := int(dist[cur])
		for d in GameConfig.DIRS:
			var np := cur + d
			if dist.has(np):
				continue
			if not is_in_bounds(np) or is_wall(np) or has_block_at(np):
				continue
			dist[np] = dcur + 1
			queue.append(np)
	return dist

## BFS distances from the player treating hatch BLOCK cells as passable.
## Level generation connectivity treats H cells as passable (they burst open),
## so pockets reachable only through an unhatched H block DO have a path for
## anger purposes — without this, bees hatching in such pockets falsely anger
## the hive ~2s after every level start. Movement/steering still uses the
## solid-block BFS above. Cache mirrors _bfs_dirty (not cleared here).
func get_player_bfs_distances_hatch_passable() -> Dictionary:
	if player == null:
		return {}
	var ref := player.get_reference_cell()
	# Keyed on the BFS version (bumped whenever _bfs_dirty is set) rather than
	# _bfs_dirty itself: the shared dirty flag is only cleared by the normal
	# BFS, so keying on it directly recomputed this BFS every call during
	# patrol-heavy stretches (per bee, per tick) — the first-seconds FPS lag.
	if ref != _bfs_hatch_player_cell or _bfs_version != _bfs_hatch_version:
		_bfs_hatch_cache = _compute_bfs_hatch_from(ref)
		_bfs_hatch_player_cell = ref
		_bfs_hatch_version = _bfs_version
	return _bfs_hatch_cache

func _compute_bfs_hatch_from(start: Vector2i) -> Dictionary:
	var dist: Dictionary = {}
	if not is_in_bounds(start):
		return dist
	var queue: Array[Vector2i] = [start]
	dist[start] = 0
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var dcur := int(dist[cur])
		for d in GameConfig.DIRS:
			var np := cur + d
			if dist.has(np):
				continue
			if not is_in_bounds(np) or is_wall(np):
				continue
			if has_block_at(np) and not hatch_cells.has(np):
				continue
			dist[np] = dcur + 1
			queue.append(np)
	return dist

func _reachable_floor_cells() -> Array[Vector2i]:
	var bfs := get_player_bfs_distances()
	var out: Array[Vector2i] = []
	for k in bfs.keys():
		out.append(k as Vector2i)
	out.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	return out

# ---------------------------------------------------------------------------
# Player death, respawn, round clear & game over
# ---------------------------------------------------------------------------

func _get_gm_lives() -> int:
	var gm = GameConfig.gm()
	if gm != null:
		return int(gm.get("lives"))
	return _local_lives

## When a slow-pushed block touches a bee, the bee is ALWAYS shoved away:
## first BACKWARDS relative to the bee's own facing; if that cell is not empty,
## away from the block along the push direction. Only when there is NO empty
## space to go (both destinations blocked) is the bee squished (same
## points/VFX as a block crush). Telegraphing (SPAWNING) bees are shoved when
## possible but never squished (they cannot be crushed yet).
func _resolve_slow_push_bees() -> void:
	if config == null:
		_just_finished_pushes.clear()
		return
	for b in pushed_blocks.duplicate():
		if b == null or not is_instance_valid(b) or b.destroyed:
			continue
		_resolve_block_bees(b, b.push_dir)
	# Blocks whose push FINISHED this tick left pushed_blocks during the player
	# step, before this resolution ran — resolve them too, or a bee entering
	# their destination cell perpendicularly this very tick slips through.
	for entry in _just_finished_pushes.duplicate():
		var fb: Block = entry.get("block") as Block
		if fb != null and is_instance_valid(fb) and not fb.destroyed:
			_resolve_block_bees(fb, entry.get("dir") as Vector2i)
	_just_finished_pushes.clear()
	_resolve_overlapping_bees()

func _resolve_block_bees(b: Block, push_dir: Vector2i) -> void:
	var bpos := Vector2(b.pos)
	var pdir := Vector2(push_dir)
	for e in enemies.duplicate():
		if not is_instance_valid(e) or e.dead:
			continue
		if e.knockback_timer > 0.0:
			continue  # Already mid-shove from this contact (escapes ahead of the block).
		if Vector2(e.pos).distance_to(bpos) > 0.90:
			continue
		# Only shove bees in front of the block (not trailing behind it).
		if (Vector2(e.pos) - bpos).dot(pdir) < -0.05:
			continue
		_displace_or_crush_bee(e, b, push_dir)

## Sweep for bees that ended up INSIDE a stationary block (e.g. entered the cell
## perpendicularly mid-step before the block settled there, or finished a step
## onto it). Enemy movement never re-validates a mid-step destination, so
## without this the bee would fly through the block and sting the player.
## Applies the same push-bee rules: shove out (backwards vs facing, else away),
## or squish when there is nowhere empty to go.
func _resolve_overlapping_bees() -> void:
	for e in enemies.duplicate():
		if not is_instance_valid(e) or e.dead or e.knockback_timer > 0.0:
			continue
		if e.state == Enemy.State.SPAWNING:
			continue
		var anchor := Vector2i(roundi(e.pos.x), roundi(e.pos.y))
		if not blocks.has(anchor):
			continue
		var b: Block = blocks[anchor]
		if b == null or not is_instance_valid(b) or b.destroyed:
			continue
		_displace_or_crush_bee(e, b, Vector2i.ZERO)

## Shared push-bee rule for one bee against one block: shove the bee away —
## first BACKWARDS relative to its facing, else away from the block along
## `fallback_dir` — if that cell is empty; otherwise squish it (when crushable).
func _displace_or_crush_bee(e: Enemy, b: Block, fallback_dir: Vector2i) -> void:
	# Anchor to the bee's nearest cell so mid-step bees are shoved from the cell they occupy.
	var anchor: Vector2i = Vector2i(roundi(e.pos.x), roundi(e.pos.y))
	var back_dir: Vector2i = -e.facing
	if back_dir == Vector2i.ZERO:
		back_dir = -fallback_dir if fallback_dir != Vector2i.ZERO else -e.last_move_dir
	var candidates: Array[Vector2i] = []
	if back_dir != Vector2i.ZERO:
		candidates.append(back_dir)
	if fallback_dir != Vector2i.ZERO and not candidates.has(fallback_dir):
		candidates.append(fallback_dir)  # Fallback: directly away from the block.
	var shoved := false
	for cand_dir in candidates:
		var bee_dest: Vector2i = anchor + cand_dir
		if _is_empty_space_for_bee(bee_dest, b, e):
			var from_c: Vector2i = e.cell
			e.apply_knockback_to(bee_dest, 0.14)
			GameConfig.play_sfx_named("BUMP", {"volume_db": -5.0, "pitch": 1.15})
			_emit_telemetry("push_bee_shoved", {"from": [from_c.x, from_c.y], "to": [bee_dest.x, bee_dest.y]})
			shoved = true
			break
	if not shoved and e.can_be_crushed():
		# No empty space anywhere for the bee to go -> squished.
		if e.crush():
			_eliminate_enemy(e, 1, null)
			_emit_telemetry("push_bee_squished", {"points": config.get_combo_points(1)})

func _is_empty_space_for_bee(c: Vector2i, pushing_block: Block, ignore_bee: Enemy = null) -> bool:
	if not is_in_bounds(c) or is_wall(c) or has_block_at(c):
		return false
	if is_sliding_at(c) or is_pushed_block_near(c):
		return false
	if pushing_block != null and Vector2(pushing_block.pos).distance_to(Vector2(c)) < 0.85:
		return false
	if player != null and (player.get_reference_cell() == c or Vector2(player.pos).distance_to(Vector2(c)) < 0.7):
		return false
	# Another bee already occupying the destination counts as no empty space.
	for other in enemies:
		if other == ignore_bee or other == null or not is_instance_valid(other) or other.dead:
			continue
		if Vector2(other.pos).distance_to(Vector2(c)) < 0.6:
			return false
	return true

func _check_stunned_squish() -> void:
	if player == null or player.dying or player.dead:
		return
	for e in enemies.duplicate():
		if not is_instance_valid(e) or e.dead or e.state != Enemy.State.STUNNED:
			continue
		if _point_segment_distance(e.pos, _player_prev_pos, player.pos) <= GameConfig.STUNNED_SQUISH_RADIUS:
			if e.crush():
				# Same scoring, VFX, SFX and combo signal path as a block squish (chain = 1).
				_eliminate_enemy(e, 1, null)
				_emit_telemetry("stunned_squish", {"points": config.get_combo_points(1), "remaining": enemies_remaining()})

func _handle_player_hit() -> void:
	if player_dying or round_over or game_over_active or victory_pending:
		return
	player_dying = true
	round_time = 0.0  # Losing a life resets the seconds timer (and its anger-roll clock).
	_anger_last_second = 0
	_death_timer = GameConfig.RESPAWN_DELAY
	_death_game_over_fired = false
	if player != null:
		player.start_death_anim()

	var lives_left := _local_lives - 1
	var gm = GameConfig.gm()
	if gm != null:
		lives_left = int(gm.call("lose_life"))
	_local_lives = maxi(0, lives_left)

	if effects_enabled and GameConfig.fx() != null:
		var ppos = pos_cells_to_world(player.pos) if player != null else tile_to_world(player_spawn)
		GameConfig.fx().call("spawn_crush_burst", ppos, GameConfig.COLOR_PANGO_GREEN, 2)
	GameConfig.play_sfx_named("PLAYER_HIT")
	GameConfig.request_shake(GameConfig.SHAKE_PLAYER_HIT)
	if gm != null:
		gm.call("request_hit_stop", 0.09)
	emit_signal("player_hit_started", _local_lives)
	_emit_telemetry("player_hit", {"lives": _local_lives})

func _resolve_death_end() -> void:
	if _get_gm_lives() <= 0:
		round_time = 0.0  # Ending the game on game over leaves the timer at 0.
		game_over_active = true
		_update_slide_audio()
		var gm = GameConfig.gm()
		if gm != null:
			gm.call("game_over")
		emit_signal("game_over_triggered")
		_emit_telemetry("game_over", {})
		return
	_respawn_after_hit()

func _respawn_after_hit() -> void:
	# Respawn resets the shared hive anger/madness.
	_just_finished_pushes.clear()
	bees_angry = false
	bee_madness = 0
	for e in enemies:
		if is_instance_valid(e):
			e.angry = false
	var safe := player_spawn
	if is_wall(safe):
		safe = find_reachable_floor_cell(false)
		if safe == Vector2i(-1, -1):
			safe = player_spawn
	elif has_block_at(safe):
		if has_block_at(safe) and (blocks[safe] as Block).kind == Block.Kind.BLOCK:
			_destroy_block_entity(blocks[safe], "respawn_clear")
		if has_block_at(safe):
			safe = _nearest_walkable_cell(safe)

	# Clear any enemy currently sitting on the respawn point by relocating/resetting.
	if config.reset_enemies_on_respawn:
		var used_cells: Dictionary = {safe: true}
		for e in enemies.duplicate():
			if not is_instance_valid(e) or e.dead:
				continue
			var target = e.home_cell
			if not can_enemy_enter(target) or used_cells.has(target) or Vector2(target).distance_to(Vector2(safe)) < 1.5:
				target = _nearest_free_enemy_cell(target if is_in_bounds(target) else safe, used_cells, safe)
			used_cells[target] = true
			e.reset_to_spawn(target, minf(0.8, config.spawn_telegraph_duration))
	else:
		for e in enemies:
			if is_instance_valid(e) and not e.dead:
				if Vector2(e.pos).distance_to(Vector2(safe)) <= GameConfig.RESPAWN_STUN_RADIUS:
					e.apply_stun(GameConfig.RESPAWN_STUN_DURATION, true)

	# Top up grace invulnerability.
	player.reset_for_spawn(safe, config.spawn_invuln_duration)
	player_dying = false
	_death_timer = 0.0
	_spawn_timer = maxf(_spawn_timer, 1.0)
	_bfs_dirty = true
	_update_slide_audio()
	if effects_enabled and GameConfig.fx() != null:
		GameConfig.fx().call("spawn_diamond_burst", tile_to_world(safe))
	emit_signal("player_respawned")
	_emit_telemetry("player_respawned", {"lives": _get_gm_lives()})

func _nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	for r in range(0, maxi(width, height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if is_walkable_for_player(c):
					return c
	return player_spawn

func _nearest_free_enemy_cell(origin: Vector2i, used_cells: Dictionary, avoid: Vector2i) -> Vector2i:
	for r in range(0, maxi(width, height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if can_enemy_enter(c) and not used_cells.has(c) and c != avoid and Vector2(c).distance_to(Vector2(avoid)) >= 1.5:
					return c
	return origin

func _emit_round_cleared() -> void:
	if round_over:
		return
	round_over = true
	_update_slide_audio()

	var clear_bonus := config.round_clear_base_bonus
	var raw_time_bonus := maxi(0, int((config.par_time_seconds - round_time))) * config.time_bonus_per_second
	var time_bonus := (raw_time_bonus / 10) * 10
	var total_bonus := clear_bonus + time_bonus

	var gm = GameConfig.gm()
	var score_before := int(gm.get("score")) if gm != null else 0
	if gm != null and total_bonus > 0:
		gm.call("add_score", total_bonus)

	var summary := {
		"round": config.round_number,
		"round_name": config.display_name,
		"round_time": round_time,
		"enemies_crushed": round_enemies_crushed,
		"quota": quota_total,
		"crush_points": round_crush_points,
		"shatter_points": round_shatter_points,
		"diamond_points": round_diamond_points,
		"diamond_bonuses": round_diamond_bonuses,
		"best_chain": round_best_chain,
		"blocks_shattered": round_blocks_shattered,
		"clear_bonus": clear_bonus,
		"time_bonus": time_bonus,
		"total_bonus": total_bonus,
		"score_before_bonus": score_before,
		"score_after_bonus": score_before + total_bonus if gm != null else total_bonus,
	}
	if gm != null:
		gm.call("round_clear", summary)
	emit_signal("round_cleared", summary)
	_emit_telemetry("round_cleared", {"round": config.round_number, "total_bonus": total_bonus})

func _update_slide_audio() -> void:
	var sm = GameConfig.sound()
	if sm == null:
		return
	if sliding_blocks.size() > 0 and not (round_over or game_over_active):
		var intensity := clampf(float(sliding_blocks.size()) * 0.45, 0.3, 1.0)
		sm.call("set_slide_active", true, intensity)
	else:
		sm.call("stop_slide")

func _award_score(points: int, reason: String, world_pos: Vector2) -> void:
	if points <= 0:
		return
	var gm = GameConfig.gm()
	if gm != null:
		gm.call("add_score", points)
	emit_signal("score_event", points, reason, world_pos)

func _retire_node(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.queue_free()

func _emit_telemetry(kind: String, data: Dictionary) -> void:
	emit_signal("board_event", kind, data)
	var gm = GameConfig.gm()
	if gm != null and bool(gm.get("debug_hud")):
		var entry: Dictionary = {"t": Time.get_ticks_msec() / 1000.0, "source": "grid_board", "kind": kind}
		for k in data:
			entry[k] = data[k]
		print("[DLog] ", JSON.stringify(entry))

# ---------------------------------------------------------------------------
# Static floor & green hatched border drawing (matches Pango micro border homage)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if _walls.is_empty() or _walls.size() != width * height:
		return
	var cs := cell_size
	var total_px := Vector2(width, height) * cs

	# Dark floor slab + soft drop border shadow.
	draw_rect(Rect2(Vector2(-4, -4), total_px + Vector2(8, 8)), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(Vector2.ZERO, total_px), GameConfig.COLOR_FLOOR)

	# Subtle grid lines & lane intersection dots.
	for x in range(1, width):
		draw_line(Vector2(x * cs, cs), Vector2(x * cs, total_px.y - cs), GameConfig.COLOR_GRID_LINE, 1.0)
	for y in range(1, height):
		draw_line(Vector2(cs, y * cs), Vector2(total_px.x - cs, y * cs), GameConfig.COLOR_GRID_LINE, 1.0)
	for y in range(2, height - 1, 2):
		for x in range(2, width - 1, 2):
			draw_rect(Rect2(Vector2(x * cs - 1, y * cs - 1), Vector2(2, 2)), GameConfig.COLOR_GRID_DOT)

	# Hatch spawn vent reticle on floor (crisp cyan-gold corner ticks, no fill hiding blocks).
	for hc in hatch_cells:
		var pad := Rect2(Vector2(hc.x * cs + 2, hc.y * cs + 2), Vector2(cs - 4, cs - 4))
		var tick := 8.0
		var col := Color(1.0, 0.82, 0.3, 0.42)
		for corner in [pad.position, Vector2(pad.end.x, pad.position.y), Vector2(pad.position.x, pad.end.y), pad.end]:
			var sx := 1.0 if corner.x == pad.position.x else -1.0
			var sy := 1.0 if corner.y == pad.position.y else -1.0
			draw_line(corner, corner + Vector2(sx * tick, 0), col, 2.0, true)
			draw_line(corner, corner + Vector2(0, sy * tick), col, 2.0, true)

	# WALL cells with Pango.jpg-style mint green pinstripes. While a wall
	# vibration wave is active each cell offsets along the traveling wave.
	for y in range(height):
		for x in range(width):
			if _walls[y * width + x] != 1:
				continue
			var cell_rect := Rect2(Vector2(x * cs, y * cs), Vector2(cs, cs))
			var shake_off := _wall_shake_offset(Vector2i(x, y))
			if shake_off != Vector2.ZERO:
				cell_rect = cell_rect.grow(3.0)  # keep seams overlapped while offset
				cell_rect.position += shake_off
			_draw_pinstripe_border_cell(cell_rect, x == 0 or x == width - 1)

	# Crisp bright inner frame edge & outer dark bevel.
	var inner_rect := Rect2(Vector2(cs, cs), Vector2(width - 2, height - 2) * cs)
	draw_rect(inner_rect, GameConfig.COLOR_BORDER_EDGE, false, 2.5)
	draw_rect(Rect2(Vector2(-2, -2), total_px + Vector2(4, 4)), GameConfig.COLOR_BORDER_DARK, false, 2.0)

func _draw_pinstripe_border_cell(rect: Rect2, vertical_stripes: bool) -> void:
	draw_rect(rect, GameConfig.COLOR_BORDER_LIGHT)
	var spacing := 8.0
	var col := GameConfig.COLOR_BORDER_GREEN
	# Stripes are positioned relative to THIS cell (not a global grid) so the
	# wall wave-shake offset visibly ripples the pinstripes along the wall.
	if vertical_stripes:
		var x := rect.position.x + spacing * 0.5
		while x < rect.end.x - 1.0:
			draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), col, 3.2, false)
			x += spacing
	else:
		var y := rect.position.y + spacing * 0.5
		while y < rect.end.y - 1.0:
			draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), col, 3.2, false)
			y += spacing
