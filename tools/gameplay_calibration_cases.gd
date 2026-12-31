extends RefCounted

## Observed-behavior calibration cases for angry-bee chewing. Ground-truth
## labels are computed from cloned wall/block masks with the independent
## oracle BFS (never by querying the enemy implementation), and positive
## outcomes are observed as real normalized damage on a live board.

const Oracle := preload("res://tools/simulation_oracle.gd")
const Fixture := preload("res://tools/board_test_fixture.gd")
const Harness := preload("res://tools/test_harness.gd")

const BOARD_W: int = 15
const BOARD_H: int = 17
const THRESHOLD: int = 4


static func _hash01(id: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(id.to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, 8).hex_to_int()


static func split_half(case_id: String) -> String:
	return "selection" if _hash01(case_id) % 2 == 0 else "held_out"


static func _cell(a: Array) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


static func _in_interior(c: Vector2i) -> bool:
	return c.x >= 1 and c.y >= 1 and c.x < BOARD_W - 1 and c.y < BOARD_H - 1


static func _masks_for(blocks: Array) -> Array:
	var walls := PackedByteArray()
	walls.resize(BOARD_W * BOARD_H)
	var block_mask := PackedByteArray()
	block_mask.resize(BOARD_W * BOARD_H)
	for x in range(BOARD_W):
		walls[x] = 1
		walls[(BOARD_H - 1) * BOARD_W + x] = 1
	for y in range(BOARD_H):
		walls[y * BOARD_W] = 1
		walls[y * BOARD_W + BOARD_W - 1] = 1
	for entry in blocks:
		var b: Array = entry
		var c := Vector2i(int(b[0]), int(b[1]))
		block_mask[c.y * BOARD_W + c.x] = 1
	return [walls, block_mask]


## Independent label from masks only. `trapped` mirrors the task rule
## (no open orthogonal neighbor, or player BFS cannot reach the bee cell);
## the shortcut saving uses dist(player->bee) - (2 + dist(player->beyond)).
static func independent_chew_label(case_def: Dictionary) -> Dictionary:
	var bee := _cell(case_def["bee"])
	var dir := _cell(case_def["dir"])
	var player := _cell(case_def["player"])
	var front: Vector2i = bee + dir
	var beyond: Vector2i = bee + dir * 2
	var blocks: Array = case_def["blocks"]
	var masks: Array = _masks_for(blocks)
	var walls: PackedByteArray = masks[0]
	var block_mask: PackedByteArray = masks[1]
	var empty_extra := PackedByteArray()
	empty_extra.resize(BOARD_W * BOARD_H)
	var open_dist: Dictionary = Oracle.reference_bfs_on_masks(BOARD_W, BOARD_H, walls, block_mask, empty_extra, player)
	var removed_mask := block_mask.duplicate()
	if _in_interior(front):
		removed_mask[front.y * BOARD_W + front.x] = 0
	var removed_dist: Dictionary = Oracle.reference_bfs_on_masks(BOARD_W, BOARD_H, walls, removed_mask, empty_extra, player)
	var has_open: bool = open_dist.has(bee)
	var has_beyond: bool = open_dist.has(beyond)
	var saving: int = -9999
	if has_open and has_beyond:
		saving = int(open_dist[bee]) - (2 + int(open_dist[beyond]))
	var removed_saving: int = -9999
	if removed_dist.has(bee) and has_open:
		removed_saving = int(open_dist[bee]) - int(removed_dist[bee])
	var open_neighbors: int = 0
	for d in GameTuning.DIRS:
		var nc: Vector2i = bee + d
		if _in_interior(nc) and block_mask[nc.y * BOARD_W + nc.x] == 0:
			open_neighbors += 1
	var trapped: bool = open_neighbors == 0 or not has_open
	var chewable: bool = true
	for entry in blocks:
		var b: Array = entry
		if Vector2i(int(b[0]), int(b[1])) == front and int(b[2]) != Block.Kind.BLOCK:
			chewable = false
	var expected: bool = chewable and (trapped or (has_open and has_beyond and saving >= GameTuning.CHEW_SHORTCUT_MIN_SAVING_CELLS))
	var has_label: bool = _in_interior(front) and _in_interior(beyond) and (trapped or (has_open and has_beyond))
	return {
		"has_label": has_label,
		"saving_cells": saving,
		"removed_saving_cells": removed_saving,
		"expected_chew": expected,
		"trapped": trapped,
		"chewable": chewable,
		"has_open_path": has_open,
	}


static func _barrier_case(id: String, group: String, bee_board: Vector2i, f: Vector2i, lneg: int, kpos: int, poff: int, pdist: int, durability: int, front_kind: int) -> Dictionary:
	var r := Vector2i(-f.y, f.x)
	var front: Vector2i = bee_board + f
	var beyond: Vector2i = bee_board + f * 2
	var player: Vector2i = beyond + f * pdist + r * poff
	var blocks: Array = []
	for i in range(lneg + 1):
		var c: Vector2i = front - r * i
		blocks.append([c.x, c.y, Block.Kind.BLOCK if i > 0 else front_kind])
	for i in range(1, kpos):
		var c2: Vector2i = front + r * i
		blocks.append([c2.x, c2.y, Block.Kind.BLOCK])
	return {
		"id": id,
		"group": group,
		"bee": [bee_board.x, bee_board.y],
		"dir": [f.x, f.y],
		"player": [player.x, player.y],
		"blocks": blocks,
		"durability": durability,
		"front_kind": front_kind,
	}


static func _all_candidates() -> Array:
	var out: Array = []
	var frames: Array = [
		[Vector2i(7, 11), Vector2i(0, -1)],
		[Vector2i(7, 5), Vector2i(0, 1)],
		[Vector2i(4, 8), Vector2i(1, 0)],
		[Vector2i(10, 8), Vector2i(-1, 0)],
	]
	var fi: int = 0
	for frame in frames:
		var bee_board: Vector2i = frame[0]
		var f: Vector2i = frame[1]
		for lneg in [0, 1, 2, 3, 5]:
			for kpos in [1, 2, 3, 4]:
				for poff in [0, 1, -1]:
					for pdist in [1, 2, 3]:
						for durability in [1, 2]:
							var cid := "barrier_f%d_l%d_k%d_o%d_p%d_d%d" % [fi, lneg, kpos, poff, pdist, durability]
							out.append(_barrier_case(cid, "chase_barrier", bee_board, f, lneg, kpos, poff, pdist, durability, Block.Kind.BLOCK))
		fi += 1
	# Diamond-front negatives reuse positive barrier geometry.
	for lneg in [1, 3]:
		for kpos in [2, 3, 4]:
			for poff in [0, 1]:
				for durability in [1, 2]:
					var cid2 := "diamond_f%d_l%d_k%d_o%d_d%d" % [fi, lneg, kpos, poff, durability]
					out.append(_barrier_case(cid2, "diamond_front", Vector2i(7, 11), Vector2i(0, -1), lneg, kpos, poff, 2, durability, Block.Kind.DIAMOND))
	# Trapped positives: sealed on all four sides.
	for bp in [Vector2i(2, 2), Vector2i(12, 2), Vector2i(2, 14), Vector2i(12, 14), Vector2i(7, 8)]:
		for di in range(4):
			for durability in [1, 2]:
				var f2: Vector2i = GameTuning.DIRS[di]
				var blocks3: Array = []
				for d in GameTuning.DIRS:
					var nc: Vector2i = bp + d
					blocks3.append([nc.x, nc.y, Block.Kind.BLOCK])
				var player3 := Vector2i(12, 14) if bp != Vector2i(12, 14) else Vector2i(2, 2)
				(
					out
					. append(
						{
							"id": "trapped_%d_%d_d%d_%d" % [bp.x, bp.y, di, durability],
							"group": "trapped",
							"bee": [bp.x, bp.y],
							"dir": [f2.x, f2.y],
							"player": [player3.x, player3.y],
							"blocks": blocks3,
							"durability": durability,
							"front_kind": Block.Kind.BLOCK,
						}
					)
				)
	# Pocket negatives: open exit remains, front block toward player side.
	for bp2 in [Vector2i(5, 5), Vector2i(9, 11), Vector2i(5, 11), Vector2i(9, 5)]:
		for di2 in range(4):
			for durability2 in [1, 2]:
				var f3: Vector2i = GameTuning.DIRS[di2]
				var side_a: Vector2i = Vector2i(-f3.y, f3.x)
				var blocks4: Array = []
				var fc: Vector2i = bp2 + f3
				blocks4.append([fc.x, fc.y, Block.Kind.BLOCK])
				var s1: Vector2i = bp2 + side_a
				var s2: Vector2i = bp2 - side_a
				blocks4.append([s1.x, s1.y, Block.Kind.BLOCK])
				blocks4.append([s2.x, s2.y, Block.Kind.BLOCK])
				var player4: Vector2i = bp2 - f3 * 3 + side_a * 4
				(
					out
					. append(
						{
							"id": "pocket_%d_%d_d%d_%d" % [bp2.x, bp2.y, di2, durability2],
							"group": "pocket_exit",
							"bee": [bp2.x, bp2.y],
							"dir": [f3.x, f3.y],
							"player": [player4.x, player4.y],
							"blocks": blocks4,
							"durability": durability2,
							"front_kind": Block.Kind.BLOCK,
						}
					)
				)
	return out


static func _take_quota(candidates: Array, quota: int) -> Array:
	var sorted_c: Array = candidates.duplicate()
	sorted_c.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _hash01(str(a["id"])) < _hash01(str(b["id"])))
	var picked: Array = []
	for i in range(mini(quota, sorted_c.size())):
		picked.append(sorted_c[i])
	return picked


## Deterministic stratified corpus (>= 240 cases) with independent labels.
static func case_definitions() -> Array:
	var labels: Dictionary = {}
	var neg: Array = []
	var pos: Array = []
	var diamond: Array = []
	var trapped: Array = []
	var pocket: Array = []
	for case_def in _all_candidates() as Array:
		var label: Dictionary = independent_chew_label(case_def)
		if not bool(label["has_label"]):
			continue
		var with_label: Dictionary = case_def.duplicate(true)
		with_label["label"] = label
		labels[str(with_label["id"])] = with_label
		var g: String = str(with_label["group"])
		if g == "diamond_front":
			diamond.append(with_label)
		elif g == "trapped":
			trapped.append(with_label)
		elif g == "pocket_exit":
			if not bool(label["expected_chew"]):
				pocket.append(with_label)
		elif bool(label["expected_chew"]):
			pos.append(with_label)
		else:
			neg.append(with_label)
	var corpus: Array = []
	corpus.append_array(_take_quota(neg, 100))
	corpus.append_array(_take_quota(pos, 100))
	corpus.append_array(_take_quota(diamond, 24))
	corpus.append_array(_take_quota(trapped, 24))
	corpus.append_array(_take_quota(pocket, 24))
	corpus.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	return corpus


static func canonical_subset() -> Array:
	var picked: Array = []
	for case_def in case_definitions() as Array:
		var label: Dictionary = case_def["label"]
		var g: String = str(case_def["group"])
		if g == "chase_barrier" and bool(label["expected_chew"]) and picked.count(null) >= 0 and _count_group(picked, "pos") < 6:
			picked.append(case_def)
		elif g == "chase_barrier" and not bool(label["expected_chew"]) and _count_group(picked, "neg") < 6:
			picked.append(case_def)
		if _count_group(picked, "pos") >= 6 and _count_group(picked, "neg") >= 6:
			break
	return picked


static func _count_group(arr: Array, which: String) -> int:
	var n: int = 0
	for case_def in arr as Array:
		var label: Dictionary = case_def["label"]
		if (which == "pos") == bool(label["expected_chew"]):
			n += 1
	return n


static func run_observed_chew_case(case_def: Dictionary, observation_seconds: float, inject_fault: String = "") -> Dictionary:
	var label: Dictionary = case_def.get("label", independent_chew_label(case_def))
	var bee := _cell(case_def["bee"])
	var dir := _cell(case_def["dir"])
	var player := _cell(case_def["player"])
	var front: Vector2i = bee + dir
	var fx = Fixture.new()
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "ChewProbe"
	cfg.seed = 777
	cfg.layout = Harness.make_layout(BOARD_W, BOARD_H, {player: "P"})
	cfg.enemy_count = 1
	cfg.initial_enemies = 0
	cfg.max_active_enemies = 1
	cfg.min_blocks = 0
	cfg.dig_blocks_when_trapped = false
	var board: GridBoard = fx.make_board(cfg)
	board.player.reset_for_spawn(player, 9999.0)
	var front_blk: Block = null
	for entry in case_def["blocks"] as Array:
		var b: Array = entry
		var c := Vector2i(int(b[0]), int(b[1]))
		var blk: Block = fx.spawn_block(c, int(b[2]), false)
		if c == front and blk != null:
			front_blk = blk
			blk.durability = float(int(case_def.get("durability", 1)))
	var initial_damage: float = front_blk.damage if front_blk != null else 0.0
	var e: Enemy = fx.spawn_enemy_with_budget(bee, 0.05, null)
	if e != null:
		e.complete_spawn()
		e.fsm.transition_to(&"chase")
		e.mover.reset(bee)
		e.cell = bee
		e.pos = Vector2(bee)
		e.facing = dir
		e.angry = true
		e.chew_cooldown = 0.0
		board.state.bees_angry = true
	var causes: Array[String] = []
	board.events.block_shattered.connect(func(_c: Vector2i, cause: String) -> void: causes.append(cause))
	var max_damage: float = initial_damage
	var first_chew_s: float = -1.0
	var total_ticks: int = int(round(observation_seconds * 120.0))
	for tick in range(total_ticks):
		board.step_ticks(1)
		if front_blk != null and is_instance_valid(front_blk):
			if front_blk.damage > max_damage:
				max_damage = front_blk.damage
			if first_chew_s < 0.0 and max_damage - initial_damage > 0.000001:
				first_chew_s = float(tick + 1) / 120.0
	var actual: bool = max_damage - initial_damage > 0.000001
	if inject_fault == "chew-never" and bool(label["expected_chew"]):
		actual = false
	var result := {
		"id": str(case_def["id"]),
		"group": str(case_def["group"]),
		"split": split_half(str(case_def["id"])),
		"check": "chew_behavior",
		"axis": "TC-EXACT-CONTRACT",
		"expected_fire": bool(label["expected_chew"]),
		"fired": actual,
		"expected_chew": bool(label["expected_chew"]),
		"actual_chew": actual,
		"saving_cells": int(label["saving_cells"]),
		"removed_saving_cells": int(label["removed_saving_cells"]),
		"trapped": bool(label["trapped"]),
		"max_damage_seen": snappedf(max_damage, 0.000001),
		"initial_damage": snappedf(initial_damage, 0.000001),
		"time_to_first_chew_s": snappedf(first_chew_s, 0.000001),
		"shatter_causes": causes,
		"dig_caused": causes.has("enemy_dig"),
		"error": e == null or front_blk == null,
	}
	fx.free_board()
	return result
