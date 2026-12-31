class_name GridRules
extends RefCounted

## Pure grid predicates: wall-section classification, wall-shake wave math,
## and diamond-run queries. State lives on GridBoard; this helper only
## classifies cells and computes offsets/runs from it.

var board = null  ## Owning GridBoard (untyped to avoid a cyclic class reference).

func is_diamond_cell(c: Vector2i) -> bool:
	return board.has_block_at(c) and int((board.blocks[c] as Block).kind) == Block.Kind.DIAMOND

func get_longest_diamond_run() -> int:
	var best := 0
	var visited_h: Dictionary = {}
	var visited_v: Dictionary = {}
	for k in board.blocks.keys():
		var c: Vector2i = k
		if not is_diamond_cell(c):
			continue
		if not visited_h.has(c) and not is_diamond_cell(c - Vector2i.RIGHT):
			var run := 0
			var p := c
			while is_diamond_cell(p):
				visited_h[p] = true
				run += 1
				p += Vector2i.RIGHT
			best = maxi(best, run)
		if not visited_v.has(c) and not is_diamond_cell(c - Vector2i.DOWN):
			var run_v := 0
			var pv := c
			while is_diamond_cell(pv):
				visited_v[pv] = true
				run_v += 1
				pv += Vector2i.DOWN
			best = maxi(best, run_v)
	return best

func wall_side_of(cell: Vector2i) -> int:
	if cell.y == 0:
		return board.WALL_SIDE_TOP
	if cell.y == board.height - 1:
		return board.WALL_SIDE_BOTTOM
	if cell.x == 0:
		return board.WALL_SIDE_LEFT
	if cell.x == board.width - 1:
		return board.WALL_SIDE_RIGHT
	return -1

func cell_on_wall_side(cell: Vector2i, side: int) -> bool:
	match side:
		board.WALL_SIDE_TOP:
			return cell.y == 0
		board.WALL_SIDE_BOTTOM:
			return cell.y == board.height - 1
		board.WALL_SIDE_LEFT:
			return cell.x == 0
		board.WALL_SIDE_RIGHT:
			return cell.x == board.width - 1
	return false

func is_in_same_wall_run(cell: Vector2i) -> bool:
	if cell == board._wall_shake_origin:
		return true
	if cell.y == board._wall_shake_origin.y:
		var step_x := signi(cell.x - board._wall_shake_origin.x)
		var c: Vector2i = board._wall_shake_origin
		while c.x != cell.x:
			c.x += step_x
			if not board.is_in_bounds(c) or board._walls[c.y * board.width + c.x] != 1:
				return false
		return true
	if cell.x == board._wall_shake_origin.x:
		var step_y := signi(cell.y - board._wall_shake_origin.y)
		var c2: Vector2i = board._wall_shake_origin
		while c2.y != cell.y:
			c2.y += step_y
			if not board.is_in_bounds(c2) or board._walls[c2.y * board.width + c2.x] != 1:
				return false
		return true
	return false

func wall_shake_offset(cell: Vector2i) -> Vector2:
	if board._wall_shake_time_left <= 0.0:
		return Vector2.ZERO
	var env := clampf(board._wall_shake_time_left / GameConfig.WALL_SHAKE_DURATION, 0.0, 1.0)
	if board._wall_shake_side >= 0:
		if not cell_on_wall_side(cell, board._wall_shake_side):
			return Vector2.ZERO
		var along := absi(cell.x - board._wall_shake_origin.x) if (board._wall_shake_side == board.WALL_SIDE_TOP or board._wall_shake_side == board.WALL_SIDE_BOTTOM) else absi(cell.y - board._wall_shake_origin.y)
		var normal := Vector2(0, -1)
		match board._wall_shake_side:
			board.WALL_SIDE_BOTTOM:
				normal = Vector2(0, 1)
			board.WALL_SIDE_LEFT:
				normal = Vector2(-1, 0)
			board.WALL_SIDE_RIGHT:
				normal = Vector2(1, 0)
		return normal * sin(board._wall_shake_elapsed * 30.0 - float(along) * 2.6) * 6.0 * env
	# Interior wall impact: shake only the contiguous wall run through the origin.
	if not is_in_same_wall_run(cell):
		return Vector2.ZERO
	var delta := Vector2(cell - board._wall_shake_origin)
	var dist := delta.length()
	var dirv := delta / dist if dist > 0.01 else Vector2(1, 0)
	return dirv * sin(board._wall_shake_elapsed * 30.0 - dist * 2.6) * 6.0 * env

