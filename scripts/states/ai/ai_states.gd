class_name AIStates
extends RefCounted

## Single source of truth for enemy AI state identity, ordering, and scripts.
## Enemy.State aliases this enum; StateMachine keys are derived from it.

enum State { SPAWNING, PATROL, CHASE, STUNNED }

const SCRIPTS: Dictionary = {
	State.SPAWNING: preload("res://scripts/states/ai/spawning_state.gd"),
	State.PATROL: preload("res://scripts/states/ai/patrol_state.gd"),
	State.CHASE: preload("res://scripts/states/ai/chase_state.gd"),
	State.STUNNED: preload("res://scripts/states/ai/stunned_state.gd"),
}

static func order() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in State.keys():
		out.append(StringName(String(key).to_snake_case()))
	return out

static func key_for(state_value: int) -> StringName:
	var keys := State.keys()
	if state_value < 0 or state_value >= keys.size():
		return &""
	return StringName(String(keys[state_value]).to_snake_case())

static func enum_for(key: StringName) -> int:
	var keys := State.keys()
	for i in range(keys.size()):
		if StringName(String(keys[i]).to_snake_case()) == key:
			return i
	return -1

static func script_for(key: StringName) -> GDScript:
	return script_for_value(enum_for(key))

static func script_for_value(state_value: int) -> GDScript:
	if not SCRIPTS.has(state_value):
		return null
	return SCRIPTS[state_value] as GDScript
