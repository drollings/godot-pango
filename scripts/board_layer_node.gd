class_name BoardLayerNode
extends Node2D

## One board presentation layer. The static layer optionally includes
## walls (excluded while a wall shake is active, when the shake layer
## draws every wall cell with current offsets).

enum LayerMode { STATIC_BOARD, ACTIVE_WALL_SHAKE, BORDER_OUTLINES }

const WALL_SHAKE_LAYER_MODE: String = "all_walls_dynamic"

var presentation: GridPresentation = null
var draw_mode: int = LayerMode.STATIC_BOARD
var include_walls: bool = true


func configure(p_presentation: GridPresentation, p_mode: int) -> void:
	presentation = p_presentation
	draw_mode = p_mode


func _draw() -> void:
	if presentation == null:
		return
	match draw_mode:
		LayerMode.STATIC_BOARD:
			presentation.draw_floor_grid_and_hatches()
			if include_walls:
				presentation.draw_all_walls_static()
		LayerMode.ACTIVE_WALL_SHAKE:
			presentation.draw_walls_shaken()
		LayerMode.BORDER_OUTLINES:
			presentation.draw_border_outlines()
