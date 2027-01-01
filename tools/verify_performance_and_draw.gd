extends SceneTree

## Performance-counter and quota-property baselines on active boards.

const Harness := preload("res://tools/test_harness.gd")
const Fixture := preload("res://tools/board_test_fixture.gd")
const Oracle := preload("res://tools/simulation_oracle.gd")
const FlatBfs := preload("res://tools/candidates/flat_bfs_candidate.gd")

var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY PERFORMANCE AND DRAW ===")
	_test_profile_counters_are_zero_when_idle_or_active_visual_only()
	_test_fixture_budgeted_spawns_preserve_quota()
	_test_flat_bfs_candidate_matches_reference_including_hatch_and_blocked_start()
	_test_distance_field_dictionary_preserves_key_order_and_snapshots()
	_test_production_distance_at_matches_oracle_and_multi_slide_precondition()
	_test_ring_scan_order_preserving_optimization()
	_test_spawn_target_and_cached_reachable_cells()
	h.restore_user_files()
	quit(h.report("VERIFY PERFORMANCE AND DRAW"))


func _make_cfg() -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Performance Test"
	cfg.seed = 777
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
			}
		)
	)
	cfg.enemy_count = 6
	cfg.initial_enemies = 1
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	return cfg


func _test_profile_counters_are_zero_when_idle_or_active_visual_only() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var state: MatchState = board.state
	h.expect(not state.victory_pending, "Idle board is not victory-pending")
	h.expect(state.enemies.size() >= 1, "Idle board has an active enemy")
	state.profile_enabled = false
	fx.step(120)
	h.expect_eq(state.resolution_scan_count, 0, "Idle tick performs no resolution scans")
	h.expect_eq(state.full_enemy_scan_count, 0, "Idle tick performs no full enemy scans")
	h.expect_eq(state.full_block_scan_count, 0, "Idle tick performs no full block scans")
	fx.free_board()


func _test_flat_bfs_candidate_matches_reference_including_hatch_and_blocked_start() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var state: MatchState = board.state
	for start in [Vector2i(7, 12), Vector2i(0, 0), Vector2i(5, 8), Vector2i(3, 3)]:
		for pass_hatch in [false, true]:
			var field: DistanceField = FlatBfs.compute(state, start, pass_hatch, 7)
			var reference: Dictionary = Oracle.reference_bfs_distances(state, start, pass_hatch)
			h.expect_eq(field.to_dictionary(), reference, "Flat BFS matches oracle start=%s hatch=%s" % [str(start), str(pass_hatch)])
			h.expect_eq(Array(field.to_dictionary().keys()), Array(reference.keys()), "Flat BFS key order matches oracle start=%s hatch=%s" % [str(start), str(pass_hatch)])
	fx.free_board()


func _test_distance_field_dictionary_preserves_key_order_and_snapshots() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var state: MatchState = board.state
	var field_a: DistanceField = FlatBfs.compute(state, Vector2i(7, 12), false, 1)
	var dict_a: Dictionary = field_a.to_dictionary()
	var dist_snapshot: PackedInt32Array = field_a.dist.duplicate()
	var field_b: DistanceField = FlatBfs.compute(state, Vector2i(3, 3), false, 2)
	var _unused: DistanceField = field_b
	h.expect_eq(field_a.dist, dist_snapshot, "Earlier DistanceField dist unchanged by later compute")
	h.expect_eq(dict_a, field_a.to_dictionary(), "Materialized dictionary stable across later computes")
	h.expect(field_a.to_dictionary() == dict_a, "DistanceField dictionary contents preserved")
	fx.free_board()


func _test_production_distance_at_matches_oracle_and_multi_slide_precondition() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var nav: GridNavigation = board.navigation
	var ref: Vector2i = board.player.get_reference_cell()
	for pass_hatch in [false, true]:
		var reference: Dictionary = Oracle.reference_bfs_distances(board.state, ref, pass_hatch)
		var all_match: bool = true
		for y in range(board.height):
			for x in range(board.width):
				var cell := Vector2i(x, y)
				if nav.distance_at(cell, pass_hatch) != int(reference.get(cell, -1)):
					all_match = false
		h.expect(all_match, "Production distance_at matches oracle hatch=%s" % str(pass_hatch))
	fx.free_board()
	# Multi-slide precondition: four simultaneous slides on separate rows.
	var fx2 = Fixture.new()
	var cfg2 := _make_cfg()
	cfg2.layout = PackedStringArray()
	for y2 in range(17):
		cfg2.layout.append("###############" if y2 == 0 or y2 == 16 else "#.............#")
	cfg2.layout[12] = "#......P......#"
	var board2: GridBoard = fx2.make_board(cfg2)
	for row_y in [2, 4, 6, 8]:
		fx2.spawn_block(Vector2i(2, row_y), Block.Kind.BLOCK, false)
		board2.peck_block_at(Vector2i(2, row_y), Vector2i.RIGHT)
	var peak: int = 0
	for i in range(5):
		board2.step_ticks(1)
		peak = maxi(peak, board2.state.sliding_blocks.size())
	h.expect(peak >= 3, "Multi-slide scenario reaches >=3 simultaneous slides (peak %d)" % peak)
	fx2.free_board()


func _test_fixture_budgeted_spawns_preserve_quota() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var cells: Array[Vector2i] = [Vector2i(2, 2), Vector2i(4, 2), Vector2i(6, 2), Vector2i(8, 2), Vector2i(10, 2)]
	var spawned: Array[Enemy] = []
	for i in range(100):
		var cell: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
		var before: int = board.pending_spawn_budget
		var e: Enemy = fx.spawn_enemy_with_budget(cell)
		if before <= 0:
			h.expect(e == null, "Budget-exhausted spawn returns null (iter %d)" % i)
			break
		h.expect(e != null, "Budgeted spawn succeeds (iter %d)" % i)
		h.expect(board.pending_spawn_budget >= 0, "pending_spawn_budget stays non-negative (iter %d)" % i)
		h.expect(board.enemies_remaining() <= board.quota_total, "enemies_remaining within quota (iter %d)" % i)
		if e != null:
			spawned.append(e)
	h.expect(board.pending_spawn_budget >= 0, "Budget non-negative after property loop")
	h.expect(board.enemies_remaining() >= 0 and board.enemies_remaining() <= board.quota_total, "Quota invariant holds after property loop")
	while not spawned.is_empty():
		var victim: Enemy = spawned.pop_back()
		if is_instance_valid(victim) and not victim.dead:
			board.combat_system._eliminate_enemy(victim, 1, null)
		h.expect(board.enemies_remaining() <= board.quota_total, "Quota invariant holds during eliminations")
	fx.free_board()


func _reference_ring_scan(origin: Vector2i, max_r: int, fallback: Vector2i, predicate: Callable) -> Vector2i:
	for r in range(0, max_r):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if predicate.call(c):
					return c
	return fallback


func _test_ring_scan_order_preserving_optimization() -> void:
	var origins: Array[Vector2i] = [Vector2i(0, 0), Vector2i(7, 12), Vector2i(-3, 5)]
	var radii: Array[int] = [0, 1, 2, 4, 7]
	for origin in origins:
		for max_r in radii:
			for target in [origin, origin + Vector2i(1, -1), origin + Vector2i(-2, 2), origin + Vector2i(3, 3)]:
				var pred := func(c: Vector2i) -> bool: return c == target
				var fast := Utils.ring_scan(origin, max_r, Vector2i(-99, -99), pred)
				var ref := _reference_ring_scan(origin, max_r, Vector2i(-99, -99), pred)
				h.expect_eq(fast, ref, "ring_scan order parity origin=%s r=%d target=%s" % [str(origin), max_r, str(target)])
	var visit_fast := [0]
	var visit_ref := [0]
	var origin2 := Vector2i(4, 4)
	var pred_count := func(c: Vector2i) -> bool: return c == Vector2i(12, 12)
	var f1 := Utils.ring_scan(
		origin2,
		10,
		Vector2i(-1, -1),
		func(c: Vector2i) -> bool:
			visit_fast[0] += 1
			return pred_count.call(c)
	)
	var r1 := _reference_ring_scan(
		origin2,
		10,
		Vector2i(-1, -1),
		func(c: Vector2i) -> bool:
			visit_ref[0] += 1
			return pred_count.call(c)
	)
	h.expect_eq(f1, r1, "ring_scan optimized and reference agree on far match")
	h.expect(visit_fast[0] < visit_ref[0], "ring_scan skips already-visited interior cells")


func _test_spawn_target_and_cached_reachable_cells() -> void:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_make_cfg())
	var nav: GridNavigation = board.navigation
	var first := nav.reachable_floor_cells()
	var second := nav.reachable_floor_cells()
	h.expect_eq(first, second, "Reachable floor cache returns identical sorted cells")
	h.expect(not first.is_empty(), "Reachable floor cache is populated")
	var sorted_ok := true
	for i in range(1, first.size()):
		if first[i - 1].y > first[i].y or (first[i - 1].y == first[i].y and first[i - 1].x >= first[i].x):
			sorted_ok = false
	h.expect(sorted_ok, "Reachable floor cache stays row-major sorted")
	var recomputes := nav.recompute_count
	nav.reachable_floor_cells()
	h.expect_eq(nav.recompute_count, recomputes, "Repeated reachable floor query does not recompute BFS")
	var target: SpawnTarget = board.spawning.pick_spawn_cell()
	h.expect(target is SpawnTarget, "pick_spawn_cell returns typed SpawnTarget")
	h.expect(board.is_in_bounds(target.cell), "SpawnTarget carries an in-bounds cell")
	fx.free_board()
