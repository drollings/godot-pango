extends SceneTree

## Audio policy calibration driver: SFX name/manifest guards, volume mute
## boundary, and legacy-vs-candidate playback RNG equivalence. Writes raw
## case records plus measurements to the output path (--out= or env var).

var _cases: Array = []
var _failures: Array[String] = []
var _inject_ordinal_fault: bool = false

const SoundScript := preload("res://scripts/sound_manager.gd")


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


func _candidate_ordinal(catalog: SfxCatalog, event_name: String) -> int:
	if _inject_ordinal_fault:
		var found: int = catalog.ordinal_for_name(event_name)
		return found if found >= 0 else 0
	return catalog.ordinal_for_name(event_name)


func _run() -> void:
	var out_path: String = OS.get_environment("AUDIO_POLICY_CASES_OUT")
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--out="):
			out_path = String(arg).substr(6)
		if String(arg) == "--inject-fault=ordinal":
			_inject_ordinal_fault = true
	if out_path == "":
		out_path = "user://audio_policy_cases.json"
	_name_cases()
	_manifest_cases()
	_volume_cases()
	var rng_result: Dictionary = _rng_equivalence()
	var payload: Dictionary = {
		"cases": _cases,
		"rng_equivalence": rng_result,
		"policy_constants":
		{
			"DEFAULT_MUSIC_VOLUME": GameTuning.DEFAULT_MUSIC_VOLUME,
			"DEFAULT_MUSIC_FADE": GameTuning.DEFAULT_MUSIC_FADE,
			"LEGACY_MUSIC_FALLBACK_VOLUME": GameTuning.LEGACY_MUSIC_FALLBACK_VOLUME,
		},
	}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("calibrate_audio_policy: cannot open output " + out_path)
		quit(1)
		return
	f.store_string(JSON.stringify(payload))
	f.close()
	print("audio policy cases: %d generated, %d mismatches, rng mismatches=%d" % [_cases.size(), _failures.size(), int(rng_result.get("mismatches", -1))])
	for failure in _failures:
		print("  MISMATCH " + failure)
	quit(1 if not _failures.is_empty() or int(rng_result.get("mismatches", 1)) != 0 else 0)


func _name_cases() -> void:
	var check_id := "sfx_name_guard"
	var catalog: SfxCatalog = SfxCatalog.with_builtins()
	for i in range(catalog.event_ids().size()):
		var ord: int = catalog.event_ids()[i]
		var event_name: String = catalog.name_for_ordinal(ord)
		_add_case(check_id, "name_ok_%s" % event_name, false, _candidate_ordinal(catalog, event_name) != ord)
	_add_case(check_id, "name_ok_PECK_alias", false, _candidate_ordinal(catalog, "PECK") != catalog.ordinal_for_name("KICK"))
	var bad_names: Array[String] = ["", " ", "kick", "Kick", "KICK ", " KICK", "STEP1", "UNKNOWN_SFX", "PECK ", "peck"]
	for event_name in catalog.event_ids():
		bad_names.append(catalog.name_for_ordinal(event_name).to_lower())
		bad_names.append(catalog.name_for_ordinal(event_name) + " ")
		bad_names.append(catalog.name_for_ordinal(event_name).substr(0, 2))
	for i in range(30):
		bad_names.append("BOGUS_%d" % i)
	bad_names.append("ＫＩＣＫ")
	bad_names.append("KICK\n")
	for i in range(bad_names.size()):
		var fired: bool = _candidate_ordinal(catalog, bad_names[i]) < 0
		_add_case(check_id, "name_bad_%d" % i, true, fired)


func _fresh_spec(rec_id: int, rec_name: String, stem: String, files: Array) -> Dictionary:
	return {
		"id": rec_id,
		"name": rec_name,
		"stem": stem,
		"files": files,
		"volume_db_min": -1.0,
		"volume_db_max": 0.0,
		"pitch_min": 1.0,
		"pitch_max": 1.0,
		"max_polyphony": 2,
	}


func _manifest_cases() -> void:
	var check_id := "sfx_manifest_guard"
	var catalog: SfxCatalog = SfxCatalog.with_builtins()
	_add_case(check_id, "manifest_builtins_validate", false, catalog.validate_registry() != "")
	var all_files := PackedStringArray(catalog.all_files())
	var sorted_files: Array[String] = []
	sorted_files.append_array(all_files)
	sorted_files.sort()
	var expected: Array[String] = [
		"bump.wav",
		"clink.wav",
		"crack.wav",
		"diamond.wav",
		"extra_life.wav",
		"hatch.wav",
		"kick.wav",
		"player_hit.wav",
		"push.wav",
		"round_clear.wav",
		"rustle.wav",
		"shatter_01.wav",
		"shatter_02.wav",
		"squish_01.wav",
		"squish_02.wav",
		"step.wav",
		"stun.wav",
		"tally.wav",
		"ui_select.wav",
	]
	_add_case(check_id, "manifest_all_files_sorted_set", false, sorted_files != expected)
	_add_case(check_id, "manifest_slide_excluded", false, all_files.has("slide.wav"))
	var streams_ok: bool = true
	for ord in catalog.event_ids():
		var paths: PackedStringArray = SfxCatalog.stream_paths_for_spec(catalog.spec_for_ordinal(ord))
		if paths.is_empty():
			streams_ok = false
			break
		for path in paths:
			if not ResourceLoader.exists(path):
				streams_ok = false
	_add_case(check_id, "manifest_all_paths_exist", false, not streams_ok)
	# Bad registrations on an isolated empty registry.
	var fresh := SfxCatalog.new(false)
	_add_case(check_id, "manifest_register_ok", false, not fresh.register_spec(_fresh_spec(100, "CUSTOM_A", "custom_a", ["custom_a.wav"])))
	_add_case(check_id, "manifest_bad_dup_id", true, not fresh.register_spec(_fresh_spec(100, "CUSTOM_B", "custom_b", ["custom_b.wav"])))
	_add_case(check_id, "manifest_bad_dup_name", true, not fresh.register_spec(_fresh_spec(101, "CUSTOM_A", "custom_c", ["custom_c.wav"])))
	_add_case(check_id, "manifest_bad_dup_stem", true, not fresh.register_spec(_fresh_spec(102, "CUSTOM_D", "custom_a", ["custom_d.wav"])))
	_add_case(check_id, "manifest_bad_dup_file", true, not fresh.register_spec(_fresh_spec(103, "CUSTOM_E", "custom_e", ["custom_a.wav"])))
	_add_case(check_id, "manifest_bad_missing_files", true, not fresh.register_spec(_fresh_spec(104, "CUSTOM_F", "custom_f", [])))
	_add_case(check_id, "manifest_bad_txt_ext", true, not fresh.register_spec(_fresh_spec(105, "CUSTOM_G", "custom_g", ["custom_g.txt"])))
	_add_case(check_id, "manifest_bad_no_files_key", true, not fresh.register_spec({"id": 106, "name": "CUSTOM_H", "stem": "custom_h", "volume_db_min": 0.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 1}))
	_add_case(check_id, "manifest_bad_resolve_txt", true, SfxCatalog.stream_paths_for_spec({"files": ["bad.txt"]}).is_empty())
	_add_case(check_id, "manifest_bad_resolve_empty", true, SfxCatalog.stream_paths_for_spec({"files": []}).is_empty())


func _volume_cases() -> void:
	var check_id := "volume_mute_boundary"
	for v in [0.2, 0.4, 0.6, 0.8, 1.0]:
		_add_case(check_id, "vol_ok_%s" % str(v), false, GameTuning.is_muted_linear(v))
	_add_case(check_id, "vol_bad_zero_mutes", true, GameTuning.is_muted_linear(0.0))
	_add_case(check_id, "vol_bad_negative_mutes", true, GameTuning.is_muted_linear(-0.5))


func _run_sequence(manager, use_candidate: bool) -> Array:
	var outputs: Array = []
	seed(918273)
	var events: Array[int] = [0, 2, 3, 6, 15, 11, 1, 12]
	var override_sets: Array[Dictionary] = [
		{},
		{"volume_db": -12.0},
		{"pitch": 0.8},
		{"pan": -1.0},
		{"pan": 0.7, "volume_db": -3.0},
		{"volume_db": -8.0, "pitch": 1.2},
	]
	for i in range(200):
		var event_id: int = events[i % events.size()]
		var overrides: Dictionary = override_sets[i % override_sets.size()]
		(manager.get("_recent_events") as Dictionary).clear()
		var players: Array = manager.get("_one_shot_players")
		var idx_before: int = int(manager.get("_one_shot_index"))
		if use_candidate:
			var decoded: AudioPort.OverrideValues = AudioPort.decode_overrides(overrides)
			manager.call("play_sfx_config", event_id, decoded.volume_db, decoded.pitch, decoded.extra_volume_db)
		else:
			var forwarder := _OverrideForwarder.new()
			forwarder.manager = manager
			forwarder.play_sfx_overrides(event_id, overrides)
		var idx_after: int = int(manager.get("_one_shot_index"))
		var player: AudioStreamPlayer = players[(idx_after - 1 + players.size()) % players.size()] as AudioStreamPlayer
		var stream_path: String = ""
		if player != null and player.stream != null:
			stream_path = player.stream.resource_path
		(
			outputs
			. append(
				{
					"i": i,
					"idx_before": idx_before,
					"path": stream_path,
					"vol": player.volume_db if player != null else 0.0,
					"pitch": player.pitch_scale if player != null else 0.0,
				}
			)
		)
	outputs.append({"final_randf": randf()})
	return outputs


func _rng_equivalence() -> Dictionary:
	var sound_script := load("res://scripts/sound_manager.gd") as GDScript
	var manager_a = sound_script.new()
	manager_a.name = "AudioCalA"
	root.add_child(manager_a)
	var manager_b = sound_script.new()
	manager_b.name = "AudioCalB"
	root.add_child(manager_b)
	manager_a.set("_silent_driver", false)
	manager_b.set("_silent_driver", false)
	var legacy_out: Array = _run_sequence(manager_a, false)
	var candidate_out: Array = _run_sequence(manager_b, true)
	var mismatches: int = 0
	for i in range(mini(legacy_out.size(), candidate_out.size())):
		if legacy_out[i] != candidate_out[i]:
			mismatches += 1
			if mismatches <= 3:
				_failures.append("rng sequence mismatch at %d: legacy=%s candidate=%s" % [i, str(legacy_out[i]), str(candidate_out[i])])
	root.remove_child(manager_a)
	manager_a.free()
	root.remove_child(manager_b)
	manager_b.free()
	return {"steps": 200, "mismatches": mismatches}


class _OverrideForwarder:
	extends AudioPort
	var manager: Object = null

	func play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
		manager.call("play_sfx_config", event_id, volume_db_override, pitch_override, extra_volume_db)
