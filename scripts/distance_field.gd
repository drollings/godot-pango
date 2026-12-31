class_name DistanceField
extends RefCounted

## Flat BFS result storage: packed distances plus discovery order so the
## legacy Dictionary materialization preserves BFS key insertion order.
## Each compute allocates fresh arrays (snapshot semantics for holders).

var dist: PackedInt32Array = PackedInt32Array()
var discovery_order: PackedInt32Array = PackedInt32Array()
var width: int = 0
var version: int = -1
var reference_cell: Vector2i = Vector2i(-99, -99)
var pass_hatch: bool = false
var _dict_materialized: bool = false
var _dict: Dictionary = {}


func clear_values() -> void:
	_dict.clear()
	_dict_materialized = false


func distance_at(cell: Vector2i) -> int:
	if width <= 0:
		return -1
	var idx: int = cell.y * width + cell.x
	if idx < 0 or idx >= dist.size():
		return -1
	return dist[idx]


func to_dictionary() -> Dictionary:
	if _dict_materialized:
		return _dict
	var out: Dictionary = {}
	for idx in discovery_order:
		@warning_ignore("integer_division")
		out[Vector2i(idx % width, idx / width)] = dist[idx]
	_dict = out
	_dict_materialized = true
	return _dict
