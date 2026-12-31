class_name GraphicsPort
extends RefCounted

## Typed graphics/platform role port (window mode + sprite textures).


func get_window_mode_name() -> String:
	return "Windowed"


func cycle_window_mode() -> void:
	pass


func toggle_fullscreen() -> void:
	pass


func svg_texture(_sprite_name: String) -> Texture2D:
	return null
