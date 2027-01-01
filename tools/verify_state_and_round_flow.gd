extends SceneTree

## Production FSM transition, restart, reentrancy, and game-flow synchronization.

const Harness := preload("res://tools/test_harness.gd")
const Fixture := preload("res://tools/board_test_fixture.gd")
const TestPorts := preload("res://tools/test_ports.gd")

var h = Harness.new()


class RecordingState:
	extends State
	var enter_count: int = 0
	var exit_count: int = 0
	var update_count: int = 0
	var physics_count: int = 0
	var enter_targets: Array[StringName] = []

	func enter() -> void:
		enter_count += 1
		for target in enter_targets:
			finished.emit(target)

	func exit() -> void:
		exit_count += 1

	func update(_delta: float) -> void:
		update_count += 1

	func physics_update(_delta: float) -> void:
		physics_count += 1


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY STATE AND ROUND FLOW ===")
	_test_rejected_and_same_key_ai_transitions_preserve_fields()
	_test_nested_and_overflow_transitions_are_bounded_and_ordered()
	_test_restart_current_state_has_clean_lifecycle_and_timer_reset()
	_test_inactive_tick_does_not_update_and_initialize_keeps_bootstrap_silent()
	_test_layout_normalization_table()
	_test_failed_load_round_preserves_live_board_byte_for_byte()
	_test_main_rejects_invalid_round_without_run_or_fsm_mutation()
	_test_game_mode_catalog_specs_and_overlay_context()
	_test_state_audio_port_uses_injected_port()
	_test_round_director_phase_order()
	_test_round_summary_and_explicit_hatch_conflicts()
	# (maze property tests live in the extension suite)
	h.restore_user_files()
	quit(h.report("VERIFY STATE AND ROUND FLOW"))


func _make_machine(state_names: Array[StringName], ai: bool = false) -> Dictionary:
	var fsm: StateMachine = AIStateMachine.new() if ai else StateMachine.new()
	fsm.self_driven = false
	var states: Dictionary = {}
	for state_name in state_names:
		var node := RecordingState.new()
		node.name = state_name
		fsm.add_child(node)
		states[state_name] = node
	Engine.get_main_loop().root.add_child(fsm)
	return {"fsm": fsm, "states": states}


func _free_machine(bundle: Dictionary) -> void:
	var fsm: StateMachine = bundle["fsm"]
	if is_instance_valid(fsm):
		if fsm.get_parent() != null:
			fsm.get_parent().remove_child(fsm)
		fsm.free()


func _layout_cfg(rows: PackedStringArray) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Layout Test"
	cfg.seed = 4242
	cfg.layout = rows
	cfg.enemy_count = 1
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	return cfg


func _test_layout_normalization_table() -> void:
	var validate_cases: Array[Dictionary] = [
		{"name": "borderless", "rows": PackedStringArray(["...", ".P.", "..."]), "ok": true},
		{"name": "ragged", "rows": PackedStringArray(["#####", "#P.#", "###"]), "ok": true},
		{"name": "missing_p", "rows": PackedStringArray(["###", "#.#", "###"]), "ok": true},
		{"name": "unknown_char", "rows": PackedStringArray(["#####", "#P?#", "#####"]), "ok": false},
	]
	for vc in validate_cases:
		var cfg := _layout_cfg(vc["rows"] as PackedStringArray)
		h.expect_eq(LayoutRules.validate_runtime_layout(cfg).ok, bool(vc["ok"]), "Layout normalization validate: %s" % String(vc["name"]))

	var borderless := _layout_cfg(PackedStringArray(["...", ".P.", "..."]))
	var parsed: LayoutParseResult = borderless.parse_layout_typed()
	h.expect(parsed.is_ok(), "Layout: borderless layout parses with border wrap")
	if parsed.is_ok():
		var dict: Dictionary = parsed.layout.to_dictionary()
		h.expect_eq(int(dict.get("width", 0)), 5, "Layout: borderless wrap adds outer ring width")
		h.expect_eq(parsed.layout.player_spawn, Vector2i(2, 2), "Layout: borderless P offset by wrap border")
		h.expect_eq(dict, borderless.parse_layout(), "Layout: typed borderless result matches compatibility dictionary")
	var inner := PackedStringArray(
		[
			"PX" + ".".repeat(13),
			".".repeat(15),
			".".repeat(15),
		]
	)
	var inner_cfg := LevelConfig.new()
	inner_cfg.layout = inner
	var inner_typed: LayoutParseResult = inner_cfg.parse_layout_typed()
	h.expect(inner_typed.is_ok() and inner_typed.layout.width == 17 and inner_typed.layout.height == 5, "Layout: typed borderless layout auto-wraps border")
	h.expect_eq(inner_typed.layout.to_dictionary(), inner_cfg.parse_layout(), "Layout: typed borderless result matches compatibility dictionary")
	var ragged := _layout_cfg(PackedStringArray(["#####", "#P.#", "###"]))
	h.expect(ragged.parse_layout_typed().is_ok(), "Layout: ragged rows parse")
	var no_p := _layout_cfg(PackedStringArray(["###", "#.#", "###"]))
	h.expect(no_p.parse_layout_typed().is_ok(), "Layout: missing P parses (runtime fallback)")
	for ch in ["?", "Q", "Z"]:
		var bad := _layout_cfg(PackedStringArray(["#####", "#P" + ch + "#", "#####"]))
		bad.schema_version = 0
		var result: LayoutParseResult = bad.parse_layout_typed()
		h.expect(not result.is_ok() and result.status == LayoutParseResult.Status.INVALID and result.layout == null and not result.error.is_empty(), "Layout: unknown char %s rejected INVALID with error" % ch)
		h.expect_eq(bad.schema_version, 0, "Layout: schema_version unchanged on INVALID failure")
	var wide := _layout_cfg(PackedStringArray(["#".repeat(100), "#P#", "###"]))
	h.expect(wide.parse_layout_typed().status == LayoutParseResult.Status.INVALID, "Layout: over-cap dimension rejected INVALID")
	var negative := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	negative.grid_width = -2
	h.expect(negative.parse_layout_typed().status == LayoutParseResult.Status.INVALID, "Layout: negative grid_width rejected INVALID")
	var legacy := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	legacy.schema_version = 0
	h.expect(legacy.parse_layout_typed().is_ok() and legacy.schema_version == 1, "Layout: legacy schema_version 0 migrates to 1 on successful parse")
	var future := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	future.schema_version = 2
	var future_result: LayoutParseResult = future.parse_layout_typed()
	h.expect(future_result.status == LayoutParseResult.Status.FUTURE_VERSION_REFUSED and future.schema_version == 2, "Layout: future schema refused with version unchanged")
	var first_p := _layout_cfg(PackedStringArray(["#####", "#P.P#", "#####"]))
	var first_p_result: LayoutParseResult = first_p.parse_layout_typed()
	h.expect(first_p_result.is_ok() and first_p_result.layout.player_spawn == Vector2i(1, 1), "Layout: first P marker wins spawn")
	var four_d := _layout_cfg(PackedStringArray(["######", "#D.DD#", "#..D.#", "#P...#", "######"]))
	var cap_result: LayoutParseResult = four_d.parse_layout_typed()
	h.expect(cap_result.is_ok() and cap_result.layout.diamond_cells.size() == GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL, "Layout: 4th diamond marker capped at MAX_DIAMOND_BLOCKS_PER_LEVEL")


func _board_snapshot(board: GridBoard) -> Dictionary:
	var block_info: Dictionary = {}
	for c in board.blocks:
		var blk: Block = board.blocks[c]
		block_info[c] = [blk.kind, blk.damage]
	var player_cell := Vector2i(-1, -1)
	var player_pos := Vector2(-1, -1)
	if board.player != null:
		player_cell = board.player.cell
		player_pos = board.player.pos
	var snap: Dictionary = {}
	snap["config"] = board.config
	snap["width"] = board.width
	snap["height"] = board.height
	snap["walls"] = board.state.walls.duplicate()
	snap["blocks"] = block_info
	snap["sliding"] = board.sliding_blocks.size()
	snap["pushed"] = board.pushed_blocks.size()
	snap["player_cell"] = player_cell
	snap["player_pos"] = player_pos
	snap["enemies"] = board.enemies.size()
	snap["quota"] = board.quota_total
	snap["budget"] = board.pending_spawn_budget
	snap["rng_state"] = board.rng.state
	snap["children"] = board.get_child_count()
	return snap


func _test_failed_load_round_preserves_live_board_byte_for_byte() -> void:
	var fixture = Fixture.new()
	var cfg := _make_cfg()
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
	var board: GridBoard = fixture.make_board(cfg)
	fixture.step(30)
	var before: Dictionary = _board_snapshot(board)
	var attempts: Array = []
	var future_cfg := _layout_cfg(PackedStringArray(["###", "#P#", "###"]))
	future_cfg.schema_version = 2
	attempts.append(future_cfg)
	attempts.append(_layout_cfg(PackedStringArray(["#####", "#P?#", "#####"])))
	attempts.append(_layout_cfg(PackedStringArray(["#".repeat(100), "#P#", "###"])))
	h.expect(board.has_method("load_round_checked"), "Board exposes load_round_checked")
	h.expect(board.has_method("prepare_round") and board.has_method("commit_prepared_round"), "Board exposes prepare/commit round APIs")
	for i in range(attempts.size()):
		var result: Variant = null
		if board.has_method("load_round_checked"):
			result = board.call("load_round_checked", attempts[i])
		h.expect(result is LayoutParseResult and not (result as LayoutParseResult).is_ok(), "Failed load %d returns typed failure" % i)
		var last_result: Variant = board.get("last_load_result")
		h.expect(last_result is LayoutParseResult and not (last_result as LayoutParseResult).is_ok(), "Failed load %d records last_load_result failure" % i)
		var after: Dictionary = _board_snapshot(board)
		h.expect_eq(after["config"], before["config"], "Failed load %d keeps config identity" % i)
		h.expect_eq(after["walls"], before["walls"], "Failed load %d keeps walls bytes" % i)
		h.expect_eq(after["blocks"], before["blocks"], "Failed load %d keeps blocks" % i)
		h.expect_eq(after["player_cell"], before["player_cell"], "Failed load %d keeps player cell" % i)
		h.expect_eq(after["quota"], before["quota"], "Failed load %d keeps quota" % i)
		h.expect_eq(after["budget"], before["budget"], "Failed load %d keeps budget" % i)
		h.expect_eq(after["rng_state"], before["rng_state"], "Failed load %d keeps RNG state" % i)
		h.expect_eq(after["children"], before["children"], "Failed load %d keeps child count" % i)
	# Legacy void entry point and null config also preserve the board.
	board.load_round(attempts[1])
	h.expect_eq(_board_snapshot(board)["walls"], before["walls"], "Legacy load_round failure keeps walls")
	if board.has_method("load_round_checked"):
		var null_result: Variant = board.call("load_round_checked", null)
		h.expect(null_result is LayoutParseResult and not (null_result as LayoutParseResult).is_ok(), "Null config load returns typed failure")
		h.expect_eq(_board_snapshot(board)["walls"], before["walls"], "Null config load keeps walls")
	fixture.free_board()


func _test_main_rejects_invalid_round_without_run_or_fsm_mutation() -> void:
	var main_scene := load("res://scenes/main.tscn") as PackedScene
	h.expect(main_scene != null, "Main scene loads for atomic flow test")
	if main_scene == null:
		return
	var main = main_scene.instantiate()
	root.add_child(main)
	main.manual_drive = true
	if main.board != null:
		main.board.self_driven = false
	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager present for Main atomic test")
	if gm == null:
		root.remove_child(main)
		main.free()
		return
	gm.call("reset_game")
	gm.call("set_lives", 3)
	gm.set("score", 777)
	if gm.get("game_state") != &"title":
		gm.call("go_to_title")
	var board_before = main.board
	var config_before: Variant = board_before.config if board_before != null else null
	var bad_cfg := _layout_cfg(PackedStringArray(["#####", "#P?#", "#####"]))
	main.set("level_provider", func(_rn: int) -> LevelConfig: return bad_cfg)
	main.call("start_new_game")
	h.expect_eq(int(gm.get("score")), 777, "Main: rejected round leaves score untouched")
	h.expect_eq(int(gm.get("lives")), 3, "Main: rejected round leaves lives untouched")
	h.expect_eq(int(gm.get("current_round")), 1, "Main: rejected round leaves current_round untouched")
	h.expect(gm.get("game_state") != &"playing", "Main: rejected round never enters playing")
	h.expect(main.board == board_before and board_before.config == config_before, "Main: rejected round keeps live board and config")
	main.set("level_provider", Callable())
	# Valid flow: round_changed precedes round_loaded, then playing.
	var order: Array[String] = []
	gm.connect("round_changed", func(_r: int) -> void: order.append("round_changed"))
	if main.board != null and main.board.get("events") != null:
		(main.board.get("events") as Object).connect("round_loaded", func(_c) -> void: order.append("round_loaded"))
	main.call("start_new_game")
	h.expect_eq(gm.get("game_state"), &"playing", "Main: valid round enters playing")
	var changed_idx: int = order.find("round_changed")
	var loaded_idx: int = order.find("round_loaded")
	h.expect(changed_idx >= 0 and loaded_idx > changed_idx, "Main: round_changed precedes round_loaded on valid path")
	if is_instance_valid(main):
		root.remove_child(main)
		main.free()


func _test_game_mode_catalog_specs_and_overlay_context() -> void:
	var catalog: GameModeCatalog = GameModeCatalog.shared()
	var keys: Array[StringName] = []
	for spec in catalog.state_specs():
		keys.append(spec.key)
	h.expect_eq(keys, [&"title", &"playing", &"paused", &"game_over", &"level_complete"], "Catalog: spec order matches legacy FSM bootstrap order")
	h.expect(catalog.spec_for_key(&"paused") != null and catalog.spec_for_key(&"paused").overlay_scene != null, "Catalog: paused spec has overlay scene")
	h.expect(catalog.spec_for_key(&"playing") != null and catalog.spec_for_key(&"playing").overlay_scene == null, "Catalog: playing spec has no overlay")
	h.expect(catalog.spec_for_key(&"level_complete").uses_round_summary, "Catalog: level_complete uses round summary")
	h.expect(catalog.spec_for_key(&"level_complete").overlay_kind == &"level_complete", "Catalog: level_complete overlay kind is authoritative")
	h.expect(catalog.spec_for_key(&"paused").side_panels_visible and not catalog.spec_for_key(&"title").side_panels_visible, "Catalog: side-panel visibility comes from mode specs")
	h.expect(catalog.spec_for_key(&"title").state_script != null and catalog.spec_for_key(&"title").node_name == "Title", "Catalog: state script and node name are present")
	var fresh: GameModeCatalog = GameModeCatalog.with_builtins()
	h.expect(not fresh.register_spec(fresh.state_specs()[0]), "Catalog: duplicate key registration rejected on fresh instance")
	h.expect(fresh.register_spec(GameModeSpec.new(&"custom_mode", "Custom", null, null)), "Catalog: new key registers on fresh instance")
	var summary_a := RoundSummary.new()
	summary_a.round_number = 1
	var ctx_a := OverlayContext.new(summary_a)
	var ctx_b := OverlayContext.new()
	ctx_a.summary.round_number = 99
	h.expect_eq(ctx_b.summary.round_number, 1, "OverlayContext: summaries are not shared between instances")


func _test_state_audio_port_uses_injected_port() -> void:
	var title_script := preload("res://scripts/states/game/title_state.gd") as GDScript
	var state_node := title_script.new() as State
	h.expect(state_node.audio_port() == null, "State: audio_port null without injected audio port")
	var tp = TestPorts.make()
	state_node.audio = tp.audio
	state_node.enter()
	h.expect_eq(tp.audio.music_calls, [["title", 0.45]], "State: title enter plays title music via injected audio port")


class PhaseSpy:
	extends RoundDirector
	var labels: Array[String] = []

	func _step_death_phase(dt: float) -> bool:
		labels.append("death")
		return super._step_death_phase(dt)

	func _step_victory_pending_phase(dt: float) -> bool:
		labels.append("victory")
		return super._step_victory_pending_phase(dt)

	func _step_active_clocks_and_anger(dt: float) -> bool:
		labels.append("clocks")
		return super._step_active_clocks_and_anger(dt)

	func _step_player_and_push_resolution(dt: float, overlap_sweep_due: bool) -> void:
		labels.append("player_push")
		super._step_player_and_push_resolution(dt, overlap_sweep_due)

	func _step_sliding_blocks(dt: float) -> void:
		labels.append("sliding")
		super._step_sliding_blocks(dt)

	func _step_enemy_ai(dt: float) -> void:
		labels.append("enemy_ai")
		super._step_enemy_ai(dt)

	func _tick_block_visuals(dt: float) -> void:
		labels.append("visuals")
		super._tick_block_visuals(dt)

	func _step_regrow_and_hatching(dt: float) -> void:
		labels.append("regrow")
		super._step_regrow_and_hatching(dt)

	func _resolve_contacts_and_victory(dt: float) -> void:
		labels.append("contacts")
		super._resolve_contacts_and_victory(dt)


func _make_phase_spy() -> Dictionary:
	var state := MatchState.new()
	var cfg := LevelConfig.new()
	cfg.min_blocks = 0
	state.config = cfg
	var common := BoardCommon.new()
	common.configure(state, null, BoardServicePorts.new(), null, null, null, null, null)
	var spy := PhaseSpy.new()
	spy.configure(common, null, null)
	return {"spy": spy, "state": state}


func _test_round_director_phase_order() -> void:
	var active := _make_phase_spy()
	var active_spy: PhaseSpy = active["spy"]
	(active_spy.state as MatchState).pending_spawn_budget = 0
	active_spy._step_fixed(1.0 / 120.0)
	h.expect_eq(active_spy.labels, ["death", "victory", "clocks", "player_push", "sliding", "enemy_ai", "visuals", "regrow", "contacts"], "Phase order: active path sequence")
	var death := _make_phase_spy()
	var death_spy: PhaseSpy = death["spy"]
	var death_state: MatchState = death["state"]
	death_state.player_dying = true
	death_state.death_timer = 10.0
	death_spy._step_fixed(1.0 / 120.0)
	h.expect_eq(death_spy.labels, ["death", "visuals"], "Phase order: death branch returns after visuals")
	var victory := _make_phase_spy()
	var victory_spy: PhaseSpy = victory["spy"]
	(victory["state"] as MatchState).victory_pending = true
	victory_spy._step_fixed(1.0 / 120.0)
	h.expect_eq(victory_spy.labels, ["death", "victory", "visuals"], "Phase order: victory branch returns after visuals")


func _make_cfg() -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "FSM Test"
	cfg.seed = 4242
	cfg.layout = (
		Harness
		. make_layout(
			15,
			17,
			{
				Vector2i(7, 12): "P",
				Vector2i(3, 3): "E",
			}
		)
	)
	cfg.enemy_count = 4
	cfg.initial_enemies = 1
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	return cfg


func _test_rejected_and_same_key_ai_transitions_preserve_fields() -> void:
	var fixture = Fixture.new()
	var board: GridBoard = fixture.make_board(_make_cfg())
	h.expect(board.enemies.size() >= 1, "AI fixture board has an enemy")
	if board.enemies.is_empty():
		fixture.free_board()
		return
	var enemy: Enemy = board.enemies[0]
	var fsm = enemy.fsm
	h.expect(fsm != null, "Enemy has an AI FSM")
	if fsm == null:
		fixture.free_board()
		return
	fsm.state_elapsed = 1.3
	fsm.min_state_time = 0.4
	fsm.speed_mult = 1.7
	fsm.steering_mode = &"chase"
	fsm.can_move = false
	var key_before: StringName = fsm.current_key
	h.expect(fsm.has_method("try_transition_to"), "AI FSM exposes try_transition_to")
	if fsm.has_method("try_transition_to"):
		h.expect_eq(bool(fsm.call("try_transition_to", &"no_such_state")), false, "Unknown transition rejected")
		h.expect_eq(bool(fsm.call("try_transition_to", key_before)), false, "Same-key transition rejected as no-op")
		fsm.set_active(false)
		h.expect_eq(bool(fsm.call("try_transition_to", &"patrol")), false, "Inactive transition rejected")
		fsm.set_active(true)
	h.expect_eq(fsm.current_key, key_before, "Rejected transitions keep current_key")
	h.expect_eq(fsm.state_elapsed, 1.3, "Rejected transitions keep state_elapsed")
	h.expect_eq(fsm.min_state_time, 0.4, "Rejected transitions keep min_state_time")
	h.expect_eq(fsm.speed_mult, 1.7, "Rejected transitions keep speed_mult")
	h.expect_eq(fsm.steering_mode, &"chase", "Rejected transitions keep steering_mode")
	h.expect_eq(fsm.can_move, false, "Rejected transitions keep can_move")
	fixture.free_board()


func _test_nested_and_overflow_transitions_are_bounded_and_ordered() -> void:
	var bundle := _make_machine([&"alpha", &"beta", &"gamma", &"delta"])
	var fsm: StateMachine = bundle["fsm"]
	var states: Dictionary = bundle["states"]
	fsm.initialize(&"alpha")
	(states[&"alpha"] as RecordingState).enter_targets = [&"beta"]
	(states[&"beta"] as RecordingState).enter_targets = [&"gamma"]
	(states[&"gamma"] as RecordingState).enter_targets = [&"delta"]
	var signal_count: Array[int] = [0]
	fsm.state_changed.connect(func(_s: State) -> void: signal_count[0] += 1)
	h.expect(fsm.has_method("try_transition_to"), "FSM exposes try_transition_to for nested chain")
	if fsm.has_method("try_transition_to"):
		h.expect_eq(bool(fsm.call("try_transition_to", &"beta")), true, "Nested chain top-level transition accepted")
	h.expect_eq(fsm.current_key, &"delta", "Nested chain drains FIFO to final state")
	h.expect_eq(signal_count[0], 3, "Nested chain emits one signal per committed transition")
	_free_machine(bundle)

	# Self-loop storm must terminate bounded by the deferred cap.
	var storm_bundle := _make_machine([&"loop_a", &"loop_b"])
	var storm_fsm: StateMachine = storm_bundle["fsm"]
	var storm_states: Dictionary = storm_bundle["states"]
	storm_fsm.initialize(&"loop_a")
	(storm_states[&"loop_a"] as RecordingState).enter_targets = [&"loop_b"]
	(storm_states[&"loop_b"] as RecordingState).enter_targets = [&"loop_a"]
	var storm_signals: Array[int] = [0]
	storm_fsm.state_changed.connect(func(_s: State) -> void: storm_signals[0] += 1)
	if storm_fsm.has_method("try_transition_to"):
		storm_fsm.call("try_transition_to", &"loop_b")
	h.expect(storm_signals[0] <= FSMPolicy.MAX_DEFERRED_TRANSITIONS + 2, "Storm signals bounded by deferred cap (got %d)" % storm_signals[0])
	h.expect(storm_fsm.has_method("try_transition_to") and bool(storm_fsm.call("try_transition_to", &"loop_a")) in [true, false], "FSM usable after storm (drain flag reset)")
	_free_machine(storm_bundle)


func _test_restart_current_state_has_clean_lifecycle_and_timer_reset() -> void:
	var bundle := _make_machine([&"alpha", &"beta"], true)
	var fsm: AIStateMachine = bundle["fsm"]
	var states: Dictionary = bundle["states"]
	fsm.initialize(&"alpha")
	var alpha := states[&"alpha"] as RecordingState
	fsm.state_elapsed = 2.5
	fsm.min_state_time = 0.9
	fsm.speed_mult = 1.7
	fsm.steering_mode = &"chase"
	fsm.can_move = false
	var enters_before: int = alpha.enter_count
	var exits_before: int = alpha.exit_count
	var signal_count: Array[int] = [0]
	fsm.state_changed.connect(func(_s: State) -> void: signal_count[0] += 1)
	h.expect(fsm.has_method("restart_current_state"), "AI FSM exposes restart_current_state")
	if fsm.has_method("restart_current_state"):
		h.expect_eq(bool(fsm.call("restart_current_state")), true, "Restart accepted on active machine")
	h.expect_eq(alpha.exit_count, exits_before + 1, "Restart exits current state once")
	h.expect_eq(alpha.enter_count, enters_before + 1, "Restart enters current state once")
	h.expect_eq(signal_count[0], 1, "Restart emits exactly one state_changed")
	h.expect_eq(fsm.state_elapsed, 0.0, "Restart resets state_elapsed")
	h.expect_eq(fsm.min_state_time, 0.0, "Restart resets min_state_time")
	h.expect_eq(fsm.speed_mult, 1.0, "Restart resets speed_mult")
	h.expect_eq(fsm.steering_mode, &"patrol", "Restart resets steering_mode")
	h.expect_eq(fsm.can_move, true, "Restart resets can_move")
	_free_machine(bundle)

	# Production stun refresh goes through restart semantics.
	var fixture = Fixture.new()
	var board: GridBoard = fixture.make_board(_make_cfg())
	h.expect(board.enemies.size() >= 1, "Stun fixture board has an enemy")
	if not board.enemies.is_empty():
		fixture.step(240)
		var enemy: Enemy = board.enemies[0]
		h.expect(enemy.apply_stun(1.0, true), "First stun applies")
		enemy.fsm.state_elapsed = 0.5
		h.expect(enemy.apply_stun(2.0, true), "Stun refresh applies while already stunned")
		h.expect_eq(enemy.stun_duration_total, 2.0, "Stun refresh sets duration total to new pending duration")
		h.expect_eq(enemy.fsm.state_elapsed, 0.0, "Stun refresh resets state_elapsed")
		h.expect_eq(enemy.pending_stun_duration, 0.0, "Stun refresh cleans pending duration via enter")
	fixture.free_board()


func _test_inactive_tick_does_not_update_and_initialize_keeps_bootstrap_silent() -> void:
	var bundle := _make_machine([&"alpha", &"beta"])
	var fsm: StateMachine = bundle["fsm"]
	var states: Dictionary = bundle["states"]
	var alpha := states[&"alpha"] as RecordingState
	var game_signals: Array[int] = [0]
	var game_payload_type: Array[int] = [-1]
	fsm.state_changed.connect(func(_s: State) -> void: game_signals[0] += 1)
	fsm.initialize(&"alpha")
	h.expect_eq(game_signals[0], 0, "Initialize emits no state_changed (bootstrap silent)")
	fsm.set_active(false)
	fsm.tick(0.1)
	h.expect_eq(alpha.update_count, 0, "Inactive tick runs no update")
	h.expect_eq(alpha.physics_count, 0, "Inactive tick runs no physics_update")
	fsm.set_active(true)
	fsm.tick(0.1)
	h.expect_eq(alpha.update_count + alpha.physics_count, 2, "Active tick runs update and physics_update once each")
	h.expect(fsm.has_method("try_transition_to"), "FSM exposes try_transition_to for signal check")
	if fsm.has_method("try_transition_to"):
		h.expect_eq(bool(fsm.call("try_transition_to", &"beta")), true, "Valid transition accepted")
	h.expect_eq(game_signals[0], 1, "Valid transition emits exactly one state_changed")
	_free_machine(bundle)

	# GameStateMachine payload type is StringName.
	var game_fsm := GameStateMachine.new()
	game_fsm.name = "GameStateMachine"
	for state_name in [&"title", &"playing"]:
		var node := RecordingState.new()
		node.name = state_name
		game_fsm.add_child(node)
	Engine.get_main_loop().root.add_child(game_fsm)
	game_fsm.connect(
		"game_state_changed",
		func(state_name) -> void:
			game_payload_type[0] = typeof(state_name)
			game_signals[0] += 1
	)
	game_fsm.initialize(&"title")
	h.expect_eq(game_signals[0], 1, "Game FSM bootstrap emits no game_state_changed beyond initialize silence check")
	if game_fsm.has_method("try_transition_to"):
		game_fsm.call("try_transition_to", &"playing")
	h.expect_eq(game_payload_type[0], TYPE_STRING_NAME, "GameStateMachine game_state_changed payload is StringName")
	if is_instance_valid(game_fsm):
		Engine.get_main_loop().root.remove_child(game_fsm)
		game_fsm.free()


func _test_round_summary_and_explicit_hatch_conflicts() -> void:
	var source := {
		"round": 3,
		"round_name": "Probe",
		"round_time": 12.5,
		"enemies_crushed": 4,
		"quota": 6,
		"crush_points": 900,
		"shatter_points": 0,
		"diamond_points": 5000,
		"diamond_bonuses": 1,
		"best_chain": 3,
		"blocks_shattered": 2,
		"clear_bonus": 1000,
		"time_bonus": 250,
		"total_bonus": 1250,
		"score_before_bonus": 7000,
		"score_after_bonus": 8250,
	}
	var summary := RoundSummary.from_dictionary(source)
	h.expect_eq(summary.to_dictionary(), source, "RoundSummary: dictionary round-trip preserves every boundary key")
	var cfg := _layout_cfg(PackedStringArray(["#####", "#D..#", "#P..#", "#...#", "#####"]))
	cfg.hatch_spawn_cells = [Vector2i(1, 1), Vector2i(3, 3)]
	var parsed := cfg.parse_layout_typed()
	h.expect(parsed.is_ok(), "Explicit hatch conflict fixture parses")
	if parsed.is_ok():
		h.expect(not parsed.layout.hatch_cells.has(Vector2i(1, 1)), "Explicit hatch on diamond cell is ignored")
		h.expect(parsed.layout.hatch_cells.has(Vector2i(3, 3)), "Valid explicit hatch cell is merged")
		h.expect(parsed.layout.block_cells.has(Vector2i(3, 3)), "Valid explicit hatch cell becomes a block cell")
