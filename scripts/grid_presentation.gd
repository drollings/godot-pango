class_name GridPresentation
extends RefCounted

## Board floor/wall rendering for GridBoard: floor slab, grid lines, hatch
## vent reticles, and pinstripe wall cells (with wall-shake offsets).
## Invoked from GridBoard._draw so draw commands stay on the board item.

var board = null  ## Owning GridBoard (untyped to avoid a cyclic class reference).

func draw_board() -> void:
	if board._walls.is_empty() or board._walls.size() != board.width * board.height:
		return
	var cs: float = board.cell_size
	var total_px := Vector2(board.width, board.height) * cs

	# Dark floor slab + soft drop border shadow.
	board.draw_rect(Rect2(Vector2(-4, -4), total_px + Vector2(8, 8)), Color(0, 0, 0, 0.55))
	board.draw_rect(Rect2(Vector2.ZERO, total_px), GameConfig.COLOR_FLOOR)

	# Subtle grid lines & lane intersection dots.
	for x in range(1, board.width):
		board.draw_line(Vector2(x * cs, cs), Vector2(x * cs, total_px.y - cs), GameConfig.COLOR_GRID_LINE, 1.0)
	for y in range(1, board.height):
		board.draw_line(Vector2(cs, y * cs), Vector2(total_px.x - cs, y * cs), GameConfig.COLOR_GRID_LINE, 1.0)
	for y in range(2, board.height - 1, 2):
		for x in range(2, board.width - 1, 2):
			board.draw_rect(Rect2(Vector2(x * cs - 1, y * cs - 1), Vector2(2, 2)), GameConfig.COLOR_GRID_DOT)

	# Hatch spawn vent reticle on floor (crisp cyan-gold corner ticks, no fill hiding blocks).
	for hc in board.hatch_cells:
		var pad := Rect2(Vector2(hc.x * cs + 2, hc.y * cs + 2), Vector2(cs - 4, cs - 4))
		var tick := 8.0
		var col := Color(1.0, 0.82, 0.3, 0.42)
		for corner in [pad.position, Vector2(pad.end.x, pad.position.y), Vector2(pad.position.x, pad.end.y), pad.end]:
			var sx := 1.0 if corner.x == pad.position.x else -1.0
			var sy := 1.0 if corner.y == pad.position.y else -1.0
			board.draw_line(corner, corner + Vector2(sx * tick, 0), col, 2.0, true)
			board.draw_line(corner, corner + Vector2(0, sy * tick), col, 2.0, true)

	# WALL cells with Pango.jpg-style mint green pinstripes. While a wall
	# vibration wave is active each cell offsets along the traveling wave.
	for y in range(board.height):
		for x in range(board.width):
			if board._walls[y * board.width + x] != 1:
				continue
			var cell_rect := Rect2(Vector2(x * cs, y * cs), Vector2(cs, cs))
			var shake_off: Vector2 = board._wall_shake_offset(Vector2i(x, y))
			if shake_off != Vector2.ZERO:
				cell_rect = cell_rect.grow(3.0)  # keep seams overlapped while offset
				cell_rect.position += shake_off
			draw_pinstripe_border_cell(cell_rect, x == 0 or x == board.width - 1)

	# Crisp bright inner frame edge & outer dark bevel.
	var inner_rect := Rect2(Vector2(cs, cs), Vector2(board.width - 2, board.height - 2) * cs)
	board.draw_rect(inner_rect, GameConfig.COLOR_BORDER_EDGE, false, 2.5)
	board.draw_rect(Rect2(Vector2(-2, -2), total_px + Vector2(4, 4)), GameConfig.COLOR_BORDER_DARK, false, 2.0)

func draw_pinstripe_border_cell(rect: Rect2, vertical_stripes: bool) -> void:
	board.draw_rect(rect, GameConfig.COLOR_BORDER_LIGHT)
	var spacing := 8.0
	var col := GameConfig.COLOR_BORDER_GREEN
	# Stripes are positioned relative to THIS cell (not a global grid) so the
	# wall wave-shake offset visibly ripples the pinstripes along the wall.
	if vertical_stripes:
		var x := rect.position.x + spacing * 0.5
		while x < rect.end.x - 1.0:
			board.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), col, 3.2, false)
			x += spacing
	else:
		var y := rect.position.y + spacing * 0.5
		while y < rect.end.y - 1.0:
			board.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), col, 3.2, false)
			y += spacing
