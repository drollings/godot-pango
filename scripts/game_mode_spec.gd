class_name GameModeSpec
extends RefCounted

## One game mode: FSM state script plus its overlay presentation.

var key: StringName = &""
var node_name: String = ""
var state_script: GDScript = null
var overlay_scene: PackedScene = null
var side_panels_visible: bool = false
var uses_round_summary: bool = false
var overlay_kind: StringName = &""


func _init(
	p_key: StringName = &"",
	p_node_name: String = "",
	p_state_script: GDScript = null,
	p_overlay_scene: PackedScene = null,
	p_side_panels_visible: bool = false,
	p_uses_round_summary: bool = false,
	p_overlay_kind: StringName = &"",
) -> void:
	key = p_key
	node_name = p_node_name
	state_script = p_state_script
	overlay_scene = p_overlay_scene
	side_panels_visible = p_side_panels_visible
	uses_round_summary = p_uses_round_summary
	overlay_kind = p_overlay_kind if p_overlay_kind != &"" else p_key
