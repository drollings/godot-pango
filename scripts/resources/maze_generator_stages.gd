class_name MazeGeneratorStages
extends RefCounted

## Maze generation stages over MazeBuildContext. RNG draw order and carving
## side effects are preserved verbatim from the original monolithic
## generator; the diamond candidate sort gains a deterministic row-major
## tie-break (its preceding shuffle is retained for RNG stream continuity).


static func init_grid(ctx: MazeBuildContext) -> void:
	ctx.g = []
	for y in range(ctx.height):
		var row: Array[String] = []
		for x in range(ctx.width):
			var ch: String = "#" if (x == 0 or y == 0 or x == ctx.width - 1 or y == ctx.height - 1) else "X"
			row.append(ch)
		ctx.g.append(row)


static func lattice_nodes(ctx: MazeBuildContext) -> Array[Vector2i]:
	var nodes: Array[Vector2i] = []
	for ny in range(1, ctx.ih1() + 1, 2):
		for nx in range(1, ctx.iw1() + 1, 2):
			nodes.append(Vector2i(nx, ny))
	return nodes


static func carve_spanning_tree(ctx: MazeBuildContext) -> void:
	var nodes: Array[Vector2i] = lattice_nodes(ctx)
	for n in nodes:
		ctx.g[n.y][n.x] = "."
	var visited: Dictionary = {}
	var stack: Array[Dictionary] = []
	var start_node: Vector2i = nodes[ctx.rng.randi_range(0, nodes.size() - 1)]
	visited[start_node] = true
	stack.append({"cell": start_node, "last_dir": Vector2i.ZERO})
	var style_mod: int = ctx.options.style % 3
	var straight_bias: float = 0.76 if style_mod == 0 else (0.56 if style_mod == 1 else 0.34)
	while not stack.is_empty():
		var top: Dictionary = stack[stack.size() - 1]
		var cur: Vector2i = top["cell"]
		var candidates: Array[Dictionary] = []
		var straight_cands: Array[Dictionary] = []
		var last_dir: Vector2i = top["last_dir"]
		for d in GameTuning.DIRS:
			var np: Vector2i = cur + d * 2
			if np.x < ctx.iw0() or np.x > ctx.iw1() or np.y < ctx.ih0() or np.y > ctx.ih1() or visited.has(np):
				continue
			var entry: Dictionary = {"next": np, "dir": d, "wall": cur + d}
			candidates.append(entry)
			if d == last_dir:
				straight_cands.append(entry)
		if candidates.is_empty():
			stack.pop_back()
			continue
		var chosen: Dictionary
		if not straight_cands.is_empty() and ctx.rng.randf() < straight_bias:
			chosen = straight_cands[ctx.rng.randi_range(0, straight_cands.size() - 1)]
		else:
			chosen = candidates[ctx.rng.randi_range(0, candidates.size() - 1)]
		var wpos: Vector2i = chosen["wall"]
		var npos: Vector2i = chosen["next"]
		ctx.g[wpos.y][wpos.x] = "."
		visited[npos] = true
		stack.append({"cell": npos, "last_dir": chosen["dir"]})


static func carve_loops_and_boulevards(ctx: MazeBuildContext) -> void:
	var uncarved_passages: Array[Vector2i] = []
	for y in range(ctx.ih0(), ctx.ih1() + 1):
		for x in range(ctx.iw0(), ctx.iw1() + 1):
			if ctx.g[y][x] == "X" and ((x % 2 == 0 and y % 2 == 1) or (x % 2 == 1 and y % 2 == 0)):
				uncarved_passages.append(Vector2i(x, y))
	Utils.shuffle(ctx.rng, uncarved_passages)
	var extra_loops: int = 12 if ctx.options.style % 3 != 2 else 18
	extra_loops = mini(extra_loops, uncarved_passages.size())
	for i in range(extra_loops):
		var wp: Vector2i = uncarved_passages[i]
		ctx.g[wp.y][wp.x] = "."
	for x in range(ctx.iw0(), ctx.iw1() + 1):
		if x % 2 == 0:
			ctx.g[ctx.by][x] = "."
	for y in range(ctx.ih0(), ctx.ih1() + 1):
		if y % 2 == 0:
			ctx.g[y][ctx.bx] = "."


static func hatch_candidates(ctx: MazeBuildContext) -> Array[Vector2i]:
	var raw: Array[Vector2i] = [
		Vector2i(ctx.iw0(), ctx.ih0()),
		Vector2i(ctx.iw1(), ctx.ih0()),
		Vector2i(ctx.iw0(), ctx.ih1()),
		Vector2i(ctx.iw1(), ctx.ih1()),
		Vector2i(ctx.iw0(), ctx.by),
		Vector2i(ctx.iw1(), ctx.by),
		Vector2i(ctx.bx, ctx.ih0()),
		Vector2i(ctx.iw0() + 4, ctx.ih0()),
		Vector2i(ctx.iw1() - 4, ctx.ih1()),
	]
	var out: Array[Vector2i] = []
	for c in raw:
		if c.x >= ctx.iw0() and c.x <= ctx.iw1() and c.y >= ctx.ih0() and c.y <= ctx.ih1() and not out.has(c):
			out.append(c)
	return out


static func place_hatches(ctx: MazeBuildContext) -> void:
	ctx.g[ctx.p_cell.y][ctx.p_cell.x] = "."
	var hatch_count: int = ctx.options.hatch_count
	var chosen: Array[Vector2i] = []
	for hc in hatch_candidates(ctx):
		if chosen.size() >= hatch_count:
			break
		if floor_neighbors(ctx.g, hc, ctx.iw0(), ctx.iw1(), ctx.ih0(), ctx.ih1()) >= 2 and not chosen.has(hc):
			ctx.g[hc.y][hc.x] = "H"
			chosen.append(hc)
	if chosen.size() < hatch_count:
		for n in lattice_nodes(ctx):
			if chosen.size() >= hatch_count:
				break
			if chosen.has(n) or n == ctx.p_cell:
				continue
			if floor_neighbors(ctx.g, n, ctx.iw0(), ctx.iw1(), ctx.ih0(), ctx.ih1()) >= 2 and Vector2(n).distance_to(Vector2(ctx.p_cell)) >= 4.0:
				ctx.g[n.y][n.x] = "H"
				chosen.append(n)
	ctx.chosen_hatch = chosen


static func place_diamonds(ctx: MazeBuildContext) -> void:
	var diamond_count: int = clampi(ctx.options.diamond_count, 0, GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL)
	var placed_d: Array[Vector2i] = []
	var node_pool: Array[Vector2i] = []
	for y in range(ctx.ih0(), ctx.ih1() + 1, 2):
		for x in range(ctx.iw0(), ctx.iw1() + 1, 2):
			var c := Vector2i(x, y)
			if ctx.g[c.y][c.x] == "." and c != ctx.p_cell:
				node_pool.append(c)
	# Shuffle retained for RNG stream continuity; final order is deterministic
	# by openness, then row-major cell index as the tie-break.
	Utils.shuffle(ctx.rng, node_pool)
	node_pool.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			var oa: int = open_floor_sides(ctx.g, a, ctx.width, ctx.height)
			var ob: int = open_floor_sides(ctx.g, b, ctx.width, ctx.height)
			if oa != ob:
				return oa > ob
			return a.y * ctx.width + a.x < b.y * ctx.width + b.x
	)
	var spacing: int = maxi(2, ctx.options.min_diamond_spacing)
	var attempt: int = 0
	while placed_d.size() < diamond_count and spacing >= 2 and attempt < 10:
		attempt += 1
		if attempt > 1:
			for prev_dc in placed_d:
				ctx.g[prev_dc.y][prev_dc.x] = "."
			placed_d.clear()
			Utils.shuffle(ctx.rng, node_pool)
		for dc in node_pool:
			if placed_d.size() >= diamond_count:
				break
			if Vector2(dc).distance_to(Vector2(ctx.p_cell)) < 2.5:
				continue
			var touches_h: bool = false
			for d in GameTuning.DIRS:
				var nb: Vector2i = dc + d
				if nb.x <= ctx.iw0() - 1 or nb.x >= ctx.iw1() + 1 or nb.y <= ctx.ih0() - 1 or nb.y >= ctx.ih1() + 1:
					continue
				if ctx.g[nb.y][nb.x] == "H" or ctx.g[nb.y][nb.x] == "D":
					touches_h = true
					break
			if touches_h:
				continue
			for d in GameTuning.DIRS:
				var nb2: Vector2i = dc + d
				if nb2.x < ctx.iw0() or nb2.x > ctx.iw1() or nb2.y < ctx.ih0() or nb2.y > ctx.ih1():
					continue
				if ctx.g[nb2.y][nb2.x] == "X":
					ctx.g[nb2.y][nb2.x] = "."
			if open_floor_sides(ctx.g, dc, ctx.width, ctx.height) != 4:
				continue
			ctx.g[dc.y][dc.x] = "D"
			var too_close: bool = false
			for pd in placed_d:
				if absi(dc.x - pd.x) + absi(dc.y - pd.y) < spacing:
					too_close = true
					break
			if too_close:
				ctx.g[dc.y][dc.x] = "."
				continue
			if would_form_triple(ctx.g, dc, ctx.width, ctx.height):
				ctx.g[dc.y][dc.x] = "."
				continue
			if not all_markers_connected(ctx.g, ctx.p_cell, ctx.iw0(), ctx.iw1(), ctx.ih0(), ctx.ih1()):
				ctx.g[dc.y][dc.x] = "."
				continue
			placed_d.append(dc)
		if placed_d.size() < diamond_count:
			spacing -= 1
	ctx.placed_d = placed_d


static func place_player_and_enemy_markers(ctx: MazeBuildContext) -> void:
	ctx.g[ctx.p_cell.y][ctx.p_cell.x] = "P"
	var reach: Dictionary = reachable_keys(ctx.g, ctx.p_cell, ctx.iw0(), ctx.iw1(), ctx.ih0(), ctx.ih1())
	var e_cands: Array[Vector2i] = []
	for y in range(ctx.ih0(), ctx.ih1() + 1):
		for x in range(ctx.iw0(), ctx.iw1() + 1):
			var c := Vector2i(x, y)
			if ctx.g[c.y][c.x] != "." or not reach.has(c) or c == ctx.p_cell:
				continue
			if absi(c.x - ctx.p_cell.x) + absi(c.y - ctx.p_cell.y) < 5:
				continue
			if floor_neighbors(ctx.g, c, ctx.iw0(), ctx.iw1(), ctx.ih0(), ctx.ih1()) < 2:
				continue
			var near_h: bool = false
			for hc in ctx.chosen_hatch:
				if absi(c.x - hc.x) + absi(c.y - hc.y) < 3:
					near_h = true
					break
			if near_h:
				continue
			e_cands.append(c)
	Utils.shuffle(ctx.rng, e_cands)
	var e_marks: Array[Vector2i] = []
	for target_spacing in [4, 3, 2]:
		for ec in e_cands:
			if e_marks.size() >= ctx.options.min_e_marks:
				break
			if ctx.g[ec.y][ec.x] != ".":
				continue
			var ok: bool = true
			for existing in e_marks:
				if absi(ec.x - existing.x) + absi(ec.y - existing.y) < target_spacing:
					ok = false
					break
			if ok:
				ctx.g[ec.y][ec.x] = "E"
				e_marks.append(ec)
		if e_marks.size() >= ctx.options.min_e_marks:
			break


static func to_packed_rows(ctx: MazeBuildContext) -> PackedStringArray:
	var out := PackedStringArray()
	for y in range(ctx.height):
		out.append("".join(ctx.g[y]))
	return out


static func open_floor_sides(g: Array, c: Vector2i, w: int, h: int) -> int:
	var n: int = 0
	for d in GameTuning.DIRS:
		var nb: Vector2i = c + d
		if nb.x < 0 or nb.y < 0 or nb.x >= w or nb.y >= h:
			continue
		if g[nb.y][nb.x] == ".":
			n += 1
	return n


static func floor_neighbors(g: Array, c: Vector2i, iw0: int, iw1: int, ih0: int, ih1: int) -> int:
	var n: int = 0
	for d in GameTuning.DIRS:
		var nc: Vector2i = c + d
		if nc.x < iw0 or nc.x > iw1 or nc.y < ih0 or nc.y > ih1:
			continue
		var ch: String = g[nc.y][nc.x]
		if ch != "X" and ch != "#" and ch != "D":
			n += 1
	return n


static func would_form_triple(g: Array, cell: Vector2i, w: int, h: int) -> bool:
	for axis_raw in [Vector2i.RIGHT, Vector2i.DOWN]:
		var axis: Vector2i = axis_raw
		var run: int = 1
		var p: Vector2i = cell - axis
		while p.x > 0 and p.y > 0 and p.x < w - 1 and p.y < h - 1 and g[p.y][p.x] == "D":
			run += 1
			p -= axis
		p = cell + axis
		while p.x > 0 and p.y > 0 and p.x < w - 1 and p.y < h - 1 and g[p.y][p.x] == "D":
			run += 1
			p += axis
		if run >= 3:
			return true
	return false


static func reachable_keys(g: Array, start: Vector2i, iw0: int, iw1: int, ih0: int, ih1: int) -> Dictionary:
	var seen: Dictionary = {start: true}
	var q: Array[Vector2i] = [start]
	var head: int = 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		for d in GameTuning.DIRS:
			var np: Vector2i = cur + d
			if np.x < iw0 or np.x > iw1 or np.y < ih0 or np.y > ih1 or seen.has(np):
				continue
			var ch: String = g[np.y][np.x]
			if ch == "#" or ch == "X" or ch == "D":
				continue
			seen[np] = true
			q.append(np)
	return seen


static func all_markers_connected(g: Array, p_cell: Vector2i, iw0: int, iw1: int, ih0: int, ih1: int) -> bool:
	var seen: Dictionary = reachable_keys(g, p_cell, iw0, iw1, ih0, ih1)
	for y in range(ih0, ih1 + 1):
		for x in range(iw0, iw1 + 1):
			var ch: String = g[y][x]
			if (ch == "E" or ch == "H") and not seen.has(Vector2i(x, y)):
				return false
	return true
