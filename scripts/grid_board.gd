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

var config: LevelConfig:
	get:
		return state.config
	set(value):
		state.config = value
var services: GameServices = null  ## Typed autoload service boundary.
var state: MatchState = null
var events: BoardEventBus = null
var factory: GridEntityFactory = null
var block_system: BlockSystem = null
var combat_system: CombatSystem = null
var director: RoundDirector = null
var navigation: GridNavigation = null
var rules: GridRules = null
var spawning: GridSpawning = null
var presentation: GridPresentation = null
var common: BoardCommon = null
var entity_context: BoardEntityContext = null

var ai_registry: AIStates:
	get:
		return entity_context.ai_registry if entity_context != null else AIStates.shared()
	set(value):
		if entity_context != null:
			entity_context.ai_registry = value

var width: int:
	get:
		return state.width
	set(value):
		state.width = value
var height: int:
	get:
		return state.height
	set(value):
		state.height = value
var cell_size: float:
	get:
		return state.cell_size
	set(value):
		state.cell_size = value
var board_origin: Vector2:
	get:
		return state.board_origin
	set(value):
		state.board_origin = value
var self_driven: bool = false
var _visual_queue: BoardVisualQueue = null
var static_layer: BoardLayerNode = null
var shake_layer: BoardLayerNode = null
var outline_layer: BoardLayerNode = null
var effects_enabled: bool:
	get:
		return true if state == null else state.effects_enabled
	set(value):
		if state != null:
			state.effects_enabled = value

var blocks: Dictionary:
	get:
		return state.blocks
	set(value):
		state.blocks = value
var sliding_blocks: Array[Block]:
	get:
		return state.sliding_blocks
	set(value):
		state.sliding_blocks = value
var pushed_blocks: Array[Block]:
	get:
		return state.pushed_blocks
	set(value):
		state.pushed_blocks = value
var hatch_cells: Array[Vector2i]:
	get:
		return state.hatch_cells
	set(value):
		state.hatch_cells = value
var enemy_spawn_cells: Array[Vector2i]:
	get:
		return state.enemy_spawn_cells
	set(value):
		state.enemy_spawn_cells = value
var player_spawn: Vector2i:
	get:
		return state.player_spawn
	set(value):
		state.player_spawn = value
var player: Player:
	get:
		return state.player
	set(value):
		state.player = value
var enemies: Array[Enemy]:
	get:
		return state.enemies
	set(value):
		state.enemies = value
var rng: RandomNumberGenerator:
	get:
		return state.rng
var round_time: float:
	get:
		return state.round_time
	set(value):
		state.round_time = value
var anger_roll_clock: float:
	get:
		return state.anger_roll_clock
	set(value):
		state.anger_roll_clock = value
var quota_total: int:
	get:
		return state.quota_total
	set(value):
		state.quota_total = value
var eliminated_count: int:
	get:
		return state.eliminated_count
	set(value):
		state.eliminated_count = value
var pending_spawn_budget: int:
	get:
		return state.pending_spawn_budget
	set(value):
		state.pending_spawn_budget = value
var round_crush_points: int:
	get:
		return state.round_crush_points
	set(value):
		state.round_crush_points = value
var round_shatter_points: int:
	get:
		return state.round_shatter_points
	set(value):
		state.round_shatter_points = value
var round_diamond_points: int:
	get:
		return state.round_diamond_points
	set(value):
		state.round_diamond_points = value
var round_diamond_bonuses: int:
	get:
		return state.round_diamond_bonuses
	set(value):
		state.round_diamond_bonuses = value
var round_enemies_crushed: int:
	get:
		return state.round_enemies_crushed
	set(value):
		state.round_enemies_crushed = value
var round_best_chain: int:
	get:
		return state.round_best_chain
	set(value):
		state.round_best_chain = value
var round_blocks_shattered: int:
	get:
		return state.round_blocks_shattered
	set(value):
		state.round_blocks_shattered = value
var victory_pending: bool:
	get:
		return state.victory_pending
	set(value):
		state.victory_pending = value
var round_over: bool:
	get:
		return state.round_over
	set(value):
		state.round_over = value
var player_dying: bool:
	get:
		return state.player_dying
	set(value):
		state.player_dying = value
var game_over_active: bool:
	get:
		return state.game_over_active
	set(value):
		state.game_over_active = value

var profile_enabled: bool:
	get:
		return state.profile_enabled
	set(value):
		state.profile_enabled = value

const WALL_SIDE_TOP := MatchState.WALL_SIDE_TOP
const WALL_SIDE_BOTTOM := MatchState.WALL_SIDE_BOTTOM
const WALL_SIDE_LEFT := MatchState.WALL_SIDE_LEFT
const WALL_SIDE_RIGHT := MatchState.WALL_SIDE_RIGHT
var bees_angry: bool:
	get:
		return state.bees_angry
	set(value):
		state.bees_angry = value
var bee_madness: int:
	get:
		return state.bee_madness
	set(value):
		state.bee_madness = value


func _init() -> void:
	state = MatchState.new()
	events = BoardEventBus.new()
	factory = GridEntityFactory.new()
	navigation = GridNavigation.new()
	navigation.configure(state)
	rules = GridRules.new()
	rules.configure(state)
	spawning = GridSpawning.new()
	spawning.configure(state, navigation)
	static_layer = _make_board_layer(BoardLayerNode.LayerMode.STATIC_BOARD)
	shake_layer = _make_board_layer(BoardLayerNode.LayerMode.ACTIVE_WALL_SHAKE)
	outline_layer = _make_board_layer(BoardLayerNode.LayerMode.BORDER_OUTLINES)
	_visual_queue = BoardVisualQueue.new()
	_visual_queue.setup(state, static_layer, shake_layer, outline_layer)
	presentation = static_layer.presentation
	var nav := navigation
	var r := rules
	var sp := spawning
	common = BoardCommon.new()
	common.configure(state, self, BoardServicePorts.new(), r, nav, sp, factory, events)
	common.shake_layer_node = shake_layer
	common.visual_dirty_requested.connect(_on_visual_dirty_requested)
	combat_system = CombatSystem.new()
	combat_system.configure(common)
	block_system = BlockSystem.new()
	block_system.configure(common, combat_system)
	director = RoundDirector.new()
	director.configure(common, block_system, combat_system)
	entity_context = BoardEntityContext.new(state, common, block_system, combat_system, self)
	factory.configure(entity_context)


func _make_board_layer(mode: int) -> BoardLayerNode:
	var layer := BoardLayerNode.new()
	layer.configure(GridPresentation.new(), mode)
	layer.presentation.configure(layer, state, rules)
	layer.z_index = 0
	add_child(layer)
	return layer


func _on_visual_dirty_requested(node: CanvasItem) -> void:
	mark_visual_dirty(node)


func mark_visual_dirty(node: CanvasItem = null) -> void:
	_visual_queue.request(node, self)
	if not is_processing():
		set_process(true)


func set_enemy_stunned(e: Enemy, stunned: bool) -> void:
	state.set_enemy_stunned(e, stunned)


func notify_readout_changed() -> void:
	if events != null:
		events.readout_changed.emit()


func _process(_delta: float) -> void:
	if not _visual_queue.process():
		set_process(false)


func _exit_tree() -> void:
	_visual_queue.clear()
	if common != null and common.visual_dirty_requested.is_connected(_on_visual_dirty_requested):
		common.visual_dirty_requested.disconnect(_on_visual_dirty_requested)


func _ready() -> void:
	position = board_origin
	z_index = 0
	set_process(false)
	if services == null:
		services = GameServices.from_tree()
		_configure_board_ports(BoardServicePorts.new(services.run, services.settings, services.audio, services.effects, services.log_port))
	events.bind_services(services)


func configure_services(p_services: GameServices) -> void:
	services = p_services
	if events != null:
		events.bind_services(services)
	if p_services != null:
		_configure_board_ports(BoardServicePorts.from_app(LegacyGameServicesPorts.wrap(p_services)))


func _configure_board_ports(p_ports: BoardServicePorts) -> void:
	if common != null:
		common.set_ports(p_ports)


func _physics_process(delta: float) -> void:
	if self_driven:
		advance_sim(delta)


# ---------------------------------------------------------------------------
# Coordinate conversion & static queries
# ---------------------------------------------------------------------------


func is_in_bounds(c: Vector2i) -> bool:
	return state.is_in_bounds(c)


func is_wall(c: Vector2i) -> bool:
	return state.is_wall(c)


func get_tile_type(c: Vector2i) -> TileType:
	if is_wall(c):
		return TileType.WALL
	if blocks.has(c):
		var b: Block = blocks[c]
		if is_instance_valid(b) and not b.destroyed:
			var legacy_tt: int = b.spec.legacy_tile_type if b.spec != null else (3 if b.kind == Block.Kind.DIAMOND else 2)
			return TileType.DIAMOND_BLOCK if legacy_tt == 3 else TileType.BLOCK
	return TileType.EMPTY


func has_block_at(c: Vector2i) -> bool:
	return state.has_block_at(c)


func is_sliding_at(c: Vector2i) -> bool:
	return state.is_sliding_at(c)


func is_walkable_for_player(c: Vector2i) -> bool:
	return state.is_walkable_for_player(c)


func can_turn_from(anchor_cell: Vector2i, dir: Vector2i) -> bool:
	return state.can_turn_from(anchor_cell, dir)


func can_enemy_enter(c: Vector2i) -> bool:
	return state.can_enemy_enter(c)


func is_pushed_block_near(c: Vector2i) -> bool:
	return state.is_pushed_block_near(c)


func get_open_enemy_dirs(from_c: Vector2i) -> Array[Vector2i]:
	return state.get_open_enemy_dirs(from_c)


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

# ---------------------------------------------------------------------------
# Simulation stepping
# ---------------------------------------------------------------------------


func enemies_remaining() -> int:
	return state.enemies_remaining()


## True if `cell` lies on the given border side (corners count for both edges).
## Interior impacts: true if `cell` is in the same contiguous straight wall run
## (shared row or column with no gaps) as the shake origin.
## Per-cell wall-shake offset while a vibration wave is active. ONLY the kicked
## side shakes: a damped wave travels outward from the impact point along that
## side (cells shake along the side's outward normal). All other edges — and,
## for interior impacts, walls outside the impact run — stay perfectly still.
func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	return spawning.find_reachable_floor_cell(prefer_edge)


# ---------------------------------------------------------------------------
# BFS navigation field (enemy chase steering & reachability proofs)
# ---------------------------------------------------------------------------


func get_player_bfs_distances() -> Dictionary:
	return navigation.player_bfs_distances()


func get_player_bfs_distances_hatch_passable() -> Dictionary:
	return navigation.hatch_passable_bfs_distances()


# ---------------------------------------------------------------------------
# Player death, respawn, round clear & game over
# ---------------------------------------------------------------------------


func get_remaining_enemy_count() -> int:
	return state.enemies_remaining()


func get_best_chain() -> int:
	return state.round_best_chain


func get_diamond_run_length() -> int:
	return rules.get_longest_diamond_run()


func get_round_time() -> float:
	return state.round_time


func get_debug_stats() -> Dictionary:
	return {
		"bfs_version": navigation.version,
		"bfs_recompute_count": navigation.recompute_count,
		"last_tick_usec": state.last_tick_usec,
		"sim_accum": state.sim_accum,
		"remaining": state.enemies_remaining(),
		"best_chain": state.round_best_chain,
		"round_time": state.round_time,
		"block_count": state.block_count,
		"diamond_count": state.diamond_count,
		"resolution_scan_count": state.resolution_scan_count,
		"full_enemy_scan_count": state.full_enemy_scan_count,
		"full_block_scan_count": state.full_block_scan_count,
		"active_visual_block_count": state.active_visual_blocks.size(),
		"timing_sample_count": state.timing_sample_count,
	}


# ---------------------------------------------------------------------------
# Domain-system compatibility facade
# ---------------------------------------------------------------------------


func count_diamond_blocks() -> int:
	return block_system.count_diamond_blocks()


func count_blocks() -> int:
	return block_system.count_blocks()


func regrow_blocks(max_count = 4) -> int:
	return block_system.regrow_blocks(max_count)


func shove_block_at(target, dir) -> String:
	return block_system.shove_block_at(target, dir)


func is_slow_pushable_block(b) -> bool:
	return block_system.is_slow_pushable_block(b)


func is_peckable_block(b) -> bool:
	return block_system.is_peckable_block(b)


func can_slow_push_block(target, dir) -> bool:
	return block_system.can_slow_push_block(target, dir)


func begin_slow_push(b, dir) -> void:
	return block_system.begin_slow_push(b, dir)


func finish_slow_push(b, target_cell) -> void:
	return block_system.finish_slow_push(b, target_cell)


func peck_block_at(target, dir) -> String:
	return block_system.peck_block_at(target, dir)


func shatter_block_at(cell_pos, cause = "backed_crush", _award_points = true) -> bool:
	return block_system.shatter_block_at(cell_pos, cause, _award_points)


func get_longest_diamond_run() -> int:
	return rules.get_longest_diamond_run()


func anger_enemy(e, cause) -> void:
	return combat_system.anger_enemy(e, cause)


func is_bee_against_wall_section(e, side) -> bool:
	return combat_system.is_bee_against_wall_section(e, side)


func trigger_wall_vibration(impact_cell) -> int:
	return combat_system.trigger_wall_vibration(impact_cell)


func is_bee_against_wall(e) -> bool:
	return combat_system.is_bee_against_wall(e)


func stun_enemies_around(center_cell, radius_cells, duration, ignore_immunity, require_against_wall = false, wall_section = 99) -> int:
	return combat_system.stun_enemies_around(center_cell, radius_cells, duration, ignore_immunity, require_against_wall, wall_section)


var last_load_result: LayoutParseResult:
	get:
		return director.last_load_result


func load_round(cfg: LevelConfig) -> void:
	director.load_round(cfg)


func load_round_checked(cfg: LevelConfig) -> LayoutParseResult:
	return director.load_round_checked(cfg)


func prepare_round(cfg: LevelConfig) -> LayoutParseResult:
	return director.prepare_round(cfg)


func commit_prepared_round(cfg: LevelConfig, prepared: LayoutParseResult) -> bool:
	return director.commit_prepared_round(cfg, prepared)


func advance_sim(delta) -> void:
	return director.advance_sim(delta)


func step_ticks(count) -> void:
	return director.step_ticks(count)


func start_reinforcement_now() -> bool:
	return director.start_reinforcement_now()


func spawn_puff_at_cell(c, col) -> void:
	return common.spawn_puff_at_cell(c, col)
