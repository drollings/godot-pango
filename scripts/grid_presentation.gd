class_name GridPresentation
extends RefCounted

## Board floor/wall rendering for GridBoard: floor slab, grid lines, hatch
## vent reticles, and pinstripe wall cells (with wall-shake offsets).
## Granular draw methods feed the layered board nodes; draw_board()
## composes the full sequence for standalone callers.

var canvas: CanvasItem = null
var state: MatchState = null
var rules: GridRules = null
var _offsets_normal: PackedFloat32Array = PackedFloat32Array()
var _offsets_grown: PackedFloat32Array = PackedFloat32Array()


func configure(p_canvas: CanvasItem, p_state: MatchState, p_rules: GridRules) -> void:
	canvas = p_canvas
	state = p_state
	rules = p_rules
	_offsets_normal = _stripe_offsets(state.cell_size)
	_offsets_grown = _stripe_offsets(state.cell_size + 6.0)


func _stripe_offsets(cell_w: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var x: float = 4.0
	while x < cell_w - 1.0:
		out.append(x)
		x += 8.0
	return out


func _ready_to_draw() -> bool:
	return state != null and canvas != null and not state.walls.is_empty() and state.walls.size() == state.width * state.height


func draw_floor_grid_and_hatches() -> void:
	if not _ready_to_draw():
		return
	var cs: float = state.cell_size
	var total_px := Vector2(state.width, state.height) * cs
	canvas.draw_rect(Rect2(Vector2(-4, -4), total_px + Vector2(8, 8)), GamePalette.COLOR_GRID_SHADOW)
	canvas.draw_rect(Rect2(Vector2.ZERO, total_px), GamePalette.COLOR_FLOOR)
	for x in range(1, state.width):
		canvas.draw_line(Vector2(x * cs, cs), Vector2(x * cs, total_px.y - cs), GamePalette.COLOR_GRID_LINE, 1.0)
	for y in range(1, state.height):
		canvas.draw_line(Vector2(cs, y * cs), Vector2(total_px.x - cs, y * cs), GamePalette.COLOR_GRID_LINE, 1.0)
	for y in range(2, state.height - 1, 2):
		for x in range(2, state.width - 1, 2):
			canvas.draw_rect(Rect2(Vector2(x * cs - 1, y * cs - 1), Vector2(2, 2)), GamePalette.COLOR_GRID_DOT)
	for hc in state.hatch_cells:
		var pad := Rect2(Vector2(hc.x * cs + 2, hc.y * cs + 2), Vector2(cs - 4, cs - 4))
		var tick := 8.0
		var col := GamePalette.COLOR_HATCH_RETICLE
		for corner in [pad.position, Vector2(pad.end.x, pad.position.y), Vector2(pad.position.x, pad.end.y), pad.end]:
			var sx: float = 1.0 if corner.x == pad.position.x else -1.0
			var sy: float = 1.0 if corner.y == pad.position.y else -1.0
			canvas.draw_line(corner, corner + Vector2(sx * tick, 0), col, 2.0, true)
			canvas.draw_line(corner, corner + Vector2(0, sy * tick), col, 2.0, true)


func draw_wall_cell(rect: Rect2, vertical_stripes: bool, grown: bool) -> void:
	canvas.draw_rect(rect, GamePalette.COLOR_BORDER_LIGHT)
	var offsets: PackedFloat32Array = _offsets_grown if grown else _offsets_normal
	var col := GamePalette.COLOR_BORDER_GREEN
	if vertical_stripes:
		for off in offsets:
			canvas.draw_line(Vector2(rect.position.x + off, rect.position.y), Vector2(rect.position.x + off, rect.end.y), col, 3.2, false)
	else:
		for off in offsets:
			canvas.draw_line(Vector2(rect.position.x, rect.position.y + off), Vector2(rect.end.x, rect.position.y + off), col, 3.2, false)


func draw_all_walls_static() -> void:
	draw_walls(false)


func draw_walls_shaken() -> void:
	draw_walls(true)


func draw_walls(shaken: bool) -> void:
	if not _ready_to_draw():
		return
	var cs: float = state.cell_size
	for y in range(state.height):
		for x in range(state.width):
			if state.walls[y * state.width + x] != 1:
				continue
			var cell_rect := Rect2(Vector2(x * cs, y * cs), Vector2(cs, cs))
			var shake_off: Vector2 = rules.wall_shake_offset(Vector2i(x, y)) if shaken and rules != null else Vector2.ZERO
			var grown: bool = shake_off != Vector2.ZERO
			if grown:
				cell_rect = cell_rect.grow(3.0)
				cell_rect.position += shake_off
			draw_wall_cell(cell_rect, x == 0 or x == state.width - 1, grown)


func draw_border_outlines() -> void:
	if not _ready_to_draw():
		return
	var cs: float = state.cell_size
	var total_px := Vector2(state.width, state.height) * cs
	var inner_rect := Rect2(Vector2(cs, cs), Vector2(state.width - 2, state.height - 2) * cs)
	canvas.draw_rect(inner_rect, GamePalette.COLOR_BORDER_EDGE, false, 2.5)
	canvas.draw_rect(Rect2(Vector2(-2, -2), total_px + Vector2(4, 4)), GamePalette.COLOR_BORDER_DARK, false, 2.0)


func draw_board() -> void:
	if not _ready_to_draw():
		return
	draw_floor_grid_and_hatches()
	draw_walls_shaken()
	draw_border_outlines()
