class_name StateMachine
extends Node

## Reusable finite state machine — mirrors the reference project's FSM contract:
## - State children auto-register in `_ready` keyed by `name.to_snake_case()`.
## - Owner calls `initialize(start_key)` explicitly once references are wired.
## - `self_driven = true` ticks in `_physics_process`; `false` lets the owner
##   call `tick(delta)` on its own deterministic clock.

signal state_changed(current_state: State)

var states_map: Dictionary = {}
var current_state: State = null
var current_key: StringName = &""
var previous_key: StringName = &""
var self_driven: bool = true
var _active: bool = false

func _ready() -> void:
	for child in get_children():
		if child is State:
			child.state_machine = self
			if not child.finished.is_connected(_change_state):
				child.finished.connect(_change_state)
			states_map[String(child.name).to_snake_case()] = child
			states_map[StringName(String(child.name).to_snake_case())] = child

func initialize(start_key: StringName) -> void:
	if not states_map.has(start_key):
		push_warning("StateMachine.initialize: unknown start key '%s'" % start_key)
		return
	_active = true
	if current_state and current_state != states_map[start_key]:
		current_state.exit()
	current_state = states_map[start_key]
	current_key = start_key
	previous_key = &""
	current_state.enter()

func is_active() -> bool:
	return _active

func set_active(value: bool) -> void:
	_active = value

func tick(delta: float) -> void:
	if current_state:
		current_state.update(delta)
		current_state.physics_update(delta)

func transition_to(state_name: StringName) -> void:
	_change_state(state_name)

func _change_state(state_name: StringName) -> void:
	if not _active:
		return
	if not current_state:
		return
	if state_name == current_key:
		return
	if not states_map.has(state_name):
		push_warning("StateMachine._change_state: unknown state '%s'" % state_name)
		return
	previous_key = current_key
	current_state.exit()
	current_state = states_map[state_name]
	current_key = state_name
	current_state.enter()
	state_changed.emit(current_state)

func _physics_process(delta: float) -> void:
	if _active and self_driven and current_state:
		tick(delta)
