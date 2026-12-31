extends RefCounted

## Budget-safe GridBoard factory for verification suites. Preload this
## script; enemy spawns decrement the reinforcement budget unless the
## caller explicitly requests an over-quota probe with a reason.

const Oracle := preload("res://tools/simulation_oracle.gd")

var board: GridBoard = null
var _freed: bool = false


func make_board(cfg: LevelConfig, services: GameServices = null, effects: bool = false) -> GridBoard:
	free_board()
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	board = scene.instantiate() as GridBoard
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		tree.root.add_child(board)
	board.self_driven = false
	board.effects_enabled = effects
	if services != null:
		board.configure_services(services)
	board.load_round(cfg)
	_freed = false
	return board


func spawn_enemy_with_budget(
	cell: Vector2i,
	telegraph: float = 0.05,
	origin: Block = null,
	allow_over_quota_probe: bool = false,
	probe_reason: String = "",
) -> Enemy:
	if board == null:
		return null
	if board.pending_spawn_budget <= 0 and not allow_over_quota_probe:
		return null
	if allow_over_quota_probe and probe_reason.is_empty():
		return null
	if board.pending_spawn_budget > 0:
		board.pending_spawn_budget -= 1
	return board.factory.spawn_enemy(board, board.state, cell, telegraph, origin)


func spawn_enemy_unbudgeted_probe(cell: Vector2i, telegraph: float = 0.05, origin: Block = null) -> Enemy:
	return spawn_enemy_with_budget(cell, telegraph, origin, true, "unbudgeted probe: caller owns budget invariants")


func state() -> MatchState:
	return board.state if board != null else null


func navigation() -> GridNavigation:
	return board.navigation if board != null else null


func rules() -> GridRules:
	return board.rules if board != null else null


func spawn_block(cell: Vector2i, kind: int = Block.Kind.BLOCK, is_hatch: bool = false) -> Block:
	if board == null:
		return null
	return board.block_system.spawn_block_at(cell, kind, is_hatch)


func peck(target: Vector2i, dir: Vector2i) -> String:
	if board == null:
		return "no_board"
	return board.peck_block_at(target, dir)


func step(count: int) -> void:
	if board != null:
		board.step_ticks(count)


func assert_invariants(label_prefix: String, harness) -> void:
	if board == null:
		harness.expect(false, label_prefix + ": board exists")
		return
	var violations: Array[String] = Oracle.invariant_violations(board)
	harness.expect(violations.is_empty(), label_prefix + ": no invariant violations")
	for v in violations:
		print("        violation: " + v)


func free_board() -> void:
	if board != null and not _freed and is_instance_valid(board):
		if board.get_parent() != null:
			board.get_parent().remove_child(board)
		board.free()
	_freed = true
	board = null
