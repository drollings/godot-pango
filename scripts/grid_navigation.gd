class_name GridNavigation
extends RefCounted

## Flat BFS distance fields, version-keyed caches, and reachable-floor
## queries for the match state. Sole owner of BFS cache/version state.
## The dirty setter bumps version on every true write (calibrated behavior:
## repeated true writes while dirty still bump, preserving deterministic
## characterization and cache recompute counts).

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
var _player_field: DistanceField = null
var _hatch_field: DistanceField = null
var _reachable_field: DistanceField = null
var _reachable_cache: Array[Vector2i] = []


func configure(p_state: MatchState) -> void:
	state = p_state


func reset() -> void:
	_player_field = null
	_hatch_field = null
	_reachable_field = null
	_reachable_cache.clear()
	player_cell = Vector2i(-99, -99)
	hatch_player_cell = Vector2i(-99, -99)
	hatch_version = -1
	dirty = true


func _compute_flat_field(start: Vector2i, pass_hatch: bool, nav_version: int) -> DistanceField:
	var field := DistanceField.new()
	var w: int = state.width
	var h: int = state.height
	field.width = w
	field.version = nav_version
	field.reference_cell = start
	field.pass_hatch = pass_hatch
	var total: int = w * h
	var dist := PackedInt32Array()
	dist.resize(total)
	dist.fill(-1)
	field.dist = dist
	if w <= 0 or h <= 0 or not state.is_in_bounds(start):
		return field
	var wall_mask: PackedByteArray = state.walls.duplicate()
	var block_mask := PackedByteArray()
	block_mask.resize(total)
	for c in state.blocks.keys():
		var blk: Block = state.blocks[c] as Block
		if blk != null and is_instance_valid(blk) and not blk.destroyed:
			var cell: Vector2i = c as Vector2i
			if cell.x >= 0 and cell.y >= 0 and cell.x < w and cell.y < h:
				block_mask[cell.y * w + cell.x] = 1
	var hatch_mask := PackedByteArray()
	hatch_mask.resize(total)
	for hc in state.hatch_cells:
		if hc.x >= 0 and hc.y >= 0 and hc.x < w and hc.y < h:
			hatch_mask[hc.y * w + hc.x] = 1
	var queue := PackedInt32Array()
	queue.resize(total)
	var qcount: int = 0
	var start_idx: int = start.y * w + start.x
	dist[start_idx] = 0
	queue[qcount] = start_idx
	qcount += 1
	var head: int = 0
	while head < qcount:
		var cur_idx: int = queue[head]
		head += 1
		var cur_x: int = cur_idx % w
		@warning_ignore("integer_division")
		var cur_y: int = cur_idx / w
		var dcur: int = dist[cur_idx]
		for d in GameTuning.DIRS:
			var nx: int = cur_x + d.x
			var ny: int = cur_y + d.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var nidx: int = ny * w + nx
			if dist[nidx] != -1:
				continue
			if wall_mask[nidx] != 0:
				continue
			if block_mask[nidx] != 0 and not (pass_hatch and hatch_mask[nidx] != 0):
				continue
			dist[nidx] = dcur + 1
			queue[qcount] = nidx
			qcount += 1
	var discovery := PackedInt32Array()
	discovery.resize(qcount)
	for i in range(qcount):
		discovery[i] = queue[i]
	field.discovery_order = discovery
	return field


func _ensure_distance_field(pass_hatch: bool) -> DistanceField:
	if pass_hatch:
		return _ensure_hatch_field()
	if state == null or state.player == null:
		return null
	var ref: Vector2i = state.player.get_reference_cell()
	if dirty or ref != player_cell or _player_field == null:
		recompute_count += 1
		_player_field = _compute_flat_field(ref, false, version)
		player_cell = ref
		dirty = false
	return _player_field


func _ensure_hatch_field() -> DistanceField:
	if state == null or state.player == null:
		return null
	var ref: Vector2i = state.player.get_reference_cell()
	if ref != hatch_player_cell or version != hatch_version or _hatch_field == null:
		recompute_count += 1
		_hatch_field = _compute_flat_field(ref, true, version)
		hatch_player_cell = ref
		hatch_version = version
	return _hatch_field


func player_bfs_distances() -> Dictionary:
	var field: DistanceField = _ensure_distance_field(false)
	return field.to_dictionary() if field != null else {}


func hatch_passable_bfs_distances() -> Dictionary:
	var field: DistanceField = _ensure_distance_field(true)
	return field.to_dictionary() if field != null else {}


func distance_at(cell: Vector2i, pass_hatch: bool = false) -> int:
	var field: DistanceField = _ensure_distance_field(pass_hatch)
	return field.distance_at(cell) if field != null else -1


func reachable_floor_cells() -> Array[Vector2i]:
	var field: DistanceField = _ensure_distance_field(false)
	if field == null:
		return []
	if _reachable_field == field:
		return _reachable_cache.duplicate()
	var out: Array[Vector2i] = []
	for y in range(state.height):
		for x in range(state.width):
			var c := Vector2i(x, y)
			if field.distance_at(c) >= 0:
				out.append(c)
	_reachable_field = field
	_reachable_cache = out
	return out.duplicate()
