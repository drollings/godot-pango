class_name LegacyGameServicesPorts
extends RefCounted

## Legacy polymorphic bridges: port implementations that call the exact
## legacy GameServices methods subclasses override (play_sfx_named,
## named spawn_* methods funneling into spawn_effect, log_event, and the
## settings/run accessors). Wrapped once per GameServices instance.


class LegacyRunBridge:
	extends RunStatePort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func has_run_state() -> bool:
		return services != null and services.is_game_manager_available()

	func add_score(points: int) -> void:
		if services != null:
			services.add_score(points)

	func get_score() -> int:
		return services.get_score() if services != null else 0

	func get_high_score() -> int:
		return services.get_high_score() if services != null else 0

	func get_high_score_at_run_start() -> int:
		return services.get_high_score_at_run_start() if services != null else 0

	func get_lives() -> int:
		return services.get_lives() if services != null else 0

	func get_current_round() -> int:
		return services.get_current_round() if services != null else 1

	func get_game_state() -> StringName:
		return services.get_game_state() if services != null else &"title"

	func get_total_enemies_crushed() -> int:
		return services.get_total_enemies_crushed() if services != null else 0

	func get_best_chain_run() -> int:
		return services.get_best_chain_run() if services != null else 0

	func get_diamond_bonuses_run() -> int:
		return services.get_diamond_bonuses_run() if services != null else 0

	func record_enemy_crushed(chain: int) -> void:
		if services != null:
			services.record_enemy_crushed(chain)

	func record_diamond_bonus() -> void:
		if services != null:
			services.record_diamond_bonus()

	func get_last_round_summary() -> Dictionary:
		return services.get_last_round_summary() if services != null else {}

	func get_extra_life_progress() -> float:
		return services.get_extra_life_progress() if services != null else 0.0

	func get_seed_base() -> int:
		return services.get_seed_base() if services != null else 0

	func is_debug_hud() -> bool:
		return services.is_debug_hud() if services != null else false

	func set_debug_hud(value: bool) -> void:
		if services != null:
			services.set_debug_hud(value)

	func toggle_debug_hud() -> bool:
		return services.toggle_debug_hud() if services != null else false

	func lose_life() -> int:
		return services.lose_life() if services != null else -1

	func game_over() -> void:
		if services != null:
			services.game_over()

	func round_clear(summary: Dictionary) -> void:
		if services != null:
			services.round_clear(summary)

	func reset_game(reset_round: bool = true) -> void:
		if services != null:
			services.reset_game(reset_round)

	func start_playing() -> void:
		if services != null:
			services.start_playing()

	func next_round() -> int:
		return services.next_round() if services != null else get_current_round()

	func go_to_title() -> void:
		if services != null:
			services.go_to_title()

	func toggle_pause() -> void:
		if services != null:
			services.toggle_pause()

	func set_lives(value: int) -> void:
		if services != null:
			services.set_lives(value)

	func request_shake(intensity: float) -> void:
		if services != null:
			services.request_shake(intensity)

	func request_hit_stop(duration: float) -> void:
		if services != null:
			services.request_hit_stop(duration)

	func is_fsm_active() -> bool:
		return services.is_fsm_active() if services != null else false

	func tick_fsm(delta: float) -> void:
		if services != null:
			services.tick_fsm(delta)


class LegacySettingsBridge:
	extends SettingsPort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func is_stun_enabled_global() -> bool:
		return services.is_stun_enabled_global() if services != null else true

	func set_stun_enabled_global(value: bool) -> void:
		if services != null:
			services.set_stun_enabled_global(value)

	func get_sound_fx_volume() -> float:
		return services.get_sound_fx_volume() if services != null else GameTuning.DEFAULT_SFX_VOLUME

	func get_music_volume() -> float:
		return services.get_music_volume() if services != null else GameTuning.DEFAULT_MUSIC_VOLUME

	func store_sound_fx_volume(value: float) -> void:
		if services != null:
			services.store_sound_fx_volume(value)

	func store_music_volume(value: float) -> void:
		if services != null:
			services.store_music_volume(value)

	func set_sfx_volume(linear: float) -> void:
		if services != null:
			services.set_sfx_volume(linear)

	func set_music_volume(linear: float) -> void:
		if services != null:
			services.set_music_volume(linear)

	func save_game() -> bool:
		return services.save_game() if services != null else false

	func load_game() -> void:
		if services != null:
			services.load_game()

	func save_keybindings() -> bool:
		return services.save_keybindings() if services != null else false

	func reset_keybindings_to_default() -> void:
		if services != null:
			services.reset_keybindings_to_default()

	func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
		if services != null:
			services.rebind_action_key(action_name, ke)

	func try_rebind_action_key(action_name: String, ke: InputEventKey) -> bool:
		if services != null:
			services.rebind_action_key(action_name, ke)
			return true
		return false

	func get_keybindings_config_path() -> String:
		return services.get_keybindings_config_path() if services != null else ""


class LegacyAudioBridge:
	extends AudioPort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
		var overrides: Dictionary = {}
		if not is_nan(volume_db_override):
			overrides["volume_db"] = volume_db_override + extra_volume_db
		elif extra_volume_db != 0.0:
			overrides["volume_db"] = extra_volume_db
		if not is_nan(pitch_override):
			overrides["pitch"] = pitch_override
		play_sfx_overrides(event_id, overrides)

	func play_sfx_overrides(event_id: int, overrides: Dictionary) -> void:
		if services != null:
			services.play_sfx_named(SfxCatalog.name_for_event(event_id), overrides)

	func play_music(track: String, fade: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
		if services != null:
			services.play_music(track, fade)

	func set_slide_active(active: bool, intensity: float = 0.5) -> void:
		if services != null:
			services.set_slide_active(active, intensity)

	func stop_slide() -> void:
		if services != null:
			services.stop_slide()

	func pause_music(fade_duration: float = 0.15) -> void:
		if services != null:
			services.pause_music(fade_duration)

	func resume_music(fade_duration: float = 0.2) -> void:
		if services != null:
			services.resume_music(fade_duration)

	func stop_music() -> void:
		if services != null:
			services.stop_music()

	func current_track() -> String:
		return services.current_track() if services != null else ""

	func has_active_music_player() -> bool:
		return services.has_active_music_player() if services != null else false

	func apply_sfx_volume(linear: float) -> void:
		if services != null:
			services.apply_sfx_volume(linear)

	func apply_music_volume(linear: float) -> void:
		if services != null:
			services.apply_music_volume(linear)

	func apply_volumes_from_settings() -> void:
		if services != null:
			services.apply_volumes_from_settings()


class LegacyEffectsBridge:
	extends EffectsPort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
		if services != null:
			services.spawn_block_shatter(pos, big)

	func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
		if services != null:
			services.spawn_crush_burst(pos, col, chain)

	func spawn_diamond_burst(pos: Vector2) -> void:
		if services != null:
			services.spawn_diamond_burst(pos)

	func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
		if services != null:
			services.spawn_telegraph_ring(pos, radius, col, duration)

	func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
		if services != null:
			services.spawn_sparkle_puff(pos, col)

	func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
		if services != null:
			services.spawn_score_text(world_pos, content, col, size)

	func clear_effects() -> void:
		if services != null:
			services.clear_effects()

	func set_sim_frozen(frozen: bool) -> void:
		if services != null:
			services.set_sim_frozen(frozen)


class LegacyGraphicsBridge:
	extends GraphicsPort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func get_window_mode_name() -> String:
		return services.get_window_mode_name() if services != null else "Windowed"

	func cycle_window_mode() -> void:
		if services != null:
			services.cycle_window_mode()

	func toggle_fullscreen() -> void:
		if services != null:
			services.toggle_fullscreen()

	func svg_texture(sprite_name: String) -> Texture2D:
		return services.svg_texture(sprite_name) if services != null else null


class LegacyLogBridge:
	extends LogPort
	var services: GameServices = null

	func _init(p_services: GameServices = null) -> void:
		services = p_services

	func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
		if services != null:
			services.log_event(kind, data, source)

	func is_log_enabled() -> bool:
		return services.is_debug_hud() if services != null else false


static func wrap(services: GameServices) -> AppPorts:
	var ports := AppPorts.new()
	if services == null:
		return ports
	ports.run = LegacyRunBridge.new(services)
	ports.settings = LegacySettingsBridge.new(services)
	ports.audio = LegacyAudioBridge.new(services)
	ports.effects = LegacyEffectsBridge.new(services)
	ports.graphics = LegacyGraphicsBridge.new(services)
	ports.log_port = LegacyLogBridge.new(services)
	return ports


static func audio_bridge(services: GameServices) -> AudioPort:
	return LegacyAudioBridge.new(services)
