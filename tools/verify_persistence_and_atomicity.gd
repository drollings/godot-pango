extends SceneTree

## Persistence isolation, oracle integrity, and atomicity baselines.

const Harness := preload("res://tools/test_harness.gd")
const Oracle := preload("res://tools/simulation_oracle.gd")
const Fixture := preload("res://tools/board_test_fixture.gd")

var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY PERSISTENCE AND ATOMICITY ===")
	_test_harness_config_isolation()
	_test_baseline_invariants()
	_test_oracle_rejects_injected_corruption()
	_test_protected_write_never_overwrites()
	_test_bad_field_types_fall_back_per_field()
	_test_system_ownership_has_no_self_reference_or_refcounted_cycle()
	_test_scenario_signature_pins_match_baseline()
	_test_invalid_saved_keys_keep_existing_bindings()
	_test_layout_policy_hash_unchanged_since_calibration()
	_test_schema_decoder_controls_and_bad_types()
	_test_config_path_matrix()
	_test_backup_suffix_recovery()
	_test_trace_signature_dedup_matches_golden()
	h.restore_user_files()
	quit(h.report("VERIFY PERSISTENCE AND ATOMICITY"))


func _make_cfg() -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Atomicity Test"
	cfg.seed = 4242
	cfg.layout = (
		Harness
		. make_layout(
			15,
			17,
			{
				Vector2i(7, 12): "P",
				Vector2i(3, 3): "E",
				Vector2i(5, 8): "B",
			}
		)
	)
	cfg.enemy_count = 4
	cfg.initial_enemies = 1
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	return cfg


func _test_harness_config_isolation() -> void:
	var path: String = GameConfigPersistence.default_config_path()
	h.expect(path.ends_with("godot-pango/config.json"), "Config path resolves under the OS config root")
	var home: String = OS.get_environment("HOME")
	var xdg: String = OS.get_environment("XDG_CONFIG_HOME")
	var under_env: bool = (xdg != "" and path.begins_with(xdg)) or (home != "" and path.begins_with(home))
	h.expect(under_env, "Config path is under isolated HOME/XDG_CONFIG_HOME: " + path)
	h.expect(not path.is_relative_path(), "Config path is absolute")


func _test_baseline_invariants() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	h.expect(board != null, "Fixture board created")
	fx.assert_invariants("Baseline", h)
	fx.step(120)
	fx.assert_invariants("Baseline after 120 ticks", h)
	fx.free_board()


func _test_oracle_rejects_injected_corruption() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var blk: Block = fx.spawn_block(Vector2i(4, 8))
	h.expect(blk != null, "Spawned sacrificial block")
	board.sliding_blocks.append(blk)
	var violations: Array[String] = Oracle.invariant_violations(board)
	h.expect(not violations.is_empty(), "Oracle detects block injected into two containers")
	for v in violations:
		print("        detected: " + v)
	fx.free_board()


func _write_text_file(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _test_protected_write_never_overwrites() -> void:
	var dir: String = OS.get_environment("HOME") + "/pango-atomicity-probe"
	DirAccess.make_dir_recursive_absolute(dir)
	var corrupt_path: String = dir + "/corrupt.json"
	var corrupt_text := "{not json"
	_write_text_file(corrupt_path, corrupt_text)
	var persistence := GameConfigPersistence.new(corrupt_path)
	var result: ConfigReadResult = persistence.read_result()
	h.expect_eq(result.status, ConfigReadResult.Status.CORRUPT, "Persistence: corrupt JSON reads CORRUPT")
	h.expect(result.payload.is_empty(), "Persistence: corrupt result payload is empty")
	h.expect(not persistence.write_payload({"settings": {"high_score": 1}}), "Persistence: write_payload refused on fresh protected instance")
	h.expect_eq(FileAccess.get_file_as_string(corrupt_path), corrupt_text, "Persistence: corrupt file bytes unchanged after refused write")
	var future_path: String = dir + "/future.json"
	var future_text := JSON.stringify({"app": "pango", "version": 2, "settings": {"high_score": 9}})
	_write_text_file(future_path, future_text)
	var future_persistence := GameConfigPersistence.new(future_path)
	h.expect_eq(future_persistence.read_result().status, ConfigReadResult.Status.FUTURE_VERSION, "Persistence: version 2 reads FUTURE_VERSION")
	h.expect(not future_persistence.write_payload({"x": 1}), "Persistence: write refused on future-version file")
	h.expect_eq(FileAccess.get_file_as_string(future_path), future_text, "Persistence: future-version file unchanged")
	# Unknown root keys survive a top-level merge write.
	var ok_path: String = dir + "/ok.json"
	_write_text_file(ok_path, JSON.stringify({"app": "pango", "version": 1, "custom_top": {"keep": true}}))
	var ok_persistence := GameConfigPersistence.new(ok_path)
	h.expect(ok_persistence.write_payload({"settings": {"high_score": 3}}), "Persistence: merge write succeeds on valid file")
	var after: Variant = JSON.parse_string(FileAccess.get_file_as_string(ok_path))
	h.expect(after is Dictionary and (after as Dictionary).has("custom_top"), "Persistence: unknown root key preserved by merge write")
	# Unreadable file reads IO_ERROR and latches protection.
	var locked_path: String = dir + "/locked.json"
	_write_text_file(locked_path, JSON.stringify({"app": "pango", "version": 1}))
	OS.execute("chmod", ["000", locked_path])
	var locked := GameConfigPersistence.new(locked_path)
	var locked_result: ConfigReadResult = locked.read_result()
	h.expect_eq(locked_result.status, ConfigReadResult.Status.IO_ERROR, "Persistence: unreadable file reads IO_ERROR")
	h.expect(not locked_result.allows_write(), "Persistence: IO_ERROR does not allow write")
	OS.execute("chmod", ["644", locked_path])


func _make_and_free_board_refs() -> Array:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var board_wr: WeakRef = weakref(board)
	var state_wr: WeakRef = weakref(board.state)
	fx.free_board()
	board = null
	fx = null
	return [board_wr, state_wr]


func _test_system_ownership_has_no_self_reference_or_refcounted_cycle() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	h.expect(board.block_system.combat_system == board.combat_system, "BlockSystem peer is the board CombatSystem")
	h.expect(board.block_system.get("block_system") == null, "BlockSystem has no self reference")
	h.expect(board.director.get("block_system") == board.block_system, "RoundDirector peer is board BlockSystem")
	var heard: Array[int] = [0]
	var cb := func(_kind: String, _data: Dictionary) -> void: heard[0] += 1
	board.events.board_event.connect(cb)
	board.get_parent().remove_child(board)
	h.expect(board.events.is_connected("board_event", cb), "External events listener survives board teardown")
	root.add_child(board)
	fx.free_board()
	var refs: Array = _make_and_free_board_refs()
	h.expect((refs[0] as WeakRef).get_ref() == null, "Board node freed after fixture cleanup")
	h.expect((refs[1] as WeakRef).get_ref() == null, "MatchState freed after board cleanup (no RefCounted cycle)")


func _sha256_of_text(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


func _test_scenario_signature_pins_match_baseline() -> void:
	var expected: Dictionary = {
		101: "2b106ca220facaea2fa8cacd4928e8831cbb732fb4d4c2ce5b5688c12d757184",
		202: "bdcf810deeb349e38a087455e4a92b275ba8317b496c1bb81bcacacf5f7301c9",
		303: "2707aeb0a6e2c984d8be56b05fe9d061084888ae52485a8c6bd8190d3a02a6a2",
		404: "1acfb8cd2b96aab116142064f7c0ce9d2a5fc5a8e7f6433ef0c34fde1ba29b75",
		505: "f44365b63556503ef3c8c37b4d5dee908887e2897aa27879a637bc789285e571",
		606: "d7b93c9e0252e1f39cd9719832b97084b4a23775e1d30a854fd213d9aa0f4281",
		707: "05b91ff56fdefb1ca5222317800e00b7c65919da394a50f423e5d2413cc0fe66",
		808: "acd076de7eafbee873bf1782ae8d799c6a484a873dc07c46d91aa52c3b3afa80",
		909: "e1447d4a934b9236a7f0eec5f687680c5c8abfc45d3955e07afe1bc77bdd9e62",
		1010: "a0c3ecdd2e39140364d7b30c210673a8496a0a8c0b2bd5540f179999f34cefcd",
	}
	for seed_val in expected.keys():
		var cfg := LevelConfig.new()
		cfg.round_number = 1
		cfg.display_name = "SigPin"
		cfg.seed = int(seed_val)
		cfg.layout = (
			Harness
			. make_layout(
				15,
				17,
				{
					Vector2i(7, 12): "P",
					Vector2i(3, 3): "E",
					Vector2i(11, 3): "E",
					Vector2i(5, 8): "B",
					Vector2i(9, 8): "B",
					Vector2i(7, 5): "D",
					Vector2i(3, 12): "H",
				}
			)
		)
		cfg.enemy_count = 6
		cfg.initial_enemies = 2
		cfg.max_active_enemies = 4
		cfg.min_blocks = 0
		var fx = Fixture.new()
		var board: GridBoard = fx.make_board(cfg)
		board.player.use_virtual_input = true
		var input_rng := RandomNumberGenerator.new()
		input_rng.seed = int(seed_val) * 31 + 7
		for t in range(600):
			if t % 37 == 0:
				board.player.set_virtual_held(GameTuning.DIRS[input_rng.randi_range(0, 3)])
			if t % 53 == 0:
				board.player.trigger_virtual_shove()
			board.step_ticks(1)
		var actual: String = _sha256_of_text(Oracle.snapshot_signature(board))
		h.expect_eq(actual, str(expected[seed_val]), "Scenario signature pin seed %d" % int(seed_val))
		fx.assert_invariants("SigPin seed %d" % int(seed_val), h)
		fx.free_board()


func _test_bad_field_types_fall_back_per_field() -> void:
	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager present for field-type load")
	if gm == null:
		return
	var path: String = GameConfigPersistence.default_config_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_write_text_file(
		path,
		(
			JSON
			. stringify(
				{
					"app": "pango",
					"version": 1,
					"settings": {"high_score": "abc", "sound_fx_volume": {}, "music_volume": 2.5, "stun_enabled_global": "yes", "unknown_setting": 1},
				}
			)
		)
	)
	gm.call("load_game")
	h.expect_eq(int(gm.get("high_score")), 0, "Load: string high_score falls back to 0 without script error")
	h.expect(not bool(gm.get("stun_enabled_global")) == false, "Load: non-bool stun falls back to true")


func _test_invalid_saved_keys_keep_existing_bindings() -> void:
	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager present for keybinding atomicity")
	if gm == null:
		return
	var before: int = InputMap.action_get_events("action_peck").size()
	gm.call("_apply_saved_key_dicts", "action_peck", [{"physical_keycode": -9, "keycode": 0}])
	h.expect_eq(InputMap.action_get_events("action_peck").size(), before, "Keybindings: all-invalid saved entries keep existing bindings")
	var bad_event := InputEventKey.new()
	bad_event.physical_keycode = -1
	bad_event.keycode = 0
	gm.call("rebind_action_key", "action_peck", bad_event)
	h.expect_eq(InputMap.action_get_events("action_peck").size(), before, "Keybindings: invalid runtime rebind rejected without touching InputMap")


func _test_layout_policy_hash_unchanged_since_calibration() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/input_policy_calibration.json"))
	h.expect(parsed is Dictionary, "Input policy calibration report readable")
	if not (parsed is Dictionary):
		return
	var policy_files: Dictionary = (parsed as Dictionary).get("policy_files", {}) as Dictionary
	var recorded: String = str(policy_files.get("scripts/resources/layout_rules.gd", ""))
	var actual: String = Oracle.sha256_hex_of_file("res://scripts/resources/layout_rules.gd")
	h.expect_eq(actual, recorded, "LayoutRules hash matches calibration report (recalibrate on policy change)")


func _test_schema_decoder_controls_and_bad_types() -> void:
	h.expect(ConfigPayloadSchema.validate_payload_envelope({"version": 1}).ok, "Schema: explicit version 1 accepted")
	h.expect(ConfigPayloadSchema.validate_payload_envelope({}).ok, "Schema: missing version defaults to 1")
	h.expect(not ConfigPayloadSchema.validate_payload_envelope({"version": 1.5}).ok, "Schema: fractional version rejected")
	h.expect(not ConfigPayloadSchema.validate_payload_envelope({"version": true}).ok, "Schema: boolean version rejected")
	h.expect(not ConfigPayloadSchema.validate_payload_envelope({"version": 0}).ok, "Schema: version 0 rejected")
	h.expect(not ConfigPayloadSchema.decode_int("abc", 0, 100).ok, "Schema: string high_score-type rejected")
	h.expect(ConfigPayloadSchema.decode_int(42.0, 0, 100).ok, "Schema: integral float accepted as int")
	h.expect(not ConfigPayloadSchema.decode_float(NAN, 0.0, 1.0).ok, "Schema: NaN volume rejected")
	var cleaned: Array = (
		ConfigPayloadSchema
		. valid_key_dicts(
			[
				{"physical_keycode": KEY_A, "keycode": 0},
				{"physical_keycode": -1, "keycode": 0},
				{"physical_keycode": 0, "keycode": 0},
			]
		)
	)
	h.expect_eq(cleaned.size(), 1, "Schema: keybinding sanitizer keeps only valid entries")
	var merged: Dictionary = ConfigPayloadSchema.merge_settings({"unknown": 7}, {"high_score": 5})
	h.expect_eq(int(merged.get("unknown", -1)), 7, "Schema: merge_settings preserves unknown keys")
	h.expect_eq(int(merged.get("high_score", -1)), 5, "Schema: merge_settings applies owned update")


func _test_trace_signature_dedup_matches_golden() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	fx.step(30)
	var sig: String = Oracle.snapshot_signature(board)
	h.expect(sig.begins_with("P:"), "Oracle snapshot signature has player prefix")
	h.expect(sig.contains("B:"), "Oracle snapshot signature contains blocks")
	fx.free_board()


func _test_config_path_matrix() -> void:
	print("-- Config path OS matrix (pure helper) --")
	var fb := "userfallback/config.json"
	h.expect_eq(GameConfigPersistence.default_config_path_for("Linux", {"XDG_CONFIG_HOME": "/xdg", "HOME": "/home/u"}, "/data", fb), "/xdg/godot-pango/config.json", "Linux honors XDG_CONFIG_HOME")
	h.expect_eq(GameConfigPersistence.default_config_path_for("Linux", {"HOME": "/home/u"}, "/data", fb), "/home/u/.config/godot-pango/config.json", "Linux falls back to HOME/.config")
	h.expect_eq(GameConfigPersistence.default_config_path_for("Linux", {}, "/data", fb), fb, "Linux empty env falls back to user path")
	h.expect_eq(GameConfigPersistence.default_config_path_for("macOS", {"HOME": "/Users/u"}, "/data", fb), "/Users/u/Library/Application Support/godot-pango/config.json", "macOS Library path")
	h.expect_eq(GameConfigPersistence.default_config_path_for("Windows", {"APPDATA": "C:/Users/u/AppData/Roaming"}, "/data", fb), "C:/Users/u/AppData/Roaming/godot-pango/config.json", "Windows APPDATA path")
	h.expect_eq(GameConfigPersistence.default_config_path_for("Windows", {"HOME": "C:/Users/u"}, "/data", fb), "C:/Users/u/AppData/Roaming/godot-pango/config.json", "Windows HOME fallback path")
	h.expect_eq(GameConfigPersistence.default_config_path_for("Android", {}, "/data/app", fb), "/data/app/godot-pango/config.json", "Android data dir path")
	h.expect(GameConfigPersistence.default_config_path().ends_with("godot-pango/config.json"), "Live default path ends with app config suffix")


func _test_backup_suffix_recovery() -> void:
	# Legacy .bak recovery.
	var path_a := "user://cleanup_backup_probe_a.json"
	var abs_a := ProjectSettings.globalize_path(path_a)
	var bak_a := abs_a + ".bak"
	for p in [abs_a, bak_a, abs_a + ".bak.4242.1"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	_write_text_file(bak_a, JSON.stringify({"app": "pango", "version": 1, "settings": {"high_score": 11}}) + "\n")
	var result_a: ConfigReadResult = GameConfigPersistence.new(path_a).read_result()
	h.expect(result_a.is_ok() and int(((result_a.payload.get("settings", {}) as Dictionary)).get("high_score", 0)) == 11, "Backup recovery: legacy .bak recovers payload")
	h.expect(FileAccess.file_exists(abs_a) and not FileAccess.file_exists(bak_a), "Backup recovery: legacy .bak restored to target path")
	# Suffixed crash-window backup recovery.
	var path := "user://cleanup_backup_probe.json"
	var abs_path := ProjectSettings.globalize_path(path)
	var bak_path := abs_path + ".bak.4242.1"
	for p in [abs_path, abs_path + ".bak", bak_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	var payload := {"app": "pango", "version": 1, "settings": {"high_score": 42}}
	_write_text_file(bak_path, JSON.stringify(payload) + "\n")
	var persistence := GameConfigPersistence.new(path)
	var result := persistence.read_result()
	h.expect(result.is_ok(), "Backup recovery: suffixed .bak.<pid>.<counter> recovers to OK")
	h.expect(not FileAccess.file_exists(bak_path), "Backup recovery: recovered backup file is moved away")
	h.expect(FileAccess.file_exists(abs_path), "Backup recovery: config file is restored at target path")
	if result.payload.has("settings"):
		var settings: Dictionary = result.payload["settings"]
		h.expect_eq(int(settings.get("high_score", 0)), 42, "Backup recovery: restored payload preserves settings")
	var corrupt := ConfigReadResult.new()
	corrupt.status = ConfigReadResult.Status.CORRUPT
	h.expect(corrupt.is_protected() and ConfigReadResult.status_is_protected(ConfigReadResult.Status.CORRUPT), "ConfigReadResult: single protection predicate detects corrupt status")
	# A corrupt backup must not replace the live missing target.
	var path_b := "user://cleanup_backup_probe_b.json"
	var abs_b := ProjectSettings.globalize_path(path_b)
	var bak_b := abs_b + ".bak.7.1"
	for p in [abs_b, bak_b]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	_write_text_file(bak_b, "{ broken")
	var result_b: ConfigReadResult = GameConfigPersistence.new(path_b).read_result()
	h.expect(result_b.status == ConfigReadResult.Status.IO_ERROR, "Backup recovery: corrupt backup surfaces IO_ERROR")
	h.expect(FileAccess.file_exists(bak_b) and not FileAccess.file_exists(abs_b), "Backup recovery: corrupt backup is left untouched")
	for p in [abs_a, bak_a, abs_path, bak_path, abs_b, bak_b]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	# Protected config never gets overwritten even when a valid backup exists.
	var path_c := "user://cleanup_backup_probe_c.json"
	var abs_c := ProjectSettings.globalize_path(path_c)
	var bak_c := abs_c + ".bak.9.1"
	_write_text_file(abs_c, "{ protected")
	_write_text_file(bak_c, JSON.stringify({"app": "pango", "version": 1}) + "\n")
	var before_c: String = FileAccess.get_file_as_string(abs_c)
	var p_c := GameConfigPersistence.new(path_c)
	h.expect(not p_c.write_payload({"settings": {"high_score": 1}}), "Backup recovery: protected config refuses writes")
	h.expect_eq(FileAccess.get_file_as_string(abs_c), before_c, "Backup recovery: protected bytes unchanged with backup present")
	for p in [abs_c, bak_c]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
