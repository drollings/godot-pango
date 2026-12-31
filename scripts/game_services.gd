class_name GameServices
extends RefCounted

## Typed anti-corruption service boundary over the autoload singletons.
## Production roots construct this via from_tree(); tests subclass it with a
## fake. Dynamic property/method access is intentionally confined to this class.

var game_manager: Node = null
var sound_manager: Node = null
var effect_manager: Node = null
var svg_manager: Node = null
var graphics_settings: Node = null
var dlog: Node = null

static func _root_node(singleton_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null(NodePath(singleton_name)) as Node
	return null

static func from_tree() -> GameServices:
	var s := GameServices.new()
	s.game_manager = _root_node("GameManager")
	s.sound_manager = _root_node("SoundManager")
	s.effect_manager = _root_node("EffectManager")
	s.svg_manager = _root_node("SvgManager")
	s.graphics_settings = _root_node("GraphicsSettings")
	s.dlog = _root_node("DLog")
	return s

# ---------------------------------------------------------------------------
# Internal guarded dynamic bridge
# ---------------------------------------------------------------------------

func _node_call(node: Node, method: String, args: Array = []) -> Variant:
	if node == null or not node.has_method(method):
		return null
	return node.callv(method, args)

func _node_get(node: Node, property: String, fallback: Variant = null) -> Variant:
	if node == null:
		return fallback
	return node.get(property)

func _node_set(node: Node, property: String, value: Variant) -> void:
	if node != null:
		node.set(property, value)

# ---------------------------------------------------------------------------
# GameManager run state
# ---------------------------------------------------------------------------

func add_score(points: int) -> void:
	if game_manager == null or not game_manager.has_method("add_score"):
		push_error("GameServices.add_score: GameManager.add_score is unavailable")
		return
	_node_call(game_manager, "add_score", [points])

func get_score() -> int:
	return int(_node_get(game_manager, "score", 0))

func get_high_score() -> int:
	return int(_node_get(game_manager, "high_score", 0))

func get_high_score_at_run_start() -> int:
	return int(_node_get(game_manager, "high_score_at_run_start", 0))

func get_lives() -> int:
	return int(_node_get(game_manager, "lives", 0))

func get_current_round() -> int:
	return int(_node_get(game_manager, "current_round", 1))

func get_game_state() -> StringName:
	return StringName(str(_node_get(game_manager, "game_state", &"title")))

func get_total_enemies_crushed() -> int:
	return int(_node_get(game_manager, "total_enemies_crushed", 0))

func get_best_chain_run() -> int:
	return int(_node_get(game_manager, "best_chain_run", 0))

func get_diamond_bonuses_run() -> int:
	return int(_node_get(game_manager, "diamond_bonuses_run", 0))

func record_enemy_crushed(chain: int) -> void:
	_node_set(game_manager, "total_enemies_crushed", get_total_enemies_crushed() + 1)
	_node_set(game_manager, "best_chain_run", maxi(get_best_chain_run(), chain))

func record_diamond_bonus() -> void:
	_node_set(game_manager, "diamond_bonuses_run", get_diamond_bonuses_run() + 1)

func get_last_round_summary() -> Dictionary:
	var summary: Variant = _node_get(game_manager, "last_round_summary", {})
	return summary as Dictionary if summary is Dictionary else {}

func get_extra_life_progress() -> float:
	if game_manager == null or not game_manager.has_method("get_extra_life_progress"):
		return 0.0
	return float(_node_call(game_manager, "get_extra_life_progress"))

func get_seed_base() -> int:
	return int(_node_get(game_manager, "seed_base", 0))

func is_debug_hud() -> bool:
	return bool(_node_get(game_manager, "debug_hud", false))

func set_debug_hud(value: bool) -> void:
	_node_set(game_manager, "debug_hud", value)

func toggle_debug_hud() -> bool:
	set_debug_hud(not is_debug_hud())
	return is_debug_hud()

func is_stun_enabled_global() -> bool:
	return bool(_node_get(game_manager, "stun_enabled_global", true))

func set_stun_enabled_global(value: bool) -> void:
	_node_set(game_manager, "stun_enabled_global", value)

func get_sound_fx_volume() -> float:
	return float(_node_get(game_manager, "sound_fx_volume", GameTuning.DEFAULT_SFX_VOLUME))

func get_music_volume() -> float:
	return float(_node_get(game_manager, "music_volume", GameTuning.DEFAULT_MUSIC_VOLUME))

func store_sound_fx_volume(value: float) -> void:
	_node_set(game_manager, "sound_fx_volume", value)

func store_music_volume(value: float) -> void:
	_node_set(game_manager, "music_volume", value)

func request_shake(intensity: float) -> void:
	if game_manager != null and game_manager.has_method("request_screen_shake"):
		_node_call(game_manager, "request_screen_shake", [intensity])

func request_hit_stop(duration: float) -> void:
	if game_manager != null and game_manager.has_method("request_hit_stop"):
		_node_call(game_manager, "request_hit_stop", [duration])

func lose_life() -> int:
	if game_manager == null or not game_manager.has_method("lose_life"):
		push_error("GameServices.lose_life: GameManager.lose_life is unavailable")
		return 0
	return int(_node_call(game_manager, "lose_life"))

func game_over() -> void:
	if game_manager != null and game_manager.has_method("game_over"):
		_node_call(game_manager, "game_over")

func round_clear(summary: Dictionary) -> void:
	if game_manager != null and game_manager.has_method("round_clear"):
		_node_call(game_manager, "round_clear", [summary])

func reset_game(reset_round: bool = true) -> void:
	if game_manager != null and game_manager.has_method("reset_game"):
		_node_call(game_manager, "reset_game", [reset_round])

func start_playing() -> void:
	if game_manager != null and game_manager.has_method("start_playing"):
		_node_call(game_manager, "start_playing")

func next_round() -> int:
	if game_manager == null or not game_manager.has_method("next_round"):
		return get_current_round() + 1
	return int(_node_call(game_manager, "next_round"))

func go_to_title() -> void:
	if game_manager != null and game_manager.has_method("go_to_title"):
		_node_call(game_manager, "go_to_title")

func toggle_pause() -> void:
	if game_manager != null and game_manager.has_method("toggle_pause"):
		_node_call(game_manager, "toggle_pause")

func set_lives(value: int) -> void:
	if game_manager != null and game_manager.has_method("set_lives"):
		_node_call(game_manager, "set_lives", [value])

func save_game() -> bool:
	if game_manager == null or not game_manager.has_method("save_game"):
		return false
	var result: Variant = _node_call(game_manager, "save_game")
	return bool(result) if result != null else false

func load_game() -> void:
	if game_manager != null and game_manager.has_method("load_game"):
		_node_call(game_manager, "load_game")

func save_keybindings() -> bool:
	if game_manager == null or not game_manager.has_method("save_keybindings"):
		return false
	var result: Variant = _node_call(game_manager, "save_keybindings")
	return bool(result) if result != null else false

func reset_keybindings_to_default() -> void:
	if game_manager != null and game_manager.has_method("reset_keybindings_to_default"):
		_node_call(game_manager, "reset_keybindings_to_default")

func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	if game_manager != null and game_manager.has_method("rebind_action_key"):
		_node_call(game_manager, "rebind_action_key", [action_name, ke])

func get_keybindings_config_path() -> String:
	if game_manager != null and game_manager.has_method("get_keybindings_config_path"):
		return str(_node_call(game_manager, "get_keybindings_config_path"))
	return ""

func is_fsm_active() -> bool:
	if game_manager == null:
		return false
	var fsm: Variant = _node_get(game_manager, "game_fsm", null)
	if fsm is Node and (fsm as Node).has_method("is_active"):
		return bool(_node_call(fsm as Node, "is_active"))
	return false

func tick_fsm(delta: float) -> void:
	if game_manager == null:
		return
	var fsm: Variant = _node_get(game_manager, "game_fsm", null)
	if fsm is Node and (fsm as Node).has_method("tick"):
		_node_call(fsm as Node, "tick", [delta])

func connect_game_signal(signal_name: String, callback: Callable) -> bool:
	if game_manager == null or not game_manager.has_signal(signal_name):
		return false
	if not game_manager.is_connected(signal_name, callback):
		game_manager.connect(signal_name, callback)
	return true

func is_game_manager_available() -> bool:
	return game_manager != null

# ---------------------------------------------------------------------------
# Board event signal connection helper
# ---------------------------------------------------------------------------

func connect_node_signal(node: Node, signal_name: String, callback: Callable) -> bool:
	if node == null or not node.has_signal(signal_name):
		return false
	if not node.is_connected(signal_name, callback):
		node.connect(signal_name, callback)
	return true

# ---------------------------------------------------------------------------
# SoundManager
# ---------------------------------------------------------------------------

func play_sfx(event: int, overrides: Dictionary = {}) -> void:
	if sound_manager != null and sound_manager.has_method("play_sfx"):
		_node_call(sound_manager, "play_sfx", [event, overrides])

func play_sfx_named(event_name: String, overrides: Dictionary = {}) -> void:
	play_sfx(SfxCatalog.ordinal_of(event_name), overrides)

func play_music(track: String, fade: float = 0.25) -> void:
	if sound_manager == null or not sound_manager.has_method("play_music"):
		return
	var path := "res://assets/music/%s.wav" % track if not track.begins_with("res://") else track
	_node_call(sound_manager, "play_music", [path, fade])

func set_slide_active(active: bool, intensity: float = 0.5) -> void:
	if sound_manager != null and sound_manager.has_method("set_slide_active"):
		_node_call(sound_manager, "set_slide_active", [active, intensity])

func stop_slide() -> void:
	if sound_manager != null and sound_manager.has_method("stop_slide"):
		_node_call(sound_manager, "stop_slide")

func pause_music(fade_duration: float = 0.15) -> void:
	if sound_manager != null and sound_manager.has_method("pause_music"):
		_node_call(sound_manager, "pause_music", [fade_duration])

func resume_music(fade_duration: float = 0.2) -> void:
	if sound_manager != null and sound_manager.has_method("resume_music"):
		_node_call(sound_manager, "resume_music", [fade_duration])

func stop_music() -> void:
	if sound_manager != null and sound_manager.has_method("stop_music"):
		_node_call(sound_manager, "stop_music")

func current_track() -> String:
	return str(_node_call(sound_manager, "current_track"))

func has_active_music_player() -> bool:
	if sound_manager == null or not sound_manager.has_method("active_music_player"):
		return false
	var p: Variant = _node_call(sound_manager, "active_music_player")
	return p != null

func set_sfx_volume(linear: float) -> void:
	if sound_manager != null and sound_manager.has_method("set_sfx_volume"):
		_node_call(sound_manager, "set_sfx_volume", [linear])
	else:
		store_sound_fx_volume(linear)

func set_music_volume(linear: float) -> void:
	if sound_manager != null and sound_manager.has_method("set_music_volume"):
		_node_call(sound_manager, "set_music_volume", [linear])
	else:
		store_music_volume(linear)

func apply_volumes_from_settings() -> void:
	if sound_manager != null and sound_manager.has_method("apply_volumes_from_settings"):
		_node_call(sound_manager, "apply_volumes_from_settings")

# ---------------------------------------------------------------------------
# EffectManager
# ---------------------------------------------------------------------------

func spawn_effect(method: String, args: Array = []) -> void:
	if effect_manager == null or not effect_manager.has_method(method):
		return
	effect_manager.callv(method, args)

func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
	spawn_effect("spawn_block_shatter", [pos, big])

func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
	spawn_effect("spawn_crush_burst", [pos, col, chain])

func spawn_diamond_burst(pos: Vector2) -> void:
	spawn_effect("spawn_diamond_burst", [pos])

func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
	spawn_effect("spawn_telegraph_ring", [pos, radius, col, duration])

func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
	spawn_effect("spawn_sparkle_puff", [pos, col])

func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
	spawn_effect("spawn_score_text", [world_pos, content, col, size])

func clear_effects() -> void:
	spawn_effect("clear_all", [])

func set_sim_frozen(frozen: bool) -> void:
	_node_set(effect_manager, "sim_frozen", frozen)

# ---------------------------------------------------------------------------
# SvgManager / GraphicsSettings / DLog
# ---------------------------------------------------------------------------

func svg_texture(sprite_name: String) -> Texture2D:
	var result: Variant = _node_call(svg_manager, "get_sprite", [sprite_name])
	if result is Texture2D:
		return result as Texture2D
	return null

func get_window_mode_name() -> String:
	var result: Variant = _node_call(graphics_settings, "get_window_mode_name")
	return str(result) if result != null else "Windowed"

func cycle_window_mode() -> void:
	if graphics_settings != null and graphics_settings.has_method("cycle_window_mode"):
		_node_call(graphics_settings, "cycle_window_mode")

func toggle_fullscreen() -> void:
	if graphics_settings != null and graphics_settings.has_method("toggle_fullscreen"):
		_node_call(graphics_settings, "toggle_fullscreen")

func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
	if dlog == null or not dlog.has_method("event"):
		return
	_node_call(dlog, "event", [kind, data, source])
