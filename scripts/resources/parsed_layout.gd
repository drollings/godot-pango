class_name ParsedLayout
extends RefCounted

## Typed canonical form of a LevelConfig ASCII layout.

var width: int = 0
var height: int = 0
var walls: PackedByteArray = PackedByteArray()
var block_cells: Array[Vector2i] = []
var diamond_cells: Array[Vector2i] = []
var hatch_cells: Array[Vector2i] = []
var player_spawn: Vector2i = Vector2i.ZERO
var enemy_spawns: Array[Vector2i] = []
var block_kinds: Dictionary = {}


func block_kind_at(cell: Vector2i, default_kind: int) -> int:
	if block_kinds.has(cell):
		return int(block_kinds[cell])
	return default_kind


func to_dictionary() -> Dictionary:
	return {
		"width": width,
		"height": height,
		"walls": walls,
		"block_cells": block_cells,
		"diamond_cells": diamond_cells,
		"hatch_cells": hatch_cells,
		"player_spawn": player_spawn,
		"enemy_spawns": enemy_spawns,
	}
