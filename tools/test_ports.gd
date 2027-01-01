extends RefCounted

## Test-only typed port fakes shared by verification suites. Production code
## never depends on this script; it exists to keep domain tests on the same
## role-port contracts used at runtime.


class FakeRunPort:
	extends RunStatePort

	var score: int = 0
	var high_score: int = 0
	var high_score_at_run_start: int = 0
	var lives: int = GameTuning.STARTING_LIVES
	var current_round: int = 1
	var game_state: StringName = &"title"
	var total_enemies_crushed: int = 0
	var best_chain_run: int = 0
	var diamond_bonuses_run: int = 0
	var last_round_summary: Dictionary = {}
	var extra_life_progress: float = 0.0
	var seed_base: int = 0
	var debug_hud: bool = false
	var run_state_available: bool = true
	var fsm_active: bool = true

	var add_score_calls: Array[int] = []
	var record_enemy_crushed_calls: Array[int] = []
	var record_diamond_bonus_calls: int = 0
	var lose_life_calls: int = 0
	var game_over_calls: int = 0
	var round_clear_calls: int = 0
	var reset_game_calls: int = 0
	var start_playing_calls: int = 0
	var next_round_calls: int = 0
	var go_to_title_calls: int = 0
	var toggle_pause_calls: int = 0
	var set_lives_calls: Array[int] = []
	var request_shake_calls: Array[float] = []
	var request_hit_stop_calls: Array[float] = []
	var tick_fsm_calls: Array[float] = []
	var seed_base_calls: int = 0

	func has_run_state() -> bool:
		return run_state_available

	func add_score(points: int) -> void:
		add_score_calls.append(points)
		if points <= 0:
			return
		score += points
		score_changed.emit(score)
		if score > high_score:
			high_score = score
			high_score_changed.emit(high_score)

	func get_score() -> int:
		return score

	func get_high_score() -> int:
		return high_score

	func get_high_score_at_run_start() -> int:
		return high_score_at_run_start

	func get_lives() -> int:
		return lives

	func get_current_round() -> int:
		return current_round

	func get_game_state() -> StringName:
		return game_state

	func get_total_enemies_crushed() -> int:
		return total_enemies_crushed

	func get_best_chain_run() -> int:
		return best_chain_run

	func get_diamond_bonuses_run() -> int:
		return diamond_bonuses_run

	func record_enemy_crushed(chain: int) -> void:
		record_enemy_crushed_calls.append(chain)
		total_enemies_crushed += 1
		best_chain_run = maxi(best_chain_run, chain)

	func record_diamond_bonus(points: int = 0) -> void:
		record_diamond_bonus_calls += 1
		diamond_bonuses_run += 1
		if points > 0:
			diamond_bonus_awarded.emit(points)

	func get_last_round_summary() -> Dictionary:
		return last_round_summary

	func get_extra_life_progress() -> float:
		return extra_life_progress

	func get_seed_base() -> int:
		seed_base_calls += 1
		return seed_base

	func is_debug_hud() -> bool:
		return debug_hud

	func set_debug_hud(value: bool) -> void:
		if debug_hud == value:
			return
		debug_hud = value
		debug_hud_changed.emit(debug_hud)

	func toggle_debug_hud() -> bool:
		set_debug_hud(not debug_hud)
		return debug_hud

	func lose_life() -> int:
		lose_life_calls += 1
		lives = maxi(0, lives - 1)
		lives_changed.emit(lives)
		player_destroyed.emit()
		return lives

	func game_over() -> void:
		game_over_calls += 1
		game_state = &"game_over"
		game_state_changed.emit(game_state)

	func round_clear(summary: Dictionary) -> void:
		round_clear_calls += 1
		last_round_summary = summary
		game_state = &"level_complete"
		game_state_changed.emit(game_state)

	func reset_game(reset_round: bool = true) -> void:
		reset_game_calls += 1
		score = 0
		lives = GameTuning.STARTING_LIVES
		high_score_at_run_start = high_score
		total_enemies_crushed = 0
		best_chain_run = 0
		diamond_bonuses_run = 0
		last_round_summary = {}
		if reset_round:
			current_round = 1
			round_changed.emit(current_round)
		score_changed.emit(score)
		lives_changed.emit(lives)

	func start_playing() -> void:
		start_playing_calls += 1
		game_state = &"playing"
		game_state_changed.emit(game_state)

	func next_round() -> int:
		next_round_calls += 1
		current_round += 1
		round_changed.emit(current_round)
		return current_round

	func go_to_title() -> void:
		go_to_title_calls += 1
		game_state = &"title"
		game_state_changed.emit(game_state)

	func toggle_pause() -> void:
		toggle_pause_calls += 1
		if game_state == &"playing":
			game_state = &"paused"
		elif game_state == &"paused":
			game_state = &"playing"
		game_state_changed.emit(game_state)

	func set_lives(value: int) -> void:
		set_lives_calls.append(value)
		lives = maxi(0, value)
		lives_changed.emit(lives)

	func request_shake(intensity: float) -> void:
		request_shake_calls.append(intensity)
		screen_shake_requested.emit(intensity)

	func request_hit_stop(duration: float) -> void:
		request_hit_stop_calls.append(duration)
		hit_stop_requested.emit(duration)

	func is_fsm_active() -> bool:
		return fsm_active

	func tick_fsm(delta: float) -> void:
		tick_fsm_calls.append(delta)


class FakeSettingsPort:
	extends SettingsPort

	var sound_fx_volume: float = GameTuning.DEFAULT_SFX_VOLUME
	var music_volume: float = GameTuning.DEFAULT_MUSIC_VOLUME
	var stun_enabled_global: bool = true
	var save_ok: bool = true
	var save_calls: int = 0
	var load_calls: int = 0
	var save_keybindings_ok: bool = true
	var save_keybindings_calls: int = 0
	var reset_keybindings_calls: int = 0
	var rebind_calls: Array = []
	var keybindings_path: String = "user://test_keybindings.json"
	var audio: AudioPort = null
	var last_rebind_ok: bool = true
	var rebind_accept: bool = true
	var set_sfx_volume_calls: Array[float] = []
	var set_music_volume_calls: Array[float] = []

	func is_stun_enabled_global() -> bool:
		return stun_enabled_global

	func set_stun_enabled_global(value: bool) -> void:
		stun_enabled_global = value

	func get_sound_fx_volume() -> float:
		return sound_fx_volume

	func get_music_volume() -> float:
		return music_volume

	func store_sound_fx_volume(value: float) -> void:
		sound_fx_volume = clampf(value, 0.0, 1.0)

	func store_music_volume(value: float) -> void:
		music_volume = clampf(value, 0.0, 1.0)

	func set_sfx_volume(linear: float) -> void:
		store_sound_fx_volume(linear)
		set_sfx_volume_calls.append(linear)
		if audio != null:
			audio.apply_sfx_volume(sound_fx_volume)

	func set_music_volume(linear: float) -> void:
		store_music_volume(linear)
		set_music_volume_calls.append(linear)
		if audio != null:
			audio.apply_music_volume(music_volume)

	func save_game() -> bool:
		save_calls += 1
		return save_ok

	func load_game() -> void:
		load_calls += 1
		settings_loaded.emit()

	func save_keybindings() -> bool:
		save_keybindings_calls += 1
		return save_keybindings_ok

	func reset_keybindings_to_default() -> void:
		reset_keybindings_calls += 1

	func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
		try_rebind_action_key(action_name, ke)

	func try_rebind_action_key(action_name: String, ke: InputEventKey) -> bool:
		rebind_calls.append([action_name, ke])
		last_rebind_ok = ke != null and rebind_accept
		return last_rebind_ok

	func get_keybindings_config_path() -> String:
		return keybindings_path


class FakeAudioPort:
	extends AudioPort

	var sfx_calls: Array[Dictionary] = []
	var override_calls: Array[Dictionary] = []
	var music_calls: Array = []
	var slide_calls: Array = []
	var pause_music_calls: Array[float] = []
	var resume_music_calls: Array[float] = []
	var stop_music_calls: int = 0
	var current_track_name: String = ""
	var active_music: bool = false
	var sfx_volume_applied: Array[float] = []
	var music_volume_applied: Array[float] = []
	var apply_from_settings_calls: int = 0

	func play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
		(
			sfx_calls
			. append(
				{
					"event": event_id,
					"volume_db": volume_db_override,
					"pitch": pitch_override,
					"extra_volume_db": extra_volume_db,
				}
			)
		)

	func play_sfx_overrides(event_id: int, overrides: Dictionary) -> void:
		override_calls.append({"event": event_id, "overrides": overrides.duplicate(true)})
		super.play_sfx_overrides(event_id, overrides)

	func play_music(track: String, fade: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
		music_calls.append([track, fade])
		current_track_name = track if track == "" or track.ends_with(".wav") or track.ends_with(".ogg") else track + ".wav"
		active_music = track != ""

	func set_slide_active(active: bool, intensity: float = 0.5) -> void:
		slide_calls.append(["set", active, intensity])

	func stop_slide() -> void:
		slide_calls.append(["stop"])

	func pause_music(fade_duration: float = 0.15) -> void:
		pause_music_calls.append(fade_duration)

	func resume_music(fade_duration: float = 0.2) -> void:
		resume_music_calls.append(fade_duration)

	func stop_music() -> void:
		stop_music_calls += 1
		active_music = false
		current_track_name = ""

	func current_track() -> String:
		return current_track_name

	func has_active_music_player() -> bool:
		return active_music

	func apply_sfx_volume(linear: float) -> void:
		sfx_volume_applied.append(linear)

	func apply_music_volume(linear: float) -> void:
		music_volume_applied.append(linear)

	func apply_volumes_from_settings() -> void:
		apply_from_settings_calls += 1

	func event_names() -> Array[String]:
		var out: Array[String] = []
		for call in sfx_calls:
			out.append(SfxCatalog.name_for_event(int(call.get("event", -1))))
		return out


class FakeEffectsPort:
	extends EffectsPort

	var calls: Array[Dictionary] = []
	var sim_frozen: bool = false

	func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
		calls.append({"kind": "block_shatter", "pos": pos, "big": big})

	func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
		calls.append({"kind": "crush_burst", "pos": pos, "color": col, "chain": chain})

	func spawn_diamond_burst(pos: Vector2) -> void:
		calls.append({"kind": "diamond_burst", "pos": pos})

	func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
		calls.append({"kind": "telegraph_ring", "pos": pos, "radius": radius, "color": col, "duration": duration})

	func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
		calls.append({"kind": "sparkle_puff", "pos": pos, "color": col})

	func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
		calls.append({"kind": "score_text", "pos": world_pos, "text": content, "color": col, "size": size})

	func clear_effects() -> void:
		calls.append({"kind": "clear_effects"})

	func set_sim_frozen(frozen: bool) -> void:
		sim_frozen = frozen
		calls.append({"kind": "set_sim_frozen", "frozen": frozen})

	func kinds() -> Array[String]:
		var out: Array[String] = []
		for call in calls:
			out.append(String(call.get("kind", "")))
		return out


class FakeGraphicsPort:
	extends GraphicsPort

	var window_modes: Array[String] = ["Windowed", "Borderless", "Fullscreen"]
	var window_mode_index: int = 0
	var cycle_count: int = 0
	var toggle_count: int = 0
	var svg_calls: Array[String] = []
	var svg_textures: Dictionary = {}
	var fullscreen: bool = false

	func get_window_mode_name() -> String:
		return window_modes[window_mode_index]

	func cycle_window_mode() -> void:
		cycle_count += 1
		window_mode_index = (window_mode_index + 1) % window_modes.size()

	func toggle_fullscreen() -> void:
		toggle_count += 1
		fullscreen = not fullscreen
		window_mode_index = window_modes.size() - 1 if fullscreen else 0

	func svg_texture(sprite_name: String) -> Texture2D:
		svg_calls.append(sprite_name)
		return svg_textures.get(sprite_name, null) as Texture2D


class FakeLogPort:
	extends LogPort

	var log_calls: Array[Dictionary] = []
	var enabled: bool = false

	func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
		log_calls.append({"kind": kind, "data": data.duplicate(true), "source": source})

	func is_log_enabled() -> bool:
		return enabled


class TestPorts:
	extends RefCounted

	var run: FakeRunPort = FakeRunPort.new()
	var settings: FakeSettingsPort = FakeSettingsPort.new()
	var audio: FakeAudioPort = FakeAudioPort.new()
	var effects: FakeEffectsPort = FakeEffectsPort.new()
	var graphics: FakeGraphicsPort = FakeGraphicsPort.new()
	var log_port: FakeLogPort = FakeLogPort.new()

	func _init() -> void:
		settings.audio = audio

	func to_app_ports() -> AppPorts:
		var ports := AppPorts.new()
		ports.run = run
		ports.settings = settings
		ports.audio = audio
		ports.effects = effects
		ports.graphics = graphics
		ports.log_port = log_port
		return ports

	func to_board_ports() -> BoardServicePorts:
		return BoardServicePorts.new(run, settings, audio, effects, log_port)


static func make() -> TestPorts:
	return TestPorts.new()


static func make_ports() -> AppPorts:
	return TestPorts.new().to_app_ports()


static func make_board_ports() -> BoardServicePorts:
	return TestPorts.new().to_board_ports()
