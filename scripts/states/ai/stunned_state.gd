extends EnemyAIState


func enter() -> void:
	var fsm := state_machine as AIStateMachine
	fsm.can_move = false
	fsm.speed_mult = 0.0
	fsm.steering_mode = &"stunned"
	fsm.min_state_time = 0.0
	var e: BeeActor = fsm.ai_controller
	if e != null and e.config != null:
		e.stun_duration_total = (e.pending_stun_duration if e.pending_stun_duration > 0.0 else e.config.stun_duration)
		fsm.state_elapsed = 0.0
		e.pending_stun_duration = 0.0
		e.dig_timer = 0.0
		e.dig_target_cell = Vector2i(-1, -1)


func update(_delta: float) -> void:
	var fsm := state_machine as AIStateMachine
	var e: BeeActor = fsm.ai_controller
	if e == null or e.dead or e.config == null:
		return
	if fsm.state_elapsed >= e.stun_duration_total:
		e.stun_immunity_timer = e.config.stun_cooldown
		var next_key: StringName = AIStates.key_for(AIStates.State.CHASE) if e.should_start_in_chase() else AIStates.key_for(AIStates.State.PATROL)
		finished.emit(next_key)


func time_left(t: EnemyStateTiming) -> float:
	return maxf(0.0, t.stun_duration_total - t.elapsed)
