class_name GameSystemBase
extends RefCounted

## Shared typed collaborators and compatibility accessors for GridBoard's
## extracted domain systems. Systems read/write MatchState directly; host is
## used only for Node2D transform/queue_redraw needs via public methods.

var _host_ref: WeakRef = null
var host: Variant:
	get:
		return _host_ref.get_ref() if _host_ref != null else null
var state: MatchState = null
var services: GameServices = null
var events: BoardEventBus = null
var rules: GridRules = null
var spawning: GridSpawning = null
var navigation: GridNavigation = null
var factory: GridEntityFactory = null
var _block_system_ref: WeakRef = null
var _combat_system_ref: WeakRef = null
var _director_ref: WeakRef = null
var block_system: Variant:
	get:
		return _block_system_ref.get_ref() if _block_system_ref != null else null
	set(value):
		_block_system_ref = weakref(value) if value != null else null
var combat_system: Variant:
	get:
		return _combat_system_ref.get_ref() if _combat_system_ref != null else null
	set(value):
		_combat_system_ref = weakref(value) if value != null else null
var director: Variant:
	get:
		return _director_ref.get_ref() if _director_ref != null else null
	set(value):
		_director_ref = weakref(value) if value != null else null

func configure_common(p_host, p_state: MatchState, p_services: GameServices, p_events: BoardEventBus, p_rules: GridRules, p_spawning: GridSpawning, p_navigation: GridNavigation, p_factory: GridEntityFactory) -> void:
	_host_ref = weakref(p_host) if p_host != null else null
	state = p_state
	services = p_services
	events = p_events
	rules = p_rules
	spawning = p_spawning
	navigation = p_navigation
	factory = p_factory

# ---------------------------------------------------------------------------
# State forwarding properties (no duplicate storage)
# ---------------------------------------------------------------------------

var config: LevelConfig:
	get: return state.config
	set(value): state.config = value
var width: int:
	get: return state.width
	set(value): state.width = value
var height: int:
	get: return state.height
	set(value): state.height = value
var cell_size: float:
	get: return state.cell_size
	set(value): state.cell_size = value
var board_origin: Vector2:
	get: return state.board_origin
	set(value): state.board_origin = value
var effects_enabled: bool:
	get: return host.effects_enabled
var blocks: Dictionary:
	get: return state.blocks
	set(value): state.blocks = value
var sliding_blocks: Array[Block]:
	get: return state.sliding_blocks
	set(value): state.sliding_blocks = value
var pushed_blocks: Array[Block]:
	get: return state.pushed_blocks
	set(value): state.pushed_blocks = value
var _just_finished_pushes: Array:
	get: return state.just_finished_pushes
	set(value): state.just_finished_pushes = value
var hatch_cells: Array[Vector2i]:
	get: return state.hatch_cells
	set(value): state.hatch_cells = value
var enemy_spawn_cells: Array[Vector2i]:
	get: return state.enemy_spawn_cells
	set(value): state.enemy_spawn_cells = value
var player_spawn: Vector2i:
	get: return state.player_spawn
	set(value): state.player_spawn = value
var player: Player:
	get: return state.player
	set(value): state.player = value
var enemies: Array[Enemy]:
	get: return state.enemies
	set(value): state.enemies = value
var rng: RandomNumberGenerator:
	get: return state.rng
var round_time: float:
	get: return state.round_time
	set(value): state.round_time = value
var anger_roll_clock: float:
	get: return state.anger_roll_clock
	set(value): state.anger_roll_clock = value
var quota_total: int:
	get: return state.quota_total
	set(value): state.quota_total = value
var eliminated_count: int:
	get: return state.eliminated_count
	set(value): state.eliminated_count = value
var pending_spawn_budget: int:
	get: return state.pending_spawn_budget
	set(value): state.pending_spawn_budget = value
var round_crush_points: int:
	get: return state.round_crush_points
	set(value): state.round_crush_points = value
var round_shatter_points: int:
	get: return state.round_shatter_points
	set(value): state.round_shatter_points = value
var round_diamond_points: int:
	get: return state.round_diamond_points
	set(value): state.round_diamond_points = value
var round_diamond_bonuses: int:
	get: return state.round_diamond_bonuses
	set(value): state.round_diamond_bonuses = value
var round_enemies_crushed: int:
	get: return state.round_enemies_crushed
	set(value): state.round_enemies_crushed = value
var round_best_chain: int:
	get: return state.round_best_chain
	set(value): state.round_best_chain = value
var round_blocks_shattered: int:
	get: return state.round_blocks_shattered
	set(value): state.round_blocks_shattered = value
var victory_pending: bool:
	get: return state.victory_pending
	set(value): state.victory_pending = value
var round_over: bool:
	get: return state.round_over
	set(value): state.round_over = value
var player_dying: bool:
	get: return state.player_dying
	set(value): state.player_dying = value
var game_over_active: bool:
	get: return state.game_over_active
	set(value): state.game_over_active = value
var _victory_wait: float:
	get: return state.victory_wait
	set(value): state.victory_wait = value
var _death_timer: float:
	get: return state.death_timer
	set(value): state.death_timer = value
var _death_game_over_fired: bool:
	get: return state.death_game_over_fired
	set(value): state.death_game_over_fired = value
var _spawn_timer: float:
	get: return state.spawn_timer
	set(value): state.spawn_timer = value
var _regrow_timer: float:
	get: return state.regrow_timer
	set(value): state.regrow_timer = value
var _local_lives: int:
	get: return state.local_lives
	set(value): state.local_lives = value
var _sim_accum: float:
	get: return state.sim_accum
	set(value): state.sim_accum = value
var _player_prev_pos: Vector2:
	get: return state.player_prev_pos
	set(value): state.player_prev_pos = value
var _wall_shake_time_left: float:
	get: return state.wall_shake_time_left
	set(value): state.wall_shake_time_left = value
var _wall_shake_elapsed: float:
	get: return state.wall_shake_elapsed
	set(value): state.wall_shake_elapsed = value
var _wall_shake_origin: Vector2i:
	get: return state.wall_shake_origin
	set(value): state.wall_shake_origin = value
var _wall_shake_side: int:
	get: return state.wall_shake_side
	set(value): state.wall_shake_side = value
var _diamond_bonus_awarded: bool:
	get: return state.diamond_bonus_awarded
	set(value): state.diamond_bonus_awarded = value
var _anger_last_second: int:
	get: return state.anger_last_second
	set(value): state.anger_last_second = value
var bees_angry: bool:
	get: return state.bees_angry
	set(value): state.bees_angry = value
var bee_madness: int:
	get: return state.bee_madness
	set(value): state.bee_madness = value
var _bfs_dirty: bool:
	get: return navigation.dirty
	set(value): navigation.dirty = value
var _last_tick_usec: int:
	get: return state.last_tick_usec
	set(value): state.last_tick_usec = value
var profile_enabled: bool:
	get: return state.profile_enabled
	set(value): state.profile_enabled = value

# ---------------------------------------------------------------------------
# Shared geometry/query helpers
# ---------------------------------------------------------------------------

func is_in_bounds(c: Vector2i) -> bool:
	return state.is_in_bounds(c)

func is_wall(c: Vector2i) -> bool:
	return state.is_wall(c)

func has_block_at(c: Vector2i) -> bool:
	return state.has_block_at(c)

func is_sliding_at(c: Vector2i) -> bool:
	return state.is_sliding_at(c)

func is_pushed_block_near(c: Vector2i) -> bool:
	return state.is_pushed_block_near(c)

func is_walkable_for_player(c: Vector2i) -> bool:
	return state.is_walkable_for_player(c)

func can_enemy_enter(c: Vector2i) -> bool:
	return state.can_enemy_enter(c)

func tile_to_local(cell_pos: Vector2i) -> Vector2:
	return (Vector2(cell_pos) + Vector2(0.5, 0.5)) * cell_size

func pos_cells_to_local(p_cells: Vector2) -> Vector2:
	return (p_cells + Vector2(0.5, 0.5)) * cell_size

func tile_to_world(cell_pos: Vector2i) -> Vector2:
	return host.to_global(tile_to_local(cell_pos))

func pos_cells_to_world(p_cells: Vector2) -> Vector2:
	return host.to_global(pos_cells_to_local(p_cells))

func _play_sfx(event_name: String, overrides: Dictionary = {}) -> void:
	if services != null:
		services.play_sfx_named(event_name, overrides)

func _request_shake(intensity: float) -> void:
	if services != null:
		services.request_shake(intensity)

func _spawn_sparkle(world_pos: Vector2, col: Color) -> void:
	if services != null and effects_enabled:
		services.spawn_sparkle_puff(world_pos, col)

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

func _emit_telemetry(kind: String, data: Dictionary) -> void:
	if events != null:
		events.emit_telemetry(kind, data)

func _notify_readout_changed() -> void:
	if events != null:
		events.readout_changed.emit()

func _add_score(points: int) -> void:
	if points <= 0:
		return
	if services != null:
		services.add_score(points)

func _award_score(points: int, reason: String, world_pos: Vector2) -> void:
	if points <= 0:
		return
	_add_score(points)
	if events != null:
		events.score_event.emit(points, reason, world_pos)

func _retire_node(n: Node) -> void:
	if factory != null:
		factory.retire_node(n)

func _update_slide_audio() -> void:
	if services == null:
		return
	if state.sliding_blocks.size() > 0 and not (state.round_over or state.game_over_active):
		var intensity := clampf(float(state.sliding_blocks.size()) * 0.45, 0.3, 1.0)
		services.set_slide_active(true, intensity)
	else:
		services.stop_slide()

func _compact_enemies() -> void:
	state.compact_enemies()

func enemies_remaining() -> int:
	return state.enemies_remaining()

func _get_gm_lives() -> int:
	if services != null:
		return services.get_lives()
	return state.local_lives

func _pick_spawn_cell() -> Dictionary:
	return spawning.pick_spawn_cell()

func _shuffled_vec2i(src: Array[Vector2i]) -> Array[Vector2i]:
	return spawning.shuffled_vec2i(src)

func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	return spawning.find_reachable_floor_cell(prefer_edge)

func _nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	return spawning.nearest_walkable_cell(origin)

func _nearest_free_enemy_cell(origin: Vector2i, used_cells: Dictionary, avoid: Vector2i) -> Vector2i:
	return spawning.nearest_free_enemy_cell(origin, used_cells, avoid)

func _wall_side_of(cell: Vector2i) -> int:
	return rules.wall_side_of(cell)

func _cell_on_wall_side(cell: Vector2i, side: int) -> bool:
	return rules.cell_on_wall_side(cell, side)

func _is_in_same_wall_run(cell: Vector2i) -> bool:
	return rules.is_in_same_wall_run(cell)

func _wall_shake_offset(cell: Vector2i) -> Vector2:
	return rules.wall_shake_offset(cell)

func _is_diamond_cell(c: Vector2i) -> bool:
	return rules.is_diamond_cell(c)

func get_longest_diamond_run() -> int:
	return rules.get_longest_diamond_run()

# Cross-system dispatch (overridden when the method belongs to this system).

func _sweep_crush_enemies(b: Block, seg_a: Vector2, seg_b: Vector2) -> int:
	return combat_system._sweep_crush_enemies(b, seg_a, seg_b)

func _eliminate_enemy(e: Enemy, chain: int, b: Block) -> void:
	combat_system._eliminate_enemy(e, chain, b)

func _anger_random_bee(cause: String) -> bool:
	return combat_system._anger_random_bee(cause)

func anger_enemy(e: Enemy, cause: String) -> void:
	combat_system.anger_enemy(e, cause)

func _is_anger_eligible(e: Enemy) -> bool:
	return combat_system._is_anger_eligible(e)

func stun_enemies_around(center_cell: Vector2i, radius_cells: int, duration: float, ignore_immunity: bool, require_against_wall: bool = false, wall_section: int = 99) -> int:
	return combat_system.stun_enemies_around(center_cell, radius_cells, duration, ignore_immunity, require_against_wall, wall_section)

func trigger_wall_vibration(impact_cell: Vector2i) -> int:
	return combat_system.trigger_wall_vibration(impact_cell)

func _resolve_slow_push_bees() -> void:
	combat_system._resolve_slow_push_bees()

func _check_stunned_squish() -> void:
	combat_system._check_stunned_squish()

func _handle_player_hit() -> void:
	combat_system._handle_player_hit()

func spawn_puff_at_cell(c: Vector2i, col: Color) -> void:
	director.spawn_puff_at_cell(c, col)

func _step_sliding_block(b: Block, dt: float) -> void:
	block_system._step_sliding_block(b, dt)

func _classify_slide_target(next_cell: Vector2i) -> int:
	return block_system._classify_slide_target(next_cell)

func _on_slide_impact(b: Block, next_cell: Vector2i, obstacle: int) -> void:
	block_system._on_slide_impact(b, next_cell, obstacle)

func _settle_block_at(b: Block, stop_cell: Vector2i, evaluate_diamond: bool) -> void:
	block_system._settle_block_at(b, stop_cell, evaluate_diamond)

func _destroy_block_entity(b: Block, cause: String) -> void:
	block_system._destroy_block_entity(b, cause)

func _check_diamond_alignment(anchor: Block) -> void:
	block_system._check_diamond_alignment(anchor)

func regrow_blocks(max_count: int = 4) -> int:
	return block_system.regrow_blocks(max_count)

func count_blocks() -> int:
	return block_system.count_blocks()

func start_reinforcement_now() -> bool:
	return director.start_reinforcement_now()

func _active_enemy_count() -> int:
	return director._active_enemy_count()

func _tick_block_visuals(dt: float) -> void:
	director._tick_block_visuals(dt)

func _resolve_death_end() -> void:
	director._resolve_death_end()

func _respawn_after_hit() -> void:
	director._respawn_after_hit()

func _emit_round_cleared() -> void:
	director._emit_round_cleared()
