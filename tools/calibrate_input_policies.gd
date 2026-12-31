extends SceneTree

## Case driver for pure config/layout policy calibration. Generates labeled
## cases by calling the policy decoders directly, asserts each expectation,
## and writes raw case records for the Python aggregator.

var _cases: Array = []
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _add_case(check_id: String, case_id: String, expected_fire: bool, fired: bool) -> void:
	(
		_cases
		. append(
			{
				"check": check_id,
				"axis": "TC-EXACT-CONTRACT",
				"case_id": case_id,
				"expected_fire": expected_fire,
				"fired": fired,
			}
		)
	)
	if fired != expected_fire:
		_failures.append("%s expected_fire=%s fired=%s" % [case_id, str(expected_fire), str(fired)])


func _run() -> void:
	_config_cases()
	_keybinding_cases()
	_layout_cases()
	_merge_property_checks()
	var out_path: String = OS.get_environment("INPUT_POLICY_CASES_OUT")
	if out_path == "":
		out_path = "user://input_policy_cases.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("calibrate_input_policies: cannot open cases output " + out_path)
		quit(1)
		return
	f.store_string(JSON.stringify(_cases))
	f.close()
	print("input policy cases: %d generated, %d mismatches" % [_cases.size(), _failures.size()])
	for failure in _failures:
		print("  MISMATCH " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _config_cases() -> void:
	var check_id := "config_field_guard"
	# Envelope controls / bad cases.
	var envelope_controls: Array = [
		{},
		{"app": "pango", "version": 1},
		{"version": 1},
		{"version": 2},
		{"app": "pango"},
		{"unknown_root": [1, 2], "version": 1},
	]
	for i in range(envelope_controls.size()):
		var payload: Dictionary = envelope_controls[i]
		_add_case(check_id, "env_ok_%d" % i, false, not ConfigPayloadSchema.validate_payload_envelope(payload).ok)
	var envelope_bad: Array = [
		{"version": {}},
		{"version": []},
		{"version": "x"},
		{"version": 0},
		{"version": -1},
		{"version": 1.5},
		{"version": true},
		{"version": null},
		{"app": "other", "version": 1},
		{"app": 5, "version": 1},
	]
	for i in range(envelope_bad.size()):
		var payload: Dictionary = envelope_bad[i]
		_add_case(check_id, "env_bad_%d" % i, true, not ConfigPayloadSchema.validate_payload_envelope(payload).ok)
	# high_score field (0..MAX_SAFE_JSON_INT).
	for v in [0, 1, 12345, 9007199254740991]:
		_add_case(check_id, "score_ok_%s" % str(v), false, not ConfigPayloadSchema.decode_int(v, 0, ConfigPayloadSchema.MAX_SAFE_JSON_INT).ok)
	for v in [{}, [], "abc", true, -1, 1.5, null, 9007199254740992.0]:
		_add_case(check_id, "score_bad_%s" % str(v), true, not ConfigPayloadSchema.decode_int(v, 0, ConfigPayloadSchema.MAX_SAFE_JSON_INT).ok)
	# Volumes (0.0..1.0).
	for v in [0.0, 0.2, 0.4, 0.6, 0.8, 1.0, 1, 0]:
		_add_case(check_id, "vol_ok_%s" % str(v), false, not ConfigPayloadSchema.decode_float(v, 0.0, 1.0).ok)
	for v in [-0.1, 1.1, "loud", {}, [], true, null, NAN, INF]:
		_add_case(check_id, "vol_bad_%s" % str(v), true, not ConfigPayloadSchema.decode_float(v, 0.0, 1.0).ok)
	# Bool field.
	for v in [true, false]:
		_add_case(check_id, "bool_ok_%s" % str(v), false, not ConfigPayloadSchema.decode_bool(v).ok)
	for v in [1, 0, "yes", null, {}]:
		_add_case(check_id, "bool_bad_%s" % str(v), true, not ConfigPayloadSchema.decode_bool(v).ok)
	# Graphics ints.
	for v in [0, 1, 2]:
		_add_case(check_id, "win_ok_%d" % v, false, not ConfigPayloadSchema.decode_int(v, 0, 2).ok)
	for v in [3, -1, 1.5, "x", true]:
		_add_case(check_id, "win_bad_%s" % str(v), true, not ConfigPayloadSchema.decode_int(v, 0, 2).ok)
	for v in [640, 720, 1280, 1920, 2560, 3840, 16384]:
		_add_case(check_id, "res_ok_%d" % v, false, not ConfigPayloadSchema.decode_int(v, 640, 16384).ok)
	for v in [639, 0, -1, 16385, "1920", 1080.5, true, {}]:
		_add_case(check_id, "res_bad_%s" % str(v), true, not ConfigPayloadSchema.decode_int(v, 640, 16384).ok)
	# Cross-field bad values rejected by every numeric decoder.
	var cross_bad: Array = ["x", {}, [], true, null, -1, 9999999999999999.0, 2.5]
	for i in range(cross_bad.size()):
		var v: Variant = cross_bad[i]
		_add_case(check_id, "cross_score_bad_%d" % i, true, not ConfigPayloadSchema.decode_int(v, 0, ConfigPayloadSchema.MAX_SAFE_JSON_INT).ok)
		_add_case(check_id, "cross_vol_bad_%d" % i, true, not ConfigPayloadSchema.decode_float(v, 0.0, 1.0).ok)
		_add_case(check_id, "cross_win_bad_%d" % i, true, not ConfigPayloadSchema.decode_int(v, 0, 2).ok)
		_add_case(check_id, "cross_res_bad_%d" % i, true, not ConfigPayloadSchema.decode_int(v, 640, 16384).ok)
	# Section wrong types are tolerated by envelope parse (defaults applied by loaders).
	var section_bad: Dictionary = {"app": "pango", "version": 1, "settings": [], "keybindings": "x", "graphics": 5}
	_add_case(check_id, "section_wrong_types_tolerated", false, not ConfigPayloadSchema.validate_payload_envelope(section_bad).ok)


func _keybinding_cases() -> void:
	var check_id := "keybinding_sanitizer"
	var valid_entries: Array = [
		{"physical_keycode": KEY_A, "keycode": 0},
		{"physical_keycode": 0, "keycode": KEY_SPACE},
		{"physical_keycode": KEY_LEFT, "keycode": KEY_LEFT},
		{"physical_keycode": KEY_ESCAPE, "keycode": 0},
		{"physical_keycode": KEY_ENTER, "keycode": 0},
		{"physical_keycode": KEY_KP_ENTER, "keycode": 0},
		{"physical_keycode": KEY_F1, "keycode": 0},
		{"physical_keycode": KEY_KP_5, "keycode": 0},
	]
	for i in range(valid_entries.size()):
		var single: Array = [valid_entries[i]]
		var cleaned: Array = ConfigPayloadSchema.valid_key_dicts(single)
		_add_case(check_id, "key_ok_%d" % i, false, cleaned.size() != 1)
	var all_valid: Array = ConfigPayloadSchema.valid_key_dicts(valid_entries)
	_add_case(check_id, "key_ok_all", false, all_valid.size() != valid_entries.size())
	var bad_entries: Array = [
		{"physical_keycode": true, "keycode": KEY_A},
		{"physical_keycode": -5, "keycode": 0},
		{"physical_keycode": 0, "keycode": 0},
		{"physical_keycode": "65", "keycode": 0},
		{"keycode": KEY_A},
		{"physical_keycode": 65},
		"not-a-dict",
		{"physical_keycode": 1.5, "keycode": 0},
	]
	for i in range(bad_entries.size()):
		var mixed: Array = [valid_entries[0], bad_entries[i]]
		var cleaned2: Array = ConfigPayloadSchema.valid_key_dicts(mixed)
		_add_case(check_id, "key_bad_%d" % i, true, cleaned2.size() != mixed.size())
	# Every shipped default keyboard event must sanitize clean.
	for action in ActionCatalog.bindable_actions():
		for ev in ActionCatalog.default_events_for(action):
			var key_ev := ev as InputEventKey
			if key_ev == null:
				continue
			var entry: Dictionary = {"physical_keycode": int(key_ev.physical_keycode), "keycode": int(key_ev.keycode)}
			if int(key_ev.physical_keycode) <= 0 and int(key_ev.keycode) <= 0:
				continue
			var cleaned_default: Array = ConfigPayloadSchema.valid_key_dicts([entry])
			_add_case(check_id, "key_default_ok_%s_%d" % [action, int(key_ev.physical_keycode)], false, cleaned_default.size() != 1)
			var mutated: Dictionary = {"physical_keycode": -1, "keycode": int(key_ev.keycode)}
			_add_case(check_id, "key_default_bad_%s_%d" % [action, int(key_ev.physical_keycode)], true, ConfigPayloadSchema.valid_key_dicts([mutated]).size() != 1)
	_add_case(check_id, "key_bad_nonarray", true, ConfigPayloadSchema.valid_key_dicts("x").is_empty())
	_add_case(check_id, "key_bad_null", true, ConfigPayloadSchema.valid_key_dicts(null).is_empty())


func _layout_cfg(rows: PackedStringArray) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.layout = rows
	cfg.grid_width = 15
	cfg.grid_height = 17
	return cfg


func _layout_cases() -> void:
	var check_id := "layout_runtime_guard"
	for rn in range(1, 15):
		var cfg := LevelCatalog.get_round_config(rn)
		_add_case(check_id, "layout_catalog_%d" % rn, false, not LayoutRules.validate_runtime_layout(cfg).ok)
	for rn in [15, 18, 30, 50, 100]:
		var cfg2 := LevelCatalog.get_round_config(rn)
		_add_case(check_id, "layout_endless_%d" % rn, false, not LayoutRules.validate_runtime_layout(cfg2).ok)
	for rn in range(15, 41):
		var cfg3 := LevelCatalog.get_round_config(rn)
		_add_case(check_id, "layout_endless_sweep_%d" % rn, false, not LayoutRules.validate_runtime_layout(cfg3).ok)
	var controls: Dictionary = {
		"borderless": PackedStringArray(["...", ".P.", "..."]),
		"ragged": PackedStringArray(["#####", "#P.#", "###"]),
		"no_p": PackedStringArray(["###", "#.#", "###"]),
		"multi_p": PackedStringArray(["#####", "#P.P#", "#####"]),
		"all_chars": PackedStringArray(["#####", "#WXBH#", "#DPE.#", "#####"]),
	}
	for name in controls:
		_add_case(check_id, "layout_ok_" + str(name), false, not LayoutRules.validate_runtime_layout(_layout_cfg(controls[name])).ok)
	var big_rows := PackedStringArray()
	for y in range(64):
		big_rows.append(".".repeat(64))
	_add_case(check_id, "layout_ok_64x64", false, not LayoutRules.validate_runtime_layout(_layout_cfg(big_rows)).ok)
	for ch in ["?", "Q", "Z", "\t", "＃", "@", "%", "^", "&", "*", "(", ")", "+", "=", "[", "]", "{", "}", ";", ":", "'", '"', "\\", "|", "~", "`", ",", "<", ">", "/", "a", "z", "0", "1", "$", "!"]:
		var rows := PackedStringArray(["#####", "#P" + ch + ".#", "#####"])
		_add_case(check_id, "layout_bad_char_%s" % ch.hash(), true, not LayoutRules.validate_runtime_layout(_layout_cfg(rows)).ok)
	var wide := PackedStringArray(["#".repeat(65), "#P...#", "#####"])
	_add_case(check_id, "layout_bad_wide", true, not LayoutRules.validate_runtime_layout(_layout_cfg(wide)).ok)
	var tall := PackedStringArray()
	for y in range(65):
		tall.append("#####")
	_add_case(check_id, "layout_bad_tall", true, not LayoutRules.validate_runtime_layout(_layout_cfg(tall)).ok)
	var neg := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	neg.grid_width = -1
	_add_case(check_id, "layout_bad_negative_width", true, not LayoutRules.validate_runtime_layout(neg).ok)
	var huge_dim := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	huge_dim.grid_height = 100
	_add_case(check_id, "layout_bad_grid_height", true, not LayoutRules.validate_runtime_layout(huge_dim).ok)
	var huge_w := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	huge_w.grid_width = 65
	_add_case(check_id, "layout_bad_grid_width", true, not LayoutRules.validate_runtime_layout(huge_w).ok)
	var neg_h := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	neg_h.grid_height = -3
	_add_case(check_id, "layout_bad_negative_height", true, not LayoutRules.validate_runtime_layout(neg_h).ok)


func _merge_property_checks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 98765
	for i in range(1000):
		var settings: Dictionary = {"unknown_i": i, "nested": {"keep": [i]}}
		var merged: Dictionary = ConfigPayloadSchema.merge_settings(settings, {"high_score": i})
		if merged.get("unknown_i") != i or str((merged.get("nested") as Dictionary).get("keep")) != str([i]):
			_failures.append("merge_settings lost unknown keys at iter %d" % i)
			return
		var graphics: Dictionary = ConfigPayloadSchema.merge_graphics({"window_mode": 1, "future_gfx": true}, {"resolution_x": 1280, "other": 1})
		if graphics.get("future_gfx") != true or graphics.has("other"):
			_failures.append("merge_graphics leaked owned-key rule at iter %d" % i)
			return
		var bindings: Dictionary = ConfigPayloadSchema.merge_keybindings({"action_future": [1], "move_left": {"events": [1], "meta": "keep"}}, {"move_left": [2, 3]})
		if bindings.get("action_future") == null:
			_failures.append("merge_keybindings lost unknown action at iter %d" % i)
			return
		if (bindings.get("move_left") as Dictionary).get("meta") != "keep":
			_failures.append("merge_keybindings lost per-action metadata at iter %d" % i)
			return
