class_name Enemy
extends Node2D

## Sno-Bee / hostile critter enemy.
## - Grid-aligned stepping driven deterministically by GridBoard (`step_sim`).
## - AI FSM states: SPAWNING, PATROL, CHASE, STUNNED (AIStateMachine with `self_driven=false`).
## - Smart corridor BFS chase bias, random intersection turns, vibration stun,
##   and two-layer anti-softlock escape (block digging + reachable-pad relocation).

const State = AIStates.State
const View = ObliqueView.View

var board = null
var config: LevelConfig = null
var services: GameServices = null
var fsm: AIStateMachine = null
var rng := RandomNumberGenerator.new()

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

var base_speed: float = GameConfig.ENEMY_BASE_SPEED_CELLS
var state: int = State.SPAWNING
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
	services = p_board.services if p_board != null else null
	angry = board != null and bool(board.bees_angry)  # shared hive anger state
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
	mark_visual_dirty()

func _play_sfx(event_name: String, overrides: Dictionary = {}) -> void:
	if services != null:
		services.play_sfx_named(event_name, overrides)

func mark_visual_dirty() -> void:
	if board is GridBoard:
		(board as GridBoard).mark_visual_dirty(self)
	else:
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
	for key in AIStates.order():
		var st := AIStates.script_for(key).new() as State
		st.name = String(key).capitalize()
		fsm.add_child(st)
	if not fsm.state_changed.is_connected(_on_fsm_state_changed):
		fsm.state_changed.connect(_on_fsm_state_changed)
	add_child(fsm)
	fsm.set_ai_controller(self)
	fsm.initialize(AIStates.key_for(AIStates.State.SPAWNING))
	_sync_state_enum()

func _on_fsm_state_changed(_current_state: State) -> void:
	_sync_state_enum()
	mark_visual_dirty()

func reset_to_spawn(p_cell: Vector2i, telegraph: float) -> void:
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
	stun_duration_total = GameConfig.STUN_DURATION
	anim_clock = 0.0
	walk_phase = 0.0
	_assign_body_color()
	angry = board != null and bool(board.bees_angry)  # sync with shared hive state (cleared on respawn)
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
		var spawning_key := AIStates.key_for(AIStates.State.SPAWNING)
		if fsm.current_key == spawning_key:
			fsm.state_elapsed = 0.0
			fsm.current_state.enter()
		else:
			fsm.transition_to(spawning_key)
	_sync_state_enum()
	if board != null:
		position = board.pos_cells_to_local(pos)
	mark_visual_dirty()

func _sync_state_enum() -> void:
	if fsm == null:
		return
	var idx := AIStates.enum_for(fsm.current_key)
	if idx >= 0:
		state = idx
	else:
		push_error("Enemy._sync_state_enum: unknown FSM state '%s'" % String(fsm.current_key))
	if board is GridBoard:
		(board as GridBoard).set_enemy_stunned(self, state == State.STUNNED and not dead)

func get_state_name() -> String:
	return State.keys()[state]

## Single derived source of remaining state time, replacing a multi-writer timer field.
func get_state_time_left() -> float:
	if fsm == null:
		return 0.0
	match state:
		State.SPAWNING:
			return maxf(0.0, telegraph_total - fsm.state_elapsed)
		State.PATROL:
			return maxf(0.0, patrol_duration - fsm.state_elapsed)
		State.CHASE:
			return maxf(0.0, chase_duration_total - fsm.state_elapsed)
		State.STUNNED:
			return maxf(0.0, stun_duration_total - fsm.state_elapsed)
	return 0.0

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
		mark_visual_dirty()
		return

	# Digging pause: enemy chews an adjacent BLOCK open (never targets WALL/diamond).
	if dig_timer > 0.0:
		dig_timer -= dt
		if board.blocks.has(dig_target_cell):
			var blk = board.blocks[dig_target_cell]
			if is_instance_valid(blk) and not blk.destroyed:
				blk.pulse_dig_flash(0.2)
		if dig_timer <= 0.0:
			dig_timer = 0.0
			var broke := false
			if board.blocks.has(dig_target_cell):
				var blk = board.blocks[dig_target_cell]
				if is_instance_valid(blk) and not blk.destroyed and int(blk.kind) == Block.Kind.BLOCK:
					# Calm dig uses the same normalized damage model as pecks and chews;
					# relocate failsafe (unstuck_timer) is deliberately not reset on a partial dig.
					if blk.apply_crack_damage(GameConfig.ENEMY_DIG_DAMAGE):
						board.shatter_block_at(dig_target_cell, "enemy_dig", false)
						broke = true
					else:
						blk.mark_visual_dirty()
						_play_sfx("CRACK", {"volume_db": -5.0, "pitch": 0.75})
			dig_target_cell = Vector2i(-1, -1)
			trapped_timer = 0.0
			if broke:
				unstuck_timer = 0.0
		position = board.pos_cells_to_local(pos)
		mark_visual_dirty()
		return

	# Tick AI state machine (state scripts govern mode transitions & timers).
	fsm.tick(dt)
	_sync_state_enum()
	if dead:
		return
	_update_anger(dt)

	match state:
		State.SPAWNING:
			if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
				origin_block.hatch_progress = clampf(1.0 - get_state_time_left() / maxf(telegraph_total, 0.01), 0.0, 1.0)
				origin_block.mark_visual_dirty()

	if fsm.can_move:
		_advance_movement(dt)

	# Player contact check is handled centrally by GridBoard after all entities move.
	position = board.pos_cells_to_local(pos)
	if state != State.SPAWNING and board.has_block_at(Vector2i(roundi(pos.x), roundi(pos.y))):
		if board is GridBoard:
			(board as GridBoard).note_overlap_candidate()
	mark_visual_dirty()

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
					var madness := maxi(1, int(board.bee_madness))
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
			mover.begin_step(chosen)
			facing = chosen
			last_move_dir = chosen
		var step_amt := minf(budget, mover.remaining())
		budget -= step_amt
		walk_phase += step_amt * TAU
		mover.advance_by(step_amt)
		pos = mover.pos_for()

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
	mark_visual_dirty()

func apply_stun(duration: float, ignore_immunity: bool = false) -> bool:
	if dead or fsm == null or fsm.current_key == AIStates.key_for(AIStates.State.SPAWNING):
		return false
	if not ignore_immunity and stun_immunity_timer > 0.0:
		return false
	pending_stun_duration = maxf(0.2, duration)
	dig_timer = 0.0
	dig_target_cell = Vector2i(-1, -1)
	trapped_timer = 0.0
	var stunned_key := AIStates.key_for(AIStates.State.STUNNED)
	if fsm.current_key == stunned_key:
		stun_duration_total = pending_stun_duration
		fsm.state_elapsed = 0.0
	else:
		fsm.transition_to(stunned_key)
	_sync_state_enum()
	mark_visual_dirty()
	return state == State.STUNNED

func complete_spawn() -> void:
	if board == null:
		return
	if origin_block != null and is_instance_valid(origin_block) and not origin_block.destroyed:
		origin_block.hatch_locked = false
		origin_block.hatch_progress = 0.0
		if board.blocks.has(origin_block.cell) and board.blocks[origin_block.cell] == origin_block:
			board.shatter_block_at(origin_block.cell, "hatch_burst", false)  # intentional instant safety clear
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
	_play_sfx("SHATTER", {"volume_db": -6.0, "pitch": 1.45})
	_sync_state_enum()
	mark_visual_dirty()

## One chew bite on the block at `target` (always the cell directly ahead):
## round-scaled normalized damage, short cooldown, recoil + crack flash. Bees
## stay angry even when the block breaks (shared anger never calms on destruction).
func _deal_chew_damage(target: Vector2i) -> void:
	chew_cooldown = GameConfig.CHEW_COOLDOWN
	facing = target - cell
	var blk: Block = board.blocks[target]
	blk.pulse_dig_flash(0.25)
	blk.trigger_recoil(Vector2(facing))
	_play_sfx("CRACK", {"volume_db": -4.0, "pitch": 0.8})
	var chew_damage: float = config.get_chew_damage() if config != null else GameConfig.chew_damage_for_round(1)
	if blk.apply_crack_damage(chew_damage):
		board.shatter_block_at(target, "enemy_chew", false)  # bees stay angry even when it breaks
	else:
		blk.mark_visual_dirty()

func _start_dig() -> void:
	var best_cell := Vector2i(-1, -1)
	var best_d := 999999
	var p_cell: Vector2i = board.player.cell if board.player != null else home_cell
	for d in GameConfig.DIRS:
		var bc: Vector2i = cell + d
		if board.blocks.has(bc):
			var blk = board.blocks[bc]
			if is_instance_valid(blk) and not blk.destroyed and int(blk.kind) == Block.Kind.BLOCK and not blk.hatch_locked:
				var dist := absi(bc.x - p_cell.x) + absi(bc.y - p_cell.y)
				if dist < best_d:
					best_d = dist
					best_cell = bc
	if best_cell != Vector2i(-1, -1):
		dig_target_cell = best_cell
		dig_timer = GameConfig.ENEMY_DIG_TELEGRAPH
		facing = best_cell - cell
		trapped_timer = 0.0
		_play_sfx("CRACK", {"volume_db": -5.0, "pitch": 0.75})

func relocate_to_reachable_cell() -> void:
	if board == null:
		return
	var target: Vector2i = board.find_reachable_floor_cell(true)
	if target == Vector2i(-1, -1) or not board.can_enemy_enter(target):
		return
	if board.has_method("spawn_puff_at_cell"):
		board.spawn_puff_at_cell(cell, Color(1.0, 0.5, 0.5))
	mover.reset(target)
	pos = Vector2(target)
	trapped_timer = 0.0
	unstuck_timer = 0.0
	if board.has_method("spawn_puff_at_cell"):
		board.spawn_puff_at_cell(cell, Color(1.0, 0.7, 0.4))
	# Brief stun on arrival gives player fair reaction time.
	pending_stun_duration = 0.85
	fsm.transition_to(AIStates.key_for(AIStates.State.STUNNED))
	_sync_state_enum()

func can_be_crushed() -> bool:
	return not dead and state != State.SPAWNING

func crush() -> bool:
	if not can_be_crushed():
		return false
	dead = true
	moving = false
	visible = false
	if board is GridBoard:
		(board as GridBoard).set_enemy_stunned(self, false)
	return true

# ---------------------------------------------------------------------------
# Directional oblique bee rendering (SIDE / FRONT / BACK — never top-down rotated)
# ---------------------------------------------------------------------------

func get_view_mode() -> int:
	return ObliqueView.mode_for(facing)

func get_view_name() -> String:
	return ObliqueView.name_for(facing)

var _renderer: EnemyRenderer = null  ## Bee rendering subsystem (drawn from _draw).

func _get_renderer() -> EnemyRenderer:
	if _renderer == null:
		_renderer = EnemyRenderer.new()
		_renderer.enemy = self
	return _renderer

func _draw() -> void:
	_get_renderer().draw_enemy()
