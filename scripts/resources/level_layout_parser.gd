class_name LevelLayoutParser
extends RefCounted

## Pure layout parser extracted from LevelConfig. Validates with the
## calibrated runtime guard before allocating any normalized grid, then
## applies the legacy normalization (border wrap, ragged rows, first-P
## fallback, explicit hatch cells, diamond cap) exactly as before.
## On guard failure the config's schema_version is left untouched.


class LayoutShape:
	extends RefCounted
	var rows: PackedStringArray = PackedStringArray()
	var src_w: int = 0
	var src_h: int = 0
	var w: int = 0
	var h: int = 0
	var offset: Vector2i = Vector2i.ZERO
	var chars: Array = []


class LayoutScan:
	extends RefCounted
	var walls: PackedByteArray = PackedByteArray()
	var block_cells: Array[Vector2i] = []
	var diamond_cells: Array[Vector2i] = []
	var hatch_cells: Array[Vector2i] = []
	var marker_enemies: Array[Vector2i] = []
	var player_spawn: Vector2i = Vector2i.ZERO
	var found_p: bool = false
	var block_kinds: Dictionary = {}


static func parse(cfg: LevelConfig) -> LayoutParseResult:
	var result := LayoutParseResult.new()
	if cfg == null:
		result.status = LayoutParseResult.Status.INVALID
		result.error = "null LevelConfig"
		return result
	if cfg.schema_version > LevelConfig.SCHEMA_VERSION:
		result.status = LayoutParseResult.Status.FUTURE_VERSION_REFUSED
		result.error = ("schema_version %d is newer than supported %d" % [cfg.schema_version, LevelConfig.SCHEMA_VERSION])
		return result
	var guard: ConfigValueResult = LayoutRules.validate_runtime_layout(cfg)
	if not guard.ok:
		result.status = LayoutParseResult.Status.INVALID
		result.error = guard.reason
		return result
	if not cfg._migrate_schema():
		result.status = LayoutParseResult.Status.FUTURE_VERSION_REFUSED
		result.error = ("schema_version %d is newer than supported %d" % [cfg.schema_version, LevelConfig.SCHEMA_VERSION])
		return result
	var shape: LayoutShape = _build_shape(cfg)
	var scan: LayoutScan = _scan_grid(shape, cfg.effective_block_catalog())
	_merge_explicit_hatches(cfg, shape, scan)
	_resolve_player_spawn(shape, scan)
	var layout := ParsedLayout.new()
	layout.width = shape.w
	layout.height = shape.h
	layout.walls = scan.walls
	layout.block_cells = scan.block_cells
	layout.diamond_cells = scan.diamond_cells
	layout.hatch_cells = scan.hatch_cells
	layout.player_spawn = scan.player_spawn
	layout.block_kinds = scan.block_kinds
	layout.enemy_spawns = _resolve_enemy_spawns(cfg, shape, scan)
	result.status = LayoutParseResult.Status.OK
	result.layout = layout
	return result


static func _build_shape(cfg: LevelConfig) -> LayoutShape:
	var shape := LayoutShape.new()
	shape.rows = cfg.get_layout_rows()
	var src_w: int = cfg.grid_width
	var src_h: int = cfg.grid_height
	if shape.rows.size() > 0:
		src_h = shape.rows.size()
		src_w = 0
		for r in shape.rows:
			src_w = maxi(src_w, r.length())
		src_w = maxi(src_w, 3)
	src_h = maxi(src_h, 3)
	src_w = maxi(src_w, 3)
	shape.src_w = src_w
	shape.src_h = src_h
	for y in range(src_h):
		var row_chars: Array = []
		var line: String = shape.rows[y] if y < shape.rows.size() else ""
		for x in range(src_w):
			var ch: String = line.substr(x, 1) if x < line.length() else "."
			row_chars.append(ch)
		shape.chars.append(row_chars)
	var ring_is_wall: bool = true
	for x in range(src_w):
		if shape.chars[0][x] != "#" or shape.chars[src_h - 1][x] != "#":
			ring_is_wall = false
	for y in range(src_h):
		if shape.chars[y][0] != "#" or shape.chars[y][src_w - 1] != "#":
			ring_is_wall = false
	if ring_is_wall:
		shape.w = src_w
		shape.h = src_h
		shape.offset = Vector2i.ZERO
	else:
		shape.w = src_w + 2
		shape.h = src_h + 2
		shape.offset = Vector2i(1, 1)
	return shape


static func _scan_grid(shape: LayoutShape, catalog: BlockCatalog) -> LayoutScan:
	var scan := LayoutScan.new()
	scan.walls.resize(shape.w * shape.h)
	scan.walls.fill(0)
	@warning_ignore("integer_division")
	scan.player_spawn = Vector2i(maxi(1, shape.w / 2), maxi(1, shape.h - 4))
	var kind_counts: Dictionary = {}
	for y in range(shape.h):
		for x in range(shape.w):
			var idx: int = y * shape.w + x
			var is_outer: bool = x == 0 or y == 0 or x == shape.w - 1 or y == shape.h - 1
			if is_outer:
				scan.walls[idx] = 1
				continue
			var src_x: int = x - shape.offset.x
			var src_y: int = y - shape.offset.y
			var ch: String = "."
			if src_x >= 0 and src_x < shape.src_w and src_y >= 0 and src_y < shape.src_h:
				ch = shape.chars[src_y][src_x]
			var cell := Vector2i(x, y)
			match ch:
				"#", "W":
					scan.walls[idx] = 1
				"H":
					scan.block_cells.append(cell)
					scan.hatch_cells.append(cell)
					scan.block_kinds[cell] = Block.Kind.BLOCK
					kind_counts[Block.Kind.BLOCK] = ((int(kind_counts[Block.Kind.BLOCK]) if kind_counts.has(Block.Kind.BLOCK) else 0) + 1)
				"P":
					if not scan.found_p:
						scan.player_spawn = cell
						scan.found_p = true
				"E":
					scan.marker_enemies.append(cell)
				_:
					var bspec: BlockSpec = catalog.spec_for_char(ch) if catalog != null else null
					if bspec != null:
						var seen: int = int(kind_counts[bspec.kind]) if kind_counts.has(bspec.kind) else 0
						if bspec.max_per_level < 0 or seen < bspec.max_per_level:
							kind_counts[bspec.kind] = seen + 1
							if bspec.diamond_rule_member:
								scan.diamond_cells.append(cell)
							else:
								scan.block_cells.append(cell)
							scan.block_kinds[cell] = bspec.kind
	return scan


static func _merge_explicit_hatches(cfg: LevelConfig, shape: LayoutShape, scan: LayoutScan) -> void:
	var extra_hatch: Array[Vector2i] = []
	for c in cfg.hatch_spawn_cells:
		if c.x >= 1 and c.y >= 1 and c.x < shape.w - 1 and c.y < shape.h - 1 and not extra_hatch.has(c):
			extra_hatch.append(c)
	for hc in extra_hatch:
		if scan.walls[hc.y * shape.w + hc.x] == 1:
			scan.walls[hc.y * shape.w + hc.x] = 0
		if not scan.block_cells.has(hc):
			scan.block_cells.append(hc)
		if not scan.hatch_cells.has(hc):
			scan.hatch_cells.append(hc)


static func _resolve_player_spawn(shape: LayoutShape, scan: LayoutScan) -> void:
	if scan.walls[scan.player_spawn.y * shape.w + scan.player_spawn.x] == 1 or scan.block_cells.has(scan.player_spawn) or scan.diamond_cells.has(scan.player_spawn):
		scan.player_spawn = _find_nearest_floor(scan.player_spawn, scan.walls, scan.block_cells, scan.diamond_cells, shape.w, shape.h)


static func _resolve_enemy_spawns(cfg: LevelConfig, shape: LayoutShape, scan: LayoutScan) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for c in scan.marker_enemies:
		if not candidates.has(c):
			candidates.append(c)
	for c in cfg.enemy_spawn_cells:
		if not candidates.has(c):
			candidates.append(c)
	var valid_out: Array[Vector2i] = []
	for c in candidates:
		if _is_valid_enemy_spawn(c, shape, scan):
			valid_out.append(c)
	return valid_out


static func _is_valid_enemy_spawn(cell: Vector2i, shape: LayoutShape, scan: LayoutScan) -> bool:
	if cell.x < 1 or cell.y < 1 or cell.x >= shape.w - 1 or cell.y >= shape.h - 1:
		return false
	if scan.walls[cell.y * shape.w + cell.x] == 1:
		return false
	if scan.block_cells.has(cell) or scan.diamond_cells.has(cell) or scan.hatch_cells.has(cell):
		return false
	return cell != scan.player_spawn


static func _find_nearest_floor(origin: Vector2i, walls: PackedByteArray, block_cells: Array[Vector2i], diamond_cells: Array[Vector2i], w: int, h: int) -> Vector2i:
	@warning_ignore("integer_division")
	var best := Vector2i(maxi(1, w / 2), maxi(1, h / 2))
	var best_d: int = 99999
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var idx: int = y * w + x
			var c := Vector2i(x, y)
			if walls[idx] == 1 or block_cells.has(c) or diamond_cells.has(c):
				continue
			var d: int = absi(c.x - origin.x) + absi(c.y - origin.y)
			if d < best_d:
				best_d = d
				best = c
	return best
