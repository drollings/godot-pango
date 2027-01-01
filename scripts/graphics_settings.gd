extends Node

## GraphicsSettings — autoload singleton for window mode & resolution.
## Applies immediately and persists into the unified OS config JSON graphics
## section (additive under schema version 1). Legacy user://graphics.cfg is
## read once for migration and never rewritten. Defaults to 1280x960 windowed.

signal settings_changed

enum WindowMode { WINDOWED, BORDERLESS, FULLSCREEN }

const DEFAULT_WINDOW_MODE := ConfigPayloadSchema.DEFAULT_GRAPHICS_WINDOW_MODE
const DEFAULT_RESOLUTION_X := ConfigPayloadSchema.DEFAULT_GRAPHICS_RESOLUTION_X
const DEFAULT_RESOLUTION_Y := ConfigPayloadSchema.DEFAULT_GRAPHICS_RESOLUTION_Y
const MIN_RESOLUTION_X := ConfigPayloadSchema.MIN_RESOLUTION_DIMENSION
const MIN_RESOLUTION_Y := 480
const LEGACY_GRAPHICS_PATH := "user://graphics.cfg"

var window_mode: int = DEFAULT_WINDOW_MODE
var resolution_x: int = DEFAULT_RESOLUTION_X
var resolution_y: int = DEFAULT_RESOLUTION_Y
var _persistence: GameConfigPersistence = null


func _get_persistence() -> GameConfigPersistence:
	if _persistence == null:
		_persistence = GameConfigPersistence.new(GameConfigPersistence.default_config_path())
	return _persistence


func _ready() -> void:
	_load_settings()
	apply_settings()


func apply_settings() -> void:
	if DisplayServer.get_name() != "headless":
		_apply_window()
	settings_changed.emit()
	_save_settings()


func _apply_window() -> void:
	match window_mode:
		WindowMode.FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		WindowMode.BORDERLESS:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			DisplayServer.window_set_size(Vector2i(resolution_x, resolution_y))
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_size(Vector2i(resolution_x, resolution_y))


func get_window_mode_name() -> String:
	match window_mode:
		WindowMode.WINDOWED:
			return "Windowed"
		WindowMode.BORDERLESS:
			return "Borderless"
		WindowMode.FULLSCREEN:
			return "Fullscreen"
	return "Windowed"


func cycle_window_mode() -> void:
	window_mode = (window_mode + 1) % 3
	apply_settings()


func toggle_fullscreen() -> void:
	if window_mode == WindowMode.FULLSCREEN:
		window_mode = WindowMode.WINDOWED
	else:
		window_mode = WindowMode.FULLSCREEN
	apply_settings()


func _sanitize_mode(value: int) -> int:
	if value < WindowMode.WINDOWED or value > WindowMode.FULLSCREEN:
		return DEFAULT_WINDOW_MODE
	return value


func _sanitize_resolution(x: int, y: int) -> Vector2i:
	if x < MIN_RESOLUTION_X or y < MIN_RESOLUTION_Y:
		return Vector2i(DEFAULT_RESOLUTION_X, DEFAULT_RESOLUTION_Y)
	return Vector2i(x, y)


func _apply_graphics_values(mode: int, x: int, y: int) -> void:
	window_mode = _sanitize_mode(mode)
	var res := _sanitize_resolution(x, y)
	resolution_x = res.x
	resolution_y = res.y


func _load_settings() -> void:
	var persistence := _get_persistence()
	var result := persistence.read_result()
	if result.is_protected():
		_apply_graphics_values(DEFAULT_WINDOW_MODE, DEFAULT_RESOLUTION_X, DEFAULT_RESOLUTION_Y)
		return
	var graphics_key := GameConfigPersistence.GRAPHICS_KEY
	if result.payload.has(graphics_key):
		var raw_graphics: Variant = result.payload[graphics_key]
		if raw_graphics is Dictionary:
			var graphics_values: Dictionary = ConfigPayloadSchema.decode_graphics_section(raw_graphics)
			_apply_graphics_values(int(graphics_values["window_mode"]), int(graphics_values["resolution_x"]), int(graphics_values["resolution_y"]))
			return
	# Legacy read-only migration when the unified JSON has no graphics section.
	var cfg := ConfigFile.new()
	if cfg.load(LEGACY_GRAPHICS_PATH) == OK:
		_apply_graphics_values(int(cfg.get_value("graphics", "window_mode", DEFAULT_WINDOW_MODE)), int(cfg.get_value("graphics", "resolution_x", DEFAULT_RESOLUTION_X)), int(cfg.get_value("graphics", "resolution_y", DEFAULT_RESOLUTION_Y)))
		return
	_apply_graphics_values(DEFAULT_WINDOW_MODE, DEFAULT_RESOLUTION_X, DEFAULT_RESOLUTION_Y)


func _save_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_persist_settings()


func _persist_settings() -> bool:
	return _get_persistence().update_payload(
		func(payload: Dictionary) -> void:
			var existing_gfx: Variant = payload[GameConfigPersistence.GRAPHICS_KEY] if payload.has(GameConfigPersistence.GRAPHICS_KEY) else null
			payload[GameConfigPersistence.GRAPHICS_KEY] = (
				ConfigPayloadSchema
				. merge_graphics(
					existing_gfx,
					{
						"window_mode": window_mode,
						"resolution_x": resolution_x,
						"resolution_y": resolution_y,
					}
				)
			)
	)
