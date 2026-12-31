class_name EffectManagerEffectsPort
extends EffectsPort

## Concrete effects port over the typed EffectManager script.

const EffectsScript = preload("res://scripts/effect_manager.gd")

var effects: EffectsScript = null


func _init(p_effects: EffectsScript = null) -> void:
	effects = p_effects


func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
	if effects != null:
		effects.spawn_block_shatter(pos, big)


func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
	if effects != null:
		effects.spawn_crush_burst(pos, col, chain)


func spawn_diamond_burst(pos: Vector2) -> void:
	if effects != null:
		effects.spawn_diamond_burst(pos)


func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
	if effects != null:
		effects.spawn_telegraph_ring(pos, radius, col, duration)


func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
	if effects != null:
		effects.spawn_sparkle_puff(pos, col)


func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
	if effects != null:
		effects.spawn_score_text(world_pos, content, col, size)


func clear_effects() -> void:
	if effects != null:
		effects.clear_all()


func set_sim_frozen(frozen: bool) -> void:
	if effects != null:
		effects.sim_frozen = frozen
