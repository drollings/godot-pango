class_name GameManagerRunPort
extends RunStatePort

## Concrete run port over the typed GameManager script (direct calls,
## one-time signal forwarding at construction).

const ManagerScript = preload("res://scripts/game_manager.gd")

var manager: ManagerScript = null


func _init(p_manager: ManagerScript = null) -> void:
	manager = p_manager
	if manager == null:
		return
	manager.score_changed.connect(func(v: int) -> void: score_changed.emit(v))
	manager.high_score_changed.connect(func(v: int) -> void: high_score_changed.emit(v))
	manager.lives_changed.connect(func(v: int) -> void: lives_changed.emit(v))
	manager.round_changed.connect(func(v: int) -> void: round_changed.emit(v))
	manager.extra_life_awarded.connect(func(v: int) -> void: extra_life_awarded.emit(v))
	manager.screen_shake_requested.connect(func(v: float) -> void: screen_shake_requested.emit(v))
	manager.hit_stop_requested.connect(func(v: float) -> void: hit_stop_requested.emit(v))
	manager.player_destroyed.connect(func() -> void: player_destroyed.emit())
	manager.game_state_changed.connect(func(v: StringName) -> void: game_state_changed.emit(v))
	manager.diamond_bonus_awarded.connect(func(v: int) -> void: diamond_bonus_awarded.emit(v))
	manager.debug_hud_changed.connect(func(v: bool) -> void: debug_hud_changed.emit(v))


func has_run_state() -> bool:
	return manager != null


func add_score(points: int) -> void:
	if manager != null:
		manager.add_score(points)


func get_score() -> int:
	return manager.score if manager != null else 0


func get_high_score() -> int:
	return manager.high_score if manager != null else 0


func get_high_score_at_run_start() -> int:
	return manager.high_score_at_run_start if manager != null else 0


func get_lives() -> int:
	return manager.lives if manager != null else 0


func get_current_round() -> int:
	return manager.current_round if manager != null else 1


func get_game_state() -> StringName:
	return manager.game_state if manager != null else &"title"


func get_total_enemies_crushed() -> int:
	return manager.total_enemies_crushed if manager != null else 0


func get_best_chain_run() -> int:
	return manager.best_chain_run if manager != null else 0


func get_diamond_bonuses_run() -> int:
	return manager.diamond_bonuses_run if manager != null else 0


func record_enemy_crushed(chain: int) -> void:
	if manager != null:
		manager.total_enemies_crushed += 1
		manager.best_chain_run = maxi(manager.best_chain_run, chain)


func record_diamond_bonus(points: int = 0) -> void:
	if manager != null:
		manager.diamond_bonuses_run += 1
		if points > 0:
			manager.diamond_bonus_awarded.emit(points)


func get_last_round_summary() -> Dictionary:
	return manager.last_round_summary if manager != null else {}


func get_extra_life_progress() -> float:
	return manager.get_extra_life_progress() if manager != null else 0.0


func get_seed_base() -> int:
	return manager.seed_base if manager != null else 0


func is_debug_hud() -> bool:
	return manager.debug_hud if manager != null else false


func set_debug_hud(value: bool) -> void:
	if manager != null:
		manager.debug_hud = value


func toggle_debug_hud() -> bool:
	if manager == null:
		return false
	set_debug_hud(not manager.debug_hud)
	return manager.debug_hud


func lose_life() -> int:
	return manager.lose_life() if manager != null else -1


func game_over() -> void:
	if manager != null:
		manager.game_over()


func round_clear(summary: Dictionary) -> void:
	if manager != null:
		manager.round_clear(summary)


func reset_game(reset_round: bool = true) -> void:
	if manager != null:
		manager.reset_game(reset_round)


func start_playing() -> void:
	if manager != null:
		manager.start_playing()


func next_round() -> int:
	return manager.next_round() if manager != null else get_current_round()


func go_to_title() -> void:
	if manager != null:
		manager.go_to_title()


func toggle_pause() -> void:
	if manager != null:
		manager.toggle_pause()


func set_lives(value: int) -> void:
	if manager != null:
		manager.set_lives(value)


func request_shake(intensity: float) -> void:
	if manager != null:
		manager.request_screen_shake(intensity)


func request_hit_stop(duration: float) -> void:
	if manager != null:
		manager.request_hit_stop(duration)


func is_fsm_active() -> bool:
	return manager.game_fsm != null and manager.game_fsm.is_active() if manager != null else false


func tick_fsm(delta: float) -> void:
	if manager != null:
		manager.tick_game_fsm(delta)
