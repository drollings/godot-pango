extends State

func enter() -> void:
	var fsm := state_machine as AIStateMachine
	fsm.can_move = false
	fsm.speed_mult = 0.0
	fsm.steering_mode = &"spawning"
	var e = fsm.ai_controller
	if e != null:
		e.telegraph_total = maxf(0.05, e.telegraph_duration)

func update(_delta: float) -> void:
	var fsm := state_machine as AIStateMachine
	var e = fsm.ai_controller
	if e == null or e.dead:
		return
	var total: float = maxf(0.05, float(e.telegraph_total))
	if fsm.state_elapsed >= total:
		e.complete_spawn()
		var next_key: StringName = AIStates.key_for(AIStates.State.CHASE) if e.should_start_in_chase() else AIStates.key_for(AIStates.State.PATROL)
		finished.emit(next_key)
