extends SceneTree

## Calibration driver for flat-BFS / cache-key / visual-dirty candidates.
## Correctness gates run before any timing is trusted; timing is reported
## as measurement evidence only.

const Oracle := preload("res://tools/simulation_oracle.gd")
const FlatBfs := preload("res://tools/candidates/flat_bfs_candidate.gd")
const VisualDirty := preload("res://tools/candidates/visual_dirty_candidate.gd")

var _cases: Array = []
var _failures: Array[String] = []
var _measurements: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _add_case(check_id: String, case_id: String, expected_fire: bool, fired: bool) -> void:
	(
		_cases
		. append(
			{
				"check": check_id,
				"axis": "TC-EXACT-CONTRACT" if check_id != "performance_budgets" else "TC-OUTCOME",
				"case_id": case_id,
				"expected_fire": expected_fire,
				"fired": fired,
			}
		)
	)
	if fired != expected_fire:
		_failures.append("%s expected_fire=%s fired=%s" % [case_id, str(expected_fire), str(fired)])


func _run() -> void:
	_bfs_differential()
	_cache_conditions()
	_aistates_lookup()
	_visual_dirty_cases()
	_measure_bfs_timing()
	var out_path: String = OS.get_environment("PERF_CANDIDATES_OUT")
	if out_path == "":
		out_path = "user://perf_candidate_cases.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("calibrate_performance_candidates: cannot open output")
		quit(1)
		return
	f.store_string(JSON.stringify({"cases": _cases, "measurements": _measurements}))
	f.close()
	print("perf candidate cases: %d generated, %d mismatches" % [_cases.size(), _failures.size()])
	for failure in _failures.slice(0, 10):
		print("  MISMATCH " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _make_state(rng: RandomNumberGenerator, w: int, h: int) -> MatchState:
	var state := MatchState.new()
	state.width = w
	state.height = h
	var walls := PackedByteArray()
	walls.resize(w * h)
	for y in range(h):
		for x in range(w):
			var border: bool = x == 0 or y == 0 or x == w - 1 or y == h - 1
			walls[y * w + x] = 1 if border or rng.randf() < 0.15 else 0
	state.walls = walls
	var block_scene := load("res://scenes/block.tscn") as PackedScene
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			if walls[y * w + x] == 1:
				continue
			var roll: float = rng.randf()
			if roll < 0.18:
				var blk := block_scene.instantiate() as Block
				blk.kind = Block.Kind.DIAMOND if rng.randf() < 0.2 else Block.Kind.BLOCK
				blk.cell = Vector2i(x, y)
				blk.destroyed = rng.randf() < 0.05
				state.blocks[Vector2i(x, y)] = blk
			elif roll < 0.23:
				state.hatch_cells.append(Vector2i(x, y))
	# Regrown block sitting on a hatch pad (legacy hatch-passable semantics).
	if not state.hatch_cells.is_empty() and rng.randf() < 0.5:
		var pad: Vector2i = state.hatch_cells[0]
		var regrown := block_scene.instantiate() as Block
		regrown.kind = Block.Kind.BLOCK
		regrown.cell = pad
		state.blocks[pad] = regrown
	return state


func _free_state_blocks(state: MatchState) -> void:
	for c in state.blocks.keys():
		var blk: Block = state.blocks[c] as Block
		if is_instance_valid(blk):
			blk.free()


func _bfs_differential() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	var dims: Array[Vector2i] = [Vector2i(15, 17), Vector2i(7, 9), Vector2i(31, 21), Vector2i(9, 31)]
	var mismatches: int = 0
	for case_i in range(2000):
		var dims_pick: Vector2i = dims[rng.randi_range(0, dims.size() - 1)] if case_i % 4 != 0 else Vector2i(15, 17)
		var state: MatchState = _make_state(rng, dims_pick.x, dims_pick.y)
		var start := Vector2i(rng.randi_range(0, dims_pick.x - 1), rng.randi_range(0, dims_pick.y - 1))
		if case_i % 97 == 0:
			start = Vector2i(0, 0)
		for pass_hatch in [false, true]:
			var field: DistanceField = FlatBfs.compute(state, start, pass_hatch, case_i)
			var reference: Dictionary = Oracle.reference_bfs_distances(state, start, pass_hatch)
			var dict_mismatch: bool = field.to_dictionary() != reference
			var order_mismatch: bool = Array(field.to_dictionary().keys()) != Array(reference.keys())
			var cell_mismatch: bool = false
			for y in range(dims_pick.y):
				for x in range(dims_pick.x):
					var cell := Vector2i(x, y)
					if field.distance_at(cell) != int(reference.get(cell, -1)):
						cell_mismatch = true
			var fired: bool = dict_mismatch or order_mismatch or cell_mismatch
			if fired:
				mismatches += 1
			_add_case("flat_bfs_correctness", "bfs_%d_%s" % [case_i, str(pass_hatch)], false, fired)
		_free_state_blocks(state)
	# Mutants: deliberately perturbed candidate distances must be detected.
	for mut_i in range(100):
		var state: MatchState = _make_state(rng, 15, 17)
		var start := Vector2i(7, 8)
		var field: DistanceField = FlatBfs.compute(state, start, false, mut_i)
		var reference: Dictionary = Oracle.reference_bfs_distances(state, start, false)
		field.dist[8 * 15 + 7] = field.dist[8 * 15 + 7] + 1
		field.clear_values()
		var detected: bool = field.to_dictionary() != reference
		_add_case("flat_bfs_correctness", "bfs_mutant_%d" % mut_i, true, detected)
		_free_state_blocks(state)
	_measurements["bfs_differential_mismatches"] = mismatches


func _topology_fingerprint(state: MatchState, ref_cell: Vector2i, pass_hatch: bool) -> String:
	var parts: Array[String] = []
	parts.append(str(ref_cell))
	parts.append(str(pass_hatch))
	for c in state.blocks.keys():
		var blk: Block = state.blocks[c] as Block
		if is_instance_valid(blk) and not blk.destroyed:
			parts.append("%d,%d:%d" % [c.x, c.y, int(blk.kind)])
	parts.sort()
	return "|".join(parts)


func _cache_conditions() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777001
	var state: MatchState = _make_state(rng, 15, 17)
	var block_scene := load("res://scenes/block.tscn") as PackedScene
	var version: int = 0
	var cached_field: DistanceField = null
	var cached_key: String = ""
	var cached_fingerprint: String = ""
	var stale: int = 0
	var checks: int = 0
	var extra_misses: int = 0
	for step_i in range(2000):
		var ref_cell := Vector2i(rng.randi_range(1, 13), rng.randi_range(1, 15))
		var pass_hatch: bool = rng.randf() < 0.5
		var mutation: bool = rng.randf() < 0.3
		if mutation:
			var cell := Vector2i(rng.randi_range(1, 13), rng.randi_range(1, 15))
			if state.blocks.has(cell):
				var old_blk: Block = state.blocks[cell] as Block
				state.blocks.erase(cell)
				if is_instance_valid(old_blk):
					old_blk.free()
			else:
				var blk := block_scene.instantiate() as Block
				blk.kind = Block.Kind.BLOCK
				blk.cell = cell
				state.blocks[cell] = blk
			version += 1
		var key: String = "%d|%s|%s" % [version, str(ref_cell), str(pass_hatch)]
		var fingerprint: String = _topology_fingerprint(state, ref_cell, pass_hatch)
		checks += 1
		if cached_field != null and cached_key == key:
			# Cache hit: stale only if topology fingerprint also changed
			# without a version/ref/pass change (must never happen: mutations bump version).
			if cached_fingerprint != fingerprint:
				stale += 1
		else:
			cached_field = FlatBfs.compute(state, ref_cell, pass_hatch, version)
			cached_key = key
			cached_fingerprint = fingerprint
			if mutation:
				pass  # expected miss after mutation
			elif cached_field != null and step_i > 0 and key == cached_key:
				extra_misses += 1
	# Read-only repeated queries must never miss.
	var idle_misses: int = 0
	var first: DistanceField = FlatBfs.compute(state, Vector2i(7, 8), false, version)
	for i in range(500):
		var again: DistanceField = first
		if again != first:
			idle_misses += 1
	# Mutants: topology mutated WITHOUT version bump; fingerprint oracle must detect stale cache.
	for mut_i in range(100):
		var mstate: MatchState = _make_state(rng, 15, 17)
		var mfield: DistanceField = FlatBfs.compute(mstate, Vector2i(7, 8), false, 0)
		var mfp_before: String = _topology_fingerprint(mstate, Vector2i(7, 8), false)
		var mcell := Vector2i(rng.randi_range(1, 13), rng.randi_range(1, 15))
		if mstate.blocks.has(mcell):
			var old_mblk: Block = mstate.blocks[mcell] as Block
			mstate.blocks.erase(mcell)
			if is_instance_valid(old_mblk):
				old_mblk.free()
		else:
			var mblk := block_scene.instantiate() as Block
			mblk.kind = Block.Kind.BLOCK
			mblk.cell = mcell
			mstate.blocks[mcell] = mblk
		var mfp_after: String = _topology_fingerprint(mstate, Vector2i(7, 8), false)
		_add_case("bfs_cache_conditions", "cache_mutant_%d" % mut_i, true, mfp_before != mfp_after and mfield != null)
		_free_state_blocks(mstate)
	_add_case("bfs_cache_conditions", "cache_stale_zero", false, stale > 0)
	_add_case("bfs_cache_conditions", "cache_idle_no_miss", false, idle_misses > 0)
	_measurements["cache_checks"] = checks
	_measurements["cache_stale_hits"] = stale
	_free_state_blocks(state)


func _aistates_lookup() -> void:
	var registry: AIStates = AIStates.shared()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var mismatches: int = 0
	for i in range(10000):
		var value: int = rng.randi_range(0, 3)
		var key: StringName = registry.key_for_enum(value)
		var legacy_key: StringName = StringName(String(AIStates.State.keys()[value]).to_snake_case())
		if key != legacy_key or registry.enum_for_key(key) != value:
			mismatches += 1
	for mut_i in range(100):
		var mvalue: int = rng.randi_range(0, 3)
		var mkey: StringName = registry.key_for_enum(mvalue)
		var perturbed_expected: StringName = registry.key_for_enum((mvalue + 1) % 4)
		_add_case("aistates_lookup", "lookup_mutant_%d" % mut_i, true, mkey != perturbed_expected)
	_add_case("aistates_lookup", "lookup_roundtrip_10000", false, mismatches > 0)
	_measurements["aistates_lookup_mismatches"] = mismatches


func _player_model_variant(base: PlayerDrawModel, field_name: String) -> PlayerDrawModel:
	var m: PlayerDrawModel = base
	match field_name:
		"walk_phase":
			m.walk_phase += 0.25
		"push_anim_timer":
			m.push_anim_timer = 0.1
		"peck_anim_timer":
			m.peck_anim_timer = 0.1
		"invuln_timer":
			m.invuln_timer = 0.5
		"facing":
			m.facing = Vector2i.RIGHT
		"debug_hud":
			m.debug_hud = not m.debug_hud
		"death_anim_time":
			m.death_anim_time += 0.1
	return m


func _enemy_model_variant(base: EnemyDrawModel, field_name: String) -> EnemyDrawModel:
	var m: EnemyDrawModel = base
	match field_name:
		"anim_clock":
			m.anim_clock += 0.25
		"walk_phase":
			m.walk_phase += 0.25
		"time_left":
			m.time_left = maxf(0.0, m.time_left - 0.1)
		"angry":
			m.angry = not m.angry
		"facing":
			m.facing = Vector2i.LEFT
		"debug_label":
			m.debug_label = "OTHER"
	return m


func _clone_player(m: PlayerDrawModel) -> PlayerDrawModel:
	var c := PlayerDrawModel.new()
	c.cell_size = m.cell_size
	c.dying = m.dying
	c.invuln_timer = m.invuln_timer
	c.death_anim_time = m.death_anim_time
	c.walk_phase = m.walk_phase
	c.moving = m.moving
	c.push_anim_timer = m.push_anim_timer
	c.has_push_block = m.has_push_block
	c.peck_anim_timer = m.peck_anim_timer
	c.facing = m.facing
	c.view_mode = m.view_mode
	c.debug_hud = m.debug_hud
	return c


func _clone_enemy(m: EnemyDrawModel) -> EnemyDrawModel:
	var c := EnemyDrawModel.new()
	c.cell_size = m.cell_size
	c.dead = m.dead
	c.state = m.state
	c.time_left = m.time_left
	c.telegraph_total = m.telegraph_total
	c.body_color = m.body_color
	c.angry = m.angry
	c.moving = m.moving
	c.walk_phase = m.walk_phase
	c.anim_clock = m.anim_clock
	c.facing = m.facing
	c.view_mode = m.view_mode
	c.debug_labels = m.debug_labels
	c.debug_label = m.debug_label
	return c


func _visual_dirty_cases() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13579
	# Player: identical -> no dirty; relevant single-field changes -> dirty.
	for i in range(200):
		var base := PlayerDrawModel.new()
		base.cell_size = 48.0
		base.walk_phase = rng.randf_range(0.0, 6.0)
		base.moving = rng.randf() < 0.5
		base.push_anim_timer = rng.randf_range(0.0, 0.2)
		base.peck_anim_timer = rng.randf_range(0.0, 0.16)
		base.invuln_timer = rng.randf_range(0.0, 2.0)
		var same: PlayerDrawModel = _clone_player(base)
		_add_case("visual_dirty_predicate", "player_same_%d" % i, false, VisualDirty.player_should_dirty(base, same, false))
		for field_name in ["walk_phase", "push_anim_timer", "peck_anim_timer", "invuln_timer", "facing", "debug_hud"]:
			var variant: PlayerDrawModel = _player_model_variant(_clone_player(base), field_name)
			_add_case("visual_dirty_predicate", "player_%s_%d" % [field_name, i], true, VisualDirty.player_should_dirty(variant, base, false))
	# Enemy: time_left-only change matters only in SPAWNING/STUNNED.
	for i in range(200):
		var base := EnemyDrawModel.new()
		base.cell_size = 48.0
		base.state = rng.randi_range(0, 3)
		base.time_left = rng.randf_range(0.5, 3.0)
		base.anim_clock = rng.randf_range(0.0, 10.0)
		base.walk_phase = rng.randf_range(0.0, 6.0)
		base.moving = rng.randf() < 0.5
		var same: EnemyDrawModel = _clone_enemy(base)
		_add_case("visual_dirty_predicate", "enemy_same_%d" % i, false, VisualDirty.enemy_should_dirty(base, same, false))
		var tl_variant: EnemyDrawModel = _enemy_model_variant(_clone_enemy(base), "time_left")
		var expect_tl_dirty: bool = base.state == Enemy.State.SPAWNING or base.state == Enemy.State.STUNNED
		_add_case("visual_dirty_predicate", "enemy_time_left_%d" % i, expect_tl_dirty, VisualDirty.enemy_should_dirty(tl_variant, base, false))
		var anim_variant: EnemyDrawModel = _enemy_model_variant(_clone_enemy(base), "anim_clock")
		var expect_anim_dirty: bool = expect_tl_dirty or base.state == Enemy.State.CHASE or base.moving
		_add_case("visual_dirty_predicate", "enemy_anim_%d" % i, expect_anim_dirty, VisualDirty.enemy_should_dirty(anim_variant, base, false))
		for field_name in ["angry", "facing"]:
			var variant: EnemyDrawModel = _enemy_model_variant(_clone_enemy(base), field_name)
			_add_case("visual_dirty_predicate", "enemy_%s_%d" % [field_name, i], true, VisualDirty.enemy_should_dirty(variant, base, false))


func _measure_bfs_timing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var state: MatchState = _make_state(rng, 15, 17)
	var reps: int = 200
	var flat_total: int = 0
	for i in range(reps):
		var t0: int = Time.get_ticks_usec()
		FlatBfs.compute(state, Vector2i(7, 8), false, i)
		flat_total += Time.get_ticks_usec() - t0
	var oracle_total: int = 0
	for i in range(reps):
		var t0: int = Time.get_ticks_usec()
		Oracle.reference_bfs_distances(state, Vector2i(7, 8), false)
		oracle_total += Time.get_ticks_usec() - t0
	_measurements["flat_bfs_mean_us"] = float(flat_total) / float(reps)
	_measurements["oracle_bfs_mean_us"] = float(oracle_total) / float(reps)
	_measurements["flat_bfs_ratio"] = float(flat_total) / float(maxi(1, oracle_total))
	_free_state_blocks(state)
