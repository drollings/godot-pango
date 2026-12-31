class_name GridPresentation
extends RefCounted

## Board floor/wall rendering for GridBoard: floor slab, grid lines, hatch
## vent reticles, and pinstripe wall cells (with wall-shake offsets).

var canvas: CanvasItem = null
var state: MatchState = null
var rules: GridRules = null

func configure(p_canvas: CanvasItem, p_state: MatchState, p_rules: GridRules) -> void:
	canvas = p_canvas
	state = p_state
	rules = p_rules

func draw_board() -> void:
	if state == null or canvas == null:
		return
	if state.walls.is_empty() or state.walls.size() != state.width * state.height:
		return
	var cs: float = state.cell_size
	var total_px := Vector2(state.width, state.height) * cs

	canvas.draw_rect(Rect2(Vector2(-4, -4), total_px + Vector2(8, 8)), Color(0, 0, 0, 0.55))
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
		var col := Color(1.0, 0.82, 0.3, 0.42)
		for corner in [pad.position, Vector2(pad.end.x, pad.position.y), Vector2(pad.position.x, pad.end.y), pad.end]:
			var sx := 1.0 if corner.x == pad.position.x else -1.0
			var sy := 1.0 if corner.y == pad.position.y else -1.0
			canvas.draw_line(corner, corner + Vector2(sx * tick, 0), col, 2.0, true)
			canvas.draw_line(corner, corner + Vector2(0, sy * tick), col, 2.0, true)

	for y in range(state.height):
		for x in range(state.width):
			if state.walls[y * state.width + x] != 1:
				continue
			var cell_rect := Rect2(Vector2(x * cs, y * cs), Vector2(cs, cs))
			var shake_off: Vector2 = rules.wall_shake_offset(Vector2i(x, y)) if rules != null else Vector2.ZERO
			if shake_off != Vector2.ZERO:
				cell_rect = cell_rect.grow(3.0)
				cell_rect.position += shake_off
			draw_pinstripe_border_cell(cell_rect, x == 0 or x == state.width - 1)

	var inner_rect := Rect2(Vector2(cs, cs), Vector2(state.width - 2, state.height - 2) * cs)
	canvas.draw_rect(inner_rect, GamePalette.COLOR_BORDER_EDGE, false, 2.5)
	canvas.draw_rect(Rect2(Vector2(-2, -2), total_px + Vector2(4, 4)), GamePalette.COLOR_BORDER_DARK, false, 2.0)

func draw_pinstripe_border_cell(rect: Rect2, vertical_stripes: bool) -> void:
	canvas.draw_rect(rect, GamePalette.COLOR_BORDER_LIGHT)
	var spacing := 8.0
	var col := GamePalette.COLOR_BORDER_GREEN
	if vertical_stripes:
		var x := rect.position.x + spacing * 0.5
		while x < rect.end.x - 1.0:
			canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), col, 3.2, false)
			x += spacing
	else:
		var y := rect.position.y + spacing * 0.5
		while y < rect.end.y - 1.0:
			canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), col, 3.2, false)
			y += spacing
