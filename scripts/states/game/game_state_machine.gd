class_name GameStateMachine
extends StateMachine

signal game_state_changed(state_name: String)

func _init() -> void:
	self_driven = false

func _change_state(state_name: StringName) -> void:
	super._change_state(state_name)
	if current_state and current_key == state_name:
		game_state_changed.emit(String(current_key))
