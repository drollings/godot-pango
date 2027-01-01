class_name BoardCommon
extends RefCounted

## Single shared plumbing owner for board systems: state, collaborators,
## typed service ports, coordinates, scoring, telemetry and effects helpers.
## Never references any board system (acyclic ownership).

signal visual_dirty_requested(node: CanvasItem)

var state: MatchState = null
var ports: BoardServicePorts = null
var rules: GridRules = null
var navigation: GridNavigation = null
var spawning: GridSpawning = null
var factory: GridEntityFactory = null
var events: BoardEventBus = null
var _host_ref: WeakRef = null
var shake_layer_node: CanvasItem = null


func configure(
	p_state: MatchState,
	p_host: Node2D,
	p_ports: BoardServicePorts,
	p_rules: GridRules,
	p_navigation: GridNavigation,
	p_spawning: GridSpawning,
	p_factory: GridEntityFactory,
	p_events: BoardEventBus,
) -> void:
	state = p_state
	_host_ref = weakref(p_host) if p_host != null else null
	ports = p_ports
	rules = p_rules
	navigation = p_navigation
	spawning = p_spawning
	factory = p_factory
	events = p_events


func host_node() -> Node2D:
	if _host_ref == null:
		return null
	return _host_ref.get_ref() as Node2D


func set_ports(p_ports: BoardServicePorts) -> void:
	ports = p_ports if p_ports != null else BoardServicePorts.new()


# ---------------------------------------------------------------------------
# Coordinates (canonical local formulas live here)
# ---------------------------------------------------------------------------


func tile_to_local(cell_pos: Vector2i) -> Vector2:
	return (Vector2(cell_pos) + Vector2(0.5, 0.5)) * state.cell_size


func pos_cells_to_local(p_cells: Vector2) -> Vector2:
	return (p_cells + Vector2(0.5, 0.5)) * state.cell_size


func local_to_pos_cells(p_local: Vector2) -> Vector2:
	return p_local / state.cell_size - Vector2(0.5, 0.5)


func board_pixel_size() -> Vector2:
	return Vector2(state.width, state.height) * state.cell_size


func tile_to_world(cell_pos: Vector2i) -> Vector2:
	var host_node_ref := host_node()
	return host_node_ref.to_global(tile_to_local(cell_pos)) if host_node_ref != null else tile_to_local(cell_pos)


func pos_cells_to_world(p_cells: Vector2) -> Vector2:
	var host_node_ref := host_node()
	return host_node_ref.to_global(pos_cells_to_local(p_cells)) if host_node_ref != null else pos_cells_to_local(p_cells)


func world_to_tile(world_pos: Vector2) -> Vector2i:
	var host_node_ref := host_node()
	var local_pos: Vector2 = host_node_ref.to_local(world_pos) if host_node_ref != null else world_pos
	var cells: Vector2 = local_to_pos_cells(local_pos)
	return Vector2i(int(floor(cells.x)), int(floor(cells.y)))


# ---------------------------------------------------------------------------
# Typed audio / run / shake convenience (null-port safe)
# ---------------------------------------------------------------------------


func play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
	if ports != null and ports.audio != null:
		ports.audio.play_sfx(event_id, volume_db_override, pitch_override, extra_volume_db)


func play_sfx_overrides(event_id: int, overrides: Dictionary) -> void:
	if ports != null and ports.audio != null:
		ports.audio.play_sfx_overrides(event_id, overrides)


func request_shake(intensity: float) -> void:
	if ports != null and ports.run != null:
		ports.run.request_shake(intensity)


func request_hit_stop(duration: float) -> void:
	if ports != null and ports.run != null:
		ports.run.request_hit_stop(duration)


func get_score() -> int:
	return ports.run.get_score() if ports != null and ports.run != null else 0


func get_seed_base() -> int:
	return ports.run.get_seed_base() if ports != null and ports.run != null else 0


func record_enemy_crushed(chain: int) -> void:
	if ports != null and ports.run != null:
		ports.run.record_enemy_crushed(chain)


func record_diamond_bonus(points: int) -> void:
	if ports != null and ports.run != null:
		ports.run.record_diamond_bonus(points)


func lose_life() -> int:
	if ports != null and ports.run != null:
		return ports.run.lose_life()
	return -1


func round_clear(summary: Dictionary) -> void:
	if ports != null and ports.run != null:
		ports.run.round_clear(summary)


func game_over() -> void:
	if ports != null and ports.run != null:
		ports.run.game_over()


func is_stun_enabled_global() -> bool:
	if ports != null and ports.settings != null:
		return ports.settings.is_stun_enabled_global()
	return true


# ---------------------------------------------------------------------------
# Effects helpers (caller-side effects_enabled guards preserved at sites)
# ---------------------------------------------------------------------------


func spawn_sparkle_puff(world_pos: Vector2, col: Color) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_sparkle_puff(world_pos, col)


func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_score_text(world_pos, content, col, size)


func spawn_block_shatter(world_pos: Vector2, big: bool = false) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_block_shatter(world_pos, big)


func spawn_diamond_burst(world_pos: Vector2) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_diamond_burst(world_pos)


func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_telegraph_ring(pos, radius, col, duration)


func spawn_crush_burst(world_pos: Vector2, col: Color, chain: int = 1) -> void:
	if ports != null and ports.effects != null:
		ports.effects.spawn_crush_burst(world_pos, col, chain)


func clear_effects() -> void:
	if ports != null and ports.effects != null:
		ports.effects.clear_effects()


func spawn_puff_at_cell(c: Vector2i, col: Color) -> void:
	if state == null or not state.effects_enabled:
		return
	spawn_sparkle_puff(tile_to_world(c), col)


# ---------------------------------------------------------------------------
# Scoring / telemetry / lifecycle helpers
# ---------------------------------------------------------------------------


func add_score(points: int) -> void:
	if points <= 0:
		return
	if ports != null and ports.run != null:
		ports.run.add_score(points)


func award_score(points: int, reason: String, world_pos: Vector2) -> void:
	add_score(points)
	if events != null:
		events.score_event.emit(points, reason, world_pos)


func retire_node(n: Node) -> void:
	if factory != null:
		factory.retire_node(n)


func emit_telemetry(kind: String, data: Dictionary) -> void:
	if events != null:
		events.emit_telemetry(kind, data)


func notify_readout_changed() -> void:
	if events != null:
		events.readout_changed.emit()


func update_slide_audio() -> void:
	if ports == null or ports.audio == null or state == null:
		return
	if state.sliding_blocks.size() > 0 and not (state.round_over or state.game_over_active):
		var intensity: float = clampf(float(state.sliding_blocks.size()) * 0.45, 0.3, 1.0)
		ports.audio.set_slide_active(true, intensity)
	else:
		ports.audio.stop_slide()


func get_gm_lives() -> int:
	if ports != null and ports.run != null and ports.run.has_run_state():
		return ports.run.get_lives()
	return state.local_lives


func request_board_redraw() -> void:
	visual_dirty_requested.emit(null)


func request_shake_redraw() -> void:
	visual_dirty_requested.emit(shake_layer_node)


func request_visual_dirty(node: CanvasItem) -> void:
	visual_dirty_requested.emit(node)
