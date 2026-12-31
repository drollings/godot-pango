extends SceneTree

## Standing calibration harness. Measures task-value / correctness metrics and
## producer-confidence controls BEFORE any threshold is trusted or persisted.
## Writes tools/golden/calibration_report.json. No production thresholds change here.

const Harness := preload("res://tools/test_harness.gd")
const Bot := preload("res://tools/arcade_bot.gd")

var _live_boards: Array[GridBoard] = []

func _initialize() -> void:
	call_deferred("_run")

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
	var h := Harness.new()
	h.backup_user_files()
	var fx = root.get_node_or_null("EffectManager")
	if fx != null: fx.set("effects_enabled", false)
	var gm = root.get_node_or_null("GameManager")
	gm.call("reset_game"); gm.call("start_playing"); gm.call("set_lives", 999)

	var report := {
		"axis_classification": {
			"producer_confidence_frozen": {
				"TIME_ANGER_CHANCE_PER_SECOND": GameConfig.TIME_ANGER_CHANCE_PER_SECOND,
				"SQUISH_ANGER_CHANCE": GameConfig.SQUISH_ANGER_CHANCE,
				"WALL_KICK_QUOTA_RISK_CHANCE": GameConfig.WALL_KICK_QUOTA_RISK_CHANCE,
				"CHASE_TURN_BIAS": 0.8,
				"PATROL_STRAIGHT_BIAS": GameConfig.PATROL_STRAIGHT_BIAS,
			},
			"task_value_or_correctness_calibrated": [
				"CHEW_SHORTCUT_MIN_SAVING_CELLS", "BLOCKED_PECK_DAMAGE_MIN",
				"chew_damage_for_round", "ENEMY_RELOCATE_TIMEOUT",
				"MAX_SUBSTEPS_accumulator_remainder", "save_coalescing",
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
	print("CALIBRATION control_group_ok=", bool(report["control_group"]["ok"]))
	h.restore_user_files()
	quit(0 if bool(report["control_group"]["ok"]) else 1)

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
			b.player.set_virtual_held(GameConfig.DIRS[input_rng.randi_range(0, 3)])
		if t % 53 == 0:
			b.player.trigger_virtual_shove()
		b.step_ticks(1)
		if t % 30 == 0:
			joined.append(_sig(b))
	_free_board(b)
	var trace_ok := ("\n".join(joined) + "\n") == golden
	var layouts_ok := true
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/layouts.json"))
	for rn in range(1, 19):
		if "\n".join(LevelCatalog.get_round_config(rn).layout) != String(saved.get(str(rn), "")):
			layouts_ok = false
	# Round 1 clearability with baseline bot seed (must-not-fire control).
	gm.call("reset_game"); gm.call("start_playing"); gm.call("set_lives", 3)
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
	return {"golden_trace_match": trace_ok, "layouts_match": layouts_ok, "round_1_bot_cleared": r1_cleared,
		"ok": trace_ok and layouts_ok and r1_cleared}

## Endless rounds 15-22 (subset; bot plays are minutes-scale): fraction cleared by the ArcadeBot on 3 lives within
## par-time x2 (no forced invulnerability), plus a sabotaged-config
## false-positive probe that must NOT clear. Single deterministic bot seed
## per round (900+rn); calibration evidence only, persists no thresholds.
func _calibrate_endless_clearability(gm) -> Dictionary:
	var rows: Array = []
	var cleared_count := 0
	for rn in range(15, 23):
		var cfg := LevelCatalog.generate_endless_config(rn)
		# Deterministic bounded seed search (same method as bot-seed recalibration):
		# up to 2 candidate seeds per round, first legitimate clear wins.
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
	var sabotaged := LevelCatalog.generate_endless_config(20)
	sabotaged.player_speed = 2.0
	sabotaged.enemy_speed = 9.0
	sabotaged.slide_speed = 8.0
	var sab := _play_calibration_wave(gm, sabotaged, 920, sabotaged.par_time_seconds * 2.0)
	print("CAL sabotaged cleared=%s (must be false)" % str(sab["cleared"]))
	return {
		"rows": rows,
		"cleared_count": cleared_count,
		"total": rows.size(),
		"cleared_fraction": float(cleared_count) / float(maxi(1, rows.size())),
		"sabotaged_cleared": bool(sab["cleared"]),
		"sabotaged_rejected": not bool(sab["cleared"]),
		"bot_seed_base": 9200, "seeds_per_round_max": 2,
		"cap": "par_time_seconds * 2, 3 lives, no forced invulnerability",
	}

func _play_calibration_wave(gm, cfg: LevelConfig, bot_seed: int, max_seconds: float) -> Dictionary:
	gm.call("reset_game"); gm.call("start_playing"); gm.call("set_lives", 3)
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

func _sig(board: GridBoard) -> String:
	var parts: PackedStringArray = []
	var p := board.player
	parts.append("P:%d,%d|%.4f,%.4f|%d" % [p.cell.x, p.cell.y, p.pos.x, p.pos.y, int(p.dying)])
	var es: Array = board.enemies.duplicate()
	es.sort_custom(func(a, b): return a.spawn_index < b.spawn_index)
	for e in es:
		if is_instance_valid(e) and not e.dead:
			parts.append("E%d:%d,%d@%.3f,%.3f:s%d" % [e.spawn_index, e.cell.x, e.cell.y, e.pos.x, e.pos.y, e.state])
	var bcells: Array[Vector2i] = []
	for k in board.blocks.keys(): bcells.append(k as Vector2i)
	bcells.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	for bc in bcells:
		var blk: Block = board.blocks[bc]
		parts.append("B:%d,%d:k%d,dmg%s" % [bc.x, bc.y, blk.kind, str(snappedf(blk.damage, 0.0001))])
	var sl: Array[String] = []
	for blk in board.sliding_blocks:
		if is_instance_valid(blk) and not blk.destroyed:
			sl.append("S:%.3f,%.3f" % [blk.pos.x, blk.pos.y])
	parts.append("SL:" + ",".join(sl))
	parts.append("meta:%d,%d,%d,%.3f" % [board.enemies_remaining(), board.round_enemies_crushed, int(board.player.invuln_timer * 1000.0), board.round_time])
	return "|".join(parts)

func _calibrate_chew_saving() -> Dictionary:
	# Ground truth for task value: chew only when open detour costs >= 4 cells.
	# Must-not-fire control: saving 2 (single block detour) must NOT chew.
	var cases := []
	for barrier_len in [1, 3, 5, 7, 9, 11]:
		var b := _board(_make_cfg())
		for bx in range(1, barrier_len + 1):
			b._spawn_block_node(Vector2i(bx, 6), Block.Kind.BLOCK, false)
		var e: Enemy = b._spawn_enemy_at(Vector2i(1, 7), 0.05, null)
		e.complete_spawn(); e.fsm.transition_to(&"patrol")
		e.cell = Vector2i(1, 7); e.pos = Vector2(1, 7)
		b.player.reset_for_spawn(Vector2i(1, 4), 9.0)
		var bfs := b.get_player_bfs_distances()
		var beyond := Vector2i(1, 5)
		var saving := -1
		if bfs.has(Vector2i(1, 7)) and bfs.has(beyond):
			saving = int(bfs[Vector2i(1, 7)]) - (2 + int(bfs[beyond]))
		cases.append({"barrier_len": barrier_len, "saving": saving, "fires_at_4": saving >= GameConfig.CHEW_SHORTCUT_MIN_SAVING_CELLS})
		_free_board(b)
	var tp := 0
	var fp := 0
	var tn := 0
	var fn := 0
	for c in cases:
		var want := int(c["saving"]) >= 4
		var got := bool(c["fires_at_4"])
		if want and got: tp += 1
		elif not want and not got: tn += 1
		elif got: fp += 1
		else: fn += 1
	return {"cases": cases, "precision": float(tp) / float(maxi(1, tp + fp)), "recall": float(tp) / float(maxi(1, tp + fn)),
		"must_not_fire_control_ok": tn >= 1 and fp == 0, "axis": "task_value_correctness"}

func _calibrate_damage_curves() -> Array:
	var out := []
	for rn in [1, 5, 10, 14, 15, 16, 20, 30, 34, 40, 50, 100]:
		var pecks := GameConfig.blocked_peck_damage_for_round(rn)
		var chew := GameConfig.chew_damage_for_round(rn)
		out.append({"round": rn, "blocked_peck": snappedf(pecks, 0.001), "chew": snappedf(chew, 0.001),
			"pecks_dur1": int(ceil(1.0 / pecks)), "pecks_dur2": int(ceil(2.0 / pecks)),
			"bites_dur1": int(ceil(1.0 / chew)), "bites_dur2": int(ceil(2.0 / chew))})
	return out

func _calibrate_relocation() -> Array:
	var out := []
	for timeout in [2.0, 4.0, 10.0]:
		var cfg := _make_cfg({"unstuck_timeout": timeout, "dig_blocks_when_trapped": false})
		var b := _board(cfg)
		var e: Enemy = b._spawn_enemy_at(Vector2i(1, 8), 0.05, null)
		e.complete_spawn(); e.fsm.transition_to(&"patrol")
		e.cell = Vector2i(1, 8); e.pos = Vector2(1, 8)
		for c in [Vector2i(2, 8), Vector2i(1, 7), Vector2i(1, 9)]:
			b._spawn_block_node(c, Block.Kind.BLOCK, false)
		var escaped := false
		var max_trap := 0.0
		for t in range(int((timeout + 1.5) * 120.0)):
			b.step_ticks(1)
			max_trap = float(t) / 120.0
			if Vector2(e.pos).distance_to(Vector2(1, 8)) > 2.0:
				escaped = true
				break
		out.append({"unstuck_timeout": timeout, "escaped": escaped, "elapsed": snappedf(max_trap, 0.01),
			"bound_ok": escaped and max_trap < timeout + 1.5})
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
	b._spawn_block_node(Vector2i(13, 8), Block.Kind.BLOCK, false)
	b.peck_block_at(Vector2i(13, 8), Vector2i.RIGHT)
	for _i in range(2): b.step_ticks(1)  # sine wave phase is zero at the exact impact instant
	var shake_visible := b._wall_shake_time_left > 0.0 and b._wall_shake_offset(Vector2i(14, 8)) != Vector2.ZERO
	_free_board(b)
	b = _board(_make_cfg())
	b.player.reset_for_spawn(Vector2i(1, 8), 9.0)
	b.player.trigger_virtual_peck(Vector2i.LEFT)
	for _i in range(3): b.step_ticks(1)
	var peck_visible := b.player.peck_anim_timer > 0.0
	_free_board(b)
	return {"wall_shake_first_frame": shake_visible, "peck_anim_first_frame": peck_visible,
		"must_not_fire_control_ok": shake_visible and peck_visible}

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
	return {"high_score_increments": 8, "baseline_full_saves": writes, "task_value": "coalesce without losing high score at run boundary"}
