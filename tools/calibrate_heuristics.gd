extends SceneTree

## Standing calibration harness. Measures task-value / correctness metrics and
## producer-confidence controls BEFORE any threshold is trusted or persisted.
## Writes tools/golden/calibration_report.json. No production thresholds change here.

const Harness := preload("res://tools/test_harness.gd")
const Oracle := preload("res://tools/simulation_oracle.gd")
const Bot := preload("res://tools/arcade_bot.gd")
const Cases := preload("res://tools/gameplay_calibration_cases.gd")
const BotSeeds := preload("res://tools/bot_seeds.gd")

var _live_boards: Array[GridBoard] = []
var _chew_selection_results: Array = []
var _chew_held_results: Array = []
var _paired_cases: Array = []
var _selected_window: float = 3.0
var _selection_metrics: Dictionary = {}
var _sabotage_profile: String = ""
var _paired_trials_k: int = 2
var _inject_fault: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _arg_value(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--" + name + "="):
			return str(a).substr(name.length() + 3)
	return fallback


func _has_flag(name: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--" + name:
			return true
	return false


func _make_rows() -> PackedStringArray:
	var rows := PackedStringArray()
	rows.append("###############")
	for _y in range(15):
		rows.append("#.............#")
	rows.append("###############")
	return rows


func _make_cfg(extra: Dictionary = {}) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = int(extra.get("round_number", 1))
	cfg.display_name = "Calibration"
	cfg.seed = int(extra.get("seed", 777))
	cfg.layout = _make_rows()
	cfg.enemy_count = int(extra.get("enemy_count", 1))
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	for k in extra:
		if k in cfg:
			cfg.set(k, extra[k])
	return cfg


func _board(cfg: LevelConfig) -> GridBoard:
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var b := scene.instantiate() as GridBoard
	root.add_child(b)
	b.self_driven = false
	b.effects_enabled = false
	b.load_round(cfg)
	_live_boards.append(b)
	return b


func _free_board(b: GridBoard) -> void:
	_live_boards.erase(b)
	if is_instance_valid(b):
		b.get_parent().remove_child(b)
		b.free()


func _run() -> void:
	_inject_fault = _arg_value("inject-fault", "")
	if _has_flag("chew-only"):
		_run_chew_only()
		return
	var h := Harness.new()
	h.backup_user_files()
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("effects_enabled", false)
	var gm = root.get_node_or_null("GameManager")
	gm.call("reset_game")
	gm.call("start_playing")
	gm.call("set_lives", 999)

	var report := {
		"axis_classification":
		{
			"producer_confidence_frozen":
			{
				"TIME_ANGER_CHANCE_PER_SECOND": GameTuning.TIME_ANGER_CHANCE_PER_SECOND,
				"SQUISH_ANGER_CHANCE": GameTuning.SQUISH_ANGER_CHANCE,
				"WALL_KICK_QUOTA_RISK_CHANCE": GameTuning.WALL_KICK_QUOTA_RISK_CHANCE,
				"CHASE_TURN_BIAS": 0.8,
				"PATROL_STRAIGHT_BIAS": GameTuning.PATROL_STRAIGHT_BIAS,
			},
			"task_value_or_correctness_calibrated":
			[
				"CHEW_SHORTCUT_MIN_SAVING_CELLS",
				"BLOCKED_PECK_DAMAGE_MIN",
				"chew_damage_for_round",
				"ENEMY_RELOCATE_TIMEOUT",
				"MAX_SUBSTEPS_accumulator_remainder",
				"save_coalescing",
				"redraw_coalescing",
			],
		},
		"control_group": _control_group(gm),
		"chew_saving": _calibrate_chew_saving(),
		"damage_curves": _calibrate_damage_curves(),
		"relocation_timeout": _calibrate_relocation(),
		"accumulator": _calibrate_accumulator(),
		"visual_controls": _calibrate_visual_controls(),
		"save_coalescing": _calibrate_save_coalescing(gm),
		"endless_clearability": _calibrate_endless_clearability(gm),
	}
	var f := FileAccess.open("res://tools/golden/calibration_report.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t", true) + "\n")
	f.close()
	_write_raw_cases(report)
	var chew_sec: Dictionary = report["chew_saving"]
	var paired_ok: bool = bool((report["endless_clearability"] as Dictionary).get("paired_sabotage_controls_ok", false))
	var all_ok: bool = bool(report["control_group"]["ok"]) and bool(chew_sec.get("held_out_ok", false)) and paired_ok and bool((report["visual_controls"] as Dictionary).get("must_not_fire_control_ok", false)) and bool((report["save_coalescing"] as Dictionary).get("ok", false))
	print("CALIBRATION control_group_ok=", bool(report["control_group"]["ok"]), " chew_held_ok=", bool(chew_sec.get("held_out_ok", false)), " paired_ok=", paired_ok, " all_ok=", all_ok)
	h.restore_user_files()
	quit(0 if all_ok else 1)


func _write_raw_cases(report: Dictionary) -> void:
	var out_path: String = _arg_value("cases-out", "")
	if out_path.is_empty():
		return
	var raw := {
		"chew_cases": _chew_selection_results + _chew_held_results,
		"paired_cases": _paired_cases,
		"selected_window_s": _selected_window,
		"selection_metrics": _selection_metrics,
		"candidate_seed_budget": 64,
		"sabotage_profile": _sabotage_profile,
		"paired_trials_k": _paired_trials_k,
		"paired_controls_ok": bool((report.get("endless_clearability", {}) as Dictionary).get("paired_sabotage_controls_ok", false)),
		"endless_clearability": report.get("endless_clearability", {}),
	}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(raw, "\t", true) + "\n")
		f.close()


func _run_chew_only() -> void:
	var window: float = float(_arg_value("window", "3.0"))
	var raw_cases: Array = []
	if _inject_fault == "sabotage-always-pass":
		for rn in range(1, 15):
			var split: String = "selection" if rn <= 7 else "held_out"
			raw_cases.append({"id": "paired_r%d_baseline" % rn, "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": split, "group": "round_%d" % rn, "expected_fire": false, "fired": false, "cleared_count": 1, "trials_k": 2})
			raw_cases.append({"id": "paired_r%d_sabotage" % rn, "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": split, "group": "round_%d" % rn, "expected_fire": true, "fired": false, "cleared_count": 1, "trials_k": 2})
		_paired_cases = raw_cases
		_write_raw_cases({})
		quit(0)
		return
	var defs: Array = Cases.canonical_subset() if _has_flag("canonical") else Cases.case_definitions()
	for case_def in defs as Array:
		var result: Dictionary = Cases.run_observed_chew_case(case_def, window, _inject_fault)
		raw_cases.append(result)
	var only_split: String = _arg_value("split", "")
	if only_split == "selection":
		_chew_selection_results = raw_cases
	elif only_split == "held_out":
		_chew_held_results = raw_cases
	else:
		for r in raw_cases as Array:
			if str((r as Dictionary).get("split", "")) == "selection":
				_chew_selection_results.append(r)
			else:
				_chew_held_results.append(r)
	_selected_window = window
	_write_raw_cases({})
	quit(0)


func _control_group(gm) -> Dictionary:
	var golden := FileAccess.get_file_as_string("res://tools/golden/golden_trace.txt")
	var cfg := LevelCatalog.get_round_config(3).duplicate(true)
	cfg.seed = 424242
	var b := _board(cfg)
	b.player.use_virtual_input = true
	var input_rng := RandomNumberGenerator.new()
	input_rng.seed = 24680
	var joined := PackedStringArray()
	for t in range(7200):
		if t % 37 == 0:
			b.player.set_virtual_held(GameTuning.DIRS[input_rng.randi_range(0, 3)])
		if t % 53 == 0:
			b.player.trigger_virtual_shove()
		b.step_ticks(1)
		if t % 30 == 0:
			joined.append(Oracle.snapshot_signature(b))
	_free_board(b)
	var trace_ok := ("\n".join(joined) + "\n") == golden
	var layouts_ok := true
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/layouts.json"))
	for rn in range(1, 19):
		if "\n".join(LevelCatalog.get_round_config(rn).layout) != String(saved.get(str(rn), "")):
			layouts_ok = false
	# Round 1 clearability with baseline bot seed (must-not-fire control).
	gm.call("reset_game")
	gm.call("start_playing")
	gm.call("set_lives", 3)
	var r1 := LevelCatalog.get_round_config(1)
	var b2 := _board(r1)
	var bot := Bot.new(800)
	bot.reset_for_wave()
	b2.player.use_virtual_input = true
	var sim_s := 0.0
	while sim_s < 200.0 and not b2.round_over and int(gm.get("lives")) > 0:
		bot.drive(b2, 1.0 / 60.0)
		b2.advance_sim(1.0 / 60.0)
		sim_s += 1.0 / 60.0
	var r1_cleared := b2.round_over
	_free_board(b2)
	return {"golden_trace_match": trace_ok, "layouts_match": layouts_ok, "round_1_bot_cleared": r1_cleared, "ok": trace_ok and layouts_ok and r1_cleared}


## Endless rounds 15-22 (subset; bot plays are minutes-scale): fraction cleared by the ArcadeBot on 3 lives within
## par-time x2 (no forced invulnerability), plus a sabotaged-config
## false-positive probe that must NOT clear. Single deterministic bot seed
## per round (900+rn); calibration evidence only, persists no thresholds.
func _calibrate_endless_clearability(gm) -> Dictionary:
	var rows: Array = []
	var cleared_count := 0
	for rn in range(15, 23):
		var cfg := LevelCatalog.generate_endless_config(rn)
		var res := {"cleared": false, "time": 0.0, "lives_left": 0, "score": 0}
		var seeds_tried := 0
		for k in range(2):
			seeds_tried += 1
			res = _play_calibration_wave(gm, cfg, 9200 + rn * 100 + k, cfg.par_time_seconds * 2.0)
			if bool(res["cleared"]):
				break
		res["round"] = rn
		res["quota"] = cfg.enemy_count
		res["par_time"] = cfg.par_time_seconds
		res["seeds_tried"] = seeds_tried
		rows.append(res)
		if bool(res["cleared"]):
			cleared_count += 1
		print("CAL endless round %d cleared=%s time=%.1f lives=%d" % [rn, str(res["cleared"]), float(res["time"]), int(res["lives_left"])])
	var paired: Dictionary = _calibrate_paired_sabotage(gm)
	return {
		"rows": rows,
		"cleared_count": cleared_count,
		"total": rows.size(),
		"cleared_fraction": float(cleared_count) / float(maxi(1, rows.size())),
		"sabotaged_rejected": bool(paired.get("ok", false)),
		"paired_sabotage_controls": paired,
		"paired_sabotage_controls_ok": bool(paired.get("ok", false)),
		"bot_seed_base": 9200,
		"seeds_per_round_max": 2,
		"cap": "par_time_seconds * 2, 3 lives, no forced invulnerability",
		"endless_clearability_policy": "informational bot-capability metric; human difficulty not inferred",
	}


func _confusion(results: Array) -> Dictionary:
	var tp: int = 0
	var fp: int = 0
	var tn: int = 0
	var fn: int = 0
	for r in results as Array:
		var rd: Dictionary = r
		var want: bool = bool(rd.get("expected_fire", false))
		var got: bool = bool(rd.get("fired", false))
		if want and got:
			tp += 1
		elif want:
			fn += 1
		elif got:
			fp += 1
		else:
			tn += 1
	return {
		"tp": tp,
		"fp": fp,
		"tn": tn,
		"fn": fn,
		"precision": float(tp) / float(maxi(1, tp + fp)),
		"recall": float(tp) / float(maxi(1, tp + fn)),
		"false_positive_rate": float(fp) / float(maxi(1, fp + tn)),
	}


func _sabotage_cfg(base: LevelConfig, profile: String) -> LevelConfig:
	var cfg: LevelConfig = base.duplicate(true)
	if profile == "mild":
		cfg.player_speed = float(base.player_speed) * 0.55
		cfg.enemy_speed = float(base.enemy_speed) * 1.25
		cfg.slide_speed = float(base.slide_speed) * 0.5
	else:
		cfg.player_speed = 2.0
		cfg.enemy_speed = 9.0
		cfg.slide_speed = 8.0
	return cfg


func _paired_round_result(gm, rn: int, profile: String, baseline_cache: Dictionary) -> Array:
	var base: LevelConfig = LevelCatalog.get_round_config(rn)
	var seeds: Array = BotSeeds.SEED_MAP.get(rn, [800])
	var cap: float = minf(200.0, base.par_time_seconds * 2.0)
	var baseline_key: String = "r%d" % rn
	var baseline_clears: int = 0
	if baseline_cache.has(baseline_key):
		baseline_clears = int(baseline_cache[baseline_key])
	else:
		for s in seeds as Array:
			var res: Dictionary = _play_calibration_wave(gm, base, int(s), cap)
			if bool(res["cleared"]):
				baseline_clears += 1
		baseline_cache[baseline_key] = baseline_clears
	var sab_clears: int = 0
	var sab_cfg: LevelConfig = _sabotage_cfg(base, profile)
	for s2 in seeds as Array:
		var res2: Dictionary = _play_calibration_wave(gm, sab_cfg, int(s2), cap)
		if bool(res2["cleared"]):
			sab_clears += 1
	_paired_trials_k = maxi(_paired_trials_k, int(seeds.size()))
	return [baseline_clears, sab_clears, int(seeds.size())]


func _calibrate_paired_sabotage(gm) -> Dictionary:
	_paired_cases = []
	var baseline_cache: Dictionary = {}
	var selection_cases: Array = []
	var chosen_profile: String = "harsh"
	for profile in ["mild", "harsh"]:
		var trial_cases: Array = []
		for rn in range(1, 8):
			var r: Array = _paired_round_result(gm, rn, profile, baseline_cache)
			var bc: int = int(r[0])
			var sc: int = int(r[1])
			var k: int = int(r[2])
			trial_cases.append({"id": "paired_%s_r%d_baseline" % [profile, rn], "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": "selection", "group": "round_%d" % rn, "expected_fire": false, "fired": bc == 0, "cleared_count": bc, "trials_k": k})
			trial_cases.append({"id": "paired_%s_r%d_sabotage" % [profile, rn], "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": "selection", "group": "round_%d" % rn, "expected_fire": true, "fired": sc == 0, "cleared_count": sc, "trials_k": k})
		var m: Dictionary = _confusion(trial_cases)
		print("CAL paired selection profile=%s precision=%.3f recall=%.3f fpr=%.3f" % [profile, float(m["precision"]), float(m["recall"]), float(m["false_positive_rate"])])
		if float(m["recall"]) >= 0.90 and float(m["false_positive_rate"]) <= 0.10:
			chosen_profile = profile
			selection_cases = trial_cases
			break
	_sabotage_profile = chosen_profile
	for c in selection_cases as Array:
		_paired_cases.append(c)
	var held_cases: Array = []
	for rn2 in range(8, 15):
		var r2: Array = _paired_round_result(gm, rn2, chosen_profile, baseline_cache)
		var bc2: int = int(r2[0])
		var sc2: int = int(r2[1])
		var k2: int = int(r2[2])
		var base_case := {"id": "paired_%s_r%d_baseline" % [chosen_profile, rn2], "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": "held_out", "group": "round_%d" % rn2, "expected_fire": false, "fired": bc2 == 0, "cleared_count": bc2, "trials_k": k2}
		var sab_case := {"id": "paired_%s_r%d_sabotage" % [chosen_profile, rn2], "check": "paired_sabotage", "axis": "TC-OUTCOME", "split": "held_out", "group": "round_%d" % rn2, "expected_fire": true, "fired": sc2 == 0, "cleared_count": sc2, "trials_k": k2}
		held_cases.append(base_case)
		held_cases.append(sab_case)
		_paired_cases.append(base_case)
		_paired_cases.append(sab_case)
		print("CAL paired heldout round %d baseline_clears=%d sabotage_clears=%d" % [rn2, bc2, sc2])
	var held_m: Dictionary = _confusion(held_cases)
	var sel_m: Dictionary = _confusion(selection_cases)
	var ok: bool = float(held_m["precision"]) >= 0.90 and float(held_m["recall"]) >= 0.90 and float(held_m["false_positive_rate"]) <= 0.10
	return {
		"ok": ok,
		"profile": chosen_profile,
		"trials_k": _paired_trials_k,
		"selection_metrics": sel_m,
		"held_out_metrics": held_m,
		"positive_class": "sabotaged_configuration_rejected",
		"candidate_seed_budget": 64,
	}


func _play_calibration_wave(gm, cfg: LevelConfig, bot_seed: int, max_seconds: float) -> Dictionary:
	gm.call("reset_game")
	gm.call("start_playing")
	gm.call("set_lives", 3)
	var b := _board(cfg)
	var bot := Bot.new(bot_seed)
	bot.reset_for_wave()
	b.player.use_virtual_input = true
	var sim_s := 0.0
	while sim_s < max_seconds and not b.round_over and int(gm.get("lives")) > 0 and gm.get("game_state") != &"game_over":
		bot.drive(b, 1.0 / 60.0)
		b.advance_sim(1.0 / 60.0)
		sim_s += 1.0 / 60.0
	var out := {"cleared": b.round_over, "time": sim_s, "lives_left": int(gm.get("lives")), "score": int(gm.get("score"))}
	_free_board(b)
	return out


func _run_chew_split(defs: Array, split: String, window: float) -> Array:
	var results: Array = []
	for case_def in defs as Array:
		var cd: Dictionary = case_def
		if Cases.split_half(str(cd["id"])) != split:
			continue
		results.append(Cases.run_observed_chew_case(cd, window, _inject_fault))
	return results


func _calibrate_chew_saving() -> Dictionary:
	var defs: Array = Cases.case_definitions()
	var window: float = 3.0
	_chew_selection_results = _run_chew_split(defs, "selection", window)
	_selection_metrics = _confusion(_chew_selection_results)
	while float(_selection_metrics["fp"]) > 0.0 or float(_selection_metrics["precision"]) < 0.98 or float(_selection_metrics["recall"]) < 0.95:
		if window >= 7.0:
			break
		window += 2.0
		print("CAL chew selection window -> %.1fs metrics=%s" % [window, str(_selection_metrics)])
		_chew_selection_results = _run_chew_split(defs, "selection", window)
		_selection_metrics = _confusion(_chew_selection_results)
	_selected_window = window
	_chew_held_results = _run_chew_split(defs, "held_out", window)
	var held_m: Dictionary = _confusion(_chew_held_results)
	var dig_any: bool = false
	var err_any: bool = false
	var chase_neg_fp: int = 0
	for r in (_chew_selection_results + _chew_held_results) as Array:
		var rd: Dictionary = r
		if bool(rd.get("dig_caused", false)):
			dig_any = true
		if bool(rd.get("error", false)):
			err_any = true
	for r2 in _chew_held_results as Array:
		var rd2: Dictionary = r2
		if str(rd2.get("group", "")) == "chase_barrier" and not bool(rd2.get("expected_fire", false)) and bool(rd2.get("fired", false)):
			chase_neg_fp += 1
	var held_ok: bool = float(held_m["precision"]) >= 0.95 and float(held_m["recall"]) >= 0.90 and int(held_m["fp"]) == 0 and chase_neg_fp == 0 and not dig_any and not err_any
	print("CAL chew window=%.1f selection=%s held_out=%s held_ok=%s" % [window, str(_selection_metrics), str(held_m), str(held_ok)])
	return {
		"precision": float(held_m["precision"]),
		"recall": float(held_m["recall"]),
		"must_not_fire_control_ok": int(held_m["fp"]) == 0 and chase_neg_fp == 0,
		"held_out_ok": held_ok,
		"held_out_metrics": held_m,
		"selection_metrics": _selection_metrics,
		"observation_seconds": window,
		"positive_class": "expected_chew_behavior",
		"axis": "TC-EXACT-CONTRACT",
		"cases_total": (_chew_selection_results + _chew_held_results).size(),
		"dig_caused_any": dig_any,
		"runner_error_any": err_any,
	}


func _calibrate_damage_curves() -> Array:
	var out := []
	for rn in [1, 5, 10, 14, 15, 16, 20, 30, 34, 40, 50, 100]:
		var pecks := GameTuning.blocked_peck_damage_for_round(rn)
		var chew := GameTuning.chew_damage_for_round(rn)
		out.append({"round": rn, "blocked_peck": snappedf(pecks, 0.001), "chew": snappedf(chew, 0.001), "pecks_dur1": int(ceil(1.0 / pecks)), "pecks_dur2": int(ceil(2.0 / pecks)), "bites_dur1": int(ceil(1.0 / chew)), "bites_dur2": int(ceil(2.0 / chew))})
	return out


func _calibrate_relocation() -> Array:
	var out := []
	for timeout in [2.0, 4.0, 10.0]:
		var cfg := _make_cfg({"unstuck_timeout": timeout, "dig_blocks_when_trapped": false})
		var b := _board(cfg)
		var e: Enemy = b.factory.spawn_enemy(b, b.state, Vector2i(1, 8), 0.05, null)
		e.complete_spawn()
		e.fsm.transition_to(&"patrol")
		e.cell = Vector2i(1, 8)
		e.pos = Vector2(1, 8)
		for c in [Vector2i(2, 8), Vector2i(1, 7), Vector2i(1, 9)]:
			b.block_system.spawn_block_at(c, Block.Kind.BLOCK, false)
		var escaped := false
		var max_trap := 0.0
		for t in range(int((timeout + 1.5) * 120.0)):
			b.step_ticks(1)
			max_trap = float(t) / 120.0
			if Vector2(e.pos).distance_to(Vector2(1, 8)) > 2.0:
				escaped = true
				break
		out.append({"unstuck_timeout": timeout, "escaped": escaped, "elapsed": snappedf(max_trap, 0.01), "bound_ok": escaped and max_trap < timeout + 1.5})
		_free_board(b)
	return out


func _calibrate_accumulator() -> Array:
	var out := []
	for dt in [1.0 / 60.0, 1.0 / 30.0, 0.2, 0.25]:
		var b := GridBoard.new()
		b.self_driven = false
		b.effects_enabled = false
		b.load_round(_make_cfg())
		for _i in range(int(round(1.0 / dt))):
			b.advance_sim(dt)
		out.append({"dt": snappedf(dt, 0.0001), "sim_time": snappedf(b.round_time, 0.0001), "loss": snappedf(1.0 - b.round_time, 0.0001)})
		b.free()
	return out


func _calibrate_visual_controls() -> Dictionary:
	var b := _board(_make_cfg())
	b.block_system.spawn_block_at(Vector2i(13, 8), Block.Kind.BLOCK, false)
	b.peck_block_at(Vector2i(13, 8), Vector2i.RIGHT)
	for _i in range(2):
		b.step_ticks(1)  # sine wave phase is zero at the exact impact instant
	var shake_visible := b.state.wall_shake_time_left > 0.0 and b.rules.wall_shake_offset(Vector2i(14, 8)) != Vector2.ZERO
	_free_board(b)
	b = _board(_make_cfg())
	for _i in range(3):
		b.step_ticks(1)
	var neg_no_shake: bool = b.state.wall_shake_time_left <= 0.0 and b.rules.wall_shake_offset(Vector2i(14, 8)) == Vector2.ZERO
	_free_board(b)
	b = _board(_make_cfg())
	b.player.reset_for_spawn(Vector2i(1, 8), 9.0)
	b.player.trigger_virtual_peck(Vector2i.LEFT)
	for _i in range(3):
		b.step_ticks(1)
	var peck_visible := b.player.peck_anim_timer > 0.0
	_free_board(b)
	return {"wall_shake_first_frame": shake_visible, "peck_anim_first_frame": peck_visible, "negative_no_shake_control_ok": neg_no_shake, "must_not_fire_control_ok": shake_visible and peck_visible and neg_no_shake}


func _calibrate_save_coalescing(gm) -> Dictionary:
	var cfg_path := str((load("res://scripts/game_manager.gd") as GDScript).call("get_keybindings_config_path"))
	gm.set("high_score", 0)
	gm.call("add_score", 1200)
	var before := FileAccess.get_file_as_string(cfg_path) if FileAccess.file_exists(cfg_path) else ""
	var writes := 0
	for i in range(8):
		gm.call("add_score", 400)
		var now := FileAccess.get_file_as_string(cfg_path) if FileAccess.file_exists(cfg_path) else ""
		if now != before:
			writes += 1
			before = now
	var explicit_ok: bool = bool(gm.call("save_game"))
	var persisted_ok: bool = false
	var saved_now: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path)) if FileAccess.file_exists(cfg_path) else null
	if saved_now is Dictionary:
		var settings_v: Variant = (saved_now as Dictionary).get("settings", {})
		if settings_v is Dictionary:
			persisted_ok = (int((settings_v as Dictionary).get("high_score", -1)) == int(gm.get("high_score")))
	return {"high_score_increments": 8, "baseline_full_saves": writes, "persisted_high_score_ok": persisted_ok, "explicit_save_ok": explicit_ok, "ok": persisted_ok and explicit_ok, "task_value": "coalesce without losing high score at run boundary"}
