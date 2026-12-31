class_name Player
extends Node2D

## Pango — player controller with tight grid-aligned movement, input buffering,
## forgiving cornering/reversal, slow-push walking, and peck-to-launch actions.
##
## Logical position is driven exclusively by `step_sim(dt)` called from GridBoard.
## `pos` is continuous position in cell units (integer = exact tile center).
##
## Rendering uses classic oblique arcade views (never top-down rotated sprites):
## - Moving sideways -> SIDE view (profile, mirrored left/right).
## - Moving down     -> FRONT view (facing toward our perspective).
## - Moving up       -> BACK view (facing away, back of head/body, no face).

const View = ObliqueView.View

var legacy_board_node: Node = null

var board: Node:
	get:
		return legacy_board_node if legacy_board_node != null else (context.common.host_node() if context != null and context.common != null else null)
	set(value):
		legacy_board_node = value
		context = BoardEntityContext.coerce(value) if value != null else null
var context: BoardEntityContext = null
var config: LevelConfig = null
var services: GameServices = null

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
var pos: Vector2 = Vector2.ZERO
var facing: Vector2i = Vector2i.DOWN

var invuln_timer: float = 0.0
var dying: bool = false
var death_anim_time: float = 0.0
var dead: bool = false

var peck_cooldown: float = 0.0

var shove_cooldown: float:
	get:
		return peck_cooldown
	set(value):
		peck_cooldown = value
var push_anim_timer: float = 0.0
var peck_anim_timer: float = 0.0
# Active slow push state (walking into pushable block slowly pushes it):
var push_block_ref: Block = null
var push_dir: Vector2i = Vector2i.ZERO
var push_from_cell: Vector2i = Vector2i.ZERO
var push_block_start: Vector2i = Vector2i.ZERO
var push_block_dest: Vector2i = Vector2i.ZERO
var push_progress: float = 0.0
var bump_dir: Vector2i = Vector2i.ZERO
var bump_timer: float = 0.0
var walk_phase: float = 0.0

# Input buffering.
var held_dir: Vector2i = Vector2i.ZERO
var buffered_dir: Vector2i = Vector2i.ZERO
var buffer_timer: float = 0.0
var _prev_held_dir: Vector2i = Vector2i.ZERO
var _shove_action_pending: bool = false  ## Pending peck request (consumed by step_sim)
var _prev_peck_held: bool = false
var _ignore_peck_until_release: bool = false  ## Avoids a held menu-confirm peck firing on the first gameplay frame.
var _explicit_shove_dir: Vector2i = Vector2i.ZERO

# Virtual input mode for tests / automated bots.
var use_virtual_input: bool = false
var virtual_held_dir: Vector2i = Vector2i.ZERO


func _sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN) -> void:
	if context != null and context.common != null:
		context.common.play_sfx(event_id, volume_db_override, pitch_override)


func _sparkle(sparkle_pos: Vector2, col: Color) -> void:
	if context != null and context.common != null:
		context.common.spawn_sparkle_puff(sparkle_pos, col)


func mark_visual_dirty() -> void:
	if _visual_pending:
		return
	if context != null and context.common != null:
		_fill_draw_model()
		if VisualDirty.player_should_dirty(_draw_model, _queued_model, false):
			if _queued_model == null:
				_queued_model = PlayerDrawModel.new()
			_draw_model.copy_into(_queued_model)
			_visual_pending = true
			context.common.request_visual_dirty(self)
	else:
		queue_redraw()


func setup(p_board, spawn_cell: Vector2i, cfg: LevelConfig) -> void:
	setup_context(BoardEntityContext.coerce(p_board), spawn_cell, cfg)


func setup_context(p_context: BoardEntityContext, spawn_cell: Vector2i, cfg: LevelConfig) -> void:
	context = p_context
	legacy_board_node = p_context.legacy_board() if p_context != null else null
	services = (p_context.common.legacy_services() if p_context != null and p_context.common != null else null)
	config = cfg
	mover.reset(spawn_cell)
	pos = Vector2(spawn_cell)
	facing = Vector2i.DOWN
	invuln_timer = cfg.spawn_invuln_duration if cfg != null else GameTuning.SPAWN_INVULN_DURATION
	visible = true
	dying = false
	dead = false
	z_index = 20
	_ignore_peck_until_release = Input.is_action_pressed("action_peck")
	if context != null:
		position = context.common.pos_cells_to_local(pos)
	mark_visual_dirty()


func reset_for_spawn(spawn_cell: Vector2i, invuln_duration: float) -> void:
	_queued_model = null
	_visual_pending = false
	_abort_slow_push()
	push_block_ref = null
	peck_anim_timer = 0.0
	_prev_peck_held = false
	mover.reset(spawn_cell)
	pos = Vector2(spawn_cell)
	facing = Vector2i.DOWN
	dying = false
	dead = false
	death_anim_time = 0.0
	invuln_timer = invuln_duration
	peck_cooldown = 0.0
	push_anim_timer = 0.0
	buffered_dir = Vector2i.ZERO
	buffer_timer = 0.0
	held_dir = Vector2i.ZERO
	_prev_held_dir = Vector2i.ZERO
	virtual_held_dir = Vector2i.ZERO
	_shove_action_pending = false
	_explicit_shove_dir = Vector2i.ZERO
	_ignore_peck_until_release = Input.is_action_pressed("action_peck")
	visible = true
	if context != null:
		position = context.common.pos_cells_to_local(pos)
	mark_visual_dirty()


func start_death_anim() -> void:
	_abort_slow_push()
	dying = true
	death_anim_time = 0.0
	moving = false
	move_t = 0.0
	pos = Vector2(get_reference_cell())
	buffered_dir = Vector2i.ZERO
	buffer_timer = 0.0
	held_dir = Vector2i.ZERO
	virtual_held_dir = Vector2i.ZERO
	_shove_action_pending = false
	_explicit_shove_dir = Vector2i.ZERO
	mark_visual_dirty()


func get_reference_cell() -> Vector2i:
	return mover.reference_cell()


func get_view_mode() -> int:
	return ObliqueView.mode_for(facing)


func get_view_name() -> String:
	return ObliqueView.name_for(facing)


func poll_input() -> void:
	if use_virtual_input or dying or dead:
		return
	var raw := Vector2i.ZERO
	var up := Input.is_action_pressed("move_up")
	var down := Input.is_action_pressed("move_down")
	var left := Input.is_action_pressed("move_left")
	var right := Input.is_action_pressed("move_right")
	if right and not left:
		raw = Vector2i.RIGHT
	elif left and not right:
		raw = Vector2i.LEFT
	elif down and not up:
		raw = Vector2i.DOWN
	elif up and not down:
		raw = Vector2i.UP

	if Input.is_action_just_pressed("move_up"):
		buffered_dir = Vector2i.UP
		buffer_timer = GameTuning.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_down"):
		buffered_dir = Vector2i.DOWN
		buffer_timer = GameTuning.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_left"):
		buffered_dir = Vector2i.LEFT
		buffer_timer = GameTuning.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_right"):
		buffered_dir = Vector2i.RIGHT
		buffer_timer = GameTuning.INPUT_BUFFER_TIME
	elif raw != _prev_held_dir and raw != Vector2i.ZERO:
		buffered_dir = raw
		buffer_timer = GameTuning.INPUT_BUFFER_TIME

	_prev_held_dir = raw
	held_dir = raw
	var peck_now := Input.is_action_pressed("action_peck")
	if _ignore_peck_until_release:
		if peck_now:
			_prev_peck_held = true
			return
		_ignore_peck_until_release = false
	if (peck_now and not _prev_peck_held) or Input.is_action_just_pressed("action_peck"):
		_shove_action_pending = true
	_prev_peck_held = peck_now


# ---------------------------------------------------------------------------
# Virtual input API (deterministic tests & bot verification)
# ---------------------------------------------------------------------------


func set_virtual_held(dir: Vector2i) -> void:
	use_virtual_input = true
	if dir != virtual_held_dir and dir != Vector2i.ZERO:
		buffered_dir = dir
		buffer_timer = GameTuning.INPUT_BUFFER_TIME
	virtual_held_dir = dir
	held_dir = dir


func trigger_virtual_peck(dir: Vector2i = Vector2i.ZERO) -> void:
	use_virtual_input = true
	if dir != Vector2i.ZERO:
		facing = dir
		_explicit_shove_dir = dir
	_shove_action_pending = true


func trigger_virtual_shove(dir: Vector2i = Vector2i.ZERO) -> void:
	trigger_virtual_peck(dir)  ## Legacy alias.


## Suppresses peck edges while the menu-confirm peck key remains physically held.
func suppress_peck_until_release() -> void:
	_ignore_peck_until_release = true
	_prev_peck_held = true
	_shove_action_pending = false


func clear_virtual_input() -> void:
	virtual_held_dir = Vector2i.ZERO
	held_dir = Vector2i.ZERO
	buffered_dir = Vector2i.ZERO
	buffer_timer = 0.0
	_shove_action_pending = false
	_explicit_shove_dir = Vector2i.ZERO
	_prev_peck_held = false


# ---------------------------------------------------------------------------
# Deterministic simulation step (called by GridBoard at FIXED_DT)
# ---------------------------------------------------------------------------


func step_sim(dt: float) -> void:
	if dead or context == null or config == null:
		return
	if dying:
		death_anim_time += dt
		mark_visual_dirty()
		return

	invuln_timer = maxf(0.0, invuln_timer - dt)
	peck_cooldown = maxf(0.0, peck_cooldown - dt)
	push_anim_timer = maxf(0.0, push_anim_timer - dt)
	peck_anim_timer = maxf(0.0, peck_anim_timer - dt)
	bump_timer = maxf(0.0, bump_timer - dt)
	buffer_timer = maxf(0.0, buffer_timer - dt)
	if use_virtual_input:
		held_dir = virtual_held_dir

	_step_walk(config.get_player_speed() * dt)
	_step_peck_action()
	if _step_slow_push(dt):
		return

	var render_pos := pos
	if bump_timer > 0.0:
		render_pos += Vector2(bump_dir) * sin(bump_timer / 0.12 * PI) * 0.12
	position = context.common.pos_cells_to_local(render_pos)
	mark_visual_dirty()


func _step_walk(budget: float) -> void:
	var want_dir: Vector2i = buffered_dir if buffer_timer > 0.0 else held_dir
	var safety_iter := 0

	while budget > 0.00001 and safety_iter < 8:
		safety_iter += 1
		if push_block_ref != null:
			break  # Active slow push owns movement; walking/corner logic must not mutate its cells.
		if not moving:
			if want_dir == Vector2i.ZERO:
				break
			facing = want_dir
			if context.state.is_walkable_for_player(cell + want_dir):
				_begin_step(want_dir)
			else:
				if context.state.has_block_at(cell + want_dir):
					# Walking into a block never launches it — the peck key sends blocks flying.
					# (Slow push itself is handled below; diamonds cannot be slow-pushed at all.)
					# Face the block and give a gentle bump cue on a fresh press.
					if buffer_timer > 0.0 and buffered_dir == want_dir:
						_trigger_wall_bump(want_dir)
						buffer_timer = 0.0
						want_dir = (held_dir if (held_dir != want_dir and held_dir != Vector2i.ZERO and not context.state.has_block_at(cell + held_dir)) else Vector2i.ZERO)
					budget = 0.0
					break
				else:
					# Wall bump feedback only once per fresh direction press.
					if buffer_timer > 0.0 and buffered_dir == want_dir:
						_trigger_wall_bump(want_dir)
						buffer_timer = 0.0
						want_dir = held_dir if held_dir != want_dir else Vector2i.ZERO
					budget = 0.0
					break

		if not moving:
			break

		# Corner / reversal logic while mid-step.
		var pref: Vector2i = buffered_dir if buffer_timer > 0.0 else held_dir
		if pref != Vector2i.ZERO and pref != move_dir:
			if pref == -move_dir:
				mover.reverse_step()
				facing = pref
				want_dir = pref
			else:
				var window_frac := GameTuning.CORNER_SNAP_CELLS
				if move_t >= 1.0 - window_frac and context.state.can_turn_from(to_cell, pref):
					budget = maxf(0.0, budget - (1.0 - move_t))
					mover.finish_to_cell()
					pos = Vector2(cell)
					want_dir = pref
					continue
				elif move_t <= window_frac and context.state.can_turn_from(from_cell, pref):
					mover.cancel_at(from_cell)
					pos = Vector2(cell)
					want_dir = pref
					continue

		var advance := minf(budget, mover.remaining())
		budget -= advance
		walk_phase += advance * TAU * 1.5
		mover.advance_by(advance)
		pos = mover.pos_for()


func _step_peck_action() -> void:
	# Peck action (`action_peck`, Space / Z / X) — Pango pecks blocks flying.
	if _shove_action_pending:
		_shove_action_pending = false
		var peck_dir := _explicit_shove_dir if _explicit_shove_dir != Vector2i.ZERO else (held_dir if held_dir != Vector2i.ZERO else facing)
		_explicit_shove_dir = Vector2i.ZERO
		if peck_dir != Vector2i.ZERO:
			if push_block_ref != null:
				_abort_slow_push()
			facing = peck_dir
			var ref_c := get_reference_cell()
			var target := ref_c + peck_dir
			peck_anim_timer = GameTuning.PECK_ANIM_DURATION
			if context.state.has_block_at(target):
				if peck_cooldown <= 0.0:
					_perform_peck(target, peck_dir)
			elif context.state.is_wall(target):
				# Pecking the WALL directly kicks it: wave-shake + every wall-side bee stunned.
				if peck_cooldown <= 0.0:
					_perform_wall_peck(target, peck_dir)
			else:
				_sfx(SfxCatalog.Event.PUSH, -12.0, 1.45)


func _step_slow_push(dt: float) -> bool:
	# Slow push: walking into a pushable block slowly pushes it (player follows in lockstep).
	var want_dir: Vector2i = buffered_dir if buffer_timer > 0.0 else held_dir
	var want_push: bool = push_block_ref != null or (want_dir != Vector2i.ZERO and context.can_slow_push_block(cell + want_dir, want_dir))
	if want_push:
		var time_left := dt
		var guard_p := 0
		while time_left > 0.000001 and guard_p < 4:
			guard_p += 1
			if push_block_ref == null:
				if want_dir == Vector2i.ZERO or not context.can_slow_push_block(cell + want_dir, want_dir):
					break
				_begin_slow_push_on(context.state.blocks[cell + want_dir], cell + want_dir, want_dir)
			var spd := maxf(0.05, config.get_push_speed())
			var slice := minf(time_left, (1.0 - push_progress) / spd)
			push_progress += slice * spd
			time_left -= slice
			walk_phase += slice * spd * TAU * 1.3
			push_anim_timer = maxf(push_anim_timer, 0.10)
			if push_block_ref != null and is_instance_valid(push_block_ref):
				push_block_ref.pos = Vector2(push_block_start) + Vector2(push_dir) * push_progress
				push_block_ref.position = context.common.pos_cells_to_local(push_block_ref.pos)
			pos = Vector2(push_from_cell) + Vector2(push_dir) * push_progress
			if push_progress >= 0.99999:
				_finish_slow_push_step()
		position = context.common.pos_cells_to_local(pos)
		mark_visual_dirty()
		return true
	return false


func _begin_step(dir: Vector2i) -> void:
	mover.begin_step(dir)
	facing = dir


func _perform_peck(target: Vector2i, dir: Vector2i) -> void:
	peck_cooldown = GameTuning.PECK_COOLDOWN
	peck_anim_timer = GameTuning.PECK_ANIM_DURATION
	push_anim_timer = 0.0
	facing = dir
	context.peck_block_at(target, dir)
	_sfx(SfxCatalog.Event.KICK)
	_sparkle(context.common.tile_to_world(target), GamePalette.COLOR_BLOCK_CREAM)


func _perform_wall_peck(wall_cell: Vector2i, dir: Vector2i) -> void:
	peck_cooldown = GameTuning.PECK_COOLDOWN
	peck_anim_timer = GameTuning.PECK_ANIM_DURATION
	push_anim_timer = 0.0
	facing = dir
	context.trigger_wall_vibration(wall_cell)
	_sfx(SfxCatalog.Event.CLINK, NAN, 0.7)
	_sparkle(context.common.tile_to_world(wall_cell), GamePalette.COLOR_BLOCK_CREAM)


func _begin_slow_push_on(b: Block, target: Vector2i, dir: Vector2i) -> void:
	push_block_ref = b
	push_dir = dir
	push_from_cell = cell
	push_block_start = target
	push_block_dest = target + dir
	push_progress = 0.0
	from_cell = cell
	to_cell = cell
	move_t = 0.0
	moving = true
	move_dir = dir
	facing = dir
	context.begin_slow_push(b, dir)


func _finish_slow_push_step() -> void:
	var b := push_block_ref
	push_block_ref = null
	push_progress = 0.0
	if b != null and is_instance_valid(b):
		context.finish_slow_push(b, push_block_dest)
	mover.reset(push_block_start)  # Player moves into block's previous cell.
	pos = Vector2(cell)


func _abort_slow_push() -> void:
	if push_block_ref != null:
		var b := push_block_ref
		var snap := push_block_dest if push_progress >= 0.5 else push_block_start
		push_block_ref = null
		push_progress = 0.0
		if is_instance_valid(b) and not b.destroyed and context != null:
			context.finish_slow_push(b, snap)
	push_dir = Vector2i.ZERO
	push_block_dest = Vector2i.ZERO
	mover.reset(cell)
	pos = Vector2(cell)
	if context != null:
		position = context.common.pos_cells_to_local(pos)


func _trigger_wall_bump(dir: Vector2i) -> void:
	bump_dir = dir
	bump_timer = 0.12
	_sfx(SfxCatalog.Event.BUMP, -4.0, NAN)


# ---------------------------------------------------------------------------
# Drawing delegation (owner: PlayerRenderer)
# ---------------------------------------------------------------------------

var _renderer: PlayerRenderer = null
var _draw_model: PlayerDrawModel = null
var _queued_model: PlayerDrawModel = null
var _visual_pending: bool = false


func _get_renderer() -> PlayerRenderer:
	if _renderer == null:
		_renderer = PlayerRenderer.new()
		if _draw_model == null:
			_draw_model = PlayerDrawModel.new()
		_renderer.configure(self, _draw_model)
	return _renderer


func _fill_draw_model() -> void:
	if _draw_model == null:
		_draw_model = PlayerDrawModel.new()
	var m := _draw_model
	m.cell_size = (context.state.cell_size if context != null and context.state != null else GameTuning.CELL_SIZE)
	m.dying = dying
	m.invuln_timer = invuln_timer
	m.death_anim_time = death_anim_time
	m.walk_phase = walk_phase
	m.moving = moving
	m.push_anim_timer = push_anim_timer
	m.has_push_block = push_block_ref != null
	m.peck_anim_timer = peck_anim_timer
	m.facing = facing
	m.view_mode = ObliqueView.mode_for(facing)
	m.debug_hud = false
	if context != null and context.common != null and context.common.ports != null and context.common.ports.run != null:
		m.debug_hud = context.common.ports.run.is_debug_hud()
	elif services != null:
		m.debug_hud = services.is_debug_hud()


func _draw() -> void:
	_visual_pending = false
	_fill_draw_model()
	_get_renderer().draw_player()


func push_lunge_val() -> float:
	return GameTuning.push_lunge_value(push_anim_timer)
