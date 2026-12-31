class_name GameServices
extends RefCounted

## Typed service boundary over the autoload singletons resolved through GameConfig.
## Centralizes guarded calls so callers do not rely on unchecked stringly-typed
## Variant access, while GameConfig statics remain for `--script` headless mode.

var game_manager: Node = null
var sound_manager: Node = null
var effect_manager: Node = null
var svg_manager: Node = null
var graphics_settings: Node = null
var dlog: Node = null

static func from_tree() -> GameServices:
	var s := GameServices.new()
	s.game_manager = GameConfig.gm()
	s.sound_manager = GameConfig.sound()
	s.effect_manager = GameConfig.fx()
	s.svg_manager = GameConfig.svg()
	s.graphics_settings = GameConfig.gfx()
	s.dlog = GameConfig.root_node("DLog")
	return s

func add_score(points: int) -> void:
	if game_manager != null and game_manager.has_method("add_score"):
		game_manager.call("add_score", points)
	else:
		push_error("GameServices.add_score: GameManager.add_score is unavailable")

func request_shake(intensity: float) -> void:
	if game_manager != null and game_manager.has_method("request_screen_shake"):
		game_manager.call("request_screen_shake", intensity)

func request_hit_stop(duration: float) -> void:
	if game_manager != null and game_manager.has_method("request_hit_stop"):
		game_manager.call("request_hit_stop", duration)

func lose_life() -> int:
	if game_manager != null and game_manager.has_method("lose_life"):
		return int(game_manager.call("lose_life"))
	push_error("GameServices.lose_life: GameManager.lose_life is unavailable")
	return 0

func game_over() -> void:
	if game_manager != null and game_manager.has_method("game_over"):
		game_manager.call("game_over")

func round_clear(summary: Dictionary) -> void:
	if game_manager != null and game_manager.has_method("round_clear"):
		game_manager.call("round_clear", summary)

func set_slide_active(active: bool, intensity: float = 0.5) -> void:
	if sound_manager != null and sound_manager.has_method("set_slide_active"):
		sound_manager.call("set_slide_active", active, intensity)

func stop_slide() -> void:
	if sound_manager != null and sound_manager.has_method("stop_slide"):
		sound_manager.call("stop_slide")

func spawn_effect(method: String, args: Array = []) -> void:
	if effect_manager == null or not effect_manager.has_method(method):
		return
	effect_manager.callv(method, args)
