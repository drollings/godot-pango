extends SceneTree

## Shared baseline-vs-final benchmark driver. Uses only long-standing
## public GridBoard/Player APIs so the identical script runs against the
## baseline tree and the candidate tree.
## Modes (user args):
##   --round=N --inputs=<abs json path>   tick-timing batches
##   --frames=N                           real-GL forced-redraw frame times

var _mode: String = "ticks"
var _round_num: int = 1
var _inputs_path: String = ""
var _frame_target: int = 300
var _board: GridBoard = null
var _frame_times_ms: Array[float] = []
var _last_frame_usec: int = 0
var _frames_done: int = 0
var _all_frames: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var a := str(arg)
		if a.begins_with("--round="):
			_round_num = int(a.substr(8))
		elif a.begins_with("--inputs="):
			_inputs_path = a.substr(9)
		elif a.begins_with("--frames="):
			_mode = "frames"
			_frame_target = int(a.substr(9))
	call_deferred("_run")


func _make_board() -> GridBoard:
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var board := scene.instantiate() as GridBoard
	root.add_child(board)
	board.self_driven = false
	board.effects_enabled = false
	board.set("profile_enabled", false)
	board.load_round(LevelCatalog.get_round_config(_round_num))
	if board.player != null:
		board.player.use_virtual_input = true
		board.player.invuln_timer = 1000000.0
	return board


func _run() -> void:
	_board = _make_board()
	if _mode == "frames":
		_last_frame_usec = Time.get_ticks_usec()
		return
	_run_tick_benchmark()


func _run_tick_benchmark() -> void:
	var events: Array = []
	if _inputs_path != "":
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_inputs_path))
		if parsed is Array:
			events = parsed
	var by_tick: Dictionary = {}
	for entry in events as Array:
		var e: Array = entry
		by_tick[int(e[0])] = e
	var held := Vector2i.ZERO
	var tick_mark := 0
	# Warmup: 2400 ticks with the same input pattern.
	for _w in range(2400):
		held = _event_dir(by_tick, tick_mark, held)
		_apply_input(by_tick, tick_mark, held)
		if _board.player != null:
			_board.player.invuln_timer = 1000000.0
		_board.step_ticks(1)
		tick_mark += 1
	var batch_us: Array = []
	var batch_guard := 0
	while batch_us.size() < 240 and batch_guard < 400:
		batch_guard += 1
		var t0 := Time.get_ticks_usec()
		for _t in range(30):
			held = _event_dir(by_tick, tick_mark, held)
			_apply_input(by_tick, tick_mark, held)
			if _board.player != null:
				_board.player.invuln_timer = 1000000.0
			_board.step_ticks(1)
			tick_mark += 1
		if _board.round_over:
			_board.get_parent().remove_child(_board)
			_board.free()
			_board = _make_board()
			continue
		batch_us.append(Time.get_ticks_usec() - t0)
	print("BENCH_JSON:" + JSON.stringify({"round": _round_num, "ticks": tick_mark, "batch_us": batch_us, "round_over": _board.round_over}))
	_board.get_parent().remove_child(_board)
	_board.free()
	quit(0)


func _event_dir(by_tick: Dictionary, tick_mark: int, held: Vector2i) -> Vector2i:
	if by_tick.has(tick_mark):
		var e: Array = by_tick[tick_mark]
		return Vector2i(int(e[1]), int(e[2]))
	return held


func _apply_input(by_tick: Dictionary, tick_mark: int, held: Vector2i) -> void:
	if _board.player == null:
		return
	_board.player.set_virtual_held(held)
	if by_tick.has(tick_mark):
		var e: Array = by_tick[tick_mark]
		if bool(e[3]):
			_board.player.trigger_virtual_peck(held)


func _process(_delta: float) -> bool:
	if _mode != "frames" or _board == null or not is_instance_valid(_board):
		return false
	var now := Time.get_ticks_usec()
	frame_times_push(now)
	if _frames_done >= _frame_target:
		var sorted_times := _frame_times_ms.duplicate()
		sorted_times.sort()
		var total := 0.0
		for v in sorted_times:
			total += v
		var mean_ms: float = total / float(maxi(1, sorted_times.size()))
		var p95_ms: float = sorted_times[int(0.95 * float(sorted_times.size() - 1))] if not sorted_times.is_empty() else 0.0
		print("BENCH_FRAMES_JSON:" + JSON.stringify({"frames": _frames_done, "mean_ms": mean_ms, "p95_ms": p95_ms}))
		quit(0)
		return true
	_board.mark_visual_dirty()
	if _board.player != null:
		_board.player.invuln_timer = 1000000.0
	_board.step_ticks(1)
	return false


func frame_times_push(now: int) -> void:
	if _last_frame_usec > 0 and _all_frames >= 60:
		_frame_times_ms.append(float(now - _last_frame_usec) / 1000.0)
		_frames_done += 1
	_last_frame_usec = now
	_all_frames += 1
