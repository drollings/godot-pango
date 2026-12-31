class_name GridNavigation
extends RefCounted

## BFS distance fields and reachable-floor queries for GridBoard.
## Pure computation over board state; GridBoard owns the version-keyed caches
## and the cached getters, this helper computes fresh fields on demand.

var board = null  ## Owning GridBoard (untyped to avoid a cyclic class reference).

func _compute_bfs_from(start: Vector2i, pass_hatch: bool = false) -> Dictionary:
	var dist: Dictionary = {}
	if not board.is_in_bounds(start):
		return dist
	var queue: Array[Vector2i] = [start]
	dist[start] = 0
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var dcur := int(dist[cur])
		for d in GameConfig.DIRS:
			var np := cur + d
			if dist.has(np):
				continue
			if not board.is_in_bounds(np) or board.is_wall(np):
				continue
			if board.has_block_at(np) and not (pass_hatch and board.hatch_cells.has(np)):
				continue
			dist[np] = dcur + 1
			queue.append(np)
	return dist

func _reachable_floor_cells() -> Array[Vector2i]:
	var bfs: Dictionary = board.get_player_bfs_distances()
	var out: Array[Vector2i] = []
	for k in bfs.keys():
		out.append(k as Vector2i)
	out.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	return out

