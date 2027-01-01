extends SceneTree

## Contract parity for the shared typed port fakes and concrete adapters.
## Tests are written before production migration so every later refactor keeps
## the same port-level behavior.

const Harness := preload("res://tools/test_harness.gd")
const TestPorts := preload("res://tools/test_ports.gd")

var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY PORT CONTRACTS ===")
	_test_fake_ports_construct_and_record()
	_test_audio_override_conversion_contract()
	_test_concrete_adapters_are_wired()
	_test_run_port_signal_forwarding_parity()
	_test_settings_port_fake_semantics()
	_test_fake_effects_and_graphics_and_log()
	h.restore_user_files()
	quit(h.report("VERIFY PORT CONTRACTS"))


func _test_fake_ports_construct_and_record() -> void:
	var tp = TestPorts.make()
	var app_ports: AppPorts = tp.to_app_ports()
	h.expect(app_ports.run is RunStatePort, "Fake bundle exposes RunStatePort")
	h.expect(app_ports.settings is SettingsPort, "Fake bundle exposes SettingsPort")
	h.expect(app_ports.audio is AudioPort, "Fake bundle exposes AudioPort")
	h.expect(app_ports.effects is EffectsPort, "Fake bundle exposes EffectsPort")
	h.expect(app_ports.graphics is GraphicsPort, "Fake bundle exposes GraphicsPort")
	h.expect(app_ports.log_port is LogPort, "Fake bundle exposes LogPort")
	h.expect(tp.run.has_run_state(), "Fake run port reports run state available")
	var board_ports: BoardServicePorts = tp.to_board_ports()
	h.expect(board_ports.run == tp.run and board_ports.settings == tp.settings and board_ports.audio == tp.audio, "Fake board bundle reuses same role ports")
	h.expect(board_ports.effects == tp.effects and board_ports.log_port == tp.log_port, "Fake board bundle carries effects and log")


func _test_audio_override_conversion_contract() -> void:
	var tp = TestPorts.make()
	var audio: AudioPort = tp.audio
	audio.play_sfx_overrides(SfxCatalog.Event.STEP, {"volume_db": -3.0, "pitch": 1.25, "pan": 0.5})
	h.expect_eq(tp.audio.override_calls.size(), 1, "Override call recorded once")
	h.expect_eq(tp.audio.sfx_calls.size(), 1, "Override call converts to exactly one typed play_sfx call")
	if tp.audio.sfx_calls.size() == 1:
		var call: Dictionary = tp.audio.sfx_calls[0]
		h.expect_eq(int(call["event"]), SfxCatalog.Event.STEP, "Override preserves event ordinal")
		h.expect_near(float(call["volume_db"]), -3.0, 0.0001, "Override preserves volume_db")
		h.expect_near(float(call["pitch"]), 1.25, 0.0001, "Override preserves pitch")
		h.expect_near(float(call["extra_volume_db"]), -1.0, 0.0001, "Override maps pan to extra dB attenuation")
	audio.play_sfx_overrides(SfxCatalog.Event.BUMP, {})
	h.expect_eq(tp.audio.sfx_calls.size(), 2, "Empty overrides still route through typed play_sfx")
	if tp.audio.sfx_calls.size() == 2:
		var empty: Dictionary = tp.audio.sfx_calls[1]
		h.expect(is_nan(float(empty["volume_db"])), "Missing volume override remains NAN")
		h.expect(is_nan(float(empty["pitch"])), "Missing pitch override remains NAN")
		h.expect_near(float(empty["extra_volume_db"]), 0.0, 0.0001, "Missing pan yields zero extra dB")


func _test_concrete_adapters_are_wired() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var ports: AppPorts = AppPorts.for_tree(tree)
	h.expect(ports != null and ports.run != null and ports.settings != null and ports.audio != null, "AppPorts.for_tree supplies run/settings/audio")
	h.expect(ports.effects != null and ports.graphics != null and ports.log_port != null, "AppPorts.for_tree supplies effects/graphics/log")
	if ports == null or ports.run == null:
		return
	h.expect(ports.run.has_run_state(), "Concrete run adapter has GameManager run state")
	h.expect(ports.run.get_game_state() is StringName, "Concrete run adapter returns StringName state")
	h.expect(ports.settings.is_stun_enabled_global() is bool, "Concrete settings adapter returns typed bool")
	h.expect(ports.audio.current_track() is String, "Concrete audio adapter returns typed track string")
	h.expect(ports.graphics.get_window_mode_name() is String, "Concrete graphics adapter returns typed mode name")
	h.expect(ports.log_port.is_log_enabled() is bool, "Concrete log adapter returns typed enabled bool")
	var probe_texture: Texture2D = ports.graphics.svg_texture("block")
	h.expect(probe_texture != null, "Concrete graphics adapter serves SVG textures through SvgManager")


func _test_run_port_signal_forwarding_parity() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var manager: Node = tree.root.get_node_or_null("GameManager")
	h.expect(manager != null, "GameManager autoload present for signal parity")
	if manager == null:
		return
	var ports: AppPorts = AppPorts.for_tree(tree)
	var seen: Array = []
	ports.run.score_changed.connect(func(v: int) -> void: seen.append(["score", v]))
	ports.run.lives_changed.connect(func(v: int) -> void: seen.append(["lives", v]))
	ports.run.round_changed.connect(func(v: int) -> void: seen.append(["round", v]))
	ports.run.game_state_changed.connect(func(v: StringName) -> void: seen.append(["state", v]))
	manager.emit_signal("score_changed", 777)
	manager.emit_signal("lives_changed", 5)
	manager.emit_signal("round_changed", 9)
	manager.emit_signal("game_state_changed", &"paused")
	h.expect(seen.has(["score", 777]), "RunStatePort forwards score_changed once with value")
	h.expect(seen.has(["lives", 5]), "RunStatePort forwards lives_changed once with value")
	h.expect(seen.has(["round", 9]), "RunStatePort forwards round_changed once with value")
	h.expect(seen.has(["state", &"paused"]), "RunStatePort forwards game_state_changed once with StringName")


func _test_settings_port_fake_semantics() -> void:
	var tp = TestPorts.make()
	var settings = tp.settings
	settings.set_sfx_volume(0.6)
	h.expect_near(settings.get_sound_fx_volume(), 0.6, 0.0001, "Fake settings stores SFX volume")
	h.expect_eq(tp.audio.sfx_volume_applied, [0.6], "Fake settings applies SFX volume to wired audio port")
	settings.set_music_volume(0.2)
	h.expect_near(settings.get_music_volume(), 0.2, 0.0001, "Fake settings stores music volume")
	h.expect_eq(tp.audio.music_volume_applied, [0.2], "Fake settings applies music volume to wired audio port")
	settings.set_stun_enabled_global(false)
	h.expect(not settings.is_stun_enabled_global(), "Fake settings toggles stun rule")
	settings.save_ok = false
	h.expect(not settings.save_game(), "Fake settings can report failed save")
	h.expect_eq(settings.save_calls, 1, "Fake settings counts save attempts")


func _test_fake_effects_and_graphics_and_log() -> void:
	var tp = TestPorts.make()
	tp.effects.spawn_crush_burst(Vector2(1, 2), Color.RED, 2)
	tp.effects.spawn_score_text(Vector2(1, 2), "+100", Color.GOLD, 20)
	tp.effects.clear_effects()
	tp.effects.set_sim_frozen(true)
	h.expect_eq(tp.effects.kinds(), ["crush_burst", "score_text", "clear_effects", "set_sim_frozen"], "Fake effects records typed call order")
	h.expect(tp.effects.sim_frozen, "Fake effects records sim frozen state")
	var first_mode: String = tp.graphics.get_window_mode_name()
	tp.graphics.cycle_window_mode()
	h.expect(tp.graphics.get_window_mode_name() != first_mode and tp.graphics.cycle_count == 1, "Fake graphics cycles window mode")
	tp.graphics.toggle_fullscreen()
	h.expect(tp.graphics.toggle_count == 1 and tp.graphics.get_window_mode_name() == "Fullscreen", "Fake graphics toggles fullscreen")
	tp.log_port.enabled = true
	tp.log_port.log_event("test_event", {"answer": 42}, "suite")
	h.expect_eq(tp.log_port.log_calls.size(), 1, "Fake log records events")
	h.expect(tp.log_port.is_log_enabled(), "Fake log reports enabled state")
