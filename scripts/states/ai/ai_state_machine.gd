class_name AIStateMachine
extends StateMachine

## Enemy grid-AI FSM — mirrors the reference project's AIStateMachine pattern:
## self_driven = false; the Enemy controller ticks it inside step_sim(dt).
## States govern mode timers & transitions; they never move the entity directly.

var ai_controller: Node = null

var speed_mult: float = 1.0
var steering_mode: StringName = &"patrol"
var can_move: bool = true
var state_elapsed: float = 0.0
var min_state_time: float = 0.0

const STATE_ORDER: Array[StringName] = [&"spawning", &"patrol", &"chase", &"stunned"]

func _init() -> void:
	self_driven = false

func set_ai_controller(controller: Node) -> void:
	ai_controller = controller

func can_transition() -> bool:
	return state_elapsed >= min_state_time

func _change_state(state_name: StringName) -> void:
	if not _active:
		return
	if not current_state:
		return
	if state_name == current_key:
		return
	if not states_map.has(state_name):
		push_warning("AIStateMachine._change_state: unknown state '%s'" % state_name)
		return
	previous_key = current_key
	current_state.exit()
	current_state = states_map[state_name]
	current_key = state_name
	state_elapsed = 0.0
	min_state_time = 0.0
	speed_mult = 1.0
	steering_mode = &"patrol"
	can_move = true
	current_state.enter()
	state_changed.emit(current_state)

func tick(delta: float) -> void:
	state_elapsed += delta
	super.tick(delta)

func get_ai_state_enum() -> int:
	return STATE_ORDER.find(current_key)
