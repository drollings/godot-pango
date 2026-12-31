extends Node

## SvgManager — autoload singleton caching SVG sprite textures and providing
## CanvasItem draw helpers. Mirrors the reference project's SvgManager.

var _sprite_cache: Dictionary = {}

const SVG_PATH := "res://assets/svg/"
const KNOWN_SPRITES := [
	"block",
	"diamond_block",
	"diamond_gem",
	"wall_tile",
	"pango_icon",
	"bee_icon",
]


func _ready() -> void:
	GameDrawing.set_svg_provider(Callable(self, "get_sprite"))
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


func get_sprite(sprite_name: String) -> Texture2D:
	if _sprite_cache.has(sprite_name) and _sprite_cache[sprite_name] != null:
		return _sprite_cache[sprite_name] as Texture2D
	return _try_load_sprite(sprite_name)
