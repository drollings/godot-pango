class_name GridSpawning
extends RefCounted

## Spawn-cell selection over typed MatchState: hatch/E-spawn picking, validity
## predicates, shuffled candidates, and nearest-free-cell ring scans.
## RNG draws go through state.rng in the original order.

var state: MatchState = null
var navigation: GridNavigation = null


func configure(p_state: MatchState, p_navigation: GridNavigation) -> void:
	state = p_state
	navigation = p_navigation


func _bee_occupies(c: Vector2i) -> bool:
	for e in state.enemies:
		if is_instance_valid(e) and not e.dead and Vector2(e.pos).distance_to(Vector2(c)) < 0.7:
			return true
	return false


func nearest_free_block_cell(origin: Vector2i) -> Vector2i:
	return Utils.ring_scan(
		origin,
		maxi(state.width, state.height),
		Vector2i(-1, -1),
		func(c: Vector2i) -> bool:
			if not state.is_in_bounds(c) or state.is_wall(c) or state.has_block_at(c):
				return false
			if state.is_sliding_at(c) or state.is_pushed_block_near(c):
				return false
			if state.player != null and Vector2(state.player.pos).distance_to(Vector2(c)) < 0.9:
				return false
			return not _bee_occupies(c)
	)


func pick_spawn_cell() -> Dictionary:
	state.compact_enemies()
	var spawning_cells: Dictionary = {}
	for e in state.enemies:
		if e.state == Enemy.State.SPAWNING:
			spawning_cells[e.cell] = true

	var h_candidates := shuffled_vec2i(state.hatch_cells)
	for hc in h_candidates:
		if not is_valid_hatch_target(hc, spawning_cells):
			continue
		if state.has_block_at(hc):
			var blk: Block = state.blocks[hc]
			if blk.spec != null and blk.spec.hatch_capable and not blk.hatch_locked:
				return {"cell": hc, "block": blk}
		elif state.can_enemy_enter(hc):
			return {"cell": hc, "block": null}

	var e_candidates := shuffled_vec2i(state.enemy_spawn_cells)
	for ec in e_candidates:
		if is_valid_open_spawn(ec, spawning_cells):
			return {"cell": ec, "block": null}

	var reachable: Array[Vector2i] = navigation.reachable_floor_cells()
	var avail: Array[Vector2i] = []
	for rc in reachable:
		if is_valid_open_spawn(rc, spawning_cells):
			avail.append(rc)
	if not avail.is_empty():
		avail.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
		return {"cell": avail[state.rng.randi_range(0, avail.size() - 1)], "block": null}

	for y in range(1, state.height - 1):
		for x in range(1, state.width - 1):
			var c := Vector2i(x, y)
			if not state.is_wall(c) and not state.has_block_at(c) and c != state.player_spawn and not spawning_cells.has(c):
				return {"cell": c, "block": null}
	return {"cell": state.player_spawn, "block": null}


func is_valid_hatch_target(hc: Vector2i, spawning_cells: Dictionary) -> bool:
	if not state.is_in_bounds(hc) or state.is_wall(hc) or spawning_cells.has(hc):
		return false
	if state.player != null and (state.player.get_reference_cell() == hc or Vector2(state.player.pos).distance_to(Vector2(hc)) < 1.3):
		return false
	if near_sliding_block(hc):
		return false
	var open_adj := 0
	for d in GameTuning.DIRS:
		if not state.is_wall(hc + d):
			open_adj += 1
	return open_adj > 0


func is_valid_open_spawn(c: Vector2i, spawning_cells: Dictionary) -> bool:
	if not state.can_enemy_enter(c) or spawning_cells.has(c):
		return false
	if state.player != null and (state.player.get_reference_cell() == c or Vector2(state.player.pos).distance_to(Vector2(c)) < 1.3):
		return false
	if near_sliding_block(c):
		return false
	return true


func near_sliding_block(c: Vector2i) -> bool:
	for b in state.sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and Vector2(b.pos).distance_to(Vector2(c)) < 1.1:
			return true
	return false


func shuffled_vec2i(src: Array[Vector2i]) -> Array[Vector2i]:
	var arr := src.duplicate()
	Utils.shuffle(state.rng, arr)
	return arr


func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	var cells: Array[Vector2i] = navigation.reachable_floor_cells()
	var best := Vector2i(-1, -1)
	var best_score := -INF
	for c in cells:
		if not state.can_enemy_enter(c):
			continue
		if state.player != null and Vector2(state.player.pos).distance_to(Vector2(c)) < 2.0:
			continue
		var score := 0.0
		if prefer_edge:
			@warning_ignore("integer_division")
			score = -float(min_dist_to_spawn_markers(c)) + float(abs(c.x - state.width / 2)) * 0.5
		else:
			@warning_ignore("integer_division")
			score = float(-abs(c.x - state.width / 2) - abs(c.y - state.height / 2))
		score += state.rng.randf_range(0.0, 2.0)
		if score > best_score:
			best_score = score
			best = c
	return best


func min_dist_to_spawn_markers(c: Vector2i) -> int:
	var best := 99
	for hc in state.hatch_cells:
		best = mini(best, absi(c.x - hc.x) + absi(c.y - hc.y))
	for ec in state.enemy_spawn_cells:
		best = mini(best, absi(c.x - ec.x) + absi(c.y - ec.y))
	return best


func nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	return Utils.ring_scan(origin, maxi(state.width, state.height), state.player_spawn, func(c: Vector2i) -> bool: return state.is_walkable_for_player(c))


func nearest_free_enemy_cell(origin: Vector2i, used_cells: Dictionary, avoid: Vector2i) -> Vector2i:
	return Utils.ring_scan(origin, maxi(state.width, state.height), origin, func(c: Vector2i) -> bool: return state.can_enemy_enter(c) and not used_cells.has(c) and c != avoid and Vector2(c).distance_to(Vector2(avoid)) >= 1.5)
