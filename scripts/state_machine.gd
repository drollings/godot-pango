class_name StateMachine
extends Node

## Reusable finite state machine — mirrors the reference project's FSM contract:
## - State children auto-register in `_ready` keyed by `name.to_snake_case()`.
## - Owner calls `initialize(start_key)` explicitly once references are wired.
## - `self_driven = true` ticks in `_physics_process`; `false` lets the owner
##   call `tick(delta)` on its own deterministic clock.
##
## Transitions validate before any field mutation (FSMPolicy). Requests made
## reentrantly during enter/exit are deferred into one FIFO queue and drained
## iteratively with a finite cap, so a state cycle terminates instead of
## recursing. `initialize` is bootstrap only and emits no transition signal.

signal state_changed(current_state: State)


class FSMRequest:
	extends RefCounted
	enum Kind { TRANSITION, RESTART }
	var kind: int = Kind.TRANSITION
	var key: StringName = &""


var states_map: Dictionary = {}
var current_state: State = null
var current_key: StringName = &""
var previous_key: StringName = &""
var self_driven: bool = true
var _active: bool = false
var _draining_transitions: bool = false
var _deferred_requests: Array[FSMRequest] = []
var _overflow_reported_this_drain: bool = false


func _ready() -> void:
	for child in get_children():
		if child is State:
			child.state_machine = self
			if not child.finished.is_connected(_change_state):
				child.finished.connect(_change_state)
			states_map[StringName(String(child.name).to_snake_case())] = child


func initialize(start_key: StringName) -> void:
	if not states_map.has(start_key):
		push_warning("StateMachine.initialize: unknown start key '%s'" % start_key)
		return
	_deferred_requests.clear()
	_draining_transitions = false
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
	if not _active:
		return
	if current_state:
		current_state.update(delta)
		current_state.physics_update(delta)


## Subclass hook run before a validated transition commits. Base is a no-op.
func _before_valid_transition(_to_key: StringName) -> void:
	pass


## Subclass hook run before a restart of the current state commits.
func _before_restart_current() -> void:
	pass


func transition_to(state_name: StringName) -> void:
	try_transition_to(state_name)


func _change_state(state_name: StringName) -> void:
	try_transition_to(state_name)


func try_transition_to(state_name: StringName) -> bool:
	if _draining_transitions:
		var queued_result: int = FSMPolicy.validate_transition(_active, current_state != null, states_map.has(state_name), false)
		if queued_result != FSMPolicy.Result.OK:
			return false
		return _enqueue_request(FSMRequest.Kind.TRANSITION, state_name)
	var result: int = FSMPolicy.validate_transition(_active, current_state != null, states_map.has(state_name), state_name == current_key)
	if result != FSMPolicy.Result.OK:
		return false
	_draining_transitions = true
	_overflow_reported_this_drain = false
	_perform_validated_transition(state_name)
	_drain_deferred()
	_draining_transitions = false
	_deferred_requests.clear()
	return true


func restart_current_state() -> bool:
	var result: int = FSMPolicy.validate_restart(_active, current_state != null, states_map.has(current_key))
	if result != FSMPolicy.Result.OK:
		return false
	if _draining_transitions:
		return _enqueue_request(FSMRequest.Kind.RESTART, &"")
	_draining_transitions = true
	_overflow_reported_this_drain = false
	_perform_restart_current()
	_drain_deferred()
	_draining_transitions = false
	_deferred_requests.clear()
	return true


func _enqueue_request(kind: int, key: StringName) -> bool:
	if FSMPolicy.would_overflow(_deferred_requests.size()):
		_report_overflow()
		return false
	var request := FSMRequest.new()
	request.kind = kind
	request.key = key
	_deferred_requests.append(request)
	return true


func _report_overflow() -> void:
	if _overflow_reported_this_drain:
		return
	_overflow_reported_this_drain = true
	push_warning("StateMachine: deferred transition queue overflow; excess requests dropped")


func _drain_deferred() -> void:
	var nested_commits: int = 0
	while not _deferred_requests.is_empty():
		nested_commits += 1
		if nested_commits > FSMPolicy.MAX_DEFERRED_TRANSITIONS:
			_report_overflow()
			_deferred_requests.clear()
			break
		var request: FSMRequest = _deferred_requests.pop_front()
		if request.kind == FSMRequest.Kind.RESTART:
			if FSMPolicy.validate_restart(_active, current_state != null, states_map.has(current_key)) == FSMPolicy.Result.OK:
				_perform_restart_current()
		else:
			var result: int = FSMPolicy.validate_transition(_active, current_state != null, states_map.has(request.key), request.key == current_key)
			if result == FSMPolicy.Result.OK:
				_perform_validated_transition(request.key)


func _perform_validated_transition(to_key: StringName) -> void:
	_before_valid_transition(to_key)
	previous_key = current_key
	current_state.exit()
	current_state = states_map[to_key]
	current_key = to_key
	current_state.enter()
	state_changed.emit(current_state)


func _perform_restart_current() -> void:
	_before_restart_current()
	current_state.exit()
	current_state.enter()
	state_changed.emit(current_state)


func _physics_process(delta: float) -> void:
	if _active and self_driven and current_state:
		tick(delta)
