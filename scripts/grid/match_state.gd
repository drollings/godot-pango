class_name MatchState
extends RefCounted

## Single typed owner for mutable simulation data of one GridBoard match.
## GridBoard keeps forwarding compatibility properties so existing callers and
## tests observe the same API without duplicating storage.

const WALL_SIDE_TOP := 0
const WALL_SIDE_BOTTOM := 1
const WALL_SIDE_LEFT := 2
const WALL_SIDE_RIGHT := 3

var config: LevelConfig = null
var width: int = GameTuning.DEFAULT_GRID_WIDTH
var height: int = GameTuning.DEFAULT_GRID_HEIGHT
var cell_size: float = GameTuning.CELL_SIZE
var board_origin: Vector2 = GameTuning.BOARD_ORIGIN
var walls: PackedByteArray = PackedByteArray()
var blocks: Dictionary = {}
var sliding_blocks: Array[Block] = []
var pushed_blocks: Array[Block] = []
var just_finished_pushes: Array = []
var hatch_cells: Array[Vector2i] = []
var enemy_spawn_cells: Array[Vector2i] = []
var player_spawn: Vector2i = Vector2i(7, 13)
var player: Player = null
var enemies: Array[Enemy] = []
var rng := RandomNumberGenerator.new()

var round_time: float = 0.0
var anger_roll_clock: float = 0.0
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
var victory_wait: float = 0.0
var death_timer: float = 0.0
var death_game_over_fired: bool = false
var spawn_timer: float = 0.0
var regrow_timer: float = 0.0
var spawn_index_counter: int = 0
var local_lives: int = GameTuning.STARTING_LIVES
var sim_accum: float = 0.0
var player_prev_pos: Vector2 = Vector2.ZERO
var last_tick_usec: int = 0
var profile_enabled: bool = false
var timing_sample_count: int = 0
var block_count: int = 0
var diamond_count: int = 0
var kind_counts: Dictionary = {}
var block_catalog: BlockCatalog = null
var resolution_scan_count: int = 0
var full_enemy_scan_count: int = 0
var full_block_scan_count: int = 0
var active_visual_blocks: Array[Block] = []
var stunned_enemies: Dictionary = {}
var overlap_sweep_needed: bool = false
var effects_enabled: bool = true

var wall_shake_time_left: float = 0.0
var wall_shake_elapsed: float = 0.0
var wall_shake_origin: Vector2i = Vector2i.ZERO
var wall_shake_side: int = -1
var diamond_bonus_awarded: bool = false
var anger_last_second: int = 0
var bees_angry: bool = false
var bee_madness: int = 0


func apply_parsed_layout(cfg: LevelConfig, parsed: ParsedLayout) -> void:
	config = cfg
	block_catalog = cfg.effective_block_catalog()
	width = parsed.width
	height = parsed.height
	walls = parsed.walls
	player_spawn = parsed.player_spawn
	hatch_cells.clear()
	hatch_cells.append_array(parsed.hatch_cells)
	enemy_spawn_cells.clear()
	enemy_spawn_cells.append_array(parsed.enemy_spawns)


func stationary_insert(b: Block) -> void:
	blocks[b.cell] = b


func stationary_remove(cell: Vector2i) -> void:
	blocks.erase(cell)


func stationary_remove_if_matches(cell: Vector2i, b: Block) -> void:
	if blocks.has(cell) and blocks[cell] == b:
		blocks.erase(cell)


func push_track(b: Block) -> void:
	if not pushed_blocks.has(b):
		pushed_blocks.append(b)


func push_untrack(b: Block) -> void:
	pushed_blocks.erase(b)


func slide_append(b: Block) -> void:
	sliding_blocks.append(b)


func slide_untrack(b: Block) -> void:
	sliding_blocks.erase(b)


func clear_block_containers() -> void:
	blocks.clear()
	sliding_blocks.clear()
	pushed_blocks.clear()
	block_count = 0
	diamond_count = 0
	kind_counts.clear()


func effective_block_catalog() -> BlockCatalog:
	return block_catalog if block_catalog != null else BlockCatalog.shared()


func count_for_kind(kind: int) -> int:
	return int(kind_counts[kind]) if kind_counts.has(kind) else 0


func register_block(kind: int) -> void:
	kind_counts[kind] = (int(kind_counts[kind]) if kind_counts.has(kind) else 0) + 1
	var spec: BlockSpec = effective_block_catalog().spec_for_kind(kind)
	if spec != null:
		if spec.count_class == BlockSpec.CountClass.STANDARD:
			block_count += 1
		elif spec.count_class == BlockSpec.CountClass.DIAMOND:
			diamond_count += 1
	elif kind == Block.Kind.BLOCK:
		block_count += 1
	elif kind == Block.Kind.DIAMOND:
		diamond_count += 1


func unregister_block(kind: int) -> void:
	kind_counts[kind] = maxi(0, (int(kind_counts[kind]) if kind_counts.has(kind) else 0) - 1)
	var spec: BlockSpec = effective_block_catalog().spec_for_kind(kind)
	if spec != null:
		if spec.count_class == BlockSpec.CountClass.STANDARD:
			block_count = maxi(0, block_count - 1)
		elif spec.count_class == BlockSpec.CountClass.DIAMOND:
			diamond_count = maxi(0, diamond_count - 1)
	elif kind == Block.Kind.BLOCK:
		block_count = maxi(0, block_count - 1)
	elif kind == Block.Kind.DIAMOND:
		diamond_count = maxi(0, diamond_count - 1)


func mark_visual_active(b: Block) -> void:
	if b == null or b.destroyed or active_visual_blocks.has(b):
		return
	active_visual_blocks.append(b)


func unmark_visual_active(b: Block) -> void:
	active_visual_blocks.erase(b)


func unregister_stunned(e: Enemy) -> void:
	if e != null:
		stunned_enemies.erase(e)


func set_enemy_stunned(e: Enemy, desired: bool) -> void:
	if e == null:
		return
	if desired and not stunned_enemies.has(e):
		stunned_enemies[e] = true
	elif not desired and stunned_enemies.has(e):
		stunned_enemies.erase(e)


func clear_hive_anger() -> void:
	bees_angry = false
	bee_madness = 0
	for e in enemies:
		if is_instance_valid(e):
			e.angry = false


func reset_round_progress(cfg: LevelConfig) -> void:
	spawn_timer = cfg.hatch_interval
	regrow_timer = cfg.regrow_interval
	wall_shake_time_left = 0.0
	wall_shake_elapsed = 0.0
	wall_shake_side = -1
	diamond_bonus_awarded = false
	anger_last_second = 0
	round_time = 0.0
	anger_roll_clock = 0.0
	round_crush_points = 0
	round_shatter_points = 0
	round_diamond_points = 0
	round_diamond_bonuses = 0
	round_enemies_crushed = 0
	round_best_chain = 0
	round_blocks_shattered = 0
	eliminated_count = 0
	spawn_index_counter = 0
	death_timer = 0.0
	death_game_over_fired = false
	victory_wait = 0.0
	player_prev_pos = Vector2.ZERO
	wall_shake_origin = Vector2i.ZERO
	just_finished_pushes.clear()
	clear_hive_anger()
	sim_accum = 0.0
	round_over = false
	victory_pending = false
	player_dying = false
	game_over_active = false


func is_in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func is_wall(c: Vector2i) -> bool:
	if not is_in_bounds(c):
		return true
	return walls[c.y * width + c.x] == 1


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


func is_pushed_block_near(c: Vector2i) -> bool:
	for b in pushed_blocks:
		if is_instance_valid(b) and not b.destroyed and Vector2(b.pos).distance_to(Vector2(c)) < 0.58:
			return true
	return false


func is_walkable_for_player(c: Vector2i) -> bool:
	if not is_in_bounds(c) or is_wall(c) or has_block_at(c):
		return false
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


func has_open_enemy_dir(c: Vector2i) -> bool:
	for d in GameTuning.DIRS:
		if can_enemy_enter(c + d):
			return true
	return false


func get_open_enemy_dirs(from_c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in GameTuning.DIRS:
		if can_enemy_enter(from_c + d):
			out.append(d)
	return out


func is_diamond_cell(c: Vector2i) -> bool:
	if not has_block_at(c):
		return false
	var blk: Block = blocks[c] as Block
	if blk.spec != null:
		return blk.spec.diamond_rule_member
	return int(blk.kind) == Block.Kind.DIAMOND


func compact_enemies() -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var e := enemies[i]
		if e == null or not is_instance_valid(e) or e.dead:
			enemies.remove_at(i)


func enemies_remaining() -> int:
	compact_enemies()
	return enemies.size() + maxi(0, pending_spawn_budget)


func next_spawn_index() -> int:
	var idx := spawn_index_counter
	spawn_index_counter += 1
	return idx
