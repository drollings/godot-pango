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
signal readout_changed

var config: LevelConfig:
	get:
		return _state.config
	set(value):
		_state.config = value
var services: GameServices = null  ## Typed autoload service boundary.
var _state: MatchState = null
var events: BoardEventBus = null
var factory: GridEntityFactory = null
var block_system: BlockSystem = null
var combat_system: CombatSystem = null
var director: RoundDirector = null
var navigation: GridNavigation = null
var rules: GridRules = null
var spawning: GridSpawning = null
var presentation: GridPresentation = null

func _get_presentation() -> GridPresentation:
	if presentation == null:
		presentation = GridPresentation.new()
		presentation.configure(self, _state, _get_rules())
	return presentation

func _get_navigation() -> GridNavigation:
	if navigation == null:
		navigation = GridNavigation.new()
		navigation.configure(_state)
	return navigation

func _get_rules() -> GridRules:
	if rules == null:
		rules = GridRules.new()
		rules.configure(_state)
	return rules

func _get_spawning() -> GridSpawning:
	if spawning == null:
		spawning = GridSpawning.new()
		spawning.configure(_state, _get_navigation())
	return spawning

var width: int:
	get:
		return _state.width
	set(value):
		_state.width = value
var height: int:
	get:
		return _state.height
	set(value):
		_state.height = value
var cell_size: float:
	get:
		return _state.cell_size
	set(value):
		_state.cell_size = value
var board_origin: Vector2:
	get:
		return _state.board_origin
	set(value):
		_state.board_origin = value
var self_driven: bool = false
var effects_enabled: bool = true
var _visual_dirty_nodes: Dictionary = {}
var _self_visual_dirty: bool = false

var _walls: PackedByteArray:
	get:
		return _state.walls
	set(value):
		_state.walls = value
var blocks: Dictionary:
	get:
		return _state.blocks
	set(value):
		_state.blocks = value
var sliding_blocks: Array[Block]:
	get:
		return _state.sliding_blocks
	set(value):
		_state.sliding_blocks = value
var pushed_blocks: Array[Block]:
	get:
		return _state.pushed_blocks
	set(value):
		_state.pushed_blocks = value
var _just_finished_pushes: Array:
	get:
		return _state.just_finished_pushes
	set(value):
		_state.just_finished_pushes = value
var hatch_cells: Array[Vector2i]:
	get:
		return _state.hatch_cells
	set(value):
		_state.hatch_cells = value
var enemy_spawn_cells: Array[Vector2i]:
	get:
		return _state.enemy_spawn_cells
	set(value):
		_state.enemy_spawn_cells = value
var player_spawn: Vector2i:
	get:
		return _state.player_spawn
	set(value):
		_state.player_spawn = value
var player: Player:
	get:
		return _state.player
	set(value):
		_state.player = value
var enemies: Array[Enemy]:
	get:
		return _state.enemies
	set(value):
		_state.enemies = value
var rng: RandomNumberGenerator:
	get:
		return _state.rng
var round_time: float:
	get:
		return _state.round_time
	set(value):
		_state.round_time = value
var anger_roll_clock: float:
	get:
		return _state.anger_roll_clock
	set(value):
		_state.anger_roll_clock = value
var quota_total: int:
	get:
		return _state.quota_total
	set(value):
		_state.quota_total = value
var eliminated_count: int:
	get:
		return _state.eliminated_count
	set(value):
		_state.eliminated_count = value
var pending_spawn_budget: int:
	get:
		return _state.pending_spawn_budget
	set(value):
		_state.pending_spawn_budget = value
var round_crush_points: int:
	get:
		return _state.round_crush_points
	set(value):
		_state.round_crush_points = value
var round_shatter_points: int:
	get:
		return _state.round_shatter_points
	set(value):
		_state.round_shatter_points = value
var round_diamond_points: int:
	get:
		return _state.round_diamond_points
	set(value):
		_state.round_diamond_points = value
var round_diamond_bonuses: int:
	get:
		return _state.round_diamond_bonuses
	set(value):
		_state.round_diamond_bonuses = value
var round_enemies_crushed: int:
	get:
		return _state.round_enemies_crushed
	set(value):
		_state.round_enemies_crushed = value
var round_best_chain: int:
	get:
		return _state.round_best_chain
	set(value):
		_state.round_best_chain = value
var round_blocks_shattered: int:
	get:
		return _state.round_blocks_shattered
	set(value):
		_state.round_blocks_shattered = value
var victory_pending: bool:
	get:
		return _state.victory_pending
	set(value):
		_state.victory_pending = value
var round_over: bool:
	get:
		return _state.round_over
	set(value):
		_state.round_over = value
var player_dying: bool:
	get:
		return _state.player_dying
	set(value):
		_state.player_dying = value
var game_over_active: bool:
	get:
		return _state.game_over_active
	set(value):
		_state.game_over_active = value
var _victory_wait: float:
	get:
		return _state.victory_wait
	set(value):
		_state.victory_wait = value
var _death_timer: float:
	get:
		return _state.death_timer
	set(value):
		_state.death_timer = value
var _death_game_over_fired: bool:
	get:
		return _state.death_game_over_fired
	set(value):
		_state.death_game_over_fired = value
var _spawn_timer: float:
	get:
		return _state.spawn_timer
	set(value):
		_state.spawn_timer = value
var _regrow_timer: float:
	get:
		return _state.regrow_timer
	set(value):
		_state.regrow_timer = value
var _spawn_index_counter: int:
	get:
		return _state.spawn_index_counter
	set(value):
		_state.spawn_index_counter = value
var _local_lives: int:
	get:
		return _state.local_lives
	set(value):
		_state.local_lives = value
var _sim_accum: float:
	get:
		return _state.sim_accum
	set(value):
		_state.sim_accum = value
var _player_prev_pos: Vector2:
	get:
		return _state.player_prev_pos
	set(value):
		_state.player_prev_pos = value

var _bfs_dirty: bool:
	get:
		return _get_navigation().dirty
	set(value):
		_get_navigation().dirty = value
var _bfs_version: int:
	get:
		return _get_navigation().version
var _bfs_recompute_count: int:
	get:
		return _get_navigation().recompute_count
var _last_tick_usec: int:
	get:
		return _state.last_tick_usec
	set(value):
		_state.last_tick_usec = value
var profile_enabled: bool:
	get:
		return _state.profile_enabled
	set(value):
		_state.profile_enabled = value

const WALL_SIDE_TOP := MatchState.WALL_SIDE_TOP
const WALL_SIDE_BOTTOM := MatchState.WALL_SIDE_BOTTOM
const WALL_SIDE_LEFT := MatchState.WALL_SIDE_LEFT
const WALL_SIDE_RIGHT := MatchState.WALL_SIDE_RIGHT
var _wall_shake_time_left: float:
	get:
		return _state.wall_shake_time_left
	set(value):
		_state.wall_shake_time_left = value
var _wall_shake_elapsed: float:
	get:
		return _state.wall_shake_elapsed
	set(value):
		_state.wall_shake_elapsed = value
var _wall_shake_origin: Vector2i:
	get:
		return _state.wall_shake_origin
	set(value):
		_state.wall_shake_origin = value
var _wall_shake_side: int:
	get:
		return _state.wall_shake_side
	set(value):
		_state.wall_shake_side = value
var _diamond_bonus_awarded: bool:
	get:
		return _state.diamond_bonus_awarded
	set(value):
		_state.diamond_bonus_awarded = value
var _anger_last_second: int:
	get:
		return _state.anger_last_second
	set(value):
		_state.anger_last_second = value
var bees_angry: bool:
	get:
		return _state.bees_angry
	set(value):
		_state.bees_angry = value
var bee_madness: int:
	get:
		return _state.bee_madness
	set(value):
		_state.bee_madness = value

func _init() -> void:
	_state = MatchState.new()
	events = BoardEventBus.new()
	factory = GridEntityFactory.new()
	block_system = BlockSystem.new()
	combat_system = CombatSystem.new()
	director = RoundDirector.new()
	var nav := _get_navigation()
	var r := _get_rules()
	var sp := _get_spawning()
	for sys in [block_system, combat_system, director]:
		sys.configure_common(self, _state, null, events, r, sp, nav, factory)
	block_system.block_system = block_system
	block_system.combat_system = combat_system
	block_system.director = director
	combat_system.combat_system = combat_system
	combat_system.block_system = block_system
	combat_system.director = director
	director.block_system = block_system
	director.combat_system = combat_system
	director.director = director
	events.round_loaded.connect(func(cfg): round_loaded.emit(cfg))
	events.round_cleared.connect(func(summary): round_cleared.emit(summary))
	events.game_over_triggered.connect(func(): game_over_triggered.emit())
	events.player_hit_started.connect(func(lives_left): player_hit_started.emit(lives_left))
	events.player_respawned.connect(func(): player_respawned.emit())
	events.score_event.connect(func(points, reason, pos): score_event.emit(points, reason, pos))
	events.combo_achieved.connect(func(chain, points, pos): combo_achieved.emit(chain, points, pos))
	events.diamond_bonus.connect(func(points, pos): diamond_bonus.emit(points, pos))
	events.enemy_stunned_event.connect(func(count, cell): enemy_stunned_event.emit(count, cell))
	events.block_shattered.connect(func(cell, cause): block_shattered.emit(cell, cause))
	events.block_slid.connect(func(cell, dir): block_slid.emit(cell, dir))
	events.board_event.connect(func(kind, data): board_event.emit(kind, data))
	events.readout_changed.connect(func(): readout_changed.emit())

func mark_visual_dirty(node: CanvasItem = null) -> void:
	if node == null or node == self:
		_self_visual_dirty = true
	else:
		_visual_dirty_nodes[node] = true
	if not is_processing():
		set_process(true)

func mark_block_visual_active(b: Block) -> void:
	_state.mark_visual_active(b)

func set_enemy_stunned(e: Enemy, stunned: bool) -> void:
	if stunned:
		_state.register_stunned(e)
	else:
		_state.unregister_stunned(e)

func notify_readout_changed() -> void:
	if events != null:
		events.readout_changed.emit()

func note_overlap_candidate() -> void:
	if _state != null:
		_state.overlap_sweep_needed = true

func _process(_delta: float) -> void:
	if _self_visual_dirty:
		_self_visual_dirty = false
		queue_redraw()
	if not _visual_dirty_nodes.is_empty():
		var nodes := _visual_dirty_nodes.keys()
		_visual_dirty_nodes.clear()
		for n in nodes:
			if is_instance_valid(n) and n is CanvasItem:
				(n as CanvasItem).queue_redraw()
	if not _self_visual_dirty and _visual_dirty_nodes.is_empty():
		set_process(false)

func _exit_tree() -> void:
	_visual_dirty_nodes.clear()
	if events != null:
		events.clear_connections()

func _ready() -> void:
	position = board_origin
	z_index = 0
	set_process(false)
	if services == null:
		services = GameServices.from_tree()
	events.bind_services(services)
	if block_system != null:
		block_system.services = services
		combat_system.services = services
		director.services = services

func configure_services(p_services: GameServices) -> void:
	services = p_services
	if events != null:
		events.bind_services(services)
	if block_system != null:
		block_system.services = services
		combat_system.services = services
		director.services = services

func _play_sfx(event_name: String, overrides: Dictionary = {}) -> void:
	if services != null:
		services.play_sfx_named(event_name, overrides)

func _request_shake(intensity: float) -> void:
	if services != null:
		services.request_shake(intensity)

func _fx_call(method: String, a = null, b = null, c = null, d = null) -> void:
	if services == null:
		return
	match method:
		"spawn_sparkle_puff":
			services.spawn_sparkle_puff(a, b if b != null else Color.WHITE)
		"spawn_score_text":
			services.spawn_score_text(a, String(b), c, int(d) if d != null else 21)
		"spawn_block_shatter":
			services.spawn_block_shatter(a, bool(b) if b != null else false)
		"spawn_diamond_burst":
			services.spawn_diamond_burst(a)
		"spawn_telegraph_ring":
			services.spawn_telegraph_ring(a, float(b), c, float(d))
		"spawn_crush_burst":
			services.spawn_crush_burst(a, b, int(c) if c != null else 1)
		_:
			pass

func _physics_process(delta: float) -> void:
	if self_driven:
		advance_sim(delta)

# ---------------------------------------------------------------------------
# Coordinate conversion & static queries
# ---------------------------------------------------------------------------

func is_in_bounds(c: Vector2i) -> bool:
	return _state.is_in_bounds(c)

func is_wall(c: Vector2i) -> bool:
	return _state.is_wall(c)

func get_tile_type(c: Vector2i) -> TileType:
	if is_wall(c):
		return TileType.WALL
	if blocks.has(c):
		var b: Block = blocks[c]
		if is_instance_valid(b) and not b.destroyed:
			return TileType.DIAMOND_BLOCK if b.kind == Block.Kind.DIAMOND else TileType.BLOCK
	return TileType.EMPTY

func has_block_at(c: Vector2i) -> bool:
	return _state.has_block_at(c)

func is_sliding_at(c: Vector2i) -> bool:
	return _state.is_sliding_at(c)

func is_walkable_for_player(c: Vector2i) -> bool:
	return _state.is_walkable_for_player(c)

func can_turn_from(anchor_cell: Vector2i, dir: Vector2i) -> bool:
	return _state.can_turn_from(anchor_cell, dir)

func can_enemy_enter(c: Vector2i) -> bool:
	return _state.can_enemy_enter(c)

func is_pushed_block_near(c: Vector2i) -> bool:
	return _state.is_pushed_block_near(c)

func get_open_enemy_dirs(from_c: Vector2i) -> Array[Vector2i]:
	return _state.get_open_enemy_dirs(from_c)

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

func _next_spawn_index() -> int:
	return _state.next_spawn_index()

func _spawn_enemy_at(spawn_cell: Vector2i, telegraph: float, hatch_blk) -> Enemy:
	return factory.spawn_enemy(self, _state, spawn_cell, telegraph, hatch_blk)

# ---------------------------------------------------------------------------
# Simulation stepping
# ---------------------------------------------------------------------------

func _compact_enemies() -> void:
	_state.compact_enemies()

func enemies_remaining() -> int:
	return _state.enemies_remaining()

func current_lives() -> int:
	return director._get_gm_lives()

func _wall_side_of(cell: Vector2i) -> int:
	return _get_rules().wall_side_of(cell)

## True if `cell` lies on the given border side (corners count for both edges).
func _cell_on_wall_side(cell: Vector2i, side: int) -> bool:
	return _get_rules().cell_on_wall_side(cell, side)

## Interior impacts: true if `cell` is in the same contiguous straight wall run
## (shared row or column with no gaps) as the shake origin.
func _is_in_same_wall_run(cell: Vector2i) -> bool:
	return _get_rules().is_in_same_wall_run(cell)

## Per-cell wall-shake offset while a vibration wave is active. ONLY the kicked
## side shakes: a damped wave travels outward from the impact point along that
## side (cells shake along the side's outward normal). All other edges — and,
## for interior impacts, walls outside the impact run — stay perfectly still.
func _wall_shake_offset(cell: Vector2i) -> Vector2:
	return _get_rules().wall_shake_offset(cell)

func _pick_spawn_cell() -> Dictionary:
	return _get_spawning().pick_spawn_cell()

func _shuffled_vec2i(src: Array[Vector2i]) -> Array[Vector2i]:
	return _get_spawning().shuffled_vec2i(src)

func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	return _get_spawning().find_reachable_floor_cell(prefer_edge)

# ---------------------------------------------------------------------------
# BFS navigation field (enemy chase steering & reachability proofs)
# ---------------------------------------------------------------------------

func get_player_bfs_distances() -> Dictionary:
	return _get_navigation().player_bfs_distances()

func _compute_bfs_from(start: Vector2i) -> Dictionary:
	return _get_navigation()._compute_bfs_from(start, false)

func get_player_bfs_distances_hatch_passable() -> Dictionary:
	return _get_navigation().hatch_passable_bfs_distances()

func _compute_bfs_hatch_from(start: Vector2i) -> Dictionary:
	return _get_navigation()._compute_bfs_from(start, true)

func _reachable_floor_cells() -> Array[Vector2i]:
	return _get_navigation().reachable_floor_cells()

# ---------------------------------------------------------------------------
# Player death, respawn, round clear & game over
# ---------------------------------------------------------------------------

func _nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	return _get_spawning().nearest_walkable_cell(origin)

func _nearest_free_enemy_cell(origin: Vector2i, used_cells: Dictionary, avoid: Vector2i) -> Vector2i:
	return _get_spawning().nearest_free_enemy_cell(origin, used_cells, avoid)

func get_remaining_enemy_count() -> int:
	return _state.enemies_remaining()

func get_best_chain() -> int:
	return _state.round_best_chain

func get_diamond_run_length() -> int:
	return _get_rules().get_longest_diamond_run()

func get_round_time() -> float:
	return _state.round_time

func get_diamond_progress_key() -> String:
	return "%d,%d,%d" % [_state.blocks.size(), _state.sliding_blocks.size(), _state.pushed_blocks.size()]

func get_debug_stats() -> Dictionary:
	return {
		"bfs_version": _get_navigation().version,
		"bfs_recompute_count": _get_navigation().recompute_count,
		"last_tick_usec": _state.last_tick_usec,
		"sim_accum": _state.sim_accum,
		"remaining": _state.enemies_remaining(),
		"best_chain": _state.round_best_chain,
		"round_time": _state.round_time,
		"block_count": _state.block_count,
		"diamond_count": _state.diamond_count,
		"resolution_scan_count": _state.resolution_scan_count,
		"full_enemy_scan_count": _state.full_enemy_scan_count,
		"full_block_scan_count": _state.full_block_scan_count,
		"active_visual_block_count": _state.active_visual_blocks.size(),
		"timing_sample_count": _state.timing_sample_count,
	}

func _draw() -> void:
	_get_presentation().draw_board()

# ---------------------------------------------------------------------------
# Domain-system compatibility facade
# ---------------------------------------------------------------------------

func _spawn_block_node(cell_pos,kind,is_hatch) -> Block:
	return block_system._spawn_block_node(cell_pos,kind,is_hatch)

func count_diamond_blocks() -> int:
	return block_system.count_diamond_blocks()

func count_blocks() -> int:
	return block_system.count_blocks()

func regrow_blocks(max_count = 4) -> int:
	return block_system.regrow_blocks(max_count)

func _spawn_regrown_block(c) -> bool:
	return block_system._spawn_regrown_block(c)

func _can_grow_block_at(c,min_open_neighbors = 2) -> bool:
	return block_system._can_grow_block_at(c,min_open_neighbors)

func shove_block_at(target,dir) -> String:
	return block_system.shove_block_at(target,dir)

func is_slow_pushable_block(b) -> bool:
	return block_system.is_slow_pushable_block(b)

func is_peckable_block(b) -> bool:
	return block_system.is_peckable_block(b)

func can_slow_push_block(target,dir) -> bool:
	return block_system.can_slow_push_block(target,dir)

func begin_slow_push(b,dir) -> void:
	return block_system.begin_slow_push(b,dir)

func finish_slow_push(b,target_cell) -> void:
	return block_system.finish_slow_push(b,target_cell)

func peck_block_at(target,dir) -> String:
	return block_system.peck_block_at(target,dir)

func _launch_block_slide(b,dir) -> void:
	return block_system._launch_block_slide(b,dir)

func _classify_slide_target(next_cell) -> int:
	return block_system._classify_slide_target(next_cell)

func _step_sliding_block(b,dt) -> void:
	return block_system._step_sliding_block(b,dt)

func _on_slide_impact(b,next_cell,obstacle) -> void:
	return block_system._on_slide_impact(b,next_cell,obstacle)

func _settle_block_at(b,stop_cell,evaluate_diamond) -> void:
	return block_system._settle_block_at(b,stop_cell,evaluate_diamond)

func _nearest_free_block_cell(origin) -> Vector2i:
	return block_system._nearest_free_block_cell(origin)

func _destroy_block_entity(b,cause) -> void:
	return block_system._destroy_block_entity(b,cause)

func shatter_block_at(cell_pos,cause = "backed_crush",_award_points = true) -> bool:
	return block_system.shatter_block_at(cell_pos,cause,_award_points)

func _is_diamond_cell(c) -> bool:
	return block_system._is_diamond_cell(c)

func _check_diamond_alignment(anchor) -> void:
	return block_system._check_diamond_alignment(anchor)

func get_longest_diamond_run() -> int:
	return block_system.get_longest_diamond_run()

func _sweep_crush_enemies(b,seg_a,seg_b) -> int:
	return combat_system._sweep_crush_enemies(b,seg_a,seg_b)

func anger_enemy(e,cause) -> void:
	return combat_system.anger_enemy(e,cause)

func _eliminate_enemy(e,chain,_b) -> void:
	return combat_system._eliminate_enemy(e,chain,_b)

func is_bee_against_wall_section(e,side) -> bool:
	return combat_system.is_bee_against_wall_section(e,side)

func trigger_wall_vibration(impact_cell) -> int:
	return combat_system.trigger_wall_vibration(impact_cell)

func is_bee_against_wall(e) -> bool:
	return combat_system.is_bee_against_wall(e)

func stun_enemies_around(center_cell,radius_cells,duration,ignore_immunity,require_against_wall = false,wall_section = 99) -> int:
	return combat_system.stun_enemies_around(center_cell,radius_cells,duration,ignore_immunity,require_against_wall,wall_section)

func _resolve_slow_push_bees() -> void:
	return combat_system._resolve_slow_push_bees()

func _handle_player_hit() -> void:
	return combat_system._handle_player_hit()

func load_round(cfg) -> void:
	return director.load_round(cfg)

func advance_sim(delta) -> void:
	return director.advance_sim(delta)

func step_ticks(count) -> void:
	return director.step_ticks(count)

func _step_fixed(dt) -> void:
	return director._step_fixed(dt)

func _active_enemy_count() -> int:
	return director._active_enemy_count()

func start_reinforcement_now() -> bool:
	return director.start_reinforcement_now()

func spawn_puff_at_cell(c,col) -> void:
	return director.spawn_puff_at_cell(c,col)

func _resolve_death_end() -> void:
	return director._resolve_death_end()

func _update_slide_audio() -> void:
	return director._update_slide_audio()

func _add_score(points) -> void:
	return director._add_score(points)

