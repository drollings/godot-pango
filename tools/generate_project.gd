extends SceneTree

## Dev tool: regenerates project.godot input/autoload/render settings and
## default_bus_layout.tres deterministically. Run once or after changing bindings:
##   godot --headless --path . --script res://tools/generate_project.gd

func _initialize() -> void:
	ProjectSettings.set_setting("application/config/name", "Pango")
	ProjectSettings.set_setting("application/config/description", "Pango — warm retro block-maze arcade remake in Godot 4")
	ProjectSettings.set_setting("application/run/main_scene", "res://scenes/main.tscn")
	ProjectSettings.set_setting("application/config/features", PackedStringArray(["4.7", "GL Compatibility"]))
	ProjectSettings.set_setting("application/config/icon", "res://icon.svg")

	ProjectSettings.set_setting("autoload/DLog", "*res://scripts/dlog.gd")
	ProjectSettings.set_setting("autoload/GameManager", "*res://scripts/game_manager.gd")
	ProjectSettings.set_setting("autoload/SoundManager", "*res://scripts/sound_manager.gd")
	ProjectSettings.set_setting("autoload/SvgManager", "*res://scripts/svg_manager.gd")
	ProjectSettings.set_setting("autoload/EffectManager", "*res://scripts/effect_manager.gd")
	ProjectSettings.set_setting("autoload/GraphicsSettings", "*res://scripts/graphics_settings.gd")

	ProjectSettings.set_setting("audio/buses/default_bus_layout", "res://default_bus_layout.tres")

	ProjectSettings.set_setting("display/window/size/viewport_width", 1280)
	ProjectSettings.set_setting("display/window/size/viewport_height", 960)
	ProjectSettings.set_setting("display/window/size/window_width_override", 1280)
	ProjectSettings.set_setting("display/window/size/window_height_override", 960)
	ProjectSettings.set_setting("display/window/size/mode", 0)
	ProjectSettings.set_setting("display/window/stretch/mode", "canvas_items")
	ProjectSettings.set_setting("display/window/stretch/aspect", "keep")

	ProjectSettings.set_setting("rendering/textures/canvas_textures/default_texture_filter", 0)
	ProjectSettings.set_setting("rendering/renderer/rendering_method", "gl_compatibility")
	ProjectSettings.set_setting("rendering/renderer/rendering_method.mobile", "gl_compatibility")
	ProjectSettings.set_setting("rendering/environment/defaults/default_clear_color", Color(0.016, 0.027, 0.05, 1.0))
	ProjectSettings.set_setting("rendering/anti_aliasing/2d/use_aa_2d", true)
	ProjectSettings.set_setting("physics/2d/default_gravity", 400.0)
	ProjectSettings.set_setting("debug/gdscript/warnings/inference_on_variant", 1)

	var actions := [
		"move_up", "move_down", "move_left", "move_right",
		"action_peck", "action_kick", "action_shove", "pause", "restart",
		"pull_up", "pull_down", "throttle_up", "throttle_down", "fire", "bomb",
	]
	for action in actions:
		var evs: Array = []
		for e in GameManagerDefaultEvents.default_events(action):
			e.device = -1
			evs.append(e)
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.35, "events": evs})

	ProjectSettings.save_custom("res://project.godot")
	print("Saved res://project.godot with input map & settings.")

	# Build audio bus layout with Master -> SFX, Music.
	while AudioServer.bus_count > 1:
		AudioServer.remove_bus(AudioServer.bus_count - 1)
	AudioServer.add_bus()
	AudioServer.set_bus_name(1, "SFX")
	AudioServer.set_bus_send(1, "Master")
	AudioServer.add_bus()
	AudioServer.set_bus_name(2, "Music")
	AudioServer.set_bus_send(2, "Master")
	var layout := AudioServer.generate_bus_layout()
	ResourceSaver.save(layout, "res://default_bus_layout.tres")
	print("Saved res://default_bus_layout.tres (SFX, Music).")
	quit(0)


class GameManagerDefaultEvents:
	static func _k(physical: Key) -> InputEventKey:
		var e := InputEventKey.new()
		e.physical_keycode = physical
		return e

	static func _b(btn: JoyButton) -> InputEventJoypadButton:
		var e := InputEventJoypadButton.new()
		e.button_index = btn
		return e

	static func _a(axis: JoyAxis, v: float) -> InputEventJoypadMotion:
		var e := InputEventJoypadMotion.new()
		e.axis = axis
		e.axis_value = v
		return e

	static func default_events(action: String) -> Array:
		match action:
			"move_up":
				return [_k(KEY_UP), _k(KEY_W), _b(JOY_BUTTON_DPAD_UP), _a(JOY_AXIS_LEFT_Y, -1.0)]
			"move_down":
				return [_k(KEY_DOWN), _k(KEY_S), _b(JOY_BUTTON_DPAD_DOWN), _a(JOY_AXIS_LEFT_Y, 1.0)]
			"move_left":
				return [_k(KEY_LEFT), _k(KEY_A), _b(JOY_BUTTON_DPAD_LEFT), _a(JOY_AXIS_LEFT_X, -1.0)]
			"move_right":
				return [_k(KEY_RIGHT), _k(KEY_D), _b(JOY_BUTTON_DPAD_RIGHT), _a(JOY_AXIS_LEFT_X, 1.0)]
			"action_peck", "action_kick", "action_shove":
				return [_k(KEY_SPACE), _k(KEY_Z), _k(KEY_X), _b(JOY_BUTTON_A), _b(JOY_BUTTON_X)]
			"pause":
				return [_k(KEY_P), _k(KEY_ESCAPE), _b(JOY_BUTTON_START)]
			"restart":
				return [_k(KEY_R)]
			"pull_up":
				return [_k(KEY_COMMA)]
			"pull_down":
				return [_k(KEY_SLASH)]
			"throttle_up":
				return [_k(KEY_X)]
			"throttle_down":
				return [_k(KEY_Z)]
			"fire":
				return [_k(KEY_SPACE), _b(JOY_BUTTON_A)]
			"bomb":
				return [_k(KEY_B)]
		return []
