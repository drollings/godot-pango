class_name LayoutRules
extends RefCounted

## Pure runtime layout guard: rejects unknown characters and pathological
## dimensions before any normalized matrix is allocated. Legacy layout
## conveniences (border wrapping, ragged rows, missing/multiple P) stay
## valid; editorial strictness lives in the external layout lint.

const MAX_LAYOUT_DIMENSION := 64
const MAX_LAYOUT_CELLS := 4096
const MIN_LAYOUT_DIMENSION := 3
const ALLOWED_LAYOUT_CHARS: Array[String] = ["#", "W", "X", "B", "H", "D", "P", "E", "."]


static func source_dimensions_for(cfg: LevelConfig, rows: PackedStringArray) -> Vector2i:
	var src_w: int = cfg.grid_width
	var src_h: int = cfg.grid_height
	if rows.size() > 0:
		src_h = rows.size()
		src_w = 0
		for r in rows:
			src_w = maxi(src_w, r.length())
		src_w = maxi(src_w, MIN_LAYOUT_DIMENSION)
	src_h = maxi(src_h, MIN_LAYOUT_DIMENSION)
	src_w = maxi(src_w, MIN_LAYOUT_DIMENSION)
	return Vector2i(src_w, src_h)


static func validate_runtime_layout(cfg: LevelConfig) -> ConfigValueResult:
	if cfg == null:
		return ConfigValueResult.failure("null LevelConfig")
	if cfg.grid_width < 0 or cfg.grid_height < 0:
		return ConfigValueResult.failure("negative configured dimensions %dx%d" % [cfg.grid_width, cfg.grid_height])
	if cfg.grid_width > MAX_LAYOUT_DIMENSION or cfg.grid_height > MAX_LAYOUT_DIMENSION:
		return ConfigValueResult.failure("configured dimensions %dx%d exceed cap %d" % [cfg.grid_width, cfg.grid_height, MAX_LAYOUT_DIMENSION])
	var rows: PackedStringArray = cfg.get_layout_rows()
	var dims := source_dimensions_for(cfg, rows)
	var src_w: int = dims.x
	var src_h: int = dims.y
	if src_w > MAX_LAYOUT_DIMENSION or src_h > MAX_LAYOUT_DIMENSION:
		return ConfigValueResult.failure("layout dimensions %dx%d exceed cap %d" % [src_w, src_h, MAX_LAYOUT_DIMENSION])
	if src_w * src_h > MAX_LAYOUT_CELLS:
		return ConfigValueResult.failure("layout cell count %d exceeds cap %d" % [src_w * src_h, MAX_LAYOUT_CELLS])
	var allowed: Array[String] = ALLOWED_LAYOUT_CHARS.duplicate()
	for extra_ch in BlockCatalog.for_config(cfg).all_legend_chars():
		if not allowed.has(extra_ch):
			allowed.append(extra_ch)
	for y in range(rows.size()):
		var row: String = rows[y]
		for x in range(row.length()):
			var ch: String = row.substr(x, 1)
			if not allowed.has(ch):
				return ConfigValueResult.failure("unknown layout character '" + ch + "' at row %d col %d" % [y, x])
	return ConfigValueResult.success({"width": src_w, "height": src_h})
