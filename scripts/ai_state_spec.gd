class_name AIStateSpec
extends RefCounted

## One AI state registration: identity, script, and display metadata.

var key: StringName = &""
var enum_value: int = -1
var state_script: GDScript = null
var node_name: String = ""
var display_name: String = ""
var debug_label: String = ""


func _init(
	p_key: StringName = &"",
	p_enum_value: int = -1,
	p_state_script: GDScript = null,
	p_node_name: String = "",
	p_display_name: String = "",
	p_debug_label: String = "",
) -> void:
	key = p_key
	enum_value = p_enum_value
	state_script = p_state_script
	node_name = p_node_name
	display_name = p_display_name
	debug_label = p_debug_label
