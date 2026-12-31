extends RefCounted

## Deterministic arcade bot ("camp & snipe" Pengo tactics) for automated gameplay,
## clearability proofs and soft-lock fuzzing. Uses its own RNG (never perturbs board RNG).
##
## Core tactic mirrors how Pengo is actually played: stand behind an block in
## a clear lane on the side where Sno-Bees are approaching from, let chasers line up
## down the lane, and shove the block into them. Includes immediate adjacent shots,
## vibration stuns on pursuers, and threat-aware BFS pathing.

var rng := RandomNumberGenerator.new()
var _path: Array[Vector2i] = []
var _repath_timer: float = 0.0
var _goal_stand: Vector2i = Vector2i(-1, -1)
var _goal_shove_dir: Vector2i = Vector2i.ZERO
var _hold_time: float = 0.0
var _wander_dir: Vector2i = Vector2i.ZERO
var _wander_timer: float = 0.0
var _shot_cooldown: float = 0.0
var _was_dying: bool = false
var _no_progress_time: float = 0.0
var _last_ref_cell: Vector2i = Vector2i(-999, -999)
var _force_roam_path: Array[Vector2i] = []
var _roam_timer: float = 0.0
var _last_kills: int = -1
var _stuck_anchor: Vector2 = Vector2.ZERO
var _stuck_timer: float = 0.0
var _last_failed_stand: Vector2i = Vector2i(-99, -99)
var _failed_stand_timer: float = 0.0
var _opp_peck_cd: float = 0.0


func _init(seed_val: int = 12345) -> void:
	rng.seed = seed_val


func reset_for_wave() -> void:
	_path.clear()
	_goal_stand = Vector2i(-1, -1)
	_repath_timer = 0.0
	_hold_time = 0.0
	_wander_timer = 0.0
	_shot_cooldown = 0.0
	_was_dying = false
	_no_progress_time = 0.0
	_force_roam_path.clear()
	_roam_timer = 0.0
	_stuck_timer = 0.0
	_failed_stand_timer = 0.0


func drive(board: GridBoard, dt: float) -> void:
	var p := board.player
	if p == null or p.dead or p.dying:
		_was_dying = true
		_goal_stand = Vector2i(-1, -1)
		_path.clear()
		if p != null:
			p.clear_virtual_input()
		return
	if _was_dying:
		_was_dying = false
		_goal_stand = Vector2i(-1, -1)
		_path.clear()
		_hold_time = 0.0
	p.use_virtual_input = true
	_repath_timer = maxf(0.0, _repath_timer - dt)
	_wander_timer = maxf(0.0, _wander_timer - dt)
	_shot_cooldown = maxf(0.0, _shot_cooldown - dt)
	_opp_peck_cd = maxf(0.0, _opp_peck_cd - dt)

	var threat := _compute_threat(board)
	var p_invuln: bool = p.invuln_timer > 0.3

	# Anti-dither watchdog: position window — if player stayed within 1.2 tiles for 2.0s, roam to another lane.
	_roam_timer = maxf(0.0, _roam_timer - dt)
	_failed_stand_timer = maxf(0.0, _failed_stand_timer - dt)
	if _stuck_anchor == Vector2.ZERO:
		_stuck_anchor = p.pos
		_stuck_timer = 0.0
	if Vector2(p.pos).distance_to(_stuck_anchor) > 1.2 or board.round_enemies_crushed != _last_kills:
		_stuck_anchor = p.pos
		_stuck_timer = 0.0
		_last_kills = board.round_enemies_crushed
	else:
		_stuck_timer += dt
	if _stuck_timer >= 2.0 and _roam_timer <= 0.0:
		_stuck_timer = 0.0
		_goal_stand = Vector2i(-1, -1)
		_path.clear()
		_hold_time = 0.0
		var cur_ref := p.get_reference_cell()
		for _try_i in range(8):
			var rg := _pick_roam_goal(board, cur_ref)
			var rp := _bfs_path(board, cur_ref, rg, {})
			if not rp.is_empty():
				_force_roam_path = rp
				break
		_roam_timer = 1.6
	if _roam_timer > 0.0 and not _force_roam_path.is_empty():
		if not _try_immediate_shot(board):
			var next_rc: Vector2i = _force_roam_path[0]
			var cur_ref2 := p.get_reference_cell()
			var rdir := next_rc - cur_ref2
			if absi(rdir.x) + absi(rdir.y) == 1 and board.is_walkable_for_player(next_rc):
				p.set_virtual_held(rdir)
				if Vector2(p.pos).distance_to(Vector2(next_rc)) < 0.25:
					_force_roam_path.remove_at(0)
				return
			_force_roam_path.remove_at(0)
		else:
			return

	# 1) Immediate adjacent shooting opportunity beats everything else.
	if _shot_cooldown <= 0.0:
		if _try_immediate_shot(board):
			_shot_cooldown = 0.14
			_goal_stand = Vector2i(-1, -1)
			_path.clear()
			return

	# Opportunistic corridor pecks: open blocked lanes, shatter backed blocks and
	# trigger wall stuns when bees are in the area.
	if _opp_peck_cd <= 0.0:
		if _try_opportunistic_peck(board):
			_opp_peck_cd = 0.42
			_goal_stand = Vector2i(-1, -1)
			return

	# Nearest unstunned threat distance (predictive).
	var nearest_dist := 999.0
	var away := Vector2.ZERO
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and e.is_hostile():
			var ep: Vector2 = e.pos + Vector2(e.facing) * 0.35
			var d := Vector2(p.pos).distance_to(ep)
			if d < nearest_dist:
				nearest_dist = d
				away = ep - Vector2(p.pos)

	# 2) Active stand-and-snipe plan.
	if _goal_stand.x >= 0:
		var ref := p.get_reference_cell()
		if ref == _goal_stand:
			p.set_virtual_held(Vector2i.ZERO)
			# Shoot as soon as any enemy is along our lane ray (even at close range — block is faster!).
			var hits := _ray_enemy_hits(board, _goal_stand + _goal_shove_dir, _goal_shove_dir, 11, 0.12)
			if hits > 0 and _shot_cooldown <= 0.0:
				p.trigger_virtual_shove(_goal_shove_dir)
				_shot_cooldown = 0.15
				_goal_stand = Vector2i(-1, -1)
				_hold_time = 0.0
				return
			# Leave camp early if an enemy flanks us from outside our firing lane.
			if not p_invuln and nearest_dist < 2.5:
				_goal_stand = Vector2i(-1, -1)
				_hold_time = 0.0
				if not _try_defensive_stun(board):
					_flee_from(board, threat, away)
				return
			_hold_time += dt
			if _hold_time < 0.75:
				return
			# Lane produced no targets in 1.5s -> re-evaluate camp spot.
			_goal_stand = Vector2i(-1, -1)
			_hold_time = 0.0

		if _goal_stand.x >= 0:
			if _repath_timer <= 0.0 or _path.is_empty():
				_path = _bfs_path(board, ref, _goal_stand, {} if p_invuln else threat)
				_repath_timer = 0.25
			if _path.is_empty():
				if ref != _goal_stand:
					_goal_stand = Vector2i(-1, -1)
			else:
				var next_c: Vector2i = _path[0]
				var dir := next_c - ref
				if absi(dir.x) + absi(dir.y) == 1 and board.is_walkable_for_player(next_c) and (p_invuln or not threat.has(next_c) or next_c == _goal_stand):
					p.set_virtual_held(dir)
					if Vector2(p.pos).distance_to(Vector2(next_c)) < 0.2:
						_path.remove_at(0)
					return
				if not _path.is_empty():
					_path.remove_at(0)

	# 3) Flee close pursuers (with defensive vibration stun attempt).
	if not p_invuln and nearest_dist < 2.6:
		if _try_defensive_stun(board):
			return
		_flee_from(board, threat, away)
		_goal_stand = Vector2i(-1, -1)
		return

	# 4) Squish a nearby STUNNED bee by walking over it (free points, clears threats).
	if _try_squish_stunned(board, threat, p_invuln):
		return

	# 5) Pick a fresh camp-and-snipe position.
	if _goal_stand.x < 0:
		_choose_camp_spot(board, threat, p_invuln)
		if _goal_stand.x >= 0:
			_hold_time = 0.0
			_path = _bfs_path(board, p.get_reference_cell(), _goal_stand, {} if p_invuln else threat)
			_repath_timer = 0.2
			# Execute first step immediately this frame.
			var ref0 := p.get_reference_cell()
			if _path.size() > 0:
				var d0: Vector2i = _path[0] - ref0
				if absi(d0.x) + absi(d0.y) == 1 and board.is_walkable_for_player(_path[0]):
					p.set_virtual_held(d0)
					return
			elif ref0 == _goal_stand:
				p.set_virtual_held(Vector2i.ZERO)
				return

	# 6) Smooth lane patrol between shooting spots.
	_wander(board, threat)


func _try_squish_stunned(board: GridBoard, threat: Dictionary, p_invuln: bool) -> bool:
	var p := board.player
	var ref := p.get_reference_cell()
	var best_target := Vector2i(-1, -1)
	var best_d := 99.0
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and e.state == Enemy.State.STUNNED:
			var d := Vector2(p.pos).distance_to(e.pos)
			if d < best_d and d < 6.5:
				best_d = d
				best_target = e.cell
	if best_target.x < 0:
		return false
	# Walk directly toward the stunned bee along a BFS path.
	var path := _bfs_path(board, ref, best_target, {} if p_invuln else threat)
	if path.is_empty() and ref != best_target:
		# Allow walking through threat cells to reach a stunned bee right next to us if safe enough.
		path = _bfs_path(board, ref, best_target, {})
	if path.is_empty() and ref != best_target:
		return false
	# If stunned bee's cell currently unwalkable (shouldn't be — bees stand on floor), walk adjacent.
	var goal_c: Vector2i = path[0] if not path.is_empty() else best_target
	var dir := goal_c - ref
	if absi(dir.x) + absi(dir.y) != 1:
		return false
	if board.is_walkable_for_player(goal_c) or Vector2(p.pos).distance_to(Vector2(best_target)) < 0.9:
		p.set_virtual_held(dir)
		return true
	return false


func _pick_roam_goal(board: GridBoard, from_c: Vector2i) -> Vector2i:
	var opts: Array[Vector2i] = []
	for y in range(1, board.height - 1):
		for x in range(1, board.width - 1):
			var c := Vector2i(x, y)
			if board.is_walkable_for_player(c) and absi(c.x - from_c.x) + absi(c.y - from_c.y) >= 5:
				opts.append(c)
	if opts.is_empty():
		return from_c
	return opts[rng.randi_range(0, opts.size() - 1)]


func _compute_threat(board: GridBoard) -> Dictionary:
	var threat: Dictionary = {}
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and e.is_hostile():
			var lead := e.pos + Vector2(e.facing) * 0.85
			var cells: Array[Vector2i] = [e.cell, Vector2i(roundi(e.pos.x), roundi(e.pos.y)), Vector2i(roundi(lead.x), roundi(lead.y))]
			for base_c in cells:
				threat[base_c] = true
				for d in GameTuning.DIRS:
					threat[base_c + d] = true
	return threat


func _ray_enemy_hits(board: GridBoard, start_cell: Vector2i, dir: Vector2i, max_steps: int = 10, lead_time: float = 0.1) -> int:
	var hits := 0
	var ray_cells: Array[Vector2i] = []
	var c := start_cell
	for i in range(max_steps):
		if not board.is_in_bounds(c) or board.is_wall(c) or board.has_block_at(c):
			break
		ray_cells.append(c)
		c += dir
	if ray_cells.is_empty():
		return 0
	for e in board.enemies:
		if not is_instance_valid(e) or e.dead or not e.can_be_crushed():
			continue
		var ep: Vector2 = e.pos
		if e.moving and lead_time > 0.0:
			ep += Vector2(e.move_dir) * e.base_speed * lead_time
		for rc in ray_cells:
			if Vector2(rc).distance_to(ep) <= 0.74:
				hits += 1
				break
	return hits


func _ray_length(board: GridBoard, start_cell: Vector2i, dir: Vector2i) -> int:
	var n := 0
	var c := start_cell
	while n < 12 and board.is_in_bounds(c) and not board.is_wall(c) and not board.has_block_at(c):
		n += 1
		c += dir
	return n


func _can_shoot_block(board: GridBoard, b: Block, dir: Vector2i) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	# Diamonds in every mode can be pecked flying (but never slow-pushed).
	var beyond := b.cell + dir
	if not board.is_in_bounds(beyond) or board.is_wall(beyond) or board.has_block_at(beyond):
		return false
	return true


func _try_opportunistic_peck(board: GridBoard) -> bool:
	var p := board.player
	var ref := p.get_reference_cell()
	if Vector2(p.pos).distance_to(Vector2(ref)) > 0.4 and p.moving:
		return false
	# Are there bees within ~6 tiles (corridor interest)?
	var bees_near := false
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and Vector2(p.pos).distance_to(e.pos) < 6.5:
			bees_near = true
			break
	if not bees_near:
		return false
	var best_dir := Vector2i.ZERO
	var best_score := 0.0
	for d in GameTuning.DIRS:
		var bc := ref + d
		if not board.has_block_at(bc):
			continue
		var b: Block = board.blocks[bc]
		if b.hatch_locked or b.kind != Block.Kind.BLOCK:
			continue
		var beyond := bc + d
		var wall_backed := (not board.is_in_bounds(beyond)) or board.is_wall(beyond)
		var backed := wall_backed or board.has_block_at(beyond)
		var score := 0.0
		if backed:
			# Pecking backed block crushes it open (or stuns bees on wall).
			score = 20.0 + (35.0 if wall_backed else 0.0)
			# Only valuable to break open if a corridor lies beyond after breaking or for stun.
			if wall_backed:
				score += 15.0
		else:
			# Flying block down corridor: check bees near corridor line (slightly generous radius).
			var ray_n := _ray_length(board, bc + d, d)
			score = float(ray_n) * 3.0 + float(_ray_enemy_hits(board, bc + d, d, 9, 0.2)) * 30.0
		score += rng.randf_range(0.0, 14.0)
		if score > best_score:
			best_score = score
			best_dir = d
	# Only execute if score meaningful (avoid aimless whiffing of random side blocks).
	if best_dir != Vector2i.ZERO and best_score >= 26.0:
		p.set_virtual_held(Vector2i.ZERO)
		p.trigger_virtual_peck(best_dir)
		return true
	return false


func _try_immediate_shot(board: GridBoard) -> bool:
	var p := board.player
	var ref := p.get_reference_cell()
	if Vector2(p.pos).distance_to(Vector2(ref)) > 0.35 and p.moving:
		return false
	var best_dir := Vector2i.ZERO
	var best_hits := 0
	for d in GameTuning.DIRS:
		var bc := ref + d
		if not board.has_block_at(bc):
			continue
		var b: Block = board.blocks[bc]
		if not _can_shoot_block(board, b, d):
			continue
		var hits := _ray_enemy_hits(board, bc + d, d, 11, 0.1)
		if hits > best_hits:
			best_hits = hits
			best_dir = d
	if best_dir != Vector2i.ZERO:
		p.set_virtual_held(Vector2i.ZERO)
		p.trigger_virtual_peck(best_dir)
		return true
	return false


func _try_defensive_stun(board: GridBoard) -> bool:
	# Peck a block backed against the map WALL so bees against that wall get stunned.
	var p := board.player
	var ref := p.get_reference_cell()
	if not board.config.stun_enabled:
		return false
	for d in GameTuning.DIRS:
		var bc := ref + d
		if not board.has_block_at(bc):
			continue
		var b: Block = board.blocks[bc]
		if b.kind != Block.Kind.BLOCK or b.hatch_locked:
			continue
		var beyond := bc + d
		var against_map_wall := (not board.is_in_bounds(beyond)) or board.is_wall(beyond)
		if not against_map_wall:
			continue
		# Only bees next to the kicked wall SECTION are stunned (facing that side).
		var side := board.rules.wall_side_of(beyond)
		for e in board.enemies:
			if is_instance_valid(e) and not e.dead and e.state != Enemy.State.STUNNED and e.state != Enemy.State.SPAWNING and e.stun_immunity_timer <= 0.0:
				if side >= 0 and board.is_bee_against_wall_section(e, side):
					p.set_virtual_held(Vector2i.ZERO)
					p.trigger_virtual_peck(d)
					return true
	return false


func _bot_can_pass(board: GridBoard, c: Vector2i) -> bool:
	if board.is_walkable_for_player(c):
		return true
	if board.has_block_at(c):
		var b: Block = board.blocks[c]
		if b.kind == Block.Kind.BLOCK and not b.hatch_locked:
			return true
		# Diamonds are never walk-passable: they cannot be slow-pushed, only pecked.
	return false


func _flee_from(board: GridBoard, threat: Dictionary, away_vec: Vector2) -> void:
	var p := board.player
	var ref := p.get_reference_cell()
	var best_dir := Vector2i.ZERO
	var best_score := -INF
	var dir_away := Vector2i(-signi(away_vec.x), -signi(away_vec.y))
	if absf(away_vec.x) >= absf(away_vec.y):
		dir_away = Vector2i(-signi(away_vec.x), 0)
	else:
		dir_away = Vector2i(0, -signi(away_vec.y))

	for d in GameTuning.DIRS:
		var nc := ref + d
		if not _bot_can_pass(board, nc):
			continue
		var score := Vector2(d).dot(-away_vec.normalized()) * 5.0 + rng.randf_range(0.0, 0.4)
		if threat.has(nc):
			score -= 5.0  # Penalize enemy-adjacent cells without refusing them outright.
		if not _bot_can_pass(board, nc + d):
			score -= 5.0  # Strongly avoid running into dead-end pockets.
		# Reversal is instant in our player controller — don't penalize backing up much.
		if p.moving and d == -p.move_dir:
			score += 0.6
		if d == dir_away:
			score += 2.0
		if score > best_score:
			best_score = score
			best_dir = d
	if best_dir != Vector2i.ZERO:
		p.set_virtual_held(best_dir)
		# If escaping through an block, shove it immediately so lane opens next tick.
		if board.has_block_at(ref + best_dir):
			p.trigger_virtual_peck(best_dir)
	else:
		# Completely boxed by blocks: shove away from threat and push into it.
		p.set_virtual_held(dir_away)
		p.trigger_virtual_shove(dir_away)


func _choose_camp_spot(board: GridBoard, threat: Dictionary, _p_invuln: bool) -> void:
	var p := board.player
	var ref := p.get_reference_cell()

	# Direction from player toward nearest average of enemies (we want to shoot TOWARD them).
	var enemy_dir_sum := Vector2.ZERO
	var enemies_near := 0
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and not e.can_be_crushed():
			continue
		if is_instance_valid(e) and not e.dead:
			var diff := e.pos - Vector2(p.pos)
			if diff.length() < 14.0:
				enemy_dir_sum += diff.normalized()
				enemies_near += 1
	var toward_enemies := enemy_dir_sum.normalized() if enemy_dir_sum.length() > 0.01 else Vector2.ZERO

	var best_score := -INF
	var best_stand := Vector2i(-1, -1)
	var best_dir := Vector2i.ZERO

	for key in board.blocks.keys():
		var b: Block = board.blocks[key]
		if not is_instance_valid(b) or b.destroyed or b.hatch_locked:
			continue
		var bc: Vector2i = b.cell
		# Local play only: never march across the map through chasing packs.
		if absi(bc.x - ref.x) + absi(bc.y - ref.y) > 6:
			continue
		for d in GameTuning.DIRS:
			if not _can_shoot_block(board, b, d):
				continue
			var stand := bc - d
			if not board.is_walkable_for_player(stand):
				continue
			var travel := absi(stand.x - ref.x) + absi(stand.y - ref.y)
			var ray_len := _ray_length(board, bc + d, d)
			if ray_len < 1:
				continue
			var score := float(ray_len) * 6.0 - float(travel) * 5.0
			score += Vector2(d).dot(toward_enemies) * 45.0
			score += float(_ray_enemy_hits(board, bc + d, d, 10, 0.25)) * 80.0
			if board.get_open_enemy_dirs(stand).size() < 2 and stand != ref:
				score -= 35.0  # Dead-end pocket penalty (soft, not hard ban).
			if threat.has(stand) and stand != ref:
				score -= 45.0  # Threat proximity penalty (soft, not hard skip).
			if stand == _last_failed_stand and _failed_stand_timer > 0.0:
				score -= 140.0
			score += rng.randf_range(0.0, 12.0)
			if score > best_score:
				best_score = score
				best_stand = stand
				best_dir = d

	if best_stand != Vector2i(-1, -1):
		# Only commit if reachable via safe path (or directly already there).
		var p_path := _bfs_path(board, ref, best_stand, {} if _p_invuln else threat)
		if p_path.is_empty() and best_stand != ref:
			# Fall back to unfiltered path if safe BFS couldn't reach (can still shove through ice).
			p_path = _bfs_path(board, ref, best_stand, {})
		if p_path.is_empty() and best_stand != ref:
			best_stand = Vector2i(-1, -1)

	if best_stand != Vector2i(-1, -1):
		_goal_stand = best_stand
		_goal_shove_dir = best_dir


func _bfs_path(board: GridBoard, start: Vector2i, goal: Vector2i, avoid: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if start == goal:
		return out
	if not board.is_walkable_for_player(goal):
		return out
	var prev: Dictionary = {start: start}
	var q: Array[Vector2i] = [start]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		if cur == goal:
			break
		for d in GameTuning.DIRS:
			var np := cur + d
			if prev.has(np):
				continue
			if not board.is_walkable_for_player(np):
				continue
			if avoid.has(np) and np != goal and np != start:
				continue
			prev[np] = cur
			q.append(np)
	if not prev.has(goal):
		return out
	var c := goal
	while c != start:
		out.push_front(c)
		c = prev[c]
	return out


func _wander(board: GridBoard, threat: Dictionary) -> void:
	var p := board.player
	var ref := p.get_reference_cell()
	if p.moving and p.move_dir != Vector2i.ZERO:
		var ahead := ref + p.move_dir
		if board.is_walkable_for_player(ahead) and not threat.has(ahead):
			p.set_virtual_held(p.move_dir)
			return

	# Cleanup phase or idle: know where nearest enemy is so we herd toward lanes with foes.
	var nearest_e_pos := Vector2(-1, -1)
	var best_enemy_d := 999.0
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead:
			var dd := Vector2(p.pos).distance_to(e.pos)
			if dd < best_enemy_d:
				best_enemy_d = dd
				nearest_e_pos = e.pos

	if _wander_dir == Vector2i.ZERO or _wander_timer <= 0.0 or not board.is_walkable_for_player(ref + _wander_dir) or threat.has(ref + _wander_dir):
		var best_dir := Vector2i.ZERO
		var best_score := -INF
		for d in GameTuning.DIRS:
			var nc := ref + d
			if not board.is_walkable_for_player(nc) or threat.has(nc):
				continue
			var score := rng.randf_range(0.0, 4.0)
			if d == _wander_dir:
				score += 3.0
			if board.has_block_at(nc + d):
				score += 1.5
			# Actively herd toward remaining stragglers so shots line up promptly.
			if nearest_e_pos.x >= 0.0:
				var before_d := absf(float(ref.x) - nearest_e_pos.x) + absf(float(ref.y) - nearest_e_pos.y)
				var after_d := absf(float(nc.x) - nearest_e_pos.x) + absf(float(nc.y) - nearest_e_pos.y)
				score += (before_d - after_d) * 5.5
			if score > best_score:
				best_score = score
				best_dir = d
		_wander_dir = best_dir
		_wander_timer = 0.45

	if _wander_dir != Vector2i.ZERO:
		p.set_virtual_held(_wander_dir)
		if board.has_block_at(ref + _wander_dir):
			p.trigger_virtual_shove(_wander_dir)
	else:
		p.set_virtual_held(Vector2i.ZERO)
