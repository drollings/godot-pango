extends SceneTree

## Headless verification: player grid movement/buffering/auto-shove, spawn grace,
## life loss/respawn/game-over persistence, enemy FSM states, vibration stun,
## hatching reinforcements & fallbacks, and trapped-enemy anti-softlock escapes.

const Harness := preload("res://tools/test_harness.gd")
const GameplayCases := preload("res://tools/gameplay_calibration_cases.gd")
var h = Harness.new()
var _live_boards: Array[GridBoard] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY AI & PROGRESSION ===")
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("effects_enabled", false)
	var gm = root.get_node_or_null("GameManager")
	if gm != null:
		gm.set("stun_enabled_global", true)

	_test_player_movement_and_buffering()
	_test_spawn_grace_invulnerability()
	_test_player_hit_respawn_and_gameover()
	_test_enemy_fsm_and_reinforcements()
	_test_enemy_fsm_state_synchronization()
	_test_hatching_block_burst_and_destroyed_hatches()
	_test_trapped_enemy_escape()
	_test_speed_progression()
	_test_directional_views()
	_test_slow_push_vs_peck()
	_test_observed_chew_subset()

	h.restore_user_files()
	for b in _live_boards.duplicate():
		_free_board(b)
	_live_boards.clear()
	if gm != null:
		gm.call("reset_game")
	quit(h.report("VERIFY AI & PROGRESSION"))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


func _make_config(cells: Dictionary, extra: Dictionary = {}) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = int(extra.get("round_number", 1))
	cfg.display_name = "AI Test"
	cfg.seed = int(extra.get("seed", 4242))
	cfg.layout = Harness.make_layout(15, 17, cells)
	cfg.enemy_count = int(extra.get("enemy_count", 2))
	cfg.initial_enemies = int(extra.get("initial_enemies", 1))
	cfg.max_active_enemies = int(extra.get("max_active_enemies", 4))
	cfg.player_speed = float(extra.get("player_speed", 7.6))
	cfg.enemy_speed = float(extra.get("enemy_speed", 3.0))
	for k in extra:
		if k in cfg:
			cfg.set(k, extra[k])
	return cfg


func _spawn_board(cfg: LevelConfig) -> GridBoard:
	var gm = root.get_node_or_null("GameManager")
	if gm != null:
		gm.call("reset_game")
		gm.call("start_playing")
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


func _step(board: GridBoard, seconds: float) -> void:
	board.step_ticks(int(round(seconds * 120.0)))


func _make_hostile(board: GridBoard, p: Vector2i) -> Enemy:
	var e: Enemy = board.factory.spawn_enemy(board, board.state, p, 0.05, null)
	e.telegraph_duration = 0.05
	e.telegraph_total = 0.05
	e.complete_spawn()
	e.fsm.transition_to(&"patrol")
	e.cell = p
	e.pos = Vector2(p)
	e.from_cell = p
	e.to_cell = p
	e.moving = false
	e.move_t = 0.0
	return e


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------


func _test_player_movement_and_buffering() -> void:
	print("-- Player grid movement, alignment, buffering, reversal & auto-shove --")
	var cfg := _make_config(
		{
			Vector2i(7, 10): "P",
			Vector2i(4, 10): "X",
			Vector2i(12, 1): "E",
		},
		{"initial_enemies": 1, "enemy_count": 2, "player_speed": 8.0, "spawn_invuln_duration": 5.0, "min_blocks": 0, "enemy_spawn_cells": [Vector2i(12, 1)]}
	)
	var b := _spawn_board(cfg)
	var p: Player = b.player

	# Move right along row 10 for 0.4s at 8 cells/s -> ~3.2 cells from x=7 to ~10.2.
	p.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.4)
	var exp_x := 7.0 + cfg.get_player_speed() * 0.4
	h.expect(absf(p.pos.x - exp_x) < 0.05, "Player moves at 60%% round-1 pace (expected x=%.3f, got %.3f)" % [exp_x, p.pos.x])
	h.expect(absf(p.pos.y - 10.0) < 0.0001, "Player stays lane-aligned at y=10.0")

	# Release -> comes to rest on exact integer tile center.
	p.set_virtual_held(Vector2i.ZERO)
	_step(b, 0.3)
	h.expect(not p.moving, "Player stops at tile center after releasing input")
	h.expect(absf(p.pos.x - roundf(p.pos.x)) < 0.0001, "Stopped pos.x is exact integer")

	# Mid-step reversal continuity (no teleport).
	p.set_virtual_held(Vector2i.LEFT)
	_step(b, 0.04)
	var before_rev: Vector2 = p.pos
	p.set_virtual_held(Vector2i.RIGHT)
	b.step_ticks(1)
	var after_rev: Vector2 = p.pos
	h.expect(Vector2(before_rev).distance_to(after_rev) < 0.2, "Reversal does not teleport player (delta=%.3f cells)" % Vector2(before_rev).distance_to(after_rev))
	p.set_virtual_held(Vector2i.ZERO)
	_step(b, 0.3)

	# Walking into block pushes slowly (never launches); peck action launches flying.
	p.reset_for_spawn(Vector2i(3, 10), 5.0)
	p.use_virtual_input = true
	p.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.15)
	h.expect(b.sliding_blocks.is_empty(), "Holding movement into block does NOT peck it flying (slow push mode)")
	h.expect(p.pos.x > 3.0 and p.pos.x < 3.6, "Player moving slowly forward behind block while pushing (x=%.3f)" % p.pos.x)
	p.set_virtual_held(Vector2i.ZERO)
	_step(b, 0.5)
	# Re-align adjacent to block for peck test.
	var target_blk_c := Vector2i(4, 10)
	for k in b.blocks.keys():
		var ci: Vector2i = k
		if ci.y == 10 and ci.x >= 4 and b.is_walkable_for_player(ci - Vector2i.RIGHT):
			target_blk_c = ci
			break
	p.reset_for_spawn(target_blk_c - Vector2i.RIGHT, 5.0)
	p.use_virtual_input = true
	p.set_virtual_held(Vector2i.RIGHT)
	_step(b, 0.05)
	p.set_virtual_held(Vector2i.ZERO)
	p.trigger_virtual_peck(Vector2i.RIGHT)
	_step(b, 0.05)
	h.expect(not b.has_block_at(target_blk_c) and b.sliding_blocks.size() > 0, "Peck action sends adjacent block flying into slide")

	# Wall collision clamps cleanly to (1,10) — never enters WALL.
	p.reset_for_spawn(Vector2i(2, 10), 5.0)
	p.use_virtual_input = true
	p.set_virtual_held(Vector2i.LEFT)
	_step(b, 1.0)
	h.expect_eq(p.cell, Vector2i(1, 10), "Player stopped against left WALL at cell (1,10)")
	h.expect(absf(p.pos.x - 1.0) < 0.0001 and absf(p.pos.y - 10.0) < 0.0001, "Player exact on (1,10) center")

	# Buffered perpendicular corner turn: walk UP from (7,10), buffer RIGHT mid-corridor -> turns at tile center.
	b.load_round(_make_config({Vector2i(7, 10): "P", Vector2i(12, 1): "E"}, {"initial_enemies": 1, "enemy_count": 2, "player_speed": 8.0, "min_blocks": 0, "enemy_spawn_cells": [Vector2i(12, 1)]}))
	p = b.player
	p.use_virtual_input = true
	p.set_virtual_held(Vector2i.UP)
	_step(b, 0.09)
	p.set_virtual_held(Vector2i.RIGHT)  # buffered while mid-cell!
	_step(b, 0.8)
	h.expect(p.pos.x > 7.5, "Buffered perpendicular turn executed along new row (pos.x=%.2f)" % p.pos.x)
	h.expect(absf(p.pos.y - roundf(p.pos.y)) < 0.0001, "Turned player stays aligned on integer row y=%.2f" % p.pos.y)
	_free_board(b)


func _test_spawn_grace_invulnerability() -> void:
	print("-- Post-spawn invulnerability grace --")
	var gm = root.get_node_or_null("GameManager")
	var cfg := _make_config(
		{
			Vector2i(7, 13): "P",
			Vector2i(7, 6): "E",
		},
		{"initial_enemies": 1, "enemy_count": 1, "spawn_invuln_duration": 2.5, "enemy_spawn_cells": [Vector2i(7, 6)]}
	)
	var b := _spawn_board(cfg)
	h.expect(b.player.invuln_timer > 2.0, "Player spawned with >2s grace timer")
	var _e := _make_hostile(b, Vector2i(7, 13))  # hostile critter directly on top of player
	var lives0 := int(gm.get("lives"))
	_step(b, 1.0)  # within spawn grace window
	h.expect_eq(int(gm.get("lives")), lives0, "Enemy contact during spawn grace costs 0 lives")
	h.expect(not b.player_dying, "Player did not enter dying state during grace")
	_free_board(b)


func _test_player_hit_respawn_and_gameover() -> void:
	print("-- Player hit freeze, life loss, respawn, game over & high score persistence --")
	var gm = root.get_node_or_null("GameManager")
	var cfg := _make_config(
		{
			Vector2i(7, 13): "P",
			Vector2i(7, 2): "E",
		},
		{"initial_enemies": 1, "enemy_count": 1, "spawn_invuln_duration": 0.05, "enemy_spawn_cells": [Vector2i(7, 2)]}
	)
	var b := _spawn_board(cfg)
	b.player.invuln_timer = 0.0
	gm.set("score", 4321)  # ensure high score exceeds previous runs' baseline for save test
	gm.set("high_score", 100)
	gm.set("lives", 2)
	var e := _make_hostile(b, Vector2i(7, 13))

	# Put enemy in contact and tick.
	_step(b, 0.05)
	h.expect(b.player_dying, "Vulnerable player contact triggered player_dying freeze")
	h.expect_eq(int(gm.get("lives")), 1, "Exactly 1 life lost on hit (2 -> 1)")

	# Continue ticking with enemy sitting on corpse spot -> no double life loss.
	if is_instance_valid(e) and not e.dead:
		e.cell = b.player.cell
		e.pos = Vector2(b.player.cell)
	_step(b, 0.4)
	h.expect_eq(int(gm.get("lives")), 1, "No double life deduction during death freeze")

	# Finish respawn delay (bounce + fade) — restore normal grace duration on config before respawn.
	b.config.spawn_invuln_duration = 2.6
	_step(b, GameTuning.RESPAWN_DELAY)
	h.expect(not b.player_dying, "Player finished death freeze and respawned")
	h.expect(b.player.invuln_timer > 1.5, "Respawned player granted spawn grace invulnerability (t=%.2f)" % b.player.invuln_timer)
	h.expect(Vector2(b.player.pos).distance_to(Vector2(b.player_spawn)) < 1.5, "Player respawned at safe spawn point")
	h.expect(b.round_time >= 0.4, "Losing a life does not reset the par bonus clock (time=%.3f)" % b.round_time)
	h.expect(b.anger_roll_clock < 0.5, "Losing a life resets the anger-roll clock (%.3f)" % b.anger_roll_clock)

	# Force second fatal hit -> game over at 0 lives & config-JSON persistence.
	b.player.invuln_timer = 0.0
	var killer := _make_hostile(b, b.player.get_reference_cell())
	killer.pos = Vector2(b.player.pos)
	_step(b, GameTuning.RESPAWN_DELAY + 0.2)
	h.expect_eq(int(gm.get("lives")), 0, "Fatal hit at 1 life drops lives to 0")
	h.expect_eq(gm.get("game_state"), &"game_over", "GameManager state transitioned to game_over")
	h.expect(b.game_over_active, "Board marked game_over_active (halts further sim)")
	h.expect(b.round_over == false, "Round did not falsely clear on game over")
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var cfg_path := str(gm_script.call("get_keybindings_config_path"))
	h.expect(FileAccess.file_exists(cfg_path), "High score written to OS config JSON (godot-pango/config.json)")
	var parsed_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	var settings_cfg: Dictionary = ((parsed_cfg as Dictionary).get("settings", {}) as Dictionary) if parsed_cfg is Dictionary else {}
	h.expect_eq(int(settings_cfg.get("high_score", 0)), int(gm.get("high_score")), "Persisted settings.high_score in config JSON matches GameManager.high_score")

	# High score reload round-trip on GameManager.
	var disk_hs := int(gm.get("high_score"))
	gm.set("high_score", 0)
	gm.call("load_game")
	h.expect_eq(int(gm.get("high_score")), disk_hs, "GameManager.load_game restores high score from disk")
	_free_board(b)


func _test_enemy_fsm_and_reinforcements() -> void:
	print("-- Enemy FSM states, hatching telegraph -> hostile, max_active cap --")
	var cells := {
		Vector2i(1, 1): "H",
		Vector2i(13, 1): "H",
		Vector2i(1, 15): "H",
		Vector2i(13, 15): "H",
		Vector2i(7, 13): "P",
		Vector2i(2, 4): "E",
		Vector2i(12, 4): "E",
		Vector2i(7, 2): "E",
	}
	var cfg := _make_config(
		cells,
		{
			"enemy_count": 7,
			"initial_enemies": 3,
			"max_active_enemies": 4,
			"spawn_telegraph_duration": 0.9,
			"hatch_interval": 1.0,
			"hatch_after_crush_delay": 0.5,
			"stun_enabled": false,
		}
	)
	var b := _spawn_board(cfg)
	h.expect_eq(b.enemies_remaining(), 7, "Initial enemies_remaining() == quota 7")
	h.expect_eq(b.enemies.size(), 3, "3 initial enemies telegraphing on board")
	h.expect_eq(b.pending_spawn_budget, 4, "4 reserves remain in spawn budget")
	for e in b.enemies:
		h.expect_eq(e.state, Enemy.State.SPAWNING, "Initial enemy starts in SPAWNING state")

	# Max active cap must never be exceeded while reserves hatch over time.
	var max_seen := 0
	for i in range(int(12.0 * 60.0)):
		b.step_ticks(2)  # advance 2 fixed ticks per sample (60Hz sampling)
		max_seen = maxi(max_seen, b.director._active_enemy_count())
	h.expect(max_seen <= cfg.max_active_enemies, "Simultaneous active+telegraphing enemies never exceeded max_active_enemies (%d <= %d)" % [max_seen, cfg.max_active_enemies])
	h.expect_eq(b.enemies_remaining(), 7, "No kills yet -> enemies_remaining still 7 (invariant preserved)")

	# Verify at least one enemy transitioned out of SPAWNING into PATROL/CHASE and moved.
	var left_spawn := 0
	var states_seen := {}
	for e in b.enemies:
		states_seen[e.state] = true
		if e.state == Enemy.State.PATROL or e.state == Enemy.State.CHASE:
			left_spawn += 1
	h.expect(left_spawn >= 2, "Enemies hatched out of SPAWNING into PATROL/CHASE (%d)" % left_spawn)
	h.expect(not states_seen.has(Enemy.State.SPAWNING) or b.pending_spawn_budget < 4, "FSM progressed from initial spawn telegraphs")

	# Reinforcement quota accounting when crushing enemies.
	var before_rem := b.enemies_remaining()
	var victim: Enemy = b.enemies[0]
	if victim.state == Enemy.State.SPAWNING:
		# Only crush non-spawning via crush API; else call complete_spawn first on a test basis.
		victim.complete_spawn()
		victim.fsm.transition_to(&"patrol")
	var gm_node := root.get_node_or_null("GameManager")
	var pts_before := int(gm_node.get("score")) if gm_node != null else 0
	if victim.crush():
		b.combat_system._eliminate_enemy(victim, 1, null)
	h.expect_eq(b.enemies_remaining(), before_rem - 1, "Eliminating 1 enemy reduces enemies_remaining by exactly 1")
	h.expect(gm_node != null and int(gm_node.get("score")) > pts_before, "Eliminating enemy awarded score")
	_free_board(b)


func _test_enemy_fsm_state_synchronization() -> void:
	print("-- Enemy FSM state synchronization and signal timing --")
	var cfg := _make_config(
		{Vector2i(7, 12): "P", Vector2i(3, 3): "E"},
		{"initial_enemies": 1, "enemy_count": 1, "spawn_telegraph_duration": 1.0, "min_blocks": 0}
	)
	var b := _spawn_board(cfg)
	var e: Enemy = b.enemies[0]
	h.expect_eq(e.state, Enemy.State.SPAWNING, "Enemy setup bootstraps SPAWNING state")
	h.expect_eq(e.fsm.current_key, &"spawning", "Enemy setup FSM key is spawning")
	var transitions: Array[int] = [0]
	e.fsm.state_changed.connect(func(_s: State) -> void: transitions[0] += 1)
	e.complete_spawn()
	h.expect_eq(transitions[0], 0, "complete_spawn alone emits no FSM transition signal")
	h.expect_eq(e.state, Enemy.State.SPAWNING, "complete_spawn keeps SPAWNING state until FSM transitions")
	h.expect(e.fsm.try_transition_to(&"patrol"), "Enemy FSM accepts patrol transition")
	h.expect_eq(transitions[0], 1, "Patrol transition emits exactly one state_changed")
	h.expect_eq(e.state, Enemy.State.PATROL, "Signal handler updates Enemy.state to PATROL")
	h.expect_eq(e.state, AIStates.enum_for(e.fsm.current_key), "Enemy.state matches FSM current key after transition")
	h.expect(e.apply_stun(1.0, true), "Stun transitions enemy into STUNNED")
	h.expect_eq(transitions[0], 2, "Stun transition emits exactly one state_changed")
	h.expect_eq(e.state, Enemy.State.STUNNED, "Signal handler updates Enemy.state to STUNNED")
	h.expect(e.apply_stun(1.0, true), "Repeated stun restarts STUNNED state")
	h.expect_eq(transitions[0], 3, "Stun restart emits exactly one state_changed")
	h.expect_eq(e.state, Enemy.State.STUNNED, "Repeated stun keeps state synchronized")
	e.fsm.transition_to(&"patrol")
	h.expect_eq(transitions[0], 4, "Exit from stun emits exactly one state_changed")
	e.reset_to_spawn(Vector2i(4, 4), 0.5)
	h.expect_eq(transitions[0], 5, "reset_to_spawn transition emits exactly one state_changed")
	h.expect_eq(e.state, Enemy.State.SPAWNING, "reset_to_spawn syncs Enemy.state to SPAWNING")
	h.expect_eq(e.state, AIStates.enum_for(e.fsm.current_key), "Enemy.state matches FSM after reset")
	e.reset_to_spawn(Vector2i(5, 5), 0.5)
	h.expect_eq(transitions[0], 6, "reset_to_spawn restart emits exactly one state_changed")
	h.expect_eq(e.state, Enemy.State.SPAWNING, "reset_to_spawn restart keeps SPAWNING synchronized")
	h.expect_eq(e.cell, Vector2i(5, 5), "reset_to_spawn resets mover cell")
	_free_board(b)


func _test_hatching_block_burst_and_destroyed_hatches() -> void:
	print("-- Hatching from H BLOCK telegraphs, bursts block & fallback pads when H gone --")
	var cells := {
		Vector2i(3, 3): "H",
		Vector2i(11, 3): "H",
		Vector2i(7, 13): "P",
	}
	# Only 2 H blocks; put initial spawns on E-less open cells via fallback -> use initial_enemies=1, enemy_count=4
	var cfg := _make_config(
		cells,
		{
			"enemy_count": 4,
			"initial_enemies": 1,
			"max_active_enemies": 4,
			"spawn_telegraph_duration": 0.8,
			"hatch_interval": 99.0,
			"min_blocks": 0,
		}
	)
	# Make sure initial spawn isn't on an H block so H blocks stay available for explicit reinforcement tests.
	cfg.enemy_spawn_cells = [Vector2i(7, 2)]
	cfg.layout = (
		Harness
		. make_layout(
			15,
			17,
			{
				Vector2i(3, 3): "H",
				Vector2i(11, 3): "H",
				Vector2i(7, 13): "P",
				Vector2i(7, 2): "E",
			}
		)
	)
	var b := _spawn_board(cfg)
	# Drain initial telegraph.
	_step(b, 1.0)
	h.expect_eq(b.pending_spawn_budget, 3, "3 reinforcement reserves pending")

	# Trigger reinforcement explicitly -> should pick one of the H blocks (Stage A).
	var ok_start: bool = b.start_reinforcement_now()
	h.expect(ok_start, "start_reinforcement_now() succeeded")
	h.expect_eq(b.enemies_remaining(), 4, "Starting hatch telegraph does not change total enemies_remaining()")
	var hatch_enemy: Enemy = b.enemies[b.enemies.size() - 1]
	h.expect_eq(hatch_enemy.state, Enemy.State.SPAWNING, "Reinforcement telegraphs in SPAWNING state")
	h.expect(hatch_enemy.origin_block != null and is_instance_valid(hatch_enemy.origin_block), "Reinforcement hatches from a designated BLOCK")
	var hblk: Block = hatch_enemy.origin_block
	h.expect(hblk.hatch_locked, "Hatch source block is hatch_locked during telegraph")
	var hcell: Vector2i = hatch_enemy.cell
	_step(b, 0.4)
	h.expect(hblk.hatch_progress > 0.1, "Block crack telegraph progress increases during hatching")
	_step(b, 0.6)
	h.expect(not b.has_block_at(hcell), "Hatch source BLOCK burst open (shattered) on hatch completion")
	h.expect(hatch_enemy.state in [Enemy.State.PATROL, Enemy.State.CHASE], "Hatched enemy is now hostile (PATROL or CHASE)")

	# Destroy remaining H BLOCKs manually — reinforcements must still spawn on fallback pads!
	for hc in b.hatch_cells:
		if b.has_block_at(hc):
			b.shatter_block_at(hc, "backed_crush")
	h.expect_eq(b.pending_spawn_budget, 2, "2 reserves still pending after destroying H blocks")
	var ok_fb: bool = b.start_reinforcement_now()
	h.expect(ok_fb, "Reinforcement still spawns after all H blocks destroyed (pad fallback)")
	var fb_e: Enemy = b.enemies[b.enemies.size() - 1]
	h.expect(b.can_enemy_enter(fb_e.cell) or b.blocks.has(fb_e.cell) == false, "Fallback hatch cell is clear for enemy emergence")
	_step(b, cfg.spawn_telegraph_duration + 0.2)
	h.expect(b.can_enemy_enter(fb_e.cell) or Vector2(fb_e.pos).distance_to(Vector2(fb_e.cell)) < 1.1, "Fallback hatched enemy occupies valid open cell without overlap")
	_free_board(b)


func _test_trapped_enemy_escape() -> void:
	print("-- Anti-softlock: trapped enemies dig through BLOCKs or relocate --")
	# Case A: pocket surrounded by 4 BLOCKs.
	var base_cfg := _make_config(
		{
			Vector2i(6, 8): "X",
			Vector2i(8, 8): "X",
			Vector2i(7, 7): "X",
			Vector2i(7, 9): "X",
			Vector2i(1, 14): "P",
			Vector2i(12, 14): "E",
		},
		{"initial_enemies": 0, "enemy_count": 1, "dig_blocks_when_trapped": true, "min_blocks": 0}
	)
	var b := _spawn_board(base_cfg)
	b.pending_spawn_budget = 0
	# Surround pocket at (7,8) with fresh X blocks (in case layout already placed them).
	for c in [Vector2i(6, 8), Vector2i(8, 8), Vector2i(7, 7), Vector2i(7, 9)]:
		if not b.has_block_at(c):
			b.block_system.spawn_block_at(c, Block.Kind.BLOCK, false)
	var trapped_e := _make_hostile(b, Vector2i(7, 8))
	# Force clear initial open check
	h.expect_eq(b.get_open_enemy_dirs(Vector2i(7, 8)).size(), 0, "Test enemy starts completely boxed in by 4 BLOCKs")

	# Step until escape (dig delay 1.35 + telegraph 0.75 + walk ~0.4 => ~3s max).
	var escaped := false
	for i in range(60):
		b.step_ticks(10)  # 1/12 s chunks
		if Vector2(trapped_e.pos).distance_to(Vector2(7, 8)) > 0.8:
			escaped = true
			break
	h.expect(escaped, "Boxed-in enemy dug through ice and escaped pocket within 5 seconds")
	h.expect(is_instance_valid(trapped_e) and not trapped_e.dead, "Escaped enemy alive (not killed by player)")
	_free_board(b)

	# Case B: enclosed by 3 diamonds + border WALL (levels never hold >3 diamonds)
	# with digging unavailable (diamonds are never dig targets) -> relocate failsafe.
	var cells_b := {
		Vector2i(2, 8): "D",
		Vector2i(1, 7): "D",
		Vector2i(1, 9): "D",
		Vector2i(7, 14): "P",
		Vector2i(12, 14): "E",
	}
	var cfg_b := _make_config(
		cells_b,
		{
			"initial_enemies": 0,
			"enemy_count": 1,
			"diamond_behavior": LevelConfig.DiamondBehavior.INDESTRUCTIBLE_ANCHORED,
			"dig_blocks_when_trapped": true,
			"unstuck_timeout": 2.0,
			"min_blocks": 0,
		}
	)
	b = _spawn_board(cfg_b)
	b.pending_spawn_budget = 0
	var trapped_b := _make_hostile(b, Vector2i(1, 8))
	h.expect_eq(b.get_open_enemy_dirs(Vector2i(1, 8)).size(), 0, "Enemy enclosed by 3 diamonds + border WALL (max 3 diamonds per level)")
	_step(b, 4.0)  # unstuck_timeout 2.0s triggers relocate + brief arrival stun
	h.expect(Vector2(trapped_b.pos).distance_to(Vector2(1, 8)) > 2.5, "Relocate failsafe moved boxed-in enemy out of diamond cage (dist=%.2f)" % Vector2(trapped_b.pos).distance_to(Vector2(1, 8)))
	h.expect(b.can_enemy_enter(trapped_b.cell) or trapped_b.cell != Vector2i(7, 8), "Relocated enemy landed in arena interior")
	_free_board(b)


func _test_speed_progression() -> void:
	print("-- Round progression & enemy speed scaling --")
	var s1: float = LevelCatalog.get_round_config(1).enemy_speed
	var s5: float = LevelCatalog.get_round_config(5).enemy_speed
	var s10: float = LevelCatalog.get_round_config(10).enemy_speed
	h.expect(s1 < s5 and s5 < s10, "Enemy speeds scale upward across handcrafted rounds (%.2f < %.2f < %.2f)" % [s1, s5, s10])
	h.expect(GameTuning.ENEMY_SPEED_PER_ROUND > 0.0, "GameTuning.ENDLESS speed per round constant positive")


func _test_directional_views() -> void:
	print("-- Oblique sprite view selection (side / towards camera / away from camera) --")
	var cfg := _make_config({Vector2i(7, 8): "P"}, {"initial_enemies": 0, "enemy_count": 1, "spawn_invuln_duration": 5.0})
	var b := _spawn_board(cfg)
	var p: Player = b.player
	# Pure facing mapping checks on Player and Bee.
	var cases := [
		[Vector2i.LEFT, Player.View.SIDE],
		[Vector2i.RIGHT, Player.View.SIDE],
		[Vector2i.DOWN, Player.View.FRONT],
		[Vector2i.UP, Player.View.BACK],
	]
	for c in cases:
		p.facing = c[0] as Vector2i
		h.expect_eq(p.get_view_mode(), int(c[1]), "Player facing %s uses view %s" % [str(c[0]), Player.View.keys()[int(c[1])]])
	var e := _make_hostile(b, Vector2i(10, 8))
	for c in cases:
		e.facing = c[0] as Vector2i
		h.expect_eq(e.get_view_mode(), int(c[1]), "Bee facing %s uses view %s" % [str(c[0]), Enemy.View.keys()[int(c[1])]])

	# Actual movement-facing checks via input directions (view flips with movement direction).
	p.reset_for_spawn(Vector2i(7, 8), 5.0)
	p.use_virtual_input = true
	p.set_virtual_held(Vector2i.UP)
	_step(b, 0.1)
	h.expect_eq(p.get_view_mode(), Player.View.BACK, "Moving UP shows Pango's BACK (facing away)")
	p.set_virtual_held(Vector2i.DOWN)
	_step(b, 0.25)
	h.expect_eq(p.get_view_mode(), Player.View.FRONT, "Moving DOWN shows Pango's FRONT (facing towards us)")
	p.set_virtual_held(Vector2i.LEFT)
	_step(b, 0.25)
	h.expect_eq(p.get_view_mode(), Player.View.SIDE, "Moving LEFT shows SIDE profile view")
	h.expect_eq(p.facing, Vector2i.LEFT, "Left side view mirrors beak/eye to LEFT")
	_free_board(b)


func _test_slow_push_vs_peck() -> void:
	print("-- Slow push on walking into blocks vs kick flying launch --")
	var rows := PackedStringArray()
	for y in range(17):
		if y == 0 or y == 16:
			rows.append("###############")
		else:
			rows.append("#.............#")
	var cfg := _make_config({}, {"initial_enemies": 0, "enemy_count": 1, "player_speed": 8.0, "push_speed": 4.0, "spawn_invuln_duration": 5.0, "min_blocks": 0})
	cfg.layout = rows
	var b := _spawn_board(cfg)
	# Place player & block on a wide-open row (row 8).
	b.player.reset_for_spawn(Vector2i(2, 8), 5.0)
	b.block_system.spawn_block_at(Vector2i(3, 8), Block.Kind.BLOCK, false)
	b.pending_spawn_budget = 1
	var p := b.player
	h.expect(cfg.get_push_speed() < cfg.get_player_speed(), "Slow push speed is slower than walking speed (push=%.2f < walk=%.2f)" % [cfg.get_push_speed(), cfg.get_player_speed()])

	p.set_virtual_held(Vector2i.RIGHT)
	# Step 0.35s (partway through first pushed cell at R1 push speed = 4.0*0.6 = 2.4 cells/s).
	_step(b, 0.35)
	h.expect_eq(b.sliding_blocks.size(), 0, "Slow push does NOT launch block into fast sliding_blocks")
	h.expect_eq(b.pushed_blocks.size(), 1, "Block is actively tracked in pushed_blocks during slow push")
	var blk: Block = b.pushed_blocks[0]
	var expected_disp := cfg.get_push_speed() * 0.35
	h.expect(absf(float(blk.pos.x) - (3.0 + expected_disp)) < 0.03, "Block moved slowly by push_speed * dt (disp=%.3f vs exp %.3f)" % [blk.pos.x - 3.0, expected_disp])
	h.expect(absf(Vector2(p.pos).distance_to(Vector2(blk.pos)) - 1.0) < 0.03, "Player follows exactly 1 tile behind pushed block during slow push")

	# Release input -> push finishes its current cell and stops cleanly on grid centers 1 cell apart.
	p.set_virtual_held(Vector2i.ZERO)
	_step(b, 0.6)
	h.expect_eq(b.pushed_blocks.size(), 0, "Slow push finished and block settled back into blocks map")
	h.expect(blk.state == Block.BlockState.STATIONARY and absf(blk.pos.x - roundf(blk.pos.x)) < 0.0001, "Slow-pushed block settled on exact integer cell (%s)" % str(blk.pos))
	h.expect_eq(blk.cell.x - p.cell.x, 1, "After slow push, player sits exactly 1 cell behind block (player %s, block %s)" % [str(p.cell), str(blk.cell)])

	# Peck the adjacent block -> sends it FLYING into sliding_blocks (faster than push).
	p.trigger_virtual_peck(Vector2i.RIGHT)
	_step(b, 0.03)
	h.expect(b.sliding_blocks.size() == 1, "Peck sends block flying into sliding_blocks")
	h.expect(p.peck_anim_timer > 0.0, "Peck sets peck_anim_timer for beak-peck animation")
	_step(b, 0.2)
	h.expect(p.peck_anim_timer < GameTuning.PECK_ANIM_DURATION, "Peck animation timer ticks down")
	_free_board(b)


func _test_observed_chew_subset() -> void:
	print("-- Observed angry-bee chew subset (independent labels) --")
	var subset: Array = GameplayCases.canonical_subset()
	h.expect_eq(subset.size(), 12, "Canonical chew subset has 6 positive + 6 negative cases")
	for case_def in subset as Array:
		var result: Dictionary = GameplayCases.run_observed_chew_case(case_def, 3.0)
		h.expect_eq(bool(result["actual_chew"]), bool(result["expected_chew"]), "Observed chew matches independent label for %s" % str(result["id"]))
		h.expect(not bool(result["dig_caused"]), "No dig-caused damage in %s" % str(result["id"]))
		h.expect(not bool(result["error"]), "Observed chew runner clean for %s" % str(result["id"]))
