class_name AIStateMachine
extends StateMachine

## Enemy grid-AI FSM — mirrors the reference project's AIStateMachine pattern:
## self_driven = false; the Enemy controller ticks it inside step_sim(dt).
## States govern mode timers & transitions; they never move the entity directly.

var ai_controller: BeeActor = null
var state_registry: AIStates = null

var speed_mult: float = 1.0
var steering_mode: StringName = &"patrol"
var can_move: bool = true
var state_elapsed: float = 0.0
var min_state_time: float = 0.0


func _init() -> void:
	self_driven = false


func set_ai_controller(controller: BeeActor) -> void:
	ai_controller = controller


func can_transition() -> bool:
	return state_elapsed >= min_state_time


func _reset_mode_fields() -> void:
	state_elapsed = 0.0
	min_state_time = 0.0
	speed_mult = 1.0
	steering_mode = &"patrol"
	can_move = true


func _before_valid_transition(_to_key: StringName) -> void:
	_reset_mode_fields()


func _before_restart_current() -> void:
	_reset_mode_fields()


func tick(delta: float) -> void:
	if not _active:
		return
	state_elapsed += delta
	super.tick(delta)
