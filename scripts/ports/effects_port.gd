class_name EffectsPort
extends RefCounted

## Typed effects role port.


func spawn_block_shatter(_pos: Vector2, _big: bool = false) -> void:
	pass


func spawn_crush_burst(_pos: Vector2, _col: Color, _chain: int = 1) -> void:
	pass


func spawn_diamond_burst(_pos: Vector2) -> void:
	pass


func spawn_telegraph_ring(_pos: Vector2, _radius: float, _col: Color, _duration: float) -> void:
	pass


func spawn_sparkle_puff(_pos: Vector2, _col: Color = Color.WHITE) -> void:
	pass


func spawn_score_text(_world_pos: Vector2, _content: String, _col: Color, _size: int = 21) -> void:
	pass


func clear_effects() -> void:
	pass


func set_sim_frozen(_frozen: bool) -> void:
	pass
