class_name SpawnTarget
extends RefCounted

## Typed result of reinforcement spawn-cell selection.

var cell: Vector2i = Vector2i(-1, -1)
var block: Block = null


func _init(p_cell: Vector2i = Vector2i(-1, -1), p_block: Block = null) -> void:
	cell = p_cell
	block = p_block
