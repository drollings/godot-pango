class_name EnemyMovement
extends RefCounted

## Enemy locomotion, steering, chewing, digging and relocation, extracted
## from Enemy (movement cluster). Operates on the owning bee through typed
## fields; sound effects flow through the injected sink Callable.

var bee: Enemy = null
var sfx_sink: Callable = Callable()


func setup(p_bee: Enemy, p_sfx_sink: Callable) -> void:
	bee = p_bee
	sfx_sink = p_sfx_sink


func _play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN) -> void:
	if sfx_sink.is_valid():
		sfx_sink.call(event_id, volume_db_override, pitch_override)


## Bees anger when they cannot find a path to the player for a sustained period
## (sealed off by blocks/walls). Bees with a path (or stunned/spawning) never do.
## True if the player BFS field reaches this bee (its cell, rounded pos, or step target).
func _has_path_to_player(pass_hatch: bool) -> bool:
	var nav: GridNavigation = bee.context.navigation
	if nav.distance_at(bee.cell, pass_hatch) >= 0:
		return true
	if nav.distance_at(Vector2i(roundi(bee.pos.x), roundi(bee.pos.y)), pass_hatch) >= 0:
		return true
	return bee.moving and nav.distance_at(bee.to_cell, pass_hatch) >= 0


## True when this bee still needs to find a way out: boxed in (no open dirs) or
## sealed off from the player (no BFS path). Angry bees chew front blocks then.
func _bee_needs_path_out() -> bool:
	if not bee.context.state.has_open_enemy_dir(bee.cell):
		return true
	return not _has_path_to_player(false)


func _update_anger(dt: float) -> void:
	if bee.angry or bee.dead or bee.context == null:
		bee.no_path_timer = 0.0
		return
	if bee.state != Enemy.State.PATROL and bee.state != Enemy.State.CHASE:
		bee.no_path_timer = 0.0
		return
	# Hatch-aware BFS: pockets reachable only through unhatched H blocks still
	# count as having a path (they open when a bee bursts through), so bees
	# there don't falsely anger the hive right after level start.
	if _has_path_to_player(true):
		bee.no_path_timer = 0.0
		return
	bee.no_path_timer += dt
	if bee.no_path_timer >= GameTuning.ANGER_NO_PATH_DELAY:
		bee.no_path_timer = 0.0
		if bee.context != null:
			bee.context.anger_enemy(bee, "no_path")
		else:
			bee.angry = true


## True if `c` holds a chewable normal BLOCK (not hatch-locked).
func _is_chewable_block(c: Vector2i) -> bool:
	if bee.context == null or bee.context.state == null or not bee.context.state.has_block_at(c):
		return false
	var chew_blk: Block = bee.context.state.blocks[c] as Block
	return chew_blk != null and chew_blk.spec_enemy_chewable() and not chew_blk.hatch_locked


## Dominant-axis direction from this bee toward the player's reference cell.
func _dir_toward_player() -> Vector2i:
	if bee.context == null or bee.context.state.player == null:
		return Vector2i.ZERO
	var delta: Vector2i = bee.context.state.player.get_reference_cell() - bee.cell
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
	if bee.context == null or dir == Vector2i.ZERO:
		return false
	var nav: GridNavigation = bee.context.navigation
	var beyond := bee.cell + dir * 2
	var open_dist: int = nav.distance_at(bee.cell, false)
	var beyond_dist: int = nav.distance_at(beyond, false)
	if open_dist < 0 or beyond_dist < 0:
		return false
	var chew_dist: int = 2 + beyond_dist  # into front block, then to beyond, then open BFS onward
	return open_dist - chew_dist >= GameTuning.CHEW_SHORTCUT_MIN_SAVING_CELLS


## Should this bee chew the front block `front` right now? Only when seeking a
## path out (trapped / no open BFS path to the player), or when CHASING and
## chewing straight ahead is a much more direct route than any open path (see
## _chew_route_much_more_direct). Bees only ever chew straight ahead — never
## side/back blocks.
func _should_chew_front(front: Vector2i) -> bool:
	if _bee_needs_path_out():
		return true
	if bee.state != Enemy.State.CHASE:
		return false
	return _chew_route_much_more_direct(front - bee.cell)


func _advance_movement(dt: float) -> void:
	var speed: float = bee.base_speed * float(bee.fsm.speed_mult)
	var budget := speed * dt
	var iter_guard := 0
	var old_cell := bee.cell

	while budget > 0.00001 and iter_guard < 6:
		iter_guard += 1
		if not bee.moving:
			if bee.angry:
				# Turn to face the player when a chewable block lies in the dominant
				# direction toward them AND chewing it would be a much more direct
				# route (or there is no open path out): chance scales with hive
				# madness (20% at madness 1 ... guaranteed at BEE_MAX_MADNESS).
				if bee.state == Enemy.State.CHASE and bee.chew_cooldown <= 0.0:
					var to_p := _dir_toward_player()
					var madness := maxi(1, int(bee.context.state.bee_madness))
					if to_p != Vector2i.ZERO and to_p != bee.facing and _is_chewable_block(bee.cell + to_p) and _should_chew_front(bee.cell + to_p):
						if madness >= GameTuning.BEE_MAX_MADNESS or (bee.context.state.rng.randf() < clampf(float(madness) * 0.2, 0.0, 1.0)):
							bee.facing = to_p
				# Chew ONLY the block straight ahead, repeatedly, until it breaks:
				# while a front chew is due or cooling down, stay put facing it
				# instead of wandering off to chew other nearby blocks.
				var front := bee.cell + bee.facing
				if _is_chewable_block(front) and _should_chew_front(front):
					if bee.chew_cooldown <= 0.0:
						_deal_chew_damage(front)
					break
			var chosen := _choose_next_dir()
			if chosen == Vector2i.ZERO:
				break
			bee.mover.begin_step(chosen)
			bee.facing = chosen
			bee.last_move_dir = chosen
		var step_amt := minf(budget, bee.mover.remaining())
		budget -= step_amt
		bee.walk_phase += step_amt * TAU
		bee.mover.advance_by(step_amt)
		bee.pos = bee.mover.pos_for()

	if bee.cell != old_cell:
		bee.trapped_timer = 0.0
		bee.unstuck_timer = 0.0
	else:
		# Trapped check only when stationary (no active step underway).
		var open_dirs: Array[Vector2i] = bee.context.state.get_open_enemy_dirs(bee.cell)
		if open_dirs.is_empty() and not bee.moving:
			bee.trapped_timer += dt
			bee.unstuck_timer += dt
			# Ultimate relocate failsafe takes priority so dig attempts can never starve it.
			if bee.unstuck_timer >= bee.config.unstuck_timeout:
				relocate_to_reachable_cell()
			elif bee.angry:
				# Angry trapped bees never dig sideways blocks: face the player
				# (the front-chew above handles the block ahead once facing it).
				var to_p2 := _dir_toward_player()
				if to_p2 != Vector2i.ZERO and _is_chewable_block(bee.cell + to_p2):
					bee.facing = to_p2
			elif bee.config.dig_blocks_when_trapped and bee.trapped_timer >= GameTuning.ENEMY_DIG_DELAY and bee.dig_timer <= 0.0:
				_start_dig()
		else:
			# Moving freely resets anti-trap accumulation quickly.
			bee.unstuck_timer = maxf(0.0, bee.unstuck_timer - dt * 2.0)
			bee.trapped_timer = maxf(0.0, bee.trapped_timer - dt * 2.0)


func _choose_next_dir() -> Vector2i:
	var candidates: Array[Vector2i] = bee.context.state.get_open_enemy_dirs(bee.cell)
	if candidates.is_empty():
		return Vector2i.ZERO

	var non_rev: Array[Vector2i] = []
	for d in candidates:
		if d != -bee.last_move_dir:
			non_rev.append(d)

	var steering: StringName = bee.fsm.steering_mode if bee.fsm != null else &"patrol"
	if steering == &"chase":
		var nav: GridNavigation = bee.context.navigation
		var best_dir: Vector2i = candidates[0]
		var best_score := -INF
		# Rotate tie-breaking base by spawn_index so squads fan out deterministically.
		var pool: Array[Vector2i] = candidates.duplicate()
		var rot := bee.spawn_index % pool.size()
		pool = pool.slice(rot) + pool.slice(0, rot)
		for d in pool:
			var ncell: Vector2i = bee.cell + d
			var score := 0.0
			var d_to_player: int = nav.distance_at(ncell, false)
			if d_to_player >= 0:
				score = 1000.0 - float(d_to_player) * 10.0
			else:
				var p_cell: Vector2i = bee.context.state.player.cell if bee.context.state.player != null else bee.cell
				score = -float(absi(ncell.x - p_cell.x) + absi(ncell.y - p_cell.y))
			# Discourage reversing back down the lane unless it clearly helps.
			if d == -bee.last_move_dir and non_rev.size() > 0:
				score -= 28.0
			# Prefer cells closer to player's direct line as a tiebreak.
			score += bee.rng.randf_range(0.0, 3.0)
			if score > best_score:
				best_score = score
				best_dir = d
		if bee.rng.randf() < bee.config.chase_turn_bias:
			return best_dir
		# Unpredictable juke chance (still favors non-reverse turns).
		var random_pool: Array[Vector2i] = non_rev if non_rev.size() > 0 else candidates
		return random_pool[bee.rng.randi_range(0, random_pool.size() - 1)]

	# PATROL steering: prefer straight lanes, occasional random turns at junctions.
	if non_rev.is_empty():
		return candidates[bee.rng.randi_range(0, candidates.size() - 1)]
	if candidates.has(bee.last_move_dir) and bee.rng.randf() < bee.config.patrol_straight_bias:
		return bee.last_move_dir
	return non_rev[bee.rng.randi_range(0, non_rev.size() - 1)]


## One chew bite on the block at `target` (always the cell directly ahead):
## round-scaled normalized damage, short cooldown, recoil + crack flash. Bees
## stay angry even when the block breaks (shared anger never calms on destruction).
func _deal_chew_damage(target: Vector2i) -> void:
	bee.chew_cooldown = GameTuning.CHEW_COOLDOWN
	bee.facing = target - bee.cell
	var blk: Block = bee.context.state.blocks[target]
	blk.pulse_dig_flash(0.25)
	blk.trigger_recoil(Vector2(bee.facing))
	_play_sfx(SfxCatalog.Event.CRACK, -4.0, 0.8)
	var chew_damage: float = bee.config.get_chew_damage() if bee.config != null else GameTuning.chew_damage_for_round(1)
	if blk.apply_crack_damage(chew_damage):
		bee.context.shatter_block_at(target, "enemy_chew")  # bees stay bee.angry even when it breaks
	else:
		blk.mark_visual_dirty()


func _start_dig() -> void:
	var best_cell := Vector2i(-1, -1)
	var best_d := 999999
	var p_cell: Vector2i = bee.context.state.player.cell if bee.context.state.player != null else bee.home_cell
	for d in GameTuning.DIRS:
		var bc: Vector2i = bee.cell + d
		if bee.context.state.blocks.has(bc):
			var blk = bee.context.state.blocks[bc]
			if is_instance_valid(blk) and not blk.destroyed and blk.spec_enemy_diggable() and not blk.hatch_locked:
				var dist := absi(bc.x - p_cell.x) + absi(bc.y - p_cell.y)
				if dist < best_d:
					best_d = dist
					best_cell = bc
	if best_cell != Vector2i(-1, -1):
		bee.dig_target_cell = best_cell
		bee.dig_timer = GameTuning.ENEMY_DIG_TELEGRAPH
		bee.facing = best_cell - bee.cell
		bee.trapped_timer = 0.0
		_play_sfx(SfxCatalog.Event.CRACK, -5.0, 0.75)


func relocate_to_reachable_cell() -> void:
	if bee.context == null:
		return
	var target: Vector2i = bee.context.spawning.find_reachable_floor_cell(true)
	if target == Vector2i(-1, -1) or not bee.context.state.can_enemy_enter(target):
		return
	if bee.context != null:
		bee.context.spawn_puff_at_cell(bee.cell, GamePalette.COLOR_PUFF_RED)
	bee.mover.reset(target)
	bee.pos = Vector2(target)
	bee.trapped_timer = 0.0
	bee.unstuck_timer = 0.0
	if bee.context != null:
		bee.context.spawn_puff_at_cell(bee.cell, GamePalette.COLOR_PUFF_ORANGE)
	# Brief stun on arrival gives player fair reaction time.
	bee.pending_stun_duration = 0.85
	bee.fsm.transition_to((bee.ai_registry if bee.ai_registry != null else AIStates.shared()).key_for_enum(Enemy.State.STUNNED))
	bee._sync_state_enum()
