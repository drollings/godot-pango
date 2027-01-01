extends SceneTree

## Headless verification: layout configs, grid queries, shove/slide physics,
## shatter/crack states, block-on-block impact modes, crush combos, diamonds,
## block regrowth safety net, and coordinate conversion.

const Harness := preload("res://tools/test_harness.gd")
var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY GRID & BLOCKS ===")
	var gm = root.get_node_or_null("GameManager")
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("effects_enabled", false)

	_test_enum_and_layouts()
	_test_coordinate_conversion()
	_test_shove_slide_and_stop()
	_test_crack_states()
	_test_impact_modes()
	_test_combo_crush()
	_test_slide_stops_on_enemy()
	_test_diamond_behaviors()
	_test_ice_regrow_safety()
	_test_vfx_and_audio_assets(fx)
	_test_speed_pacing_and_warm_svg()
	_test_stunned_squish()
	_test_peck_crush_and_wall_stun()
	_test_push_bee_shove_and_squish()
	_test_block_damage_and_anger()
	_test_layout_spawn_filter_and_regression()
	_test_reinforcement_respawn_and_noop_signal()
	_test_persistence_and_schema_safety()
	_test_keybind_config_json()
	_test_graphics_settings_persistence()

	h.restore_user_files()
	_free_all_test_boards()
	if gm != null:
		gm.call("reset_game")
	quit(h.report("VERIFY GRID & BLOCKS"))


var _live_boards: Array[GridBoard] = []

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


func _make_config(cells_or_rows, extra: Dictionary = {}) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Test Arena"
	cfg.seed = 777
	cfg.layout = (cells_or_rows if (cells_or_rows is PackedStringArray) else Harness.make_layout(15, 17, cells_or_rows))
	cfg.enemy_count = int(extra.get("enemy_count", 2))
	cfg.initial_enemies = int(extra.get("initial_enemies", 1))
	cfg.max_active_enemies = int(extra.get("max_active_enemies", 4))
	cfg.player_speed = float(extra.get("player_speed", 7.6))
	cfg.enemy_speed = float(extra.get("enemy_speed", 3.0))
	cfg.slide_speed = float(extra.get("slide_speed", 22.0))
	cfg.spawn_telegraph_duration = float(extra.get("spawn_telegraph_duration", 1.2))
	cfg.spawn_invuln_duration = float(extra.get("spawn_invuln_duration", 2.6))
	for k in extra:
		if k in cfg:
			cfg.set(k, extra[k])
	return cfg


func _reset_gm() -> void:
	var gm = root.get_node_or_null("GameManager")
	if gm != null:
		gm.call("reset_game")
		gm.call("start_playing")


func _spawn_board(cfg: LevelConfig) -> GridBoard:
	_reset_gm()
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var board := scene.instantiate() as GridBoard
	root.add_child(board)
	board.self_driven = false
	board.effects_enabled = false
	board.load_round(cfg)
	_live_boards.append(board)
	return board


func _free_board(board: GridBoard) -> void:
	_live_boards.erase(board)
	if board != null and is_instance_valid(board):
		if board.get_parent() != null:
			board.get_parent().remove_child(board)
		board.free()


func _free_all_test_boards() -> void:
	for b in _live_boards.duplicate():
		_free_board(b)
	_live_boards.clear()


func _step(board: GridBoard, seconds: float) -> void:
	board.step_ticks(int(round(seconds * 120.0)))


func _make_hostile_at(board: GridBoard, p: Vector2i, stun_secs: float = 0.0) -> Enemy:
	var e: Enemy = board.factory.spawn_enemy(board, board.state, p, 0.05, null)
	e.telegraph_duration = 0.05
	e.telegraph_total = 0.05
	e.complete_spawn()
	e.fsm.transition_to(&"patrol")
	e.cell = p
	e.pos = Vector2(p)
	e.moving = false
	if stun_secs > 0.0:
		e.apply_stun(stun_secs, true)
		e.cell = p
		e.pos = Vector2(p)
	return e


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------


func _test_enum_and_layouts() -> void:
	print("-- Enum parity & handcrafted/endless level validation --")
	h.expect_eq(GridBoard.TileType.BLOCK, Block.Kind.BLOCK, "TileType.BLOCK matches Block.Kind.BLOCK")
	h.expect_eq(GridBoard.TileType.DIAMOND_BLOCK, Block.Kind.DIAMOND, "TileType.DIAMOND_BLOCK matches Block.Kind.DIAMOND")

	var checked := 0
	for rn in range(1, 19):
		var cfg := LevelCatalog.get_round_config(rn)
		h.expect(cfg != null, "Round %d config loads" % rn)
		if cfg == null:
			continue
		var data := cfg.parse_layout()
		var w := int(data["width"])
		var hh := int(data["height"])
		var walls := data["walls"] as PackedByteArray
		var block_list := data["block_cells"] as Array[Vector2i]
		var dias := data["diamond_cells"] as Array[Vector2i]
		var hatches := data["hatch_cells"] as Array[Vector2i]
		var p: Vector2i = data["player_spawn"]
		var es := data["enemy_spawns"] as Array[Vector2i]
		var border_ok := true
		for x in range(w):
			if walls[x] != 1 or walls[(hh - 1) * w + x] != 1:
				border_ok = false
		for y in range(hh):
			if walls[y * w] != 1 or walls[y * w + (w - 1)] != 1:
				border_ok = false
		h.expect(border_ok and w == 15 and hh == 17, "Round %d: 15x17 grid with solid WALL border" % rn)
		h.expect(cfg.initial_enemies <= cfg.enemy_count and cfg.initial_enemies <= cfg.max_active_enemies, "Round %d: initial <= quota and <= max_active" % rn)
		h.expect(cfg.enemy_count <= GameTuning.MAX_QUOTA_BEES, "Round %d: quota <= 16 bees (%d)" % [rn, cfg.enemy_count])
		h.expect(es.size() >= cfg.initial_enemies, "Round %d: enough distinct E spawn cells (%d >= %d)" % [rn, es.size(), cfg.initial_enemies])
		h.expect(hatches.size() >= 2, "Round %d: >=2 designated hatch blocks" % rn)
		var reach: Dictionary = Harness.bfs_reachable(walls, block_list, dias, hatches, w, hh, p)
		var all_reach := reach.has(p)
		for e in es:
			if not reach.has(e):
				all_reach = false
		for hc in hatches:
			if not reach.has(hc):
				all_reach = false
		h.expect(all_reach, "Round %d: all E and H spawns BFS-reachable from P" % rn)
		# Maze requirement: all walkways 1 tile wide (zero 2x2 open floor squares) and dense block walls.
		var two_by_two := 0
		for yy in range(1, hh - 2):
			for xx in range(1, w - 2):
				var open_cnt := 0
				for cc in [Vector2i(xx, yy), Vector2i(xx + 1, yy), Vector2i(xx, yy + 1), Vector2i(xx + 1, yy + 1)]:
					if walls[cc.y * w + cc.x] == 0 and not block_list.has(cc) and not dias.has(cc):
						open_cnt += 1
				if open_cnt == 4:
					two_by_two += 1
		h.expect(two_by_two == 0, "Round %d: all walkways are 1 space wide (no 2x2 open plazas)" % rn)
		h.expect(block_list.size() >= 40, "Round %d: maze built of dense block walls (%d blocks)" % [rn, block_list.size()])
		h.expect_eq(cfg.block_impact_mode, LevelConfig.BlockImpactMode.STOP, "Round %d: default block impact is STOP (far block never crushed)" % rn)
		var dia_clear := true
		for dc in dias:
			for dd in GameTuning.DIRS:
				var nb: Vector2i = dc + dd
				if walls[nb.y * w + nb.x] == 1 or block_list.has(nb) or dias.has(nb):
					dia_clear = false
		h.expect(dia_clear, "Round %d: no diamond block spawns against a wall or other block" % rn)
		h.expect(dias.size() <= GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL, "Round %d: never more than 3 diamond blocks (%d)" % [rn, dias.size()])
		if cfg.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS:
			h.expect(dias.size() == 3 and cfg.diamond_align_count == 3, "Round %d: exactly 3 diamonds for align bonus" % rn)
		# Higher rounds spread the three diamonds further apart (still never against walls, checked above).
		if dias.size() >= 2:
			var min_dia_dist := 999
			for di in range(dias.size()):
				for dj in range(di + 1, dias.size()):
					min_dia_dist = mini(min_dia_dist, absi(dias[di].x - dias[dj].x) + absi(dias[di].y - dias[dj].y))
			h.expect(min_dia_dist >= MazeBuilder.diamond_spacing_for_round(rn), "Round %d: diamonds spread >= %d cells apart (min %d)" % [rn, MazeBuilder.diamond_spacing_for_round(rn), min_dia_dist])
		checked += 1
	h.expect_eq(checked, 18, "Checked all 14 handcrafted + 4 procedural endless rounds")

	var c := LevelConfig.new()
	c.combo_score_table = [400, 800, 1600]
	h.expect_eq(c.get_combo_points(1), 400, "Combo 1 uses index 0")
	h.expect_eq(c.get_combo_points(3), 1600, "Combo 3 uses index 2")
	h.expect_eq(c.get_combo_points(9), 1600, "Combo beyond table clamps to last entry")


func _test_coordinate_conversion() -> void:
	print("-- Coordinate conversion & borderless auto-wrap --")
	var inner := PackedStringArray(
		[
			"PX" + ".".repeat(13),
			".".repeat(15),
			".".repeat(15),
			".".repeat(15),
			".".repeat(15),
			".".repeat(15),
		]
	)
	var cfg := _make_config(inner, {"initial_enemies": 1, "enemy_count": 2})
	var b := _spawn_board(cfg)
	h.expect_eq(b.width, 17, "Borderless 15-wide interior wraps to width 17")
	h.expect_eq(b.height, 8, "Borderless 6-tall interior wraps to height 8")
	h.expect(b.is_wall(Vector2i(0, 0)) and b.is_wall(Vector2i(16, 7)), "Wrapped outer corners are WALL")
	h.expect_eq(b.player.cell, Vector2i(1, 1), "Player P offset by (1,1) into wrapped border -> (1,1)")
	h.expect_eq(b.get_tile_type(Vector2i(2, 1)), GridBoard.TileType.BLOCK, "Block X at (1,0) interior -> (2,1) on wrapped grid")

	b.position = GameTuning.BOARD_ORIGIN
	var ok_rt := true
	for y in range(1, b.height - 1):
		for x in range(1, b.width - 1):
			var c := Vector2i(x, y)
			if b.world_to_tile(b.tile_to_world(c)) != c:
				ok_rt = false
	h.expect(ok_rt, "tile_to_world -> world_to_tile exact for all interior cells")
	h.expect(b.tile_to_local(Vector2i(3, 4)) == b.pos_cells_to_local(Vector2(3, 4)), "tile_to_local and pos_cells_to_local agree on centers")
	var center_px := b.tile_to_world(Vector2i(3, 4))
	h.expect_eq(b.world_to_tile(center_px), Vector2i(3, 4), "world_to_tile maps exact tile center to same cell")
	h.expect_eq(b.world_to_tile(center_px - Vector2(0.4, 0.4) * b.cell_size), b.common.world_to_tile(center_px - Vector2(0.4, 0.4) * b.cell_size), "GridBoard world_to_tile delegates to BoardCommon floor semantics")
	h.expect_eq(b.world_to_tile(center_px - Vector2(0.4, 0.4) * b.cell_size), Vector2i(2, 3), "world_to_tile off-center uses floor semantics")
	_free_board(b)


func _test_shove_slide_and_stop() -> void:
	print("-- Shove into open lane slides & stops at WALL --")
	var cfg := _make_config(
		{
			Vector2i(1, 2): "P",
			Vector2i(3, 2): "X",
			Vector2i(12, 5): "E",
		},
		{"initial_enemies": 1, "enemy_count": 2, "enemy_spawn_cells": [Vector2i(12, 5)]}
	)
	var b := _spawn_board(cfg)
	var start_cell := Vector2i(3, 2)
	h.expect(b.has_block_at(start_cell), "Test block exists at (3,2)")
	h.expect_eq(b.player.cell, Vector2i(1, 2), "Player parsed at (1,2)")

	var res: String = b.peck_block_at(start_cell, Vector2i.RIGHT)
	h.expect_eq(res, "slid", "Shoving into open lane returns 'slid'")
	h.expect(not b.has_block_at(start_cell), "Launch cell vacated in blocks map immediately")
	h.expect_eq(b.sliding_blocks.size(), 1, "Block added to sliding_blocks")
	var slid_block: Block = b.sliding_blocks[0]
	h.expect_eq(slid_block.state, Block.BlockState.SLIDING, "Block state is SLIDING")
	_step(b, 0.06)
	h.expect(b.is_walkable_for_player(start_cell), "Launch cell walkable once block body clears launch square")
	h.expect(slid_block.pos.x > 3.0 and is_equal_approx(slid_block.pos.y, 2.0), "Sliding block moves fast along row (y fixed at 2.0)")

	_step(b, 1.5)
	h.expect_eq(b.sliding_blocks.size(), 0, "Block finished sliding")
	h.expect(b.has_block_at(Vector2i(13, 2)), "Sliding block settled at last free cell (13,2) before wall (14,2)")
	h.expect_eq(slid_block.state, Block.BlockState.STATIONARY, "Settled block state STATIONARY")
	h.expect(slid_block.pos == Vector2(13, 2), "Settled block pos is exact integer center")
	_free_board(b)


func _test_crack_states() -> void:
	print("-- Shove against wall shatters / crack states with durability & stun --")
	var cfg := _make_config(
		{
			Vector2i(1, 2): "P",
			Vector2i(5, 2): "X",
			Vector2i(13, 3): "X",
			Vector2i(12, 8): "E",
		},
		{"block_durability": 2, "stun_enabled": true, "stun_duration": 2.4, "enemy_count": 2, "initial_enemies": 1}
	)
	var b := _spawn_board(cfg)
	var wall_backed := Vector2i(13, 3)
	h.expect(b.has_block_at(wall_backed), "Wall-backed block present at (13,3)")
	h.expect(b.is_wall(Vector2i(14, 3)), "Cell (14,3) behind it is WALL")

	var test_e := _make_hostile_at(b, Vector2i(13, 4), 0.0)
	h.expect(test_e.is_hostile(), "Test enemy hostile at (13,4)")

	var r1: String = b.peck_block_at(wall_backed, Vector2i.RIGHT)
	h.expect_eq(r1, "cracked", "First shove with block_durability=2 returns 'cracked'")
	h.expect(b.has_block_at(wall_backed), "Cracked block still present")
	var blk: Block = b.blocks[wall_backed]
	h.expect_near(blk.damage, 0.35, 0.0001, "Damage after round-1 0.70 peck on durability-2 block is 0.35 normalized")
	h.expect_eq(blk.crack_level, 2, "Crack level at 0.35 damage is 2 (0.2 damage bands)")
	h.expect_eq(test_e.state, Enemy.State.STUNNED, "Adjacent enemy stunned by shockwave vibration")

	# While stunned, enemy does not move from its position.
	var stun_pos: Vector2 = test_e.pos
	_step(b, 0.5)
	h.expect(Vector2(test_e.pos).distance_to(stun_pos) < 0.001, "Stunned enemy stays immobile")

	var r2: String = b.peck_block_at(wall_backed, Vector2i.RIGHT)
	h.expect_eq(r2, "cracked", "Second shove on durability=2 block cracks it further (does not shatter)")
	h.expect_near(blk.damage, 0.7, 0.0001, "Damage after two round-1 pecks on durability-2 block is 0.7 normalized")
	var r3: String = b.peck_block_at(wall_backed, Vector2i.RIGHT)
	h.expect_eq(r3, "shattered", "Third shove shatters durability=2 block (2.1 raw >= 2.0)")
	h.expect(not b.has_block_at(wall_backed), "Shattered block cell is clear")

	_step(b, 2.5)  # total stun elapsed = 3.0s > stun_duration 2.4s
	if not test_e.dead and is_instance_valid(test_e):
		h.expect(test_e.state != Enemy.State.STUNNED, "Enemy recovered from stun after duration")
		h.expect(test_e.stun_immunity_timer > 0.0, "Post-stun immunity cooldown active")
		h.expect(not test_e.apply_stun(2.0, false), "Immune enemy resists re-stun during cooldown")
	_free_board(b)


func _test_impact_modes() -> void:
	print("-- Block-on-block impact modes (default STOP; optional tuning modes unit-tested) --")
	h.expect_eq(LevelConfig.new().block_impact_mode, LevelConfig.BlockImpactMode.STOP, "LevelConfig default block_impact_mode is STOP")
	for mode in [LevelConfig.BlockImpactMode.STOP, LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP, LevelConfig.BlockImpactMode.BOTH_SHATTER]:
		var cfg := _make_config(
			{
				Vector2i(1, 1): "P",
				Vector2i(2, 5): "X",
				Vector2i(7, 5): "X",
				Vector2i(13, 13): "E",
			},
			{"block_impact_mode": mode, "initial_enemies": 1, "enemy_count": 1, "enemy_spawn_cells": [Vector2i(13, 13)]}
		)
		var b := _spawn_board(cfg)
		var res: String = b.peck_block_at(Vector2i(2, 5), Vector2i.RIGHT)
		h.expect_eq(res, "slid", "Mode %d: launched block slides" % mode)
		_step(b, 1.6)
		h.expect_eq(b.sliding_blocks.size(), 0, "Mode %d: no blocks still sliding" % mode)
		match mode:
			LevelConfig.BlockImpactMode.STOP:
				h.expect(b.has_block_at(Vector2i(6, 5)), "STOP: sliding block halts at (6,5) before target (7,5)")
				h.expect(b.has_block_at(Vector2i(7, 5)), "STOP: stationary target block survives at (7,5)")
			LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
				h.expect(b.has_block_at(Vector2i(6, 5)), "SHATTER_HIT_AND_STOP: sliding block stops at (6,5)")
				h.expect(not b.has_block_at(Vector2i(7, 5)), "SHATTER_HIT_AND_STOP: stationary target block shattered")
			LevelConfig.BlockImpactMode.BOTH_SHATTER:
				h.expect(not b.has_block_at(Vector2i(6, 5)), "BOTH_SHATTER: sliding block also shattered")
				h.expect(not b.has_block_at(Vector2i(7, 5)), "BOTH_SHATTER: stationary target block shattered")
		_free_board(b)


func _test_combo_crush() -> void:
	print("-- Enemy crushing & multi-kill escalating combo scoring --")
	var cfg := _make_config(
		{Vector2i(1, 1): "P", Vector2i(2, 8): "X"},
		{
			"initial_enemies": 0,
			"enemy_count": 3,
			"max_active_enemies": 3,
			"slide_stops_on_enemy": false,
		}
	)
	var b := _spawn_board(cfg)
	b.pending_spawn_budget = 0
	for p in [Vector2i(5, 8), Vector2i(8, 8), Vector2i(11, 8)]:
		_make_hostile_at(b, p, 30.0)

	var chains_seen: Array[int] = []
	b.events.combo_achieved.connect(func(chain: int, _pts: int, _pos: Vector2): chains_seen.append(chain))
	var gm = root.get_node_or_null("GameManager")
	var score_before := int(gm.get("score"))
	var table: Array[int] = cfg.combo_score_table
	var expected_pts: int = int(table[0]) + int(table[1]) + int(table[2])

	b.peck_block_at(Vector2i(2, 8), Vector2i.RIGHT)
	_step(b, 1.5)

	h.expect_eq(chains_seen, [1, 2, 3], "Single slide emitted combo chain sequence [1, 2, 3]")
	h.expect_eq(b.round_best_chain, 3, "round_best_chain == 3")
	h.expect_eq(b.round_enemies_crushed, 3, "round_enemies_crushed == 3")
	h.expect_eq(b.enemies_remaining(), 0, "No active or pending enemies remain (enemies_remaining == 0)")
	var clear_bonus_sum := int((gm.get("last_round_summary") as Dictionary).get("total_bonus", 0))
	h.expect_eq(int(gm.get("score")) - score_before, expected_pts + clear_bonus_sum, "Score awarded exact escalating crush sum (%d) + one clear bonus (%d)" % [expected_pts, clear_bonus_sum])
	h.expect_eq(b.round_crush_points, expected_pts, "round_crush_points tally matches combo sum")
	h.expect(b.has_block_at(Vector2i(13, 8)), "Combo block continued past kills and settled at wall (13,8)")
	# Round clear tally triggered once and transitioned GameManager FSM.
	h.expect(b.round_over, "Round over flag set after all enemies eliminated")
	h.expect_eq(gm.get("game_state"), &"level_complete", "GameManager FSM transitioned to level_complete on round win")
	var bonus := int(gm.get("last_round_summary").get("total_bonus", 0))
	var score_after_clear := int(gm.get("score"))
	_step(b, 0.5)
	h.expect_eq(int(gm.get("score")), score_after_clear, "Round clear bonus awarded exactly once (no double tally)")
	h.expect(bonus >= cfg.round_clear_base_bonus, "Round summary total_bonus includes clear bonus")
	_free_board(b)


func _test_slide_stops_on_enemy() -> void:
	print("-- Config toggle slide_stops_on_enemy --")
	var cfg := _make_config(
		{Vector2i(1, 1): "P", Vector2i(2, 8): "X"},
		{
			"initial_enemies": 0,
			"enemy_count": 1,
			"slide_stops_on_enemy": true,
		}
	)
	var b := _spawn_board(cfg)
	b.pending_spawn_budget = 0
	var e := _make_hostile_at(b, Vector2i(8, 8), 30.0)
	b.peck_block_at(Vector2i(2, 8), Vector2i.RIGHT)
	_step(b, 1.2)
	h.expect(e.dead, "Enemy hit and crushed even with slide_stops_on_enemy=true")
	h.expect(not b.has_block_at(Vector2i(13, 8)), "Block did NOT travel all the way to far wall (13,8)")
	h.expect_eq(b.sliding_blocks.size(), 0, "Block settled cleanly on an integer cell")
	_free_board(b)


func _test_diamond_behaviors() -> void:
	print("-- Diamond behaviors: peck-fly in all modes, NEVER slow-pushable, max 3 per level --")
	var gm = root.get_node_or_null("GameManager")
	# 1) SLIDE_AND_ALIGN_BONUS with exactly 3 diamonds: (5,5),(6,5) pair + (7,2) to slide down.
	var cfg := _make_config(
		{
			Vector2i(5, 5): "D",
			Vector2i(6, 5): "D",
			Vector2i(7, 2): "D",
			Vector2i(7, 6): "#",
			Vector2i(1, 8): "P",
			Vector2i(11, 14): "E",
		},
		{"diamond_behavior": LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS, "initial_enemies": 1, "enemy_count": 1, "diamond_align_points": 5000}
	)
	var b := _spawn_board(cfg)
	var e := _make_hostile_at(b, Vector2i(1, 14), 0.0)
	h.expect_eq(b.count_diamond_blocks(), 3, "Level holds exactly 3 diamond blocks (hard cap)")
	h.expect(not b.can_slow_push_block(Vector2i(7, 2), Vector2i.DOWN), "Diamond at (7,2) can NEVER be slow-pushed down an open lane")
	h.expect(not b.is_slow_pushable_block(b.blocks[Vector2i(7, 2)]), "Diamond is not slow-pushable (walking into it only bumps)")
	h.expect(b.is_peckable_block(b.blocks[Vector2i(7, 2)]), "Diamond IS peckable (peck sends it flying)")

	# Walking into a diamond must not move it at all (no slow push, no launch).
	b.player.reset_for_spawn(Vector2i(4, 5), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.3)
	h.expect(b.has_block_at(Vector2i(5, 5)), "Walking into diamond does not move it (still at (5,5))")
	h.expect_eq(b.pushed_blocks.size(), 0, "Walking into diamond starts no slow push")
	h.expect_eq(b.sliding_blocks.size(), 0, "Walking into diamond launches nothing")
	h.expect_eq(b.player.cell, Vector2i(4, 5), "Player stays put when bumping into a diamond")

	var score_before := int(gm.get("score"))
	h.expect_eq(b.get_longest_diamond_run(), 2, "Pre-peck: longest diamond run is 2 (not pre-aligned)")
	var res_push: String = b.peck_block_at(Vector2i(7, 2), Vector2i.DOWN)
	h.expect_eq(res_push, "slid", "Pecked third diamond slides down column 7")
	_step(b, 1.2)
	h.expect(b.has_block_at(Vector2i(7, 5)) and (b.blocks[Vector2i(7, 5)] as Block).kind == Block.Kind.DIAMOND, "Third diamond stopped at (7,5) above WALL (7,6)")
	h.expect_eq(b.get_longest_diamond_run(), 3, "Alignment of 3 contiguous diamonds achieved")
	h.expect_eq(int(gm.get("score")) - score_before, 5000, "Diamond alignment awarded +5000 score")
	h.expect_eq(b.round_diamond_bonuses, 1, "round_diamond_bonuses tally == 1")
	h.expect_eq(e.state, Enemy.State.STUNNED, "Diamond alignment stunned active enemy across board")
	# Bonus pays out only ONCE per level: break the line and re-align it.
	var score_once := int(gm.get("score"))
	h.expect_eq(b.peck_block_at(Vector2i(7, 5), Vector2i.UP), "slid", "Peck aligned diamond back up to break the line")
	_step(b, 1.2)
	h.expect_eq(b.peck_block_at(Vector2i(7, 1), Vector2i.DOWN), "slid", "Peck diamond back down to re-align all 3")
	_step(b, 1.2)
	h.expect_eq(b.get_longest_diamond_run(), 3, "All 3 diamonds re-aligned into a run of 3")
	h.expect_eq(int(gm.get("score")), score_once, "Diamond alignment bonus paid only once per level (no second payout)")
	h.expect_eq(b.round_diamond_bonuses, 1, "round_diamond_bonuses still 1 after re-alignment")
	_free_board(b)

	# 2) Backed diamond (SLIDE mode): nowhere to fly -> indestructible bump, never shatters.
	var cfg_backed := _make_config(
		{
			Vector2i(13, 4): "D",
			Vector2i(1, 8): "P",
			Vector2i(11, 14): "E",
		},
		{"diamond_behavior": LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS, "initial_enemies": 1, "enemy_count": 1}
	)
	b = _spawn_board(cfg_backed)
	h.expect_eq(b.peck_block_at(Vector2i(13, 4), Vector2i.RIGHT), "anchored_bump", "Backed diamond against wall gives 'anchored_bump', never shatters")
	h.expect(b.has_block_at(Vector2i(13, 4)), "Indestructible diamond still at (13,4)")
	_free_board(b)

	# 3) ANCHORED legacy mode: peck STILL sends it flying in an open lane; slow push still banned.
	cfg_backed.diamond_behavior = LevelConfig.DiamondBehavior.INDESTRUCTIBLE_ANCHORED
	b = _spawn_board(cfg_backed)
	h.expect(not b.can_slow_push_block(Vector2i(13, 4), Vector2i.LEFT), "Anchored-mode diamond cannot be slow-pushed either")
	h.expect_eq(b.peck_block_at(Vector2i(13, 4), Vector2i.LEFT), "slid", "Anchored-mode diamond flies when pecked into an open lane")
	_step(b, 1.2)
	h.expect(b.has_block_at(Vector2i(1, 4)) and (b.blocks[Vector2i(1, 4)] as Block).kind == Block.Kind.DIAMOND, "Anchored-mode diamond settled at far end (1,4)")
	_free_board(b)

	# 4) HIGH_VALUE_SHATTER: backed peck shatters for bonus points; open-lane peck flies.
	var cfg_hv := _make_config(
		{
			Vector2i(13, 4): "D",
			Vector2i(1, 8): "P",
			Vector2i(11, 14): "E",
		},
		{"diamond_behavior": LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER, "initial_enemies": 1, "enemy_count": 1, "diamond_shatter_points": 1200}
	)
	b = _spawn_board(cfg_hv)
	h.expect(not b.can_slow_push_block(Vector2i(13, 4), Vector2i.LEFT), "HIGH_VALUE diamond cannot be slow-pushed")
	var near_e := _make_hostile_at(b, Vector2i(12, 5), 0.0)
	var far_e := _make_hostile_at(b, Vector2i(7, 4), 0.0)
	score_before = int(gm.get("score"))
	var rh: String = b.peck_block_at(Vector2i(13, 4), Vector2i.RIGHT)
	h.expect_eq(rh, "shattered", "HIGH_VALUE_SHATTER diamond shatters when backed")
	h.expect(not b.has_block_at(Vector2i(13, 4)), "Bonus diamond removed from grid")
	h.expect_eq(int(gm.get("score")) - score_before, 1200, "Shattering bonus diamond awarded configured points")
	h.expect(near_e.state != Enemy.State.STUNNED and far_e.state != Enemy.State.STUNNED, "Bonus block shatter does not apply wall-stun (stun comes from pecking blocks against map WALL)")
	_free_board(b)
	b = _spawn_board(cfg_hv)
	h.expect_eq(b.peck_block_at(Vector2i(13, 4), Vector2i.LEFT), "slid", "HIGH_VALUE diamond flies when pecked into an open lane")
	_free_board(b)


func _test_ice_regrow_safety() -> void:
	print("-- Block regrowth safety net (no ammo soft-lock) --")
	var cfg := _make_config(
		{
			Vector2i(1, 2): "E",
			Vector2i(13, 2): "E",
			Vector2i(7, 14): "P",
			Vector2i(2, 4): "X",
			Vector2i(6, 4): "X",
			Vector2i(11, 4): "X",
			Vector2i(3, 8): "X",
			Vector2i(10, 8): "X",
			Vector2i(3, 12): "X",
			Vector2i(11, 12): "X",
		},
		{"initial_enemies": 2, "enemy_count": 4, "min_blocks": 6, "regrow_interval": 0.5}
	)
	var b := _spawn_board(cfg)
	h.expect(b.count_blocks() >= 6, "Initial ice count >= 6 (%d)" % b.count_blocks())
	for c in b.blocks.keys():
		var blk: Block = b.blocks[c]
		if blk.kind == Block.Kind.BLOCK:
			b.shatter_block_at(c, "backed_crush")
	h.expect_eq(b.count_blocks(), 0, "All pushable ice destroyed -> 0 blocks")
	_step(b, 1.2)
	h.expect(b.count_blocks() >= 6, "Block regrowth restored blocks back to >= min_blocks (%d)" % b.count_blocks())
	_free_board(b)


func _test_vfx_and_audio_assets(fx) -> void:
	print("-- Audio buses, SoundManager streams & SvgManager textures --")
	h.expect(AudioServer.get_bus_index("SFX") != -1, "Audio bus 'SFX' exists")
	h.expect(AudioServer.get_bus_index("Music") != -1, "Audio bus 'Music' exists")
	var sm = root.get_node_or_null("SoundManager")
	h.expect(sm != null, "SoundManager autoload present")
	if sm != null:
		for ev in ["SHATTER", "SQUISH", "PLAYER_HIT", "ROUND_CLEAR", "DIAMOND", "PUSH", "RUSTLE", "HATCH", "STUN", "CRACK", "CLINK", "EXTRA_LIFE"]:
			var eid: int = SfxCatalog.ordinal_of(ev)
			h.expect(sm.get("_streams").has(eid), "SoundManager loaded stream for %s" % ev)
		# Loaded variant sets/order match the old sorted directory manifest for current assets.
		var dir := DirAccess.open("res://assets/sounds")
		var files: Array[String] = []
		if dir != null:
			dir.list_dir_begin()
			var fn := dir.get_next()
			while fn != "":
				if not dir.current_is_dir() and fn.to_lower().ends_with(".wav"):
					files.append(fn)
				fn = dir.get_next()
			dir.list_dir_end()
		files.sort()
		var streams: Dictionary = sm.get("_streams")
		var manifest_ok := true
		var sfx_names: Array[String] = SfxCatalog.names()
		var sfx_stems: Array[String] = SfxCatalog.stems()
		for i in range(sfx_names.size()):
			var stem: String = sfx_stems[i]
			var expected: Array[String] = []
			for f in files:
				var base := f.get_basename().to_lower()
				if base == stem or (base.begins_with(stem + "_") and base.substr(stem.length() + 1).is_valid_int()):
					if ResourceLoader.exists("res://assets/sounds/" + f):
						expected.append("res://assets/sounds/" + f)
			var loaded: Array = streams.get(i, [])
			if loaded.size() != expected.size():
				manifest_ok = false
				continue
			for j in range(expected.size()):
				if loaded[j].resource_path != expected[j]:
					manifest_ok = false
		h.expect(manifest_ok, "SoundManager stream variants match sorted asset manifest order")
	var svgm = root.get_node_or_null("SvgManager")
	h.expect(svgm != null, "SvgManager autoload present")
	if svgm != null:
		for sp in ["block", "diamond_block", "pango_icon", "bee_icon", "diamond_gem"]:
			h.expect(svgm.call("get_sprite", sp) != null, "SvgManager texture present: " + sp)
		# Character SVGs rasterize at full resolution (svg/scale=4.0 → 256px) so the
		# title menu's 96px Pango/bee icons downsample crisply instead of upscaling.
		for sp in ["pango_icon", "bee_icon"]:
			var char_tex: Texture2D = svgm.call("get_sprite", sp) as Texture2D
			h.expect(char_tex != null and Vector2i(char_tex.get_size()) == Vector2i(256, 256), "%s SVG rendered at full 256px resolution (got %s)" % [sp, str(char_tex.get_size()) if char_tex != null else "null"])
	if fx != null:
		fx.call("clear_all")
		fx.set("effects_enabled", true)
		fx.call("spawn_block_shatter", Vector2(400, 400))
		fx.call("spawn_crush_burst", Vector2(420, 400), GamePalette.ENEMY_COLORS[0], 2)
		h.expect(int(fx.call("active_count")) >= 2, "EffectManager spawned shatter & crush effects")
		fx.call("tick_effects", 2.0)
		h.expect_eq(int(fx.call("active_count")), 0, "Effects expired cleanly after lifetime elapsed")
		fx.set("effects_enabled", false)


func _test_speed_pacing_and_warm_svg() -> void:
	print("-- Speed pacing (60%% on R1, +2%% per round) & warm coral blocks --")
	h.expect_near(GameTuning.round_speed_scale(1), 0.60, 0.0001, "Round 1 speed scale is 0.60 (60%)")
	h.expect_near(GameTuning.round_speed_scale(2), 0.62, 0.0001, "Round 2 speed scale is 0.62 (62%)")
	h.expect_near(GameTuning.round_speed_scale(3), 0.64, 0.0001, "Round 3 speed scale is 0.64 (64%)")
	h.expect_near(GameTuning.round_speed_scale(11), 0.80, 0.0001, "Round 11 speed scale is 0.80 (80%)")
	var r1 := LevelCatalog.get_round_config(1)
	h.expect_near(r1.get_player_speed(), r1.player_speed * 0.60, 0.0001, "Round 1 effective player speed = 60% of base")
	h.expect_near(r1.get_enemy_speed(), r1.enemy_speed * 0.60, 0.0001, "Round 1 effective enemy speed = 60% of base")
	h.expect_near(r1.get_slide_speed(), r1.slide_speed * 0.60, 0.0001, "Round 1 effective slide speed = 60% of base")

	# Warm block SVG check (sample coral-red body & cream diamond emblem via rasterized SVG).
	var block_img := Image.load_from_file("res://assets/svg/block.svg")
	h.expect(block_img != null and not block_img.is_empty(), "block.svg loads as image")
	if block_img != null:
		block_img.convert(Image.FORMAT_RGBA8)
		var body_px := block_img.get_pixel(block_img.get_width() / 4, block_img.get_height() / 3)
		h.expect(body_px.r > 0.8 and body_px.g < 0.55 and body_px.b < 0.55, "Block SVG body is warm coral-red (not cyan ice): %s" % str(body_px))
		var bevel_px := block_img.get_pixel(block_img.get_width() / 2, int(float(block_img.get_height()) * 0.83))
		h.expect(bevel_px.r > 0.85 and bevel_px.g > 0.8, "Block SVG has warm cream bottom bevel bar")
	var d_img := Image.load_from_file("res://assets/svg/diamond_block.svg")
	if d_img != null:
		d_img.convert(Image.FORMAT_RGBA8)
		var gem_px := d_img.get_pixel(d_img.get_width() / 2, int(float(d_img.get_height()) * 0.45))
		h.expect(gem_px.r > 0.85 and gem_px.g > 0.8, "Diamond block has warm pale-yellow diamond emblem")


func _test_stunned_squish() -> void:
	print("-- Running over STUNNED bees squishes them like a block crush --")
	var gm = root.get_node_or_null("GameManager")
	# Use wide-open custom map so player can walk straight right over stunned bees.
	var rows := PackedStringArray()
	for y in range(17):
		if y == 0 or y == 16:
			rows.append("###############")
		else:
			rows.append("#.............#")
	var cfg_open := _make_config(rows, {"initial_enemies": 0, "enemy_count": 3, "min_blocks": 0, "enemy_speed": 2.0})
	cfg_open.player_speed = 8.0  # effective R1 speed = 4.8 cells/s
	var b := _spawn_board(cfg_open)
	b.pending_spawn_budget = 2  # 2 pending reserves keep wave active (no round-clear bonus in delta)

	# 1) Player runs over a stunned bee -> squished with exact block-crush points, player unharmed.
	var stunned_bee := _make_hostile_at(b, Vector2i(8, 8), 30.0)
	b.player.reset_for_spawn(Vector2i(5, 8), 5.0)
	b.player.use_virtual_input = true
	var squish_events := [0]
	b.events.board_event.connect(
		func(kind: String, _data: Dictionary):
			if kind == "stunned_squish":
				squish_events[0] += 1
	)
	var score_before := int(gm.get("score"))
	var lives_before := int(gm.get("lives"))
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.8)
	h.expect(stunned_bee.dead, "Stunned bee squishes when player runs over it")
	h.expect_eq(squish_events[0], 1, "stunned_squish board event emitted once")
	h.expect_eq(b.round_enemies_crushed, 1, "Player squish counts in round_enemies_crushed (same as block)")
	h.expect_eq(b.round_crush_points, cfg_open.get_combo_points(1), "Player squish awards exact combo-table crush points (%d)" % cfg_open.get_combo_points(1))
	h.expect_eq(int(gm.get("score")) - score_before, cfg_open.get_combo_points(1), "Score delta matches single block crush points")
	h.expect_eq(int(gm.get("lives")), lives_before, "Squishes do not harm player")
	h.expect(not b.player_dying, "Player not in dying state after squishing stunned bee")
	h.expect_eq(b.enemies_remaining(), 2, "enemies_remaining decremented by squished bee (pending 2 + 0 live = 2)")

	# 2) Non-stunned hostile bee still hurts player on contact (contrast sanity check).
	var live_bee := _make_hostile_at(b, Vector2i(5, 3), 0.0)
	b.player.reset_for_spawn(Vector2i(5, 3), 0.0)
	b.player.invuln_timer = 0.0
	live_bee.pos = Vector2(b.player.pos)
	_step(b, 0.05)
	h.expect(b.player_dying or int(gm.get("lives")) < lives_before, "Non-stunned hostile bee still damages vulnerable player on contact")
	b.player_dying = false
	_free_board(b)


func _test_peck_crush_and_wall_stun() -> void:
	print("-- Peck rules: nowhere-to-go crushes pecked block (not far block); kicking the WALL stuns every wall-adjacent bee, period --")
	# Case A: Block A immediately backed by another block B -> pecking A crushes A, B survives!
	var b := _spawn_board(
		_make_config(
			{
				Vector2i(2, 8): "X",
				Vector2i(3, 8): "X",
				Vector2i(1, 14): "P",
				Vector2i(12, 14): "E",
			},
			{"initial_enemies": 1, "enemy_count": 1, "block_durability": 1}
		)
	)
	var bee_far_wall := _make_hostile_at(b, Vector2i(13, 8), 0.0)  # against right wall (14,8)
	b.pending_spawn_budget = 0
	var r: String = b.peck_block_at(Vector2i(2, 8), Vector2i.RIGHT)
	h.expect_eq(r, "cracked", "First peck on block A that has nowhere to go (block B behind) cracks A (0.70 damage)")
	h.expect(b.has_block_at(Vector2i(2, 8)), "Pecked block A survives first nowhere-to-go peck")
	var r_again: String = b.peck_block_at(Vector2i(2, 8), Vector2i.RIGHT)
	h.expect_eq(r_again, "shattered", "Second nowhere-to-go peck crushes A (1.40 cumulative >= 1.0)")
	h.expect(not b.has_block_at(Vector2i(2, 8)), "Pecked block A removed after nowhere-to-go peck")
	h.expect(b.has_block_at(Vector2i(3, 8)), "Far block B behind A is NOT crushed by pecking A")
	h.expect(bee_far_wall.state != Enemy.State.STUNNED, "Block-backed peck (not against map wall) does NOT wall-stun bees")
	_free_board(b)

	# Case B: Pecking a block against the map WALL kicks the wall -> crushes block and
	# stuns EVERY bee next to a wall anywhere, period (no radius, no immunity grace).
	b = _spawn_board(
		_make_config(
			{
				Vector2i(13, 5): "X",  # directly against right WALL at (14,5)
				Vector2i(2, 13): "P",
			},
			{"initial_enemies": 0, "enemy_count": 4, "stun_duration": 2.5, "min_blocks": 0}
		)
	)
	b.pending_spawn_budget = 4
	var bee_wall_near := _make_hostile_at(b, Vector2i(13, 4), 0.0)  # against wall (14,4), dist 1 -> STUN
	var bee_inner_near := _make_hostile_at(b, Vector2i(12, 5), 0.0)  # dist 1 from block but NOT against wall -> NO STUN
	var bee_wall_far := _make_hostile_at(b, Vector2i(13, 7), 0.0)  # against wall (14,7), dist 2 -> STUN (period)
	var bee_wall_vfar := _make_hostile_at(b, Vector2i(1, 1), 0.0)  # opposite corner (TOP/LEFT walls) -> NO STUN (wrong section)
	var bee_left_wall := _make_hostile_at(b, Vector2i(1, 8), 0.0)  # against LEFT wall -> NO STUN (wrong section)
	var bee_bottom_wall := _make_hostile_at(b, Vector2i(7, 15), 0.0)  # against BOTTOM wall -> NO STUN (wrong section)
	bee_wall_near.stun_immunity_timer = 10.0  # immunity must NOT save it: stunned, period
	# Make sure bee_inner_near cell (12,5) has no WALL neighbors.
	h.expect(b.is_bee_against_wall(bee_wall_near), "Test setup: bee_wall_near is against map wall")
	h.expect(not b.is_bee_against_wall(bee_inner_near), "Test setup: bee_inner_near is NOT against map wall")

	var rk: String = b.peck_block_at(Vector2i(13, 5), Vector2i.RIGHT)
	h.expect_eq(rk, "cracked", "First peck on wall-backed block cracks it (0.70 damage, wall still vibrates)")
	var rk2: String = b.peck_block_at(Vector2i(13, 5), Vector2i.RIGHT)
	h.expect_eq(rk2, "shattered", "Second peck on wall-backed block against map WALL crushes the block")
	h.expect(not b.has_block_at(Vector2i(13, 5)), "Wall-backed pecked block is destroyed")
	h.expect_eq(bee_wall_near.state, Enemy.State.STUNNED, "Bee against the wall IS stunned by wall kick (immunity ignored, period)")
	h.expect(bee_inner_near.state != Enemy.State.STUNNED, "Bee NOT against wall is NOT stunned by wall kick")
	h.expect_eq(bee_wall_far.state, Enemy.State.STUNNED, "Bee against same RIGHT section beyond old radius IS stunned (section-wide, no distance limit)")
	h.expect(bee_wall_vfar.state != Enemy.State.STUNNED, "Bee against TOP/LEFT sections is NOT stunned by a RIGHT wall kick")
	h.expect(bee_left_wall.state != Enemy.State.STUNNED, "Bee against LEFT section is NOT stunned by a RIGHT wall kick")
	h.expect(bee_bottom_wall.state != Enemy.State.STUNNED, "Bee against BOTTOM section is NOT stunned by a RIGHT wall kick")
	h.expect(b.state.wall_shake_time_left > 0.0, "Wall vibration starts the visible wall wave-shake")
	_free_board(b)

	# Case C: Pecking the WALL directly (no block in between) also kicks the wall.
	b = _spawn_board(
		_make_config(
			{
				Vector2i(1, 8): "P",
				Vector2i(12, 14): "E",
			},
			{"initial_enemies": 0, "enemy_count": 3, "stun_duration": 2.5, "min_blocks": 0}
		)
	)
	b.pending_spawn_budget = 3
	var bee_wall_c := _make_hostile_at(b, Vector2i(13, 2), 0.0)  # against RIGHT wall -> NO STUN from a LEFT kick
	var bee_left_c := _make_hostile_at(b, Vector2i(1, 3), 0.0)  # against LEFT wall (0,3) -> STUN
	bee_left_c.stun_immunity_timer = 10.0
	var bee_inner_c := _make_hostile_at(b, Vector2i(7, 8), 0.0)  # board center, not against any wall
	b.player.reset_for_spawn(Vector2i(1, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.trigger_virtual_peck(Vector2i.LEFT)  # target cell (0,8) is the border WALL
	# Seed the 10% wall-kick quota risk to hit on this kick.
	var quota_before := b.quota_total
	var pending_before := b.pending_spawn_budget
	var seed_try_c := 1
	var probe_c := RandomNumberGenerator.new()
	while true:
		probe_c.seed = seed_try_c
		if probe_c.randf() < 0.10:
			break
		seed_try_c += 1
	b.rng.seed = seed_try_c
	_step(b, 0.05)
	h.expect(b.player.peck_anim_timer > 0.0, "Direct wall peck plays the peck animation")
	h.expect(b.state.wall_shake_time_left > 0.0, "Direct wall peck starts the wall wave-shake")
	h.expect_eq(bee_left_c.state, Enemy.State.STUNNED, "Bee next to the kicked LEFT section IS stunned when player kicks the wall directly (period)")
	h.expect(bee_wall_c.state != Enemy.State.STUNNED, "Bee next to RIGHT section is NOT stunned by a LEFT wall kick")
	h.expect_eq(GameTuning.WALL_KICK_BONUS_BEES, 1, "Canonical wall-kick quota bonus is exactly one bee")
	h.expect_eq(b.quota_total, quota_before + GameTuning.WALL_KICK_BONUS_BEES, "Wall kick risk (10%, seeded hit) adds WALL_KICK_BONUS_BEES (1) to the quota")
	h.expect_eq(b.pending_spawn_budget, pending_before + GameTuning.WALL_KICK_BONUS_BEES, "Wall kick risk adds WALL_KICK_BONUS_BEES (1) to the pending spawn budget")
	h.expect(bee_left_c.angry and bee_wall_c.angry and bee_inner_c.angry, "Wall kick makes the bees mad (shared hive anger on all bees)")
	h.expect_eq(b.bee_madness, 1, "First wall kick raises hive madness to 1")
	h.expect(bee_inner_c.state != Enemy.State.STUNNED, "Bee away from walls is NOT stunned by direct wall kick")
	# Only the kicked side (LEFT border, impact (0,8)) shakes; other edges stay still.
	h.expect(b.rules.wall_shake_offset(Vector2i(0, 8)) != Vector2.ZERO, "Kicked LEFT wall side shakes at the impact cell")
	h.expect_eq(b.rules.wall_shake_offset(Vector2i(14, 8)), Vector2.ZERO, "Opposite RIGHT wall does NOT shake")
	h.expect_eq(b.rules.wall_shake_offset(Vector2i(7, 0)), Vector2.ZERO, "Adjacent TOP wall does NOT shake")
	h.expect_eq(b.rules.wall_shake_offset(Vector2i(7, 16)), Vector2.ZERO, "Adjacent BOTTOM wall does NOT shake")
	_step(b, 1.2)
	h.expect_near(b.state.wall_shake_time_left, 0.0, 0.0001, "Wall wave-shake ends after its duration")
	_free_board(b)


func _layout_fingerprint(data: Dictionary) -> String:
	var payload := {
		"w": int(data.get("width", 0)),
		"h": int(data.get("height", 0)),
		"walls": Array(data.get("walls", PackedByteArray()) as PackedByteArray),
		"blocks": (data.get("block_cells", []) as Array).map(func(c): return [c.x, c.y]),
		"diamonds": (data.get("diamond_cells", []) as Array).map(func(c): return [c.x, c.y]),
		"hatches": (data.get("hatch_cells", []) as Array).map(func(c): return [c.x, c.y]),
		"player": [data["player_spawn"].x, data["player_spawn"].y],
		"enemies": (data.get("enemy_spawns", []) as Array).map(func(c): return [c.x, c.y]),
	}
	return JSON.stringify(payload).sha256_text()


func _test_layout_spawn_filter_and_regression() -> void:
	print("-- Layout parse regression and enemy spawn cell filtering --")
	var expected := {
		1: "f2f31d78ffcbfb9d76d185c8c91aad21776e490e604834ab9742abcfc45bee01",
		2: "c5aad11bcb91366481e25a905f90e3036b689c61387f49d38feb2f20fbc8df27",
		3: "23ef84d1ec82f5b9146a895ef52607028cda23b74d69fe75044c33442a0688c4",
		4: "52adb305c6d8ce0eb95dee333a70575ff2ab069b37fef94516505b977df36137",
		5: "b9e94e56f1ed5c33fc441cc052cc620d6d47c02fee97fba8c9b2cd9d5cc52eda",
		6: "67d2f89496e28c3c6bdd0c20f44f8ad5f1d72ad11537232405074c2aa46e6fec",
		7: "4fbc12841923c175f05c9eef357d7f7c8449b0938818571f5ee0c9df5c1b0e86",
		8: "df41e1bb1bdd6f8ae189e170291542caee8ee3e9aa6d8b7f48036ea406e07767",
		9: "d0bfa9e94aa8e7c2a9ea33b0f99f6542c2fdb226064689abca0840d6c9c7545f",
		10: "e6b7a01ba530d72ebb4bd510f3f2812cdb8e7c2d075d9316e168503dc4b090a1",
		11: "5a7d375beecc288e802e1896ca47ceaafad73fb18b4dc723a599cfecf95d9d08",
		12: "3dfeb55623f4adbd0cf794f83579c4463705af39cadb83289573eaf408d982ce",
		13: "84409d6fc65e9d3fdda02b1285e023361931c36bfd595700b516382849b12a33",
		14: "4f9caafde3bf27b0f054c5b45df2856233518fd1a89721e4cd7facc381e1fe61",
		15: "11b836c9aefcae62e81b8e0b15faee5d04a8af0a2baa6cc41078c49f0321c105",
		18: "65066091154273076f9a3942fd1e0df83d73ef8af94e748c34f0c4db29994870",
		30: "5998611f66e87009acac76a23b69e250cc379a64c6fd3c3ce1b28a1a2e93b99d",
		50: "11f8a5bca255e18e260d6bfe653a8bf8d9a4b7709883337eb1a72054b7ccb3c7",
		100: "f1cfcaf7c62f32e87e971ef129e6ee2bf10c7f49b9030a06e9682199fa861798",
	}
	for rn in expected:
		var cfg := LevelCatalog.get_round_config(int(rn))
		h.expect_eq(_layout_fingerprint(cfg.parse_layout()), expected[rn], "Layout fingerprint unchanged for round %d" % int(rn))

	var cfg := _make_config(
		{
			Vector2i(2, 2): "E",
			Vector2i(3, 3): "E",
			Vector2i(5, 5): "X",
			Vector2i(6, 6): "H",
			Vector2i(7, 7): "D",
			Vector2i(9, 9): "P",
			Vector2i(10, 10): "E",
		}
	)
	cfg.enemy_spawn_cells = [
		Vector2i(3, 3),
		Vector2i(0, 4),
		Vector2i(14, 4),
		Vector2i(4, 4),
		Vector2i(5, 5),
		Vector2i(6, 6),
		Vector2i(7, 7),
		Vector2i(9, 9),
		Vector2i(10, 10),
		Vector2i(11, 11),
		Vector2i(11, 11),
	]
	var parsed := cfg.parse_layout()
	var spawns: Array[Vector2i] = parsed["enemy_spawns"]
	h.expect_eq(spawns, [Vector2i(2, 2), Vector2i(3, 3), Vector2i(10, 10), Vector2i(4, 4), Vector2i(11, 11)], "Enemy spawn filter keeps ordered valid unique cells only")
	cfg.enemy_spawn_cells = [Vector2i(5, 5), Vector2i(6, 6), Vector2i(7, 7), Vector2i(9, 9), Vector2i(0, 4)]
	cfg.layout = Harness.make_layout(15, 17, {Vector2i(9, 9): "P", Vector2i(5, 5): "X", Vector2i(6, 6): "H", Vector2i(7, 7): "D"})
	parsed = cfg.parse_layout()
	h.expect((parsed["enemy_spawns"] as Array).is_empty(), "No valid spawn markers returns empty list (no fallback cells leak into RNG order)")


func _test_reinforcement_respawn_and_noop_signal() -> void:
	print("-- Reinforcement respawn hatch unlock & no-op state signal --")
	var cfg := _make_config(
		{
			Vector2i(7, 13): "P",
			Vector2i(5, 5): "H",
			Vector2i(10, 10): "E",
		},
		{"initial_enemies": 1, "enemy_count": 3, "max_active_enemies": 4}
	)
	var b := _spawn_board(cfg)
	h.expect(b.start_reinforcement_now(), "Reinforcement starts for hatch-lock respawn test")
	var locked_enemy: Enemy = null
	var locked_block: Block = null
	for e in b.enemies:
		if is_instance_valid(e) and e.origin_block != null:
			locked_enemy = e
			locked_block = e.origin_block
	if locked_enemy != null and locked_block != null:
		h.expect(locked_block.hatch_locked, "Reinforcement enemy locks its origin hatch block")
		b.combat_system._handle_player_hit()
		b.director._resolve_death_end()
		h.expect(not locked_block.hatch_locked, "Respawn releases the old hatch block lock")
		h.expect(not locked_block.destroyed and b.has_block_at(locked_block.cell), "Respawn leaves the released hatch block on the board")
		h.expect(locked_enemy.origin_block == null, "Respawn clears the enemy's stale origin block reference")
		h.expect(locked_enemy.state == Enemy.State.SPAWNING, "Respawned enemy returns to spawning state cleanly")
	else:
		h.expect(false, "Found reinforcement enemy with origin block")
	_free_board(b)

	var fsm := GameStateMachine.new()
	var sa := State.new()
	sa.name = "A"
	var sb := State.new()
	sb.name = "B"
	fsm.add_child(sa)
	fsm.add_child(sb)
	root.add_child(fsm)
	fsm.initialize(&"a")
	var emit_count := [0]
	fsm.game_state_changed.connect(func(_n): emit_count[0] += 1)
	fsm.transition_to(&"a")
	h.expect_eq(emit_count[0], 0, "Same-state GameStateMachine transition emits no duplicate signal")
	fsm.transition_to(&"b")
	h.expect_eq(emit_count[0], 1, "Real GameStateMachine transition emits exactly once")
	fsm.transition_to(&"b")
	h.expect_eq(emit_count[0], 1, "Repeated same-state transition emits nothing")
	root.remove_child(fsm)
	fsm.free()


func _test_persistence_and_schema_safety() -> void:
	print("-- Persistence write protection and future layout schema refusal --")
	var gm = root.get_node_or_null("GameManager")
	if gm == null:
		h.expect(false, "GameManager autoload available for persistence safety tests")
		return
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var cfg_path := str(gm_script.call("get_keybindings_config_path"))

	# Future version file must survive both save paths byte-identically.
	var future_payload := {"app": "pango", "version": GameConfigPersistence.SCHEMA_VERSION + 1, "sentinel": {"keep": [1, 2, 3]}}
	var future_text := JSON.stringify(future_payload, "\t", true) + "\n"
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(future_text)
	f.close()
	gm.set("_persistence", null)
	gm.set("high_score", 4321)
	gm.set("sound_fx_volume", 0.42)
	gm.call("save_game")
	h.expect_eq(FileAccess.get_file_as_string(cfg_path), future_text, "Future-version config bytes survive save_game")
	gm.call("save_keybindings")
	h.expect_eq(FileAccess.get_file_as_string(cfg_path), future_text, "Future-version config bytes survive save_keybindings")

	# Corrupt JSON must survive both save paths byte-identically.
	var corrupt_text := "{ this is not json !!!\n"
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(corrupt_text)
	f.close()
	gm.set("_persistence", null)
	gm.call("save_game")
	h.expect_eq(FileAccess.get_file_as_string(cfg_path), corrupt_text, "Corrupt config bytes survive save_game")
	gm.call("save_keybindings")
	h.expect_eq(FileAccess.get_file_as_string(cfg_path), corrupt_text, "Corrupt config bytes survive save_keybindings")

	# Control: missing config allows normal save and creates a valid v1 file.
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	gm.set("_persistence", null)
	gm.call("save_game")
	h.expect(FileAccess.file_exists(cfg_path), "Missing config allows save_game to create it")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	h.expect(parsed is Dictionary and (int((parsed as Dictionary).get("version", 0)) == GameConfigPersistence.SCHEMA_VERSION), "New config is written as supported schema version")

	# Control: valid v1 config with unknown fields allows save and preserves top-level unknown fields.
	var valid_text := JSON.stringify({"app": "pango", "version": 1, "custom_field": "keep-me", "settings": {"high_score": 7, "unknown_setting": true}}, "\t", true) + "\n"
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(valid_text)
	f.close()
	gm.set("_persistence", null)
	gm.call("load_game")
	gm.call("save_game")
	var after: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	h.expect(after is Dictionary and str((after as Dictionary).get("custom_field", "")) == "keep-me", "Valid v1 config allows save and keeps unknown top-level fields")
	h.expect(after is Dictionary and bool(((after as Dictionary).get("settings", {}) as Dictionary).get("unknown_setting", false)), "Valid v1 config save preserves unknown nested settings fields")
	gm.set("_persistence", null)

	# Future level schema is refused with an empty layout and untouched version.
	var cfg := LevelCatalog.get_round_config(2)
	cfg.schema_version = LevelConfig.SCHEMA_VERSION + 90
	var refused := cfg.parse_layout()
	h.expect(refused.is_empty(), "Future layout schema parse_layout returns empty refusal")
	h.expect_eq(cfg.schema_version, LevelConfig.SCHEMA_VERSION + 90, "Future layout schema version is left untouched")


func _test_keybind_config_json() -> void:
	print("-- Keybindings saved to OS config JSON (~/.config/godot-pango/config.json on Linux) --")
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var cfg_path := str(gm_script.call("get_keybindings_config_path"))
	h.expect(cfg_path.ends_with("godot-pango/config.json"), "Config path ends with godot-pango/config.json (%s)" % cfg_path)
	if OS.get_name() == "Linux" and OS.get_environment("XDG_CONFIG_HOME") == "":
		var home := OS.get_environment("HOME")
		h.expect_eq(cfg_path, home.path_join(".config/godot-pango/config.json"), "Linux config path is ~/.config/godot-pango/config.json")

	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager autoload available for keybinding save test")
	if gm == null:
		return
	# Reset defaults in memory WITHOUT touching config file.
	_reset_peck_events_in_memory(gm)
	var ke := InputEventKey.new()
	ke.physical_keycode = KEY_J
	ke.keycode = KEY_J
	gm.call("rebind_action_key", "action_peck", ke)
	gm.call("save_keybindings")
	h.expect(FileAccess.file_exists(cfg_path), "Keybindings JSON written to OS config path")
	var text := FileAccess.get_file_as_string(cfg_path)
	var parsed: Variant = JSON.parse_string(text)
	h.expect(parsed is Dictionary and (parsed as Dictionary).has("keybindings"), "Config file is valid JSON with 'keybindings' key")
	var key_arr: Array = ((parsed as Dictionary)["keybindings"] as Dictionary).get("action_peck", [])
	h.expect(key_arr.size() == 1 and int((key_arr[0] as Dictionary).get("physical_keycode", 0)) == KEY_J, "JSON stores physical_keycode = KEY_J (74) for action_peck")

	# Wipe keyboard events for action_peck in memory only (do NOT overwrite file), then reload from JSON.
	_erase_key_events_only("action_peck")
	gm.call("_load_keybindings")
	var has_j := false
	var kept_joypad := false
	for e in InputMap.action_get_events("action_peck"):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_J:
			has_j = true
		if e is InputEventJoypadButton:
			kept_joypad = true
	h.expect(has_j, "Custom keybinding (J) loaded back from OS config JSON into InputMap")
	h.expect(kept_joypad, "Gamepad button bindings preserved alongside custom keyboard key")

	# Game settings share the same JSON payload (merged; keybindings preserved).
	gm.set("sound_fx_volume", 0.33)
	gm.call("save_game")
	var text2 := FileAccess.get_file_as_string(cfg_path)
	var parsed2: Variant = JSON.parse_string(text2)
	var settings2: Variant = (parsed2 as Dictionary).get("settings", null) if parsed2 is Dictionary else null
	h.expect(settings2 is Dictionary and is_equal_approx(float((settings2 as Dictionary).get("sound_fx_volume", 0.0)), 0.33), "Game settings saved into OS config JSON settings section")
	h.expect((parsed2 as Dictionary).has("keybindings"), "Saving settings preserves the keybindings section in the same JSON")
	gm.set("sound_fx_volume", 0.9)
	gm.call("load_game")
	h.expect_near(float(gm.get("sound_fx_volume")), 0.33, 0.0001, "load_game restores settings from OS config JSON")

	# Legacy migration: a JSON file keyed by the old action_kick name loads onto action_peck.
	var legacy_payload := {"app": "pango", "version": 1, "keybindings": {"action_kick": [{"physical_keycode": KEY_J, "keycode": KEY_J}]}}
	var lf := FileAccess.open(cfg_path, FileAccess.WRITE)
	lf.store_string(JSON.stringify(legacy_payload) + "\n")
	lf.close()
	_erase_key_events_only("action_peck")
	gm.call("_load_keybindings")
	var has_j_legacy := false
	for e in InputMap.action_get_events("action_peck"):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_J:
			has_j_legacy = true
	h.expect(has_j_legacy, "Legacy action_kick JSON keybinding migrates onto action_peck")

	# Restore default InputMap in memory only; harness restores original file contents after suite.
	_reset_peck_events_in_memory(gm)
	h.expect_eq(UIKit.action_primary_key_name("action_peck"), OS.get_keycode_string(KEY_SPACE), "Menu labels show the configured peck key (Space by default)")


func _erase_key_events_only(action_name: String) -> void:
	var keep: Array[InputEvent] = []
	for e in InputMap.action_get_events(action_name):
		if not (e is InputEventKey):
			keep.append(e)
	InputMap.action_erase_events(action_name)
	for e in keep:
		InputMap.action_add_event(action_name, e)


func _reset_peck_events_in_memory(gm) -> void:
	InputMap.action_erase_events("action_peck")
	for ev in gm.call("default_events_for", "action_peck"):
		InputMap.action_add_event("action_peck", ev)


func _test_graphics_settings_persistence() -> void:
	print("-- Graphics settings in unified JSON, legacy read migration, and write locks --")
	var gm = root.get_node_or_null("GameManager")
	var gs = root.get_node_or_null("GraphicsSettings")
	h.expect(gm != null and gs != null, "GameManager and GraphicsSettings autoloads present")
	if gm == null or gs == null:
		return
	var decoded_gfx: Dictionary = ConfigPayloadSchema.decode_graphics_section({"window_mode": 2, "resolution_x": 1600, "resolution_y": 900})
	h.expect(int(decoded_gfx.get("window_mode", -1)) == 2 and int(decoded_gfx.get("resolution_x", 0)) == 1600 and int(decoded_gfx.get("resolution_y", 0)) == 900, "ConfigPayloadSchema: graphics section decode accepts valid values")
	var fallback_gfx: Dictionary = ConfigPayloadSchema.decode_graphics_section({"window_mode": 99, "resolution_x": "x", "resolution_y": null})
	h.expect(int(fallback_gfx.get("window_mode", -1)) == 0 and int(fallback_gfx.get("resolution_x", 0)) == 1280 and int(fallback_gfx.get("resolution_y", 0)) == 960, "ConfigPayloadSchema: per-field graphics decode falls back to defaults")
	var non_dict_gfx: Dictionary = ConfigPayloadSchema.decode_graphics_section("not-a-dict")
	h.expect(int(non_dict_gfx.get("window_mode", -1)) == 0 and int(non_dict_gfx.get("resolution_x", 0)) == 1280, "ConfigPayloadSchema: non-dictionary graphics falls back to defaults")
	var gs_script := load("res://scripts/graphics_settings.gd") as GDScript
	var persistence_probe = gs_script.new()
	var first_persistence = persistence_probe.call("_get_persistence")
	var second_persistence = persistence_probe.call("_get_persistence")
	h.expect(first_persistence != null and is_same(first_persistence, second_persistence), "GraphicsSettings: one persistence instance per owner")
	persistence_probe.free()
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var cfg_path := str(gm_script.call("get_keybindings_config_path"))
	var legacy_path := ProjectSettings.globalize_path("user://graphics.cfg")
	if FileAccess.file_exists(legacy_path):
		DirAccess.remove_absolute(legacy_path)
	var _p = GameConfigPersistence.new(cfg_path)

	# Window mode names / cycle / toggle behavior preserved.
	gs.window_mode = 0
	h.expect_eq(gs.get_window_mode_name(), "Windowed", "GraphicsSettings: Windowed name")
	gs.cycle_window_mode()
	h.expect_eq(gs.window_mode, 1, "GraphicsSettings: cycle Windowed -> Borderless")
	h.expect_eq(gs.get_window_mode_name(), "Borderless", "GraphicsSettings: Borderless name")
	gs.cycle_window_mode()
	h.expect_eq(gs.get_window_mode_name(), "Fullscreen", "GraphicsSettings: Fullscreen name")
	gs.cycle_window_mode()
	h.expect_eq(gs.window_mode, 0, "GraphicsSettings: cycle Fullscreen -> Windowed")
	gs.toggle_fullscreen()
	h.expect_eq(gs.window_mode, 2, "GraphicsSettings: toggle enters Fullscreen")
	gs.toggle_fullscreen()
	h.expect_eq(gs.window_mode, 0, "GraphicsSettings: toggle leaves Fullscreen")
	gs.window_mode = 0
	gs.resolution_x = 1280
	gs.resolution_y = 960

	# Headless apply/save does not write files.
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	gs._save_settings()
	h.expect(not FileAccess.file_exists(cfg_path), "GraphicsSettings: headless _save_settings does not write config")

	# JSON graphics round-trip preserves other sections and unknown fields.
	var initial := {
		"app": "pango",
		"version": 1,
		"settings": {"high_score": 123, "sound_fx_volume": 0.6},
		"keybindings": {"action_peck": [{"physical_keycode": KEY_SPACE, "keycode": KEY_SPACE}]},
		"custom_top": {"keep": true},
	}
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(initial, "\t", true) + "\n")
	f.close()
	gs._load_settings()
	h.expect_eq(gs.window_mode, 0, "GraphicsSettings: missing JSON graphics section defaults window mode")
	h.expect_eq(gs.resolution_x, 1280, "GraphicsSettings: missing JSON graphics section defaults resolution_x")
	gs.window_mode = 2
	gs.resolution_x = 1600
	gs.resolution_y = 900
	h.expect(gs._persist_settings(), "GraphicsSettings: JSON graphics write succeeds on valid config")
	var after: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	h.expect(after is Dictionary and int((after as Dictionary).get("version", 0)) == 1, "GraphicsSettings: schema version stays 1")
	if after is Dictionary:
		var ad := after as Dictionary
		var gr: Variant = ad.get("graphics", null)
		h.expect(gr is Dictionary and int((gr as Dictionary).get("window_mode", -1)) == 2 and int((gr as Dictionary).get("resolution_x", 0)) == 1600 and int((gr as Dictionary).get("resolution_y", 0)) == 900, "GraphicsSettings: JSON graphics section round-trips values")
		h.expect(int((ad.get("settings", {}) as Dictionary).get("high_score", 0)) == 123, "GraphicsSettings: write preserves settings section")
		h.expect((ad.get("keybindings", {}) as Dictionary).has("action_peck"), "GraphicsSettings: write preserves keybindings section")
		h.expect((ad.get("custom_top", {}) as Dictionary).get("keep", false) == true, "GraphicsSettings: write preserves unknown top-level fields")
	gs.window_mode = 0
	gs.resolution_x = 1280
	gs.resolution_y = 960
	gs._load_settings()
	h.expect(gs.window_mode == 2 and gs.resolution_x == 1600 and gs.resolution_y == 900, "GraphicsSettings: JSON graphics values load back")

	# Invalid JSON graphics values fall back to defaults.
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 1, "graphics": {"window_mode": 99, "resolution_x": 100, "resolution_y": 120}}, "\t", true) + "\n")
	f.close()
	gs._load_settings()
	h.expect(gs.window_mode == 0 and gs.resolution_x == 1280 and gs.resolution_y == 960, "GraphicsSettings: invalid JSON graphics values fall back to defaults")

	# Legacy user://graphics.cfg read migration (JSON has no graphics section); legacy left untouched.
	if FileAccess.file_exists(legacy_path):
		DirAccess.remove_absolute(legacy_path)
	var legacy_cfg := ConfigFile.new()
	legacy_cfg.set_value("graphics", "window_mode", 1)
	legacy_cfg.set_value("graphics", "resolution_x", 1024)
	legacy_cfg.set_value("graphics", "resolution_y", 768)
	legacy_cfg.save(legacy_path)
	var legacy_bytes := FileAccess.get_file_as_bytes(legacy_path)
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 1, "settings": {"high_score": 321}}, "\t", true) + "\n")
	f.close()
	gs.window_mode = 0
	gs.resolution_x = 1280
	gs.resolution_y = 960
	gs._load_settings()
	h.expect(gs.window_mode == 1 and gs.resolution_x == 1024 and gs.resolution_y == 768, "GraphicsSettings: legacy graphics.cfg migrates when JSON lacks graphics section")
	h.expect(FileAccess.file_exists(legacy_path) and FileAccess.get_file_as_bytes(legacy_path) == legacy_bytes, "GraphicsSettings: legacy graphics.cfg is left untouched")
	h.expect(gs._persist_settings(), "GraphicsSettings: migrated values persist to JSON")
	var migrated: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	h.expect(migrated is Dictionary and (int(((migrated as Dictionary).get("graphics", {}) as Dictionary).get("window_mode", -1)) == 1), "GraphicsSettings: migrated JSON graphics section persisted")
	h.expect(migrated is Dictionary and (int(((migrated as Dictionary).get("settings", {}) as Dictionary).get("high_score", 0)) == 321), "GraphicsSettings: migration save preserves settings section")
	h.expect(FileAccess.get_file_as_bytes(legacy_path) == legacy_bytes, "GraphicsSettings: migration save never rewrites legacy file")

	# Both JSON and legacy present: JSON graphics wins.
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 1, "graphics": {"window_mode": 2, "resolution_x": 1920, "resolution_y": 1080}}, "\t", true) + "\n")
	f.close()
	gs._load_settings()
	h.expect(gs.window_mode == 2 and gs.resolution_x == 1920 and gs.resolution_y == 1080, "GraphicsSettings: JSON graphics wins over legacy file")

	# Invalid legacy values fall back to defaults.
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 1}, "\t", true) + "\n")
	f.close()
	legacy_cfg = ConfigFile.new()
	legacy_cfg.set_value("graphics", "window_mode", 42)
	legacy_cfg.set_value("graphics", "resolution_x", 10)
	legacy_cfg.set_value("graphics", "resolution_y", 20)
	legacy_cfg.save(legacy_path)
	gs._load_settings()
	h.expect(gs.window_mode == 0 and gs.resolution_x == 1280 and gs.resolution_y == 960, "GraphicsSettings: invalid legacy values fall back to defaults")

	# Future/corrupt JSON write lock blocks graphics writes and preserves bytes.
	for case_data in [["future", JSON.stringify({"app": "pango", "version": 2, "sentinel": {"keep": [1, 2]}}, "\t", true) + "\n"], ["corrupt", "{ broken json !!!\n"]]:
		var case_name: String = case_data[0]
		var text: String = case_data[1]
		f = FileAccess.open(cfg_path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		gs.window_mode = 0
		gs.resolution_x = 1280
		gs.resolution_y = 960
		gs.set("_persistence", null)
		gs._load_settings()
		h.expect(gs.window_mode == 0 and gs.resolution_x == 1280 and gs.resolution_y == 960, "GraphicsSettings: %s JSON uses defaults in memory" % case_name)
		gs.window_mode = 2
		gs.resolution_x = 1600
		gs.resolution_y = 900
		h.expect(not gs._persist_settings(), "GraphicsSettings: %s JSON blocks graphics write" % case_name)
		h.expect_eq(FileAccess.get_file_as_string(cfg_path), text, "GraphicsSettings: %s JSON bytes untouched" % case_name)

	# Sequential writers merge settings + graphics + keybindings; dirty state survives failure.
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	if FileAccess.file_exists(legacy_path):
		DirAccess.remove_absolute(legacy_path)
	gm.set("_persistence", null)
	gs.set("_persistence", null)
	gm.set("sound_fx_volume", 0.55)
	h.expect(bool(gm.call("save_game")), "Sequential writes: settings save succeeds on new config")
	gs.window_mode = 1
	gs.resolution_x = 1440
	gs.resolution_y = 900
	h.expect(gs._persist_settings(), "Sequential writes: graphics save succeeds")
	gm.call("save_keybindings")
	var merged: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	h.expect(merged is Dictionary, "Sequential writes: config remains valid JSON")
	if merged is Dictionary:
		var md := merged as Dictionary
		h.expect(int((md.get("graphics", {}) as Dictionary).get("window_mode", -1)) == 1, "Sequential writes: graphics survives later keybinding save")
		h.expect(is_equal_approx(float((md.get("settings", {}) as Dictionary).get("sound_fx_volume", 0.0)), 0.55), "Sequential writes: settings survives graphics save")
		h.expect((md.get("keybindings", {}) as Dictionary).has("action_peck"), "Sequential writes: keybindings present after all writes")
	# Protected config leaves dirty state set on failed save.
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 9, "sentinel": true}, "\t", true) + "\n")
	f.close()
	gm.set("_persistence", null)
	gm.set("_settings_dirty", true)
	h.expect(not bool(gm.call("save_game")), "Dirty failure: protected save_game reports failure")
	h.expect(bool(gm.get("_settings_dirty")), "Dirty failure: _settings_dirty remains set after failed write")
	# Valid save clears dirty.
	f = FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "pango", "version": 1}, "\t", true) + "\n")
	f.close()
	gm.set("_persistence", null)
	h.expect(bool(gm.call("save_game")) and not bool(gm.get("_settings_dirty")), "Dirty failure: successful save clears _settings_dirty")

	# Source check: legacy graphics.cfg only read, never written.
	var gs_text := FileAccess.get_file_as_string("res://scripts/graphics_settings.gd")
	h.expect(not gs_text.contains("cfg.save(") and not gs_text.contains('.save("user://graphics.cfg")'), "GraphicsSettings: legacy graphics.cfg is never written")
	h.expect(gs_text.contains("GameConfigPersistence"), "GraphicsSettings: uses shared GameConfigPersistence")

	# Restore defaults in memory for later suites.
	gs.window_mode = 0
	gs.resolution_x = 1280
	gs.resolution_y = 960
	gm.set("_settings_dirty", false)


func _test_push_bee_shove_and_squish() -> void:
	print("-- Slow push into bee: shoves bee backwards vs facing; squishes if no empty space --")
	var rows := PackedStringArray()
	for y in range(17):
		rows.append("###############" if (y == 0 or y == 16) else "#.............#")
	# Case 1: Bee at (5,8) facing LEFT (stunned so facing stays LEFT until shoved); back_dir = RIGHT -> shoved to (6,8).
	var b := _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var bee1 := _make_hostile_at(b, Vector2i(5, 8), 0.0)
	bee1.apply_stun(10.0, true)  # freeze facing
	bee1.facing = Vector2i.LEFT
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	# Sample right after first 1-tile knockback completes (before block catches up for a second push).
	_step(b, 0.25)
	h.expect(not bee1.dead, "Push into bee with empty space behind it does NOT squish bee")
	h.expect_eq(bee1.cell, Vector2i(6, 8), "Pushed block shoved bee backwards relative to bee's facing (LEFT-facing bee shoved RIGHT to (6,8))")
	_free_board(b)

	# Case 2: Same bee facing LEFT with (6,8) occupied by a stationary BLOCK -> nowhere empty -> squished!
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(6, 8), Block.Kind.BLOCK, false)
	var bee2 := _make_hostile_at(b, Vector2i(5, 8), 0.0)
	bee2.apply_stun(10.0, true)
	bee2.facing = Vector2i.LEFT
	var gm = root.get_node_or_null("GameManager")
	var score_before := int(gm.get("score"))
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.45)
	if not bee2.dead:
		print("    debug push squish: bee2.cell=", bee2.cell, " pos=", bee2.pos, " facing=", bee2.facing, " kb=", bee2.knockback_timer)
	h.expect(bee2.dead, "Push into bee with no empty destination squishes the bee")
	h.expect_eq(b.round_crush_points, b.config.get_combo_points(1), "Push-squish awards exact crush points (%d)" % b.config.get_combo_points(1))
	h.expect_eq(int(gm.get("score")) - score_before, b.config.get_combo_points(1), "Push-squish score delta matches crush points")
	_free_board(b)

	# Case 3: Bee facing RIGHT (same direction as the push) with empty (6,8) ahead ->
	# always shoved AWAY from the block to (6,8), never squished while space exists.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var bee3 := _make_hostile_at(b, Vector2i(5, 8), 0.0)
	bee3.apply_stun(10.0, true)  # freeze facing
	bee3.facing = Vector2i.RIGHT
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.25)
	h.expect(not bee3.dead, "Push into right-facing bee with empty space ahead does NOT squish it")
	h.expect_eq(bee3.cell, Vector2i(6, 8), "Right-facing bee shoved away from block to empty (6,8)")
	_free_board(b)

	# Case 4: Bee facing RIGHT with (6,8) blocked by a BLOCK and its back cell (4,8)
	# occupied by the pushing block -> no empty space to go -> squished.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(6, 8), Block.Kind.BLOCK, false)
	var bee4 := _make_hostile_at(b, Vector2i(5, 8), 0.0)
	bee4.apply_stun(10.0, true)
	bee4.facing = Vector2i.RIGHT
	var gm2 = root.get_node_or_null("GameManager")
	var score4_before := int(gm2.get("score"))
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.45)
	h.expect(bee4.dead, "Push into bee with NO empty destination (back or ahead) squishes it")
	h.expect_eq(int(gm2.get("score")) - score4_before, b.config.get_combo_points(1), "No-space push-squish score delta matches crush points")
	_free_board(b)


func _test_block_damage_and_anger() -> void:
	print("-- Block damage 0.0-1.0: player blocked peck 0.70 R1 -0.02/round; angry bees CHEW front blocks (0.25 R1 +0.05/round) only when path-out or a much more direct chase shortcut, shared anger never calmed by block destruction; anger via no-path (2s) + squish 20% + 1%/s --")
	h.expect_near(GameTuning.blocked_peck_damage_for_round(1), 0.7, 0.0001, "Blocked peck damage round 1 is 0.70")
	h.expect_near(GameTuning.blocked_peck_damage_for_round(2), 0.68, 0.0001, "Blocked peck damage round 2 is 0.68")
	h.expect_near(GameTuning.blocked_peck_damage_for_round(10), 0.52, 0.0001, "Blocked peck damage round 10 is 0.52")
	h.expect_near(GameTuning.chew_damage_for_round(1), 0.25, 0.0001, "Chew damage round 1 is 0.25")
	h.expect_near(GameTuning.chew_damage_for_round(10), 0.7, 0.0001, "Chew damage round 10 is 0.70")
	# A) Round 2, durability 1 (1.0 max damage): first blocked peck 0.68 survives, second breaks.
	var b := _spawn_board(
		_make_config(
			{
				Vector2i(13, 5): "X",
				Vector2i(2, 13): "P",
				Vector2i(12, 14): "E",
			},
			{"round_number": 2, "initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "stun_enabled": false}
		)
	)
	b.pending_spawn_budget = 2
	var blk_a: Block = b.blocks[Vector2i(13, 5)]
	h.expect_near(blk_a.max_damage, 1.0, 0.0001, "Durability 1 block tolerates 1.0 raw damage")
	h.expect_eq(b.peck_block_at(Vector2i(13, 5), Vector2i.RIGHT), "cracked", "Round 2 first blocked peck deals 0.68 (cracked, block survives)")
	h.expect_near(blk_a.damage, 0.68, 0.0001, "Damage after round-2 blocked peck is 0.68")
	h.expect_eq(blk_a.crack_level, 4, "Crack level at 0.68 damage is 4 (0.2 damage bands)")
	h.expect_eq(b.peck_block_at(Vector2i(13, 5), Vector2i.RIGHT), "shattered", "Round 2 second blocked peck breaks the block (0.68+0.68 >= 1.0)")
	_free_board(b)

	var rows := PackedStringArray()
	for y in range(17):
		rows.append("###############" if (y == 0 or y == 16) else "#.............#")

	# B) Angry trapped bee chews its facing (front) block for 0.25 per bite; destroying it does NOT calm the bee.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	b.block_system.spawn_block_at(Vector2i(2, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(1, 7), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(1, 9), Block.Kind.BLOCK, false)
	var bonk_bee := _make_hostile_at(b, Vector2i(1, 8), 0.0)
	bonk_bee.angry = true
	bonk_bee.facing = Vector2i.RIGHT
	var bonk_target: Block = b.blocks[Vector2i(2, 8)]
	_step(b, 0.35)
	h.expect_near(bonk_target.damage, 0.25, 0.0001, "Angry bee first chew bite deals 0.25 damage")
	_step(b, 0.75)
	h.expect_near(bonk_target.damage, 0.5, 0.0001, "Angry bee second chew bite deals another 0.25 (damage 0.5)")
	_step(b, 2.4)
	h.expect(not b.has_block_at(Vector2i(2, 8)), "Angry bee chews destroyed the block at >= 1.0 cumulative damage")
	h.expect(bonk_bee.angry and not bonk_bee.dead, "Destroying the block does NOT calm the bee (shared anger persists, still alive)")
	_free_board(b)

	# C) No-path anger: a bee sealed off from the player (no BFS path) angers after
	# the 2s delay; a bee with a path to the player never angers from time alone.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 3, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	b.block_system.spawn_block_at(Vector2i(6, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(8, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(7, 7), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(7, 9), Block.Kind.BLOCK, false)
	var sealed_bee := _make_hostile_at(b, Vector2i(7, 8), 0.0)
	var free_bee := _make_hostile_at(b, Vector2i(3, 3), 0.0)
	b.player.reset_for_spawn(Vector2i(1, 1), 5.0)
	_step(b, 1.0)
	h.expect(not sealed_bee.angry, "Sealed bee not yet angry before the no-path delay elapses")
	_step(b, 1.6)
	h.expect(sealed_bee.angry, "Bee with no path to the player angers after 2s without a path")
	h.expect(free_bee.angry, "Shared anger: the free bee shares the hive anger state once any bee angers")
	_free_board(b)

	# D) Squishing a bee has a 20% chance to anger a remaining bee (seeded roll).
	var seed_try := 1
	var probe := RandomNumberGenerator.new()
	while true:
		probe.seed = seed_try
		if probe.randf() < 0.2:
			break
		seed_try += 1
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 3, "min_blocks": 0}))
	b.pending_spawn_budget = 1
	var victim := _make_hostile_at(b, Vector2i(5, 8), 30.0)  # stunned, will be walked over
	var survivor := _make_hostile_at(b, Vector2i(10, 3), 0.0)
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	b.rng.seed = seed_try  # next board-rng roll is the 20% squish-anger roll (< 0.2 by construction)
	_step(b, 0.8)
	h.expect(victim.dead, "Seeded squish setup: stunned bee squished by walking over it")
	h.expect(survivor.angry, "Squish anger roll (20%, seeded success) angers a remaining bee")
	_free_board(b)

	# E) Slow-push landing sound events: silent landing vs pressing into a rock ahead.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 1
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var bump_events := [0]
	b.events.board_event.connect(
		func(kind: String, _data: Dictionary):
			if kind == "block_landed_bump":
				bump_events[0] += 1
	)
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.55)
	h.expect_eq(bump_events[0], 0, "Slow push landing on open floor emits no landing bump (silent finish)")
	_free_board(b)

	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 1
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(6, 8), Block.Kind.BLOCK, false)
	bump_events = [0]
	b.events.board_event.connect(
		func(kind: String, _data: Dictionary):
			if kind == "block_landed_bump":
				bump_events[0] += 1
	)
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.55)
	h.expect(bump_events[0] >= 1, "Slow push landing pressed against another rock emits the landing bump")

	# F) Angry CHASE bee chews the front blocking block toward the player (0.25),
	# but a calm chaser never chews. (Barrier spans the full width: no open path.)
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	for bx in range(1, 14):
		b.block_system.spawn_block_at(Vector2i(bx, 6), Block.Kind.BLOCK, false)
	var chase_bee := _make_hostile_at(b, Vector2i(7, 8), 0.0)
	chase_bee.fsm.transition_to(&"chase")
	b.player.reset_for_spawn(Vector2i(7, 4), 5.0)
	var barrier_blk: Block = b.blocks[Vector2i(7, 6)]
	_step(b, 0.35)
	h.expect_near(barrier_blk.damage, 0.0, 0.0001, "Calm chasing bee does not chew the barrier block")
	# Teleport to just below the barrier (adjacent), anger it facing north, and let it chew north.
	chase_bee.cell = Vector2i(7, 7)
	chase_bee.from_cell = chase_bee.cell
	chase_bee.to_cell = chase_bee.cell
	chase_bee.pos = Vector2(chase_bee.cell)
	chase_bee.moving = false
	chase_bee.move_t = 0.0
	chase_bee.chew_cooldown = 0.0
	chase_bee.facing = Vector2i.UP
	chase_bee.angry = true
	b.bees_angry = true
	b.bee_madness = 1  # below max: front-chew toward the player is deterministic (no roll)
	if chase_bee.fsm.current_key != &"chase":
		chase_bee.fsm.transition_to(&"chase")
	_step(b, 0.35)
	h.expect_near(barrier_blk.damage, 0.25, 0.0001, "Angry chasing bee chews the front blocking block for 0.25 damage")
	_free_board(b)

	# G) Flat 1% per-second anger chance per bee on non-paused level time (seeded roll).
	var seed_try_g := 1
	var probe_g := RandomNumberGenerator.new()
	while true:
		probe_g.seed = seed_try_g
		if probe_g.randf() < 0.01:
			break
		seed_try_g += 1
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 1, "min_blocks": 0}))
	b.pending_spawn_budget = 0
	var time_bee := _make_hostile_at(b, Vector2i(5, 3), 0.0)
	b.anger_roll_clock = 0.9
	b.state.anger_last_second = 0
	b.rng.seed = seed_try_g  # first board-rng roll (at t=1s) succeeds by construction
	_step(b, 0.05)
	h.expect(not time_bee.angry, "No per-second anger roll before the first whole second elapses")
	_step(b, 0.15)
	h.expect(time_bee.angry, "At 1s of level time the 1% roll can anger the bee (seeded success)")
	_free_board(b)

	# Case 5: Bee entering the pushed block's destination PERPENDICULARLY (from north,
	# mid-step) as the push advances -> displaced back to its entry cell, not through.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var bee5 := _make_hostile_at(b, Vector2i(5, 7), 10.0)  # stunned: frozen mid-entry pose
	bee5.from_cell = Vector2i(5, 7)
	bee5.to_cell = Vector2i(5, 8)
	bee5.move_dir = Vector2i.DOWN
	bee5.move_t = 0.6
	bee5.pos = Vector2(5, 7.6)
	bee5.moving = true
	bee5.facing = Vector2i.DOWN
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.45)
	h.expect(not bee5.dead, "Perpendicular entry: bee displaced back north, not squished (retreat empty)")
	h.expect_eq(bee5.cell, Vector2i(5, 7), "Perpendicular bee shoved back to its entry cell (5,7)")
	_free_board(b)

	# Case 6: Same perpendicular entry, but retreat (5,7) AND fallback (6,8) are both
	# blocked by rocks -> bee is squished per the push-bee rules.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(4, 8), Block.Kind.BLOCK, false)
	var bee6 := _make_hostile_at(b, Vector2i(5, 7), 10.0)
	bee6.from_cell = Vector2i(5, 7)
	bee6.to_cell = Vector2i(5, 8)
	bee6.move_dir = Vector2i.DOWN
	bee6.move_t = 0.6
	bee6.pos = Vector2(5, 7.6)
	bee6.moving = true
	bee6.facing = Vector2i.DOWN
	# Blockers AFTER the bee spawn (complete_spawn would shatter a block on its cell).
	b.block_system.spawn_block_at(Vector2i(5, 7), Block.Kind.BLOCK, false)
	b.block_system.spawn_block_at(Vector2i(6, 8), Block.Kind.BLOCK, false)
	var gm6 = root.get_node_or_null("GameManager")
	var score6_before := int(gm6.get("score"))
	b.player.reset_for_spawn(Vector2i(3, 8), 5.0)
	b.player.use_virtual_input = true
	b.player.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.45)
	h.expect(bee6.dead, "Perpendicular entry with both escape cells blocked squishes the bee")
	h.expect_eq(int(gm6.get("score")) - score6_before, b.config.get_combo_points(1), "Perpendicular squish awards exact crush points")
	_free_board(b)

	# Case 7: Bee already mid-step INTO a cell a stationary block occupies (entered
	# before the block settled there) -> overlap sweep displaces it out; player safe.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 4, "min_blocks": 0, "push_speed": 5.0}))
	b.pending_spawn_budget = 4
	b.block_system.spawn_block_at(Vector2i(5, 8), Block.Kind.BLOCK, false)
	var bee7 := _make_hostile_at(b, Vector2i(5, 7), 0.0)
	bee7.from_cell = Vector2i(5, 7)
	bee7.to_cell = Vector2i(5, 8)
	bee7.move_dir = Vector2i.DOWN
	bee7.move_t = 0.6
	bee7.pos = Vector2(5, 7.6)
	bee7.moving = true
	bee7.facing = Vector2i.DOWN
	b.player.reset_for_spawn(Vector2i(1, 1), 5.0)
	b.player.use_virtual_input = true
	var gm7 = root.get_node_or_null("GameManager")
	var lives7_before := int(gm7.get("lives"))
	_step(b, 0.12)
	h.expect(not bee7.dead, "Stationary-overlap bee displaced out of the block, not squished")
	h.expect_eq(bee7.cell, Vector2i(5, 7), "Overlapping bee shoved back to (5,7) before crossing the block")
	h.expect_eq(int(gm7.get("lives")), lives7_before, "Player unharmed (bee never flew through the block)")
	_free_board(b)

	# H) Angry bee sealed in a pocket chews the block directly in FRONT of it when
	# seeking a path out (leaving side blocks untouched).
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	var pocket_bee := _make_hostile_at(b, Vector2i(5, 8), 0.0)
	pocket_bee.facing = Vector2i.UP
	for pc in [Vector2i(5, 7), Vector2i(4, 8), Vector2i(6, 8), Vector2i(4, 9), Vector2i(6, 9), Vector2i(5, 10)]:
		b.block_system.spawn_block_at(pc, Block.Kind.BLOCK, false)
	pocket_bee.angry = true
	b.bees_angry = true
	b.bee_madness = 1
	var front_blk: Block = b.blocks[Vector2i(5, 7)]
	var side_blk: Block = b.blocks[Vector2i(4, 8)]
	b.player.reset_for_spawn(Vector2i(1, 1), 5.0)
	_step(b, 0.35)
	h.expect_near(front_blk.damage, 0.25, 0.0001, "Pocket angry bee chews the front block (0.25 per bite seeking a path out)")
	h.expect_near(side_blk.damage, 0.0, 0.0001, "Pocket angry bee leaves side blocks untouched")
	_step(b, 0.55)
	h.expect_near(front_blk.damage, 0.5, 0.0001, "Pocket bee keeps chewing the SAME front block (second bite after cooldown, stays facing it)")
	_free_board(b)

	# I) At MAX madness an angry chaser chews through the block between it and the
	# player even when a detour around exists (guaranteed, no probability roll).
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	for bx in range(3, 14):
		b.block_system.spawn_block_at(Vector2i(bx, 6), Block.Kind.BLOCK, false)
	var tunnel_bee := _make_hostile_at(b, Vector2i(7, 7), 0.0)
	tunnel_bee.fsm.transition_to(&"chase")
	tunnel_bee.facing = Vector2i.UP
	tunnel_bee.angry = true
	b.bees_angry = true
	b.bee_madness = GameTuning.BEE_MAX_MADNESS
	b.player.reset_for_spawn(Vector2i(7, 4), 5.0)
	var tunnel_blk: Block = b.blocks[Vector2i(7, 6)]
	_step(b, 0.35)
	h.expect_near(tunnel_blk.damage, 0.25, 0.0001, "Max-madness chaser chews through the block between it and the player (chew route saves 10 cells vs detour)")
	_free_board(b)

	# J) At MAX madness a chaser TURNS to face the player when a block lies that
	# way, then chews straight through it (no sideways bonking).
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	for bx in range(3, 14):
		b.block_system.spawn_block_at(Vector2i(bx, 6), Block.Kind.BLOCK, false)
	var turn_bee := _make_hostile_at(b, Vector2i(7, 7), 0.0)
	turn_bee.fsm.transition_to(&"chase")
	turn_bee.facing = Vector2i.RIGHT  # facing AWAY from the player (who is north)
	turn_bee.angry = true
	turn_bee.chew_cooldown = 0.0
	b.bees_angry = true
	b.bee_madness = GameTuning.BEE_MAX_MADNESS
	b.player.reset_for_spawn(Vector2i(7, 4), 5.0)
	var turn_blk: Block = b.blocks[Vector2i(7, 6)]
	_step(b, 0.01)  # exactly one tick: turn-to-player + first chew, before it moves off again
	h.expect_eq(turn_bee.facing, Vector2i.UP, "Max-madness chaser turns to face the player (north)")
	h.expect_near(turn_blk.damage, 0.25, 0.0001, "Max-madness chaser chews the block now directly in front (toward player)")
	_free_board(b)

	# K) Below-max turn chance: a chaser facing AWAY with a block toward the player
	# turns to face it on a successful madness-scaled roll, then chews it.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	for bx in range(3, 14):
		b.block_system.spawn_block_at(Vector2i(bx, 6), Block.Kind.BLOCK, false)
	var turn_bee2 := _make_hostile_at(b, Vector2i(7, 7), 0.0)
	turn_bee2.fsm.transition_to(&"chase")
	turn_bee2.facing = Vector2i.RIGHT
	turn_bee2.angry = true
	turn_bee2.chew_cooldown = 0.0
	b.bees_angry = true
	b.bee_madness = 2  # turn chance = 2 * 0.2 = 0.4 (seeded roll below succeeds)
	b.player.reset_for_spawn(Vector2i(7, 4), 5.0)
	var seed_try_k := 1
	var probe_k := RandomNumberGenerator.new()
	while true:
		probe_k.seed = seed_try_k
		if probe_k.randf() < 0.4:
			break
		seed_try_k += 1
	b.rng.seed = seed_try_k
	var turn_blk2: Block = b.blocks[Vector2i(7, 6)]
	_step(b, 0.01)  # exactly one tick: turn roll + first chew bite
	h.expect_eq(turn_bee2.facing, Vector2i.UP, "Below-max chaser turns toward player on successful madness-scaled roll")
	h.expect_near(turn_blk2.damage, 0.25, 0.0001, "Turned chaser chews the block now directly in front")
	_free_board(b)

	# K2) Angry chaser does NOT chew when the open detour is almost as short:
	# single block at (7,6), bee (7,7), player (7,4): open route 5 cells,
	# chewing route 3 cells -> saving 2 < CHEW_SHORTCUT_MIN_SAVING_CELLS (4).
	b = _spawn_board(_make_config(rows, {"initial_enemies": 0, "enemy_count": 2, "min_blocks": 0, "dig_blocks_when_trapped": false, "unstuck_timeout": 30.0}))
	b.pending_spawn_budget = 2
	b.block_system.spawn_block_at(Vector2i(7, 6), Block.Kind.BLOCK, false)
	var shortcut_bee := _make_hostile_at(b, Vector2i(7, 7), 0.0)
	shortcut_bee.fsm.transition_to(&"chase")
	shortcut_bee.facing = Vector2i.UP
	shortcut_bee.angry = true
	shortcut_bee.chew_cooldown = 0.0
	b.bees_angry = true
	b.bee_madness = GameTuning.BEE_MAX_MADNESS
	b.player.reset_for_spawn(Vector2i(7, 4), 5.0)
	var shortcut_blk: Block = b.blocks[Vector2i(7, 6)]
	var shortcut_start_pos: Vector2 = shortcut_bee.pos
	_step(b, 0.35)
	h.expect_near(shortcut_blk.damage, 0.0, 0.0001, "Angry chaser does not chew when chewing saves only 2 cells vs the open detour (5 vs 3)")
	h.expect(shortcut_bee.pos.distance_to(shortcut_start_pos) > 0.05 or shortcut_bee.cell != Vector2i(7, 7), "Angry chaser takes the open detour instead of chewing")
	_free_board(b)

	# L) Level load resets shared hive anger/madness: the opening wave of the new
	# level spawns calm even when the previous level ended angry on this board.
	b = _spawn_board(_make_config(rows, {"initial_enemies": 1, "enemy_count": 3, "min_blocks": 0}))
	b.pending_spawn_budget = 2
	var anger_bee := _make_hostile_at(b, Vector2i(5, 3), 0.0)
	b.anger_enemy(anger_bee, "test")
	h.expect(b.bees_angry and anger_bee.angry, "Setup: hive angry before level reload")
	b.load_round(LevelCatalog.get_round_config(2))
	h.expect(not b.bees_angry and b.bee_madness == 0, "Level load resets hive anger + madness")
	var any_angry := false
	for e in b.enemies:
		if e.angry:
			any_angry = true
	h.expect(not any_angry, "Initial wave of new level spawns calm (no stale anger carried over)")
	_free_board(b)

	# M) Regression: Round 2's top-row pocket is reachable only through hatch
	# blocks; its bees must NOT falsely anger the hive ~3s into the level.
	b = _spawn_board(LevelCatalog.get_round_config(2))
	b.player.use_virtual_input = true
	_step(b, 3.5)
	h.expect(not b.bees_angry and b.bee_madness == 0, "Round 2 opening: hatch-pocket bees do not falsely anger (hatch-aware path check)")
	_free_board(b)


func cfg_combo(b: GridBoard) -> int:
	return b.config.get_combo_points(1)
