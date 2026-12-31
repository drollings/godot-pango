extends RefCounted

## Independent slow test oracle: re-derives expectations from public board
## state without calling navigation caches or MatchState mutation helpers.
## Preload this script; it intentionally has no global class name.


static func sha256_hex_of_file(path: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


static func snapshot_signature(board: GridBoard) -> String:
	var parts: PackedStringArray = []
	var p := board.player
	parts.append("P:%d,%d|%.4f,%.4f|%d" % [p.cell.x, p.cell.y, p.pos.x, p.pos.y, int(p.dying)])
	var es: Array = board.enemies.duplicate()
	es.sort_custom(func(a, b): return a.spawn_index < b.spawn_index)
	for e in es:
		if is_instance_valid(e) and not e.dead:
			parts.append("E%d:%d,%d@%.3f,%.3f:s%d" % [e.spawn_index, e.cell.x, e.cell.y, e.pos.x, e.pos.y, e.state])
	var bcells: Array[Vector2i] = []
	for k in board.blocks.keys():
		bcells.append(k as Vector2i)
	bcells.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	for bc in bcells:
		var b: Block = board.blocks[bc]
		parts.append("B:%d,%d:k%d,dmg%s" % [bc.x, bc.y, b.kind, str(snappedf(b.damage, 0.0001))])
	var sl: Array[String] = []
	for b in board.sliding_blocks:
		if is_instance_valid(b) and not b.destroyed:
			sl.append("S:%.3f,%.3f" % [b.pos.x, b.pos.y])
	parts.append("SL:" + ",".join(sl))
	parts.append("meta:%d,%d,%d,%.3f" % [board.enemies_remaining(), board.round_enemies_crushed, int(board.player.invuln_timer * 1000.0), board.round_time])
	return "|".join(parts)


static func oracle_block_kind_count(board: GridBoard, kind: int) -> int:
	var n: int = 0
	for c in board.blocks:
		var blk: Block = board.blocks[c]
		if is_instance_valid(blk) and not blk.destroyed and blk.kind == kind:
			n += 1
	for blk in board.sliding_blocks:
		if is_instance_valid(blk) and not blk.destroyed and blk.kind == kind:
			n += 1
	for blk in board.pushed_blocks:
		if is_instance_valid(blk) and not blk.destroyed and blk.kind == kind:
			n += 1
	return n


static func reference_bfs_on_masks(width: int, height: int, wall_mask: PackedByteArray, block_mask: PackedByteArray, passable_extra: PackedByteArray, start: Vector2i) -> Dictionary:
	var distances: Dictionary = {}
	if start.x < 0 or start.y < 0 or start.x >= width or start.y >= height:
		return distances
	if wall_mask.size() != width * height or block_mask.size() != width * height:
		return distances
	var queue: Array[Vector2i] = [start]
	distances[start] = 0
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var dist: int = int(distances[cur])
		for d in GameTuning.DIRS:
			var np: Vector2i = cur + d
			if distances.has(np) or np.x < 0 or np.y < 0 or np.x >= width or np.y >= height:
				continue
			var idx: int = np.y * width + np.x
			if wall_mask[idx] == 1:
				continue
			if block_mask[idx] == 1 and not (passable_extra.size() == width * height and passable_extra[idx] == 1):
				continue
			distances[np] = dist + 1
			queue.append(np)
	return distances


static func reference_bfs_distances(state: MatchState, start: Vector2i, pass_hatch: bool) -> Dictionary:
	if state == null:
		return {}
	var wall_mask := PackedByteArray()
	wall_mask.resize(state.width * state.height)
	var block_mask := PackedByteArray()
	block_mask.resize(state.width * state.height)
	var passable_extra := PackedByteArray()
	passable_extra.resize(state.width * state.height)
	for y in range(state.height):
		for x in range(state.width):
			var idx: int = y * state.width + x
			wall_mask[idx] = state.walls[idx]
			if state.has_block_at(Vector2i(x, y)):
				block_mask[idx] = 1
			if pass_hatch and state.hatch_cells.has(Vector2i(x, y)):
				passable_extra[idx] = 1
	return reference_bfs_on_masks(state.width, state.height, wall_mask, block_mask, passable_extra, start)


static func invariant_violations(board: GridBoard) -> Array[String]:
	var violations: Array[String] = []
	if board == null:
		violations.append("board is null")
		return violations
	var state: MatchState = board.state
	if state == null:
		violations.append("board state is null")
		return violations
	if state.walls.size() != state.width * state.height:
		violations.append("walls size %d != width*height %d" % [state.walls.size(), state.width * state.height])
	else:
		for x in range(state.width):
			if state.walls[x] != 1 or state.walls[(state.height - 1) * state.width + x] != 1:
				violations.append("top/bottom outer ring is not solid wall")
				break
		for y in range(state.height):
			if state.walls[y * state.width] != 1 or state.walls[y * state.width + state.width - 1] != 1:
				violations.append("left/right outer ring is not solid wall")
				break
	var seen_ids: Dictionary = {}
	var containers: Array = [
		["blocks", state.blocks.keys(), Block.BlockState.STATIONARY],
		["sliding_blocks", state.sliding_blocks, Block.BlockState.SLIDING],
		["pushed_blocks", state.pushed_blocks, Block.BlockState.PUSHING],
	]
	for entry in containers:
		var label: String = str(entry[0])
		var items: Array = entry[1]
		var expected_state: int = int(entry[2])
		for item in items:
			var blk: Block = null
			if label == "blocks":
				blk = state.blocks[item] as Block
				if blk != null and blk.cell != (item as Vector2i):
					violations.append("blocks[%s] cell mismatch %s" % [str(item), str(blk.cell)])
			else:
				blk = item as Block
			if blk == null or not is_instance_valid(blk):
				violations.append("%s contains null/invalid block at %s" % [label, str(item)])
				continue
			if blk.destroyed:
				violations.append("%s contains destroyed block at %s" % [label, str(blk.cell)])
			if int(blk.state) != expected_state:
				violations.append("%s block at %s has state %d, expected %d" % [label, str(blk.cell), int(blk.state), expected_state])
			var id: int = blk.get_instance_id()
			if seen_ids.has(id):
				violations.append("block instance %d appears in both %s and %s" % [id, str(seen_ids[id]), label])
			else:
				seen_ids[id] = label
	var oracle_blocks: int = 0
	var oracle_diamonds: int = 0
	for container_blocks in [state.blocks.values(), state.sliding_blocks, state.pushed_blocks]:
		for blk2 in container_blocks:
			if blk2 == null or not is_instance_valid(blk2) or blk2.destroyed:
				continue
			if blk2.spec != null:
				if blk2.spec.count_class == BlockSpec.CountClass.STANDARD:
					oracle_blocks += 1
				elif blk2.spec.count_class == BlockSpec.CountClass.DIAMOND:
					oracle_diamonds += 1
			elif int(blk2.kind) == Block.Kind.BLOCK:
				oracle_blocks += 1
			elif int(blk2.kind) == Block.Kind.DIAMOND:
				oracle_diamonds += 1
	if state.block_count != oracle_blocks:
		violations.append("block_count %d != oracle %d" % [state.block_count, oracle_blocks])
	if state.diamond_count != oracle_diamonds:
		violations.append("diamond_count %d != oracle %d" % [state.diamond_count, oracle_diamonds])
	if state.pending_spawn_budget < 0:
		violations.append("pending_spawn_budget is negative: %d" % state.pending_spawn_budget)
	var remaining: int = state.enemies_remaining()
	if remaining < 0 or remaining > state.quota_total or state.quota_total > GameTuning.MAX_QUOTA_BEES:
		violations.append("quota invariant broken: remaining=%d quota=%d max=%d" % [remaining, state.quota_total, GameTuning.MAX_QUOTA_BEES])
	if state.local_lives < 0:
		violations.append("local_lives is negative: %d" % state.local_lives)
	for key in state.stunned_enemies.keys():
		var e: Enemy = key as Enemy
		if e == null or not is_instance_valid(e) or e.dead:
			violations.append("stunned_enemies contains dead/invalid enemy")
		elif int(e.state) != int(Enemy.State.STUNNED):
			violations.append("stunned_enemies contains enemy in state %d" % int(e.state))
	return violations
