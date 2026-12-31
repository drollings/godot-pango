class_name GridNavigation
extends RefCounted

## BFS distance fields, version-keyed caches, and reachable-floor queries for
## the match state. This is the sole owner of the BFS cache/version state.

var state: MatchState = null
var dirty: bool = true:
	set(value):
		dirty = value
		if value:
			version += 1
var version: int = 0
var player_cell: Vector2i = Vector2i(-99, -99)
var hatch_player_cell: Vector2i = Vector2i(-99, -99)
var hatch_version: int = -1
var recompute_count: int = 0
var _cache: Dictionary = {}
var _hatch_cache: Dictionary = {}

func configure(p_state: MatchState) -> void:
	state = p_state

func reset() -> void:
	_cache.clear()
	_hatch_cache.clear()
	player_cell = Vector2i(-99, -99)
	hatch_player_cell = Vector2i(-99, -99)
	hatch_version = -1
	dirty = true

func _compute_bfs_from(start: Vector2i, pass_hatch: bool = false) -> Dictionary:
	var dist: Dictionary = {}
	if state == null or not state.is_in_bounds(start):
		return dist
	var queue: Array[Vector2i] = [start]
	dist[start] = 0
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var dcur := int(dist[cur])
		for d in GameTuning.DIRS:
			var np := cur + d
			if dist.has(np):
				continue
			if not state.is_in_bounds(np) or state.is_wall(np):
				continue
			if state.has_block_at(np) and not (pass_hatch and state.hatch_cells.has(np)):
				continue
			dist[np] = dcur + 1
			queue.append(np)
	return dist

func player_bfs_distances() -> Dictionary:
	if state == null or state.player == null:
		return {}
	var ref := state.player.get_reference_cell()
	if dirty or ref != player_cell:
		recompute_count += 1
		_cache = _compute_bfs_from(ref, false)
		player_cell = ref
		dirty = false
	return _cache

func hatch_passable_bfs_distances() -> Dictionary:
	if state == null or state.player == null:
		return {}
	var ref := state.player.get_reference_cell()
	if ref != hatch_player_cell or version != hatch_version:
		recompute_count += 1
		_hatch_cache = _compute_bfs_from(ref, true)
		hatch_player_cell = ref
		hatch_version = version
	return _hatch_cache

func reachable_floor_cells() -> Array[Vector2i]:
	var bfs := player_bfs_distances()
	var out: Array[Vector2i] = []
	for k in bfs.keys():
		out.append(k as Vector2i)
	out.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	return out
