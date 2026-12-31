extends EnemyAIState


func enter() -> void:
	var fsm := state_machine as AIStateMachine
	fsm.can_move = true
	fsm.steering_mode = &"chase"
	fsm.min_state_time = 0.8
	var e: BeeActor = fsm.ai_controller
	if e != null and e.config != null:
		fsm.speed_mult = e.config.enemy_chase_speed_mult
		e.chase_duration_total = e.config.chase_duration


func update(_delta: float) -> void:
	var fsm := state_machine as AIStateMachine
	var e: BeeActor = fsm.ai_controller
	if e == null or e.dead:
		return
	if fsm.can_transition() and fsm.state_elapsed >= e.chase_duration_total:
		finished.emit(AIStates.key_for(AIStates.State.PATROL))


func time_left(t: EnemyStateTiming) -> float:
	return maxf(0.0, t.chase_duration_total - t.elapsed)


func is_hostile() -> bool:
	return true
