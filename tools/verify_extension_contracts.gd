extends SceneTree

## Built-in registry validation: SFX catalog, AI states, action catalog.

const Harness := preload("res://tools/test_harness.gd")
const Fixture := preload("res://tools/board_test_fixture.gd")
const Oracle := preload("res://tools/simulation_oracle.gd")
const ProjectSync := preload("res://tools/project_input_sync.gd")
const SoundScript := preload("res://scripts/sound_manager.gd")
const ManagerScript := preload("res://scripts/game_manager.gd")
const TestPorts := preload("res://tools/test_ports.gd")


var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY EXTENSION CONTRACTS ===")
	_test_builtin_registries_validate()
	_test_unknown_sfx_does_not_play_step()
	_test_volume_zero_mutes_bus_and_positive_unmutes()
	_test_music_stop_kills_tweens_and_music_volume_owner()
	_test_settings_controller_persistence_failure_signal()
	_test_typed_port_composition_and_recording()
	_test_enemy_ai_state_metadata_and_custom_registry()
	_test_entity_context_is_typed_and_shared()
	_test_typed_port_signals_forward_once()
	_test_catalog_and_project_input_events_exact_parity()
	_test_project_input_splice_pure_function()
	_test_overlay_buttons_do_not_overlap()
	_test_block_capability_registry_extends_everything()
	_test_sfx_registry_extension_loads_and_dispatches_real_stream()
	_test_maze_layout_properties_across_rounds_and_options()
	_test_music_defaults_and_legacy_fallback_policy()
	h.restore_user_files()
	quit(h.report("VERIFY EXTENSION CONTRACTS"))


func _test_unknown_sfx_does_not_play_step() -> void:
	var sound := root.get_node_or_null("SoundManager")
	h.expect(sound != null, "SoundManager autoload present")
	if sound != null:
		h.expect(not sound.has_stream_for_event(-1), "Unknown SFX event has no stream mapping")
		(sound.get("_warned_unknown_events") as Dictionary).clear()
		sound.call("play_sfx_config", 9999)
		sound.call("play_sfx_config", 9999)
		h.expect(not sound.has_stream_for_event(9999), "Unknown event playback stays unmapped and no-ops")
		h.expect_eq((sound.get("_warned_unknown_events") as Dictionary).size(), 1, "Unknown SFX event warns exactly once")


func _test_volume_zero_mutes_bus_and_positive_unmutes() -> void:
	var manager = root.get_node_or_null("SoundManager")
	h.expect(manager != null, "SoundManager autoload present")
	if manager == null:
		return
	manager.call("apply_sfx_volume", 0.0)
	var sfx_idx: int = AudioServer.get_bus_index(&"SFX")
	h.expect(sfx_idx >= 0 and AudioServer.is_bus_mute(sfx_idx), "SFX bus muted at volume 0.0")
	manager.call("apply_sfx_volume", 0.4)
	h.expect(not AudioServer.is_bus_mute(sfx_idx), "SFX bus unmuted at volume 0.4")
	manager.call("_set_bus_volume", &"Music", 0.0)
	var music_idx: int = AudioServer.get_bus_index(&"Music")
	h.expect(music_idx >= 0 and AudioServer.is_bus_mute(music_idx), "Music bus muted at volume 0.0")
	manager.call("_set_bus_volume", &"Music", 1.0)
	h.expect(not AudioServer.is_bus_mute(music_idx), "Music bus unmuted at volume 1.0")
	manager.call("apply_volumes_from_settings")


func _test_settings_controller_persistence_failure_signal() -> void:
	var tp = TestPorts.make()
	tp.settings.save_ok = false
	var controller := SettingsController.new(tp.settings, tp.graphics)
	var seen: Array = []
	controller.persistence_changed.connect(func(ok: bool, section: StringName) -> void: seen.append([ok, String(section)]))
	h.expect_eq(controller.cycle_sfx_volume(), 1.0, "Failed save still returns new in-memory SFX volume")
	h.expect_eq(tp.settings.save_calls, 1, "SFX cycle saves exactly once")
	h.expect_eq(controller.cycle_music_volume(), 0.6, "Failed save still returns new in-memory music volume")
	h.expect_eq(controller.toggle_stun_rule(), false, "Failed save still returns new in-memory stun value")
	h.expect_eq(tp.settings.save_calls, 3, "Each operation saves exactly once")
	h.expect_eq(seen.size(), 3, "Persistence signal emitted once per operation")
	h.expect(not controller.last_save_succeeded(), "last_save_succeeded is false after failed saves")
	tp.settings.save_ok = true
	controller.cycle_sfx_volume()
	h.expect(controller.last_save_succeeded(), "last_save_succeeded true after successful save")
	h.expect_eq(seen.size(), 4, "Success also emits persistence signal")


func _test_typed_port_composition_and_recording() -> void:
	var tp = TestPorts.make()
	var ports: AppPorts = tp.to_app_ports()
	ports.audio.play_sfx(SfxCatalog.Event.PUSH)
	h.expect_eq(tp.audio.sfx_calls.size(), 1, "Typed audio port records play_sfx")
	if tp.audio.sfx_calls.size() == 1:
		h.expect_eq(int(tp.audio.sfx_calls[0]["event"]), SfxCatalog.Event.PUSH, "Typed audio port records canonical event ordinal")
	ports.effects.spawn_crush_burst(Vector2(10, 20), Color.RED, 2)
	h.expect_eq(tp.effects.calls.size(), 1, "Typed effects port records crush burst")
	if tp.effects.calls.size() == 1:
		h.expect_eq(str(tp.effects.calls[0]["kind"]), "crush_burst", "Typed effects port records effect kind")
	ports.log_port.log_event("probe", {"x": 1})
	h.expect_eq(tp.log_port.log_calls.size(), 1, "Typed log port records telemetry")
	ports.run.add_score(25)
	h.expect_eq(tp.run.add_score_calls, [25], "Typed run port records add_score")
	# Real from_tree composition builds usable concrete ports.
	var tree_ports: AppPorts = AppPorts.for_tree(Engine.get_main_loop() as SceneTree)
	h.expect(tree_ports.run != null and tree_ports.run.has_run_state(), "for_tree run port has run state from autoload")
	h.expect(tree_ports.audio != null and tree_ports.settings != null and tree_ports.effects != null, "for_tree builds audio/settings/effects ports")
	h.expect(tree_ports.graphics != null and tree_ports.log_port != null, "for_tree builds graphics/log ports")


func _test_typed_port_signals_forward_once() -> void:
	var manager = ManagerScript.new() as ManagerScript
	manager.name = "PortProbeManager"
	root.add_child(manager)
	var port := GameManagerRunPort.new(manager)
	var seen: Array[int] = []
	port.score_changed.connect(func(v: int) -> void: seen.append(v))
	manager.add_score(10)
	h.expect_eq(seen, [10], "Concrete run port forwards score_changed exactly once")
	port.set_debug_hud(true)
	h.expect(manager.debug_hud, "Run port set_debug_hud writes manager field")
	var hud_seen: Array[bool] = []
	port.debug_hud_changed.connect(func(v: bool) -> void: hud_seen.append(v))
	port.set_debug_hud(true)
	h.expect_eq(hud_seen.size(), 0, "debug_hud_changed not re-emitted when value unchanged")
	port.set_debug_hud(false)
	h.expect_eq(hud_seen, [false], "debug_hud_changed emitted on change")
	root.remove_child(manager)
	manager.free()


func _test_enemy_ai_state_metadata_and_custom_registry() -> void:
	var custom_script := preload("res://tools/fixtures/custom_enemy_state.gd") as GDScript
	var registry: AIStates = AIStates.with_builtins()
	h.expect_eq(registry.validate_registry(), "", "AIStates registry validates built-ins")
	var spec := AIStateSpec.new(&"custom_bee", 100, custom_script, "CustomBee", "CUSTOM_BEE", "CUSTOM")
	h.expect(registry.register_spec(spec), "Custom AI state registers on fresh registry")
	h.expect(not registry.register_spec(spec), "Duplicate custom AI state rejected")
	h.expect(not AIStates.shared().register_spec(AIStateSpec.new(&"other_custom", 101, custom_script, "OtherCustom", "OTHER", "OTH")), "Shared AIStates registry refuses registration")
	h.expect_eq(registry.enum_for_key(&"custom_bee"), 100, "Custom registry maps key to assigned enum id")
	h.expect_eq(AIStates.enum_for(&"patrol"), AIStates.State.PATROL, "Legacy static enum_for unchanged")
	# Build a real enemy on the custom registry through a fixture board.
	var fx = Fixture.new()
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "AI Registry Test"
	cfg.seed = 4242
	cfg.layout = Harness.make_layout(15, 17, {Vector2i(7, 12): "P", Vector2i(3, 3): "E"})
	cfg.enemy_count = 4
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	var board: GridBoard = fx.make_board(cfg)
	board.ai_registry = registry
	var enemy: Enemy = board.factory.spawn_enemy(board, board.state, Vector2i(3, 3), 0.05, null)
	h.expect(enemy != null, "Enemy spawns on custom-registry board")
	if enemy != null:
		h.expect_eq(enemy.get_state_name(), "SPAWNING", "Built-in display name via registry metadata")
		h.expect(not enemy.is_hostile(), "Spawning is not hostile")
		enemy.fsm.transition_to(&"patrol")
		h.expect(enemy.is_hostile(), "Patrol is hostile via state metadata")
		h.expect(enemy.get_state_time_left() > 0.0, "Patrol time-left positive mid-state")
		enemy.fsm.transition_to(&"custom_bee")
		h.expect_eq(enemy.state, 100, "Custom state syncs assigned enum id")
		h.expect_eq(enemy.get_state_name(), "CUSTOM_BEE", "Custom display name from spec")
		h.expect(enemy.is_hostile(), "Custom state hostile via override")
		h.expect_near(enemy.get_state_time_left(), 3.0, 0.01, "Custom duration drives time-left")
		enemy.fsm.transition_to(&"stunned")
		h.expect(not enemy.is_hostile(), "Stunned built-in is not hostile")
	fx.free_board()


func _test_entity_context_is_typed_and_shared() -> void:
	var fx = Fixture.new()
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Context Test"
	cfg.seed = 4242
	cfg.layout = Harness.make_layout(15, 17, {Vector2i(7, 12): "P", Vector2i(5, 8): "B", Vector2i(3, 3): "E"})
	cfg.enemy_count = 2
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	var board: GridBoard = fx.make_board(cfg)
	h.expect(board.entity_context != null, "Board owns an entity context")
	h.expect(board.player != null and board.player.context == board.entity_context, "Player shares the board entity context")
	var blk: Block = board.blocks.values()[0] as Block
	h.expect(blk != null and blk.context == board.entity_context, "Block shares the board entity context")
	h.expect(board.entity_context.state == board.state, "Context state is the board MatchState")
	h.expect(board.entity_context.common != null and board.entity_context.block_system == board.block_system, "Context wires common and block system")
	h.expect(board.entity_context.peck_block_at(Vector2i(5, 8), Vector2i.RIGHT) in ["slid", "shattered", "cracked", "no_block"], "Context peck command delegates to block system")
	fx.free_board()


func _test_catalog_and_project_input_events_exact_parity() -> void:
	h.expect(not InputMap.has_action("action_kick"), "Retired action_kick absent from InputMap")
	for action in ActionCatalog.all_actions():
		var expected: Array[String] = Harness.event_signatures(ActionCatalog.default_events_for(action))
		var actual: Array[String] = Harness.event_signatures(InputMap.action_get_events(action))
		h.expect_eq(actual, expected, "Catalog/project parity for %s" % action)
	var pause_sigs: Array[String] = Harness.event_signatures(InputMap.action_get_events("pause"))
	h.expect(pause_sigs.size() == 3 and pause_sigs[1].begins_with("key:"), "Pause defaults include Escape between P and Start")


func _test_project_input_splice_pure_function() -> void:
	var managed: Array = ProjectSync.managed_action_names()
	var generated_blocks: PackedStringArray = []
	for name in managed:
		generated_blocks.append('%s={\n"gen":true\n}' % String(name))
	var generated_text: String = "[input]\n\n" + "\n".join(generated_blocks) + "\n"
	var original: String = '; header comment\n[application]\nconfig/name="Pango"\n\n[input]\n\ncustom_unmanaged={\n"x":1\n}\naction_kick={\n"old":true\n}\npause={\n"old":true\n}\n\n[physics]\n2d/default_gravity=400.0\n'
	var spliced: String = ProjectSync.splice_project_input_text(original, generated_text, managed)
	h.expect(spliced.begins_with('; header comment\n[application]\nconfig/name="Pango"\n'), "Splice: prefix byte-identical")
	h.expect(spliced.ends_with("\n[physics]\n2d/default_gravity=400.0\n"), "Splice: suffix byte-identical")
	h.expect(not spliced.contains("action_kick"), "Splice: retired action_kick removed")
	h.expect(spliced.contains("custom_unmanaged={"), "Splice: unmanaged action preserved")
	var blocks: Dictionary = ProjectSync.parse_input_blocks(spliced)
	var order: Array = []
	for name in managed:
		order.append(String(name))
		h.expect(blocks.has(String(name)), "Splice: managed block present %s" % String(name))
	var pause_pos: int = spliced.find("pause={")
	var peck_pos: int = spliced.find("action_peck={")
	h.expect(peck_pos >= 0 and pause_pos > peck_pos, "Splice: managed order follows catalog (peck before pause)")


func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node is Button and (node as Button).is_visible_in_tree():
		out.append(node as Button)
	for child in node.get_children():
		_collect_buttons(child, out)


func _test_overlay_buttons_do_not_overlap() -> void:
	var scenes: Array[String] = [
		"res://scenes/title_screen.tscn",
		"res://scenes/pause_menu.tscn",
		"res://scenes/game_over.tscn",
		"res://scenes/level_complete.tscn",
	]
	for scene_path in scenes:
		var packed := load(scene_path) as PackedScene
		h.expect(packed != null, "Overlay scene loads: " + scene_path.get_file())
		if packed == null:
			continue
		var inst: Node = packed.instantiate()
		root.add_child(inst)
		if scene_path.contains("title_screen"):
			inst.set("current_mode", 2)
			inst.call("_rebuild_content")
		var buttons: Array[Button] = []
		_collect_buttons(inst, buttons)
		var overlap_found: bool = false
		for i in range(buttons.size()):
			for j in range(i + 1, buttons.size()):
				if buttons[i].get_global_rect().intersects(buttons[j].get_global_rect()):
					overlap_found = true
					print("        overlap: %s vs %s" % [buttons[i].text, buttons[j].text])
		h.expect(not buttons.is_empty() and not overlap_found, "Overlay buttons do not overlap: " + scene_path.get_file())
		# GameOver caption geometry: caption labels must not reach the value column.
		if scene_path.contains("game_over"):
			var caption_ok: bool = true
			var stack: Array[Node] = [inst]
			while not stack.is_empty():
				var node: Node = stack.pop_back()
				if node is Label and String((node as Label).text).strip_edges() == "FINAL SCORE":
					if (node as Label).size.x < 200.0:
						caption_ok = false
				for child in node.get_children():
					stack.append(child)
			h.expect(caption_ok, "GameOver final-score caption has proper column width")
		root.remove_child(inst)
		inst.free()


func _test_block_capability_registry_extends_everything() -> void:
	var source_hash_before: String = Oracle.sha256_hex_of_file("res://scripts/grid/block_system.gd")
	var catalog: BlockCatalog = BlockCatalog.with_builtins()
	var spec417 := BlockSpec.new(417, ["C"], true, true, true, true, true, true, false, false, BlockSpec.CountClass.STANDARD, true, -1, BlockSpec.ImpactClass.STANDARD, true, 2, "block", null)
	var spec418 := BlockSpec.new(418, ["F"], false, true, false, false, false, false, false, false, BlockSpec.CountClass.OTHER, false, 2, BlockSpec.ImpactClass.STANDARD, false, 2, "block", null)
	h.expect(catalog.register_spec(spec417), "Custom standard kind 417 registers")
	h.expect(catalog.register_spec(spec418), "Custom capped kind 418 registers")
	h.expect(not catalog.register_spec(spec417), "Duplicate kind registration rejected")
	h.expect(not BlockCatalog.shared().register_spec(BlockSpec.new(419, ["Q"], true, true, true, true, true, true, false, false, BlockSpec.CountClass.STANDARD, true, -1, BlockSpec.ImpactClass.STANDARD, true, 2, "block", null)), "Shared catalog refuses registration")
	h.expect_eq(catalog.spec_for_char("C").kind, 417, "Catalog maps legend char C to kind 417")
	# Default catalog rejects the custom char at parse guard.
	var plain_cfg := LevelConfig.new()
	plain_cfg.layout = Harness.make_layout(15, 17, {Vector2i(7, 12): "P", Vector2i(5, 8): "C"})
	h.expect_eq(plain_cfg.parse_layout_typed().status, LayoutParseResult.Status.INVALID, "Custom char rejected under default catalog")
	# Full board load with the custom catalog.
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Custom Kinds"
	cfg.seed = 99
	cfg.block_catalog = catalog
	cfg.layout = (
		Harness
		. make_layout(
			15,
			17,
			{
				Vector2i(7, 12): "P",
				Vector2i(3, 3): "E",
				Vector2i(5, 8): "C",
				Vector2i(6, 8): "C",
				Vector2i(9, 8): "F",
				Vector2i(10, 8): "F",
				Vector2i(11, 8): "F",
				Vector2i(12, 8): "X",
			}
		)
	)
	cfg.enemy_count = 2
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(cfg)
	h.expect(board.state.block_catalog == catalog, "State carries the configured block catalog")
	h.expect_eq(board.state.count_for_kind(417), 2, "Custom kind counted in kind_counts")
	h.expect_eq(board.state.count_for_kind(418), 2, "Capped kind counts only up to its cap in layout")
	h.expect_eq(board.state.block_count, 3, "STANDARD-class custom kinds count into block_count, OTHER does not")
	var custom_blk: Block = board.state.blocks.get(Vector2i(5, 8), null) as Block
	h.expect(custom_blk != null and custom_blk.kind == 417, "Spawned block carries custom kind 417")
	h.expect(custom_blk != null and custom_blk.spec == catalog.spec_for_kind(417), "Spawned block caches its BlockSpec")
	h.expect(custom_blk != null and custom_blk.spec.slow_pushable, "Custom spec slow-push capability honored")
	h.expect_eq(board.peck_block_at(Vector2i(6, 8), Vector2i.RIGHT), "slid", "Custom peckable block launches on peck")
	# Factory cap refuses a third 418 spawn on a free cell.
	var refused: Block = board.factory.spawn_block(board, board.state, Vector2i(4, 4), 418, 1, false)
	h.expect(refused == null, "Factory refuses spawn beyond max_per_level")
	var accepted: Block = board.factory.spawn_block(board, board.state, Vector2i(4, 4), 417, 1, false)
	h.expect(accepted != null and accepted.kind == 417, "Factory spawns uncapped custom kind")
	fx.assert_invariants("CustomKinds", h)
	fx.free_board()
	h.expect_eq(Oracle.sha256_hex_of_file("res://scripts/grid/block_system.gd"), source_hash_before, "Production sources unchanged by runtime registration")


func _test_sfx_registry_extension_loads_and_dispatches_real_stream() -> void:
	var catalog: SfxCatalog = SfxCatalog.with_builtins()
	var ok: bool = (
		catalog
		. register_spec(
			{
				"id": 101,
				"name": "TEST_CHIME",
				"stem": "test_chime",
				"stream_paths": ["res://assets/sounds/step.wav"],
				"volume_db_min": -2.0,
				"volume_db_max": 0.0,
				"pitch_min": 1.0,
				"pitch_max": 1.0,
				"max_polyphony": 2,
			}
		)
	)
	h.expect(ok, "Custom SFX spec registers on isolated catalog")
	h.expect(not catalog.register_spec({"id": 101, "name": "DUP", "stem": "dup", "stream_paths": ["res://assets/sounds/step.wav"], "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2}), "Duplicate custom spec rejected")
	h.expect(not SfxCatalog.shared().register_spec({"id": 101, "name": "DUP", "stem": "dup", "stream_paths": ["res://assets/sounds/step.wav"], "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2}), "Shared SFX catalog refuses registration")
	h.expect(not SfxCatalog.shared().is_registered(101), "Shared SFX catalog unaffected by isolated registration")
	var manager = SoundScript.new()
	manager.name = "AudioExtensionProbe"
	root.add_child(manager)
	manager.set("catalog", catalog)
	manager.call("load_streams")
	var expected_stream: AudioStream = ResourceLoader.load("res://assets/sounds/step.wav") as AudioStream
	var got: AudioStream = manager.call("stream_for_event", 101) as AudioStream
	h.expect(got != null and got == expected_stream, "Custom event resolves the real loaded stream")
	h.expect(bool(manager.call("has_stream_for_event", 101)), "Custom event has a loaded stream")
	h.expect(not (manager.call("stream_variants_for_event", 101) as Array).is_empty(), "Custom event variants non-empty")
	manager.set("_silent_driver", true)
	manager.call("play_sfx_config", 101)
	manager.set("_silent_driver", false)
	(manager.get("_recent_events") as Dictionary).clear()
	manager.call("play_sfx_config", 101)
	var dispatched: bool = false
	for player in manager.get("_one_shot_players"):
		var asp := player as AudioStreamPlayer
		if asp != null and asp.stream == expected_stream and asp.playing:
			dispatched = true
	h.expect(dispatched, "Custom event dispatch assigns pooled player stream and plays (Dummy)")
	root.remove_child(manager)
	manager.free()


func _layout_has_no_2x2_plaza(rows: PackedStringArray) -> bool:
	var open_chars: Array[String] = [".", "P", "E"]
	for y in range(rows.size() - 1):
		for x in range(rows[y].length() - 1):
			var all_open: bool = true
			for dy in [0, 1]:
				for dx in [0, 1]:
					if not open_chars.has(rows[y + dy].substr(x + dx, 1)):
						all_open = false
			if all_open:
				return false
	return true


func _test_maze_layout_properties_across_rounds_and_options() -> void:
	for rn in range(1, 101):
		var rows: PackedStringArray = LevelCatalog.get_round_config(rn).layout
		var rectangular: bool = rows.size() > 0
		for row in rows:
			if row.length() != rows[0].length():
				rectangular = false
		h.expect(rectangular, "Maze round %d rectangular" % rn)
		h.expect(_layout_has_no_2x2_plaza(rows), "Maze round %d has no 2x2 open plaza" % rn)
		var dcount: int = 0
		for row in rows:
			dcount += row.count("D")
		h.expect_eq(dcount, 3, "Maze round %d has exactly 3 diamonds" % rn)
	# Custom options domain + generation safety.
	var bad_even := MazeOptions.from_legacy_args(1)
	bad_even.width = 16
	h.expect(not bad_even.validate().is_empty(), "MazeOptions rejects even width")
	var bad_small := MazeOptions.from_legacy_args(1)
	bad_small.width = 5
	bad_small.height = 5
	h.expect(not bad_small.validate().is_empty(), "MazeOptions rejects below-minimum dimensions")
	var bad_huge := MazeOptions.from_legacy_args(1)
	bad_huge.width = 65
	h.expect(not bad_huge.validate().is_empty(), "MazeOptions rejects over-cap width")
	h.expect_eq(MazeBuilder.generate_with_options(bad_even).size(), 0, "Invalid options produce empty layout")
	for dims in [[7, 9], [9, 9], [15, 17], [21, 31]]:
		var opts := MazeOptions.from_legacy_args(777)
		opts.width = int(dims[0])
		opts.height = int(dims[1])
		h.expect_eq(opts.validate(), "", "MazeOptions valid for %dx%d" % [int(dims[0]), int(dims[1])])
		var rows: PackedStringArray = MazeBuilder.generate_with_options(opts)
		var ok_dims: bool = rows.size() == int(dims[1])
		for row in rows:
			if row.length() != int(dims[0]):
				ok_dims = false
		h.expect(ok_dims, "Custom maze dimensions honored %dx%d" % [int(dims[0]), int(dims[1])])
		h.expect(_layout_has_no_2x2_plaza(rows), "Custom maze %dx%d has no 2x2 plaza" % [int(dims[0]), int(dims[1])])


func _test_music_defaults_and_legacy_fallback_policy() -> void:
	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager present for music defaults test")
	if gm == null:
		return
	var path: String = GameConfigPersistence.default_config_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_write_text_file(path, "{corrupt")
	gm.call("load_game")
	h.expect_eq(float(gm.get("music_volume")), GameTuning.DEFAULT_MUSIC_VOLUME, "Corrupt config music falls back to canonical default")
	_write_text_file(path, JSON.stringify({"app": "pango", "version": 1, "settings": {}}))
	gm.call("load_game")
	h.expect_eq(float(gm.get("music_volume")), GameTuning.DEFAULT_MUSIC_VOLUME, "Fresh v1 missing music falls back to canonical default")
	# Legacy migration: remove JSON, write legacy save.cfg without music key.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var legacy := ConfigFile.new()
	legacy.set_value("pango", "high_score", 12)
	legacy.save("user://save.cfg")
	gm.call("load_game")
	h.expect_eq(float(gm.get("music_volume")), GameTuning.LEGACY_MUSIC_FALLBACK_VOLUME, "Legacy cfg missing music uses legacy fallback")
	var legacy2 := ConfigFile.new()
	legacy2.set_value("pango", "music_volume", 0.65)
	legacy2.save("user://save.cfg")
	gm.call("load_game")
	h.expect_eq(float(gm.get("music_volume")), 0.65, "Legacy explicit music volume preserved")
	DirAccess.remove_absolute("user://save.cfg")
	gm.call("load_game")


func _test_music_stop_kills_tweens_and_music_volume_owner() -> void:
	var manager = SoundScript.new()
	manager.name = "AudioTweenProbe"
	root.add_child(manager)
	manager.set("_silent_driver", false)
	manager.set("_initialized", true)
	manager.call("apply_music_volume", 0.5)
	var music_bus_idx: int = AudioServer.get_bus_index(&"Music")
	var music_bus_mute_before: bool = AudioServer.is_bus_mute(music_bus_idx) if music_bus_idx >= 0 else false
	manager.call("play_music", "title", 0.5)
	var active: AudioStreamPlayer = manager.call("active_music_player") as AudioStreamPlayer
	h.expect(active != null and is_equal_approx(active.volume_db, linear_to_db(0.5)), "Music volume applies per-player target dB")
	manager.call("apply_music_volume", 0.0)
	h.expect(active != null and active.volume_db <= -79.0, "Music volume 0 mutes active player dB")
	manager.call("apply_music_volume", 0.4)
	h.expect(active != null and is_equal_approx(active.volume_db, linear_to_db(0.4)), "Music volume positive restores player dB")
	if music_bus_idx >= 0:
		h.expect_eq(AudioServer.is_bus_mute(music_bus_idx), music_bus_mute_before, "Music volume owner does not toggle Music bus")
	manager.call("play_music", "title", 0.5)
	h.expect(manager.get("_music_fade_tween") != null, "Music transition creates fade tween")
	manager.call("stop_music")
	h.expect(manager.get("_music_fade_tween") == null, "stop_music kills active fade tween")
	h.expect_eq(str(manager.call("current_track")), "", "stop_music clears current track")
	h.expect(active == null or not active.playing, "stop_music stops active player")
	manager.call("play_music", "title", 0.0)
	manager.call("pause_music", 0.5)
	h.expect(manager.get("_music_pause_tween") != null, "pause_music creates pause tween")
	manager.call("stop_music")
	h.expect(manager.get("_music_pause_tween") == null, "stop_music kills active pause tween")
	root.remove_child(manager)
	manager.free()


func _write_text_file(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _test_builtin_registries_validate() -> void:
	var sfx_error: String = SfxCatalog.validate()
	h.expect_eq(sfx_error, "", "SfxCatalog.validate reports no errors")
	h.expect(SfxCatalog.ordinal_of("STEP") >= 0, "SfxCatalog resolves STEP")
	h.expect(SfxCatalog.ordinal_of("PECK") >= 0, "SfxCatalog resolves PECK alias")
	h.expect_eq(SfxCatalog.ordinal_of("PECK"), SfxCatalog.Event.KICK, "Canonical PECK alias matches KICK")
	h.expect_eq(SfxCatalog.ordinal_of("kick"), -1, "SFX names are case-sensitive")
	h.expect_eq(SfxCatalog.ordinal_of("NO_SUCH_EVENT_XYZ"), -1, "Unknown SFX ordinal is -1 (no STEP fallback)")
	h.expect(GameTuning.is_muted_linear(0.0), "Volume 0.0 mutes")
	h.expect(not GameTuning.is_muted_linear(0.2), "Volume 0.2 does not mute")
	h.expect_eq(GameTuning.DEFAULT_MUSIC_VOLUME, 0.4, "Canonical default music volume is 0.4")
	h.expect_eq(GameTuning.DEFAULT_MUSIC_FADE, 0.25, "Canonical music fade default is 0.25")
	h.expect_eq(GameTuning.LEGACY_MUSIC_FALLBACK_VOLUME, 0.35, "Legacy music fallback volume is 0.35")
	var registry: SfxCatalog = SfxCatalog.with_builtins()
	for ord in registry.event_ids():
		var mix: SfxMixConfig = registry.mix_config_for_ordinal(ord)
		h.expect(mix != null and is_same(mix, registry.mix_config_for_ordinal(ord)), "Mix config is cached per ordinal %d" % ord)
		h.expect_eq(mix.to_dictionary(), registry.config_for_ordinal(ord), "Cached typed mix config equals dictionary snapshot for ordinal %d" % ord)
		h.expect_eq(registry.config_for_ordinal(ord), SfxCatalog.config_for_event(ord), "Candidate config matches static for ordinal %d" % ord)
	var shatter_paths: PackedStringArray = SfxCatalog.stream_paths_for_spec(registry.spec_for_ordinal(SfxCatalog.Event.SHATTER))
	h.expect_eq(Array(shatter_paths), ["res://assets/sounds/shatter_01.wav", "res://assets/sounds/shatter_02.wav"], "SfxCatalog resolves sorted built-in variant paths")
	h.expect(SfxCatalog.stream_paths_for_spec({"files": ["bad.txt"]}).is_empty(), "SfxCatalog rejects invalid stream extension")
	h.expect(SfxCatalog.stream_paths_for_spec({"files": []}).is_empty(), "SfxCatalog rejects empty file list")
	h.expect(SfxCatalog.stream_paths_for_spec({"files": ["a.wav", "a.wav"]}).is_empty(), "SfxCatalog rejects duplicate stream entries")
	h.expect_eq(Array(SfxCatalog.stream_paths_for_spec({"stream_paths": ["res://custom/b.wav", "res://custom/a.wav"]})), ["res://custom/a.wav", "res://custom/b.wav"], "SfxCatalog sorts explicit stream paths")
	for action in ActionCatalog.all_actions():
		h.expect(not ActionCatalog.label_for(action).is_empty(), "ActionCatalog label for " + action)
		h.expect(not ActionCatalog.default_events_for(action).is_empty(), "ActionCatalog defaults for " + action)
	for key in AIStates.order():
		var value: int = AIStates.enum_for(key)
		h.expect(value >= 0, "AIStates enum_for %s" % str(key))
		h.expect(AIStates.script_for(key) != null, "AIStates script_for %s" % str(key))
		h.expect_eq(AIStates.key_for(value), key, "AIStates round-trip for %s" % str(key))
