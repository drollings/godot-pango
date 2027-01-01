extends Node2D

## Warm arcade cabinet backdrop (deep warm black with soft amber glow and olive dots).


func _ready() -> void:
	z_index = -20
	queue_redraw()


func _draw() -> void:
	var sz := GameTuning.DESIGN_SIZE
	draw_rect(Rect2(Vector2.ZERO, sz), GamePalette.COLOR_BG)

	# Warm amber ambient glow behind the arena.
	var center := GameTuning.DESIGN_SIZE * 0.5
	for i in range(10, 0, -1):
		var r := float(i) * 95.0
		var col := GamePalette.COLOR_BG_GLOW
		col.a = 0.012 * (11.0 - float(i)) * 0.45
		draw_circle(center, r, col)

	# Subtle warm olive pin-dot matrix in side margins.
	for y in range(76, 920, 24):
		for x in range(8, 272, 24):
			draw_rect(Rect2(Vector2(x, y), Vector2(2, 2)), GamePalette.COLOR_BG_OLIVE_DOT)
		for x in range(1012, 1276, 24):
			draw_rect(Rect2(Vector2(x, y), Vector2(2, 2)), GamePalette.COLOR_BG_OLIVE_DOT)
