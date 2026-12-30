extends Node

## GraphicsSettings — autoload singleton for window mode & resolution.
## Applies immediately and persists to user://graphics.cfg.
## Defaults to a crisp 1280x960 windowed arcade frame.

signal settings_changed

enum WindowMode { WINDOWED, BORDERLESS, FULLSCREEN }

var window_mode: int = WindowMode.WINDOWED
var resolution_x: int = 1280
var resolution_y: int = 960

const COMMON_WIDTHS := [960, 1024, 1280, 1440, 1600, 1920, 2560]
const COMMON_HEIGHTS := [720, 768, 900, 960, 1080, 1200, 1440]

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
		WindowMode.WINDOWED: return "Windowed"
		WindowMode.BORDERLESS: return "Borderless"
		WindowMode.FULLSCREEN: return "Fullscreen"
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

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://graphics.cfg") == OK:
		window_mode = int(cfg.get_value("graphics", "window_mode", WindowMode.WINDOWED))
		resolution_x = int(cfg.get_value("graphics", "resolution_x", 1280))
		resolution_y = int(cfg.get_value("graphics", "resolution_y", 960))
		# Windowed default if file came from another game/profile with odd size:
		if resolution_x < 640 or resolution_y < 480:
			resolution_x = 1280
			resolution_y = 960

func _save_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "window_mode", window_mode)
	cfg.set_value("graphics", "resolution_x", resolution_x)
	cfg.set_value("graphics", "resolution_y", resolution_y)
	cfg.save("user://graphics.cfg")
