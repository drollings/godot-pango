class_name OverlayBinding
extends RefCounted

## Typed mapping from an overlay signal name to a Main flow action.

enum Action {
	START_GAME,
	RESUME_GAME,
	RESTART_GAME,
	NEXT_ROUND,
	BACK_TO_TITLE,
}

var signal_name: StringName = &""
var action: int = Action.START_GAME


func _init(p_signal_name: StringName = &"", p_action: int = Action.START_GAME) -> void:
	signal_name = p_signal_name
	action = p_action


static func create(p_signal_name: StringName, p_action: int) -> OverlayBinding:
	return OverlayBinding.new(p_signal_name, p_action)
