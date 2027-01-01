class_name RunStatePort
extends RefCounted

## Typed run-state role port. Base defaults are safe no-ops/sentinels;
## concrete autoload adapters override every method.

signal score_changed(new_score: int)
signal high_score_changed(new_high_score: int)
signal lives_changed(new_lives: int)
signal round_changed(new_round: int)
signal extra_life_awarded(new_lives: int)
signal screen_shake_requested(intensity: float)
signal hit_stop_requested(duration: float)
signal player_destroyed
signal game_state_changed(state_name: StringName)
signal diamond_bonus_awarded(points: int)
signal debug_hud_changed(enabled: bool)


func has_run_state() -> bool:
	return false


func add_score(_points: int) -> void:
	pass


func get_score() -> int:
	return 0


func get_high_score() -> int:
	return 0


func get_high_score_at_run_start() -> int:
	return 0


func get_lives() -> int:
	return 0


func get_current_round() -> int:
	return 1


func get_game_state() -> StringName:
	return &"title"


func get_total_enemies_crushed() -> int:
	return 0


func get_best_chain_run() -> int:
	return 0


func get_diamond_bonuses_run() -> int:
	return 0


func record_enemy_crushed(_chain: int) -> void:
	pass


func record_diamond_bonus(_points: int = 0) -> void:
	pass


func get_last_round_summary() -> Dictionary:
	return {}


func get_extra_life_progress() -> float:
	return 0.0


func get_seed_base() -> int:
	return 0


func is_debug_hud() -> bool:
	return false


func set_debug_hud(_value: bool) -> void:
	pass


func toggle_debug_hud() -> bool:
	return false


func lose_life() -> int:
	return -1


func game_over() -> void:
	pass


func round_clear(_summary: Dictionary) -> void:
	pass


func reset_game(_reset_round: bool = true) -> void:
	pass


func start_playing() -> void:
	pass


func next_round() -> int:
	return get_current_round()


func go_to_title() -> void:
	pass


func toggle_pause() -> void:
	pass


func set_lives(_value: int) -> void:
	pass


func request_shake(_intensity: float) -> void:
	pass


func request_hit_stop(_duration: float) -> void:
	pass


func is_fsm_active() -> bool:
	return false


func tick_fsm(_delta: float) -> void:
	pass
