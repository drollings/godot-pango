extends SceneTree

## Canonical benchmark workloads: each scenario prints one JSON line with
## per-tick timing distribution and honest preconditions. Timing uses an
## outer clock with profile_enabled=false (no double sampling).

const Fixture := preload("res://tools/board_test_fixture.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scenarios: Array = [
		_scenario_noop_idle(),
		_scenario_round1_idle(),
		_scenario_multi_slide(),
	]
	for entry in scenarios:
		print("BENCH " + JSON.stringify(entry))
	quit(0)


func _measure(board: GridBoard, ticks: int) -> Dictionary:
	var state: MatchState = board.state
	state.profile_enabled = false
	var samples: Array[int] = []
	for i in range(ticks):
		if board.player != null:
			board.player.invuln_timer = 100000.0
		var t0: int = Time.get_ticks_usec()
		board.step_ticks(1)
		samples.append(Time.get_ticks_usec() - t0)
	samples.sort()
	var total: int = 0
	for v in samples:
		total += v
	var n: int = maxi(1, samples.size())
	return {
		"ticks": ticks,
		"mean_us": float(total) / float(n),
		"p50_us": float(samples[int(0.50 * float(n - 1))]),
		"p95_us": float(samples[int(0.95 * float(n - 1))]),
		"p99_us": float(samples[int(0.99 * float(n - 1))]),
		"max_us": float(samples[n - 1]),
		"bfs_recomputes": board.navigation.recompute_count,
		"victory_pending": state.victory_pending,
		"profile_enabled": state.profile_enabled,
		"timing_sample_count": state.timing_sample_count,
	}


func _open_cfg(seed_val: int) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Benchmark"
	cfg.seed = seed_val
	cfg.layout = harness_open_layout()
	cfg.enemy_count = 6
	cfg.initial_enemies = 1
	cfg.max_active_enemies = 4
	cfg.min_blocks = 0
	return cfg


func harness_open_layout() -> PackedStringArray:
	var rows := PackedStringArray()
	for y in range(17):
		if y == 0 or y == 16:
			rows.append("###############")
		else:
			rows.append("#.............#")
	return rows


func _scenario_noop_idle() -> Dictionary:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_open_cfg(4242))
	board.state.pending_spawn_budget = 0
	board.step_ticks(300)
	var recomputes_before: int = board.navigation.recompute_count
	var result: Dictionary = _measure(board, 300)
	result["scenario"] = "noop_idle_static_active"
	result["bfs_recomputes_delta"] = board.navigation.recompute_count - recomputes_before
	result["preconditions_ok"] = (not board.state.victory_pending and board.state.timing_sample_count == 0 and result["bfs_recomputes_delta"] == 0)
	fx.free_board()
	return result


func _scenario_round1_idle() -> Dictionary:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(LevelCatalog.get_round_config(1))
	board.step_ticks(600)
	var result: Dictionary = _measure(board, 1200)
	result["scenario"] = "round1_idle_active"
	result["preconditions_ok"] = not board.state.victory_pending
	fx.free_board()
	return result


func _scenario_multi_slide() -> Dictionary:
	var fx = Fixture.new()
	var board: GridBoard = fx.make_board(_open_cfg(777))
	var peak: int = 0
	for row_y in [2, 4, 6, 8]:
		fx.spawn_block(Vector2i(2, row_y), Block.Kind.BLOCK, false)
		board.peck_block_at(Vector2i(2, row_y), Vector2i.RIGHT)
	for i in range(5):
		board.step_ticks(1)
		peak = maxi(peak, board.state.sliding_blocks.size())
	var result: Dictionary = _measure(board, 120)
	result["scenario"] = "multi_slide_parallel"
	result["peak_sliding"] = peak
	result["preconditions_ok"] = peak >= 3
	fx.free_board()
	return result
