class_name GridSpawning
extends RefCounted

## Spawn-cell selection for GridBoard: hatch/E-spawn picking, validity
## predicates, shuffled candidates, and nearest-free-cell ring scans.
## RNG draws go through board.rng in the original order.

var board = null  ## Owning GridBoard (untyped to avoid a cyclic class reference).

func _bee_occupies(c: Vector2i) -> bool:
	for e in board.enemies:
		if is_instance_valid(e) and not e.dead and Vector2(e.pos).distance_to(Vector2(c)) < 0.7:
			return true
	return false

func nearest_free_block_cell(origin: Vector2i) -> Vector2i:
	return Utils.ring_scan(origin, maxi(board.width, board.height), Vector2i(-1, -1), func(c: Vector2i) -> bool:
		if not board.is_in_bounds(c) or board.is_wall(c) or board.has_block_at(c):
			return false
		if board.is_sliding_at(c) or board.is_pushed_block_near(c):
			return false
		if board.player != null and Vector2(board.player.pos).distance_to(Vector2(c)) < 0.9:
			return false
		return not _bee_occupies(c))

func pick_spawn_cell() -> Dictionary:
	board._compact_enemies()
	var spawning_cells: Dictionary = {}
	for e in board.enemies:
		if e.state == Enemy.State.SPAWNING:
			spawning_cells[e.cell] = true

	# Stage A: designated hatch cells with living BLOCK or empty hatch pad.
	var h_candidates := shuffled_vec2i(board.hatch_cells)
	for hc in h_candidates:
		if not is_valid_hatch_target(hc, spawning_cells):
			continue
		if board.has_block_at(hc):
			var blk: Block = board.blocks[hc]
			if blk.kind == Block.Kind.BLOCK and not blk.hatch_locked:
				return {"cell": hc, "block": blk}
		elif board.can_enemy_enter(hc):
			return {"cell": hc, "block": null}

	# Stage B: preferred E spawn cells on open floor.
	var e_candidates := shuffled_vec2i(board.enemy_spawn_cells)
	for ec in e_candidates:
		if is_valid_open_spawn(ec, spawning_cells):
			return {"cell": ec, "block": null}

	# Stage C: any walkable cell in board.player's reachable component.
	var reachable: Array[Vector2i] = board._reachable_floor_cells()
	var avail: Array[Vector2i] = []
	for rc in reachable:
		if is_valid_open_spawn(rc, spawning_cells):
			avail.append(rc)
	if not avail.is_empty():
		avail.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
		return {"cell": avail[board.rng.randi_range(0, avail.size() - 1)], "block": null}

	# Ultimate fallback: any non-wall interior floor cell (digging/relocate guarantees escape).
	for y in range(1, board.height - 1):
		for x in range(1, board.width - 1):
			var c := Vector2i(x, y)
			if not board.is_wall(c) and not board.has_block_at(c) and c != board.player_spawn and not spawning_cells.has(c):
				return {"cell": c, "block": null}
	return {"cell": board.player_spawn, "block": null}

func is_valid_hatch_target(hc: Vector2i, spawning_cells: Dictionary) -> bool:
	if not board.is_in_bounds(hc) or board.is_wall(hc) or spawning_cells.has(hc):
		return false
	if board.player != null and (board.player.get_reference_cell() == hc or Vector2(board.player.pos).distance_to(Vector2(hc)) < 1.3):
		return false
	if near_sliding_block(hc):
		return false
	# Ensure hatched enemy will not be permanently sealed by permanent WALLs alone.
	var open_adj := 0
	for d in GameConfig.DIRS:
		if not board.is_wall(hc + d):
			open_adj += 1
	return open_adj > 0

func is_valid_open_spawn(c: Vector2i, spawning_cells: Dictionary) -> bool:
	if not board.can_enemy_enter(c) or spawning_cells.has(c):
		return false
	if board.player != null and (board.player.get_reference_cell() == c or Vector2(board.player.pos).distance_to(Vector2(c)) < 1.3):
		return false
	if near_sliding_block(c):
		return false
	return true

func near_sliding_block(c: Vector2i) -> bool:
	for b in board.sliding_blocks:
		if is_instance_valid(b) and not b.destroyed and Vector2(b.pos).distance_to(Vector2(c)) < 1.1:
			return true
	return false

func shuffled_vec2i(src: Array[Vector2i]) -> Array[Vector2i]:
	var arr := src.duplicate()
	Utils.shuffle(board.rng, arr)
	return arr

func find_reachable_floor_cell(prefer_edge: bool = true) -> Vector2i:
	var cells: Array[Vector2i] = board._reachable_floor_cells()
	var best := Vector2i(-1, -1)
	var best_score := -INF
	for c in cells:
		if not board.can_enemy_enter(c):
			continue
		if board.player != null and Vector2(board.player.pos).distance_to(Vector2(c)) < 2.0:
			continue
		var score := 0.0
		if prefer_edge:
			score = -float(min_dist_to_spawn_markers(c)) + float(abs(c.x - board.width / 2)) * 0.5
		else:
			score = float(-abs(c.x - board.width / 2) - abs(c.y - board.height / 2))
		score += board.rng.randf_range(0.0, 2.0)
		if score > best_score:
			best_score = score
			best = c
	return best

func min_dist_to_spawn_markers(c: Vector2i) -> int:
	var best := 99
	for hc in board.hatch_cells:
		best = mini(best, absi(c.x - hc.x) + absi(c.y - hc.y))
	for ec in board.enemy_spawn_cells:
		best = mini(best, absi(c.x - ec.x) + absi(c.y - ec.y))
	return best

func nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	return Utils.ring_scan(origin, maxi(board.width, board.height), board.player_spawn, func(c: Vector2i) -> bool:
		return board.is_walkable_for_player(c))

func nearest_free_enemy_cell(origin: Vector2i, used_cells: Dictionary, avoid: Vector2i) -> Vector2i:
	return Utils.ring_scan(origin, maxi(board.width, board.height), origin, func(c: Vector2i) -> bool:
		return board.can_enemy_enter(c) and not used_cells.has(c) and c != avoid and Vector2(c).distance_to(Vector2(avoid)) >= 1.5)
