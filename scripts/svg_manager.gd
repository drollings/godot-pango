extends Node

## SvgManager — autoload singleton caching SVG sprite textures and providing
## CanvasItem draw helpers. Mirrors the reference project's SvgManager.

var _sprite_cache: Dictionary = {}

const SVG_PATH := "res://assets/svg/"
const KNOWN_SPRITES := [
	"block", "diamond_block", "diamond_gem", "wall_tile",
	"pango_icon", "bee_icon",
]

func _ready() -> void:
	_preload_sprites()

func _preload_sprites() -> void:
	for sprite_name in KNOWN_SPRITES:
		_try_load_sprite(sprite_name)

func _try_load_sprite(sprite_name: String) -> Texture2D:
	if _sprite_cache.has(sprite_name):
		return _sprite_cache[sprite_name] as Texture2D
	var path := SVG_PATH + sprite_name + ".svg"
	if ResourceLoader.exists(path):
		var tex := ResourceLoader.load(path) as Texture2D
		if tex != null:
			_sprite_cache[sprite_name] = tex
			return tex
	return null

func has_sprite(sprite_name: String) -> bool:
	return get_sprite(sprite_name) != null

func get_sprite(sprite_name: String) -> Texture2D:
	if _sprite_cache.has(sprite_name) and _sprite_cache[sprite_name] != null:
		return _sprite_cache[sprite_name] as Texture2D
	return _try_load_sprite(sprite_name)

func calc_draw_rect(points: PackedVector2Array, padding: float = 0.0) -> Rect2:
	if points.size() < 2:
		return Rect2()
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for pt in points:
		min_x = minf(min_x, pt.x)
		max_x = maxf(max_x, pt.x)
		min_y = minf(min_y, pt.y)
		max_y = maxf(max_y, pt.y)
	return Rect2(min_x - padding, min_y - padding, max_x - min_x + padding * 2, max_y - min_y + padding * 2)

func draw_sprite_fit(canvas: CanvasItem, sprite_name: String, rect: Rect2, modulate: Color = Color.WHITE) -> bool:
	var tex := get_sprite(sprite_name)
	if tex == null:
		return false
	canvas.draw_texture_rect(tex, rect, false, modulate)
	return true

func draw_sprite_centered(canvas: CanvasItem, sprite_name: String, center: Vector2, size: Vector2, modulate: Color = Color.WHITE) -> bool:
	var tex := get_sprite(sprite_name)
	if tex == null:
		return false
	var rect := Rect2(center - size * 0.5, size)
	canvas.draw_texture_rect(tex, rect, false, modulate)
	return true

func draw_sprite_flipped(canvas: CanvasItem, sprite_name: String, center: Vector2, size: Vector2, flip_h: bool = false, modulate: Color = Color.WHITE) -> bool:
	var tex := get_sprite(sprite_name)
	if tex == null:
		return false
	if flip_h:
		var rect := Rect2(center.x + size.x * 0.5, center.y - size.y * 0.5, -size.x, size.y)
		canvas.draw_texture_rect(tex, rect, false, modulate)
	else:
		var rect := Rect2(center.x - size.x * 0.5, center.y - size.y * 0.5, size.x, size.y)
		canvas.draw_texture_rect(tex, rect, false, modulate)
	return true
