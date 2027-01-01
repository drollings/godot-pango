class_name AIStates
extends RefCounted

## Single source of truth for enemy AI state identity, ordering, and scripts.
## Enemy.State aliases this enum; StateMachine keys are derived from it.
## Instance registries (shared() default, with_builtins() isolated) hold the
## specs; shared-default static accessors delegate to the shared instance.

enum State { SPAWNING, PATROL, CHASE, STUNNED }

const SCRIPTS: Dictionary = {
	State.SPAWNING: preload("res://scripts/states/ai/spawning_state.gd"),
	State.PATROL: preload("res://scripts/states/ai/patrol_state.gd"),
	State.CHASE: preload("res://scripts/states/ai/chase_state.gd"),
	State.STUNNED: preload("res://scripts/states/ai/stunned_state.gd"),
}

const DEBUG_LABELS: Array[String] = ["SPAWN", "PATROL", "CHASE", "STUN"]

var _specs: Array[AIStateSpec] = []
var _by_key: Dictionary = {}
var _by_value: Dictionary = {}
var _is_shared: bool = false

static var _shared: AIStates = null


static func shared() -> AIStates:
	if _shared == null:
		_shared = AIStates.new()
		_shared._is_shared = true
		_shared._build_builtins()
	return _shared


static func with_builtins() -> AIStates:
	var registry := AIStates.new()
	registry._build_builtins()
	return registry


func _build_builtins() -> void:
	_specs.clear()
	_by_key.clear()
	_by_value.clear()
	var keys := State.keys()
	for i in range(keys.size()):
		var enum_name: String = String(keys[i])
		var key := StringName(enum_name.to_snake_case())
		var spec := (
			AIStateSpec
			. new(
				key,
				i,
				SCRIPTS[i] as GDScript,
				enum_name.capitalize(),
				enum_name,
				DEBUG_LABELS[i] if i < DEBUG_LABELS.size() else enum_name,
			)
		)
		_append_spec(spec)


func _append_spec(spec: AIStateSpec) -> void:
	_specs.append(spec)
	_by_key[spec.key] = spec
	_by_value[spec.enum_value] = spec


func validate_registry() -> String:
	var seen_keys: Dictionary = {}
	var seen_values: Dictionary = {}
	for spec in _specs:
		if spec.key == &"" or seen_keys.has(spec.key):
			return "AIStates registry duplicate or empty key '%s'" % String(spec.key)
		seen_keys[spec.key] = true
		if spec.enum_value < 0 or seen_values.has(spec.enum_value):
			return "AIStates registry duplicate or invalid enum value %d" % spec.enum_value
		seen_values[spec.enum_value] = true
		if spec.state_script == null:
			return "AIStates registry state '%s' has no script" % String(spec.key)
		if spec.display_name.is_empty() or spec.debug_label.is_empty() or spec.node_name.is_empty():
			return "AIStates registry state '%s' has empty display metadata" % String(spec.key)
	return ""


func register_spec(spec: AIStateSpec) -> bool:
	if _is_shared or spec == null:
		return false
	if spec.key == &"" or _by_key.has(spec.key):
		return false
	if spec.enum_value < 0 or _by_value.has(spec.enum_value):
		return false
	if spec.state_script == null or not spec.state_script.can_instantiate():
		return false
	if spec.display_name.is_empty():
		spec.display_name = String(spec.key).to_upper()
	if spec.debug_label.is_empty():
		spec.debug_label = spec.display_name
	if spec.node_name.is_empty():
		spec.node_name = String(spec.key).capitalize()
	var probe: Object = spec.state_script.new()
	var valid: bool = probe is EnemyAIState
	probe.free()
	if not valid:
		return false
	_append_spec(spec)
	return true


func order_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for spec in _specs:
		out.append(spec.key)
	return out


func enum_for_key(key: StringName) -> int:
	var spec: AIStateSpec = spec_for_key(key)
	return spec.enum_value if spec != null else -1


func key_for_enum(value: int) -> StringName:
	var spec: AIStateSpec = spec_for_enum(value)
	return spec.key if spec != null else &""


func script_for_key(key: StringName) -> GDScript:
	var spec: AIStateSpec = spec_for_key(key)
	return spec.state_script if spec != null else null


func script_for_enum(value: int) -> GDScript:
	var spec: AIStateSpec = spec_for_enum(value)
	return spec.state_script if spec != null else null


func spec_for_key(key: StringName) -> AIStateSpec:
	if not _by_key.has(key):
		return null
	return _by_key[key] as AIStateSpec


func spec_for_enum(value: int) -> AIStateSpec:
	if not _by_value.has(value):
		return null
	return _by_value[value] as AIStateSpec


static func order() -> Array[StringName]:
	return shared().order_keys()


static func key_for(state_value: int) -> StringName:
	return shared().key_for_enum(state_value)


static func enum_for(key: StringName) -> int:
	return shared().enum_for_key(key)


static func script_for(key: StringName) -> GDScript:
	return shared().script_for_key(key)
