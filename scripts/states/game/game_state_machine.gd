class_name GameStateMachine
extends StateMachine

signal game_state_changed(state_name: StringName)


func _init() -> void:
	self_driven = false
	state_changed.connect(_on_base_state_changed)


func _on_base_state_changed(_state: State) -> void:
	game_state_changed.emit(current_key)
