class_name GameServices
extends RefCounted

## Legacy service facade delegating to the six typed role ports
## (run/settings/audio/effects/graphics/log). Production roots build
## instances via from_tree() with concrete AppPorts adapters; tests
## subclass with a fake overriding the legacy virtual methods below.
## Node fields are retained for external readers that inspect the
## autoload nodes directly.

var game_manager: Node = null
var sound_manager: Node = null
var effect_manager: Node = null
var svg_manager: Node = null
var graphics_settings: Node = null
var dlog: Node = null

var run: RunStatePort = null
var settings: SettingsPort = null
var audio: AudioPort = null
var effects: EffectsPort = null
var graphics: GraphicsPort = null
var log_port: LogPort = null

var _warned_unknown_sfx: Dictionary = {}


func _init(p_ports: AppPorts = null) -> void:
	if p_ports != null:
		configure_ports(p_ports)


func configure_ports(p_ports: AppPorts) -> void:
	if p_ports == null:
		return
	run = p_ports.run
	settings = p_ports.settings
	audio = p_ports.audio
	effects = p_ports.effects
	graphics = p_ports.graphics
	log_port = p_ports.log_port


static func _root_node(tree: SceneTree, singleton_name: String) -> Node:
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(singleton_name)) as Node


static var _tree_cache: GameServices = null
static var _tree_cache_root_id: int = 0


static func from_tree() -> GameServices:
	var ml := Engine.get_main_loop()
	var tree: SceneTree = ml as SceneTree
	var root_id: int = 0
	if tree != null and tree.root != null:
		root_id = tree.root.get_instance_id()
		if _tree_cache != null and _tree_cache_root_id == root_id:
			return _tree_cache
	var ports: AppPorts = AppPorts.for_tree(tree)
	var s := GameServices.new(ports)
	if root_id != 0:
		_tree_cache = s
		_tree_cache_root_id = root_id
	s.game_manager = _root_node(tree, "GameManager")
	s.sound_manager = _root_node(tree, "SoundManager")
	s.effect_manager = _root_node(tree, "EffectManager")
	s.svg_manager = _root_node(tree, "SvgManager")
	s.graphics_settings = _root_node(tree, "GraphicsSettings")
	s.dlog = _root_node(tree, "DLog")
	return s


# ---------------------------------------------------------------------------
# Run state (GameManager)
# ---------------------------------------------------------------------------


func add_score(points: int) -> void:
	if run == null:
		push_error("GameServices.add_score: GameManager.add_score is unavailable")
		return
	run.add_score(points)


func get_score() -> int:
	return run.get_score() if run != null else 0


func get_high_score() -> int:
	return run.get_high_score() if run != null else 0


func get_high_score_at_run_start() -> int:
	return run.get_high_score_at_run_start() if run != null else 0


func get_lives() -> int:
	return run.get_lives() if run != null else 0


func get_current_round() -> int:
	return run.get_current_round() if run != null else 1


func get_game_state() -> StringName:
	return run.get_game_state() if run != null else &"title"


func get_total_enemies_crushed() -> int:
	return run.get_total_enemies_crushed() if run != null else 0


func get_best_chain_run() -> int:
	return run.get_best_chain_run() if run != null else 0


func get_diamond_bonuses_run() -> int:
	return run.get_diamond_bonuses_run() if run != null else 0


func record_enemy_crushed(chain: int) -> void:
	if run != null:
		run.record_enemy_crushed(chain)


func record_diamond_bonus() -> void:
	if run != null:
		run.record_diamond_bonus()


func get_last_round_summary() -> Dictionary:
	return run.get_last_round_summary() if run != null else {}


func get_extra_life_progress() -> float:
	return run.get_extra_life_progress() if run != null else 0.0


func get_seed_base() -> int:
	return run.get_seed_base() if run != null else 0


func is_debug_hud() -> bool:
	return run.is_debug_hud() if run != null else false


func set_debug_hud(value: bool) -> void:
	if run != null:
		run.set_debug_hud(value)


func toggle_debug_hud() -> bool:
	return run.toggle_debug_hud() if run != null else false


func is_stun_enabled_global() -> bool:
	return settings.is_stun_enabled_global() if settings != null else true


func set_stun_enabled_global(value: bool) -> void:
	if settings != null:
		settings.set_stun_enabled_global(value)


func get_sound_fx_volume() -> float:
	return settings.get_sound_fx_volume() if settings != null else GameTuning.DEFAULT_SFX_VOLUME


func get_music_volume() -> float:
	return settings.get_music_volume() if settings != null else GameTuning.DEFAULT_MUSIC_VOLUME


func store_sound_fx_volume(value: float) -> void:
	if settings != null:
		settings.store_sound_fx_volume(value)


func store_music_volume(value: float) -> void:
	if settings != null:
		settings.store_music_volume(value)


func request_shake(intensity: float) -> void:
	if run != null:
		run.request_shake(intensity)


func request_hit_stop(duration: float) -> void:
	if run != null:
		run.request_hit_stop(duration)


func lose_life() -> int:
	if run == null:
		push_error("GameServices.lose_life: GameManager.lose_life is unavailable")
		return -1
	return run.lose_life()


func game_over() -> void:
	if run != null:
		run.game_over()


func round_clear(summary: Dictionary) -> void:
	if run != null:
		run.round_clear(summary)


func reset_game(reset_round: bool = true) -> void:
	if run != null:
		run.reset_game(reset_round)


func start_playing() -> void:
	if run != null:
		run.start_playing()


func next_round() -> int:
	if run == null:
		return get_current_round()
	return run.next_round()


func go_to_title() -> void:
	if run != null:
		run.go_to_title()


func toggle_pause() -> void:
	if run != null:
		run.toggle_pause()


func set_lives(value: int) -> void:
	if run != null:
		run.set_lives(value)


func save_game() -> bool:
	return settings.save_game() if settings != null else false


func load_game() -> void:
	if settings != null:
		settings.load_game()


func save_keybindings() -> bool:
	return settings.save_keybindings() if settings != null else false


func reset_keybindings_to_default() -> void:
	if settings != null:
		settings.reset_keybindings_to_default()


func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	if settings != null:
		settings.rebind_action_key(action_name, ke)


func get_keybindings_config_path() -> String:
	return settings.get_keybindings_config_path() if settings != null else ""


func is_fsm_active() -> bool:
	return run.is_fsm_active() if run != null else false


func tick_fsm(delta: float) -> void:
	if run != null:
		run.tick_fsm(delta)


func connect_game_signal(signal_name: String, callback: Callable) -> bool:
	if run == null:
		if game_manager == null or not game_manager.has_signal(signal_name):
			return false
		if not game_manager.is_connected(signal_name, callback):
			game_manager.connect(signal_name, callback)
		return true
	match signal_name:
		"score_changed":
			if not run.score_changed.is_connected(callback):
				run.score_changed.connect(callback)
		"high_score_changed":
			if not run.high_score_changed.is_connected(callback):
				run.high_score_changed.connect(callback)
		"lives_changed":
			if not run.lives_changed.is_connected(callback):
				run.lives_changed.connect(callback)
		"round_changed":
			if not run.round_changed.is_connected(callback):
				run.round_changed.connect(callback)
		"extra_life_awarded":
			if not run.extra_life_awarded.is_connected(callback):
				run.extra_life_awarded.connect(callback)
		"screen_shake_requested":
			if not run.screen_shake_requested.is_connected(callback):
				run.screen_shake_requested.connect(callback)
		"hit_stop_requested":
			if not run.hit_stop_requested.is_connected(callback):
				run.hit_stop_requested.connect(callback)
		"player_destroyed":
			if not run.player_destroyed.is_connected(callback):
				run.player_destroyed.connect(callback)
		"game_state_changed":
			if not run.game_state_changed.is_connected(callback):
				run.game_state_changed.connect(callback)
		"diamond_bonus_awarded":
			if not run.diamond_bonus_awarded.is_connected(callback):
				run.diamond_bonus_awarded.connect(callback)
		"debug_hud_changed":
			if not run.debug_hud_changed.is_connected(callback):
				run.debug_hud_changed.connect(callback)
		_:
			return false
	return true


func is_game_manager_available() -> bool:
	return run != null and run.has_run_state()


# ---------------------------------------------------------------------------
# Board event signal connection helper
# ---------------------------------------------------------------------------


func play_sfx(event: int, overrides: Dictionary = {}) -> void:
	if audio != null:
		audio.play_sfx_overrides(event, overrides)


func play_sfx_named(event_name: String, overrides: Dictionary = {}) -> void:
	var event_id: int = SfxCatalog.ordinal_of(event_name)
	if event_id < 0:
		if not _warned_unknown_sfx.has(event_name):
			_warned_unknown_sfx[event_name] = true
			push_warning("GameServices.play_sfx_named: unknown SFX name '%s'; nothing played" % event_name)
		return
	play_sfx(event_id, overrides)


func play_music(track: String, fade: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
	if audio != null:
		audio.play_music(track, fade)


func set_slide_active(active: bool, intensity: float = 0.5) -> void:
	if audio != null:
		audio.set_slide_active(active, intensity)


func stop_slide() -> void:
	if audio != null:
		audio.stop_slide()


func pause_music(fade_duration: float = 0.15) -> void:
	if audio != null:
		audio.pause_music(fade_duration)


func resume_music(fade_duration: float = 0.2) -> void:
	if audio != null:
		audio.resume_music(fade_duration)


func stop_music() -> void:
	if audio != null:
		audio.stop_music()


func current_track() -> String:
	return audio.current_track() if audio != null else ""


func has_active_music_player() -> bool:
	return audio.has_active_music_player() if audio != null else false


func set_sfx_volume(linear: float) -> void:
	if settings != null:
		settings.set_sfx_volume(linear)
	elif audio != null:
		audio.apply_sfx_volume(linear)
		store_sound_fx_volume(linear)


func set_music_volume(linear: float) -> void:
	if settings != null:
		settings.set_music_volume(linear)
	elif audio != null:
		audio.apply_music_volume(linear)
		store_music_volume(linear)


func apply_sfx_volume(linear: float) -> void:
	if audio != null:
		audio.apply_sfx_volume(linear)


func apply_music_volume(linear: float) -> void:
	if audio != null:
		audio.apply_music_volume(linear)


func apply_volumes_from_settings() -> void:
	if audio != null:
		audio.apply_volumes_from_settings()


# ---------------------------------------------------------------------------
# EffectManager (via EffectsPort)
# ---------------------------------------------------------------------------


func spawn_effect(method: String, args: Array = []) -> void:
	if effects == null:
		return
	match method:
		"spawn_block_shatter":
			if args.size() >= 2:
				effects.spawn_block_shatter(args[0] as Vector2, bool(args[1]))
		"spawn_crush_burst":
			if args.size() >= 3:
				effects.spawn_crush_burst(args[0] as Vector2, args[1] as Color, int(args[2]))
		"spawn_diamond_burst":
			if args.size() >= 1:
				effects.spawn_diamond_burst(args[0] as Vector2)
		"spawn_telegraph_ring":
			if args.size() >= 4:
				effects.spawn_telegraph_ring(args[0] as Vector2, float(args[1]), args[2] as Color, float(args[3]))
		"spawn_sparkle_puff":
			if args.size() >= 2:
				effects.spawn_sparkle_puff(args[0] as Vector2, args[1] as Color)
			elif args.size() >= 1:
				effects.spawn_sparkle_puff(args[0] as Vector2)
		"spawn_score_text":
			if args.size() >= 4:
				effects.spawn_score_text(args[0] as Vector2, str(args[1]), args[2] as Color, int(args[3]))
		"clear_all":
			effects.clear_effects()


func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
	if effects != null:
		effects.spawn_block_shatter(pos, big)
	else:
		spawn_effect("spawn_block_shatter", [pos, big])


func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
	if effects != null:
		effects.spawn_crush_burst(pos, col, chain)
	else:
		spawn_effect("spawn_crush_burst", [pos, col, chain])


func spawn_diamond_burst(pos: Vector2) -> void:
	if effects != null:
		effects.spawn_diamond_burst(pos)
	else:
		spawn_effect("spawn_diamond_burst", [pos])


func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
	if effects != null:
		effects.spawn_telegraph_ring(pos, radius, col, duration)
	else:
		spawn_effect("spawn_telegraph_ring", [pos, radius, col, duration])


func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
	if effects != null:
		effects.spawn_sparkle_puff(pos, col)
	else:
		spawn_effect("spawn_sparkle_puff", [pos, col])


func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
	if effects != null:
		effects.spawn_score_text(world_pos, content, col, size)
	else:
		spawn_effect("spawn_score_text", [world_pos, content, col, size])


func clear_effects() -> void:
	if effects != null:
		effects.clear_effects()
	else:
		spawn_effect("clear_all", [])


func set_sim_frozen(frozen: bool) -> void:
	if effects != null:
		effects.set_sim_frozen(frozen)


# ---------------------------------------------------------------------------
# SvgManager / GraphicsSettings / DLog (via ports)
# ---------------------------------------------------------------------------


func svg_texture(sprite_name: String) -> Texture2D:
	return graphics.svg_texture(sprite_name) if graphics != null else null


func get_window_mode_name() -> String:
	return graphics.get_window_mode_name() if graphics != null else "Windowed"


func cycle_window_mode() -> void:
	if graphics != null:
		graphics.cycle_window_mode()


func toggle_fullscreen() -> void:
	if graphics != null:
		graphics.toggle_fullscreen()


func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
	if log != null:
		log_port.log_event(kind, data, source)
