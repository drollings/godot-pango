class_name Enemy
extends Node2D

## Sno-Bee / hostile critter enemy.
## - Grid-aligned stepping driven deterministically by GridBoard (`step_sim`).
## - AI FSM states: SPAWNING, PATROL, CHASE, STUNNED (AIStateMachine with `self_driven=false`).
## - Smart corridor BFS chase bias, random intersection turns, vibration stun,
##   and two-layer anti-softlock escape (block digging + reachable-pad relocation).

enum State { SPAWNING, PATROL, CHASE, STUNNED }
enum View { SIDE, FRONT, BACK }

const AI_STATE_SCRIPTS := {
	"Spawning": "res://scripts/states/ai/spawning_state.gd",
	"Patrol": "res://scripts/states/ai/patrol_state.gd",
	"Chase": "res://scripts/states/ai/chase_state.gd",
	"Stunned": "res://scripts/states/ai/stunned_state.gd",
}

var board = null
var config: LevelConfig = null
var fsm: AIStateMachine = null
var rng := RandomNumberGenerator.new()

var cell: Vector2i = Vector2i.ZERO
var from_cell: Vector2i = Vector2i.ZERO
var to_cell: Vector2i = Vector2i.ZERO
var move_t: float = 0.0
var moving: bool = false
var move_dir: Vector2i = Vector2i.ZERO
var last_move_dir: Vector2i = Vector2i.DOWN
var pos: Vector2 = Vector2.ZERO
var facing: Vector2i = Vector2i.DOWN

var base_speed: float = GameConfig.ENEMY_BASE_SPEED_CELLS
var state: int = State.SPAWNING
var state_timer: float = 0.0
var telegraph_duration: float = GameConfig.SPAWN_TELEGRAPH_DURATION
var telegraph_total: float = GameConfig.SPAWN_TELEGRAPH_DURATION
var patrol_duration: float = 3.0
var chase_duration_total: float = GameConfig.CHASE_DURATION
var stun_duration_total: float = GameConfig.STUN_DURATION
var pending_stun_duration: float = 0.0
var stun_immunity_timer: float = 0.0

var dead: bool = false
var body_color: Color = GameConfig.ENEMY_COLORS[0]
var spawn_index: int = 0
var home_cell: Vector2i = Vector2i.ZERO
var origin_block = null  # Block that locks & bursts when this enemy finishes hatching.

# Anti-softlock timers.
var trapped_timer: float = 0.0
var unstuck_timer: float = 0.0
var dig_target_cell: Vector2i = Vector2i(-1, -1)
var dig_timer: float = 0.0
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
var _initial_facing_set: bool = false

func setup(p_board, spawn_cell: Vector2i, cfg: LevelConfig, seed_value: int, p_spawn_index: int, initial_telegraph: float, from_hatch_block = null) -> void:
	board = p_board
	angry = board != null and bool(board.get("bees_angry"))  # shared hive anger state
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
	if board != null:
		position = board.pos_cells_to_local(pos)
	queue_redraw()

func _assign_body_color() -> void:
	if config == null:
		return
	if config.enemy_color_index >= 0 and config.enemy_color_index < GameConfig.ENEMY_COLORS.size():
		body_color = GameConfig.ENEMY_COLORS[config.enemy_color_index]
	else:
		body_color = GameConfig.ENEMY_COLORS[spawn_index % GameConfig.ENEMY_COLORS.size()]

func _build_fsm() -> void:
	if fsm != null:
		return
	fsm = AIStateMachine.new()
	fsm.name = "EnemyFSM"
	fsm.self_driven = false
	for state_name in ["Spawning", "Patrol", "Chase", "Stunned"]:
		var script := load(AI_STATE_SCRIPTS[state_name]) as GDScript
		var st := script.new() as State
		st.name = state_name
		fsm.add_child(st)
	if not fsm.state_changed.is_connected(_on_fsm_state_changed):
		fsm.state_changed.connect(_on_fsm_state_changed)
	add_child(fsm)
	fsm.set_ai_controller(self)
	fsm.initialize(&"spawning")
	_sync_state_enum()

func _on_fsm_state_changed(_current_state: State) -> void:
	_sync_state_enum()
	queue_redraw()

func reset_to_spawn(p_cell: Vector2i, telegraph: float) -> void:
	cell = p_cell
	from_cell = p_cell
	to_cell = p_cell
	pos = Vector2(p_cell)
	move_t = 0.0
	moving = false
	move_dir = Vector2i.ZERO
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	trapped_timer = 0.0
	unstuck_timer = 0.0
	knockback_timer = 0.0
	angry = board != null and bool(board.get("bees_angry"))  # sync with shared hive state (cleared on respawn)
	chew_cooldown = 0.0
	no_path_timer = 0.0
	origin_block = null
	telegraph_duration = maxf(0.05, telegraph)
	telegraph_total = telegraph_duration
	if fsm != null:
		if fsm.current_key == &"spawning":
			fsm.state_elapsed = 0.0
			fsm.current_state.enter()
		else:
			fsm.transition_to(&"spawning")
	_sync_state_enum()
	if board != null:
		position = board.pos_cells_to_local(pos)
	queue_redraw()

func _sync_state_enum() -> void:
	if fsm == null:
		return
	var idx := AIStateMachine.STATE_ORDER.find(fsm.current_key)
	if idx >= 0:
		state = idx

func get_state_name() -> String:
	return State.keys()[state]

func is_hostile() -> bool:
	return not dead and (state == State.PATROL or state == State.CHASE)

func step_sim(dt: float) -> void:
	if dead or board == null or config == null or fsm == null:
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
		position = board.pos_cells_to_local(pos)
		queue_redraw()
		return

	# Digging pause: enemy chews an adjacent BLOCK open (never targets WALL/diamond).
	if dig_timer > 0.0:
		dig_timer -= dt
		state_timer = maxf(0.0, dig_timer)
		if board.blocks.has(dig_target_cell):
			var blk = board.blocks[dig_target_cell]
			if is_instance_valid(blk) and not blk.destroyed:
				blk.dig_flash = maxf(float(blk.dig_flash), 0.2)
		if dig_timer <= 0.0:
			dig_timer = 0.0
			if board.blocks.has(dig_target_cell):
				var blk = board.blocks[dig_target_cell]
				if is_instance_valid(blk) and not blk.destroyed and int(blk.kind) == 2:
					board.shatter_block_at(dig_target_cell, "enemy_dig", false)
			dig_target_cell = Vector2i(-1, -1)
			trapped_timer = 0.0
			unstuck_timer = 0.0
		position = board.pos_cells_to_local(pos)
		queue_redraw()
		return

	# Tick AI state machine (state scripts govern mode transitions & timers).
	fsm.tick(dt)
	_sync_state_enum()
	if dead:
		return
	_update_anger(dt)

	match state:
		State.PATROL:
			state_timer = maxf(0.0, patrol_duration - fsm.state_elapsed)
		State.CHASE:
			state_timer = maxf(0.0, chase_duration_total - fsm.state_elapsed)
		State.STUNNED:
			pass  # state_timer updated by Stunned state script.
		State.SPAWNING:
			if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
				origin_block.hatch_progress = clampf(1.0 - state_timer / maxf(telegraph_total, 0.01), 0.0, 1.0)
				origin_block.queue_redraw()

	if fsm.can_move:
		_advance_movement(dt)

	# Player contact check is handled centrally by GridBoard after all entities move.
	position = board.pos_cells_to_local(pos)
	queue_redraw()

## Bees anger when they cannot find a path to the player for a sustained period
## (sealed off by blocks/walls). Bees with a path (or stunned/spawning) never do.
## True if the player BFS field reaches this bee (its cell, rounded pos, or step target).
func _has_path_to_player(bfs: Dictionary) -> bool:
	return bfs.has(cell) or bfs.has(Vector2i(roundi(pos.x), roundi(pos.y))) or (moving and bfs.has(to_cell))

## True when this bee still needs to find a way out: boxed in (no open dirs) or
## sealed off from the player (no BFS path). Angry bees chew front blocks then.
func _bee_needs_path_out() -> bool:
	if board.get_open_enemy_dirs(cell).is_empty():
		return true
	return not _has_path_to_player(board.get_player_bfs_distances())

func _update_anger(dt: float) -> void:
	if angry or dead or board == null:
		no_path_timer = 0.0
		return
	if state != State.PATROL and state != State.CHASE:
		no_path_timer = 0.0
		return
	# Hatch-aware BFS: pockets reachable only through unhatched H blocks still
	# count as having a path (they open when a bee bursts through), so bees
	# there don't falsely anger the hive right after level start.
	var bfs: Dictionary = board.get_player_bfs_distances_hatch_passable()
	if _has_path_to_player(bfs):
		no_path_timer = 0.0
		return
	no_path_timer += dt
	if no_path_timer >= GameConfig.ANGER_NO_PATH_DELAY:
		no_path_timer = 0.0
		if board.has_method("anger_enemy"):
			board.anger_enemy(self, "no_path")
		else:
			angry = true

## True if `c` holds a chewable normal BLOCK (not hatch-locked).
func _is_chewable_block(c: Vector2i) -> bool:
	return board.has_block_at(c) and int((board.blocks[c] as Block).kind) == Block.Kind.BLOCK and not (board.blocks[c] as Block).hatch_locked

## Dominant-axis direction from this bee toward the player's reference cell.
func _dir_toward_player() -> Vector2i:
	if board == null or board.player == null:
		return Vector2i.ZERO
	var delta: Vector2i = board.player.get_reference_cell() - cell
	if delta == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(delta.x) >= absi(delta.y):
		return Vector2i(signi(delta.x), 0)
	return Vector2i(0, signi(delta.y))

## True when chewing through the block at `cell + dir` is a MUCH more direct route
## to the player than any open path: best open BFS distance from this cell minus
## the route via the front block (cell -> front -> beyond -> ... -> player) must
## save at least CHEW_SHORTCUT_MIN_SAVING_CELLS cells. False when either route
## does not reach the player by open BFS.
func _chew_route_much_more_direct(dir: Vector2i) -> bool:
	if board == null or dir == Vector2i.ZERO:
		return false
	var bfs: Dictionary = board.get_player_bfs_distances()
	var beyond := cell + dir * 2
	if not bfs.has(cell) or not bfs.has(beyond):
		return false
	var open_dist: int = int(bfs[cell])
	var chew_dist: int = 2 + int(bfs[beyond])  # into front block, then to beyond, then open BFS onward
	return open_dist - chew_dist >= GameConfig.CHEW_SHORTCUT_MIN_SAVING_CELLS

## Should this bee chew the front block `front` right now? Only when seeking a
## path out (trapped / no open BFS path to the player), or when CHASING and
## chewing straight ahead is a much more direct route than any open path (see
## _chew_route_much_more_direct). Bees only ever chew straight ahead — never
## side/back blocks.
func _should_chew_front(front: Vector2i) -> bool:
	if _bee_needs_path_out():
		return true
	if state != State.CHASE:
		return false
	return _chew_route_much_more_direct(front - cell)

func _advance_movement(dt: float) -> void:
	var speed: float = base_speed * float(fsm.speed_mult)
	var budget := speed * dt
	var iter_guard := 0
	var old_cell := cell

	while budget > 0.00001 and iter_guard < 6:
		iter_guard += 1
		if not moving:
			if angry:
				# Turn to face the player when a chewable block lies in the dominant
				# direction toward them AND chewing it would be a much more direct
				# route (or there is no open path out): chance scales with hive
				# madness (20% at madness 1 ... guaranteed at BEE_MAX_MADNESS).
				if state == State.CHASE and chew_cooldown <= 0.0:
					var to_p := _dir_toward_player()
					var madness := maxi(1, int(board.get("bee_madness")))
					if to_p != Vector2i.ZERO and to_p != facing and _is_chewable_block(cell + to_p) and _should_chew_front(cell + to_p):
						if madness >= GameConfig.BEE_MAX_MADNESS or board.rng.randf() < clampf(float(madness) * 0.2, 0.0, 1.0):
							facing = to_p
				# Chew ONLY the block straight ahead, repeatedly, until it breaks:
				# while a front chew is due or cooling down, stay put facing it
				# instead of wandering off to chew other nearby blocks.
				var front := cell + facing
				if _is_chewable_block(front) and _should_chew_front(front):
					if chew_cooldown <= 0.0:
						_deal_chew_damage(front)
					break
			var chosen := _choose_next_dir()
			if chosen == Vector2i.ZERO:
				break
			from_cell = cell
			to_cell = cell + chosen
			move_t = 0.0
			moving = true
			move_dir = chosen
			facing = chosen
			last_move_dir = chosen
		var avail := 1.0 - move_t
		var step_amt := minf(budget, avail)
		move_t += step_amt
		budget -= step_amt
		walk_phase += step_amt * TAU
		pos = Vector2(from_cell) + Vector2(move_dir) * move_t
		if move_t >= 0.99999:
			pos = Vector2(to_cell)
			cell = to_cell
			from_cell = to_cell
			moving = false
			move_t = 0.0
			move_dir = Vector2i.ZERO

	if cell != old_cell:
		trapped_timer = 0.0
		unstuck_timer = 0.0
	else:
		# Trapped check only when stationary (no active step underway).
		var open_dirs: Array[Vector2i] = board.get_open_enemy_dirs(cell)
		if open_dirs.is_empty() and not moving:
			trapped_timer += dt
			unstuck_timer += dt
			# Ultimate relocate failsafe takes priority so dig attempts can never starve it.
			if unstuck_timer >= config.unstuck_timeout:
				relocate_to_reachable_cell()
			elif angry:
				# Angry trapped bees never dig sideways blocks: face the player
				# (the front-chew above handles the block ahead once facing it).
				var to_p2 := _dir_toward_player()
				if to_p2 != Vector2i.ZERO and _is_chewable_block(cell + to_p2):
					facing = to_p2
			elif config.dig_blocks_when_trapped and trapped_timer >= GameConfig.ENEMY_DIG_DELAY and dig_timer <= 0.0:
				_start_dig()
		else:
			# Moving freely resets anti-trap accumulation quickly.
			unstuck_timer = maxf(0.0, unstuck_timer - dt * 2.0)
			trapped_timer = maxf(0.0, trapped_timer - dt * 2.0)

func _choose_next_dir() -> Vector2i:
	var candidates: Array[Vector2i] = board.get_open_enemy_dirs(cell)
	if candidates.is_empty():
		return Vector2i.ZERO

	var non_rev: Array[Vector2i] = []
	for d in candidates:
		if d != -last_move_dir:
			non_rev.append(d)

	var steering: StringName = fsm.steering_mode if fsm != null else &"patrol"
	if steering == &"chase":
		var bfs: Dictionary = board.get_player_bfs_distances()
		var best_dir: Vector2i = candidates[0]
		var best_score := -INF
		# Rotate tie-breaking base by spawn_index so squads fan out deterministically.
		var pool: Array[Vector2i] = candidates.duplicate()
		var rot := spawn_index % pool.size()
		pool = pool.slice(rot) + pool.slice(0, rot)
		for d in pool:
			var ncell: Vector2i = cell + d
			var score := 0.0
			if bfs.has(ncell):
				score = 1000.0 - float(bfs[ncell]) * 10.0
			else:
				var p_cell: Vector2i = board.player.cell if board.player != null else cell
				score = -float(absi(ncell.x - p_cell.x) + absi(ncell.y - p_cell.y))
			# Discourage reversing back down the lane unless it clearly helps.
			if d == -last_move_dir and non_rev.size() > 0:
				score -= 28.0
			# Prefer cells closer to player's direct line as a tiebreak.
			score += rng.randf_range(0.0, 3.0)
			if score > best_score:
				best_score = score
				best_dir = d
		if rng.randf() < config.chase_turn_bias:
			return best_dir
		# Unpredictable juke chance (still favors non-reverse turns).
		var random_pool: Array[Vector2i] = non_rev if non_rev.size() > 0 else candidates
		return random_pool[rng.randi_range(0, random_pool.size() - 1)]

	# PATROL steering: prefer straight lanes, occasional random turns at junctions.
	if non_rev.is_empty():
		return candidates[rng.randi_range(0, candidates.size() - 1)]
	if candidates.has(last_move_dir) and rng.randf() < config.patrol_straight_bias:
		return last_move_dir
	return non_rev[rng.randi_range(0, non_rev.size() - 1)]

func proximity_aggro_roll() -> bool:
	if board == null or board.player == null or config == null:
		return false
	var d := Vector2(pos - Vector2(board.player.pos)).length()
	if d <= config.aggro_range_cells:
		return rng.randf() < 0.42
	return false

func should_start_in_chase() -> bool:
	if board == null or board.player == null or config == null:
		return false
	var d := pos.distance_to(board.player.pos)
	if d <= config.aggro_range_cells * 0.8:
		return rng.randf() < 0.55
	return false

## Shoved by a slow-pushed block to `dest_cell` (smooth visual slide over duration).
func apply_knockback_to(dest_cell: Vector2i, duration: float = 0.14) -> void:
	if dead or board == null:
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
	queue_redraw()

func apply_stun(duration: float, ignore_immunity: bool = false) -> bool:
	if dead or fsm == null or fsm.current_key == &"spawning":
		return false
	if not ignore_immunity and stun_immunity_timer > 0.0:
		return false
	pending_stun_duration = maxf(0.2, duration)
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	trapped_timer = 0.0
	if fsm.current_key == &"stunned":
		stun_duration_total = pending_stun_duration
		fsm.state_elapsed = 0.0
		state_timer = stun_duration_total
	else:
		fsm.transition_to(&"stunned")
	_sync_state_enum()
	queue_redraw()
	return state == State.STUNNED

func complete_spawn() -> void:
	if board == null:
		return
	if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
		origin_block.hatch_locked = false
		origin_block.hatch_progress = 0.0
		if board.blocks.has(origin_block.cell) and board.blocks[origin_block.cell] == origin_block:
			board.shatter_block_at(origin_block.cell, "hatch_burst", false)
		origin_block = null
	# Guarantee cell has no stationary block (safety net).
	if board.blocks.has(cell):
		board.shatter_block_at(cell, "hatch_burst", false)
	pos = Vector2(cell)
	from_cell = cell
	to_cell = cell
	moving = false
	move_t = 0.0
	home_cell = cell
	if board.has_method("spawn_puff_at_cell"):
		board.spawn_puff_at_cell(cell, GameConfig.COLOR_BLOCK_SHARD)
	GameConfig.play_sfx_named("SHATTER", {"volume_db": -6.0, "pitch": 1.45})
	_sync_state_enum()
	queue_redraw()

## One chew bite on the block at `target` (always the cell directly ahead):
## round-scaled normalized damage, short cooldown, recoil + crack flash. Bees
## stay angry even when the block breaks (shared anger never calms on destruction).
func _deal_chew_damage(target: Vector2i) -> void:
	chew_cooldown = GameConfig.CHEW_COOLDOWN
	facing = target - cell
	var blk: Block = board.blocks[target]
	blk.dig_flash = maxf(float(blk.dig_flash), 0.25)
	blk.trigger_recoil(Vector2(facing))
	GameConfig.play_sfx_named("CRACK", {"volume_db": -4.0, "pitch": 0.8})
	var chew_damage: float = config.get_chew_damage() if config != null else GameConfig.chew_damage_for_round(1)
	if blk.apply_crack_damage(chew_damage):
		board.shatter_block_at(target, "enemy_chew", false)  # bees stay angry even when it breaks
	else:
		blk.queue_redraw()

func _start_dig() -> void:
	var best_cell := Vector2i(-1, -1)
	var best_d := 999999
	var p_cell: Vector2i = board.player.cell if board.player != null else home_cell
	for d in GameConfig.DIRS:
		var bc: Vector2i = cell + d
		if board.blocks.has(bc):
			var blk = board.blocks[bc]
			if is_instance_valid(blk) and not blk.destroyed and int(blk.kind) == 2 and not blk.hatch_locked:
				var dist := absi(bc.x - p_cell.x) + absi(bc.y - p_cell.y)
				if dist < best_d:
					best_d = dist
					best_cell = bc
	if best_cell != Vector2i(-1, -1):
		dig_target_cell = best_cell
		dig_timer = GameConfig.ENEMY_DIG_TELEGRAPH
		facing = best_cell - cell
		trapped_timer = 0.0
		GameConfig.play_sfx_named("CRACK", {"volume_db": -5.0, "pitch": 0.75})

func relocate_to_reachable_cell() -> void:
	if board == null:
		return
	var target: Vector2i = board.find_reachable_floor_cell(true)
	if target == Vector2i(-1, -1) or not board.can_enemy_enter(target):
		return
	if board.has_method("spawn_puff_at_cell"):
		board.spawn_puff_at_cell(cell, Color(1.0, 0.5, 0.5))
	cell = target
	from_cell = target
	to_cell = target
	pos = Vector2(target)
	moving = false
	move_t = 0.0
	move_dir = Vector2i.ZERO
	trapped_timer = 0.0
	unstuck_timer = 0.0
	if board.has_method("spawn_puff_at_cell"):
		board.spawn_puff_at_cell(cell, Color(1.0, 0.7, 0.4))
	# Brief stun on arrival gives player fair reaction time.
	pending_stun_duration = 0.85
	fsm.transition_to(&"stunned")
	_sync_state_enum()

func can_be_crushed() -> bool:
	return not dead and state != State.SPAWNING

func crush() -> bool:
	if not can_be_crushed():
		return false
	dead = true
	moving = false
	visible = false
	return true

# ---------------------------------------------------------------------------
# Directional oblique bee rendering (SIDE / FRONT / BACK — never top-down rotated)
# ---------------------------------------------------------------------------

func get_view_mode() -> int:
	if facing.y < 0:
		return View.BACK
	if facing.y > 0:
		return View.FRONT
	return View.SIDE

func get_view_name() -> String:
	return View.keys()[get_view_mode()]

func _draw() -> void:
	if dead or board == null:
		return
	var cell_px: float = float(board.cell_size)
	var r := cell_px * 0.35

	# Floor hatch telegraph ring (drawn on floor below shell, upright).
	if state == State.SPAWNING:
		var prog := clampf(1.0 - state_timer / maxf(telegraph_total, 0.01), 0.0, 1.0)
		var pulse := 0.6 + 0.4 * sin(anim_clock * (10.0 + prog * 22.0))
		var ring_col := Color(1.0, 0.78 - 0.25 * (1.0 - prog), 0.28, 0.55 + 0.35 * pulse)
		draw_arc(Vector2.ZERO, r + 6.0, 0, TAU, 32, Color(0.12, 0.06, 0.01, 0.7), 4.5, true)
		draw_arc(Vector2.ZERO, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * maxf(0.04, prog), 36, ring_col, 3.2, true)

	var body_col := body_color
	if state == State.CHASE:
		body_col = body_color.lerp(GameConfig.ENEMY_CHASE_COLOR, 0.55)
	elif state == State.STUNNED:
		body_col = body_color.lerp(GameConfig.ENEMY_STUN_COLOR, 0.75)
	if angry and state != State.STUNNED:
		body_col = body_col.lerp(Color("ff7a3c"), 0.45)  ## Angry bees flush hot orange.

	# Upright floor shadow.
	GameConfig.draw_ellipse(self, Vector2(0, r * 1.02), Vector2(r * 0.88, r * 0.28), Color(0, 0, 0, 0.48))

	if state == State.CHASE:
		draw_arc(Vector2.ZERO, r + 4.0, 0, TAU, 32, Color(1.0, 0.55, 0.12, 0.25 + 0.15 * sin(anim_clock * 12.0)), 2.2, true)

	var bob := -absf(sin(walk_phase)) * 2.0 if (moving and state != State.STUNNED) else 0.0
	var wob_x := sin(anim_clock * 32.0) * 2.2 if state == State.STUNNED else 0.0
	var origin := Vector2(wob_x, bob)
	var mode := get_view_mode()

	match mode:
		View.SIDE:
			var flip := -1.0 if facing.x < 0 else 1.0
			draw_set_transform(origin, 0.0, Vector2(flip, 1.0))
			_draw_side_bee(r, body_col)
		View.FRONT:
			draw_set_transform(origin, 0.0, Vector2.ONE)
			_draw_front_bee(r, body_col)
		View.BACK:
			draw_set_transform(origin, 0.0, Vector2.ONE)
			_draw_back_bee(r, body_col)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# STUNNED stars orbiting overhead + warm halo. The stars (and halo) fade
	# out across the final second of the stun (state_timer = remaining time).
	if state == State.STUNNED:
		var star_alpha := clampf(state_timer, 0.0, 1.0)
		draw_arc(Vector2(0, -r * 0.1), r + 3.0, 0, TAU, 28, Color(1.0, 0.88, 0.4, 0.45 * star_alpha), 1.6, true)
		for i in range(3):
			var a := anim_clock * 6.0 + float(i) * TAU / 3.0
			var sp := Vector2(cos(a) * (r * 0.85), -r * 1.22 + sin(a) * 3.5)
			var star_col := GameConfig.COLOR_GOLD_SHARD
			star_col.a = star_alpha
			_draw_star(sp, 4.5, star_col)

	# SPAWNING warm translucent shell + cracks (upright, unrotated).
	if state == State.SPAWNING:
		var prog := clampf(1.0 - state_timer / maxf(telegraph_total, 0.01), 0.0, 1.0)
		var flash := 0.55 + 0.4 * sin(anim_clock * (14.0 + prog * 24.0))
		var shell := StyleBoxFlat.new()
		shell.bg_color = Color(1.0, 0.48, 0.36, 0.35 + 0.22 * flash)
		shell.border_color = Color(1.0, 0.94, 0.6, 0.92)
		shell.set_border_width_all(2.2)
		shell.set_corner_radius_all(7)
		draw_style_box(shell, Rect2(-r * 1.05, -r * 1.15, r * 2.1, r * 2.2))
		if prog > 0.3:
			draw_polyline(PackedVector2Array([Vector2(-r * 0.8, -r * 0.8), Vector2(-r * 0.1, -r * 0.15), Vector2(-r * 0.35, r * 0.55)]), Color(1, 0.97, 0.8, 0.92), 2.2, true)
		if prog > 0.6:
			draw_polyline(PackedVector2Array([Vector2(r * 0.7, -r * 0.9), Vector2(r * 0.1, r * 0.05), Vector2(r * 0.6, r * 0.7)]), Color(1, 0.97, 0.8, 0.92), 2.2, true)

	var gm := GameConfig.gm()
	if gm != null and bool(gm.get("debug_hud")):
		var labels := ["SPAWN", "PATROL", "CHASE", "STUN"]
		var txt: String = labels[clampi(state, 0, 3)]
		draw_string_outline(GameConfig.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, 3, Color(0, 0, 0, 0.9))
		draw_string(GameConfig.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, GameConfig.COLOR_HUD_TEXT)

func _bee_ellipse(c: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, GameConfig.COLOR_OUTLINE, 2.3, true)

func _bee_foot(p: Vector2, rx: float) -> void:
	GameConfig.draw_ellipse(self, p, Vector2(rx, rx * 0.58), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, 0.0, 14)

func _bee_eye_normal(p: Vector2, rad: float) -> void:
	draw_circle(p, rad, GameConfig.COLOR_OUTLINE)
	draw_circle(p, rad - 1.4, Color("fffbe6"))
	draw_circle(p + Vector2(rad * 0.12, rad * 0.06), rad * 0.52, Color("2c1706"))
	draw_circle(p + Vector2(-rad * 0.05, -rad * 0.25), rad * 0.18, Color.WHITE)

func _bee_eye_x(p: Vector2, sz: float) -> void:
	draw_circle(p, sz * 1.15, GameConfig.COLOR_OUTLINE)
	draw_circle(p, sz, Color("fffbe6"))
	draw_line(p + Vector2(-sz * 0.55, -sz * 0.55), p + Vector2(sz * 0.55, sz * 0.55), GameConfig.COLOR_OUTLINE, 2.0, true)
	draw_line(p + Vector2(sz * 0.55, -sz * 0.55), p + Vector2(-sz * 0.55, sz * 0.55), GameConfig.COLOR_OUTLINE, 2.0, true)

func _draw_side_bee(r: float, col: Color) -> void:
	# Drawn facing +X (mirrored for -X).
	var step_off := sin(walk_phase) * 3.6 if moving and state != State.STUNNED else 0.0
	_bee_foot(Vector2(-r * 0.25 - step_off, r * 0.98), r * 0.3)
	_bee_foot(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.3)

	# Back antenna behind head silhouette.
	draw_line(Vector2(-r * 0.15, -r * 0.78), Vector2(-r * 0.35, -r * 1.18), GameConfig.COLOR_OUTLINE, 2.6, true)
	draw_circle(Vector2(-r * 0.35, -r * 1.2), r * 0.14, GameConfig.BEE_SHADE)
	draw_arc(Vector2(-r * 0.35, -r * 1.2), r * 0.14, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	# Cream-yellow body (upright oval).
	_bee_ellipse(Vector2(0, 0), Vector2(r * 0.98, r * 0.98), col)
	# Rear golden shade crescent.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.46, r * 0.2), Vector2(r * 0.36, r * 0.58), GameConfig.BEE_SHADE.lerp(col, 0.35))

	# Side wing on flank (flutters gently).
	var wing_y := sin(anim_clock * 24.0) * 2.0 if moving or state != State.STUNNED else 0.0
	GameConfig.draw_ellipse(self, Vector2(-r * 0.28, -r * 0.05 + wing_y), Vector2(r * 0.42, r * 0.24), Color(1.0, 0.97, 0.78), GameConfig.COLOR_OUTLINE, 1.6, -0.25, 18)

	# Front antenna leaning forward.
	draw_line(Vector2(r * 0.22, -r * 0.82), Vector2(r * 0.5, -r * 1.24), GameConfig.COLOR_OUTLINE, 2.8, true)
	draw_circle(Vector2(r * 0.52, -r * 1.26), r * 0.16, GameConfig.BEE_COLOR)
	draw_arc(Vector2(r * 0.52, -r * 1.26), r * 0.16, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	# Eye near front (+X).
	var ep := Vector2(r * 0.38, -r * 0.20)
	if state == State.STUNNED:
		_bee_eye_x(ep, r * 0.26)
	else:
		_bee_eye_normal(ep, r * 0.31)
		if angry:
			# Angry brow slashing down toward the beak over the eye.
			draw_line(Vector2(r * 0.10, -r * 0.54), Vector2(r * 0.62, -r * 0.36), GameConfig.COLOR_OUTLINE, 3.2, true)
		if state == State.CHASE:
			draw_line(Vector2(r * 0.16, -r * 0.46), Vector2(r * 0.58, -r * 0.28), GameConfig.COLOR_OUTLINE, 2.8, true)
			draw_circle(Vector2(r * 0.32, r * 0.16), r * 0.18, Color(1.0, 0.45, 0.2, 0.45))

	# Tiny mouth at front (frown when angry).
	if state == State.STUNNED:
		draw_polyline(PackedVector2Array([Vector2(r * 0.76, r * 0.22), Vector2(r * 0.86, r * 0.16), Vector2(r * 0.94, r * 0.24)]), GameConfig.COLOR_OUTLINE, 1.8, true)
	elif angry:
		draw_polyline(PackedVector2Array([Vector2(r * 0.62, r * 0.32), Vector2(r * 0.78, r * 0.22), Vector2(r * 0.94, r * 0.32)]), GameConfig.COLOR_OUTLINE, 2.2, true)
	else:
		draw_arc(Vector2(r * 0.76, r * 0.08), r * 0.16, 0.2, PI * 0.75, 10, GameConfig.COLOR_OUTLINE, 1.8, true)

func _draw_front_bee(r: float, col: Color) -> void:
	# Two antennae (unrotated, symmetric) drawn behind body.
	for sx in [-1.0, 1.0]:
		draw_line(Vector2(sx * r * 0.3, -r * 0.8), Vector2(sx * r * 0.52, -r * 1.24), GameConfig.COLOR_OUTLINE, 2.6, true)
		draw_circle(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, GameConfig.BEE_COLOR)
		draw_arc(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	var step_a := cos(walk_phase) * 1.8 if moving and state != State.STUNNED else 0.0
	_bee_foot(Vector2(-r * 0.36, r * 0.98 - step_a), r * 0.3)
	_bee_foot(Vector2(r * 0.36, r * 0.98 + step_a), r * 0.3)

	# Side nubs / wings left & right.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), Color(1.0, 0.96, 0.75), GameConfig.COLOR_OUTLINE, 1.6, -0.2, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), Color(1.0, 0.96, 0.75), GameConfig.COLOR_OUTLINE, 1.6, 0.2, 16)

	# Body.
	_bee_ellipse(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col)
	draw_arc(Vector2(0, -r * 0.05), r * 0.72, -2.5, -1.7, 10, Color(1.0, 0.99, 0.86, 0.8), 2.4, true)

	# Two eyes facing camera.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.33, -r * 0.16)
		if state == State.STUNNED:
			_bee_eye_x(ep, r * 0.24)
		else:
			_bee_eye_normal(ep, r * 0.28)
			if angry:
				# Angry brow: rises toward the outer edge, inner end lowered toward the beak.
				draw_line(Vector2(sx * r * 0.54, -r * 0.52), Vector2(sx * r * 0.14, -r * 0.36), GameConfig.COLOR_OUTLINE, 3.2, true)

		if state == State.CHASE:
			draw_line(Vector2(sx * r * 0.14, -r * 0.42), Vector2(sx * r * 0.52, -r * 0.26), GameConfig.COLOR_OUTLINE, 2.6, true)
			draw_circle(Vector2(sx * r * 0.56, r * 0.12), r * 0.15, Color(1.0, 0.45, 0.2, 0.42))

	# Mouth / little proboscis beak (frown when angry).
	if state == State.STUNNED:
		draw_polyline(PackedVector2Array([Vector2(-r * 0.18, r * 0.26), Vector2(0, r * 0.18), Vector2(r * 0.18, r * 0.26)]), GameConfig.COLOR_OUTLINE, 2.0, true)
	elif angry:
		draw_polyline(PackedVector2Array([Vector2(-r * 0.20, r * 0.32), Vector2(0, r * 0.22), Vector2(r * 0.20, r * 0.32)]), GameConfig.COLOR_OUTLINE, 2.4, true)
	else:
		var mouth := PackedVector2Array([Vector2(-r * 0.20, r * 0.20), Vector2(r * 0.20, r * 0.20), Vector2(0, r * 0.36)])
		draw_colored_polygon(mouth, GameConfig.BEE_SHADE)
		draw_polyline(PackedVector2Array([mouth[0], mouth[2], mouth[1]]), GameConfig.COLOR_OUTLINE, 1.8, true)

func _draw_back_bee(r: float, col: Color) -> void:
	# Moving UP away from camera -> back of head/body: antenna tips peeking behind, NO face.
	for sx in [-1.0, 1.0]:
		draw_line(Vector2(sx * r * 0.26, -r * 0.82), Vector2(sx * r * 0.34, -r * 1.12), GameConfig.COLOR_OUTLINE, 2.4, true)
		draw_circle(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, GameConfig.BEE_COLOR)
		draw_arc(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, 0, TAU, 12, GameConfig.COLOR_OUTLINE, 1.5, true)

	var step_a := cos(walk_phase) * 1.8 if moving and state != State.STUNNED else 0.0
	_bee_foot(Vector2(-r * 0.34, r * 0.98 - step_a), r * 0.3)
	_bee_foot(Vector2(r * 0.34, r * 0.98 + step_a), r * 0.3)

	# Side wings peeking at flanks.
	GameConfig.draw_ellipse(self, Vector2(-r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, 0.25, 16)
	GameConfig.draw_ellipse(self, Vector2(r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, -0.25, 16)

	# Back body.
	_bee_ellipse(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col)

	# Bee honey stripes across back: bold horizontal amber bands (clearly NOT a face).
	var band_col := Color("c65a2e") if angry else GameConfig.BEE_SHADE  ## Angry backs flush burnt orange.
	for band_y in [-r * 0.34, r * 0.02, r * 0.38]:
		draw_line(Vector2(-r * 0.78, band_y), Vector2(r * 0.78, band_y), GameConfig.COLOR_OUTLINE, 7.0, true)
		draw_line(Vector2(-r * 0.76, band_y), Vector2(r * 0.76, band_y), band_col, 4.4, true)
	# Top-back soft highlight band.
	draw_line(Vector2(-r * 0.52, -r * 0.64), Vector2(r * 0.52, -r * 0.64), Color(1.0, 0.99, 0.88, 0.8), 3.0, true)

func _draw_star(center: Vector2, sz: float, col: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0, -sz),
		center + Vector2(sz * 0.28, -sz * 0.28),
		center + Vector2(sz, 0),
		center + Vector2(sz * 0.28, sz * 0.28),
		center + Vector2(0, sz),
		center + Vector2(-sz * 0.28, sz * 0.28),
		center + Vector2(-sz, 0),
		center + Vector2(-sz * 0.28, -sz * 0.28),
	])
	draw_colored_polygon(pts, col)
