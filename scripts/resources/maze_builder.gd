class_name MazeBuilder
extends RefCounted

## Procedural maze generator producing Pango-style mazes of BLOCK walls with
## strictly ONE-CELL-WIDE walkways (like Pango.jpg).
##
## Lattice construction:
## - Interior size: 13 wide (x = 1..13) x 15 tall (y = 1..15) inside a '#' WALL ring.
## - Corridor lattice nodes sit at ODD (x, y) intersections; passages are carved
##   between them along odd rows / odd columns.
## - ALL (even, even) cells remain solid BLOCK pillars. Because any 2x2 square of
##   cells contains an (even, even) corner, NO 2x2 open plaza can ever exist — every
##   open walkway in the maze is mathematically guaranteed to be 1 tile wide!
## - Straight-biased spanning tree carving + extra loop passages produce long
##   straight 1-wide corridors and long runs of blocks forming maze walls, plus a
##   central 1-wide cross boulevard for classic multi-kill block shots.

const W := 15
const H := 17
const IW0 := 1
const IW1 := 13
const IH0 := 1
const IH1 := 15

## Minimum Manhattan spacing between diamond blocks for a round: grows with the
## round (2 at rounds 1-2, +1 every two rounds, capped at 8) so higher rounds
## spread the three diamonds further apart (placement still never puts a
## diamond against a WALL or another block — see step 5).
static func diamond_spacing_for_round(round_num: int) -> int:
	return clampi(2 + maxi(0, round_num - 1) / 2, 2, 8)

static func generate_layout(seed_val: int, style: int = 0, diamond_count: int = 3, hatch_count: int = 4, min_e_marks: int = 5, min_diamond_spacing: int = 2) -> PackedStringArray:
	diamond_count = clampi(diamond_count, 0, GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL)  ## Never more than 3 per level.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	# Grid of chars: rows Array[Array[String]]
	var g: Array = []
	for y in range(H):
		var row: Array[String] = []
		for x in range(W):
			var ch := "#" if (x == 0 or y == 0 or x == W - 1 or y == H - 1) else "X"
			row.append(ch)
		g.append(row)

	# 1. Carve lattice nodes (odd, odd) and spanning-tree passages.
	var nodes: Array[Vector2i] = []
	for ny in range(1, IH1 + 1, 2):
		for nx in range(1, IW1 + 1, 2):
			nodes.append(Vector2i(nx, ny))
	for n in nodes:
		g[n.y][n.x] = "."

	var visited: Dictionary = {}
	var stack: Array[Dictionary] = []  # {"cell": Vector2i, "last_dir": Vector2i}
	var start_node: Vector2i = nodes[rng.randi_range(0, nodes.size() - 1)]
	visited[start_node] = true
	stack.append({"cell": start_node, "last_dir": Vector2i.ZERO})
	var straight_bias := 0.76 if style % 3 == 0 else (0.56 if style % 3 == 1 else 0.34)

	while not stack.is_empty():
		var top: Dictionary = stack[stack.size() - 1]
		var cur: Vector2i = top["cell"]
		var candidates: Array[Dictionary] = []
		var straight_cands: Array[Dictionary] = []
		var last_dir: Vector2i = top["last_dir"]
		for d in GameConfig.DIRS:
			var np := cur + d * 2
			if np.x < IW0 or np.x > IW1 or np.y < IH0 or np.y > IH1 or visited.has(np):
				continue
			var entry := {"next": np, "dir": d, "wall": cur + d}
			candidates.append(entry)
			if d == last_dir:
				straight_cands.append(entry)
		if candidates.is_empty():
			stack.pop_back()
			continue
		var chosen: Dictionary
		if not straight_cands.is_empty() and rng.randf() < straight_bias:
			chosen = straight_cands[rng.randi_range(0, straight_cands.size() - 1)]
		else:
			chosen = candidates[rng.randi_range(0, candidates.size() - 1)]
		var wpos: Vector2i = chosen["wall"]
		var npos: Vector2i = chosen["next"]
		g[wpos.y][wpos.x] = "."
		visited[npos] = true
		stack.append({"cell": npos, "last_dir": chosen["dir"]})

	# 2. Extra loop passages so bees & player can circle around (keeps 1-wide corridors!).
	var uncarved_passages: Array[Vector2i] = []
	for y in range(IH0, IH1 + 1):
		for x in range(IW0, IW1 + 1):
			if g[y][x] == "X" and ((x % 2 == 0 and y % 2 == 1) or (x % 2 == 1 and y % 2 == 0)):
				uncarved_passages.append(Vector2i(x, y))
	# Shuffle deterministically.
	for i in range(uncarved_passages.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := uncarved_passages[i]
		uncarved_passages[i] = uncarved_passages[j]
		uncarved_passages[j] = tmp
	var extra_loops := 12 if style % 3 != 2 else 18
	extra_loops = mini(extra_loops, uncarved_passages.size())
	for i in range(extra_loops):
		var wp := uncarved_passages[i]
		g[wp.y][wp.x] = "."

	# 3. Central 1-wide straight boulevards (classic Pengo cross lanes through the maze).
	# Row y = 7 full horizontal corridor (all passages on odd row -> . already on nodes, carve even gaps).
	for x in range(IW0, IW1 + 1):
		if x % 2 == 0:
			g[7][x] = "."
	# Vertical main street x = 7 (corridors on odd x; carve vertical gaps in chunks for cross shape).
	for y in range(IH0, IH1 + 1):
		if y % 2 == 0:
			g[y][7] = "."

	# 4. Hatch spawn BLOCKs on outer corridor cells (prefer degree >= 2 nodes so roomy exits).
	var p_cell := Vector2i(7, 13)  # odd/odd corridor node near bottom-center
	# Ensure (7,13) floor node clean.
	g[p_cell.y][p_cell.x] = "."

	var h_candidates: Array[Vector2i] = [
		Vector2i(1, 1), Vector2i(13, 1), Vector2i(1, 15), Vector2i(13, 15),
		Vector2i(1, 7), Vector2i(13, 7), Vector2i(7, 1), Vector2i(5, 1), Vector2i(9, 15),
	]
	# Keep hatch out of the very top-left immediate player lanes? Corners are great hatch homes.
	var chosen_hatch: Array[Vector2i] = []
	for hc in h_candidates:
		if chosen_hatch.size() >= hatch_count:
			break
		if _floor_neighbors(g, hc) >= 2 and not chosen_hatch.has(hc):
			g[hc.y][hc.x] = "H"
			chosen_hatch.append(hc)
	# Fallback if fewer than hatch_count due to odd degree -> any corridor cell with 2 open neighbors away from P.
	if chosen_hatch.size() < hatch_count:
		for n in nodes:
			if chosen_hatch.size() >= hatch_count:
				break
			if chosen_hatch.has(n) or n == p_cell:
				continue
			if _floor_neighbors(g, n) >= 2 and Vector2(n).distance_to(Vector2(p_cell)) >= 4.0:
				g[n.y][n.x] = "H"
				chosen_hatch.append(n)

	# 5. Diamonds on corridor floor cells, never pre-aligned and never disconnecting P/E/H.
	# 5. Diamonds on clean crossroads: ALL 4 orthogonal neighbors must be pure floor '.'
	# (never adjacent to WALL, maze blocks, hatch blocks or other diamonds).
	var placed_d: Array[Vector2i] = []
	var node_pool: Array[Vector2i] = []
	for y in range(IH0, IH1 + 1, 2):
		for x in range(IW0, IW1 + 1, 2):
			var c := Vector2i(x, y)
			if g[c.y][c.x] == "." and c != p_cell:
				node_pool.append(c)
	# Shuffle candidate order deterministically.
	for i in range(node_pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := node_pool[i]
		node_pool[i] = node_pool[j]
		node_pool[j] = tmp
	# Prefer existing 4-way crossroads first, then carve extra passage openings if needed.
	node_pool.sort_custom(func(a, b): return _open_floor_sides(g, a) > _open_floor_sides(g, b))

	var spacing := maxi(2, min_diamond_spacing)
	var attempt := 0
	while placed_d.size() < diamond_count and spacing >= 2 and attempt < 10:
		attempt += 1
		if attempt > 1:
			# Fresh greedy pass: clear prior placements and reshuffle the pool.
			for prev_dc in placed_d:
				g[prev_dc.y][prev_dc.x] = "."
			placed_d.clear()
			for i in range(node_pool.size() - 1, 0, -1):
				var j2 := rng.randi_range(0, i)
				var tmp2 := node_pool[i]
				node_pool[i] = node_pool[j2]
				node_pool[j2] = tmp2
		for dc in node_pool:
			if placed_d.size() >= diamond_count:
				break
			if Vector2(dc).distance_to(Vector2(p_cell)) < 2.5:
				continue
			# Never carve next to existing H hatch blocks (would make D touch H).
			var touches_h := false
			for d in GameConfig.DIRS:
				var nb: Vector2i = dc + d
				if nb.x <= IW0 - 1 or nb.x >= IW1 + 1 or nb.y <= IH0 - 1 or nb.y >= IH1 + 1:
					continue
				if g[nb.y][nb.x] == "H" or g[nb.y][nb.x] == "D":
					touches_h = true
					break
			if touches_h:
				continue
			# Carve missing orthogonal passage neighbors (passages are even/odd or odd/even cells —
			# never (even, even) pillars -> 1-wide walkway invariant preserved!).
			for d in GameConfig.DIRS:
				var nb: Vector2i = dc + d
				if nb.x < IW0 or nb.x > IW1 or nb.y < IH0 or nb.y > IH1:
					continue
				if g[nb.y][nb.x] == "X":
					g[nb.y][nb.x] = "."
			# Verify all 4 orthogonal neighbors are pure '.' floor and none is WALL.
			if _open_floor_sides(g, dc) != 4:
				continue
			g[dc.y][dc.x] = "D"
			# Round spacing: keep diamonds at least `spacing` Manhattan cells apart.
			var too_close := false
			for pd in placed_d:
				if absi(dc.x - pd.x) + absi(dc.y - pd.y) < spacing:
					too_close = true
					break
			if too_close:
				g[dc.y][dc.x] = "."
				continue
			if _would_form_triple(g, dc):
				g[dc.y][dc.x] = "."
				continue
			if not _all_markers_connected(g, p_cell):
				g[dc.y][dc.x] = "."
				continue
			placed_d.append(dc)
		if placed_d.size() < diamond_count:
			spacing -= 1  # relax one step and retry (carved passages persist safely)

	# 6. Player P marker.
	g[p_cell.y][p_cell.x] = "P"

	# 7. Enemy initial spawn markers E on open corridor cells (connected via P's floor+H component).
	var reach: Dictionary = _reachable_keys(g, p_cell)
	var e_cands: Array[Vector2i] = []
	for y in range(IH0, IH1 + 1):
		for x in range(IW0, IW1 + 1):
			var c := Vector2i(x, y)
			if g[c.y][c.x] != "." or not reach.has(c) or c == p_cell:
				continue
			if absi(c.x - p_cell.x) + absi(c.y - p_cell.y) < 5:
				continue
			if _floor_neighbors(g, c) < 2:
				continue
			# Distance from H >= 3
			var near_h := false
			for hc in chosen_hatch:
				if absi(c.x - hc.x) + absi(c.y - hc.y) < 3:
					near_h = true
					break
			if near_h:
				continue
			e_cands.append(c)
	# Prefer spread-out perimeter-ish E markers deterministically.
	for i in range(e_cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := e_cands[i]
		e_cands[i] = e_cands[j]
		e_cands[j] = tmp

	var e_marks: Array[Vector2i] = []
	for target_spacing in [4, 3, 2]:
		for ec in e_cands:
			if e_marks.size() >= min_e_marks:
				break
			if g[ec.y][ec.x] != ".":
				continue
			var ok := true
			for existing in e_marks:
				if absi(ec.x - existing.x) + absi(ec.y - existing.y) < target_spacing:
					ok = false
					break
			if ok:
				g[ec.y][ec.x] = "E"
				e_marks.append(ec)
		if e_marks.size() >= min_e_marks:
			break

	# Convert to PackedStringArray.
	var out := PackedStringArray()
	for y in range(H):
		out.append("".join(g[y]))
	return out


static func _open_floor_sides(g: Array, c: Vector2i) -> int:
	var n := 0
	for d in GameConfig.DIRS:
		var nb: Vector2i = c + d
		if nb.x < 0 or nb.y < 0 or nb.x >= W or nb.y >= H:
			continue
		if g[nb.y][nb.x] == ".":
			n += 1
	return n


static func _floor_neighbors(g: Array, c: Vector2i) -> int:
	var n := 0
	for d in GameConfig.DIRS:
		var nc := c + d
		if nc.x < IW0 or nc.x > IW1 or nc.y < IH0 or nc.y > IH1:
			continue
		var ch: String = g[nc.y][nc.x]
		if ch != "X" and ch != "#" and ch != "D":
			n += 1
	return n


static func _would_form_triple(g: Array, cell: Vector2i) -> bool:
	for axis_raw in [Vector2i.RIGHT, Vector2i.DOWN]:
		var axis: Vector2i = axis_raw
		var run := 1
		var p: Vector2i = cell - axis
		while p.x > 0 and p.y > 0 and p.x < W - 1 and p.y < H - 1 and g[p.y][p.x] == "D":
			run += 1
			p -= axis
		p = cell + axis
		while p.x > 0 and p.y > 0 and p.x < W - 1 and p.y < H - 1 and g[p.y][p.x] == "D":
			run += 1
			p += axis
		if run >= 3:
			return true
	return false


static func _reachable_keys(g: Array, start: Vector2i) -> Dictionary:
	# Passable for initial-connectivity proof: floor (., E, P) and H (bursts open on hatch).
	# Solid: #, X, D (matching Level tests).
	var seen: Dictionary = {start: true}
	var q: Array[Vector2i] = [start]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in GameConfig.DIRS:
			var np := cur + d
			if np.x < IW0 or np.x > IW1 or np.y < IH0 or np.y > IH1 or seen.has(np):
				continue
			var ch: String = g[np.y][np.x]
			if ch == "#" or ch == "X" or ch == "D":
				continue
			seen[np] = true
			q.append(np)
	return seen


static func _all_markers_connected(g: Array, p_cell: Vector2i) -> bool:
	var seen := _reachable_keys(g, p_cell)
	for y in range(IH0, IH1 + 1):
		for x in range(IW0, IW1 + 1):
			var ch: String = g[y][x]
			if (ch == "E" or ch == "H") and not seen.has(Vector2i(x, y)):
				return false
	return true
