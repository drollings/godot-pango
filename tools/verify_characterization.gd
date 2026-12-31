extends SceneTree

## Golden & characterization baseline (read-only against production code).
## Golden files live in tools/golden/; later milestones update the characterization
## expectations here as intended behavior changes land.

const Harness := preload("res://tools/test_harness.gd")

var h = Harness.new()
var _live_boards: Array[GridBoard] = []

func _initialize() -> void:
	call_deferred("_run")

func _make_cfg(cells: Dictionary, extra: Dictionary = {}) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = int(extra.get("round_number", 1))
	cfg.display_name = "Char Test"
	cfg.seed = int(extra.get("seed", 4242))
	cfg.layout = Harness.make_layout(15, 17, cells)
	cfg.enemy_count = int(extra.get("enemy_count", 1))
	cfg.initial_enemies = int(extra.get("initial_enemies", 0))
	cfg.max_active_enemies = int(extra.get("max_active_enemies", 4))
	cfg.player_speed = float(extra.get("player_speed", 8.0))
	cfg.push_speed = float(extra.get("push_speed", 4.0))
	cfg.spawn_invuln_duration = float(extra.get("spawn_invuln_duration", 9.0))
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

func _snapshot_signature(board: GridBoard) -> String:
	var parts: PackedStringArray = []
	var p := board.player
	parts.append("P:%d,%d|%.4f,%.4f|%d" % [p.cell.x, p.cell.y, p.pos.x, p.pos.y, int(p.dying)])
	var es: Array = board.enemies.duplicate()
	es.sort_custom(func(a, b): return a.spawn_index < b.spawn_index)
	for e in es:
		if is_instance_valid(e) and not e.dead:
			parts.append("E%d:%d,%d@%.3f,%.3f:s%d" % [e.spawn_index, e.cell.x, e.cell.y, e.pos.x, e.pos.y, e.state])
	var bcells: Array[Vector2i] = []
	for k in board.blocks.keys():
		bcells.append(k as Vector2i)
	bcells.sort_custom(func(a, b): return a.y < b.y if a.y != b.y else a.x < b.x)
	for bc in bcells:
		var b: Block = board.blocks[bc]
		parts.append("B:%d,%d:k%d,dmg%s" % [bc.x, bc.y, b.kind, str(snappedf(b.damage, 0.0001))])
	var sl: Array[String] = []
	for b in board.sliding_blocks:
		if is_instance_valid(b) and not b.destroyed:
			sl.append("S:%.3f,%.3f" % [b.pos.x, b.pos.y])
	parts.append("SL:" + ",".join(sl))
	parts.append("meta:%d,%d,%d,%.3f" % [board.enemies_remaining(), board.round_enemies_crushed, int(board.player.invuln_timer * 1000.0), board.round_time])
	return "|".join(parts)

func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY CHARACTERIZATION (GOLDEN & REPROS) ===")
	var fx = root.get_node_or_null("EffectManager")
	if fx != null: fx.set("effects_enabled", false)
	var gm = root.get_node_or_null("GameManager")
	gm.call("reset_game"); gm.call("start_playing")

	_test_golden_trace()
	_test_layout_hashes()
	_test_calibration_contract()
	_test_characterization_repros()
	_test_extensibility_contracts()

	h.restore_user_files()
	for b in _live_boards.duplicate():
		if is_instance_valid(b):
			b.get_parent().remove_child(b)
			b.free()
	_live_boards.clear()
	quit(h.report("VERIFY CHARACTERIZATION"))

func _test_golden_trace() -> void:
	var gm = root.get_node_or_null("GameManager")
	gm.call("reset_game"); gm.call("start_playing"); gm.call("set_lives", 999)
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
			joined.append(_snapshot_signature(b))
	var expected := FileAccess.get_file_as_string("res://tools/golden/golden_trace.txt")
	h.expect_eq("\n".join(joined) + "\n", expected, "Golden 7200-tick trace matches recorded baseline")
	var b_expected := _live_boards.pop_back()
	_live_boards.erase(b_expected)
	b.get_parent().remove_child(b)
	b.free()

func _test_layout_hashes() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/layouts.json"))
	var saved: Dictionary = parsed as Dictionary
	var ok := saved.size() == 18
	for rn in range(1, 19):
		if "\n".join(LevelCatalog.get_round_config(rn).layout) != String(saved.get(str(rn), "")):
			ok = false
	h.expect(ok, "All 18 round layouts match recorded golden baseline")

func _test_calibration_contract() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/calibration_report.json"))
	h.expect(parsed is Dictionary, "Calibration report exists and is valid JSON")
	if not (parsed is Dictionary):
		return
	var rep := parsed as Dictionary
	var cg: Dictionary = rep.get("control_group", {})
	h.expect(bool(cg.get("ok", false)), "Calibration must-not-fire control group holds")
	var chew: Dictionary = rep.get("chew_saving", {})
	h.expect(bool(chew.get("must_not_fire_control_ok", false)), "Chew-savings control (saving 2) does not fire")
	h.expect_near(float(chew.get("precision", 0.0)), 1.0, 0.0001, "Chew-savings precision == 1.0 on baseline")
	h.expect_near(float(chew.get("recall", 0.0)), 1.0, 0.0001, "Chew-savings recall == 1.0 on baseline")
	var visual: Dictionary = rep.get("visual_controls", {})
	h.expect(bool(visual.get("must_not_fire_control_ok", false)), "Visual first-frame controls hold")
	var probs: Dictionary = (rep.get("axis_classification", {}) as Dictionary).get("producer_confidence_frozen", {})
	h.expect_near(float(probs.get("TIME_ANGER_CHANCE_PER_SECOND", 0.0)), GameConfig.TIME_ANGER_CHANCE_PER_SECOND, 0.00001, "Frozen producer-confidence probability unchanged")
	h.expect_near(float(probs.get("SQUISH_ANGER_CHANCE", 0.0)), GameConfig.SQUISH_ANGER_CHANCE, 0.00001, "Frozen squish-anger probability unchanged")
	h.expect_near(float(probs.get("WALL_KICK_QUOTA_RISK_CHANCE", 0.0)), GameConfig.WALL_KICK_QUOTA_RISK_CHANCE, 0.00001, "Frozen wall-kick risk unchanged")
	var endless: Dictionary = rep.get("endless_clearability", {})
	h.expect_eq(int(endless.get("total", 0)), 8, "Endless calibration covers rounds 15-22")
	h.expect(bool(endless.get("sabotaged_rejected", false)), "Endless calibration sabotaged config is rejected (no false positive)")

func _test_characterization_repros() -> void:
	# H1: reused board keeps round tallies (to be fixed in M02).
	var cfg := _make_cfg({Vector2i(7, 13): "P"})
	var b := _board(cfg)
	b.round_crush_points = 1234
	b.round_enemies_crushed = 7
	b.load_round(_make_cfg({Vector2i(7, 13): "P"}))
	h.expect_eq(b.round_crush_points, 0, "H1: reused board resets round_crush_points")
	h.expect_eq(b.round_enemies_crushed, 0, "H1: reused board resets round_enemies_crushed")
	b.get_parent().remove_child(b); b.free(); _live_boards.pop_back()

	# H2: reverse during slow push must not corrupt reference or logical cells.
	b = _board(_make_cfg({Vector2i(7, 8): "P"}))
	b._spawn_block_node(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b.player.reset_for_spawn(Vector2i(3, 8), 9.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	for _i in range(30): b.step_ticks(1)
	b.player.set_virtual_held(Vector2i.LEFT)
	for _i in range(16): b.step_ticks(1)
	h.expect_eq(b.player.get_reference_cell(), Vector2i(3, 8), "H2: reference cell stays at canonical push origin during reverse")
	h.expect_eq(b.player.cell, Vector2i(3, 8), "H2: player logical cell stays consistent during slow push")
	h.expect(b.player.push_block_ref != null, "H2: slow push finishes its current cell (release/reverse never aborts mid-cell)")
	b.get_parent().remove_child(b); b.free(); _live_boards.pop_back()

	# H4: _collect_enemy_spawns returns only clean floor cells.
	var raw_cfg := _make_cfg({Vector2i(7, 13): "P", Vector2i(5, 5): "X"})
	raw_cfg.enemy_spawn_cells = [Vector2i(5, 5)]
	var parsed := raw_cfg.parse_layout()
	h.expect(not (parsed["enemy_spawns"] as Array[Vector2i]).has(Vector2i(5, 5)), "H4: blocked spawn cell excluded from returned enemy_spawns")

	# H5: calm dig destroys durability-2 block in one cycle (to be fixed in M04).
	var cfg2 := _make_cfg({Vector2i(7, 13): "P"}, {"block_durability": 2})
	b = _board(cfg2)
	b._spawn_block_node(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var blk: Block = b.blocks[Vector2i(4, 8)]
	var e: Enemy = b._spawn_enemy_at(Vector2i(3, 8), 0.05, null)
	e.complete_spawn(); e.fsm.transition_to(&"patrol")
	e.cell = Vector2i(3, 8); e.pos = Vector2(3, 8)
	e.dig_target_cell = Vector2i(4, 8); e.dig_timer = 0.001
	b.step_ticks(1)
	h.expect(b.has_block_at(Vector2i(4, 8)), "H5: one calm dig does not destroy a durability-2 block")
	h.expect(blk.damage > 0.0 and blk.damage < 1.0, "H5: calm dig applies normalized damage")
	var break_cycles := 1
	for _i in range(6):
		if not b.has_block_at(Vector2i(4, 8)):
			break
		e.dig_target_cell = Vector2i(4, 8)
		e.dig_timer = 0.001
		b.step_ticks(1)
		break_cycles += 1
	h.expect(not b.has_block_at(Vector2i(4, 8)) and break_cycles <= 2, "H5: durability-2 block breaks after two calm dig cycles (%d)" % break_cycles)
	b.get_parent().remove_child(b); b.free(); _live_boards.pop_back()

	# H14: bounded late curves with rounds 1-14 unchanged.
	h.expect_near(GameConfig.blocked_peck_damage_for_round(1), 0.70, 0.0001, "H14: round 1 blocked peck unchanged")
	h.expect_near(GameConfig.blocked_peck_damage_for_round(14), 0.44, 0.0001, "H14: round 14 blocked peck unchanged")
	h.expect(GameConfig.blocked_peck_damage_for_round(34) >= 0.20, "H14: blocked peck floor bounded at >= 0.20")
	h.expect_near(GameConfig.chew_damage_for_round(14), 0.90, 0.0001, "H14: round 14 chew damage unchanged")
	h.expect(GameConfig.chew_damage_for_round(40) <= 1.0, "H14: chew damage capped <= 1.0 in late rounds")

	# H15.1: held menu-confirm peck leaks onto first gameplay frame (to be fixed in M02).
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	for action in ["move_up", "move_down", "move_left", "move_right", "action_peck"]:
		InputMap.action_erase_events(action)
		for ev in gm_script.call("default_events_for", action):
			InputMap.action_add_event(action, ev)
	root.get_node_or_null("GameManager").call("go_to_title")
	var main_scene := load("res://scenes/main.tscn") as PackedScene
	var main = main_scene.instantiate()
	root.add_child(main)
	main.manual_drive = true
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE; space.physical_keycode = KEY_SPACE; space.pressed = true
	Input.parse_input_event(space); Input.flush_buffered_events()
	main.step_manual(1.0 / 60.0)
	h.expect_near(main.board.player.peck_anim_timer, 0.0, 0.0001, "H15.1: held menu-confirm peck does not trigger whiff peck on first gameplay frame")
	Input.action_release("action_peck")
	main.queue_free()

	# F12: Block.setup resets all state fields.
	var blk2 := Block.new()
	blk2.hatch_locked = true
	blk2.dig_flash = 0.4
	blk2.recoil_timer = 0.2
	blk2.setup(null, Vector2i(2, 2), Block.Kind.BLOCK, 1, false)
	h.expect(not blk2.hatch_locked and is_equal_approx(blk2.dig_flash, 0.0) and is_equal_approx(blk2.recoil_timer, 0.0), "F12: Block.setup clears hatch_locked/dig_flash/recoil_timer")

	# H15.4: count_blocks includes actively pushed blocks.
	var b3 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	var pb: Block = b3._spawn_block_node(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b3.begin_slow_push(pb, Vector2i.RIGHT)
	h.expect_eq(b3.count_blocks(), 1, "H15.4: count_blocks counts pushed blocks as well as stationary/sliding")
	b3.get_parent().remove_child(b3); b3.free(); _live_boards.pop_back()

	# H15.6: corner wall-side precedence is documented and pinned (Y wins over X).
	var b4 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	h.expect_eq(b4._wall_side_of(Vector2i(0, 0)), GridBoard.WALL_SIDE_TOP, "H15.6: corner (0,0) classifies as TOP (Y-over-X precedence)")
	b4.get_parent().remove_child(b4); b4.free(); _live_boards.pop_back()

	# H15.7 / H15.8: reset_to_spawn fully resets; state time left is derived from FSM.
	var b5 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	var e5: Enemy = b5._spawn_enemy_at(Vector2i(5, 8), 0.05, null)
	e5.complete_spawn(); e5.fsm.transition_to(&"patrol")
	e5.facing = Vector2i.LEFT; e5.last_move_dir = Vector2i.LEFT
	e5.stun_immunity_timer = 3.0
	e5.reset_to_spawn(Vector2i(9, 8), 0.5)
	h.expect_eq(e5.facing, Vector2i.DOWN, "H15.7: reset_to_spawn restores default facing")
	h.expect_near(e5.stun_immunity_timer, 0.0, 0.0001, "H15.7: reset_to_spawn clears stun immunity")
	e5.fsm.transition_to(&"patrol")
	e5.apply_stun(2.0, true)
	h.expect(e5.get_state_time_left() > 1.9, "H15.8: stun remaining time derived from FSM elapsed")
	b5.get_parent().remove_child(b5); b5.free(); _live_boards.pop_back()

	blk2.free()

	# M05: single FSM state identity registry, SoundManager public accessors, coalesced saves.
	h.expect_eq(AIStates.enum_for(&"chase"), Enemy.State.CHASE, "FSM: AIStates.enum_for matches Enemy.State ordinals")
	h.expect_eq(AIStateMachine.STATE_ORDER, AIStates.ORDER, "FSM: AIStateMachine.STATE_ORDER reuses AIStates.ORDER")
	var sm = root.get_node_or_null("SoundManager")
	h.expect(sm != null and sm.has_method("current_track") and sm.has_method("active_music_player"), "SoundManager exposes public current_track()/active_music_player()")
	var gm_node = root.get_node_or_null("GameManager")
	gm_node.set("high_score", 0)
	gm_node.call("add_score", 1000)
	var writes := 0
	var cfg_path := str(gm_script.call("get_keybindings_config_path"))
	var prev := FileAccess.get_file_as_string(cfg_path) if FileAccess.file_exists(cfg_path) else ""
	for _i in range(6):
		gm_node.call("add_score", 500)
		var now := FileAccess.get_file_as_string(cfg_path) if FileAccess.file_exists(cfg_path) else ""
		if now != prev:
			writes += 1
			prev = now
	h.expect_eq(writes, 0, "Persistence: high-score increments coalesce until a run/round boundary")
	gm_node.call("game_over")
	h.expect_eq(int(gm_node.get("high_score")), 4000, "Persistence: high score still reaches 4000 after coalesced increments")

	# M07: advance_sim preserves the accumulator remainder past the substep cap
	# (bounded catch-up): a 0.25s frame capped at MAX_SUBSTEPS ticks pays the
	# leftover ticks on the next call instead of discarding them.
	var b6 := _board(LevelCatalog.get_round_config(1))
	b6.player.invuln_timer = 100000.0
	b6.advance_sim(0.25)
	var t_after_cap: float = b6.round_time
	h.expect_near(t_after_cap, float(GameConfig.MAX_SUBSTEPS) * GameConfig.FIXED_DT, 0.001, "Accumulator: capped frame runs exactly MAX_SUBSTEPS ticks")
	b6.advance_sim(0.001)
	h.expect_near(b6.round_time, 0.25, 0.002, "Accumulator: leftover ticks are paid next call (no sim-time loss)")
	b6.get_parent().remove_child(b6); b6.free(); _live_boards.pop_back()

	# M08: shared shuffle/catalog helpers + independent-oracle preservation.
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 777
	var arr_a: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
	Utils.shuffle(rng_a, arr_a)
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 777
	var arr_b: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
	Utils.shuffle(rng_b, arr_b)
	h.expect_eq(arr_a, arr_b, "Utils.shuffle: same seed produces same permutation")
	var sorted_a := arr_a.duplicate()
	sorted_a.sort()
	h.expect_eq(sorted_a, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], "Utils.shuffle: result is a permutation")
	h.expect_eq(SfxCatalog.ordinal_of("SHATTER"), 2, "SfxCatalog: ordinal matches SoundEvent order")
	h.expect_eq(SfxCatalog.ordinal_of("PECK"), 15, "SfxCatalog: PECK alias resolves to KICK ordinal")
	h.expect_eq(SfxCatalog.stem_for_event(SfxCatalog.ordinal_of("EXTRA_LIFE")), "extra_life", "SfxCatalog: stem lookup by ordinal")
	h.expect(Harness.bfs_reachable(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0]), [], [], [], 3, 3, Vector2i(1, 1)).size() > 0, "Oracle: test_harness bfs_reachable remains an independent implementation")

	# M09: dead-surface grep gate — deleted symbols must have zero references in
	# production scripts; classified keep-list APIs must still exist.
	var dead_names := ["kick_block_at", "trigger_virtual_kick", "is_pushable_block", "toggle_mute_sfx",
		"save_high_score", "is_playing", "pause_all", "fade_out_music", "set_master_volume", "play_sfx_panned",
		"has_sprite", "calc_draw_rect", "draw_sprite_fit", "draw_sprite_centered", "draw_sprite_flipped",
		"main_node", "draw_card", "KICK_ANIM_DURATION", "RESPAWN_SAFE_SHATTER_RADIUS", "COMBO_SCORE_TABLE",
		"EFFECT_SCRIPT", "COMMON_WIDTHS", "COMMON_HEIGHTS", "_value_labels", "back_to_menu"]
	var script_text := _all_script_text("res://scripts")
	for dn in dead_names:
		h.expect(not script_text.contains(dn), "DeadSurface: '%s' has zero references in scripts/" % dn)
	for act in ["pull_up", "pull_down", "throttle_up", "throttle_down", "bomb", "action_shove"]:
		h.expect(not InputMap.has_action(act), "DeadSurface: Sopwith InputMap action '%s' removed" % act)
	var gm_consts: Dictionary = (load("res://scripts/game_manager.gd") as GDScript).get_script_constant_map()
	h.expect_eq(int(gm_consts.get("CONFIG_MIGRATION_VERSION", -1)), 1, "DeadSurface: CONFIG_MIGRATION_VERSION retained at 1")
	var b7 := _board(LevelCatalog.get_round_config(1))
	h.expect(b7.has_method("shove_block_at"), "KeepList: GridBoard.shove_block_at retained (bot/test API)")
	h.expect(b7.player != null and b7.player.has_method("trigger_virtual_shove"), "KeepList: Player.trigger_virtual_shove retained (bot/test API)")
	b7.get_parent().remove_child(b7); b7.free(); _live_boards.pop_back()

	# M10: endless baseline continuity + schema versioning (light config checks;
	# heavy bot clearability lives in the calibration report above).
	var cfg15 := LevelCatalog.generate_endless_config(15)
	h.expect_near(cfg15.player_speed, 8.75, 0.0001, "EndlessBaseline: round 15 player speed continues from R14")
	h.expect_near(cfg15.slide_speed, 28.25, 0.0001, "EndlessBaseline: round 15 slide speed continues from R14")
	h.expect_eq(cfg15.combo_score_table, LevelCatalog.ENDLESS_COMBO_TABLE, "EndlessBaseline: combo table continues from R14")
	h.expect_eq(cfg15.diamond_align_points, LevelCatalog.ENDLESS_ALIGN_POINTS, "EndlessBaseline: align points continue from R14")
	h.expect_eq(cfg15.initial_enemies, LevelCatalog.ENDLESS_INITIAL_ENEMIES, "EndlessBaseline: initial enemies continue from R14")
	h.expect_eq(cfg15.block_durability, LevelCatalog.ENDLESS_DURABILITY, "EndlessBaseline: durability continues from R14")
	var cfg100 := LevelCatalog.generate_endless_config(100)
	h.expect(cfg100.player_speed <= 9.2 and cfg100.slide_speed <= LevelCatalog.ENDLESS_SLIDE_SPEED_MAX, "EndlessBaseline: round 100 speeds bounded by caps")
	h.expect(is_finite(cfg100.get_player_speed()) and is_finite(cfg100.get_enemy_speed()) and is_finite(cfg100.get_slide_speed()), "EndlessBaseline: round 100 effective speeds finite")
	h.expect_eq(cfg100.enemy_count, GameConfig.MAX_QUOTA_BEES, "EndlessBaseline: round 100 quota capped at MAX_QUOTA_BEES")
	h.expect_eq(LevelCatalog.get_round_config(1).schema_version, LevelConfig.SCHEMA_VERSION, "Schema: handcrafted round loads at current schema version")
	var cfg_future := LevelCatalog.get_round_config(2)
	cfg_future.schema_version = LevelConfig.SCHEMA_VERSION + 90
	cfg_future.parse_layout()
	h.expect_eq(cfg_future.schema_version, LevelConfig.SCHEMA_VERSION + 90, "Schema: future version is loud and left untouched by migration")

class SyntheticState extends State:
	var enters := 0
	var exits := 0
	var updates := 0
	func enter() -> void:
		enters += 1
	func exit() -> void:
		exits += 1
	func update(_delta: float) -> void:
		updates += 1

## One-place extension contracts: a new SfxCatalog row, a new AI state, and a
## new catalog round each plug in at exactly one place, with zero edits to
## GridBoard/Enemy/Player (proven here with test-only registrations).
func _test_extensibility_contracts() -> void:
	# SfxCatalog rows are self-consistent (appending one row+stem is the whole job).
	var seen_stems := {}
	for i in range(SfxCatalog.NAMES.size()):
		var nm: String = SfxCatalog.NAMES[i]
		h.expect_eq(SfxCatalog.ordinal_of(nm), i, "Contract SfxCatalog: %s ordinal == row index" % nm)
		var stem := SfxCatalog.stem_for_event(i)
		h.expect(stem != "" and not seen_stems.has(stem), "Contract SfxCatalog: %s stem unique" % nm)
		seen_stems[stem] = true
	h.expect_eq(SfxCatalog.NAMES.size(), SfxCatalog.STEMS.size(), "Contract SfxCatalog: NAMES/STEMS parallel")

	# LSP: every registered AI state script instantiates as a State with the full lifecycle.
	for key in AIStates.ORDER:
		var st := (load(AIStates.SCRIPTS[key]) as GDScript).new()
		h.expect(st is State, "Contract LSP: %s instantiates as State" % String(key))
		h.expect(st.has_method("enter") and st.has_method("update") and st.has_method("exit") and st.has_method("physics_update"), "Contract LSP: %s exposes lifecycle" % String(key))
		st.free()

	# OCP: a test-only state registers and transitions through AIStateMachine untouched.
	var fsm := AIStateMachine.new()
	var s1 := SyntheticState.new()
	s1.name = "Syntheticonly"
	var s2 := SyntheticState.new()
	s2.name = "Otheronly"
	fsm.add_child(s1)
	fsm.add_child(s2)
	root.add_child(fsm)
	fsm.initialize(&"syntheticonly")
	h.expect_eq(s1.enters, 1, "Contract OCP: synthetic state entered via registry")
	var transitions := [0]
	fsm.state_changed.connect(func(_s: State) -> void: transitions[0] += 1)
	fsm.transition_to(&"otheronly")
	h.expect_eq(transitions[0], 1, "Contract OCP: single state_changed per transition")
	h.expect_eq(s1.exits, 1, "Contract OCP: previous state exited once")
	h.expect_eq(s2.enters, 1, "Contract OCP: synthetic target entered")
	fsm.tick(0.016)
	h.expect(s2.updates >= 1, "Contract OCP: synthetic state updates via fsm tick")
	root.remove_child(fsm)
	fsm.free()

	# OCP: rounds beyond the handcrafted list plug in via generation fallback only.
	var beyond := LevelCatalog.handcrafted_count() + 1
	h.expect_eq(LevelCatalog.get_round_config(beyond).round_number, beyond, "Contract OCP: beyond-catalog round generated without catalog edits")

func _all_script_text(dir_path: String) -> String:
	var out := ""
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if dir.current_is_dir():
				out += _all_script_text(full)
			elif entry.ends_with(".gd"):
				out += FileAccess.get_file_as_string(full) + "\n"
		entry = dir.get_next()
	dir.list_dir_end()
	return out
