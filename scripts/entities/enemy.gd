class_name Enemy
extends BeeActor

## Sno-Bee / hostile critter enemy.
## - Grid-aligned stepping driven deterministically by GridBoard (`step_sim`).
## - AI FSM states: SPAWNING, PATROL, CHASE, STUNNED (AIStateMachine with `self_driven=false`).
## - Smart corridor BFS chase bias, random intersection turns, vibration stun,
##   and two-layer anti-softlock escape (block digging + reachable-pad relocation).

@warning_ignore("shadowed_global_identifier") const State = AIStates.State
const View = ObliqueView.View

var legacy_board_node: Node = null

var board: Node:
	get:
		return legacy_board_node if legacy_board_node != null else (context.common.host_node() if context != null and context.common != null else null)
	set(value):
		legacy_board_node = value
		context = BoardEntityContext.coerce(value) if value != null else null
var services: GameServices = null
var context: BoardEntityContext = null
var ai_registry: AIStates = null
var _timing_view := EnemyStateTiming.new()
var fsm: AIStateMachine = null
var _movement: EnemyMovement = null

var mover: GridMover = GridMover.new()
var cell: Vector2i:
	get:
		return mover.cell
	set(value):
		mover.cell = value
var from_cell: Vector2i:
	get:
		return mover.from_cell
	set(value):
		mover.from_cell = value
var to_cell: Vector2i:
	get:
		return mover.to_cell
	set(value):
		mover.to_cell = value
var move_t: float:
	get:
		return mover.move_t
	set(value):
		mover.move_t = value
var moving: bool:
	get:
		return mover.moving
	set(value):
		mover.moving = value
var move_dir: Vector2i:
	get:
		return mover.move_dir
	set(value):
		mover.move_dir = value
var last_move_dir: Vector2i = Vector2i.DOWN
var pos: Vector2 = Vector2.ZERO
var facing: Vector2i = Vector2i.DOWN

var base_speed: float = GameTuning.ENEMY_BASE_SPEED_CELLS
var state: int = State.SPAWNING

var body_color: Color = GamePalette.ENEMY_COLORS[0]
var spawn_index: int = 0
var home_cell: Vector2i = Vector2i.ZERO
var origin_block = null  # Block that locks & bursts when this enemy finishes hatching.

# Anti-softlock timers.
var trapped_timer: float = 0.0
var unstuck_timer: float = 0.0
var angry: bool = false  ## Angry bees (angry face) chew the block in front of them when seeking a much more direct route out (damage scales per round).
var chew_cooldown: float = 0.0
var no_path_timer: float = 0.0  ## Seconds spent without a BFS path to the player (angers at the delay).
var knockback_timer: float = 0.0
var knockback_duration: float = 0.14
var kb_from: Vector2 = Vector2.ZERO
var kb_to: Vector2 = Vector2.ZERO

# Visual anim clocks (simulation-driven, never OS clock).
var anim_clock: float = 0.0
var walk_phase: float = 0.0


func setup(p_board, spawn_cell: Vector2i, cfg: LevelConfig, seed_value: int, p_spawn_index: int, initial_telegraph: float, from_hatch_block = null, p_ai_registry: AIStates = null) -> void:
	setup_context(BoardEntityContext.coerce(p_board), spawn_cell, cfg, seed_value, p_spawn_index, initial_telegraph, from_hatch_block, p_ai_registry)


func setup_context(p_context: BoardEntityContext, spawn_cell: Vector2i, cfg: LevelConfig, seed_value: int, p_spawn_index: int, initial_telegraph: float, from_hatch_block = null, p_ai_registry: AIStates = null) -> void:
	context = p_context
	legacy_board_node = p_context.legacy_board() if p_context != null else null
	_ensure_movement()
	services = (p_context.common.legacy_services() if p_context != null and p_context.common != null else null)
	ai_registry = (p_ai_registry if p_ai_registry != null else (p_context.ai_registry if p_context != null and p_context.ai_registry != null else AIStates.shared()))
	angry = p_context != null and p_context.state != null and p_context.state.bees_angry  # shared hive anger state
	config = cfg
	cell = spawn_cell
	from_cell = spawn_cell
	to_cell = spawn_cell
	home_cell = spawn_cell
	pos = Vector2(spawn_cell)
	base_speed = cfg.get_enemy_speed()
	telegraph_duration = maxf(0.05, initial_telegraph)
	telegraph_total = telegraph_duration
	spawn_index = p_spawn_index
	origin_block = from_hatch_block
	rng.seed = seed_value
	state = State.SPAWNING
	z_index = 15
	_assign_body_color()
	_build_fsm()
	if context != null:
		position = context.common.pos_cells_to_local(pos)
	mark_visual_dirty()


func _sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN) -> void:
	if context != null and context.common != null:
		context.common.play_sfx(event_id, volume_db_override, pitch_override)


func mark_visual_dirty() -> void:
	if _visual_pending:
		return
	if context != null and context.common != null:
		_fill_draw_model()
		if VisualDirty.enemy_should_dirty(_draw_model, _queued_model, false):
			if _queued_model == null:
				_queued_model = EnemyDrawModel.new()
			_draw_model.copy_into(_queued_model)
			_visual_pending = true
			context.common.request_visual_dirty(self)
	else:
		queue_redraw()


func _assign_body_color() -> void:
	if config == null:
		return
	if config.enemy_color_index >= 0 and config.enemy_color_index < GamePalette.ENEMY_COLORS.size():
		body_color = GamePalette.ENEMY_COLORS[config.enemy_color_index]
	else:
		body_color = GamePalette.ENEMY_COLORS[spawn_index % GamePalette.ENEMY_COLORS.size()]


func _build_fsm() -> void:
	if fsm != null:
		return
	var registry: AIStates = ai_registry if ai_registry != null else AIStates.shared()
	fsm = AIStateMachine.new()
	fsm.name = "EnemyFSM"
	fsm.self_driven = false
	fsm.state_registry = registry
	for key in registry.order_keys():
		var spec: AIStateSpec = registry.spec_for_key(key)
		if spec == null or spec.state_script == null:
			push_error("Enemy._build_fsm: state '%s' has no script" % String(key))
			continue
		var st := spec.state_script.new() as State
		st.name = spec.node_name
		fsm.add_child(st)
	if not fsm.state_changed.is_connected(_on_fsm_state_changed):
		fsm.state_changed.connect(_on_fsm_state_changed)
	add_child(fsm)
	fsm.set_ai_controller(self)
	fsm.initialize(registry.key_for_enum(State.SPAWNING))
	_sync_state_enum()


func _on_fsm_state_changed(_current_state: State) -> void:
	_sync_state_enum()
	mark_visual_dirty()


func reset_to_spawn(p_cell: Vector2i, telegraph: float) -> void:
	_queued_model = null
	_visual_pending = false
	mover.reset(p_cell)
	pos = Vector2(p_cell)
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	trapped_timer = 0.0
	unstuck_timer = 0.0
	knockback_timer = 0.0
	facing = Vector2i.DOWN
	last_move_dir = Vector2i.DOWN
	stun_immunity_timer = 0.0
	pending_stun_duration = 0.0
	stun_duration_total = GameTuning.STUN_DURATION
	anim_clock = 0.0
	walk_phase = 0.0
	_assign_body_color()
	angry = context != null and bool(context.state.bees_angry)  # sync with shared hive state (cleared on respawn)
	chew_cooldown = 0.0
	no_path_timer = 0.0
	if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
		origin_block.hatch_locked = false
		origin_block.hatch_progress = 0.0
		origin_block.mark_visual_dirty()
	origin_block = null
	telegraph_duration = maxf(0.05, telegraph)
	telegraph_total = telegraph_duration
	if fsm != null:
		var spawning_key := (ai_registry if ai_registry != null else AIStates.shared()).key_for_enum(State.SPAWNING)
		if fsm.current_key == spawning_key:
			fsm.restart_current_state()
		else:
			fsm.transition_to(spawning_key)
	_sync_state_enum()
	if context != null:
		position = context.common.pos_cells_to_local(pos)
	mark_visual_dirty()


func _sync_state_enum() -> void:
	if fsm == null:
		return
	var registry: AIStates = ai_registry if ai_registry != null else AIStates.shared()
	var idx: int = registry.enum_for_key(fsm.current_key)
	if idx >= 0:
		state = idx
	else:
		push_error("Enemy._sync_state_enum: unknown FSM state '%s'" % String(fsm.current_key))
	var spec: AIStateSpec = registry.spec_for_key(fsm.current_key)
	var desired_stunned: bool = spec != null and spec.enum_value == State.STUNNED and not dead
	if context != null and context.state != null:
		context.state.set_enemy_stunned(self, desired_stunned)
	elif board is GridBoard:
		(board as GridBoard).set_enemy_stunned(self, desired_stunned)


func get_state_name() -> String:
	var registry: AIStates = ai_registry if ai_registry != null else AIStates.shared()
	var spec: AIStateSpec = registry.spec_for_key(fsm.current_key) if fsm != null else registry.spec_for_enum(state)
	if spec != null:
		return spec.display_name
	return String(fsm.current_key).to_upper() if fsm != null else ""


## Single derived source of remaining state time, replacing a multi-writer timer field.
func get_state_time_left() -> float:
	if fsm == null or not (fsm.current_state is EnemyAIState):
		return 0.0
	_timing_view.elapsed = fsm.state_elapsed
	_timing_view.telegraph_total = telegraph_total
	_timing_view.patrol_duration = patrol_duration
	_timing_view.chase_duration_total = chase_duration_total
	_timing_view.stun_duration_total = stun_duration_total
	return (fsm.current_state as EnemyAIState).time_left(_timing_view)


func is_hostile() -> bool:
	if dead or fsm == null or not (fsm.current_state is EnemyAIState):
		return false
	return (fsm.current_state as EnemyAIState).is_hostile()


func _ensure_movement() -> void:
	if _movement == null:
		_movement = EnemyMovement.new()
		_movement.setup(self, Callable(self, "_sfx"))


func relocate_to_reachable_cell() -> void:
	_ensure_movement()
	_movement.relocate_to_reachable_cell()


func step_sim(dt: float) -> void:
	if dead or context == null or config == null or fsm == null:
		return
	anim_clock += dt
	stun_immunity_timer = maxf(0.0, stun_immunity_timer - dt)
	chew_cooldown = maxf(0.0, chew_cooldown - dt)

	# Knockback slide from slow-push bee shove: slide to kb_to without self-steering.
	if knockback_timer > 0.0:
		knockback_timer = maxf(0.0, knockback_timer - dt)
		var k_frac := 1.0 - knockback_timer / maxf(0.01, knockback_duration)
		pos = kb_from.lerp(kb_to, clampf(k_frac, 0.0, 1.0))
		if knockback_timer <= 0.0:
			pos = kb_to
		position = context.common.pos_cells_to_local(pos)
		mark_visual_dirty()
		return

	# Digging pause: enemy chews an adjacent BLOCK open (never targets WALL/diamond).
	if dig_timer > 0.0:
		dig_timer -= dt
		if context.state.blocks.has(dig_target_cell):
			var blk = context.state.blocks[dig_target_cell]
			if is_instance_valid(blk) and not blk.destroyed:
				blk.pulse_dig_flash(0.2)
		if dig_timer <= 0.0:
			dig_timer = 0.0
			var broke := false
			if context.state.blocks.has(dig_target_cell):
				var blk = context.state.blocks[dig_target_cell]
				if is_instance_valid(blk) and not blk.destroyed and blk.spec != null and blk.spec.enemy_diggable:
					# Calm dig uses the same normalized damage model as pecks and chews;
					# relocate failsafe (unstuck_timer) is deliberately not reset on a partial dig.
					if blk.apply_crack_damage(GameTuning.ENEMY_DIG_DAMAGE):
						context.shatter_block_at(dig_target_cell, "enemy_dig", false)
						broke = true
					else:
						blk.mark_visual_dirty()
						_sfx(SfxCatalog.Event.CRACK, -5.0, 0.75)
			dig_target_cell = Vector2i(-1, -1)
			trapped_timer = 0.0
			if broke:
				unstuck_timer = 0.0
		position = context.common.pos_cells_to_local(pos)
		mark_visual_dirty()
		return

	# Tick AI state machine (state scripts govern mode transitions & timers).
	fsm.tick(dt)
	if dead:
		return
	_ensure_movement()
	_movement._update_anger(dt)

	match state:
		State.SPAWNING:
			if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
				origin_block.hatch_progress = clampf(1.0 - get_state_time_left() / maxf(telegraph_total, 0.01), 0.0, 1.0)
				origin_block.mark_visual_dirty()

	if fsm.can_move:
		_movement._advance_movement(dt)

	# Player contact check is handled centrally by GridBoard after all entities move.
	position = context.common.pos_cells_to_local(pos)
	if state != State.SPAWNING and context.state.has_block_at(Vector2i(roundi(pos.x), roundi(pos.y))):
		if context != null and context.state != null:
			context.state.overlap_sweep_needed = true
	mark_visual_dirty()


func proximity_aggro_roll() -> bool:
	if context == null or context.state.player == null or config == null:
		return false
	var d := Vector2(pos - Vector2(context.state.player.pos)).length()
	if d <= config.aggro_range_cells:
		return rng.randf() < 0.42
	return false


func should_start_in_chase() -> bool:
	if context == null or context.state.player == null or config == null:
		return false
	var d := pos.distance_to(context.state.player.pos)
	if d <= config.aggro_range_cells * 0.8:
		return rng.randf() < 0.55
	return false


## Shoved by a slow-pushed block to `dest_cell` (smooth visual slide over duration).
func apply_knockback_to(dest_cell: Vector2i, duration: float = 0.14) -> void:
	if dead or context == null:
		return
	kb_from = pos
	kb_to = Vector2(dest_cell)
	knockback_duration = maxf(0.02, duration)
	knockback_timer = knockback_duration
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	# Logical grid cell moves immediately to destination cell.
	cell = dest_cell
	from_cell = dest_cell
	to_cell = dest_cell
	moving = false
	move_t = 0.0
	mark_visual_dirty()


func apply_stun(duration: float, ignore_immunity: bool = false) -> bool:
	if dead or fsm == null or (fsm.current_key == (ai_registry if ai_registry != null else AIStates.shared()).key_for_enum(State.SPAWNING)):
		return false
	if not ignore_immunity and stun_immunity_timer > 0.0:
		return false
	pending_stun_duration = maxf(0.2, duration)
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	trapped_timer = 0.0
	var stunned_key := (ai_registry if ai_registry != null else AIStates.shared()).key_for_enum(State.STUNNED)
	if fsm.current_key == stunned_key:
		fsm.restart_current_state()
	else:
		fsm.transition_to(stunned_key)
	_sync_state_enum()
	mark_visual_dirty()
	return state == State.STUNNED


func complete_spawn() -> void:
	if context == null:
		return
	if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
		origin_block.hatch_locked = false
		origin_block.hatch_progress = 0.0
		if context.state.blocks.has(origin_block.cell) and context.state.blocks[origin_block.cell] == origin_block:
			context.shatter_block_at(origin_block.cell, "hatch_burst", false)  # intentional instant safety clear
		origin_block = null
	# Guarantee cell has no stationary block (safety net).
	if context.state.blocks.has(cell):
		context.shatter_block_at(cell, "hatch_burst", false)
	pos = Vector2(cell)
	from_cell = cell
	to_cell = cell
	moving = false
	move_t = 0.0
	home_cell = cell
	if context != null:
		context.spawn_puff_at_cell(cell, GamePalette.COLOR_BLOCK_SHARD)
	_sfx(SfxCatalog.Event.SHATTER, -6.0, 1.45)
	_sync_state_enum()
	mark_visual_dirty()


func can_be_crushed() -> bool:
	return not dead and state != State.SPAWNING


func crush() -> bool:
	if not can_be_crushed():
		return false
	dead = true
	moving = false
	visible = false
	if context != null and context.state != null:
		context.state.set_enemy_stunned(self, false)
	return true


# ---------------------------------------------------------------------------
# Directional oblique bee rendering (SIDE / FRONT / BACK — never top-down rotated)
# ---------------------------------------------------------------------------


func get_view_mode() -> int:
	return ObliqueView.mode_for(facing)


func get_view_name() -> String:
	return ObliqueView.name_for(facing)


var _renderer: EnemyRenderer = null  ## Bee rendering subsystem (drawn from _draw).
var _draw_model: EnemyDrawModel = null
var _queued_model: EnemyDrawModel = null
var _visual_pending: bool = false


func _get_renderer() -> EnemyRenderer:
	if _renderer == null:
		_renderer = EnemyRenderer.new()
		if _draw_model == null:
			_draw_model = EnemyDrawModel.new()
		_renderer.configure(self, _draw_model)
	return _renderer


func _fill_draw_model() -> void:
	if _draw_model == null:
		_draw_model = EnemyDrawModel.new()
	var m := _draw_model
	m.cell_size = (context.state.cell_size if context != null and context.state != null else GameTuning.CELL_SIZE)
	m.dead = dead
	m.state = state
	m.time_left = get_state_time_left()
	m.telegraph_total = telegraph_total
	m.body_color = body_color
	m.angry = angry
	m.moving = moving
	m.walk_phase = walk_phase
	m.anim_clock = anim_clock
	m.facing = facing
	m.view_mode = ObliqueView.mode_for(facing)
	m.debug_labels = false
	m.debug_label = ""
	if context != null and context.common != null and context.common.ports != null and context.common.ports.run != null:
		m.debug_labels = context.common.ports.run.is_debug_hud()
	elif services != null:
		m.debug_labels = services.is_debug_hud()
	var registry: AIStates = ai_registry if ai_registry != null else AIStates.shared()
	var spec: AIStateSpec = registry.spec_for_enum(state)
	m.debug_label = spec.debug_label if spec != null else ""


func _draw() -> void:
	_visual_pending = false
	_fill_draw_model()
	_get_renderer().draw_enemy()
