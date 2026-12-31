extends EnemyAIState

var _aggro_check_accum: float = 0.0


func enter() -> void:
	_aggro_check_accum = 0.0
	var fsm := state_machine as AIStateMachine
	fsm.can_move = true
	fsm.speed_mult = 1.0
	fsm.steering_mode = &"patrol"
	fsm.min_state_time = 0.45
	var e: BeeActor = fsm.ai_controller
	if e != null and e.config != null:
		e.patrol_duration = e.rng.randf_range(e.config.patrol_duration_min, e.config.patrol_duration_max)


func update(delta: float) -> void:
	var fsm := state_machine as AIStateMachine
	var e: BeeActor = fsm.ai_controller
	if e == null or e.dead or e.config == null:
		return
	if not fsm.can_transition():
		return
	if fsm.state_elapsed >= e.patrol_duration:
		finished.emit(AIStates.key_for(AIStates.State.CHASE))
		return
	_aggro_check_accum += delta
	if _aggro_check_accum >= 0.5:
		_aggro_check_accum = 0.0
		if e.proximity_aggro_roll():
			finished.emit(AIStates.key_for(AIStates.State.CHASE))


func time_left(t: EnemyStateTiming) -> float:
	return maxf(0.0, t.patrol_duration - t.elapsed)


func is_hostile() -> bool:
	return true
