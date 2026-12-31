extends RefCounted

## Candidate flat-array BFS over MatchState masks. Verified against the
## simulation oracle in calibration; production GridNavigation adopts the
## same algorithm in the following milestone (single implementation then).


static func compute(state: MatchState, start: Vector2i, pass_hatch: bool, nav_version: int) -> DistanceField:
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
