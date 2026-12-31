class_name GraphicsPlatformPort
extends GraphicsPort

## Concrete graphics port over the typed GraphicsSettings and SvgManager
## scripts.

const GraphicsScript = preload("res://scripts/graphics_settings.gd")
const SvgScript = preload("res://scripts/svg_manager.gd")

var graphics: GraphicsScript = null
var svg: SvgScript = null


func _init(p_graphics: GraphicsScript = null, p_svg: SvgScript = null) -> void:
	graphics = p_graphics
	svg = p_svg


func get_window_mode_name() -> String:
	return graphics.get_window_mode_name() if graphics != null else "Windowed"


func cycle_window_mode() -> void:
	if graphics != null:
		graphics.cycle_window_mode()


func toggle_fullscreen() -> void:
	if graphics != null:
		graphics.toggle_fullscreen()


func svg_texture(sprite_name: String) -> Texture2D:
	return svg.get_sprite(sprite_name) if svg != null else null
