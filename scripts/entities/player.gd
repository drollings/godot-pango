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

enum View { SIDE, FRONT, BACK }

var board = null
var config: LevelConfig = null

var cell: Vector2i = Vector2i.ZERO
var from_cell: Vector2i = Vector2i.ZERO
var to_cell: Vector2i = Vector2i.ZERO
var move_t: float = 0.0
var moving: bool = false
var move_dir: Vector2i = Vector2i.ZERO
var pos: Vector2 = Vector2.ZERO
var facing: Vector2i = Vector2i.DOWN

var invuln_timer: float = 0.0
var dying: bool = false
var death_anim_time: float = 0.0
var dead: bool = false

var shove_cooldown: float = 0.0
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

func setup(p_board, spawn_cell: Vector2i, cfg: LevelConfig) -> void:
	board = p_board
	config = cfg
	cell = spawn_cell
	from_cell = spawn_cell
	to_cell = spawn_cell
	pos = Vector2(spawn_cell)
	facing = Vector2i.DOWN
	invuln_timer = cfg.spawn_invuln_duration if cfg != null else GameConfig.SPAWN_INVULN_DURATION
	visible = true
	dying = false
	dead = false
	z_index = 20
	_ignore_peck_until_release = Input.is_action_pressed("action_peck")
	if board != null:
		position = board.pos_cells_to_local(pos)
	queue_redraw()

func reset_for_spawn(spawn_cell: Vector2i, invuln_duration: float) -> void:
	_abort_slow_push()
	push_block_ref = null
	peck_anim_timer = 0.0
	_prev_peck_held = false
	cell = spawn_cell
	from_cell = spawn_cell
	to_cell = spawn_cell
	pos = Vector2(spawn_cell)
	move_t = 0.0
	moving = false
	move_dir = Vector2i.ZERO
	facing = Vector2i.DOWN
	dying = false
	dead = false
	death_anim_time = 0.0
	invuln_timer = invuln_duration
	shove_cooldown = 0.0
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
	if board != null:
		position = board.pos_cells_to_local(pos)
	queue_redraw()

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
	queue_redraw()

func get_reference_cell() -> Vector2i:
	if moving and move_t < 0.5:
		return from_cell
	return to_cell

func is_invulnerable() -> bool:
	return invuln_timer > 0.0 or dying or dead

## Which directional sprite view is shown: SIDE (left/right), FRONT (down), BACK (up).
func get_view_mode() -> int:
	if facing.y < 0:
		return View.BACK
	if facing.y > 0:
		return View.FRONT
	return View.SIDE

func get_view_name() -> String:
	return View.keys()[get_view_mode()]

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
		buffer_timer = GameConfig.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_down"):
		buffered_dir = Vector2i.DOWN
		buffer_timer = GameConfig.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_left"):
		buffered_dir = Vector2i.LEFT
		buffer_timer = GameConfig.INPUT_BUFFER_TIME
	elif Input.is_action_just_pressed("move_right"):
		buffered_dir = Vector2i.RIGHT
		buffer_timer = GameConfig.INPUT_BUFFER_TIME
	elif raw != _prev_held_dir and raw != Vector2i.ZERO:
		buffered_dir = raw
		buffer_timer = GameConfig.INPUT_BUFFER_TIME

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
		buffer_timer = GameConfig.INPUT_BUFFER_TIME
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
	if dead or board == null or config == null:
		return
	if dying:
		death_anim_time += dt
		queue_redraw()
		return

	invuln_timer = maxf(0.0, invuln_timer - dt)
	shove_cooldown = maxf(0.0, shove_cooldown - dt)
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
	position = board.pos_cells_to_local(render_pos)
	queue_redraw()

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
			if board.is_walkable_for_player(cell + want_dir):
				_begin_step(want_dir)
			else:
				if board.has_block_at(cell + want_dir):
					# Walking into a block never launches it — the peck key sends blocks flying.
					# (Slow push itself is handled below; diamonds cannot be slow-pushed at all.)
					# Face the block and give a gentle bump cue on a fresh press.
					if buffer_timer > 0.0 and buffered_dir == want_dir:
						_trigger_wall_bump(want_dir)
						buffer_timer = 0.0
						want_dir = held_dir if (held_dir != want_dir and held_dir != Vector2i.ZERO and not board.has_block_at(cell + held_dir)) else Vector2i.ZERO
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
				var old_from := from_cell
				from_cell = to_cell
				to_cell = old_from
				move_t = 1.0 - move_t
				move_dir = pref
				facing = pref
				want_dir = pref
			else:
				var window_frac := GameConfig.CORNER_SNAP_CELLS
				if move_t >= 1.0 - window_frac and board.can_turn_from(to_cell, pref):
					budget = maxf(0.0, budget - (1.0 - move_t))
					pos = Vector2(to_cell)
					cell = to_cell
					from_cell = to_cell
					moving = false
					move_t = 0.0
					move_dir = Vector2i.ZERO
					want_dir = pref
					continue
				elif move_t <= window_frac and board.can_turn_from(from_cell, pref):
					pos = Vector2(from_cell)
					cell = from_cell
					to_cell = from_cell
					moving = false
					move_t = 0.0
					move_dir = Vector2i.ZERO
					want_dir = pref
					continue

		var avail := 1.0 - move_t
		var advance := minf(budget, avail)
		move_t += advance
		budget -= advance
		walk_phase += advance * TAU * 1.5
		pos = Vector2(from_cell) + Vector2(move_dir) * move_t
		if move_t >= 0.99999:
			pos = Vector2(to_cell)
			cell = to_cell
			from_cell = to_cell
			moving = false
			move_t = 0.0
			move_dir = Vector2i.ZERO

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
			peck_anim_timer = GameConfig.PECK_ANIM_DURATION
			if board.has_block_at(target):
				if shove_cooldown <= 0.0:
					_perform_peck(target, peck_dir)
			elif board.is_wall(target):
				# Pecking the WALL directly kicks it: wave-shake + every wall-side bee stunned.
				if shove_cooldown <= 0.0:
					_perform_wall_peck(target, peck_dir)
			else:
				GameConfig.play_sfx_named("PUSH", {"volume_db": -12.0, "pitch": 1.45})

func _step_slow_push(dt: float) -> bool:
	# Slow push: walking into a pushable block slowly pushes it (player follows in lockstep).
	var want_dir: Vector2i = buffered_dir if buffer_timer > 0.0 else held_dir
	var want_push: bool = push_block_ref != null or (want_dir != Vector2i.ZERO and board.can_slow_push_block(cell + want_dir, want_dir))
	if want_push:
		var time_left := dt
		var guard_p := 0
		while time_left > 0.000001 and guard_p < 4:
			guard_p += 1
			if push_block_ref == null:
				if want_dir == Vector2i.ZERO or not board.can_slow_push_block(cell + want_dir, want_dir):
					break
				_begin_slow_push_on(board.blocks[cell + want_dir], cell + want_dir, want_dir)
			var spd := maxf(0.05, config.get_push_speed())
			var slice := minf(time_left, (1.0 - push_progress) / spd)
			push_progress += slice * spd
			time_left -= slice
			walk_phase += slice * spd * TAU * 1.3
			push_anim_timer = maxf(push_anim_timer, 0.10)
			if push_block_ref != null and is_instance_valid(push_block_ref):
				push_block_ref.pos = Vector2(push_block_start) + Vector2(push_dir) * push_progress
				push_block_ref.position = board.pos_cells_to_local(push_block_ref.pos)
				push_block_ref.queue_redraw()
			pos = Vector2(push_from_cell) + Vector2(push_dir) * push_progress
			if push_progress >= 0.99999:
				_finish_slow_push_step()
		position = board.pos_cells_to_local(pos)
		queue_redraw()
		return true
	return false

func _begin_step(dir: Vector2i) -> void:
	from_cell = cell
	to_cell = cell + dir
	move_t = 0.0
	moving = true
	move_dir = dir
	facing = dir

func _perform_peck(target: Vector2i, dir: Vector2i) -> void:
	shove_cooldown = GameConfig.SHOVE_COOLDOWN
	peck_anim_timer = GameConfig.PECK_ANIM_DURATION
	push_anim_timer = 0.0
	facing = dir
	board.peck_block_at(target, dir)
	GameConfig.play_sfx_named("PECK")
	if GameConfig.fx() != null:
		GameConfig.fx().call("spawn_sparkle_puff", board.tile_to_world(target), GameConfig.COLOR_BLOCK_CREAM)

func _perform_wall_peck(wall_cell: Vector2i, dir: Vector2i) -> void:
	shove_cooldown = GameConfig.SHOVE_COOLDOWN
	peck_anim_timer = GameConfig.PECK_ANIM_DURATION
	push_anim_timer = 0.0
	facing = dir
	board.trigger_wall_vibration(wall_cell)
	GameConfig.play_sfx_named("CLINK", {"pitch": 0.7})
	if GameConfig.fx() != null:
		GameConfig.fx().call("spawn_sparkle_puff", board.tile_to_world(wall_cell), GameConfig.COLOR_BLOCK_CREAM)

func _perform_shove(target: Vector2i, dir: Vector2i) -> void:
	_perform_peck(target, dir)  ## Legacy alias.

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
	board.begin_slow_push(b, dir)

func _finish_slow_push_step() -> void:
	var b := push_block_ref
	push_block_ref = null
	push_progress = 0.0
	if b != null and is_instance_valid(b):
		board.finish_slow_push(b, push_block_dest)
	cell = push_block_start  # Player moves into block's previous cell.
	from_cell = cell
	to_cell = cell
	pos = Vector2(cell)
	move_t = 0.0
	moving = false
	move_dir = Vector2i.ZERO

func _abort_slow_push() -> void:
	if push_block_ref != null:
		var b := push_block_ref
		var snap := push_block_dest if push_progress >= 0.5 else push_block_start
		push_block_ref = null
		push_progress = 0.0
		if is_instance_valid(b) and not b.destroyed and board != null:
			board.finish_slow_push(b, snap)
	push_dir = Vector2i.ZERO
	push_block_dest = Vector2i.ZERO
	moving = false
	move_t = 0.0
	move_dir = Vector2i.ZERO
	from_cell = cell
	to_cell = cell
	pos = Vector2(cell)
	if board != null:
		position = board.pos_cells_to_local(pos)

func _trigger_wall_bump(dir: Vector2i) -> void:
	bump_dir = dir
	bump_timer = 0.12
	GameConfig.play_sfx_named("BUMP", {"volume_db": -4.0})

# ---------------------------------------------------------------------------
# Directional oblique sprite drawing (SIDE / FRONT / BACK — never rotated top-down)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if board == null:
		return
	var cell_px: float = float(board.cell_size)
	var r := cell_px * 0.34

	if not dying and invuln_timer > 0.0 and fmod(invuln_timer, 0.16) < 0.075:
		draw_arc(Vector2.ZERO, r + 3.0, 0, TAU, 28, Color(0.6, 1.0, 0.65, 0.42), 2.0, true)
		_draw_invuln_ring(r)
		return
	if dying:
		_draw_death(r)
		return

	# Soft floor shadow (upright screen-space ellipse).
	GameConfig.draw_ellipse(self, Vector2(0, r * 1.02), Vector2(r * 0.85, r * 0.3), Color(0, 0, 0, 0.5))

	var bob := -absf(sin(walk_phase)) * 2.2 if moving else 0.0
	var push_lunge := sin(push_anim_timer / GameConfig.PUSH_ANIM_DURATION * PI) * 3.0 if push_anim_timer > 0.0 else 0.0
	# Peck: the BODY leans forward toward the target block — head/upper body
	# shifts forward (feet stay planted, beak shape unchanged; it does not grow).
	var peck_ext := _current_peck_ext()
	var peck_jab := peck_ext * 2.5
	var lean := peck_ext * r * 0.34
	var mode := get_view_mode()

	match mode:
		View.SIDE:
			var flip := -1.0 if facing.x < 0 else 1.0
			# Pure horizontal mirror (unrotated vertical axis).
			draw_set_transform(Vector2((push_lunge + peck_jab) * flip, bob), 0.0, Vector2(flip, 1.0))
			_draw_side(r, lean)
		View.FRONT:
			draw_set_transform(Vector2(0, bob + peck_jab), 0.0, Vector2(1.0 + (0.08 if push_anim_timer > 0.0 else 0.0), 1.0))
			_draw_front(r, push_lunge, lean)
		View.BACK:
			draw_set_transform(Vector2(0, bob - peck_jab), 0.0, Vector2(1.0, 1.0))
			_draw_back(r, lean)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if invuln_timer > 0.0:
		_draw_invuln_ring(r)

	var gm := GameConfig.gm()
	if gm != null and bool(gm.get("debug_hud")):
		var fpx := Vector2(facing) * (r + 8.0)
		draw_line(Vector2.ZERO, fpx, GameConfig.COLOR_HUD_ACCENT, 2.0, true)

func _pango_outline_ring(c: Vector2, rad: float, fill_col: Color) -> void:
	draw_circle(c, rad + 1.8, GameConfig.COLOR_PANGO_OUTLINE)
	draw_circle(c, rad, fill_col)

func _draw_foot_px(pos: Vector2, rx: float, ry: float) -> void:
	GameConfig.draw_ellipse(self, pos, Vector2(rx, ry), GameConfig.COLOR_PANGO_BEAK, Color("7a4b12"), 1.6, 0.0, 16)

func _draw_side(r: float, lean: float = 0.0) -> void:
	# lean = forward (local +X) shift of head/upper body during a peck; feet/tail planted.
	# Drawn facing +X (right); mirrored horizontally for left.
	var step_off := sin(walk_phase) * 3.6 if moving else 0.0
	# Little pale-yellow tail tuft at the back (-X) — signature Pango.jpg yellow tail accent.
	var tail := PackedVector2Array([
		Vector2(-r * 0.88, r * 0.35),
		Vector2(-r * 1.18, r * 0.72),
		Vector2(-r * 0.72, r * 0.82),
	])
	draw_colored_polygon(tail, GameConfig.COLOR_PANGO_BEAK)
	draw_polyline(PackedVector2Array([tail[0], tail[1], tail[2]]), Color("7a4b12"), 1.5, true)

	# Feet along bottom (stepping forward/back along X).
	_draw_foot_px(Vector2(-r * 0.22 - step_off, r * 0.98), r * 0.34, r * 0.17)
	_draw_foot_px(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.34, r * 0.17)

	# Plump teardrop body (rounded head/belly, upright).
	var body_pts := _ellipse_poly(Vector2(lean * 0.55, -r * 0.04), Vector2(r * 0.98, r * 1.04))
	_poly_outlined(body_pts, GameConfig.COLOR_PANGO_GREEN, GameConfig.COLOR_PANGO_OUTLINE, 2.4)
	# Lighter upper-left sheen on head.
	draw_arc(Vector2(-r * 0.12 + lean * 0.55, -r * 0.15), r * 0.66, -2.5, -1.3, 12, GameConfig.COLOR_PANGO_LIGHT, 2.4, true)
	# Belly shade on rear-lower side.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.38 + lean * 0.45, r * 0.3), Vector2(r * 0.42, r * 0.46), GameConfig.COLOR_PANGO_DARK)

	# Flipper on side (swings with walk, thrusts forward on push).
	var f_ext := push_lunge_val() * 1.4
	if push_block_ref != null:
		f_ext += 5.0
	var flipper_c := Vector2(-r * 0.05 + f_ext + lean * 0.7, r * 0.22 + (sin(walk_phase) * 1.8 if moving else 0.0))
	GameConfig.draw_ellipse(self, flipper_c, Vector2(r * 0.36, r * 0.2), GameConfig.COLOR_PANGO_DARK, GameConfig.COLOR_PANGO_OUTLINE, 1.6, 0.25, 16)

	# Big eye (side profile -> single large eye) with a large cartoony round pupil.
	var eye_p := Vector2(r * 0.34 + lean, -r * 0.30)
	draw_circle(eye_p, r * 0.39, GameConfig.COLOR_PANGO_OUTLINE)
	draw_circle(eye_p, r * 0.32, GameConfig.COLOR_PANGO_BELLY)
	var pupil_c := eye_p + Vector2(r * 0.07, r * 0.02)
	var pupil_r := r * 0.19
	draw_circle(pupil_c, pupil_r, Color("10160c"))
	draw_circle(pupil_c + Vector2(-pupil_r * 0.35, -pupil_r * 0.4), maxf(1.6, pupil_r * 0.32), Color.WHITE)

	# Warm yellow beak pointing forward (+X), opens on shove.
	var open_amt := push_lunge_val() * 1.4
	var b_base_x := r * 0.86 + lean  # shifted with the leaning head; beak length unchanged
	var tip_x := r * (1.44 if push_anim_timer <= 0.0 else 1.52) + lean
	var top_pt := Vector2(b_base_x, -r * 0.10 - open_amt)
	var bot_pt := Vector2(b_base_x, r * 0.20 + open_amt * 0.6)
	var beak := PackedVector2Array([top_pt, bot_pt, Vector2(tip_x, r * 0.05)])
	draw_colored_polygon(beak, GameConfig.COLOR_PANGO_BEAK)
	draw_polyline(PackedVector2Array([top_pt, Vector2(tip_x, r * 0.05), bot_pt]), Color("7a4b12"), 1.8, true)

func push_lunge_val() -> float:
	return sin(push_anim_timer / GameConfig.PUSH_ANIM_DURATION * PI) if push_anim_timer > 0.0 else 0.0

func _draw_front(r: float, push_lunge: float = 0.0, lean: float = 0.0) -> void:
	# lean = downward (toward viewer/block) shift of head/upper body during a peck.
	# Feet at bottom left/right, stepping slightly in/out with walk.
	var step_a := cos(walk_phase) * 1.8 if moving else 0.0
	_draw_foot_px(Vector2(-r * 0.40, r * 0.98 - step_a), r * 0.32, r * 0.17)
	_draw_foot_px(Vector2(r * 0.40, r * 0.98 + step_a), r * 0.32, r * 0.17)

	# Flippers on left & right sides.
	var flap := sin(walk_phase) * 0.15 if moving else 0.0
	var push_out := push_lunge_val() * 3.5
	GameConfig.draw_ellipse(self, Vector2(-r * 0.96 - push_out * 0.3, r * 0.10 + lean * 0.5), Vector2(r * 0.22, r * 0.46), GameConfig.COLOR_PANGO_DARK, GameConfig.COLOR_PANGO_OUTLINE, 1.8, -0.35 - flap, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.96 + push_out * 0.3, r * 0.10 + lean * 0.5), Vector2(r * 0.22, r * 0.46), GameConfig.COLOR_PANGO_DARK, GameConfig.COLOR_PANGO_OUTLINE, 1.8, 0.35 + flap, 16)

	# Plump round body.
	_poly_outlined(_ellipse_poly(Vector2(0, -r * 0.04 + lean * 0.55), Vector2(r * 1.0, r * 1.04)), GameConfig.COLOR_PANGO_GREEN, GameConfig.COLOR_PANGO_OUTLINE, 2.4)
	draw_arc(Vector2(-r * 0.08, -r * 0.12 + lean * 0.55), r * 0.7, -2.5, -1.2, 14, GameConfig.COLOR_PANGO_LIGHT, 2.6, true)
	# Subtle lighter lower chest patch.
	GameConfig.draw_ellipse(self, Vector2(0, r * 0.34 + lean * 0.5), Vector2(r * 0.62, r * 0.44), GameConfig.COLOR_PANGO_DARK.lerp(GameConfig.COLOR_PANGO_GREEN, 0.45))

	# Two big eyes with pale-yellow rings (toward camera), large cartoony round pupils.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.35, -r * 0.24 + lean)
		draw_circle(ep, r * 0.33, GameConfig.COLOR_PANGO_OUTLINE)
		draw_circle(ep, r * 0.27, GameConfig.COLOR_PANGO_BELLY)
		var pupil_c := ep + Vector2(0.0, r * 0.03)
		var pupil_r := r * 0.165
		draw_circle(pupil_c, pupil_r, Color("10160c"))
		draw_circle(pupil_c + Vector2(-pupil_r * 0.35, -pupil_r * 0.4), maxf(1.5, pupil_r * 0.32), Color.WHITE)

	# Beak pointing down toward camera (opens on push).
	var open_y := push_lunge_val() * 2.5
	var beak := PackedVector2Array([
		Vector2(-r * 0.30, r * 0.04 - open_y * 0.4 + lean),
		Vector2(r * 0.30, r * 0.04 - open_y * 0.4 + lean),
		Vector2(0, r * 0.36 + open_y + lean),
	])
	draw_colored_polygon(beak, GameConfig.COLOR_PANGO_BEAK)
	draw_polyline(PackedVector2Array([beak[0], beak[2], beak[1]]), Color("7a4b12"), 1.8, true)

func _draw_back(r: float, lean: float = 0.0) -> void:
	# lean = upward (away from viewer/block) shift of head/upper body during a peck.
	# Moving UP away from camera -> back of head & body, NO eyes, NO beak.
	var step_a := cos(walk_phase) * 1.8 if moving else 0.0
	_draw_foot_px(Vector2(-r * 0.38, r * 0.98 - step_a), r * 0.32, r * 0.17)
	_draw_foot_px(Vector2(r * 0.38, r * 0.98 + step_a), r * 0.32, r * 0.17)

	# Side flippers seen from behind.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.95, r * 0.12 - lean * 0.5), Vector2(r * 0.21, r * 0.44), GameConfig.COLOR_PANGO_DARK, GameConfig.COLOR_PANGO_OUTLINE, 1.8, 0.28, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.95, r * 0.12 - lean * 0.5), Vector2(r * 0.21, r * 0.44), GameConfig.COLOR_PANGO_DARK, GameConfig.COLOR_PANGO_OUTLINE, 1.8, -0.28, 16)

	# Round green back body with back highlight and soft back-of-head crest tufts.
	_poly_outlined(_ellipse_poly(Vector2(0, -r * 0.04 - lean * 0.55), Vector2(r * 1.0, r * 1.04)), GameConfig.COLOR_PANGO_GREEN, GameConfig.COLOR_PANGO_OUTLINE, 2.4)
	# Subtle darker back panel curve.
	draw_arc(Vector2(0, r * 0.1 - lean * 0.55), r * 0.62, 0.35, PI - 0.35, 16, GameConfig.COLOR_PANGO_DARK, 3.0, true)
	# Top crest tufts on back of head.
	for tx in [-r * 0.26, 0.0, r * 0.26]:
		var tuft := PackedVector2Array([
			Vector2(tx - r * 0.14, -r * 0.86 - lean),
			Vector2(tx * 1.15, -r * 1.18 - lean),
			Vector2(tx + r * 0.14, -r * 0.86 - lean),
		])
		draw_colored_polygon(tuft, GameConfig.COLOR_PANGO_GREEN)
		draw_polyline(PackedVector2Array([tuft[0], tuft[1], tuft[2]]), GameConfig.COLOR_PANGO_OUTLINE, 2.0, true)

	# Signature pale-yellow tail patch at lower back (nod to Pango.jpg tail/leg).
	var tail := PackedVector2Array([
		Vector2(-r * 0.16, r * 0.55 - lean * 0.45),
		Vector2(r * 0.16, r * 0.55 - lean * 0.45),
		Vector2(r * 0.30, r * 0.86 - lean * 0.45),
		Vector2(-r * 0.04, r * 0.86 - lean * 0.45),
	])
	draw_colored_polygon(tail, GameConfig.COLOR_PANGO_BEAK)
	draw_polyline(PackedVector2Array([tail[0], tail[1], tail[2], tail[3]]), Color("7a4b12"), 1.4, true)

func _ellipse_poly(center: Vector2, radii: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(26):
		var a := TAU * float(i) / 26.0
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts

func _poly_outlined(pts: PackedVector2Array, fill: Color, outline: Color, w: float) -> void:
	# Slightly expanded outline via polygon + stroke.
	draw_colored_polygon(pts, fill)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, outline, w, true)

func _current_peck_ext() -> float:
	if peck_anim_timer <= 0.0:
		return 0.0
	var prog := 1.0 - clampf(peck_anim_timer / GameConfig.PECK_ANIM_DURATION, 0.0, 1.0)
	return sin(clampf(prog * 1.35, 0.0, 1.0) * PI)

func _draw_invuln_ring(r: float) -> void:
	var pulse := 0.5 + 0.5 * sin(invuln_timer * 18.0)
	draw_arc(Vector2.ZERO, r + 4.5, 0, TAU, 32, Color(1.0, 0.94, 0.55, 0.28 + 0.25 * pulse), 1.8, true)

func _draw_death(r: float) -> void:
	# Death pose drawn like the FRONT view (facing the viewer): round body,
	# feet/flippers/chest and an agape beak — dominated by two BIG BULGING eyes
	# of irregular, asymmetric sizes that pulse/wobble independently.
	# Timeline (RESPAWN_DELAY total): he just got STUNG, so first a little
	# startled JUMP — quick hop up, then falling back down past rest — at full
	# opacity for a quarter second; then he keeps sinking downward at full
	# opacity, finally fading out only in the last 0.2 seconds. The silly eye
	# animation below is driven by absolute death_anim_time, so the pulsing /
	# wandering pupils run CONTINUOUSLY through jump, sink, and fade.
	var t := death_anim_time
	var bounce_off := 0.0
	var alpha := 1.0
	if t < GameConfig.DEATH_BOUNCE_DURATION:
		var bounce_prog := clampf(t / GameConfig.DEATH_BOUNCE_DURATION, 0.0, 1.0)
		# Asymmetric hop: pow<1 peaks early (fast jump up, slower fall back down).
		bounce_off = -sin(PI * pow(bounce_prog, 0.8)) * r * 0.45
	else:
		# Opacity holds at 1.0 until the final DEATH_FADE_TAIL_DURATION seconds,
		# then fades linearly to 0 exactly as the animation (and respawn) ends.
		alpha = clampf((GameConfig.RESPAWN_DELAY - t) / GameConfig.DEATH_FADE_TAIL_DURATION, 0.0, 1.0)
	if alpha <= 0.0:
		return
	var rise := bounce_off + maxf(0.0, t - GameConfig.DEATH_BOUNCE_DURATION) * 8.0  # settle/sink down through the post-bounce phase
	var body_col := GameConfig.COLOR_PANGO_GREEN
	body_col.a = alpha
	var dark_col := GameConfig.COLOR_PANGO_DARK
	dark_col.a = alpha
	var outline_col := GameConfig.COLOR_PANGO_OUTLINE
	outline_col.a = alpha
	var beak_col := GameConfig.COLOR_PANGO_BEAK
	beak_col.a = alpha
	var belly_col := GameConfig.COLOR_PANGO_BELLY
	belly_col.a = alpha

	# Feet planted at the bottom (front view), fading with the body.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.40, r * 0.98 + rise), Vector2(r * 0.32, r * 0.17), beak_col, outline_col, 1.6, 0.0, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.40, r * 0.98 + rise), Vector2(r * 0.32, r * 0.17), beak_col, outline_col, 1.6, 0.0, 16)
	# Flippers at the sides.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.96, r * 0.10 + rise), Vector2(r * 0.22, r * 0.46), dark_col, outline_col, 1.8, -0.35, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.96, r * 0.10 + rise), Vector2(r * 0.22, r * 0.46), dark_col, outline_col, 1.8, 0.35, 16)
	# Plump round front body, swelling slightly as it fades.
	_poly_outlined(_ellipse_poly(Vector2(0, -r * 0.04 + rise), Vector2(r * 1.0 * (1.0 + t * 0.15), r * 1.04)), body_col, outline_col, 2.4)
	var chest_col := GameConfig.COLOR_PANGO_DARK.lerp(GameConfig.COLOR_PANGO_GREEN, 0.45)
	chest_col.a = alpha
	GameConfig.draw_ellipse(self, Vector2(0, r * 0.34 + rise), Vector2(r * 0.62, r * 0.44), chest_col)

	# BIG BULGING EYES — deliberately irregular: different centers, heights and base
	# sizes, each pulsing at its own rate, pupils blown wide and wandering apart.
	var eye_defs := [
		# [center_offset, base_radius_factor, pulse_rate, pulse_phase, pupil_drift]
		[Vector2(-r * 0.38, -r * 0.28 + rise), 0.44, 11.0, 0.0, Vector2(-0.10, -0.06)],
		[Vector2(r * 0.30, -r * 0.17 + rise), 0.27, 15.7, 1.3, Vector2(0.12, 0.08)],
	]
	for ed in eye_defs:
		var ec: Vector2 = ed[0]
		var erad: float = r * float(ed[1]) * (1.0 + 0.14 * sin(t * float(ed[2]) + float(ed[3])))
		draw_circle(ec, erad + 2.0, outline_col)
		draw_circle(ec, erad, belly_col)
		var drift: Vector2 = ed[4]
		var pupil_c := ec + drift * r + Vector2(sin(t * 9.0 + float(ed[3])) * 1.6, cos(t * 12.7 + float(ed[3])) * 1.4)
		var pupil_r := erad * 0.52
		var pupil_col := Color("10160c")
		pupil_col.a = alpha
		draw_circle(pupil_c, pupil_r, pupil_col)
		var hl_col := Color(1, 1, 1, alpha)
		draw_circle(pupil_c + Vector2(-pupil_r * 0.3, -pupil_r * 0.35), pupil_r * 0.28, hl_col)

	# Beak agape (front view), opening wider as the animation plays.
	var agape := t * 2.5
	var beak := PackedVector2Array([
		Vector2(-r * 0.30, r * 0.06 - agape * 0.4 + rise),
		Vector2(r * 0.30, r * 0.06 - agape * 0.4 + rise),
		Vector2(0, r * 0.36 + agape + rise),
	])
	draw_colored_polygon(beak, beak_col)
	draw_polyline(PackedVector2Array([beak[0], beak[2], beak[1]]), outline_col, 1.8, true)
