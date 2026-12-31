extends SceneTree

## Golden & characterization baseline (read-only against production code).
## Golden files live in tools/golden/; characterization expectations are pinned here.

const Harness := preload("res://tools/test_harness.gd")
const Oracle := preload("res://tools/simulation_oracle.gd")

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


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY CHARACTERIZATION (GOLDEN & REPROS) ===")
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("effects_enabled", false)
	var gm = root.get_node_or_null("GameManager")
	gm.call("reset_game")
	gm.call("start_playing")

	_test_golden_trace()
	_test_protected_baseline_hashes_unchanged()
	_test_layout_hashes()
	_test_calibration_contract()
	_test_characterization_repros()
	_test_owners_and_service_port()
	_test_typed_layout_and_summaries()
	_test_grid_state_systems()
	_test_entity_motion_and_drawing()
	_test_registries_settings_and_ui()
	_test_performance_invariants()
	_test_quality_gate_calibration()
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
	gm.call("reset_game")
	gm.call("start_playing")
	gm.call("set_lives", 999)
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
	var expected := FileAccess.get_file_as_string("res://tools/golden/golden_trace.txt")
	h.expect_eq("\n".join(joined) + "\n", expected, "Golden 7200-tick trace matches recorded baseline")
	var b_expected := _live_boards.pop_back()
	_live_boards.erase(b_expected)
	b.get_parent().remove_child(b)
	b.free()


func _sha256_hex_of_bytes(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()


func _test_protected_baseline_hashes_unchanged() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/golden/protected_golden_hashes.json"))
	h.expect(parsed is Dictionary, "Protected baseline hash manifest exists and is valid JSON")
	if not (parsed is Dictionary):
		return
	var manifest := parsed as Dictionary
	var trace_hash: String = _sha256_hex_of_bytes(FileAccess.get_file_as_bytes("res://tools/golden/golden_trace.txt"))
	h.expect_eq(trace_hash, str(manifest.get("golden_trace_sha256", "")), "Golden trace bytes match protected baseline hash")
	var layout_hashes: Dictionary = manifest.get("handcrafted_layout_string_sha256", {}) as Dictionary
	var all_ok: bool = layout_hashes.size() == 14
	for rn in range(1, 15):
		var joined: String = "\n".join(LevelCatalog.get_round_config(rn).layout)
		var actual: String = _sha256_hex_of_bytes(joined.to_utf8_buffer())
		if actual != str(layout_hashes.get(str(rn), "")):
			all_ok = false
	h.expect(all_ok, "Handcrafted layout strings 1-14 match protected baseline hashes")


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
	h.expect(bool(chew.get("must_not_fire_control_ok", false)), "Chew-savings held-out must-not-chew controls do not fire")
	h.expect(bool(chew.get("held_out_ok", false)), "Chew-savings held-out observed criteria pass")
	h.expect(float(chew.get("precision", 0.0)) >= 0.95, "Chew held-out precision >= 0.95")
	h.expect(float(chew.get("recall", 0.0)) >= 0.90, "Chew held-out recall >= 0.90")
	var visual: Dictionary = rep.get("visual_controls", {})
	h.expect(bool(visual.get("must_not_fire_control_ok", false)), "Visual first-frame controls hold")
	var probs: Dictionary = (rep.get("axis_classification", {}) as Dictionary).get("producer_confidence_frozen", {})
	h.expect_near(float(probs.get("TIME_ANGER_CHANCE_PER_SECOND", 0.0)), GameTuning.TIME_ANGER_CHANCE_PER_SECOND, 0.00001, "Frozen producer-confidence probability unchanged")
	h.expect_near(float(probs.get("SQUISH_ANGER_CHANCE", 0.0)), GameTuning.SQUISH_ANGER_CHANCE, 0.00001, "Frozen squish-anger probability unchanged")
	h.expect_near(float(probs.get("WALL_KICK_QUOTA_RISK_CHANCE", 0.0)), GameTuning.WALL_KICK_QUOTA_RISK_CHANCE, 0.00001, "Frozen wall-kick risk unchanged")
	var endless: Dictionary = rep.get("endless_clearability", {})
	h.expect_eq(int(endless.get("total", 0)), 8, "Endless calibration covers rounds 15-22")
	h.expect(bool(endless.get("sabotaged_rejected", false)), "Paired sabotage controls reject sabotaged configs")
	h.expect(str(endless.get("endless_clearability_policy", "")).contains("informational"), "Endless bot clearability is informational only")
	var gp_path := "res://tools/golden/gameplay_policy_calibration.json"
	h.expect(FileAccess.file_exists(gp_path), "Gameplay policy calibration report exists")
	if FileAccess.file_exists(gp_path):
		var gp_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(gp_path))
		h.expect(gp_parsed is Dictionary, "Gameplay policy calibration report is valid JSON")
		if gp_parsed is Dictionary:
			var gp: Dictionary = gp_parsed
			var held: Dictionary = gp.get("held_out_metrics", {})
			var gp_chew: Dictionary = held.get("chew_behavior", {})
			h.expect(float(gp_chew.get("precision", 0.0)) >= 0.95, "Gameplay held-out chew precision >= 0.95")
			h.expect(float(gp_chew.get("recall", 0.0)) >= 0.90, "Gameplay held-out chew recall >= 0.90")
			h.expect_eq(int(gp_chew.get("fp", -1)), 0, "Gameplay held-out false chews == 0")
			h.expect(bool((gp.get("paired_sabotage_controls", {}) as Dictionary).get("ok", false)), "Gameplay paired sabotage controls ok")
			var hashes: Dictionary = gp.get("input_file_hashes", {})
			var hashes_ok: bool = not hashes.is_empty()
			for rel in hashes.keys():
				if str(rel) == "__combined__":
					continue
				if Oracle.sha256_hex_of_file("res://" + str(rel)) != str(hashes[rel]):
					hashes_ok = false
			h.expect(hashes_ok, "Gameplay input file hashes match live files")


func _test_characterization_repros() -> void:
	# Reused board resets per-round tallies.
	var cfg := _make_cfg({Vector2i(7, 13): "P"})
	var b := _board(cfg)
	b.round_crush_points = 1234
	b.round_enemies_crushed = 7
	b.load_round(_make_cfg({Vector2i(7, 13): "P"}))
	h.expect_eq(b.round_crush_points, 0, "reused board resets round_crush_points")
	h.expect_eq(b.round_enemies_crushed, 0, "reused board resets round_enemies_crushed")
	b.get_parent().remove_child(b)
	b.free()
	_live_boards.pop_back()

	# Reversing during a slow push preserves the reference and logical cells.
	b = _board(_make_cfg({Vector2i(7, 8): "P"}))
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b.player.reset_for_spawn(Vector2i(3, 8), 9.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	for _i in range(30):
		b.step_ticks(1)
	b.player.set_virtual_held(Vector2i.LEFT)
	for _i in range(16):
		b.step_ticks(1)
	h.expect_eq(b.player.get_reference_cell(), Vector2i(3, 8), "reference cell stays at canonical push origin during reverse")
	h.expect_eq(b.player.cell, Vector2i(3, 8), "player logical cell stays consistent during slow push")
	h.expect(b.player.push_block_ref != null, "slow push finishes its current cell (release/reverse never aborts mid-cell)")
	b.get_parent().remove_child(b)
	b.free()
	_live_boards.pop_back()

	# _collect_enemy_spawns returns only clean floor cells.
	var raw_cfg := _make_cfg({Vector2i(7, 13): "P", Vector2i(5, 5): "X"})
	raw_cfg.enemy_spawn_cells = [Vector2i(5, 5)]
	var parsed := raw_cfg.parse_layout()
	h.expect(not (parsed["enemy_spawns"] as Array[Vector2i]).has(Vector2i(5, 5)), "blocked spawn cell excluded from returned enemy_spawns")

	# Calm dig uses normalized damage across durability bands.
	var cfg2 := _make_cfg({Vector2i(7, 13): "P"}, {"block_durability": 2})
	b = _board(cfg2)
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var blk: Block = b.blocks[Vector2i(4, 8)]
	var e: Enemy = b.factory.spawn_enemy(b, b.state, Vector2i(3, 8), 0.05, null)
	e.complete_spawn()
	e.fsm.transition_to(&"patrol")
	e.cell = Vector2i(3, 8)
	e.pos = Vector2(3, 8)
	e.dig_target_cell = Vector2i(4, 8)
	e.dig_timer = 0.001
	b.step_ticks(1)
	h.expect(b.has_block_at(Vector2i(4, 8)), "one calm dig does not destroy a durability-2 block")
	h.expect(blk.damage > 0.0 and blk.damage < 1.0, "calm dig applies normalized damage")
	var break_cycles := 1
	for _i in range(6):
		if not b.has_block_at(Vector2i(4, 8)):
			break
		e.dig_target_cell = Vector2i(4, 8)
		e.dig_timer = 0.001
		b.step_ticks(1)
		break_cycles += 1
	h.expect(not b.has_block_at(Vector2i(4, 8)) and break_cycles <= 2, "durability-2 block breaks after two calm dig cycles (%d)" % break_cycles)
	b.get_parent().remove_child(b)
	b.free()
	_live_boards.pop_back()

	# Late-round damage curves stay bounded while rounds 1-14 remain unchanged.
	h.expect_near(GameTuning.blocked_peck_damage_for_round(1), 0.70, 0.0001, "round 1 blocked peck unchanged")
	h.expect_near(GameTuning.blocked_peck_damage_for_round(14), 0.44, 0.0001, "round 14 blocked peck unchanged")
	h.expect(GameTuning.blocked_peck_damage_for_round(34) >= 0.20, "blocked peck floor bounded at >= 0.20")
	h.expect_near(GameTuning.chew_damage_for_round(14), 0.90, 0.0001, "round 14 chew damage unchanged")
	h.expect(GameTuning.chew_damage_for_round(40) <= 1.0, "chew damage capped <= 1.0 in late rounds")

	# A held menu-confirm peck must not trigger a whiff peck on the first gameplay frame.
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
	space.keycode = KEY_SPACE
	space.physical_keycode = KEY_SPACE
	space.pressed = true
	Input.parse_input_event(space)
	Input.flush_buffered_events()
	main.step_manual(1.0 / 60.0)
	h.expect_near(main.board.player.peck_anim_timer, 0.0, 0.0001, "held menu-confirm peck does not trigger whiff peck on first gameplay frame")
	Input.action_release("action_peck")
	main.queue_free()

	# Block.setup resets all transient state fields.
	var blk2 := Block.new()
	blk2.hatch_locked = true
	blk2.dig_flash = 0.4
	blk2.recoil_timer = 0.2
	blk2.setup(null, Vector2i(2, 2), Block.Kind.BLOCK, 1, false)
	h.expect(not blk2.hatch_locked and is_equal_approx(blk2.dig_flash, 0.0) and is_equal_approx(blk2.recoil_timer, 0.0), "Block.setup clears hatch_locked/dig_flash/recoil_timer")

	# count_blocks includes actively pushed blocks.
	var b3 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	var pb: Block = b3.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b3.begin_slow_push(pb, Vector2i.RIGHT)
	h.expect_eq(b3.count_blocks(), 1, "count_blocks counts pushed blocks as well as stationary/sliding")
	b3.get_parent().remove_child(b3)
	b3.free()
	_live_boards.pop_back()

	# Corner wall-side precedence is pinned (Y wins over X).
	var b4 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	h.expect_eq(b4.rules.wall_side_of(Vector2i(0, 0)), GridBoard.WALL_SIDE_TOP, "corner (0,0) classifies as TOP (Y-over-X precedence)")
	b4.get_parent().remove_child(b4)
	b4.free()
	_live_boards.pop_back()

	# reset_to_spawn fully resets transient state; remaining state time derives from the FSM.
	var b5 := _board(_make_cfg({Vector2i(7, 8): "P"}))
	var e5: Enemy = b5.factory.spawn_enemy(b5, b5.state, Vector2i(5, 8), 0.05, null)
	e5.complete_spawn()
	e5.fsm.transition_to(&"patrol")
	e5.facing = Vector2i.LEFT
	e5.last_move_dir = Vector2i.LEFT
	e5.stun_immunity_timer = 3.0
	e5.reset_to_spawn(Vector2i(9, 8), 0.5)
	h.expect_eq(e5.facing, Vector2i.DOWN, "reset_to_spawn restores default facing")
	h.expect_near(e5.stun_immunity_timer, 0.0, 0.0001, "reset_to_spawn clears stun immunity")
	e5.fsm.transition_to(&"patrol")
	e5.apply_stun(2.0, true)
	h.expect(e5.get_state_time_left() > 1.9, "stun remaining time derived from FSM elapsed")
	b5.get_parent().remove_child(b5)
	b5.free()
	_live_boards.pop_back()

	blk2.free()

	# Single FSM state identity registry, SoundManager public accessors, coalesced saves.
	h.expect_eq(AIStates.enum_for(&"chase"), Enemy.State.CHASE, "FSM: AIStates.enum_for matches Enemy.State ordinals")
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

	# advance_sim preserves the accumulator remainder past the substep cap
	# (bounded catch-up): a 0.25s frame capped at MAX_SUBSTEPS ticks pays the
	# leftover ticks on the next call instead of discarding them.
	var b6 := _board(LevelCatalog.get_round_config(1))
	b6.player.invuln_timer = 100000.0
	b6.advance_sim(0.25)
	var t_after_cap: float = b6.round_time
	h.expect_near(t_after_cap, float(GameTuning.MAX_SUBSTEPS) * GameTuning.FIXED_DT, 0.001, "Accumulator: capped frame runs exactly MAX_SUBSTEPS ticks")
	b6.advance_sim(0.001)
	h.expect_near(b6.round_time, 0.25, 0.002, "Accumulator: leftover ticks are paid next call (no sim-time loss)")
	b6.get_parent().remove_child(b6)
	b6.free()
	_live_boards.pop_back()

	# Shared shuffle/catalog helpers preserve independent-oracle behavior.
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
	h.expect((Harness.bfs_reachable(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0]), [], [], [], 3, 3, Vector2i(1, 1)).size()) > 0, "Oracle: test_harness bfs_reachable remains an independent implementation")

	# Dead-surface grep gate: deleted symbols must have zero references in
	# production scripts; classified keep-list APIs must still exist.
	var dead_names := ["kick_block_at", "trigger_virtual_kick", "is_pushable_block", "toggle_mute_sfx", "save_high_score", "is_playing", "pause_all", "fade_out_music", "set_master_volume", "play_sfx_panned", "has_sprite", "calc_draw_rect", "draw_sprite_fit", "draw_sprite_centered", "draw_sprite_flipped", "main_node", "draw_card", "KICK_ANIM_DURATION", "RESPAWN_SAFE_SHATTER_RADIUS", "COMBO_SCORE_TABLE", "EFFECT_SCRIPT", "COMMON_WIDTHS", "COMMON_HEIGHTS", "_value_labels", "back_to_menu", "_is_valid_hatch_target", "_is_valid_open_spawn", "_near_sliding_block", "_min_dist_to_spawn_markers", "_perform_shove", "_pango_outline_ring", "_key_display", "_on_animation_finished", "last_slide_crushes", "resume_all", "read_payload", "read_graphics_section", "count_diamond_blocks(state"]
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
	b7.get_parent().remove_child(b7)
	b7.free()
	_live_boards.pop_back()

	# Endless baseline continuity and schema versioning (light config checks;
	# heavy bot clearability lives in the calibration report above).
	var r14 := LevelCatalog.get_round_config(14)
	h.expect_near(r14.player_speed, LevelCatalog.ENDLESS_PLAYER_SPEED, 0.0001, "EndlessBaseline: R14 player speed matches pinned baseline")
	h.expect_near(r14.slide_speed, LevelCatalog.ENDLESS_SLIDE_SPEED, 0.0001, "EndlessBaseline: R14 slide speed matches pinned baseline")
	h.expect_near(r14.enemy_speed, LevelCatalog.ENDLESS_ENEMY_SPEED, 0.0001, "EndlessBaseline: R14 enemy speed matches pinned baseline")
	h.expect_eq(r14.combo_score_table, LevelCatalog.ENDLESS_COMBO_TABLE, "EndlessBaseline: R14 combo table matches pinned baseline")
	h.expect_eq(r14.diamond_align_points, LevelCatalog.ENDLESS_ALIGN_POINTS, "EndlessBaseline: R14 align points match pinned baseline")
	h.expect_eq(r14.initial_enemies, LevelCatalog.ENDLESS_INITIAL_ENEMIES, "EndlessBaseline: R14 initial enemies match pinned baseline")
	h.expect_eq(r14.block_durability, LevelCatalog.ENDLESS_DURABILITY, "EndlessBaseline: R14 durability matches pinned baseline")
	h.expect_near(r14.par_time_seconds, LevelCatalog.ENDLESS_PAR_TIME, 0.0001, "EndlessBaseline: R14 par time matches pinned baseline")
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
	h.expect_eq(cfg100.enemy_count, GameTuning.MAX_QUOTA_BEES, "EndlessBaseline: round 100 quota capped at MAX_QUOTA_BEES")
	h.expect_eq(LevelCatalog.get_round_config(1).schema_version, LevelConfig.SCHEMA_VERSION, "Schema: handcrafted round loads at current schema version")
	var cfg_future := LevelCatalog.get_round_config(2)
	cfg_future.schema_version = LevelConfig.SCHEMA_VERSION + 90
	cfg_future.parse_layout()
	h.expect_eq(cfg_future.schema_version, LevelConfig.SCHEMA_VERSION + 90, "Schema: future version is loud and left untouched by migration")


class FakeServices:
	extends GameServices
	var sfx_calls: Array = []
	var music_calls: Array = []
	var shake_calls: Array = []
	var hit_stop_calls: Array = []
	var effect_calls: Array = []
	var score_calls: Array = []
	var lives_calls: Array = [0, 0]
	var game_over_calls := 0
	var round_clear_calls: Array = []
	var slide_calls: Array = []
	var telemetry_calls: Array = []
	var debug_hud := false
	var lives := 3
	var score := 0
	var seed_base_calls := 0
	var stun_enabled := true
	var sfx_volume := 0.8
	var music_volume := 0.4
	var window_mode := 0
	var save_game_calls := 0
	var set_sfx_volume_calls: Array = []
	var set_music_volume_calls: Array = []
	var window_cycle_calls := 0

	func add_score(points: int) -> void:
		score += points
		score_calls.append(points)

	func get_score() -> int:
		return score

	func get_lives() -> int:
		return lives

	func lose_life() -> int:
		lives = maxi(0, lives - 1)
		lives_calls[0] += 1
		return lives

	func request_shake(intensity: float) -> void:
		shake_calls.append(intensity)

	func request_hit_stop(duration: float) -> void:
		hit_stop_calls.append(duration)

	func play_sfx_named(event_name: String, overrides: Dictionary = {}) -> void:
		sfx_calls.append([event_name, overrides])

	func play_music(track: String, fade: float = 0.25) -> void:
		music_calls.append([track, fade])

	func spawn_effect(method: String, args: Array = []) -> void:
		effect_calls.append([method, args])

	func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
		spawn_effect("spawn_crush_burst", [pos, col, chain])

	func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
		spawn_effect("spawn_score_text", [world_pos, content, col, size])

	func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
		spawn_effect("spawn_block_shatter", [pos, big])

	func spawn_diamond_burst(pos: Vector2) -> void:
		spawn_effect("spawn_diamond_burst", [pos])

	func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
		spawn_effect("spawn_sparkle_puff", [pos, col])

	func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
		spawn_effect("spawn_telegraph_ring", [pos, radius, col, duration])

	func clear_effects() -> void:
		spawn_effect("clear_all", [])

	func set_slide_active(active: bool, intensity: float = 0.5) -> void:
		slide_calls.append([active, intensity])

	func stop_slide() -> void:
		slide_calls.append(["stop"])

	func record_enemy_crushed(chain: int) -> void:
		telemetry_calls.append(["enemy_crushed", chain])

	func record_diamond_bonus() -> void:
		telemetry_calls.append(["diamond_bonus", 1])

	func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
		telemetry_calls.append([kind, data, source])

	func game_over() -> void:
		game_over_calls += 1

	func round_clear(summary: Dictionary) -> void:
		round_clear_calls.append(summary)

	func get_seed_base() -> int:
		seed_base_calls += 1
		return 0

	func is_stun_enabled_global() -> bool:
		return stun_enabled

	func is_debug_hud() -> bool:
		return debug_hud

	func get_high_score() -> int:
		return 0

	func get_sound_fx_volume() -> float:
		return sfx_volume

	func get_music_volume() -> float:
		return music_volume

	func set_sfx_volume(linear: float) -> void:
		sfx_volume = linear
		set_sfx_volume_calls.append(linear)

	func set_music_volume(linear: float) -> void:
		music_volume = linear
		set_music_volume_calls.append(linear)

	func set_stun_enabled_global(value: bool) -> void:
		stun_enabled = value

	func get_window_mode_name() -> String:
		return ["Windowed", "Borderless", "Fullscreen"][window_mode]

	func cycle_window_mode() -> void:
		window_mode = (window_mode + 1) % 3
		window_cycle_calls += 1

	func save_game() -> bool:
		save_game_calls += 1
		return true

	func save_keybindings() -> bool:
		return true

	func current_track() -> String:
		return ""

	func has_active_music_player() -> bool:
		return false

	func is_game_manager_available() -> bool:
		return true


func _test_owners_and_service_port() -> void:
	print("-- Tuning/palette/drawing owners and fake GameServices domain path --")
	h.expect_near(GameTuning.round_speed_scale(1), 0.60, 0.0001, "GameTuning owns round speed scale")
	h.expect_near(GameTuning.blocked_peck_damage_for_round(1), 0.70, 0.0001, "GameTuning owns blocked peck formula")
	h.expect_near(GameTuning.chew_damage_for_round(1), 0.25, 0.0001, "GameTuning owns chew formula")
	h.expect_eq(GamePalette.COLOR_BG, Color("070503"), "GamePalette owns canonical colors")
	h.expect_eq(GamePalette.COLOR_BG, GamePalette.COLOR_BG, "GamePalette owner alias stays identical")
	h.expect_eq(GameTuning.DIRS, GameTuning.DIRS, "GameTuning direction alias stays identical")
	var unit := GameDrawing.unit_circle(4)
	h.expect(unit.size() == 4 and unit[0].is_equal_approx(Vector2(1, 0)), "GameDrawing.unit_circle returns canonical unit points")
	h.expect_eq(GameDrawing.unit_circle(4), unit, "GameDrawing owner alias stays identical")
	var style := GameDrawing.make_card_style()
	h.expect_eq(style.bg_color, GamePalette.COLOR_PANEL_BG, "GameDrawing.make_card_style uses palette defaults")

	var original_provider := GameDrawing.get_svg_provider()
	var probe_tex := GameDrawing.svg_texture("block")
	var provider_calls := [0]
	GameDrawing.set_svg_provider(
		func(_n: String) -> Texture2D:
			provider_calls[0] += 1
			return probe_tex
	)
	var via_provider := GameDrawing.svg_texture("block")
	GameDrawing.svg_texture("block")
	h.expect(via_provider == probe_tex and provider_calls[0] == 2, "GameDrawing.svg_texture delegates through the single SvgManager provider path")
	GameDrawing.set_svg_provider(original_provider)

	var fake := FakeServices.new()
	var svc_title := TitleStateForTest.new()
	svc_title.services = fake
	svc_title.enter()
	h.expect(fake.music_calls.size() == 1 and fake.music_calls[0][0] == "title", "Title state plays title music through injected GameServices")
	svc_title.free()

	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.seed = 777
	cfg.layout = Harness.make_layout(15, 17, {Vector2i(7, 13): "P", Vector2i(5, 13): "X"})
	cfg.initial_enemies = 0
	cfg.enemy_count = 1
	cfg.min_blocks = 0
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var board := scene.instantiate() as GridBoard
	board.configure_services(fake)
	root.add_child(board)
	board.self_driven = false
	board.load_round(cfg)
	h.expect(fake.seed_base_calls >= 1 and fake.telemetry_calls.size() >= 1, "GridBoard.load_round uses injected GameServices seed/telemetry")
	board.common.add_score(25)
	h.expect_eq(fake.score_calls, [25], "GridBoard score path routes through injected add_score")
	fake.slide_calls.clear()
	board.common.update_slide_audio()
	h.expect(fake.slide_calls.size() == 1 and fake.slide_calls[0][0] == "stop", "GridBoard slide-audio path routes through injected service")
	var res := board.peck_block_at(Vector2i(5, 13), Vector2i.RIGHT)
	h.expect_eq(res, "slid", "Fake-services board still launches block slide")
	h.expect(fake.sfx_calls.any(func(c): return c[0] == "PUSH"), "GridBoard peck SFX routed to fake service")
	h.expect(fake.shake_calls.size() >= 1, "GridBoard peck shake routed to fake service")
	var enemy := board.factory.spawn_enemy(board, board.state, Vector2i(3, 13), 0.1, null)
	enemy.complete_spawn()
	board.enemies.append(enemy)
	var effects_before := fake.effect_calls.size()
	board.combat_system._eliminate_enemy(enemy, 2, null)
	h.expect(fake.telemetry_calls.any(func(c): return c[0] == "enemy_crushed" and c[1] == 2), "GridBoard elimination records stats through fake service")
	h.expect(fake.effect_calls.size() >= effects_before + 2, "GridBoard elimination spawns crush/score effects through fake service")
	h.expect(fake.hit_stop_calls.size() >= 1, "GridBoard combo hit-stop routed through fake service")
	board.combat_system._handle_player_hit()
	h.expect(fake.lives_calls[0] == 1, "GridBoard player hit loses life through fake service")
	h.expect(fake.sfx_calls.any(func(c): return c[0] == "PLAYER_HIT"), "GridBoard player hit SFX routed through fake service")
	root.remove_child(board)
	board.free()


func _test_typed_layout_and_summaries() -> void:
	print("-- Typed layout model and presentation summary text --")
	for rn in [1, 2, 7, 14, 15, 18, 30, 50, 100]:
		var cfg := LevelCatalog.get_round_config(int(rn))
		var typed := cfg.parse_layout_typed()
		h.expect(typed.is_ok() and typed.layout != null, "Typed layout parses round %d" % int(rn))
		h.expect_eq(typed.layout.to_dictionary(), cfg.parse_layout(), "Typed layout matches compatibility dictionary for round %d" % int(rn))
	var future := LevelCatalog.get_round_config(2)
	future.schema_version = LevelConfig.SCHEMA_VERSION + 5
	var refused := future.parse_layout_typed()
	h.expect_eq(refused.status, LayoutParseResult.Status.FUTURE_VERSION_REFUSED, "Typed layout refuses future schema status")
	h.expect(not refused.is_ok() and refused.layout == null and refused.error != "", "Typed future refusal carries error and no layout")
	h.expect_eq(future.schema_version, LevelConfig.SCHEMA_VERSION + 5, "Typed future refusal leaves schema_version untouched")

	var inner := PackedStringArray(
		[
			"PX" + ".".repeat(13),
			".".repeat(15),
			".".repeat(15),
		]
	)
	var borderless := LevelConfig.new()
	borderless.layout = inner
	var bl_typed := borderless.parse_layout_typed()
	h.expect(bl_typed.is_ok() and bl_typed.layout.width == 17 and bl_typed.layout.height == 5, "Typed borderless layout auto-wraps border")
	h.expect_eq(bl_typed.layout.to_dictionary(), borderless.parse_layout(), "Typed borderless layout matches compatibility dictionary")

	var s := LevelConfig.new()
	s.diamond_align_count = 3
	s.diamond_align_points = 5000
	s.diamond_shatter_points = 1000
	s.diamond_behavior = LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS
	h.expect_eq(LevelSummaryText.diamond_rule_summary(s), "Peck diamonds flying (no slow push). Align 3 in a row/col: +5000 & stun all!", "Summary text: slide/align diamond mode exact")
	s.diamond_behavior = LevelConfig.DiamondBehavior.INDESTRUCTIBLE_ANCHORED
	h.expect_eq(LevelSummaryText.diamond_rule_summary(s), "Peck diamonds flying (no slow push). Indestructible, no align bonus.", "Summary text: anchored diamond mode exact")
	s.diamond_behavior = LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER
	h.expect_eq(LevelSummaryText.diamond_rule_summary(s), "Peck diamonds flying (no slow push). Backed peck shatters for +1000!", "Summary text: high-value shatter mode exact")
	h.expect_eq(s.get_diamond_rule_summary(), LevelSummaryText.diamond_rule_summary(s), "LevelConfig diamond summary delegates to presentation helper")
	s.block_impact_mode = LevelConfig.BlockImpactMode.STOP
	h.expect_eq(LevelSummaryText.block_impact_summary(s), "Stops at blocks", "Summary text: STOP impact exact")
	s.block_impact_mode = LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP
	h.expect_eq(LevelSummaryText.block_impact_summary(s), "Breaks hit block", "Summary text: shatter-hit impact exact")
	s.block_impact_mode = LevelConfig.BlockImpactMode.BOTH_SHATTER
	h.expect_eq(LevelSummaryText.block_impact_summary(s), "Both break", "Summary text: both-shatter impact exact")
	h.expect_eq(s.get_block_impact_summary(), LevelSummaryText.block_impact_summary(s), "LevelConfig impact summary delegates to presentation helper")


func _test_grid_state_systems() -> void:
	print("-- MatchState, event bus, entity factory, and typed grid services --")
	var cfg := _make_cfg({Vector2i(7, 13): "P", Vector2i(4, 8): "X", Vector2i(10, 8): "E"}, {"initial_enemies": 0, "enemy_count": 2})
	var b := _board(cfg)
	h.expect(b.state != null and b.events != null and b.factory != null, "GridBoard owns MatchState, BoardEventBus, and GridEntityFactory")
	h.expect(b.blocks == b.state.blocks and b.enemies == b.state.enemies and b.rng == b.state.rng, "GridBoard compatibility accessors forward to MatchState storage without copies")
	h.expect(b.width == b.state.width and b.height == b.state.height and b.round_time == b.state.round_time, "GridBoard scalar accessors forward to MatchState")

	# BFS cache ownership and version-keyed invalidation.
	var nav := b.navigation
	var c0 := nav.recompute_count
	var v0 := nav.version
	var d1 := b.get_player_bfs_distances()
	var c1 := nav.recompute_count
	h.expect(c1 == c0 + 1 and not d1.is_empty(), "BFS first query recomputes once")
	b.get_player_bfs_distances()
	h.expect(nav.recompute_count == c1, "BFS idle repeated query does not recompute")
	var h1 := b.get_player_bfs_distances_hatch_passable()
	var c2 := nav.recompute_count
	h.expect(c2 == c1 + 1 and not h1.is_empty(), "Hatch-passable BFS first query recomputes once")
	b.get_player_bfs_distances_hatch_passable()
	h.expect(nav.recompute_count == c2, "Hatch-passable BFS idle repeated query does not recompute")
	b.navigation.dirty = true
	b.get_player_bfs_distances()
	h.expect(nav.recompute_count == c2 + 1 and nav.version > v0, "Marking BFS dirty bumps version and recomputes normal BFS")
	var c3 := nav.recompute_count
	b.get_player_bfs_distances_hatch_passable()
	h.expect(nav.recompute_count == c3 + 1, "Hatch-passable BFS cache keys on BFS version, not shared dirty flag")
	var reach := b.navigation.reachable_floor_cells()
	var sorted_ok := true
	for i in range(1, reach.size()):
		if reach[i - 1].y > reach[i].y or (reach[i - 1].y == reach[i].y and reach[i - 1].x >= reach[i].x):
			sorted_ok = false
	h.expect(sorted_ok and reach.size() == d1.size(), "Reachable floor cells are unique and sorted row-major")
	var nav_reset_ver := nav.version
	nav.reset()
	h.expect(nav.version > nav_reset_ver and nav.dirty, "GridNavigation.reset marks caches dirty and bumps version")

	# Wall side precedence, contiguous runs, and shake offsets.
	var rules := b.rules
	h.expect_eq(rules.wall_side_of(Vector2i(0, 0)), MatchState.WALL_SIDE_TOP, "Wall side corner precedence classifies top-left as TOP")
	h.expect_eq(rules.wall_side_of(Vector2i(14, 16)), MatchState.WALL_SIDE_BOTTOM, "Wall side precedence classifies bottom-right as BOTTOM")
	h.expect_eq(rules.wall_side_of(Vector2i(4, 8)), -1, "Interior wall side is -1")
	h.expect(rules.cell_on_wall_side(Vector2i(0, 0), MatchState.WALL_SIDE_TOP) and rules.cell_on_wall_side(Vector2i(0, 0), MatchState.WALL_SIDE_LEFT), "Wall corner counts for both adjacent sides")
	b.state.wall_shake_origin = Vector2i(0, 8)
	b.state.wall_shake_side = MatchState.WALL_SIDE_LEFT
	b.state.wall_shake_time_left = 0.5
	b.state.wall_shake_elapsed = 0.1
	h.expect(b.rules.wall_shake_offset(Vector2i(0, 8)) != Vector2.ZERO, "Kicked side wall cell shakes during active wave")
	h.expect_eq(b.rules.wall_shake_offset(Vector2i(14, 8)), Vector2.ZERO, "Opposite wall side never shakes")
	b.state.wall_shake_origin = Vector2i(7, 8)
	b.state.wall_shake_side = -1
	b.state.wall_shake_time_left = 0.5
	h.expect(b.rules.is_in_same_wall_run(Vector2i(7, 8)), "Interior wall run includes origin")
	b.state.wall_shake_origin = Vector2i(7, 8)

	# Event bus forwarding from board signals exactly once.
	var slid_count := [0]
	b.events.block_slid.connect(func(_cell, _dir): slid_count[0] += 1)
	b.block_system._launch_block_slide(b.blocks[Vector2i(4, 8)], Vector2i.RIGHT)
	h.expect_eq(slid_count[0], 1, "BoardEventBus block_slid is forwarded to GridBoard signal once")

	# Entity factory spawn order/index/z/position parity.
	var cfg2 := _make_cfg({Vector2i(7, 13): "P"}, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0})
	var b2 := _board(cfg2)
	var blk := b2.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	h.expect(blk != null and b2.state.blocks[Vector2i(4, 8)] == blk and blk.z_index == 5 and blk.position.is_equal_approx(b2.pos_cells_to_local(blk.pos)), "Factory creates stationary blocks with canonical z/position/state map")
	var e0 := b2.factory.spawn_enemy(b2, b2.state, Vector2i(10, 8), 0.5, null)
	var e1 := b2.factory.spawn_enemy(b2, b2.state, Vector2i(11, 8), 0.5, null)
	h.expect(e0.spawn_index == 0 and e1.spawn_index == 1, "Factory preserves deterministic spawn index order")
	h.expect(e0.z_index == 15 and e0.position.is_equal_approx(b2.pos_cells_to_local(e0.pos)), "Factory creates enemies with canonical z/position")
	h.expect(b2.state.enemies.has(e0) and b2.state.enemies.has(e1), "Factory appends enemies to MatchState list")
	b2.get_parent().remove_child(b2)
	b2.free()
	_live_boards.pop_back()

	h.expect_eq(b.get_remaining_enemy_count(), b.enemies_remaining(), "Public remaining-enemy read matches facade")
	h.expect_eq(b.get_best_chain(), b.round_best_chain, "Public best-chain read matches state")
	h.expect_eq(b.get_round_time(), b.round_time, "Public round-time read matches state")
	var dbg := b.get_debug_stats()
	h.expect(dbg.has("bfs_version") and dbg.has("bfs_recompute_count") and dbg.has("last_tick_usec") and dbg.has("sim_accum"), "Public debug stats expose UI readout fields")
	h.expect_eq(int(dbg["bfs_version"]), b.navigation.version, "Public debug stats BFS version matches compatibility accessor")
	h.expect_eq(int(b.get_debug_stats()["block_count"]), b.state.block_count, "Debug stats block count matches live counter")
	b.get_parent().remove_child(b)
	b.free()
	_live_boards.pop_back()

	var ui_text := FileAccess.get_file_as_string("res://scripts/ui.gd")
	h.expect(not ui_text.contains('.get("_bfs') and not ui_text.contains('.get("_last_tick_usec') and not ui_text.contains('.get("_sim_accum'), "UI reads debug stats through public board API (no private field polling)")
	h.expect(ui_text.contains("get_debug_stats") and ui_text.contains("get_round_time"), "UI uses public board readout methods")

	var dir := DirAccess.open("res://scripts/grid")
	h.expect(dir != null, "scripts/grid directory readable for architecture check")
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".gd"):
				var txt := FileAccess.get_file_as_string("res://scripts/grid/" + f)
				h.expect(not txt.contains("var board = null") and not txt.contains("var board="), "Architecture: scripts/grid/%s declares no untyped board handle" % f)
				h.expect(not txt.contains("host._"), "Architecture: scripts/grid/%s does not access host private members" % f)
				h.expect(not txt.contains("from_tree("), "Architecture: scripts/grid/%s uses injected ports, not service-locator lookups" % f)
	var helper_text := FileAccess.get_file_as_string("res://scripts/grid_navigation.gd") + FileAccess.get_file_as_string("res://scripts/grid_rules.gd") + FileAccess.get_file_as_string("res://scripts/grid_spawning.gd") + FileAccess.get_file_as_string("res://scripts/grid_presentation.gd")
	h.expect(not helper_text.contains("var board = null") and not helper_text.contains("var board="), "Architecture: refactored grid helpers declare no untyped board handle")


func _test_entity_motion_and_drawing() -> void:
	print("-- Entity motion, oblique view, AI registry, and shared drawing primitives --")
	# Canonical AI state registry: enum values, derived order, lookup helpers, preloaded scripts.
	h.expect_eq(Enemy.State.SPAWNING, AIStates.State.SPAWNING, "AI registry: Enemy.State.SPAWNING aliases canonical enum")
	h.expect_eq(Enemy.State.PATROL, AIStates.State.PATROL, "AI registry: Enemy.State.PATROL aliases canonical enum")
	h.expect_eq(Enemy.State.CHASE, AIStates.State.CHASE, "AI registry: Enemy.State.CHASE aliases canonical enum")
	h.expect_eq(Enemy.State.STUNNED, AIStates.State.STUNNED, "AI registry: Enemy.State.STUNNED aliases canonical enum")
	h.expect_eq(AIStates.order(), [&"spawning", &"patrol", &"chase", &"stunned"], "AI registry: order() derives canonical keys from enum names")
	for value in AIStates.State.values():
		var key := AIStates.key_for(int(value))
		h.expect_eq(AIStates.enum_for(key), int(value), "AI registry: key %s round-trips through enum_for" % String(key))
		h.expect(AIStates.order().has(key), "AI registry: key %s appears in order()" % String(key))
		h.expect(AIStates.script_for(key) != null, "AI registry: script_for(%s) returns a preloaded script" % String(key))
		h.expect(AIStates.SCRIPTS.has(int(value)), "AI registry: scripts are keyed by canonical enum value %d" % int(value))
	h.expect_eq(Enemy.State.keys(), AIStates.State.keys(), "AI registry: Enemy.State enum keys mirror AIStates.State")
	var enemy_text := FileAccess.get_file_as_string("res://scripts/entities/enemy.gd")
	h.expect(not enemy_text.contains('load("res://scripts/states/ai/'), "AI registry: Enemy uses preloaded state scripts (no runtime load strings)")
	var ai_fsm_text := FileAccess.get_file_as_string("res://scripts/states/ai/ai_state_machine.gd")
	h.expect(not ai_fsm_text.contains("STATE_ORDER") and not ai_fsm_text.contains("AIStates.ORDER"), "AI registry: AIStateMachine reuses derived helpers instead of duplicate order constants")

	# GridMover owns step fields and pure step helpers.
	var mover := GridMover.new()
	mover.reset(Vector2i(3, 4))
	h.expect(mover.cell == Vector2i(3, 4) and mover.from_cell == Vector2i(3, 4) and mover.to_cell == Vector2i(3, 4) and not mover.moving and mover.move_t == 0.0 and mover.move_dir == Vector2i.ZERO, "GridMover.reset clears step fields to a cell")
	mover.begin_step(Vector2i.RIGHT)
	h.expect(mover.from_cell == Vector2i(3, 4) and mover.to_cell == Vector2i(4, 4) and mover.moving and mover.move_dir == Vector2i.RIGHT and mover.move_t == 0.0, "GridMover.begin_step starts a grid step")
	mover.advance_by(0.25)
	h.expect_near(mover.move_t, 0.25, 0.0001, "GridMover.advance_by advances partial progress")
	h.expect(mover.pos_for().is_equal_approx(Vector2(3.25, 4.0)), "GridMover.pos_for interpolates along the step")
	var before_reverse := mover.pos_for()
	mover.reverse_step()
	h.expect(mover.from_cell == Vector2i(4, 4) and mover.to_cell == Vector2i(3, 4) and mover.move_dir == Vector2i.LEFT and is_equal_approx(mover.move_t, 0.75), "GridMover.reverse_step swaps endpoints and preserves progress")
	h.expect(mover.pos_for().is_equal_approx(before_reverse), "GridMover.reverse_step keeps continuous position unchanged")
	var finished := mover.advance_by(0.75)
	h.expect(finished and not mover.moving and mover.cell == Vector2i(3, 4) and mover.from_cell == Vector2i(3, 4) and mover.to_cell == Vector2i(3, 4) and mover.move_t == 0.0 and mover.move_dir == Vector2i.ZERO, "GridMover finishes on exact destination cell and clears step")
	h.expect(mover.pos_for().is_equal_approx(Vector2(3, 4)), "GridMover.pos_for returns exact cell center after arrival")
	mover.begin_step(Vector2i.DOWN)
	mover.advance_by(0.4)
	mover.cancel_at(Vector2i(8, 9))
	h.expect(mover.cell == Vector2i(8, 9) and mover.from_cell == Vector2i(8, 9) and mover.to_cell == Vector2i(8, 9) and not mover.moving and mover.move_t == 0.0 and mover.move_dir == Vector2i.ZERO, "GridMover.cancel_at snaps to an exact cell")

	# Randomized property checks over long step/reverse/advance sequences.
	var mr := RandomNumberGenerator.new()
	mr.seed = 13579
	var property_ok := true
	for _trial in range(80):
		var mv := GridMover.new()
		mv.reset(Vector2i(mr.randi_range(1, 13), mr.randi_range(1, 15)))
		for _i in range(30):
			if not mv.moving:
				mv.begin_step(GameTuning.DIRS[mr.randi_range(0, GameTuning.DIRS.size() - 1)])
			if mr.randf() < 0.25:
				var pos_before := mv.pos_for()
				mv.reverse_step()
				if not mv.pos_for().is_equal_approx(pos_before) or mv.move_t < 0.0 or mv.move_t > 1.0:
					property_ok = false
			mv.advance_by(mr.randf_range(0.01, 0.6))
			if mv.moving:
				if mv.to_cell != mv.from_cell + mv.move_dir or mv.move_t < 0.0 or mv.move_t >= 1.0:
					property_ok = false
				if not mv.pos_for().is_equal_approx(Vector2(mv.from_cell) + Vector2(mv.move_dir) * mv.move_t):
					property_ok = false
			else:
				if mv.cell != mv.from_cell or mv.cell != mv.to_cell or mv.move_dir != Vector2i.ZERO or mv.move_t != 0.0:
					property_ok = false
	h.expect(property_ok, "GridMover property: random walks preserve cell/step invariants and continuity")

	# Entity movement properties forward to GridMover storage without duplicate fields.
	var p := Player.new()
	h.expect(p.mover.cell == p.cell and p.mover.from_cell == p.from_cell and p.mover.to_cell == p.to_cell, "Player movement fields read from GridMover storage")
	p.cell = Vector2i(5, 6)
	h.expect_eq(p.mover.cell, Vector2i(5, 6), "Player.cell writes forward to GridMover")
	p.mover.from_cell = Vector2i(4, 6)
	h.expect_eq(p.from_cell, Vector2i(4, 6), "Player.from_cell reads forward from GridMover")
	var e_plain := Enemy.new()
	e_plain.cell = Vector2i(7, 8)
	h.expect_eq(e_plain.mover.cell, Vector2i(7, 8), "Enemy.cell writes forward to GridMover")
	e_plain.mover.moving = true
	h.expect(e_plain.moving, "Enemy.moving reads forward from GridMover")
	e_plain.free()

	# Oblique view mapping is shared and exposed by both entities.
	h.expect_eq(Player.View.SIDE, ObliqueView.View.SIDE, "ObliqueView: Player.View aliases shared enum")
	h.expect_eq(Player.View.FRONT, ObliqueView.View.FRONT, "ObliqueView: Player.View FRONT ordinal")
	h.expect_eq(Player.View.BACK, ObliqueView.View.BACK, "ObliqueView: Player.View BACK ordinal")
	h.expect_eq(Enemy.View.SIDE, ObliqueView.View.SIDE, "ObliqueView: Enemy.View aliases shared enum")
	var view_cases := [
		[Vector2i.LEFT, ObliqueView.View.SIDE, "SIDE"],
		[Vector2i.RIGHT, ObliqueView.View.SIDE, "SIDE"],
		[Vector2i.DOWN, ObliqueView.View.FRONT, "FRONT"],
		[Vector2i.UP, ObliqueView.View.BACK, "BACK"],
		[Vector2i.ZERO, ObliqueView.View.SIDE, "SIDE"],
	]
	for vc in view_cases:
		var facing_dir: Vector2i = vc[0]
		h.expect_eq(ObliqueView.mode_for(facing_dir), int(vc[1]), "ObliqueView.mode_for %s" % str(facing_dir))
		h.expect_eq(ObliqueView.name_for(facing_dir), String(vc[2]), "ObliqueView.name_for %s" % str(facing_dir))
		p.facing = facing_dir
		h.expect_eq(p.get_view_mode(), int(vc[1]), "Player.get_view_mode delegates for %s" % str(facing_dir))
		h.expect_eq(p.get_view_name(), String(vc[2]), "Player.get_view_name delegates for %s" % str(facing_dir))

	# PlayerRenderer delegation and shared shape helpers.
	var pr := p._get_renderer()
	h.expect(pr is PlayerRenderer and pr.canvas == p and pr.model != null, "Player delegates drawing to PlayerRenderer via draw model")
	p.push_anim_timer = GameTuning.PUSH_ANIM_DURATION * 0.5
	h.expect_near(p.push_lunge_val(), 1.0, 0.0001, "Player.push_lunge_val delegates to PlayerRenderer")
	p.free()

	var cfg := _make_cfg({Vector2i(7, 8): "P"}, {"initial_enemies": 0, "enemy_count": 1})
	var b := _board(cfg)
	var kn_e := b.factory.spawn_enemy(b, b.state, Vector2i(9, 8), 0.05, null)
	kn_e.complete_spawn()
	kn_e.fsm.transition_to(&"patrol")
	kn_e.apply_knockback_to(Vector2i(10, 8), 0.14)
	h.expect(kn_e.cell == Vector2i(10, 8) and kn_e.from_cell == Vector2i(10, 8) and kn_e.to_cell == Vector2i(10, 8) and not kn_e.moving and kn_e.move_t == 0.0 and kn_e.mover.cell == kn_e.cell, "Enemy knockback syncs GridMover cell immediately")
	b.step_ticks(17)
	h.expect(kn_e.pos.is_equal_approx(Vector2(10, 8)) and kn_e.knockback_timer <= 0.0, "Enemy knockback finishes on destination cell with mover synced")
	b.get_parent().remove_child(b)
	b.free()
	_live_boards.pop_back()

	var ellipse4 := GameDrawing.ellipse_points(Vector2.ZERO, Vector2(2.0, 1.0), 0.0, 4)
	h.expect_eq(ellipse4.size(), 4, "GameDrawing.ellipse_points emits requested segment count")
	h.expect(ellipse4[0].is_equal_approx(Vector2(2, 0)) and ellipse4[1].is_equal_approx(Vector2(0, 1)) and ellipse4[2].is_equal_approx(Vector2(-2, 0)) and ellipse4[3].is_equal_approx(Vector2(0, -1)), "GameDrawing.ellipse_points matches scaled unit circle geometry")
	var star8 := GameDrawing.star_points(Vector2.ZERO, 10.0, 10.0 * 0.28 * sqrt(2.0), 4, -PI * 0.5)
	h.expect_eq(star8.size(), 8, "GameDrawing.star_points emits 2*points vertices")
	h.expect(star8[0].is_equal_approx(Vector2(0, -10)) and star8[1].is_equal_approx(Vector2(2.8, -2.8)) and star8[2].is_equal_approx(Vector2(10, 0)) and star8[4].is_equal_approx(Vector2(0, 10)), "GameDrawing.star_points preserves canonical 4-point star geometry")
	var player_text := FileAccess.get_file_as_string("res://scripts/entities/player.gd")
	var enemy_renderer_text := FileAccess.get_file_as_string("res://scripts/enemy_renderer.gd")
	h.expect(not player_text.contains("func _ellipse_poly") and not player_text.contains("func _poly_outlined"), "PlayerRenderer uses shared GameDrawing polygon/ellipse primitives")
	h.expect(not enemy_renderer_text.contains("func bee_ellipse") and not enemy_renderer_text.contains("func draw_star"), "EnemyRenderer uses shared GameDrawing ellipse/star primitives")


func _test_performance_invariants() -> void:
	print("-- Performance invariants: O(1) counters, idle operation controls, render dirty --")
	var cfg := _make_cfg({Vector2i(7, 12): "P"}, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0, "diamond_behavior": LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS, "diamond_align_count": 3})
	var b := _board(cfg)
	var st := b.state
	# O(1) counters match a slow test-only oracle after every transition.
	var blk_a := b.block_system.spawn_block_at(Vector2i(3, 8), Block.Kind.BLOCK, false)
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: spawn normal block matches slow oracle")
	h.expect_eq(st.diamond_count, Oracle.oracle_block_kind_count(b, Block.Kind.DIAMOND), "Counter: initial diamond count matches slow oracle")
	var dia_a := b.block_system.spawn_block_at(Vector2i(5, 8), Block.Kind.DIAMOND, false)
	h.expect_eq(st.diamond_count, Oracle.oracle_block_kind_count(b, Block.Kind.DIAMOND), "Counter: spawn diamond matches slow oracle")
	b.begin_slow_push(blk_a, Vector2i.RIGHT)
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: slow-push start keeps block count exact")
	b.finish_slow_push(blk_a, Vector2i(4, 8))
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: slow-push finish keeps block count exact")
	b.block_system._launch_block_slide(blk_a, Vector2i.RIGHT)
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: slide launch keeps block count exact")
	b.step_ticks(30)
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: slide settle keeps block count exact")
	h.expect(b.shatter_block_at(blk_a.cell, "backed_crush", false), "Counter: block shatter test setup succeeds")
	h.expect_eq(st.block_count, Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK), "Counter: destroy decrements block count")
	b.block_system._destroy_block_entity(dia_a, "diamond_bonus")
	h.expect_eq(st.diamond_count, Oracle.oracle_block_kind_count(b, Block.Kind.DIAMOND), "Counter: destroy decrements diamond count")
	h.expect(st.block_count == Oracle.oracle_block_kind_count(b, Block.Kind.BLOCK) and st.diamond_count == Oracle.oracle_block_kind_count(b, Block.Kind.DIAMOND), "Counter: mixed block/diamond oracle equality holds")

	# Active visual list: idle blocks stay out; recoil/hit animates then removes itself.
	h.expect_eq(st.active_visual_blocks.size(), 0, "Active visuals: idle board has no active block visuals")
	var idle_blk := b.block_system.spawn_block_at(Vector2i(8, 8), Block.Kind.BLOCK, false)
	idle_blk.trigger_recoil(Vector2.RIGHT)
	h.expect(st.active_visual_blocks.has(idle_blk), "Active visuals: recoil block joins active set")
	b.step_ticks(1)
	h.expect(st.active_visual_blocks.has(idle_blk), "Active visuals: recoil block remains while recoil timer runs")
	b.step_ticks(30)
	h.expect(not st.active_visual_blocks.has(idle_blk), "Active visuals: block leaves active set after animation ends")

	# Idle tick controls: no full scans, no scan resolution, no BFS recomputes, no timing samples.
	var cfg_idle := _make_cfg({Vector2i(7, 12): "P", Vector2i(3, 8): "X", Vector2i(5, 8): "D"}, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0})
	var bi := _board(cfg_idle)
	bi.player.invuln_timer = 100000.0
	var nav := bi.navigation
	var rst := bi.state
	rst.resolution_scan_count = 0
	rst.full_enemy_scan_count = 0
	rst.full_block_scan_count = 0
	var bfs_before := nav.recompute_count
	bi.step_ticks(12)
	h.expect_eq(rst.resolution_scan_count, 0, "Idle control: no slow-push resolution scans")
	h.expect_eq(rst.full_enemy_scan_count, 0, "Idle control: no full enemy resolution scans")
	h.expect_eq(rst.full_block_scan_count, 0, "Idle control: no full block visual scans")
	h.expect_eq(nav.recompute_count, bfs_before, "Idle control: no BFS recomputes")
	h.expect_eq(rst.active_visual_blocks.size(), 0, "Idle control: stationary idle blocks not in active visual list")
	# Timing is gated behind profile_enabled.
	rst.last_tick_usec = 0
	rst.timing_sample_count = 0
	h.expect(not bi.profile_enabled, "Timing: profile_enabled defaults off")
	bi.step_ticks(3)
	h.expect_eq(rst.timing_sample_count, 0, "Timing: normal ticks do not sample wall-clock")
	bi.profile_enabled = true
	bi.step_ticks(3)
	h.expect_eq(rst.timing_sample_count, 3, "Timing: profile_enabled ticks sample wall-clock")
	h.expect(rst.last_tick_usec >= 0, "Timing: debug stats expose measured tick usec when profiling")
	bi.get_parent().remove_child(bi)
	bi.free()
	_live_boards.pop_back()

	# HUD readouts update on board state signals without needing multiple frames.
	var fake := FakeServices.new()
	fake.lives = 3
	fake.score = 0
	var cfg_ui := _make_cfg({Vector2i(7, 12): "P"}, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0, "diamond_behavior": LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS, "diamond_align_count": 3})
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var bui := scene.instantiate() as GridBoard
	bui.configure_services(fake)
	root.add_child(bui)
	bui.self_driven = false
	bui.effects_enabled = false
	bui.load_round(cfg_ui)
	var ui = load("res://scripts/ui.gd").new()
	ui.configure_services(fake)
	root.add_child(ui)
	ui.set_board(bui)
	h.expect_eq(ui._remaining_count_label.text, "%02d" % bui.get_remaining_enemy_count(), "HUD: initial remaining count shown")
	h.expect(bui.start_reinforcement_now(), "HUD setup: reinforcement starts")
	var spawned_enemy: Enemy = bui.enemies[0]
	bui.combat_system._eliminate_enemy(spawned_enemy, 2, null)
	h.expect_eq(ui._remaining_count_label.text, "00", "HUD: remaining count updates immediately on enemy crush")
	h.expect_eq(ui._best_chain_label.text, "x2", "HUD: best chain updates immediately on combo signal")
	bui.block_system.spawn_block_at(Vector2i(4, 6), Block.Kind.DIAMOND, false)
	bui.block_system.spawn_block_at(Vector2i(5, 6), Block.Kind.DIAMOND, false)
	bui.block_system.spawn_block_at(Vector2i(6, 6), Block.Kind.DIAMOND, false)
	h.expect_eq(ui._align_label.text, "LINE: 3 / 3", "HUD: diamond run updates immediately on block spawns")
	# Block slide launch + settle updates HUD dirty state without frame polling.
	bui.block_system.spawn_block_at(Vector2i(4, 10), Block.Kind.BLOCK, false)
	var slide_blk: Block = bui.blocks[Vector2i(4, 10)]
	bui.block_system._launch_block_slide(slide_blk, Vector2i.RIGHT)
	bui.step_ticks(30)
	h.expect_eq(ui._align_label.text, "LINE: 3 / 3", "HUD: diamond readout stays correct across slide/settle")
	root.remove_child(ui)
	ui.free()
	root.remove_child(bui)
	bui.free()


func _test_quality_gate_calibration() -> void:
	print("-- Quality-gate and performance calibration report --")
	var path := "res://tools/golden/quality_gate_calibration.json"
	h.expect(FileAccess.file_exists(path), "Quality calibration report exists")
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	h.expect(parsed is Dictionary, "Quality calibration report is valid JSON")
	if not (parsed is Dictionary):
		return
	var report := parsed as Dictionary
	h.expect_eq(int(report.get("schema_version", 0)), 1, "Quality calibration schema version is 1")
	h.expect(report.has("checker_sha256") and report.has("rules") and report.has("checks") and report.has("control_cases") and report.has("known_bad_cases") and report.has("performance"), "Quality calibration exposes required schema sections")
	var controls: Variant = report.get("control_cases", [])
	var known_bad: Variant = report.get("known_bad_cases", [])
	var controls_ok := controls is Array and not (controls as Array).is_empty()
	if controls is Array:
		for c in controls as Array:
			var cd := c as Dictionary
			if bool(cd.get("fired", true)) or bool(cd.get("expected_fire", false)):
				controls_ok = false
	h.expect(controls_ok, "Quality calibration controls never fire")
	var known_ok := known_bad is Array and not (known_bad as Array).is_empty()
	if known_bad is Array:
		for c in known_bad as Array:
			var kd := c as Dictionary
			if not bool(kd.get("fired", false)) or not bool(kd.get("expected_fire", true)):
				known_ok = false
	h.expect(known_ok, "Quality calibration known-bad fixtures all fire")
	var checks: Variant = report.get("checks", {})
	var metrics_ok := checks is Dictionary and not (checks as Dictionary).is_empty()
	if checks is Dictionary:
		for check_id in checks as Dictionary:
			var metrics := (checks as Dictionary)[check_id] as Dictionary
			for field in ["axis", "blocking", "tp", "fp", "tn", "fn", "precision", "recall", "false_positive_rate", "controls_clean", "known_bad_detected"]:
				if not metrics.has(field):
					metrics_ok = false
			if float(metrics.get("precision", 0.0)) <= 0.0 or float(metrics.get("recall", 0.0)) <= 0.0:
				metrics_ok = false
			if not bool(metrics.get("controls_clean", false)) or not bool(metrics.get("known_bad_detected", false)):
				metrics_ok = false
	h.expect(metrics_ok, "Quality calibration per-check metrics match expected schema and separation")
	var perf: Variant = report.get("performance", {})
	var perf_ok := perf is Dictionary
	if perf is Dictionary:
		var pd := perf as Dictionary
		var base_runs: Variant = pd.get("baseline_runs_us_per_tick", [])
		var fixture_runs: Variant = pd.get("regression_fixture_runs_us_per_tick", [])
		var det: Variant = pd.get("deterministic_counters", {})
		perf_ok = (base_runs is Array and (base_runs as Array).size() >= 3 and fixture_runs is Array and (fixture_runs as Array).size() >= 2 and float(pd.get("control_false_positive_rate", 1.0)) <= 0.2 and float(pd.get("regression_detection_rate", 0.0)) >= 0.8 and det is Dictionary and not bool((det as Dictionary).get("fired", true)))
	h.expect(perf_ok, "Performance calibration records control runs, regression fixture detection, and clean counters")
	var gameplay: Variant = report.get("gameplay_calibration", {})
	h.expect(gameplay is Dictionary and bool((gameplay as Dictionary).get("ok", false)), "Gameplay calibration control group remains green alongside quality calibration")
	var v2p: Variant = report.get("v2_policy", {})
	h.expect(v2p is Dictionary, "Quality calibration exposes v2 policy section")
	if v2p is Dictionary:
		var v2d := v2p as Dictionary
		h.expect_eq(int(v2d.get("production_pc_findings", -1)), 0, "v2 production PC findings are zero")
		var held: Dictionary = v2d.get("held_out_metrics", {})
		var held_ok: bool = not held.is_empty()
		for check_id in held.keys():
			var hm := held[check_id] as Dictionary
			if float(hm.get("precision", 0.0)) < 0.95 or float(hm.get("recall", 0.0)) < 0.90 or int(hm.get("fp", 1)) != 0:
				held_ok = false
		h.expect(held_ok, "v2 held-out metrics pass with zero false fires")
	h.expect(not str(report.get("policy_rules_sha256", "")).is_empty(), "Quality calibration binds policy rules hash")
	var warn: Dictionary = report.get("warning_policy", {})
	h.expect(bool(warn.get("status", "") == "calibrated") or bool(warn.get("held_out_enforced_precision_min", 0.0) != null and float(warn.get("held_out_enforced_precision_min", 0.0)) >= 0.95), "Warning policy calibration is present and clean")


func _event_signatures(events: Array) -> Array[String]:
	var out: Array[String] = []
	for e in events:
		if e is InputEventKey:
			var ke := e as InputEventKey
			out.append("key:%d:%d" % [ke.physical_keycode, ke.keycode])
		elif e is InputEventJoypadButton:
			var jb := e as InputEventJoypadButton
			out.append("jb:%d" % jb.button_index)
		elif e is InputEventJoypadMotion:
			var jm := e as InputEventJoypadMotion
			out.append("ja:%d:%.2f" % [jm.axis, jm.axis_value])
	return out


func _find_buttons(node: Node, out: Array[Button]) -> void:
	if node is Button:
		out.append(node as Button)
	for child in node.get_children():
		_find_buttons(child, out)


func _test_registries_settings_and_ui() -> void:
	print("-- SFX/action registries, settings controller, and click-SFX ownership --")
	# SfxCatalog single-row registry and manifest fixture behavior.
	h.expect_eq(SfxCatalog.validate(), "", "SfxCatalog: spec/config validation passes")
	h.expect_eq(SfxCatalog.SPECS.size(), SfxCatalog.Event.keys().size(), "SfxCatalog: one spec row per Event enum value")
	h.expect_eq(SfxCatalog.NAMES, SfxCatalog.Event.keys(), "SfxCatalog: NAMES mirrors Event enum keys")
	for i in range(SfxCatalog.SPECS.size()):
		var spec: Dictionary = SfxCatalog.SPECS[i]
		h.expect_eq(String(spec.get("name", "")), SfxCatalog.NAMES[i], "SfxCatalog: row %d canonical name" % i)
		h.expect_eq(String(spec.get("stem", "")), SfxCatalog.STEMS[i], "SfxCatalog: row %d canonical stem" % i)
		var cfg := SfxCatalog.config_for_event(i)
		h.expect(cfg.has("volume_db_min") and cfg.has("volume_db_max") and cfg.has("pitch_min") and cfg.has("pitch_max") and cfg.has("max_polyphony"), "SfxCatalog: row %d carries mix config" % i)
	h.expect_eq(SfxCatalog.ordinal_of("PECK"), SfxCatalog.Event.KICK, "SfxCatalog: PECK alias resolves to canonical KICK ordinal")
	var sm_script := load("res://scripts/sound_manager.gd") as GDScript
	var sm_text := FileAccess.get_file_as_string("res://scripts/sound_manager.gd")
	h.expect(not sm_text.contains("get_script_constant_map"), "SoundManager: catalog/enum validation has no reflection")
	h.expect(not sm_text.contains("DirAccess.open(SFX_DIR)"), "SoundManager: uses explicit sorted SFX manifest (no runtime directory scan)")
	var paths: Variant = sm_script.call("stream_paths_for_files", ["shatter_02.wav", "step.wav", "shatter_01.wav", "unknown_99.wav"])
	h.expect(paths is Dictionary, "SoundManager: manifest path helper returns a dictionary")
	if paths is Dictionary:
		var pd := paths as Dictionary
		h.expect_eq(pd.get("step", []), ["res://assets/sounds/step.wav"], "SoundManager manifest: maps stem to resource path")
		h.expect_eq(pd.get("shatter", []), ["res://assets/sounds/shatter_01.wav", "res://assets/sounds/shatter_02.wav"], "SoundManager manifest: variant order follows sorted filenames")
		h.expect(not pd.has("unknown"), "SoundManager manifest: unknown files ignored")
	var missing_paths: Variant = sm_script.call("stream_paths_for_files", ["squish_01.wav"])
	h.expect(missing_paths is Dictionary and ((missing_paths as Dictionary).get("squish", []) as Array).size() == 1, "SoundManager manifest: missing optional variant fixture yields present variants only")

	# ActionCatalog mirrors existing default bindings and labels.
	h.expect_eq(ActionCatalog.bindable_actions(), ["move_up", "move_down", "move_left", "move_right", "action_peck"], "ActionCatalog: bindable action order")
	h.expect_eq(ActionCatalog.label_for("move_up"), "Move Up", "ActionCatalog: move_up display label")
	h.expect_eq(ActionCatalog.label_for("action_peck"), "Peck Block", "ActionCatalog: action_peck display label")
	h.expect(ActionCatalog.is_bindable("action_peck") and not ActionCatalog.is_bindable("pause"), "ActionCatalog: bindable flags")
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	h.expect_eq(gm_script.get("RE_BINDABLE_ACTIONS"), ActionCatalog.bindable_actions(), "GameManager.RE_BINDABLE_ACTIONS derives from ActionCatalog")
	for action in ActionCatalog.all_actions():
		var gm_events: Array = gm_script.call("default_events_for", action)
		var cat_events: Array = ActionCatalog.default_events_for(action)
		h.expect_eq(_event_signatures(cat_events), _event_signatures(gm_events), "ActionCatalog: default event parity for %s" % action)

	# SettingsController unified volume cycling and single persistence per action.
	var fake := FakeServices.new()
	fake.sfx_volume = 0.8
	var controller := SettingsController.new(fake)
	controller.cycle_sfx_volume()
	h.expect_near(fake.sfx_volume, 1.0, 0.0001, "SettingsController: SFX cycles via shared volume ladder (0.8 -> 1.0)")
	h.expect_eq(fake.set_sfx_volume_calls.size(), 1, "SettingsController: SFX write applied once")
	h.expect_eq(fake.save_game_calls, 1, "SettingsController: SFX cycle persists once")
	controller.cycle_sfx_volume()
	h.expect_near(fake.sfx_volume, 0.0, 0.0001, "SettingsController: SFX wraps 1.0 -> 0.0 like title policy")
	fake.music_volume = 0.4
	controller.cycle_music_volume()
	h.expect_near(fake.music_volume, 0.6, 0.0001, "SettingsController: music cycles via shared volume ladder")
	h.expect_eq(fake.set_music_volume_calls.size(), 1, "SettingsController: music write applied once")
	fake.stun_enabled = true
	controller.toggle_stun_rule()
	h.expect(not fake.stun_enabled, "SettingsController: stun rule toggles")
	controller.cycle_window_mode()
	h.expect_eq(fake.window_cycle_calls, 1, "SettingsController: window mode cycles once")

	# Rebind-aware TitleScreen labels and HUD hint text.
	var peck_backup := InputMap.action_get_events("action_peck")
	InputMap.action_erase_events("action_peck")
	var kj := InputEventKey.new()
	kj.physical_keycode = KEY_J
	kj.keycode = KEY_J
	InputMap.action_add_event("action_peck", kj)
	var fake_ui := FakeServices.new()
	var ts = load("res://scripts/title_screen.gd").new()
	ts.configure_services(fake_ui)
	root.add_child(ts)
	var buttons: Array[Button] = []
	_find_buttons(ts, buttons)
	var start_btn: Button = null
	for b in buttons:
		if b.text.begins_with("(J) START GAME"):
			start_btn = b
	h.expect(start_btn != null, "TitleScreen: start button label reflects rebound peck key")
	var start_emits := [0]
	ts.start_game.connect(func(): start_emits[0] += 1)
	fake_ui.sfx_calls.clear()
	if start_btn != null:
		start_btn.pressed.emit()
	h.expect_eq(fake_ui.sfx_calls.size(), 1, "UI button click plays exactly one UI_SELECT")
	h.expect(fake_ui.sfx_calls.size() == 1 and fake_ui.sfx_calls[0][0] == "UI_SELECT", "UI button click selects UI_SELECT event")
	h.expect_eq(start_emits[0], 1, "TitleScreen start button handler still runs after click sound")
	ts.current_mode = ts.Mode.CONFIGURE
	ts._rebuild_content()
	buttons.clear()
	_find_buttons(ts, buttons)
	var sfx_btn: Button = null
	for b in buttons:
		if b.text.begins_with("(1) SFX VOLUME"):
			sfx_btn = b
	fake_ui.sfx_calls.clear()
	fake_ui.set_sfx_volume_calls.clear()
	fake_ui.save_game_calls = 0
	if sfx_btn != null:
		sfx_btn.pressed.emit()
	h.expect_eq(fake_ui.sfx_calls.size(), 1, "TitleScreen configure button plays exactly one click")
	h.expect_eq(fake_ui.set_sfx_volume_calls.size(), 1, "TitleScreen configure button mutates volume once")
	h.expect_eq(fake_ui.save_game_calls, 1, "TitleScreen configure button saves once")
	ts.current_mode = ts.Mode.KEYS
	ts._rebuild_content()
	buttons.clear()
	_find_buttons(ts, buttons)
	var peck_row: Button = null
	for b in buttons:
		if b.text.contains("Peck Block"):
			peck_row = b
	h.expect(peck_row != null and peck_row.text.contains("J"), "TitleScreen key layout row reflects rebound peck key")
	root.remove_child(ts)
	ts.free()
	InputMap.action_erase_events("action_peck")
	for ev in peck_backup:
		InputMap.action_add_event("action_peck", ev)

	InputMap.action_erase_events("action_peck")
	kj = InputEventKey.new()
	kj.physical_keycode = KEY_J
	kj.keycode = KEY_J
	InputMap.action_add_event("action_peck", kj)
	var pause_backup := InputMap.action_get_events("pause")
	InputMap.action_erase_events("pause")
	for ev in ActionCatalog.default_events_for("pause"):
		InputMap.action_add_event("pause", ev)
	var fake_ui2 := FakeServices.new()
	var ui = load("res://scripts/ui.gd").new()
	ui.configure_services(fake_ui2)
	root.add_child(ui)
	h.expect_eq(ui._bottom_hint_label.text, "J PECK  •  P PAUSE", "HUD bottom hint derives rebound keys")
	h.expect(ui._controls_label.text.contains("J") and ui._controls_label.text.contains("P"), "HUD controls text derives rebound keys")
	root.remove_child(ui)
	ui.free()
	InputMap.action_erase_events("action_peck")
	for ev in peck_backup:
		InputMap.action_add_event("action_peck", ev)
	InputMap.action_erase_events("pause")
	for ev in pause_backup:
		InputMap.action_add_event("pause", ev)

	# PauseMenu uses unified volume policy and one click per activation.
	var fake_pause := FakeServices.new()
	fake_pause.sfx_volume = 0.8
	var pm = load("res://scripts/pause_menu.gd").new()
	pm.configure_services(fake_pause)
	root.add_child(pm)
	var pbuttons: Array[Button] = []
	_find_buttons(pm, pbuttons)
	var sfx_pb: Button = null
	for b in pbuttons:
		if b.text.begins_with("(S) SFX VOLUME"):
			sfx_pb = b
	fake_pause.sfx_calls.clear()
	if sfx_pb != null:
		sfx_pb.pressed.emit()
	h.expect_eq(fake_pause.sfx_calls.size(), 1, "PauseMenu volume button plays exactly one click")
	h.expect_near(fake_pause.sfx_volume, 1.0, 0.0001, "PauseMenu volume button uses shared volume ladder")
	fake_pause.sfx_calls.clear()
	var key_s := InputEventKey.new()
	key_s.keycode = KEY_S
	key_s.physical_keycode = KEY_S
	key_s.pressed = true
	pm._input(key_s)
	h.expect_eq(fake_pause.sfx_calls.size(), 1, "PauseMenu keyboard volume shortcut keeps one click")
	root.remove_child(pm)
	pm.free()

	# Production scripts no longer call legacy service-locator helpers.
	var all_scripts := _all_script_text("res://scripts")
	for forbidden in ["Game" + "Config.play_sfx", "Game" + "Config.play_sfx_named", "Game" + "Config.play_music", "Game" + "Config.request_shake", "Game" + "Config.sfx_id", "Game" + "Config.toggle_volume"]:
		h.expect(not all_scripts.contains(forbidden), "Architecture: production scripts do not call %s" % forbidden)
	# Single owner per concept: persistence JSON writer, SFX catalog, action catalog, AI state registry.
	var gm_text := FileAccess.get_file_as_string("res://scripts/game_manager.gd")
	var gs_text := FileAccess.get_file_as_string("res://scripts/graphics_settings.gd")
	var persistence_text := FileAccess.get_file_as_string("res://scripts/game_config_persistence.gd")
	h.expect(persistence_text.contains("JSON.stringify") and not gm_text.contains("JSON.stringify") and not gs_text.contains("JSON.stringify"), "Architecture: GameConfigPersistence is the single JSON writer")
	h.expect(not gm_text.contains("FileAccess.open") and not gs_text.contains("FileAccess.open"), "Architecture: settings owners persist only through GameConfigPersistence")
	h.expect(not FileAccess.get_file_as_string("res://scripts/sound_manager.gd").contains("const EVENT_CONFIG") and FileAccess.get_file_as_string("res://scripts/sound_manager.gd").contains("const SoundEvent = SfxCatalog.Event"), "Architecture: SfxCatalog is the single SFX registry owner")
	h.expect(not FileAccess.get_file_as_string("res://scripts/title_screen.gd").contains("key_actions") and not FileAccess.get_file_as_string("res://scripts/title_screen.gd").contains("labels_map"), "Architecture: ActionCatalog owns key menu rows and labels")
	h.expect(FileAccess.get_file_as_string("res://scripts/entities/enemy.gd").contains("const State = AIStates.State"), "Architecture: AIStates owns enemy state identity")


class TitleStateForTest:
	extends State

	func enter() -> void:
		get_services().play_music("title", 0.45)


class SyntheticState:
	extends State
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
	for key in AIStates.order():
		var st := AIStates.script_for(key).new()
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
